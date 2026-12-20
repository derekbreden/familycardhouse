# Family Card House Relay & Managed Service (`fch-relay`)

Zero-dependency Cloudflare Worker + SQLite Durable Objects service powering:

1. **Blind desktop relay (`RelayRoom`, zero storage, WebSocket Hibernation)** — fallback outbound tunnel for `$20` desktop hosts when direct HTTPS is unavailable:
   - `WS /v1/host/:house_id` (`Authorization: Bearer <auth>` or `?auth=`)
   - `WS /v1/client/:house_id` (5-byte binary frames `[cid: u32 BE][kind: u8][payload]`, 1 MiB cap, `4001` revoked / `4004` `laptop_offline`)
   - `GET /v1/status/:house_id` -> `{ online: boolean }`
2. **Strict caller-IP HTTPS reachability probe** (`POST /v1/probe`) — verifies whether the caller's own `CF-Connecting-IP` answers `https://<ip>:<port>/.well-known/fch-probe/<nonce>` with `{ service: "family-card-house", nonce }`. Never accepts user-supplied hostnames or non-public IPs.
3. **WebRTC ICE / TURN broker** (`GET /v1/ice`) — always returns free STUN servers and appends 4-hour Cloudflare Realtime TURN credentials when `CF_TURN_TOKEN_ID` and `CF_TURN_API_TOKEN` secrets are set.
4. **Managed `$20/month` cloud house (`ManagedHouseRoom`, SQLite Durable Object)** — always-on house state with lossless two-way `.fchhouse` bundle migration:
   - `POST /v1/managed/create` (provision auth or Stripe entitlement)
   - `GET /v1/managed/:house_id/bundle` (admin Bearer auth)
   - `PUT /v1/managed/:house_id/bundle` (admin Bearer auth, validates format + SHA-256)
   - `WS /v1/managed/:house_id/ws` (hibernatable presence, WebRTC signaling, and house messaging)
5. **Stripe commerce & licensing** (`POST /v1/checkout`, `POST /v1/portal`, `POST /v1/stripe/webhook`) — `$20` once (`desktop_once`) and `$20/month` (`managed_monthly`), mode-matched Stripe keys, idempotency keys, constant-time HMAC-SHA256 webhook verification, signed offline-verifiable desktop license receipts, and automatic managed-house provisioning.
6. **Android closed beta request queue** (`POST /v1/android-beta/request`, plus Bearer-authenticated `GET /v1/android-beta/requests` and `POST /v1/android-beta/mark-added`) — collects Play Store Gmail signups from `familycardhouse.com/android-beta` for direct addition to `familycardhouse-beta@googlegroups.com`.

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
