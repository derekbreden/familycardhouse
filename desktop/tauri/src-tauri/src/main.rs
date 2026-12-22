//! Cross-platform Family Card House desktop shell (Windows priority and macOS).
//!
//! Responsibilities:
//! - Spawn and supervise the bundled `family-card-house` sidecar:
//!   `family-card-house serve --house <app_data>/family.fchhouse --port 0 --relay https://relay.familycardhouse.com`
//! - Pass a fresh 256-bit `FCH_DESKTOP_TOKEN` exclusively via process environment (never argv).
//! - Hide console windows on Windows (`CREATE_NO_WINDOW`), drain stdout/stderr cleanly, discover
//!   the ephemeral loopback port, poll `GET /api/status`, and shut down cleanly on exit/update.
//! - Expose native commands for the embedded webview:
//!   - `get_house_endpoint()` -> local URL + admin bootstrap token
//!   - `export_house_dialog()` / `import_house_dialog()` -> `.fchhouse` backup & hand-down dialogs
//!   - `open_external_url()` / `copy_invite_link()` / `get_pending_deep_link()`

#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod updates;

use std::env;
use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{SocketAddr, TcpStream};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use serde::Serialize;
use tauri::{AppHandle, Emitter, Manager, RunEvent};
use tauri_plugin_deep_link::DeepLinkExt;
use tauri_plugin_dialog::DialogExt;

const LOOPBACK_HOST: &str = "127.0.0.1";
const HEALTH_ENDPOINT: &str = "/api/status";
const DEFAULT_RELAY_URL: &str = "https://relay.familycardhouse.com";
const STARTUP_TIMEOUT: Duration = Duration::from_secs(90);
const SHUTDOWN_GRACE_PERIOD: Duration = Duration::from_secs(2);
const MAX_URL_LEN: usize = 4096;
const MAX_IMPORT_BYTES: u64 = 32 * 1024 * 1024;
const DESKTOP_HARDENING_INIT_SCRIPT: &str = r#"(() => {
  if (window.__fchDesktopHardened) return;
  window.__fchDesktopHardened = true;

  const isEditable = (target) => {
    if (!target || typeof target.closest !== "function") return false;
    return Boolean(target.closest('input, textarea, [contenteditable=""], [contenteditable="true"], .error-detail'));
  };

  window.addEventListener("contextmenu", (event) => {
    if (isEditable(event.target)) return;
    event.preventDefault();
  }, true);

  window.addEventListener("keydown", (event) => {
    const key = event.key;
    const lower = typeof key === "string" ? key.toLowerCase() : "";
    const mod = event.ctrlKey || event.metaKey;
    if (
      key === "F5" ||
      key === "BrowserBack" ||
      key === "BrowserForward" ||
      key === "BrowserRefresh" ||
      (event.altKey && (key === "ArrowLeft" || key === "ArrowRight")) ||
      (event.metaKey && (key === "[" || key === "]")) ||
      (mod && (lower === "r" || lower === "p" || lower === "u" || lower === "s"))
    ) {
      event.preventDefault();
    }
  }, true);
})();"#;
#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

/// Local house server endpoint and admin bootstrap token returned to the embedded WebView.
#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HouseEndpointInfo {
    pub origin: Option<String>,
    pub api_base: Option<String>,
    pub port: Option<u16>,
    pub house_path: String,
    pub relay_url: String,
    pub admin_bootstrap_token: String,
    pub ready: bool,
    pub startup_error: Option<String>,
}

/// Selected `.fchhouse` backup returned by `import_house_dialog`.
#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ImportedHouseFile {
    pub path: String,
    pub contents: String,
}

#[derive(Debug)]
struct InnerServerState {
    generation: u64,
    port: Option<u16>,
    house_path: PathBuf,
    relay_url: String,
    desktop_token: String,
    ready: bool,
    startup_error: Option<String>,
    pending_deep_link: Option<String>,
    child: Option<Child>,
}

impl InnerServerState {
    fn snapshot(&self) -> HouseEndpointInfo {
        let origin = self
            .port
            .filter(|p| *p > 0)
            .map(|p| format!("http://{LOOPBACK_HOST}:{p}"));
        let api_base = origin.as_ref().map(|o| format!("{o}/api"));
        HouseEndpointInfo {
            origin,
            api_base,
            port: self.port.filter(|p| *p > 0),
            house_path: self.house_path.to_string_lossy().into_owned(),
            relay_url: self.relay_url.clone(),
            admin_bootstrap_token: self.desktop_token.clone(),
            ready: self.ready,
            startup_error: self.startup_error.clone(),
        }
    }

    fn shutdown(&mut self) {
        let Some(mut child) = self.child.take() else {
            return;
        };
        self.ready = false;

        if let Ok(Some(_)) = child.try_wait() {
            return;
        }

        // Request graceful SIGTERM on Unix so the sidecar flushes `.fchhouse` cleanly.
        #[cfg(unix)]
        {
            let pid = child.id().to_string();
            let _ = Command::new("kill")
                .args(["-TERM", &pid])
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();

            let deadline = Instant::now() + SHUTDOWN_GRACE_PERIOD;
            while Instant::now() < deadline {
                match child.try_wait() {
                    Ok(Some(_)) => return,
                    Ok(None) => thread::sleep(Duration::from_millis(25)),
                    Err(_) => break,
                }
            }
        }

        let _ = child.kill();
        let _ = child.wait();
    }
}

/// Thread-safe desktop supervisor owning the local `family-card-house serve` sidecar.
#[derive(Clone, Debug)]
struct AppServerState {
    inner: Arc<Mutex<InnerServerState>>,
}

fn prepare_launch(house_path: &Path) -> Result<(String, String, u16, PathBuf), String> {
    if let Some(parent) = house_path.parent() {
        ensure_private_dir(parent)?;
    }

    let desktop_token = generate_desktop_token()?;
    let relay_url = env::var("FCH_RELAY_URL")
        .ok()
        .map(|v| v.trim().to_owned())
        .filter(|v| !v.is_empty())
        .unwrap_or_else(|| DEFAULT_RELAY_URL.to_owned());

    let configured_port = env::var("FCH_PORT")
        .ok()
        .and_then(|v| v.trim().parse::<u16>().ok())
        .unwrap_or(0);

    let sidecar_bin = resolve_sidecar_binary();
    Ok((desktop_token, relay_url, configured_port, sidecar_bin))
}

fn spawn_sidecar_command(
    sidecar_bin: &Path,
    house_path: &Path,
    configured_port: u16,
    relay_url: &str,
    desktop_token: &str,
) -> std::io::Result<Child> {
    let cors_origins = [
        "tauri://localhost",
        "https://tauri.localhost",
        "http://tauri.localhost",
    ]
    .join(",");

    let mut cmd = Command::new(sidecar_bin);
    cmd.arg("serve")
        .arg("--house")
        .arg(house_path)
        .arg("--port")
        .arg(configured_port.to_string())
        .arg("--relay")
        .arg(relay_url)
        // Pass the 256-bit desktop bootstrap token exclusively via environment (never argv).
        .env("FCH_DESKTOP_TOKEN", desktop_token)
        .env("FCH_CORS_ORIGINS", cors_origins)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());

    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(CREATE_NO_WINDOW);
    }

    cmd.spawn()
}

impl AppServerState {
    fn launch(app: AppHandle, house_path: PathBuf) -> Result<Self, String> {
        let (desktop_token, relay_url, configured_port, sidecar_bin) =
            prepare_launch(&house_path)?;

        let spawn_result = spawn_sidecar_command(
            &sidecar_bin,
            &house_path,
            configured_port,
            &relay_url,
            &desktop_token,
        );

        let (mut child, startup_error) = match spawn_result {
            Ok(child) => (Some(child), None),
            Err(err) => (
                None,
                Some(format!(
                    "Could not start the local Family Card House server (`{}`): {err}",
                    sidecar_bin.display()
                )),
            ),
        };

        let stdout = child.as_mut().and_then(|c| c.stdout.take());
        let stderr = child.as_mut().and_then(|c| c.stderr.take());
        let has_child = child.is_some();

        let state = Self {
            inner: Arc::new(Mutex::new(InnerServerState {
                generation: 1,
                port: None,
                house_path,
                relay_url,
                desktop_token,
                ready: false,
                startup_error,
                pending_deep_link: None,
                child,
            })),
        };

        if let Some(pipe) = stdout {
            spawn_pipe_reader(pipe, Arc::clone(&state.inner), 1);
        }
        if let Some(pipe) = stderr {
            spawn_pipe_reader(pipe, Arc::clone(&state.inner), 1);
        }

        if has_child {
            let monitor_state = state.clone();
            thread::spawn(move || {
                monitor_state.wait_until_ready(&app, STARTUP_TIMEOUT, 1);
            });
        }

        Ok(state)
    }

    fn retry(&self, app: AppHandle) -> Result<HouseEndpointInfo, String> {
        let (generation, stdout, stderr, snap) = {
            let mut guard = self
                .inner
                .lock()
                .map_err(|_| "failed to lock local house server state".to_owned())?;

            if guard.ready {
                return Ok(guard.snapshot());
            }

            // If a spawn attempt is already cleanly in flight, keep waiting on it.
            if guard.startup_error.is_none()
                && guard
                    .child
                    .as_mut()
                    .is_some_and(|child| matches!(child.try_wait(), Ok(None)))
            {
                return Ok(guard.snapshot());
            }

            guard.shutdown();
            guard.generation += 1;
            let generation = guard.generation;
            guard.port = None;
            guard.ready = false;
            guard.startup_error = None;

            let house_path = guard.house_path.clone();
            let (desktop_token, relay_url, configured_port, sidecar_bin) =
                match prepare_launch(&house_path) {
                    Ok(cfg) => cfg,
                    Err(err) => {
                        guard.startup_error = Some(err);
                        return Ok(guard.snapshot());
                    }
                };

            guard.desktop_token = desktop_token.clone();
            guard.relay_url = relay_url.clone();

            match spawn_sidecar_command(
                &sidecar_bin,
                &house_path,
                configured_port,
                &relay_url,
                &desktop_token,
            ) {
                Ok(mut child) => {
                    let stdout = child.stdout.take();
                    let stderr = child.stderr.take();
                    guard.child = Some(child);
                    (generation, stdout, stderr, guard.snapshot())
                }
                Err(err) => {
                    guard.startup_error = Some(format!(
                        "Could not start the local Family Card House server (`{}`): {err}",
                        sidecar_bin.display()
                    ));
                    return Ok(guard.snapshot());
                }
            }
        };

        if let Some(pipe) = stdout {
            spawn_pipe_reader(pipe, Arc::clone(&self.inner), generation);
        }
        if let Some(pipe) = stderr {
            spawn_pipe_reader(pipe, Arc::clone(&self.inner), generation);
        }

        let monitor_state = self.clone();
        thread::spawn(move || {
            monitor_state.wait_until_ready(&app, STARTUP_TIMEOUT, generation);
        });

        Ok(snap)
    }

    fn wait_until_ready(&self, app: &AppHandle, timeout: Duration, generation: u64) {
        let deadline = Instant::now() + timeout;

        while Instant::now() < deadline {
            let port = {
                let Ok(mut guard) = self.inner.lock() else {
                    return;
                };
                if guard.generation != generation {
                    return;
                }
                if let Some(ref mut child) = guard.child {
                    if let Ok(Some(status)) = child.try_wait() {
                        guard.startup_error = Some(format!(
                            "Local house server exited before becoming ready (status: {status})."
                        ));
                        let _ = app.emit("fch://house-error", guard.startup_error.clone());
                        return;
                    }
                } else {
                    return;
                }
                guard.port
            };

            if let Some(bound_port) = port {
                if probe_loopback_health(bound_port) {
                    if let Ok(mut guard) = self.inner.lock() {
                        if guard.generation != generation {
                            return;
                        }
                        // The sidecar is a remote origin to Tauri. Grant its exact
                        // bound port access before the launcher redirects there.
                        let controls = tauri::ipc::CapabilityBuilder::new("running-house")
                            .window("main")
                            .local(false)
                            .remote(format!("http://{LOOPBACK_HOST}:{bound_port}"))
                            .permission("house-controls")
                            .permission("desktop-links");
                        if let Err(err) = app.add_capability(controls) {
                            guard.startup_error = Some(format!("Could not open house controls: {err}"));
                            let _ = app.emit("fch://house-error", guard.startup_error.clone());
                            return;
                        }
                        guard.ready = true;
                        let snap = guard.snapshot();
                        let _ = app.emit("fch://house-ready", snap);
                    }
                    return;
                }
            }

            thread::sleep(Duration::from_millis(50));
        }

        if let Ok(mut guard) = self.inner.lock() {
            if guard.generation != generation {
                return;
            }
            guard.startup_error =
                Some("Timed out waiting for the local house server to answer /api/status.".to_owned());
            guard.shutdown();
            let _ = app.emit("fch://house-error", guard.startup_error.clone());
        }
    }

    fn info(&self) -> Result<HouseEndpointInfo, String> {
        let guard = self
            .inner
            .lock()
            .map_err(|_| "failed to read local house server state".to_owned())?;
        Ok(guard.snapshot())
    }

    fn house_path(&self) -> Result<PathBuf, String> {
        let guard = self
            .inner
            .lock()
            .map_err(|_| "failed to read house path".to_owned())?;
        Ok(guard.house_path.clone())
    }

    fn set_pending_deep_link(&self, url: String) {
        if let Ok(mut guard) = self.inner.lock() {
            guard.pending_deep_link = Some(url);
        }
    }

    fn take_pending_deep_link(&self) -> Option<String> {
        self.inner
            .lock()
            .ok()
            .and_then(|mut guard| guard.pending_deep_link.take())
    }

    fn shutdown(&self) {
        if let Ok(mut guard) = self.inner.lock() {
            guard.shutdown();
        }
    }
}

impl Drop for AppServerState {
    fn drop(&mut self) {
        if Arc::strong_count(&self.inner) == 1 {
            self.shutdown();
        }
    }
}

/// Drains child stdout/stderr pipes continuously so the sidecar never blocks on a full OS pipe,
/// learning the bound ephemeral loopback port and any authoritative emitted desktop token.
fn spawn_pipe_reader<R: Read + Send + 'static>(
    pipe: R,
    state: Arc<Mutex<InnerServerState>>,
    generation: u64,
) {
    thread::spawn(move || {
        let reader = BufReader::new(pipe);
        for line in reader.lines().map_while(Result::ok) {
            if let Some(emitted_token) = parse_emitted_desktop_token(&line) {
                if let Ok(mut guard) = state.lock() {
                    if guard.generation == generation {
                        guard.desktop_token = emitted_token;
                    }
                }
            }
            if let Some(bound_port) = parse_bound_loopback_port(&line) {
                if let Ok(mut guard) = state.lock() {
                    if guard.generation == generation && guard.port.is_none() {
                        guard.port = Some(bound_port);
                    }
                }
            }
        }
    });
}

/// Parses an emitted `FCH_DESKTOP_TOKEN=fchd_...` (or 64-hex token) line if printed by the sidecar.
fn parse_emitted_desktop_token(line: &str) -> Option<String> {
    let trimmed = line.trim();
    let token = trimmed.strip_prefix("FCH_DESKTOP_TOKEN=")?.trim();
    if token.len() >= 32
        && token.len() <= 256
        && token
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
    {
        Some(token.to_owned())
    } else {
        None
    }
}

/// Extracts a bound loopback TCP port emitted by `family-card-house serve --port 0`.
/// Recognizes `FCH_PORT=<port>`, `FCH_LOCAL_URL=http://127.0.0.1:<port>`, or any `127.0.0.1:<port>`
/// / `localhost:<port>` address printed during startup.
fn parse_bound_loopback_port(line: &str) -> Option<u16> {
    let trimmed = line.trim();
    if let Some(rest) = trimmed.strip_prefix("FCH_PORT=") {
        return rest
            .trim()
            .parse::<u16>()
            .ok()
            .filter(|port| *port > 0);
    }

    for marker in ["127.0.0.1:", "localhost:"] {
        if let Some(idx) = trimmed.find(marker) {
            let after = &trimmed[idx + marker.len()..];
            let digits: String = after.chars().take_while(|c| c.is_ascii_digit()).collect();
            if let Ok(port) = digits.parse::<u16>() {
                if port > 0 {
                    return Some(port);
                }
            }
        }
    }
    None
}

/// Generates a fresh 256-bit cryptographically secure per-launch desktop token (`fchd_<64 hex>`).
fn generate_desktop_token() -> Result<String, String> {
    let mut raw = [0u8; 32];
    getrandom::getrandom(&mut raw)
        .map_err(|err| format!("failed generating desktop bootstrap token: {err}"))?;
    let mut out = String::with_capacity(5 + raw.len() * 2);
    out.push_str("fchd_");
    for byte in raw {
        use std::fmt::Write as _;
        let _ = write!(&mut out, "{byte:02x}");
    }
    Ok(out)
}

/// Ensures the app data directory exists with owner-only permissions on Unix.
fn ensure_private_dir(dir: &Path) -> Result<(), String> {
    fs::create_dir_all(dir)
        .map_err(|err| format!("failed creating app data directory {}: {err}", dir.display()))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(dir, fs::Permissions::from_mode(0o700));
    }
    Ok(())
}

/// Returns the Tauri `externalBin` target-triple sidecar filename for the compiled target.
fn sidecar_triple_name() -> Option<&'static str> {
    if cfg!(all(target_os = "macos", target_arch = "aarch64")) {
        Some("family-card-house-aarch64-apple-darwin")
    } else if cfg!(all(target_os = "macos", target_arch = "x86_64")) {
        Some("family-card-house-x86_64-apple-darwin")
    } else if cfg!(all(target_os = "windows", target_arch = "x86_64")) {
        Some("family-card-house-x86_64-pc-windows-msvc.exe")
    } else if cfg!(all(target_os = "windows", target_arch = "aarch64")) {
        Some("family-card-house-aarch64-pc-windows-msvc.exe")
    } else if cfg!(all(target_os = "linux", target_arch = "x86_64")) {
        Some("family-card-house-x86_64-unknown-linux-gnu")
    } else if cfg!(all(target_os = "linux", target_arch = "aarch64")) {
        Some("family-card-house-aarch64-unknown-linux-gnu")
    } else {
        None
    }
}

fn is_nonempty_file(path: &Path) -> bool {
    path.is_file() && fs::metadata(path).map(|m| m.len() > 0).unwrap_or(false)
}

/// Resolves the `family-card-house` sidecar path:
/// env override -> packaged sidecar -> target-triple sidecar -> dev repo target -> PATH.
fn resolve_sidecar_binary() -> PathBuf {
    resolve_sidecar_binary_from(env::current_exe().ok(), env::var("FCH_BIN").ok())
}

fn resolve_sidecar_binary_from(
    current_exe: Option<PathBuf>,
    explicit_env: Option<String>,
) -> PathBuf {
    if let Some(explicit) = explicit_env {
        let trimmed = explicit.trim();
        if !trimmed.is_empty() {
            return PathBuf::from(trimmed);
        }
    }

    let exe_name = if cfg!(windows) {
        "family-card-house.exe"
    } else {
        "family-card-house"
    };
    let triple_name = sidecar_triple_name();

    if let Some(current_exe) = current_exe {
        if let Some(parent) = current_exe.parent() {
            let bundled = parent.join(exe_name);
            if is_nonempty_file(&bundled) {
                return bundled;
            }
            if let Some(sidecar) = triple_name {
                let triple_bundled = parent.join(sidecar);
                if is_nonempty_file(&triple_bundled) {
                    return triple_bundled;
                }
            }
            for ancestor in parent.ancestors().take(7) {
                if let Some(sidecar) = triple_name {
                    let staged = ancestor.join("binaries").join(sidecar);
                    if is_nonempty_file(&staged) {
                        return staged;
                    }
                }
                for profile in ["release", "debug"] {
                    let candidate = ancestor.join("target").join(profile).join(exe_name);
                    if is_nonempty_file(&candidate) {
                        return candidate;
                    }
                }
            }
        }
    }

    PathBuf::from(exe_name)
}

/// Lightweight raw-TCP HTTP/1.1 health probe against `GET /api/status` on `127.0.0.1:<port>`.
fn probe_loopback_health(port: u16) -> bool {
    let addr: SocketAddr = match format!("{LOOPBACK_HOST}:{port}").parse() {
        Ok(addr) => addr,
        Err(_) => return false,
    };
    let Ok(mut stream) = TcpStream::connect_timeout(&addr, Duration::from_millis(200)) else {
        return false;
    };
    let _ = stream.set_read_timeout(Some(Duration::from_millis(300)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(300)));

    let req = format!(
        "GET {HEALTH_ENDPOINT} HTTP/1.1\r\nHost: {LOOPBACK_HOST}:{port}\r\nConnection: close\r\n\r\n"
    );
    if stream.write_all(req.as_bytes()).is_err() {
        return false;
    }

    let mut buf = [0u8; 256];
    let Ok(read_len) = stream.read(&mut buf) else {
        return false;
    };
    let head = String::from_utf8_lossy(&buf[..read_len]);
    head.starts_with("HTTP/1.1 200") || head.starts_with("HTTP/1.0 200")
}

/// Validates an incoming `familycardhouse://` deep link before dispatching to the WebView.
fn sanitize_deep_link(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed.len() > MAX_URL_LEN {
        return None;
    }
    if trimmed.bytes().any(|b| b.is_ascii_control()) {
        return None;
    }
    let prefix_len = "familycardhouse://".len();
    if trimmed.len() <= prefix_len {
        return None;
    }
    if !trimmed[..prefix_len].eq_ignore_ascii_case("familycardhouse://") {
        return None;
    }
    let rest = &trimmed[prefix_len..];
    if rest.is_empty() {
        return None;
    }
    Some(format!("familycardhouse://{rest}"))
}

/// Validates URLs passed to `open_external_url` to prevent arbitrary shell/file execution.
fn validate_external_url(raw: &str) -> Result<String, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed.len() > MAX_URL_LEN {
        return Err("URL is empty or exceeds the maximum supported length.".to_owned());
    }
    if trimmed
        .chars()
        .any(|c| c.is_control() || c.is_whitespace() || c == '"')
    {
        return Err("URL contains unsupported characters.".to_owned());
    }
    let lower = trimmed.to_ascii_lowercase();
    let allowed = lower.starts_with("https://")
        || lower.starts_with("http://127.0.0.1:")
        || lower.starts_with("http://localhost:")
        || lower.starts_with("mailto:");
    if !allowed {
        return Err("Only https://, local loopback, or mailto: links can be opened externally.".to_owned());
    }
    Ok(trimmed.to_owned())
}

/// Validates an invitation URL before copying it to the OS clipboard.
fn validate_invite_link(raw: &str) -> Result<String, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed.len() > MAX_URL_LEN {
        return Err("Invite link is empty or too long.".to_owned());
    }
    if trimmed.chars().any(|c| c.is_control() || c.is_whitespace()) {
        return Err("Invite link contains invalid characters.".to_owned());
    }
    let lower = trimmed.to_ascii_lowercase();
    if !(lower.starts_with("https://")
        || lower.starts_with("http://")
        || lower.starts_with("familycardhouse://"))
    {
        return Err("Invite link must start with https://, http://, or familycardhouse://.".to_owned());
    }
    Ok(trimmed.to_owned())
}

fn dispatch_deep_link(app: &AppHandle, raw_url: &str) {
    let Some(clean) = sanitize_deep_link(raw_url) else {
        return;
    };
    if let Some(state) = app.try_state::<AppServerState>() {
        state.set_pending_deep_link(clean.clone());
    }
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.unminimize();
        let _ = window.show();
        let _ = window.set_focus();
    }
    let _ = app.emit("fch://deep-link", clean);
}

/// Returns the local House server URL and 256-bit admin bootstrap token for the embedded WebView.
#[tauri::command]
fn get_house_endpoint(state: tauri::State<'_, AppServerState>) -> Result<HouseEndpointInfo, String> {
    state.info()
}

/// Clears any cached startup error and re-attempts launching the local House sidecar.
#[tauri::command]
fn retry_house_startup(
    app: AppHandle,
    state: tauri::State<'_, AppServerState>,
) -> Result<HouseEndpointInfo, String> {
    state.retry(app)
}

fn settings_path_for(house_path: &std::path::Path) -> PathBuf {
    house_path.with_file_name("settings.json")
}

fn read_settings_at(path: &std::path::Path) -> Result<Option<serde_json::Value>, String> {
    match fs::read(path) {
        Ok(data) => serde_json::from_slice(&data).map(Some).map_err(|e| e.to_string()),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(e) => Err(e.to_string()),
    }
}

fn save_settings_at(path: &std::path::Path, prefs: &serde_json::Value) -> Result<(), String> {
    let tmp = path.with_extension("json.tmp");
    let data = serde_json::to_vec(prefs).map_err(|e| e.to_string())?;
    fs::write(&tmp, data).map_err(|e| e.to_string())?;
    fs::rename(tmp, path).map_err(|e| e.to_string())
}

// Each launch binds a fresh port. WebView storage belongs to an origin, so
// personal settings live separately from the portable family house.
#[tauri::command]
fn read_settings(state: tauri::State<'_, AppServerState>) -> Result<Option<serde_json::Value>, String> {
    let path = settings_path_for(&state.house_path()?);
    read_settings_at(&path)
}

#[tauri::command]
fn save_settings(
    state: tauri::State<'_, AppServerState>,
    prefs: serde_json::Value,
) -> Result<(), String> {
    let path = settings_path_for(&state.house_path()?);
    save_settings_at(&path, &prefs)
}

/// Opens a native Save dialog to export a `.fchhouse` backup / hand-down bundle.
/// If `bundle_json` is supplied by the UI, writes it atomically; otherwise copies the live house file.
#[tauri::command]
async fn export_house_dialog(
    app: AppHandle,
    state: tauri::State<'_, AppServerState>,
    bundle_json: Option<String>,
) -> Result<Option<String>, String> {
    let picked = app
        .dialog()
        .file()
        .set_title("Save Family Card House Backup")
        .set_file_name("family-backup.fchhouse")
        .add_filter("Family Card House Backup", &["fchhouse"])
        .blocking_save_file();

    let Some(file_path) = picked else {
        return Ok(None);
    };

    let mut dest = file_path
        .into_path()
        .map_err(|err| format!("selected destination is not a local path: {err}"))?;
    if dest.extension().is_none() {
        dest.set_extension("fchhouse");
    }

    if let Some(contents) = bundle_json {
        let tmp = dest.with_extension("fchhouse.tmp");
        fs::write(&tmp, contents.as_bytes())
            .map_err(|err| format!("failed writing backup file: {err}"))?;
        fs::rename(&tmp, &dest).map_err(|err| format!("failed finalizing backup file: {err}"))?;
    } else {
        let source = state.house_path()?;
        if !source.is_file() {
            return Err("No saved house file exists yet to back up.".to_owned());
        }
        fs::copy(&source, &dest)
            .map_err(|err| format!("failed copying house backup to destination: {err}"))?;
    }

    Ok(Some(dest.to_string_lossy().into_owned()))
}

/// Opens a native Open dialog to pick a `.fchhouse` backup / hand-down bundle for restoration.
#[tauri::command]
async fn import_house_dialog(app: AppHandle) -> Result<Option<ImportedHouseFile>, String> {
    let picked = app
        .dialog()
        .file()
        .set_title("Restore Family Card House Backup")
        .add_filter("Family Card House Backup", &["fchhouse", "json"])
        .blocking_pick_file();

    let Some(file_path) = picked else {
        return Ok(None);
    };

    let path = file_path
        .into_path()
        .map_err(|err| format!("selected backup is not a local filesystem path: {err}"))?;
    let meta = fs::metadata(&path)
        .map_err(|err| format!("could not inspect selected backup file: {err}"))?;
    if !meta.is_file() {
        return Err("Selected path is not a readable file.".to_owned());
    }
    if meta.len() > MAX_IMPORT_BYTES {
        return Err("Selected backup file is larger than the 32 MB limit.".to_owned());
    }

    let contents = fs::read_to_string(&path)
        .map_err(|err| format!("could not read backup file as UTF-8 text: {err}"))?;
    // Verify the file is syntactically valid JSON before returning it to the House UI.
    let _: serde_json::Value = serde_json::from_str(&contents)
        .map_err(|err| format!("selected file is not a valid Family Card House backup: {err}"))?;

    Ok(Some(ImportedHouseFile {
        path: path.to_string_lossy().into_owned(),
        contents,
    }))
}

/// Opens an approved external URL in the system default browser or mail app.
#[tauri::command]
fn open_external_url(url: String) -> Result<(), String> {
    let clean = validate_external_url(&url)?;

    #[cfg(target_os = "macos")]
    let mut opener = Command::new("/usr/bin/open");

    #[cfg(target_os = "windows")]
    let mut opener = {
        use std::os::windows::process::CommandExt;
        let mut command = Command::new("rundll32.exe");
        command
            .arg("url.dll,FileProtocolHandler")
            .creation_flags(CREATE_NO_WINDOW);
        command
    };

    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    let mut opener = Command::new("xdg-open");

    let status = opener
        .arg(&clean)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map_err(|err| format!("could not open external link: {err}"))?;
    if !status.success() {
        return Err("The operating system could not open that link.".to_owned());
    }
    Ok(())
}

/// Copies a validated invitation link to the native OS clipboard.
#[tauri::command]
fn copy_invite_link(url: String) -> Result<(), String> {
    let clean = validate_invite_link(&url)?;
    write_clipboard_text(&clean)
}

fn write_clipboard_text(text: &str) -> Result<(), String> {
    #[cfg(target_os = "macos")]
    {
        return pipe_to_clipboard_command("/usr/bin/pbcopy", &[], text);
    }

    #[cfg(target_os = "windows")]
    {
        return pipe_to_clipboard_command("clip.exe", &[], text);
    }

    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    {
        for (cmd, args) in [
            ("wl-copy", &[][..]),
            ("xclip", &["-selection", "clipboard"][..]),
            ("xsel", &["--clipboard", "--input"][..]),
        ] {
            if pipe_to_clipboard_command(cmd, args, text).is_ok() {
                return Ok(());
            }
        }
        Err("No clipboard helper (wl-copy, xclip, or xsel) was found on this system.".to_owned())
    }
}

fn pipe_to_clipboard_command(program: &str, args: &[&str], text: &str) -> Result<(), String> {
    let mut cmd = Command::new(program);
    cmd.args(args)
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null());

    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(CREATE_NO_WINDOW);
    }

    let mut child = cmd
        .spawn()
        .map_err(|err| format!("failed to start clipboard helper `{program}`: {err}"))?;
    if let Some(mut stdin) = child.stdin.take() {
        stdin
            .write_all(text.as_bytes())
            .map_err(|err| format!("failed writing invite link to clipboard: {err}"))?;
    }
    let status = child
        .wait()
        .map_err(|err| format!("clipboard helper `{program}` did not exit cleanly: {err}"))?;
    if !status.success() {
        return Err(format!("clipboard helper `{program}` failed with {status}"));
    }
    Ok(())
}

/// Returns and clears any cold-start `familycardhouse://...` deep link captured before mount.
#[tauri::command]
fn get_pending_deep_link(state: tauri::State<'_, AppServerState>) -> Option<String> {
    state.take_pending_deep_link()
}

fn desktop_hardening_plugin<R: tauri::Runtime>() -> tauri::plugin::TauriPlugin<R> {
    tauri::plugin::Builder::new("fch-desktop-hardening")
        .js_init_script(DESKTOP_HARDENING_INIT_SCRIPT)
        .build()
}

fn main() {
    let app = tauri::Builder::default()
        .plugin(desktop_hardening_plugin())
        .plugin(tauri_plugin_updater::Builder::new().build())
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_deep_link::init())
        .setup(|app| {
            let app_data_dir = app
                .path()
                .app_data_dir()
                .map_err(|err| format!("unable to resolve app_data_dir: {err}"))?;
            let house_path = env::var("FCH_HOUSE_FILE")
                .ok()
                .map(|v| v.trim().to_owned())
                .filter(|v| !v.is_empty())
                .map(PathBuf::from)
                .unwrap_or_else(|| app_data_dir.join("family.fchhouse"));

            let server = AppServerState::launch(app.handle().clone(), house_path)?;
            app.manage(server);

            if let Ok(Some(urls)) = app.deep_link().get_current() {
                for url in urls {
                    dispatch_deep_link(app.handle(), url.as_str());
                }
            }

            let handle = app.handle().clone();
            app.deep_link().on_open_url(move |event| {
                for url in event.urls() {
                    dispatch_deep_link(&handle, url.as_str());
                }
            });

            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            get_house_endpoint,
            retry_house_startup,
            read_settings,
            save_settings,
            export_house_dialog,
            import_house_dialog,
            open_external_url,
            copy_invite_link,
            get_pending_deep_link,
            updates::check_for_update,
            updates::install_update,
        ])
        .build(tauri::generate_context!())
        .expect("failed to build Family Card House desktop application");

    app.run(|app_handle, event| {
        if matches!(event, RunEvent::Exit) {
            if let Some(state) = app_handle.try_state::<AppServerState>() {
                state.shutdown();
            }
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generates_unique_256bit_desktop_tokens() {
        let a = generate_desktop_token().expect("token a");
        let b = generate_desktop_token().expect("token b");
        assert!(a.starts_with("fchd_"));
        assert_eq!(a.len(), 69);
        assert!(a[5..].bytes().all(|c| c.is_ascii_hexdigit()));
        assert_ne!(a, b);
    }

    #[test]
    fn parses_bound_loopback_ports_from_sidecar_output() {
        assert_eq!(parse_bound_loopback_port("FCH_PORT=49152"), Some(49152));
        assert_eq!(
            parse_bound_loopback_port("FCH_LOCAL_URL=http://127.0.0.1:53210"),
            Some(53210)
        );
        assert_eq!(
            parse_bound_loopback_port("Family Card House listening on http://127.0.0.1:8443/"),
            Some(8443)
        );
        assert_eq!(
            parse_bound_loopback_port("Open http://localhost:31337/#admin"),
            Some(31337)
        );
        assert_eq!(parse_bound_loopback_port("FCH_PORT=0"), None);
        assert_eq!(parse_bound_loopback_port("no port here"), None);
    }

    #[test]
    fn parses_emitted_desktop_tokens_strictly() {
        let valid = format!("FCH_DESKTOP_TOKEN=fchd_{}", "9a".repeat(32));
        assert_eq!(
            parse_emitted_desktop_token(&valid),
            Some(format!("fchd_{}", "9a".repeat(32)))
        );
        assert_eq!(parse_emitted_desktop_token("FCH_DESKTOP_TOKEN=short"), None);
        assert_eq!(
            parse_emitted_desktop_token("FCH_DESKTOP_TOKEN=bad token with spaces and enough length"),
            None
        );
    }

    #[test]
    fn sanitizes_deep_links_and_rejects_untrusted_schemes() {
        assert_eq!(
            sanitize_deep_link("familycardhouse://join?code=abc123"),
            Some("familycardhouse://join?code=abc123".to_owned())
        );
        assert_eq!(
            sanitize_deep_link("FAMILYCARDHOUSE://house/table"),
            Some("familycardhouse://house/table".to_owned())
        );
        assert_eq!(sanitize_deep_link("https://example.com/join/abc"), None);
        assert_eq!(sanitize_deep_link("javascript:alert(1)"), None);
        assert_eq!(sanitize_deep_link("familycardhouse://"), None);
        assert_eq!(sanitize_deep_link("familycardhouse://bad\nline"), None);
    }

    #[test]
    fn validates_external_and_invite_urls() {
        assert!(validate_external_url("https://familycardhouse.com/").is_ok());
        assert!(validate_external_url("http://127.0.0.1:51234/").is_ok());
        assert!(validate_external_url("mailto:support@familycardhouse.com").is_ok());
        assert!(validate_external_url("file:///etc/passwd").is_err());
        assert!(validate_external_url("javascript:alert(1)").is_err());
        assert!(validate_external_url("http://example.com/").is_err());
        assert!(validate_external_url("https://example.com/\"bad").is_err());

        assert!(validate_invite_link("https://familycardhouse.com/join/abcd1234").is_ok());
        assert!(validate_invite_link("http://192.168.1.20:8080/join/abcd1234").is_ok());
        assert!(validate_invite_link("familycardhouse://join?code=abcd1234").is_ok());
        assert!(validate_invite_link("javascript:alert(1)").is_err());
        assert!(validate_invite_link("https://familycardhouse.com/join/a b").is_err());
    }

    #[test]
    fn resolve_sidecar_skips_zero_byte_placeholders() {
        let root = std::env::temp_dir().join(format!(
            "fch-sidecar-resolve-{}",
            generate_desktop_token().unwrap()
        ));
        let exe_name = if cfg!(windows) {
            "family-card-house.exe"
        } else {
            "family-card-house"
        };
        let tauri_debug = root.join("desktop/tauri/src-tauri/target/debug");
        let staged_dir = root.join("desktop/tauri/src-tauri/binaries");
        let workspace_debug = root.join("target/debug");

        fs::create_dir_all(&tauri_debug).unwrap();
        fs::create_dir_all(&staged_dir).unwrap();
        fs::create_dir_all(&workspace_debug).unwrap();

        // Simulate 0-byte build.rs placeholder and its copy next to the debug desktop binary.
        fs::write(tauri_debug.join(exe_name), b"").unwrap();
        if let Some(triple) = sidecar_triple_name() {
            fs::write(staged_dir.join(triple), b"").unwrap();
        }

        // Real built sidecar lives in the workspace target/debug directory.
        let real_bin = workspace_debug.join(exe_name);
        fs::write(&real_bin, b"#!/bin/sh\necho real\n").unwrap();

        let fake_desktop_exe = tauri_debug.join("family-card-house-desktop");
        let resolved = resolve_sidecar_binary_from(Some(fake_desktop_exe.clone()), None);
        assert_eq!(resolved, real_bin);

        // Once a real non-empty staged sidecar exists, it takes precedence over workspace target.
        if let Some(triple) = sidecar_triple_name() {
            let staged = staged_dir.join(triple);
            fs::write(&staged, b"#!/bin/sh\necho staged\n").unwrap();
            let resolved_staged = resolve_sidecar_binary_from(Some(fake_desktop_exe), None);
            assert_eq!(resolved_staged, staged);
        }

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn reads_and_saves_personal_settings_next_to_house_file() {
        let root = std::env::temp_dir().join(format!(
            "fch-settings-test-{}",
            generate_desktop_token().unwrap()
        ));
        fs::create_dir_all(&root).unwrap();
        let house_path = root.join("family.fchhouse");
        let path = settings_path_for(&house_path);
        assert_eq!(path, root.join("settings.json"));
        assert_eq!(read_settings_at(&path).unwrap(), None);

        let prefs = serde_json::json!({
            "display_name": "Grandpa",
            "index_size": "extra_large",
            "high_contrast": true
        });
        save_settings_at(&path, &prefs).unwrap();
        assert_eq!(read_settings_at(&path).unwrap(), Some(prefs));

        let _ = fs::remove_dir_all(&root);
    }
}
