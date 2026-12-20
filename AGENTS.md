# Family Card House

Use [the founder's closing brief](docs/conversation.md#the-closing-brief) and [the plan](docs/plan.md) for settled scope (all six games: Pitch, Rolling Green Shuffle, Nerts, Cribbage, Bridge and Tiles) and [the conversation](docs/conversation.md) for the reasons. [Connection choices](docs/hosting.md) include the Windows side discussion. [The game notes](docs/games.md) distinguish the demonstration from the family rules that need observing.

Use cloud Windows for Windows verification throughout development. The physical Mac and home network are available for device and residential tests. The only physical Windows laptop will be a family member's, after they've bought it, so it comes last — requiring a lot of rigor in everything else we do. See [the test plan](docs/plan.md#where-the-evidence-comes-from).

The repo is public. Keep private conversations, personal identifiers, family photos, live seat links and network captures out of commits and the site. The original working copy keeps its reading archive under the ignored `.private/` directory.

Think broadly about what may have been left unsaid or misread earlier, and revisit earlier assumptions proactively without creating extra work for the founder. When a later correction changes an earlier interpretation, carry it through the price, copy, behavior and tests that depend on it. Keep proposed behavior distinct from working behavior.

Render and visually inspect every native (desktop, iOS, Android) and web screen before handing off a build: verify Light and Dark contrast, clear visual affordances per [derekbreden.com/idioms/](https://derekbreden.com/idioms/), and test flows as a real player rather than shipping uninspected template UI or App-Reviewer boilerplate.

The [README](README.md) documents the multi-crate Rust workspace (`crates/fch-core`, `crates/fch-games`, `crates/fch-net`, `crates/fch-host`), web host UI (`web/`), Tauri desktop app (`desktop/tauri/`), iOS and Android companion apps (`mobile/ios/`, `mobile/android/`), Cloudflare relay/managed worker (`relay/`), test commands, and what deploys from `site/`.
