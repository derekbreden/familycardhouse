# Family Card House Desktop (Tauri v2 — Windows and macOS)

**This app makes your laptop the server.** Open it on Windows or Mac and keep the laptop awake while the family plays cards and talks on video.

This crate is a standalone Cargo root (`[workspace]` in `src-tauri/Cargo.toml`) so the main Rust workspace `Cargo.toml` and `Cargo.lock` remain untouched.

## Architecture

1. **Embedded loading shell (`dist/index.html`):** Opens immediately inside WebView2 (Windows) or WKWebView (macOS) with `useHttpsScheme: true`, displays the felt-and-cream loading screen while the local Rust sidecar starts, then transitions smoothly into the local House UI.
2. **Bundled `family-card-house` sidecar (`externalBin`):** Configured as `"externalBin": ["binaries/family-card-house"]` in `src-tauri/tauri.conf.json`. At launch `src-tauri/src/main.rs` spawns:
   ```text
   family-card-house serve --house <app_data>/family.fchhouse --port 0 --relay https://fch-relay.derekbreden.workers.dev
   ```
   A fresh 256-bit `FCH_DESKTOP_TOKEN` is passed strictly through process environment variables (never command-line arguments). On Windows the sidecar launches with `CREATE_NO_WINDOW` (`0x0800_0000`) so no console window flashes. Stdout and stderr are drained continuously, the bound loopback port is read, `/api/status` is polled until ready, and the sidecar is shut down cleanly on app close or update restart.
3. **Native desktop commands:**
   - `get_house_endpoint()` — returns local URL, house path, relay URL, and admin bootstrap token.
   - `export_house_dialog()` / `import_house_dialog()` — native Save/Open dialogs for `.fchhouse` backup and hand-down files via `tauri-plugin-dialog`.
   - `open_external_url()` / `copy_invite_link()` / `get_pending_deep_link()`.
   - `check_for_update()` / `install_update()` — signed update checks against GitHub Releases `latest.json` (`requireSignedVersion: true`).

## Development and Verification

```bash
# Check Rust desktop shell compilation and unit tests
cargo check --manifest-path desktop/tauri/src-tauri/Cargo.toml
cargo test --manifest-path desktop/tauri/src-tauri/Cargo.toml

# Validate Tauri JSON configuration
npm --prefix desktop/tauri run check:config
```

To stage a local sidecar for bundling:

```bash
TRIPLE="$(rustc -vV | awk '/^host:/ { print $2 }')"
cargo build --release --locked
cp target/release/family-card-house "desktop/tauri/src-tauri/binaries/family-card-house-${TRIPLE}"
```

> Replace the placeholder `plugins.updater.pubkey` in `src-tauri/tauri.conf.json` with the production minisign public key matching `TAURI_SIGNING_PRIVATE_KEY` before shipping a public release.
