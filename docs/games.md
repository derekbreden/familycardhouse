# Play it the way this house plays it

An invitation, a chair, a relative's voice and a place to keep the score can be common to six games. A deck, simultaneous multi-deck piles, or a bag of tiles, a turn and even the meaning of a partnership can be very different. Document one actual round before generalizing.

## Pitch first

The starting family plays 13-point Pitch with 54 cards: “13 point 54 card deck pitch is 95% of what we play.” Most of the rest is Nerts, a multiplayer solitaire with a deck per player, and Rolling Green Shuffle. Five-handed setup is a recurring favor. A related physical game-table study drew a **four**-player game and a particular rule variation. Use that as a list of questions. A scripted four-player demonstration cannot settle the rules for five.

[Play solo](https://familycardhouse.com/#solo) on the website defaults to five-handed Pitch with four computer players. Each chooses from its own seat view. Pick rules and player count before the game. After the final score, **Replay this deal** in Pitch and Bridge restores those cards and the starting score of the last deal.

### Pitch at this table

Choose **House Rules → Pitch** before dealing. With four players, partners sit opposite each other. With five, the bidder calls a card. With six, play either **Two teams of 3** (alternating seats around the table, default) or **Three teams of 2** (opposite partners, each defending pair keeping only the points it takes). Guests can see the rules, while the host chooses the rules for the next game.

| Points per hand | Deal and scoring | Default goal |
| --- | --- | --- |
| 13 | Nine cards each, 54-card deck. Both the trump three and the other three of the same color count three points each. | 52 |
| 10 | Same deal. Only the trump three scores three. The off-jack remains trump. | 52 |
| 4 | Six cards each, 52-card deck, no pickup. Bid 2–4 and play all suits. High and Low are the highest and lowest trump dealt. Jack and Game can each add one more. | 11 |

In four-point Pitch, Game goes to the side that collects the most pips across all suits. Tens count 10, aces 4, kings 3, queens 2 and jacks 1. A tie leaves that point unclaimed. The called card can be undealt, in which case the bidder plays alone.

### Settled rules of 13-point Pitch

Three underlying principles govern this family's 54-card 13-point Pitch (5-player, 4-player, and 6-player) — implemented in [`crates/fch-games/src/pitch.rs`](../crates/fch-games/src/pitch.rs) as `PitchRules`:

1. **All 54 cards enter play and every point belongs strictly to its physical card.** In 5-handed (`5 × 9 + 9 kitty = 54`), 4-handed (`4 × 9 + 18 kitty = 54`, exhausted completely between bidder and partner), and 6-handed (`6 × 9 = 54` with no kitty, or `6 × 8 + 6 kitty = 54`, exhausted completely among bidder and partner(s)), nothing is ever left buried in the kitty. All 17 trumps enter hands. Each seat retains every trump until its own first play. Each of the 13 points belongs strictly to its named card (`A`, `2`, `J`, `Off-J`, two `Jokers`, `10`, `3`, `Off-3`) — if a player is forced to burn a point card (even the `2` or `A`), that point is dead and **never** reassigned to a leftover card.
2. **The score sheet is an honest running tally, and you can only win on a bid you put on the line yourself.** Scores keep climbing past 52 without an artificial cap (giving real cushion against a future set). Neither defenders nor a passive called partner in 5-handed can back into winning — your side's bid (and in 5-handed individual scoring, *your own* bid) must be on the line and made to win.
3. **Preserve the real table's social physics; cut gimmicks and unasked variants.** Equal jokers do not uniquely name a person, so calling a joker as partner (`allow_call_joker`) is **removed from settings and deferred indefinitely** (`false`). Offering a digital cut ritual before dealing (`enable_cut_ritual`) is likewise **retired** (`false`). House settings stick to real rules families actually play (`13-point` vs `10-point`, `Play to 52`, `Two takes itself` vs `Trick winner`, `Equal` vs `High & low` jokers, and `Bid to win` vs `First to target`).

Concrete defaults derived from those principles:

- **First joker played is high (`first_joker_high: true`).** Both jokers share the same rank between Off-Jack and Ten: `A > K > Q > J > Off-J > Joker == Joker > 10 > 9 > 8 > 7 > 6 > 5 > 4 > 3 > Off-3 > 2`. When both jokers fall in the same trick, the first joker played beats the second. Neither joker is inherently "High" or "Low".
- **No calling a joker as partner (`allow_call_joker: false`, deferred indefinitely).** In 5-handed play, the bidder calls a unique trump card (`A`–`2`, `Off-J`, `Off-3`) or goes alone. Plans for joker-calling are deferred indefinitely and removed from all settings surfaces.
- **No offer-the-cut setting (`enable_cut_ritual: false`, retired).** Removed from all Pitch settings surfaces.
- **Two takes itself (`low_to_captor: false`).** Whoever plays the 2 of trump keeps the 1 point for their side even when a higher trump captures the trick.
- **Points (13 total, bound to physical cards):** Ace (1), Two (1, to player who played it), Jack (1), Off-Jack (1), two Jokers (1 each), Ten (1), Three (3), Off-Three (3). Any point card forced-burned is unclaimed.
- **Strict point protection on discard and burn:** you cannot discard or burn a point trump card (`A`, `J`, `Off-J`, either Joker, `10`, `3`, `Off-3`, `2`) unless every non-trump and non-point trump card (`K`, `Q`, `9`–`4`) has already been discarded — for example, holding a `10` alongside five other point cards and a King forces burning the King and keeping the `10`.
- **Discard down to six in five-handed, trump-only 13-point Pitch.** Keep every trump and enough off-suits to fill the hand. With two trumps and seven off-suits, discard three off-suits and hold the other four. Only trumps can enter a trick. With more than six trumps, keep them all until the first play. The [public count](../bars/ux/designs.md#what-is-left-in-a-pitch-hand) is the number physically in hand. Automatic discards keep off-suit aces when there is room, then other off-suits in deal order. Manual discard lets the holder choose.
- **The call in that deal.** The holder plays the called card on the first trick. If the bidder finds it in the kitty, the bidder must lead it. The called card is protected from burns.
- **The kitty and the first play.** The kitty stays face down. Each card goes into the holder’s hand or onto a small face-up discard pile, one at a time. Once the kitty is empty, set aside the lowest eligible extras over six. Protect the called card and burn non-points first. The set-aside cards stay in the physical hand but cannot be played. With A♦ K♦ Q♦ J♥ 7♦ 6♦ 5♦ 4♦ in diamonds, the 4♦ and 5♦ are set aside whichever of the other six cards leads. Only an accepted first play takes them out of the hand. Everyone then sees them face up under the played card. Only the top card competes in the trick. Burned points stay dead. A rejected play leaves the whole hand in place.
- **Showing the remaining hands.** In five-handed play, when the last opponent declares they are out, the partners [lay down their hands together and count](../bars/ux/designs.md#what-is-left-in-a-pitch-hand). Their unplayed point cards count for their side. The engine finishes a contested trick before settling the hand. The two still takes itself under the default rule.
- **Must bid to win (`must_bid_to_win: true`):** scores accumulate past 52 freely; in 4/6-player fixed partnerships the bidding team wins together at 52+ on a made bid; in 5-player individual scoring only the high bidder wins at 52+ on a made bid.
- **4-player and 6-player team kitty look-through and pass-back (`phase: "kitty"`):** with 4 players (`4 × 9 + 18 kitty`) or 6 players playing `8 each + 6 kitty` (`6 × 8 + 6 kitty`), the kitty belongs strictly to the bidding team (bidder & opposite partner in 4-handed or 6-handed `2 vs 2 vs 2`; bidder & both teammates in 6-handed `3 vs 3`). The current engine sweeps all off-suits here too. The bidder automatically draws from the kitty (tossing non-trumps, keeping trumps) until filled to 6 trumps or the kitty empties. While cards remain in the kitty, the holder chooses to **look at the next card** (`kitty_draw`) or **pass the kitty to a teammate** (`kitty_pass`, with optional `to` seat ID in `3 vs 3`, which auto-fills the receiver to 6 and lets them look or pass back) until **every kitty card is exhausted** (nothing is left buried). Each player burns any surplus automatically on their own first play.
- **Six-handed Pitch rules & defaults (`seats.len() == 6`):**
  - **Teams (`six_player_teams`):** `Two teams of 3` (`"3v3"`, alternating seats `0,2,4` vs `1,3,5`, 2-column scorepad — default) or `Three teams of 2` (`"2v2v2"`, opposite partners `0&3`, `1&4`, `2&5`, 3-column scorepad where each defending pair scores **only** the points its own two players capture, including independent 3-way Game pip comparison in 4-point).
  - **The deal (`deal_cards`):** `9 each, no kitty` (`deal_cards: 9`, default in 13/10-point) or `8 each + 6 kitty` (`deal_cards: 8`, 6-card team kitty shared by bidder and partner(s)). Locks cleanly to `6 each · 16 undealt` (`deal_cards: 6`, no pickup) under `4-point` (52-card deck).
  - **Minimum bid (`min_bid`):** `5 | 6 | 7` in 13-point (default `6` in `3 vs 3`, `5` in `2 vs 2 vs 2`); `4 | 5 | 6` in 10-point (default `5` in `3 vs 3`, `4` in `2 vs 2 vs 2`); `2 | 3` in 4-point (default `2`).
  - **If everyone passes (`stick_dealer`):** `Stick the dealer` (`stick_dealer: true`, default in 6-handed — forces dealer to open at `min_bid`) or `Redeal` (`stick_dealer: false`).

#### Cross-interface wire contract & UI implications (Web, Solo, iOS, Android, Desktop)

Every client links or connects to `crates/fch-games/src/pitch.rs` (via live host, `site/solo/solo.wasm`, Tauri desktop, or `FCHEngine.xcframework` / `FCHMobileCore`). Every `SeatView.state` for Pitch carries:

- `rules`: `six_player_teams` (`"3v3"` | `"2v2v2"`), `deal_cards`, `min_bid`, `stick_dealer`, `first_joker_high`, `allow_call_joker`, `low_to_captor`, `must_bid_to_win`, `auto_discard`
- `bidding_team`: array of seated teammates on the bidding side (always public for 4/6-player fixed teams; reveals bidder only in 5-player until `partner_revealed`)
- `kitty`: `{ holder, partner, partners, remaining, current_run_misses }` (active during `phase: "kitty"`, with legal actions `kitty_draw` and `kitty_pass` carrying `targets: [{ seat, hand_count }, ...]` until `remaining == 0`)
- `exchange_log`: public chronological events (`kept_initial`, `kitty_pickup_all`, `kitty_auto_fill`, `kitty_look`, `kitty_pass`, `burned_trumps`) containing counts only — never hidden card identities
- `seat_exchange`: per-seat public counts (`kept_initial`, `discarded_offsuit`, `drew_from_kitty`, `kitty_cards_looked`, `burned_trumps`) and concise `summary` string
- `your_exchange` records the viewer’s own `drawn_card_ids`, `drawn_trumps`, ordered `kitty_cards`, `last_kitty_flip`, `set_aside_card_ids` and `burned_cards`. Spectators receive `null`. The owner can see the set-aside IDs before their turn. Only the acting seat receives `burns_by_play`, with the same IDs for each legal choice.
- In five-handed, trump-only 13-point play, `kept_initial` counts physical cards. On their turn a holder with only off-suits has `announce_out`. The last player on a side can also have `show_off_card` with eligible ace IDs. The shown card remains in hand, the turn stays put and `showing_off` identifies the seat and card. Only `announce_out` puts the hand into public `out_hands`. A seat with no physical cards is already empty.
- `laid_hands` lists the cards remaining on the uncontested side at scoring. A point in a laid hand appears once in the ledger and has no invented trick. These hands, declared hands and the showing ace survive reconnects.
- Each accepted play with burns carries `burned_cards` in `current_trick`, `last_trick.plays` and `completed_tricks[].plays`. These faces are public from the moment of play. No one else receives the player’s draw history.

Every interface (Web, Solo, iOS, Android, Desktop) must carry through these implications:

1. **Equal Joker visuals & no Joker partner call:** render both jokers as equal Jokers with no High-vs-Low rank hierarchy or label when `first_joker_high` is true; omit Joker from the 5-handed partner picker and keep `allow_call_joker: false` (deferred indefinitely) and `enable_cut_ritual: false` (retired) across all settings surfaces.
2. **Keep discard and play separate.** Show one back for each card physically held and give the same exact count to screen readers. Never identify a hand as out of trump before the player reveals it. Only ask for a discard choice when the rules allow a choice of off-suit cards. Burn predictions change with the selected play, and the burns leave on confirmation.
3. **Show the exchange at the table.** Keep turned cards private until played or burned. Mark a newly drawn card by its position and shade the set-aside cards directly on the paper. Show the pass, the recipient and the backs in each hand. Carry the face-up burns under the first play before inviting the next person to act. Preserve the same stack when rejoining or reviewing a trick.
4. **4-player kitty interaction (`phase: "kitty"`):** show auto-fill results, remaining kitty count, private last flipped card, and `Pass to Partner` / `Look at Next Card` controls until all 18 kitty cards are gone through (supporting pass-back between partners, with no "leave cards buried" stop button).
5. **Two-takes-itself attribution & must-bid-to-win pads:** credit Low (`2` of trump) to `award.won_by` (`played_by`, not the trick winner), leave forced-burned points unclaimed, and render scores above 52 cleanly without marking a defender or passive called partner as winner.

### Five-seat loopback rehearsal

The five-seat loopback rehearsal (`cargo run --locked`) uses a deliberately constructed end position. Sam played the jack of hearts Grandpa called on the first trick. All remaining cards are ordinary hearts. Highest wins, winner leads. No auction, jokers or point calculation enters this exercise.

| Seat in lead order | Starting cards | Example first play |
| --- | --- | --- |
| Grandpa | K♥ 9♥ | Play the king first |
| May | 10♥ 5♥ | Play the ten first |
| Frank | 8♥ Q♥ | Play the eight first |
| Jo | 6♥ 7♥ | Play the six first |
| Sam | A♥ 4♥ | Choose either card |

With the four first, Grandpa wins and leads the nine. The ace takes the queen. With the ace first, Sam leads the four and Frank takes the last trick. This teaches the effect of taking a partner's trick without prescribing how the house declares a partner. The development host lets all five people choose. The homepage example uses a different deal with four cards in the penultimate trick and three in the last. Both lines play through the game engine in [the Solo tests](../web/solo/pitch-family.test.mjs).

### What to observe at the next actual deal

| Moment | Capture as an example |
| --- | --- |
| People sit down | Five, a late arrival, an absent regular and a different player count. Who sits where? What changes for four or six? |
| Deal | Who deals and cuts? Number of cards, order, stock, misdeal, redeal. Does the family want the social ritual even if the computer shuffles? |
| Auction | Minimum, passes, dealer stuck or free, tied bids, moon, going alone, all pass. Who names trump and when? |
| Partner | How a card is called. Who knows what, when it becomes public, what happens if the card is in the stock or bidder’s own hand. |
| Exchange | Stock, pickup, discard, replacement, players with no trump, excess trump. Count every physical card once, including unplayed cards. |
| Play | Lead and follow obligations, when a player sits out, joker order, off-jack and off-three, low, last trick. Record a legal and an illegal example for each dispute. |
| Score | Walk a made bid, a set, a tie, the game-ending bid and a rescue after a bad connection all the way to the family's score sheet. Check whether low belongs to its holder or its captor. |
| Next deal | Dealer change, score carryover, a guest taking over, a rewind agreed at the table and a different lineup next Sunday. |

**Remaining rules to verify live.** Confirm stick-the-dealer preference and any rare dispute details at the Sunday table. The three-point family tradition remains in the notes.

### Write the examples so the software can follow

For each observed case, keep an invented deal with the same decisions, rules version, dealer and seat order, then the actions, each seat's visible information, legal choices and final score. A rejoin should reconstruct that exact view. Test cards conserved across all zones, never authorizing a move from a spectator, no duplicate score on retry and no hidden information in the public history. Include one counterexample to every rule inferred from a single hand.

## Five other games that shape the design

### Rolling Green Shuffle

**The ring.** Several decks lie face down in a rough ring. Four or more is a familiar example. The table judges how many to use. People push the cards around together between hands. This leaves the middle open for play and puts face-down cards within reach of every chair. A player can take **any** face-down card. Keep identical faces distinct and preserve the position of each back.

**Eleven hands.** Deal three to each player, then four the next hand, continuing through thirteen. The matching rank is wild. Threes start wild, queens are wild with twelve cards and kings with thirteen. Jokers are always wild. The dealer turns one card face up in the middle. The player clockwise from the dealer starts.

| Moment | What a player can do |
| --- | --- |
| Start of an ordinary turn | Lay down groups of at least three of one rank or at least three consecutive cards of **one suit**. Aces run low only. Drawing ends this opportunity. |
| Draw and discard | Take the top face-up card or any face-down card in the ring. Discard one face up in the middle. A group completed by the draw waits. |
| Out before drawing | Lay down the last cards and knock. **The knocker is done.** Play passes clockwise with the face-up card untouched. The house can choose a draw and discard after knocking in [Settings](../bars/ux/settings-design.md) before the game. |
| After the first knock | Everyone else gets one last turn in order. They can lay down before drawing **and again after drawing**, then discard one. |

**Fives.** With three queens and two unmatched cards, try holding out for five queens. Repeated suits are possible across packs. A run of five in one suit works too. On sixes, two separate groups of three can empty the hand.

**Two aces on sevens.** A♠ 2♠ 3♠ can go down. Q♠ K♠ A♠ cannot. After a knock, play the low run, pick up J♠ and lay J♠ Q♠ K♠. Discard 9♦. A♥ still in hand costs one.

**Count the cards still held.** Aces cost one, number cards their face value, court cards ten and wild cards fifty each, including jokers. Apply the wild value first. Double the whole hand's penalty on queens and triple it on kings. A queen left on queens costs 100. A king left on kings costs 150. Add each hand to the running score. Lowest total after kings wins.

**Still to observe.** On fives, a player lays three queens and has two hearts left. Can either heart join a run already down, and whose run? Can a player rearrange groups or replace a wild? Check how many natural cards a group needs, whether a just-drawn face-up card can go straight back, and what happens if a final play leaves nothing to discard. Watch how people gather groups and take cards to deal. Cards sorted together may stay together through a light wash. How closely to reproduce that effect online remains open.

The live engine, web table, Solo mode, Desktop, Android, and Apple tables implement the full eleven-hand (`Threes` through `Kings`), persistent open-ring game above, including specific face-down ring draws, Ace-low runs, Queens ×2 / Kings ×3 lowest-total scoring, and the `After you knock` house rule (`You’re done` default, with `Draw and discard` in House Rules).

### The other four

**Nerts.** Multiplayer solitaire where each player (typically four, scaling across 2–8) shuffles their own 52-card deck with a distinct back, builds a personal Nerts pile and four-column tableau, flips three-card waste stacks, and races simultaneously to build shared Ace-up foundation piles in the center. There is no turn lock: the server arbitrates overlapping foundation plays atomically so fast clicks never duplicate or drop a card, stops the round when a player clears their Nerts pile, and totals round and cumulative scores.

Cribbage and Bridge come from the wider culture the founder wants to reach, “all the other many card games there are on trickster, and that there are in the culture I am interested in targeting here.” Find families who play them to observe.

**Cribbage.** Observe a family's player count, how they cut, discard to the crib, peg, count aloud, correct a count and end a game. Test a phone-sized pegging track someone can read from across a table. Decide when scoring is automatic and when people want to count.

**Bridge.** Record the chosen form and scoring before implementing a match. Distinguish seating, partnerships, bidding, opening lead, the point at which dummy is exposed and who can play those cards. Separate seeing cards from having permission to move them. Test a reconnect on both sides of the reveal.

**Tiles.** Two of the family play a crossword tile game every week, on a board in person and online over a video call. At the board nothing checks a word as it goes down. They challenge every word and look each one up. A challenge costs nothing, and a wrong word only loses the turn. Online, the game marks each word valid or invalid while it is being placed and won't accept a wrong one, which changes the game. Keeping their own rule means finding the skip-turn button. The call runs in a second app.

At this table a player lays tiles and submits any word. Nothing marks it right or wrong until someone challenges, and a house can treat every word as challenged. A wrong word takes its tiles back and passes the turn. A failed challenge costs nothing. Show the lookup to both players, since looking every word up is how this family plays. The board and the call share one window.

This family also plays with extra high-scoring letters: extra Q, Z and X tiles go in the bag. The founder sees it as something the software can “subtly progressively enhance” and offer: a house setting a host comes across when they want it, not a step everyone takes at setup.

Lay out its board and set its tile counts and values ourselves. **Tiles** is our own crossword tile game, not a copy of another. Find out which dictionary settles a challenge, how many extra tiles go in, whether a move with several words is checked as a whole, how the game ends and how tiles left on a rack count. A word list shipped with the game needs a license that allows it. Two players every week make a second real group to test with, alongside Sunday Pitch.

The first Rust example uses simple ranks because each rank appears only once there. It is disposable as a deck representation. When generalizing, use physical card or tile identity, face, location, visibility and permission separately. Keep rule variation in the house and choices like sort order, handedness, contrast and index size with the person.

### Progressive disclosure of house rules & five-game audit

House rules across all six games follow a **three-tier progressive disclosure** pattern implemented in [`web/rules-ui.js`](../web/rules-ui.js) and demonstrated in [`docs/studies/house-rules.html`](studies/house-rules.html):

1. **Tier 1 — Zero-config deal strip:** saved house rules collapse to a quiet one-line summary beside the deal/start button so returning Sundays take one click.
2. **Tier 2 — Calm *House rules* sheet:** 1–3 everyday choices in plain affirmative wording with explicit defaults (never inverted toggles or fallback corruption).
3. **Tier 3 — *House variations* with consequence visuals:** less common choices tucked behind disclosure and paired with visuals that show what changes in play (Pitch `Jokers` and `Bid to win`, Tiles *Extra Q, Z & X tiles in the bag*, and Tiles *Write by hand* score sheet).

Verified rule bugs, table-physics findings, and open family rule questions for Rolling Green Shuffle, Nerts, Cribbage, Bridge, and Tiles are recorded in [`bars/ux/game-audits.md`](../bars/ux/game-audits.md).
