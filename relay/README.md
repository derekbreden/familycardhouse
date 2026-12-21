# Family Card House Relay & Managed Service (`fch-relay`)

Zero-dependency Cloudflare Worker + SQLite Durable Objects service powering:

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
   - `WS /v1/managed/:house_id/ws` (hibernatable presence, WebRTC signaling, and house messaging)
5. **Stripe commerce & licensing** (`POST /v1/checkout`, `POST /v1/portal`, `POST /v1/stripe/webhook`) — `$20` once (`desktop_once`) and `$20/month` (`managed_monthly`), mode-matched Stripe keys, idempotency keys, constant-time HMAC-SHA256 webhook verification, signed offline-verifiable desktop license receipts, and automatic managed-house provisioning.
6. **Mobile beta request queues** (`POST /v1/android-beta/request` and `POST /v1/ios-beta/request`, plus Bearer-authenticated `GET /v1/<platform>-beta/requests` and `POST /v1/<platform>-beta/mark-added`) — collects Google Play and Apple TestFlight invite requests from `familycardhouse.com/android-beta` and `familycardhouse.com/ios-beta`.

## Health

`GET /v1/health` returns:

```json
{"ok":true,"service":"fch-relay","version":1,"features":["relay","probe","ice","managed","commerce"]}
```

## Test locally (zero npm dependencies, Node 22+)

```sh
node --test relay/test/relay.test.mjs
```

## Deploy to Cloudflare

```sh
cd relay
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
- `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON`, `GOOGLE_RTDN_TOKEN`, `GOOGLE_PACKAGE_NAME`, `GOOGLE_CLOUD_PRODUCT_ID` — Google Play Developer API v3 service account credentials and Pub/Sub RTDN verification token (defaults: `com.familycardhouse.android`, `fch_cloud_house_monthly`)
