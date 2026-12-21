# Family Card House for Android

The free Capacitor 6 companion for Android phones and tablets includes six offline Solo tables, Settings, House Rules, saved house shortcuts and Android App Links for joining a family table. The local shelf and practice tables share the same preferences. A house opened on another web origin keeps its own browser storage.

## Architecture

- **`src/prefs.ts`** — Personal Settings store the player's name, handedness, card size, suit colors, appearance and call preferences in Capacitor Preferences. Video starts around the table.
- **`build.mjs`** — Packages the site's Solo engine, game renderers, shelf art and settings into `web/`. Run `./web/solo/build.sh` from the repository root first when modifying the shared source.
- **`src/invite.ts`** — `parseInviteLink`, `HouseBookmark`, and strict origin confinement handling `https://familycardhouse.com/join/...`, direct `https://<ip>:<port>/join/...`, home Wi-Fi links, and `familycardhouse://join?...` deep links while rejecting untrusted schemes and plain public HTTP.
- **`src/bridge.ts`** — Exposes `window.__FCH_NATIVE_PREFS__` and `window.fchNative`, listens for Android App Links via `@capacitor/app`, and navigates straight back to the player's seat.
- **`android/`** — Capacitor 6 Android project with `CAMERA`, `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `BLUETOOTH_CONNECT`, `INTERNET`, Picture-in-Picture (`supportsPictureInPicture="true"`), App Links intent filters for `familycardhouse.com`, and `res/xml/network_security_config.xml` (HTTPS enforced externally, cleartext allowed only for loopback and home Wi-Fi `.local`/`.lan`/`.home.arpa`).

## Build and Test

```bash
cd mobile/android
npm install
npm test
local-url web/index.html
```

To sync and build an Android APK / AAB with Android SDK + Gradle:

```bash
cd mobile/android
npm run sync
npm run android:build-release
```
