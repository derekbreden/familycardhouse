# Which computer is the server?

**This app makes your laptop the server.** It deals, validates a move, updates the score and sends each person only the information that seat may see. Hosting the website, helping two devices find each other, running a game and forwarding video are four different jobs.

## What runs today

| Place | What works | What stops when it stops |
| --- | --- | --- |
| Public website (`site/`) | Solo play for all six games, hosting options, terms, desktop release links and checkout through the relay (live Stripe secret keys pending activation) | Loading a game downloads the table and rules. The open tab deals, runs the computer players and scores locally. A refresh starts a new game. |
| Full House host server (`crates/fch-host`, `crates/fch-net`, `web/`) & desktop app (`desktop/tauri/`) | All six authoritative game engines (`Pitch`, `Rolling Green Shuffle`, `Nerts`, `Cribbage`, `Bridge`, `Tiles`) with durable `.fchhouse` bundles, embedded WebRTC voice/video in the same window (audio-only/external-call modes, PiP, draggable/pinch-zoom tiles), preview-crawler-safe `/join/<code>` links, host admission/revocation, direct-first UPnP IGD / NAT-PMP / PCP + Let's Encrypt 160-hour IP-address ACME v2 TLS + outside HTTPS probe, automatic Cloudflare relay fallback, and `--offline-services` for strictly local/direct play | Closing the laptop or app pauses remote play; saved house state and rules persist in the `.fchhouse` bundle. |
| Mobile companion apps (`mobile/ios/`, `mobile/android/`) | Free iOS app (Swift 6 + XcodeGen, with six offline games, QR invite scanning and native live tables) and Android app (Capacitor 6); App Store / Play Store submissions pending | Native offline play continues without a network; live tables depend on the active host or managed house. |
| Cloudflare relay, ICE broker, managed cloud house & commerce worker (`relay/`, live at `fch-relay.derekbreden.workers.dev`) | Zero-storage hibernatable blind binary relay (`RelayRoom`) for `$20` desktop fallback, strict caller-IP HTTPS reachability probe (`POST /v1/probe`), WebRTC STUN/ICE broker (`GET /v1/ice`; appends 4-hour Cloudflare Realtime TURN credentials once `CF_TURN_*` secrets are configured), `$20/month` always-on managed cloud house (`ManagedHouseRoom` SQLite Durable Object with lossless two-way `.fchhouse` migration and WebRTC signaling), live demo table, and Stripe checkout/portal/webhook endpoints ready for live keys | If the worker is unreachable, direct-hosted and `--offline-services` laptop games still work directly; assisted fallback, managed houses, and web checkout wait for the worker. |
| Loopback two-trick rehearsal (`cargo run --locked`) | Single native process, one table, five seat links, two tricks, state held in memory on an ephemeral IPv4 loopback port for quick seat-isolation verification | Closing it ends the rehearsal. Links only work on the same computer. |

For normal play, run the full House server (`cargo run --locked -- serve ...`, or the packaged Tauri desktop app), which keeps the authoritative game and `.fchhouse` state on the host, attempts verified direct HTTPS first, and falls back to the blind Cloudflare relay automatically while running embedded WebRTC media in the same window.

The zero-argument `cargo run --locked` mode remains available as a deterministic two-trick loopback rehearsal: it binds only to an ephemeral IPv4 loopback port, uses URL-fragment bearer seat keys, and holds state in memory to prove seat-view separation locally. Do not expose the loopback rehearsal listener through a router or tunnel.

## Agreed direction from the Windows hosting discussion

> I'd design the desktop client to attempt direct hosting first, automatically verify that an outside browser can reach it over HTTPS, and fall back to assisted hosting when necessary.

The founder accepted this explicitly.

> Yeah - that's great, we provide a minimal cheap for us service on our infrastructure for everyone, and most can avoid our infrastructure entirely.

**Direct first and automatic fallback are decisions.** How many hosts succeed, how to do the outside check independently and what fallback costs are empirical questions. Keep an ordinary phone browser as the guest test. Nobody at the table should have to learn about port forwarding.

## Two prices, three routes

| Role | Deal and saved house | How a guest gets in | When the laptop sleeps |
| --- | --- | --- | --- |
| $20 desktop, direct | Laptop | Browser connects over trusted HTTPS to the laptop, or uses the LAN locally | Remote game pauses |
| Same purchase, assisted | Laptop | An introduction or an outbound path through our infrastructure when necessary | Remote game pauses |
| $20 per month (Web, Apple, or Google Play) | A dedicated logical house on our service (StoreKit 2 & Play Billing integration planned beside existing Stripe checkout) | Same invitation and seat experience; organizer can also start and manage the hosted house from iPhone, iPad, or Android with 1-tap store cancellation | Authorized family members can still play even when the laptop is closed |

Assistance comes with every desktop purchase: “a minimal cheap for us service on our infrastructure for everyone.” Never surprise a host with an upgrade prompt because of their ISP. Measure what each house uses so the service stays minimal and cheap. A stable, friendly link can depend on a service even if the actual game bypasses it.

```text
 Guest taps the host's link
       |
       +--- direct HTTPS, verified from outside ----------> laptop
       |
       +--- optional rendezvous or outbound relay -------> laptop
       |
       +--- family chose managed hosting ----------------> managed house

 Each pair of people on video
       +--- direct media where possible
       +--- relay for paths that need it
```

### Sharing a house

The desktop app serves the game from the family’s laptop. Leave it awake while anyone is playing. A direct invitation and a relayed invitation both reach this laptop. An offline laptop cannot take a new guest through either route. The relay carries the connection and leaves the house file on the laptop.

Each game has its own invitation. The host opens a game, optionally adds a short title and estimated player count, then shares the link. Changing the title or count keeps the invitation. Finishing, ending or canceling closes it and any pending requests. Opening another game, even the same kind, starts with a fresh link. Saved chairs, house rules, score history and the call survive. A private seat link is separate and should only go to the person taking that chair.

People on the call choose whether to play. A guest can join the call alone or sit out before the deal. Only present players who joined this game receive a hand. A late arrival can visit. Invitations, joins, the deal, moves and an explicit end belong to the current game. An interrupted player can resume the same hand from their device. An old invitation cannot put them into a different one.

A managed house serves the same web table and runs the shared game engines on the Worker. Its owner link opens the house controls. The owner's link, individual seat links and the house file are private. The guest link is the one to share with family. A successful local managed game verifies play and recovery, but says nothing about availability of subscriptions or automatic backups.

A public link preview contains no roster, camera image, score, card, token or personalized game title. Opening it does not take a seat. The signed-in house response contains the score history. Each new result keeps the names and scoring sides as they were at the finish. Older records without that pairing can still identify the game, date and participants.

### First connection experiment

Start with the physical Mac on the available home network. The independent guest may be in the cloud. Later repeat with the Windows host in the cloud and the Mac outside it. Capture the actual direction of each path, including who received the inbound connection. A cloud guest joining the Mac tests residential ingress. The same guest successfully hosting a return match exercises a different network. Follow the [verification order](plan.md) through final hardware confirmation.

1. Keep host controls local. Build a separate, minimal guest entry point with expiry, rate and body limits, private seat admission and recovery. Bind an invitation to a house, never to an administrator. A preview crawler fetching a link must not sit down, spend a one-use key or learn a hand.
2. On an opted-in test host, identify available LAN, public IPv4 and IPv6 paths. Consider explicit, time-limited mappings using UPnP IGD, NAT-PMP or [PCP](https://www.rfc-editor.org/rfc/rfc6887.html). Show the host what access is being offered. Remove mappings on close, expire leases on crash and respect firewall policy. The guests only need outbound access for the card game.
3. Prove the entire path with an off-network device, trusted TLS, a challenge scoped to that instance, correct app version and an actual guest join. A router reporting a public address proves much less. Record time to first usable seat. Try cellular data, a second household and a browser embedded in a text app. Check the same home network too, where router loopback may fail. Do not implement a general service for probing arbitrary URLs.
4. When direct access fails or takes too long, try an outbound authenticated channel from the host, or a small page and signaling service for [WebRTC data channels](https://webrtc.org/getting-started/peer-connections). Test whether a thin WebSocket relay for game traffic is simpler. Limit what the relay can see and forward. Revoke at the house. A helper that delivers the browser code still has a trust role.
5. Keep the direct route usable independently. Switch off our discovery, website and relay in a test. Document what still works locally, from a saved installer, with the host’s own address or provider, and with a replacement introduction service. Make a new invite after an address change. Do not claim that a family behind two restrictive networks can always meet without outside help.

### Connection choices preserved from the side discussion

| Candidate | What happens to the text and the game | Independence test |
| --- | --- | --- |
| Direct IPv4 or IPv6 | The laptop serves both the page and game over HTTPS. A family can provide its own name. | Remove all company endpoints, including the reachability check. Can an outside guest still join using a fresh address? |
| Assisted introduction | A small service delivers an invite or a browser client and introduces peers. The game can take a direct data channel. | Disable signaling during play, then try a new device. Record the difference between a continuing and a new session. |
| Reverse tunnel | The laptop opens an outbound WebSocket. A per-house subdomain or a shared endpoint routes game commands. The laptop holds the state. | Disable the tunnel and rejoin through another route. Confirm the laptop still has the deal. Measure relay bytes separately from video. |
| Family-selected provider | The owner can bring a tunnel such as Funnel, their own server or manual WebRTC signaling. | Replace our service with theirs. Check setup effort, trusted origins and browser compatibility. |
| Onion service | A stable, owner-controlled address could be integrated into an installed client. | Ordinary phone browsers need another route. Keep media separate. This does not meet the primary guest test on its own. |

A stable address supplied by us can remain useful as an option. Do not route every visit through a mandatory company page for its convenience. A link is an address. Admission, a seat and permission to stand in for the host are different things.

### What the IP certificate finding changed

The laptop can serve trusted HTTPS on its own address, with no domain name. That is half the problem solved. The other half is being reachable.

[Let’s Encrypt announced publicly trusted IPv4 and IPv6 certificates](https://letsencrypt.org/2026/01/15/6day-and-ip-general-availability) with a 160-hour lifetime. A week is 168 hours. A computer opened only on Sundays can have an expired certificate every time. Automate renewal while running and safe reissue on start. Exercise staging, failure, rate limits, address changes and a sleeping laptop before a live family trial.

For IP validation, [HTTP-01 uses public TCP 80 and TLS-ALPN-01 uses 443](https://letsencrypt.org/docs/challenge-types/). A random mapped game port alone does not solve validation. IPv6 still needs an allowed inbound path and a compatible guest. A valid certificate for yesterday's address cannot make a stale link safe. A domain name resolves a different problem. The certificates for this project's website say nothing about a laptop's reachability.

The separate discussion also considered [an outbound tunnel](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/), a family-selected provider such as [Funnel](https://tailscale.com/docs/features/tailscale-funnel), manually exchanged WebRTC introductions and an [onion address](https://community.torproject.org/onion-services/overview/). Each changes the dependency or asks more of a guest. Keep the normal text-to-browser path as the test.

### The denominator matters

The [2016 US panel in NAT Revelio](https://www.caida.org/catalog/papers/2017_tracking_big_nat_across/tracking_big_nat_across.pdf) counted 2,009 simple home NAT, 85 public, 76 carrier NAT and 307 inconclusive cases among 2,477. The 1,300 matching public addresses read through UPnP did not test opening the necessary ports. The carrier cases in that sample came from one satellite ISP. [FCC Figure 31](https://docs.fcc.gov/public/attachments/DOC-421557A1.pdf#page=30) reported 57% cable and 37% fiber among qualifying residential 100/20 Mbps or faster connections in June 2025. [Spectrum](https://www.spectrum.net/support/internet/advanced-wifi-advanced-settings) enables UPnP by default and [Xfinity](https://www.xfinity.com/support/articles/configure-device-discovery-for-wifi) supports automatic port opening on some gateways. [T-Mobile Home Internet](https://www.t-mobile.com/support/home-internet/connect) is the counterexample. The side discussion agreed a typical US home on cable or fiber probably has an ordinary router, and that the exceptions had been given too much prominence. One household at the table that can host is enough.

The founder expects that “most can avoid our infrastructure entirely,” and the panel above backs the router half of that: ordinary home NAT dominates. Nobody has a current figure for how many routers grant the mapping HTTPS needs. Count all attempted hosts. Report separately how many can issue a trusted address without manual work, how many can play directly after introductions, how many need signaling or a game relay, and which media streams use a relay. Include failures and inconclusives. Testing with a company probe is itself contact with our infrastructure.

### Video can fail independently

Start with the five-person [WebRTC](https://webrtc.org/) experiment. Each person may send four streams in a mesh, or send one upstream stream to a forwarding service. Test actual uplink, CPU, heat, audio quality, battery, echo and phone background behavior. A TURN path for video can be necessary when the game connects directly. An assisted game can have direct media. Count bytes in each direction at the billing boundary. Compare with an SFU if fan-out or power hurts. Preserve audio and play through a bad camera or a lost relay.

## Before a real house

* Keep the authoritative game on one host at a time. Version actions and snapshots. Validate each action against the current seat and rules. Reconnect from a per-seat view. A second device taking over must invalidate the old control token without exposing a hand to another guest. Test duplicate messages, a stale tab and a host restart.
* Separate permissions to invite, watch, play, kick, pause, handle a dispute and administer. Confirm a person before disclosing cards. Support removal and re-entry without an account. Never assume a friendly table has a trustworthy forwarded link. Do not put live credentials in logs, analytics or page previews. Do not send play traffic through the public website's request recorder.
* Keep house preferences, scores, seats and rules distinct from personal display settings and temporary hand data. Design a portable versioned export, recovery and deletion. Test moving a desktop house onto a replacement computer, to a managed house, and back without two active copies. A local game needs a separate backup to survive a lost disk.
* Make assistance inspectable. Ask trial participants before collecting diagnostic data. Prefer local counters and redacted aggregates. Never capture audio, video, contacts or hands for telemetry. Identify which operators can observe metadata or plaintext in each mode before making privacy claims. The [public preview's hosting notice](https://familycardhouse.com/-/privacy) is separate from the design for family sessions.
