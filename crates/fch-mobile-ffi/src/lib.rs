//! Pure-Rust C FFI bridge exposing all six authoritative Family Card House game
//! engines (`pitch`, `rolling_green`, `nerts`, `cribbage`, `bridge`, `tiles`
//! with bundled ENABLE1 dictionary) to native mobile apps via `FCHEngine.xcframework`.
//!
//! All state lives behind opaque `uint64_t` handles stored in a global
//! `Mutex<HashMap<u64, Box<dyn GameEngine>>>`. Every exported symbol catches
//! panics so Rust can never unwind across the C ABI boundary.

use std::any::Any;
use std::collections::{BTreeMap, HashMap};
use std::ffi::{CStr, CString, c_char};
use std::panic::{self, AssertUnwindSafe, UnwindSafe};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, MutexGuard, OnceLock};

use fch_core::{ActionError, GameEngine, GameKind, SeatId, SeatView};
use fch_games::bot::BotMemory;
use serde::Deserialize;
use serde_json::{Value, json};

struct GameSlot {
    engine: Box<dyn GameEngine>,
    bot_memory: BotMemory,
}

static NEXT_HANDLE: AtomicU64 = AtomicU64::new(1);
static ENGINES: OnceLock<Mutex<HashMap<u64, GameSlot>>> = OnceLock::new();

fn engines() -> &'static Mutex<HashMap<u64, GameSlot>> {
    ENGINES.get_or_init(|| Mutex::new(HashMap::new()))
}

fn lock_engines() -> MutexGuard<'static, HashMap<u64, GameSlot>> {
    match engines().lock() {
        Ok(guard) => guard,
        Err(poisoned) => poisoned.into_inner(),
    }
}

fn next_handle() -> u64 {
    loop {
        let candidate = NEXT_HANDLE.fetch_add(1, Ordering::Relaxed);
        if candidate != 0 {
            return candidate;
        }
    }
}

fn panic_message(payload: Box<dyn Any + Send>) -> String {
    if let Some(msg) = payload.downcast_ref::<&str>() {
        (*msg).to_string()
    } else if let Some(msg) = payload.downcast_ref::<String>() {
        msg.clone()
    } else {
        "unknown panic payload".to_string()
    }
}

fn into_c_string(text: String) -> *mut c_char {
    match CString::new(text) {
        Ok(cstr) => cstr.into_raw(),
        Err(err) => {
            let bytes: Vec<u8> = err.into_vec().into_iter().filter(|&b| b != 0).collect();
            CString::new(bytes)
                .unwrap_or_else(|_| {
                    CString::new(r#"{"ok":false,"error":"c string encoding failed"}"#)
                        .expect("static JSON string contains no interior NUL bytes")
                })
                .into_raw()
        }
    }
}

fn json_to_c_string(value: &Value) -> *mut c_char {
    let serialized = serde_json::to_string(value).unwrap_or_else(|err| {
        format!(r#"{{"ok":false,"error":"json serialization failed: {err}"}}"#)
    });
    into_c_string(serialized)
}

fn run_ffi_json<F>(f: F) -> *mut c_char
where
    F: FnOnce() -> Value + UnwindSafe,
{
    let response = match panic::catch_unwind(f) {
        Ok(val) => val,
        Err(payload) => json!({
            "ok": false,
            "error": format!("internal engine panic: {}", panic_message(payload)),
        }),
    };
    json_to_c_string(&response)
}

/// SAFETY: If `ptr` is non-null, it must point to a valid NUL-terminated C string
/// readable for the duration of the call.
unsafe fn c_str_to_str<'a>(ptr: *const c_char, field: &str) -> Result<&'a str, String> {
    if ptr.is_null() {
        return Err(format!("{field} pointer is null"));
    }
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .map_err(|err| format!("{field} is not valid UTF-8: {err}"))
}

fn parse_game_kind(raw: &str) -> Result<GameKind, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("kind_json must not be empty".to_string());
    }
    if let Ok(kind) = serde_json::from_str::<GameKind>(trimmed) {
        return Ok(kind);
    }
    if let Ok(kind) = serde_json::from_value::<GameKind>(Value::String(trimmed.to_string())) {
        return Ok(kind);
    }
    if let Ok(Value::Object(map)) = serde_json::from_str::<Value>(trimmed)
        && let Some(kind_val) = map.get("kind")
        && let Ok(kind) = serde_json::from_value::<GameKind>(kind_val.clone())
    {
        return Ok(kind);
    }
    Err(format!(
        "invalid game kind {trimmed:?}; expected pitch, rolling_green, nerts, cribbage, bridge, or tiles"
    ))
}

fn action_error_code(err: &ActionError) -> &'static str {
    match err {
        ActionError::StaleVersion(_) => "stale_version",
        ActionError::NotYourTurn(_) => "not_your_turn",
        ActionError::Unauthorized(_) => "unauthorized",
        ActionError::IllegalMove(_) => "illegal_move",
        ActionError::InvalidPayload(_) => "invalid_payload",
        ActionError::GameOver(_) => "game_over",
    }
}

fn collect_views(engine: &dyn GameEngine) -> BTreeMap<String, SeatView> {
    let mut views = BTreeMap::new();
    for seat_id in engine.seats() {
        views.insert(seat_id.clone(), engine.view_for(Some(seat_id.clone())));
    }
    views
}

#[derive(Debug, Deserialize)]
struct CreateGameRequest {
    kind: GameKind,
    seat_ids: Vec<SeatId>,
    #[serde(default)]
    rules: Option<Value>,
    #[serde(default)]
    seed: Option<u64>,
}

fn build_engine(req: CreateGameRequest) -> Result<Box<dyn GameEngine>, ActionError> {
    let mut rules_val = match req.rules {
        None | Some(Value::Null) => fch_games::default_rules(req.kind),
        Some(v @ Value::Object(_)) => v,
        Some(_) => {
            return Err(ActionError::InvalidPayload(
                "rules must be a JSON object or null".to_string(),
            ));
        }
    };

    match (req.kind, req.seed) {
        (GameKind::Pitch, Some(seed)) | (GameKind::Bridge, Some(seed)) => {
            if let Some(obj) = rules_val.as_object_mut() {
                obj.insert("seed".to_string(), json!(seed));
            }
            fch_games::create_game(req.kind, req.seat_ids, Some(rules_val))
        }
        (GameKind::Nerts, Some(seed)) => {
            let parsed: fch_games::nerts::NertsRules = serde_json::from_value(rules_val)
                .map_err(|err| ActionError::InvalidPayload(format!("invalid Nerts rules: {err}")))?;
            let engine = fch_games::nerts::NertsEngine::new_with_seed(req.seat_ids, parsed, seed)?;
            Ok(Box::new(engine))
        }
        (GameKind::RollingGreen, Some(seed)) => {
            let parsed: fch_games::rolling_green::RollingGreenRules =
                serde_json::from_value(rules_val).map_err(|err| {
                    ActionError::InvalidPayload(format!(
                        "invalid Rolling Green Shuffle rules: {err}"
                    ))
                })?;
            let engine = fch_games::rolling_green::RollingGreenEngine::new_with_seed(
                req.seat_ids,
                parsed,
                seed,
            )?;
            Ok(Box::new(engine))
        }
        _ => fch_games::create_game(req.kind, req.seat_ids, Some(rules_val)),
    }
}

/// Return the default rules JSON for a game kind.
///
/// # Safety
/// `kind_json` must be NULL or point to a valid NUL-terminated UTF-8 C string.
/// The returned pointer MUST be freed with [`fch_ffi_free_string`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn fch_ffi_default_rules(kind_json: *const c_char) -> *mut c_char {
    run_ffi_json(AssertUnwindSafe(|| {
        let raw = match unsafe { c_str_to_str(kind_json, "kind_json") } {
            Ok(s) => s,
            Err(err) => return json!({ "ok": false, "error": err }),
        };
        match parse_game_kind(raw) {
            Ok(kind) => json!({
                "ok": true,
                "kind": kind,
                "rules": fch_games::default_rules(kind),
            }),
            Err(err) => json!({
                "ok": false,
                "error": err,
            }),
        }
    }))
}

/// Create a new authoritative game instance and return its handle and initial views.
///
/// # Safety
/// `request_json` must be NULL or point to a valid NUL-terminated UTF-8 C string.
/// The returned pointer MUST be freed with [`fch_ffi_free_string`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn fch_ffi_create_game(request_json: *const c_char) -> *mut c_char {
    run_ffi_json(AssertUnwindSafe(|| {
        let raw = match unsafe { c_str_to_str(request_json, "request_json") } {
            Ok(s) => s,
            Err(err) => return json!({ "ok": false, "error": err }),
        };
        let req: CreateGameRequest = match serde_json::from_str(raw) {
            Ok(parsed) => parsed,
            Err(err) => {
                return json!({
                    "ok": false,
                    "error": format!("invalid create_game request: {err}"),
                    "error_code": "invalid_payload",
                });
            }
        };

        let engine = match build_engine(req) {
            Ok(engine) => engine,
            Err(err) => {
                return json!({
                    "ok": false,
                    "error": err.to_string(),
                    "error_code": action_error_code(&err),
                });
            }
        };

        let views = collect_views(engine.as_ref());
        let handle = next_handle();
        lock_engines().insert(
            handle,
            GameSlot {
                engine,
                bot_memory: BotMemory::new(),
            },
        );

        json!({
            "ok": true,
            "handle": handle,
            "views": views,
        })
    }))
}

/// Apply a player action to an active game instance.
///
/// # Safety
/// `seat_id` and `action_json` must be NULL or point to valid NUL-terminated UTF-8 C strings.
/// The returned pointer MUST be freed with [`fch_ffi_free_string`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn fch_ffi_apply_action(
    handle: u64,
    seat_id: *const c_char,
    action_json: *const c_char,
) -> *mut c_char {
    run_ffi_json(AssertUnwindSafe(|| {
        let seat_str = match unsafe { c_str_to_str(seat_id, "seat_id") } {
            Ok(s) if !s.is_empty() => s.to_string(),
            Ok(_) => {
                return json!({
                    "ok": false,
                    "error": "seat_id must not be empty",
                    "error_code": "invalid_payload",
                });
            }
            Err(err) => return json!({ "ok": false, "error": err }),
        };

        let action_str = match unsafe { c_str_to_str(action_json, "action_json") } {
            Ok(s) => s,
            Err(err) => return json!({ "ok": false, "error": err }),
        };

        let mut action_val: Value = match serde_json::from_str(action_str) {
            Ok(v) => v,
            Err(err) => {
                return json!({
                    "ok": false,
                    "error": format!("invalid action_json: {err}"),
                    "error_code": "invalid_payload",
                });
            }
        };

        let expected_version: Option<u64> = match action_val.as_object_mut() {
            Some(obj) => match obj.remove("expected_version") {
                None | Some(Value::Null) => None,
                Some(Value::Number(n)) => match n.as_u64() {
                    Some(v) => Some(v),
                    None => {
                        return json!({
                            "ok": false,
                            "error": "expected_version must be an unsigned integer",
                            "error_code": "invalid_payload",
                        });
                    }
                },
                Some(_) => {
                    return json!({
                        "ok": false,
                        "error": "expected_version must be an unsigned integer or null",
                        "error_code": "invalid_payload",
                    });
                }
            },
            None => None,
        };

        let mut map = lock_engines();
        let Some(slot) = map.get_mut(&handle) else {
            return json!({
                "ok": false,
                "error": format!("unknown game handle {handle}"),
            });
        };

        let apply_outcome = panic::catch_unwind(AssertUnwindSafe(|| {
            slot.engine
                .apply_action(seat_str.clone(), expected_version, action_val)
        }));

        match apply_outcome {
            Err(payload) => json!({
                "ok": false,
                "error": format!("internal engine panic: {}", panic_message(payload)),
            }),
            Ok(Err(err)) => json!({
                "ok": false,
                "error": err.to_string(),
                "error_code": action_error_code(&err),
            }),
            Ok(Ok(result)) => {
                let view = slot.engine.view_for(Some(seat_str));
                let views = collect_views(slot.engine.as_ref());
                json!({
                    "ok": true,
                    "result": result,
                    "view": view,
                    "views": views,
                })
            }
        }
    }))
}

/// Fetch a strictly seat-filtered view for one seat (or spectator view when `seat_id`
/// is NULL or empty).
///
/// # Safety
/// `seat_id` must be NULL or point to a valid NUL-terminated UTF-8 C string.
/// The returned pointer MUST be freed with [`fch_ffi_free_string`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn fch_ffi_view_for(handle: u64, seat_id: *const c_char) -> *mut c_char {
    run_ffi_json(AssertUnwindSafe(|| {
        let seat_opt: Option<SeatId> = if seat_id.is_null() {
            None
        } else {
            match unsafe { c_str_to_str(seat_id, "seat_id") } {
                Ok("") => None,
                Ok(s) => Some(s.to_string()),
                Err(err) => return json!({ "ok": false, "error": err }),
            }
        };

        let map = lock_engines();
        let Some(slot) = map.get(&handle) else {
            return json!({
                "ok": false,
                "error": format!("unknown game handle {handle}"),
            });
        };

        let view_outcome =
            panic::catch_unwind(AssertUnwindSafe(|| slot.engine.view_for(seat_opt)));
        match view_outcome {
            Err(payload) => json!({
                "ok": false,
                "error": format!("internal engine panic: {}", panic_message(payload)),
            }),
            Ok(view) => json!({
                "ok": true,
                "view": view,
            }),
        }
    }))
}

/// Choose a legal Solo AI action for `seat_id` on an active game handle using
/// that handle's isolated per-session [`BotMemory`].
///
/// # Safety
/// `seat_id` must be NULL or point to a valid NUL-terminated UTF-8 C string.
/// The returned pointer MUST be freed with [`fch_ffi_free_string`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn fch_ffi_choose_bot_action(
    handle: u64,
    seat_id: *const c_char,
) -> *mut c_char {
    run_ffi_json(AssertUnwindSafe(|| {
        let seat_str = match unsafe { c_str_to_str(seat_id, "seat_id") } {
            Ok(s) if !s.is_empty() => s.to_string(),
            Ok(_) => {
                return json!({
                    "ok": false,
                    "error": "seat_id must not be empty",
                    "error_code": "invalid_payload",
                });
            }
            Err(err) => return json!({ "ok": false, "error": err }),
        };

        let mut map = lock_engines();
        let Some(slot) = map.get_mut(&handle) else {
            return json!({
                "ok": false,
                "error": format!("unknown game handle {handle}"),
            });
        };

        let outcome = panic::catch_unwind(AssertUnwindSafe(|| {
            fch_games::bot::choose_action_for_engine(
                slot.engine.as_ref(),
                &seat_str,
                &mut slot.bot_memory,
            )
        }));
        match outcome {
            Err(payload) => json!({
                "ok": false,
                "error": format!("internal engine panic: {}", panic_message(payload)),
            }),
            Ok(action) => json!({
                "ok": true,
                "action": action,
            }),
        }
    }))
}

/// Stateless Solo AI helper that evaluates a serialized [`SeatView`] JSON snapshot
/// directly with a fresh [`BotMemory`]. Ideal for deterministic unit tests.
///
/// # Safety
/// `kind_json` (optional; falls back to `seat_view.kind` when NULL/empty) and
/// `seat_view_json` must be NULL or point to valid NUL-terminated UTF-8 C strings.
/// The returned pointer MUST be freed with [`fch_ffi_free_string`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn fch_ffi_choose_bot_action_for_view(
    kind_json: *const c_char,
    seat_view_json: *const c_char,
) -> *mut c_char {
    run_ffi_json(AssertUnwindSafe(|| {
        let view_raw = match unsafe { c_str_to_str(seat_view_json, "seat_view_json") } {
            Ok(s) => s,
            Err(err) => return json!({ "ok": false, "error": err }),
        };
        let view: SeatView = match serde_json::from_str(view_raw) {
            Ok(v) => v,
            Err(err) => {
                return json!({
                    "ok": false,
                    "error": format!("invalid seat_view_json: {err}"),
                    "error_code": "invalid_payload",
                });
            }
        };
        let kind = if kind_json.is_null() {
            view.kind
        } else {
            match unsafe { c_str_to_str(kind_json, "kind_json") } {
                Ok(raw) if raw.trim().is_empty() => view.kind,
                Ok(raw) => match parse_game_kind(raw) {
                    Ok(k) => k,
                    Err(err) => {
                        return json!({
                            "ok": false,
                            "error": err,
                            "error_code": "invalid_payload",
                        });
                    }
                },
                Err(err) => return json!({ "ok": false, "error": err }),
            }
        };

        let mut memory = BotMemory::new();
        let action = fch_games::bot::choose_action(kind, &view, &mut memory);
        json!({
            "ok": true,
            "action": action,
        })
    }))
}

/// Reset the per-session [`BotMemory`] attached to an active game handle.
/// Unknown handles are safely ignored.
#[unsafe(no_mangle)]
pub extern "C" fn fch_ffi_reset_bot_memory(handle: u64) {
    let _ = panic::catch_unwind(|| {
        if let Some(slot) = lock_engines().get_mut(&handle) {
            slot.bot_memory.reset();
        }
    });
}

/// Check whether `word` passes the family-safe Solo AI bot filter.
///
/// # Safety
/// `word` must be NULL or point to a valid NUL-terminated UTF-8 C string.
/// The returned pointer MUST be freed with [`fch_ffi_free_string`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn fch_ffi_is_family_safe_bot_word(word: *const c_char) -> *mut c_char {
    run_ffi_json(AssertUnwindSafe(|| {
        let raw = match unsafe { c_str_to_str(word, "word") } {
            Ok(s) => s,
            Err(err) => return json!({ "ok": false, "error": err }),
        };
        json!({
            "ok": true,
            "safe": fch_games::bot::is_family_safe_bot_word(raw),
        })
    }))
}

/// List all games in the authoritative catalog from `fch_games::catalog()`.
///
/// The returned pointer MUST be freed with [`fch_ffi_free_string`].
#[unsafe(no_mangle)]
pub extern "C" fn fch_ffi_list_games() -> *mut c_char {
    run_ffi_json(|| {
        json!({
            "ok": true,
            "catalog": fch_games::catalog(),
        })
    })
}

/// Destroy an active game instance and free its server-side engine state.
#[unsafe(no_mangle)]
pub extern "C" fn fch_ffi_destroy_game(handle: u64) {
    let _ = panic::catch_unwind(|| {
        lock_engines().remove(&handle);
    });
}

/// Free a UTF-8 C string returned by any `fch_ffi_*` function.
/// Passing NULL is a safe no-op.
///
/// # Safety
/// `ptr` must either be NULL or a pointer previously returned by an `fch_ffi_*`
/// function in this library that has not already been freed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn fch_ffi_free_string(ptr: *mut c_char) {
    if ptr.is_null() {
        return;
    }
    let _ = panic::catch_unwind(AssertUnwindSafe(|| {
        drop(unsafe { CString::from_raw(ptr) });
    }));
}

#[cfg(test)]
mod tests {
    use super::*;
    use fch_core::ActionResult;
    use std::ptr;
    use std::thread;

    fn take_json(ptr: *mut c_char) -> Value {
        assert!(!ptr.is_null(), "FFI returned unexpected NULL pointer");
        let text = unsafe { CStr::from_ptr(ptr) }
            .to_str()
            .expect("FFI returned non-UTF-8")
            .to_owned();
        unsafe { fch_ffi_free_string(ptr) };
        serde_json::from_str(&text).expect("FFI returned invalid JSON")
    }

    fn call_default_rules(kind: &str) -> Value {
        let c = CString::new(kind).unwrap();
        take_json(unsafe { fch_ffi_default_rules(c.as_ptr()) })
    }

    fn call_create(req: Value) -> Value {
        let c = CString::new(req.to_string()).unwrap();
        take_json(unsafe { fch_ffi_create_game(c.as_ptr()) })
    }

    fn call_view(handle: u64, seat: Option<&str>) -> Value {
        match seat {
            Some(s) => {
                let c = CString::new(s).unwrap();
                take_json(unsafe { fch_ffi_view_for(handle, c.as_ptr()) })
            }
            None => take_json(unsafe { fch_ffi_view_for(handle, ptr::null()) }),
        }
    }

    fn call_action(handle: u64, seat: &str, action: Value) -> Value {
        let seat_c = CString::new(seat).unwrap();
        let action_c = CString::new(action.to_string()).unwrap();
        take_json(unsafe { fch_ffi_apply_action(handle, seat_c.as_ptr(), action_c.as_ptr()) })
    }

    #[test]
    fn list_games_and_default_rules_cover_all_six_games() {
        let list = take_json(fch_ffi_list_games());
        assert_eq!(list["ok"], true);
        let catalog = list["catalog"].as_array().expect("catalog array");
        assert_eq!(catalog.len(), 6);

        let slugs: Vec<&str> = catalog
            .iter()
            .map(|entry| entry["kind"].as_str().unwrap())
            .collect();
        for expected in [
            "pitch",
            "tiles",
            "nerts",
            "rolling_green",
            "cribbage",
            "bridge",
        ] {
            assert!(slugs.contains(&expected), "missing {expected} in catalog");

            // JSON-quoted kind string
            let quoted = call_default_rules(&format!("\"{expected}\""));
            assert_eq!(quoted["ok"], true, "quoted default_rules failed for {expected}");
            assert!(quoted["rules"].is_object());

            // Bare slug convenience
            let bare = call_default_rules(expected);
            assert_eq!(bare["ok"], true, "bare default_rules failed for {expected}");
            assert_eq!(quoted["rules"], bare["rules"]);

            // Object wrapper convenience
            let wrapped = call_default_rules(&format!(r#"{{"kind":"{expected}"}}"#));
            assert_eq!(wrapped["ok"], true);
            assert_eq!(quoted["rules"], wrapped["rules"]);
        }

        let bad = call_default_rules("\"not_a_game\"");
        assert_eq!(bad["ok"], false);
        assert!(bad["error"].as_str().unwrap().contains("invalid game kind"));
    }

    #[test]
    fn pitch_lifecycle_via_ffi() {
        let created = call_create(json!({
            "kind": "pitch",
            "seat_ids": ["p1", "p2", "p3", "p4", "p5"],
            "seed": 42
        }));
        assert_eq!(created["ok"], true, "create pitch failed: {created}");
        let handle = created["handle"].as_u64().unwrap();
        assert!(handle > 0);
        assert_eq!(created["views"].as_object().unwrap().len(), 5);

        let initial_view = call_view(handle, Some("p1"));
        assert_eq!(initial_view["ok"], true);
        assert_eq!(initial_view["view"]["kind"], "pitch");
        assert_eq!(initial_view["view"]["phase"], "auction");
        let bidder = initial_view["view"]["active_seats"][0]
            .as_str()
            .unwrap()
            .to_string();

        // Spectator view via NULL pointer succeeds and never exposes private hands.
        let spectator = call_view(handle, None);
        assert_eq!(spectator["ok"], true);
        assert!(spectator["view"]["seat"].is_null());

        // Illegal action by non-active bidder is rejected atomically.
        let non_bidder = if bidder == "p1" { "p2" } else { "p1" };
        let rejected = call_action(handle, non_bidder, json!({ "action": "pass" }));
        assert_eq!(rejected["ok"], false);

        // Active bidder bids 5.
        let after_bid = call_action(handle, &bidder, json!({ "action": "bid", "amount": 5 }));
        assert_eq!(after_bid["ok"], true, "bid failed: {after_bid}");
        assert_eq!(after_bid["views"].as_object().unwrap().len(), 5);
        assert!(
            after_bid["view"]["version"].as_u64().unwrap()
                > initial_view["view"]["version"].as_u64().unwrap()
        );

        fch_ffi_destroy_game(handle);
        let gone = call_view(handle, Some("p1"));
        assert_eq!(gone["ok"], false);
    }

    #[test]
    fn rolling_green_lifecycle_via_ffi() {
        let created = call_create(json!({
            "kind": "rolling_green",
            "seat_ids": ["a", "b", "c", "d"],
            "seed": 77
        }));
        assert_eq!(created["ok"], true, "create rolling_green failed: {created}");
        let handle = created["handle"].as_u64().unwrap();

        let view = call_view(handle, Some("a"));
        assert_eq!(view["ok"], true);
        assert_eq!(view["view"]["kind"], "rolling_green");
        assert_eq!(view["view"]["phase"], "wash");
        assert_eq!(view["view"]["state"]["circle_count"], 216);
        assert_eq!(view["view"]["state"]["circle"].as_array().unwrap().len(), 216);

        // Push the communal face-down wash circle.
        let pushed = call_action(
            handle,
            "a",
            json!({ "action": "push_wash", "x": 0.0, "y": 0.0, "dx": 0.25, "dy": -0.15 }),
        );
        assert_eq!(pushed["ok"], true, "push_wash failed: {pushed}");
        assert!(pushed["view"]["state"]["wash_energy"].as_u64().unwrap() > 0);

        // Deal cards from the wash circle into private hands (Threes = 3 each).
        let dealt = call_action(handle, "b", json!({ "action": "start_deal" }));
        assert_eq!(dealt["ok"], true, "start_deal failed: {dealt}");
        assert_eq!(dealt["view"]["phase"], "play");
        assert_eq!(dealt["view"]["state"]["round_rank"], 3);
        assert_eq!(dealt["view"]["state"]["your_hand"].as_array().unwrap().len(), 3);
        assert_eq!(
            dealt["views"]["c"]["state"]["your_hand"].as_array().unwrap().len(),
            3
        );

        fch_ffi_destroy_game(handle);
        assert_eq!(call_view(handle, Some("a"))["ok"], false);
    }

    #[test]
    fn nerts_lifecycle_via_ffi() {
        let created = call_create(json!({
            "kind": "nerts",
            "seat_ids": ["s1", "s2", "s3"],
            "seed": 123
        }));
        assert_eq!(created["ok"], true, "create nerts failed: {created}");
        let handle = created["handle"].as_u64().unwrap();

        let v1 = call_view(handle, Some("s1"));
        assert_eq!(v1["ok"], true);
        assert_eq!(v1["view"]["kind"], "nerts");
        assert_eq!(v1["view"]["phase"], "playing");
        let s1_board = v1["view"]["state"]["players"]
            .as_array()
            .unwrap()
            .iter()
            .find(|p| p["seat_id"] == "s1")
            .unwrap();
        let initial_stock = s1_board["stock_count"].as_u64().unwrap();
        assert!(initial_stock > 0);
        assert_eq!(s1_board["nerts_count"], 13);

        // Real-time simultaneous actions from different seats without turn locking.
        let f1 = call_action(handle, "s1", json!({ "action": "flip_stock" }));
        assert_eq!(f1["ok"], true, "s1 flip_stock failed: {f1}");
        let s1_after = f1["view"]["state"]["players"]
            .as_array()
            .unwrap()
            .iter()
            .find(|p| p["seat_id"] == "s1")
            .unwrap();
        assert!(s1_after["stock_count"].as_u64().unwrap() < initial_stock);

        let f2 = call_action(handle, "s2", json!({ "action": "flip_stock" }));
        assert_eq!(f2["ok"], true, "s2 flip_stock failed: {f2}");
        let s2_after = f2["view"]["state"]["players"]
            .as_array()
            .unwrap()
            .iter()
            .find(|p| p["seat_id"] == "s2")
            .unwrap();
        assert!(s2_after["waste_count"].as_u64().unwrap() >= 1);

        fch_ffi_destroy_game(handle);
        assert_eq!(call_view(handle, Some("s1"))["ok"], false);
    }

    #[test]
    fn cribbage_lifecycle_via_ffi() {
        let created = call_create(json!({
            "kind": "cribbage",
            "seat_ids": ["north", "south"],
            "rules": { "target_score": 61 }
        }));
        assert_eq!(created["ok"], true, "create cribbage failed: {created}");
        let handle = created["handle"].as_u64().unwrap();

        let mut view = call_view(handle, Some("north"))["view"].clone();
        assert_eq!(view["kind"], "cribbage");
        assert_eq!(view["phase"], "cut_for_dealer");

        // Resolve cut for dealer (loop handles occasional rank ties cleanly).
        for round in 0..10 {
            if view["phase"] != "cut_for_dealer" {
                break;
            }
            let active: Vec<String> = view["active_seats"]
                .as_array()
                .unwrap()
                .iter()
                .map(|s| s.as_str().unwrap().to_string())
                .collect();
            for (idx, seat) in active.iter().enumerate() {
                let res = call_action(
                    handle,
                    seat,
                    json!({ "action": "cut_for_dealer", "index": (round * 3 + idx * 7 + 5) % 40 }),
                );
                assert_eq!(res["ok"], true, "cut_for_dealer failed: {res}");
                view = res["view"].clone();
            }
        }
        assert_eq!(view["phase"], "discard_to_crib");

        // Each player discards 2 cards to the crib.
        for seat in ["north", "south"] {
            let seat_view = call_view(handle, Some(seat));
            assert_eq!(seat_view["ok"], true);
            let hand = seat_view["view"]["state"]["my_hand"].as_array().unwrap();
            assert_eq!(hand.len(), 6);
            let discard_ids = vec![hand[0]["id"].as_u64().unwrap(), hand[1]["id"].as_u64().unwrap()];
            let res = call_action(
                handle,
                seat,
                json!({ "action": "discard_to_crib", "card_ids": discard_ids }),
            );
            assert_eq!(res["ok"], true, "discard_to_crib failed: {res}");
            view = res["view"].clone();
        }
        assert_eq!(view["phase"], "cut_starter");

        fch_ffi_destroy_game(handle);
        assert_eq!(call_view(handle, Some("north"))["ok"], false);
    }

    #[test]
    fn bridge_lifecycle_via_ffi() {
        let created = call_create(json!({
            "kind": "bridge",
            "seat_ids": ["north", "east", "south", "west"],
            "seed": 55
        }));
        assert_eq!(created["ok"], true, "create bridge failed: {created}");
        let handle = created["handle"].as_u64().unwrap();

        let view = call_view(handle, Some("north"));
        assert_eq!(view["ok"], true);
        assert_eq!(view["view"]["kind"], "bridge");
        assert_eq!(view["view"]["phase"], "auction");
        assert_eq!(view["view"]["state"]["your_hand"].as_array().unwrap().len(), 13);

        // First active bidder opens 1 Spades, then three passes conclude the auction.
        let opener = view["view"]["active_seats"][0]
            .as_str()
            .unwrap()
            .to_string();
        let mut latest = call_action(
            handle,
            &opener,
            json!({ "action": "bid", "level": 1, "strain": "spades" }),
        );
        assert_eq!(latest["ok"], true, "opening bid failed: {latest}");

        for _ in 0..3 {
            let next_seat = latest["view"]["active_seats"][0]
                .as_str()
                .unwrap()
                .to_string();
            latest = call_action(handle, &next_seat, json!({ "action": "pass" }));
            assert_eq!(latest["ok"], true, "pass failed: {latest}");
        }
        assert_eq!(latest["view"]["phase"], "play");
        assert_eq!(latest["view"]["state"]["dummy_exposed"], false);

        // Opening leader plays a card -> dummy hand becomes exposed to all seats.
        let leader = latest["view"]["active_seats"][0]
            .as_str()
            .unwrap()
            .to_string();
        let leader_view = call_view(handle, Some(&leader));
        let card_id = leader_view["view"]["state"]["your_hand"][0]["id"]
            .as_u64()
            .unwrap();
        let after_lead = call_action(handle, &leader, json!({ "action": "play_card", "card_id": card_id }));
        assert_eq!(after_lead["ok"], true, "opening lead failed: {after_lead}");
        assert_eq!(after_lead["view"]["state"]["dummy_exposed"], true);

        fch_ffi_destroy_game(handle);
        assert_eq!(call_view(handle, Some("north"))["ok"], false);
    }

    #[test]
    fn tiles_lifecycle_and_enable1_dictionary_lookup_via_ffi() {
        let created = call_create(json!({
            "kind": "tiles",
            "seat_ids": ["alice", "bob"]
        }));
        assert_eq!(created["ok"], true, "create tiles failed: {created}");
        let handle = created["handle"].as_u64().unwrap();

        let initial = call_view(handle, Some("alice"));
        assert_eq!(initial["ok"], true);
        assert_eq!(initial["view"]["kind"], "tiles");
        assert_eq!(initial["view"]["state"]["my_rack"].as_array().unwrap().len(), 7);

        // Verify the bundled ENABLE1 dictionary is loaded (> 170,000 words).
        let word_count = initial["view"]["state"]["dictionary_word_count"]
            .as_u64()
            .unwrap();
        assert!(
            word_count > 170_000,
            "expected bundled ENABLE1 word list (>170k words), got {word_count}"
        );

        // Spectator view must hide private racks.
        let spectator = call_view(handle, None);
        assert_eq!(spectator["ok"], true);
        assert!(
            spectator["view"]["state"]["my_rack"]
                .as_array()
                .map(|a| a.is_empty())
                .unwrap_or(true)
        );

        // ENABLE1 valid word lookup ("QUIZ").
        let quiz = call_action(
            handle,
            "alice",
            json!({ "action": "lookup_word", "word": "QUIZ" }),
        );
        assert_eq!(quiz["ok"], true, "lookup QUIZ failed: {quiz}");
        assert_eq!(quiz["view"]["state"]["last_dictionary_check"]["word"], "QUIZ");
        assert_eq!(quiz["view"]["state"]["last_dictionary_check"]["valid"], true);

        // Modern crossword supplement lookup ("QI").
        let qi = call_action(
            handle,
            "bob",
            json!({ "action": "lookup_word", "word": "QI" }),
        );
        assert_eq!(qi["ok"], true, "lookup QI failed: {qi}");
        assert_eq!(qi["view"]["state"]["last_dictionary_check"]["valid"], true);

        // Invalid nonsense word lookup ("ZZZZQX").
        let bogus = call_action(
            handle,
            "alice",
            json!({ "action": "lookup_word", "word": "ZZZZQX" }),
        );
        assert_eq!(bogus["ok"], true, "lookup ZZZZQX failed: {bogus}");
        assert_eq!(bogus["view"]["state"]["last_dictionary_check"]["valid"], false);

        // Apply a turn-advancing action (`pass`) and verify turn passes from alice to bob.
        let passed = call_action(handle, "alice", json!({ "action": "pass" }));
        assert_eq!(passed["ok"], true, "tiles pass failed: {passed}");
        assert_eq!(passed["view"]["active_seats"][0], "bob");

        fch_ffi_destroy_game(handle);
        assert_eq!(call_view(handle, Some("alice"))["ok"], false);
    }

    #[test]
    fn null_pointers_stale_version_and_panic_boundary_are_safe() {
        // Null pointers return JSON errors or safely no-op without UB.
        let null_rules = take_json(unsafe { fch_ffi_default_rules(ptr::null()) });
        assert_eq!(null_rules["ok"], false);

        let null_create = take_json(unsafe { fch_ffi_create_game(ptr::null()) });
        assert_eq!(null_create["ok"], false);

        let null_action = take_json(unsafe { fch_ffi_apply_action(0, ptr::null(), ptr::null()) });
        assert_eq!(null_action["ok"], false);

        unsafe { fch_ffi_free_string(ptr::null_mut()) };
        fch_ffi_destroy_game(999_999_999);

        // Stale expected_version is rejected cleanly.
        let created = call_create(json!({
            "kind": "tiles",
            "seat_ids": ["p1", "p2"]
        }));
        let handle = created["handle"].as_u64().unwrap();
        let stale = call_action(
            handle,
            "p1",
            json!({ "action": "pass", "expected_version": 999 }),
        );
        assert_eq!(stale["ok"], false);
        assert_eq!(stale["error_code"], "stale_version");
        fch_ffi_destroy_game(handle);

        // Panic inside a GameEngine implementation is caught and never unwinds across FFI
        // or poisons the global registry mutex.
        struct PanickingEngine {
            seats: Vec<SeatId>,
        }
        impl GameEngine for PanickingEngine {
            fn kind(&self) -> GameKind {
                GameKind::Pitch
            }
            fn version(&self) -> u64 {
                1
            }
            fn seats(&self) -> &[SeatId] {
                &self.seats
            }
            fn is_finished(&self) -> bool {
                false
            }
            fn apply_action(
                &mut self,
                _seat: SeatId,
                _expected_version: Option<u64>,
                _action: Value,
            ) -> Result<ActionResult, ActionError> {
                panic!("simulated engine panic in apply_action");
            }
            fn view_for(&self, _seat: Option<SeatId>) -> SeatView {
                panic!("simulated engine panic in view_for");
            }
            fn snapshot(&self) -> Value {
                json!({})
            }
        }

        let panic_handle = next_handle();
        lock_engines().insert(
            panic_handle,
            GameSlot {
                engine: Box::new(PanickingEngine {
                    seats: vec!["x".into()],
                }),
                bot_memory: BotMemory::new(),
            },
        );

        let caught_apply = call_action(panic_handle, "x", json!({ "action": "pass" }));
        assert_eq!(caught_apply["ok"], false);
        assert!(
            caught_apply["error"]
                .as_str()
                .unwrap()
                .contains("simulated engine panic in apply_action")
        );

        let caught_view = call_view(panic_handle, Some("x"));
        assert_eq!(caught_view["ok"], false);
        assert!(
            caught_view["error"]
                .as_str()
                .unwrap()
                .contains("simulated engine panic in view_for")
        );

        fch_ffi_destroy_game(panic_handle);

        // Registry remains healthy after caught panics.
        let healthy = call_create(json!({
            "kind": "nerts",
            "seat_ids": ["u1", "u2"],
            "seed": 1
        }));
        assert_eq!(healthy["ok"], true);
        fch_ffi_destroy_game(healthy["handle"].as_u64().unwrap());
    }

    #[test]
    fn concurrent_threads_can_drive_independent_handles() {
        let handles: Vec<_> = (0..6)
            .map(|i| {
                thread::spawn(move || {
                    let created = call_create(json!({
                        "kind": "nerts",
                        "seat_ids": [format!("p{i}_a"), format!("p{i}_b")],
                        "seed": 1000 + i as u64
                    }));
                    assert_eq!(created["ok"], true);
                    let h = created["handle"].as_u64().unwrap();
                    let flip = call_action(h, &format!("p{i}_a"), json!({ "action": "flip_stock" }));
                    assert_eq!(flip["ok"], true);
                    let view = call_view(h, Some(&format!("p{i}_b")));
                    assert_eq!(view["ok"], true);
                    fch_ffi_destroy_game(h);
                })
            })
            .collect();

        for t in handles {
            t.join().expect("worker thread panicked");
        }
    }

    #[test]
    fn deterministic_seeds_and_validation_errors() {
        for (kind, seats) in [
            ("pitch", json!(["p1", "p2", "p3", "p4", "p5"])),
            ("bridge", json!(["n", "e", "s", "w"])),
            ("nerts", json!(["a", "b"])),
            ("rolling_green", json!(["a", "b", "c", "d"])),
        ] {
            let first = call_create(json!({
                "kind": kind,
                "seat_ids": seats,
                "seed": 2026
            }));
            let second = call_create(json!({
                "kind": kind,
                "seat_ids": seats,
                "seed": 2026
            }));
            assert_eq!(first["ok"], true, "{kind} first create failed: {first}");
            assert_eq!(second["ok"], true, "{kind} second create failed: {second}");
            assert_eq!(
                first["views"], second["views"],
                "{kind} identical seed must produce identical views"
            );
            fch_ffi_destroy_game(first["handle"].as_u64().unwrap());
            fch_ffi_destroy_game(second["handle"].as_u64().unwrap());
        }

        for (kind, seats) in [
            ("pitch", json!(["p1", "p2", "p3", "p4", "p5"])),
            ("bridge", json!(["n", "e", "s", "w"])),
            ("nerts", json!(["a", "b"])),
            ("rolling_green", json!(["a", "b", "c", "d"])),
            ("cribbage", json!(["a", "b"])),
            ("tiles", json!(["a", "b"])),
        ] {
            for seed in [(i64::MAX as u64) + 1, 17_769_355_587_524_155_123u64, u64::MAX] {
                let created = call_create(json!({
                    "kind": kind,
                    "seat_ids": seats,
                    "seed": seed
                }));
                assert_eq!(created["ok"], true, "{kind} high-bit seed {seed} failed: {created}");
                fch_ffi_destroy_game(created["handle"].as_u64().unwrap());
            }
        }

        // Invalid seat count for Bridge (requires 4).
        let bad_bridge = call_create(json!({
            "kind": "bridge",
            "seat_ids": ["only_two", "seats"]
        }));
        assert_eq!(bad_bridge["ok"], false);
        assert_eq!(bad_bridge["error_code"], "invalid_payload");

        // Non-object rules rejected cleanly.
        let bad_rules = call_create(json!({
            "kind": "tiles",
            "seat_ids": ["a", "b"],
            "rules": [1, 2, 3]
        }));
        assert_eq!(bad_rules["ok"], false);
        assert_eq!(bad_rules["error_code"], "invalid_payload");
    }

    #[test]
    fn bot_action_and_view_helpers_work_across_ffi() {
        let created = call_create(json!({
            "kind": "pitch",
            "seat_ids": ["You", "Grandpa", "May", "Frank", "Jo"],
            "seed": 42
        }));
        assert_eq!(created["ok"], true);
        let handle = created["handle"].as_u64().unwrap();
        let initial_view = call_view(handle, Some("You"));
        let active = initial_view["view"]["active_seats"][0]
            .as_str()
            .unwrap()
            .to_string();

        let seat_c = CString::new(active.as_str()).unwrap();
        let bot_res = take_json(unsafe { fch_ffi_choose_bot_action(handle, seat_c.as_ptr()) });
        assert_eq!(bot_res["ok"], true, "bot action failed: {bot_res}");
        assert!(bot_res["action"].is_object());

        let applied = call_action(handle, &active, bot_res["action"].clone());
        assert_eq!(applied["ok"], true, "bot action rejected: {applied}");

        // Stateless view helper matches the handle-based bot decision cleanly.
        let next_active = applied["view"]["active_seats"][0]
            .as_str()
            .unwrap()
            .to_string();
        let next_view = call_view(handle, Some(&next_active))["view"].clone();
        let kind_c = CString::new("pitch").unwrap();
        let view_c = CString::new(next_view.to_string()).unwrap();
        let view_bot = take_json(unsafe {
            fch_ffi_choose_bot_action_for_view(kind_c.as_ptr(), view_c.as_ptr())
        });
        assert_eq!(view_bot["ok"], true, "view bot failed: {view_bot}");
        assert!(view_bot["action"].is_object());

        // Family-safe word helper.
        let safe_c = CString::new("QUARTZ").unwrap();
        assert_eq!(
            take_json(unsafe { fch_ffi_is_family_safe_bot_word(safe_c.as_ptr()) })["safe"],
            true
        );
        let unsafe_c = CString::new("shit").unwrap();
        assert_eq!(
            take_json(unsafe { fch_ffi_is_family_safe_bot_word(unsafe_c.as_ptr()) })["safe"],
            false
        );

        fch_ffi_reset_bot_memory(handle);
        fch_ffi_destroy_game(handle);
    }
}
