// Family Card House — Relay, Probe, ICE Broker, Managed Cloud House & Commerce Worker
//
// Zero-dependency Cloudflare Worker + SQLite Durable Objects (pure ESM Web Standards).
//
// Durable Objects:
//   - RelayRoom:        Zero-storage hibernatable blind binary relay for $20 desktop hosts.
//   - ManagedHouseRoom: SQLite-backed $20/month managed cloud house with lossless .fchhouse
//                       bundle import/export and hibernatable room messaging & WebRTC signaling.

import { renderLiveDemoHtml } from "./demo_table.mjs";

const HOUSE_ID_RE = /^[A-Za-z0-9_-]{16,64}$/;
const NONCE_RE = /^[0-9a-f]{16,128}$/i;
const STRIPE_SESSION_ID_RE = /^cs_[A-Za-z0-9_]+$/;
const STRIPE_CUSTOMER_ID_RE = /^cus_[A-Za-z0-9]+$/;
const SHA256_HEX_RE = /^[0-9a-f]{64}$/i;

const MAX_AUTH_LEN = 256;
const MAX_MESSAGE_BYTES = 1024 * 1024; // 1 MiB
const MAX_OPEN_PATH_BYTES = 2048;
const MAX_HTTP_TUNNEL_REQ_BYTES = 256 * 1024; // 256 KiB
const HTTP_TUNNEL_TIMEOUT_MS = 10000;
const STATUS_TUNNEL_TIMEOUT_MS = 3000;
const MAX_BUNDLE_BYTES = 4 * 1024 * 1024; // 4 MiB
const MAX_PROBE_BODY_BYTES = 4096;
const MAX_PROBE_RESPONSE_BYTES = 8192;
const PROBE_TIMEOUT_MS = 5000;
const HEADER_LEN = 5;
const TURN_TTL_SECONDS = 4 * 3600; // 4 hours
const STRIPE_WEBHOOK_TOLERANCE_SEC = 300; // 5 minutes
const BUNDLE_FORMAT_V1 = "family-card-house-bundle-v1";
const DEFAULT_RETURN_URL = "https://familycardhouse.com/#hosting";
const BETA_EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
const MAX_BETA_BODY_BYTES = 1024;
const MAX_BETA_EMAIL_LEN = 254;
const MAX_BETA_REQUESTS = 2000;
const ANDROID_BETA_DO_KEY = "$internal:android-beta-requests";

export const KIND_OPEN = 0x01;
export const KIND_DATA = 0x02;
export const KIND_CLOSE = 0x03;
export const KIND_PING = 0x04;
export const KIND_PONG = 0x05;
export const KIND_HTTP_REQ = 0x06;
export const KIND_HTTP_RES = 0x07;

export const CLOSE_REVOKED = 4001;
export const CLOSE_LAPTOP_OFFLINE = 4004;

const SERVICE_NAME = "fch-relay";
const SERVICE_VERSION = 1;
const SERVICE_FEATURES = ["relay", "probe", "ice", "managed", "commerce"];

const DEFAULT_STUN_SERVERS = [
  { urls: "stun:stun.cloudflare.com:3478" },
  { urls: "stun:stun.l.google.com:19302" },
];

const FORBIDDEN_PROBE_FIELDS = new Set([
  "host",
  "hostname",
  "ip",
  "url",
  "target",
  "address",
  "origin",
  "endpoint",
]);

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, HEAD, POST, PUT, OPTIONS",
  "Access-Control-Allow-Headers": "Authorization, Content-Type, Stripe-Signature",
};

const VALID_STANDARD_CLOSE_CODES = new Set([
  1000, 1001, 1002, 1003, 1007, 1008, 1009, 1010, 1011,
]);

const ALLOWED_TUNNEL_REQ_HEADERS = [
  "authorization",
  "content-type",
  "accept",
  "if-none-match",
];

const ALLOWED_TUNNEL_RES_HEADERS = [
  "content-type",
  "cache-control",
  "referrer-policy",
  "x-content-type-options",
  "content-security-policy",
  "etag",
];

const GUEST_API_METHODS = new Map([
  ["/api/invite-info", new Set(["GET"])],
  ["/api/join", new Set(["POST"])],
  ["/api/admission", new Set(["GET"])],
  ["/api/house", new Set(["GET"])],
  ["/api/seat/name", new Set(["POST"])],
  ["/api/game/start", new Set(["POST"])],
  ["/api/game/action", new Set(["POST"])],
]);

const STATIC_WEB_ASSETS = new Set([
  "/app.css",
  "/app.js",
  "/rules-ui.js",
  "/settings.js",
  "/qr.js",
  "/video.js",
  "/icon.svg",
  "/games/common.js",
  "/games/pitch.js",
  "/games/tiles.js",
  "/games/nerts.js",
  "/games/rolling_green.js",
  "/games/cribbage.js",
  "/games/bridge.js",
]);

const JOIN_PATH_RE = /^\/join\/[A-Za-z0-9_-]{1,128}$/;

const textEncoder = new TextEncoder();
const textDecoder = new TextDecoder();
const fatalTextDecoder = new TextDecoder("utf-8", { fatal: true });

function bytesToBase64(bytes) {
  let binary = "";
  const chunkSize = 0x8000;
  for (let i = 0; i < bytes.length; i += chunkSize) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunkSize));
  }
  return btoa(binary);
}

function base64ToBytes(b64) {
  const binary = atob(b64);
  const out = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    out[i] = binary.charCodeAt(i);
  }
  return out;
}

function jsonResponse(body, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      ...CORS_HEADERS,
      ...extraHeaders,
    },
  });
}

function emptyResponse(status = 200, extraHeaders = {}) {
  return new Response(null, {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      ...CORS_HEADERS,
      ...extraHeaders,
    },
  });
}

function getFetcher(env) {
  return typeof env?.__TEST_FETCH === "function" ? env.__TEST_FETCH : fetch;
}

function getNowSec(env) {
  return typeof env?.__TEST_NOW_SEC === "number"
    ? env.__TEST_NOW_SEC
    : Math.floor(Date.now() / 1000);
}

export function constantTimeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string") return false;
  const aBytes = textEncoder.encode(a);
  const bBytes = textEncoder.encode(b);
  const len = Math.max(aBytes.length, bBytes.length);
  let diff = aBytes.length ^ bBytes.length;
  for (let i = 0; i < len; i++) {
    diff |= (aBytes[i] ?? 0) ^ (bBytes[i] ?? 0);
  }
  return diff === 0;
}

function bytesToHex(bytes) {
  let out = "";
  for (let i = 0; i < bytes.length; i++) {
    out += bytes[i].toString(16).padStart(2, "0");
  }
  return out;
}

function hexToBytes(hex) {
  if (typeof hex !== "string" || hex.length % 2 !== 0 || !/^[0-9a-f]*$/i.test(hex)) {
    return null;
  }
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }
  return out;
}

function randomHex(byteLen) {
  const buf = new Uint8Array(byteLen);
  crypto.getRandomValues(buf);
  return bytesToHex(buf);
}

async function sha256Hex(input) {
  const bytes = typeof input === "string" ? textEncoder.encode(input) : input;
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return bytesToHex(new Uint8Array(digest));
}

async function hmacSha256Hex(secret, message) {
  const key = await crypto.subtle.importKey(
    "raw",
    textEncoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign("HMAC", key, textEncoder.encode(message));
  return bytesToHex(new Uint8Array(sig));
}

function extractBearerToken(request) {
  const header = request.headers.get("Authorization");
  if (!header) return null;
  const match = header.match(/^Bearer\s+(\S+)$/i);
  if (match && match[1] && match[1].length <= MAX_AUTH_LEN) {
    return match[1];
  }
  return null;
}

function extractRoomAuth(request, url) {
  const bearer = extractBearerToken(request);
  if (bearer) return bearer;
  const query = url.searchParams.get("auth");
  if (query && query.trim().length > 0 && query.trim().length <= MAX_AUTH_LEN) {
    return query.trim();
  }
  return null;
}

function toUint8Array(message) {
  if (message instanceof Uint8Array) return message;
  if (message instanceof ArrayBuffer) return new Uint8Array(message);
  if (ArrayBuffer.isView(message)) {
    return new Uint8Array(message.buffer, message.byteOffset, message.byteLength);
  }
  return null;
}

function normalizeCloseCode(code) {
  if (VALID_STANDARD_CLOSE_CODES.has(code) || (code >= 3000 && code <= 4999)) {
    return code;
  }
  return 1000;
}

function safeClose(ws, code = 1000, reason = "") {
  try {
    ws.close(normalizeCloseCode(code), reason);
  } catch {
    // Socket may already be closed.
  }
}

function sanitizeLabel(raw, fallback, maxLen = 64) {
  if (typeof raw !== "string") return fallback;
  const cleaned = raw.trim().slice(0, maxLen);
  return cleaned.length > 0 ? cleaned : fallback;
}

async function readBoundedText(request, maxBytes) {
  const buf = await request.arrayBuffer();
  if (buf.byteLength > maxBytes) {
    return { error: "payload_too_large" };
  }
  return { text: textDecoder.decode(buf) };
}

async function readJsonBody(request, maxBytes = 64 * 1024) {
  const res = await readBoundedText(request, maxBytes);
  if (res.error) return { error: res.error, status: 413 };
  if (!res.text.trim()) return { data: {} };
  try {
    const parsed = JSON.parse(res.text);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return { error: "invalid_json_object", status: 400 };
    }
    return { data: parsed };
  } catch {
    return { error: "invalid_json", status: 400 };
  }
}

// ---------------------------------------------------------------------------
// Relay binary framing: [cid: u32 BE][kind: u8][payload]
// ---------------------------------------------------------------------------

export function encodeRelayFrame(cid, kind, payload = null) {
  const payloadBytes = payload ? toUint8Array(payload) : null;
  const payloadLen = payloadBytes ? payloadBytes.byteLength : 0;
  const out = new Uint8Array(HEADER_LEN + payloadLen);
  const view = new DataView(out.buffer);
  view.setUint32(0, cid >>> 0, false);
  out[4] = kind & 0xff;
  if (payloadLen > 0) out.set(payloadBytes, HEADER_LEN);
  return out;
}

export function decodeRelayFrame(buf) {
  const bytes = toUint8Array(buf);
  if (!bytes || bytes.byteLength < HEADER_LEN) return null;
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  return {
    cid: view.getUint32(0, false),
    kind: bytes[4],
    payload: bytes.subarray(HEADER_LEN),
  };
}

// ---------------------------------------------------------------------------
// IP literal parsing & anti-SSRF public-IP check
// ---------------------------------------------------------------------------

function parseIpv4(ip) {
  if (typeof ip !== "string") return null;
  const parts = ip.split(".");
  if (parts.length !== 4) return null;
  const octets = [];
  for (const part of parts) {
    if (!/^(0|[1-9][0-9]{0,2})$/.test(part)) return null;
    const n = Number(part);
    if (!Number.isInteger(n) || n < 0 || n > 255) return null;
    octets.push(n);
  }
  return octets;
}

function isPublicIpv4Octets([a, b]) {
  if (a === 0) return false; // 0.0.0.0/8
  if (a === 10) return false; // 10.0.0.0/8 RFC1918
  if (a === 100 && b >= 64 && b <= 127) return false; // 100.64.0.0/10 CGNAT
  if (a === 127) return false; // 127.0.0.0/8 loopback
  if (a === 169 && b === 254) return false; // 169.254.0.0/16 link-local / cloud metadata
  if (a === 172 && b >= 16 && b <= 31) return false; // 172.16.0.0/12 RFC1918
  if (a === 192 && b === 168) return false; // 192.168.0.0/16 RFC1918
  if (a >= 224) return false; // 224.0.0.0/4 multicast & 240.0.0.0/4 reserved
  return true;
}

function parseIpv6(ip) {
  if (typeof ip !== "string" || !ip.includes(":")) return null;
  // Reject brackets, zone IDs (%eth0), whitespace, or unexpected characters.
  if (!/^[0-9a-f:.]+$/i.test(ip)) return null;

  const doubleColonParts = ip.split("::");
  if (doubleColonParts.length > 2) return null;

  const parseSegment = (seg) => {
    if (!seg) return [];
    const tokens = seg.split(":");
    const words = [];
    for (let i = 0; i < tokens.length; i++) {
      const tok = tokens[i];
      if (tok.includes(".")) {
        if (i !== tokens.length - 1) return null;
        const v4 = parseIpv4(tok);
        if (!v4) return null;
        words.push((v4[0] << 8) | v4[1], (v4[2] << 8) | v4[3]);
      } else {
        if (!/^[0-9a-f]{1,4}$/i.test(tok)) return null;
        words.push(parseInt(tok, 16));
      }
    }
    return words;
  };

  if (doubleColonParts.length === 1) {
    const words = parseSegment(doubleColonParts[0]);
    return words && words.length === 8 ? words : null;
  }

  const head = parseSegment(doubleColonParts[0]);
  const tail = parseSegment(doubleColonParts[1]);
  if (!head || !tail) return null;
  const missing = 8 - (head.length + tail.length);
  if (missing < 1) return null;
  return [...head, ...new Array(missing).fill(0), ...tail];
}

function isPublicIpv6Words(w) {
  const allZero = w.every((x) => x === 0);
  if (allZero) return false; // ::
  if (w.slice(0, 7).every((x) => x === 0) && w[7] === 1) return false; // ::1 loopback
  if ((w[0] & 0xfe00) === 0xfc00) return false; // fc00::/7 ULA
  if ((w[0] & 0xffc0) === 0xfe80) return false; // fe80::/10 link-local
  if ((w[0] & 0xffc0) === 0xfec0) return false; // fec0::/10 site-local
  if ((w[0] & 0xff00) === 0xff00) return false; // ff00::/8 multicast

  // IPv4-mapped IPv6 ::ffff:a.b.c.d
  if (
    w[0] === 0 &&
    w[1] === 0 &&
    w[2] === 0 &&
    w[3] === 0 &&
    w[4] === 0 &&
    w[5] === 0xffff
  ) {
    return isPublicIpv4Octets([w[6] >> 8, w[6] & 0xff, w[7] >> 8, w[7] & 0xff]);
  }
  // NAT64 well-known prefix 64:ff9b::/96
  if (
    w[0] === 0x0064 &&
    w[1] === 0xff9b &&
    w[2] === 0 &&
    w[3] === 0 &&
    w[4] === 0 &&
    w[5] === 0
  ) {
    return isPublicIpv4Octets([w[6] >> 8, w[6] & 0xff, w[7] >> 8, w[7] & 0xff]);
  }
  return true;
}

export function isPublicIpAddress(ip) {
  if (typeof ip !== "string") return { valid: false, family: null, public: false };
  const trimmed = ip.trim();
  const v4 = parseIpv4(trimmed);
  if (v4) {
    return { valid: true, family: 4, public: isPublicIpv4Octets(v4) };
  }
  const v6 = parseIpv6(trimmed);
  if (v6) {
    return { valid: true, family: 6, public: isPublicIpv6Words(v6) };
  }
  return { valid: false, family: null, public: false };
}

// ---------------------------------------------------------------------------
// Portable .fchhouse bundle helpers (compatible with crates/fch-core/src/house.rs)
// ---------------------------------------------------------------------------

export async function computeBundleSha256(house) {
  return sha256Hex(JSON.stringify(house));
}

export async function validateBundle(bundle) {
  if (!bundle || typeof bundle !== "object" || Array.isArray(bundle)) {
    return { ok: false, error: "invalid_bundle" };
  }
  if (bundle.format !== BUNDLE_FORMAT_V1) {
    return { ok: false, error: "unsupported_bundle_format" };
  }
  if (typeof bundle.sha256 !== "string" || !SHA256_HEX_RE.test(bundle.sha256)) {
    return { ok: false, error: "invalid_bundle_sha256" };
  }
  if (!bundle.house || typeof bundle.house !== "object" || Array.isArray(bundle.house)) {
    return { ok: false, error: "invalid_bundle_house" };
  }
  if (!Array.isArray(bundle.house.seats) || bundle.house.seats.length === 0) {
    return { ok: false, error: "bundle_has_no_seats" };
  }
  const houseJson = JSON.stringify(bundle.house);
  const actualSha = await sha256Hex(houseJson);
  if (!constantTimeEqual(actualSha, bundle.sha256.toLowerCase())) {
    return { ok: false, error: "bundle_checksum_mismatch" };
  }
  return {
    ok: true,
    houseJson,
    sha256: actualSha,
    exportedAtMs:
      typeof bundle.exported_at_ms === "number" && Number.isFinite(bundle.exported_at_ms)
        ? Math.floor(bundle.exported_at_ms)
        : Date.now(),
  };
}

function buildDefaultHouse(houseId, houseName, hostName, adminToken, inviteCode, nowMs) {
  // Exact field order matching crates/fch-core/src/house.rs for byte-compatible SHA-256.
  return {
    schema_version: 1,
    id: houseId,
    name: houseName,
    created_at_ms: nowMs,
    updated_at_ms: nowMs,
    relay_auth: randomHex(24),
    host_admin_token: adminToken,
    default_game: "pitch",
    saved_rules: {},
    seats: [
      {
        id: `seat_${randomHex(6)}`,
        name: hostName,
        role: "host",
        session_token: randomHex(16),
        device_generation: 1,
        active: true,
        joined_at_ms: nowMs,
      },
    ],
    invites: [
      {
        code: inviteCode,
        label: "Family invite",
        default_role: "player",
        require_host_admission: false,
        created_at_ms: nowMs,
        expires_at_ms: null,
        revoked: false,
        max_uses: null,
        uses: 0,
      },
    ],
    pending_admissions: [],
    history: [],
    active_game: null,
    recent_action_ids: [],
  };
}

// ---------------------------------------------------------------------------
// Stripe REST, Webhook HMAC-SHA256 & Offline-Verifiable License Receipts
// ---------------------------------------------------------------------------

function resolveStripeMode(env, requestedLive) {
  if (env?.STRIPE_LIVEMODE === "true" || env?.STRIPE_LIVEMODE === "1") return true;
  if (env?.STRIPE_LIVEMODE === "false" || env?.STRIPE_LIVEMODE === "0") return false;
  return requestedLive === true;
}

function stripeKeyMatchesMode(key, live) {
  if (typeof key !== "string" || !key) return false;
  return live
    ? key.startsWith("sk_live_") || key.startsWith("rk_live_")
    : key.startsWith("sk_test_") || key.startsWith("rk_test_");
}

function validateStripeObject(item, expectedObject, live) {
  return (
    item &&
    typeof item === "object" &&
    item.object === expectedObject &&
    item.livemode === live
  );
}

function validateHttpsUrl(raw, fallback) {
  const candidate = typeof raw === "string" && raw.trim() ? raw.trim() : fallback;
  try {
    const parsed = new URL(candidate);
    if (parsed.protocol !== "https:") return null;
    return parsed.toString();
  } catch {
    return null;
  }
}

async function stripeCall(env, live, path, form = null, idempotencyKey = null) {
  const key = env?.STRIPE_SECRET_KEY || "";
  if (!key) {
    return { ok: false, status: 503, error: "stripe_not_configured" };
  }
  if (!stripeKeyMatchesMode(key, live)) {
    return {
      ok: false,
      status: 400,
      error: "stripe_mode_mismatch",
      message: "Use the Stripe key for the selected mode. Test mode is the default.",
    };
  }

  const headers = { Authorization: `Bearer ${key}` };
  let method = "GET";
  let body;
  if (form !== null) {
    method = "POST";
    headers["Content-Type"] = "application/x-www-form-urlencoded";
    const params = new URLSearchParams();
    for (const [k, v] of Object.entries(form)) {
      if (v !== undefined && v !== null) params.append(k, String(v));
    }
    body = params.toString();
  }
  if (idempotencyKey) {
    headers["Idempotency-Key"] = idempotencyKey;
  }

  const fetcher = getFetcher(env);
  let res;
  try {
    res = await fetcher(`https://api.stripe.com/v1/${path}`, {
      method,
      headers,
      body,
    });
  } catch {
    return { ok: false, status: 502, error: "stripe_network_error" };
  }

  let data = null;
  try {
    data = await res.json();
  } catch {
    data = null;
  }

  if (!res.ok) {
    return {
      ok: false,
      status: 502,
      error: "stripe_api_error",
      stripe_status: res.status,
      request_id: res.headers?.get?.("Request-Id") || null,
    };
  }

  return { ok: true, data };
}

export async function verifyStripeSignature(
  rawBody,
  signatureHeader,
  webhookSecret,
  nowSec = Math.floor(Date.now() / 1000),
  toleranceSec = STRIPE_WEBHOOK_TOLERANCE_SEC,
) {
  if (
    typeof rawBody !== "string" ||
    typeof signatureHeader !== "string" ||
    typeof webhookSecret !== "string" ||
    !webhookSecret
  ) {
    return { valid: false, reason: "missing_signature_params" };
  }

  let timestamp = null;
  const v1Sigs = [];
  for (const part of signatureHeader.split(",")) {
    const eqIdx = part.indexOf("=");
    if (eqIdx <= 0) continue;
    const k = part.slice(0, eqIdx).trim();
    const v = part.slice(eqIdx + 1).trim();
    if (k === "t" && /^\d+$/.test(v)) {
      timestamp = Number(v);
    } else if (k === "v1" && /^[0-9a-f]{64}$/i.test(v)) {
      v1Sigs.push(v.toLowerCase());
    }
  }

  if (timestamp === null || v1Sigs.length === 0) {
    return { valid: false, reason: "malformed_signature_header" };
  }

  if (Math.abs(nowSec - timestamp) > toleranceSec) {
    return { valid: false, reason: "timestamp_out_of_tolerance" };
  }

  const expected = await hmacSha256Hex(webhookSecret, `${timestamp}.${rawBody}`);
  for (const candidate of v1Sigs) {
    if (constantTimeEqual(expected, candidate)) {
      return { valid: true, timestamp };
    }
  }

  return { valid: false, reason: "signature_mismatch" };
}

export async function signLicenseReceipt(payload, secret) {
  const canonical = JSON.stringify(payload);
  if (typeof secret === "string" && secret.trim().startsWith("{")) {
    const jwk = JSON.parse(secret);
    const key = await crypto.subtle.importKey(
      "jwk",
      jwk,
      { name: "ECDSA", namedCurve: "P-256" },
      false,
      ["sign"],
    );
    const sig = await crypto.subtle.sign(
      { name: "ECDSA", hash: "SHA-256" },
      key,
      textEncoder.encode(canonical),
    );
    return {
      alg: "ES256",
      payload,
      signature: bytesToHex(new Uint8Array(sig)),
    };
  }

  const signature = await hmacSha256Hex(secret, canonical);
  return {
    alg: "HS256",
    payload,
    signature,
  };
}

export async function verifyLicenseReceipt(receipt, secretOrPublicJwk) {
  if (
    !receipt ||
    typeof receipt !== "object" ||
    !receipt.payload ||
    typeof receipt.payload !== "object" ||
    typeof receipt.signature !== "string"
  ) {
    return false;
  }
  const canonical = JSON.stringify(receipt.payload);

  if (receipt.alg === "ES256") {
    const sigBytes = hexToBytes(receipt.signature);
    if (!sigBytes) return false;
    const jwk =
      typeof secretOrPublicJwk === "string"
        ? JSON.parse(secretOrPublicJwk)
        : secretOrPublicJwk;
    const pubJwk = { kty: jwk.kty, crv: jwk.crv, x: jwk.x, y: jwk.y };
    const key = await crypto.subtle.importKey(
      "jwk",
      pubJwk,
      { name: "ECDSA", namedCurve: "P-256" },
      false,
      ["verify"],
    );
    return crypto.subtle.verify(
      { name: "ECDSA", hash: "SHA-256" },
      key,
      sigBytes,
      textEncoder.encode(canonical),
    );
  }

  if (receipt.alg === "HS256" && typeof secretOrPublicJwk === "string") {
    const expected = await hmacSha256Hex(secretOrPublicJwk, canonical);
    return constantTimeEqual(expected, receipt.signature.toLowerCase());
  }

  return false;
}

// ---------------------------------------------------------------------------
// Endpoint handlers (Probe, ICE, Managed Create, Stripe Commerce)
// ---------------------------------------------------------------------------

async function handleProbe(request, env) {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }

  const parsed = await readJsonBody(request, MAX_PROBE_BODY_BYTES);
  if (parsed.error) {
    return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
  }
  const body = parsed.data;

  // Strict anti-SSRF: never accept caller-supplied host/ip/url/target fields.
  for (const key of Object.keys(body)) {
    if (FORBIDDEN_PROBE_FIELDS.has(key.toLowerCase())) {
      return jsonResponse({ ok: false, error: "arbitrary_target_forbidden" }, 400);
    }
  }

  const port = body.port;
  if (!Number.isInteger(port) || port < 443 || port > 65535) {
    return jsonResponse({ ok: false, error: "invalid_port" }, 400);
  }

  const nonce = body.nonce;
  if (typeof nonce !== "string" || !NONCE_RE.test(nonce)) {
    return jsonResponse({ ok: false, error: "invalid_nonce" }, 400);
  }

  const rawIp = request.headers.get("CF-Connecting-IP");
  const observedIp = rawIp ? rawIp.trim() : "";
  if (!observedIp) {
    return jsonResponse(
      {
        reachable: false,
        observed_ip: null,
        port,
        latency_ms: 0,
        reason: "missing_client_ip",
      },
      400,
    );
  }

  const ipCheck = isPublicIpAddress(observedIp);
  if (!ipCheck.valid) {
    return jsonResponse(
      {
        reachable: false,
        observed_ip: observedIp,
        port,
        latency_ms: 0,
        reason: "invalid_client_ip",
      },
      400,
    );
  }
  if (!ipCheck.public) {
    return jsonResponse(
      {
        reachable: false,
        observed_ip: observedIp,
        port,
        latency_ms: 0,
        reason: "non_public_ip",
      },
      400,
    );
  }

  const hostPart = ipCheck.family === 6 ? `[${observedIp}]` : observedIp;
  const probeUrl = `https://${hostPart}:${port}/.well-known/fch-probe/${nonce}`;
  const fetcher = getFetcher(env);

  const startMs = Date.now();
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), PROBE_TIMEOUT_MS);

  try {
    const res = await fetcher(probeUrl, {
      method: "GET",
      redirect: "manual",
      signal: controller.signal,
      headers: {
        Accept: "application/json",
        "User-Agent": "fch-relay-probe/1",
      },
    });
    const latencyMs = Math.max(0, Math.round(Date.now() - startMs));

    if (res.status >= 300 && res.status < 400) {
      return jsonResponse({
        reachable: false,
        observed_ip: observedIp,
        port,
        latency_ms: latencyMs,
        reason: "redirect_rejected",
      });
    }

    if (res.status !== 200) {
      return jsonResponse({
        reachable: false,
        observed_ip: observedIp,
        port,
        latency_ms: latencyMs,
        reason: `http_${res.status}`,
      });
    }

    const buf = await res.arrayBuffer();
    if (buf.byteLength > MAX_PROBE_RESPONSE_BYTES) {
      return jsonResponse({
        reachable: false,
        observed_ip: observedIp,
        port,
        latency_ms: latencyMs,
        reason: "response_too_large",
      });
    }

    let payload;
    try {
      payload = JSON.parse(textDecoder.decode(buf));
    } catch {
      return jsonResponse({
        reachable: false,
        observed_ip: observedIp,
        port,
        latency_ms: latencyMs,
        reason: "invalid_json",
      });
    }

    if (!payload || typeof payload !== "object") {
      return jsonResponse({
        reachable: false,
        observed_ip: observedIp,
        port,
        latency_ms: latencyMs,
        reason: "invalid_json",
      });
    }

    if (payload.service !== "family-card-house") {
      return jsonResponse({
        reachable: false,
        observed_ip: observedIp,
        port,
        latency_ms: latencyMs,
        reason: "service_mismatch",
      });
    }

    if (typeof payload.nonce !== "string" || !constantTimeEqual(payload.nonce, nonce)) {
      return jsonResponse({
        reachable: false,
        observed_ip: observedIp,
        port,
        latency_ms: latencyMs,
        reason: "nonce_mismatch",
      });
    }

    return jsonResponse({
      reachable: true,
      observed_ip: observedIp,
      port,
      latency_ms: latencyMs,
      reason: "ok",
    });
  } catch (err) {
    const latencyMs = Math.max(0, Math.round(Date.now() - startMs));
    const isTimeout = err && err.name === "AbortError";
    return jsonResponse({
      reachable: false,
      observed_ip: observedIp,
      port,
      latency_ms: latencyMs,
      reason: isTimeout ? "timeout" : "connection_failed",
    });
  } finally {
    clearTimeout(timer);
  }
}

async function handleIce(request, env) {
  if (request.method !== "GET" && request.method !== "HEAD") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  if (request.method === "HEAD") {
    return emptyResponse(200);
  }

  const iceServers = DEFAULT_STUN_SERVERS.map((s) => ({ ...s }));
  const turnTokenId = env?.CF_TURN_TOKEN_ID || "";
  const turnApiToken = env?.CF_TURN_API_TOKEN || "";
  let turnEnabled = false;

  if (turnTokenId && turnApiToken) {
    const fetcher = getFetcher(env);
    try {
      const turnUrl = `https://rtc.live.cloudflare.com/v1/turn/keys/${encodeURIComponent(turnTokenId)}/credentials/generate-ice-servers`;
      const res = await fetcher(turnUrl, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${turnApiToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ ttl: TURN_TTL_SECONDS }),
      });
      if (res.ok) {
        const data = await res.json();
        if (Array.isArray(data?.iceServers)) {
          for (const entry of data.iceServers) {
            if (entry && typeof entry === "object") iceServers.push(entry);
          }
          turnEnabled = data.iceServers.length > 0;
        } else if (data?.iceServers && typeof data.iceServers === "object") {
          iceServers.push(data.iceServers);
          turnEnabled = true;
        }
      }
    } catch {
      // Fall back cleanly to free STUN servers when TURN API is unreachable.
    }
  }

  return jsonResponse({
    ok: true,
    iceServers,
    ttl: TURN_TTL_SECONDS,
    turn_enabled: turnEnabled,
  });
}

async function authorizeManagedProvision(request, body, env) {
  const provisionSecret = env?.PROVISION_SECRET || env?.MANAGED_PROVISION_SECRET || "";
  const signingSecret = env?.LICENSE_SIGNING_SECRET || "";
  const stripeKey = env?.STRIPE_SECRET_KEY || "";

  if (!provisionSecret && !signingSecret && !stripeKey) {
    return { ok: false, status: 503, error: "provisioning_not_configured" };
  }

  const bearer = extractBearerToken(request);
  if (provisionSecret && bearer && constantTimeEqual(bearer, provisionSecret)) {
    return { ok: true, method: "provision_secret", stripeCustomerId: null, stripeSubscriptionId: null };
  }

  if (signingSecret && body.entitlement) {
    const valid = await verifyLicenseReceipt(body.entitlement, signingSecret);
    if (valid && body.entitlement.payload?.plan === "managed_monthly") {
      return {
        ok: true,
        method: "entitlement_receipt",
        stripeCustomerId: body.entitlement.payload.stripe_customer_id || null,
        stripeSubscriptionId: body.entitlement.payload.stripe_subscription_id || null,
      };
    }
    return { ok: false, status: 403, error: "invalid_entitlement" };
  }

  if (stripeKey && typeof body.stripe_session_id === "string") {
    if (!STRIPE_SESSION_ID_RE.test(body.stripe_session_id)) {
      return { ok: false, status: 400, error: "invalid_stripe_session_id" };
    }
    const live = resolveStripeMode(env, body.live);
    const res = await stripeCall(env, live, `checkout/sessions/${body.stripe_session_id}`);
    if (!res.ok) {
      return { ok: false, status: res.status, error: res.error };
    }
    const session = res.data;
    if (
      !validateStripeObject(session, "checkout.session", live) ||
      session.mode !== "subscription" ||
      session.status !== "complete" ||
      session.payment_status !== "paid"
    ) {
      return { ok: false, status: 403, error: "stripe_entitlement_not_paid" };
    }
    return {
      ok: true,
      method: "stripe_session",
      stripeCustomerId: session.customer || null,
      stripeSubscriptionId: session.subscription || null,
    };
  }

  return { ok: false, status: 401, error: "unauthorized" };
}

async function provisionManagedHouse(env, origin, opts) {
  const houseId = opts.houseId;
  const houseName = sanitizeLabel(
    opts.name || opts.bundle?.house?.name,
    "Family Card House",
    64,
  );
  const hostName = sanitizeLabel(opts.hostName, "Host", 32);
  const adminToken = opts.adminToken || randomHex(24);
  const adminTokenHash = await sha256Hex(adminToken);
  const inviteCode = randomHex(10);
  const nowMs = Date.now();

  let bundlePayload;
  if (opts.bundle) {
    const check = await validateBundle(opts.bundle);
    if (!check.ok) {
      return { ok: false, status: 400, error: check.error };
    }
    bundlePayload = {
      format: BUNDLE_FORMAT_V1,
      sha256: check.sha256,
      houseJson: check.houseJson,
      exportedAtMs: check.exportedAtMs,
    };
  } else {
    const house = buildDefaultHouse(houseId, houseName, hostName, adminToken, inviteCode, nowMs);
    const houseJson = JSON.stringify(house);
    const sha256 = await sha256Hex(houseJson);
    bundlePayload = {
      format: BUNDLE_FORMAT_V1,
      sha256,
      houseJson,
      exportedAtMs: nowMs,
    };
  }

  const doId = env.MANAGED_HOUSE.idFromName(houseId);
  const stub = env.MANAGED_HOUSE.get(doId);
  const initRes = await stub.fetch(
    new Request("https://internal.fch/internal/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        house_id: houseId,
        name: houseName,
        admin_token_hash: adminTokenHash,
        invite_code: inviteCode,
        stripe_customer_id: opts.stripeCustomerId || null,
        stripe_subscription_id: opts.stripeSubscriptionId || null,
        idempotent: Boolean(opts.idempotent),
        bundle: bundlePayload,
      }),
    }),
  );

  const initData = await initRes.json();
  if (!initRes.ok) {
    return { ok: false, status: initRes.status, error: initData.error || "provision_failed" };
  }

  const wsOrigin = origin.replace(/^http/i, "ws");
  return {
    ok: true,
    status: initData.already_existed ? 200 : 201,
    data: {
      ok: true,
      house_id: houseId,
      name: initData.name || houseName,
      already_existed: Boolean(initData.already_existed),
      ...(initData.already_existed
        ? {}
        : {
            admin_token: adminToken,
            invite_code: inviteCode,
            invite_link: `${origin}/v1/managed/${houseId}/ws?invite=${inviteCode}`,
          }),
      ws_url: `${wsOrigin}/v1/managed/${houseId}/ws`,
      bundle_url: `${origin}/v1/managed/${houseId}/bundle`,
    },
  };
}

async function handleManagedCreate(request, url, env) {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }

  const parsed = await readJsonBody(request, MAX_BUNDLE_BYTES);
  if (parsed.error) {
    return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
  }
  const body = parsed.data;

  const auth = await authorizeManagedProvision(request, body, env);
  if (!auth.ok) {
    return jsonResponse({ ok: false, error: auth.error }, auth.status);
  }

  const houseId =
    typeof body.house_id === "string" && body.house_id.trim()
      ? body.house_id.trim()
      : `fch_${randomHex(12)}`;

  if (!HOUSE_ID_RE.test(houseId)) {
    return jsonResponse({ ok: false, error: "invalid_house_id" }, 400);
  }

  const result = await provisionManagedHouse(env, url.origin, {
    houseId,
    name: body.name,
    hostName: body.host_name,
    bundle: body.bundle || null,
    stripeCustomerId: body.stripe_customer_id || auth.stripeCustomerId,
    stripeSubscriptionId: body.stripe_subscription_id || auth.stripeSubscriptionId,
    idempotent: false,
  });

  if (!result.ok) {
    return jsonResponse({ ok: false, error: result.error }, result.status);
  }

  return jsonResponse(result.data, result.status);
}

async function handleCheckout(request, env) {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  if (!env?.STRIPE_SECRET_KEY) {
    return jsonResponse({ ok: false, error: "stripe_not_configured" }, 503);
  }

  const parsed = await readJsonBody(request, 16 * 1024);
  if (parsed.error) {
    return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
  }
  const body = parsed.data;

  const plan = body.plan;
  if (plan !== "desktop_once" && plan !== "managed_monthly") {
    return jsonResponse({ ok: false, error: "invalid_plan" }, 400);
  }

  const live = resolveStripeMode(env, body.live);
  if (!stripeKeyMatchesMode(env.STRIPE_SECRET_KEY, live)) {
    return jsonResponse(
      {
        ok: false,
        error: "stripe_mode_mismatch",
        message: "Use the Stripe key for the selected mode. Test mode is the default.",
      },
      400,
    );
  }

  const defaultReturn = env.CHECKOUT_RETURN_URL || DEFAULT_RETURN_URL;
  const successUrl = validateHttpsUrl(body.success_url, defaultReturn);
  const cancelUrl = validateHttpsUrl(body.cancel_url, defaultReturn);
  if (!successUrl || !cancelUrl) {
    return jsonResponse({ ok: false, error: "invalid_return_url" }, 400);
  }

  const houseId =
    typeof body.house_id === "string" && body.house_id.trim()
      ? body.house_id.trim()
      : `fch_${randomHex(12)}`;
  if (!HOUSE_ID_RE.test(houseId)) {
    return jsonResponse({ ok: false, error: "invalid_house_id" }, 400);
  }

  const houseName = sanitizeLabel(body.house_name, "Family Card House", 64);
  const idempotencyKey =
    typeof body.idempotency_key === "string" && body.idempotency_key.trim()
      ? body.idempotency_key.trim().slice(0, 128)
      : `fch_chk_${randomHex(16)}`;

  const isSubscription = plan === "managed_monthly";
  const expectedMode = isSubscription ? "subscription" : "payment";
  const form = {
    mode: expectedMode,
    client_reference_id: houseId,
    "metadata[fch_plan]": plan,
    "metadata[fch_house_id]": houseId,
    "metadata[fch_house_name]": houseName,
    "line_items[0][quantity]": 1,
    "line_items[0][price_data][currency]": "usd",
    "line_items[0][price_data][unit_amount]": 2000,
    "line_items[0][price_data][product_data][name]": isSubscription
      ? "Family Card House · Managed House"
      : "Family Card House · Desktop (once)",
    success_url: successUrl,
    cancel_url: cancelUrl,
  };

  if (isSubscription) {
    form["line_items[0][price_data][recurring][interval]"] = "month";
    form["subscription_data[metadata][fch_plan]"] = plan;
    form["subscription_data[metadata][fch_house_id]"] = houseId;
    form["subscription_data[metadata][fch_house_name]"] = houseName;
  } else {
    form["payment_intent_data[metadata][fch_plan]"] = plan;
    form["payment_intent_data[metadata][fch_house_id]"] = houseId;
  }

  if (typeof body.customer_email === "string" && body.customer_email.trim()) {
    form.customer_email = body.customer_email.trim().slice(0, 254);
  }

  const res = await stripeCall(env, live, "checkout/sessions", form, idempotencyKey);
  if (!res.ok) {
    return jsonResponse(
      { ok: false, error: res.error, ...(res.message ? { message: res.message } : {}) },
      res.status,
    );
  }

  const session = res.data;
  if (
    !validateStripeObject(session, "checkout.session", live) ||
    session.mode !== expectedMode ||
    !STRIPE_SESSION_ID_RE.test(session.id || "") ||
    typeof session.url !== "string" ||
    !session.url.startsWith("https://checkout.stripe.com/")
  ) {
    return jsonResponse({ ok: false, error: "unexpected_stripe_checkout" }, 502);
  }

  return jsonResponse({
    ok: true,
    plan,
    session_id: session.id,
    url: session.url,
    house_id: houseId,
    amount_cents: 2000,
    currency: "usd",
    livemode: live,
    idempotency_key: idempotencyKey,
  });
}

async function handlePortal(request, env) {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  if (!env?.STRIPE_SECRET_KEY) {
    return jsonResponse({ ok: false, error: "stripe_not_configured" }, 503);
  }

  const parsed = await readJsonBody(request, 8 * 1024);
  if (parsed.error) {
    return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
  }
  const body = parsed.data;

  const customer = typeof body.customer === "string" ? body.customer.trim() : "";
  if (!STRIPE_CUSTOMER_ID_RE.test(customer)) {
    return jsonResponse({ ok: false, error: "invalid_customer" }, 400);
  }

  const live = resolveStripeMode(env, body.live);
  if (!stripeKeyMatchesMode(env.STRIPE_SECRET_KEY, live)) {
    return jsonResponse(
      {
        ok: false,
        error: "stripe_mode_mismatch",
        message: "Use the Stripe key for the selected mode. Test mode is the default.",
      },
      400,
    );
  }

  const defaultReturn = env.CHECKOUT_RETURN_URL || DEFAULT_RETURN_URL;
  const returnUrl = validateHttpsUrl(body.return_url, defaultReturn);
  if (!returnUrl) {
    return jsonResponse({ ok: false, error: "invalid_return_url" }, 400);
  }

  const idempotencyKey =
    typeof body.idempotency_key === "string" && body.idempotency_key.trim()
      ? body.idempotency_key.trim().slice(0, 128)
      : `fch_prt_${randomHex(16)}`;

  const res = await stripeCall(
    env,
    live,
    "billing_portal/sessions",
    { customer, return_url: returnUrl },
    idempotencyKey,
  );
  if (!res.ok) {
    return jsonResponse(
      { ok: false, error: res.error, ...(res.message ? { message: res.message } : {}) },
      res.status,
    );
  }

  const portal = res.data;
  if (
    !validateStripeObject(portal, "billing_portal.session", live) ||
    portal.customer !== customer ||
    typeof portal.url !== "string" ||
    !portal.url.startsWith("https://billing.stripe.com/")
  ) {
    return jsonResponse({ ok: false, error: "unexpected_stripe_portal" }, 502);
  }

  return jsonResponse({
    ok: true,
    url: portal.url,
    customer,
    livemode: live,
  });
}

async function handleStripeWebhook(request, url, env) {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }

  if (!env?.STRIPE_WEBHOOK_SECRET) {
    return jsonResponse(
      {
        ok: false,
        error: env?.STRIPE_SECRET_KEY
          ? "stripe_webhook_not_configured"
          : "stripe_not_configured",
      },
      503,
    );
  }

  const read = await readBoundedText(request, 512 * 1024);
  if (read.error) {
    return jsonResponse({ ok: false, error: read.error }, 413);
  }
  const rawBody = read.text;

  const sigHeader = request.headers.get("Stripe-Signature");
  const verified = await verifyStripeSignature(
    rawBody,
    sigHeader,
    env.STRIPE_WEBHOOK_SECRET,
    getNowSec(env),
  );
  if (!verified.valid) {
    return jsonResponse(
      { ok: false, error: "invalid_stripe_signature", reason: verified.reason },
      400,
    );
  }

  let event;
  try {
    event = JSON.parse(rawBody);
  } catch {
    return jsonResponse({ ok: false, error: "invalid_json" }, 400);
  }

  if (!event || typeof event !== "object" || typeof event.type !== "string") {
    return jsonResponse({ ok: false, error: "invalid_stripe_event" }, 400);
  }

  if (env.STRIPE_SECRET_KEY) {
    const keyIsLive = stripeKeyMatchesMode(env.STRIPE_SECRET_KEY, true);
    const keyIsTest = stripeKeyMatchesMode(env.STRIPE_SECRET_KEY, false);
    if ((keyIsLive && event.livemode === false) || (keyIsTest && event.livemode === true)) {
      return jsonResponse({ ok: false, error: "stripe_mode_mismatch" }, 400);
    }
  } else if (env.STRIPE_LIVEMODE === "true" && event.livemode === false) {
    return jsonResponse({ ok: false, error: "stripe_mode_mismatch" }, 400);
  } else if (env.STRIPE_LIVEMODE === "false" && event.livemode === true) {
    return jsonResponse({ ok: false, error: "stripe_mode_mismatch" }, 400);
  }

  if (event.type === "checkout.session.completed") {
    const session = event.data?.object;
    if (!session || typeof session !== "object") {
      return jsonResponse({ ok: false, error: "missing_session_object" }, 400);
    }

    if (session.payment_status !== "paid") {
      return jsonResponse({
        ok: true,
        received: true,
        event_type: event.type,
        action: "awaiting_payment",
      });
    }

    const plan =
      session.metadata?.fch_plan ||
      (session.mode === "subscription" ? "managed_monthly" : "desktop_once");

    if (plan === "desktop_once") {
      const sessionHash = await sha256Hex(String(session.id || randomHex(12)));
      const receiptPayload = {
        version: 1,
        product: "family-card-house-desktop",
        plan: "desktop_once",
        license_id: `fch_lic_${sessionHash.slice(0, 24)}`,
        checkout_session_id: session.id || null,
        house_id: session.metadata?.fch_house_id || session.client_reference_id || null,
        customer_email: session.customer_details?.email || session.customer_email || null,
        amount_cents: typeof session.amount_total === "number" ? session.amount_total : 2000,
        currency: session.currency || "usd",
        livemode: Boolean(session.livemode),
        issued_at_ms: Date.now(),
      };

      let licenseReceipt;
      if (env.LICENSE_SIGNING_SECRET) {
        const signed = await signLicenseReceipt(receiptPayload, env.LICENSE_SIGNING_SECRET);
        licenseReceipt = { signed: true, ...signed };
      } else {
        licenseReceipt = { signed: false, alg: null, payload: receiptPayload, signature: null };
      }

      return jsonResponse({
        ok: true,
        received: true,
        event_type: event.type,
        plan: "desktop_once",
        license_receipt: licenseReceipt,
      });
    }

    if (plan === "managed_monthly") {
      const candidateId = session.metadata?.fch_house_id || session.client_reference_id || "";
      const houseId = HOUSE_ID_RE.test(candidateId)
        ? candidateId
        : `fch_${(await sha256Hex(String(session.id || randomHex(12)))).slice(0, 24)}`;

      const provisioned = await provisionManagedHouse(env, url.origin, {
        houseId,
        name: session.metadata?.fch_house_name || "Family Card House",
        hostName: session.customer_details?.name || "Host",
        stripeCustomerId: session.customer || null,
        stripeSubscriptionId: session.subscription || null,
        idempotent: true,
      });

      if (!provisioned.ok) {
        return jsonResponse({ ok: false, error: provisioned.error }, provisioned.status);
      }

      return jsonResponse({
        ok: true,
        received: true,
        event_type: event.type,
        plan: "managed_monthly",
        provisioned: provisioned.data,
      });
    }
  }

  if (
    event.type === "customer.subscription.updated" ||
    event.type === "customer.subscription.deleted"
  ) {
    const sub = event.data?.object;
    const houseId = sub?.metadata?.fch_house_id;
    if (typeof houseId === "string" && HOUSE_ID_RE.test(houseId) && env.MANAGED_HOUSE) {
      let status = sub.status || "active";
      if (event.type === "customer.subscription.deleted") {
        status = "canceled";
      } else if (status === "active" && (sub.cancel_at_period_end || sub.cancel_at)) {
        status = "ending";
      }
      const stub = env.MANAGED_HOUSE.get(env.MANAGED_HOUSE.idFromName(houseId));
      await stub.fetch(
        new Request("https://internal.fch/internal/subscription-status", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            status,
            stripe_customer_id: sub.customer || null,
            stripe_subscription_id: sub.id || null,
          }),
        }),
      );
      return jsonResponse({
        ok: true,
        received: true,
        event_type: event.type,
        house_id: houseId,
        status,
      });
    }
  }

  return jsonResponse({
    ok: true,
    received: true,
    event_type: event.type,
    ignored: true,
  });
}

// ---------------------------------------------------------------------------
// Android closed beta tester request queue (stored in singleton DO SQLite)
// ---------------------------------------------------------------------------

function normalizeBetaEmail(raw) {
  if (typeof raw !== "string") return null;
  const email = raw.trim().toLowerCase();
  if (email.length < 5 || email.length > MAX_BETA_EMAIL_LEN) return null;
  if (!BETA_EMAIL_RE.test(email)) return null;
  return email;
}

function verifyBetaAdminAuth(request, env) {
  const expected =
    env?.BETA_ADMIN_SECRET || env?.PROVISION_SECRET || env?.LICENSE_SIGNING_SECRET || "";
  if (!expected) {
    return { ok: false, status: 503, error: "admin_not_configured" };
  }
  const token = extractBearerToken(request);
  if (!token) {
    return { ok: false, status: 401, error: "missing_auth" };
  }
  if (!constantTimeEqual(token, expected)) {
    return { ok: false, status: 403, error: "forbidden" };
  }
  return { ok: true };
}

function getAndroidBetaStub(env) {
  if (!env?.MANAGED_HOUSE) return null;
  return env.MANAGED_HOUSE.get(env.MANAGED_HOUSE.idFromName(ANDROID_BETA_DO_KEY));
}

async function handleAndroidBetaRequest(request, env) {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  const stub = getAndroidBetaStub(env);
  if (!stub) {
    return jsonResponse({ ok: false, error: "storage_unavailable" }, 503);
  }
  const raw = await request.text();
  if (textEncoder.encode(raw).length > MAX_BETA_BODY_BYTES) {
    return jsonResponse({ ok: false, error: "payload_too_large" }, 413);
  }
  let body;
  try {
    body = JSON.parse(raw);
  } catch {
    return jsonResponse({ ok: false, error: "invalid_json" }, 400);
  }
  const email = normalizeBetaEmail(body?.email);
  if (!email) {
    return jsonResponse({ ok: false, error: "invalid_email" }, 400);
  }
  const res = await stub.fetch(
    new Request("https://internal.fch/internal/android-beta/request", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email }),
    }),
  );
  const data = await res.json();
  if (res.ok && !data.already_requested && env?.BETA_NOTIFY_WEBHOOK_URL) {
    try {
      const fetcher = getFetcher(env);
      await fetcher(env.BETA_NOTIFY_WEBHOOK_URL, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ event: "android_beta_request", email }),
      });
    } catch {
      // Request is durably stored even if optional webhook fails.
    }
  }
  return jsonResponse(data, res.status);
}

async function handleAndroidBetaList(request, url, env) {
  if (request.method !== "GET") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  const auth = verifyBetaAdminAuth(request, env);
  if (!auth.ok) {
    return jsonResponse({ ok: false, error: auth.error }, auth.status);
  }
  const stub = getAndroidBetaStub(env);
  if (!stub) {
    return jsonResponse({ ok: false, error: "storage_unavailable" }, 503);
  }
  const statusFilter = url.searchParams.get("status") || "pending";
  return stub.fetch(
    new Request(
      `https://internal.fch/internal/android-beta/requests?status=${encodeURIComponent(statusFilter)}`,
      { method: "GET" },
    ),
  );
}

async function handleAndroidBetaMarkAdded(request, env) {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  const auth = verifyBetaAdminAuth(request, env);
  if (!auth.ok) {
    return jsonResponse({ ok: false, error: auth.error }, auth.status);
  }
  const stub = getAndroidBetaStub(env);
  if (!stub) {
    return jsonResponse({ ok: false, error: "storage_unavailable" }, 503);
  }
  let body;
  try {
    body = await request.json();
  } catch {
    return jsonResponse({ ok: false, error: "invalid_json" }, 400);
  }
  const rawList = Array.isArray(body?.emails)
    ? body.emails
    : typeof body?.email === "string"
      ? [body.email]
      : [];
  const emails = rawList.map(normalizeBetaEmail).filter(Boolean);
  if (emails.length === 0) {
    return jsonResponse({ ok: false, error: "invalid_email" }, 400);
  }
  return stub.fetch(
    new Request("https://internal.fch/internal/android-beta/mark-added", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ emails }),
    }),
  );
}

// ---------------------------------------------------------------------------
// Worker fetch router
// ---------------------------------------------------------------------------

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    // Universal Links (iOS) & App Links (Android) across relay.familycardhouse.com and *.familycardhouse.com
    if (url.pathname === "/.well-known/apple-app-site-association") {
      return jsonResponse({
        applinks: {
          apps: [],
          details: [
            {
              appIDs: ["T5WDQ2QJCS.com.familycardhouse.ios"],
              components: [
                { "/": "/join/*" },
                { "/": "/h/*" },
              ],
            },
          ],
        },
      });
    }

    if (url.pathname === "/.well-known/assetlinks.json") {
      return jsonResponse([
        {
          relation: ["delegate_permission/common.handle_all_urls"],
          target: {
            namespace: "android_app",
            package_name: "com.familycardhouse.android",
            sha256_cert_fingerprints: [
              "D1:98:B3:45:EF:9B:32:91:76:85:76:09:B8:00:1F:D4:B5:DB:5C:03:3D:0B:81:82:C0:2A:9A:36:B3:28:02:7D",
            ],
          },
        },
      ]);
    }

    const hostLower = url.hostname.toLowerCase();

    // Always-on zero-account Live Demo Table at https://demo.familycardhouse.com/ (and /join/*)
    // plus fallback route /v1/demo on the workers.dev endpoint.
    const isDemoHost = hostLower === "demo.familycardhouse.com";
    const isDemoApiPath = url.pathname === "/v1/demo" || url.pathname.startsWith("/v1/demo/");
    if (isDemoHost && (url.pathname === "/status" || url.pathname === "/api/status")) {
      if (request.method !== "GET" && request.method !== "HEAD") {
        return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
      }
      if (request.method === "HEAD") {
        return emptyResponse(200);
      }
      return jsonResponse({ online: true, demo: true }, 200);
    }
    if ((isDemoHost && !url.pathname.startsWith("/v1/")) || isDemoApiPath) {
      if (request.method !== "GET" && request.method !== "HEAD") {
        return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
      }
      return new Response(request.method === "HEAD" ? null : renderLiveDemoHtml(), {
        status: 200,
        headers: {
          "Content-Type": "text/html; charset=utf-8",
          "Cache-Control": "no-store",
        },
      });
    }

    // Direct zero-redirect signed release mirror for Microsoft Store Win32 & direct links:
    // https://downloads.familycardhouse.com/v0.2.0/FamilyCardHouse-windows-setup.exe
    if (hostLower === "downloads.familycardhouse.com") {
      if (request.method !== "GET" && request.method !== "HEAD") {
        return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
      }
      const dlMatch = url.pathname.match(
        /^\/(v[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?)\/((?:FamilyCardHouse|family-card-house)-[A-Za-z0-9._-]+|latest\.json|SHA256SUMS\.txt)$/,
      );
      if (!dlMatch) {
        return jsonResponse({ ok: false, error: "not_found" }, 404);
      }
      const [, tag, filename] = dlMatch;
      const upstreamUrl = `https://github.com/derekbreden/familycardhouse/releases/download/${tag}/${filename}`;
      const fetcher = getFetcher(env);
      const upstreamHeaders = new Headers({ "User-Agent": "FamilyCardHouse-ReleaseMirror/0.2" });
      const range = request.headers.get("Range");
      if (range) upstreamHeaders.set("Range", range);
      const upstream = await fetcher(upstreamUrl, {
        method: request.method,
        headers: upstreamHeaders,
        redirect: "follow",
      });
      if (!upstream.ok && upstream.status !== 206) {
        return jsonResponse({ ok: false, error: "asset_not_found" }, upstream.status === 404 ? 404 : 502);
      }
      const outHeaders = new Headers();
      outHeaders.set(
        "Content-Type",
        filename.endsWith(".json")
          ? "application/json; charset=utf-8"
          : filename.endsWith(".txt")
            ? "text/plain; charset=utf-8"
            : "application/octet-stream",
      );
      for (const h of ["content-length", "content-range", "accept-ranges", "etag", "last-modified"]) {
        const v = upstream.headers.get(h);
        if (v) outHeaders.set(h, v);
      }
      outHeaders.set("Content-Disposition", `attachment; filename="${filename}"`);
      outHeaders.set("Cache-Control", "public, max-age=86400");
      return new Response(request.method === "HEAD" ? null : upstream.body, {
        status: upstream.status,
        headers: outHeaders,
      });
    }

    // Wildcard house subdomain routing: https://<house-label>.familycardhouse.com/...
    // Provides per-house browser origin isolation (localStorage, camera/mic permissions)
    // and clean human invite links while preserving all /v1/* relay API routes.
    const subMatch = hostLower.match(/^([a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)\.familycardhouse\.com$/);
    const RESERVED_SUBS = new Set(["www", "relay", "api", "status", "mail", "docs", "cdn", "demo", "downloads"]);
    if (subMatch && !RESERVED_SUBS.has(subMatch[1]) && !url.pathname.startsWith("/v1/")) {
      const rawLabel = subMatch[1];
      const normalizedHouseId = rawLabel.startsWith("fch-")
        ? `fch_${rawLabel.slice(4)}`
        : rawLabel;
      if (HOUSE_ID_RE.test(normalizedHouseId)) {
        const roomId = env.RELAY_ROOM.idFromName(normalizedHouseId);
        const stub = env.RELAY_ROOM.get(roomId);
        if (url.pathname === "/status" || url.pathname === "/api/status") {
          if (request.method !== "GET" && request.method !== "HEAD") {
            return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
          }
          const rewritten = new URL(request.url);
          rewritten.pathname = "/internal/status";
          return stub.fetch(
            new Request(rewritten.toString(), {
              method: request.method,
              headers: new Headers(request.headers),
            }),
          );
        }
        if (url.pathname === "/ws") {
          const upgrade = request.headers.get("Upgrade");
          if (!upgrade || upgrade.toLowerCase() !== "websocket") {
            return jsonResponse({ ok: false, error: "upgrade_required" }, 426);
          }
          const rewritten = new URL(request.url);
          rewritten.pathname = `/v1/client/${normalizedHouseId}`;
          const fwdHeaders = new Headers(request.headers);
          fwdHeaders.set("X-FCH-Client-Path", "/ws");
          fwdHeaders.set("X-FCH-Client-Mode", "text");
          return stub.fetch(
            new Request(rewritten.toString(), {
              method: request.method,
              headers: fwdHeaders,
            }),
          );
        }
        const allowedApiMethods = GUEST_API_METHODS.get(url.pathname);
        if (allowedApiMethods) {
          if (!allowedApiMethods.has(request.method)) {
            return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
          }
          const rewritten = new URL(request.url);
          rewritten.pathname = `/internal/tunnel${url.pathname}`;
          const fwdHeaders = new Headers();
          for (const key of ALLOWED_TUNNEL_REQ_HEADERS) {
            const val = request.headers.get(key);
            if (val) fwdHeaders.set(key, val);
          }
          const init = {
            method: request.method,
            headers: fwdHeaders,
          };
          if (request.method !== "GET" && request.method !== "HEAD") {
            const bodyBuf = await request.arrayBuffer();
            if (bodyBuf.byteLength > MAX_HTTP_TUNNEL_REQ_BYTES) {
              return jsonResponse({ ok: false, error: "payload_too_large" }, 413);
            }
            init.body = bodyBuf;
          }
          return stub.fetch(new Request(rewritten.toString(), init));
        }
        if (STATIC_WEB_ASSETS.has(url.pathname)) {
          if (request.method !== "GET" && request.method !== "HEAD") {
            return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
          }
          const rewritten = new URL(request.url);
          rewritten.pathname = `/internal/tunnel${url.pathname}`;
          const fwdHeaders = new Headers();
          for (const key of ALLOWED_TUNNEL_REQ_HEADERS) {
            const val = request.headers.get(key);
            if (val) fwdHeaders.set(key, val);
          }
          return stub.fetch(
            new Request(rewritten.toString(), {
              method: request.method,
              headers: fwdHeaders,
            }),
          );
        }
        if (url.pathname === "/" || url.pathname.startsWith("/join/")) {
          if (request.method !== "GET" && request.method !== "HEAD") {
            return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
          }
          if (url.pathname === "/" || JOIN_PATH_RE.test(url.pathname)) {
            const tunnelUrl = new URL(request.url);
            tunnelUrl.pathname = `/internal/tunnel-if-supported${url.pathname}`;
            const fwdHeaders = new Headers();
            for (const key of ALLOWED_TUNNEL_REQ_HEADERS) {
              const val = request.headers.get(key);
              if (val) fwdHeaders.set(key, val);
            }
            const tunnelRes = await stub.fetch(
              new Request(tunnelUrl.toString(), {
                method: request.method,
                headers: fwdHeaders,
              }),
            );
            if (tunnelRes.status !== 204 && tunnelRes.status !== 503 && tunnelRes.status !== 504) {
              return tunnelRes;
            }
          }
          // Preview-crawler safe landing page: GET never seats a player or touches host state.
          // Neutral same-origin doorway with zero external purchase or pricing links.
          const statusRes = await stub.fetch(
            new Request(`https://${hostLower}/v1/status/${normalizedHouseId}`),
          );
          const statusData = await statusRes.json().catch(() => ({ online: false }));
          const online = Boolean(statusData.online);
          const safeHost = hostLower.replace(/[^a-z0-9.-]/g, "");
          const html = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Family Card House · Invitation</title><style>body{margin:0;min-height:100vh;display:grid;place-items:center;background:#0d493f;color:#f7f0e2;font:16px/1.5 -apple-system,BlinkMacSystemFont,sans-serif;padding:24px}.card{max-width:440px;width:100%;background:#f8f2e4;color:#102a24;border-radius:18px;padding:26px;border:2px solid #c99d4e;box-shadow:0 16px 40px #0005}h1{font:700 24px/1.2 Georgia,serif;margin:0 0 10px}p{margin:0 0 14px;color:#384b45}.pill{display:inline-block;padding:4px 10px;border-radius:999px;font-size:13px;font-weight:700;background:${online ? "#daf5e6;color:#12603b" : "#f5e8cc;color:#6e4b12"};margin-bottom:14px}button.btn{display:inline-block;padding:11px 18px;border:0;border-radius:10px;background:#0d493f;color:#f8f2e4;font:inherit;font-weight:700;cursor:pointer}</style></head><body><main class="card"><span class="pill">${online ? "House is open right now" : "Host laptop is currently offline"}</span><h1>Family Card House</h1><p>You’ve been invited to <strong>${safeHost}</strong>. No account is needed — guests join right in the browser or with the free iPhone or Android companion app.</p><p>${online ? "Your host’s table is open. Refresh if the card table does not finish loading in a moment." : "Ask your host to open Family Card House on their laptop, then tap Check Again below."}</p><button type="button" class="btn" onclick="location.reload()">Check Again</button></main></body></html>`;
          return new Response(request.method === "HEAD" ? null : html, {
            status: 200,
            headers: {
              "Content-Type": "text/html; charset=utf-8",
              "Cache-Control": "no-store",
            },
          });
        }
      }
    }

    if (url.pathname === "/v1/health") {
      if (request.method !== "GET" && request.method !== "HEAD") {
        return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
      }
      if (request.method === "HEAD") {
        return emptyResponse(200);
      }
      return jsonResponse({
        ok: true,
        service: SERVICE_NAME,
        version: SERVICE_VERSION,
        features: SERVICE_FEATURES,
      });
    }

    if (url.pathname === "/v1/probe") {
      return handleProbe(request, env);
    }

    if (url.pathname === "/v1/ice") {
      return handleIce(request, env);
    }

    if (url.pathname === "/v1/managed/create") {
      return handleManagedCreate(request, url, env);
    }

    if (url.pathname === "/v1/checkout") {
      return handleCheckout(request, env);
    }

    if (url.pathname === "/v1/portal") {
      return handlePortal(request, env);
    }

    if (url.pathname === "/v1/stripe/webhook") {
      return handleStripeWebhook(request, url, env);
    }

    if (url.pathname === "/v1/android-beta/request") {
      return handleAndroidBetaRequest(request, env);
    }

    if (url.pathname === "/v1/android-beta/requests") {
      return handleAndroidBetaList(request, url, env);
    }

    if (url.pathname === "/v1/android-beta/mark-added") {
      return handleAndroidBetaMarkAdded(request, env);
    }

    // Blind relay status: GET|HEAD /v1/status/:house_id
    const statusMatch = url.pathname.match(/^\/v1\/status\/([^/]+)$/);
    if (statusMatch) {
      if (request.method !== "GET" && request.method !== "HEAD") {
        return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
      }
      const houseId = statusMatch[1];
      if (!HOUSE_ID_RE.test(houseId)) {
        return jsonResponse({ ok: false, error: "invalid_house_id" }, 400);
      }
      const roomId = env.RELAY_ROOM.idFromName(houseId);
      const stub = env.RELAY_ROOM.get(roomId);
      return stub.fetch(request);
    }

    // Blind relay WebSockets: WS /v1/host/:house_id and WS /v1/client/:house_id
    const relayMatch = url.pathname.match(/^\/v1\/(host|client)\/([^/]+)$/);
    if (relayMatch) {
      const [, role, houseId] = relayMatch;
      if (!HOUSE_ID_RE.test(houseId)) {
        return jsonResponse({ ok: false, error: "invalid_house_id" }, 400);
      }
      const upgrade = request.headers.get("Upgrade");
      if (!upgrade || upgrade.toLowerCase() !== "websocket") {
        return jsonResponse({ ok: false, error: "upgrade_required" }, 426);
      }
      if (role === "host") {
        const auth = extractRoomAuth(request, url);
        if (!auth || auth.length > MAX_AUTH_LEN) {
          return jsonResponse({ ok: false, error: "missing_auth" }, 401);
        }
      }
      const roomId = env.RELAY_ROOM.idFromName(houseId);
      const stub = env.RELAY_ROOM.get(roomId);
      return stub.fetch(request);
    }

    // Managed house bundle & WebSocket: /v1/managed/:house_id/(bundle|ws)
    const managedMatch = url.pathname.match(/^\/v1\/managed\/([^/]+)\/(bundle|ws)$/);
    if (managedMatch) {
      const [, houseId, subroute] = managedMatch;
      if (!HOUSE_ID_RE.test(houseId)) {
        return jsonResponse({ ok: false, error: "invalid_house_id" }, 400);
      }
      if (subroute === "ws") {
        const upgrade = request.headers.get("Upgrade");
        if (!upgrade || upgrade.toLowerCase() !== "websocket") {
          return jsonResponse({ ok: false, error: "upgrade_required" }, 426);
        }
      } else if (request.method !== "GET" && request.method !== "PUT") {
        return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
      }
      const doId = env.MANAGED_HOUSE.idFromName(houseId);
      const stub = env.MANAGED_HOUSE.get(doId);
      return stub.fetch(request);
    }

    return jsonResponse({ ok: false, error: "not_found" }, 404);
  },
};

// ---------------------------------------------------------------------------
// Durable Object 1: RelayRoom (Zero-storage blind desktop relay)
// ---------------------------------------------------------------------------

export class RelayRoom {
  constructor(state, env) {
    this.state = state;
    this.env = env;
    this.nextCid = 1;
    this.nextHttpReqId = 1;
    this.pendingHttp = new Map();
    this.replacedHosts = new WeakSet();
    this.closedClients = new WeakSet();
  }

  _readAttachment(ws) {
    try {
      return ws.deserializeAttachment() || null;
    } catch {
      return null;
    }
  }

  _writeAttachment(ws, data) {
    try {
      ws.serializeAttachment(data);
    } catch {
      // Ignore if socket is already closing.
    }
  }

  _isSocketOpen(ws) {
    return ws.readyState === undefined || ws.readyState === 1;
  }

  _getActiveHost() {
    const hosts = this.state.getWebSockets("host");
    for (let i = hosts.length - 1; i >= 0; i--) {
      const ws = hosts[i];
      if (this.replacedHosts.has(ws) || !this._isSocketOpen(ws)) continue;
      const att = this._readAttachment(ws);
      if (!att || att.role !== "host" || att.replaced) continue;
      return { ws, auth: att.auth, httpTunnel: Boolean(att.httpTunnel) };
    }
    return null;
  }

  _getAllClients() {
    const clients = this.state.getWebSockets("client");
    return clients.filter((ws) => !this.closedClients.has(ws) && this._isSocketOpen(ws));
  }

  _getClientByCid(cid) {
    const tagged = this.state.getWebSockets(`cid:${cid}`);
    for (const ws of tagged) {
      if (this.closedClients.has(ws) || !this._isSocketOpen(ws)) continue;
      const att = this._readAttachment(ws);
      if (att && att.role === "client" && !att.closedByHost && att.cid === cid) {
        return ws;
      }
    }
    return null;
  }

  _allocateCid() {
    const used = new Set();
    for (const ws of this.state.getWebSockets("client")) {
      const att = this._readAttachment(ws);
      if (att && typeof att.cid === "number") used.add(att.cid);
    }
    let cid = this.nextCid >>> 0;
    if (cid === 0) cid = 1;
    while (cid === 0 || used.has(cid)) {
      cid = (cid + 1) >>> 0;
      if (cid === 0) cid = 1;
    }
    this.nextCid = cid === 0xffffffff ? 1 : cid + 1;
    return cid;
  }

  _allocateHttpReqId() {
    let id = this.nextHttpReqId >>> 0;
    if (id === 0) id = 1;
    while (id === 0 || this.pendingHttp.has(id)) {
      id = (id + 1) >>> 0;
      if (id === 0) id = 1;
    }
    this.nextHttpReqId = id === 0xffffffff ? 1 : id + 1;
    return id;
  }

  _rejectAllPendingHttp(reason = "laptop_offline") {
    for (const [reqId, pending] of this.pendingHttp.entries()) {
      clearTimeout(pending.timer);
      this.pendingHttp.delete(reqId);
      pending.resolve({ ok: false, error: reason });
    }
  }

  _markClientClosed(ws) {
    this.closedClients.add(ws);
    const att = this._readAttachment(ws);
    if (att) {
      this._writeAttachment(ws, { ...att, closedByHost: true });
    }
  }

  _markHostReplaced(ws) {
    this.replacedHosts.add(ws);
    const att = this._readAttachment(ws);
    if (att) {
      this._writeAttachment(ws, { ...att, replaced: true });
    }
  }

  _kickAllClients(code = CLOSE_LAPTOP_OFFLINE, reason = "laptop_offline") {
    for (const clientWs of this._getAllClients()) {
      this._markClientClosed(clientWs);
      safeClose(clientWs, code, reason);
    }
  }

  _sendToHost(hostWs, frame) {
    try {
      hostWs.send(frame);
      return true;
    } catch {
      this._markHostReplaced(hostWs);
      this._rejectAllPendingHttp("laptop_offline");
      safeClose(hostWs, 1011, "host_send_failed");
      this._kickAllClients(CLOSE_LAPTOP_OFFLINE, "laptop_offline");
      return false;
    }
  }

  _tunnelHttpRequest(hostWs, method, targetPath, headersObj, bodyBytes, timeoutMs) {
    const reqId = this._allocateHttpReqId();
    const payloadObj = {
      method,
      path: targetPath,
      headers: headersObj,
    };
    if (bodyBytes && bodyBytes.byteLength > 0) {
      try {
        payloadObj.body = fatalTextDecoder.decode(bodyBytes);
      } catch {
        payloadObj.body_base64 = bytesToBase64(bodyBytes);
      }
    }
    const payloadBytes = textEncoder.encode(JSON.stringify(payloadObj));
    if (payloadBytes.byteLength > MAX_MESSAGE_BYTES) {
      return Promise.resolve({ ok: false, error: "payload_too_large" });
    }

    return new Promise((resolve) => {
      const timer = setTimeout(() => {
        if (this.pendingHttp.delete(reqId)) {
          resolve({ ok: false, error: "host_timeout" });
        }
      }, timeoutMs);
      this.pendingHttp.set(reqId, { resolve, timer });
      const sent = this._sendToHost(hostWs, encodeRelayFrame(reqId, KIND_HTTP_REQ, payloadBytes));
      if (!sent) {
        clearTimeout(timer);
        if (this.pendingHttp.delete(reqId)) {
          resolve({ ok: false, error: "laptop_offline" });
        }
      }
    });
  }

  _buildTunneledResponse(method, resObj) {
    const status =
      Number.isInteger(resObj.status) && resObj.status >= 100 && resObj.status <= 599
        ? resObj.status
        : 502;
    const headers = new Headers({
      "Cache-Control": "no-store",
      ...CORS_HEADERS,
    });
    if (resObj.headers && typeof resObj.headers === "object") {
      for (const key of ALLOWED_TUNNEL_RES_HEADERS) {
        const val = resObj.headers[key];
        if (typeof val === "string" && !/[\r\n]/.test(val)) {
          headers.set(key, val);
        }
      }
    }
    if (!headers.has("Content-Type")) {
      headers.set("Content-Type", "application/json; charset=utf-8");
    }
    if (method === "HEAD" || status === 204 || status === 304) {
      return new Response(null, { status, headers });
    }
    let body = null;
    if (typeof resObj.body === "string") {
      body = resObj.body;
    } else if (typeof resObj.body_base64 === "string") {
      try {
        body = base64ToBytes(resObj.body_base64);
      } catch {
        return jsonResponse({ ok: false, error: "invalid_host_response" }, 502);
      }
    }
    return new Response(body, { status, headers });
  }

  async _handleSubdomainStatus(request) {
    if (request.method !== "GET" && request.method !== "HEAD") {
      return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
    }
    if (request.method === "HEAD") {
      return emptyResponse(200);
    }
    const host = this._getActiveHost();
    if (!host) {
      return jsonResponse({ online: false }, 200);
    }
    if (!host.httpTunnel) {
      return jsonResponse({ online: true }, 200);
    }
    const tunneled = await this._tunnelHttpRequest(
      host.ws,
      "GET",
      "/status",
      { accept: "application/json" },
      null,
      STATUS_TUNNEL_TIMEOUT_MS,
    );
    if (
      tunneled.ok &&
      tunneled.response.status === 200 &&
      typeof tunneled.response.body === "string"
    ) {
      try {
        const parsed = JSON.parse(tunneled.response.body);
        if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
          return jsonResponse({ ...parsed, online: true }, 200);
        }
      } catch {
        // Fall through to minimal online indicator.
      }
    }
    return jsonResponse({ online: true }, 200);
  }

  async _handleTunneledHttp(request, targetPath, { requireCapability = false } = {}) {
    const host = this._getActiveHost();
    if (!host) {
      if (requireCapability) {
        return new Response(null, { status: 204 });
      }
      return jsonResponse({ ok: false, online: false, error: "laptop_offline" }, 503);
    }
    if (requireCapability && !host.httpTunnel) {
      return new Response(null, { status: 204 });
    }

    let bodyBytes = null;
    if (request.method !== "GET" && request.method !== "HEAD") {
      const buf = await request.arrayBuffer();
      if (buf.byteLength > MAX_HTTP_TUNNEL_REQ_BYTES) {
        return jsonResponse({ ok: false, error: "payload_too_large" }, 413);
      }
      if (buf.byteLength > 0) {
        bodyBytes = new Uint8Array(buf);
      }
    }

    const headersObj = {};
    for (const key of ALLOWED_TUNNEL_REQ_HEADERS) {
      const val = request.headers.get(key);
      if (val && !/[\r\n]/.test(val)) {
        headersObj[key] = val;
      }
    }

    const result = await this._tunnelHttpRequest(
      host.ws,
      request.method,
      targetPath,
      headersObj,
      bodyBytes,
      HTTP_TUNNEL_TIMEOUT_MS,
    );
    if (!result.ok) {
      if (result.error === "laptop_offline") {
        return jsonResponse({ ok: false, online: false, error: "laptop_offline" }, 503);
      }
      if (result.error === "host_timeout") {
        return jsonResponse({ ok: false, error: "host_timeout" }, 504);
      }
      if (result.error === "payload_too_large") {
        return jsonResponse({ ok: false, error: "payload_too_large" }, 413);
      }
      return jsonResponse({ ok: false, error: result.error || "tunnel_failed" }, 502);
    }

    return this._buildTunneledResponse(request.method, result.response);
  }

  async fetch(request) {
    const url = new URL(request.url);

    if (/^\/v1\/status\/[^/]+$/.test(url.pathname)) {
      if (request.method !== "GET" && request.method !== "HEAD") {
        return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
      }
      if (request.method === "HEAD") {
        return emptyResponse(200);
      }
      const online = Boolean(this._getActiveHost());
      return jsonResponse({ online }, 200);
    }

    if (url.pathname === "/internal/status") {
      return this._handleSubdomainStatus(request);
    }

    if (url.pathname.startsWith("/internal/tunnel-if-supported/")) {
      const targetPath = `${url.pathname.slice("/internal/tunnel-if-supported".length)}${url.search}`;
      return this._handleTunneledHttp(request, targetPath, { requireCapability: true });
    }

    if (url.pathname.startsWith("/internal/tunnel/")) {
      const targetPath = `${url.pathname.slice("/internal/tunnel".length)}${url.search}`;
      return this._handleTunneledHttp(request, targetPath, { requireCapability: false });
    }

    const match = url.pathname.match(/^\/v1\/(host|client)\/([^/]+)$/);
    if (!match) {
      return jsonResponse({ ok: false, error: "not_found" }, 404);
    }

    const [, role] = match;
    const upgrade = request.headers.get("Upgrade");
    if (!upgrade || upgrade.toLowerCase() !== "websocket") {
      return jsonResponse({ ok: false, error: "upgrade_required" }, 426);
    }

    if (role === "host") {
      return this._handleHostConnect(request, url);
    }
    return this._handleClientConnect(request, url);
  }

  _handleHostConnect(request, url) {
    const auth = extractRoomAuth(request, url);
    if (!auth || auth.length > MAX_AUTH_LEN) {
      return jsonResponse({ ok: false, error: "missing_auth" }, 401);
    }
    const httpTunnel =
      request.headers.get("X-FCH-HTTP-Tunnel") === "1" ||
      url.searchParams.get("http_tunnel") === "1";

    const existing = this._getActiveHost();
    if (existing) {
      if (!constantTimeEqual(existing.auth, auth)) {
        return jsonResponse({ ok: false, error: "forbidden" }, 403);
      }
      this._markHostReplaced(existing.ws);
      this._rejectAllPendingHttp("laptop_offline");
      this._kickAllClients(CLOSE_LAPTOP_OFFLINE, "laptop_offline");
      safeClose(existing.ws, 1000, "replaced");
    }

    const pair = new WebSocketPair();
    const client = pair[0];
    const server = pair[1];

    this.state.acceptWebSocket(server, ["host"]);
    this._writeAttachment(server, { role: "host", auth, replaced: false, httpTunnel });

    return new Response(null, { status: 101, webSocket: client });
  }

  _handleClientConnect(request, url) {
    const pair = new WebSocketPair();
    const client = pair[0];
    const server = pair[1];

    const host = this._getActiveHost();
    if (!host) {
      server.accept();
      safeClose(server, CLOSE_LAPTOP_OFFLINE, "laptop_offline");
      return new Response(null, { status: 101, webSocket: client });
    }

    const rawClientPath = request.headers.get("X-FCH-Client-Path") || "/ws";
    const safePath =
      rawClientPath === "/ws" ||
      (rawClientPath.startsWith("/ws/") && !rawClientPath.includes(".."))
        ? rawClientPath
        : "/ws";
    const openPath = `${safePath}${url.search || ""}`.slice(0, MAX_OPEN_PATH_BYTES);
    const explicitMode = request.headers.get("X-FCH-Client-Mode");
    const initialMode =
      explicitMode === "text" ||
      url.searchParams.has("token") ||
      url.searchParams.get("mode") === "text"
        ? "text"
        : "binary";

    const cid = this._allocateCid();
    this.state.acceptWebSocket(server, ["client", `cid:${cid}`]);
    this._writeAttachment(server, {
      role: "client",
      cid,
      closedByHost: false,
      mode: initialMode,
    });

    const sent = this._sendToHost(
      host.ws,
      encodeRelayFrame(cid, KIND_OPEN, textEncoder.encode(openPath)),
    );
    if (!sent) {
      this._markClientClosed(server);
      safeClose(server, CLOSE_LAPTOP_OFFLINE, "laptop_offline");
    }

    return new Response(null, { status: 101, webSocket: client });
  }

  webSocketMessage(ws, message) {
    const att = this._readAttachment(ws);
    if (!att) return;

    if (att.role === "host") {
      if (att.replaced || this.replacedHosts.has(ws)) return;
      this._handleHostMessage(ws, message);
      return;
    }

    if (att.role === "client") {
      if (att.closedByHost || this.closedClients.has(ws)) return;
      this._handleClientMessage(ws, att.cid, message);
    }
  }

  _handleHostMessage(hostWs, message) {
    const frame = decodeRelayFrame(message);
    if (!frame) return;

    const { cid, kind, payload } = frame;
    switch (kind) {
      case KIND_PING: {
        const pongPayload = payload.byteLength <= MAX_MESSAGE_BYTES ? payload : null;
        this._sendToHost(hostWs, encodeRelayFrame(0, KIND_PONG, pongPayload));
        break;
      }
      case KIND_PONG: {
        break;
      }
      case KIND_DATA: {
        if (payload.byteLength > MAX_MESSAGE_BYTES) return;
        const clientWs = this._getClientByCid(cid);
        if (!clientWs) return;
        const clientAtt = this._readAttachment(clientWs);
        try {
          if (clientAtt && clientAtt.mode === "text") {
            let textPayload = null;
            try {
              textPayload = fatalTextDecoder.decode(payload);
            } catch {
              textPayload = null;
            }
            if (textPayload !== null) {
              clientWs.send(textPayload);
            } else {
              clientWs.send(payload.slice());
            }
          } else {
            clientWs.send(payload.slice());
          }
        } catch {
          this._markClientClosed(clientWs);
          safeClose(clientWs, 1011, "client_send_failed");
          this._sendToHost(hostWs, encodeRelayFrame(cid, KIND_CLOSE));
        }
        break;
      }
      case KIND_CLOSE: {
        const clientWs = this._getClientByCid(cid);
        if (!clientWs) return;
        let code = 1000;
        if (payload.byteLength >= 2) {
          const pv = new DataView(payload.buffer, payload.byteOffset, payload.byteLength);
          code = normalizeCloseCode(pv.getUint16(0, false));
        }
        const reason = code === CLOSE_REVOKED ? "revoked" : "";
        this._markClientClosed(clientWs);
        safeClose(clientWs, code, reason);
        break;
      }
      case KIND_HTTP_RES: {
        const pending = this.pendingHttp.get(cid);
        if (!pending) return;
        clearTimeout(pending.timer);
        this.pendingHttp.delete(cid);
        if (payload.byteLength > MAX_MESSAGE_BYTES) {
          pending.resolve({ ok: false, error: "response_too_large" });
          return;
        }
        let parsed;
        try {
          parsed = JSON.parse(textDecoder.decode(payload));
        } catch {
          pending.resolve({ ok: false, error: "invalid_host_response" });
          return;
        }
        if (!parsed || typeof parsed !== "object" || typeof parsed.status !== "number") {
          pending.resolve({ ok: false, error: "invalid_host_response" });
          return;
        }
        pending.resolve({ ok: true, response: parsed });
        break;
      }
      default:
        break;
    }
  }

  _handleClientMessage(clientWs, cid, message) {
    let bytes;
    let isText = false;
    if (typeof message === "string") {
      isText = true;
      bytes = textEncoder.encode(message);
    } else {
      bytes = toUint8Array(message);
    }
    if (!bytes) {
      this._closeClientAndNotifyHost(clientWs, cid, 1003, "unsupported_message");
      return;
    }
    if (bytes.byteLength > MAX_MESSAGE_BYTES) {
      this._closeClientAndNotifyHost(clientWs, cid, 1009, "message_too_big");
      return;
    }
    const att = this._readAttachment(clientWs);
    const nextMode = isText ? "text" : "binary";
    if (att && att.mode !== nextMode) {
      this._writeAttachment(clientWs, { ...att, mode: nextMode });
    }
    const host = this._getActiveHost();
    if (!host) {
      this._markClientClosed(clientWs);
      safeClose(clientWs, CLOSE_LAPTOP_OFFLINE, "laptop_offline");
      return;
    }
    this._sendToHost(host.ws, encodeRelayFrame(cid, KIND_DATA, bytes));
  }

  _closeClientAndNotifyHost(clientWs, cid, code, reason) {
    this._markClientClosed(clientWs);
    safeClose(clientWs, code, reason);
    const host = this._getActiveHost();
    if (host) {
      this._sendToHost(host.ws, encodeRelayFrame(cid, KIND_CLOSE));
    }
  }

  webSocketClose(ws) {
    this._handleSocketEnd(ws);
  }

  webSocketError(ws) {
    this._handleSocketEnd(ws);
  }

  _handleSocketEnd(ws) {
    const att = this._readAttachment(ws);
    if (!att) return;

    if (att.role === "host") {
      if (att.replaced || this.replacedHosts.has(ws)) return;
      this._markHostReplaced(ws);
      this._rejectAllPendingHttp("laptop_offline");
      this._kickAllClients(CLOSE_LAPTOP_OFFLINE, "laptop_offline");
      return;
    }

    if (att.role === "client") {
      if (att.closedByHost || this.closedClients.has(ws)) return;
      this._markClientClosed(ws);
      const host = this._getActiveHost();
      if (host) {
        this._sendToHost(host.ws, encodeRelayFrame(att.cid, KIND_CLOSE));
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Durable Object 2: ManagedHouseRoom (SQLite-backed $20/mo managed cloud house)
// ---------------------------------------------------------------------------

export class ManagedHouseRoom {
  constructor(state, env) {
    this.state = state;
    this.env = env;
    this._schemaReady = false;
  }

  _ensureSchema() {
    if (this._schemaReady) return;
    const sql = this.state.storage.sql;
    sql.exec(`
      CREATE TABLE IF NOT EXISTS house_meta (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        house_id TEXT NOT NULL,
        name TEXT NOT NULL,
        admin_token_hash TEXT NOT NULL,
        invite_code TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'active',
        stripe_customer_id TEXT,
        stripe_subscription_id TEXT,
        created_at_ms INTEGER NOT NULL,
        updated_at_ms INTEGER NOT NULL
      )
    `);
    sql.exec(`
      CREATE TABLE IF NOT EXISTS house_bundle (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        format TEXT NOT NULL,
        sha256 TEXT NOT NULL,
        house_json TEXT NOT NULL,
        exported_at_ms INTEGER NOT NULL,
        updated_at_ms INTEGER NOT NULL
      )
    `);
    sql.exec(`
      CREATE TABLE IF NOT EXISTS house_messages (
        seq INTEGER PRIMARY KEY AUTOINCREMENT,
        seat_id TEXT NOT NULL,
        sender_name TEXT NOT NULL,
        kind TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        ts_ms INTEGER NOT NULL
      )
    `);
    sql.exec(`
      CREATE TABLE IF NOT EXISTS android_beta_requests (
        email TEXT PRIMARY KEY,
        status TEXT NOT NULL DEFAULT 'pending',
        requested_at_ms INTEGER NOT NULL,
        added_at_ms INTEGER
      )
    `);
    this._schemaReady = true;
  }

  _getMeta() {
    this._ensureSchema();
    const rows = this.state.storage.sql.exec("SELECT * FROM house_meta WHERE id = 1").toArray();
    return rows.length > 0 ? rows[0] : null;
  }

  _getBundleRow() {
    this._ensureSchema();
    const rows = this.state.storage.sql.exec("SELECT * FROM house_bundle WHERE id = 1").toArray();
    return rows.length > 0 ? rows[0] : null;
  }

  _readAttachment(ws) {
    try {
      return ws.deserializeAttachment() || null;
    } catch {
      return null;
    }
  }

  _writeAttachment(ws, data) {
    try {
      ws.serializeAttachment(data);
    } catch {
      // Ignore if socket is closing.
    }
  }

  _isSocketOpen(ws) {
    return ws.readyState === undefined || ws.readyState === 1;
  }

  _getOpenMembers(excludeWs = null) {
    const sockets = this.state.getWebSockets("member");
    const members = [];
    for (const ws of sockets) {
      if (ws === excludeWs || !this._isSocketOpen(ws)) continue;
      const att = this._readAttachment(ws);
      if (att && att.seat_id) {
        members.push({ ws, att });
      }
    }
    return members;
  }

  _collectPresence(excludeWs = null) {
    const seen = new Map();
    for (const { att } of this._getOpenMembers(excludeWs)) {
      if (!seen.has(att.seat_id)) {
        seen.set(att.seat_id, {
          seat_id: att.seat_id,
          name: att.name,
          role: att.role,
        });
      }
    }
    return {
      online_seat_ids: Array.from(seen.keys()),
      peers: Array.from(seen.values()),
    };
  }

  _safeSendJson(ws, obj) {
    try {
      ws.send(JSON.stringify(obj));
      return true;
    } catch {
      safeClose(ws, 1011, "send_failed");
      return false;
    }
  }

  _broadcastJson(obj, excludeWs = null) {
    const encoded = JSON.stringify(obj);
    for (const { ws } of this._getOpenMembers(excludeWs)) {
      try {
        ws.send(encoded);
      } catch {
        safeClose(ws, 1011, "send_failed");
      }
    }
  }

  _broadcastPresence(houseId, excludeWs = null) {
    const { online_seat_ids, peers } = this._collectPresence(excludeWs);
    this._broadcastJson(
      {
        type: "peer_presence",
        house_id: houseId,
        online_seat_ids,
        peers,
      },
      excludeWs,
    );
  }

  async _verifyAdminBearer(request, meta) {
    const token = extractBearerToken(request);
    if (!token) return { ok: false, status: 401, error: "missing_auth" };
    const hash = await sha256Hex(token);
    if (!constantTimeEqual(hash, meta.admin_token_hash)) {
      return { ok: false, status: 403, error: "forbidden" };
    }
    return { ok: true };
  }

  async fetch(request) {
    const url = new URL(request.url);

    // Internal endpoints (never directly reachable via worker.fetch external routing)
    if (url.pathname === "/internal/provision" && request.method === "POST") {
      return this._handleInternalProvision(request);
    }
    if (url.pathname === "/internal/subscription-status" && request.method === "POST") {
      return this._handleInternalSubscriptionStatus(request);
    }
    if (url.pathname === "/internal/android-beta/request" && request.method === "POST") {
      return this._handleInternalAndroidBetaRequest(request);
    }
    if (url.pathname === "/internal/android-beta/requests" && request.method === "GET") {
      return this._handleInternalAndroidBetaList(url);
    }
    if (url.pathname === "/internal/android-beta/mark-added" && request.method === "POST") {
      return this._handleInternalAndroidBetaMarkAdded(request);
    }

    const match = url.pathname.match(/^\/v1\/managed\/([^/]+)\/(bundle|ws)$/);
    if (!match) {
      return jsonResponse({ ok: false, error: "not_found" }, 404);
    }

    const [, , subroute] = match;
    if (subroute === "bundle") {
      if (request.method === "GET") return this._handleExportBundle(request);
      if (request.method === "PUT") return this._handleImportBundle(request);
      return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
    }

    if (subroute === "ws") {
      return this._handleWsConnect(request, url);
    }

    return jsonResponse({ ok: false, error: "not_found" }, 404);
  }

  async _handleInternalProvision(request) {
    this._ensureSchema();
    const body = await request.json();
    const existing = this._getMeta();
    if (existing) {
      if (body.idempotent) {
        return jsonResponse({
          ok: true,
          already_existed: true,
          house_id: existing.house_id,
          name: existing.name,
          status: existing.status,
        });
      }
      return jsonResponse({ ok: false, error: "house_already_exists" }, 409);
    }

    const nowMs = Date.now();
    const sql = this.state.storage.sql;
    sql.exec(
      `INSERT INTO house_meta (
        id, house_id, name, admin_token_hash, invite_code, status,
        stripe_customer_id, stripe_subscription_id, created_at_ms, updated_at_ms
      ) VALUES (1, ?, ?, ?, ?, 'active', ?, ?, ?, ?)`,
      body.house_id,
      body.name,
      body.admin_token_hash,
      body.invite_code,
      body.stripe_customer_id || null,
      body.stripe_subscription_id || null,
      nowMs,
      nowMs,
    );

    sql.exec(
      `INSERT INTO house_bundle (
        id, format, sha256, house_json, exported_at_ms, updated_at_ms
      ) VALUES (1, ?, ?, ?, ?, ?)`,
      body.bundle.format,
      body.bundle.sha256,
      body.bundle.houseJson,
      body.bundle.exportedAtMs,
      nowMs,
    );

    return jsonResponse(
      {
        ok: true,
        already_existed: false,
        house_id: body.house_id,
        name: body.name,
        status: "active",
      },
      201,
    );
  }

  async _handleInternalSubscriptionStatus(request) {
    const meta = this._getMeta();
    if (!meta) {
      return jsonResponse({ ok: false, error: "house_not_found" }, 404);
    }
    const body = await request.json();
    const nowMs = Date.now();
    this.state.storage.sql.exec(
      `UPDATE house_meta
       SET status = ?,
           stripe_customer_id = COALESCE(?, stripe_customer_id),
           stripe_subscription_id = COALESCE(?, stripe_subscription_id),
           updated_at_ms = ?
       WHERE id = 1`,
      body.status || meta.status,
      body.stripe_customer_id || null,
      body.stripe_subscription_id || null,
      nowMs,
    );
    return jsonResponse({ ok: true, house_id: meta.house_id, status: body.status || meta.status });
  }

  async _handleInternalAndroidBetaRequest(request) {
    this._ensureSchema();
    const { email } = await request.json();
    const sql = this.state.storage.sql;
    const existing = sql
      .exec("SELECT email, status, requested_at_ms FROM android_beta_requests WHERE email = ?", email)
      .toArray();
    if (existing.length > 0) {
      return jsonResponse({
        ok: true,
        email,
        status: existing[0].status,
        already_requested: true,
      });
    }
    const countRow = sql.exec("SELECT COUNT(*) AS n FROM android_beta_requests").toArray()[0];
    if ((countRow?.n ?? 0) >= MAX_BETA_REQUESTS) {
      return jsonResponse({ ok: false, error: "beta_queue_full" }, 503);
    }
    const nowMs = Date.now();
    sql.exec(
      "INSERT INTO android_beta_requests (email, status, requested_at_ms, added_at_ms) VALUES (?, 'pending', ?, NULL)",
      email,
      nowMs,
    );
    return jsonResponse(
      {
        ok: true,
        email,
        status: "pending",
        already_requested: false,
      },
      201,
    );
  }

  _handleInternalAndroidBetaList(url) {
    this._ensureSchema();
    const filter = url.searchParams.get("status") || "pending";
    const sql = this.state.storage.sql;
    const rows =
      filter === "all"
        ? sql
            .exec(
              "SELECT email, status, requested_at_ms, added_at_ms FROM android_beta_requests ORDER BY requested_at_ms DESC",
            )
            .toArray()
        : sql
            .exec(
              "SELECT email, status, requested_at_ms, added_at_ms FROM android_beta_requests WHERE status = ? ORDER BY requested_at_ms DESC",
              filter,
            )
            .toArray();
    return jsonResponse({
      ok: true,
      count: rows.length,
      requests: rows,
    });
  }

  async _handleInternalAndroidBetaMarkAdded(request) {
    this._ensureSchema();
    const { emails } = await request.json();
    const sql = this.state.storage.sql;
    const nowMs = Date.now();
    let updated = 0;
    for (const email of emails) {
      const existing = sql
        .exec("SELECT email FROM android_beta_requests WHERE email = ?", email)
        .toArray();
      if (existing.length > 0) {
        sql.exec(
          "UPDATE android_beta_requests SET status = 'added', added_at_ms = ? WHERE email = ?",
          nowMs,
          email,
        );
        updated += 1;
      }
    }
    return jsonResponse({ ok: true, updated });
  }

  async _handleExportBundle(request) {
    const meta = this._getMeta();
    if (!meta) {
      return jsonResponse({ ok: false, error: "house_not_found" }, 404);
    }
    const auth = await this._verifyAdminBearer(request, meta);
    if (!auth.ok) {
      return jsonResponse({ ok: false, error: auth.error }, auth.status);
    }

    const row = this._getBundleRow();
    if (!row) {
      return jsonResponse({ ok: false, error: "bundle_not_found" }, 404);
    }

    const house = JSON.parse(row.house_json);
    return jsonResponse({
      format: row.format,
      exported_at_ms: row.exported_at_ms,
      sha256: row.sha256,
      house,
    });
  }

  async _handleImportBundle(request) {
    const meta = this._getMeta();
    if (!meta) {
      return jsonResponse({ ok: false, error: "house_not_found" }, 404);
    }
    const auth = await this._verifyAdminBearer(request, meta);
    if (!auth.ok) {
      return jsonResponse({ ok: false, error: auth.error }, auth.status);
    }

    const parsed = await readJsonBody(request, MAX_BUNDLE_BYTES);
    if (parsed.error) {
      return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
    }

    const check = await validateBundle(parsed.data);
    if (!check.ok) {
      return jsonResponse({ ok: false, error: check.error }, 400);
    }

    const nowMs = Date.now();
    const houseName = sanitizeLabel(parsed.data.house.name, meta.name, 64);
    const sql = this.state.storage.sql;

    sql.exec(
      `INSERT INTO house_bundle (id, format, sha256, house_json, exported_at_ms, updated_at_ms)
       VALUES (1, ?, ?, ?, ?, ?)
       ON CONFLICT(id) DO UPDATE SET
         format = excluded.format,
         sha256 = excluded.sha256,
         house_json = excluded.house_json,
         exported_at_ms = excluded.exported_at_ms,
         updated_at_ms = excluded.updated_at_ms`,
      BUNDLE_FORMAT_V1,
      check.sha256,
      check.houseJson,
      check.exportedAtMs,
      nowMs,
    );

    sql.exec(
      `UPDATE house_meta SET name = ?, updated_at_ms = ? WHERE id = 1`,
      houseName,
      nowMs,
    );

    this._broadcastJson({
      type: "house_updated",
      house_id: meta.house_id,
      name: houseName,
      sha256: check.sha256,
      updated_at_ms: nowMs,
    });

    return jsonResponse({
      ok: true,
      house_id: meta.house_id,
      name: houseName,
      sha256: check.sha256,
      seats: parsed.data.house.seats.length,
      updated_at_ms: nowMs,
    });
  }

  async _handleWsConnect(request, url) {
    const upgrade = request.headers.get("Upgrade");
    if (!upgrade || upgrade.toLowerCase() !== "websocket") {
      return jsonResponse({ ok: false, error: "upgrade_required" }, 426);
    }

    const meta = this._getMeta();
    if (!meta) {
      return jsonResponse({ ok: false, error: "house_not_found" }, 404);
    }
    if (meta.status === "canceled") {
      return jsonResponse({ ok: false, error: "house_inactive" }, 403);
    }

    const bundleRow = this._getBundleRow();
    const house = bundleRow ? JSON.parse(bundleRow.house_json) : null;

    let identity = null;

    // 1) Admin Bearer or ?auth= token
    const roomAuth = extractRoomAuth(request, url);
    if (roomAuth) {
      const hash = await sha256Hex(roomAuth);
      if (constantTimeEqual(hash, meta.admin_token_hash)) {
        const hostSeat =
          house?.seats?.find((s) => s.active && s.role === "host") || house?.seats?.[0] || null;
        identity = {
          seat_id: url.searchParams.get("seat_id") || hostSeat?.id || "seat_host",
          name: sanitizeLabel(url.searchParams.get("name"), hostSeat?.name || "Host", 32),
          role: "host",
        };
      }
    }

    // 2) Active seat session token (Bearer or ?token=)
    if (!identity && house && Array.isArray(house.seats)) {
      const seatToken = roomAuth || url.searchParams.get("token");
      if (seatToken && seatToken.length <= MAX_AUTH_LEN) {
        const seat = house.seats.find(
          (s) =>
            s &&
            s.active &&
            typeof s.session_token === "string" &&
            constantTimeEqual(s.session_token, seatToken),
        );
        if (seat) {
          identity = {
            seat_id: seat.id,
            name: sanitizeLabel(seat.name, "Player", 32),
            role: seat.role || "player",
          };
        }
      }
    }

    // 3) Invite code (?invite=...)
    if (!identity) {
      const invite = url.searchParams.get("invite");
      if (invite && invite.length <= MAX_AUTH_LEN) {
        let validInvite = constantTimeEqual(invite, meta.invite_code);
        if (!validInvite && house && Array.isArray(house.invites)) {
          const nowMs = Date.now();
          validInvite = house.invites.some(
            (inv) =>
              inv &&
              !inv.revoked &&
              typeof inv.code === "string" &&
              constantTimeEqual(inv.code, invite) &&
              (inv.expires_at_ms === null ||
                inv.expires_at_ms === undefined ||
                nowMs < inv.expires_at_ms) &&
              (inv.max_uses === null ||
                inv.max_uses === undefined ||
                (inv.uses || 0) < inv.max_uses),
          );
        }
        if (validInvite) {
          identity = {
            seat_id: `guest_${randomHex(6)}`,
            name: sanitizeLabel(url.searchParams.get("name"), "Guest", 32),
            role: "player",
          };
        }
      }
    }

    if (!identity) {
      return jsonResponse({ ok: false, error: "unauthorized" }, 401);
    }

    const pair = new WebSocketPair();
    const client = pair[0];
    const server = pair[1];

    this.state.acceptWebSocket(server, ["member", `seat:${identity.seat_id}`]);
    this._writeAttachment(server, {
      house_id: meta.house_id,
      seat_id: identity.seat_id,
      name: identity.name,
      role: identity.role,
    });

    const { online_seat_ids, peers } = this._collectPresence();
    this._safeSendJson(server, {
      type: "peer_presence",
      house_id: meta.house_id,
      your_seat_id: identity.seat_id,
      online_seat_ids,
      peers,
    });

    this._broadcastPresence(meta.house_id, server);

    return new Response(null, { status: 101, webSocket: client });
  }

  webSocketMessage(ws, message) {
    const att = this._readAttachment(ws);
    if (!att || !att.seat_id) return;

    if (typeof message !== "string") {
      safeClose(ws, 1003, "json_text_required");
      return;
    }
    if (textEncoder.encode(message).byteLength > MAX_MESSAGE_BYTES) {
      safeClose(ws, 1009, "message_too_big");
      return;
    }

    let msg;
    try {
      msg = JSON.parse(message);
    } catch {
      this._safeSendJson(ws, { type: "error", code: "invalid_json" });
      return;
    }
    if (!msg || typeof msg !== "object" || typeof msg.type !== "string") {
      this._safeSendJson(ws, { type: "error", code: "invalid_message" });
      return;
    }

    const ts = Date.now();
    switch (msg.type) {
      case "ping": {
        this._safeSendJson(ws, { type: "pong", ts: msg.ts ?? ts });
        break;
      }

      case "signal": {
        const toSeat = typeof msg.to_seat === "string" ? msg.to_seat : "";
        if (!toSeat || !msg.payload || typeof msg.payload !== "object") return;
        const targets = this.state.getWebSockets(`seat:${toSeat}`);
        const envelope = JSON.stringify({
          type: "signal",
          from_seat: att.seat_id,
          to_seat: toSeat,
          payload: msg.payload,
        });
        for (const targetWs of targets) {
          if (targetWs === ws || !this._isSocketOpen(targetWs)) continue;
          try {
            targetWs.send(envelope);
          } catch {
            safeClose(targetWs, 1011, "signal_send_failed");
          }
        }
        break;
      }

      case "chat_note": {
        const text = typeof msg.text === "string" ? msg.text.trim().slice(0, 1000) : "";
        if (!text) return;
        this._ensureSchema();
        this.state.storage.sql.exec(
          `INSERT INTO house_messages (seat_id, sender_name, kind, payload_json, ts_ms)
           VALUES (?, ?, 'chat_note', ?, ?)`,
          att.seat_id,
          att.name,
          JSON.stringify({ text }),
          ts,
        );
        this.state.storage.sql.exec(
          `DELETE FROM house_messages
           WHERE seq NOT IN (SELECT seq FROM house_messages ORDER BY seq DESC LIMIT 200)`,
        );
        this._broadcastJson({
          type: "chat_note",
          from_seat: att.seat_id,
          from_name: att.name,
          text,
          ts,
        });
        break;
      }

      case "house_message":
      case "game_action":
      case "update_media_state": {
        this._broadcastJson(
          {
            ...msg,
            from_seat: att.seat_id,
            from_name: att.name,
            ts,
          },
          ws,
        );
        break;
      }

      default: {
        this._safeSendJson(ws, { type: "error", code: "unsupported_message_type" });
        break;
      }
    }
  }

  webSocketClose(ws) {
    this._handleMemberEnd(ws);
  }

  webSocketError(ws) {
    this._handleMemberEnd(ws);
  }

  _handleMemberEnd(ws) {
    const att = this._readAttachment(ws);
    if (!att || !att.house_id) return;
    this._broadcastPresence(att.house_id, ws);
  }
}
