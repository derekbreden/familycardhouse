# UX

Every game, chair, screen, and invitation in Family Card House feels like sitting down at the family's own table — only here for the distance, and disappearing into the room.

That is the bar. It exists so Family Card House can keep expanding across all six games (Pitch, Rolling Green Shuffle, Nerts, Cribbage, Bridge, and Tiles) and every platform (Windows, Mac, Web, iPhone, iPad, Android) without each new screen or game drifting into a generic software template. A new game or surface held to this bar arrives as more of the same table. One built to tick off a list of findings arrives speaking to whoever wrote the list, and every player after has to translate around it.

## Where to start

A real person arrives with decades of card-table intuition already in their head — or arrives cold from a search or store listing thinking *"okay, it's a cards app, right?"* and expecting to play a hand before caring about anything else.

Start where that [person](personas.md) actually starts: opening a text link on a phone, opening the house on a Windows laptop before Sunday afternoon, launching cold from an App Store search, or sitting down with a relative for a weekly game of Tiles. Follow them one real moment at a time, without coaching them toward a feature you want tested.

## What it asks

1. **Zero translation & faithful medium translation.** Never make a fluent player pause to translate between decades of table intuition and what sits on the glass. Refuse both **software-widget clichés** (one-tap `< Back` or game-switcher dropdowns inside an active game, casual `Undo` in multiplayer play, screaming toolbar pills, developer rank labels) and **decorative costumes** (printed stationery banners, ruled gridlines nobody draws on a blank notebook, or messy card scatter that hides lead order). Keep what already works at a real table untouched; add digital affordances *only* to repair what distance broke (such as one traveling turn/bid beacon replacing eye contact, clear play-order overlap on trick cards, and small peripheral video where no one's face steals focus from the cards).
2. **Pause only for genuine choices; show decisionless card movement clearly and slowly.** Separate real player decisions from rules-driven card movement. When the player has a choice to make (bidding, naming trump/partner, choosing a card to play, deciding whether to look at the next kitty card or pass to partner, sacrificing a point trump), get the choice right and make the primed state unmistakable. When the rules leave no choice to make (sweeping off-suit discards, auto-filling from a kitty, burning excess non-point trumps, collecting a completed trick), never halt play with a confirmation modal — and never jump-cut cards instantaneously where nobody can tell what moved. Show every card changing state clearly and slowly so any player watching (or glancing back) reads the physical story of the hand.
3. **Living table persistence — connected continuity, table-matched dwell, and natural decay.** A real table lives in a middle time horizon between fleeting animation and permanent memory. Do not evaporate a completed trick, a discard/draw exchange, a cut, a `31`/`Go`, or a word lookup the millisecond an animation ends — and do not turn the table into a permanent stat dashboard or audit log either. Digital collapses multi-second, two-person social beats (holding up fingers for two cards while the dealer slides them across, gathering a trick while someone finishes a sentence) into instant state updates. Keep a visually connected trace of what just happened on the table long enough to match that real-world window of opportunity — so anyone watching or glancing back can still answer the same questions and make a mental note — and then let it yield naturally as play moves forward, preserving the human texture of what people remember or miss in conversation.
4. **Every generation's input feels native on the same table.** One table serves four devices and postures at once without forcing everyone into one rigid gesture:
   - An older player on a Windows desktop can **click and click again** (whether Windows registers it as a double-click or two separate clicks), guided by clear changes in visual accoutrements showing the card is primed and a second click commits.
   - A fast desktop player can **double-click** or **click and swipe up**.
   - A tablet player can **swipe up** naturally from a held hand.
   - A phone guest can play comfortably **one-handed**, pinch or move peripheral video, and switch apps or rotate without losing their seat.
5. **Play first for newcomers; quiet house depth when reached for.** Anyone arriving cold — from the web, an App Store listing, or a review queue — expects to be playing cards immediately before reading about hosting, links, or pricing. Once real play earns attention, hosting and pricing read cleanly in plain words (*"This app makes your laptop the server"*, $20 once or $20/month). House rule settings stay zero-config at deal time; common choices sit tucked in a calm House rules sheet; contextual or unusual variants appear only where applicable alongside a brief inline visual showing what changes at the table.
6. **Every word is for the player, never the builder.** Every label, prompt, error, and score mark earns its place by answering *"would a family at a real table put this here, or does it repair something distance broke?"* Nothing reports to a reviewer, prints a goal literally as a heading, or answers a worry nobody at the table ever had.
7. **Unobtrusive toasts, always-present video, and one menu for secondary actions.** Across every gameplay screen on every platform:
   - **Status moves to unobtrusive toasts.** Move transient status, play-by-play narration, waiting notes, dictionary results, reconnect notices, and error feedback into non-reflowing, auto-fading toasts instead of reserving persistent layout real estate on the table.
   - **Every gameplay screen shows uniform, full-size video.** All gameplay has video for every seated chair (peers and self), and **every video frame on a screen uses the exact same dimensions** — sized as large as the viewport and player count allow without clipping cards or boards (claiming empty desktop/tablet side wings, lowering the Rolling Green ring below the top video row, using 2-row phone grids at higher seat counts, and docking compact score peeks in the top bar). Whenever live video is unavailable — solo play, camera off, audio-only, external call, missing permission, or away — keep the video frame in place in a subtle, unambiguous manner so the player always sees where video lives.
   - **One Menu holds all secondary actions.** Keep persistent utility and turn-option buttons (such as Tiles Shuffle/Swap/Pass, Nerts Stuck?, Bridge Claim/Last trick, Rolling Green Swirl/Sort) behind the same single Menu / pause / exit button as Score sheet, House Rules, Settings, and Exit — leaving the table floor clean for cards, tiles, and active in-turn commits only.
8. **Fixed where the product allowed it.** A failure closes at the shared component, game-engine contract, gesture layer, or default — never as a one-screen patch that lets the same failure reappear in the next game or on the next platform.

## The object and the hand

**Preserve the physical object. Adapt how the person handles it.** Before changing a familiar object, put the real one beside the screen. What broke over distance? What would a fluent player have to relearn? If the problem is reach or crowding, move the object, change the overlap or make room for it.

A left-handed player picks up the same deck. Print the rank over the suit at the top left and repeat that whole corner at the bottom right, turned 180°. Size and suit colors can aid reading. Handedness, seat and destination never enter the artwork. Keep that print from the Settings fan through selection, travel and play. [Follow one card](journey.md#follow-one-card) to check it.

## What pulls the other way

Examples in these files illustrate the bar; none of them is the task. Watch for these recurring drifts:

- **Caricaturing older players instead of respecting lifelong card players.** Treating "Grandpa" as an accessibility caricature (giant helper banners, extra confirm dialogs) misses the real person: an experienced player and mental-math regular who counts trumps, reads crossed-out running totals natively, and expects the rules to be right.
- **Polishing visual craft on top of engineering-draft game rules.** Crisp cards and green felt hide wrong defaults, missing physical beats, and broken social physics until a real hand exposes them. Every game needs its [Game-Insider conscience](personas.md#layer-b--six-game-insider-consciences) before surface polish locks in.
- **Overcorrecting for past misunderstandings.** Carrying old debates into visible UI copy or persona notes creates awkward disclaimers written for nobody at the table. State what the table *is* in plain words.
- **Testing optional panels before ordinary play.** An extra drawer or history view cannot rescue a main table that fails mid-hand when a player glances away.
- **Grading your own fixes.** Start readers fresh, without builder context or checklists of what changed.

## How it is judged

Six checks, all required. Counts are the floor; fresh readers are the bar.

1. **The [Cold Visit](journey.md).** Send a fresh reader in as one [Layer A persona](personas.md#layer-a--household-guest--arrival-personas) with no builder context and let them decide what to try, what confuses them, and when to leave. For newcomers and store reviewers, check whether they reach real card play before being asked to care about hosting. For returning family members, test the second Sunday when the usual setup helper arrives late.
2. **The Head-Turn Check.** Start with ordinary play and optional panels closed. Pick any moment — even halfway through a choice, or right after another player acts, or right after decisionless card movement finishes. The player turns their head to answer a relative and looks back. Can they immediately see what they hold, who the table is waiting on (via one unmistakable traveling beacon), what just moved, and what their next click or swipe will do?
3. **The Game-Insider Audit.** Run the active [Game-Insider persona](personas.md#layer-b--six-game-insider-consciences) across a full deal (engine rules, wire contract, tabletop choreography, score sheet, and settings disclosure). Every default, legal move, state transition, and edge case must honor how real people play that game.
4. **The Copy Read.** Hand a reader every visible string on the site, doorway, table, score sheet, settings, and errors with no context. Quote anything that reads like a software-widget cliché, a printed requirement, an internal term, or a rebuttal to an old debate. It passes empty.
5. **The Craft & Parity Read.** Inspect rendered Light and Dark screens across desktop, tablet, and phone (Web, Desktop, iOS, Android). Check affordances against [Design idioms](https://derekbreden.com/idioms/). Require zero instances of clipped text, horizontal overflow, raw seat IDs, console errors or dropped inputs. Every screen passes only when nothing looks stacked from a generic template and nothing needs removing.
6. **The Tactile Press Read.** Static resting screenshots are not enough: verify real touch and pointer press frames (`pointerdown`/`touchstart` through release). Anything that cannot act right now stays completely silent on tap — no native flash, dim, scale, pointer cursor, text selection, or haptic. Every tappable control delivers one intentional tabletop reaction, never a native OS or browser press response (iOS `.plain` opacity ghosting, browser tap-highlight boxes, sticky touch `:hover`, or pointer-dismissed `:focus-visible` halos) fighting our own state.

## How the work runs

Keep three roles distinct — **Designer + Engineer + Insider-User** — moving past an engineer-with-toolkit *engineering draft* through independent review.

- **Log open decisions and cross-agent findings** in [designs.md](designs.md) so Antigravity/Neon and Codex sessions share one memory of settled rules, input expectations, and open UX questions.
- **Fix the earliest unresolved loss first.** If a newcomer leaves on the front door or an elder misclicks a card in hand, fix that before polishing end-of-match modals.
- **Never advise freezing scope.** When a new game or platform joins, hold it to this bar from the first deal so every addition feels built by the same hand.

## Where it applies

Everything a person meets: `familycardhouse.com` and its solo table; Windows and Mac desktop host apps and installers; iPhone, iPad, and Android companion apps and store listings; guest invitations and doorways; all six games (Pitch, Rolling Green Shuffle, Nerts, Cribbage, Bridge, and Tiles); score sheets, house rule sheets, and video controls.
