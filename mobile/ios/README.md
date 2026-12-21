# Family Card House for iPhone and iPad

Free 100%-native SwiftUI app for playing all six Family Card House games offline on iPhone and iPad, or joining any private family table hosted on a Mac or Windows computer over home Wi-Fi or across town — with zero `WKWebView`, zero ads, and zero accounts.

## Architecture

- **`crates/fch-mobile-ffi` + `scripts/build_xcframework.sh`** — Compiles the shared pure-Rust game engine (`fch-games` + `fch-core`, including the bundled 172k-word `ENABLE1` crossword dictionary) into `Frameworks/FCHEngine.xcframework` (`ios-arm64`, `ios-arm64-simulator`, `macos-arm64`).
- **`Packages/FCHMobileCore`** — Multi-platform Swift 6 package (iOS 17+ and macOS 14+) linking `FCHEngine.xcframework` and providing:
  - `RustEngineBridge` & `SoloTableDriver`: typed seat states, legal action parsers, and offline AI tablemates across all six games (Pitch, Rolling Green Shuffle, Nerts, Cribbage, Bridge, Tiles).
  - `LiveHouseClient`, `LiveHouseConnection` & `KeychainTokenStore`: native async HTTP + `URLSessionWebSocketTask` client speaking directly to `fch-host` over LAN/HTTPS or the assisted relay (`<house>.familycardhouse.com`), with Keychain seat-token persistence.
  - `PersonalPrefs` & `PersonalPrefsStore`: handedness, 4-color high-contrast suits, card index size, sort order, display name, and family video/audio preferences.
  - `InviteLinkParser`, `OriginPolicy` & `HouseBookmarkStore`: validates Universal Links, direct HTTPS/LAN links, and `familycardhouse://` deep links while rejecting untrusted schemes and plain public HTTP.
- **`FCHMobile`** — 100%-native SwiftUI app (iPhone & iPad, iOS 17+, Swift 6):
  - `WelcomeHomeView`, `HostOptionArtworkView`, `AlwaysOnHouseDetailView`, `CloudSubscriptionManager` (StoreKit 2 `$20/month` Always-on house + Keychain-backed credentials + `.storekit` local test config), `HouseSheet` (native QR + ShareLink + `.fchhouse` backup + Manage Subscription), `JoinFamilyTableView` (QR camera scanner + invite link + native Doorway/Knock admission), `GameShelfView`, `SettingsSheetView`, and `TableRoomView`.
  - Six dedicated native game tables under `FCHMobile/Views/Games/`: `PitchGameView`, `RollingGreenGameView`, `NertsGameView`, `CribbageGameView`, `BridgeGameView`, and `TilesGameView`.

## Build and Test

```bash
# 1. Build the bundled Rust engine XCFramework (required once after a clean clone)
mobile/ios/scripts/build_xcframework.sh

# 2. Run core Swift tests on macOS (tests all 6 games via FCHEngine.xcframework + live protocol)
swift test --package-path mobile/ios/Packages/FCHMobileCore

# 3. Generate Xcode project and build for iOS Simulator (unsigned)
cd mobile/ios
xcodegen generate
xcodebuild \
  -project FamilyCardHouse.xcodeproj \
  -scheme FamilyCardHouse \
  -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build

# 4. Archive and upload a signed Release build to TestFlight (uses ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8)
ASC_ISSUER_ID="<uuid>" ASC_KEY_ID="<key_id>" \
  mobile/ios/scripts/upload_testflight.sh --bump-build
```
