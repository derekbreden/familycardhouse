<p align="center"><img src="site/icon.svg" alt="" width="72"></p>

# Family Card House

**[Play two tricks at FamilyCardHouse.com](https://familycardhouse.com/)** · [The plan](docs/plan.md) · [How the idea came together](docs/conversation.md)

“Cards at my house Sunday?” One person buys the house. Everybody they invite plays free. Text a link, sit down in a browser, and stay on video to talk after the cards are put away.

| At your house · $20 once | We’ll host · $20 a month |
| --- | --- |
| **This app makes your laptop the server.** Windows first, Mac too. | We keep the place available when the laptop is closed. |

Those are the planned choices. The **public preview** is a small, playable example with four scripted players. The **local rehearsal** is a native Rust process serving five interactive seats on one computer. Both play the same end position. There is no checkout, downloadable consumer app, remote multiplayer or video yet.

## How we verify the desktop

Windows is the priority throughout development. Use cloud Windows for the executable and release checks. Use the physical Mac and home network for real device and residential networking trials. The only physical Windows laptop will be a family member’s, after they’ve bought it, so it comes last — requiring a lot of rigor in everything else we do. [What each environment can prove](docs/plan.md#where-the-evidence-comes-from).

## What we want to see next Sunday

The relative who usually sets up five-handed 13-point Pitch is running late. Someone else opens the familiar house. The rules are still there. Four people can talk. The fifth taps the link and sits down. Nobody needs a paid account to visit.

| Question | Where to start |
| --- | --- |
| What did we settle, and how will we tell if it works? | [Decisions and milestones](docs/plan.md) |
| Why a house? Why one paying host? | [Product conversation](docs/conversation.md) · [Two names in context](docs/studies/names.html) |
| What games are in the house? | [Pitch, Rolling Green Shuffle, Nerts, Cribbage, Bridge and Tiles](docs/games.md) |
| Can the laptop host directly? | [Windows networking discussion and tests](docs/hosting.md) |
| Where did 60¢ come from? | [Costs and assumptions](docs/costs.md) · [Interactive Sunday model](docs/studies/sunday.html) |

The two HTML studies open directly in a browser from a checkout. The text is an edited public account. Personal stories, family names and original attachments stay out of the public project.

## Play the local rehearsal

Use current stable Rust with Cargo. From this directory on Windows or macOS run the following.

```sh
cargo run --locked
```

Open the five printed links in separate tabs on **this computer**. Each is a private seat key for the current process. Grandpa leads. Play a card in the indicated tab, refresh another tab and check that it still holds the same hand. After the last trick, stop with Ctrl+C and run again for a new table. The exercise is in memory and uses a known deal. Keep it on loopback.

## Try changes

```sh
cargo build --locked
cargo test --locked
python3 tests/table.py
```

On Windows, use `python` or `py -3` for the last command. The Python test starts its own short-lived hosts and uses only the standard library. It covers separate hands, reconnects, stale actions, turn order, denied requests and both outcomes. Two checks run on demand.

* [Windows and macOS](https://github.com/derekbreden/familycardhouse/actions/workflows/rehearse.yml) builds the debug host and runs the Rust and HTTP tests on each platform.
* [Windows release in Edge](https://github.com/derekbreden/familycardhouse/actions/workflows/windows-table.yml) copies the release executable to an empty directory with spaces and Unicode in its name. Five isolated browser sessions play the same hand. It holds a refresh open across a click, reloads a seat and takes another offline while the other four play. This is loopback on a cloud machine. Installer, native shell, physical hardware and internet joins need separate evidence.

* The end position, legal actions, private views and scripted continuations live in `src/lib.rs`. Rebuild the static example with `cargo run --locked -- --preview` when the position changes. A test compares the export with the live model.
* The development host in `src/main.rs` embeds its own page plus the shared table script and styles. Rebuild after changing them. It never serves the public solution tree or other repository files.
* Open `site/index.html` locally to play the public version. Only `site/` on public `main` is deployed to the [website](https://familycardhouse.com/). The [hosting configuration](https://github.com/derekbreden/derekbreden.com/blob/main/door/config/door.toml) routes www to the main address and disables the page interaction recorder. [Website privacy](https://familycardhouse.com/-/privacy) describes the underlying service.
