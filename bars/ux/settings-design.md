# Settings Everywhere

On Sunday the host can deal Pitch from the first view. A player can make the indices easier to read without changing a single house rule. Someone who steps away can find the same hand again.

[Try the settings study](../../docs/studies/house-rules.html) with a sample household. Start on the ordinary table, open Menu, and try the same sequence with four or five people. The example invite leads to public Solo play. The study runs the host HTML, styles, settings modules, card renderers and local game engine with an in-memory household. It never contacts a real house.

## What belongs where

| Place | Whose choice | How long it lasts | How to get there |
| --- | --- | --- | --- |
| **The House** | A host manages the door, seats, saved rules and copies. Guests can read the rules. | House records survive the next visit. A deal carries its own rule snapshot. | From the lobby or Table Menu. House Rules sits beside Deal. |
| **Settings** | The player chooses cards, playing hand, room appearance, display name, and call preferences. | Saved on this device. Reset needs confirmation. | From the game shelf, lobby, or Table Menu — **never on the cold-launch welcome screen or join-a-table screen**. Plain **Settings** (never cute costumes like "My Deck"). Changes appear on the same hand. |
| **Table Menu** | Each person can check the score, inspect the current rules, use the tools for this hand or step away. | Until Resume. Live play can continue while the menu is open. Solo waits. | One Menu control at the edge of play. |

A visit to Settings or The House leaves the hand in place. Closing the sheet goes back to the menu. The top action returns to play. Keep starting a game outside the active Table Menu. The last action asks before leaving. **End game** in Solo clears just that game. The host’s **End game** ends play for everyone and keeps the call. **Leave table** disconnects the guest, who can return to the same chair while the game lasts.

## One sheet

Use a single surface with a fixed title and action, scrolling contents, and thin inset rules. Group a label and its control in the same reading line where they fit. On narrow phones put the choices below their label before shortening any words. A chevron opens a deeper view. A switch changes one named fact. A number has one editable value between decrement and increment controls. A mutually exclusive choice has one selected position, a change in weight and a change in ground. Keep keyboard focus visible.

Use the system sans for controls and a book serif for the game and section names. The web sheet is at most 584 CSS pixels wide with 20–34 pixels of inset. On phones it uses the available width, rests against the bottom edge and leaves room for the home indicator. Body type starts at 16 pixels, explanations at 15, and section titles at 22. Use platform text styles and wrapping in SwiftUI. Keep targets at least 44 points or CSS pixels high, including the whole switch row. Preserve a slow click, keyboard activation, a one-handed tap and a drag in the scroll direction. None of the setting changes depends on timing. Honor reduced motion.

| Role | Light card room | Dark parlor |
| --- | --- | --- |
| Room | `#F1EDE4` | `#0B251E` |
| Sheet | `#FFFCF5` | `#13352B` |
| Ink | `#192E27` | `#F8F4E9` |
| Supporting ink | `#52645B` | `#B5C9BE` |
| Hairline | `#D9D7CA` | `#38564B` |
| Action and selection | `#146045` | `#96DBB7` |
| Ink on a filled action | `#FFFFFF` | `#0B251E` |
| Selected ground | `#E2ECE3` | `#214739` |
| Destructive text | `#A32E30` | `#FFAAA3` |
| Switch track | `#77847A` | `#759488` |

**Match device** follows the system, including a change while the sheet is open. Light card room and Dark parlor override that choice. Keep the cards ivory, the score sheet readable on unlined paper and the playing field green under both lamps. Only the traveling turn or bid signal uses `#F4B942`. No setting, suit selection, message or illustration borrows that signal.

## Deal, everyday choices, variations

1. Put a short summary of the saved setup beside the one deal action, above the other games. Guests see the host's choices without disabled copies of all the controls.
2. Open House Rules on the everyday choices. Keep edits local until Save. A failed save leaves the choices on the sheet. Keep the current deal separate from next Sunday's setup. In Solo, pick the setup on the game shelf. The rules at the table describe the current deal.
3. Fold unusual choices into **House variations**. Only offer a variation where it makes sense. Show its physical consequence beside it. A hidden or unavailable option cannot secretly change the hand.

| Game | Everyday | When someone reaches further |
| --- | --- | --- |
| Pitch | Play to 52 (plain direct input for quick confirmation), 13-point, 10-point, or 4-point Pitch, Two takes itself or Trick winner. Solo can seat four, five, or six. When six are seated: Teams (`Two teams of 3` vs `Three teams of 2`) and The deal (`9 each, no kitty` vs `8 each + 6 kitty`, locked to `6 each · 16 undealt` in 4-point). | Equal jokers (first played wins) or High & low between off-jack and ten. When six are seated: Minimum bid (`5/6/7` in 13-pt, `4/5/6` in 10-pt, `2/3` in 4-pt) and If everyone passes (`Stick the dealer` vs `Redeal`). Bid to win or First to target (3-column scorebook in `2 vs 2 vs 2`). Calling a joker as partner is deferred indefinitely; offering the cut before dealing is retired. |
| Tiles | Check every submitted word or wait for a challenge. Only show a failed challenge's cost in the latter case. | Add equal numbers of Q, Z and X. Count aloud and write on the shared pad. |
| Cribbage | 121 or 61 holes. Count automatically or aloud. | Explain Muggins alongside Count aloud because the engine couples them. Offer skunk tracking separately. |
| Bridge | Chicago or Rubber. Report a deal limit only when the match has one. | Table-agreed takebacks start off. If enabled in a live house, the proposer and all three other players must agree. Solo has no voting table. |
| Nerts | The pile starts at 13 cards. Play to 100. | Turn over three at a time unless the house chooses a different count. |
| Rolling Green Shuffle | Choose enough decks for the ring. [Family play](../../docs/games.md#rolling-green-shuffle) starts with three each and includes wild jokers. Put **After you knock** alongside the other settings. **You’re done** is the default. **Draw and discard** can change what the next player can take. | Keep the choice out of the deal picker and the turn itself. A change during play applies to the next game. The practice deal has separate mechanics. |

The [settled Pitch contract](../../docs/games.md#settled-rules-of-13-point-pitch) governs the deal, partner, exchange, kitty, burn and score. Saved traditions retain their own name. The launch shelf defaults to 13-point Pitch with a direct toggle to 10-point Pitch. A four-player deal uses fixed partners.

### Show the consequence

**Show the consequence, never "more selected."** Every setting illustration must show the actual gameplay difference between the choices — which card counts, who receives the point, which card wins the trick, or whether the score sheet ends the game. Never double up an existing radio or switch indicator with decorative state motion (such as leaning a card or spiffing up an icon just to look "more selected" without showing what changes at the table). Pair every toggled consequence visual with **symmetric, locked headlines** in the same font and position on both sides so the player's eye can stay on the image flip without hunting through mismatched prose or layout jumps.

- **Points per hand (Pitch).** Show `3♥ (+3)`, `3♦ (+3)`, and `2♥ (+1)` under Hearts trump; toggling to `10-point` drops `3♦` out as `not trump · 0` and flips the headline (`Both threes count for 3.` ↔ `Only the trump three counts.`).
- **Teams & The deal (6-handed Pitch).** In `Teams`, keep only the team pill styles and connecting lines on clean green felt (never add a 4th center badge style). In `The deal`, keep all six seat fans fixed across both states (`9` ↔ `8`): `9 each, no kitty` shows an empty dashed kitty slot in the center (no `6 × 9 = 54` math clutter); `8 each + 6 kitty` shows an uncovered 6-card face-down stack with its count beside it and only a `+6` badge added beside the bottom fan, with text clearly stating that the bidder and partner(s) share the 6-card kitty.
- **Two of trump (Pitch).** Show a real trick (`May` plays `2♥`, `Pat` beats it with `A♥`) and move the `+1` arrow and pill between `May +1` and `Pat +1` (`Whoever plays the 2 keeps it.` ↔ `Trick winner captures the 2.`) — never a lone card leaning to echo the radio state.
- **Jokers (Pitch).** Show `J♦`, the two jokers, and `10♥`: two level color jokers bracketed `Equal · 1st played wins` (`First joker played wins.`) morphing into a raised color `High` joker above a lowered monochrome `Low` joker (`High always beats low.`). Calling a joker as partner is removed and deferred indefinitely.
- **Winning (Pitch).** Use the exact phrase **Bid to win** versus **First to `<target>`**, paired with an unlined paper score sheet where the defender crosses the target (`49̶ → 54`, `past 52 · play on ↓` vs circled `54`, `✓ May wins!`) and symmetric headlines (`You must bid to win.` ↔ `First to 52 wins.`).
- **Bag.** When extra sets are chosen, show the exact carved `Q`, `Z`, and `X` letters with their point values entering the bag opening (none shown for the standard bag). No validity hint while a word is being laid.
- **Paper.** Offer `Score sheet: Automatic | Write by hand` so both states name who records the totals. When `Write by hand` is selected, show the tiles (`Z`, `I`, `P`) on a `3W` square beside an unlined sheet with `76` crossed out once and `118` underneath it — omitting textbook multiplication captions. One vertical division separates the players.
- **Equipment.** Show a live fan. Switching hands changes the reach and spread. Keep [the same print](README.md#the-object-and-the-hand) with every upper-left rank and suit exposed. Use the table's cards and suit pigments. At phone width, scale the indices inside the available fan so all nine Pitch cards stay in view. On a wider table the cards can grow too. In Tiles use letter values at the chosen scale. Keep the preview close enough to compare changes without reopening the table.

## What the software keeps

| Surface | Rules and equipment | The door and the hand |
| --- | --- | --- |
| Web host and guests | The saved game record supplies the deal strip. `view.state.rules` supplies the live readout. Settings use browser storage for this origin. | The host can copy a link, show a QR, require a knock, answer it and manage each seat. The host service checks permissions. |
| Desktop | The Tauri window runs the host interface. Settings also live beside the local house so a different loopback port can read them. | The desktop token opens the local house. The native bridge handles the clipboard, saving and choosing a house copy, and checking for updates. |
| Site and Web Solo | The shelf and live game use the same sheets. Device preferences and per-game Solo setup have separate keys. The Wasm engine receives the chosen rules and seats. | Immediate play with computer tablemates. Video has a visible off state. Changing games during play costs a confirmed decision. |
| iOS | SwiftUI uses the room palette, native previews and the active seat snapshot. Hosts edit future rules, guests inspect, and Solo deals from its own choices. | Live seats use the house API. A separate native appearance choice follows or overrides the device. |
| Android | The local companion and bundled Solo table share the browser controls and local preferences. Native storage normalizes the same keys. | A house visited in an external browser has its own browser storage. The host controls access. |

**The door.** Encode only the currently shareable invite in the general QR, including the clear margin needed to scan it. A replacement seat link belongs to one person. Keep it apart from the public invite and clear it on dismissal. Confirm moving a seat, removing someone, replacing invitations, transferring stewardship and replacing a house. A transfer of stewardship leaves the original host as a co-host. Moving a house file is a separate action. A saved copy can contain private seat credentials.

**Settings.** Around the table is the initial video arrangement. Mic and camera choices govern joining. The live switches control the current call. No personal change edits a shared game configuration. Keeping the same equipment across origins requires the app's own local storage, since a web origin cannot read another house's storage. Never place a Settings pill on the cold-launch welcome screen or join-a-table doorway.

**Shared count.** With `manual_count_aloud`, play stays open while a seated player writes or corrects a running total by move number using `record_score`. The pending word and its pencil mark disappear together on a successful challenge. The engine retains the verified arithmetic, withholds the word total in play, and uses its verified totals with rack adjustments at the finish. This is the current implementation choice for the open cadence question in [the Tiles audit](game-audits.md).

## Worker Walk

Begin with the menu closed, look away and come back. Check the hand, the traveling signal and what the next tap does. Inspect the menu, each hop, each confirmation, and the unchanged hand after cancellation. Use the same sequence after a second player moves. On the phone, scroll past the first view and check the last row, the keyboard and the home indicator. On desktop repeat with keyboard and an unhurried mouse.

Give every visible control its own boundary and a short purpose. Mark a real table choice `room`, a repair for separation or glass `distance`. A generic software shortcut (`pole-a`) and a decorative costume (`pole-b`) both fail. Compare against the [cold visit](journey.md). Leave the separate cold Manager Walk independent of the Worker marks.
