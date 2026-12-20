# Family Card House

Use [the founder's closing brief](docs/conversation.md#the-closing-brief) and [the plan](docs/plan.md) for settled scope (all six games: Pitch, Rolling Green Shuffle, Nerts, Cribbage, Bridge and Tiles) and [the conversation](docs/conversation.md) for the reasons. [Connection choices](docs/hosting.md) include the Windows side discussion. [The game notes](docs/games.md) distinguish the demonstration from the family rules that need observing.

Use cloud Windows for Windows verification throughout development. The physical Mac and home network are available for device and residential tests. The only physical Windows laptop will be a family member's, after they've bought it, so it comes last — requiring a lot of rigor in everything else we do. See [the test plan](docs/plan.md#where-the-evidence-comes-from).

The repo is public. Keep private conversations, personal identifiers, family photos, live seat links and network captures out of commits and the site. The original working copy keeps its reading archive under the ignored `.private/` directory.

Think broadly about what may have been left unsaid or misread earlier, and revisit earlier assumptions proactively without creating extra work for the founder. When a later correction changes an earlier interpretation, carry it through the price, copy, behavior and tests that depend on it. Keep proposed behavior distinct from working behavior.

Render and visually inspect every native (desktop, iOS, Android) and web screen before handing off a build: verify Light and Dark contrast, clear visual affordances per [derekbreden.com/idioms/](https://derekbreden.com/idioms/), calibrate against mounted `golden-critiques`, and treat an engineer-with-toolkit pass as a working *engineering draft* rather than finished UX (moving past it requires the **Designer + Engineer + Insider-User** triad, where the Insider-User sits in Grandpa's Sunday card-table chair). In digital play, reserve **one unmistakable, unoverloaded turn/bid indicator** that travels across every chair and lands on your own seat with the exact same signal so it is always obvious whether the table is waiting on you or a peer.

Start the Insider-User review with ordinary play and optional panels closed. **Grandpa turns his head to answer Grandma and looks back.** Pick any moment, even halfway through a choice. Try it with the table unchanged and with another play made. Can he see what he holds, who needs to act and what his next tap will do? Review optional views afterward, with the same expectation that a missed tap or animation costs him nothing.

The [README](README.md) documents the multi-crate Rust workspace (`crates/fch-core`, `crates/fch-games`, `crates/fch-net`, `crates/fch-host`), web host UI (`web/`), Tauri desktop app (`desktop/tauri/`), iOS and Android companion apps (`mobile/ios/`, `mobile/android/`), Cloudflare relay/managed worker (`relay/`), test commands, and what deploys from `site/`.
