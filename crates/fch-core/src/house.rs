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

/// The guests a host expects are not reserved seats. The deal follows the people present.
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
    }

    pub const SCHEMA_VERSION: u32 = 1;

    pub fn new(name: impl Into<String>, host_name: impl Into<String>) -> Self {
        let now = now_epoch_ms();
        let house_id = format!("fch_{}", random_token_hex(12));
        let host_seat_id = format!("seat_{}", random_token_hex(6));
        let host_token = random_token_hex(16);
        let host_admin_token = random_token_hex(24);
        let relay_auth = random_token_hex(24);

        let host_seat = Seat {
            id: host_seat_id,
            name: host_name.into(),
            role: HouseRole::Host,
            session_token: host_token,
            device_generation: 1,
            active: true,
            joined_at_ms: now,
        };

        let mut house = Self {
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
        };
        house.create_invite("Family invite", false, None, None);
        house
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
        for inv in &mut self.invites {
            inv.revoked = true;
        }
        self.create_invite("Fresh family invite", false, None, None)
    }

    /// Join via an invite code (MUST be called from an explicit user POST,
    /// never a link-preview GET crawler).
    pub fn join_with_invite(
        &mut self,
        code: &str,
        guest_name: impl Into<String>,
    ) -> Result<JoinOutcome, HouseError> {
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

        if require_admission {
            let req = AdmissionRequest {
                id: format!("adm_{}", random_token_hex(6)),
                invite_code: self.invites[idx].code.clone(),
                guest_name,
                claim_token: random_token_hex(16),
                status: AdmissionStatus::Pending,
                seat_id: None,
                created_at_ms: now,
            };
            self.pending_admissions.push(req.clone());
            self.updated_at_ms = now;
            return Ok(JoinOutcome::Pending(req));
        }

        self.invites[idx].uses += 1;
        let seat = self.add_or_reclaim_seat(guest_name, default_role, now);
        self.updated_at_ms = now;
        Ok(JoinOutcome::Seated(seat))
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
        let invite = self
            .invites
            .iter_mut()
            .find(|i| i.code == invite_code && i.is_usable(now))
            .ok_or(HouseError::InvalidInvite)?;
        invite.uses += 1;
        let role = match invite.default_role {
            HouseRole::Spectator => HouseRole::Spectator,
            _ => HouseRole::Player,
        };
        let seat = self.add_or_reclaim_seat(guest_name, role, now);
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
        request.status == AdmissionStatus::Pending
            && self.invites.iter().any(|i| {
                i.code == request.invite_code && i.is_usable(now)
            })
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
        self.updated_at_ms = now_epoch_ms();
        Ok(())
    }

    pub fn set_role(&mut self, seat_id: &str, role: HouseRole) -> Result<(), HouseError> {
        let seat = self
            .seats
            .iter_mut()
            .find(|s| s.id == seat_id)
            .ok_or(HouseError::SeatNotFound)?;
        if seat.role == HouseRole::Host && role != HouseRole::Host {
            return Err(HouseError::Unauthorized);
        }
        seat.role = role;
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

    fn add_or_reclaim_seat(&mut self, name: String, role: HouseRole, now: u64) -> Seat {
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
        if house.invites.iter().all(|i| i.revoked) {
            house.create_invite("Family invite", false, None, None);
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

fn sanitize_name(raw: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return "Guest".to_string();
    }
    trimmed.chars().take(32).collect()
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
        let invite = house.create_invite("Guarded", true, None, Some(2));
        let JoinOutcome::Pending(req) = house.join_with_invite(&invite.code, "Sam").unwrap() else {
            panic!("expected pending admission");
        };
        let sam = house.admit_guest(&req.id).unwrap();
        assert_eq!(sam.role, HouseRole::Player);
        assert!(!house.is_admin_token(&sam.session_token));

        // Revoking prevents new joins without erasing Sam's seat.
        assert!(house.revoke_invite(&invite.code));
        assert!(house.join_with_invite(&invite.code, "Late").is_err());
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
}
