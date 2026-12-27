# Family Card House Relay & Managed Service (`fch-relay`)

Cloudflare Worker and SQLite Durable Objects service powered by the same Rust games and browser client as a desktop house.

1. **Blind desktop relay (`RelayRoom`, zero storage, WebSocket Hibernation)** — fallback outbound tunnel for `$20` desktop hosts when direct HTTPS is unavailable:
   - `WS /v1/host/:house_id` (`Authorization: Bearer <auth>` or `?auth=`)
   - `WS /v1/client/:house_id` (5-byte binary frames `[cid: u32 BE][kind: u8][payload]`, 1 MiB cap, `4001` revoked / `4004` `laptop_offline`)
   - `GET /v1/status/:house_id` -> `{ online: boolean }`
2. **Strict caller-IP HTTPS reachability probe** (`POST /v1/probe`) — verifies whether the caller's own `CF-Connecting-IP` answers `https://<ip>:<port>/.well-known/fch-probe/<nonce>` with `{ service: "family-card-house", nonce }`. Never accepts user-supplied hostnames or non-public IPs.
3. **WebRTC ICE / TURN broker** (`GET /v1/ice`) — always returns free STUN servers and appends 4-hour Cloudflare Realtime TURN credentials when `CF_TURN_TOKEN_ID` and `CF_TURN_API_TOKEN` secrets are set.
4. **Managed `$20/month` cloud house (`ManagedHouseRoom`, SQLite Durable Object)** — always-on house state with lossless two-way `.fchhouse` bundle migration (bundle export remains downloadable even after subscription cancellation):
   - `POST /v1/managed/create` (provision auth or Stripe entitlement)
   - `POST /v1/managed/apple/provision` (Apple StoreKit 2 JWS `ES256` + X.509 Apple Root CA - G3 chain verification; idempotent Restore Purchases with admin-token recovery)
   - `POST /v1/apple/notifications` (App Store Server Notifications v2 JWS lifecycle sync)
   - `POST /v1/managed/google/provision` (Google Play Billing `subscriptionsv2.get` via OAuth2 RS256 service account; idempotent restore with admin-token recovery)
   - `POST /v1/google/rtdn` (Google Play Real-Time Developer Notifications Pub/Sub lifecycle sync)
   - `GET /v1/managed/:house_id/bundle` (admin Bearer auth)
   - `PUT /v1/managed/:house_id/bundle` (admin Bearer auth, validates format + SHA-256)
   - `GET /v1/managed/:house_id/join/:code` (generic link preview, then verified invitation details)
   - `/v1/managed/:house_id/api/*` (house, join, admission, game and host operations)
   - `WS /v1/managed/:house_id/ws?token=<session>` (presence, private hands, game actions and WebRTC signaling)
5. **Stripe commerce & licensing** (`POST /v1/checkout`, `POST /v1/portal`, `POST /v1/stripe/webhook`) — `$20` once (`desktop_once`) and `$20/month` (`managed_monthly`), mode-matched Stripe keys, idempotency keys, constant-time HMAC-SHA256 webhook verification, signed offline-verifiable desktop license receipts, and automatic managed-house provisioning.
6. **Mobile beta invites & queues** (`POST /v1/ios-beta/request` and `POST /v1/android-beta/request`, plus Bearer-authenticated `GET /v1/<platform>-beta/requests` and `POST /v1/<platform>-beta/mark-added`) — automatically sends Apple TestFlight invites via App Store Connect API (`ES256` JWT + `POST /v1/betaTesters`) when `ASC_*` secrets are configured, with hourly rate limiting and SQLite deduplication.

## Health

`GET /v1/health` returns:

```json
{"ok":true,"service":"fch-relay","version":1,"features":["relay","probe","ice","managed","commerce"]}
```

## Test locally (zero npm dependencies, Node 22+)

```sh
node --test relay/test/relay.test.mjs
```

Wrangler runs `node build.mjs` to package the browser assets and compile the Rust table. Make Cargo and rustup available on your path. To play through a local managed house with five seats, start the Worker with a local-only provisioning key.

```sh
rustup target add wasm32-unknown-unknown
cd relay
npx --yes wrangler dev --local --port 8964 --var PROVISION_SECRET:fch-local-practice-only
```

In a second terminal at the repository root, run `node relay/test/sunday.mjs`. It creates disposable local houses, tests admission, exports and restores a live hand, reconnects to the same seat and plays Pitch to a final score. Two people join Tiles while three stay on the call. The exercise checks that the same connections can still signal, that the visitors receive no racks or moves, and that the old Pitch invitation is closed. It also opens each other game, including one where the host sits out.

To test a host editing the house name as a guest joins and returns through the same invitation, keep the local Worker running. Run `npm ci --prefix tests/windows --ignore-scripts`, then `node tests/windows/house-name.mjs` from the repository root. It uses Edge on Windows and Chrome on Mac. For a different local port, pass its number as the first argument.

## Run the same exercise against staging

From the repository root on the Mac, use Node 22.16 or newer and the staging access key in Lockbox.

```sh
lockbox run -e fch-staging-access -- node relay/test/sunday.mjs --staging
```

The test checks access control, verifies that checkout is blocked, and requests short-lived TURN credentials before seating five simulated players. It connects only to the staging Worker. The local run above needs no account credentials.

The staging Worker has its own Durable Objects and TURN server. Every HTTP request and WebSocket upgrade requires the `X-FCH-Staging` header. Use synthetic seats only. Keep `STAGING_ACCESS_KEY`, `CF_TURN_TOKEN_ID` and `CF_TURN_API_TOKEN` in staging Worker secrets. Payment, store and release credentials stay out of staging.

To update just this Worker, run the following from `relay/` with a clean build tree.

```sh
lockbox run -e cloudflare -- npx --yes wrangler deploy --config wrangler.staging.toml --name fch-relay-staging
```

## From one game to the next

The owner opens a game with `PUT /api/admin/invitation`. A new house has no guest link until then. The checked link names this game. Editing the title or expected count keeps the invitation open. Opening another game starts a fresh list of players.

New guests send `playing` with their name and code to `POST /api/join`. Guests who already have a seat use `POST /api/game/join` with `game_id` and `playing` before the deal. The call can stay connected while anyone sits out. The host can also sit out and deal for the others.

The house snapshot carries `game_id` and `playing_seat_ids`. Include that game ID when starting, playing or ending a game over HTTP or when sending a start or move over WebSocket. Only the players receive private views. A final score closes the invitation and preserves the result. A host can also cancel or stop the game with `POST /api/game/end`. Both leave the call connected.

## Deploy to Cloudflare

```sh
cd relay
npx --yes wrangler deploy --dry-run
lockbox run -e cloudflare -- npx --yes wrangler deploy
```

Live `workers.dev` endpoint: `https://fch-relay.derekbreden.workers.dev` (custom domain `relay.familycardhouse.com` commented in `wrangler.toml` for DNS cutover).

## Optional Worker secrets

Configure via `wrangler secret put <NAME>`:

- `CF_TURN_TOKEN_ID`, `CF_TURN_API_TOKEN` — Cloudflare Realtime TURN credentials
- `PROVISION_SECRET` — bearer secret for `POST /v1/managed/create`
- `STRIPE_SECRET_KEY` (`sk_test_...` or `sk_live_...`), `STRIPE_WEBHOOK_SECRET`, `STRIPE_LIVEMODE` (`"true"` or `"false"`)
- `LICENSE_SIGNING_SECRET` — HMAC secret or P-256 ECDSA private JWK for offline-verifiable desktop license receipts
- `APPLE_BUNDLE_ID`, `APPLE_CLOUD_PRODUCT_ID` — optional overrides for StoreKit 2 bundle/product validation (defaults: `com.familycardhouse.ios`, `com.familycardhouse.ios.cloud_house.monthly`)
- `APPLE_ALLOW_TEST_ROOT`, `APPLE_TRUSTED_ROOT_SHA256` — optional test/Xcode StoreKit root pin override (production pins Apple Root CA - G3 exclusively)
- `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY_PEM`, `ASC_BETA_GROUP_ID`, `ASC_APP_ID` — App Store Connect API key and external TestFlight group for automatic iOS email invites via `POST /v1/ios-beta/request`
- `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON`, `GOOGLE_RTDN_TOKEN`, `GOOGLE_PACKAGE_NAME`, `GOOGLE_CLOUD_PRODUCT_ID` — Google Play Developer API v3 service account credentials and Pub/Sub RTDN verification token (defaults: `com.familycardhouse.android`, `fch_cloud_house_monthly`)
