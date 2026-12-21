use super::BotMemory;
use crate::tiles::{BOARD_SIZE, BonusSquare, CENTER_COORD};
use fch_core::{SeatView, TileId};
use serde_json::{Value, json};
use std::collections::{HashMap, HashSet};
use std::sync::OnceLock;

/// Additional exact-match blocklist layered on top of
/// `crate::tiles::is_family_safe_bot_word` so the Rust bot is strictly at least
/// as family-safe as every prior client implementation.
const EXTRA_BOT_BLOCKED_EXACT: &[&str] = &[
    "cox", "dong", "dung", "gimp", "hick", "hump", "lewd", "lube", "nips", "nude", "peed", "perv",
    "pipi", "poof", "poon", "poos", "poxy", "prat", "puke", "pupu", "pus", "puss", "putz",
    "raping", "rapist", "rapists", "scat", "screw", "sext", "shmo", "sissy", "skag", "slave",
    "snot", "spank", "suks", "syph", "taint", "thong", "titi", "tush", "urine", "vagi", "vomit",
    "welch", "wench", "wuss", "yoni",
];

pub(crate) fn is_family_safe(word: &str) -> bool {
    if !crate::tiles::is_family_safe_bot_word(word) {
        return false;
    }
    let norm = word.trim().to_ascii_lowercase();
    !EXTRA_BOT_BLOCKED_EXACT.contains(&norm.as_str())
}

#[derive(Clone, Copy, Debug)]
struct LexEntry {
    bytes: [u8; 7],
    len: u8,
    mask: u32,
}

impl LexEntry {
    fn as_bytes(&self) -> &[u8] {
        &self.bytes[..self.len as usize]
    }
}

struct TilesBotLexicon {
    entries: Vec<LexEntry>,
    by_letter: [Vec<u32>; 26],
}

static BOT_LEXICON: OnceLock<TilesBotLexicon> = OnceLock::new();

fn lexicon() -> &'static TilesBotLexicon {
    BOT_LEXICON.get_or_init(|| {
        let dict = crate::tiles::dictionary();
        let mut entries: Vec<LexEntry> = Vec::with_capacity(80_000);
        for word in dict {
            let len = word.len();
            if !(2..=7).contains(&len) {
                continue;
            }
            if !is_family_safe(word) {
                continue;
            }
            let mut bytes = [0u8; 7];
            let mut mask = 0u32;
            let mut valid_ascii = true;
            for (i, &b) in word.as_bytes().iter().enumerate() {
                if !b.is_ascii_lowercase() {
                    valid_ascii = false;
                    break;
                }
                let upper = b - b'a' + b'A';
                bytes[i] = upper;
                mask |= 1u32 << (upper - b'A');
            }
            if !valid_ascii {
                continue;
            }
            entries.push(LexEntry {
                bytes,
                len: len as u8,
                mask,
            });
        }
        // Sort deterministically so candidate search never depends on HashSet iteration order.
        entries.sort_unstable_by(|a, b| a.as_bytes().cmp(b.as_bytes()));

        let mut by_letter: [Vec<u32>; 26] = std::array::from_fn(|_| Vec::new());
        for (idx, entry) in entries.iter().enumerate() {
            let mut m = entry.mask;
            while m != 0 {
                let bit = m.trailing_zeros() as usize;
                by_letter[bit].push(idx as u32);
                m &= m - 1;
            }
        }
        TilesBotLexicon { entries, by_letter }
    })
}

#[derive(Clone, Copy, Debug)]
struct RackTile {
    id: TileId,
    letter: Option<u8>, // uppercase b'A'..=b'Z', None for blank
    points: i32,
}

impl RackTile {
    fn is_blank(self) -> bool {
        self.letter.is_none()
    }
}

#[derive(Clone, Copy, Debug)]
struct BoardTile {
    letter: u8, // uppercase b'A'..=b'Z'
    points: i32,
}

#[derive(Clone, Copy, Debug)]
struct BoardCell {
    bonus: BonusSquare,
    tile: Option<BoardTile>,
}

#[derive(Clone, Copy, Debug)]
struct CandidatePlacement {
    tile_id: TileId,
    row: usize,
    col: usize,
    assigned_letter: u8,
    points: i32,
    is_blank: bool,
}

#[derive(Clone, Debug)]
struct CandidateMove {
    placements: Vec<CandidatePlacement>,
    score: i32,
}

struct TilesRulesSnapshot {
    custom_words: Vec<String>,
    rack_size: usize,
    bingo_bonus: i32,
}

pub(crate) fn choose(view: &SeatView, memory: &mut BotMemory) -> Option<Value> {
    let seat = view.seat.as_deref()?;
    let state = &view.state;
    let legal = &view.legal_actions;

    let can_accept = legal
        .get("can_accept")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let can_challenge = legal
        .get("can_challenge")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let can_play = legal
        .get("can_play_tiles")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let can_exchange = legal
        .get("can_exchange")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let can_pass = legal
        .get("can_pass")
        .and_then(Value::as_bool)
        .unwrap_or(false);

    let rules = parse_rules(&state["rules"]);

    // 1. Handle manual challenge mode (both `pending_challenge` and `pending_final_challenge`):
    //    accept valid human words (using authoritative ENABLE1 + custom words), challenge invalid ones.
    if (can_accept || can_challenge)
        && let Some(pending) = state.get("pending_challenge").filter(|v| v.is_object())
    {
        let words: Vec<&str> = pending
            .get("words")
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .filter_map(|w| w.get("word").and_then(Value::as_str))
                    .collect()
            })
            .unwrap_or_default();
        let all_valid = !words.is_empty()
            && words
                .iter()
                .all(|w| crate::tiles::is_valid_word(w, &rules.custom_words));
        if !all_valid && can_challenge {
            return Some(json!({ "action": "challenge" }));
        }
        if can_accept {
            return Some(json!({ "action": "accept" }));
        }
        return can_challenge.then(|| json!({ "action": "challenge" }));
    }

    if !can_play {
        return None;
    }

    let move_number = state
        .get("move_number")
        .and_then(Value::as_u64)
        .unwrap_or(0);
    let streak_entry = memory
        .tiles_exchange_streak
        .entry(seat.to_owned())
        .or_insert((0, 0));
    if move_number <= 1 || move_number < streak_entry.0 {
        *streak_entry = (move_number, 0);
    } else {
        streak_entry.0 = move_number;
    }

    let rack = parse_rack(&state["my_rack"]);
    if let Some(board) = parse_board(&state["board"])
        && !rack.is_empty()
        && let Some(best) = find_best_move(&rack, &board, &rules)
    {
        if let Some(entry) = memory.tiles_exchange_streak.get_mut(seat) {
            entry.1 = 0;
        }
        let placements: Vec<Value> = best
            .placements
            .into_iter()
            .map(|p| {
                if p.is_blank {
                    json!({
                        "tile_id": p.tile_id,
                        "row": p.row,
                        "col": p.col,
                        "assigned_letter": (p.assigned_letter as char).to_string(),
                    })
                } else {
                    json!({
                        "tile_id": p.tile_id,
                        "row": p.row,
                        "col": p.col,
                    })
                }
            })
            .collect();
        return Some(json!({
            "action": "play_tiles",
            "placements": placements,
        }));
    }

    // 2. Blank-preserving exchange fallback when stuck (capped to prevent exchange loops).
    let bag_count = state.get("bag_count").and_then(Value::as_u64).unwrap_or(0);
    let current_streak = memory
        .tiles_exchange_streak
        .get(seat)
        .map_or(0, |&(_, s)| s);
    if can_exchange && bag_count >= 7 && current_streak < 2 {
        let non_blanks: Vec<RackTile> = rack.iter().copied().filter(|t| !t.is_blank()).collect();
        if !non_blanks.is_empty() {
            let mut counts = [0u8; 26];
            for t in &non_blanks {
                if let Some(ch) = t.letter {
                    counts[(ch - b'A') as usize] += 1;
                }
            }
            let mut sorted = non_blanks;
            sorted.sort_by(|a, b| {
                let pa = exchange_awkwardness(*a, &counts);
                let pb = exchange_awkwardness(*b, &counts);
                pb.cmp(&pa).then_with(|| a.id.cmp(&b.id))
            });
            let pick: Vec<TileId> = sorted
                .iter()
                .take(sorted.len().min(4))
                .map(|t| t.id)
                .collect();
            if let Some(entry) = memory.tiles_exchange_streak.get_mut(seat) {
                entry.1 = current_streak + 1;
            }
            return Some(json!({ "action": "exchange", "tile_ids": pick }));
        }
    }

    if can_pass {
        return Some(json!({ "action": "pass" }));
    }
    None
}

fn exchange_awkwardness(tile: RackTile, counts: &[u8; 26]) -> i32 {
    let Some(ch) = tile.letter else {
        return -1000;
    };
    let dup = if counts[(ch - b'A') as usize] > 1 {
        30
    } else {
        0
    };
    let awkward = if matches!(ch, b'Q' | b'V' | b'W' | b'X' | b'Z' | b'J' | b'K') {
        20
    } else {
        0
    };
    dup + awkward + tile.points
}

fn parse_rules(rules: &Value) -> TilesRulesSnapshot {
    let custom_words = rules
        .get("allow_custom_house_words")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|v| v.as_str().map(str::to_owned))
                .collect()
        })
        .unwrap_or_default();
    let rack_size = rules
        .get("rack_size")
        .and_then(Value::as_u64)
        .unwrap_or(7) as usize;
    let bingo_bonus = rules
        .get("bingo_bonus")
        .and_then(Value::as_i64)
        .unwrap_or(50) as i32;
    TilesRulesSnapshot {
        custom_words,
        rack_size,
        bingo_bonus,
    }
}

fn parse_upper_ascii_letter(v: Option<&Value>) -> Option<u8> {
    let s = v?.as_str()?;
    let b = s.trim().as_bytes().first().copied()?;
    let upper = b.to_ascii_uppercase();
    upper.is_ascii_uppercase().then_some(upper)
}

fn parse_rack(value: &Value) -> Vec<RackTile> {
    value
        .as_array()
        .map(|arr| {
            arr.iter()
                .filter_map(|t| {
                    let id = t.get("id").and_then(Value::as_u64)? as TileId;
                    let letter = parse_upper_ascii_letter(t.get("letter"));
                    let points = t.get("points").and_then(Value::as_i64).unwrap_or(0) as i32;
                    Some(RackTile { id, letter, points })
                })
                .collect()
        })
        .unwrap_or_default()
}

fn parse_bonus(value: Option<&Value>) -> BonusSquare {
    match value.and_then(Value::as_str).unwrap_or("none") {
        "start" => BonusSquare::Start,
        "dl" => BonusSquare::Dl,
        "tl" => BonusSquare::Tl,
        "dw" => BonusSquare::Dw,
        "tw" => BonusSquare::Tw,
        _ => BonusSquare::None,
    }
}

fn parse_board(value: &Value) -> Option<[[BoardCell; BOARD_SIZE]; BOARD_SIZE]> {
    let rows = value.as_array()?;
    if rows.len() != BOARD_SIZE {
        return None;
    }
    let mut board = [[BoardCell {
        bonus: BonusSquare::None,
        tile: None,
    }; BOARD_SIZE]; BOARD_SIZE];
    for (r, row_val) in rows.iter().enumerate() {
        let cols = row_val.as_array()?;
        if cols.len() != BOARD_SIZE {
            return None;
        }
        for (c, cell_val) in cols.iter().enumerate() {
            let bonus = parse_bonus(cell_val.get("bonus"));
            let tile = cell_val
                .get("tile")
                .filter(|v| v.is_object())
                .and_then(|t| {
                    // Prefer `assigned_letter` for blank tiles if present, else `letter`.
                    let letter = parse_upper_ascii_letter(t.get("assigned_letter"))
                        .or_else(|| parse_upper_ascii_letter(t.get("letter")))?;
                    let points = t.get("points").and_then(Value::as_i64).unwrap_or(0) as i32;
                    Some(BoardTile { letter, points })
                });
            board[r][c] = BoardCell { bonus, tile };
        }
    }
    Some(board)
}

fn can_form_word(
    word: &[u8],
    rack_freq: &[u8; 26],
    rack_blanks: u8,
    anchor_letter: Option<u8>,
) -> bool {
    let mut used = [0u8; 26];
    let mut blanks_left = rack_blanks;
    let mut used_anchor = false;
    for &b in word {
        if !(b'A'..=b'Z').contains(&b) {
            return false;
        }
        if let Some(a) = anchor_letter
            && b == a
            && !used_anchor
        {
            used_anchor = true;
            continue;
        }
        let idx = (b - b'A') as usize;
        if used[idx] < rack_freq[idx] {
            used[idx] += 1;
        } else if blanks_left > 0 {
            blanks_left -= 1;
        } else {
            return false;
        }
    }
    true
}

fn custom_lex_entries(custom_words: &[String]) -> Vec<LexEntry> {
    let mut out = Vec::new();
    for raw in custom_words {
        let norm = raw.trim().to_ascii_lowercase();
        let len = norm.len();
        if !(2..=7).contains(&len) || !is_family_safe(&norm) {
            continue;
        }
        let mut bytes = [0u8; 7];
        let mut mask = 0u32;
        for (i, &b) in norm.as_bytes().iter().enumerate() {
            let upper = b - b'a' + b'A';
            bytes[i] = upper;
            mask |= 1u32 << (upper - b'A');
        }
        out.push(LexEntry {
            bytes,
            len: len as u8,
            mask,
        });
    }
    out.sort_unstable_by(|a, b| a.as_bytes().cmp(b.as_bytes()));
    out
}

fn heuristic_word_value(word: &[u8], letter_pts: &[i32; 26]) -> i32 {
    word.iter()
        .map(|&b| letter_pts[(b - b'A') as usize] + 1)
        .sum()
}

fn find_best_move(
    rack: &[RackTile],
    board: &[[BoardCell; BOARD_SIZE]; BOARD_SIZE],
    rules: &TilesRulesSnapshot,
) -> Option<CandidateMove> {
    let lex = lexicon();
    let custom_entries = custom_lex_entries(&rules.custom_words);

    let mut rack_freq = [0u8; 26];
    let mut rack_mask = 0u32;
    let mut rack_blanks = 0u8;
    let mut letter_pts = [0i32; 26];
    for tile in rack {
        if let Some(ch) = tile.letter {
            let idx = (ch - b'A') as usize;
            rack_freq[idx] += 1;
            rack_mask |= 1u32 << idx;
            letter_pts[idx] = letter_pts[idx].max(tile.points);
        } else {
            rack_blanks += 1;
        }
    }

    // Collect occupied cells in deterministic row-major order.
    let mut occupied: Vec<(usize, usize, u8)> = Vec::new();
    for (r, row) in board.iter().enumerate() {
        for (c, cell) in row.iter().enumerate() {
            if let Some(t) = cell.tile {
                occupied.push((r, c, t.letter));
            }
        }
    }

    // Opening move: cover center star (7, 7) with highest-scoring family-safe 2..=7 letter word.
    if occupied.is_empty() {
        let mut best: Option<CandidateMove> = None;
        let check_entry = |entry: &LexEntry, best: &mut Option<CandidateMove>| {
            let len = entry.len as usize;
            if len < 2 || len > rack.len() {
                return;
            }
            if (entry.mask & !rack_mask).count_ones() > u32::from(rack_blanks) {
                return;
            }
            let word = entry.as_bytes();
            if !can_form_word(word, &rack_freq, rack_blanks, None) {
                return;
            }
            let Some(matched) = match_rack_letters(word, rack) else {
                return;
            };
            // Try all horizontal alignments covering center star (7, 7).
            let min_start = CENTER_COORD.saturating_sub(len - 1);
            let max_start = CENTER_COORD.min(BOARD_SIZE - len);
            for start_col in min_start..=max_start {
                let placements: Vec<CandidatePlacement> = matched
                    .iter()
                    .enumerate()
                    .map(|(i, &(tile, letter))| CandidatePlacement {
                        tile_id: tile.id,
                        row: CENTER_COORD,
                        col: start_col + i,
                        assigned_letter: letter,
                        points: tile.points,
                        is_blank: tile.is_blank(),
                    })
                    .collect();
                let score = estimate_opening_score(
                    &placements,
                    board,
                    rules.rack_size,
                    rules.bingo_bonus,
                );
                if best.as_ref().is_none_or(|b| score > b.score) {
                    *best = Some(CandidateMove { placements, score });
                }
            }
        };

        for entry in &lex.entries {
            check_entry(entry, &mut best);
        }
        for entry in &custom_entries {
            check_entry(entry, &mut best);
        }
        return best;
    }

    // Non-empty board: collect frontier anchors evenly across the ENTIRE 15x15 board (rows 0..15).
    const DELTAS: [(isize, isize); 4] = [(-1, 0), (1, 0), (0, -1), (0, 1)];
    let frontier: Vec<(usize, usize, u8)> = occupied
        .iter()
        .copied()
        .filter(|&(r, c, _)| {
            DELTAS.iter().any(|&(dr, dc)| {
                let nr = r as isize + dr;
                let nc = c as isize + dc;
                (0..BOARD_SIZE as isize).contains(&nr)
                    && (0..BOARD_SIZE as isize).contains(&nc)
                    && board[nr as usize][nc as usize].tile.is_none()
            })
        })
        .collect();
    let active_anchors = if frontier.is_empty() {
        occupied
    } else {
        frontier
    };

    const MAX_PRIMARY_ANCHORS: usize = 24;
    let (primary_anchors, fallback_anchors): (Vec<(usize, usize, u8)>, Vec<(usize, usize, u8)>) =
        if active_anchors.len() <= MAX_PRIMARY_ANCHORS {
            (active_anchors, Vec::new())
        } else {
            let mut picked = HashSet::with_capacity(MAX_PRIMARY_ANCHORS);
            let mut primary = Vec::with_capacity(MAX_PRIMARY_ANCHORS);
            for i in 0..MAX_PRIMARY_ANCHORS {
                let idx = (i * (active_anchors.len() - 1)) / (MAX_PRIMARY_ANCHORS - 1);
                if picked.insert(idx) {
                    primary.push(active_anchors[idx]);
                }
            }
            let fallback = active_anchors
                .iter()
                .enumerate()
                .filter(|(idx, _)| !picked.contains(idx))
                .map(|(_, &item)| item)
                .collect();
            (primary, fallback)
        };

    // Pre-filter candidate words per distinct anchor letter once per turn.
    let mut words_for_anchor: [Option<Vec<LexEntry>>; 26] = std::array::from_fn(|_| None);
    let max_word_len = (rack.len() + 1).min(7);
    let anchor_ctx = AnchorFilterCtx {
        lex,
        custom_entries: &custom_entries,
        rack_freq,
        rack_mask,
        rack_blanks,
        letter_pts,
        max_word_len,
    };

    let mut best_move: Option<CandidateMove> = None;

    search_anchors(
        &primary_anchors,
        30,
        &anchor_ctx,
        &mut words_for_anchor,
        rack,
        board,
        rules,
        &mut best_move,
    );
    if best_move.is_none() && !fallback_anchors.is_empty() {
        search_anchors(
            &fallback_anchors,
            14,
            &anchor_ctx,
            &mut words_for_anchor,
            rack,
            board,
            rules,
            &mut best_move,
        );
    }

    // Single-tile hooks adjacent to frontier anchors (handles extensions of long words and tight boards).
    if best_move.as_ref().is_none_or(|b| b.score < 12) {
        let mut checked_cells = HashSet::new();
        try_single_tile_hooks(
            &primary_anchors,
            &mut checked_cells,
            rack,
            board,
            rules,
            &mut best_move,
        );
        if best_move.is_none() && !fallback_anchors.is_empty() {
            try_single_tile_hooks(
                &fallback_anchors,
                &mut checked_cells,
                rack,
                board,
                rules,
                &mut best_move,
            );
        }
    }

    best_move
}

struct AnchorFilterCtx<'a> {
    lex: &'static TilesBotLexicon,
    custom_entries: &'a [LexEntry],
    rack_freq: [u8; 26],
    rack_mask: u32,
    rack_blanks: u8,
    letter_pts: [i32; 26],
    max_word_len: usize,
}

fn candidates_for_anchor<'a>(
    cache: &'a mut [Option<Vec<LexEntry>>; 26],
    ctx: &AnchorFilterCtx<'_>,
    anchor_ch: u8,
) -> &'a [LexEntry] {
    let letter_idx = (anchor_ch - b'A') as usize;
    cache[letter_idx].get_or_insert_with(|| {
        let avail_mask = ctx.rack_mask | (1u32 << letter_idx);
        let mut matched: Vec<LexEntry> = Vec::new();
        for &entry_idx in &ctx.lex.by_letter[letter_idx] {
            let entry = ctx.lex.entries[entry_idx as usize];
            let len = entry.len as usize;
            if len < 2 || len > ctx.max_word_len {
                continue;
            }
            if (entry.mask & !avail_mask).count_ones() > u32::from(ctx.rack_blanks) {
                continue;
            }
            if can_form_word(
                entry.as_bytes(),
                &ctx.rack_freq,
                ctx.rack_blanks,
                Some(anchor_ch),
            ) {
                matched.push(entry);
            }
        }
        for &entry in ctx.custom_entries {
            let len = entry.len as usize;
            if len < 2 || len > ctx.max_word_len || (entry.mask & (1u32 << letter_idx)) == 0 {
                continue;
            }
            if (entry.mask & !avail_mask).count_ones() > u32::from(ctx.rack_blanks) {
                continue;
            }
            if can_form_word(
                entry.as_bytes(),
                &ctx.rack_freq,
                ctx.rack_blanks,
                Some(anchor_ch),
            ) {
                matched.push(entry);
            }
        }
        // Sort highest-value candidates first (deterministic tiebreak by word bytes)
        // and cap extreme 2-blank fanouts so WASM/mobile stay instant.
        matched.sort_unstable_by(|a, b| {
            heuristic_word_value(b.as_bytes(), &ctx.letter_pts)
                .cmp(&heuristic_word_value(a.as_bytes(), &ctx.letter_pts))
                .then_with(|| a.as_bytes().cmp(b.as_bytes()))
        });
        if matched.len() > 320 {
            matched.truncate(320);
        }
        matched
    })
}

#[allow(clippy::too_many_arguments)]
fn search_anchors(
    anchors: &[(usize, usize, u8)],
    early_stop: i32,
    ctx: &AnchorFilterCtx<'_>,
    cache: &mut [Option<Vec<LexEntry>>; 26],
    rack: &[RackTile],
    board: &[[BoardCell; BOARD_SIZE]; BOARD_SIZE],
    rules: &TilesRulesSnapshot,
    best_move: &mut Option<CandidateMove>,
) {
    for &(anchor_r, anchor_c, anchor_ch) in anchors {
        let candidates = candidates_for_anchor(cache, ctx, anchor_ch);
        for entry in candidates {
            let word = entry.as_bytes();
            let len = word.len();
            for (pos, &ch) in word.iter().enumerate() {
                if ch != anchor_ch {
                    continue;
                }
                // Horizontal placement along row = anchor_r
                if anchor_c >= pos && (anchor_c - pos) + len <= BOARD_SIZE {
                    let start_c = anchor_c - pos;
                    if let Some(mv) =
                        validate_word_placement(word, anchor_r, start_c, 0, 1, rack, board, rules)
                        && best_move.as_ref().is_none_or(|b| mv.score > b.score)
                    {
                        let score = mv.score;
                        *best_move = Some(mv);
                        if score >= early_stop {
                            return;
                        }
                    }
                }
                // Vertical placement along col = anchor_c
                if anchor_r >= pos && (anchor_r - pos) + len <= BOARD_SIZE {
                    let start_r = anchor_r - pos;
                    if let Some(mv) =
                        validate_word_placement(word, start_r, anchor_c, 1, 0, rack, board, rules)
                        && best_move.as_ref().is_none_or(|b| mv.score > b.score)
                    {
                        let score = mv.score;
                        *best_move = Some(mv);
                        if score >= early_stop {
                            return;
                        }
                    }
                }
            }
        }
    }
}

fn try_single_tile_hooks(
    anchors: &[(usize, usize, u8)],
    checked_cells: &mut HashSet<usize>,
    rack: &[RackTile],
    board: &[[BoardCell; BOARD_SIZE]; BOARD_SIZE],
    rules: &TilesRulesSnapshot,
    best_move: &mut Option<CandidateMove>,
) {
    const DELTAS: [(isize, isize); 4] = [(-1, 0), (1, 0), (0, -1), (0, 1)];
    for &(r, c, _) in anchors {
        for &(dr, dc) in &DELTAS {
            let nr = r as isize + dr;
            let nc = c as isize + dc;
            if !(0..BOARD_SIZE as isize).contains(&nr) || !(0..BOARD_SIZE as isize).contains(&nc) {
                continue;
            }
            let nr = nr as usize;
            let nc = nc as usize;
            if board[nr][nc].tile.is_some() || !checked_cells.insert(nr * BOARD_SIZE + nc) {
                continue;
            }
            let mut seen_letters = [false; 26];
            for tile in rack {
                let letters: &[u8] = match tile.letter {
                    Some(ref ch) => {
                        if seen_letters[(*ch - b'A') as usize] {
                            continue;
                        }
                        seen_letters[(*ch - b'A') as usize] = true;
                        std::slice::from_ref(ch)
                    }
                    None => b"SEARTOIND",
                };
                for &letter in letters {
                    let p = CandidatePlacement {
                        tile_id: tile.id,
                        row: nr,
                        col: nc,
                        assigned_letter: letter,
                        points: tile.points,
                        is_blank: tile.is_blank(),
                    };
                    if let Some(mv) = validate_exact_placements(&[p], board, rules)
                        && best_move.as_ref().is_none_or(|b| mv.score > b.score)
                    {
                        *best_move = Some(mv);
                    }
                }
            }
        }
    }
}

fn match_rack_letters(word: &[u8], rack: &[RackTile]) -> Option<Vec<(RackTile, u8)>> {
    let mut used = vec![false; rack.len()];
    let mut out = Vec::with_capacity(word.len());
    for &ch in word {
        if let Some(idx) = rack
            .iter()
            .enumerate()
            .position(|(i, t)| !used[i] && t.letter == Some(ch))
        {
            used[idx] = true;
            out.push((rack[idx], ch));
        } else if let Some(b_idx) = rack
            .iter()
            .enumerate()
            .position(|(i, t)| !used[i] && t.is_blank())
        {
            used[b_idx] = true;
            out.push((rack[b_idx], ch));
        } else {
            return None;
        }
    }
    Some(out)
}

#[allow(clippy::too_many_arguments)]
fn validate_word_placement(
    word: &[u8],
    start_row: usize,
    start_col: usize,
    dr: usize,
    dc: usize,
    rack: &[RackTile],
    board: &[[BoardCell; BOARD_SIZE]; BOARD_SIZE],
    rules: &TilesRulesSnapshot,
) -> Option<CandidateMove> {
    let len = word.len();
    // Fast reject if immediately preceded or followed by an existing tile along the axis.
    if dr == 0 && start_col > 0 && board[start_row][start_col - 1].tile.is_some() {
        return None;
    }
    if dc == 0 && start_row > 0 && board[start_row - 1][start_col].tile.is_some() {
        return None;
    }
    let after_r = start_row + dr * len;
    let after_c = start_col + dc * len;
    if after_r < BOARD_SIZE && after_c < BOARD_SIZE && board[after_r][after_c].tile.is_some() {
        return None;
    }

    let mut used = vec![false; rack.len()];
    let mut placements = Vec::new();
    for (i, &wanted) in word.iter().enumerate() {
        let r = start_row + dr * i;
        let c = start_col + dc * i;
        if let Some(existing) = board[r][c].tile {
            if existing.letter != wanted {
                return None;
            }
        } else if let Some(idx) = rack
            .iter()
            .enumerate()
            .position(|(k, t)| !used[k] && t.letter == Some(wanted))
        {
            used[idx] = true;
            let t = rack[idx];
            placements.push(CandidatePlacement {
                tile_id: t.id,
                row: r,
                col: c,
                assigned_letter: wanted,
                points: t.points,
                is_blank: false,
            });
        } else if let Some(b_idx) = rack
            .iter()
            .enumerate()
            .position(|(k, t)| !used[k] && t.is_blank())
        {
            used[b_idx] = true;
            let t = rack[b_idx];
            placements.push(CandidatePlacement {
                tile_id: t.id,
                row: r,
                col: c,
                assigned_letter: wanted,
                points: t.points,
                is_blank: true,
            });
        } else {
            return None;
        }
    }

    if placements.is_empty() {
        return None;
    }
    validate_exact_placements(&placements, board, rules)
}

fn validate_exact_placements(
    placements: &[CandidatePlacement],
    board: &[[BoardCell; BOARD_SIZE]; BOARD_SIZE],
    rules: &TilesRulesSnapshot,
) -> Option<CandidateMove> {
    if placements.is_empty() {
        return None;
    }
    let mut placed_map: HashMap<usize, CandidatePlacement> =
        HashMap::with_capacity(placements.len());
    for &p in placements {
        placed_map.insert(p.row * BOARD_SIZE + p.col, p);
    }

    let letter_at = |r: isize, c: isize| -> Option<u8> {
        if !(0..BOARD_SIZE as isize).contains(&r) || !(0..BOARD_SIZE as isize).contains(&c) {
            return None;
        }
        let ru = r as usize;
        let cu = c as usize;
        if let Some(p) = placed_map.get(&(ru * BOARD_SIZE + cu)) {
            return Some(p.assigned_letter);
        }
        board[ru][cu].tile.map(|t| t.letter)
    };

    let extract_word = |sr: usize, sc: usize, dr: isize, dc: isize| -> Option<(String, i32)> {
        let mut r = sr as isize;
        let mut c = sc as isize;
        while letter_at(r - dr, c - dc).is_some() {
            r -= dr;
            c -= dc;
        }
        let mut word = String::new();
        let mut sum = 0i32;
        let mut word_mult = 1i32;
        while let Some(ch) = letter_at(r, c) {
            word.push(ch as char);
            let ru = r as usize;
            let cu = c as usize;
            if let Some(p) = placed_map.get(&(ru * BOARD_SIZE + cu)) {
                let mut pts = p.points;
                match board[ru][cu].bonus {
                    BonusSquare::Dl => pts *= 2,
                    BonusSquare::Tl => pts *= 3,
                    BonusSquare::Dw | BonusSquare::Start => word_mult *= 2,
                    BonusSquare::Tw => word_mult *= 3,
                    BonusSquare::None => {}
                }
                sum += pts;
            } else if let Some(existing) = board[ru][cu].tile {
                sum += existing.points;
            }
            r += dr;
            c += dc;
        }
        if word.len() >= 2 {
            Some((word, sum * word_mult))
        } else {
            None
        }
    };

    let mut formed_words: Vec<(String, i32)> = Vec::new();
    if placements.len() == 1 {
        let p = placements[0];
        if let Some(h) = extract_word(p.row, p.col, 0, 1) {
            formed_words.push(h);
        }
        if let Some(v) = extract_word(p.row, p.col, 1, 0) {
            formed_words.push(v);
        }
    } else {
        let same_row = placements.iter().all(|p| p.row == placements[0].row);
        if same_row {
            if let Some(main) = extract_word(placements[0].row, placements[0].col, 0, 1) {
                formed_words.push(main);
            }
            for p in placements {
                if let Some(cross) = extract_word(p.row, p.col, 1, 0) {
                    formed_words.push(cross);
                }
            }
        } else {
            if let Some(main) = extract_word(placements[0].row, placements[0].col, 1, 0) {
                formed_words.push(main);
            }
            for p in placements {
                if let Some(cross) = extract_word(p.row, p.col, 0, 1) {
                    formed_words.push(cross);
                }
            }
        }
    }

    if formed_words.is_empty() {
        return None;
    }
    for (word, _) in &formed_words {
        if !is_family_safe(word) || !crate::tiles::is_valid_word(word, &rules.custom_words) {
            return None;
        }
    }

    let bingo = if placements.len() >= rules.rack_size {
        rules.bingo_bonus
    } else {
        0
    };
    let total = formed_words.iter().map(|(_, s)| *s).sum::<i32>() + bingo;
    Some(CandidateMove {
        placements: placements.to_vec(),
        score: total,
    })
}

fn estimate_opening_score(
    placements: &[CandidatePlacement],
    board: &[[BoardCell; BOARD_SIZE]; BOARD_SIZE],
    rack_size: usize,
    bingo_bonus: i32,
) -> i32 {
    let mut sum = 0i32;
    let mut word_mult = 1i32;
    for p in placements {
        let mut pts = p.points;
        match board[p.row][p.col].bonus {
            BonusSquare::Dl => pts *= 2,
            BonusSquare::Tl => pts *= 3,
            BonusSquare::Dw | BonusSquare::Start => word_mult *= 2,
            BonusSquare::Tw => word_mult *= 3,
            BonusSquare::None => {}
        }
        sum += pts;
    }
    sum * word_mult + if placements.len() >= rack_size { bingo_bonus } else { 0 }
}
