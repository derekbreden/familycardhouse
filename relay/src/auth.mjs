// Zero-dependency Passkey (WebAuthn ES256/RS256), Sign in with Apple, Sign in with Google,
// and claimable house subdomain validation for Cloudflare Workers (Web Standards Crypto).

export const WEBAUTHN_RP_ID = "familycardhouse.com";
export const WEBAUTHN_RP_NAME = "Family Card House";
export const HOUSE_BASE_DOMAIN = "familycardhouse.com";

const SLUG_RE = /^[a-z0-9](?:[a-z0-9-]{1,30}[a-z0-9])?$/;

export const RESERVED_SLUGS = new Set([
  "www", "relay", "api", "status", "mail", "docs", "cdn", "demo", "downloads",
  "app", "apps", "auth", "login", "signin", "signup", "admin", "support", "help",
  "blog", "staging", "beta", "test", "dev", "play", "join", "house", "houses",
  "static", "assets", "media", "turn", "ws", "wss", "ftp", "smtp", "imap", "pop",
  "ns1", "ns2", "mx", "fch", "billing", "checkout", "stripe", "apple", "google",
  "privacy", "terms", "contact", "about", "home", "family", "cards", "pitch",
  "tiles", "nerts", "bridge", "cribbage", "rollinggreen", "shuffle", "cloud",
  "account", "accounts", "settings", "manage", "host", "guest", "guests",
]);

const textEncoder = new TextEncoder();
const textDecoder = new TextDecoder();
const fatalDecoder = new TextDecoder("utf-8", { fatal: true });

const jwksCache = new Map(); // url -> { fetchedAtMs, keys }
const JWKS_TTL_MS = 10 * 60 * 1000;

export function normalizeHouseSlug(raw) {
  if (typeof raw !== "string") return "";
  return raw
    .trim()
    .toLowerCase()
    .replace(/^https?:\/\//, "")
    .replace(/\.familycardhouse\.com(?:\/.*)?$/, "")
    .replace(/[^a-z0-9-]/g, "")
    .replace(/-{2,}/g, "-")
    .replace(/^-+|-+$/g, "");
}

export function validateHouseSlug(raw) {
  const slug = normalizeHouseSlug(raw);
  if (!slug || slug.length < 3) {
    return { ok: false, slug, error: "slug_too_short", message: "Choose at least 3 letters or numbers." };
  }
  if (slug.length > 32) {
    return { ok: false, slug, error: "slug_too_long", message: "Keep the web address under 32 characters." };
  }
  if (!SLUG_RE.test(slug) || slug.includes("--")) {
    return { ok: false, slug, error: "invalid_slug", message: "Use lowercase letters, numbers, and single hyphens." };
  }
  if (slug.startsWith("fch-")) {
    return { ok: false, slug, error: "reserved_slug", message: "That address prefix is reserved." };
  }
  if (RESERVED_SLUGS.has(slug)) {
    return { ok: false, slug, error: "reserved_slug", message: "That address is reserved. Try another name." };
  }
  return { ok: true, slug };
}

export function bytesToBase64(bytes) {
  let bin = "";
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    bin += String.fromCharCode(...bytes.subarray(i, i + chunk));
  }
  return btoa(bin);
}

export function bytesToBase64Url(bytes) {
  return bytesToBase64(bytes).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

export function base64UrlToBytes(b64u) {
  if (typeof b64u !== "string" || !/^[A-Za-z0-9_-]+$/.test(b64u)) return null;
  const pad = (4 - (b64u.length % 4)) % 4;
  if (pad === 3) return null;
  const b64 = b64u.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat(pad);
  try {
    const bin = atob(b64);
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  } catch {
    return null;
  }
}

async function sha256Bytes(input) {
  const bytes = typeof input === "string" ? textEncoder.encode(input) : input;
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return new Uint8Array(digest);
}

export async function sha256HexAuth(input) {
  const bytes = await sha256Bytes(input);
  let out = "";
  for (let i = 0; i < bytes.length; i++) out += bytes[i].toString(16).padStart(2, "0");
  return out;
}

function bytesEqual(a, b) {
  if (!(a instanceof Uint8Array) || !(b instanceof Uint8Array)) return false;
  if (a.byteLength !== b.byteLength) return false;
  let diff = 0;
  for (let i = 0; i < a.byteLength; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

export function isAllowedWebAuthnOrigin(origin, env) {
  if (typeof origin !== "string" || !origin) return false;
  let parsed;
  try {
    parsed = new URL(origin);
  } catch {
    return false;
  }
  if (parsed.protocol === "https:") {
    const h = parsed.hostname.toLowerCase();
    if (h === HOUSE_BASE_DOMAIN) return true;
    if (h.endsWith(`.${HOUSE_BASE_DOMAIN}`) && h.split(".").length === 3) return true;
    return false;
  }
  if (
    env?.ALLOW_LOCAL_WEBAUTHN === "true" &&
    parsed.protocol === "http:" &&
    (parsed.hostname === "localhost" || parsed.hostname === "127.0.0.1")
  ) {
    return true;
  }
  return false;
}

// ---------------------------------------------------------------------------
// Minimal RFC 8949 CBOR decoder (covers WebAuthn attestationObject & COSE keys)
// ---------------------------------------------------------------------------

export function decodeCbor(bytes, startOffset = 0) {
  let offset = startOffset;

  function readUint(ai) {
    if (ai < 24) return ai;
    if (ai === 24) {
      if (offset + 1 > bytes.length) throw new Error("cbor_eof");
      return bytes[offset++];
    }
    if (ai === 25) {
      if (offset + 2 > bytes.length) throw new Error("cbor_eof");
      const v = (bytes[offset] << 8) | bytes[offset + 1];
      offset += 2;
      return v;
    }
    if (ai === 26) {
      if (offset + 4 > bytes.length) throw new Error("cbor_eof");
      const v =
        ((bytes[offset] << 24) >>> 0) +
        (bytes[offset + 1] << 16) +
        (bytes[offset + 2] << 8) +
        bytes[offset + 3];
      offset += 4;
      return v;
    }
    if (ai === 27) {
      if (offset + 8 > bytes.length) throw new Error("cbor_eof");
      let v = 0n;
      for (let i = 0; i < 8; i++) v = (v << 8n) | BigInt(bytes[offset++]);
      return Number(v);
    }
    throw new Error("cbor_unsupported_length");
  }

  function readItem(depth = 0) {
    if (depth > 16 || offset >= bytes.length) throw new Error("cbor_invalid");
    const initial = bytes[offset++];
    const major = initial >> 5;
    const ai = initial & 0x1f;

    switch (major) {
      case 0: // unsigned int
        return readUint(ai);
      case 1: // negative int
        return -1 - readUint(ai);
      case 2: { // byte string
        const len = readUint(ai);
        if (offset + len > bytes.length) throw new Error("cbor_eof");
        const slice = bytes.subarray(offset, offset + len);
        offset += len;
        return slice;
      }
      case 3: { // utf-8 text string
        const len = readUint(ai);
        if (offset + len > bytes.length) throw new Error("cbor_eof");
        const str = textDecoder.decode(bytes.subarray(offset, offset + len));
        offset += len;
        return str;
      }
      case 4: { // array
        const len = readUint(ai);
        const arr = [];
        for (let i = 0; i < len; i++) arr.push(readItem(depth + 1));
        return arr;
      }
      case 5: { // map (preserve integer keys via Map)
        const len = readUint(ai);
        const map = new Map();
        for (let i = 0; i < len; i++) {
          const k = readItem(depth + 1);
          const v = readItem(depth + 1);
          map.set(k, v);
        }
        return map;
      }
      case 6: // tag
        readUint(ai);
        return readItem(depth + 1);
      case 7: { // simple / float
        if (ai === 20) return false;
        if (ai === 21) return true;
        if (ai === 22 || ai === 23) return null;
        if (ai === 24) { offset += 1; return null; }
        if (ai === 25) { offset += 2; return null; }
        if (ai === 26) { offset += 4; return null; }
        if (ai === 27) { offset += 8; return null; }
        throw new Error("cbor_unsupported_simple");
      }
      default:
        throw new Error("cbor_invalid_major");
    }
  }

  const value = readItem(0);
  return { value, offset };
}

function derEcdsaToP1363(der, coordLen = 32) {
  if (!(der instanceof Uint8Array) || der.length < 8 || der[0] !== 0x30) return null;
  let pos = 1;
  let seqLen = der[pos++];
  if (seqLen & 0x80) {
    const n = seqLen & 0x7f;
    if (n === 0 || n > 2 || pos + n > der.length) return null;
    seqLen = 0;
    for (let i = 0; i < n; i++) seqLen = (seqLen << 8) | der[pos++];
  }
  if (pos + seqLen !== der.length) return null;
  const out = new Uint8Array(coordLen * 2);
  for (let i = 0; i < 2; i++) {
    if (pos >= der.length || der[pos++] !== 0x02) return null;
    let len = der[pos++];
    if (len === 0 || pos + len > der.length) return null;
    let val = der.subarray(pos, pos + len);
    pos += len;
    while (val.length > 1 && val[0] === 0x00) val = val.subarray(1);
    if (val.length > coordLen) return null;
    out.set(val, i * coordLen + (coordLen - val.length));
  }
  return pos === der.length ? out : null;
}

export function parseAuthenticatorData(authData) {
  if (!(authData instanceof Uint8Array) || authData.byteLength < 37) return null;
  const rpIdHash = authData.subarray(0, 32);
  const flags = authData[32];
  const view = new DataView(authData.buffer, authData.byteOffset, authData.byteLength);
  const signCount = view.getUint32(33, false);
  const up = Boolean(flags & 0x01);
  const uv = Boolean(flags & 0x04);
  const at = Boolean(flags & 0x40);

  let credentialId = null;
  let coseKey = null;

  if (at) {
    if (authData.byteLength < 55) return null;
    // bytes 37..53 are AAGUID (16B)
    const credIdLen = view.getUint16(53, false);
    const credStart = 55;
    const credEnd = credStart + credIdLen;
    if (credIdLen === 0 || credEnd >= authData.byteLength) return null;
    credentialId = authData.subarray(credStart, credEnd);
    try {
      const decoded = decodeCbor(authData, credEnd);
      if (decoded.value instanceof Map) {
        coseKey = decoded.value;
      }
    } catch {
      return null;
    }
  }

  return { rpIdHash, flags, up, uv, at, signCount, credentialId, coseKey };
}

export function coseKeyToJwk(cose) {
  if (!(cose instanceof Map)) return null;
  const kty = cose.get(1);
  const alg = cose.get(3);

  // EC2 P-256 (ES256)
  if (kty === 2 && (alg === -7 || alg === undefined)) {
    const crv = cose.get(-1);
    const x = cose.get(-2);
    const y = cose.get(-3);
    if (crv !== 1 || !(x instanceof Uint8Array) || !(y instanceof Uint8Array)) return null;
    if (x.byteLength !== 32 || y.byteLength !== 32) return null;
    return {
      alg: -7,
      jwk: {
        kty: "EC",
        crv: "P-256",
        x: bytesToBase64Url(x),
        y: bytesToBase64Url(y),
      },
    };
  }

  // RSA (RS256)
  if (kty === 3 && (alg === -257 || alg === undefined)) {
    const n = cose.get(-1);
    const e = cose.get(-2);
    if (!(n instanceof Uint8Array) || !(e instanceof Uint8Array)) return null;
    return {
      alg: -257,
      jwk: {
        kty: "RSA",
        n: bytesToBase64Url(n),
        e: bytesToBase64Url(e),
      },
    };
  }

  return null;
}

export function effectiveWebAuthnRpId(origin, env) {
  if (env?.ALLOW_LOCAL_WEBAUTHN === "true" && typeof origin === "string") {
    try {
      const u = new URL(origin);
      if (u.hostname === "localhost" || u.hostname === "127.0.0.1") {
        return u.hostname;
      }
    } catch {
      // Fall through to default RP ID.
    }
  }
  return env?.WEBAUTHN_RP_ID || WEBAUTHN_RP_ID;
}

export async function verifyPasskeyRegistration({ credential, expectedChallenge, expectedRpId, env }) {
  if (!credential || typeof credential !== "object") {
    return { ok: false, error: "invalid_passkey_payload" };
  }
  const resp = credential.response || credential;
  const clientDataB64u = resp.clientDataJSON;
  const attestationB64u = resp.attestationObject;
  if (typeof clientDataB64u !== "string" || typeof attestationB64u !== "string") {
    return { ok: false, error: "missing_passkey_fields" };
  }
  const clientDataBytes = base64UrlToBytes(clientDataB64u);
  const attestationBytes = base64UrlToBytes(attestationB64u);
  if (!clientDataBytes || !attestationBytes) {
    return { ok: false, error: "invalid_passkey_encoding" };
  }

  let clientData;
  try {
    clientData = JSON.parse(fatalDecoder.decode(clientDataBytes));
  } catch {
    return { ok: false, error: "invalid_client_data" };
  }

  if (clientData.type !== "webauthn.create") {
    return { ok: false, error: "invalid_client_data_type" };
  }
  if (clientData.challenge !== expectedChallenge) {
    return { ok: false, error: "challenge_mismatch" };
  }
  if (!isAllowedWebAuthnOrigin(clientData.origin, env)) {
    return { ok: false, error: "origin_not_allowed" };
  }

  let attestation;
  try {
    attestation = decodeCbor(attestationBytes).value;
  } catch {
    return { ok: false, error: "invalid_attestation_cbor" };
  }
  const authDataBytes = attestation instanceof Map ? attestation.get("authData") : null;
  if (!(authDataBytes instanceof Uint8Array)) {
    return { ok: false, error: "missing_auth_data" };
  }

  const parsed = parseAuthenticatorData(authDataBytes);
  if (!parsed || !parsed.up || !parsed.at || !parsed.credentialId || !parsed.coseKey) {
    return { ok: false, error: "invalid_auth_data" };
  }

  const rpId = expectedRpId || effectiveWebAuthnRpId(clientData.origin, env);
  const expectedRpHash = await sha256Bytes(rpId);
  if (!bytesEqual(parsed.rpIdHash, expectedRpHash)) {
    return { ok: false, error: "rp_id_mismatch" };
  }

  const keyInfo = coseKeyToJwk(parsed.coseKey);
  if (!keyInfo) {
    return { ok: false, error: "unsupported_passkey_algorithm" };
  }

  // Validate key imports cleanly into Web Crypto
  try {
    await importPasskeyPublicKey(keyInfo.jwk, keyInfo.alg);
  } catch {
    return { ok: false, error: "invalid_passkey_public_key" };
  }

  const credentialId = bytesToBase64Url(parsed.credentialId);
  return {
    ok: true,
    credentialId,
    jwk: keyInfo.jwk,
    alg: keyInfo.alg,
    signCount: parsed.signCount,
  };
}

async function importPasskeyPublicKey(jwk, alg) {
  if (alg === -7) {
    return crypto.subtle.importKey(
      "jwk",
      jwk,
      { name: "ECDSA", namedCurve: "P-256" },
      false,
      ["verify"],
    );
  }
  if (alg === -257) {
    return crypto.subtle.importKey(
      "jwk",
      jwk,
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["verify"],
    );
  }
  throw new Error("unsupported_alg");
}

export async function verifyPasskeyAssertion({ credential, expectedChallenge, expectedRpId, storedKey, env }) {
  if (!credential || typeof credential !== "object" || !storedKey) {
    return { ok: false, error: "invalid_assertion_payload" };
  }
  const resp = credential.response || credential;
  const clientDataBytes = base64UrlToBytes(resp.clientDataJSON);
  const authDataBytes = base64UrlToBytes(resp.authenticatorData);
  const sigBytes = base64UrlToBytes(resp.signature);
  if (!clientDataBytes || !authDataBytes || !sigBytes) {
    return { ok: false, error: "invalid_assertion_encoding" };
  }

  let clientData;
  try {
    clientData = JSON.parse(fatalDecoder.decode(clientDataBytes));
  } catch {
    return { ok: false, error: "invalid_client_data" };
  }

  if (clientData.type !== "webauthn.get") {
    return { ok: false, error: "invalid_client_data_type" };
  }
  if (clientData.challenge !== expectedChallenge) {
    return { ok: false, error: "challenge_mismatch" };
  }
  if (!isAllowedWebAuthnOrigin(clientData.origin, env)) {
    return { ok: false, error: "origin_not_allowed" };
  }

  const parsed = parseAuthenticatorData(authDataBytes);
  if (!parsed || !parsed.up) {
    return { ok: false, error: "invalid_auth_data" };
  }

  const rpId = expectedRpId || effectiveWebAuthnRpId(clientData.origin, env);
  const expectedRpHash = await sha256Bytes(rpId);
  if (!bytesEqual(parsed.rpIdHash, expectedRpHash)) {
    return { ok: false, error: "rp_id_mismatch" };
  }

  if (storedKey.signCount > 0 && parsed.signCount > 0 && parsed.signCount <= storedKey.signCount) {
    return { ok: false, error: "cloned_authenticator" };
  }

  const clientHash = await sha256Bytes(clientDataBytes);
  const signedData = new Uint8Array(authDataBytes.byteLength + clientHash.byteLength);
  signedData.set(authDataBytes, 0);
  signedData.set(clientHash, authDataBytes.byteLength);

  let pubKey;
  try {
    pubKey = await importPasskeyPublicKey(storedKey.jwk, storedKey.alg);
  } catch {
    return { ok: false, error: "invalid_stored_key" };
  }

  let verified = false;
  if (storedKey.alg === -7) {
    const p1363 = derEcdsaToP1363(sigBytes, 32) || (sigBytes.byteLength === 64 ? sigBytes : null);
    if (!p1363) return { ok: false, error: "invalid_signature_format" };
    verified = await crypto.subtle.verify(
      { name: "ECDSA", hash: "SHA-256" },
      pubKey,
      p1363,
      signedData,
    );
  } else if (storedKey.alg === -257) {
    verified = await crypto.subtle.verify(
      { name: "RSASSA-PKCS1-v1_5" },
      pubKey,
      sigBytes,
      signedData,
    );
  }

  if (!verified) {
    return { ok: false, error: "invalid_passkey_signature" };
  }

  return { ok: true, signCount: parsed.signCount };
}

// ---------------------------------------------------------------------------
// OIDC ID Token Verification (Sign in with Apple & Sign in with Google)
// ---------------------------------------------------------------------------

async function fetchJwksKeys(jwksUrl, env, forceRefresh = false) {
  if (env?.__TEST_JWKS?.[jwksUrl]) {
    return env.__TEST_JWKS[jwksUrl];
  }
  const now = Date.now();
  const cached = jwksCache.get(jwksUrl);
  if (!forceRefresh && cached && now - cached.fetchedAtMs < JWKS_TTL_MS) {
    return cached.keys;
  }
  const fetcher = typeof env?.__TEST_FETCH === "function" ? env.__TEST_FETCH : fetch;
  const res = await fetcher(jwksUrl, { headers: { Accept: "application/json" } });
  if (!res.ok) throw new Error(`jwks_http_${res.status}`);
  const data = await res.json();
  const keys = Array.isArray(data?.keys) ? data.keys : [];
  jwksCache.set(jwksUrl, { fetchedAtMs: now, keys });
  return keys;
}

export async function verifyOidcIdToken({
  idToken,
  provider,
  expectedAudiences,
  expectedNonce = null,
  env,
}) {
  if (typeof idToken !== "string" || !idToken.trim()) {
    return { ok: false, error: "missing_id_token" };
  }
  const parts = idToken.trim().split(".");
  if (parts.length !== 3) {
    return { ok: false, error: "invalid_id_token" };
  }
  const [headerB64u, payloadB64u, sigB64u] = parts;
  const headerBytes = base64UrlToBytes(headerB64u);
  const payloadBytes = base64UrlToBytes(payloadB64u);
  const sigBytes = base64UrlToBytes(sigB64u);
  if (!headerBytes || !payloadBytes || !sigBytes) {
    return { ok: false, error: "invalid_id_token_encoding" };
  }

  let header;
  let payload;
  try {
    header = JSON.parse(fatalDecoder.decode(headerBytes));
    payload = JSON.parse(fatalDecoder.decode(payloadBytes));
  } catch {
    return { ok: false, error: "invalid_id_token_json" };
  }

  const config =
    provider === "apple"
      ? {
          jwksUrl: "https://appleid.apple.com/auth/keys",
          issuers: new Set(["https://appleid.apple.com"]),
        }
      : provider === "google"
        ? {
            jwksUrl: "https://www.googleapis.com/oauth2/v3/certs",
            issuers: new Set(["https://accounts.google.com", "accounts.google.com"]),
          }
        : null;
  if (!config) {
    return { ok: false, error: "unsupported_provider" };
  }

  if (!config.issuers.has(payload.iss)) {
    return { ok: false, error: "invalid_issuer" };
  }

  const audList = (Array.isArray(expectedAudiences) ? expectedAudiences : [expectedAudiences]).filter(Boolean);
  const tokenAuds = Array.isArray(payload.aud) ? payload.aud : [payload.aud];
  if (!audList.some((a) => tokenAuds.includes(a))) {
    return { ok: false, error: "invalid_audience" };
  }

  const nowSec =
    typeof env?.__TEST_NOW_SEC === "number" ? env.__TEST_NOW_SEC : Math.floor(Date.now() / 1000);
  if (typeof payload.exp !== "number" || payload.exp <= nowSec - 60) {
    return { ok: false, error: "id_token_expired" };
  }

  if (expectedNonce) {
    const tokenNonce = typeof payload.nonce === "string" ? payload.nonce : "";
    const hashedNonce = await sha256HexAuth(expectedNonce);
    if (tokenNonce !== expectedNonce && tokenNonce !== hashedNonce) {
      return { ok: false, error: "nonce_mismatch" };
    }
  }

  if (typeof payload.sub !== "string" || !payload.sub.trim()) {
    return { ok: false, error: "missing_subject" };
  }

  let keys;
  try {
    keys = await fetchJwksKeys(config.jwksUrl, env, false);
  } catch {
    return { ok: false, error: "jwks_fetch_failed" };
  }
  let jwk = keys.find((k) => (!header.kid || k.kid === header.kid));
  if (!jwk) {
    try {
      keys = await fetchJwksKeys(config.jwksUrl, env, true);
      jwk = keys.find((k) => (!header.kid || k.kid === header.kid));
    } catch {
      return { ok: false, error: "jwks_fetch_failed" };
    }
  }
  if (!jwk) {
    return { ok: false, error: "signing_key_not_found" };
  }

  const signingInput = textEncoder.encode(`${headerB64u}.${payloadB64u}`);
  let validSig = false;
  try {
    if (header.alg === "RS256") {
      const key = await crypto.subtle.importKey(
        "jwk",
        jwk,
        { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
        false,
        ["verify"],
      );
      validSig = await crypto.subtle.verify({ name: "RSASSA-PKCS1-v1_5" }, key, sigBytes, signingInput);
    } else if (header.alg === "ES256") {
      const key = await crypto.subtle.importKey(
        "jwk",
        jwk,
        { name: "ECDSA", namedCurve: "P-256" },
        false,
        ["verify"],
      );
      validSig = await crypto.subtle.verify(
        { name: "ECDSA", hash: "SHA-256" },
        key,
        sigBytes,
        signingInput,
      );
    }
  } catch {
    return { ok: false, error: "signature_verification_error" };
  }

  if (!validSig) {
    return { ok: false, error: "invalid_id_token_signature" };
  }

  return {
    ok: true,
    sub: payload.sub.trim(),
    email: typeof payload.email === "string" ? payload.email.trim() : null,
    name: typeof payload.name === "string" ? payload.name.trim() : null,
  };
}
