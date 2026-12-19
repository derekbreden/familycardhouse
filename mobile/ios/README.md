# Family Card House for iPhone and iPad

Free native SwiftUI companion app for joining any Family Card House invitation on iPhone or iPad. A web browser is always enough to play for free; this companion app adds personal preferences that follow you across every house you visit, persistent per-house seats, Universal Links straight back to your chair, Picture-in-Picture video, and background audio.

## Architecture

- **`Packages/FCHMobileCore`** — Multi-platform Swift 6 package (iOS 17+ and macOS 14+) containing:
  - `PersonalPrefs` & `PersonalPrefsStore` (handedness, card sort, card index size, high contrast, video layout, auto-join audio/camera, low-bandwidth mode) saved locally on the player's own device.
  - `HouseBookmark` & `HouseBookmarkStore` for saved houses and deterministic per-house persistent data store UUIDs.
  - `InviteLinkParser` handling `https://familycardhouse.com/join/...`, direct `https://<host>:<port>/join/...`, local home Wi-Fi links, and `familycardhouse://join?...` deep links while rejecting untrusted schemes and plain public HTTP.
  - `OriginPolicy` enforcing strict origin confinement across `WKWebView` navigations, redirects, subframes, media permissions, and native bridge calls.
  - `NativePrefsInjection` injecting `window.__FCH_NATIVE_PREFS__` and `window.fchNative` cleanly into the active house table.
- **`FCHMobile`** — Native SwiftUI + `WKWebView` client (iPhone & iPad, iOS 17+, Swift 6):
  - `allowsInlineMediaPlayback = true`, `allowsPictureInPictureMediaPlayback = true`, and `mediaTypesRequiringUserActionForPlayback = []` with an `AVAudioSession` configured for video chat (speakerphone, Bluetooth, and background audio).
  - Persistent per-house `WKWebsiteDataStore(forIdentifier:)` so cookies and seat continuity survive app switches and restarts.
  - Universal Links (`applinks:familycardhouse.com`) and `familycardhouse://` deep links returning directly to the guest's seat.
  - Native Personal Preferences sheet and Saved Houses picker.

## Build and Test

```bash
# 1. Run core unit tests on macOS (no Simulator runtime needed)
swift test -j 1 --package-path mobile/ios/Packages/FCHMobileCore

# 2. Generate Xcode project and build for iOS Simulator (unsigned)
cd mobile/ios
xcodegen generate
xcodebuild -jobs 1 \
  -project FamilyCardHouse.xcodeproj \
  -scheme FamilyCardHouse \
  -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build
```
