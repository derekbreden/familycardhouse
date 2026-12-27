<p align="center"><a href="https://familycardhouse.com/"><img src="site/sunday.png" alt="The King of Clubs and Queen of Hearts at Family Card House" width="780"></a></p>

# Family Card House and Family Cardhouse

**[familycardhouse.com](https://familycardhouse.com/)** · [Terms & ownership](site/terms.html) · [The plan](docs/plan.md) · [How the idea came together](docs/conversation.md)

“Cards at my house Sunday?” One person buys the house. Everybody they invite plays free. Text a link, sit down in a browser, and stay on video to talk after the cards are put away.

| At your house · $20 once | We’ll host · $20 a month |
| --- | --- |
| **This app makes your laptop the server.** Windows first, Mac too. | Hosted storage is available. Play with the laptop closed and automatic backups are in development. |

## From the invitation to the next game

[Would you play the ace?](https://familycardhouse.com/#two-tricks) Try both endings of a five-handed Pitch deal with Grandpa. [Play solo](https://familycardhouse.com/#solo) opens any of the six games without an account or an installation.

1. **Open a game.** Choose a game on the host’s laptop and open it for players. Use **Invite family** to text its link or show the QR code. The title and number expected are optional. The public preview shows only house artwork. The host supplies the game details after checking the invitation.
2. **Sit down or just talk.** Guests enter their name, choose their microphone and camera, and join that game or just the call. With host approval on, refreshing keeps the same knock. A returning guest can use a remembered chair. On a shared device, choose **Join as someone else**. A private seat link belongs only to that player.
3. **Deal for the players.** Everyone who joins can sit out until the host deals. Only the people present who opted in get cards. Someone arriving after the deal can still join the call. A lost connection preserves the same hand and seat.
4. **Look back.** Tap the gathered Pitch trick to see each play in order. Once the next trick starts, use the table menu to look back. On the score sheet, **Previous games** keeps each result with the names and partners at the time. In five-handed Pitch, the person who won on their bid can have fewer points than someone defending.
5. **Stay and talk.** At the final score the invitation closes. The family can keep talking while the host opens a new game. People already on the call can tap **Join Tiles**, for example, without another text. Everyone else can keep visiting. Next Sunday the house remembers the rules and scores.

## What works today

- [Play solo](https://familycardhouse.com/#solo) deals all six games with computer players in the browser. In Pitch, choose 13, 10 or 4 points in House Rules. Click or tap a card once to select it. Play it by pressing the same card again, pressing its Play tab, or swiping up. In Bridge and Cribbage, tap a card to raise it or lower it. The Play button names the card that will leave your hand. Opening Menu pauses the computer players. Choose the rules and player count before playing. **End game** asks before clearing a live score. After the final score in Pitch and Bridge, **Replay this deal** restores the last deal and its starting score. Closing or refreshing the page ends solo play.

- **Six authoritative game engines (`crates/fch-games`)** on a shared Rust House core (`crates/fch-core`) with saved house rules, durable `.fchhouse` portable backups/hand-down bundles, seat isolation, and reconnect snapshots: **Pitch** (13-point Pitch with 54 cards, plus 10- and 4-point variants), **Tiles** (crossword tile game with bundled public-domain ENABLE1 word list, zero live pre-check, free challenges with shared lookup, and optional extra Q/Z/X tiles), **Nerts** (real-time simultaneous multi-deck solitaire), **Rolling Green Shuffle** (4+ decks communal face-down wash circle), **Cribbage** (121-hole track, manual count-aloud/Muggins or verified auto-count), and **Bridge** (auction, exposed dummy with strict visibility vs. play separation, Rubber & Chicago scoring).
- **Full House host server (`crates/fch-host`, `web/`)** with embedded WebRTC voice/video in the same window, pinch-zoom & draggable video tiles, Picture-in-Picture, audio-only/external-call modes, per-device personal setup preferences, preview-crawler-safe `/join/<code>` links, host admission/revocation, and one-click `.fchhouse` export/restore.
- **Direct-first networking & automatic Cloudflare fallback (`crates/fch-net`, `relay/`)**: UPnP IGD, NAT-PMP/PCP, Let’s Encrypt IP-address ACME v2 (160-hour auto-renewal), anti-SSRF outside HTTPS probe, blind WebSocket Hibernation relay deployed live on Cloudflare Workers (`fch-relay.derekbreden.workers.dev`), managed cloud house Durable Object with two-way `.fchhouse` migration, Stripe checkout/webhook worker ready for live keys, and `--offline-services` mode proving local/direct operation with company services unreachable.
- **Desktop & mobile shells**: Tauri v2 Windows/Mac desktop app (`desktop/tauri/`), free iOS companion app (`mobile/ios/`, Swift 6 + XcodeGen), free Android companion app (`mobile/android/`, Capacitor 6), and multi-platform release workflow (`.github/workflows/release.yml`).
- **Still pending final sign-in / physical hardware**: activating live Stripe secret keys and Cloudflare Realtime TURN scope, final Store submissions (Microsoft Store, Apple App Store, Google Play), observing exact family edge-case rules for Pitch and Rolling Green Shuffle, and final confirmation on the family member’s physical Windows laptop after purchase.

## The house mark

[The ace of hearts](site/icon.svg) and [the lettering](site/wordmark.svg) are the shared artwork. The [two court cards](site/illustrations/) face each other on the home page and the [link preview](site/sunday.png). The [sunset and road](site/illustrations/valley.svg) carry through to the invitation. The browser and Apple apps draw the deck from the [same faces and backs](web/games/pitch-deck.js). The eight Nerts backs use different prints so players can distinguish them in grayscale.

After changing the artwork, run `node tools/export-icons.mjs` with Node 22+, npm and librsvg (`rsvg-convert`) to regenerate the platform icons, embedded marks and preview. Use `node tools/export-icons.mjs --check` to compare the outputs without writing them. Generate the native deck with `node mobile/ios/export-pitch-deck.mjs`.

## How we verify the desktop

Windows is the priority throughout development. Use cloud Windows for the executable, Edge/WebView2, and installer checks. Use the physical Mac and home network for real device and residential networking trials. The only physical Windows laptop will be a family member’s, after they’ve bought it, so it comes last — requiring a lot of rigor in everything else we do. [What each environment can prove](docs/plan.md#where-the-evidence-comes-from).

## The next Sunday on video

The relative who usually sets up five-handed 13-point Pitch is running late. Someone else opens the familiar house. The rules are still there. Four people can talk. The fifth taps the link and sits down. Nobody needs a paid account to visit.

| Question | Where to start |
| --- | --- |
| What did we settle, and how will we tell if it works? | [Decisions and milestones](docs/plan.md) |
| Why a house? Why one paying host? | [Product conversation](docs/conversation.md) · [Two names in context](docs/studies/names.html) |
| What games are in the house? | [Pitch, Rolling Green Shuffle, Nerts, Cribbage, Bridge and Tiles](docs/games.md) |
| Can the laptop host directly? | [Windows networking discussion and tests](docs/hosting.md) |
| Where did 60¢ come from? | [Costs and assumptions](docs/costs.md) · [Interactive Sunday model](docs/studies/sunday.html) |

The two HTML studies open directly in a browser from a checkout. The text is an edited public account. Personal stories, family names and original attachments stay out of the public project.

## Run the full House server

Use current stable Rust with Cargo on Windows or macOS:

```sh
cargo run --locked -- serve --house family.fchhouse --house-name "Sunday House" --host-name "Grandpa"
```

Pass `--offline-services` to run strictly on your local network with zero outbound calls to company servers, or run with no arguments (`cargo run --locked`) for the five-seat loopback two-trick Pitch rehearsal.

## Test everything

```sh
cargo build --workspace --locked
cargo test --workspace --locked
python3 tests/table.py
python3 tests/full_house.py
node --test relay/test/relay.test.mjs
cargo test --manifest-path desktop/tauri/src-tauri/Cargo.toml
swift test -j 1 --package-path mobile/ios/Packages/FCHMobileCore
npm --prefix mobile/android test
```

On Windows, use `python` or `py -3`. Run these GitHub Actions checks on demand. Select a pushed branch that contains the workflow in **Run workflow**, or use `gh workflow run <file> --ref <branch>`.

* [Windows and macOS workspace](https://github.com/derekbreden/familycardhouse/actions/workflows/rehearse.yml) builds the workspace and runs Rust tests, `tests/table.py`, and `tests/full_house.py` on both platforms.
* [Windows release in Edge](https://github.com/derekbreden/familycardhouse/actions/workflows/windows-table.yml) copies the standalone release `.exe` to a Unicode directory and drives five isolated Microsoft Edge sessions across both the two-trick rehearsal (`tests/windows/table.mjs`) and the full six-game house (`tests/windows/full-house.mjs`).
* [Android phone and tablet](https://github.com/derekbreden/familycardhouse/actions/workflows/android-table.yml) runs the selected Pitch or Tiles flow in Light and Dark and saves screenshots for each device.
* [iPhone and iPad](https://github.com/derekbreden/familycardhouse/actions/workflows/ios-table.yml) runs the app tests on both simulators and the Swift package tests on macOS. Download **ios-table** for test summaries and Light and Dark screenshots of the five built-in sample scenes. The check uses no store accounts or release keys.

The separate [multi-platform release](https://github.com/derekbreden/familycardhouse/actions/workflows/release.yml) builds and signs Windows (MSI/NSIS), macOS (DMG/App), Android (AAB), and verifies iOS.

Select **video** in the Windows release workflow to exercise camera and microphone permissions, returning to a call, and reopening a saved house with a fifth player arriving. Edge uses synthetic cameras and microphones.

### Keep the call going through the final score

After building the host, run the longer check on demand with Chrome on macOS or Edge on Windows. Each browser has its own seat and simulated camera and microphone. After a host restart, all five players finish Pitch. Two join Tiles. Three keep visiting without receiving a rack. Check for fresh video and audio on the same connections, the muted guest still muted and both score sheets available.

```sh
npm ci --prefix tests/windows --ignore-scripts --no-audit --no-fund
node tests/windows/second-sunday.mjs target/debug/family-card-house --finish
```

### Try both sides of an invitation on one computer

After building the workspace, run the following with Node 22.16 or newer. On Windows, append `.exe` to the program path.

```sh
node tests/visits.mjs target/debug/family-card-house
```

The two private practice houses use temporary saves and accept connections only on this computer. The other players have no cameras and play their own hands. Stop with Ctrl+C or let the houses close after 24 hours.

- **Guest.** Enter your name. Join Pitch for a five-handed game or tap **Just join the call** while the other four play.
- **Host.** Reopen a house with last Sunday’s scores. Three players are already there. Let Sam in when the knock appears and deal Pitch.

To start just after a five-handed game, append `--after-pitch` to the command. Open the single local link as Grandpa. Look back at **Last Pitch scores**, then choose **Next game** → **Tiles** → **Open Tiles**. May joins you. **Start for 2** gives you each a rack while Grandma, Tom and Frank stay at the table. End Tiles and open Pitch to bring all five back into play.

### Website

Only `site/` on public `main` is deployed to [familycardhouse.com](https://familycardhouse.com/). [Website privacy](https://familycardhouse.com/-/privacy) describes the underlying service.

The solo page bundles the house renderers and styles from `web/` and the Rust engines from `crates/fch-games`. To refresh the published files after a table, deck or rule change, use Rust with the `wasm32-unknown-unknown` target and Node 22 or newer. Commit the generated files under `site/` with the change.

```sh
rustup target add wasm32-unknown-unknown
web/solo/build.sh
node --test web/solo/solo.test.mjs
```
