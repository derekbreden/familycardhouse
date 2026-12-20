# Five-Game Rule & Table-Physics Audit

Code-grounded Game-Insider audits across **Rolling Green Shuffle**, **Nerts**, **Cribbage**, **Bridge**, and **Tiles** — auditing each Rust engine (`crates/fch-games/src/`), Web renderer (`web/games/`), host setup (`web/app.js`), iOS SwiftUI view (`mobile/ios/FCHMobile/Views/Games/`), and Solo AI (`web/solo/`, `SoloTableDriver.swift`) against [bars/ux/README.md](README.md) and [bars/ux/personas.md](personas.md).

> [!IMPORTANT]
> **Status boundary:** This audit records verified defects and open family rule questions. Speculative rule changes in the other five Rust engines wait for founder sign-off on the open questions below before engine code is rewritten. Obvious host-setup corruption bugs (`web/app.js` `?? true` / `?? spec.min`) are fixed in Phase 3's 3-tier `web/rules-ui.js`.

---

## Cross-Game Systemic Findings

Four recurring classes of failure appear across nearly all five games (independent of individual rule bugs):

1. **Decisionless jump-cuts & invisible final beats (fails the Head-Turn Check):**
   - **Bridge:** Card 4 of every trick (including Trick 13) clears in 0 ms on Web and iOS (`bridge.rs:1609-1625`, `bridge.js:293-310`, `BridgeGameView.swift:678-721`).
   - **Cribbage:** `CutForDealer`, `His Heels`, pegging `31`, `Go`, and `Last Card` wipe the pile in 0 ms — while `VerifiedAuto` Show halts for 3–5 pointless tap-to-advance clicks and throws away `ScoreItem.card_ids` combo highlights.
   - **Tiles:** Neither Web nor iOS renders `last_challenge_lookup`, `challenge_history`, or `endgame_adjustments` (and iOS never renders `snapshot.summary`), so invalid words vanish silently back to the rack in default auto-challenge mode.
   - **Nerts & Rolling Green:** Full DOM teardown (`root.replaceChildren()`) on every real-time opponent update breaks live clicks and kills continuous wash dragging mid-gesture.
2. **Multi-generation input gaps across all 5 games:** Clicking a primed card a second time **deselects** it instead of committing on Nerts, Rolling Green, Cribbage, and Bridge (`common.js:535-539`, `PlayingCardArtwork.swift:576-632`), and none of the five games yet implement desktop double-click, desktop click-and-swipe-up, or tablet swipe-up card play.
3. **Critical safety & playability bugs ready for immediate fix (no rule ambiguity):**
   - **Tiles Solo AI profanity/slur blocker (App Store + family trust):** `SoloTableDriver.swift:1732-2104` hardcodes racial slurs and profanity into `curatedTilesWords` (plus 77 words not even in ENABLE1), and Web Solo (`crates/fch-games/examples/solo.rs:91-94`) feeds raw unfiltered ENABLE1 straight to the `Grandpa` bot.
   - **Tiles iOS blank tile wire bug:** `TilesGameView.swift:704-706` sends `"blank_letter"` instead of `"assigned_letter"`, breaking every blank tile on iOS.
   - **Cribbage game-end stranding:** `cribbage.rs:265` emits `phase: "finished"`, while both `web/games/cribbage.js:333` and `CribbageGameView.swift:72` check `"game_over"`, making `Play Again` dead code at 121. Also iPad `CutStarter` sends out-of-range indices (`40, 44`).
   - **Bridge sticky `selectedLevel` trap:** Both `web/games/bridge.js:19,88` and `BridgeGameView.swift:19,265-284` fail to reset `selectedLevel` on new deals — after a 4-level contract on Deal 1, tapping `♥` on Deal 2 immediately commits `4♥`.
   - **Nerts deck-back collapse:** Engine assigns 8 distinct backs (`nerts.rs:25-27`), while Web and iOS only style 4 (and don't even match `"forest"`), giving two seats identical burgundy in default 4-player play.
   - **Lobby default corruption (fixed in `web/rules-ui.js`):** Old `web/app.js:571,595` defaulted unsaved checkboxes to `true` (re-enabling Pitch `low_to_captor`) and unsaved numbers to `spec.min` (setting Nerts `target_score` to `25` instead of `100`, and Rolling Green `hand_size` to `4` instead of `7`).
4. **Score-sheet fidelity gaps:** Nerts 6–8 player paper pads collide on 375px phones and drop `+1 / -2` round math; Tiles drops cross-words and hides final leftover racks; Bridge T-pad draws phantom cumulative game lines in Chicago mode; Cribbage Web pegboard freezes pegs from 0–6 and emits a sparse 64-row zigzag tally.

---

## 1. Rolling Green Shuffle

**Files audited:** `crates/fch-games/src/rolling_green.rs`, `web/games/rolling_green.js`, `mobile/ios/FCHMobile/Views/Games/RollingGreenGameView.swift`, `mobile/ios/Packages/FCHMobileCore/Sources/FCHMobileCore/RollingGreenEngine.swift`.

### Proposed underlying principles
1. **The communal wash is part of the game, not a chore meter.** Everyone can push and swirl the 4+ face-down decks simultaneously with no turn lock and no fake "wash energy" quota.
2. **Physical conservation, multi-deck identity, and strict secrecy.** Every card across 4–8 decks keeps a distinct `CardId`, persistent deck back, and continuous spatial pose `(x, y, angle, z_order)` with zero hidden face leaks.
3. **Hold unobserved play rules honestly open.** Never present invented rummy/trick gameplay or authoritative "Quick Rules" as settled family rules until the real game is observed.

### Verified bugs, invented rules & platform divergences
- **Invented gameplay contradicting [docs/games.md](../../docs/games.md#five-other-games-that-shape-the-design):** `rolling_green.rs` invents a 3-phase rummy/center-claim game (`PlayMeld`, `PlayToCenter`, `ClaimCenter`, `wash_energy_target: 100`, and an invented scoring formula `melded + captured + 5_out - hand_left`), while `TableRoomView.swift:1221-1226` prints authoritative Quick Rules teaching *"3-of-a-kind sets or runs"* even though `handle_play_meld` (`578-668`) performs zero set/run validation and accepts any `>= 1` cards!
- **4-way divergence:** `RollingGreenEngine.swift` is dead orphaned code (44 cards, continuous physics, plaintext faces) unused by `RollingGreenGameView.swift`. Web (`rolling_green.js:151`) caps rendering at 110 cards and passes **radians into CSS `rotate(...deg)`** (`line 156`), leaving every card upright at `-3°..+3°`. Both Web (`:nth-child(4n+k)`) and iOS (`idx % 4`) flicker deck-back colors because `CircleCardView` omits `deck_index`.
- **Broken continuous wash & race-prone `End Round`:** `rolling_green.js:49,131-149` destroys `.wash-arena` on every `push_wash` update, killing continuous drag-washing after one `0.06` step; both Web Solo and iOS Solo freeze AI tablemates during `wash`. Web `Confirm End Round` is keyed to `view.version`, so concurrent real-time plays silently cancel the confirm button under your cursor.
- **Unwired engine actions & missing manual scoring:** `end_round.round_scores`, `finish_session`, `revealed_hands`, and `draw_from_circle.card_id` are completely unwired in both Web and iOS (sessions with `target_score: None` can never end). Once `play` starts, both UIs throw away the spatial felt circle and replace it with a generic stacked draw pile.

### Open family questions for Derek
1. **What actually happens after the wash?** Once 4+ decks are swirled face-down in the green circle, how do players get cards, is play turn-based or simultaneous, what is a legal play (sets/runs, matching, tricks, shedding, or something else), and what ends a hand?
2. **Circle persistence & reach:** During play, do players draw directly from specific locations in the open circle (and can everyone reach the whole circle or just their side)? Between hands, do untouched cards stay put while played cards toss back in?
3. **Decks & jokers:** How many decks are standard (4+, or scaling by player count), are jokers in or out (and if in, equal or wild), and do deck backs matter?
4. **Scoring:** Do you keep running scores on the plain crossed-out paper pad (high wins, low wins, card point values), count hands won, or play hand-to-hand without a running score?

---

## 2. Nerts

**Files audited:** `crates/fch-games/src/nerts.rs`, `web/games/nerts.js`, `mobile/ios/FCHMobile/Views/Games/NertsGameView.swift`, `SoloTableDriver.swift`.

### Proposed underlying principles
1. **Zero turn locks, atomic center foundations, distinct physical decks.** Each player brings a unique-backed 52-card deck (`2–8` players), duplicate Aces open parallel center foundations, and simultaneous foundation races resolve atomically without dropping or duplicating cards.
2. **One-gesture speed ergonomics.** Zero-choice foundation plays (Ace → center, or card → only open matching foundation) should fire cleanly on slow click-click, fast double-click, drag/swipe-up, or phone thumb tap without crossing the screen.
3. **Peripheral Nerts-pile urgency & honest deadlock recovery.** Players read 3–2–1 Nerts warnings at a glance, completed King piles clear out of the live center lane, deadlocks cycle cleanly, and 2–8 player scores stay legible on the crossed-out paper pad with `+1 / −2` math visible.

### Verified bugs & friction
- **Deck backs collapse from 8 to 4:** Engine assigns 8 backs (`crimson, navy, forest, amber, plum, teal, copper, slate`; `nerts.rs:25-27`), but Web (`nerts.js:20-33`) and iOS (`NertsGameView.swift:37-44`) only implement 4 and don't match `"forest"`, giving two seats identical burgundy even in default 4-player play.
- **4 `VoteStuck` bugs:** (a) Silent no-op when `stock + waste <= 1` (`nerts.rs:673-688`, no way to end a deadlocked empty-stock round); (b) inconsistent waste gathering (`stock.len() <= 1` vs `>= 2`); (c) cannot un-vote stuck, Web leaves `stuckBtn` enabled so re-clicking triggers an error, iOS hides the button leaving zero stuck indicator; (d) both iOS (`SoloTableDriver.swift:701-722`) and Web (`opponents.mjs:134-135`) bots loop `flip_stock` forever and never initiate `vote_stuck` (leaving work-freeing and stuck logic dead code in Swift).
- **Live speed-play blockers:** Web tears down the full DOM (`root.replaceChildren()`) on every opponent update (dropping clicks and resetting horizontal scroll); completed `A..K` foundations never clear/collapse (up to 32 piles in one row at 8 players); clicking a selected card a 2nd time deselects instead of playing to an unambiguous foundation; tapping anywhere above the bottom card of a work column abandons your Nerts pick (`nerts.js:259`, `NertsGameView.swift:493`).
- **Duplicate/broken UI states:** Both Web and iOS render two simultaneous `NERTS!` buttons at 0 cards; `NertsGameView.swift:110-128` puts up to 7 opponent chairs into a non-scrolling `HStack`; `NertsGameView.swift:548-561` sends `next_round` after `GameOver`; Web hardcodes 3-card waste fan and shows a solid card back when `stock == 0`; recycling empty stock takes 2 clicks.
- **6–8 player score pad collisions:** On 375px phones, 8 columns squeeze into `~38–44px` with `19–22px` bold totals that overlap adjacent columns, and both UIs discard `foundation_cards` / `remaining_nerts` round math (`note: nil`).

### Open family questions for Derek
1. **Calling "NERTS!" at zero:** Should clearing your last Nerts card stop the round automatically, or keep a manual `NERTS!` shout button (letting someone risk throwing one more card before calling — or letting a faster player call first)?
2. **Work-pile splitting & empty spaces:** Can you split a work column mid-stack (moving only the bottom 2 of 4 cards), or must a work column move as a whole unit? And can *any* card fill an empty work space, or only your Nerts pile (or auto-fill from Nerts)?
3. **Table deadlock ("everyone stuck"):** When nobody can move, does your family move 1 card from top to bottom of each stock (current engine), flip 1 card off stock, or score and end the round when nobody has cards left to cycle?
4. **Match end & next-round start:** Are 13-card pile and 100-point target your defaults? On a tie at `100+`, shared win or tiebreaker round — and between rounds, should any click deal immediately or wait for a table ready-check so nobody gets a jump start?

---

## 3. Cribbage

**Files audited:** `crates/fch-games/src/cribbage.rs`, `web/games/cribbage.js`, `mobile/ios/FCHMobile/Views/Games/CribbageGameView.swift`, `SoloTableDriver.swift`.

### Proposed underlying principles
1. **Strict chronological pegging out — 121 (or 61) wins on the spot.** `His Heels` → pegging → Show clockwise from eldest hand to dealer, then crib; hitting the target hole ends the game immediately before later hands count.
2. **Pause only for real choices; pace scoring beats visibly.** Never jump-cut past `CutForDealer`, `His Heels`, `31`, `Go`, or `Last Card` — and never force tap-to-advance clicks during `VerifiedAuto` Show when cards can highlight their own combinations (*15s, pairs, runs, flush, nobs*) clearly and slowly.
3. **Truthful pegboard across 2, 3, and 4 players on every screen.** One legible walnut track (accurate to 121 or 61 holes) opening into a clean unlined Peg Tally.

### Verified bugs & friction
- **Cross-platform game-end stranding (`phase: "finished"` vs `"game_over"`):** `cribbage.rs:265` emits `"finished"`, while Web (`cribbage.js:333`) and iOS (`CribbageGameView.swift:72`) check `"game_over"` — leaving a blank arena on Web and making `Play Again` dead code on iOS!
- **iPad `CutStarter` crash (`CribbageGameView.swift:407,419-423`):** Wide cut fan sends indices up to `44`, exceeding deck lengths `40` (2P), `36` (3P), and `32` (4P) and failing with `"Starter cut index out of range."`.
- **61-hole skunk & board bugs:** `cribbage.rs:59-74` checks `front_peg < 30` (letting `30` avoid skunk instead of requiring `31`) and invents a 15-hole double-skunk; `skunk_status` is never shown on Web or iOS. Web (`cribbage.js:116`) hardcodes `START 30 60 90 · S 61` on a 61-hole game and freezes the front peg at `5.4%` for scores `0..=6` (`120-123`).
- **`CountAloud` + `Muggins` bugs:** iOS Solo AI (`SoloTableDriver.swift:807`) only rejects *under-claims* (`claimed < exact`), letting humans claim `29` on a `0`-point hand! Web Solo AI (`opponents.mjs:121`) breaks on `CountAloud`. Over-claim rejection is overloaded onto `"Muggins!"`, and neither UI displays `muggins_by`, `muggins_points`, or `claimed_points`. `claimedPoints` state leaks across hands/crib on both Web and iOS.
- **Decisionless jump-cuts & click fatigue:** `CutForDealer`, `His Heels`, `31`, `Go`, and `Last Card` wipe the table in 0 ms; `handle_go` omits `pegging_log` (no `+1` badge on iOS); `VerifiedAuto` Show forces 3–5 meaningless `Count Hand/Crib` clicks while discarding `ScoreItem.card_ids` combo highlights; any seat can prematurely advance another seat's Show (`can_advance_show: true` for all seats).
- **3P/4P & phone defects:** iOS gives tracks 1 and 2 identical ivory pegs in 3P, fails to rotate opponent seats clockwise, and treats partner's crib as opponent's in 4P AI (`SoloTableDriver.swift:753`). Web pegboard starves down to `~149px` on a 375px phone and produces a sparse 64-row zigzag Peg Tally (`cribbage.rs:554` also truncates tally history at 64 events).

### Open family/house questions for Derek
1. **Count-Aloud, Muggins & over-claims:** Should **Muggins** (stealing missed points) be a separate toggle under Count-Aloud so families can count aloud cooperatively without stealing — and if someone over-claims and opponents accept, should the board let it stand (pure table honor) or refuse illegal over-counts?
2. **Forced `Go` during pegging:** When a player has zero legal cards under 31, should the table **auto-announce "Go"** with a clear slow tabletop beat (eliminating 1–3 consecutive decisionless clicks in 4P), or keep a manual `"Say Go"` button?
3. **Opening cut & rematches:** Should Solo / newcomer launches jump straight into dealt cards (like Solo Pitch), and on a rematch should the loser of the previous game deal automatically instead of re-cutting?
4. **His Heels & 61-hole Skunk:** Confirm standard rules — **His Heels (+2) can peg out at 121**, and on a **61-hole** short game single Skunk is at `<= 30` (must pass 30 to reach 31) with no Double Skunk.

---

## 4. Bridge

**Files audited:** `crates/fch-games/src/bridge.rs`, `web/games/bridge.js`, `mobile/ios/FCHMobile/Views/Games/BridgeGameView.swift`, `PaperScorePadView.swift`, `SoloTableDriver.swift`.

### Proposed underlying principles
1. **Visibility and permission are separate physical laws.** Opening lead hits the felt before dummy exposes; once exposed, all four seats see dummy's 13 cards, only declarer moves them, and exposed information can never be un-seen.
2. **Scoring format, vulnerability, and paper T-pad tell the exact same truth.** Chicago, Rubber, or Duplicate must follow its real vulnerability rotation, part-score carryover, honors, and undertrick table — matching every line drawn on the cream `WE | THEY` T-pad.
3. **Unmistakable active-hand ownership & trick breathing.** Because declarer plays two physical hands across the table, both the traveling beacon *and* the active hand (own fan vs. exposed dummy) must be obvious on a head-turn, card 4 of every trick must breathe before gathering, and standard multiplayer play has no casual undo.

### Verified bugs & friction
- **`allow_undo_agreement: true` default & broken undo semantics:** Defaults to `true` (`bridge.rs:47`) with zero UI toggle to turn it off, allows a single opponent (or Dummy!) to approve undo (`1334-1342`), and **undoes across the opening lead to re-hide dummy's 13 exposed cards** (`2375-2389`).
- **Chicago mode is Duplicate scoring mislabeled as Chicago:**
  - `bridge.rs:716-721` rotates vulnerability `None / NS / EW / Both`, which is **inverted** vs. official Chicago (`None / Dealer / Dealer / Both` — East dealing marks NS vulnerable!).
  - No part-score carryover (`+50` Duplicate instant partial instead), no 4-deal cap by default (`deals_per_match: None`), and passed-out deals consume a deal instead of redealing by the same dealer.
  - Meanwhile, both T-pads (`common.js:1199`, `PaperScorePadView.swift:796`) draw **phantom cumulative game lines** at `>= 100` in Chicago!
- **Rubber undertricks & missing honors:** Rubber mode erroneously applies Duplicate's 300-pt 4th+ NV doubled undertrick jump (`bridge.rs:624-626`) instead of Rubber's flat 200; honors (`+100` / `+150`) are completely unimplemented despite pad comments claiming them.
- **Sticky `selectedLevel` misbid trap (Web + iOS):** Neither `bridge.js:19,88` nor `BridgeGameView.swift:19,265-284` resets `selectedLevel` on new deals — after a 4-level contract, Deal 2 opens with level `4` selected, so tapping `♥` commits an irrevocable `4♥`.
- **Dummy display & active-hand ambiguity:** When **YOU are Dummy**, Web renders your 13 cards twice (center + bottom fan) and both Web and iOS leave your hand tappable; East/West Dummy renders unlabeled below North; Dummy's columns have zero active frame/highlight when Dummy leads (all 4th cards of every trick also vanish in 0 ms on Web and iOS).
- **Broken Claim negotiation:** Claimant's cards stay hidden during `pending_claim` (forcing blind acceptance); defender claims require Dummy's vote; Web has zero UI to propose/accept/reject claims; iOS can't propose a claim; Solo deadlocks on human claims while iOS AI blindly accepts any fraudulent claim (`SoloTableDriver.swift:1059`).
- **iOS raw seat IDs & Solo AI:** iOS prints raw opaque host `seat.id` strings in live rooms (`BridgeGameView.swift:326,464,704`); Web Solo bots never respond, raise, or overcall and lead trump blindly (`opponents.mjs:79-97`).

### Open house questions for Derek
1. **Default Bridge format:** Should Bridge default to **true 4-deal Chicago** (Dealer vulnerable on Deals 2 & 3, part-score carryover across the 4 deals, `+100` unfinished partial on Deal 4), **classic Rubber Bridge** (best of 3 games, `700`/`500` rubber bonus), or **Duplicate/instant scoring** (`+50` partial, no carryover, `None/NS/EW/Both`)?
2. **Honors bonuses:** Should traditional honors (`+100` for 4 trump honors; `+150` for 5 trump honors or 4 Aces in NT) be on by default, or off by default as a Tier 2 house option?
3. **Passed-out deals in Chicago:** Redeal by the same dealer without consuming one of the 4 deals (official Chicago), or record a 0-point deal and rotate?
4. **Takebacks vs. strict no-undo:** Flip `allow_undo_agreement` to **`false` by default** — keep an opt-in Tier 3 teaching/friendly-table takeback (strictly blocked once dummy or a new card is exposed, requiring both opponents), or remove multiplayer undo from Bridge altogether?

---

## 5. Tiles

**Files audited:** `crates/fch-games/src/tiles.rs`, `web/games/tiles.js`, `mobile/ios/FCHMobile/Views/Games/TilesGameView.swift`, `web/solo/words.mjs`, `SoloTableDriver.swift`.

### Proposed underlying principles
1. **Zero pre-submit validity spoilers.** Placement validates only board geometry; never tint staged words green/red or disable `Play Word` based on the dictionary.
2. **Free challenges with shared lookup visibility.** Every submitted play can be checked cleanly at zero penalty; by default every move is checked and **both players see the exact word-by-word lookup result**. Invalid words return to the rack (blanks reset), score 0, and forfeit the turn.
3. **Honest endgame accounting & board legibility built for counting aloud.** Leftover racks reveal face-up at game end; tile point values and underlying bonus squares (`2L`/`3L`/`2W`/`3W`/`★`) remain readable even *after* a tile lands, enabling optional **Count-Aloud Shared Paper Scorekeeping** alongside automatic scoring.
4. **Original FCH board, clean offline dictionary, subtle progressive enhancement.** Extra `Q`/`Z`/`X` tiles, Count-Aloud shared paper pad, and custom house words sit behind progressive disclosure rather than setup walls.

### Verified bugs & friction
- **CRITICAL — Solo AI plays racial slurs & profanity (App Store + family-trust blocker):** `SoloTableDriver.swift:1732-2104` hardcodes slurs and explicit profanity in `curatedTilesWords` (plus 77 words absent from ENABLE1), and Web Solo (`crates/fch-games/examples/solo.rs:91-94`) feeds raw ENABLE1 `<= 5`-letter words (including slurs) straight to the `Grandpa` bot.
- **CRITICAL — iOS cannot play blank tiles:** `TilesGameView.swift:704-706` sends `"blank_letter"` instead of `"assigned_letter"`, causing every human blank play on iOS to error while wiping the staged tiles.
- **Shared lookup completely invisible in default mode:** Neither `web/games/tiles.js` nor `TilesGameView.swift` reads or renders `last_challenge_lookup`, `challenge_history`, or `endgame_adjustments` — and iOS never renders `snapshot.summary` (while mobile Web hides `.game-center-summary` at `<= 640px`). In default mode on iOS, invalid words vanish back to the rack silently.
- **Manual-challenge mode broken on Web & leaky in Rust:** `web/games/tiles.js:29` checks `view.phase === 'playing'`, locking out board play during `'pending_challenge'`; `tiles.rs:733` draws replacement tiles *before* an opponent can challenge (letting the player peek before rollback); any single opponent in 3–4 player can unilaterally `accept` and end the game (`949-963`).
- **Turn-1 4× word exploit on original board:** `(0, 4)` puts `DW` only 4 squares from `Start (7, 7)`, letting any 5-letter opener stack `ST (2W) × DW (2W) = 4×` on Move 1 (`tiles.rs:93-108`).
- **Dictionary & endgame gaps:** Offline public-domain ENABLE1 (1997, clean license) + 15-word supplement is missing `"oi"` and everyday modern words (`blog, email, wifi, app, spam, udon, soba`); `MAX_CONSECUTIVE_PASSES = 6` ignores seat count (only 1.5 rounds in 4P); opponents' leftover racks are never exposed even when `finished == true`; `web/games/tiles.js:82` (`Math.max(..., 0)`) fails to circle a negative winner.
- **Count-Aloud & board ergonomics blockers:**
  - Bonus squares (`2L`/`3L`/`2W`/`3W`) are completely covered once tiles land, and `PlacedTile.move_number` is never highlighted (fails Head-Turn Check and makes counting aloud hard on an original board).
  - Tile point subscripts drop to `8px @ 0.74` opacity on desktop Web (no zoom at `>= 920px`), `6px` on mobile Web, and `5.9pt` on iPhone (no pinch-zoom on iOS).
  - Web staged tiles tint mint green (mimicking a validity spoiler); blank-tile picker on Web has no Cancel button; optimistic draft wipe destroys a laid word on geometry errors; iOS `Pass` uses a condescending modal dialog; neither Web nor iOS supports drag-to-reorder rack tiles or drag-to-board placement.
  - iOS Solo AI discards 0-point blank tiles *first* when exchanging (`SoloTableDriver.swift:1306`) and ignores the top half of the board once >14 tiles are placed (`1409`).
- **Dead setup toggle:** `free_challenges` does nothing while `auto_challenge_all_words: true` (now hidden contextually in `web/rules-ui.js`).

### Engine & UI pieces mapped for optional Count-Aloud Shared Paper Scorekeeping
- **Engine (`tiles.rs`):** Add `scoring_mode: Automatic | CountAloud`; in `CountAloud`, omit auto-calculated points from summaries/lookups, add `RecordScore` / `CorrectScore` callable by any seated player so either person can hold the pen, expose `final_racks` at game end, and optionally offer an opt-in `RevealMoveMath` breakdown only when requested.
- **UI (Web + Native):** Highlight `placed.move_number == state.move_number`, keep underlying bonus markers (`2L`/`3L`/`2W`/`3W`) visible on a subtle corner/rim under staged and last-played tiles, make tile values high-contrast with zoom everywhere, and let either player type the tallied total straight onto the shared crossed-out paper pad.

### Open family questions for Derek
1. **Extra high-value tiles recipe:** Do you add an **equal set** (`+1` each of `Q, Z, X` → 103 tiles, or `+2` each → 106 tiles), or **different per-letter counts** (or extra `J`/blanks)? And are `5 S` + `5 U` (with `11 E` / `8 I`) in our base 100-tile bag right for you?
2. **Dictionary & modern/house words:** Should we expand the offline supplement to include `"oi"` + modern everyday words (`email, wifi, blog, app, soba, udon`, etc.), filter slurs out of AI play immediately (and optionally out of the dictionary), and add an in-game *"Accept as house word"* flow when both players agree? Confirm also: multi-word plays fail as a whole if any cross-word is invalid?
3. **Endgame pass-out & leftover rack scoring:** How many consecutive passes end a deadlocked game (2 passes, `2 × players`, or 6 scoreless turns)? And when someone empties their rack with an empty bag, do you score **full transfer** (opponents subtract leftover tiles *and* finisher adds them) or **subtraction-only**?
4. **Count-Aloud Shared Paper Scorekeeping cadence:** When Count-Aloud mode is on, should the turn **pause cleanly** after a valid word until either player writes the new running total on the shared paper pad, or stay free-flowing while either player updates the pad anytime? And should there be a quiet opt-in *"Check math"* helper if you ever want to verify a tricky cross-word, or keep it 100% pen-and-paper?
