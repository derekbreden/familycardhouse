// Family Card House — Relay, Probe, ICE Broker, Managed Cloud House & Commerce Worker
//
// Zero-dependency Cloudflare Worker + SQLite Durable Objects (pure ESM Web Standards).
//
// Durable Objects:
//   - RelayRoom:        Zero-storage hibernatable blind binary relay for $20 desktop hosts.
//   - ManagedHouseRoom: SQLite-backed $20/month managed cloud house with lossless .fchhouse
//                       bundle import/export and hibernatable room messaging & WebRTC signaling.

import { runTable, tableAsset, waitingForLaptop } from "./table.mjs";
import { renderLiveDemoHtml } from "./demo_table.mjs";
import {
  HOUSE_BASE_DOMAIN,
  WEBAUTHN_RP_NAME,
  normalizeHouseSlug,
  validateHouseSlug,
  effectiveWebAuthnRpId,
  verifyPasskeyRegistration,
  verifyPasskeyAssertion,
  verifyOidcIdToken,
  sha256HexAuth,
} from "./auth.mjs";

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
const ASC_API_BASE = "https://api.appstoreconnect.apple.com";
const MAX_IOS_INVITES_PER_HOUR = 20;
const IOS_INVITE_RATE_WINDOW_MS = 3600 * 1000;
const ANDROID_BETA_DO_KEY = "$internal:android-beta-requests";
const IOS_BETA_DO_KEY = "$internal:ios-beta-requests";
const HOUSE_DIRECTORY_DO_KEY = "$internal:house-directory";
const AUTH_CHALLENGE_TTL_MS = 5 * 60 * 1000;
const OAUTH_STATE_TTL_MS = 10 * 60 * 1000;
const AUTH_CODE_TTL_MS = 60 * 1000;
const PENDING_KNOCK_AUTH_TTL_MS = 24 * 60 * 60 * 1000;
const ICE_CACHE_TTL_MS = 2 * 3600 * 1000;
const BETA_PLATFORMS = {
  android: {
    doKey: ANDROID_BETA_DO_KEY,
    table: "android_beta_requests",
    internalPrefix: "/internal/android-beta",
    webhookEvent: "android_beta_request",
  },
  ios: {
    doKey: IOS_BETA_DO_KEY,
    table: "ios_beta_requests",
    internalPrefix: "/internal/ios-beta",
    webhookEvent: "ios_beta_request",
  },
};

export const APPLE_ROOT_CA_G3_SHA256 =
  "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179";
const DEFAULT_APPLE_BUNDLE_ID = "com.familycardhouse.ios";
const DEFAULT_APPLE_CLOUD_PRODUCT_ID = "com.familycardhouse.ios.cloud_house.monthly";
const DEFAULT_GOOGLE_PACKAGE_NAME = "com.familycardhouse.android";
const DEFAULT_GOOGLE_CLOUD_PRODUCT_ID = "fch_cloud_house_monthly";
const MAX_JWS_BYTES = 64 * 1024;
const MAX_RTDN_BODY_BYTES = 128 * 1024;
const OID_EC_PUBLIC_KEY = "1.2.840.10045.2.1";
const OID_BASIC_CONSTRAINTS = "2.5.29.19";
const EC_CURVE_BY_OID = {
  "1.2.840.10045.3.1.7": { namedCurve: "P-256", coordLen: 32 },
  "1.3.132.0.34": { namedCurve: "P-384", coordLen: 48 },
  "1.3.132.0.35": { namedCurve: "P-521", coordLen: 66 },
};
const ECDSA_HASH_BY_OID = {
  "1.2.840.10045.4.3.2": "SHA-256",
  "1.2.840.10045.4.3.3": "SHA-384",
  "1.2.840.10045.4.3.4": "SHA-512",
};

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
  "Access-Control-Allow-Methods": "GET, HEAD, POST, PUT, DELETE, OPTIONS",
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
  ["/api/game/join", new Set(["POST"])],
  ["/api/game/end", new Set(["POST"])],
  ["/api/game/start", new Set(["POST"])],
  ["/api/game/action", new Set(["POST"])],
]);

export const STATIC_WEB_ASSETS = new Set([
  "/app.css",
  "/styles/tokens.css",
  "/styles/chrome.css",
  "/styles/sheets.css",
  "/styles/cards.css",
  "/styles/pitch.css",
  "/styles/medallion.css",
  "/styles/games.css",
  "/styles/between.css",
  "/styles/responsive.css",
  "/sunday.css",
  "/valley.svg",
  "/porch-night.svg",
  "/house-closed.svg",
  "/front-door.svg",
  "/parlor-lamp.svg",
  "/apple-touch-icon.png",
  "/games/prints.js",
  "/app.js",
  "/auth.js",
  "/player-name.js",
  "/rules-ui.js",
  "/settings.js",
  "/qr.js",
  "/video.js",
  "/icon.svg",
  "/games/common.js",
  "/games/cards.js",
  "/games/hand.js",
  "/games/scorepad.js",
  "/games/table.js",
  "/games/between.js",
  "/games/medallion.js",
  "/games/pitch.js",
  "/games/pitch-deck.js",
  "/games/pitch-table.js",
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

function bytesToBase64Url(bytes) {
  return bytesToBase64(bytes).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function base64UrlToBytes(b64u) {
  if (typeof b64u !== "string" || !/^[A-Za-z0-9_-]+$/.test(b64u)) {
    return null;
  }
  const padLen = (4 - (b64u.length % 4)) % 4;
  if (padLen === 3) return null;
  const b64 = b64u.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat(padLen);
  try {
    return base64ToBytes(b64);
  } catch {
    return null;
  }
}

function decodeStandardBase64(raw) {
  if (typeof raw !== "string") return null;
  const cleaned = raw.replace(/\s+/g, "");
  if (!cleaned || !/^[A-Za-z0-9+/]+={0,2}$/.test(cleaned)) return null;
  const padLen = (4 - (cleaned.length % 4)) % 4;
  if (padLen === 3) return null;
  try {
    return base64ToBytes(cleaned + "=".repeat(padLen));
  } catch {
    return null;
  }
}

function bytesEqual(a, b) {
  if (!(a instanceof Uint8Array) || !(b instanceof Uint8Array)) return false;
  if (a.byteLength !== b.byteLength) return false;
  let diff = 0;
  for (let i = 0; i < a.byteLength; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff === 0;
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

function getNowMs(env) {
  return typeof env?.__TEST_NOW_SEC === "number"
    ? env.__TEST_NOW_SEC * 1000
    : Date.now();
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

const MAX_PLAYER_NAME_LEN = 24;
const PLAYER_NAME_BACKEND_MAX_EM = 6.35;
const PLAYER_NAME_CHAR_EM = {
  " ": 0.25, "!": 0.30, "\"": 0.42, "#": 0.65, "$": 0.61, "%": 0.85, "&": 0.70, "'": 0.24,
  "(": 0.35, ")": 0.35, "*": 0.48, "+": 0.63, ",": 0.28, "-": 0.41, ".": 0.28, "/": 0.35,
  "0": 0.61, "1": 0.46, "2": 0.58, "3": 0.60, "4": 0.62, "5": 0.59, "6": 0.60, "7": 0.55,
  "8": 0.61, "9": 0.60, ":": 0.29, ";": 0.29, "?": 0.52, "@": 0.88,
  "A": 0.68, "B": 0.64, "C": 0.70, "D": 0.71, "E": 0.59, "F": 0.56, "G": 0.73, "H": 0.72,
  "I": 0.28, "J": 0.52, "K": 0.65, "L": 0.55, "M": 0.86, "N": 0.72, "O": 0.75, "P": 0.62,
  "Q": 0.75, "R": 0.64, "S": 0.62, "T": 0.61, "U": 0.71, "V": 0.66, "W": 0.96, "X": 0.65,
  "Y": 0.64, "Z": 0.62, "_": 0.50,
  "a": 0.55, "b": 0.60, "c": 0.53, "d": 0.60, "e": 0.56, "f": 0.35, "g": 0.59, "h": 0.58,
  "i": 0.25, "j": 0.26, "k": 0.54, "l": 0.25, "m": 0.86, "n": 0.58, "o": 0.58, "p": 0.60,
  "q": 0.60, "r": 0.37, "s": 0.50, "t": 0.36, "u": 0.58, "v": 0.53, "w": 0.77, "x": 0.52,
  "y": 0.53, "z": 0.50,
};

function playerNameCharEm(ch) {
  if (Object.prototype.hasOwnProperty.call(PLAYER_NAME_CHAR_EM, ch)) {
    return PLAYER_NAME_CHAR_EM[ch];
  }
  const cp = ch.codePointAt(0) ?? 0;
  if (cp >= 0x1100 && (
    cp <= 0x115f || (cp >= 0x2e80 && cp <= 0xa4cf) ||
    (cp >= 0xac00 && cp <= 0xd7a3) || (cp >= 0xf900 && cp <= 0xfaff) ||
    (cp >= 0x1f300 && cp <= 0x1faff)
  )) {
    return 1.0;
  }
  return 0.58;
}

function sanitizePlayerName(raw, fallback) {
  if (typeof raw !== "string") return fallback;
  let cleaned = "";
  let prevSpace = false;
  for (const ch of raw) {
    const cp = ch.codePointAt(0) ?? 0;
    if (cp < 32 || cp === 127) continue;
    if (/\s/.test(ch)) {
      if (!cleaned.length || prevSpace) continue;
      cleaned += " ";
      prevSpace = true;
    } else {
      cleaned += ch;
      prevSpace = false;
    }
  }
  let out = "";
  let em = 0;
  let count = 0;
  for (const ch of cleaned.trim()) {
    if (count >= MAX_PLAYER_NAME_LEN) break;
    const w = playerNameCharEm(ch);
    if (em + w > PLAYER_NAME_BACKEND_MAX_EM + 0.005) break;
    out += ch;
    em += w;
    count += 1;
  }
  const trimmed = out.trim();
  return trimmed.length > 0 ? trimmed : fallback;
}

function sanitizeLabel(raw, fallback, maxLen = 64) {
  if (typeof raw !== "string") return fallback;
  const cleaned = Array.from(raw.replace(/[\r\n\t\x00-\x1f\x7f]+/g, " ").trim())
    .slice(0, maxLen)
    .join("");
  return cleaned.length > 0 ? cleaned : fallback;
}

async function readBoundedText(request, maxBytes) {
  const buf = await request.arrayBuffer();
  if (buf.byteLength > maxBytes) {
    return { error: "payload_too_large" };
  }
  return { text: textDecoder.decode(buf) };
}

function keepHouseNumbers(_key, value, context) {
  // A deck's shuffle state may be a full 64-bit unsigned integer.
  if (typeof value === "number" && !Number.isSafeInteger(value) &&
      /^-?\d+$/.test(context?.source) && typeof JSON.rawJSON === "function") {
    return JSON.rawJSON(context.source);
  }
  return value;
}

async function readJsonBody(request, maxBytes = 64 * 1024) {
  const res = await readBoundedText(request, maxBytes);
  if (res.error) return { error: res.error, status: 413 };
  if (!res.text.trim()) return { data: {} };
  try {
    const parsed = JSON.parse(res.text, maxBytes === MAX_BUNDLE_BYTES ? keepHouseNumbers : undefined);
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

function buildDefaultHouse(houseId, houseName, hostName, adminToken, nowMs) {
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
    invites: [],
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

async function fetchTurnIceServers(env) {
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
  return { iceServers, turnEnabled };
}

async function handleIce(request, env) {
  if (request.method !== "GET" && request.method !== "HEAD") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  if (request.method === "HEAD") {
    return emptyResponse(200);
  }

  const { iceServers, turnEnabled } = await fetchTurnIceServers(env);

  return jsonResponse({
    ok: true,
    iceServers,
    ttl: TURN_TTL_SECONDS,
    turn_enabled: turnEnabled,
  });
}

function getDirectoryStub(env) {
  if (!env?.MANAGED_HOUSE) return null;
  return env.MANAGED_HOUSE.get(env.MANAGED_HOUSE.idFromName(HOUSE_DIRECTORY_DO_KEY));
}

async function dirFetch(env, path, opts = {}) {
  const stub = getDirectoryStub(env);
  if (!stub) return { ok: false, status: 503, error: "storage_unavailable" };
  const method = opts.method || "GET";
  const headers = opts.body !== undefined ? { "Content-Type": "application/json" } : {};
  const res = await stub.fetch(
    new Request(`https://internal.fch${path}`, {
      method,
      headers,
      body: opts.body !== undefined ? JSON.stringify(opts.body) : undefined,
    }),
  );
  const data = await res.json().catch(() => ({}));
  return { ok: res.ok, status: res.status, data };
}

function resolveAuthOrigin(env, fallbackOrigin) {
  if (typeof env?.AUTH_CALLBACK_ORIGIN === "string" && env.AUTH_CALLBACK_ORIGIN.trim()) {
    return env.AUTH_CALLBACK_ORIGIN.trim().replace(/\/+$/, "");
  }
  if (typeof fallbackOrigin === "string") {
    try {
      const u = new URL(fallbackOrigin);
      if (u.hostname === "localhost" || u.hostname === "127.0.0.1") {
        return u.origin;
      }
    } catch {
      // Fall through to canonical relay origin.
    }
  }
  return `https://relay.${HOUSE_BASE_DOMAIN}`;
}

function getAuthProviders(env) {
  return {
    passkey: true,
    apple: true,
    apple_web: Boolean(typeof env?.APPLE_WEB_CLIENT_ID === "string" && env.APPLE_WEB_CLIENT_ID.trim()),
    google: Boolean(
      typeof env?.GOOGLE_OAUTH_CLIENT_ID === "string" &&
        env.GOOGLE_OAUTH_CLIENT_ID.trim() &&
        typeof env?.GOOGLE_OAUTH_CLIENT_SECRET === "string" &&
        env.GOOGLE_OAUTH_CLIENT_SECRET.trim(),
    ),
  };
}

function canonicalHouseUrl(meta, origin) {
  if (meta?.slug) {
    return `https://${meta.slug}.${HOUSE_BASE_DOMAIN}`;
  }
  return `${origin}/v1/managed/${meta.house_id}`;
}

function getKeepAliveTxIds(env) {
  const out = new Set();
  if (typeof env?.APPLE_KEEP_ALIVE_TX_IDS === "string") {
    for (const part of env.APPLE_KEEP_ALIVE_TX_IDS.split(",")) {
      const trimmed = part.trim();
      if (trimmed) out.add(trimmed);
    }
  }
  return out;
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

function currentInvitation(house) {
  if (!house?.game_id) return null;
  return house?.invites?.findLast(i => i && i.code && !i.revoked &&
    (i.expires_at_ms == null || Date.now() < i.expires_at_ms) &&
    (i.max_uses == null || i.uses < i.max_uses));
}

async function provisionManagedHouse(env, origin, opts) {
  const houseId = opts.houseId;
  const houseName = sanitizeLabel(
    opts.name || opts.bundle?.house?.name,
    "Family Card House",
    64,
  );
  const hostName = sanitizePlayerName(opts.hostName, "Host");
  const adminToken = opts.adminToken || randomHex(24);
  const adminTokenHash = await sha256Hex(adminToken);
  const inviteCode = currentInvitation(opts.bundle?.house)?.code || "";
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
    const house = buildDefaultHouse(houseId, houseName, hostName, adminToken, nowMs);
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
        billing_provider: opts.billingProvider || "stripe",
        external_subscription_id: opts.externalSubscriptionId || opts.stripeSubscriptionId || null,
        keep_alive: Boolean(opts.keepAlive),
        idempotent: Boolean(opts.idempotent),
        recover_admin: Boolean(opts.recoverAdmin),
        bundle: bundlePayload,
      }),
    }),
  );

  const initData = await initRes.json();
  if (!initRes.ok) {
    return { ok: false, status: initRes.status, error: initData.error || "provision_failed" };
  }

  const wsOrigin = origin.replace(/^http/i, "ws");
  const effectiveInviteCode = initData.invite_code ?? inviteCode;
  const includeCredentials = !initData.already_existed || Boolean(initData.admin_rotated);
  const effectiveSlug = initData.slug || null;
  const houseUrl = effectiveSlug
    ? `https://${effectiveSlug}.${HOUSE_BASE_DOMAIN}`
    : `${origin}/v1/managed/${houseId}`;
  return {
    ok: true,
    status: initData.already_existed ? 200 : 201,
    data: {
      ok: true,
      house_id: houseId,
      name: initData.name || houseName,
      slug: effectiveSlug,
      house_url: houseUrl,
      keep_alive: Boolean(initData.keep_alive),
      already_existed: Boolean(initData.already_existed),
      ...(includeCredentials
        ? {
            admin_token: adminToken,
            invite_code: effectiveInviteCode || null,
            invite_link: effectiveInviteCode ? `${houseUrl}/join/${effectiveInviteCode}` : null,
          }
        : {}),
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
// Apple StoreKit 2 (JWS ES256 + X.509 DER Chain) & App Store Server Notifications v2
// ---------------------------------------------------------------------------

function readDerNode(bytes, offset, limit = bytes.length) {
  if (offset >= limit) return null;
  const tag = bytes[offset];
  let pos = offset + 1;
  if ((tag & 0x1f) === 0x1f) {
    let count = 0;
    while (pos < limit && count < 4) {
      const b = bytes[pos++];
      count++;
      if ((b & 0x80) === 0) break;
      if (count === 4) return null;
    }
  }
  if (pos >= limit) return null;
  const lenByte = bytes[pos++];
  let contentLen = 0;
  if (lenByte < 0x80) {
    contentLen = lenByte;
  } else {
    const numOctets = lenByte & 0x7f;
    if (numOctets === 0 || numOctets > 4) return null;
    if (pos + numOctets > limit) return null;
    if (bytes[pos] === 0x00) return null;
    for (let i = 0; i < numOctets; i++) {
      contentLen = (contentLen << 8) | bytes[pos++];
    }
    if (contentLen < 0x80) return null;
  }
  const contentStart = pos;
  const end = contentStart + contentLen;
  if (end > limit) return null;
  return {
    tag,
    start: offset,
    contentStart,
    contentLen,
    end,
    raw: bytes.subarray(offset, end),
    content: bytes.subarray(contentStart, end),
  };
}

function readDerChildren(bytes, node) {
  const children = [];
  let pos = node.contentStart;
  while (pos < node.end) {
    const child = readDerNode(bytes, pos, node.end);
    if (!child) return null;
    children.push(child);
    pos = child.end;
  }
  return children;
}

function decodeOid(bytes) {
  if (!bytes || bytes.length === 0) return null;
  const b0 = bytes[0];
  let arcs;
  if (b0 < 40) {
    arcs = [0, b0];
  } else if (b0 < 80) {
    arcs = [1, b0 - 40];
  } else {
    arcs = [2, b0 - 80];
  }
  let val = 0;
  let inArc = false;
  for (let i = 1; i < bytes.length; i++) {
    const b = bytes[i];
    if (!inArc && b === 0x80) return null; // Reject overlong VLQ
    inArc = true;
    if (val > 0x00ffffff) return null;
    val = (val << 7) | (b & 0x7f);
    if ((b & 0x80) === 0) {
      arcs.push(val);
      val = 0;
      inArc = false;
    }
  }
  if (inArc) return null;
  return arcs.join(".");
}

function parseX509Time(node) {
  if (!node || (node.tag !== 0x17 && node.tag !== 0x18)) return null;
  const str = textDecoder.decode(node.content);
  if (node.tag === 0x17) {
    const m = str.match(/^(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z$/);
    if (!m) return null;
    const yy = Number(m[1]);
    const year = yy >= 50 ? 1900 + yy : 2000 + yy;
    const mon = Number(m[2]);
    const day = Number(m[3]);
    const hr = Number(m[4]);
    const min = Number(m[5]);
    const sec = Number(m[6]);
    if (mon < 1 || mon > 12 || day < 1 || day > 31 || hr > 23 || min > 59 || sec > 59) return null;
    return Date.UTC(year, mon - 1, day, hr, min, sec);
  }
  const m = str.match(/^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z$/);
  if (!m) return null;
  const year = Number(m[1]);
  const mon = Number(m[2]);
  const day = Number(m[3]);
  const hr = Number(m[4]);
  const min = Number(m[5]);
  const sec = Number(m[6]);
  if (mon < 1 || mon > 12 || day < 1 || day > 31 || hr > 23 || min > 59 || sec > 59) return null;
  return Date.UTC(year, mon - 1, day, hr, min, sec);
}

function derEcdsaSigToP1363(derBytes, coordLen) {
  const seq = readDerNode(derBytes, 0, derBytes.length);
  if (!seq || seq.tag !== 0x30 || seq.end !== derBytes.length) return null;
  const children = readDerChildren(derBytes, seq);
  if (!children || children.length !== 2) return null;

  const out = new Uint8Array(coordLen * 2);
  for (let i = 0; i < 2; i++) {
    const intNode = children[i];
    if (intNode.tag !== 0x02) return null;
    let val = intNode.content;
    if (val.length === 0) return null;
    if ((val[0] & 0x80) !== 0) return null; // Negative integer invalid
    if (val.length > 1 && val[0] === 0x00) {
      if ((val[1] & 0x80) === 0) return null; // Non-canonical leading zero
      val = val.subarray(1);
    }
    if (val.length === 0 || val.length > coordLen) return null;
    if (val.every((b) => b === 0)) return null;
    out.set(val, i * coordLen + (coordLen - val.length));
  }
  return out;
}

export function parseX509Certificate(derBytes) {
  if (!(derBytes instanceof Uint8Array) || derBytes.byteLength === 0) return null;
  const root = readDerNode(derBytes, 0, derBytes.length);
  if (!root || root.tag !== 0x30 || root.end !== derBytes.length) return null;
  const top = readDerChildren(derBytes, root);
  if (!top || top.length !== 3) return null;

  const [tbsNode, sigAlgNode, sigValNode] = top;
  if (tbsNode.tag !== 0x30 || sigAlgNode.tag !== 0x30 || sigValNode.tag !== 0x03) return null;
  if (sigValNode.content.length < 2 || sigValNode.content[0] !== 0x00) return null;
  const signatureDer = sigValNode.content.subarray(1);

  const sigAlgChildren = readDerChildren(derBytes, sigAlgNode);
  if (!sigAlgChildren || sigAlgChildren.length < 1 || sigAlgChildren[0].tag !== 0x06) return null;
  const signatureAlgorithmOid = decodeOid(sigAlgChildren[0].content);
  const signatureHash = signatureAlgorithmOid ? ECDSA_HASH_BY_OID[signatureAlgorithmOid] || null : null;
  if (!signatureAlgorithmOid || !signatureHash) return null;

  const tbsChildren = readDerChildren(derBytes, tbsNode);
  if (!tbsChildren || tbsChildren.length < 6) return null;
  let idx = 0;
  if (tbsChildren[0].tag === 0xa0) {
    idx = 1;
  }
  if (tbsChildren.length < idx + 6) return null;

  const serialNode = tbsChildren[idx];
  const innerSigAlgNode = tbsChildren[idx + 1];
  const issuerNode = tbsChildren[idx + 2];
  const validityNode = tbsChildren[idx + 3];
  const subjectNode = tbsChildren[idx + 4];
  const spkiNode = tbsChildren[idx + 5];

  if (
    serialNode.tag !== 0x02 ||
    innerSigAlgNode.tag !== 0x30 ||
    issuerNode.tag !== 0x30 ||
    validityNode.tag !== 0x30 ||
    subjectNode.tag !== 0x30 ||
    spkiNode.tag !== 0x30
  ) {
    return null;
  }

  const innerSigChildren = readDerChildren(derBytes, innerSigAlgNode);
  if (!innerSigChildren || innerSigChildren.length < 1 || innerSigChildren[0].tag !== 0x06) {
    return null;
  }
  const innerSigOid = decodeOid(innerSigChildren[0].content);
  if (innerSigOid !== signatureAlgorithmOid) return null;

  const validityChildren = readDerChildren(derBytes, validityNode);
  if (!validityChildren || validityChildren.length !== 2) return null;
  const notBeforeMs = parseX509Time(validityChildren[0]);
  const notAfterMs = parseX509Time(validityChildren[1]);
  if (notBeforeMs === null || notAfterMs === null || notAfterMs < notBeforeMs) return null;

  const spkiChildren = readDerChildren(derBytes, spkiNode);
  if (
    !spkiChildren ||
    spkiChildren.length !== 2 ||
    spkiChildren[0].tag !== 0x30 ||
    spkiChildren[1].tag !== 0x03
  ) {
    return null;
  }
  const spkiAlgChildren = readDerChildren(derBytes, spkiChildren[0]);
  if (
    !spkiAlgChildren ||
    spkiAlgChildren.length < 2 ||
    spkiAlgChildren[0].tag !== 0x06 ||
    spkiAlgChildren[1].tag !== 0x06
  ) {
    return null;
  }
  const keyAlgOid = decodeOid(spkiAlgChildren[0].content);
  if (keyAlgOid !== OID_EC_PUBLIC_KEY) return null;
  const curveOid = decodeOid(spkiAlgChildren[1].content);
  const curveInfo = curveOid ? EC_CURVE_BY_OID[curveOid] || null : null;
  if (!curveInfo) return null;

  let hasBasicConstraints = false;
  let isCa = false;
  for (let i = idx + 6; i < tbsChildren.length; i++) {
    if (tbsChildren[i].tag !== 0xa3) continue;
    const extWrapper = readDerChildren(derBytes, tbsChildren[i]);
    if (!extWrapper || extWrapper.length !== 1 || extWrapper[0].tag !== 0x30) return null;
    const extList = readDerChildren(derBytes, extWrapper[0]);
    if (!extList) return null;
    for (const ext of extList) {
      if (ext.tag !== 0x30) return null;
      const extParts = readDerChildren(derBytes, ext);
      if (!extParts || extParts.length < 2 || extParts[0].tag !== 0x06) return null;
      const extOid = decodeOid(extParts[0].content);
      if (extOid === OID_BASIC_CONSTRAINTS) {
        const extVal = extParts[extParts.length - 1];
        if (extVal.tag !== 0x04) return null;
        const bcSeq = readDerNode(extVal.content, 0, extVal.content.length);
        if (!bcSeq || bcSeq.tag !== 0x30 || bcSeq.end !== extVal.content.length) return null;
        const bcChildren = readDerChildren(extVal.content, bcSeq);
        if (!bcChildren) return null;
        hasBasicConstraints = true;
        if (bcChildren.length > 0 && bcChildren[0].tag === 0x01) {
          isCa = bcChildren[0].content.length === 1 && bcChildren[0].content[0] !== 0x00;
        }
      }
    }
  }

  return {
    raw: derBytes,
    tbsDer: tbsNode.raw,
    issuerDer: issuerNode.raw,
    subjectDer: subjectNode.raw,
    notBeforeMs,
    notAfterMs,
    spkiDer: spkiNode.raw,
    namedCurve: curveInfo.namedCurve,
    coordLen: curveInfo.coordLen,
    signatureAlgorithmOid,
    signatureHash,
    signatureDer,
    hasBasicConstraints,
    isCa,
  };
}

function getTrustedAppleRootPins(env) {
  const pins = new Set([APPLE_ROOT_CA_G3_SHA256]);
  if (env?.APPLE_ALLOW_TEST_ROOT === "true" && typeof env?.APPLE_TRUSTED_ROOT_SHA256 === "string") {
    for (const rawPin of env.APPLE_TRUSTED_ROOT_SHA256.split(",")) {
      const cleaned = rawPin.trim().toLowerCase().replace(/:/g, "");
      if (SHA256_HEX_RE.test(cleaned)) {
        pins.add(cleaned);
      }
    }
  }
  return pins;
}

export async function verifyAppleJws(jws, env) {
  if (typeof jws !== "string" || jws.length === 0 || jws.length > MAX_JWS_BYTES) {
    return { ok: false, status: 401, error: "invalid_jws" };
  }
  const parts = jws.split(".");
  if (parts.length !== 3 || !parts[0] || !parts[1] || !parts[2]) {
    return { ok: false, status: 401, error: "invalid_jws" };
  }
  const [headerB64u, payloadB64u, sigB64u] = parts;
  const headerBytes = base64UrlToBytes(headerB64u);
  const payloadBytes = base64UrlToBytes(payloadB64u);
  const sigBytes = base64UrlToBytes(sigB64u);
  if (!headerBytes || !payloadBytes || !sigBytes) {
    return { ok: false, status: 401, error: "invalid_jws" };
  }

  let header;
  let payload;
  try {
    header = JSON.parse(fatalTextDecoder.decode(headerBytes));
    payload = JSON.parse(fatalTextDecoder.decode(payloadBytes));
  } catch {
    return { ok: false, status: 401, error: "invalid_jws_json" };
  }

  if (
    !header ||
    typeof header !== "object" ||
    Array.isArray(header) ||
    !payload ||
    typeof payload !== "object" ||
    Array.isArray(payload)
  ) {
    return { ok: false, status: 401, error: "invalid_jws_json" };
  }

  if (header.alg !== "ES256") {
    return { ok: false, status: 401, error: "unsupported_jws_alg" };
  }
  if (!Array.isArray(header.x5c) || header.x5c.length < 2 || header.x5c.length > 5) {
    return { ok: false, status: 401, error: "invalid_jws_x5c" };
  }
  if (sigBytes.byteLength !== 64) {
    return { ok: false, status: 401, error: "invalid_jws_signature" };
  }

  const certs = [];
  for (const rawCert of header.x5c) {
    const der = decodeStandardBase64(rawCert);
    if (!der) {
      return { ok: false, status: 401, error: "invalid_jws_certificate" };
    }
    const parsed = parseX509Certificate(der);
    if (!parsed) {
      return { ok: false, status: 401, error: "invalid_jws_certificate" };
    }
    certs.push(parsed);
  }

  // Root pin verification
  const rootCert = certs[certs.length - 1];
  const rootSha256 = await sha256Hex(rootCert.raw);
  const trustedPins = getTrustedAppleRootPins(env);
  let rootPinned = false;
  for (const pin of trustedPins) {
    if (constantTimeEqual(rootSha256, pin)) {
      rootPinned = true;
      break;
    }
  }
  if (!rootPinned) {
    return { ok: false, status: 401, error: "untrusted_root_certificate" };
  }

  // Certificate validity window & CA constraints
  const nowMs = getNowMs(env);
  if (certs[0].hasBasicConstraints && certs[0].isCa) {
    return { ok: false, status: 401, error: "invalid_leaf_certificate" };
  }
  for (let i = 0; i < certs.length; i++) {
    const cert = certs[i];
    if (nowMs < cert.notBeforeMs || nowMs > cert.notAfterMs) {
      return { ok: false, status: 401, error: "expired_certificate" };
    }
    if (i >= 1 && !cert.isCa) {
      return { ok: false, status: 401, error: "invalid_ca_certificate" };
    }
  }

  // Import SPKI public keys for every certificate in the chain
  const pubKeys = [];
  for (const cert of certs) {
    try {
      const key = await crypto.subtle.importKey(
        "spki",
        cert.spkiDer,
        { name: "ECDSA", namedCurve: cert.namedCurve },
        false,
        ["verify"],
      );
      pubKeys.push(key);
    } catch {
      return { ok: false, status: 401, error: "invalid_certificate_key" };
    }
  }

  // Verify issuer/subject linkage & cryptographic signatures along the chain
  for (let i = 0; i < certs.length - 1; i++) {
    const subject = certs[i];
    const issuer = certs[i + 1];
    if (!bytesEqual(subject.issuerDer, issuer.subjectDer)) {
      return { ok: false, status: 401, error: "certificate_chain_mismatch" };
    }
    const p1363Sig = derEcdsaSigToP1363(subject.signatureDer, issuer.coordLen);
    if (!p1363Sig) {
      return { ok: false, status: 401, error: "invalid_certificate_signature" };
    }
    const validLink = await crypto.subtle.verify(
      { name: "ECDSA", hash: subject.signatureHash },
      pubKeys[i + 1],
      p1363Sig,
      subject.tbsDer,
    );
    if (!validLink) {
      return { ok: false, status: 401, error: "invalid_certificate_signature" };
    }
  }

  // Verify root self-signature
  if (!bytesEqual(rootCert.issuerDer, rootCert.subjectDer)) {
    return { ok: false, status: 401, error: "invalid_root_certificate" };
  }
  const rootSigP1363 = derEcdsaSigToP1363(rootCert.signatureDer, rootCert.coordLen);
  if (!rootSigP1363) {
    return { ok: false, status: 401, error: "invalid_root_certificate" };
  }
  const rootValid = await crypto.subtle.verify(
    { name: "ECDSA", hash: rootCert.signatureHash },
    pubKeys[pubKeys.length - 1],
    rootSigP1363,
    rootCert.tbsDer,
  );
  if (!rootValid) {
    return { ok: false, status: 401, error: "invalid_root_certificate" };
  }

  // Verify JWS ES256 signature against leaf P-256 public key
  if (certs[0].namedCurve !== "P-256") {
    return { ok: false, status: 401, error: "invalid_leaf_certificate" };
  }
  const signingInput = textEncoder.encode(`${headerB64u}.${payloadB64u}`);
  const jwsValid = await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" },
    pubKeys[0],
    sigBytes,
    signingInput,
  );
  if (!jwsValid) {
    return { ok: false, status: 401, error: "invalid_jws_signature" };
  }

  return { ok: true, header, payload, rootSha256 };
}

export async function deriveAppleHouseId(originalTransactionId) {
  const hash = await sha256Hex(`apple:${originalTransactionId}`);
  return `fch_ap_${hash.slice(0, 16)}`;
}

export async function deriveGoogleHouseId(purchaseToken) {
  const hash = await sha256Hex(`google:${purchaseToken}`);
  return `fch_gp_${hash.slice(0, 16)}`;
}

function mapAppleNotificationStatus(notificationType, subtype) {
  switch (notificationType) {
    case "SUBSCRIBED":
    case "DID_RENEW":
    case "OFFER_REDEEMED":
    case "RENEWAL_EXTENDED":
    case "REFUND_REVERSED":
      return "active";
    case "DID_FAIL_TO_RENEW":
      return "past_due";
    case "EXPIRED":
    case "GRACE_PERIOD_EXPIRED":
    case "REVOKE":
    case "REFUND":
      return "canceled";
    case "DID_CHANGE_RENEWAL_STATUS":
      if (subtype === "AUTO_RENEW_DISABLED") return "ending";
      if (subtype === "AUTO_RENEW_ENABLED") return "active";
      return null;
    default:
      return null;
  }
}

async function handleAppleProvision(request, url, env) {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  if (!env?.MANAGED_HOUSE) {
    return jsonResponse({ ok: false, error: "storage_unavailable" }, 503);
  }

  const parsed = await readJsonBody(request, MAX_BUNDLE_BYTES);
  if (parsed.error) {
    return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
  }
  const body = parsed.data;

  if (typeof body.signed_transaction !== "string" || !body.signed_transaction.trim()) {
    return jsonResponse({ ok: false, error: "missing_signed_transaction" }, 400);
  }

  const verified = await verifyAppleJws(body.signed_transaction.trim(), env);
  if (!verified.ok) {
    return jsonResponse({ ok: false, error: verified.error }, verified.status);
  }

  const tx = verified.payload;
  const expectedBundleId = env?.APPLE_BUNDLE_ID || DEFAULT_APPLE_BUNDLE_ID;
  const expectedProductId = env?.APPLE_CLOUD_PRODUCT_ID || DEFAULT_APPLE_CLOUD_PRODUCT_ID;

  if (tx.bundleId !== expectedBundleId) {
    return jsonResponse({ ok: false, error: "invalid_bundle_id" }, 403);
  }
  if (tx.productId !== expectedProductId) {
    return jsonResponse({ ok: false, error: "invalid_product_id" }, 403);
  }

  if (tx.environment === "Xcode" && env?.APPLE_ALLOW_TEST_ROOT !== "true") {
    return jsonResponse({ ok: false, error: "xcode_environment_not_allowed" }, 403);
  }
  if (
    tx.environment === "Sandbox" &&
    (env?.APPLE_ALLOW_SANDBOX === "false" || body.allow_sandbox === false)
  ) {
    return jsonResponse({ ok: false, error: "sandbox_not_allowed" }, 403);
  }

  const origTxId =
    typeof tx.originalTransactionId === "string" ? tx.originalTransactionId.trim() : "";
  if (!origTxId) {
    return jsonResponse({ ok: false, error: "missing_original_transaction_id" }, 403);
  }

  if (tx.revocationDate !== undefined && tx.revocationDate !== null) {
    return jsonResponse({ ok: false, error: "transaction_revoked" }, 403);
  }

  const nowMs = getNowMs(env);
  const isKeepAliveSandbox =
    tx.environment === "Sandbox" &&
    (env?.APPLE_SANDBOX_KEEP_ALIVE === "true" || getKeepAliveTxIds(env).has(origTxId));

  if (
    !isKeepAliveSandbox &&
    (typeof tx.expiresDate !== "number" || !Number.isFinite(tx.expiresDate) || tx.expiresDate <= nowMs)
  ) {
    return jsonResponse({ ok: false, error: "subscription_expired" }, 403);
  }

  const houseId = await deriveAppleHouseId(origTxId);
  const provisioned = await provisionManagedHouse(env, url.origin, {
    houseId,
    name: body.name,
    hostName: body.host_name,
    bundle: body.bundle || null,
    billingProvider: "apple",
    externalSubscriptionId: origTxId,
    keepAlive: isKeepAliveSandbox,
    idempotent: true,
    recoverAdmin: true,
  });

  if (!provisioned.ok) {
    return jsonResponse({ ok: false, error: provisioned.error }, provisioned.status);
  }

  return jsonResponse(
    {
      ...provisioned.data,
      expires_at_ms: Number.isFinite(tx.expiresDate) ? Math.floor(tx.expiresDate) : nowMs + 30 * 86_400_000,
    },
    provisioned.status,
  );
}

async function handleAppleNotifications(request, env) {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  if (!env?.MANAGED_HOUSE) {
    return jsonResponse({ ok: false, error: "storage_unavailable" }, 503);
  }

  const parsed = await readJsonBody(request, 256 * 1024);
  if (parsed.error) {
    return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
  }
  const body = parsed.data;

  if (typeof body.signedPayload !== "string" || !body.signedPayload.trim()) {
    return jsonResponse({ ok: false, error: "missing_signed_payload" }, 400);
  }

  const outer = await verifyAppleJws(body.signedPayload.trim(), env);
  if (!outer.ok) {
    return jsonResponse({ ok: false, error: outer.error }, outer.status);
  }

  const notif = outer.payload;
  const notificationType = typeof notif.notificationType === "string" ? notif.notificationType : "";
  const subtype = typeof notif.subtype === "string" ? notif.subtype : null;
  const data = notif.data;

  if (!notificationType) {
    return jsonResponse({ ok: false, error: "invalid_apple_notification" }, 400);
  }

  const expectedBundleId = env?.APPLE_BUNDLE_ID || DEFAULT_APPLE_BUNDLE_ID;
  const expectedProductId = env?.APPLE_CLOUD_PRODUCT_ID || DEFAULT_APPLE_CLOUD_PRODUCT_ID;

  if (data && typeof data === "object" && data.bundleId && data.bundleId !== expectedBundleId) {
    return jsonResponse({ ok: false, error: "invalid_bundle_id" }, 403);
  }

  if (notificationType === "TEST" && !data?.signedTransactionInfo) {
    return jsonResponse({ ok: true, notification_type: "TEST", ignored: true });
  }

  if (
    !data ||
    typeof data !== "object" ||
    typeof data.signedTransactionInfo !== "string" ||
    !data.signedTransactionInfo.trim()
  ) {
    return jsonResponse({ ok: false, error: "missing_signed_transaction_info" }, 400);
  }

  const inner = await verifyAppleJws(data.signedTransactionInfo.trim(), env);
  if (!inner.ok) {
    return jsonResponse({ ok: false, error: inner.error }, inner.status);
  }

  const tx = inner.payload;
  if (tx.bundleId !== expectedBundleId) {
    return jsonResponse({ ok: false, error: "invalid_bundle_id" }, 403);
  }
  if (tx.productId !== expectedProductId) {
    return jsonResponse({ ok: false, error: "invalid_product_id" }, 403);
  }

  const origTxId =
    typeof tx.originalTransactionId === "string" ? tx.originalTransactionId.trim() : "";
  if (!origTxId) {
    return jsonResponse({ ok: false, error: "missing_original_transaction_id" }, 400);
  }

  const houseId = await deriveAppleHouseId(origTxId);
  const status = mapAppleNotificationStatus(notificationType, subtype);
  if (!status) {
    return jsonResponse({
      ok: true,
      house_id: houseId,
      notification_type: notificationType,
      ignored: true,
    });
  }

  const stub = env.MANAGED_HOUSE.get(env.MANAGED_HOUSE.idFromName(houseId));
  const statusRes = await stub.fetch(
    new Request("https://internal.fch/internal/subscription-status", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        status,
        billing_provider: "apple",
        external_subscription_id: origTxId,
        notification_type: notificationType,
      }),
    }),
  );

  if (statusRes.status === 404) {
    return jsonResponse({
      ok: true,
      house_id: houseId,
      status,
      house_found: false,
    });
  }

  if (!statusRes.ok) {
    return jsonResponse({ ok: false, error: "status_update_failed" }, statusRes.status);
  }

  const statusData = await statusRes.json().catch(() => ({}));
  return jsonResponse({
    ok: true,
    house_id: houseId,
    status: statusData.status || status,
    ...(statusData.kept_alive ? { kept_alive: true } : {}),
  });
}

// ---------------------------------------------------------------------------
// Google Play Billing (OAuth2 RS256 + subscriptionsv2.get) & RTDN Pub/Sub
// ---------------------------------------------------------------------------

function pemToDerBytes(pem) {
  if (typeof pem !== "string") return null;
  const cleaned = pem
    .replace(/-----BEGIN [^-]+-----/g, "")
    .replace(/-----END [^-]+-----/g, "")
    .replace(/\s+/g, "");
  return decodeStandardBase64(cleaned);
}

async function getGoogleAccessToken(serviceAccount, env) {
  const tokenUri = serviceAccount.token_uri || "https://oauth2.googleapis.com/token";
  if (!validateHttpsUrl(tokenUri, "")) {
    return { ok: false, status: 503, error: "invalid_google_service_account" };
  }
  const pkcs8Der = pemToDerBytes(serviceAccount.private_key);
  if (!pkcs8Der || typeof serviceAccount.client_email !== "string" || !serviceAccount.client_email) {
    return { ok: false, status: 503, error: "invalid_google_service_account" };
  }

  let privateKey;
  try {
    privateKey = await crypto.subtle.importKey(
      "pkcs8",
      pkcs8Der,
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["sign"],
    );
  } catch {
    return { ok: false, status: 503, error: "invalid_google_service_account" };
  }

  const nowSec = getNowSec(env);
  const headerB64u = bytesToBase64Url(textEncoder.encode(JSON.stringify({ alg: "RS256", typ: "JWT" })));
  const claimsB64u = bytesToBase64Url(
    textEncoder.encode(
      JSON.stringify({
        iss: serviceAccount.client_email,
        scope: "https://www.googleapis.com/auth/androidpublisher",
        aud: tokenUri,
        iat: nowSec,
        exp: nowSec + 3600,
      }),
    ),
  );
  const signingInput = textEncoder.encode(`${headerB64u}.${claimsB64u}`);
  const sigBuf = await crypto.subtle.sign({ name: "RSASSA-PKCS1-v1_5" }, privateKey, signingInput);
  const assertion = `${headerB64u}.${claimsB64u}.${bytesToBase64Url(new Uint8Array(sigBuf))}`;

  const fetcher = getFetcher(env);
  let res;
  try {
    res = await fetcher(tokenUri, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
        assertion,
      }).toString(),
    });
  } catch {
    return { ok: false, status: 502, error: "google_oauth_network_error" };
  }

  let data = null;
  try {
    data = await res.json();
  } catch {
    data = null;
  }

  if (!res.ok || typeof data?.access_token !== "string" || !data.access_token) {
    return { ok: false, status: 502, error: "google_oauth_error" };
  }
  return { ok: true, accessToken: data.access_token };
}

async function verifyGooglePurchase(purchaseToken, subscriptionId, packageName, env) {
  const nowMs = getNowMs(env);

  if (typeof env?.__TEST_VERIFY_GOOGLE_PURCHASE === "function") {
    return env.__TEST_VERIFY_GOOGLE_PURCHASE({ purchaseToken, subscriptionId, packageName, nowMs });
  }

  if (typeof env?.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON === "string" && env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON.trim()) {
    let serviceAccount;
    try {
      serviceAccount = JSON.parse(env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON);
    } catch {
      return { ok: false, status: 503, error: "invalid_google_service_account" };
    }
    const tokenRes = await getGoogleAccessToken(serviceAccount, env);
    if (!tokenRes.ok) return tokenRes;

    const apiUrl = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(packageName)}/purchases/subscriptionsv2/tokens/${encodeURIComponent(purchaseToken)}`;
    const fetcher = getFetcher(env);
    let res;
    try {
      res = await fetcher(apiUrl, {
        method: "GET",
        headers: {
          Authorization: `Bearer ${tokenRes.accessToken}`,
          Accept: "application/json",
        },
      });
    } catch {
      return { ok: false, status: 502, error: "google_play_network_error" };
    }

    if (res.status === 400 || res.status === 404) {
      return { ok: false, status: 401, error: "invalid_purchase_token" };
    }
    if (res.status === 410) {
      return { ok: false, status: 403, error: "subscription_expired" };
    }

    let data = null;
    try {
      data = await res.json();
    } catch {
      data = null;
    }
    if (!res.ok || !data || typeof data !== "object") {
      return { ok: false, status: 502, error: "google_play_api_error" };
    }

    const lineItems = Array.isArray(data.lineItems) ? data.lineItems : [];
    const matchedItem = lineItems.find((item) => item && item.productId === subscriptionId);
    if (!matchedItem) {
      return { ok: false, status: 403, error: "invalid_product_id" };
    }

    const expiryStr = matchedItem?.expiryTime || null;
    const expiresAtMs = typeof expiryStr === "string" ? Date.parse(expiryStr) : NaN;
    const state = data.subscriptionState || "";

    if (state === "SUBSCRIPTION_STATE_EXPIRED") {
      return { ok: false, status: 403, error: "subscription_expired" };
    }
    if (
      state !== "SUBSCRIPTION_STATE_ACTIVE" &&
      state !== "SUBSCRIPTION_STATE_IN_GRACE_PERIOD" &&
      state !== "SUBSCRIPTION_STATE_CANCELED"
    ) {
      return { ok: false, status: 403, error: "subscription_not_active" };
    }
    if (!Number.isFinite(expiresAtMs) || expiresAtMs <= nowMs) {
      return { ok: false, status: 403, error: "subscription_expired" };
    }

    return { ok: true, expiresAtMs: Math.floor(expiresAtMs), state };
  }

  if (typeof env?.GOOGLE_PLAY_TEST_TOKEN_SECRET === "string" && env.GOOGLE_PLAY_TEST_TOKEN_SECRET) {
    const parts = purchaseToken.split(".");
    if (parts.length !== 3 || parts[0] !== "test" || !parts[1] || !SHA256_HEX_RE.test(parts[2])) {
      return { ok: false, status: 401, error: "invalid_purchase_token" };
    }
    const expectedSig = await hmacSha256Hex(env.GOOGLE_PLAY_TEST_TOKEN_SECRET, parts[1]);
    if (!constantTimeEqual(expectedSig, parts[2].toLowerCase())) {
      return { ok: false, status: 401, error: "invalid_purchase_token" };
    }
    const payloadBytes = base64UrlToBytes(parts[1]);
    if (!payloadBytes) {
      return { ok: false, status: 401, error: "invalid_purchase_token" };
    }
    let claims;
    try {
      claims = JSON.parse(fatalTextDecoder.decode(payloadBytes));
    } catch {
      return { ok: false, status: 401, error: "invalid_purchase_token" };
    }
    if (!claims || typeof claims !== "object") {
      return { ok: false, status: 401, error: "invalid_purchase_token" };
    }
    if (claims.package_name && claims.package_name !== packageName) {
      return { ok: false, status: 403, error: "invalid_package_name" };
    }
    if (claims.product_id && claims.product_id !== subscriptionId) {
      return { ok: false, status: 403, error: "invalid_product_id" };
    }
    if (claims.revoked) {
      return { ok: false, status: 403, error: "subscription_revoked" };
    }
    if (claims.state && claims.state !== "SUBSCRIPTION_STATE_ACTIVE" && claims.state !== "SUBSCRIPTION_STATE_IN_GRACE_PERIOD") {
      return { ok: false, status: 403, error: "subscription_not_active" };
    }
    if (
      typeof claims.expires_at_ms !== "number" ||
      !Number.isFinite(claims.expires_at_ms) ||
      claims.expires_at_ms <= nowMs
    ) {
      return { ok: false, status: 403, error: "subscription_expired" };
    }
    return {
      ok: true,
      expiresAtMs: Math.floor(claims.expires_at_ms),
      state: claims.state || "SUBSCRIPTION_STATE_ACTIVE",
    };
  }

  return { ok: false, status: 503, error: "google_play_billing_not_configured" };
}

async function handleGoogleProvision(request, url, env) {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  if (!env?.MANAGED_HOUSE) {
    return jsonResponse({ ok: false, error: "storage_unavailable" }, 503);
  }
  if (
    !(typeof env?.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON === "string" && env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON.trim()) &&
    !(typeof env?.GOOGLE_PLAY_TEST_TOKEN_SECRET === "string" && env.GOOGLE_PLAY_TEST_TOKEN_SECRET) &&
    typeof env?.__TEST_VERIFY_GOOGLE_PURCHASE !== "function"
  ) {
    return jsonResponse({ ok: false, error: "google_play_billing_not_configured" }, 503);
  }

  const parsed = await readJsonBody(request, MAX_BUNDLE_BYTES);
  if (parsed.error) {
    return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
  }
  const body = parsed.data;

  const purchaseToken =
    typeof body.purchase_token === "string" ? body.purchase_token.trim() : "";
  if (!purchaseToken) {
    return jsonResponse({ ok: false, error: "missing_purchase_token" }, 400);
  }
  if (purchaseToken.length < 8 || purchaseToken.length > 2048 || /\s/.test(purchaseToken)) {
    return jsonResponse({ ok: false, error: "invalid_purchase_token" }, 400);
  }

  const expectedProductId = env?.GOOGLE_CLOUD_PRODUCT_ID || DEFAULT_GOOGLE_CLOUD_PRODUCT_ID;
  const expectedPackageName = env?.GOOGLE_PACKAGE_NAME || DEFAULT_GOOGLE_PACKAGE_NAME;

  const subscriptionId =
    typeof body.subscription_id === "string" ? body.subscription_id.trim() : "";
  if (!subscriptionId) {
    return jsonResponse({ ok: false, error: "missing_subscription_id" }, 400);
  }
  if (subscriptionId !== expectedProductId) {
    return jsonResponse({ ok: false, error: "invalid_product_id" }, 403);
  }

  const packageName =
    typeof body.package_name === "string" && body.package_name.trim()
      ? body.package_name.trim()
      : expectedPackageName;
  if (packageName !== expectedPackageName) {
    return jsonResponse({ ok: false, error: "invalid_package_name" }, 403);
  }

  const verified = await verifyGooglePurchase(purchaseToken, subscriptionId, packageName, env);
  if (!verified.ok) {
    return jsonResponse({ ok: false, error: verified.error }, verified.status);
  }

  const houseId = await deriveGoogleHouseId(purchaseToken);
  const provisioned = await provisionManagedHouse(env, url.origin, {
    houseId,
    name: body.name,
    hostName: body.host_name,
    bundle: body.bundle || null,
    billingProvider: "google",
    externalSubscriptionId: purchaseToken,
    idempotent: true,
    recoverAdmin: true,
  });

  if (!provisioned.ok) {
    return jsonResponse({ ok: false, error: provisioned.error }, provisioned.status);
  }

  return jsonResponse(
    {
      ...provisioned.data,
      expires_at_ms: verified.expiresAtMs,
    },
    provisioned.status,
  );
}

function mapGoogleRtdnStatus(notificationType) {
  switch (notificationType) {
    case 1: // SUBSCRIPTION_RECOVERED
    case 2: // SUBSCRIPTION_RENEWED
    case 4: // SUBSCRIPTION_PURCHASED
    case 7: // SUBSCRIPTION_RESTARTED
      return "active";
    case 3: // SUBSCRIPTION_CANCELED
    case 12: // SUBSCRIPTION_REVOKED
    case 13: // SUBSCRIPTION_EXPIRED
      return "canceled";
    case 5: // SUBSCRIPTION_ON_HOLD
    case 6: // SUBSCRIPTION_IN_GRACE_PERIOD
      return "past_due";
    default:
      return null;
  }
}

async function handleGoogleRtdn(request, url, env) {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  if (!env?.MANAGED_HOUSE) {
    return jsonResponse({ ok: false, error: "storage_unavailable" }, 503);
  }

  const expectedToken = env?.GOOGLE_RTDN_TOKEN || "";
  if (expectedToken) {
    const provided = extractBearerToken(request) || url.searchParams.get("token") || "";
    if (!provided) {
      return jsonResponse({ ok: false, error: "missing_auth" }, 401);
    }
    if (!constantTimeEqual(provided, expectedToken)) {
      return jsonResponse({ ok: false, error: "forbidden" }, 403);
    }
  }

  const parsed = await readJsonBody(request, MAX_RTDN_BODY_BYTES);
  if (parsed.error) {
    return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
  }
  const body = parsed.data;
  const rawData = body.message?.data;
  if (typeof rawData !== "string" || !rawData.trim()) {
    return jsonResponse({ ok: false, error: "invalid_pubsub_message" }, 400);
  }

  const decodedBytes =
    decodeStandardBase64(rawData) || base64UrlToBytes(rawData.trim());
  if (!decodedBytes) {
    return jsonResponse({ ok: false, error: "invalid_rtdn_payload" }, 400);
  }

  let notification;
  try {
    notification = JSON.parse(fatalTextDecoder.decode(decodedBytes));
  } catch {
    return jsonResponse({ ok: false, error: "invalid_rtdn_payload" }, 400);
  }

  if (!notification || typeof notification !== "object" || Array.isArray(notification)) {
    return jsonResponse({ ok: false, error: "invalid_rtdn_payload" }, 400);
  }

  const expectedPackageName = env?.GOOGLE_PACKAGE_NAME || DEFAULT_GOOGLE_PACKAGE_NAME;
  const expectedProductId = env?.GOOGLE_CLOUD_PRODUCT_ID || DEFAULT_GOOGLE_CLOUD_PRODUCT_ID;

  if (notification.packageName && notification.packageName !== expectedPackageName) {
    return jsonResponse({ ok: false, error: "invalid_package_name" }, 403);
  }

  if (notification.testNotification && !notification.subscriptionNotification) {
    return jsonResponse({ ok: true, ignored: true, test: true });
  }

  const subNotif = notification.subscriptionNotification;
  if (!subNotif || typeof subNotif !== "object") {
    return jsonResponse({ ok: true, ignored: true });
  }

  if (subNotif.subscriptionId && subNotif.subscriptionId !== expectedProductId) {
    return jsonResponse({ ok: false, error: "invalid_product_id" }, 403);
  }

  const purchaseToken =
    typeof subNotif.purchaseToken === "string" ? subNotif.purchaseToken.trim() : "";
  if (!purchaseToken) {
    return jsonResponse({ ok: false, error: "missing_purchase_token" }, 400);
  }

  const houseId = await deriveGoogleHouseId(purchaseToken);
  const status = mapGoogleRtdnStatus(subNotif.notificationType);
  if (!status) {
    return jsonResponse({
      ok: true,
      house_id: houseId,
      notification_type: subNotif.notificationType,
      ignored: true,
    });
  }

  const stub = env.MANAGED_HOUSE.get(env.MANAGED_HOUSE.idFromName(houseId));
  const statusRes = await stub.fetch(
    new Request("https://internal.fch/internal/subscription-status", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        status,
        billing_provider: "google",
        external_subscription_id: purchaseToken,
      }),
    }),
  );

  if (statusRes.status === 404) {
    return jsonResponse({
      ok: true,
      house_id: houseId,
      status,
      house_found: false,
    });
  }

  if (!statusRes.ok) {
    return jsonResponse({ ok: false, error: "status_update_failed" }, statusRes.status);
  }

  return jsonResponse({
    ok: true,
    house_id: houseId,
    status,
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

function getBetaStub(env, platform) {
  if (!env?.MANAGED_HOUSE) return null;
  const cfg = BETA_PLATFORMS[platform];
  if (!cfg) return null;
  return env.MANAGED_HOUSE.get(env.MANAGED_HOUSE.idFromName(cfg.doKey));
}

function isAppleTestFlightConfigured(env) {
  return Boolean(
    typeof env?.ASC_KEY_ID === "string" &&
      env.ASC_KEY_ID.trim() &&
      typeof env?.ASC_ISSUER_ID === "string" &&
      env.ASC_ISSUER_ID.trim() &&
      typeof env?.ASC_PRIVATE_KEY_PEM === "string" &&
      env.ASC_PRIVATE_KEY_PEM.trim() &&
      typeof env?.ASC_BETA_GROUP_ID === "string" &&
      env.ASC_BETA_GROUP_ID.trim(),
  );
}

async function createAppleConnectJwt(env) {
  const keyId = env.ASC_KEY_ID.trim();
  const issuerId = env.ASC_ISSUER_ID.trim();
  const pkcs8Der = pemToDerBytes(env.ASC_PRIVATE_KEY_PEM.replace(/\\n/g, "\n"));
  if (!pkcs8Der) {
    return { ok: false, status: 503, error: "invalid_asc_private_key" };
  }
  let privateKey;
  try {
    privateKey = await crypto.subtle.importKey(
      "pkcs8",
      pkcs8Der,
      { name: "ECDSA", namedCurve: "P-256" },
      false,
      ["sign"],
    );
  } catch {
    return { ok: false, status: 503, error: "invalid_asc_private_key" };
  }

  const nowSec = getNowSec(env);
  const headerB64u = bytesToBase64Url(
    textEncoder.encode(JSON.stringify({ alg: "ES256", kid: keyId, typ: "JWT" })),
  );
  const claimsB64u = bytesToBase64Url(
    textEncoder.encode(
      JSON.stringify({
        iss: issuerId,
        iat: nowSec,
        exp: nowSec + 900,
        aud: "appstoreconnect-v1",
      }),
    ),
  );
  const signingInput = textEncoder.encode(`${headerB64u}.${claimsB64u}`);
  const sigBuf = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    privateKey,
    signingInput,
  );
  return {
    ok: true,
    token: `${headerB64u}.${claimsB64u}.${bytesToBase64Url(new Uint8Array(sigBuf))}`,
  };
}

async function inviteAppleTestFlightTester(email, env) {
  const jwtRes = await createAppleConnectJwt(env);
  if (!jwtRes.ok) return jwtRes;

  const betaGroupId = env.ASC_BETA_GROUP_ID.trim();
  const appId = typeof env?.ASC_APP_ID === "string" ? env.ASC_APP_ID.trim() : "";
  const fetcher = getFetcher(env);
  const headers = {
    Authorization: `Bearer ${jwtRes.token}`,
    "Content-Type": "application/json",
    Accept: "application/json",
  };

  let res;
  try {
    res = await fetcher(`${ASC_API_BASE}/v1/betaTesters`, {
      method: "POST",
      headers,
      body: JSON.stringify({
        data: {
          type: "betaTesters",
          attributes: { email },
          relationships: {
            betaGroups: {
              data: [{ type: "betaGroups", id: betaGroupId }],
            },
          },
        },
      }),
    });
  } catch {
    return { ok: false, status: 502, error: "apple_invite_failed" };
  }

  if (res.ok) {
    return { ok: true, status: 201, already_tester: false };
  }

  let errBody = null;
  try {
    errBody = await res.json();
  } catch {
    errBody = null;
  }
  const errDetail = Array.isArray(errBody?.errors)
    ? errBody.errors.map((e) => `${e?.code || ""} ${e?.title || ""} ${e?.detail || ""}`).join(" ")
    : "";

  // Tester already exists in App Store Connect — ensure group membership and resend invite if still pending.
  if (res.status === 409 || (res.status === 422 && /already|exist/i.test(errDetail))) {
    let lookupRes;
    try {
      lookupRes = await fetcher(
        `${ASC_API_BASE}/v1/betaTesters?filter%5Bemail%5D=${encodeURIComponent(email)}&limit=1`,
        {
          method: "GET",
          headers: { Authorization: `Bearer ${jwtRes.token}`, Accept: "application/json" },
        },
      );
    } catch {
      return { ok: false, status: 502, error: "apple_invite_failed" };
    }
    if (!lookupRes.ok) {
      return { ok: false, status: 502, error: "apple_invite_failed" };
    }
    const lookupJson = await lookupRes.json().catch(() => null);
    const testerId = lookupJson?.data?.[0]?.id;
    if (!testerId) {
      return { ok: false, status: 502, error: "apple_invite_failed" };
    }

    let attachRes;
    try {
      attachRes = await fetcher(
        `${ASC_API_BASE}/v1/betaGroups/${encodeURIComponent(betaGroupId)}/relationships/betaTesters`,
        {
          method: "POST",
          headers,
          body: JSON.stringify({ data: [{ type: "betaTesters", id: testerId }] }),
        },
      );
    } catch {
      return { ok: false, status: 502, error: "apple_invite_failed" };
    }
    if (!attachRes.ok && attachRes.status !== 409) {
      return { ok: false, status: 502, error: "apple_invite_failed" };
    }

    if (appId) {
      try {
        await fetcher(`${ASC_API_BASE}/v1/betaTesterInvitations`, {
          method: "POST",
          headers,
          body: JSON.stringify({
            data: {
              type: "betaTesterInvitations",
              relationships: {
                app: { data: { type: "apps", id: appId } },
                betaTester: { data: { type: "betaTesters", id: testerId } },
              },
            },
          }),
        });
      } catch {
        // Non-fatal: tester is in the group; resend fails only if already accepted or transient.
      }
    }
    return { ok: true, status: 200, already_tester: true };
  }

  if (res.status === 400 || res.status === 422) {
    return { ok: false, status: 400, error: "invalid_email" };
  }
  return { ok: false, status: 502, error: "apple_invite_failed" };
}

async function handleBetaRequest(request, env, platform) {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  const cfg = BETA_PLATFORMS[platform];
  const stub = getBetaStub(env, platform);
  if (!cfg || !stub) {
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

  const nowMs = getNowMs(env);
  const autoInviteIos = platform === "ios" && isAppleTestFlightConfigured(env);

  if (autoInviteIos) {
    const maxPerHour =
      Number.isInteger(env?.__TEST_MAX_IOS_INVITES_PER_HOUR) && env.__TEST_MAX_IOS_INVITES_PER_HOUR > 0
        ? env.__TEST_MAX_IOS_INVITES_PER_HOUR
        : MAX_IOS_INVITES_PER_HOUR;
    const checkRes = await stub.fetch(
      new Request(`https://internal.fch${cfg.internalPrefix}/check`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email,
          now_ms: nowMs,
          window_ms: IOS_INVITE_RATE_WINDOW_MS,
          max_per_window: maxPerHour,
        }),
      }),
    );
    const checkData = await checkRes.json();
    if (!checkRes.ok) {
      return jsonResponse(checkData, checkRes.status);
    }
    if (checkData.already_added) {
      return jsonResponse({
        ok: true,
        email,
        status: "added",
        invited: true,
        already_requested: true,
      });
    }

    const inviteRes = await inviteAppleTestFlightTester(email, env);
    if (!inviteRes.ok) {
      return jsonResponse({ ok: false, error: inviteRes.error }, inviteRes.status);
    }

    const recordRes = await stub.fetch(
      new Request(`https://internal.fch${cfg.internalPrefix}/request`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, initial_status: "added", now_ms: nowMs }),
      }),
    );
    const recordData = await recordRes.json();
    if (recordRes.ok && !recordData.already_requested && env?.BETA_NOTIFY_WEBHOOK_URL) {
      try {
        const fetcher = getFetcher(env);
        await fetcher(env.BETA_NOTIFY_WEBHOOK_URL, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ event: cfg.webhookEvent, email, invited: true }),
        });
      } catch {
        // Invite succeeded and is recorded even if optional webhook fails.
      }
    }
    return jsonResponse(
      {
        ok: true,
        email,
        status: "added",
        invited: true,
        already_requested: false,
      },
      inviteRes.status,
    );
  }

  const res = await stub.fetch(
    new Request(`https://internal.fch${cfg.internalPrefix}/request`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email, now_ms: nowMs }),
    }),
  );
  const data = await res.json();
  if (res.ok && !data.already_requested && env?.BETA_NOTIFY_WEBHOOK_URL) {
    try {
      const fetcher = getFetcher(env);
      await fetcher(env.BETA_NOTIFY_WEBHOOK_URL, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ event: cfg.webhookEvent, email }),
      });
    } catch {
      // Request is durably stored even if optional webhook fails.
    }
  }
  return jsonResponse(data, res.status);
}

async function handleBetaList(request, url, env, platform) {
  if (request.method !== "GET") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  const auth = verifyBetaAdminAuth(request, env);
  if (!auth.ok) {
    return jsonResponse({ ok: false, error: auth.error }, auth.status);
  }
  const cfg = BETA_PLATFORMS[platform];
  const stub = getBetaStub(env, platform);
  if (!cfg || !stub) {
    return jsonResponse({ ok: false, error: "storage_unavailable" }, 503);
  }
  const statusFilter = url.searchParams.get("status") || "pending";
  return stub.fetch(
    new Request(
      `https://internal.fch${cfg.internalPrefix}/requests?status=${encodeURIComponent(statusFilter)}`,
      { method: "GET" },
    ),
  );
}

async function handleBetaMarkAdded(request, env, platform) {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  const auth = verifyBetaAdminAuth(request, env);
  if (!auth.ok) {
    return jsonResponse({ ok: false, error: auth.error }, auth.status);
  }
  const cfg = BETA_PLATFORMS[platform];
  const stub = getBetaStub(env, platform);
  if (!cfg || !stub) {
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
    new Request(`https://internal.fch${cfg.internalPrefix}/mark-added`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ emails }),
    }),
  );
}

// ---------------------------------------------------------------------------
// House Slugs & OAuth (Sign in with Apple + Sign in with Google)
// ---------------------------------------------------------------------------

async function resolveHouseTarget(env, rawHouse) {
  if (typeof rawHouse !== "string" || !rawHouse.trim()) return null;
  const trimmed = rawHouse.trim();
  if (HOUSE_ID_RE.test(trimmed)) {
    const rev = await dirFetch(env, `/internal/dir/house-slug/${encodeURIComponent(trimmed)}`);
    return {
      houseId: trimmed,
      slug: rev.ok && rev.data?.slug ? rev.data.slug : null,
    };
  }
  const normalized = normalizeHouseSlug(trimmed);
  if (!normalized) return null;
  const lookup = await dirFetch(env, `/internal/dir/slug/${encodeURIComponent(normalized)}`);
  if (lookup.ok && lookup.data?.found && lookup.data?.house_id) {
    return { houseId: lookup.data.house_id, slug: normalized };
  }
  return null;
}

function resolveSafeReturnBase(env, requestOrigin, houseId, slug, requestedOrigin) {
  if (env?.ALLOW_LOCAL_WEBAUTHN === "true" && typeof requestedOrigin === "string") {
    try {
      const u = new URL(requestedOrigin);
      if (u.protocol === "http:" && (u.hostname === "localhost" || u.hostname === "127.0.0.1")) {
        return `${u.origin}/v1/managed/${houseId}/`;
      }
    } catch {
      // Ignore invalid origin.
    }
  }
  if (slug) {
    return `https://${slug}.${HOUSE_BASE_DOMAIN}/`;
  }
  return `${resolveAuthOrigin(env, requestOrigin)}/v1/managed/${houseId}/`;
}

function redirectResponse(location, status = 302) {
  return new Response(null, {
    status,
    headers: {
      Location: location,
      "Cache-Control": "no-store",
      "Referrer-Policy": "no-referrer",
    },
  });
}

function authErrorRedirect(platform, returnBase, houseParam, provider, errorCode) {
  const safeErr = encodeURIComponent(errorCode || "auth_failed");
  if (platform === "ios") {
    return redirectResponse(
      `familycardhouse://auth?error=${safeErr}&house=${encodeURIComponent(houseParam || "")}&provider=${encodeURIComponent(provider)}`,
      302,
    );
  }
  return redirectResponse(`${returnBase}#auth_error=${safeErr}`, 303);
}

async function handleSlugAvailable(request, url, env) {
  if (request.method !== "GET") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  const rawSlug = url.searchParams.get("slug") || "";
  const forHouseId = url.searchParams.get("house_id") || "";
  const check = validateHouseSlug(rawSlug);
  if (!check.ok) {
    return jsonResponse({
      ok: true,
      slug: check.slug,
      available: false,
      owned_by_house: false,
      reason: check.error,
      message: check.message,
    });
  }
  const lookup = await dirFetch(env, `/internal/dir/slug/${encodeURIComponent(check.slug)}`);
  if (!lookup.ok) {
    return jsonResponse({ ok: false, error: "storage_unavailable" }, 503);
  }
  const takenBy = lookup.data?.found ? lookup.data.house_id : null;
  const ownedByHouse = Boolean(takenBy && forHouseId && takenBy === forHouseId);
  const available = !takenBy || ownedByHouse;
  return jsonResponse({
    ok: true,
    slug: check.slug,
    available,
    owned_by_house: ownedByHouse,
    house_url: `https://${check.slug}.${HOUSE_BASE_DOMAIN}`,
    ...(available ? {} : { reason: "slug_taken", message: "That web address is already taken." }),
  });
}

async function handleOAuthStart(request, url, env, provider) {
  if (request.method !== "GET") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  if (!env?.MANAGED_HOUSE) {
    return jsonResponse({ ok: false, error: "storage_unavailable" }, 503);
  }
  const providers = getAuthProviders(env);
  if (provider === "apple" && !providers.apple_web) {
    return jsonResponse({ ok: false, error: "apple_web_auth_not_configured" }, 503);
  }
  if (provider === "google" && !providers.google) {
    return jsonResponse({ ok: false, error: "google_auth_not_configured" }, 503);
  }

  const target = await resolveHouseTarget(env, url.searchParams.get("house") || "");
  if (!target) {
    return jsonResponse({ ok: false, error: "house_not_found" }, 404);
  }

  const mode = url.searchParams.get("mode") === "link" ? "link" : "porch";
  const platform = url.searchParams.get("platform") === "ios" ? "ios" : "web";
  let seatId = null;

  if (mode === "link") {
    const ticket = (url.searchParams.get("link_ticket") || "").trim();
    if (!ticket) {
      return jsonResponse({ ok: false, error: "missing_link_ticket" }, 400);
    }
    const consumed = await dirFetch(env, "/internal/dir/nonce/consume", {
      method: "POST",
      body: { nonce: ticket, kind: "link_ticket", now_ms: getNowMs(env) },
    });
    if (!consumed.ok || !consumed.data?.found || consumed.data.payload?.house_id !== target.houseId) {
      return jsonResponse({ ok: false, error: "invalid_link_ticket" }, 403);
    }
    seatId = consumed.data.payload.seat_id || null;
    if (!seatId) {
      return jsonResponse({ ok: false, error: "invalid_link_ticket" }, 403);
    }
  }

  const authOrigin = resolveAuthOrigin(env, url.origin);
  const returnBase = resolveSafeReturnBase(
    env,
    url.origin,
    target.houseId,
    target.slug,
    url.searchParams.get("return_origin") || "",
  );
  const state = randomHex(24);
  const nonce = randomHex(24);
  const codeVerifier = provider === "google" ? randomHex(32) : null;
  const nowMs = getNowMs(env);

  const stored = await dirFetch(env, "/internal/dir/nonce/put", {
    method: "POST",
    body: {
      nonce: state,
      kind: `oauth_${provider}`,
      payload: {
        provider,
        house_id: target.houseId,
        slug: target.slug,
        mode,
        seat_id: seatId,
        platform,
        return_base: returnBase,
        nonce,
        code_verifier: codeVerifier,
      },
      expires_at_ms: nowMs + OAUTH_STATE_TTL_MS,
      now_ms: nowMs,
    },
  });
  if (!stored.ok) {
    return jsonResponse({ ok: false, error: "storage_unavailable" }, 503);
  }

  if (provider === "apple") {
    const nonceHash = await sha256HexAuth(nonce);
    const redirectUri = `${authOrigin}/v1/auth/apple/callback`;
    const params = new URLSearchParams({
      response_type: "code id_token",
      response_mode: "form_post",
      client_id: env.APPLE_WEB_CLIENT_ID.trim(),
      redirect_uri: redirectUri,
      scope: "name email",
      state,
      nonce: nonceHash,
    });
    return redirectResponse(`https://appleid.apple.com/auth/authorize?${params.toString()}`, 302);
  }

  const challengeBytes = new Uint8Array(
    await crypto.subtle.digest("SHA-256", textEncoder.encode(codeVerifier)),
  );
  const codeChallenge = bytesToBase64Url(challengeBytes);
  const redirectUri = `${authOrigin}/v1/auth/google/callback`;
  const params = new URLSearchParams({
    response_type: "code",
    client_id: env.GOOGLE_OAUTH_CLIENT_ID.trim(),
    redirect_uri: redirectUri,
    scope: "openid email profile",
    state,
    nonce,
    code_challenge: codeChallenge,
    code_challenge_method: "S256",
    prompt: "select_account",
  });
  return redirectResponse(`https://accounts.google.com/o/oauth2/v2/auth?${params.toString()}`, 302);
}

async function handleOAuthAppleCallback(request, url, env) {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  const read = await readBoundedText(request, 64 * 1024);
  if (read.error) {
    return jsonResponse({ ok: false, error: read.error }, 413);
  }
  const form = new URLSearchParams(read.text);
  const state = (form.get("state") || "").trim();
  const oauthError = (form.get("error") || "").trim();
  const idToken = (form.get("id_token") || "").trim();
  const rawUser = form.get("user") || "";

  if (!state) {
    return jsonResponse({ ok: false, error: "missing_state" }, 400);
  }
  const nowMs = getNowMs(env);
  const consumed = await dirFetch(env, "/internal/dir/nonce/consume", {
    method: "POST",
    body: { nonce: state, kind: "oauth_apple", now_ms: nowMs },
  });
  if (!consumed.ok || !consumed.data?.found) {
    return jsonResponse({ ok: false, error: "invalid_or_expired_state" }, 400);
  }
  const st = consumed.data.payload;
  const houseParam = st.slug || st.house_id;

  if (oauthError) {
    return authErrorRedirect(st.platform, st.return_base, houseParam, "apple", "cancelled");
  }
  if (!idToken) {
    return authErrorRedirect(st.platform, st.return_base, houseParam, "apple", "missing_id_token");
  }

  const verified = await verifyOidcIdToken({
    idToken,
    provider: "apple",
    expectedAudiences: [env?.APPLE_WEB_CLIENT_ID?.trim()].filter(Boolean),
    expectedNonce: st.nonce,
    env,
  });
  if (!verified.ok) {
    return authErrorRedirect(st.platform, st.return_base, houseParam, "apple", verified.error);
  }

  let displayName = verified.name || "";
  if (rawUser) {
    try {
      const parsedUser = JSON.parse(rawUser);
      const first = typeof parsedUser?.name?.firstName === "string" ? parsedUser.name.firstName.trim() : "";
      const last = typeof parsedUser?.name?.lastName === "string" ? parsedUser.name.lastName.trim() : "";
      const combined = [first, last].filter(Boolean).join(" ").trim();
      if (combined) displayName = combined;
    } catch {
      // Ignore malformed optional user JSON.
    }
  }
  if (!displayName && verified.email && !verified.email.endsWith("privaterelay.appleid.com")) {
    displayName = verified.email.split("@")[0] || "";
  }

  const authCode = randomHex(24);
  await dirFetch(env, "/internal/dir/nonce/put", {
    method: "POST",
    body: {
      nonce: authCode,
      kind: "auth_code",
      payload: {
        provider: "apple",
        subject: verified.sub,
        label: verified.email || "Apple Account",
        display_name: sanitizePlayerName(displayName, ""),
        house_id: st.house_id,
        mode: st.mode,
        seat_id: st.seat_id || null,
      },
      expires_at_ms: nowMs + AUTH_CODE_TTL_MS,
      now_ms: nowMs,
    },
  });

  if (st.platform === "ios") {
    return redirectResponse(
      `familycardhouse://auth?code=${encodeURIComponent(authCode)}&house=${encodeURIComponent(houseParam)}&provider=apple`,
      303,
    );
  }
  return redirectResponse(`${st.return_base}#auth_code=${encodeURIComponent(authCode)}`, 303);
}

async function handleOAuthGoogleCallback(request, url, env) {
  if (request.method !== "GET") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  const state = (url.searchParams.get("state") || "").trim();
  const code = (url.searchParams.get("code") || "").trim();
  const oauthError = (url.searchParams.get("error") || "").trim();

  if (!state) {
    return jsonResponse({ ok: false, error: "missing_state" }, 400);
  }
  const nowMs = getNowMs(env);
  const consumed = await dirFetch(env, "/internal/dir/nonce/consume", {
    method: "POST",
    body: { nonce: state, kind: "oauth_google", now_ms: nowMs },
  });
  if (!consumed.ok || !consumed.data?.found) {
    return jsonResponse({ ok: false, error: "invalid_or_expired_state" }, 400);
  }
  const st = consumed.data.payload;
  const houseParam = st.slug || st.house_id;

  if (oauthError) {
    return authErrorRedirect(st.platform, st.return_base, houseParam, "google", "cancelled");
  }
  if (!code) {
    return authErrorRedirect(st.platform, st.return_base, houseParam, "google", "missing_code");
  }

  const authOrigin = resolveAuthOrigin(env, url.origin);
  const redirectUri = `${authOrigin}/v1/auth/google/callback`;
  const fetcher = getFetcher(env);
  let tokenJson = null;
  try {
    const tokenRes = await fetcher("https://oauth2.googleapis.com/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded", Accept: "application/json" },
      body: new URLSearchParams({
        code,
        client_id: env.GOOGLE_OAUTH_CLIENT_ID.trim(),
        client_secret: env.GOOGLE_OAUTH_CLIENT_SECRET.trim(),
        redirect_uri: redirectUri,
        grant_type: "authorization_code",
        ...(st.code_verifier ? { code_verifier: st.code_verifier } : {}),
      }).toString(),
    });
    if (!tokenRes.ok) {
      return authErrorRedirect(st.platform, st.return_base, houseParam, "google", "token_exchange_failed");
    }
    tokenJson = await tokenRes.json();
  } catch {
    return authErrorRedirect(st.platform, st.return_base, houseParam, "google", "token_exchange_failed");
  }

  const idToken = typeof tokenJson?.id_token === "string" ? tokenJson.id_token.trim() : "";
  if (!idToken) {
    return authErrorRedirect(st.platform, st.return_base, houseParam, "google", "missing_id_token");
  }

  const verified = await verifyOidcIdToken({
    idToken,
    provider: "google",
    expectedAudiences: [env.GOOGLE_OAUTH_CLIENT_ID.trim()],
    expectedNonce: st.nonce,
    env,
  });
  if (!verified.ok) {
    return authErrorRedirect(st.platform, st.return_base, houseParam, "google", verified.error);
  }

  const displayName = verified.name || (verified.email ? verified.email.split("@")[0] : "");
  const authCode = randomHex(24);
  await dirFetch(env, "/internal/dir/nonce/put", {
    method: "POST",
    body: {
      nonce: authCode,
      kind: "auth_code",
      payload: {
        provider: "google",
        subject: verified.sub,
        label: verified.email || "Google Account",
        display_name: sanitizePlayerName(displayName, ""),
        house_id: st.house_id,
        mode: st.mode,
        seat_id: st.seat_id || null,
      },
      expires_at_ms: nowMs + AUTH_CODE_TTL_MS,
      now_ms: nowMs,
    },
  });

  if (st.platform === "ios") {
    return redirectResponse(
      `familycardhouse://auth?code=${encodeURIComponent(authCode)}&house=${encodeURIComponent(houseParam)}&provider=google`,
      302,
    );
  }
  return redirectResponse(`${st.return_base}#auth_code=${encodeURIComponent(authCode)}`, 302);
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

    // Universal Links (iOS), Web Credentials (Passkeys) & App Links (Android) across relay.familycardhouse.com and *.familycardhouse.com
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
                { "/": "/v1/managed/*/join/*" },
              ],
            },
          ],
        },
        webcredentials: {
          apps: ["T5WDQ2QJCS.com.familycardhouse.ios"],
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
    // A desktop controls the JavaScript on its own subdomain. Keep managed
    // credentials on the Worker origin, away from any tunneled browser client.
    if (subMatch && !RESERVED_SUBS.has(subMatch[1]) && url.pathname.startsWith("/v1/managed/")) {
      return jsonResponse({ ok: false, error: "not_found" }, 404);
    }
    if (subMatch && !RESERVED_SUBS.has(subMatch[1]) && !url.pathname.startsWith("/v1/")) {
      const rawLabel = subMatch[1];

      // 1) Claimed managed cloud house subdomains (e.g. https://miller.familycardhouse.com)
      if (!rawLabel.startsWith("fch-") && env.MANAGED_HOUSE) {
        const lookup = await dirFetch(env, `/internal/dir/slug/${encodeURIComponent(rawLabel)}`);
        if (lookup.ok && lookup.data?.found && lookup.data?.house_id) {
          const managedHouseId = lookup.data.house_id;
          if (
            url.pathname === "/" ||
            JOIN_PATH_RE.test(url.pathname) ||
            (url.pathname === "/ws" && !request.headers.get("Upgrade") && url.searchParams.has("invite"))
          ) {
            return tableAsset(request.method, "/index.html");
          }
          if (STATIC_WEB_ASSETS.has(url.pathname)) {
            return tableAsset(request.method, url.pathname);
          }
          if (url.pathname === "/ws" && request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
            return jsonResponse({ ok: false, error: "upgrade_required" }, 426);
          }
          let targetPath = null;
          if (url.pathname === "/status" || url.pathname === "/api/status") {
            targetPath = `/v1/managed/${managedHouseId}/api/status`;
          } else if (url.pathname === "/ws" || url.pathname === "/bundle" || url.pathname.startsWith("/api/")) {
            targetPath = `/v1/managed/${managedHouseId}${url.pathname}`;
          }
          if (!targetPath) {
            return jsonResponse({ ok: false, error: "not_found" }, 404);
          }
          const rewritten = new URL(request.url);
          rewritten.pathname = targetPath;
          const stub = env.MANAGED_HOUSE.get(env.MANAGED_HOUSE.idFromName(managedHouseId));
          return stub.fetch(new Request(rewritten.toString(), request));
        }
      }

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
          return waitingForLaptop(request.method, online);
        }
      }
    }

    if (STATIC_WEB_ASSETS.has(url.pathname)) {
      return tableAsset(request.method, url.pathname);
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

    if (url.pathname === "/v1/managed/slug-available") {
      return handleSlugAvailable(request, url, env);
    }

    if (url.pathname === "/v1/auth/apple/start") {
      return handleOAuthStart(request, url, env, "apple");
    }

    if (url.pathname === "/v1/auth/apple/callback") {
      return handleOAuthAppleCallback(request, url, env);
    }

    if (url.pathname === "/v1/auth/google/start") {
      return handleOAuthStart(request, url, env, "google");
    }

    if (url.pathname === "/v1/auth/google/callback") {
      return handleOAuthGoogleCallback(request, url, env);
    }

    if (url.pathname === "/v1/managed/apple/provision") {
      return handleAppleProvision(request, url, env);
    }

    if (url.pathname === "/v1/apple/notifications") {
      return handleAppleNotifications(request, env);
    }

    if (url.pathname === "/v1/managed/google/provision") {
      return handleGoogleProvision(request, url, env);
    }

    if (url.pathname === "/v1/google/rtdn") {
      return handleGoogleRtdn(request, url, env);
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
      return handleBetaRequest(request, env, "android");
    }

    if (url.pathname === "/v1/android-beta/requests") {
      return handleBetaList(request, url, env, "android");
    }

    if (url.pathname === "/v1/android-beta/mark-added") {
      return handleBetaMarkAdded(request, env, "android");
    }

    if (url.pathname === "/v1/ios-beta/request") {
      return handleBetaRequest(request, env, "ios");
    }

    if (url.pathname === "/v1/ios-beta/requests") {
      return handleBetaList(request, url, env, "ios");
    }

    if (url.pathname === "/v1/ios-beta/mark-added") {
      return handleBetaMarkAdded(request, env, "ios");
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

    const managed = url.pathname.match(/^\/v1\/managed\/([^/]+)(\/.*)?$/);
    if (managed) {
      const [, houseId, path = "/"] = managed;
      if (!HOUSE_ID_RE.test(houseId)) {
        return jsonResponse({ ok: false, error: "invalid_house_id" }, 400);
      }
      if (path === "/" || JOIN_PATH_RE.test(path) ||
          (path === "/ws" && !request.headers.get("Upgrade") && url.searchParams.has("invite"))) {
        return tableAsset(request.method, "/index.html");
      }
      if (path === "/ws" && request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
        return jsonResponse({ ok: false, error: "upgrade_required" }, 426);
      }
      const stub = env.MANAGED_HOUSE.get(env.MANAGED_HOUSE.idFromName(houseId));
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

function managedSeat(house, meta, token, hash) {
  if (!token) return null;
  const owner = constantTimeEqual(hash, meta.admin_token_hash);
  return house?.seats?.find(s => {
    if (!s.active) return false;
    if (!owner) return constantTimeEqual(s.session_token, token);
    return meta.admin_seat_id === null ? s.role === "host" : s.id === meta.admin_seat_id;
  });
}

export class ManagedHouseRoom {
  constructor(state, env) {
    this.state = state;
    this.env = env;
    this._schemaReady = false;
    this._cachedIce = null;
  }

  _ensureSchema() {
    if (this._schemaReady) return;
    const sql = this.state.storage.sql;
    sql.exec(`
      CREATE TABLE IF NOT EXISTS house_meta (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        house_id TEXT NOT NULL,
        name TEXT NOT NULL,
        slug TEXT,
        admin_token_hash TEXT NOT NULL,
        admin_seat_id TEXT,
        invite_code TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'active',
        keep_alive INTEGER NOT NULL DEFAULT 0,
        stripe_customer_id TEXT,
        stripe_subscription_id TEXT,
        billing_provider TEXT DEFAULT 'stripe',
        external_subscription_id TEXT,
        created_at_ms INTEGER NOT NULL,
        updated_at_ms INTEGER NOT NULL
      )
    `);
    const metaCols = new Set(
      sql
        .exec("PRAGMA table_info(house_meta)")
        .toArray()
        .map((r) => r.name),
    );
    if (!metaCols.has("admin_seat_id")) {
      sql.exec("ALTER TABLE house_meta ADD COLUMN admin_seat_id TEXT");
    }
    if (!metaCols.has("slug")) {
      try {
        sql.exec("ALTER TABLE house_meta ADD COLUMN slug TEXT");
      } catch {
        // Column may have been added concurrently.
      }
    }
    if (!metaCols.has("keep_alive")) {
      try {
        sql.exec("ALTER TABLE house_meta ADD COLUMN keep_alive INTEGER NOT NULL DEFAULT 0");
      } catch {
        // Column may have been added concurrently.
      }
    }
    if (!metaCols.has("billing_provider")) {
      try {
        sql.exec("ALTER TABLE house_meta ADD COLUMN billing_provider TEXT DEFAULT 'stripe'");
      } catch {
        // Column may have been added concurrently.
      }
    }
    if (!metaCols.has("external_subscription_id")) {
      try {
        sql.exec("ALTER TABLE house_meta ADD COLUMN external_subscription_id TEXT");
      } catch {
        // Column may have been added concurrently.
      }
    }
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
    sql.exec(`
      CREATE TABLE IF NOT EXISTS ios_beta_requests (
        email TEXT PRIMARY KEY,
        status TEXT NOT NULL DEFAULT 'pending',
        requested_at_ms INTEGER NOT NULL,
        added_at_ms INTEGER
      )
    `);
    sql.exec(`
      CREATE TABLE IF NOT EXISTS house_slugs (
        slug TEXT PRIMARY KEY,
        house_id TEXT NOT NULL UNIQUE,
        house_name TEXT NOT NULL,
        updated_at_ms INTEGER NOT NULL
      )
    `);
    sql.exec(`
      CREATE TABLE IF NOT EXISTS house_identities (
        provider TEXT NOT NULL,
        subject TEXT NOT NULL,
        house_id TEXT NOT NULL,
        seat_id TEXT NOT NULL,
        label TEXT,
        created_at_ms INTEGER NOT NULL,
        PRIMARY KEY (provider, subject, house_id)
      )
    `);
    sql.exec(`
      CREATE INDEX IF NOT EXISTS idx_house_identities_seat ON house_identities (house_id, seat_id)
    `);
    sql.exec(`
      CREATE TABLE IF NOT EXISTS house_passkeys (
        credential_id TEXT PRIMARY KEY,
        house_id TEXT NOT NULL,
        seat_id TEXT NOT NULL,
        jwk_json TEXT NOT NULL,
        alg INTEGER NOT NULL,
        sign_count INTEGER NOT NULL DEFAULT 0,
        label TEXT,
        created_at_ms INTEGER NOT NULL
      )
    `);
    sql.exec(`
      CREATE INDEX IF NOT EXISTS idx_house_passkeys_seat ON house_passkeys (house_id, seat_id)
    `);
    sql.exec(`
      CREATE TABLE IF NOT EXISTS pending_knock_identities (
        admission_id TEXT PRIMARY KEY,
        house_id TEXT NOT NULL,
        kind TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        expires_at_ms INTEGER NOT NULL
      )
    `);
    sql.exec(`
      CREATE TABLE IF NOT EXISTS auth_nonces (
        nonce TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        expires_at_ms INTEGER NOT NULL
      )
    `);
    this._schemaReady = true;
  }

  async _resolveIceServers() {
    const now = Date.now();
    if (this._cachedIce && now - this._cachedIce.fetchedAtMs < ICE_CACHE_TTL_MS) {
      return this._cachedIce.iceServers;
    }
    const { iceServers } = await fetchTurnIceServers(this.env);
    this._cachedIce = { fetchedAtMs: now, iceServers };
    return iceServers;
  }

  _enrichHouseState(msg, meta, origin, iceServers = null) {
    if (!msg || typeof msg !== "object" || msg.type !== "house_state") return msg;
    const effectiveIce = iceServers || this._cachedIce?.iceServers || msg.ice_servers;
    return {
      ...msg,
      slug: meta.slug || null,
      house_url: canonicalHouseUrl(meta, origin),
      subscription_status: meta.status,
      keep_alive: Boolean(meta.keep_alive),
      auth_origin: resolveAuthOrigin(this.env, origin),
      auth_providers: getAuthProviders(this.env),
      ice_servers: effectiveIce,
    };
  }

  _lookupActiveSeatToken(meta, origin, seatId) {
    const row = this._getBundleRow();
    if (!row) return null;
    const res = runTable({
      house_url: canonicalHouseUrl(meta, origin),
      house_json: row.house_json,
      operation: "internal/seat-token",
      actor: null,
      input: { seat_id: seatId },
      online: [],
    });
    if (res.status || !res.body?.session_token) return null;
    return res.body;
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

  _broadcastPresence(houseId, presence, skipRecipient) {
    this._broadcastJson(
      { type: "peer_presence", house_id: houseId, ...presence },
      skipRecipient,
    );
  }

  async _verifyAdminBearer(request, meta, { ownerOnly = false } = {}) {
    const token = extractBearerToken(request);
    if (!token) return { ok: false, status: 401, error: "missing_auth" };
    const hash = await sha256Hex(token);
    const current = this._getMeta();
    if (!constantTimeEqual(hash, current.admin_token_hash)) {
      const web = new URL(request.url).pathname.includes("/api/admin/");
      const active = !["canceled", "expired", "revoked"].includes(current.status);
      const allowedRoles = ownerOnly ? ["host"] : ["host", "co_host"];
      const row = this._getBundleRow();
      const adminSeat = web && active && row && JSON.parse(row.house_json).seats.some(s =>
        s.active && allowedRoles.includes(s.role) && constantTimeEqual(s.session_token, token));
      if (!adminSeat) return { ok: false, status: 403, error: "forbidden" };
    }
    return { ok: true };
  }

  async fetch(request) {
    const url = new URL(request.url);

    // Internal endpoints (never directly reachable via worker.fetch external routing)
    if (url.pathname.startsWith("/internal/dir/")) {
      return this._handleInternalDir(request, url);
    }
    if (url.pathname === "/internal/provision" && request.method === "POST") {
      return this._handleInternalProvision(request);
    }
    if (url.pathname === "/internal/subscription-status" && request.method === "POST") {
      return this._handleInternalSubscriptionStatus(request);
    }
    if (url.pathname === "/internal/android-beta/check" && request.method === "POST") {
      return this._handleInternalBetaCheck(request, "android_beta_requests");
    }
    if (url.pathname === "/internal/android-beta/request" && request.method === "POST") {
      return this._handleInternalBetaRequest(request, "android_beta_requests");
    }
    if (url.pathname === "/internal/android-beta/requests" && request.method === "GET") {
      return this._handleInternalBetaList(url, "android_beta_requests");
    }
    if (url.pathname === "/internal/android-beta/mark-added" && request.method === "POST") {
      return this._handleInternalBetaMarkAdded(request, "android_beta_requests");
    }
    if (url.pathname === "/internal/ios-beta/check" && request.method === "POST") {
      return this._handleInternalBetaCheck(request, "ios_beta_requests");
    }
    if (url.pathname === "/internal/ios-beta/request" && request.method === "POST") {
      return this._handleInternalBetaRequest(request, "ios_beta_requests");
    }
    if (url.pathname === "/internal/ios-beta/requests" && request.method === "GET") {
      return this._handleInternalBetaList(url, "ios_beta_requests");
    }
    if (url.pathname === "/internal/ios-beta/mark-added" && request.method === "POST") {
      return this._handleInternalBetaMarkAdded(request, "ios_beta_requests");
    }

    const api = url.pathname.match(/^\/v1\/managed\/[^/]+\/api\/(.+)$/);
    if (api) {
      const op = api[1];
      if (op === "porch") return this._handlePorch(request, url);
      if (op === "knock") return this._handleKnock(request, url);
      if (op === "slug-available") return handleSlugAvailable(request, url, this.env);
      if (op === "admin/house") return this._handleAdminHouse(request, url);
      if (op === "admin/house/delete" && request.method === "POST") {
        return this._handleAdminHouseDelete(request);
      }
      if (op.startsWith("auth/")) return this._handleHouseAuth(request, url, op.slice(5));
      if (op === "admin/export" && request.method === "GET") return this._handleExportBundle(request);
      if (op === "admin/import" && request.method === "POST") return this._handleImportBundle(request);
      return this._handleTable(request, url, op);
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
    const billingProvider = body.billing_provider || "stripe";
    const externalSubId = body.external_subscription_id || body.stripe_subscription_id || null;

    if (existing) {
      if (body.idempotent) {
        if (body.recover_admin) {
          const existingProvider = existing.billing_provider || "stripe";
          const existingExtId = existing.external_subscription_id || "";
          if (
            existingProvider !== billingProvider ||
            !externalSubId ||
            !existingExtId ||
            !constantTimeEqual(existingExtId, externalSubId)
          ) {
            return jsonResponse({ ok: false, error: "subscription_mismatch" }, 409);
          }
          const nowMs = Date.now();
          const keepAliveFlag = body.keep_alive ? 1 : existing.keep_alive ? 1 : 0;
          this.state.storage.sql.exec(
            `UPDATE house_meta
             SET admin_token_hash = ?,
                 status = 'active',
                 keep_alive = ?,
                 updated_at_ms = ?
             WHERE id = 1`,
            body.admin_token_hash,
            keepAliveFlag,
            nowMs,
          );
          for (const { ws, att } of this._getOpenMembers()) {
            if (att.owner) safeClose(ws, CLOSE_REVOKED, "admin_restored");
          }
          return jsonResponse({
            ok: true,
            already_existed: true,
            admin_rotated: true,
            house_id: existing.house_id,
            name: existing.name,
            slug: existing.slug || null,
            keep_alive: Boolean(keepAliveFlag),
            invite_code: existing.invite_code,
            status: "active",
          });
        }
        return jsonResponse({
          ok: true,
          already_existed: true,
          house_id: existing.house_id,
          name: existing.name,
          slug: existing.slug || null,
          keep_alive: Boolean(existing.keep_alive),
          status: existing.status,
        });
      }
      return jsonResponse({ ok: false, error: "house_already_exists" }, 409);
    }

    const nowMs = Date.now();
    const keepAliveFlag = body.keep_alive ? 1 : 0;
    const sql = this.state.storage.sql;
    sql.exec(
      `INSERT INTO house_meta (
        id, house_id, name, slug, admin_token_hash, invite_code, status, keep_alive,
        stripe_customer_id, stripe_subscription_id, billing_provider, external_subscription_id,
        created_at_ms, updated_at_ms
      ) VALUES (1, ?, ?, NULL, ?, ?, 'active', ?, ?, ?, ?, ?, ?, ?)`,
      body.house_id,
      body.name,
      body.admin_token_hash,
      body.invite_code,
      keepAliveFlag,
      body.stripe_customer_id || null,
      body.stripe_subscription_id || null,
      billingProvider,
      externalSubId,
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
        slug: null,
        keep_alive: Boolean(keepAliveFlag),
        invite_code: body.invite_code,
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
    const incomingStatus = body.status || meta.status;
    const isExplicitRevoke = body.notification_type === "REVOKE" || body.notification_type === "REFUND";
    if (
      meta.keep_alive === 1 &&
      (body.billing_provider === "apple" || meta.billing_provider === "apple") &&
      !isExplicitRevoke &&
      ["canceled", "expired", "past_due", "ending"].includes(incomingStatus)
    ) {
      this.state.storage.sql.exec(
        "UPDATE house_meta SET status = 'active', updated_at_ms = ? WHERE id = 1",
        nowMs,
      );
      return jsonResponse({
        ok: true,
        house_id: meta.house_id,
        status: "active",
        kept_alive: true,
      });
    }
    this.state.storage.sql.exec(
      `UPDATE house_meta
       SET status = ?,
           stripe_customer_id = COALESCE(?, stripe_customer_id),
           stripe_subscription_id = COALESCE(?, stripe_subscription_id),
           billing_provider = COALESCE(?, billing_provider),
           external_subscription_id = COALESCE(?, external_subscription_id),
           updated_at_ms = ?
       WHERE id = 1`,
      incomingStatus,
      body.stripe_customer_id || null,
      body.stripe_subscription_id || null,
      body.billing_provider || null,
      body.external_subscription_id || null,
      nowMs,
    );
    return jsonResponse({ ok: true, house_id: meta.house_id, status: incomingStatus });
  }

  async _handleInternalBetaCheck(request, table) {
    this._ensureSchema();
    const { email, now_ms, window_ms, max_per_window } = await request.json();
    const sql = this.state.storage.sql;
    const existing = sql
      .exec(`SELECT email, status FROM ${table} WHERE email = ?`, email)
      .toArray();
    if (existing.length > 0 && existing[0].status === "added") {
      return jsonResponse({ ok: true, already_added: true });
    }
    const countRow = sql.exec(`SELECT COUNT(*) AS n FROM ${table}`).toArray()[0];
    if (existing.length === 0 && (countRow?.n ?? 0) >= MAX_BETA_REQUESTS) {
      return jsonResponse({ ok: false, error: "beta_queue_full" }, 503);
    }
    if (Number.isFinite(window_ms) && Number.isFinite(max_per_window) && max_per_window > 0) {
      const nowMs = Number.isFinite(now_ms) ? now_ms : Date.now();
      const recentRow = sql
        .exec(
          `SELECT COUNT(*) AS n FROM ${table} WHERE requested_at_ms >= ? OR (added_at_ms IS NOT NULL AND added_at_ms >= ?)`,
          nowMs - window_ms,
          nowMs - window_ms,
        )
        .toArray()[0];
      if ((recentRow?.n ?? 0) >= max_per_window) {
        return jsonResponse({ ok: false, error: "rate_limited" }, 429);
      }
    }
    return jsonResponse({ ok: true, already_added: false });
  }

  async _handleInternalBetaRequest(request, table) {
    this._ensureSchema();
    const { email, initial_status, now_ms } = await request.json();
    const targetStatus = initial_status === "added" ? "added" : "pending";
    const nowMs = Number.isFinite(now_ms) ? now_ms : Date.now();
    const sql = this.state.storage.sql;
    const existing = sql
      .exec(`SELECT email, status, requested_at_ms FROM ${table} WHERE email = ?`, email)
      .toArray();
    if (existing.length > 0) {
      if (targetStatus === "added" && existing[0].status !== "added") {
        sql.exec(
          `UPDATE ${table} SET status = 'added', added_at_ms = ? WHERE email = ?`,
          nowMs,
          email,
        );
        return jsonResponse({
          ok: true,
          email,
          status: "added",
          already_requested: false,
        });
      }
      return jsonResponse({
        ok: true,
        email,
        status: existing[0].status,
        already_requested: true,
      });
    }
    const countRow = sql.exec(`SELECT COUNT(*) AS n FROM ${table}`).toArray()[0];
    if ((countRow?.n ?? 0) >= MAX_BETA_REQUESTS) {
      return jsonResponse({ ok: false, error: "beta_queue_full" }, 503);
    }
    sql.exec(
      `INSERT INTO ${table} (email, status, requested_at_ms, added_at_ms) VALUES (?, ?, ?, ?)`,
      email,
      targetStatus,
      nowMs,
      targetStatus === "added" ? nowMs : null,
    );
    return jsonResponse(
      {
        ok: true,
        email,
        status: targetStatus,
        already_requested: false,
      },
      201,
    );
  }

  _handleInternalBetaList(url, table) {
    this._ensureSchema();
    const filter = url.searchParams.get("status") || "pending";
    const sql = this.state.storage.sql;
    const rows =
      filter === "all"
        ? sql
            .exec(
              `SELECT email, status, requested_at_ms, added_at_ms FROM ${table} ORDER BY requested_at_ms DESC`,
            )
            .toArray()
        : sql
            .exec(
              `SELECT email, status, requested_at_ms, added_at_ms FROM ${table} WHERE status = ? ORDER BY requested_at_ms DESC`,
              filter,
            )
            .toArray();
    return jsonResponse({
      ok: true,
      count: rows.length,
      requests: rows,
    });
  }

  async _handleInternalBetaMarkAdded(request, table) {
    this._ensureSchema();
    const { emails } = await request.json();
    const sql = this.state.storage.sql;
    const nowMs = Date.now();
    let updated = 0;
    for (const email of emails) {
      const existing = sql
        .exec(`SELECT email FROM ${table} WHERE email = ?`, email)
        .toArray();
      if (existing.length > 0) {
        sql.exec(
          `UPDATE ${table} SET status = 'added', added_at_ms = ? WHERE email = ?`,
          nowMs,
          email,
        );
        updated += 1;
      }
    }
    return jsonResponse({ ok: true, updated });
  }

  async _handleInternalDir(request, url) {
    this._ensureSchema();
    const sql = this.state.storage.sql;
    const sub = url.pathname.slice("/internal/dir/".length);

    if (request.method === "GET") {
      const slugMatch = sub.match(/^slug\/([^/]+)$/);
      if (slugMatch) {
        const slug = decodeURIComponent(slugMatch[1]).toLowerCase();
        const rows = sql
          .exec("SELECT slug, house_id, house_name FROM house_slugs WHERE slug = ?", slug)
          .toArray();
        if (rows.length === 0) return jsonResponse({ ok: true, found: false });
        return jsonResponse({
          ok: true,
          found: true,
          slug: rows[0].slug,
          house_id: rows[0].house_id,
          house_name: rows[0].house_name,
        });
      }

      const revMatch = sub.match(/^house-slug\/([^/]+)$/);
      if (revMatch) {
        const houseId = decodeURIComponent(revMatch[1]);
        const rows = sql
          .exec("SELECT slug, house_name FROM house_slugs WHERE house_id = ?", houseId)
          .toArray();
        return jsonResponse({
          ok: true,
          slug: rows[0]?.slug || null,
          house_name: rows[0]?.house_name || null,
        });
      }

      const pkMatch = sub.match(/^passkey\/([^/]+)$/);
      if (pkMatch) {
        const credId = decodeURIComponent(pkMatch[1]);
        const rows = sql
          .exec("SELECT * FROM house_passkeys WHERE credential_id = ?", credId)
          .toArray();
        if (rows.length === 0) return jsonResponse({ ok: true, found: false });
        const r = rows[0];
        return jsonResponse({
          ok: true,
          found: true,
          passkey: {
            credential_id: r.credential_id,
            house_id: r.house_id,
            seat_id: r.seat_id,
            jwk: JSON.parse(r.jwk_json),
            alg: r.alg,
            signCount: r.sign_count,
            label: r.label,
            created_at_ms: r.created_at_ms,
          },
        });
      }

      const seatIdsMatch = sub.match(/^seat-identities\/([^/]+)\/([^/]+)$/);
      if (seatIdsMatch) {
        const houseId = decodeURIComponent(seatIdsMatch[1]);
        const seatId = decodeURIComponent(seatIdsMatch[2]);
        const passkeys = sql
          .exec(
            "SELECT credential_id, label, created_at_ms FROM house_passkeys WHERE house_id = ? AND seat_id = ? ORDER BY created_at_ms DESC",
            houseId,
            seatId,
          )
          .toArray();
        const identities = sql
          .exec(
            "SELECT provider, label, created_at_ms FROM house_identities WHERE house_id = ? AND seat_id = ? ORDER BY created_at_ms DESC",
            houseId,
            seatId,
          )
          .toArray();
        return jsonResponse({ ok: true, passkeys, identities });
      }

      return jsonResponse({ ok: false, error: "not_found" }, 404);
    }

    if (request.method !== "POST") {
      return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
    }

    const body = await request.json().catch(() => ({}));
    const nowMs = Number.isFinite(body.now_ms) ? body.now_ms : Date.now();

    if (sub === "claim-slug") {
      const { house_id, slug, house_name } = body;
      const existing = sql
        .exec("SELECT house_id FROM house_slugs WHERE slug = ?", slug)
        .toArray();
      if (existing.length > 0 && existing[0].house_id !== house_id) {
        return jsonResponse({ ok: false, error: "slug_taken" }, 409);
      }
      sql.exec("DELETE FROM house_slugs WHERE house_id = ?", house_id);
      sql.exec(
        "INSERT INTO house_slugs (slug, house_id, house_name, updated_at_ms) VALUES (?, ?, ?, ?)",
        slug,
        house_id,
        house_name || "Family Card House",
        nowMs,
      );
      return jsonResponse({ ok: true, slug, house_id });
    }

    if (sub === "update-house-name") {
      sql.exec(
        "UPDATE house_slugs SET house_name = ?, updated_at_ms = ? WHERE house_id = ?",
        body.house_name || "Family Card House",
        nowMs,
        body.house_id,
      );
      return jsonResponse({ ok: true });
    }

    if (sub === "release-slug") {
      sql.exec("DELETE FROM house_slugs WHERE house_id = ?", body.house_id);
      return jsonResponse({ ok: true });
    }

    if (sub === "delete-house") {
      sql.exec("DELETE FROM house_slugs WHERE house_id = ?", body.house_id);
      sql.exec("DELETE FROM house_identities WHERE house_id = ?", body.house_id);
      sql.exec("DELETE FROM house_passkeys WHERE house_id = ?", body.house_id);
      sql.exec("DELETE FROM pending_knock_identities WHERE house_id = ?", body.house_id);
      return jsonResponse({ ok: true });
    }

    if (sub === "nonce/put") {
      sql.exec("DELETE FROM auth_nonces WHERE expires_at_ms < ?", nowMs);
      sql.exec(
        "INSERT OR REPLACE INTO auth_nonces (nonce, kind, payload_json, expires_at_ms) VALUES (?, ?, ?, ?)",
        body.nonce,
        body.kind,
        JSON.stringify(body.payload || {}),
        body.expires_at_ms,
      );
      return jsonResponse({ ok: true });
    }

    if (sub === "nonce/consume") {
      sql.exec("DELETE FROM auth_nonces WHERE expires_at_ms < ?", nowMs);
      const rows = sql
        .exec(
          "SELECT payload_json FROM auth_nonces WHERE nonce = ? AND kind = ? AND expires_at_ms >= ?",
          body.nonce,
          body.kind,
          nowMs,
        )
        .toArray();
      if (rows.length === 0) return jsonResponse({ ok: true, found: false });
      sql.exec("DELETE FROM auth_nonces WHERE nonce = ?", body.nonce);
      return jsonResponse({ ok: true, found: true, payload: JSON.parse(rows[0].payload_json) });
    }

    if (sub === "passkey/put") {
      sql.exec(
        `INSERT OR REPLACE INTO house_passkeys (
          credential_id, house_id, seat_id, jwk_json, alg, sign_count, label, created_at_ms
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
        body.credential_id,
        body.house_id,
        body.seat_id,
        JSON.stringify(body.jwk),
        body.alg,
        body.sign_count || 0,
        body.label || "Passkey",
        nowMs,
      );
      return jsonResponse({ ok: true });
    }

    if (sub === "passkey/counter") {
      sql.exec(
        "UPDATE house_passkeys SET sign_count = ? WHERE credential_id = ?",
        body.sign_count || 0,
        body.credential_id,
      );
      return jsonResponse({ ok: true });
    }

    if (sub === "passkey/delete") {
      sql.exec(
        "DELETE FROM house_passkeys WHERE house_id = ? AND seat_id = ? AND credential_id = ?",
        body.house_id,
        body.seat_id,
        body.credential_id,
      );
      return jsonResponse({ ok: true });
    }

    if (sub === "identity/put") {
      sql.exec(
        `INSERT OR REPLACE INTO house_identities (
          provider, subject, house_id, seat_id, label, created_at_ms
        ) VALUES (?, ?, ?, ?, ?, ?)`,
        body.provider,
        body.subject,
        body.house_id,
        body.seat_id,
        body.label || null,
        nowMs,
      );
      return jsonResponse({ ok: true });
    }

    if (sub === "identity/lookup") {
      const rows = sql
        .exec(
          "SELECT seat_id, label FROM house_identities WHERE provider = ? AND subject = ? AND house_id = ?",
          body.provider,
          body.subject,
          body.house_id,
        )
        .toArray();
      if (rows.length === 0) return jsonResponse({ ok: true, found: false });
      return jsonResponse({
        ok: true,
        found: true,
        seat_id: rows[0].seat_id,
        label: rows[0].label,
      });
    }

    if (sub === "identity/delete") {
      sql.exec(
        "DELETE FROM house_identities WHERE house_id = ? AND seat_id = ? AND provider = ?",
        body.house_id,
        body.seat_id,
        body.provider,
      );
      return jsonResponse({ ok: true });
    }

    if (sub === "seat/revoke") {
      sql.exec(
        "DELETE FROM house_identities WHERE house_id = ? AND seat_id = ?",
        body.house_id,
        body.seat_id,
      );
      sql.exec(
        "DELETE FROM house_passkeys WHERE house_id = ? AND seat_id = ?",
        body.house_id,
        body.seat_id,
      );
      return jsonResponse({ ok: true });
    }

    if (sub === "pending/put") {
      sql.exec("DELETE FROM pending_knock_identities WHERE expires_at_ms < ?", nowMs);
      sql.exec(
        `INSERT OR REPLACE INTO pending_knock_identities (
          admission_id, house_id, kind, payload_json, expires_at_ms
        ) VALUES (?, ?, ?, ?, ?)`,
        body.admission_id,
        body.house_id,
        body.kind,
        JSON.stringify(body.payload || {}),
        body.expires_at_ms,
      );
      return jsonResponse({ ok: true });
    }

    if (sub === "pending/promote") {
      sql.exec("DELETE FROM pending_knock_identities WHERE expires_at_ms < ?", nowMs);
      const rows = sql
        .exec(
          "SELECT kind, payload_json FROM pending_knock_identities WHERE admission_id = ? AND house_id = ?",
          body.admission_id,
          body.house_id,
        )
        .toArray();
      if (rows.length === 0) return jsonResponse({ ok: true, promoted: false });
      const { kind, payload_json } = rows[0];
      const p = JSON.parse(payload_json);
      if (kind === "passkey" && p.credential_id && p.jwk) {
        sql.exec(
          `INSERT OR REPLACE INTO house_passkeys (
            credential_id, house_id, seat_id, jwk_json, alg, sign_count, label, created_at_ms
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
          p.credential_id,
          body.house_id,
          body.seat_id,
          JSON.stringify(p.jwk),
          p.alg,
          p.sign_count || 0,
          p.label || "Passkey",
          nowMs,
        );
      } else if (kind === "oidc" && p.provider && p.subject) {
        sql.exec(
          `INSERT OR REPLACE INTO house_identities (
            provider, subject, house_id, seat_id, label, created_at_ms
          ) VALUES (?, ?, ?, ?, ?, ?)`,
          p.provider,
          p.subject,
          body.house_id,
          body.seat_id,
          p.label || null,
          nowMs,
        );
      }
      sql.exec("DELETE FROM pending_knock_identities WHERE admission_id = ?", body.admission_id);
      return jsonResponse({ ok: true, promoted: true, kind });
    }

    if (sub === "pending/delete") {
      sql.exec("DELETE FROM pending_knock_identities WHERE admission_id = ?", body.admission_id);
      return jsonResponse({ ok: true });
    }

    return jsonResponse({ ok: false, error: "not_found" }, 404);
  }

  async _resolveCallerSeat(request, { allowInactive = false } = {}) {
    const token = extractBearerToken(request);
    if (!token) return { ok: false, status: 401, error: "missing_auth" };
    const hash = await sha256Hex(token);
    const meta = this._getMeta();
    if (!meta) return { ok: false, status: 404, error: "house_not_found" };
    if (!allowInactive && ["canceled", "expired", "revoked"].includes(meta.status)) {
      return { ok: false, status: 403, error: "house_inactive" };
    }
    const row = this._getBundleRow();
    if (!row) return { ok: false, status: 404, error: "house_not_found" };
    const house = JSON.parse(row.house_json);
    const seat = managedSeat(house, meta, token, hash);
    if (!seat) return { ok: false, status: 401, error: "unauthorized" };
    const isAdminToken = constantTimeEqual(hash, meta.admin_token_hash);
    return { ok: true, meta, row, house, seat, isAdminToken };
  }

  async _handlePorch(request, url) {
    if (request.method !== "GET") {
      return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
    }
    const meta = this._getMeta();
    if (!meta) return jsonResponse({ ok: false, error: "house_not_found" }, 404);
    if (["canceled", "expired", "revoked"].includes(meta.status)) {
      return jsonResponse({ ok: false, error: "house_inactive" }, 403);
    }
    const row = this._getBundleRow();
    if (!row) return jsonResponse({ ok: false, error: "house_not_found" }, 404);
    const res = runTable({
      house_url: canonicalHouseUrl(meta, url.origin),
      house_json: row.house_json,
      operation: "porch",
      actor: null,
      input: {},
      online: [],
    });
    if (res.status) return jsonResponse(res.body, res.status);
    return jsonResponse({
      house_id: meta.house_id,
      house_name: res.body?.house_name || meta.name,
      slug: meta.slug || null,
      house_url: canonicalHouseUrl(meta, url.origin),
      managed: true,
      auth_origin: resolveAuthOrigin(this.env, url.origin),
      auth_providers: getAuthProviders(this.env),
    });
  }

  async _handleKnock(request, url) {
    if (request.method !== "POST") {
      return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
    }
    const parsed = await readJsonBody(request);
    if (parsed.error) return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
    const body = parsed.data;

    let pendingAuthPayload = null;
    const pendingAuthCode =
      typeof body.pending_auth_code === "string" ? body.pending_auth_code.trim() : "";
    if (pendingAuthCode) {
      const consumed = await dirFetch(this.env, "/internal/dir/nonce/consume", {
        method: "POST",
        body: { nonce: pendingAuthCode, kind: "pending_knock_auth", now_ms: getNowMs(this.env) },
      });
      if (consumed.ok && consumed.data?.found) {
        pendingAuthPayload = consumed.data.payload;
      }
    }

    const meta = this._getMeta();
    if (!meta) return jsonResponse({ ok: false, error: "house_not_found" }, 404);
    if (["canceled", "expired", "revoked"].includes(meta.status)) {
      return jsonResponse({ ok: false, error: "house_inactive" }, 403);
    }
    const row = this._getBundleRow();
    if (!row) return jsonResponse({ ok: false, error: "house_not_found" }, 404);

    const result = this._tableTurn(meta, url.origin, row, "knock", null, {
      guest_name: body.guest_name || "",
      playing: body.playing !== false,
    });
    if (result.status) {
      return jsonResponse(result.body, result.status, { "Referrer-Policy": "no-referrer" });
    }

    let identityPending = false;
    if (
      pendingAuthPayload &&
      pendingAuthPayload.house_id === meta.house_id &&
      result.body?.admission_id
    ) {
      const nowMs = getNowMs(this.env);
      const saved = await dirFetch(this.env, "/internal/dir/pending/put", {
        method: "POST",
        body: {
          admission_id: result.body.admission_id,
          house_id: meta.house_id,
          kind: pendingAuthPayload.kind,
          payload: pendingAuthPayload.data,
          expires_at_ms: nowMs + PENDING_KNOCK_AUTH_TTL_MS,
          now_ms: nowMs,
        },
      });
      identityPending = saved.ok;
    }

    return jsonResponse(
      {
        ...result.body,
        identity_pending: identityPending,
      },
      200,
      { "Referrer-Policy": "no-referrer" },
    );
  }

  async _handleAdminHouse(request, url) {
    if (request.method === "DELETE") {
      return this._handleAdminHouseDelete(request);
    }
    if (request.method !== "PUT") {
      return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
    }
    const parsed = await readJsonBody(request);
    if (parsed.error) return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
    const body = parsed.data;

    const caller = await this._resolveCallerSeat(request);
    if (!caller.ok) {
      return jsonResponse({ ok: false, error: caller.error }, caller.status);
    }
    if (caller.seat.role !== "host" && !caller.isAdminToken) {
      return jsonResponse({ ok: false, error: "forbidden", message: "Only the house owner can do that." }, 403);
    }

    let nextSlug = caller.meta.slug || null;
    let nextName = caller.meta.name;
    let slugChanged = false;

    if (Object.prototype.hasOwnProperty.call(body, "slug")) {
      if (body.slug === null || body.slug === "") {
        await dirFetch(this.env, "/internal/dir/release-slug", {
          method: "POST",
          body: { house_id: caller.meta.house_id },
        });
        nextSlug = null;
        slugChanged = caller.meta.slug !== null;
      } else {
        const check = validateHouseSlug(body.slug);
        if (!check.ok) {
          return jsonResponse({ ok: false, error: check.error, message: check.message }, 400);
        }
        const claim = await dirFetch(this.env, "/internal/dir/claim-slug", {
          method: "POST",
          body: {
            house_id: caller.meta.house_id,
            slug: check.slug,
            house_name: typeof body.name === "string" && body.name.trim() ? body.name.trim() : caller.meta.name,
            now_ms: getNowMs(this.env),
          },
        });
        if (!claim.ok) {
          return jsonResponse(
            {
              ok: false,
              error: claim.data?.error || "slug_taken",
              message: "That web address is already taken.",
            },
            claim.status || 409,
          );
        }
        slugChanged = caller.meta.slug !== check.slug;
        nextSlug = check.slug;
      }
      this.state.storage.sql.exec(
        "UPDATE house_meta SET slug = ?, updated_at_ms = ? WHERE id = 1",
        nextSlug,
        Date.now(),
      );
    }

    const freshMeta = this._getMeta();
    const freshRow = this._getBundleRow();
    let renamedOk = false;

    if (typeof body.name === "string" && body.name.trim()) {
      const turnRes = this._tableTurn(freshMeta, url.origin, freshRow, "admin/house", caller.seat.id, {
        name: body.name,
      });
      if (turnRes.status) {
        return jsonResponse(turnRes.body, turnRes.status);
      }
      nextName = turnRes.body?.house_name || sanitizeLabel(body.name, freshMeta.name, 64);
      this.state.storage.sql.exec(
        "UPDATE house_meta SET name = ?, updated_at_ms = ? WHERE id = 1",
        nextName,
        Date.now(),
      );
      if (nextSlug) {
        await dirFetch(this.env, "/internal/dir/update-house-name", {
          method: "POST",
          body: { house_id: freshMeta.house_id, house_name: nextName, now_ms: getNowMs(this.env) },
        });
      }
      renamedOk = true;
    }

    const updatedMeta = this._getMeta();
    if (slugChanged && !renamedOk) {
      const latestRow = this._getBundleRow();
      for (const { ws, att } of this._getOpenMembers()) {
        const snap = runTable({
          house_url: canonicalHouseUrl(updatedMeta, att.origin || url.origin),
          house_json: latestRow.house_json,
          operation: "house",
          actor: att.seat_id,
          input: {},
          online: this._collectPresence().online_seat_ids,
        });
        if (!snap.status && snap.body) {
          this._safeSendJson(ws, this._enrichHouseState(snap.body, updatedMeta, att.origin || url.origin));
        }
      }
    }

    return jsonResponse({
      ok: true,
      house_id: updatedMeta.house_id,
      name: nextName,
      slug: updatedMeta.slug || null,
      house_url: canonicalHouseUrl(updatedMeta, url.origin),
    });
  }

  async _handleAdminHouseDelete(request) {
    const meta = this._getMeta();
    if (!meta) return jsonResponse({ ok: false, error: "house_not_found" }, 404);
    const auth = await this._verifyAdminBearer(request, meta, { ownerOnly: true });
    if (!auth.ok) {
      return jsonResponse({ ok: false, error: auth.error }, auth.status);
    }
    const houseId = meta.house_id;
    await dirFetch(this.env, "/internal/dir/delete-house", {
      method: "POST",
      body: { house_id: houseId },
    });
    for (const { ws } of this._getOpenMembers()) {
      safeClose(ws, CLOSE_REVOKED, "house_deleted");
    }
    const sql = this.state.storage.sql;
    sql.exec("DELETE FROM house_messages");
    sql.exec("DELETE FROM house_bundle");
    sql.exec("DELETE FROM house_meta");
    return jsonResponse({ ok: true, deleted: true, house_id: houseId });
  }

  async _handleHouseAuth(request, url, sub) {
    const meta = this._getMeta();
    if (!meta) return jsonResponse({ ok: false, error: "house_not_found" }, 404);
    if (["canceled", "expired", "revoked"].includes(meta.status)) {
      return jsonResponse({ ok: false, error: "house_inactive" }, 403);
    }

    const nowMs = getNowMs(this.env);
    const rpId = effectiveWebAuthnRpId(url.origin, this.env);

    // 1) Passkey registration options (link existing seat OR prepare porch knock)
    if (sub === "passkey/register/options" && request.method === "POST") {
      const parsed = await readJsonBody(request);
      if (parsed.error) return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
      const body = parsed.data;

      let mode = "porch";
      let seatId = null;
      let displayName = sanitizePlayerName(body.guest_name, "Guest");
      let excludeCredentials = [];

      if (extractBearerToken(request)) {
        const caller = await this._resolveCallerSeat(request);
        if (!caller.ok) return jsonResponse({ ok: false, error: caller.error }, caller.status);
        mode = "link";
        seatId = caller.seat.id;
        displayName = caller.seat.name;
        const existing = await dirFetch(
          this.env,
          `/internal/dir/seat-identities/${encodeURIComponent(meta.house_id)}/${encodeURIComponent(seatId)}`,
        );
        if (existing.ok && Array.isArray(existing.data?.passkeys)) {
          excludeCredentials = existing.data.passkeys.map((p) => ({
            type: "public-key",
            id: p.credential_id,
          }));
        }
      }

      const challengeBytes = new Uint8Array(32);
      crypto.getRandomValues(challengeBytes);
      const challenge = bytesToBase64Url(challengeBytes);
      const userIdBytes = textEncoder.encode(`${meta.house_id}:${seatId || randomHex(8)}`);
      const userName = `${displayName} · ${meta.name}`;

      await dirFetch(this.env, "/internal/dir/nonce/put", {
        method: "POST",
        body: {
          nonce: challenge,
          kind: "pk_reg",
          payload: {
            house_id: meta.house_id,
            mode,
            seat_id: seatId,
            rp_id: rpId,
            label: sanitizeLabel(body.label, "Passkey", 48),
          },
          expires_at_ms: nowMs + AUTH_CHALLENGE_TTL_MS,
          now_ms: nowMs,
        },
      });

      return jsonResponse({
        ok: true,
        challenge,
        rp: { id: rpId, name: WEBAUTHN_RP_NAME },
        user: {
          id: bytesToBase64Url(userIdBytes),
          name: userName,
          displayName,
        },
        pubKeyCredParams: [
          { type: "public-key", alg: -7 },
          { type: "public-key", alg: -257 },
        ],
        authenticatorSelection: {
          residentKey: "required",
          requireResidentKey: true,
          userVerification: "preferred",
        },
        attestation: "none",
        timeout: 60000,
        excludeCredentials,
      });
    }

    // 2) Passkey registration verification
    if (sub === "passkey/register/verify" && request.method === "POST") {
      const parsed = await readJsonBody(request);
      if (parsed.error) return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
      const body = parsed.data;
      const challenge = typeof body.challenge === "string" ? body.challenge.trim() : "";
      if (!challenge || !body.credential) {
        return jsonResponse({ ok: false, error: "missing_passkey_fields" }, 400);
      }

      const consumed = await dirFetch(this.env, "/internal/dir/nonce/consume", {
        method: "POST",
        body: { nonce: challenge, kind: "pk_reg", now_ms: nowMs },
      });
      if (!consumed.ok || !consumed.data?.found || consumed.data.payload?.house_id !== meta.house_id) {
        return jsonResponse({ ok: false, error: "invalid_or_expired_challenge" }, 400);
      }
      const ch = consumed.data.payload;

      if (ch.mode === "link") {
        const caller = await this._resolveCallerSeat(request);
        if (!caller.ok || caller.seat.id !== ch.seat_id) {
          return jsonResponse({ ok: false, error: "unauthorized" }, 401);
        }
      }

      const verified = await verifyPasskeyRegistration({
        credential: body.credential,
        expectedChallenge: challenge,
        expectedRpId: ch.rp_id,
        env: this.env,
      });
      if (!verified.ok) {
        return jsonResponse({ ok: false, error: verified.error }, 400);
      }

      const label = sanitizeLabel(body.label || ch.label, "Passkey", 48);

      if (ch.mode === "link") {
        await dirFetch(this.env, "/internal/dir/passkey/put", {
          method: "POST",
          body: {
            credential_id: verified.credentialId,
            house_id: meta.house_id,
            seat_id: ch.seat_id,
            jwk: verified.jwk,
            alg: verified.alg,
            sign_count: verified.signCount,
            label,
            now_ms: nowMs,
          },
        });
        return jsonResponse({
          ok: true,
          linked: true,
          credential_id: verified.credentialId,
          label,
        });
      }

      const pendingAuthCode = randomHex(24);
      await dirFetch(this.env, "/internal/dir/nonce/put", {
        method: "POST",
        body: {
          nonce: pendingAuthCode,
          kind: "pending_knock_auth",
          payload: {
            house_id: meta.house_id,
            kind: "passkey",
            data: {
              credential_id: verified.credentialId,
              jwk: verified.jwk,
              alg: verified.alg,
              sign_count: verified.signCount,
              label,
            },
          },
          expires_at_ms: nowMs + OAUTH_STATE_TTL_MS,
          now_ms: nowMs,
        },
      });
      return jsonResponse({
        ok: true,
        pending_auth_code: pendingAuthCode,
        credential_id: verified.credentialId,
        label,
      });
    }

    // 3) Passkey assertion (sign-in) options
    if (sub === "passkey/login/options" && request.method === "POST") {
      const challengeBytes = new Uint8Array(32);
      crypto.getRandomValues(challengeBytes);
      const challenge = bytesToBase64Url(challengeBytes);
      await dirFetch(this.env, "/internal/dir/nonce/put", {
        method: "POST",
        body: {
          nonce: challenge,
          kind: "pk_login",
          payload: { house_id: meta.house_id, rp_id: rpId },
          expires_at_ms: nowMs + AUTH_CHALLENGE_TTL_MS,
          now_ms: nowMs,
        },
      });
      return jsonResponse({
        ok: true,
        challenge,
        rpId,
        timeout: 60000,
        userVerification: "preferred",
      });
    }

    // 4) Passkey assertion verification
    if (sub === "passkey/login/verify" && request.method === "POST") {
      const parsed = await readJsonBody(request);
      if (parsed.error) return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
      const body = parsed.data;
      const challenge = typeof body.challenge === "string" ? body.challenge.trim() : "";
      const credId =
        typeof body.credential?.id === "string"
          ? body.credential.id.trim()
          : typeof body.credential?.rawId === "string"
            ? body.credential.rawId.trim()
            : "";
      if (!challenge || !credId || !body.credential) {
        return jsonResponse({ ok: false, error: "missing_assertion_fields" }, 400);
      }

      const consumed = await dirFetch(this.env, "/internal/dir/nonce/consume", {
        method: "POST",
        body: { nonce: challenge, kind: "pk_login", now_ms: nowMs },
      });
      if (!consumed.ok || !consumed.data?.found || consumed.data.payload?.house_id !== meta.house_id) {
        return jsonResponse({ ok: false, error: "invalid_or_expired_challenge" }, 400);
      }

      const pkLookup = await dirFetch(this.env, `/internal/dir/passkey/${encodeURIComponent(credId)}`);
      if (
        !pkLookup.ok ||
        !pkLookup.data?.found ||
        pkLookup.data.passkey?.house_id !== meta.house_id
      ) {
        return jsonResponse({ ok: false, error: "passkey_not_found" }, 404);
      }

      const stored = pkLookup.data.passkey;
      const verified = await verifyPasskeyAssertion({
        credential: body.credential,
        expectedChallenge: challenge,
        expectedRpId: consumed.data.payload.rp_id,
        storedKey: stored,
        env: this.env,
      });
      if (!verified.ok) {
        return jsonResponse({ ok: false, error: verified.error }, 401);
      }

      await dirFetch(this.env, "/internal/dir/passkey/counter", {
        method: "POST",
        body: { credential_id: credId, sign_count: verified.signCount },
      });

      const activeSeat = this._lookupActiveSeatToken(meta, url.origin, stored.seat_id);
      if (!activeSeat) {
        await dirFetch(this.env, "/internal/dir/passkey/delete", {
          method: "POST",
          body: { house_id: meta.house_id, seat_id: stored.seat_id, credential_id: credId },
        });
        return jsonResponse({ ok: false, error: "seat_revoked" }, 403);
      }

      return jsonResponse({
        ok: true,
        status: "signed_in",
        seat_id: activeSeat.seat_id,
        name: activeSeat.name,
        role: activeSeat.role,
        is_owner: activeSeat.role === "host",
        token: activeSeat.session_token,
        house_id: meta.house_id,
        house_name: meta.name,
        slug: meta.slug || null,
        house_url: canonicalHouseUrl(meta, url.origin),
      });
    }

    // 5) Native iOS Sign in with Apple (ASAuthorizationAppleIDProvider)
    if (sub === "apple/native" && request.method === "POST") {
      const parsed = await readJsonBody(request);
      if (parsed.error) return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
      const body = parsed.data;
      const idToken = typeof body.identity_token === "string" ? body.identity_token.trim() : "";
      const expectedNonce = typeof body.nonce === "string" && body.nonce.trim() ? body.nonce.trim() : null;
      const mode = body.mode === "link" ? "link" : "porch";
      if (!idToken) {
        return jsonResponse({ ok: false, error: "missing_identity_token" }, 400);
      }

      const expectedBundleId = this.env?.APPLE_BUNDLE_ID || DEFAULT_APPLE_BUNDLE_ID;
      const verified = await verifyOidcIdToken({
        idToken,
        provider: "apple",
        expectedAudiences: [expectedBundleId, this.env?.APPLE_WEB_CLIENT_ID].filter(Boolean),
        expectedNonce,
        env: this.env,
      });
      if (!verified.ok) {
        return jsonResponse({ ok: false, error: verified.error }, 401);
      }

      const label = verified.email || "Apple Account";

      if (mode === "link") {
        const caller = await this._resolveCallerSeat(request);
        if (!caller.ok) return jsonResponse({ ok: false, error: caller.error }, caller.status);
        await dirFetch(this.env, "/internal/dir/identity/put", {
          method: "POST",
          body: {
            provider: "apple",
            subject: verified.sub,
            house_id: meta.house_id,
            seat_id: caller.seat.id,
            label,
            now_ms: nowMs,
          },
        });
        return jsonResponse({ ok: true, status: "linked", linked: true, provider: "apple", label });
      }

      const lookup = await dirFetch(this.env, "/internal/dir/identity/lookup", {
        method: "POST",
        body: { provider: "apple", subject: verified.sub, house_id: meta.house_id },
      });
      if (lookup.ok && lookup.data?.found && lookup.data.seat_id) {
        const activeSeat = this._lookupActiveSeatToken(meta, url.origin, lookup.data.seat_id);
        if (activeSeat) {
          return jsonResponse({
            ok: true,
            status: "signed_in",
            seat_id: activeSeat.seat_id,
            name: activeSeat.name,
            role: activeSeat.role,
            is_owner: activeSeat.role === "host",
            token: activeSeat.session_token,
            house_id: meta.house_id,
            house_name: meta.name,
            slug: meta.slug || null,
            house_url: canonicalHouseUrl(meta, url.origin),
          });
        }
        await dirFetch(this.env, "/internal/dir/identity/delete", {
          method: "POST",
          body: { house_id: meta.house_id, seat_id: lookup.data.seat_id, provider: "apple" },
        });
      }

      const pendingAuthCode = randomHex(24);
      await dirFetch(this.env, "/internal/dir/nonce/put", {
        method: "POST",
        body: {
          nonce: pendingAuthCode,
          kind: "pending_knock_auth",
          payload: {
            house_id: meta.house_id,
            kind: "oidc",
            data: { provider: "apple", subject: verified.sub, label },
          },
          expires_at_ms: nowMs + OAUTH_STATE_TTL_MS,
          now_ms: nowMs,
        },
      });
      const suggested = sanitizePlayerName(body.display_name || verified.name || "", "");
      return jsonResponse({
        ok: true,
        status: "needs_knock",
        provider: "apple",
        label,
        suggested_name: suggested,
        pending_auth_code: pendingAuthCode,
      });
    }

    // 6) Mint single-use link ticket so OAuth start URLs never carry seat tokens
    if (sub === "link-intent" && request.method === "POST") {
      const caller = await this._resolveCallerSeat(request);
      if (!caller.ok) return jsonResponse({ ok: false, error: caller.error }, caller.status);
      const ticket = randomHex(24);
      await dirFetch(this.env, "/internal/dir/nonce/put", {
        method: "POST",
        body: {
          nonce: ticket,
          kind: "link_ticket",
          payload: { house_id: meta.house_id, seat_id: caller.seat.id },
          expires_at_ms: nowMs + AUTH_CHALLENGE_TTL_MS,
          now_ms: nowMs,
        },
      });
      return jsonResponse({ ok: true, link_ticket: ticket });
    }

    // 7) Complete OAuth redirect (#auth_code=... or familycardhouse://auth?code=...)
    if (sub === "complete" && request.method === "POST") {
      const parsed = await readJsonBody(request);
      if (parsed.error) return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
      const code = typeof parsed.data?.code === "string" ? parsed.data.code.trim() : "";
      if (!code) return jsonResponse({ ok: false, error: "missing_auth_code" }, 400);

      const consumed = await dirFetch(this.env, "/internal/dir/nonce/consume", {
        method: "POST",
        body: { nonce: code, kind: "auth_code", now_ms: nowMs },
      });
      if (!consumed.ok || !consumed.data?.found || consumed.data.payload?.house_id !== meta.house_id) {
        return jsonResponse({ ok: false, error: "invalid_or_expired_auth_code" }, 400);
      }
      const p = consumed.data.payload;

      if (p.mode === "link" && p.seat_id) {
        const activeSeat = this._lookupActiveSeatToken(meta, url.origin, p.seat_id);
        if (!activeSeat) {
          return jsonResponse({ ok: false, error: "seat_revoked" }, 403);
        }
        await dirFetch(this.env, "/internal/dir/identity/put", {
          method: "POST",
          body: {
            provider: p.provider,
            subject: p.subject,
            house_id: meta.house_id,
            seat_id: p.seat_id,
            label: p.label || null,
            now_ms: nowMs,
          },
        });
        return jsonResponse({
          ok: true,
          status: "linked",
          linked: true,
          provider: p.provider,
          label: p.label || null,
        });
      }

      const lookup = await dirFetch(this.env, "/internal/dir/identity/lookup", {
        method: "POST",
        body: { provider: p.provider, subject: p.subject, house_id: meta.house_id },
      });
      if (lookup.ok && lookup.data?.found && lookup.data.seat_id) {
        const activeSeat = this._lookupActiveSeatToken(meta, url.origin, lookup.data.seat_id);
        if (activeSeat) {
          return jsonResponse({
            ok: true,
            status: "signed_in",
            seat_id: activeSeat.seat_id,
            name: activeSeat.name,
            role: activeSeat.role,
            is_owner: activeSeat.role === "host",
            token: activeSeat.session_token,
            house_id: meta.house_id,
            house_name: meta.name,
            slug: meta.slug || null,
            house_url: canonicalHouseUrl(meta, url.origin),
          });
        }
        await dirFetch(this.env, "/internal/dir/identity/delete", {
          method: "POST",
          body: { house_id: meta.house_id, seat_id: lookup.data.seat_id, provider: p.provider },
        });
      }

      const pendingAuthCode = randomHex(24);
      await dirFetch(this.env, "/internal/dir/nonce/put", {
        method: "POST",
        body: {
          nonce: pendingAuthCode,
          kind: "pending_knock_auth",
          payload: {
            house_id: meta.house_id,
            kind: "oidc",
            data: { provider: p.provider, subject: p.subject, label: p.label || null },
          },
          expires_at_ms: nowMs + OAUTH_STATE_TTL_MS,
          now_ms: nowMs,
        },
      });
      return jsonResponse({
        ok: true,
        status: "needs_knock",
        provider: p.provider,
        label: p.label || null,
        suggested_name: p.display_name || "",
        pending_auth_code: pendingAuthCode,
      });
    }

    // 8) List or remove linked identities for the signed-in chair
    if (sub === "identities" && request.method === "GET") {
      const caller = await this._resolveCallerSeat(request);
      if (!caller.ok) return jsonResponse({ ok: false, error: caller.error }, caller.status);
      const list = await dirFetch(
        this.env,
        `/internal/dir/seat-identities/${encodeURIComponent(meta.house_id)}/${encodeURIComponent(caller.seat.id)}`,
      );
      if (!list.ok) return jsonResponse({ ok: false, error: "storage_unavailable" }, 503);
      return jsonResponse({
        ok: true,
        seat_id: caller.seat.id,
        passkeys: list.data.passkeys || [],
        identities: list.data.identities || [],
      });
    }

    if (
      (sub === "identities" && request.method === "DELETE") ||
      (sub === "identities/remove" && request.method === "POST")
    ) {
      const caller = await this._resolveCallerSeat(request);
      if (!caller.ok) return jsonResponse({ ok: false, error: caller.error }, caller.status);
      const parsed = await readJsonBody(request);
      if (parsed.error) return jsonResponse({ ok: false, error: parsed.error }, parsed.status);
      const body = parsed.data;
      if (body.type === "passkey" && typeof body.credential_id === "string") {
        await dirFetch(this.env, "/internal/dir/passkey/delete", {
          method: "POST",
          body: {
            house_id: meta.house_id,
            seat_id: caller.seat.id,
            credential_id: body.credential_id,
          },
        });
        return jsonResponse({ ok: true, removed: true });
      }
      if (body.type === "oidc" && (body.provider === "apple" || body.provider === "google")) {
        await dirFetch(this.env, "/internal/dir/identity/delete", {
          method: "POST",
          body: {
            house_id: meta.house_id,
            seat_id: caller.seat.id,
            provider: body.provider,
          },
        });
        return jsonResponse({ ok: true, removed: true });
      }
      return jsonResponse({ ok: false, error: "invalid_identity_target" }, 400);
    }

    return jsonResponse({ ok: false, error: "not_found" }, 404);
  }

  async _handleExportBundle(request) {
    const meta = this._getMeta();
    if (!meta) {
      return jsonResponse({ ok: false, error: "house_not_found" }, 404);
    }
    const auth = await this._verifyAdminBearer(request, meta, { ownerOnly: true });
    if (!auth.ok) {
      return jsonResponse({ ok: false, error: auth.error }, auth.status);
    }

    const row = this._getBundleRow();
    if (!row) {
      return jsonResponse({ ok: false, error: "bundle_not_found" }, 404);
    }

    const header = JSON.stringify({ format: row.format, exported_at_ms: row.exported_at_ms, sha256: row.sha256 });
    return new Response(`${header.slice(0, -1)},"house":${row.house_json}}`, {
      headers: { ...CORS_HEADERS, "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" },
    });
  }

  async _handleImportBundle(request) {
    const meta = this._getMeta();
    if (!meta) {
      return jsonResponse({ ok: false, error: "house_not_found" }, 404);
    }
    const auth = await this._verifyAdminBearer(request, meta, { ownerOnly: true });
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
      `UPDATE house_meta SET name = ?, invite_code = ?, updated_at_ms = ?, admin_seat_id = NULL WHERE id = 1`,
      houseName, currentInvitation(parsed.data.house)?.code || "", nowMs,
    );
    if (meta.slug) {
      await dirFetch(this.env, "/internal/dir/update-house-name", {
        method: "POST",
        body: { house_id: meta.house_id, house_name: houseName, now_ms: nowMs },
      });
    }
    // The new bundle may contain the same seat IDs with different credentials.
    for (const { ws } of this._getOpenMembers()) safeClose(ws, CLOSE_REVOKED, "house_restored");

    return jsonResponse({
      ok: true,
      house_id: meta.house_id,
      name: houseName,
      sha256: check.sha256,
      seats: parsed.data.house.seats.length,
      updated_at_ms: nowMs,
    });
  }

  async _handleTable(request, url, operation) {
    if (operation.startsWith("internal/")) {
      return jsonResponse({ error: "not_found" }, 404);
    }
    const method = ["status", "house", "invite-info", "admission"].includes(operation) ? "GET"
      : operation === "admin/admission" || operation === "admin/invitation" || operation.startsWith("admin/rules/")
        ? "PUT" : "POST";
    if (request.method !== method) return jsonResponse({ error: "method_not_allowed" }, 405);
    const payload = method === "GET" ? { data: Object.fromEntries(url.searchParams) } : await readJsonBody(request);
    if (payload.error) return jsonResponse({ error: payload.error }, payload.status);
    const token = extractBearerToken(request);
    const hash = token ? await sha256Hex(token) : null;
    const iceServers = operation === "house" ? await this._resolveIceServers() : null;
    // Resolve credentials after the last await. No other turn may land between reading
    // this house, applying the player's move and saving the updated hand.
    const meta = this._getMeta();
    if (!meta) return jsonResponse({ error: "house_not_found" }, 404);
    if (["canceled", "expired", "revoked"].includes(meta.status)) {
      return jsonResponse({ error: "house_inactive" }, 403);
    }
    if (operation === "status") return jsonResponse({ online: true });
    const row = this._getBundleRow();
    if (!row) return jsonResponse({ error: "house_not_found" }, 404);
    const seat = token && managedSeat(JSON.parse(row.house_json), meta, token, hash);
    const result = this._tableTurn(meta, url.origin, row, operation, seat?.id, payload.data);

    // Post-turn directory side effects (admit promotes pending knock auth; deny/kick cleans up)
    if (!result.status) {
      const admitId = operation.match(/^admin\/admit\/(.+)$/)?.[1];
      if (admitId && result.body?.seat_id) {
        await dirFetch(this.env, "/internal/dir/pending/promote", {
          method: "POST",
          body: {
            admission_id: admitId,
            house_id: meta.house_id,
            seat_id: result.body.seat_id,
            now_ms: getNowMs(this.env),
          },
        });
      }
      const denyId = operation.match(/^admin\/deny\/(.+)$/)?.[1];
      if (denyId) {
        await dirFetch(this.env, "/internal/dir/pending/delete", {
          method: "POST",
          body: { admission_id: denyId },
        });
      }
      const kickedId = operation.match(/^admin\/kick\/(.+)$/)?.[1];
      if (kickedId) {
        await dirFetch(this.env, "/internal/dir/seat/revoke", {
          method: "POST",
          body: { house_id: meta.house_id, seat_id: kickedId },
        });
      }
    }

    const outBody =
      !result.status && operation === "house"
        ? this._enrichHouseState(result.body, meta, url.origin, iceServers)
        : result.body;
    return jsonResponse(outBody, result.status || 200, { "Referrer-Policy": "no-referrer" });
  }

  _tableTurn(meta, origin, row, operation, actor, input) {
    const result = runTable({
      house_url: canonicalHouseUrl(meta, origin),
      house_json: row.house_json, operation, actor, input,
      online: this._collectPresence().online_seat_ids,
    });
    if (!result.house_json) return result;
    if (textEncoder.encode(result.house_json).length > MAX_BUNDLE_BYTES) {
      return { status: 413, body: { message: "The house is too large to save." } };
    }
    const now = Date.now();
    const sql = this.state.storage.sql;
    // The subscriber keeps their own hand when they give another player hosting duties.
    if (meta.admin_seat_id === null && operation.startsWith("admin/hand-down/")) {
      const priorHost = JSON.parse(row.house_json).seats.find(s => s.active && s.role === "host");
      sql.exec("UPDATE house_meta SET admin_seat_id = ? WHERE id = 1", priorHost?.id ?? "");
    }
    sql.exec(
      "UPDATE house_bundle SET house_json = ?, sha256 = ?, exported_at_ms = ?, updated_at_ms = ? WHERE id = 1",
      result.house_json, result.sha256, now, now,
    );
    const code = result.invite_code ?? "";
    if (code !== meta.invite_code) {
      sql.exec("UPDATE house_meta SET invite_code = ?, updated_at_ms = ? WHERE id = 1", code, now);
    }
    const moved = operation.match(/^admin\/(?:kick|takeover)\/(.+)$/)?.[1];
    if (moved && moved === meta.admin_seat_id) {
      sql.exec("UPDATE house_meta SET admin_seat_id = '' WHERE id = 1");
    }
    const roleChangedSeat = operation.match(/^admin\/role\/(.+)$/)?.[1];
    const nextRole = result.body?.role;
    for (const { ws, att } of this._getOpenMembers()) {
      if (att.seat_id === moved) {
        safeClose(ws, CLOSE_REVOKED, "seat_moved");
        continue;
      }
      if (roleChangedSeat && att.seat_id === roleChangedSeat && nextRole) {
        this._writeAttachment(ws, { ...att, role: nextRole });
      }
      const msg = result.messages[att.seat_id];
      if (msg) this._safeSendJson(ws, this._enrichHouseState(msg, meta, att.origin || origin));
    }
    return result;
  }

  async _handleWsConnect(request, url) {
    const upgrade = request.headers.get("Upgrade");
    if (!upgrade || upgrade.toLowerCase() !== "websocket") {
      return jsonResponse({ ok: false, error: "upgrade_required" }, 426);
    }

    const supplied = extractRoomAuth(request, url) || url.searchParams.get("token");
    const token = supplied && supplied.length <= MAX_AUTH_LEN ? supplied : null;
    const hash = token ? await sha256Hex(token) : null;
    const iceServers = await this._resolveIceServers();
    const meta = this._getMeta();
    if (!meta) {
      return jsonResponse({ ok: false, error: "house_not_found" }, 404);
    }
    if (meta.status === "canceled" || meta.status === "expired" || meta.status === "revoked") {
      return jsonResponse({ ok: false, error: "house_inactive" }, 403);
    }

    const bundleRow = this._getBundleRow();
    const house = bundleRow ? JSON.parse(bundleRow.house_json) : null;

    const seat = managedSeat(house, meta, token, hash);
    let identity = seat && { seat_id: seat.id, name: seat.name, role: seat.role };
    // An unseated signal-only visitor cannot bypass admission, consume a limited
    // invitation or receive a game view. The table uses POST /api/join first.
    const code = url.searchParams.get("invite");
    if (!identity && !supplied && code && code.length <= MAX_AUTH_LEN && house?.game_id && house.invites?.some(i =>
      !i.revoked && !i.require_host_admission && i.max_uses == null && constantTimeEqual(i.code, code) &&
      (i.expires_at_ms == null || Date.now() < i.expires_at_ms))) {
      identity = {
        seat_id: `guest_${randomHex(6)}`,
        name: sanitizePlayerName(url.searchParams.get("name"), "Guest"),
        role: "spectator",
      };
    }

    if (!identity) {
      return jsonResponse({ ok: false, error: "unauthorized" }, 401);
    }

    const pair = new WebSocketPair();
    const client = pair[0];
    const server = pair[1];

    this.state.acceptWebSocket(server, ["member", `seat:${identity.seat_id}`]);
    this._writeAttachment(server, {
      origin: url.origin,
      owner: !!token && constantTimeEqual(hash, meta.admin_token_hash),
      house_id: meta.house_id,
      seat_id: identity.seat_id,
      name: identity.name,
      role: identity.role,
    });

    const presence = this._collectPresence();
    this._safeSendJson(server, {
      type: "peer_presence",
      house_id: meta.house_id,
      your_seat_id: identity.seat_id,
      ...presence,
    });

    if (seat) {
      const initial = this._tableTurn(meta, url.origin, bundleRow, "house", seat.id, {});
      if (!initial.status) {
        this._safeSendJson(server, this._enrichHouseState(initial.body, meta, url.origin, iceServers));
      }
    }
    this._broadcastPresence(meta.house_id, presence, server);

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

      case "start_game":
      case "game_action": {
        const meta = this._getMeta();
        if (!meta || ["canceled", "expired", "revoked"].includes(meta.status)) {
          safeClose(ws, CLOSE_REVOKED, "house_inactive");
          return;
        }
        const op = msg.type === "start_game" ? "game/start" : "game/action";
        const result = this._tableTurn(meta, att.origin, this._getBundleRow(), op, att.seat_id, msg);
        if (result.status) {
          this._safeSendJson(ws, { type: "action_rejected", code: "illegal_move", message: result.body.message });
        }
        break;
      }

      case "update_media_state": {
        this._broadcastJson({
          type: "signal", from_seat: att.seat_id,
          payload: { signal: "media_state", audio_enabled: !!msg.audio_enabled,
            video_enabled: !!msg.video_enabled, in_external_call: !!msg.in_external_call,
            sharing_moment: !!msg.sharing_moment },
        }, ws);
        break;
      }

      case "house_message": {
        this._broadcastJson({ ...msg, from_seat: att.seat_id, from_name: att.name, ts }, ws);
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
    this._broadcastPresence(att.house_id, this._collectPresence(ws), ws);
  }
}
