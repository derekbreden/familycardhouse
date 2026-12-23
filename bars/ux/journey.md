# Cold visits & table checks

Start every visit with a fresh reader given only one [Layer A persona](personas.md#layer-a--household-guest--arrival-personas) and an ordinary starting situation — never builder history, feature lists, or what changed in the last commit.

When a reader stops, gets confused, or leaves, record **the earliest unresolved loss** in [designs.md](designs.md) and fix where the product allowed it before polishing downstream screens.

---

## Standard visits

### 1. Cold newcomer & store first minute (Personas 6 & 7)

- **Start:** The reader lands cold on `familycardhouse.com` or launches the iOS/Android app fresh beside its store listing thumbnail, carrying no invite link and no running host laptop.
- **What we observe:**
  - Do they reach a real, playable hand of cards immediately before being asked to care about hosting, accounts, or pricing?
  - Does the store listing promise match the first screen without template smell, broken contrast, or unexplained labels?
  - Once they *do* glance at hosting or pricing, does *"This app makes your laptop the server"* ($20 once vs $20/month) make plain sense without self-hosting jargon?

### 2. The Second Sunday / late arrival (Personas 1, 2, 3, 4)

- **Start:** A week after the family first set up their house, the person who helped with setup is running fifteen minutes late. The Elder Host opens his house on Windows; the others arrive from desktop, tablet, and phone.
- **What we observe:**
  - Can the host open the house and deal their familiar 13-point Pitch rules without reconstructing settings or making a phone call?
  - Can guests gather on video and talk before the fifth chair arrives, and can the late arrival sit down smoothly mid-gathering?
  - When a phone guest opens the invite link from a text, do they land straight in their seat without an account wall — and if they choose the native app, do they return to the same seat?

### 3. The Mid-Hand Head-Turn Check (Persona 1 — and every chair)

- **Start:** Ordinary play with all optional panels closed. Pick any moment: mid-bid, mid-trump/partner selection, halfway through clicking a card to play, right after decisionless discard/kitty movement, or right after another seat completes a trick.
- **What we observe:**
  - The player turns their head to answer a relative and looks back.
  - Can they tell at a glance what cards they hold (corner indices, game-authentic sort order), whose turn or bid it is (one unmistakable traveling beacon landing identically on their own chair and peers), what just changed state on the table, and what their next click or swipe will do?
  - Does **living table persistence** hold the just-finished beat (a completed trick, who kept/drew how many cards, a `31`/`Go`, a newly placed word and lookup) connected on the table long enough to catch after glancing away or finishing a remark, before naturally giving way as the next play moves on — without turning into a permanent stat overlay?
  - If they miss an animation or tap once and pause, does it cost them nothing?

#### Follow one card

After ordinary play, put a physical deck next to the phone. Find a two, a ten, a face card and a joker. Turn each end for end. Do both corners read the same? Switch hands in Settings. Follow one card from the deal through a first tap, a change of mind and a play or discard. Pause anywhere. Which corner do you look for? What would a regular player have to relearn?

Try the largest print in a full hand, including the fourteenth card in Rolling Green. Touch each exposed rank and suit, especially at the row break. Check the same moments on the wider tables, in both hands. A correct tap target can still hide the wrong print.

For the shared deck run `node --test web/solo/deck.test.mjs web/solo/rolling-green.test.mjs`. The Windows table rehearsal with `--rolling` follows a live card to the pile. The iOS app tests compare the actual ink in the two corners of every face in the bundled deck.

### 4. Multi-Generation Input Check (Personas 1, 2, 3, 4 on the same hand)

- **Start:** Play one full hand of Pitch (and one live round of Nerts) across four input postures:
  1. **Windows desktop slow click-and-click-again** (long double-click delay — may fire two clicks or a double-click; must clearly show primed accoutrements after click 1 and commit cleanly on click 2 without double-playing).
  2. **Desktop fast double-click and click-and-swipe-up**.
  3. **Tablet swipe-up** from a fanned hand.
  4. **Phone one-handed play** alongside peripheral video and an app switch/rotation.
- **What we observe:** Does every posture succeed cleanly on the first attempt without forcing one player's input habits onto another?

### 5. Weekly Two-Player Tiles Night (Personas 1, 2 & 5)

- **Start:** Two relatives sit down for weekly Tiles with video running in the same window.
- **What we observe:**
  - Can a player place *any* word (valid or bluff) with zero pre-submit validity spoilers, see the challenge/lookup together cleanly, and have a wrong word return to the rack and pass the turn?
  - Are tile values and board multipliers crisp enough for both players to count a move aloud, and (when count-aloud scorekeeping is enabled) write the new running total onto the shared crossed-out paper sheet without friction?
  - Are optional house variations (extra `Q`/`Z`/`X` tiles, count-aloud score sheet) tucked quietly out of the default path yet unmistakable when opened?

---

## Recording outcomes

Record each visit in [designs.md](designs.md) using three honest outcomes:

- **Unaided pass:** The person completed the ordinary goal on their own (including recovering naturally from a small hesitation) and found nothing written for a builder.
- **Yellow (assisted or workaround):** Reached only with hints, shortcuts, or by quietly working around missing expectations.
- **Red (earliest unresolved loss):** Where the person stopped, misclicked, distrusted the screen, or had to pause and translate. Fix red stops in order from earliest to latest.
