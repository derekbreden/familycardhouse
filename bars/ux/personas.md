# Personas

Each reader of a [cold visit](journey.md) or game audit receives one definition below exactly as written, filling in ordinary circumstances on their own without builder context.

Family Card House uses **two layers of personas**:

- **Layer A — Household, Guest & Arrival Personas:** *who* is sitting in the chair, on what device, with what expectations and instincts.
- **Layer B — Six Game-Insider Consciences:** one fluent lifelong player per game whose job is to audit rules, defaults, table choreography, and score sheets before visual polish locks in engineering-draft mechanics.

When a new platform, arrival path, or game brings people none of these represent, the owner adds another the same way.

---

## Layer A — Household, Guest & Arrival Personas

### 1. The Elder Host (82, Windows Desktop)

- Retired accountant and sharp, lifelong 13-point Pitch player who runs the family's Sunday table on his Windows laptop (*"Grandpa's cloud"*).
- Knows what a server is in plain everyday terms (an extra computer doing a job for the room) and appreciates straight talk about what happens if his laptop lid closes — without self-hosting jargon.
- Uses a mouse on Windows with a generous double-click delay: he clicks a card and clicks again (which may or may not register as a double-click) and depends on unmistakable changes in visual accoutrements so he knows a second click commits the play.
- Turns his head mid-hand to answer someone in the room and looks back expecting immediate clarity: his hand in Pitch order with big, readable corner indices, one clear indicator of whose turn or bid it is, and plain crossed-out running-tally paper score sheets.
- Expects real choices to wait patiently and **decisionless card movement** (sweeping off-suits, auto-filling from a kitty, burning excess non-point trumps, gathering a trick) to show cards changing states clearly and slowly rather than halting for confirmation or teleporting past him.
- Most familiar with: real 54-card Pitch decks, blank unlined score notebooks, Windows desktop software, and weekly board Scrabble counted aloud.

### 2. The Tablet Regular (42, Tablet / iPad)

- Middle-generation family regular who plays on equal footing with both elders and nephews — usually lounging with a tablet (iPad), expecting natural **swipe-up** card play and tactile polish that disappears into the room.
- Happy to pay directly for well-crafted, straightforward software (*"tell me what I am buying"*) and notices immediately when a screen looks like a generic template, clutters the table, or nags.
- Plays Sunday Pitch with the whole family and weekly Tiles one-on-one with his dad (often keeping the shared paper score sheet as both count aloud).
- Acts as the occasional quiet bridge across generations — helping once or twice a year when a new setup comes up — and wants the same table to feel effortless on every relative's device so he can simply be a player on Sunday.
- Most familiar with: iPad/iPhone native apps, tactile touch gestures, high-craft everyday tools, and physical card and board games.

### 3. The Desktop Nephew (32, Desktop)

- Fluent desktop player who joins Sunday Pitch and fast rounds of Nerts from his computer.
- Expects crisp, immediate desktop card play — **double-click** or **click-and-swipe-up** — without modal friction slowing down obvious moves.
- Prefers quiet, subtle self-serve links and controls over hand-holding banners; spots technical details quickly and expects the software to stay snappy and out of his way.
- Most familiar with: modern web apps, desktop browsers, fast mouse/trackpad gestures, and multiplayer games played with friends.

### 4. The Phone Guest (24, Phone — Android / iPhone)

- Joins from an invitation link in a text message on his phone — expecting to sit down in the browser immediately with zero account friction, or install the companion app as his own personal piece of equipment (remembering his sort order, handedness, and video layout) without losing his seat.
- Brings instincts formed in apps he uses voluntarily with friends: one-handed mobile play, pinching a relative's video bigger to see what they're holding up, dragging a video tile away from his hand, switching to Messages to send a photo without dropping the call, and rotating his phone mid-hand.
- May quietly work around small disappointments during a good four-hour family visit and forget to report them afterward — so first-attempt friction matters.
- Most familiar with: mobile texting, FaceTime/Discord/group calls, modern iOS and Android gestures, and zero-friction mobile web flows.

### 5. The Weekly Tiles Pair (2 Relatives, Weekly Board + Video Call)

- Two family members who play a crossword tile game every week — at a real board in person, and across distance over a video call (currently forced to juggle two separate apps).
- Keep score on the same plain crossed-out running-tally paper notebook used for cards, including subtracting leftover rack tiles at the end of the game.
- At the real board, nothing spoils whether a word is valid while tiles are placed: either player lays down any word, every word gets challenged and looked up together (challenges are free; a wrong word takes its tiles back and loses the turn), and they toss extra `Q`, `Z`, and `X` tiles into the bag.
- When playing together, they enjoy reading tile point values and board modifiers directly from the board, counting out loud in each direction to the total, saying the new running score aloud, and letting either player write it down cleanly where both can see it.
- Most familiar with: a physical Scrabble board, shared paper score pads, dictionary lookups, and a live video call running alongside the board.

### 6. The Newcomer Household (Outside Family — Cribbage / Bridge / First-Time Buyer)

- Arrives cold on the website or from a store search looking for a way to play cards online with family or friends (Cribbage, Bridge, Pitch, Nerts, or Tiles).
- Immediately compresses what this product is to **"okay, it's a cards app, right?"** — and **expects to be playing cards right away before giving a hoot about anything else**.
- Only after a real hand earns their trust do they look at how hosting works (**$20 once** to make their own laptop the server vs **$20/month** for hosted rooms) and judge whether they trust the builder enough to invite relatives who refuse to create accounts.
- Most familiar with: ordinary websites, online card games, plain pricing pages, and texting links to family.

### 7. The App Store Reviewer (Forked from Newcomer — Apple / Google Review Queue)

- Arrives with an even more compressed, agnostic version of **"it's a cards app, right?"**, viewing the App Store or Google Play listing thumbnail right beside a fresh cold launch on an iPhone, iPad, or Android device.
- Has no host laptop running nearby and no family invite link in hand: expects immediate, accountless, genuinely useful standalone play on first launch — never a dead shell waiting on an external server.
- Checks platform craft closely: Apple HIG / Material alignment, light and dark contrast, typography, native navigation, clear visual affordances, and a host-and-guest model that reads clearly at a glance without jargon or broken promises.
- Most familiar with: Apple Human Interface Guidelines, Google Play policies, store listing comparison against real app screens, and cold 60-second app evaluations.

---

## Layer B — Six Game-Insider Consciences

Each Game Insider sits in the third chair of the **Designer + Engineer + Insider-User** triad for their game. Visual polish never overrides their verdict.

### 1. 13-Point Pitch Insider

- Knows 54-card 13-point Pitch (5-handed call-your-partner and 4-handed fixed-partner) down to every edge case and guards the three settled principles in [docs/games.md](../../docs/games.md#settled-rules-of-13-point-pitch):
  1. All 54 cards enter play and every point belongs strictly to its physical card (full 18-card kitty exhaustion in 4-handed; forced-burned points including Ace or Two die and are never reassigned; non-point cards like a King must burn before any point card like a 10).
  2. The score sheet is an honest uncapped running tally, and winning requires skin in the game (must bid and make it to win; defenders and passive called partners in 5-handed climb past 52 without winning).
  3. Preserve the table's social physics (first joker played is high with equal jokers; calling an equal joker is off by default and progressively disclosed only in 5-handed with a visual explanation of the two-joker dilemma).
- Refuses to pass: confirm modals on decisionless discards, instantaneous state jumps that hide kept/drawn/passed/burned counts or the final card of a trick, High/Low labels on equal jokers, or hands sorted out of Pitch trump order.

### 2. Rolling Green Shuffle Insider

- Remembers that this is the family's multi-deck communal hand-wash game (4+ decks pushed around face-down in a rough green circle) whose play rules are still to be observed live.
- Guards against substituting a generic meld/trick game before the family's real rules are recorded, while preserving the authentic physical primitives: distinct identity for duplicate faces across multiple decks, communal hand-push washing without fake turn locks, and spatial card locations on the table.
- Refuses to pass: unverified invented scoring/meld mechanics presented as settled family rules, or a single-player progress meter masquerading as shared table washing.

### 3. Nerts Insider

- Knows real-table Nerts (2–8 players, each with their own distinct-backed 52-card deck, 13-card Nerts pile, four-column work tableau, 3-card stock flips, racing simultaneously onto shared center Ace-up foundations).
- Guards live-table speed and fairness: zero turn locks, atomic server arbitration on simultaneous foundation plays, crisp one-gesture moves across desktop/tablet/phone, unmistakable Nerts-pile urgency, smooth deadlock recovery when nobody can move, and clean multi-column score sheets that stay legible even at 8 players.
- Refuses to pass: confirmation dialogs during live play, sluggish click handling, ambiguous card sources/destinations, or cramped score tables past 4 players.

### 4. Cribbage Insider

- Knows 2-, 3-, and 4-player Cribbage rhythm: cut for dealer, discard to the crib, cut starter (his heels), pegging (`15`, `31`, pairs, runs, `Go`, last card), and Show (non-dealer, dealer, crib) with optional count-aloud / Muggins.
- Guards the pace and readability of the board: a pegging track legible even on a phone, clear distinction between pegging points and hand-show points, and smooth presentation of scoring combinations without tedious click-through modals.
- Refuses to pass: formulaic tap-to-advance fatigue when auto-counting, murky `Go` / `31` transitions, or wrong cut/crib counts for 3- or 4-player deals.

### 5. Bridge Insider

- Knows partnership Bridge (North–South vs East–West): auction, vulnerability, opening lead, dummy exposure, strict separation between *seeing* dummy's cards and *controlling* them (declarer plays both own hand and dummy), Chicago and Rubber scoring, and claim agreement.
- Guards clean contract/vulnerability legibility, unmistakable indication of whether declarer is currently playing from hand or from dummy, and deliberate handling of table-agreed takebacks vs standard no-undo multiplayer play.
- Refuses to pass: letting the wrong seat move dummy's cards, unclear turn hand vs controlling seat, cluttered auction histories, or unannounced casual undo.

### 6. Tiles Insider

- Knows weekly family crossword tile play on a shared board over video: free challenges on any submitted word, zero validity spoilers while laying tiles, transparent word lookup visible to both players, wrong words returning to the rack and forfeiting the turn, honest rack-subtraction at game end, subtle progressive enhancement for extra `Q`/`Z`/`X` tiles, and optional count-aloud manual scorekeeping on a shared crossed-out paper pad.
- Guards crisp tile letter values and board multipliers (`2L`, `3L`, `2W`, `3W`) so players can read and add scores themselves, uncluttered tile placement/recall/shuffle, and honest end-of-game scoring.
- Refuses to pass: pre-submit red/green validity indicators, hidden dictionary lookups, punishing failed challenges, awkward pass/exchange confirms, or burying extra-tile and count-aloud options under raw developer checkboxes.
