//! One synchronous, authoritative house operation per Durable Object turn.
//! State is serialized as a string to preserve the deck's 64-bit RNG and bundle checksum.

use fch_core::{
    AdmissionStatus, GameEngine, GameKind, House, JoinOutcome, MatchRecord, SeatId,
    house::{self, ActiveGameSnapshot, InvitationUpdate},
};
use fch_games::{catalog, create_game, default_rules, invitation, restore_game};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{cell::RefCell, collections::BTreeMap};

#[cfg(target_arch = "wasm32")]
#[link(wasm_import_module = "env")]
unsafe extern "C" {
    fn random_bytes(dest: *mut u8, len: usize);
}

/// # Safety
/// getrandom provides a writable buffer of `len` bytes. The Worker fills it before returning.
#[cfg(target_arch = "wasm32")]
#[unsafe(no_mangle)]
pub unsafe extern "Rust" fn __getrandom_v03_custom(
    dest: *mut u8,
    len: usize,
) -> Result<(), getrandom::Error> {
    unsafe { random_bytes(dest, len) }
    Ok(())
}

#[derive(Deserialize)]
struct Request {
    house_json: String,
    house_url: String,
    operation: String,
    input: Value,
    actor: Option<SeatId>,
    online: Vec<SeatId>,
}

struct Visit {
    house: House,
    game: Option<Box<dyn GameEngine>>,
    url: String,
    online: Vec<SeatId>,
}

type ResultBody = Result<Value, (u16, String)>;
fn invalid(reason: impl ToString) -> (u16, String) {
    (400, reason.to_string())
}

impl Visit {
    fn invitation(&self) -> Option<Value> {
        invitation::details(
            &self.house,
            self.game.as_ref().is_some_and(|g| !g.is_finished()),
        )
    }

    fn snapshot(&self, id: &str) -> Value {
        let h = &self.house;
        let now = house::now_epoch_ms();
        let admin = h
            .seats
            .iter()
            .any(|s| s.active && s.id == id && s.role.can_manage_house());
        let invite = h.invites.iter().rev().find(|i| admin && i.is_usable(now));
        let waiting: Vec<_> = h
            .pending_admissions
            .iter()
            .filter(|r| admin && h.waiting_at_door(r, now))
            .map(|r| json!({"id": r.id, "guest_name": r.guest_name}))
            .collect();
        json!({
            "type": "house_state", "house_id": h.id, "house_name": h.name,
            "your_seat_id": id, "is_admin": admin, "connection_mode": "managed_cloud",
            "invite_url": invite.map(|i| format!("{}/join/{}", self.url, i.code)),
            "require_host_admission": invite.is_some_and(|i| i.require_host_admission),
            "invitation": self.invitation(), "invitation_plan": h.invitation_plan,
            "seats": h.public_seats(), "online_seat_ids": self.online,
            "pending_admissions": waiting, "saved_rules": h.saved_rules, "default_game": h.default_game,
            "catalog": catalog(), "history": h.history,
            "active_game": self.game.as_ref().map(|g| g.view_for(Some(id.into()))),
            "ice_servers": [{"urls": ["stun:stun.cloudflare.com:3478", "stun:stun.l.google.com:19302"]}]
        })
    }

    fn deal(&mut self, input: Value) -> Result<(), (u16, String)> {
        #[derive(Deserialize)]
        struct Deal {
            game: GameKind,
            rules: Option<Value>,
            seat_ids: Option<Vec<String>>,
        }
        let Deal {
            game,
            rules,
            seat_ids,
        } = serde_json::from_value(input).map_err(invalid)?;
        let h = &mut self.house;
        let available = |s: &fch_core::Seat| s.active && s.role.can_play();
        let seats = seat_ids.unwrap_or_else(|| {
            h.seats
                .iter()
                .filter(|s| available(s) && self.online.contains(&s.id))
                .take(game.max_players())
                .map(|s| s.id.clone())
                .collect()
        });
        if seats
            .iter()
            .any(|id| !h.seats.iter().any(|s| available(s) && &s.id == id))
        {
            return Err(invalid("Check who is sitting down before you deal."));
        }
        let saved = rules.or_else(|| h.saved_rules.get(&game).cloned());
        let rules = invitation::rules_for_deal(game, seats.len(), saved.clone());
        self.game = Some(create_game(game, seats, rules).map_err(invalid)?);
        if let Some(rules) = saved {
            h.save_rules(game, rules);
        }
        h.default_game = game;
        self.save_game(house::now_epoch_ms());
        Ok(())
    }

    fn play(&mut self, id: &str, input: Value) -> Result<(), (u16, String)> {
        #[derive(Deserialize)]
        struct Play {
            action_id: Option<String>,
            expected_version: Option<u64>,
            action: Value,
        }
        let Play {
            action_id,
            expected_version,
            action,
        } = serde_json::from_value(input).map_err(invalid)?;
        let g = self
            .game
            .as_mut()
            .ok_or_else(|| invalid("No active game at the table."))?;
        let h = &mut self.house;
        if !g.seats().iter().any(|s| s == id) {
            return Err((403, "Wait for the next game to play.".into()));
        }
        if let Some(key) = action_id {
            if !h.record_action_id(&key) {
                return Ok(());
            }
        }
        let result = g
            .apply_action(id.into(), expected_version, action)
            .map_err(|err| (409, err.to_string()))?;
        let started_at_ms = h.active_game.as_ref().unwrap().started_at_ms;
        if result.finished {
            let participants = g
                .seats()
                .iter()
                .filter_map(|seat| {
                    h.seats
                        .iter()
                        .find(|s| &s.id == seat)
                        .map(|s| s.name.clone())
                })
                .collect();
            h.history.push(MatchRecord {
                id: format!("match_{}", house::random_token_hex(6)),
                game: g.kind(),
                started_at_ms,
                finished_at_ms: house::now_epoch_ms(),
                participants,
                scores: result
                    .final_scores
                    .unwrap_or_else(|| g.view_for(None).scores),
                summary: result.event,
            });
        }
        self.save_game(started_at_ms);
        Ok(())
    }

    fn save_game(&mut self, started_at_ms: u64) {
        let g = self.game.as_ref().unwrap();
        let state = g.snapshot();
        self.house.active_game = Some(ActiveGameSnapshot {
            game: g.kind(),
            seat_ids: g.seats().to_vec(),
            started_at_ms,
            rules: state
                .get("rules")
                .cloned()
                .unwrap_or_else(|| default_rules(g.kind())),
            state,
        });
    }

    fn respond(&self, body: Value, update: &str) -> Value {
        if update.is_empty() {
            return json!({"body": body});
        }
        let mut messages = BTreeMap::new();
        for id in &self.online {
            let Some(seat) = self.house.seats.iter().find(|s| s.active && &s.id == id) else {
                continue;
            };
            let msg = match update {
                "game" => json!(fch_core::ServerMessage::GameView(
                    self.game.as_ref().unwrap().view_for(Some(id.clone()))
                )),
                "admin" if seat.role.can_manage_house() => json!({"type":"admin_changed"}),
                "admin" => continue,
                _ => self.snapshot(id),
            };
            messages.insert(id, msg);
        }
        let raw = serde_json::to_string(&self.house).unwrap();
        let code = self
            .house
            .invites
            .iter()
            .rev()
            .find(|i| i.is_usable(house::now_epoch_ms()))
            .map(|i| &i.code);
        json!({"body": body, "messages": messages, "house_json": raw,
            "sha256": house::sha256_hex(raw.as_bytes()), "invite_code": code})
    }

    fn dispatch(&mut self, operation: &str, actor: Option<String>, input: Value) -> ResultBody {
        let now = house::now_epoch_ms();
        let h = &mut self.house;
        let missing = || (404, "This request is no longer available.".into());
        let text = |key: &str| input[key].as_str().unwrap_or("");
        let mut update = "";
        let body = match operation {
            "invite-info" => {
                let invite = h
                    .invites
                    .iter()
                    .find(|i| house::constant_time_eq(&i.code, text("code")) && i.is_usable(now));
                json!({
                    "house_name": if invite.is_some() { &h.name } else { "" },
                    "usable": invite.is_some(),
                    "require_host_admission": invite.is_some_and(|i| i.require_host_admission),
                    "invitation": if invite.is_some() { self.invitation() } else { None }
                })
            }
            "join" => match h.join_with_invite(text("code"), text("guest_name")) {
                Ok(JoinOutcome::Seated(seat)) => {
                    update = "house";
                    json!({"outcome": "seated", "seat": seat})
                }
                Ok(JoinOutcome::Pending(r)) => {
                    update = "admin";
                    json!({"outcome": "pending", "admission_id": r.id, "claim_token": r.claim_token})
                }
                Err(e) => return Err((403, e.to_string())),
            },
            "admission" => {
                let req = h
                    .pending_admissions
                    .iter()
                    .find(|r| {
                        r.id == text("id") && house::constant_time_eq(&r.claim_token, text("claim"))
                    })
                    .ok_or_else(missing)?;
                if req.status == AdmissionStatus::Pending && !h.waiting_at_door(req, now) {
                    return Err(missing());
                }
                let seat = h.seats.iter().find(|s| {
                    s.active
                        && req.status == AdmissionStatus::Admitted
                        && Some(&s.id) == req.seat_id.as_ref()
                });
                json!({"status": req.status, "session_token": seat.map(|s| &s.session_token)})
            }
            _ => {
                let id =
                    actor.ok_or_else(|| (401, "Open your invitation to sit down.".to_string()))?;
                let seat = h
                    .seats
                    .iter_mut()
                    .find(|s| s.active && s.id == id)
                    .ok_or_else(|| (401, "Your seat has moved.".to_string()))?;
                if (operation.starts_with("admin/") || operation == "game/start")
                    && !seat.role.can_manage_house()
                {
                    return Err((403, "Only the host can do that.".into()));
                }
                update = "house";
                match operation {
                    "house" => return Ok(self.respond(self.snapshot(&id), "")),
                    "seat/name" => {
                        let name: String = text("name").trim().chars().take(32).collect();
                        if name.is_empty() || name.chars().any(char::is_control) {
                            return Err(invalid("Enter your name."));
                        }
                        seat.name = name;
                        json!({"name": seat.name})
                    }
                    "game/start" | "game/action" => {
                        if operation == "game/start" {
                            self.deal(input)?;
                        } else {
                            self.play(&id, input)?;
                        }
                        update = "game";
                        json!({"view": self.game.as_ref().unwrap().view_for(Some(id))})
                    }
                    "admin/invitation" => {
                        let choice: InvitationUpdate =
                            serde_json::from_value(input).map_err(invalid)?;
                        h.invitation_plan = choice.plan().map_err(invalid)?;
                        if let Some(p) = &h.invitation_plan {
                            h.default_game = p.game;
                        }
                        json!({"invitation_plan": h.invitation_plan, "invitation": self.invitation()})
                    }
                    "admin/admission" => {
                        let guarded = input["require_host_admission"]
                            .as_bool()
                            .ok_or_else(|| invalid("Choose how people join."))?;
                        for i in h.invites.iter_mut().filter(|i| !i.revoked) {
                            i.require_host_admission = guarded;
                        }
                        update = "admin";
                        json!({"require_host_admission":guarded})
                    }
                    "admin/invites/reset" => {
                        let guarded = h
                            .invites
                            .iter()
                            .rev()
                            .find(|i| i.is_usable(now))
                            .is_some_and(|i| i.require_host_admission);
                        h.reset_all_invites();
                        h.invites.last_mut().unwrap().require_host_admission = guarded;
                        for r in &mut h.pending_admissions {
                            if r.status == AdmissionStatus::Pending {
                                r.status = AdmissionStatus::Denied;
                            }
                        }
                        update = "admin";
                        json!({"ok": true})
                    }
                    _ => {
                        let (prefix, key) = operation.rsplit_once('/').ok_or_else(missing)?;
                        match prefix {
                            "admin/rules" => {
                                let kind = serde_json::from_value(json!(key)).map_err(invalid)?;
                                h.save_rules(kind, input);
                                json!({"ok":true})
                            }
                            "admin/admit" => {
                                let seat = h.admit_guest(key).map_err(|_| missing())?;
                                json!({"seat_id":seat.id, "name":seat.name})
                            }
                            "admin/deny" => {
                                h.deny_guest(key);
                                update = "admin";
                                json!({"ok":true})
                            }
                            "admin/kick" | "admin/takeover" => {
                                if h.host_seat().is_some_and(|s| s.id == key) {
                                    return Err((403, "The host keeps this seat.".into()));
                                }
                                h.pending_admissions
                                    .retain(|r| r.seat_id.as_deref() != Some(key));
                                self.online.retain(|s| s != key);
                                if prefix == "admin/kick" {
                                    h.kick_seat(key).map_err(invalid)?;
                                    json!({"ok":true})
                                } else {
                                    json!({"seat": h.take_over_seat(key).map_err(invalid)?})
                                }
                            }
                            "admin/hand-down" => {
                                h.hand_down_host(key).map_err(invalid)?;
                                json!({"ok":true,"new_host_seat_id":key})
                            }
                            _ => return Err(missing()),
                        }
                    }
                }
            }
        };
        if !update.is_empty() {
            self.house.updated_at_ms = now;
        }
        Ok(self.respond(body, update))
    }
}

fn answer(bytes: &[u8]) -> ResultBody {
    let r: Request = serde_json::from_slice(bytes).map_err(invalid)?;
    let mut house: House = serde_json::from_str(&r.house_json).map_err(invalid)?;
    for kind in GameKind::ALL {
        house
            .saved_rules
            .entry(kind)
            .or_insert_with(|| default_rules(kind));
    }
    let game = house
        .active_game
        .as_ref()
        .map(|a| restore_game(a.game, a.state.clone()))
        .transpose()
        .map_err(|_| (409, "This hand could not be reopened.".into()))?;
    let mut visit = Visit {
        house,
        game,
        online: r.online,
        url: r.house_url,
    };
    visit.dispatch(&r.operation, r.actor, r.input)
}

thread_local! {
    static BUFFER: RefCell<Vec<u8>> = const { RefCell::new(Vec::new()) };
}

#[unsafe(no_mangle)]
pub extern "C" fn reserve(size: usize) -> *mut u8 {
    BUFFER.with_borrow_mut(|bytes| {
        bytes.resize(size, 0);
        bytes.as_mut_ptr()
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn run() -> usize {
    BUFFER.with_borrow_mut(|bytes| {
        let reply = answer(bytes).unwrap_or_else(|(status, message)| {
            json!({
                "status": status, "body": {"message":message}
            })
        });
        *bytes = serde_json::to_vec(&reply).unwrap();
        bytes.len()
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn response() -> *const u8 {
    BUFFER.with_borrow(|bytes| bytes.as_ptr())
}

fn main() {}
