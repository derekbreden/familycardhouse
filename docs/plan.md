# The second Sunday

**First family milestone** — five people play their own 13-point Pitch on video with the available Mac keeping the game on a residential connection. Rehearse the same deal and recovery cases on cloud Windows. A week later the person who usually sets up the game is running late. The house is already open on the Mac, the family finds its seats, and nobody has to reconstruct last week’s rules.

The family decides whether it is good enough to use again. The test is what they choose on the following Sunday. The developer can be a player without being technical support for every hand.

## What is settled

| Decision | Consequence |
| --- | --- |
| Family Card House and Family Cardhouse | Both names belong to [the same place](https://familycardhouse.com/). The website explains the purchase. A guest link belongs to the host. |
| $20 once for the desktop host, or $20/month for us to host (flat everywhere) | One payer, same flat $20 across Web, Apple App Store, Google Play, and desktop stores. No extra fee per person. Same games and family rights are the design goal. Offering the $20/month cloud option through Apple and Google lets someone setting up a house get 1-tap store cancellation without treating mobile as a different product. |
| Windows and Mac both play and host | Windows is the priority. Test it in the cloud throughout development. The Mac and home network are available for physical trials. The only physical Windows laptop will be a family member's, after they've bought it, so it comes last. Everything before it needs a lot of rigor. |
| Web, iPhone and Android | A browser is enough to play and join for free. Mobile apps play solo offline, join any family table free, and (planned via StoreKit 2 / Play Billing) let a family organizer open a $20/month hosted cloud house directly from their phone or iPad; laptop hosting remains on Mac and Windows. People who prefer an app can choose one from the browser and return to the same seat. |
| Pitch, Rolling Green Shuffle, Nerts, Cribbage, Bridge and Tiles | All six are first-class games in scope on the shared House engine. Start with five-handed 13-point Pitch and weekly Tiles alongside the family's real games, expanding cleanly through Rolling Green Shuffle, Nerts, Cribbage and Bridge. Two of the family already play [Tiles](games.md#five-other-games-that-shape-the-design) every week. |
| Video | The game and the call share one window, so nobody runs two apps. Conversations start as people arrive and can outlast the score. |

The desktop app tries a direct connection first, checks actual outside HTTPS reachability and falls back to a minimal service automatically. This applies to desktop purchases as well. No decision yet on how much infrastructure will be needed, which providers to use, the support term, permanent addresses, licensing, store distribution or warranty.

## Where the evidence comes from

| Available during development | What to prove | What it leaves open |
| --- | --- | --- |
| Cloud Windows | Build and run the actual Windows executable. Check the interface, recovery and packaging on clean machines. | The particular laptop’s drivers, lid, audio devices, local firewall prompts and ISP |
| Physical Mac on the home network | Host a real session, sleep and resume, change connections, recover a deal, measure video and test the household router with an outside guest. | Windows-specific behavior and how common this network configuration is |
| Independent off-network client | Follow the host's real invitation, check HTTPS, play and rejoin. Reverse roles and use the Mac as a guest of a cloud Windows host. | A mobile-sized browser window still needs a real phone to verify texting, permissions and handoff. |

These tests complement each other. Keep the operating system, binary version, network path, workload and outcome with each result. Mark an injected failure as simulated. Keep personal details and links out of reports. A green Windows job and a good game on the Mac still leave the combined Windows-at-home case open.

## What to build next

### 1. Get a guest across the internet

Watch the actual game from setup through scoring and write the [example hands](games.md). In parallel, move one of the five seats outside the host’s network. Use the Mac at home and an independent cloud browser first. A phone on cellular data is the next guest when available. Use a real invitation, ordinary trusted HTTPS and no account or installation. Have the host admit the guest and revoke the link. Check what happens if the text is forwarded.

Try direct first. Exercise automatic assistance by deliberately making the direct path unavailable in the test. Confirm both routes lead to the same private hand. Repeat with the Windows binary in the cloud and a guest at home. Keep the residential ingress result separate from the cloud ingress result. Time opening the house through first play. The [connection tests](hosting.md) require a guest entry point designed for internet access. The current loopback rehearsal stays local.

**Ready to advance** when each host can admit someone, play both tricks, handle a lost connection, revoke the invitation and close the room. Return after a week away. Exercise actual sleep on the Mac and controlled suspend, restart and clock-expiry cases in cloud Windows where available.

### 2. Run a video visit before building a full lobby

Add voice first and video alongside play in this small room. Get five real devices together with ordinary household internet and a mix of browser and phone clients. Two people should be able to talk before everyone arrives. A late fifth player, permission denial, a lost camera, a weak connection or a player leaving should not end the conversation or corrupt the game.

Exercise speakerphone, Bluetooth, echoes from two people in the same room, a phone call, a switch from Wi-Fi to cellular, camera rotation, a browser going into the background and a call already in progress. Play without using our call, with audio only, and without a camera. Preserve a visible mic and camera state. Decide when to join audio based on what the person did.

**Ready to advance** when people can hear one another through a long visit, play through a failed video connection and say goodbye on their own terms. Record the distribution of effective bitrates and actual paid egress with permission. Use [the mixed-family calculator](costs.md) when selecting a transport.

### 3. Finish one real game and save the house

Grow the end position into a complete round under the family’s rules. Deal privately, bid, select trump and a partner, discard, play, score and settle the match. Let people check how the points were awarded. Reconcile a disputed move deliberately. Deal again with a different dealer. Preserve the game through a dropped connection, duplicated move, crash and sleep. Rejoin without revealing an opponent’s hand.

Separate persistent seats, house rules and scores from ephemeral links, a device’s preferences and the current deal. Save and restore locally. A regular can change phones. Someone else can take an empty chair with the host’s consent. A household can reset its invitations without erasing its history. Do not require a family to navigate a rule encyclopedia every week.

**Ready to advance** when a real score sheet agrees with the software, an interrupted hand resumes correctly, and a second Sunday starts without the usual setup favor.

### 4. Make it a desktop app and a good guest everywhere

Begin a Windows release build alongside the first shared work. Once an installer exists, move the exact signed candidate onto a fresh cloud Windows image without development tools. Check its signature, install under a standard account, launch, decline camera access, open a house, upgrade from the previous version, interrupt an update and restore the same house. Confirm uninstall and reinstall preserve only what the owner chose. Test the actual embedded browser if we choose a native shell. Headless Edge alone does not verify WebView2 or an installer.

On the Mac, exercise the packaged app, clear open/closed status, copying the link, media permissions, wake and recovery on the home network. If evaluating Tauri, compare WebView2 in the cloud and WebKit on the Mac. Reuse the shared Rust core wherever practical.

Give the phone browser a comfortable hand before asking anyone to install anything. Then build the iPhone and Android clients around capabilities that earn a place on a player’s device. An installed client can remember a player’s layout across houses and open an existing invite. Preserve the browser route at every step, including a declined installation. Exercise deep links from text, an embedded browser and a different default browser.

**Ready to advance** when the host can do the ordinary things without a terminal and a guest can choose web or app without losing a place. Use cloud Windows, the Mac and available phones. Record which sound, accessibility and notification settings were actually exercised.

### 5. Prove the transaction, recovery and exit

An owner should be able to inspect a working deal before paying. Write down the desktop purchase, activation and reinstall rights, ordinary assistance, actual support window and what continues when support stops. Restore the house on a replacement machine. Exercise the laptop with our services blocked and identify the remaining dependencies in ordinary language. Hand the house to another family member and check it keeps working.

For $20/month show the same house operating while the laptop is off. Decide who can open it, how it is backed up, who can recover it and what happens on cancellation. Demonstrate moving between modes both ways. Explain our actual data access and costs. Show a family the difference concretely, so they can see what the monthly price buys.

**Ready to charge** when the terms describe demonstrated behavior and households can see exactly what they keep. Expand the other games against their own recorded examples. Each game inherits the social table, the invitation and video, while owning its own rules and controls.

### 6. Last, confirm on the family's Windows laptop

The first physical Windows test happens on a family member's laptop, after they've bought it. By then the Windows candidate should be installable, playable and recoverable on the evidence above. Keep the tested build identifier, recovery instructions and a known-good fallback handy. No developer checkout, debugging tools or special router preparation on that computer.

Let the owner take the ordinary route from download to first deal. Observe the prompts the person actually sees, display scaling, camera and microphone selection, audio, lid close and resume, Wi-Fi recovery, and an outside guest returning to the correct seat. If something breaks, get the gathering going through the proven fallback and reproduce the fault elsewhere. The owner’s time is for playing cards.

## Look outside card games

People form expectations in the apps they voluntarily use with friends. A guest may try to pinch a face bigger, move it away from their hand, swap devices, talk to someone else, briefly show a picture, sort cards, mute privately or pick the call back up from the lock screen. Nobody will think to ask for these. Some of the things they expect come from software the founder hasn't used.

Watch the first attempt. Someone can quietly work around a small disappointment and forget it by the end of a lovely four-hour visit. Ask permission to observe. Keep notes about the task, the first gesture, what happened and what the player did next. Skip real names, contact details and private conversation. Compare with ordinary texting, video calls and shared activities. Investigate gaps even when the family did not explicitly ask about them.

When a later observation contradicts an early assumption, revisit the original request, document what is actually known and check which decisions depend on the assumption.
