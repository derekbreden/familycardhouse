//! Durable House state, seat/invite security, admission/revocation, and portable
//! backup/hand-down bundles (.fchhouse).

use rand::Rng;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
#[cfg(not(target_arch = "wasm32"))]
use std::time::{SystemTime, UNIX_EPOCH};

use crate::engine::{ActionResult, GameEngine, GameKind};

pub type SeatId = String;
pub const DOOR_KNOCK_INVITE_CODE: &str = "__door__";
const DOOR_KNOCK_TTL_MS: u64 = 24 * 60 * 60 * 1000;

#[cfg(target_arch = "wasm32")]
pub fn now_epoch_ms() -> u64 {
    #[link(wasm_import_module = "env")]
    unsafe extern "C" {
        fn clock_ms() -> f64;
    }
    // The Worker supplies the time synchronously and receives no pointers.
    unsafe { clock_ms() as u64 }
}

#[cfg(not(target_arch = "wasm32"))]
pub fn now_epoch_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

pub fn random_token_hex(bytes: usize) -> String {
    let mut buf = vec![0u8; bytes];
    rand::rng().fill(&mut buf[..]);
    hex::encode(buf)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum HouseRole {
    Host,
    CoHost,
    Player,
    Spectator,
}

impl HouseRole {
    pub fn can_manage_house(self) -> bool {
        matches!(self, HouseRole::Host | HouseRole::CoHost)
    }

    pub fn can_play(self) -> bool {
        !matches!(self, HouseRole::Spectator)
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Seat {
    pub id: SeatId,
    pub name: String,
    pub role: HouseRole,
    /// Ephemeral credential bound to this seat (never exposed to other seats or logs).
    pub session_token: String,
    /// Monotonic device generation; taking over on a new device invalidates older tokens.
    pub device_generation: u64,
    pub active: bool,
    pub joined_at_ms: u64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct InviteLink {
    pub code: String,
    pub label: String,
    /// Invites NEVER grant Host admin access automatically.
    pub default_role: HouseRole,
    pub require_host_admission: bool,
    pub created_at_ms: u64,
    pub expires_at_ms: Option<u64>,
    pub revoked: bool,
    pub max_uses: Option<u32>,
    pub uses: u32,
}

impl InviteLink {
    pub fn is_usable(&self, now_ms: u64) -> bool {
        if self.revoked {
            return false;
        }
        if let Some(exp) = self.expires_at_ms {
            if now_ms >= exp {
                return false;
            }
        }
        if let Some(max) = self.max_uses {
            if self.uses >= max {
                return false;
            }
        }
        true
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AdmissionStatus {
    Pending,
    Admitted,
    Denied,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdmissionRequest {
    pub id: String,
    pub invite_code: String,
    pub guest_name: String,
    pub claim_token: String,
    pub status: AdmissionStatus,
    pub seat_id: Option<SeatId>,
    pub created_at_ms: u64,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub playing: bool,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct MatchResult {
    pub names: Vec<String>,
    pub score: i32,
    pub won: Option<bool>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct MatchRecord {
    pub id: String,
    pub game: GameKind,
    pub started_at_ms: u64,
    pub finished_at_ms: u64,
    pub participants: Vec<String>,
    pub scores: BTreeMap<String, i32>,
    pub summary: String,
    // Old score sheets lack a reliable seat-to-name mapping. Preserve their checksums.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub results: Vec<MatchResult>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ActiveGameSnapshot {
    pub game: GameKind,
    pub started_at_ms: u64,
    pub seat_ids: Vec<SeatId>,
    pub rules: Value,
    pub state: Value,
}

/// The expected count helps explain the rules. Only people who join this game play.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct InvitationPlan {
    pub game: GameKind,
    pub expected_players: Option<usize>,
    pub title: Option<String>,
}

#[derive(Deserialize)]
pub struct InvitationUpdate {
    pub game: Option<GameKind>,
    pub expected_players: Option<usize>,
    pub title: Option<String>,
}

impl InvitationUpdate {
    pub fn plan(self) -> Result<Option<InvitationPlan>, &'static str> {
        let Some(game) = self.game else {
            return Ok(None);
        };
        if let Some(count) = self.expected_players {
            if !(game.min_players()..=game.max_players()).contains(&count) {
                return Err("Choose a number of players for this game.");
            }
        }
        let title = self
            .title
            .map(|text| text.trim().to_string())
            .filter(|text| !text.is_empty());
        if title.as_ref().is_some_and(|text| {
            text.chars().any(char::is_control) || text.chars().count() > 48
        }) {
            return Err("Keep the invitation title to one line of 48 characters or fewer.");
        }
        Ok(Some(InvitationPlan {
            game,
            expected_players: self.expected_players,
            title,
        }))
    }
}

/// Durable house state owned by the family.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct House {
    pub schema_version: u32,
    pub id: String,
    pub name: String,
    pub created_at_ms: u64,
    pub updated_at_ms: u64,
    /// Stable relay auth secret (rotated only by host; never sent to guests).
    pub relay_auth: String,
    /// Admin token for local host controls (never included in guest invite links).
    pub host_admin_token: String,
    /// Default game selected when opening the house.
    pub default_game: GameKind,
    /// Saved per-game house rules so next Sunday requires zero reconfiguration.
    pub saved_rules: BTreeMap<GameKind, Value>,
    pub seats: Vec<Seat>,
    pub invites: Vec<InviteLink>,
    pub pending_admissions: Vec<AdmissionRequest>,
    pub history: Vec<MatchRecord>,
    /// Active game snapshot so crashes, laptop sleep, or migration resume mid-hand.
    pub active_game: Option<ActiveGameSnapshot>,
    /// Recent processed idempotency action keys (bounded).
    #[serde(default)]
    pub recent_action_ids: Vec<String>,
    // Omitting an unset plan preserves checksums of existing portable bundles.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub invitation_plan: Option<InvitationPlan>,
    /// Stable through every hand and reconnect, independent of replaceable share links.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub game_id: Option<String>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub playing_seat_ids: Vec<SeatId>,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    require_host_admission: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum HouseError {
    InvalidInvite,
    SeatNotFound,
    Unauthorized,
    InvalidBundle(String),
    Io(String),
}

impl std::fmt::Display for HouseError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::InvalidInvite => write!(f, "Invitation is invalid, expired, or revoked."),
            Self::SeatNotFound => write!(f, "Seat not found in this house."),
            Self::Unauthorized => write!(f, "Not authorized for that house action."),
            Self::InvalidBundle(m) => write!(f, "Invalid house bundle: {m}"),
            Self::Io(m) => write!(f, "House storage error: {m}"),
        }
    }
}

impl std::error::Error for HouseError {}

impl House {
    pub fn record_match(
        &mut self,
        engine: &dyn GameEngine,
        started_at_ms: u64,
        result: ActionResult,
    ) {
        if !result.finished {
            return;
        }
        let name = |id: &SeatId| {
            self.seats
                .iter()
                .find(|seat| &seat.id == id)
                .map(|seat| seat.name.clone())
                .unwrap_or_else(|| "Player".into())
        };
        let participants = engine.seats().iter().map(name).collect();
        let results = engine
            .standings()
            .into_iter()
            .map(|side| MatchResult {
                names: side.seats.into_iter().map(name).collect(),
                score: side.score,
                won: side.won,
            })
            .collect();
        self.history.push(MatchRecord {
            id: format!("match_{}", random_token_hex(6)),
            game: engine.kind(),
            started_at_ms,
            finished_at_ms: now_epoch_ms(),
            participants,
            scores: result
                .final_scores
                .unwrap_or_else(|| engine.view_for(None).scores),
            summary: result.event,
            results,
        });
        self.close_game();
    }

    pub const SCHEMA_VERSION: u32 = 1;

    pub fn new(name: impl Into<String>, host_name: impl Into<String>) -> Self {
        let now = now_epoch_ms();
        let house_id = format!("fch_{}", random_token_hex(12));
        let host_seat_id = format!("seat_{}", random_token_hex(6));
        let host_token = random_token_hex(16);
        let host_admin_token = random_token_hex(24);
        let relay_auth = random_token_hex(24);

        let sanitized_host = sanitize_player_name(&host_name.into());
        let host_seat = Seat {
            id: host_seat_id,
            name: if sanitized_host.is_empty() {
                "Host".to_string()
            } else {
                sanitized_host
            },
            role: HouseRole::Host,
            session_token: host_token,
            device_generation: 1,
            active: true,
            joined_at_ms: now,
        };

        Self {
            schema_version: Self::SCHEMA_VERSION,
            id: house_id,
            name: name.into(),
            created_at_ms: now,
            updated_at_ms: now,
            relay_auth,
            host_admin_token,
            default_game: GameKind::Pitch,
            saved_rules: BTreeMap::new(),
            seats: vec![host_seat],
            invites: Vec::new(),
            pending_admissions: Vec::new(),
            history: Vec::new(),
            active_game: None,
            recent_action_ids: Vec::new(),
            invitation_plan: None,
            game_id: None,
            playing_seat_ids: Vec::new(),
            require_host_admission: false,
        }
    }

    /// Open before inviting. Changing the game requires a fresh yes from each guest.
    pub fn open_game(&mut self, by: &str, plan: InvitationPlan) -> Result<(), &'static str> {
        if !self
            .seats
            .iter()
            .any(|s| s.id == by && s.active && s.role.can_manage_house())
        {
            return Err("Only the host can open a game.");
        }
        if self.active_game.is_some() && self.game_id.is_some() {
            return Err("Finish or end this game first.");
        }
        if self.game_id.is_none()
            || self.invitation_plan.as_ref().map(|p| p.game) != Some(plan.game)
        {
            self.close_game();
            self.active_game = None;
            self.game_id = Some(format!("game_{}", random_token_hex(12)));
            self.playing_seat_ids.push(by.into());
            self.create_invite(
                plan.game.display_name(),
                self.require_host_admission,
                None,
                None,
            );
        }
        self.default_game = plan.game;
        self.invitation_plan = Some(plan);
        self.updated_at_ms = now_epoch_ms();
        Ok(())
    }

    /// An interrupted game saved before game-scoped invitations keeps its actual players.
    pub fn restore_game_scope(&mut self, finished: bool) -> bool {
        if finished {
            if self.game_id.is_some() || self.invitation_plan.is_some() || !self.invites.is_empty()
            {
                self.close_game();
                return true;
            }
            return false;
        }
        if self.game_id.is_some() {
            return false;
        }
        let Some(active) = &self.active_game else {
            if self.invitation_plan.is_some() || !self.invites.is_empty() {
                self.close_game();
                return true;
            }
            return false;
        };
        self.game_id = Some(format!("game_{}_{}", self.id, active.started_at_ms));
        self.playing_seat_ids = active.seat_ids.clone();
        self.invitation_plan = Some(InvitationPlan {
            game: active.game,
            title: self
                .invitation_plan
                .take()
                .filter(|p| p.game == active.game)
                .and_then(|p| p.title),
            expected_players: Some(active.seat_ids.len()),
        });
        true
    }

    pub fn check_game(&self, game_id: &str) -> Result<(), &'static str> {
        if self.game_id.as_deref() != Some(game_id) {
            return Err("That game has ended.");
        }
        Ok(())
    }

    fn close_game(&mut self) {
        self.require_host_admission = self.admission_required();
        self.invites.clear();
        self.pending_admissions.retain(|r| {
            r.invite_code == DOOR_KNOCK_INVITE_CODE && r.status == AdmissionStatus::Pending
        });
        self.playing_seat_ids.clear();
        self.recent_action_ids.clear();
        self.invitation_plan = None;
        self.game_id = None;
        self.updated_at_ms = now_epoch_ms();
    }

    pub fn rename(&mut self, new_name: &str) -> Result<String, &'static str> {
        let trimmed = new_name.trim();
        if trimmed.is_empty() || trimmed.chars().any(char::is_control) {
            return Err("Enter a house name.");
        }
        let clean: String = trimmed.chars().take(48).collect();
        self.name = clean.clone();
        self.updated_at_ms = now_epoch_ms();
        Ok(clean)
    }

    pub fn end_game(&mut self, game_id: &str) -> Result<(), &'static str> {
        self.check_game(game_id)?;
        self.close_game();
        self.active_game = None;
        Ok(())
    }

    pub fn has_open_seat(&self) -> bool {
        self.game_id.is_some()
            && self.active_game.is_none()
            && self.playing_seat_ids.len() < self.default_game.max_players()
    }

    pub fn set_playing(
        &mut self,
        by: &str,
        game_id: &str,
        playing: bool,
    ) -> Result<(), &'static str> {
        self.check_game(game_id)?;
        if self.active_game.is_some() {
            return Err("This game has already started.");
        }
        if !self
            .seats
            .iter()
            .any(|s| s.id == by && s.active && s.role.can_play())
        {
            return Err("This seat cannot join the game.");
        }
        if !playing {
            self.playing_seat_ids.retain(|s| s != by);
        } else if !self.playing_seat_ids.iter().any(|s| s == by) {
            if !self.has_open_seat() {
                return Err("This game is full.");
            }
            self.playing_seat_ids.push(by.into());
        }
        self.updated_at_ms = now_epoch_ms();
        Ok(())
    }

    /// A submitted seating order must include exactly those present who opted in.
    /// Standalone HTTP clients can also play without a live media connection.
    pub fn deal_seats(
        &self,
        game_id: &str,
        game: GameKind,
        requested: Option<Vec<SeatId>>,
        online: &[SeatId],
    ) -> Result<Vec<SeatId>, &'static str> {
        self.check_game(game_id)?;
        if self.active_game.is_some() {
            return Err("A game is already in progress.");
        }
        if self.invitation_plan.as_ref().map(|p| p.game) != Some(game) {
            return Err("Open this game before dealing.");
        }
        let willing: Vec<_> = self
            .seats
            .iter()
            .filter(|s| s.active && s.role.can_play() && self.playing_seat_ids.contains(&s.id))
            .filter(|s| online.is_empty() || online.contains(&s.id))
            .map(|s| s.id.clone())
            .collect();
        let Some(order) = requested else {
            return Ok(willing);
        };
        if order.len() != willing.len() || !willing.iter().all(|id| order.contains(id)) {
            return Err("The players changed. Check who has joined before dealing.");
        }
        Ok(order)
    }

    pub fn admission_required(&self) -> bool {
        self.invites
            .iter()
            .rev()
            .find(|i| !i.revoked)
            .map_or(self.require_host_admission, |i| i.require_host_admission)
    }

    pub fn set_admission_required(&mut self, guarded: bool) {
        self.require_host_admission = guarded;
        for invite in self.invites.iter_mut().filter(|i| !i.revoked) {
            invite.require_host_admission = guarded;
        }
        self.updated_at_ms = now_epoch_ms();
    }

    pub fn host_seat(&self) -> Option<&Seat> {
        self.seats.iter().find(|s| s.role == HouseRole::Host)
    }

    pub fn seat_by_token(&self, token: &str) -> Option<&Seat> {
        self.seats
            .iter()
            .find(|s| s.active && constant_time_eq(&s.session_token, token))
    }

    pub fn is_admin_token(&self, token: &str) -> bool {
        constant_time_eq(&self.host_admin_token, token)
            || self
                .seat_by_token(token)
                .is_some_and(|s| s.role.can_manage_house())
    }

    pub fn create_invite(
        &mut self,
        label: impl Into<String>,
        require_host_admission: bool,
        expires_in_ms: Option<u64>,
        max_uses: Option<u32>,
    ) -> InviteLink {
        let now = now_epoch_ms();
        let invite = InviteLink {
            code: random_token_hex(10),
            label: label.into(),
            default_role: HouseRole::Player,
            require_host_admission,
            created_at_ms: now,
            expires_at_ms: expires_in_ms.map(|d| now.saturating_add(d)),
            revoked: false,
            max_uses,
            uses: 0,
        };
        self.invites.push(invite.clone());
        self.updated_at_ms = now;
        invite
    }

    pub fn revoke_invite(&mut self, code: &str) -> bool {
        if let Some(inv) = self.invites.iter_mut().find(|i| i.code == code) {
            inv.revoked = true;
            self.updated_at_ms = now_epoch_ms();
            return true;
        }
        false
    }

    pub fn reset_all_invites(&mut self) -> InviteLink {
        let guarded = self.admission_required();
        self.invites.clear();
        for req in &mut self.pending_admissions {
            if req.status == AdmissionStatus::Pending {
                req.status = AdmissionStatus::Denied;
            }
        }
        self.create_invite(self.default_game.display_name(), guarded, None, None)
    }

    /// Join via an invite code (MUST be called from an explicit user POST,
    /// never a link-preview GET crawler).
    pub fn join_with_invite(
        &mut self,
        code: &str,
        guest_name: impl Into<String>,
        playing: bool,
    ) -> Result<JoinOutcome, HouseError> {
        if self.game_id.is_none() {
            return Err(HouseError::InvalidInvite);
        }
        let now = now_epoch_ms();
        let guest_name = sanitize_name(&guest_name.into());
        let idx = self
            .invites
            .iter()
            .position(|i| constant_time_eq(&i.code, code) && i.is_usable(now))
            .ok_or(HouseError::InvalidInvite)?;

        let require_admission = self.invites[idx].require_host_admission;
        let default_role = match self.invites[idx].default_role {
            HouseRole::Host | HouseRole::CoHost => HouseRole::Player,
            r => r,
        };

        let playing = playing && self.has_open_seat();
        if require_admission {
            let req = AdmissionRequest {
                id: format!("adm_{}", random_token_hex(6)),
                invite_code: self.invites[idx].code.clone(),
                guest_name,
                claim_token: random_token_hex(16),
                status: AdmissionStatus::Pending,
                seat_id: None,
                created_at_ms: now,
                playing,
            };
            self.pending_admissions.push(req.clone());
            self.updated_at_ms = now;
            return Ok(JoinOutcome::Pending(req));
        }

        self.invites[idx].uses += 1;
        let seat = self.add_seat(guest_name, default_role, now, playing);
        self.updated_at_ms = now;
        Ok(JoinOutcome::Seated(seat))
    }

    /// House-level front-door knock (works whether a game is open or not).
    /// Always creates a pending request for Host/Co-host approval.
    pub fn knock_at_door(
        &mut self,
        guest_name: impl Into<String>,
        playing: bool,
    ) -> AdmissionRequest {
        let now = now_epoch_ms();
        let guest_name = sanitize_name(&guest_name.into());
        let playing = playing && self.has_open_seat();
        let req = AdmissionRequest {
            id: format!("adm_{}", random_token_hex(6)),
            invite_code: DOOR_KNOCK_INVITE_CODE.to_string(),
            guest_name,
            claim_token: random_token_hex(16),
            status: AdmissionStatus::Pending,
            seat_id: None,
            created_at_ms: now,
            playing,
        };
        self.pending_admissions.push(req.clone());
        // Bound pending history defensively while keeping active knocks intact.
        if self.pending_admissions.len() > 128 {
            let cut = self.pending_admissions.len() - 128;
            self.pending_admissions.drain(0..cut);
        }
        self.updated_at_ms = now;
        req
    }

    /// Host admits a pending guest and seats them cleanly.
    pub fn admit_guest(&mut self, admission_id: &str) -> Result<Seat, HouseError> {
        let now = now_epoch_ms();
        let pos = self
            .pending_admissions
            .iter()
            .position(|r| r.id == admission_id && r.status == AdmissionStatus::Pending)
            .ok_or(HouseError::InvalidInvite)?;
        let guest_name = self.pending_admissions[pos].guest_name.clone();
        let invite_code = self.pending_admissions[pos].invite_code.clone();
        let playing = self.pending_admissions[pos].playing;
        let role = if invite_code == DOOR_KNOCK_INVITE_CODE {
            if now.saturating_sub(self.pending_admissions[pos].created_at_ms) >= DOOR_KNOCK_TTL_MS {
                return Err(HouseError::InvalidInvite);
            }
            HouseRole::Player
        } else {
            if self.game_id.is_none() {
                return Err(HouseError::InvalidInvite);
            }
            let invite = self
                .invites
                .iter_mut()
                .find(|i| i.code == invite_code && i.is_usable(now))
                .ok_or(HouseError::InvalidInvite)?;
            invite.uses += 1;
            match invite.default_role {
                HouseRole::Spectator => HouseRole::Spectator,
                _ => HouseRole::Player,
            }
        };
        let seat = self.add_seat(guest_name, role, now, playing);
        self.pending_admissions[pos].status = AdmissionStatus::Admitted;
        self.pending_admissions[pos].seat_id = Some(seat.id.clone());
        self.updated_at_ms = now;
        Ok(seat)
    }

    pub fn deny_guest(&mut self, admission_id: &str) -> bool {
        if let Some(req) = self
            .pending_admissions
            .iter_mut()
            .find(|r| r.id == admission_id && r.status == AdmissionStatus::Pending)
        {
            req.status = AdmissionStatus::Denied;
            self.updated_at_ms = now_epoch_ms();
            return true;
        }
        false
    }

    pub fn waiting_at_door(&self, request: &AdmissionRequest, now: u64) -> bool {
        if request.status != AdmissionStatus::Pending {
            return false;
        }
        if request.invite_code == DOOR_KNOCK_INVITE_CODE {
            return now.saturating_sub(request.created_at_ms) < DOOR_KNOCK_TTL_MS;
        }
        self.invites
            .iter()
            .any(|i| i.code == request.invite_code && i.is_usable(now))
    }

    /// Rotate a seat's session token so a regular changing phones takes over
    /// cleanly and invalidates the old device without revealing any other hand.
    pub fn take_over_seat(&mut self, seat_id: &str) -> Result<Seat, HouseError> {
        let seat = self
            .seats
            .iter_mut()
            .find(|s| s.id == seat_id)
            .ok_or(HouseError::SeatNotFound)?;
        seat.session_token = random_token_hex(16);
        seat.device_generation += 1;
        seat.active = true;
        let out = seat.clone();
        self.updated_at_ms = now_epoch_ms();
        Ok(out)
    }

    pub fn kick_seat(&mut self, seat_id: &str) -> Result<(), HouseError> {
        let seat = self
            .seats
            .iter_mut()
            .find(|s| s.id == seat_id)
            .ok_or(HouseError::SeatNotFound)?;
        if seat.role == HouseRole::Host {
            return Err(HouseError::Unauthorized);
        }
        seat.active = false;
        seat.session_token = random_token_hex(16);
        if self.active_game.is_none() {
            self.playing_seat_ids.retain(|s| s != seat_id);
        }
        self.updated_at_ms = now_epoch_ms();
        Ok(())
    }

    pub fn set_role(&mut self, seat_id: &str, role: HouseRole) -> Result<(), HouseError> {
        if role == HouseRole::Host {
            return Err(HouseError::Unauthorized);
        }
        let seat = self
            .seats
            .iter_mut()
            .find(|s| s.id == seat_id && s.active)
            .ok_or(HouseError::SeatNotFound)?;
        if seat.role == HouseRole::Host {
            return Err(HouseError::Unauthorized);
        }
        seat.role = role;
        if !role.can_play() && self.active_game.is_none() {
            self.playing_seat_ids.retain(|s| s != seat_id);
        }
        self.updated_at_ms = now_epoch_ms();
        Ok(())
    }

    /// Transfer house ownership cleanly to another family member (hand-down).
    pub fn hand_down_host(&mut self, new_host_seat_id: &str) -> Result<(), HouseError> {
        if !self
            .seats
            .iter()
            .any(|s| s.id == new_host_seat_id && s.active)
        {
            return Err(HouseError::SeatNotFound);
        }
        for seat in &mut self.seats {
            if seat.id == new_host_seat_id {
                seat.role = HouseRole::Host;
            } else if seat.role == HouseRole::Host {
                seat.role = HouseRole::CoHost;
            }
        }
        self.host_admin_token = random_token_hex(24);
        self.updated_at_ms = now_epoch_ms();
        Ok(())
    }

    pub fn save_rules(&mut self, game: GameKind, rules: Value) {
        self.saved_rules.insert(game, rules);
        self.updated_at_ms = now_epoch_ms();
    }

    pub fn record_action_id(&mut self, action_id: &str) -> bool {
        if self.recent_action_ids.iter().any(|id| id == action_id) {
            return false;
        }
        self.recent_action_ids.push(action_id.to_string());
        if self.recent_action_ids.len() > 256 {
            let drain = self.recent_action_ids.len() - 256;
            self.recent_action_ids.drain(0..drain);
        }
        true
    }

    fn add_seat(&mut self, name: String, role: HouseRole, now: u64, playing: bool) -> Seat {
        let seat = Seat {
            id: format!("seat_{}", random_token_hex(6)),
            name,
            role,
            session_token: random_token_hex(16),
            device_generation: 1,
            active: true,
            joined_at_ms: now,
        };
        self.seats.push(seat.clone());
        // A late arrival can visit on video without changing anyone's hand.
        if playing && role.can_play() && self.has_open_seat() {
            self.playing_seat_ids.push(seat.id.clone());
        }
        seat
    }

    /// Export a self-contained portable `.fchhouse` bundle with SHA-256 integrity
    /// check so a family can back up, restore on a replacement computer, move
    /// between $20 desktop and $20/mo hosting, or leave the house to their kids.
    pub fn export_bundle(&self, strip_ephemeral_invites: bool) -> Result<ExportBundle, HouseError> {
        let mut copy = self.clone();
        if strip_ephemeral_invites {
            copy.invites.clear();
            copy.pending_admissions.clear();
        }
        let payload =
            serde_json::to_string(&copy).map_err(|e| HouseError::InvalidBundle(e.to_string()))?;
        let checksum = sha256_hex(payload.as_bytes());
        Ok(ExportBundle {
            format: "family-card-house-bundle-v1".to_string(),
            exported_at_ms: now_epoch_ms(),
            sha256: checksum,
            house: copy,
        })
    }

    pub fn import_bundle(bundle: ExportBundle) -> Result<Self, HouseError> {
        if bundle.format != "family-card-house-bundle-v1" {
            return Err(HouseError::InvalidBundle(format!(
                "unsupported bundle format: {}",
                bundle.format
            )));
        }
        let payload = serde_json::to_string(&bundle.house)
            .map_err(|e| HouseError::InvalidBundle(e.to_string()))?;
        let expected = sha256_hex(payload.as_bytes());
        if !constant_time_eq(&expected, &bundle.sha256) {
            return Err(HouseError::InvalidBundle(
                "SHA-256 checksum mismatch (bundle may be corrupted)".to_string(),
            ));
        }
        if bundle.house.seats.is_empty() {
            return Err(HouseError::InvalidBundle(
                "bundle has no seats".to_string(),
            ));
        }
        let mut house = bundle.house;
        // Deduplicate seat IDs defensively.
        let mut seen = HashSet::new();
        house.seats.retain(|s| seen.insert(s.id.clone()));
        if house.game_id.is_some() && house.invites.iter().all(|i| i.revoked) {
            house.reset_all_invites();
        }
        Ok(house)
    }

    /// Public-safe summary of seats (strips every private session_token).
    pub fn public_seats(&self) -> Vec<PublicSeat> {
        self.seats
            .iter()
            .filter(|s| s.active)
            .map(|s| PublicSeat {
                id: s.id.clone(),
                name: s.name.clone(),
                role: s.role,
            })
            .collect()
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PublicSeat {
    pub id: SeatId,
    pub name: String,
    pub role: HouseRole,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "outcome", rename_all = "snake_case")]
pub enum JoinOutcome {
    Seated(Seat),
    Pending(AdmissionRequest),
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ExportBundle {
    pub format: String,
    pub exported_at_ms: u64,
    pub sha256: String,
    pub house: House,
}

/// Atomic local file persistence for a House (writes `.tmp` then renames).
#[derive(Clone, Debug)]
pub struct HouseStore {
    path: PathBuf,
}

impl HouseStore {
    pub fn new(path: impl Into<PathBuf>) -> Self {
        Self { path: path.into() }
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    pub fn load_or_create(
        &self,
        default_house_name: &str,
        default_host_name: &str,
    ) -> Result<House, HouseError> {
        if self.path.exists() {
            let raw = fs::read_to_string(&self.path).map_err(|e| HouseError::Io(e.to_string()))?;
            let house: House =
                serde_json::from_str(&raw).map_err(|e| HouseError::InvalidBundle(e.to_string()))?;
            Ok(house)
        } else {
            let house = House::new(default_house_name, default_host_name);
            self.save(&house)?;
            Ok(house)
        }
    }

    pub fn save(&self, house: &House) -> Result<(), HouseError> {
        if let Some(parent) = self.path.parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent).map_err(|e| HouseError::Io(e.to_string()))?;
            }
        }
        let tmp = self.path.with_extension("fchhouse.tmp");
        let bytes =
            serde_json::to_vec_pretty(house).map_err(|e| HouseError::Io(e.to_string()))?;
        fs::write(&tmp, bytes).map_err(|e| HouseError::Io(e.to_string()))?;
        fs::rename(&tmp, &self.path).map_err(|e| HouseError::Io(e.to_string()))?;
        Ok(())
    }
}

/// Maximum safe Unicode codepoints accepted for a player display name (for ultra-narrow glyphs like `i`/`l`).
pub const MAX_PLAYER_NAME_LEN: usize = 24;
/// Canonical Tier 1 -> Tier 2 threshold in ems (`72px / 16px = 4.50em`).
pub const PLAYER_NAME_TIER1_MAX_EM: f64 = 4.50;
/// Canonical UI static-width ceiling in ems at Tier 2 (`72px / 12px = 6.00em`).
pub const PLAYER_NAME_MAX_EM: f64 = 6.00;
/// Cross-OS backend width ceiling (small +0.35em buffer for font kerning differences between SF Pro / Segoe UI / Roboto).
pub const PLAYER_NAME_BACKEND_MAX_EM: f64 = 6.35;

/// Empirically calibrated 600-weight proportional advance (in ems) matching Web/iOS SF Pro & Segoe UI.
pub fn player_name_char_em(c: char) -> f64 {
    match c {
        ' ' => 0.246,
        '!' => 0.322,
        '\'' | '\u{2019}' | '.' => 0.311,
        '-' => 0.460,
        '&' => 0.714,
        '_' => 0.593,
        '0' => 0.647, '1' => 0.476, '2' => 0.610, '3' => 0.635, '4' => 0.653,
        '5' => 0.629, '6' => 0.648, '7' => 0.573, '8' => 0.656, '9' => 0.648,
        'A' => 0.693, 'B' => 0.662, 'C' => 0.713, 'D' => 0.721, 'E' => 0.594, 'F' => 0.569, 'G' => 0.736,
        'H' => 0.750, 'I' => 0.282, 'J' => 0.561, 'K' => 0.673, 'L' => 0.566, 'M' => 0.876, 'N' => 0.740,
        'O' => 0.762, 'P' => 0.641, 'Q' => 0.762, 'R' => 0.661, 'S' => 0.643, 'T' => 0.632, 'U' => 0.733,
        'V' => 0.686, 'W' => 0.976, 'X' => 0.693, 'Y' => 0.671, 'Z' => 0.651,
        'a' => 0.558, 'b' => 0.620, 'c' => 0.559, 'd' => 0.620, 'e' => 0.571, 'f' => 0.373, 'g' => 0.614,
        'h' => 0.598, 'i' => 0.254, 'j' => 0.254, 'k' => 0.563, 'l' => 0.261, 'm' => 0.892, 'n' => 0.593,
        'o' => 0.590, 'p' => 0.615, 'q' => 0.615, 'r' => 0.397, 's' => 0.533, 't' => 0.376, 'u' => 0.593,
        'v' => 0.550, 'w' => 0.803, 'x' => 0.542, 'y' => 0.560, 'z' => 0.538,
        c if ('\u{0300}'..='\u{036f}').contains(&c) || c == '\u{fe0f}' || c == '\u{200d}' => 0.0,
        c if (c as u32) >= 0x2e80 => 1.0,
        c if c.is_uppercase() => 0.680,
        _ => 0.580,
    }
}

pub fn player_name_em_width(s: &str) -> f64 {
    s.chars().map(player_name_char_em).sum()
}

pub fn sanitize_player_name(raw: &str) -> String {
    let mut normalized = String::new();
    let mut prev_space = false;
    for c in raw.chars() {
        if c.is_control() {
            if matches!(c, '\r' | '\n' | '\t') && !normalized.is_empty() && !prev_space {
                normalized.push(' ');
                prev_space = true;
            }
            continue;
        }
        if c.is_whitespace() {
            if normalized.is_empty() || prev_space {
                continue;
            }
            normalized.push(' ');
            prev_space = true;
        } else {
            normalized.push(c);
            prev_space = false;
        }
    }
    let mut out = String::new();
    let mut width = 0.0;
    let mut count = 0usize;
    for c in normalized.trim().chars() {
        let w = player_name_char_em(c);
        if count + 1 > MAX_PLAYER_NAME_LEN || width + w > PLAYER_NAME_BACKEND_MAX_EM + 1e-6 {
            break;
        }
        out.push(c);
        width += w;
        count += 1;
    }
    out.trim_end().to_string()
}

fn sanitize_name(raw: &str) -> String {
    let clean = sanitize_player_name(raw);
    if clean.is_empty() {
        return "Guest".to_string();
    }
    clean
}

pub fn sha256_hex(data: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(data);
    hex::encode(hasher.finalize())
}

pub fn constant_time_eq(a: &str, b: &str) -> bool {
    let ab = a.as_bytes();
    let bb = b.as_bytes();
    let len = ab.len().max(bb.len());
    let mut diff = ab.len() ^ bb.len();
    for i in 0..len {
        let x = ab.get(i).copied().unwrap_or(0);
        let y = bb.get(i).copied().unwrap_or(0);
        diff |= (x ^ y) as usize;
    }
    diff == 0
}

#[cfg(test)]
mod tests {
    use super::*;

    fn open(house: &mut House, game: GameKind) -> String {
        let by = house.host_seat().unwrap().id.clone();
        house
            .open_game(
                &by,
                InvitationPlan {
                    game,
                    expected_players: None,
                    title: None,
                },
            )
            .unwrap();
        house.game_id.clone().unwrap()
    }

    fn join(house: &mut House, name: &str) -> Seat {
        let code = house.invites.last().unwrap().code.clone();
        let JoinOutcome::Seated(seat) = house.join_with_invite(&code, name, true).unwrap() else {
            panic!("expected an open invitation");
        };
        seat
    }

    #[test]
    fn people_can_stay_on_the_call_without_being_dealt_into_the_next_game() {
        let mut house = House::new("Sunday", "Host");
        assert!(house.game_id.is_none());
        assert!(house.invites.is_empty());
        let pitch = open(&mut house, GameKind::Pitch);
        let code = house.invites[0].code.clone();
        let host = house.host_seat().unwrap().id.clone();
        let guests = ["May", "Frank", "Jo", "Sam"].map(|name| join(&mut house, name));
        let everyone = house.playing_seat_ids.clone();
        assert_eq!(everyone.len(), 5);
        assert_eq!(open(&mut house, GameKind::Pitch), pitch);
        assert_eq!(house.invites[0].code, code);
        assert_eq!(house.playing_seat_ids, everyone);
        let tiles = open(&mut house, GameKind::Tiles);
        assert_ne!(tiles, pitch);
        assert_eq!(house.playing_seat_ids, [host.clone()]);
        assert!(house.join_with_invite(&code, "Late", true).is_err());
        assert!(house.set_playing(&guests[0].id, &pitch, true).is_err());
        assert!(house.end_game(&pitch).is_err());
        assert!(
            house
                .deal_seats(&pitch, GameKind::Tiles, None, &everyone)
                .is_err()
        );
        assert!(
            house
                .deal_seats(&tiles, GameKind::Pitch, None, &everyone)
                .is_err()
        );
        let sam = &guests[3];
        house.set_playing(&sam.id, &tiles, true).unwrap();
        house.set_playing(&sam.id, &tiles, true).unwrap();
        assert_eq!(house.playing_seat_ids, [host.clone(), sam.id.clone()]);
        for bad in [
            vec![host.clone(), guests[0].id.clone()],
            vec![host.clone(), host.clone()],
            vec![host.clone(), sam.id.clone(), guests[0].id.clone()],
        ] {
            assert!(
                house
                    .deal_seats(&tiles, GameKind::Tiles, Some(bad), &everyone)
                    .is_err()
            );
        }
        let mut reopened = House::import_bundle(house.export_bundle(false).unwrap()).unwrap();
        assert_eq!(
            reopened
                .deal_seats(&tiles, GameKind::Tiles, None, &everyone)
                .unwrap(),
            [host.clone(), sam.id.clone()]
        );
        reopened.set_playing(&host, &tiles, false).unwrap();
        assert_eq!(reopened.playing_seat_ids, [sam.id.clone()]);
        reopened.end_game(&tiles).unwrap();
        assert!(reopened.playing_seat_ids.is_empty());
        assert!(reopened.invites.is_empty());
        assert_eq!(reopened.default_game, GameKind::Tiles);
        for guest in guests {
            assert_eq!(reopened.seat_by_token(&guest.session_token), Some(&guest));
        }
        assert_ne!(open(&mut reopened, GameKind::Tiles), tiles);
        assert_eq!(reopened.playing_seat_ids, [host]);
    }

    #[test]
    fn full_tables_visitors_and_disconnected_players_have_distinct_seats() {
        let mut house = House::new("Sunday", "Host");
        let game = open(&mut house, GameKind::Bridge);
        let participants = ["May", "Frank", "Jo"].map(|name| join(&mut house, name));
        let visitor = join(&mut house, "Sam");
        assert!(!house.playing_seat_ids.contains(&visitor.id));
        assert!(house.set_playing(&visitor.id, &game, true).is_err());
        let mut online = house.playing_seat_ids.clone();
        let disconnected = online.pop().unwrap();
        online.push(visitor.id.clone());
        assert!(
            house
                .deal_seats(
                    &game,
                    GameKind::Bridge,
                    Some(house.playing_seat_ids.clone()),
                    &online
                )
                .is_err()
        );
        assert!(house.playing_seat_ids.contains(&disconnected));
        online.push(disconnected);
        assert_eq!(
            house
                .deal_seats(&game, GameKind::Bridge, None, &online)
                .unwrap(),
            house.playing_seat_ids
        );
        house
            .set_playing(&participants[1].id, &game, false)
            .unwrap();
        house.set_playing(&visitor.id, &game, true).unwrap();
        house.kick_seat(&visitor.id).unwrap();
        assert!(!house.playing_seat_ids.contains(&visitor.id));
    }

    #[test]
    fn an_opening_while_a_visitor_waits_does_not_change_their_choice() {
        let mut house = House::new("Sunday", "Host");
        let game = open(&mut house, GameKind::Bridge);
        join(&mut house, "May");
        join(&mut house, "Jo");
        let sam = join(&mut house, "Sam");
        let code = house.invites[0].code.clone();
        house.set_admission_required(true);
        assert!(!house.has_open_seat());
        let JoinOutcome::Pending(visitor) = house.join_with_invite(&code, "Frank", true).unwrap()
        else {
            panic!("expected a knock")
        };
        house.set_playing(&sam.id, &game, false).unwrap();
        let JoinOutcome::Pending(call_only) = house.join_with_invite(&code, "Jean", false).unwrap()
        else {
            panic!("expected a knock")
        };
        let mut reopened = House::import_bundle(house.export_bundle(false).unwrap()).unwrap();
        for request in [visitor, call_only] {
            let guest = reopened.admit_guest(&request.id).unwrap();
            assert!(!reopened.playing_seat_ids.contains(&guest.id));
        }
        assert!(reopened.has_open_seat());
    }

    #[test]
    fn outstanding_requests_cannot_follow_the_house_to_another_game() {
        let mut house = House::new("Sunday", "Host");
        house.set_admission_required(true);
        let id = open(&mut house, GameKind::Pitch);
        let knock = |house: &mut House| {
            let code = house.invites[0].code.clone();
            let JoinOutcome::Pending(req) = house.join_with_invite(&code, "Sam", true).unwrap()
            else {
                panic!("expected a pending request");
            };
            req
        };
        let first = knock(&mut house);
        house.reset_all_invites();
        assert_eq!(house.game_id.as_deref(), Some(id.as_str()));
        assert!(house.admit_guest(&first.id).is_err());
        let second = knock(&mut house);
        house.end_game(&id).unwrap();
        open(&mut house, GameKind::Pitch);
        assert!(house.admit_guest(&second.id).is_err());
        let third = knock(&mut house);
        let seat = house.admit_guest(&third.id).unwrap();
        assert!(house.playing_seat_ids.contains(&seat.id));
    }

    #[test]
    fn older_score_sheets_keep_their_checksum_without_guessing_a_winner() {
        let previous = r#"{"id":"old","game":"pitch","started_at_ms":1,"finished_at_ms":2,"participants":["Jo","May"],"scores":{"a":64,"b":52},"summary":"hand_over"}"#;
        let record: MatchRecord = serde_json::from_str(previous).unwrap();
        assert!(record.results.is_empty());
        assert_eq!(serde_json::to_string(&record).unwrap(), previous);
    }

    #[test]
    fn invite_admission_revocation_and_hand_down_work() {
        let mut house = House::new("Sunday House", "Grandpa");
        open(&mut house, GameKind::Pitch);
        let invite = house.create_invite("Guarded", true, None, Some(2));
        let JoinOutcome::Pending(req) = house.join_with_invite(&invite.code, "Sam", true).unwrap()
        else {
            panic!("expected pending admission");
        };
        let sam = house.admit_guest(&req.id).unwrap();
        assert_eq!(sam.role, HouseRole::Player);
        assert!(!house.is_admin_token(&sam.session_token));

        // Revoking prevents new joins without erasing Sam's seat.
        assert!(house.revoke_invite(&invite.code));
        assert!(house.join_with_invite(&invite.code, "Late", true).is_err());
        assert!(house.seat_by_token(&sam.session_token).is_some());

        // Device takeover rotates token and invalidates old phone.
        let old_token = sam.session_token.clone();
        let rotated = house.take_over_seat(&sam.id).unwrap();
        assert!(house.seat_by_token(&old_token).is_none());
        assert!(house.seat_by_token(&rotated.session_token).is_some());

        // Portable bundle round-trip + tamper rejection.
        let mut bundle = house.export_bundle(true).unwrap();
        let restored = House::import_bundle(bundle.clone()).unwrap();
        assert_eq!(restored.name, "Sunday House");
        assert_eq!(restored.seats.len(), 2);

        bundle.house.name = "Tampered".to_string();
        assert!(House::import_bundle(bundle).is_err());

        // Hand down host ownership to Sam.
        house.hand_down_host(&sam.id).unwrap();
        assert_eq!(house.host_seat().unwrap().id, sam.id);
    }

    #[test]
    fn player_names_enforce_proportional_rendered_width_limit() {
        assert_eq!(sanitize_player_name("  Grandpa  "), "Grandpa");
        assert_eq!(sanitize_player_name("Uncle Bill"), "Uncle Bill");
        assert_eq!(sanitize_player_name("Uncle Bob"), "Uncle Bob");
        assert_eq!(sanitize_player_name("Christopher"), "Christopher");
        assert_eq!(sanitize_player_name("Bredenstein"), "Bredenstein");
        assert_eq!(sanitize_player_name("Jo\nLee\t!"), "Jo Lee !");
        // Proportional width: wide W stops far earlier than narrow i
        let w_cap = sanitize_player_name("WWWWWWWWWWWW");
        let i_cap = sanitize_player_name("iiiiiiiiiiiiiiii");
        assert!(w_cap.chars().count() < i_cap.chars().count());
        assert_eq!(w_cap, "WWWWWW");
        // Grandma Margaret is trimmed by rendered width (shorter than 16 chars)
        let gm = sanitize_player_name("Grandma Margaret Rose");
        assert!(gm.chars().count() < 16, "got {gm}");
        assert!(player_name_em_width(&gm) <= PLAYER_NAME_BACKEND_MAX_EM + 1e-6);

        let mut house = House::new("Sunday House", "Grandfather Bartholomew");
        assert!(player_name_em_width(&house.host_seat().unwrap().name) <= PLAYER_NAME_BACKEND_MAX_EM + 1e-6);
        open(&mut house, GameKind::Pitch);
        let code = house.create_invite("Open", false, None, None).code;
        let JoinOutcome::Seated(seat) = house
            .join_with_invite(&code, "Auntie Elizabeth Montgomery", true)
            .unwrap()
        else {
            panic!("expected seated guest");
        };
        assert!(seat.name.chars().count() < 16, "got {}", seat.name);
        assert!(player_name_em_width(&seat.name) <= PLAYER_NAME_BACKEND_MAX_EM + 1e-6);
    }

    #[test]
    fn door_knock_admits_without_open_game_and_cohost_can_open_games() {
        let mut house = House::new("Sunday House", "Alex");
        assert!(house.game_id.is_none());

        let knock = house.knock_at_door("Grandma", false);
        assert_eq!(knock.invite_code, DOOR_KNOCK_INVITE_CODE);
        assert!(house.waiting_at_door(&knock, now_epoch_ms()));

        // Admitting works with no game open yet.
        let grandma = house.admit_guest(&knock.id).unwrap();
        assert_eq!(grandma.name, "Grandma");
        assert_eq!(grandma.role, HouseRole::Player);
        assert!(!house.is_admin_token(&grandma.session_token));

        // Promote Grandma to Co-host: she can now open games.
        house.set_role(&grandma.id, HouseRole::CoHost).unwrap();
        assert!(house.is_admin_token(&grandma.session_token));
        house
            .open_game(
                &grandma.id,
                InvitationPlan {
                    game: GameKind::Tiles,
                    expected_players: Some(2),
                    title: None,
                },
            )
            .unwrap();
        assert!(house.game_id.is_some());

        // Door knocks persist across ending a game.
        let late_knock = house.knock_at_door("Sarah", false);
        let game_id = house.game_id.clone().unwrap();
        house.end_game(&game_id).unwrap();
        assert!(house.waiting_at_door(&late_knock, now_epoch_ms()));
        let sarah = house.admit_guest(&late_knock.id).unwrap();
        assert_eq!(sarah.name, "Sarah");

        // Demote back to regular Player and rename house.
        house.set_role(&grandma.id, HouseRole::Player).unwrap();
        assert!(!house.is_admin_token(&grandma.session_token));
        assert_eq!(house.rename("Miller House").unwrap(), "Miller House");
        assert_eq!(house.name, "Miller House");
        assert!(house.rename("   ").is_err());
    }
}
