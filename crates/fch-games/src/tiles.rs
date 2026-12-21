//! Authoritative Tiles (crossword tile game) engine for Family Card House.
//!
//! Built around the family's exact table rules:
//! - Original 15x15 8-fold symmetric board layout and tuned 100-tile base bag
//!   (with optional progressive enhancement adding extra Q, Z, and X tiles).
//! - Zero live dictionary validation while placing or submitting tiles: any
//!   geometrically legal placement is accepted for challenge/lookup.
//! - By default (`auto_challenge_all_words: true`), every submitted move is
//!   automatically looked up against the offline public-domain ENABLE1 word
//!   list (plus a small documented modern short-word supplement and optional
//!   house words), and the full lookup result is shown to ALL players.
//! - An invalid word returns all placed tiles to the player's rack, awards 0
//!   points, and passes the turn to the next player.
//! - Manual challenge mode (`auto_challenge_all_words: false`) supports free
//!   challenges (`free_challenges: true`) with atomic rollback on invalid words.

use fch_core::{ActionError, ActionResult, GameEngine, GameKind, SeatId, SeatView, Tile, TileId};
use flate2::read::GzDecoder;
use rand::seq::SliceRandom;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::io::{BufRead, BufReader};
use std::sync::OnceLock;

pub const BOARD_SIZE: usize = 15;
pub const CENTER_COORD: usize = 7;
pub const MAX_CONSECUTIVE_PASSES: u8 = 6;

static ENABLE1_GZ: &[u8] = include_bytes!("../data/enable1.txt.gz");

/// Standard modern English short crossword words adopted after 1997 ENABLE1
/// (especially `qi`/`qis`/`za`/`zas` for high-value Q/Z tile play).
const MODERN_CROSSWORD_SUPPLEMENT: &[&str] = &[
    "da", "ew", "fe", "gi", "ki", "ok", "po", "qi", "qis", "te", "za", "zas", "ze", "zen", "zizz",
];

static DICTIONARY: OnceLock<HashSet<String>> = OnceLock::new();

pub fn dictionary() -> &'static HashSet<String> {
    DICTIONARY.get_or_init(|| {
        let decoder = GzDecoder::new(ENABLE1_GZ);
        let reader = BufReader::new(decoder);
        let mut set = HashSet::with_capacity(175_000);
        for line in reader.lines() {
            if let Ok(raw) = line {
                let word = raw.trim();
                if !word.is_empty() && word.bytes().all(|b| b.is_ascii_lowercase()) {
                    set.insert(word.to_string());
                }
            }
        }
        for &extra in MODERN_CROSSWORD_SUPPLEMENT {
            set.insert(extra.to_string());
        }
        set
    })
}

pub fn dictionary_word_count() -> usize {
    dictionary().len()
}

pub fn is_valid_word(word: &str, custom_house_words: &[String]) -> bool {
    let norm = word.trim().to_ascii_lowercase();
    if norm.len() < 2 || !norm.bytes().all(|b| b.is_ascii_lowercase()) {
        return false;
    }
    if dictionary().contains(&norm) {
        return true;
    }
    custom_house_words
        .iter()
        .any(|w| w.trim().eq_ignore_ascii_case(&norm))
}

/// Family-safe filter for AI bot vocabularies (human dictionary lookups remain governed by
/// `is_valid_word`). Blocks slurs, explicit profanity, and crude sexual/scatological terms
/// from ever being played by solo computer opponents on a family board.
const BOT_BLOCKED_EXACT: &[&str] = &[
    "anal", "anus", "arse", "arsed", "arses", "ass", "asses", "bitch", "bitchy", "boob", "boobs",
    "booby", "boner", "chink", "chinks", "clit", "clits", "cock", "cocks", "cocky", "coon",
    "coons", "crap", "craps", "cunt", "cunts", "damn", "damns", "dago", "dagos", "dick", "dicks",
    "dicky", "dike", "dikes", "dildo", "dyke", "dykes", "fag", "fags", "faggy", "fagot", "fanny",
    "fart", "farts", "farty", "fuck", "fucks", "fucked", "fucker", "gook", "gooks", "hell",
    "hells", "homo", "homos", "horny", "jap", "japs", "jism", "jizz", "kike", "kikes", "kinky",
    "kraut", "lez", "lezzy", "mick", "micks", "milf", "minge", "muff", "muffs", "nazi", "nazis",
    "negro", "nigga", "nigger", "nooky", "orgy", "paki", "pakis", "penis", "pimp", "pimps",
    "piss", "pissed", "pissy", "poop", "poops", "porn", "porno", "porns", "prick", "pube",
    "pubes", "pubic", "pussy", "queer", "rape", "raped", "raper", "rapes", "rectal", "semen",
    "sex", "sexed", "sexes", "sexy", "shag", "shags", "shat", "shit", "shits", "shitty", "skank",
    "slag", "slags", "slut", "sluts", "smut", "smuts", "spaz", "sperm", "spic", "spick", "spics",
    "spik", "spiks", "spunk", "suck", "sucks", "tard", "tards", "teat", "teats", "tit", "tits",
    "titty", "turd", "turds", "twat", "twats", "vulva", "wank", "wanks", "wanky", "wetback",
    "whore", "wog", "wogs", "wop", "wops", "yid", "yids",
];

const BOT_BLOCKED_SUBSTRINGS: &[&str] = &[
    "nigger", "nigga", "faggot", "fuck", "cunt", "chink", "kike", "spick", "wetback", "bitch",
    "whore", "pussy", "dildo", "penis", "vagina", "clitor", "blowjob", "handjob", "asshole",
    "shit", "twat", "wank", "slut", "porn", "rape", "nazi",
];

pub fn is_family_safe_bot_word(word: &str) -> bool {
    let norm = word.trim().to_ascii_lowercase();
    if norm.len() < 2 || !norm.bytes().all(|b| b.is_ascii_lowercase()) {
        return false;
    }
    if BOT_BLOCKED_EXACT.contains(&norm.as_str()) {
        return false;
    }
    if BOT_BLOCKED_SUBSTRINGS.iter().any(|bad| norm.contains(bad)) {
        return false;
    }
    true
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BonusSquare {
    None,
    Start,
    Dl,
    Tl,
    Dw,
    Tw,
}

/// Original Family Card House 15x15 8-fold symmetric bonus layout.
///
/// Distinct from commercial boards: edge midpoints and inner-corner diamonds
/// `(1,1)` hold Triple Word (`Tw`), outer corners `(0,0)` hold Double Word
/// (`Dw`), and inner center-adjacent diagonals `(6,6)` hold Double Letter (`Dl`).
pub fn bonus_at(row: usize, col: usize) -> BonusSquare {
    if row >= BOARD_SIZE || col >= BOARD_SIZE {
        return BonusSquare::None;
    }
    let dr = (row as i32 - CENTER_COORD as i32).unsigned_abs();
    let dc = (col as i32 - CENTER_COORD as i32).unsigned_abs();
    let (a, b) = if dr <= dc { (dr, dc) } else { (dc, dr) };
    match (a, b) {
        (0, 0) => BonusSquare::Start,
        (0, 7) | (6, 6) => BonusSquare::Tw,
        (0, 4) | (3, 3) | (7, 7) => BonusSquare::Dw,
        (2, 5) | (5, 5) => BonusSquare::Tl,
        (1, 1) | (1, 4) | (2, 2) | (3, 7) => BonusSquare::Dl,
        _ => BonusSquare::None,
    }
}

/// Original Family Card House 100-tile base letter distribution and point values.
///
/// Sums to exactly 100 tiles (including 2 zero-point blanks), with 5 `S` and
/// 5 `U` tiles to keep games fluid when extra Q/Z/X tiles are enabled.
const BASE_TILE_DISTRIBUTION: &[(Option<char>, u8, u8)] = &[
    (Some('A'), 9, 1),
    (Some('B'), 2, 3),
    (Some('C'), 2, 3),
    (Some('D'), 4, 2),
    (Some('E'), 11, 1),
    (Some('F'), 2, 4),
    (Some('G'), 3, 2),
    (Some('H'), 2, 4),
    (Some('I'), 8, 1),
    (Some('J'), 1, 8),
    (Some('K'), 1, 5),
    (Some('L'), 4, 1),
    (Some('M'), 2, 3),
    (Some('N'), 6, 1),
    (Some('O'), 8, 1),
    (Some('P'), 2, 3),
    (Some('Q'), 1, 10),
    (Some('R'), 6, 1),
    (Some('S'), 5, 1),
    (Some('T'), 6, 1),
    (Some('U'), 5, 1),
    (Some('V'), 2, 4),
    (Some('W'), 2, 4),
    (Some('X'), 1, 8),
    (Some('Y'), 2, 4),
    (Some('Z'), 1, 10),
    (None, 2, 0),
];

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct TilesRules {
    /// Keep the verified count private while players keep their shared running tally.
    pub manual_count_aloud: bool,
    /// Automatically challenge and display dictionary lookup for every submitted move to all players.
    pub auto_challenge_all_words: bool,
    /// Failed challenges cost the challenger nothing.
    pub free_challenges: bool,
    /// Subtle progressive enhancement: adds +N Q, +N Z, and +N X tiles to the bag.
    pub extra_high_value_tiles: u8,
    /// Optional fine-grained extra Q count added on top of `extra_high_value_tiles`.
    pub extra_q: u8,
    /// Optional fine-grained extra Z count added on top of `extra_high_value_tiles`.
    pub extra_z: u8,
    /// Optional fine-grained extra X count added on top of `extra_high_value_tiles`.
    pub extra_x: u8,
    /// Family-approved custom words accepted in addition to ENABLE1.
    pub allow_custom_house_words: Vec<String>,
    /// Tiles held on each player's rack (default 7).
    pub rack_size: usize,
    /// Bonus points for playing a full rack in one turn (default 50).
    pub bingo_bonus: i32,
}

impl Default for TilesRules {
    fn default() -> Self {
        Self {
            manual_count_aloud: false,
            auto_challenge_all_words: true,
            free_challenges: true,
            extra_high_value_tiles: 0,
            extra_q: 0,
            extra_z: 0,
            extra_x: 0,
            allow_custom_house_words: Vec::new(),
            rack_size: 7,
            bingo_bonus: 50,
        }
    }
}

impl TilesRules {
    fn normalized(mut self) -> Result<Self, ActionError> {
        if self.rack_size == 0 || self.rack_size > 10 {
            return Err(ActionError::InvalidPayload(
                "rack_size must be between 1 and 10".into(),
            ));
        }
        if self.extra_high_value_tiles > 6
            || self.extra_q > 6
            || self.extra_z > 6
            || self.extra_x > 6
        {
            return Err(ActionError::InvalidPayload(
                "extra high-value tile counts must be 6 or fewer".into(),
            ));
        }
        self.allow_custom_house_words = self
            .allow_custom_house_words
            .into_iter()
            .map(|w| w.trim().to_ascii_lowercase())
            .filter(|w| w.len() >= 2 && w.bytes().all(|b| b.is_ascii_lowercase()))
            .collect();
        Ok(self)
    }

    pub fn total_extra_q(&self) -> u8 {
        self.extra_high_value_tiles.saturating_add(self.extra_q)
    }

    pub fn total_extra_z(&self) -> u8 {
        self.extra_high_value_tiles.saturating_add(self.extra_z)
    }

    pub fn total_extra_x(&self) -> u8 {
        self.extra_high_value_tiles.saturating_add(self.extra_x)
    }

    pub fn expected_total_tiles(&self) -> usize {
        100 + self.total_extra_q() as usize
            + self.total_extra_z() as usize
            + self.total_extra_x() as usize
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlacedTile {
    pub tile_id: TileId,
    pub letter: char,
    pub points: u8,
    pub is_blank: bool,
    pub placed_by: SeatId,
    pub move_number: u64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TilePlacementInput {
    pub tile_id: TileId,
    pub row: usize,
    pub col: usize,
    #[serde(default)]
    pub assigned_letter: Option<char>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct WordLookupResult {
    pub word: String,
    pub valid: bool,
    pub points: i32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ChallengeOutcome {
    ValidPlay,
    InvalidPlayReturned,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct LastChallengeLookup {
    pub move_number: u64,
    pub played_by: SeatId,
    pub challenged_by: Option<SeatId>,
    pub auto_challenged: bool,
    pub words: Vec<WordLookupResult>,
    pub total_points: i32,
    pub bingo_bonus: i32,
    pub outcome: ChallengeOutcome,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct DictionaryLookupEntry {
    pub requested_by: SeatId,
    pub word: String,
    pub valid: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
struct PendingPlacementRecord {
    row: usize,
    col: usize,
    original_tile: Tile,
    assigned_letter: char,
}

/// The submitted letters can still be seen on the table. The actual tiles,
/// including their IDs, have returned to the player's private rack.
#[derive(Clone, Debug, Serialize, Deserialize)]
struct ReturnedTile {
    row: usize,
    col: usize,
    letter: char,
    is_blank: bool,
}

impl From<&PendingPlacementRecord> for ReturnedTile {
    fn from(record: &PendingPlacementRecord) -> Self {
        Self {
            row: record.row,
            col: record.col,
            letter: record.assigned_letter,
            is_blank: record.original_tile.letter.is_none(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
struct PendingWordScore {
    word: String,
    points: i32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
struct PendingChallenge {
    move_number: u64,
    played_by: SeatId,
    placements: Vec<PendingPlacementRecord>,
    drawn_tile_ids: Vec<TileId>,
    words: Vec<PendingWordScore>,
    total_points: i32,
    bingo_bonus: i32,
    previous_consecutive_passes: u8,
    would_end_game: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
struct PendingChallengePublicView {
    move_number: u64,
    played_by: SeatId,
    words: Vec<PendingWordScore>,
    total_points: i32,
    bingo_bonus: i32,
    would_end_game: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct EndgameRackAdjustment {
    pub seat: SeatId,
    pub remaining_points: i32,
    pub score_delta: i32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TilesScoreEntry {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub written_total: Option<i32>,
    pub move_number: u64,
    pub seat: SeatId,
    pub words: Vec<String>,
    pub points: i32,
    pub cumulative_score: i32,
    pub cumulative_scores: BTreeMap<SeatId, i32>,
    #[serde(default)]
    pub is_endgame: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
enum TilesAction {
    RecordScore { move_number: u64, total: i32 },
    PlayTiles {
        placements: Vec<TilePlacementInput>,
    },
    Challenge,
    Accept,
    Exchange {
        tile_ids: Vec<TileId>,
    },
    Pass,
    LookupWord {
        word: String,
    },
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TilesEngine {
    version: u64,
    rules: TilesRules,
    seats: Vec<SeatId>,
    turn_index: usize,
    move_number: u64,
    board: Vec<Vec<Option<PlacedTile>>>,
    bag: Vec<Tile>,
    racks: BTreeMap<SeatId, Vec<Tile>>,
    scores: BTreeMap<SeatId, i32>,
    consecutive_passes: u8,
    pending_challenge: Option<PendingChallenge>,
    last_challenge_lookup: Option<LastChallengeLookup>,
    #[serde(default)]
    returned_tiles: Vec<ReturnedTile>,
    challenge_history: Vec<LastChallengeLookup>,
    last_dictionary_check: Option<DictionaryLookupEntry>,
    endgame_adjustments: Vec<EndgameRackAdjustment>,
    #[serde(default)]
    score_history: Vec<TilesScoreEntry>,
    skipped_seats: HashSet<SeatId>,
    finished: bool,
    last_summary: String,
}

pub fn default_rules() -> Value {
    serde_json::to_value(TilesRules::default()).expect("TilesRules serializes")
}

pub fn create(seats: Vec<SeatId>, rules: Value) -> Result<Box<dyn GameEngine>, ActionError> {
    let parsed_rules: TilesRules = serde_json::from_value(rules)
        .map_err(|e| ActionError::InvalidPayload(format!("invalid tiles rules: {e}")))?;
    let engine = TilesEngine::new(seats, parsed_rules)?;
    Ok(Box::new(engine))
}

pub fn restore(snapshot: Value) -> Result<Box<dyn GameEngine>, ActionError> {
    let engine: TilesEngine = serde_json::from_value(snapshot)
        .map_err(|e| ActionError::InvalidPayload(format!("invalid tiles snapshot: {e}")))?;
    engine.validate_integrity()?;
    Ok(Box::new(engine))
}

impl TilesEngine {
    pub fn new(seats: Vec<SeatId>, rules: TilesRules) -> Result<Self, ActionError> {
        let rules = rules.normalized()?;
        if seats.len() < 2 || seats.len() > 4 {
            return Err(ActionError::InvalidPayload(
                "Tiles supports 2 to 4 players".into(),
            ));
        }
        let unique: HashSet<&SeatId> = seats.iter().collect();
        if unique.len() != seats.len() {
            return Err(ActionError::InvalidPayload(
                "duplicate seat IDs are not allowed".into(),
            ));
        }

        // Prime dictionary once on game creation so first play has zero latency.
        let _ = dictionary();

        let mut bag = build_tile_bag(&rules);
        let mut rng = rand::rng();
        bag.shuffle(&mut rng);

        let mut racks = BTreeMap::new();
        let mut scores = BTreeMap::new();
        for seat in &seats {
            let mut rack = Vec::with_capacity(rules.rack_size);
            for _ in 0..rules.rack_size {
                if let Some(tile) = bag.pop() {
                    rack.push(tile);
                }
            }
            racks.insert(seat.clone(), rack);
            scores.insert(seat.clone(), 0);
        }

        let first_seat = seats[0].clone();
        Ok(Self {
            version: 1,
            rules,
            seats,
            turn_index: 0,
            move_number: 0,
            board: vec![vec![None; BOARD_SIZE]; BOARD_SIZE],
            bag,
            racks,
            scores,
            consecutive_passes: 0,
            pending_challenge: None,
            last_challenge_lookup: None,
            returned_tiles: Vec::new(),
            challenge_history: Vec::new(),
            last_dictionary_check: None,
            endgame_adjustments: Vec::new(),
            score_history: Vec::new(),
            skipped_seats: HashSet::new(),
            finished: false,
            last_summary: format!("Tiles ready. {first_seat} plays first across the center star."),
        })
    }

    pub fn validate_integrity(&self) -> Result<(), ActionError> {
        if self.board.len() != BOARD_SIZE || self.board.iter().any(|row| row.len() != BOARD_SIZE) {
            return Err(ActionError::InvalidPayload(
                "board dimensions must be 15x15".into(),
            ));
        }
        let expected = self.rules.expected_total_tiles();
        let mut seen = HashSet::with_capacity(expected);
        for t in &self.bag {
            if !seen.insert(t.id) {
                return Err(ActionError::InvalidPayload(format!(
                    "duplicate tile id {} in bag",
                    t.id
                )));
            }
        }
        for rack in self.racks.values() {
            for t in rack {
                if !seen.insert(t.id) {
                    return Err(ActionError::InvalidPayload(format!(
                        "duplicate tile id {} in rack",
                        t.id
                    )));
                }
            }
        }
        for row in &self.board {
            for tile in row.iter().flatten() {
                if !seen.insert(tile.tile_id) {
                    return Err(ActionError::InvalidPayload(format!(
                        "duplicate tile id {} on board",
                        tile.tile_id
                    )));
                }
            }
        }
        if seen.len() != expected {
            return Err(ActionError::InvalidPayload(format!(
                "tile conservation violated: found {}, expected {expected}",
                seen.len()
            )));
        }
        Ok(())
    }

    fn current_seat(&self) -> &SeatId {
        &self.seats[self.turn_index]
    }

    fn is_board_empty(&self) -> bool {
        self.board
            .iter()
            .all(|row| row.iter().all(|cell| cell.is_none()))
    }

    fn advance_turn(&mut self) {
        let n = self.seats.len();
        for _ in 0..n {
            self.turn_index = (self.turn_index + 1) % n;
            let candidate = self.seats[self.turn_index].clone();
            if self.skipped_seats.remove(&candidate) {
                continue;
            }
            break;
        }
    }

    fn begin_move(&mut self) {
        self.returned_tiles.clear();
        self.last_challenge_lookup = None;
        if let Some(pending) = self.pending_challenge.take() {
            if pending.would_end_game {
                self.finish_game(Some(&pending.played_by));
            }
        }
    }

    fn finish_game(&mut self, empty_rack_finisher: Option<&SeatId>) {
        self.finished = true;
        self.pending_challenge = None;
        self.endgame_adjustments.clear();

        let mut total_remaining_from_others = 0i32;
        let mut per_seat_rem = Vec::with_capacity(self.seats.len());
        for seat in &self.seats {
            let rem: i32 = self
                .racks
                .get(seat)
                .map(|r| r.iter().map(|t| t.points as i32).sum())
                .unwrap_or(0);
            per_seat_rem.push((seat.clone(), rem));
            if empty_rack_finisher != Some(seat) {
                total_remaining_from_others += rem;
            }
        }

        for (seat, rem) in per_seat_rem {
            let delta = if empty_rack_finisher == Some(&seat) {
                total_remaining_from_others
            } else {
                -rem
            };
            if let Some(score) = self.scores.get_mut(&seat) {
                *score += delta;
            }
            self.endgame_adjustments.push(EndgameRackAdjustment {
                seat: seat.clone(),
                remaining_points: rem,
                score_delta: delta,
            });
            if delta != 0 {
                let cum = self.scores.get(&seat).copied().unwrap_or(0);
                self.score_history.push(TilesScoreEntry {
                    written_total: None,
                    move_number: self.move_number,
                    seat,
                    words: vec![if delta > 0 { "Rack bonus".into() } else { "Left on rack".into() }],
                    points: delta,
                    cumulative_score: cum,
                    cumulative_scores: self.scores.clone(),
                    is_endgame: true,
                });
            }
        }

        let best = self.scores.values().copied().max().unwrap_or(0);
        let winners: Vec<&str> = self
            .seats
            .iter()
            .filter(|s| self.scores.get(*s).copied().unwrap_or(0) == best)
            .map(String::as_str)
            .collect();
        self.last_summary = if winners.len() == 1 {
            format!("Game over! {} wins with {best} points.", winners[0])
        } else {
            format!(
                "Game over! Tie between {} at {best} points.",
                winners.join(" & ")
            )
        };
    }

    fn handle_play_tiles(
        &mut self,
        seat: SeatId,
        placements: Vec<TilePlacementInput>,
    ) -> Result<ActionResult, ActionError> {
        if self.finished {
            return Err(ActionError::GameOver("Tiles match is already finished.".into()));
        }
        if let Some(pending) = &self.pending_challenge {
            if pending.would_end_game {
                return Err(ActionError::IllegalMove(
                    "The final move is open for challenge — call challenge or accept.".into(),
                ));
            }
        }
        if &seat != self.current_seat() {
            return Err(ActionError::NotYourTurn(format!(
                "It is {}'s turn.",
                self.current_seat()
            )));
        }

        // Validate geometry & rack ownership BEFORE locking in any prior pending challenge,
        // so an invalid payload leaves game state 100% untouched.
        let validated = self.validate_and_score_placements(&seat, &placements)?;

        self.begin_move();

        let next_move_number = self.move_number + 1;

        if self.rules.auto_challenge_all_words {
            let mut lookup_words = Vec::with_capacity(validated.words.len());
            let mut all_valid = true;
            for w in &validated.words {
                let valid = is_valid_word(&w.word, &self.rules.allow_custom_house_words);
                if !valid {
                    all_valid = false;
                }
                lookup_words.push(WordLookupResult {
                    word: w.word.clone(),
                    valid,
                    points: w.points,
                });
            }

            self.move_number = next_move_number;

            if !all_valid {
                // Wrong word: return all tiles to player's rack (they were never removed!),
                // award 0 points, show lookup to all players, and pass turn.
                let invalid_summary = lookup_words
                    .iter()
                    .filter(|w| !w.valid)
                    .map(|w| w.word.as_str())
                    .collect::<Vec<_>>()
                    .join(", ");
                let lookup = LastChallengeLookup {
                    move_number: self.move_number,
                    played_by: seat.clone(),
                    challenged_by: None,
                    auto_challenged: true,
                    words: lookup_words,
                    total_points: 0,
                    bingo_bonus: 0,
                    outcome: ChallengeOutcome::InvalidPlayReturned,
                };
                self.returned_tiles = validated.records.iter().map(ReturnedTile::from).collect();
                self.last_challenge_lookup = Some(lookup.clone());
                self.challenge_history.push(lookup);
                self.advance_turn();
                self.version += 1;
                self.last_summary = format!(
                    "{seat}'s play was not in the dictionary ({invalid_summary}). Tiles returned and turn passed to {}.",
                    self.current_seat()
                );
                return Ok(ActionResult {
                    version: self.version,
                    event: "play_rejected_dictionary".into(),
                    finished: false,
                    final_scores: None,
                });
            }

            // All formed words are valid: commit tiles, score, replenish rack.
            self.commit_tiles(&seat, &validated.records, self.move_number);
            let _drawn = self.replenish_rack(&seat);
            if let Some(score) = self.scores.get_mut(&seat) {
                *score += validated.total_points;
            }
            self.consecutive_passes = 0;

            let word_names: Vec<&str> = lookup_words.iter().map(|w| w.word.as_str()).collect();
            let cum_after = self.scores.get(&seat).copied().unwrap_or(0);
            self.score_history.push(TilesScoreEntry {
                written_total: None,
                move_number: self.move_number,
                seat: seat.clone(),
                words: word_names.iter().map(|w| (*w).to_string()).collect(),
                points: validated.total_points,
                cumulative_score: cum_after,
                cumulative_scores: self.scores.clone(),
                is_endgame: false,
            });
            let lookup = LastChallengeLookup {
                move_number: self.move_number,
                played_by: seat.clone(),
                challenged_by: None,
                auto_challenged: true,
                words: lookup_words.clone(),
                total_points: validated.total_points,
                bingo_bonus: validated.bingo_bonus,
                outcome: ChallengeOutcome::ValidPlay,
            };
            self.last_challenge_lookup = Some(lookup.clone());
            self.challenge_history.push(lookup);

            let rack_empty = self.racks.get(&seat).is_none_or(Vec::is_empty);
            if rack_empty && self.bag.is_empty() {
                self.finish_game(Some(&seat));
            } else {
                self.advance_turn();
                self.last_summary = if self.rules.manual_count_aloud {
                    format!("{seat} played {}.", word_names.join(", "))
                } else {
                    format!("{seat} played {} for {} points.", word_names.join(", "), validated.total_points)
                };
            }

            self.version += 1;
            return Ok(ActionResult {
                version: self.version,
                event: "tiles_played".into(),
                finished: self.finished,
                final_scores: self.finished.then(|| self.scores.clone()),
            });
        }

        // Manual challenge mode (`auto_challenge_all_words == false`):
        // Place tiles, score, replenish rack, and hold PendingChallenge for free challenges!
        self.move_number = next_move_number;
        let prev_passes = self.consecutive_passes;
        self.commit_tiles(&seat, &validated.records, self.move_number);
        let drawn_tiles = self.replenish_rack(&seat);
        let drawn_tile_ids: Vec<TileId> = drawn_tiles.iter().map(|t| t.id).collect();
        if let Some(score) = self.scores.get_mut(&seat) {
            *score += validated.total_points;
        }
        self.consecutive_passes = 0;

        let rack_empty = self.racks.get(&seat).is_none_or(Vec::is_empty);
        let would_end_game = rack_empty && self.bag.is_empty();

        let word_names: Vec<String> = validated.words.iter().map(|w| w.word.clone()).collect();
        let cum_after = self.scores.get(&seat).copied().unwrap_or(0);
        self.score_history.push(TilesScoreEntry {
            written_total: None,
            move_number: self.move_number,
            seat: seat.clone(),
            words: word_names.clone(),
            points: validated.total_points,
            cumulative_score: cum_after,
            cumulative_scores: self.scores.clone(),
            is_endgame: false,
        });
        self.pending_challenge = Some(PendingChallenge {
            move_number: self.move_number,
            played_by: seat.clone(),
            placements: validated.records,
            drawn_tile_ids,
            words: validated.words,
            total_points: validated.total_points,
            bingo_bonus: validated.bingo_bonus,
            previous_consecutive_passes: prev_passes,
            would_end_game,
        });

        if !would_end_game {
            self.advance_turn();
        }
        self.version += 1;
        let played = word_names.join(", ");
        let count = if self.rules.manual_count_aloud {
            String::new()
        } else {
            format!(" for {} points", validated.total_points)
        };
        self.last_summary = if would_end_game {
            format!(
                "{seat} played out with {played}{count}. Opponents may challenge or accept to end the game."
            )
        } else {
            format!("{seat} played {played}{count} (open to challenge).")
        };

        Ok(ActionResult {
            version: self.version,
            event: "tiles_played_pending_challenge".into(),
            finished: false,
            final_scores: None,
        })
    }

    fn handle_challenge(&mut self, seat: SeatId) -> Result<ActionResult, ActionError> {
        if self.finished {
            return Err(ActionError::GameOver("Tiles match is already finished.".into()));
        }
        let Some(pending) = self.pending_challenge.take() else {
            return Err(ActionError::IllegalMove(
                "There is no pending play to challenge.".into(),
            ));
        };
        if pending.played_by == seat {
            self.pending_challenge = Some(pending);
            return Err(ActionError::IllegalMove(
                "You cannot challenge your own play.".into(),
            ));
        }

        let mut lookup_words = Vec::with_capacity(pending.words.len());
        let mut all_valid = true;
        for w in &pending.words {
            let valid = is_valid_word(&w.word, &self.rules.allow_custom_house_words);
            if !valid {
                all_valid = false;
            }
            lookup_words.push(WordLookupResult {
                word: w.word.clone(),
                valid,
                points: w.points,
            });
        }

        if !all_valid {
            // Roll back the invalid play cleanly with 100% tile conservation:
            // 1. Return drawn replacement tiles from played_by's rack back to the bag.
            let drawn_set: HashSet<TileId> = pending.drawn_tile_ids.iter().copied().collect();
            if let Some(rack) = self.racks.get_mut(&pending.played_by) {
                let mut i = 0;
                while i < rack.len() {
                    if drawn_set.contains(&rack[i].id) {
                        let returned = rack.remove(i);
                        self.bag.push(returned);
                    } else {
                        i += 1;
                    }
                }
            }
            let mut rng = rand::rng();
            self.bag.shuffle(&mut rng);

            // 2. Remove placed tiles from board and return original tiles (blanks reset) to rack.
            if let Some(rack) = self.racks.get_mut(&pending.played_by) {
                for rec in &pending.placements {
                    self.board[rec.row][rec.col] = None;
                    rack.push(rec.original_tile);
                }
            }

            // 3. Deduct the provisional score and remove the provisional score-pad entry.
            if let Some(score) = self.scores.get_mut(&pending.played_by) {
                *score -= pending.total_points;
            }
            if let Some(pos) = self
                .score_history
                .iter()
                .rposition(|e| !e.is_endgame && e.move_number == pending.move_number && e.seat == pending.played_by)
            {
                self.score_history.remove(pos);
            }
            self.consecutive_passes = pending.previous_consecutive_passes;

            // If this had been a final-move challenge, advance turn past played_by now
            // (for non-final plays, turn already advanced past played_by).
            if pending.would_end_game {
                self.advance_turn();
            }

            let invalid_summary = lookup_words
                .iter()
                .filter(|w| !w.valid)
                .map(|w| w.word.as_str())
                .collect::<Vec<_>>()
                .join(", ");
            let lookup = LastChallengeLookup {
                move_number: pending.move_number,
                played_by: pending.played_by.clone(),
                challenged_by: Some(seat.clone()),
                auto_challenged: false,
                words: lookup_words,
                total_points: 0,
                bingo_bonus: 0,
                outcome: ChallengeOutcome::InvalidPlayReturned,
            };
            self.returned_tiles = pending.placements.iter().map(ReturnedTile::from).collect();
            self.last_challenge_lookup = Some(lookup.clone());
            self.challenge_history.push(lookup);
            self.version += 1;
            self.last_summary = format!(
                "{seat} challenged {} — invalid word(s) ({invalid_summary}). Tiles returned and turn lost.",
                pending.played_by
            );
            return Ok(ActionResult {
                version: self.version,
                event: "challenge_succeeded".into(),
                finished: false,
                final_scores: None,
            });
        }

        // All words valid! Failed challenge costs nothing when `free_challenges` is true.
        if !self.rules.free_challenges {
            self.skipped_seats.insert(seat.clone());
            if self.current_seat() == &seat && !pending.would_end_game {
                self.skipped_seats.remove(&seat);
                self.advance_turn();
            }
        }

        let lookup = LastChallengeLookup {
            move_number: pending.move_number,
            played_by: pending.played_by.clone(),
            challenged_by: Some(seat.clone()),
            auto_challenged: false,
            words: lookup_words,
            total_points: pending.total_points,
            bingo_bonus: pending.bingo_bonus,
            outcome: ChallengeOutcome::ValidPlay,
        };
        self.last_challenge_lookup = Some(lookup.clone());
        self.challenge_history.push(lookup);

        if pending.would_end_game {
            self.finish_game(Some(&pending.played_by));
        } else {
            self.last_summary = if self.rules.free_challenges {
                format!(
                    "{seat}'s challenge showed all words valid — {}'s play stands (free challenge, no penalty).",
                    pending.played_by
                )
            } else {
                format!(
                    "{seat}'s challenge failed — {}'s play stands and {seat} forfeits a turn.",
                    pending.played_by
                )
            };
        }

        self.version += 1;
        Ok(ActionResult {
            version: self.version,
            event: "challenge_failed_play_stands".into(),
            finished: self.finished,
            final_scores: self.finished.then(|| self.scores.clone()),
        })
    }

    fn handle_accept(&mut self, seat: SeatId) -> Result<ActionResult, ActionError> {
        if self.finished {
            return Err(ActionError::GameOver("Tiles match is already finished.".into()));
        }
        let Some(pending) = self.pending_challenge.take() else {
            return Err(ActionError::IllegalMove(
                "There is no pending play to accept.".into(),
            ));
        };
        if pending.played_by == seat {
            self.pending_challenge = Some(pending);
            return Err(ActionError::IllegalMove(
                "You cannot accept your own play.".into(),
            ));
        }

        if pending.would_end_game {
            self.finish_game(Some(&pending.played_by));
        } else {
            self.last_summary = format!(
                "{seat} accepted {}'s play. It is {}'s turn.",
                pending.played_by,
                self.current_seat()
            );
        }

        self.version += 1;
        Ok(ActionResult {
            version: self.version,
            event: "play_accepted".into(),
            finished: self.finished,
            final_scores: self.finished.then(|| self.scores.clone()),
        })
    }

    fn handle_exchange(
        &mut self,
        seat: SeatId,
        tile_ids: Vec<TileId>,
    ) -> Result<ActionResult, ActionError> {
        if self.finished {
            return Err(ActionError::GameOver("Tiles match is already finished.".into()));
        }
        if let Some(pending) = &self.pending_challenge {
            if pending.would_end_game {
                return Err(ActionError::IllegalMove(
                    "The final move is open for challenge — call challenge or accept.".into(),
                ));
            }
        }
        if &seat != self.current_seat() {
            return Err(ActionError::NotYourTurn(format!(
                "It is {}'s turn.",
                self.current_seat()
            )));
        }
        if tile_ids.is_empty() {
            return Err(ActionError::InvalidPayload(
                "Select at least one tile to exchange.".into(),
            ));
        }
        let unique: HashSet<TileId> = tile_ids.iter().copied().collect();
        if unique.len() != tile_ids.len() {
            return Err(ActionError::InvalidPayload(
                "Duplicate tile IDs in exchange request.".into(),
            ));
        }
        let min_bag = self.rules.rack_size.max(7);
        if self.bag.len() < min_bag {
            return Err(ActionError::IllegalMove(format!(
                "Cannot exchange when fewer than {min_bag} tiles remain in the bag."
            )));
        }
        let rack = self
            .racks
            .get(&seat)
            .ok_or_else(|| ActionError::Unauthorized("Seat has no rack.".into()))?;
        for id in &tile_ids {
            if !rack.iter().any(|t| t.id == *id) {
                return Err(ActionError::IllegalMove(format!(
                    "Tile {id} is not on your rack."
                )));
            }
        }

        self.begin_move();

        // Remove chosen tiles from rack, draw replacements FIRST, then return exchanged tiles & shuffle.
        let mut returned = Vec::with_capacity(tile_ids.len());
        if let Some(rack_mut) = self.racks.get_mut(&seat) {
            for id in &tile_ids {
                if let Some(pos) = rack_mut.iter().position(|t| t.id == *id) {
                    returned.push(rack_mut.remove(pos));
                }
            }
            for _ in 0..returned.len() {
                if let Some(drawn) = self.bag.pop() {
                    rack_mut.push(drawn);
                }
            }
        }
        self.bag.extend(returned);
        let mut rng = rand::rng();
        self.bag.shuffle(&mut rng);

        self.move_number += 1;
        self.consecutive_passes = 0;
        let count = tile_ids.len();
        self.advance_turn();
        self.version += 1;
        self.last_summary = format!(
            "{seat} exchanged {count} tile{}.",
            if count == 1 { "" } else { "s" }
        );

        Ok(ActionResult {
            version: self.version,
            event: "tiles_exchanged".into(),
            finished: false,
            final_scores: None,
        })
    }

    fn handle_pass(&mut self, seat: SeatId) -> Result<ActionResult, ActionError> {
        if self.finished {
            return Err(ActionError::GameOver("Tiles match is already finished.".into()));
        }
        if let Some(pending) = &self.pending_challenge {
            if pending.would_end_game {
                return Err(ActionError::IllegalMove(
                    "The final move is open for challenge — call challenge or accept.".into(),
                ));
            }
        }
        if &seat != self.current_seat() {
            return Err(ActionError::NotYourTurn(format!(
                "It is {}'s turn.",
                self.current_seat()
            )));
        }

        self.begin_move();

        self.move_number += 1;
        self.consecutive_passes += 1;

        if self.consecutive_passes >= MAX_CONSECUTIVE_PASSES {
            self.finish_game(None);
        } else {
            self.advance_turn();
            self.last_summary = format!(
                "{seat} passed ({}/{} consecutive passes).",
                self.consecutive_passes, MAX_CONSECUTIVE_PASSES
            );
        }

        self.version += 1;
        Ok(ActionResult {
            version: self.version,
            event: "turn_passed".into(),
            finished: self.finished,
            final_scores: self.finished.then(|| self.scores.clone()),
        })
    }

    fn handle_lookup_word(
        &mut self,
        seat: SeatId,
        word: String,
    ) -> Result<ActionResult, ActionError> {
        if self.pending_challenge.is_some() {
            return Err(ActionError::IllegalMove(
                "Use the challenge action while a move is open to challenge.".into(),
            ));
        }
        let cleaned = word.trim().to_ascii_uppercase();
        if cleaned.len() < 2 || !cleaned.bytes().all(|b| b.is_ascii_uppercase()) {
            return Err(ActionError::InvalidPayload(
                "Lookup word must contain at least 2 ASCII letters.".into(),
            ));
        }
        let valid = is_valid_word(&cleaned, &self.rules.allow_custom_house_words);
        self.last_dictionary_check = Some(DictionaryLookupEntry {
            requested_by: seat.clone(),
            word: cleaned.clone(),
            valid,
        });
        self.version += 1;
        self.last_summary = format!(
            "{seat} checked \"{cleaned}\" in the shared dictionary: {}.",
            if valid { "valid word" } else { "not found" }
        );
        Ok(ActionResult {
            version: self.version,
            event: "word_looked_up".into(),
            finished: self.finished,
            final_scores: self.finished.then(|| self.scores.clone()),
        })
    }

    fn validate_and_score_placements(
        &self,
        seat: &SeatId,
        placements: &[TilePlacementInput],
    ) -> Result<ValidatedPlay, ActionError> {
        if placements.is_empty() {
            return Err(ActionError::InvalidPayload(
                "Place at least one tile.".into(),
            ));
        }
        let rack = self
            .racks
            .get(seat)
            .ok_or_else(|| ActionError::Unauthorized("Seat has no rack.".into()))?;

        let mut used_tile_ids = HashSet::with_capacity(placements.len());
        let mut new_cells: HashMap<(usize, usize), PendingPlacementRecord> =
            HashMap::with_capacity(placements.len());
        let mut records = Vec::with_capacity(placements.len());

        for p in placements {
            if p.row >= BOARD_SIZE || p.col >= BOARD_SIZE {
                return Err(ActionError::IllegalMove(format!(
                    "Placement ({}, {}) is outside the 15x15 board.",
                    p.row, p.col
                )));
            }
            if self.board[p.row][p.col].is_some() {
                return Err(ActionError::IllegalMove(format!(
                    "Square ({}, {}) is already occupied.",
                    p.row, p.col
                )));
            }
            if !used_tile_ids.insert(p.tile_id) {
                return Err(ActionError::InvalidPayload(format!(
                    "Tile {} listed more than once.",
                    p.tile_id
                )));
            }
            if new_cells.contains_key(&(p.row, p.col)) {
                return Err(ActionError::InvalidPayload(format!(
                    "Multiple tiles placed on square ({}, {}).",
                    p.row, p.col
                )));
            }
            let Some(&tile) = rack.iter().find(|t| t.id == p.tile_id) else {
                return Err(ActionError::IllegalMove(format!(
                    "Tile {} is not on your rack.",
                    p.tile_id
                )));
            };

            let assigned_letter = match tile.letter {
                None => {
                    let ch = p.assigned_letter.ok_or_else(|| {
                        ActionError::InvalidPayload(
                            "Blank tile must specify an assigned_letter (A-Z).".into(),
                        )
                    })?;
                    if !ch.is_ascii_alphabetic() {
                        return Err(ActionError::InvalidPayload(
                            "Blank tile assigned_letter must be an ASCII letter A-Z.".into(),
                        ));
                    }
                    ch.to_ascii_uppercase()
                }
                Some(letter) => {
                    let upper = letter.to_ascii_uppercase();
                    if let Some(ch) = p.assigned_letter {
                        if ch.to_ascii_uppercase() != upper {
                            return Err(ActionError::InvalidPayload(format!(
                                "Tile {} is fixed as '{upper}' and cannot be reassigned.",
                                tile.id
                            )));
                        }
                    }
                    upper
                }
            };

            let rec = PendingPlacementRecord {
                row: p.row,
                col: p.col,
                original_tile: tile,
                assigned_letter,
            };
            new_cells.insert((p.row, p.col), rec.clone());
            records.push(rec);
        }

        let first_move = self.is_board_empty();

        // Check single-row or single-column alignment and contiguity.
        let all_same_row = records.iter().all(|r| r.row == records[0].row);
        let all_same_col = records.iter().all(|r| r.col == records[0].col);
        if !all_same_row && !all_same_col {
            return Err(ActionError::IllegalMove(
                "All placed tiles must lie in a single row or a single column.".into(),
            ));
        }

        if first_move {
            if records.len() < 2 {
                return Err(ActionError::IllegalMove(
                    "The opening word must use at least 2 tiles across the center star.".into(),
                ));
            }
            if !new_cells.contains_key(&(CENTER_COORD, CENTER_COORD)) {
                return Err(ActionError::IllegalMove(
                    "The opening word must cover the center star (7, 7).".into(),
                ));
            }
        } else {
            let touches_existing = records.iter().any(|r| {
                let neighbors = [
                    r.row.checked_sub(1).map(|nr| (nr, r.col)),
                    (r.row + 1 < BOARD_SIZE).then_some((r.row + 1, r.col)),
                    r.col.checked_sub(1).map(|nc| (r.row, nc)),
                    (r.col + 1 < BOARD_SIZE).then_some((r.row, r.col + 1)),
                ];
                neighbors
                    .into_iter()
                    .flatten()
                    .any(|(nr, nc)| self.board[nr][nc].is_some())
            });
            if !touches_existing {
                return Err(ActionError::IllegalMove(
                    "New tiles must connect to at least one existing tile on the board.".into(),
                ));
            }
        }

        let is_occupied = |r: usize, c: usize| -> bool {
            new_cells.contains_key(&(r, c)) || self.board[r][c].is_some()
        };

        // Check contiguity along the placement line.
        if records.len() >= 2 {
            if all_same_row {
                let row = records[0].row;
                let min_c = records.iter().map(|r| r.col).min().unwrap();
                let max_c = records.iter().map(|r| r.col).max().unwrap();
                for col in min_c..=max_c {
                    if !is_occupied(row, col) {
                        return Err(ActionError::IllegalMove(
                            "Placed tiles must form a contiguous line without gaps.".into(),
                        ));
                    }
                }
            } else {
                let col = records[0].col;
                let min_r = records.iter().map(|r| r.row).min().unwrap();
                let max_r = records.iter().map(|r| r.row).max().unwrap();
                for row in min_r..=max_r {
                    if !is_occupied(row, col) {
                        return Err(ActionError::IllegalMove(
                            "Placed tiles must form a contiguous line without gaps.".into(),
                        ));
                    }
                }
            }
        }

        // Extract every formed word and compute exact scores (zero dictionary check here!).
        let score_line = |start_r: usize, start_c: usize, dr: isize, dc: isize| -> Option<PendingWordScore> {
            let mut r = start_r as isize;
            let mut c = start_c as isize;
            while r - dr >= 0
                && r - dr < BOARD_SIZE as isize
                && c - dc >= 0
                && c - dc < BOARD_SIZE as isize
                && is_occupied((r - dr) as usize, (c - dc) as usize)
            {
                r -= dr;
                c -= dc;
            }

            let mut letters = String::new();
            let mut sum = 0i32;
            let mut word_mult = 1i32;
            let mut len = 0usize;

            while r >= 0
                && r < BOARD_SIZE as isize
                && c >= 0
                && c < BOARD_SIZE as isize
                && is_occupied(r as usize, c as usize)
            {
                let ur = r as usize;
                let uc = c as usize;
                if let Some(rec) = new_cells.get(&(ur, uc)) {
                    letters.push(rec.assigned_letter);
                    let mut pts = rec.original_tile.points as i32;
                    match bonus_at(ur, uc) {
                        BonusSquare::Dl => pts *= 2,
                        BonusSquare::Tl => pts *= 3,
                        BonusSquare::Dw | BonusSquare::Start => word_mult *= 2,
                        BonusSquare::Tw => word_mult *= 3,
                        BonusSquare::None => {}
                    }
                    sum += pts;
                } else if let Some(existing) = &self.board[ur][uc] {
                    letters.push(existing.letter);
                    sum += existing.points as i32;
                }
                len += 1;
                r += dr;
                c += dc;
            }

            if len >= 2 {
                Some(PendingWordScore {
                    word: letters,
                    points: sum * word_mult,
                })
            } else {
                None
            }
        };

        let mut words = Vec::new();
        if records.len() == 1 {
            let r = records[0].row;
            let c = records[0].col;
            if let Some(w) = score_line(r, c, 0, 1) {
                words.push(w);
            }
            if let Some(w) = score_line(r, c, 1, 0) {
                words.push(w);
            }
        } else if all_same_row {
            if let Some(w) = score_line(records[0].row, records[0].col, 0, 1) {
                words.push(w);
            }
            let mut sorted_cols: Vec<(usize, usize)> =
                records.iter().map(|r| (r.row, r.col)).collect();
            sorted_cols.sort_by_key(|&(_, c)| c);
            for (r, c) in sorted_cols {
                if let Some(w) = score_line(r, c, 1, 0) {
                    words.push(w);
                }
            }
        } else {
            if let Some(w) = score_line(records[0].row, records[0].col, 1, 0) {
                words.push(w);
            }
            let mut sorted_rows: Vec<(usize, usize)> =
                records.iter().map(|r| (r.row, r.col)).collect();
            sorted_rows.sort_by_key(|&(r, _)| r);
            for (r, c) in sorted_rows {
                if let Some(w) = score_line(r, c, 0, 1) {
                    words.push(w);
                }
            }
        }

        if words.is_empty() {
            return Err(ActionError::IllegalMove(
                "Placement must form at least one word of length 2 or more.".into(),
            ));
        }

        let bingo_bonus = if records.len() >= self.rules.rack_size {
            self.rules.bingo_bonus
        } else {
            0
        };
        let total_points: i32 = words.iter().map(|w| w.points).sum::<i32>() + bingo_bonus;

        Ok(ValidatedPlay {
            records,
            words,
            bingo_bonus,
            total_points,
        })
    }

    fn commit_tiles(
        &mut self,
        seat: &SeatId,
        records: &[PendingPlacementRecord],
        move_number: u64,
    ) {
        if let Some(rack) = self.racks.get_mut(seat) {
            for rec in records {
                if let Some(pos) = rack.iter().position(|t| t.id == rec.original_tile.id) {
                    rack.remove(pos);
                }
                self.board[rec.row][rec.col] = Some(PlacedTile {
                    tile_id: rec.original_tile.id,
                    letter: rec.assigned_letter,
                    points: rec.original_tile.points,
                    is_blank: rec.original_tile.letter.is_none(),
                    placed_by: seat.clone(),
                    move_number,
                });
            }
        }
    }

    fn replenish_rack(&mut self, seat: &SeatId) -> Vec<Tile> {
        let mut drawn = Vec::new();
        if let Some(rack) = self.racks.get_mut(seat) {
            while rack.len() < self.rules.rack_size {
                if let Some(tile) = self.bag.pop() {
                    rack.push(tile);
                    drawn.push(tile);
                } else {
                    break;
                }
            }
        }
        drawn
    }
}

struct ValidatedPlay {
    records: Vec<PendingPlacementRecord>,
    words: Vec<PendingWordScore>,
    bingo_bonus: i32,
    total_points: i32,
}

fn build_tile_bag(rules: &TilesRules) -> Vec<Tile> {
    let mut bag = Vec::with_capacity(rules.expected_total_tiles());
    let mut next_id: TileId = 1;

    for &(letter, base_count, points) in BASE_TILE_DISTRIBUTION {
        let extra = match letter {
            Some('Q') => rules.total_extra_q(),
            Some('Z') => rules.total_extra_z(),
            Some('X') => rules.total_extra_x(),
            _ => 0,
        };
        let total_count = base_count.saturating_add(extra);
        for _ in 0..total_count {
            bag.push(Tile {
                id: next_id,
                letter,
                points,
            });
            next_id += 1;
        }
    }
    bag
}

impl GameEngine for TilesEngine {
    fn kind(&self) -> GameKind {
        GameKind::Tiles
    }

    fn version(&self) -> u64 {
        self.version
    }

    fn seats(&self) -> &[SeatId] {
        &self.seats
    }

    fn is_finished(&self) -> bool {
        self.finished
    }

    fn standings(&self) -> Vec<fch_core::engine::ScoringSide<'_>> {
        crate::individual_standings(&self.seats, &self.scores)
    }

    fn apply_action(
        &mut self,
        seat: SeatId,
        expected_version: Option<u64>,
        action: Value,
    ) -> Result<ActionResult, ActionError> {
        if let Some(expected) = expected_version {
            if expected != self.version {
                return Err(ActionError::StaleVersion(format!(
                    "expected version {expected}, current version is {}",
                    self.version
                )));
            }
        }
        if !self.seats.iter().any(|s| s == &seat) {
            return Err(ActionError::Unauthorized(format!(
                "seat {seat} is not seated in this Tiles game"
            )));
        }

        let parsed: TilesAction = serde_json::from_value(action)
            .map_err(|e| ActionError::InvalidPayload(format!("invalid tiles action: {e}")))?;

        match parsed {
            TilesAction::RecordScore { move_number, total } => {
                if !self.rules.manual_count_aloud || self.finished {
                    return Err(ActionError::IllegalMove("The score sheet is closed.".into()));
                }
                if !(0..=99999).contains(&total) {
                    return Err(ActionError::InvalidPayload("Enter a whole running total from 0 to 99999.".into()));
                }
                let line = self.score_history.iter_mut()
                    .find(|e| !e.is_endgame && e.move_number == move_number)
                    .ok_or_else(|| ActionError::IllegalMove("That play is no longer on the board.".into()))?;
                line.written_total = Some(total);
                self.version += 1;
                Ok(ActionResult {
                    version: self.version,
                    event: "score_recorded".into(),
                    finished: false,
                    final_scores: None,
                })
            }
            TilesAction::PlayTiles { placements } => self.handle_play_tiles(seat, placements),
            TilesAction::Challenge => self.handle_challenge(seat),
            TilesAction::Accept => self.handle_accept(seat),
            TilesAction::Exchange { tile_ids } => self.handle_exchange(seat, tile_ids),
            TilesAction::Pass => self.handle_pass(seat),
            TilesAction::LookupWord { word } => self.handle_lookup_word(seat, word),
        }
    }

    fn view_for(&self, seat: Option<SeatId>) -> SeatView {
        let phase = if self.finished {
            "finished".to_string()
        } else if let Some(pending) = &self.pending_challenge {
            if pending.would_end_game {
                "pending_final_challenge".to_string()
            } else {
                "pending_challenge".to_string()
            }
        } else {
            "playing".to_string()
        };

        let active_seats = if self.finished {
            Vec::new()
        } else if let Some(pending) = &self.pending_challenge {
            if pending.would_end_game {
                self.seats
                    .iter()
                    .filter(|s| *s != &pending.played_by)
                    .cloned()
                    .collect()
            } else {
                vec![self.current_seat().clone()]
            }
        } else {
            vec![self.current_seat().clone()]
        };

        let board_view: Vec<Vec<Value>> = (0..BOARD_SIZE)
            .map(|r| {
                (0..BOARD_SIZE)
                    .map(|c| {
                        json!({
                            "row": r,
                            "col": c,
                            "bonus": bonus_at(r, c),
                            "tile": self.board[r][c],
                        })
                    })
                    .collect()
            })
            .collect();

        let rack_counts: BTreeMap<SeatId, usize> = self
            .racks
            .iter()
            .map(|(k, v)| (k.clone(), v.len()))
            .collect();

        let my_rack: Option<Vec<Tile>> = seat
            .as_ref()
            .and_then(|s| self.racks.get(s).cloned());

        let pending_view = self
            .pending_challenge
            .as_ref()
            .map(|p| PendingChallengePublicView {
                move_number: p.move_number,
                played_by: p.played_by.clone(),
                words: p.words.clone(),
                total_points: p.total_points,
                bingo_bonus: p.bingo_bonus,
                would_end_game: p.would_end_game,
            });

        let can_challenge_or_accept = match (&seat, &self.pending_challenge) {
            (Some(s), Some(p)) if !self.finished && s != &p.played_by => true,
            _ => false,
        };
        let is_my_turn = !self.finished
            && seat.as_ref() == Some(self.current_seat())
            && !self
                .pending_challenge
                .as_ref()
                .is_some_and(|p| p.would_end_game);
        let can_exchange = is_my_turn && self.bag.len() >= self.rules.rack_size.max(7);
        let can_lookup_word = seat.is_some() && self.pending_challenge.is_none();

        let mut actions = Vec::new();
        if is_my_turn {
            actions.push("play_tiles");
            if can_exchange {
                actions.push("exchange");
            }
            actions.push("pass");
        }
        if can_challenge_or_accept {
            actions.push("challenge");
            actions.push("accept");
        }
        if can_lookup_word {
            actions.push("lookup_word");
        }

        let counting = self.rules.manual_count_aloud && !self.finished;
        let can_record_score = counting && seat.is_some() && !self.score_history.is_empty();
        if can_record_score {
            actions.push("record_score");
        }
        let mut scores = self.scores.clone();
        let mut state = json!({
            "rules": self.rules,
            "seats": self.seats,
            "current_turn": if self.finished { None } else { Some(self.current_seat()) },
            "move_number": self.move_number,
            "bag_count": self.bag.len(),
            "consecutive_passes": self.consecutive_passes,
            "board": board_view,
            "rack_counts": rack_counts,
            "my_rack": my_rack,
            "pending_challenge": pending_view,
            "last_challenge_lookup": self.last_challenge_lookup,
            "returned_tiles": self.returned_tiles,
            "challenge_history": self.challenge_history,
            "last_dictionary_check": self.last_dictionary_check,
            "endgame_adjustments": self.endgame_adjustments,
            "score_history": self.score_history,
            "dictionary_word_count": dictionary_word_count(),
        });

        if counting {
            // A challenged play and its pencil mark disappear together. The verified
            // match ledger stays intact for rack deductions and the final count.
            scores.values_mut().for_each(|total| *total = 0);
            for (line, entry) in state["score_history"].as_array_mut().unwrap().iter_mut().zip(&self.score_history) {
                let previous = scores[&entry.seat];
                let total = entry.written_total.unwrap_or(previous);
                scores.insert(entry.seat.clone(), total);
                line["points"] = json!(total - previous);
                line["cumulative_score"] = json!(total);
                line["cumulative_scores"] = json!(scores);
            }
            let hide_count = |lookup: &mut Value| {
                if let Some(obj) = lookup.as_object_mut() {
                    obj.insert("total_points".into(), json!(0));
                    obj.insert("bingo_bonus".into(), json!(0));
                    if let Some(words) = obj.get_mut("words").and_then(Value::as_array_mut) {
                        for word in words {
                            if let Some(fields) = word.as_object_mut() {
                                fields.insert("points".into(), json!(0));
                            }
                        }
                    }
                }
            };
            hide_count(&mut state["pending_challenge"]);
            hide_count(&mut state["last_challenge_lookup"]);
            for lookup in state["challenge_history"].as_array_mut().unwrap() {
                hide_count(lookup);
            }
        }

        let legal_actions = json!({
            "actions": actions,
            "can_record_score": can_record_score,
            "can_play_tiles": is_my_turn,
            "can_exchange": can_exchange,
            "can_pass": is_my_turn,
            "can_challenge": can_challenge_or_accept,
            "can_accept": can_challenge_or_accept,
            "can_lookup_word": can_lookup_word,
        });

        SeatView {
            kind: GameKind::Tiles,
            version: self.version,
            seat,
            phase,
            active_seats,
            finished: self.finished,
            scores,
            state,
            legal_actions,
            summary: self.last_summary.clone(),
        }
    }

    fn snapshot(&self) -> Value {
        serde_json::to_value(self).expect("TilesEngine serializes cleanly")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn seat_ids(names: &[&str]) -> Vec<SeatId> {
        names.iter().map(|s| s.to_string()).collect()
    }

    /// Deterministic test helper: place exact letters onto a player's rack while
    /// maintaining exact tile conservation by swapping with the bag or other racks.
    fn rig_rack(engine: &mut TilesEngine, seat: &str, wanted: &[Option<char>]) -> Vec<Tile> {
        let mut chosen = Vec::with_capacity(wanted.len());
        // First collect existing rack into bag so all needed tiles can be drawn cleanly.
        if let Some(old_rack) = engine.racks.get_mut(seat) {
            engine.bag.extend(old_rack.drain(..));
        }
        for &target in wanted {
            if let Some(pos) = engine.bag.iter().position(|t| t.letter == target) {
                chosen.push(engine.bag.remove(pos));
                continue;
            }
            // Otherwise swap with another player's rack.
            let mut found = None;
            let other_seats: Vec<SeatId> = engine
                .seats
                .iter()
                .filter(|s| s.as_str() != seat)
                .cloned()
                .collect();
            for other in other_seats {
                if let Some(other_rack) = engine.racks.get_mut(&other) {
                    if let Some(pos) = other_rack.iter().position(|t| t.letter == target) {
                        let t = other_rack.remove(pos);
                        if let Some(replacement) = engine.bag.pop() {
                            other_rack.push(replacement);
                        }
                        found = Some(t);
                        break;
                    }
                }
            }
            chosen.push(found.expect("requested tile exists in tile set"));
        }
        // Fill remaining rack slots up to rack_size from bag.
        while chosen.len() < engine.rules.rack_size {
            if let Some(t) = engine.bag.pop() {
                chosen.push(t);
            } else {
                break;
            }
        }
        engine.racks.insert(seat.to_string(), chosen.clone());
        engine.validate_integrity().expect("rigged rack conserves tiles");
        chosen
    }

    #[test]
    fn dictionary_loads_enable1_and_short_crossword_words() {
        let count = dictionary_word_count();
        assert!(
            count > 170_000,
            "expected >170,000 bundled words, got {count}"
        );
        for valid in ["qi", "za", "xi", "xu", "jo", "aa", "qat", "quiz", "jazz", "zyzzyvas"] {
            assert!(
                is_valid_word(valid, &[]),
                "expected '{valid}' to be valid"
            );
        }
        for invalid in ["qzx", "zzzzz", "notawordxyz", "a", "123"] {
            assert!(
                !is_valid_word(invalid, &[]),
                "expected '{invalid}' to be invalid"
            );
        }
        assert!(is_valid_word("GRANDPAZ", &["grandpaz".into()]));
    }

    #[test]
    fn board_is_eightfold_symmetric() {
        for r in 0..BOARD_SIZE {
            for c in 0..BOARD_SIZE {
                let b = bonus_at(r, c);
                assert_eq!(b, bonus_at(c, r));
                assert_eq!(b, bonus_at(BOARD_SIZE - 1 - r, c));
                assert_eq!(b, bonus_at(r, BOARD_SIZE - 1 - c));
            }
        }
        assert_eq!(bonus_at(7, 7), BonusSquare::Start);
        assert_eq!(bonus_at(0, 7), BonusSquare::Tw);
        assert_eq!(bonus_at(1, 1), BonusSquare::Tw);
        assert_eq!(bonus_at(0, 0), BonusSquare::Dw);
    }

    #[test]
    fn extra_high_value_tiles_bag_conservation() {
        let base = TilesEngine::new(seat_ids(&["may", "sam"]), TilesRules::default()).unwrap();
        assert_eq!(base.rules.expected_total_tiles(), 100);
        base.validate_integrity().unwrap();

        let rules_plus_1 = TilesRules {
            extra_high_value_tiles: 1,
            ..TilesRules::default()
        };
        let eng1 = TilesEngine::new(seat_ids(&["may", "sam"]), rules_plus_1).unwrap();
        assert_eq!(eng1.rules.expected_total_tiles(), 103);
        eng1.validate_integrity().unwrap();

        let all_tiles: Vec<Tile> = eng1
            .bag
            .iter()
            .chain(eng1.racks.values().flatten())
            .copied()
            .collect();
        assert_eq!(all_tiles.iter().filter(|t| t.letter == Some('Q')).count(), 2);
        assert_eq!(all_tiles.iter().filter(|t| t.letter == Some('Z')).count(), 2);
        assert_eq!(all_tiles.iter().filter(|t| t.letter == Some('X')).count(), 2);

        let rules_custom = TilesRules {
            extra_high_value_tiles: 1,
            extra_q: 1,
            extra_z: 2,
            extra_x: 0,
            ..TilesRules::default()
        };
        let eng_custom = TilesEngine::new(seat_ids(&["may", "sam"]), rules_custom).unwrap();
        assert_eq!(eng_custom.rules.expected_total_tiles(), 106);
        eng_custom.validate_integrity().unwrap();
    }

    #[test]
    fn invalid_word_with_auto_challenge_returns_tiles_shows_both_players_and_passes_turn() {
        let mut engine =
            TilesEngine::new(seat_ids(&["may", "sam"]), TilesRules::default()).unwrap();
        let rack = rig_rack(&mut engine, "may", &[Some('Q'), Some('Z'), Some('X')]);
        let rack_before = engine.racks["may"].clone();

        // Submit geometrically legal but invalid word "QZX" across center (7,7).
        let res = engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({
                    "action": "play_tiles",
                    "placements": [
                        { "tile_id": rack[0].id, "row": 7, "col": 7, "assigned_letter": null },
                        { "tile_id": rack[1].id, "row": 7, "col": 8, "assigned_letter": null },
                        { "tile_id": rack[2].id, "row": 7, "col": 9, "assigned_letter": null }
                    ]
                }),
            )
            .expect("invalid dictionary word must be accepted as a legal turn submission");

        assert_eq!(res.event, "play_rejected_dictionary");
        assert!(!res.finished);
        // Tiles returned intact to May's rack; board stays empty; score stays 0.
        assert_eq!(engine.racks["may"], rack_before);
        assert!(engine.is_board_empty());
        assert_eq!(engine.scores["may"], 0);
        // Turn passed to Sam!
        assert_eq!(engine.current_seat(), "sam");
        engine.validate_integrity().unwrap();

        // Both players AND spectators see the shared lookup result.
        for viewer in [Some("may".into()), Some("sam".into()), None] {
            let view = engine.view_for(viewer);
            let lookup = &view.state["last_challenge_lookup"];
            assert_eq!(lookup["played_by"], "may");
            assert_eq!(lookup["auto_challenged"], true);
            assert_eq!(lookup["outcome"], "invalid_play_returned");
            assert_eq!(lookup["words"][0]["word"], "QZX");
            assert_eq!(lookup["words"][0]["valid"], false);
        }
    }

    #[test]
    fn both_players_can_locate_the_returned_tiles_until_the_next_move() {
        for automatic in [true, false] {
            let mut game = TilesEngine::new(seat_ids(&["may", "sam"]), TilesRules {
                auto_challenge_all_words: automatic,
                manual_count_aloud: true,
                ..TilesRules::default()
            }).unwrap();
            let eve = rig_rack(&mut game, "may", &[Some('E'), Some('V'), Some('E')]);
            game.apply_action("may".into(), None, json!({"action":"play_tiles","placements":[
                {"tile_id": eve[0].id, "row": 7, "col": 6},
                {"tile_id": eve[1].id, "row": 7, "col": 7},
                {"tile_id": eve[2].id, "row": 7, "col": 8}
            ]})).unwrap();
            if !automatic {
                game.apply_action("sam".into(), None, json!({"action":"accept"})).unwrap();
            }
            let rack = rig_rack(&mut game, "sam", &[Some('Q'), None]);
            for col in [6, 8] {
                let mut play = game.clone();
                play.apply_action("sam".into(), None, json!({"action":"play_tiles","placements":[
                    {"tile_id": rack[0].id, "row": 6, "col": col},
                    {"tile_id": rack[1].id, "row": 8, "col": col, "assigned_letter":"Z"}
                ]})).unwrap();
                if !automatic {
                    assert_eq!(play.view_for(None).state["returned_tiles"], json!([]));
                    play.apply_action("may".into(), None, json!({"action":"challenge"})).unwrap();
                }
                assert_eq!(play.board, game.board);
                assert_eq!(play.scores, game.scores);
                assert!(play.racks["sam"].contains(&rack[1]));
                let mut restored = restore(play.snapshot()).unwrap();
                for seat in [Some("may".into()), Some("sam".into()), None] {
                    let view = restored.view_for(seat);
                    assert_eq!(view.active_seats, ["may"]);
                    assert_eq!(view.state["last_challenge_lookup"]["words"][0]["word"], "QEZ");
                    assert_eq!(view.state["returned_tiles"], json!([
                        {"row": 6, "col": col, "letter": "Q", "is_blank": false},
                        {"row": 8, "col": col, "letter": "Z", "is_blank": true}
                    ]));
                }
                restored.apply_action("may".into(), None, json!({"action":"pass"})).unwrap();
                assert_eq!(restored.view_for(None).state["returned_tiles"], json!([]));
            }
        }
    }

    #[test]
    fn shared_pad_keeps_writing_independent_of_turn_and_checks_at_finish() {
        for automatic in [true, false] {
            let mut game = TilesEngine::new(seat_ids(&["may", "sam"]), TilesRules {
                manual_count_aloud: true,
                auto_challenge_all_words: automatic,
                ..TilesRules::default()
            }).unwrap();
            let rack = rig_rack(&mut game, "may", &[Some('Q'), Some('I')]);
            game.apply_action("may".into(), None, json!({"action":"play_tiles","placements":[
                {"tile_id":rack[0].id,"row":7,"col":7},
                {"tile_id":rack[1].id,"row":7,"col":8}
            ]})).unwrap();
            let first = game.view_for(Some("sam".into()));
            assert_eq!(first.scores["may"], 0);
            assert!(!first.summary.contains("22"));
            let lookup = if automatic { "last_challenge_lookup" } else { "pending_challenge" };
            assert_eq!(first.state[lookup]["total_points"], 0);
            let write = |n| json!({"action":"record_score","move_number":1,"total":n});
            assert!(game.apply_action("guest".into(), None, write(21)).is_err());
            game.apply_action("sam".into(), Some(first.version), write(21)).unwrap();
            assert!(game.apply_action("may".into(), Some(first.version), write(22)).is_err());
            assert_eq!(game.view_for(Some("may".into())).scores["may"], 21);
            game.apply_action("may".into(), None, write(20)).unwrap();
            assert_eq!(game.current_seat(), "sam");
            let restored = restore(game.snapshot()).unwrap().view_for(Some("sam".into()));
            assert_eq!(restored.state["score_history"][0]["written_total"], 20);
            assert_eq!(restored.scores["may"], 20);
            game.finish_game(None);
            assert_eq!(game.view_for(None).state["score_history"][0]["cumulative_score"], 22);
            assert!(game.apply_action("may".into(), None, write(23)).is_err());
        }
    }

    #[test]
    fn valid_high_value_words_qi_za_xi_with_extra_tiles_and_secrecy() {
        let rules = TilesRules {
            extra_high_value_tiles: 1,
            ..TilesRules::default()
        };
        let mut engine = TilesEngine::new(seat_ids(&["may", "sam"]), rules).unwrap();

        let may_rack = rig_rack(&mut engine, "may", &[Some('Q'), Some('I')]);
        let sam_rack = rig_rack(&mut engine, "sam", &[Some('Z'), Some('A')]);

        // Verify zero rack or bag leakage before play.
        let may_view = engine.view_for(Some("may".into()));
        let sam_view = engine.view_for(Some("sam".into()));
        let spec_view = engine.view_for(None);
        assert!(may_view.state.get("bag").is_none());
        assert_eq!(may_view.state["my_rack"].as_array().unwrap().len(), 7);
        assert_ne!(may_view.state["my_rack"], sam_view.state["my_rack"]);
        assert!(spec_view.state["my_rack"].is_null());

        // May plays "QI" horizontally at (7,7)-(7,8). Start square (7,7) is 2x word: (10+1)*2 = 22.
        let r1 = engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({
                    "action": "play_tiles",
                    "placements": [
                        { "tile_id": may_rack[0].id, "row": 7, "col": 7, "assigned_letter": null },
                        { "tile_id": may_rack[1].id, "row": 7, "col": 8, "assigned_letter": null }
                    ]
                }),
            )
            .unwrap();
        assert_eq!(r1.event, "tiles_played");
        assert_eq!(engine.scores["may"], 22);
        engine.validate_integrity().unwrap();

        // Sam hooks "ZA" vertically at (6,8)-(7,8) wait (7,8) has 'I' so let's play "ZA" at (6,7) no:
        // Place Z at (8,7)? "QZ" invalid. Place A at (8,8) -> "IA" invalid.
        // Place Z at (6,8) and A at (6,9): forms "ZA" horizontally and "ZI" vertically? No, "ZI" not valid.
        // Instead place Z at (8,8)? "IZ" invalid. Place Z at (8,6) and A at (8,7)?
        // Best hook: place X at (6,8) -> forms "XI" vertically! (6,8) is a DL square! X=8*2=16 + I=1 = 17!
        let _ = sam_rack;
        let sam_rack = rig_rack(&mut engine, "sam", &[Some('X'), Some('Z'), Some('A')]);
        let r2 = engine
            .apply_action(
                "sam".into(),
                Some(engine.version()),
                json!({
                    "action": "play_tiles",
                    "placements": [
                        { "tile_id": sam_rack[0].id, "row": 6, "col": 8, "assigned_letter": null }
                    ]
                }),
            )
            .unwrap();
        assert_eq!(r2.event, "tiles_played");
        // (6,8) is DL (dr=1, dc=1): X(8)*2 + I(1) = 17.
        assert_eq!(engine.scores["sam"], 17);
        engine.validate_integrity().unwrap();

        // May plays "ZA" hooked off X? Place Z at (5,8) and A at (5,9)? Wait (5,8) above X is "ZXI".
        // Hook A at (6,7) -> "AX" horizontally (A=1 + X=8 = 9) AND "AQ" vertically (no).
        // Hook A at (6,9) -> "XA" invalid; play "ZA" vertically with A at (7,9)? "QIA" invalid.
        // Play "ZA" horizontally at (6,9)? No, let's play "AX" horizontally by placing A at (6,7)? No "AQ".
        // Play "ZA" at (5,9) and (6,9)? Not touching. Place A at (6,9) and Z at (5,9)? Wait (6,8) is X so (6,9) touches X ("XA" invalid).
        // Let's play "EX" horizontally at (6,7) no; let's hook "ZA" off "I" at (7,8) -> "Z" at (8,7)? No.
        // Wait: "QI" is at (7,7)='Q', (7,8)='I', (6,8)='X'.
        // Play "QAT" by placing A at (8,7) and T at (9,7), THEN Sam can hook "ZA" horizontally at (8,6)='Z' using (8,7)='A'!
        let may_rack2 = rig_rack(&mut engine, "may", &[Some('A'), Some('T')]);
        engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({
                    "action": "play_tiles",
                    "placements": [
                        { "tile_id": may_rack2[0].id, "row": 8, "col": 7, "assigned_letter": null },
                        { "tile_id": may_rack2[1].id, "row": 9, "col": 7, "assigned_letter": null }
                    ]
                }),
            )
            .unwrap();
        // QAT vertical: Q(10) + A(1) + T(1) = 12 (none on bonus squares: (8,7) is (1,0), (9,7) is (2,0)).
        assert_eq!(engine.scores["may"], 22 + 12);

        let sam_rack2 = rig_rack(&mut engine, "sam", &[Some('Z')]);
        engine
            .apply_action(
                "sam".into(),
                Some(engine.version()),
                json!({
                    "action": "play_tiles",
                    "placements": [
                        { "tile_id": sam_rack2[0].id, "row": 8, "col": 6, "assigned_letter": null }
                    ]
                }),
            )
            .unwrap();
        // "ZA" horizontal at (8,6)-(8,7): (8,6) is DL (dr=1, dc=1): Z(10)*2 + A(1) = 21!
        assert_eq!(engine.scores["sam"], 17 + 21);
        engine.validate_integrity().unwrap();
    }

    #[test]
    fn blank_tile_scores_zero_and_bingo_adds_50() {
        let mut engine =
            TilesEngine::new(seat_ids(&["may", "sam"]), TilesRules::default()).unwrap();
        // 7-letter bingo "QUARTZS" with blank acting as 'S' at (7,7)..(7,13):
        // Let's use "QUARTZ" + blank('S') = "QUARTZS" (check validity first; "QUARTZ" + "E" + "S" = "QUARTZES" is 8).
        // Use "RETAINS" with blank as 'S': R(1) E(1) T(1) A(1) I(1) N(1) Blank('S', 0) = 6 base.
        // Place across row 7, cols 5..=11:
        // (7,5): None, (7,6): None, (7,7): Start (DW), (7,8): None, (7,9): None, (7,10): None, (7,11): DW (dr=0,dc=4)!
        // Wait: Start (7,7) is DW AND (7,11) is DW -> 2 * 2 = 4x word!
        // Letter sum: R(1)+E(1)+T(1)+A(1)+I(1)+N(1)+Blank(0) = 6.
        // Word score: 6 * 4 = 24. Bingo bonus: +50. Total = 74!
        let rack = rig_rack(
            &mut engine,
            "may",
            &[
                Some('R'),
                Some('E'),
                Some('T'),
                Some('A'),
                Some('I'),
                Some('N'),
                None,
            ],
        );

        let placements = vec![
            json!({ "tile_id": rack[0].id, "row": 7, "col": 5, "assigned_letter": null }),
            json!({ "tile_id": rack[1].id, "row": 7, "col": 6, "assigned_letter": null }),
            json!({ "tile_id": rack[2].id, "row": 7, "col": 7, "assigned_letter": null }),
            json!({ "tile_id": rack[3].id, "row": 7, "col": 8, "assigned_letter": null }),
            json!({ "tile_id": rack[4].id, "row": 7, "col": 9, "assigned_letter": null }),
            json!({ "tile_id": rack[5].id, "row": 7, "col": 10, "assigned_letter": null }),
            json!({ "tile_id": rack[6].id, "row": 7, "col": 11, "assigned_letter": "s" }),
        ];

        engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({ "action": "play_tiles", "placements": placements }),
            )
            .unwrap();

        assert_eq!(engine.scores["may"], 74);
        let placed_blank = engine.board[7][11].as_ref().unwrap();
        assert_eq!(placed_blank.letter, 'S');
        assert_eq!(placed_blank.points, 0);
        assert!(placed_blank.is_blank);
        engine.validate_integrity().unwrap();
    }

    #[test]
    fn manual_free_challenge_invalid_rolls_back_and_valid_costs_nothing() {
        let rules = TilesRules {
            auto_challenge_all_words: false,
            free_challenges: true,
            ..TilesRules::default()
        };
        let mut engine = TilesEngine::new(seat_ids(&["may", "sam"]), rules).unwrap();

        // 1. May plays invalid word "QZX" with a blank assigned 'X'.
        let may_rack = rig_rack(&mut engine, "may", &[Some('Q'), Some('Z'), None]);
        let before_ids: HashSet<TileId> = engine.racks["may"].iter().map(|t| t.id).collect();

        engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({
                    "action": "play_tiles",
                    "placements": [
                        { "tile_id": may_rack[0].id, "row": 7, "col": 7, "assigned_letter": null },
                        { "tile_id": may_rack[1].id, "row": 7, "col": 8, "assigned_letter": null },
                        { "tile_id": may_rack[2].id, "row": 7, "col": 9, "assigned_letter": "X" }
                    ]
                }),
            )
            .unwrap();

        // Provisional state has tiles on board and score > 0, waiting for challenge.
        assert!(!engine.is_board_empty());
        assert!(engine.scores["may"] > 0);
        engine.validate_integrity().unwrap();

        // May cannot challenge his own move.
        assert!(
            engine
                .apply_action("may".into(), None, json!({ "action": "challenge" }))
                .is_err()
        );

        // Sam challenges for free -> invalid word rolls back cleanly!
        let ch = engine
            .apply_action("sam".into(), Some(engine.version()), json!({ "action": "challenge" }))
            .unwrap();
        assert_eq!(ch.event, "challenge_succeeded");
        assert!(engine.is_board_empty());
        assert_eq!(engine.scores["may"], 0);
        assert_eq!(engine.current_seat(), "sam");
        let after_ids: HashSet<TileId> = engine.racks["may"].iter().map(|t| t.id).collect();
        assert_eq!(before_ids, after_ids);
        // Blank tile restored to None!
        assert!(engine.racks["may"].iter().any(|t| t.id == may_rack[2].id && t.letter.is_none()));
        engine.validate_integrity().unwrap();

        // 2. Now Sam plays valid word "QI", and May challenges -> failed FREE challenge costs 0!
        let sam_rack = rig_rack(&mut engine, "sam", &[Some('Q'), Some('I')]);
        engine
            .apply_action(
                "sam".into(),
                Some(engine.version()),
                json!({
                    "action": "play_tiles",
                    "placements": [
                        { "tile_id": sam_rack[0].id, "row": 7, "col": 7, "assigned_letter": null },
                        { "tile_id": sam_rack[1].id, "row": 7, "col": 8, "assigned_letter": null }
                    ]
                }),
            )
            .unwrap();

        let ch2 = engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({ "action": "challenge" }),
            )
            .unwrap();
        assert_eq!(ch2.event, "challenge_failed_play_stands");
        assert_eq!(engine.scores["sam"], 22);
        assert_eq!(engine.scores["may"], 0);
        // May still gets his turn because free_challenges is true!
        assert_eq!(engine.current_seat(), "may");
        engine.validate_integrity().unwrap();
    }

    #[test]
    fn exchange_endgame_rack_scoring_and_snapshot_restore() {
        let mut engine =
            TilesEngine::new(seat_ids(&["may", "sam"]), TilesRules::default()).unwrap();

        // Exchange 3 tiles when bag has plenty.
        let ex_ids: Vec<TileId> = engine.racks["may"].iter().take(3).map(|t| t.id).collect();
        let res = engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({ "action": "exchange", "tile_ids": ex_ids }),
            )
            .unwrap();
        assert_eq!(res.event, "tiles_exchanged");
        assert_eq!(engine.racks["may"].len(), 7);
        assert_eq!(engine.current_seat(), "sam");
        engine.validate_integrity().unwrap();

        // Shared dictionary lookup between turns.
        let lu = engine
            .apply_action(
                "sam".into(),
                Some(engine.version()),
                json!({ "action": "lookup_word", "word": "qi" }),
            )
            .unwrap();
        assert_eq!(lu.event, "word_looked_up");
        assert_eq!(
            engine.view_for(Some("may".into())).state["last_dictionary_check"]["valid"],
            true
        );

        // Snapshot and restore mid-game.
        let snap = engine.snapshot();
        let mut restored = restore(snap).unwrap();
        assert_eq!(restored.version(), engine.version());

        // Six consecutive passes end the game and deduct remaining rack points from both players.
        let derek_rem: i32 = engine.racks["may"].iter().map(|t| t.points as i32).sum();
        let dad_rem: i32 = engine.racks["sam"].iter().map(|t| t.points as i32).sum();
        for _ in 0..6 {
            let turn = restored.view_for(None).active_seats[0].clone();
            restored
                .apply_action(turn, Some(restored.version()), json!({ "action": "pass" }))
                .unwrap();
        }
        assert!(restored.is_finished());
        let final_view = restored.view_for(None);
        assert_eq!(final_view.scores["may"], -derek_rem);
        assert_eq!(final_view.scores["sam"], -dad_rem);
    }

    #[test]
    fn empty_rack_with_empty_bag_transfers_remaining_points_to_finisher() {
        let mut engine =
            TilesEngine::new(seat_ids(&["may", "sam"]), TilesRules::default()).unwrap();

        // Rig an endgame: empty the bag by moving all bag tiles onto the board? Better:
        // Move bag tiles into Sam's rack for a clean conserved endgame, leaving May with just "QI" (2 tiles)!
        let q_i = rig_rack(&mut engine, "may", &[Some('Q'), Some('I')]);
        let keep_ids: HashSet<TileId> = [q_i[0].id, q_i[1].id].into_iter().collect();
        let extras: Vec<Tile> = engine.racks.get_mut("may").unwrap().drain(..).collect();
        let mut derek_two = Vec::new();
        for t in extras {
            if keep_ids.contains(&t.id) {
                derek_two.push(t);
            } else {
                engine.bag.push(t);
            }
        }
        engine.racks.insert("may".into(), derek_two.clone());
        // Move entire bag into Sam's rack so bag is empty while preserving exact 100-tile conservation!
        let drained_bag: Vec<Tile> = engine.bag.drain(..).collect();
        engine.racks.get_mut("sam").unwrap().extend(drained_bag);
        engine.validate_integrity().unwrap();

        let sam_remaining_pts: i32 = engine.racks["sam"].iter().map(|t| t.points as i32).sum();

        let res = engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({
                    "action": "play_tiles",
                    "placements": [
                        { "tile_id": derek_two[0].id, "row": 7, "col": 7, "assigned_letter": null },
                        { "tile_id": derek_two[1].id, "row": 7, "col": 8, "assigned_letter": null }
                    ]
                }),
            )
            .unwrap();

        assert!(res.finished);
        // QI = 22 pts + Sam's remaining rack points!
        assert_eq!(engine.scores["may"], 22 + sam_remaining_pts);
        assert_eq!(engine.scores["sam"], -sam_remaining_pts);
        engine.validate_integrity().unwrap();
    }

    #[test]
    fn cross_words_valid_and_invalid_and_atomic_geometry_rejection() {
        let mut engine =
            TilesEngine::new(seat_ids(&["may", "sam"]), TilesRules::default()).unwrap();
        let may_rack = rig_rack(&mut engine, "may", &[Some('H'), Some('I')]);

        // Geometrically illegal moves must fail atomically without bumping version.
        let v0 = engine.version();
        assert!(matches!(
            engine.apply_action(
                "may".into(),
                Some(v0),
                json!({
                    "action": "play_tiles",
                    "placements": [
                        { "tile_id": may_rack[0].id, "row": 0, "col": 0, "assigned_letter": null },
                        { "tile_id": may_rack[1].id, "row": 0, "col": 1, "assigned_letter": null }
                    ]
                }),
            ),
            Err(ActionError::IllegalMove(_))
        ));
        assert_eq!(engine.version(), v0);

        // Unauthorized seat and stale version checks.
        assert!(matches!(
            engine.apply_action("intruder".into(), Some(v0), json!({ "action": "pass" })),
            Err(ActionError::Unauthorized(_))
        ));
        assert!(matches!(
            engine.apply_action("may".into(), Some(v0 + 99), json!({ "action": "pass" })),
            Err(ActionError::StaleVersion(_))
        ));
        assert!(matches!(
            engine.apply_action("sam".into(), Some(v0), json!({ "action": "pass" })),
            Err(ActionError::NotYourTurn(_))
        ));

        // May plays "HI" across (7,7)-(7,8): (H=4 + I=1) * 2(Start) = 10.
        engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({
                    "action": "play_tiles",
                    "placements": [
                        { "tile_id": may_rack[0].id, "row": 7, "col": 7, "assigned_letter": null },
                        { "tile_id": may_rack[1].id, "row": 7, "col": 8, "assigned_letter": null }
                    ]
                }),
            )
            .unwrap();
        assert_eq!(engine.scores["may"], 10);

        // Sam tries "AX" at (8,7)-(8,8): main word "AX" is valid, but cross words "HA" (valid) and "IX" (invalid)!
        let sam_rack = rig_rack(&mut engine, "sam", &[Some('A'), Some('X'), Some('T')]);
        let bad = engine
            .apply_action(
                "sam".into(),
                Some(engine.version()),
                json!({
                    "action": "play_tiles",
                    "placements": [
                        { "tile_id": sam_rack[0].id, "row": 8, "col": 7, "assigned_letter": null },
                        { "tile_id": sam_rack[1].id, "row": 8, "col": 8, "assigned_letter": null }
                    ]
                }),
            )
            .unwrap();
        assert_eq!(bad.event, "play_rejected_dictionary");
        assert_eq!(engine.scores["sam"], 0);
        assert!(engine.board[8][7].is_none());
        let lookup = engine.last_challenge_lookup.as_ref().unwrap();
        assert_eq!(lookup.words.len(), 3);
        assert!(lookup.words.iter().any(|w| w.word == "AX" && w.valid));
        assert!(lookup.words.iter().any(|w| w.word == "HA" && w.valid));
        assert!(lookup.words.iter().any(|w| w.word == "IX" && !w.valid));
        // Turn passed back to May; May passes so Sam can try valid "AT" at (8,7)-(8,8)!
        engine
            .apply_action("may".into(), Some(engine.version()), json!({ "action": "pass" }))
            .unwrap();

        // Sam plays "AT" at (8,7)-(8,8): (8,8) is a DL square (dr=1,dc=1), so T(1)*2=2 applies to BOTH words:
        // "AT" = A(1)+T(2)=3, "HA" = H(4)+A(1)=5, "IT" = I(1)+T(2)=3 -> total = 11 points!
        let good = engine
            .apply_action(
                "sam".into(),
                Some(engine.version()),
                json!({
                    "action": "play_tiles",
                    "placements": [
                        { "tile_id": sam_rack[0].id, "row": 8, "col": 7, "assigned_letter": null },
                        { "tile_id": sam_rack[2].id, "row": 8, "col": 8, "assigned_letter": null }
                    ]
                }),
            )
            .unwrap();
        assert_eq!(good.event, "tiles_played");
        assert_eq!(engine.scores["sam"], 11);
        let good_lookup = engine.last_challenge_lookup.as_ref().unwrap();
        assert_eq!(good_lookup.words.len(), 3);
        assert!(good_lookup.words.iter().any(|w| w.word == "AT" && w.points == 3));
        assert!(good_lookup.words.iter().any(|w| w.word == "HA" && w.points == 5));
        assert!(good_lookup.words.iter().any(|w| w.word == "IT" && w.points == 3));
        engine.validate_integrity().unwrap();
    }

    #[test]
    fn manual_mode_final_move_stays_challengeable_and_custom_house_words_work() {
        let rules = TilesRules {
            auto_challenge_all_words: false,
            free_challenges: true,
            allow_custom_house_words: vec!["qz".into()],
            ..TilesRules::default()
        };
        let mut engine = TilesEngine::new(seat_ids(&["may", "sam"]), rules).unwrap();

        // Rig bag empty and May holding only Q, Z, X (3 tiles).
        let qzx = rig_rack(&mut engine, "may", &[Some('Q'), Some('Z'), Some('X')]);
        let keep: HashSet<TileId> = [qzx[0].id, qzx[1].id, qzx[2].id].into_iter().collect();
        let extras: Vec<Tile> = engine.racks.get_mut("may").unwrap().drain(..).collect();
        let mut may_three = Vec::new();
        for t in extras {
            if keep.contains(&t.id) {
                may_three.push(t);
            } else {
                engine.bag.push(t);
            }
        }
        engine.racks.insert("may".into(), may_three.clone());
        let drained: Vec<Tile> = engine.bag.drain(..).collect();
        engine.racks.get_mut("sam").unwrap().extend(drained);
        engine.validate_integrity().unwrap();

        // May plays out with invalid "QZX" — game MUST hold in pending_final_challenge!
        engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({
                    "action": "play_tiles",
                    "placements": [
                        { "tile_id": may_three[0].id, "row": 7, "col": 7, "assigned_letter": null },
                        { "tile_id": may_three[1].id, "row": 7, "col": 8, "assigned_letter": null },
                        { "tile_id": may_three[2].id, "row": 7, "col": 9, "assigned_letter": null }
                    ]
                }),
            )
            .unwrap();
        assert!(!engine.is_finished());
        assert_eq!(engine.view_for(None).phase, "pending_final_challenge");

        // Sam challenges -> invalid final play rolls back and game continues!
        engine
            .apply_action("sam".into(), Some(engine.version()), json!({ "action": "challenge" }))
            .unwrap();
        assert!(!engine.is_finished());
        assert_eq!(engine.racks["may"].len(), 3);
        assert_eq!(engine.current_seat(), "sam");
        engine.validate_integrity().unwrap();

        // Sam passes; May plays custom house word "QZ" (2 of 3 tiles), Sam accepts.
        engine
            .apply_action("sam".into(), Some(engine.version()), json!({ "action": "pass" }))
            .unwrap();
        let q_id = engine.racks["may"].iter().find(|t| t.letter == Some('Q')).unwrap().id;
        let z_id = engine.racks["may"].iter().find(|t| t.letter == Some('Z')).unwrap().id;
        engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({
                    "action": "play_tiles",
                    "placements": [
                        { "tile_id": q_id, "row": 7, "col": 7, "assigned_letter": null },
                        { "tile_id": z_id, "row": 7, "col": 8, "assigned_letter": null }
                    ]
                }),
            )
            .unwrap();
        // Sam challenges custom house word "QZ" -> valid because it's in allow_custom_house_words!
        let res = engine
            .apply_action("sam".into(), Some(engine.version()), json!({ "action": "challenge" }))
            .unwrap();
        assert_eq!(res.event, "challenge_failed_play_stands");
        assert_eq!(engine.scores["may"], 40); // (10 + 10) * 2
        engine.validate_integrity().unwrap();
    }

    #[test]
    fn family_safe_bot_word_blocks_slurs_and_profanity_while_keeping_ordinary_words() {
        for blocked in ["gook", "spic", "wogs", "yids", "kike", "chink", "shit", "fuck", "cunt", "twat", "slut", "porn", "wank"] {
            assert!(!is_family_safe_bot_word(blocked), "must block bot word: {blocked}");
        }
        for allowed in ["qi", "za", "table", "pitch", "tiles", "house", "family", "queen", "zebra", "cards"] {
            assert!(is_family_safe_bot_word(allowed), "must allow ordinary word: {allowed}");
        }
    }
}
