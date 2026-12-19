# The second Sunday

**Proposed first milestone** — five people play their own 13-point Pitch on video with a Windows laptop keeping the game. A week later the usual helper is unavailable. The host opens the same house, the family finds its seats, and nobody has to reconstruct last week’s rules.

The family decides whether it is good enough to use again. The test is what they choose on the following Sunday. The developer can be a player without being technical support for every hand.

## What is settled

| Decision | Consequence |
| --- | --- |
| Family Card House | The family has a place of its own. The website explains the purchase. A guest link belongs to the host. |
| $20 once for the desktop host, or $20/month for us to host | One payer. No extra fee per person. Same games and family rights are the design goal. Explain the different work each price pays for. |
| Windows and Mac both play and host | Prioritize Windows. Build shared pieces on a Mac where that gets the Windows experience working sooner. Exercise real Windows packaging, firewall and sleep behavior early. |
| Web, iPhone and Android | A browser is enough to play for free. Mobile apps play and join only. People who prefer an app can choose one from the browser and return to the same seat. |
| Pitch, Rolling Green Shuffle, Cribbage, Bridge | Start with five-handed 13-point Pitch. Preserve the other three as first-class games. The order after Pitch is open. |
| Video | Conversations start as people arrive and can outlast the score. Preserve a guest’s choice to stay in another call, play without a camera or join with audio only. |

The desktop app tries a direct connection first, checks actual outside HTTPS reachability and falls back to a minimal service automatically. This applies to desktop purchases as well. No decision yet on how much infrastructure will be needed, which providers to use, the support term, permanent addresses, licensing, store distribution or warranty.

## What to build next

### 1. Get the family’s decisions on paper and a phone into the room

Do two things in parallel. Watch the actual game from setup through scoring and write the [example hands](games.md). At the same time replace one of the local rehearsal tabs with a phone on cellular data. Send a short text, let the guest choose a name, have the host admit them, and play the two existing tricks. The browser must load with ordinary trusted HTTPS and no installation, account or certificate warning. Test who gets another person’s seat when a text is forwarded.

Use a Windows machine on a real residential connection. Try an independent direct link and force the assisted route by choosing a network without an inbound path. Make the same browser flow work for both. Time opening the house through first play. Save the route and failure reason in a local, readable diagnostic report for the owner. No changes to a household router during development without its owner’s consent.

**Ready to advance** when the Windows host can tell who got in, revoke the invitation, close the room and bring it back. A phone can leave to answer a text and return to the same private hand. Test again after a week of sleep. See [hosting](hosting.md).

### 2. Run a video visit before building a full lobby

Add voice first and video alongside play in this small room. Get five real devices together with ordinary household internet and a mix of browser and phone clients. Two people should be able to talk before everyone arrives. A late fifth player, permission denial, a lost camera, a weak connection or a player leaving should not end the conversation or corrupt the game.

Exercise speakerphone, Bluetooth, echoes from two people in the same room, a phone call, a switch from Wi-Fi to cellular, camera rotation, a browser going into the background and a call already in progress. Play without using our call. Preserve a visible mic and camera state. Decide when to join audio based on what the person did.

**Ready to advance** when people can hear one another through a long visit, play through a failed video connection and say goodbye on their own terms. Record the distribution of effective bitrates and actual paid egress with permission. Use [the mixed-family calculator](costs.md) before selecting a transport or promising long-term assistance.

### 3. Finish one real game and save the house

Grow the end position into a complete round under the family’s rules. Deal privately, bid, select trump and a partner, discard, play, score and settle the match. Let people check how the points were awarded. Reconcile a disputed move deliberately. Deal again with a different dealer. Preserve the game through a dropped connection, duplicated move, crash and sleep. Rejoin without revealing an opponent’s hand.

Separate persistent seats, house rules and scores from ephemeral links, a device’s preferences and the current deal. Save and restore locally. A regular can change phones. Someone else can take an empty chair with the host’s consent. A household can reset its invitations without erasing its history. Do not require a family to navigate a rule encyclopedia every week.

**Ready to advance** when a real score sheet agrees with the software, an interrupted hand resumes correctly, and a second Sunday starts without the usual setup favor.

### 4. Make it a desktop app and a good guest everywhere

The small Rust host and browser surface are an engineering starting point. Package the same core in a signed Windows application with a visible open/closed status, copyable link, clear behavior on lid close and a tested update and recovery path. Evaluate a thin native shell such as Tauri with WebView2 on Windows and WebKit on macOS. Validate installer trust, camera permissions and wake behavior on a clean machine before settling on a shell. Ship a Mac host as well. An earlier desktop project showed a shared native service could work, but its business and distribution terms do not transfer.

Give the phone browser a comfortable hand before asking anyone to install anything. Then build the iPhone and Android clients around capabilities that earn a place on a player’s device. An installed client can remember a player’s layout across houses and open an existing invite. Preserve the browser route at every step, including a declined installation. Exercise deep links from text, an embedded browser and a different default browser.

**Ready to advance** when the host can do the ordinary things without a terminal and a guest can choose web or app without losing a place. Confirm on real phones and desktops with their normal accessibility, sound and notification settings.

### 5. Prove the transaction, recovery and exit

An owner should be able to inspect a working deal before paying. Write down the desktop purchase, activation and reinstall rights, ordinary assistance, actual support window and what continues when support stops. Restore the house on a replacement machine. Exercise the laptop with our services blocked and identify the remaining dependencies in ordinary language. Agree on a transfer to another family member before promising it.

For $20/month show the same house operating while the laptop is off. Decide who can open it, how it is backed up, who can recover it and what happens on cancellation. Demonstrate moving between modes both ways. Explain our actual data access and costs. Test whether families value the difference at that price with a concrete demonstration. The original $5 wording exercise was never evidence that people would buy this service.

**Ready to charge** when the terms describe demonstrated behavior, the long-lived desktop cohort is affordable, and households can see exactly what they keep. Expand the other games against their own recorded examples. Each game inherits the social table, the invitation and video, while owning its own rules and controls.

## Look outside card games

People form expectations in the apps they voluntarily use with friends. A guest may try to pinch a face bigger, move it away from their hand, swap devices, talk to someone else, briefly show a picture, sort cards, mute privately or pick the call back up from the lock screen. These are hypotheses. Nobody in the family has promised to want them.

Watch the first attempt. Someone can quietly work around a small disappointment and forget it by the end of a lovely four-hour visit. Ask permission to observe. Keep notes about the task, the first gesture, what happened and what the player did next. Skip real names, contact details and private conversation. Compare with ordinary texting, video calls and shared activities. Investigate gaps even when the family did not explicitly ask about them.

When a later observation contradicts an early assumption, revisit the original request, document what is actually known and check which decisions depend on the assumption. “Free desktop” and “please install our app” are examples of plausible guesses that would have produced the wrong product.
