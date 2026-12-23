//! One synchronous, authoritative house operation per Durable Object turn.
//! State is serialized as a string to preserve the deck's 64-bit RNG and bundle checksum.

use fch_core::{
    AdmissionStatus, GameEngine, GameKind, House, HouseRole, JoinOutcome, SeatId, SeatView,
    house::{self, ActiveGameSnapshot, DOOR_KNOCK_INVITE_CODE, InvitationUpdate},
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
fn conflict(reason: impl ToString) -> (u16, String) {
    (409, reason.to_string())
}

impl Visit {
    fn invitation(&self) -> Option<Value> {
        invitation::details(
            &self.house,
            self.game.as_ref().is_some_and(|g| !g.is_finished()),
        )
    }

    fn view(&self, id: &str) -> Option<SeatView> {
        self.game
            .as_deref()
            .and_then(|game| invitation::player_view(game, id))
    }

    fn invite_code(&self) -> Option<&str> {
        self.house.game_id.as_ref()?;
        let now = house::now_epoch_ms();
        self.house
            .invites
            .iter()
            .rev()
            .find(|i| i.is_usable(now))
            .map(|i| i.code.as_str())
    }

    fn snapshot(&self, id: &str) -> Value {
        let h = &self.house;
        let now = house::now_epoch_ms();
        let your_seat = h.seats.iter().find(|s| s.active && s.id == id);
        let admin = your_seat.is_some_and(|s| s.role.can_manage_house());
        let is_owner = your_seat.is_some_and(|s| s.role == HouseRole::Host);
        let your_role = your_seat.map(|s| s.role).unwrap_or(HouseRole::Player);
        let invite = self.invite_code().filter(|_| admin);
        let waiting: Vec<_> = h
            .pending_admissions
            .iter()
            .filter(|r| admin && h.waiting_at_door(r, now))
            .map(|r| {
                json!({
                    "id": r.id,
                    "guest_name": r.guest_name,
                    "kind": if r.invite_code == DOOR_KNOCK_INVITE_CODE { "door" } else { "game" }
                })
            })
            .collect();
        json!({
            "type": "house_state", "house_id": h.id, "house_name": h.name,
            "your_seat_id": id, "your_role": your_role, "is_admin": admin, "is_owner": is_owner,
            "connection_mode": "managed_cloud",
            "invite_url": invite.map(|code| format!("{}/join/{code}", self.url)),
            "require_host_admission": h.admission_required(),
            "invitation": self.invitation(), "invitation_plan": h.invitation_plan,
            "game_id": h.game_id, "playing_seat_ids": h.playing_seat_ids,
            "seats": h.public_seats(), "online_seat_ids": self.online,
            "pending_admissions": waiting, "saved_rules": invitation::public_saved_rules(h), "default_game": h.default_game,
            "catalog": catalog(), "history": h.history,
            "active_game": self.view(id),
            "ice_servers": [{"urls": ["stun:stun.cloudflare.com:3478", "stun:stun.l.google.com:19302"]}]
        })
    }

    fn deal(&mut self, input: Value) -> Result<(), (u16, String)> {
        #[derive(Deserialize)]
        struct Deal {
            game_id: String,
            game: GameKind,
            rules: Option<Value>,
            seat_ids: Option<Vec<String>>,
        }
        let Deal {
            game_id,
            game,
            rules,
            seat_ids,
        } = serde_json::from_value(input).map_err(invalid)?;
        let h = &mut self.house;
        let seats = h
            .deal_seats(&game_id, game, seat_ids, &self.online)
            .map_err(conflict)?;
        let saved = rules.or_else(|| h.saved_rules.get(&game).cloned());
        let rules = invitation::rules_for_deal(game, seats.len(), saved.clone());
        let engine = create_game(game, seats, rules).map_err(invalid)?;
        h.playing_seat_ids = engine.seats().to_vec();
        self.game = Some(engine);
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
            game_id: String,
            action_id: Option<String>,
            expected_version: Option<u64>,
            action: Value,
        }
        let Play {
            game_id,
            action_id,
            expected_version,
            action,
        } = serde_json::from_value(input).map_err(invalid)?;
        self.house.check_game(&game_id).map_err(conflict)?;
        let g = self
            .game
            .as_mut()
            .ok_or_else(|| conflict("The game hasn't started."))?;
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
            .map_err(conflict)?;
        let started_at_ms = h.active_game.as_ref().unwrap().started_at_ms;
        h.record_match(g.as_ref(), started_at_ms, result);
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
                "game" => {
                    let Some(view) = self.view(id) else { continue };
                    json!(fch_core::ServerMessage::GameView(view))
                }
                "admin" if seat.role.can_manage_house() => json!({"type":"admin_changed"}),
                "admin" => continue,
                _ => self.snapshot(id),
            };
            messages.insert(id, msg);
        }
        let raw = serde_json::to_string(&self.house).unwrap();
        json!({"body": body, "messages": messages, "house_json": raw,
            "sha256": house::sha256_hex(raw.as_bytes()), "invite_code": self.invite_code()})
    }

    fn dispatch(&mut self, operation: &str, actor: Option<String>, input: Value) -> ResultBody {
        let now = house::now_epoch_ms();
        let h = &mut self.house;
        let missing = || (404, "This request is no longer available.".into());
        let text = |key: &str| input[key].as_str().unwrap_or("");
        let mut update = "";
        let body = match operation {
            "porch" => {
                json!({
                    "house_name": h.name,
                    "managed": true
                })
            }
            "knock" => {
                let req = h.knock_at_door(
                    text("guest_name"),
                    input["playing"].as_bool().unwrap_or(false),
                );
                update = "admin";
                json!({"outcome": "pending", "admission_id": req.id, "claim_token": req.claim_token})
            }
            "internal/seat-token" => {
                let target_id = text("seat_id");
                let seat = if input["host"].as_bool().unwrap_or(false) {
                    h.seats.iter().find(|s| s.active && s.role == HouseRole::Host)
                } else {
                    h.seats.iter().find(|s| s.active && s.id == target_id)
                }
                .ok_or_else(|| (404, "Seat not found.".to_string()))?;
                json!({
                    "seat_id": seat.id,
                    "name": seat.name,
                    "role": seat.role,
                    "session_token": seat.session_token
                })
            }
            "invite-info" => {
                let invite = h.invites.iter().find(|i| {
                    h.game_id.is_some()
                        && house::constant_time_eq(&i.code, text("code"))
                        && i.is_usable(now)
                });
                json!({
                    "house_name": if invite.is_some() { &h.name } else { "" },
                    "usable": invite.is_some(),
                    "require_host_admission": invite.is_some_and(|i| i.require_host_admission),
                    "invitation": if invite.is_some() { self.invitation() } else { None }
                })
            }
            "join" => match h.join_with_invite(
                text("code"),
                text("guest_name"),
                input["playing"].as_bool().unwrap_or(true),
            ) {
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
                let actor_role = seat.role;
                if (operation.starts_with("admin/")
                    || matches!(operation, "game/start" | "game/end"))
                    && !actor_role.can_manage_house()
                {
                    return Err((403, "Only the host can do that.".into()));
                }
                let owner_only = operation == "admin/house"
                    || operation.starts_with("admin/role/")
                    || operation.starts_with("admin/kick/")
                    || operation.starts_with("admin/hand-down/");
                if owner_only && actor_role != HouseRole::Host {
                    return Err((403, "Only the house owner can do that.".into()));
                }
                update = "house";
                match operation {
                    "house" => return Ok(self.respond(self.snapshot(&id), "")),
                    "admin/house" => {
                        let renamed = h.rename(text("name")).map_err(invalid)?;
                        json!({"house_name": renamed})
                    }
                    "seat/name" => {
                        let raw = text("name");
                        let trimmed = raw.trim();
                        if trimmed.is_empty() || trimmed.chars().any(char::is_control) {
                            return Err(invalid("Enter your name."));
                        }
                        let name = fch_core::sanitize_player_name(trimmed);
                        if name.is_empty() {
                            return Err(invalid("Enter your name."));
                        }
                        seat.name = name;
                        json!({"name": seat.name})
                    }
                    "game/join" => {
                        let playing = input["playing"]
                            .as_bool()
                            .ok_or_else(|| invalid("Choose whether to play."))?;
                        h.set_playing(&id, text("game_id"), playing)
                            .map_err(conflict)?;
                        json!({"ok":true})
                    }
                    "game/end" => {
                        h.end_game(text("game_id")).map_err(conflict)?;
                        self.game = None;
                        json!({"ok":true})
                    }
                    "game/start" => {
                        self.deal(input)?;
                        json!({"view": self.view(&id)})
                    }
                    "game/action" => {
                        self.play(&id, input)?;
                        if self.house.game_id.is_some() {
                            update = "game";
                        }
                        json!({"view": self.view(&id)})
                    }
                    "admin/invitation" => {
                        let choice: InvitationUpdate =
                            serde_json::from_value(input).map_err(invalid)?;
                        let plan = choice
                            .plan()
                            .map_err(invalid)?
                            .ok_or_else(|| invalid("Choose a game."))?;
                        h.open_game(&id, plan).map_err(conflict)?;
                        self.game = None;
                        json!({"invitation_plan": self.house.invitation_plan, "invitation": self.invitation(),
                            "game_id": self.house.game_id, "playing_seat_ids": self.house.playing_seat_ids})
                    }
                    "admin/admission" => {
                        let guarded = input["require_host_admission"]
                            .as_bool()
                            .ok_or_else(|| invalid("Choose how people join."))?;
                        h.set_admission_required(guarded);
                        update = "admin";
                        json!({"require_host_admission":guarded})
                    }
                    "admin/invite" | "admin/invites/reset" => {
                        if h.game_id.is_none() {
                            return Err(conflict("Open a game to invite people."));
                        }
                        let invite = if operation == "admin/invites/reset" {
                            h.reset_all_invites()
                        } else {
                            #[derive(Deserialize)]
                            struct Link {
                                label: Option<String>,
                                #[serde(default)]
                                require_host_admission: bool,
                                expires_in_ms: Option<u64>,
                                max_uses: Option<u32>,
                            }
                            let link: Link = serde_json::from_value(input).map_err(invalid)?;
                            h.create_invite(
                                link.label.unwrap_or_else(|| "Family invite".to_string()),
                                link.require_host_admission,
                                link.expires_in_ms,
                                link.max_uses,
                            )
                        };
                        update = "admin";
                        json!({"invite": invite})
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
                            "admin/role" => {
                                let desired = match text("role") {
                                    "co_host" => HouseRole::CoHost,
                                    "player" => HouseRole::Player,
                                    "spectator" => HouseRole::Spectator,
                                    _ => return Err(invalid("Choose a valid role.")),
                                };
                                h.set_role(key, desired).map_err(|_| (403, "Couldn’t update that chair’s role.".into()))?;
                                json!({"seat_id": key, "role": desired})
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
    house.restore_game_scope(game.as_ref().is_some_and(|g| g.is_finished()));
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
