# Family Card House for Android

Free Capacitor 6 companion app for joining any Family Card House invitation on Android phones and tablets. A mobile browser is always enough to play for free; this companion app adds personal preferences that follow you across every house you visit, saved house shortcuts, Android App Links straight back to your chair, and Picture-in-Picture video.

## Architecture

- **`src/prefs.ts`** — `PersonalPrefs` schema (`display_name`, `handedness`, `card_sort`, `index_size`, `high_contrast`, `video_layout`, `auto_join_audio`, `auto_join_camera`, `prefer_low_bandwidth`) matching iOS and Rust, stored locally via Capacitor Preferences.
- **`src/invite.ts`** — `parseInviteLink`, `HouseBookmark`, and strict origin confinement handling `https://familycardhouse.com/join/...`, direct `https://<ip>:<port>/join/...`, home Wi-Fi links, and `familycardhouse://join?...` deep links while rejecting untrusted schemes and plain public HTTP.
- **`src/bridge.ts`** — Exposes `window.__FCH_NATIVE_PREFS__` and `window.fchNative`, listens for Android App Links via `@capacitor/app`, and navigates straight back to the player's seat.
- **`android/`** — Capacitor 6 Android project with `CAMERA`, `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `BLUETOOTH_CONNECT`, `INTERNET`, Picture-in-Picture (`supportsPictureInPicture="true"`), App Links intent filters for `familycardhouse.com`, and `res/xml/network_security_config.xml` (HTTPS enforced externally, cleartext allowed only for loopback and home Wi-Fi `.local`/`.lan`/`.home.arpa`).

## Build and Test

```bash
cd mobile/android
npm install
npm test
```

To sync and build an Android APK / AAB with Android SDK + Gradle:

```bash
cd mobile/android
npm run sync
npm run android:build-release
```
