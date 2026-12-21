#ifndef FCH_MOBILE_FFI_H
#define FCH_MOBILE_FFI_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Return the default rules JSON for a game kind.
 *
 * `kind_json` may be a JSON string (e.g. `"\"pitch\""`), a bare game slug
 * (e.g. `"pitch"`, `"rolling_green"`, `"nerts"`, `"cribbage"`, `"bridge"`,
 * `"tiles"`), or a JSON object `{"kind": "..."}`.
 *
 * Returns a heap-allocated UTF-8 JSON string:
 *   `{"ok": true, "kind": "...", "rules": { ... }}`
 *   or `{"ok": false, "error": "..."}`.
 *
 * The caller owns the returned string and MUST free it with `fch_ffi_free_string`.
 */
char *fch_ffi_default_rules(const char *kind_json);

/**
 * Create a new authoritative game instance and return its opaque handle and
 * initial per-seat views.
 *
 * `request_json` format:
 *   `{ "kind": "pitch"|"rolling_green"|"nerts"|"cribbage"|"bridge"|"tiles",
 *      "seat_ids": ["seat_1", ...],
 *      "rules": <optional JSON object or null>,
 *      "seed": <optional uint64 or null> }`
 *
 * Returns a heap-allocated UTF-8 JSON string:
 *   `{"ok": true, "handle": <uint64>, "views": { "<seat_id>": <SeatView>, ... }}`
 *   or `{"ok": false, "error": "..."}`.
 *
 * The caller owns the returned string and MUST free it with `fch_ffi_free_string`.
 * Release the handle when done with `fch_ffi_destroy_game`.
 */
char *fch_ffi_create_game(const char *request_json);

/**
 * Apply a player action to an active game instance.
 *
 * `handle` is the opaque handle returned by `fch_ffi_create_game`.
 * `seat_id` is the acting player's seat identifier (non-empty UTF-8).
 * `action_json` is a JSON action payload understood by the game engine
 * (may optionally include `"expected_version": <uint64>` for optimistic locking).
 *
 * Returns a heap-allocated UTF-8 JSON string:
 *   `{"ok": true, "result": <ActionResult>, "view": <SeatView>, "views": { "<seat_id>": <SeatView>, ... }}`
 *   or `{"ok": false, "error": "...", "error_code": "..."}`.
 *
 * The caller owns the returned string and MUST free it with `fch_ffi_free_string`.
 */
char *fch_ffi_apply_action(uint64_t handle, const char *seat_id, const char *action_json);

/**
 * Fetch a strictly seat-filtered view for one seat (or a spectator view when
 * `seat_id` is NULL or empty).
 *
 * Returns a heap-allocated UTF-8 JSON string:
 *   `{"ok": true, "view": <SeatView>}`
 *   or `{"ok": false, "error": "..."}`.
 *
 * The caller owns the returned string and MUST free it with `fch_ffi_free_string`.
 */
char *fch_ffi_view_for(uint64_t handle, const char *seat_id);

/**
 * Choose a legal Solo AI action for `seat_id` on an active game handle using
 * that handle's isolated per-session bot memory.
 *
 * Returns a heap-allocated UTF-8 JSON string:
 *   `{"ok": true, "action": <ActionJSON or null>}`
 *   or `{"ok": false, "error": "..."}`.
 *
 * The caller owns the returned string and MUST free it with `fch_ffi_free_string`.
 */
char *fch_ffi_choose_bot_action(uint64_t handle, const char *seat_id);

/**
 * Stateless Solo AI helper that evaluates a serialized `SeatView` JSON snapshot
 * directly with fresh bot memory (useful for synthetic unit tests).
 *
 * `kind_json` may be NULL/empty (falls back to `seat_view.kind`), a bare slug,
 * a JSON string, or `{"kind": "..."}`.
 *
 * Returns a heap-allocated UTF-8 JSON string:
 *   `{"ok": true, "action": <ActionJSON or null>}`
 *   or `{"ok": false, "error": "..."}`.
 *
 * The caller owns the returned string and MUST free it with `fch_ffi_free_string`.
 */
char *fch_ffi_choose_bot_action_for_view(const char *kind_json, const char *seat_view_json);

/**
 * Reset the per-session bot memory attached to an active game handle.
 * Unknown handles are safely ignored.
 */
void fch_ffi_reset_bot_memory(uint64_t handle);

/**
 * Check whether `word` passes the family-safe Solo AI bot filter.
 *
 * Returns a heap-allocated UTF-8 JSON string:
 *   `{"ok": true, "safe": true|false}`
 *   or `{"ok": false, "error": "..."}`.
 *
 * The caller owns the returned string and MUST free it with `fch_ffi_free_string`.
 */
char *fch_ffi_is_family_safe_bot_word(const char *word);

/**
 * List all games in the authoritative catalog from `fch_games::catalog()`.
 *
 * Returns a heap-allocated UTF-8 JSON string:
 *   `{"ok": true, "catalog": [ <GameMetadata>, ... ]}`
 *
 * The caller owns the returned string and MUST free it with `fch_ffi_free_string`.
 */
char *fch_ffi_list_games(void);

/**
 * Destroy an active game instance and free its server-side engine state.
 * Unknown handles are safely ignored.
 */
void fch_ffi_destroy_game(uint64_t handle);

/**
 * Free a UTF-8 C string returned by any `fch_ffi_*` function.
 * Passing NULL is a safe no-op.
 */
void fch_ffi_free_string(char *ptr);

#ifdef __cplusplus
}
#endif

#endif /* FCH_MOBILE_FFI_H */
