# UX & Rules Decision Ledger

Shared cross-agent record for Antigravity/Neon and Codex sessions. Keep current state, open decisions, and cross-interface obligations here so sessions working on Web, Solo, Desktop, iOS, Android, Branding, and Rules stay aligned.

---

## Settled cross-interface contracts

| Area | Settled decision | Source |
| --- | --- | --- |
| **Table vision** | Only here for the distance; disappear into the room. Zero translation and faithful medium translation (no software-widget clichés, no decorative skeuomorphic costumes). | [AGENTS.md](../../AGENTS.md), [bars/ux/README.md](README.md) |
| **Decisionless card movement** | Pause only for genuine choices. When rules dictate card movement (off-suit discards, kitty auto-fill, burning excess non-point trumps, sweeping a completed trick), never pop up a confirm modal and never jump-cut in 0 ms — show cards changing states clearly and slowly so anyone watching or glancing back sees what happened. | [bars/ux/README.md](README.md) |
| **Living table persistence** | Connected continuity, table-matched dwell, and natural decay: transient table beats (completed tricks, per-seat kept/drawn/burned counts, Cribbage cuts/`31`/`Go`, Tiles just-played word & lookup, Nerts center arrivals) persist visibly connected to their motion long enough to catch during real conversation, then fade naturally as play moves on — neither evaporating in 0 ms nor hardening into permanent HUD logs. | [bars/ux/README.md](README.md) |
| **Multi-generation input** | Same table must work natively for: (1) 82-yr-old Windows desktop slow click-and-click-again with unmistakable primed-card accoutrements, (2) 32-yr-old desktop fast double-click or click-and-swipe-up, (3) 42-yr-old tablet swipe-up, and (4) 24-yr-old phone one-handed play. | [personas.md](personas.md) |
| **Newcomer & App Store front door** | All newcomers (and store reviewers) compress the app to *"it's a cards app, right?"* and expect immediate accountless card play before caring about hosting, links, or pricing. | [personas.md](personas.md#6-the-newcomer-household-outside-family--cribbage--bridge--first-time-buyer) |
| **13-point Pitch rules & wire contract** | All 54 cards enter play with physical point cards (4-player 18-card kitty fully exhausted; burned Ace/Two dead, never reassigned; strict non-point-before-point burn); uncapped running tally & must bid to win; equal jokers (first played high) with no default joker call (`allow_call_joker: false`). | [docs/games.md](../../docs/games.md#settled-rules-of-13-point-pitch) |
| **Paper score sheets** | Unlined running-tally columns with diagonal strikethroughs on previous totals (used across Pitch, Tiles/Scrabble including final leftover-rack subtraction, and 2–8 player Nerts). | [personas.md](personas.md), `Golden` real notebook photos |
| **Progressive disclosure of house variants** | Three tiers: (1) zero-config defaults invisible at deal time, (2) 2–3 common house choices tucked in a calm House rules sheet with affirmative wording, (3) contextual/unusual variants hidden until relevant and paired with an inline visual explainer (e.g., 5-handed Pitch Call-a-Joker, Tiles Extra Q/Z/X, Tiles Count-Aloud Shared Score Pad). | [docs/games.md](../../docs/games.md) |

---

## Active cross-interface obligations (open)

1. **13-point Pitch native UI adoption (iOS, Android, Desktop):** Rust engine (`fch-games`) and `FCHMobileCore` carry the settled Pitch wire fields (`first_joker_high`, `allow_call_joker`, `kitty`, `exchange_log`, `seat_exchange`, `your_exchange`). Native views (`PitchGameView.swift`, `PlayingCardArtwork.swift`, Android table UI) still need equal-Joker artwork without High/Low rank hierarchy, 4-player `phase == "kitty"` controls, and slow/clear tabletop narration of kept/drawn/passed/burned cards.
2. **Completed trick breathing & state-transition pacing (Web + Native):** Ensure the final card of every completed trick rests visibly before gathering to the winner, and pace decisionless discard/kitty/burn transitions clearly so no player sees a jump-cut.
3. **5-game Rule & Table-Physics Audit (Rolling Green Shuffle, Nerts, Cribbage, Bridge, Tiles):** Complete code-grounded audit recorded in [game-audits.md](game-audits.md) — critical safety/playability bugs surfaced (Tiles Solo AI slurs/profanity blocker, iOS Tiles blank-tile `"blank_letter"` bug, Cribbage `"finished"` vs `"game_over"` stranding + iPad cut crash, Bridge sticky `selectedLevel` misbid trap + inverted Chicago vulnerability, Nerts 8→4 deck-back collapse, Rolling Green invented rummy rules & broken Web drag-wash). Open family rule questions await Derek's answers before rewriting the other five Rust engines.
4. **3-tier Progressive Disclosure & Inline Visual Explainers:** Implemented in `web/rules-ui.js`, wired into the Web/Desktop host lobby (`web/index.html`, `web/app.js`, `web/app.css`, `crates/fch-host/src/lib.rs`, `relay/src/index.mjs`) fixing the `?? true` / `?? spec.min` default-corruption bugs, with an interactive Light+Dark visual prototype at `docs/studies/house-rules.html`. Native iOS/Android hosts/solo shelves still need the matching 3-tier schema.
5. **Copy Read cleanup:** Sweep visible UI strings and docs (outside the historical record in `docs/conversation.md`) for software-widget clichés, inverted toggle labels, and legacy overcorrections written for nonexistent player worries.
