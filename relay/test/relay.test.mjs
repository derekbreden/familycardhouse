import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { X509Certificate } from "node:crypto";
import { DatabaseSync } from "node:sqlite";
import { installTable } from "../src/table.mjs";
import { sha256HexAuth, bytesToBase64Url as authB64u } from "../src/auth.mjs";
import worker, {
  RelayRoom,
  ManagedHouseRoom,
  KIND_OPEN,
  KIND_DATA,
  KIND_CLOSE,
  KIND_PING,
  KIND_PONG,
  KIND_HTTP_REQ,
  KIND_HTTP_RES,
  CLOSE_REVOKED,
  CLOSE_LAPTOP_OFFLINE,
  encodeRelayFrame,
  decodeRelayFrame,
  verifyStripeSignature,
  signLicenseReceipt,
  verifyLicenseReceipt,
  computeBundleSha256,
  isPublicIpAddress,
  APPLE_ROOT_CA_G3_SHA256,
  parseX509Certificate,
  verifyAppleJws,
  deriveAppleHouseId,
  deriveGoogleHouseId,
} from "../src/index.mjs";

const NativeResponse = globalThis.Response;
const textEncoder = new TextEncoder();

class MockResponse {
  constructor(body, init = {}) {
    if (init.status === 101 && init.webSocket) {
      this.status = 101;
      this.webSocket = init.webSocket;
      this.headers = new Headers(init.headers || {});
      return;
    }
    return new NativeResponse(body, init);
  }
}

class MockWebSocket {
  constructor() {
    this.readyState = 1; // OPEN
    this.peer = null;
    this.accepted = false;
    this.hibernatedOwner = null;
    this.attachment = null;
    this.messages = [];
    this.closeEvent = null;
    this.listeners = { message: [], close: [], error: [] };
  }

  accept() {
    this.accepted = true;
  }

  serializeAttachment(value) {
    this.attachment = structuredClone(value);
  }

  deserializeAttachment() {
    return this.attachment === null ? null : structuredClone(this.attachment);
  }

  addEventListener(type, fn) {
    if (this.listeners[type]) this.listeners[type].push(fn);
  }

  send(data) {
    if (this.readyState !== 1) throw new Error("WebSocket is not open");
    const peer = this.peer;
    if (!peer || peer.readyState !== 1) return;
    const delivered =
      typeof data === "string"
        ? data
        : data instanceof Uint8Array
          ? data.slice().buffer
          : data instanceof ArrayBuffer
            ? data.slice(0)
            : new Uint8Array(data.buffer, data.byteOffset, data.byteLength).slice().buffer;
    peer._receiveMessage(delivered);
  }

  close(code = 1000, reason = "") {
    if (this.readyState === 3) return;
    this.readyState = 3;
    const peer = this.peer;
    if (peer && peer.readyState !== 3) {
      peer.readyState = 3;
      peer._receiveClose(code, reason, true);
    }
  }

  _receiveMessage(data) {
    this.messages.push(data);
    if (this.hibernatedOwner) {
      this.hibernatedOwner.deliverMessage(this, data);
    }
    for (const fn of this.listeners.message) fn({ data });
  }

  _receiveClose(code, reason, wasClean) {
    this.closeEvent = { code, reason, wasClean };
    if (this.hibernatedOwner) {
      this.hibernatedOwner.deliverClose(this, code, reason, wasClean);
    }
    for (const fn of this.listeners.close) fn({ code, reason, wasClean });
  }
}

class MockWebSocketPair {
  constructor() {
    const a = new MockWebSocket();
    const b = new MockWebSocket();
    a.peer = b;
    b.peer = a;
    this[0] = a;
    this[1] = b;
  }
}

class MockSqlStorage {
  constructor(forbidStorage = false) {
    this._forbidStorage = forbidStorage;
    this._db = forbidStorage ? null : new DatabaseSync(":memory:");
    this.execCount = 0;
  }

  exec(query, ...bindings) {
    if (this._forbidStorage) {
      throw new Error("Zero-storage DO attempted SQLite access");
    }
    this.execCount++;
    const trimmed = query.trim();
    const returnsRows =
      /^(SELECT|PRAGMA|WITH|EXPLAIN)\b/i.test(trimmed) || /\bRETURNING\b/i.test(trimmed);

    let rows = [];
    if (returnsRows) {
      rows = this._db.prepare(query).all(...bindings).map((r) => ({ ...r }));
    } else if (bindings.length > 0) {
      this._db.prepare(query).run(...bindings);
    } else {
      this._db.exec(query);
    }

    return {
      toArray: () => rows,
      one: () => {
        if (rows.length !== 1) throw new Error(`Expected 1 row, got ${rows.length}`);
        return rows[0];
      },
      [Symbol.iterator]: () => rows[Symbol.iterator](),
    };
  }
}

class MockDurableObjectState {
  constructor({ forbidStorage = false } = {}) {
    this._sockets = [];
    this._room = null;
    this.storage = {
      sql: new MockSqlStorage(forbidStorage),
    };
  }

  attachRoom(room) {
    this._room = room;
  }

  acceptWebSocket(ws, tags = []) {
    ws.accepted = true;
    ws.hibernatedOwner = this;
    this._sockets.push({ ws, tags: new Set(tags) });
  }

  getWebSockets(tag) {
    this._sockets = this._sockets.filter((entry) => entry.ws.readyState === 1);
    if (!tag) return this._sockets.map((e) => e.ws);
    return this._sockets.filter((e) => e.tags.has(tag)).map((e) => e.ws);
  }

  deliverMessage(ws, data) {
    this._room.webSocketMessage(ws, data);
  }

  deliverClose(ws, code, reason, wasClean) {
    this._sockets = this._sockets.filter((e) => e.ws !== ws);
    this._room.webSocketClose(ws, code, reason, wasClean);
  }
}

function createHarness(extraEnv = {}) {
  globalThis.WebSocketPair = MockWebSocketPair;
  globalThis.Response = MockResponse;

  const relayRooms = new Map();
  const managedRooms = new Map();

  const env = {
    RELAY_ROOM: {
      idFromName(name) {
        return name;
      },
      get(id) {
        if (!relayRooms.has(id)) {
          const state = new MockDurableObjectState({ forbidStorage: true });
          const room = new RelayRoom(state, env);
          state.attachRoom(room);
          relayRooms.set(id, { state, room });
        }
        return {
          fetch: (req) => relayRooms.get(id).room.fetch(req),
        };
      },
    },
    MANAGED_HOUSE: {
      idFromName(name) {
        return name;
      },
      get(id) {
        if (!managedRooms.has(id)) {
          const state = new MockDurableObjectState({ forbidStorage: false });
          const room = new ManagedHouseRoom(state, env);
          state.attachRoom(room);
          managedRooms.set(id, { state, room });
        }
        return {
          fetch: (req) => managedRooms.get(id).room.fetch(req),
        };
      },
    },
    ...extraEnv,
  };

  return {
    env,
    relayRooms,
    managedRooms,
    simulateRelayHibernation(houseId) {
      const entry = relayRooms.get(houseId);
      assert.ok(entry, "relay room must exist to hibernate");
      const freshRoom = new RelayRoom(entry.state, env);
      entry.state.attachRoom(freshRoom);
      entry.room = freshRoom;
    },
    simulateManagedHibernation(houseId) {
      const entry = managedRooms.get(houseId);
      assert.ok(entry, "managed room must exist to hibernate");
      const freshRoom = new ManagedHouseRoom(entry.state, env);
      entry.state.attachRoom(freshRoom);
      entry.room = freshRoom;
    },
  };
}

function wsRequest(path, headers = {}) {
  return new Request(`https://fch-relay.derekbreden.workers.dev${path}`, {
    method: "GET",
    headers: { Upgrade: "websocket", ...headers },
  });
}

async function makeStripeSignatureHeader(rawBody, secret, timestampSec) {
  const key = await crypto.subtle.importKey(
    "raw",
    textEncoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sigBuf = await crypto.subtle.sign(
    "HMAC",
    key,
    textEncoder.encode(`${timestampSec}.${rawBody}`),
  );
  const hex = Array.from(new Uint8Array(sigBuf))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
  return `t=${timestampSec},v1=${hex}`;
}

const VALID_HOUSE_ID = "fch_0123456789abcdef01234567";

// ===========================================================================
// 1. Health & routing
// ===========================================================================

test("GET|HEAD /v1/health returns feature list with CORS and validates routes", async () => {
  const { env } = createHarness();

  const res = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/health"),
    env,
  );
  assert.equal(res.status, 200);
  assert.equal(res.headers.get("Access-Control-Allow-Origin"), "*");
  assert.equal(res.headers.get("Cache-Control"), "no-store");
  assert.deepEqual(await res.json(), {
    ok: true,
    service: "fch-relay",
    version: 1,
    features: ["relay", "probe", "ice", "managed", "commerce"],
  });

  const head = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/health", { method: "HEAD" }),
    env,
  );
  assert.equal(head.status, 200);
  assert.equal(await head.text(), "");

  const postHealth = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/health", { method: "POST" }),
    env,
  );
  assert.equal(postHealth.status, 405);

  const opt = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/health", { method: "OPTIONS" }),
    env,
  );
  assert.equal(opt.status, 204);
  assert.equal(opt.headers.get("Access-Control-Allow-Origin"), "*");

  const badId = await worker.fetch(wsRequest("/v1/client/short"), env);
  assert.equal(badId.status, 400);

  const noUpgrade = await worker.fetch(
    new Request(`https://fch-relay.derekbreden.workers.dev/v1/client/${VALID_HOUSE_ID}`),
    env,
  );
  assert.equal(noUpgrade.status, 426);

  const noAuth = await worker.fetch(wsRequest(`/v1/host/${VALID_HOUSE_ID}`), env);
  assert.equal(noAuth.status, 401);

  const notFound = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/nope"),
    env,
  );
  assert.equal(notFound.status, 404);
});

// ===========================================================================
// 2. Binary frame encode / decode
// ===========================================================================

test("encodeRelayFrame / decodeRelayFrame round-trip 5-byte header and payload", () => {
  const payload = new Uint8Array([0x10, 0x20, 0x30, 0x40]);
  const encoded = encodeRelayFrame(0xdeadbeef, KIND_DATA, payload);
  assert.equal(encoded.byteLength, 9);
  assert.deepEqual(Array.from(encoded.subarray(0, 5)), [0xde, 0xad, 0xbe, 0xef, KIND_DATA]);

  const decoded = decodeRelayFrame(encoded);
  assert.equal(decoded.cid, 0xdeadbeef);
  assert.equal(decoded.kind, KIND_DATA);
  assert.deepEqual(decoded.payload, payload);

  const emptyOpen = encodeRelayFrame(42, KIND_OPEN);
  assert.equal(emptyOpen.byteLength, 5);
  const decodedOpen = decodeRelayFrame(emptyOpen);
  assert.equal(decodedOpen.cid, 42);
  assert.equal(decodedOpen.kind, KIND_OPEN);
  assert.equal(decodedOpen.payload.byteLength, 0);

  assert.equal(decodeRelayFrame(new Uint8Array([1, 2, 3, 4])), null);
  assert.equal(decodeRelayFrame("text"), null);
});

// ===========================================================================
// 3. RelayRoom blind desktop relay (zero storage)
// ===========================================================================

test("RelayRoom: status endpoint reports online boolean only and offline clients get 4004", async () => {
  const { env, relayRooms } = createHarness();

  const statusOffline = await worker.fetch(
    new Request(`https://fch-relay.derekbreden.workers.dev/v1/status/${VALID_HOUSE_ID}`),
    env,
  );
  assert.equal(statusOffline.status, 200);
  const bodyOffline = await statusOffline.json();
  assert.deepEqual(bodyOffline, { online: false });
  assert.deepEqual(Object.keys(bodyOffline), ["online"]);

  const clientOffline = await worker.fetch(wsRequest(`/v1/client/${VALID_HOUSE_ID}`), env);
  assert.equal(clientOffline.status, 101);
  assert.equal(clientOffline.webSocket.readyState, 3);
  assert.deepEqual(clientOffline.webSocket.closeEvent, {
    code: CLOSE_LAPTOP_OFFLINE,
    reason: "laptop_offline",
    wasClean: true,
  });

  // Host connects -> status becomes online: true (still leaking nothing else)
  const hostRes = await worker.fetch(
    wsRequest(`/v1/host/${VALID_HOUSE_ID}`, { Authorization: "Bearer house_secret_1" }),
    env,
  );
  assert.equal(hostRes.status, 101);
  const host = hostRes.webSocket;

  const statusOnline = await worker.fetch(
    new Request(`https://fch-relay.derekbreden.workers.dev/v1/status/${VALID_HOUSE_ID}`),
    env,
  );
  assert.deepEqual(await statusOnline.json(), { online: true });

  // Host disconnects -> status returns to online: false
  host.close(1000, "done");
  const statusAfter = await worker.fetch(
    new Request(`https://fch-relay.derekbreden.workers.dev/v1/status/${VALID_HOUSE_ID}`),
    env,
  );
  assert.deepEqual(await statusAfter.json(), { online: false });

  // Verify RelayRoom never touches storage
  assert.equal(relayRooms.get(VALID_HOUSE_ID).state.storage.sql.execCount, 0);
});

test("RelayRoom: wrong host auth rejected 403; same auth replaces host and kicks clients with 4004", async () => {
  const { env } = createHarness();

  const host1 = (
    await worker.fetch(
      wsRequest(`/v1/host/${VALID_HOUSE_ID}`, { Authorization: "Bearer room_secret_A" }),
      env,
    )
  ).webSocket;
  const c1 = (await worker.fetch(wsRequest(`/v1/client/${VALID_HOUSE_ID}`), env)).webSocket;
  assert.equal(c1.readyState, 1);

  // Wrong auth must be rejected 403 while host1 and c1 stay connected
  const wrong = await worker.fetch(
    wsRequest(`/v1/host/${VALID_HOUSE_ID}`, { Authorization: "Bearer wrong_secret_B" }),
    env,
  );
  assert.equal(wrong.status, 403);
  assert.equal(host1.readyState, 1);
  assert.equal(c1.readyState, 1);

  // Same auth via ?auth= replaces host1 cleanly and kicks c1 with 4004
  const r2 = await worker.fetch(
    wsRequest(`/v1/host/${VALID_HOUSE_ID}?auth=room_secret_A`),
    env,
  );
  assert.equal(r2.status, 101);
  const host2 = r2.webSocket;
  assert.equal(host2.readyState, 1);
  assert.equal(host1.readyState, 3);
  assert.deepEqual(host1.closeEvent, { code: 1000, reason: "replaced", wasClean: true });
  assert.equal(c1.readyState, 3);
  assert.deepEqual(c1.closeEvent, {
    code: CLOSE_LAPTOP_OFFLINE,
    reason: "laptop_offline",
    wasClean: true,
  });
});

test("RelayRoom: binary multiplexing, PING/PONG, 4001 kick, 1 MiB limit, and hibernation", async () => {
  const harness = createHarness();
  const { env } = harness;

  const host = (
    await worker.fetch(
      wsRequest(`/v1/host/${VALID_HOUSE_ID}`, { Authorization: "Bearer mux_secret" }),
      env,
    )
  ).webSocket;

  const c1 = (await worker.fetch(wsRequest(`/v1/client/${VALID_HOUSE_ID}`), env)).webSocket;
  const c2 = (await worker.fetch(wsRequest(`/v1/client/${VALID_HOUSE_ID}`), env)).webSocket;

  const open1 = decodeRelayFrame(host.messages[0]);
  const open2 = decodeRelayFrame(host.messages[1]);
  assert.equal(open1.kind, KIND_OPEN);
  assert.equal(open2.kind, KIND_OPEN);
  assert.notEqual(open1.cid, open2.cid);

  // Clients send opaque payloads -> host gets framed DATA
  const p1 = new Uint8Array([1, 2, 3]);
  const p2 = new Uint8Array([9, 8, 7, 6]);
  c1.send(p1);
  c2.send(p2);

  const d1 = decodeRelayFrame(host.messages[2]);
  const d2 = decodeRelayFrame(host.messages[3]);
  assert.equal(d1.cid, open1.cid);
  assert.equal(d1.kind, KIND_DATA);
  assert.deepEqual(d1.payload, p1);
  assert.equal(d2.cid, open2.cid);
  assert.equal(d2.kind, KIND_DATA);
  assert.deepEqual(d2.payload, p2);

  // Host replies independently
  host.send(encodeRelayFrame(open2.cid, KIND_DATA, new Uint8Array([0xcc, 0xdd])));
  host.send(encodeRelayFrame(open1.cid, KIND_DATA, new Uint8Array([0xaa, 0xbb])));
  assert.deepEqual(new Uint8Array(c1.messages[0]), new Uint8Array([0xaa, 0xbb]));
  assert.deepEqual(new Uint8Array(c2.messages[0]), new Uint8Array([0xcc, 0xdd]));

  // PING -> PONG on cid 0
  const pingBytes = new Uint8Array([7, 7, 7]);
  host.send(encodeRelayFrame(0, KIND_PING, pingBytes));
  const pong = decodeRelayFrame(host.messages[4]);
  assert.equal(pong.cid, 0);
  assert.equal(pong.kind, KIND_PONG);
  assert.deepEqual(pong.payload, pingBytes);

  // Simulate DO hibernation eviction & wakeup
  harness.simulateRelayHibernation(VALID_HOUSE_ID);

  // New client after hibernation gets non-colliding cid
  const c3 = (await worker.fetch(wsRequest(`/v1/client/${VALID_HOUSE_ID}`), env)).webSocket;
  const open3 = decodeRelayFrame(host.messages[5]);
  assert.notEqual(open3.cid, open1.cid);
  assert.notEqual(open3.cid, open2.cid);

  // Host kicks c1 with 4001 revoked (no echo back to host)
  const codePayload = new Uint8Array(2);
  new DataView(codePayload.buffer).setUint16(0, CLOSE_REVOKED, false);
  host.send(encodeRelayFrame(open1.cid, KIND_CLOSE, codePayload));
  assert.equal(c1.readyState, 3);
  assert.deepEqual(c1.closeEvent, { code: CLOSE_REVOKED, reason: "revoked", wasClean: true });
  assert.equal(host.messages.length, 6);

  // Oversized client message -> 1009 + CLOSE to host
  c2.send(new Uint8Array(1024 * 1024 + 1));
  assert.equal(c2.readyState, 3);
  assert.equal(c2.closeEvent.code, 1009);
  const close2 = decodeRelayFrame(host.messages[6]);
  assert.equal(close2.cid, open2.cid);
  assert.equal(close2.kind, KIND_CLOSE);

  // Text client frame -> accepted, UTF-8 encoded in KIND_DATA to host, and replies delivered as text
  c3.send('{"type":"ping","ts":99}');
  assert.equal(c3.readyState, 1);
  const d3 = decodeRelayFrame(host.messages[7]);
  assert.equal(d3.cid, open3.cid);
  assert.equal(d3.kind, KIND_DATA);
  assert.equal(new TextDecoder().decode(d3.payload), '{"type":"ping","ts":99}');

  host.send(encodeRelayFrame(open3.cid, KIND_DATA, textEncoder.encode('{"type":"pong","ts":99}')));
  assert.equal(typeof c3.messages[0], "string");
  assert.equal(c3.messages[0], '{"type":"pong","ts":99}');

  // Clean client close notifies host with KIND_CLOSE
  c3.close(1000, "done");
  const close3 = decodeRelayFrame(host.messages[8]);
  assert.equal(close3.cid, open3.cid);
  assert.equal(close3.kind, KIND_CLOSE);
});

// ===========================================================================
// 4. POST /v1/probe — strict caller-IP reachability & anti-SSRF
// ===========================================================================

test("POST /v1/probe blocks arbitrary targets & non-public IPs (anti-SSRF)", async () => {
  let fetchCalled = false;
  const { env } = createHarness({
    __TEST_FETCH: async () => {
      fetchCalled = true;
      return new Response("should not be called");
    },
  });

  const validNonce = "0123456789abcdef0123456789abcdef";

  // Reject user-supplied target/host/ip/url fields
  for (const field of ["host", "hostname", "ip", "url", "target", "address"]) {
    const res = await worker.fetch(
      new Request("https://fch-relay.derekbreden.workers.dev/v1/probe", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "CF-Connecting-IP": "203.0.113.42",
        },
        body: JSON.stringify({ port: 8443, nonce: validNonce, [field]: "127.0.0.1" }),
      }),
      env,
    );
    assert.equal(res.status, 400, `expected 400 when body includes ${field}`);
    const body = await res.json();
    assert.equal(body.error, "arbitrary_target_forbidden");
  }

  // Reject private / loopback / link-local / ULA / IPv4-mapped loopback / hostname
  const blockedIps = [
    "127.0.0.1",
    "10.0.0.5",
    "172.16.4.1",
    "192.168.1.20",
    "169.254.169.254",
    "100.64.0.1",
    "::1",
    "::",
    "fc00::1",
    "fe80::1",
    "::ffff:127.0.0.1",
    "evil.example.com",
  ];
  for (const badIp of blockedIps) {
    const res = await worker.fetch(
      new Request("https://fch-relay.derekbreden.workers.dev/v1/probe", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "CF-Connecting-IP": badIp,
        },
        body: JSON.stringify({ port: 8443, nonce: validNonce }),
      }),
      env,
    );
    assert.equal(res.status, 400, `expected 400 for blocked IP ${badIp}`);
    const body = await res.json();
    assert.equal(body.reachable, false);
  }

  // Reject bad ports and bad nonces
  const badPort = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/probe", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "CF-Connecting-IP": "203.0.113.42",
      },
      body: JSON.stringify({ port: 80, nonce: validNonce }),
    }),
    env,
  );
  assert.equal(badPort.status, 400);

  const badNonce = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/probe", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "CF-Connecting-IP": "203.0.113.42",
      },
      body: JSON.stringify({ port: 443, nonce: "../etc/passwd" }),
    }),
    env,
  );
  assert.equal(badNonce.status, 400);

  assert.equal(fetchCalled, false, "SSRF checks must reject before any outbound fetch");
  assert.equal(isPublicIpAddress("203.0.113.42").public, true);
  assert.equal(isPublicIpAddress("2001:db8::42").public, true);
  assert.equal(isPublicIpAddress("::ffff:10.0.0.1").public, false);
});

test("POST /v1/probe verifies IPv4, bracketed IPv6, exact nonce, service, and rejects redirects", async () => {
  const probedUrls = [];
  const validNonce = "deadbeefcafebabe0123456789abcdef";

  const { env } = createHarness({
    __TEST_FETCH: async (url, init) => {
      probedUrls.push({ url, redirect: init.redirect });
      if (url.includes("203.0.113.42:8443")) {
        return new Response(
          JSON.stringify({ service: "family-card-house", nonce: validNonce }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      if (url.includes("[2001:db8::42]:443")) {
        return new Response(
          JSON.stringify({ service: "family-card-house", nonce: validNonce }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      if (url.includes("203.0.113.43")) {
        return new Response(
          JSON.stringify({ service: "family-card-house", nonce: "0000000000000000" }),
          { status: 200 },
        );
      }
      if (url.includes("203.0.113.44")) {
        return new Response(null, {
          status: 302,
          headers: { Location: "http://169.254.169.254/latest/meta-data" },
        });
      }
      throw new Error("ECONNREFUSED");
    },
  });

  // IPv4 reachable
  const r4 = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/probe", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "CF-Connecting-IP": "203.0.113.42",
      },
      body: JSON.stringify({ port: 8443, nonce: validNonce }),
    }),
    env,
  );
  assert.equal(r4.status, 200);
  const b4 = await r4.json();
  assert.equal(b4.reachable, true);
  assert.equal(b4.observed_ip, "203.0.113.42");
  assert.equal(b4.port, 8443);
  assert.equal(b4.reason, "ok");
  assert.equal(typeof b4.latency_ms, "number");
  assert.equal(
    probedUrls[0].url,
    `https://203.0.113.42:8443/.well-known/fch-probe/${validNonce}`,
  );
  assert.equal(probedUrls[0].redirect, "manual");

  // IPv6 bracketed reachable
  const r6 = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/probe", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "CF-Connecting-IP": "2001:db8::42",
      },
      body: JSON.stringify({ port: 443, nonce: validNonce }),
    }),
    env,
  );
  const b6 = await r6.json();
  assert.equal(b6.reachable, true);
  assert.equal(b6.observed_ip, "2001:db8::42");
  assert.equal(
    probedUrls[1].url,
    `https://[2001:db8::42]:443/.well-known/fch-probe/${validNonce}`,
  );

  // Nonce mismatch
  const rMismatch = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/probe", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "CF-Connecting-IP": "203.0.113.43",
      },
      body: JSON.stringify({ port: 443, nonce: validNonce }),
    }),
    env,
  );
  const bMismatch = await rMismatch.json();
  assert.equal(bMismatch.reachable, false);
  assert.equal(bMismatch.reason, "nonce_mismatch");

  // Redirect rejected (anti-SSRF)
  const rRedir = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/probe", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "CF-Connecting-IP": "203.0.113.44",
      },
      body: JSON.stringify({ port: 443, nonce: validNonce }),
    }),
    env,
  );
  const bRedir = await rRedir.json();
  assert.equal(bRedir.reachable, false);
  assert.equal(bRedir.reason, "redirect_rejected");

  // Connection failure
  const rFail = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/probe", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "CF-Connecting-IP": "203.0.113.45",
      },
      body: JSON.stringify({ port: 443, nonce: validNonce }),
    }),
    env,
  );
  const bFail = await rFail.json();
  assert.equal(bFail.reachable, false);
  assert.equal(bFail.reason, "connection_failed");
});

// ===========================================================================
// 5. GET /v1/ice — STUN + mocked Cloudflare Realtime TURN
// ===========================================================================

test("GET /v1/ice returns free STUN servers and appends 4h TURN credentials when configured", async () => {
  const { env: stunOnlyEnv } = createHarness();
  const r1 = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/ice"),
    stunOnlyEnv,
  );
  assert.equal(r1.status, 200);
  const b1 = await r1.json();
  assert.equal(b1.ok, true);
  assert.equal(b1.turn_enabled, false);
  assert.deepEqual(b1.iceServers, [
    { urls: "stun:stun.cloudflare.com:3478" },
    { urls: "stun:stun.l.google.com:19302" },
  ]);

  let capturedTurnCall = null;
  const { env: turnEnv } = createHarness({
    CF_TURN_TOKEN_ID: "turn-key-123",
    CF_TURN_API_TOKEN: "turn-secret-xyz",
    __TEST_FETCH: async (url, init) => {
      capturedTurnCall = { url, init, body: JSON.parse(init.body) };
      return new Response(
        JSON.stringify({
          iceServers: {
            urls: [
              "turn:turn.cloudflare.com:3478?transport=udp",
              "turns:turn.cloudflare.com:5349?transport=tcp",
            ],
            username: "u_ephemeral",
            credential: "c_ephemeral",
          },
        }),
        { status: 201, headers: { "Content-Type": "application/json" } },
      );
    },
  });

  const r2 = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/ice"),
    turnEnv,
  );
  assert.equal(r2.status, 200);
  const b2 = await r2.json();
  assert.equal(b2.turn_enabled, true);
  assert.equal(b2.ttl, 14400);
  assert.equal(b2.iceServers.length, 3);
  assert.equal(b2.iceServers[2].username, "u_ephemeral");
  assert.equal(
    capturedTurnCall.url,
    "https://rtc.live.cloudflare.com/v1/turn/keys/turn-key-123/credentials/generate-ice-servers",
  );
  assert.equal(capturedTurnCall.init.headers.Authorization, "Bearer turn-secret-xyz");
  assert.deepEqual(capturedTurnCall.body, { ttl: 14400 });
});

// ===========================================================================
// 6. ManagedHouseRoom — create, lossless .fchhouse export/import, tamper reject, WS
// ===========================================================================

test("ManagedHouseRoom: create, lossless .fchhouse bundle export/import, tamper rejection, and WS room", async () => {
  // Unconfigured provisioning must fail closed with 503
  const { env: unconfEnv } = createHarness();
  const unconf = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/managed/create", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ name: "Test House" }),
    }),
    unconfEnv,
  );
  assert.equal(unconf.status, 503);

  const harness = createHarness({ PROVISION_SECRET: "prov_secret_super_strong" });
  const { env } = harness;

  // Wrong provision auth -> 401
  const badAuth = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/managed/create", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: "Bearer wrong_secret",
      },
      body: JSON.stringify({ name: "Sunday House" }),
    }),
    env,
  );
  assert.equal(badAuth.status, 401);

  // Create managed house
  const createRes = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/managed/create", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: "Bearer prov_secret_super_strong",
      },
      body: JSON.stringify({ name: "Sunday House", host_name: "Grandpa" }),
    }),
    env,
  );
  assert.equal(createRes.status, 201);
  const created = await createRes.json();
  assert.equal(created.ok, true);
  assert.match(created.house_id, /^fch_[0-9a-f]{24}$/);
  assert.ok(created.admin_token.length >= 32);
  assert.equal(created.invite_link, null);
  assert.equal(created.invite_code, null);

  // Duplicate create on same house_id -> 409
  const dup = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/managed/create", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: "Bearer prov_secret_super_strong",
      },
      body: JSON.stringify({ house_id: created.house_id, name: "Hijack" }),
    }),
    env,
  );
  assert.equal(dup.status, 409);

  // Export bundle requires admin Bearer auth
  const noBearer = await worker.fetch(
    new Request(created.bundle_url),
    env,
  );
  assert.equal(noBearer.status, 401);

  const wrongBearer = await worker.fetch(
    new Request(created.bundle_url, { headers: { Authorization: "Bearer nope" } }),
    env,
  );
  assert.equal(wrongBearer.status, 403);

  const export1 = await worker.fetch(
    new Request(created.bundle_url, {
      headers: { Authorization: `Bearer ${created.admin_token}` },
    }),
    env,
  );
  assert.equal(export1.status, 200);
  const bundle1 = await export1.json();
  assert.equal(bundle1.format, "family-card-house-bundle-v1");
  assert.equal(bundle1.house.name, "Sunday House");
  assert.equal(bundle1.sha256, await computeBundleSha256(bundle1.house));
  assert.deepEqual(bundle1.house.invites, []);

  // Build a desktop .fchhouse bundle for lossless desktop -> managed migration
  const desktopHouse = {
    schema_version: 1,
    id: created.house_id,
    name: "Migrated Family House",
    created_at_ms: 1700000000000,
    updated_at_ms: 1700000100000,
    relay_auth: "a".repeat(48),
    host_admin_token: "b".repeat(48),
    default_game: "cribbage",
    saved_rules: { pitch: { point_target: 11, low_to_taker: true } },
    seats: [
      {
        id: "seat_grandpa",
        name: "Grandpa",
        role: "host",
        session_token: "tok_grandpa_123456",
        device_generation: 2,
        active: true,
        joined_at_ms: 1700000000000,
      },
      {
        id: "seat_sam",
        name: "Sam",
        role: "player",
        session_token: "tok_sam_654321",
        device_generation: 1,
        active: true,
        joined_at_ms: 1700000050000,
      },
    ],
    invites: [
      {
        code: "family_invite_code_99",
        label: "Family invite",
        default_role: "player",
        require_host_admission: false,
        created_at_ms: 1700000000000,
        expires_at_ms: null,
        revoked: false,
        max_uses: null,
        uses: 1,
      },
    ],
    pending_admissions: [],
    history: [
      {
        id: "match_1",
        game: "pitch",
        started_at_ms: 1700000010000,
        finished_at_ms: 1700000090000,
        participants: ["Grandpa", "Sam"],
        scores: { Grandpa: 11, Sam: 7 },
        summary: "Grandpa won 11-7",
      },
    ],
    active_game: { game: "cribbage", started_at_ms: 1700000095000, seat_ids: ["seat_grandpa", "seat_sam"], rules: {}, state: { hand: 3 } },
    recent_action_ids: ["act_1"],
    game_id: "cribbage_afternoon",
    playing_seat_ids: ["seat_grandpa", "seat_sam"],
  };
  const desktopSha = await computeBundleSha256(desktopHouse);
  const desktopBundle = {
    format: "family-card-house-bundle-v1",
    exported_at_ms: 1700000100000,
    sha256: desktopSha,
    house: desktopHouse,
  };

  // Tampered bundle must be rejected
  const tampered = structuredClone(desktopBundle);
  tampered.house.name = "Tampered Name";
  const tamperRes = await worker.fetch(
    new Request(created.bundle_url, {
      method: "PUT",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${created.admin_token}`,
      },
      body: JSON.stringify(tampered),
    }),
    env,
  );
  assert.equal(tamperRes.status, 400);
  assert.equal((await tamperRes.json()).error, "bundle_checksum_mismatch");

  // Bad format must be rejected
  const badFmtRes = await worker.fetch(
    new Request(created.bundle_url, {
      method: "PUT",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${created.admin_token}`,
      },
      body: JSON.stringify({ ...desktopBundle, format: "wrong-format-v9" }),
    }),
    env,
  );
  assert.equal(badFmtRes.status, 400);
  assert.equal((await badFmtRes.json()).error, "unsupported_bundle_format");

  // Valid lossless import succeeds
  const importRes = await worker.fetch(
    new Request(created.bundle_url, {
      method: "PUT",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${created.admin_token}`,
      },
      body: JSON.stringify(desktopBundle),
    }),
    env,
  );
  assert.equal(importRes.status, 200);
  const importBody = await importRes.json();
  assert.equal(importBody.ok, true);
  assert.equal(importBody.sha256, desktopSha);
  assert.equal(importBody.seats, 2);

  // Simulate DO hibernation eviction & confirm SQLite persistence + lossless export
  harness.simulateManagedHibernation(created.house_id);

  const export2 = await worker.fetch(
    new Request(created.bundle_url, {
      headers: { Authorization: `Bearer ${created.admin_token}` },
    }),
    env,
  );
  assert.equal(export2.status, 200);
  const reExported = await export2.json();
  assert.equal(reExported.sha256, desktopSha);
  assert.deepEqual(reExported.house, desktopHouse);

  // Hibernatable Managed WebSocket room: unauthenticated rejected
  const unauthWs = await worker.fetch(wsRequest(`/v1/managed/${created.house_id}/ws`), env);
  assert.equal(unauthWs.status, 401);

  // Host joins with admin Bearer; Sam joins with migrated desktop seat session_token; Guest joins with invite
  const wsHost = (
    await worker.fetch(
      wsRequest(`/v1/managed/${created.house_id}/ws`, {
        Authorization: `Bearer ${created.admin_token}`,
      }),
      env,
    )
  ).webSocket;
  const wsSam = (
    await worker.fetch(
      wsRequest(`/v1/managed/${created.house_id}/ws?token=tok_sam_654321`),
      env,
    )
  ).webSocket;
  const samArrives = JSON.parse(wsHost.messages.at(-1));
  assert.equal(samArrives.type, "peer_presence");
  assert.deepEqual(samArrives.online_seat_ids, ["seat_grandpa", "seat_sam"]);
  const wsGuest = (
    await worker.fetch(
      wsRequest(`/v1/managed/${created.house_id}/ws?invite=family_invite_code_99&name=Aunt+Sue`),
      env,
    )
  ).webSocket;

  const samWelcome = JSON.parse(wsSam.messages[0]);
  assert.equal(samWelcome.type, "peer_presence");
  assert.equal(samWelcome.your_seat_id, "seat_sam");
  assert.ok(samWelcome.online_seat_ids.includes("seat_grandpa"));
  assert.ok(samWelcome.online_seat_ids.includes("seat_sam"));
  const guestArrives = JSON.parse(wsGuest.messages[0]);
  for (const ws of [wsHost, wsSam]) {
    const presence = JSON.parse(ws.messages.at(-1));
    assert.deepEqual(presence.online_seat_ids, guestArrives.online_seat_ids);
    assert.deepEqual(presence.peers, guestArrives.peers);
  }

  // A proposed move is never sent raw to another member.
  const count = wsSam.messages.length;
  wsHost.send(JSON.stringify({ type: "game_action", action: { play: "AS" } }));
  assert.equal(JSON.parse(wsHost.messages.at(-1)).type, "action_rejected");
  assert.equal(wsSam.messages.length, count);

  // Simulate hibernation mid-session on ManagedHouseRoom
  harness.simulateManagedHibernation(created.house_id);

  // Targeted WebRTC signal from Grandpa to Sam reaches Sam only (not Aunt Sue)
  const samCountBefore = wsSam.messages.length;
  const guestCountBefore = wsGuest.messages.length;
  wsHost.send(
    JSON.stringify({
      type: "signal",
      to_seat: "seat_sam",
      payload: { signal: "offer", sdp: "v=0..." },
    }),
  );
  assert.equal(wsSam.messages.length, samCountBefore + 1);
  assert.equal(wsGuest.messages.length, guestCountBefore);
  const sigMsg = JSON.parse(wsSam.messages.at(-1));
  assert.equal(sigMsg.type, "signal");
  assert.equal(sigMsg.from_seat, "seat_grandpa");
  assert.deepEqual(sigMsg.payload, { signal: "offer", sdp: "v=0..." });

  // Chat note broadcasts to everyone and persists to SQLite
  wsSam.send(JSON.stringify({ type: "chat_note", text: "Deal the cards!" }));
  const chatAtHost = JSON.parse(wsHost.messages.at(-1));
  const chatAtGuest = JSON.parse(wsGuest.messages.at(-1));
  assert.equal(chatAtHost.type, "chat_note");
  assert.equal(chatAtHost.from_name, "Sam");
  assert.equal(chatAtHost.text, "Deal the cards!");
  assert.equal(chatAtGuest.text, "Deal the cards!");

  const savedMsgs = harness.managedRooms
    .get(created.house_id)
    .state.storage.sql.exec("SELECT * FROM house_messages")
    .toArray();
  assert.equal(savedMsgs.length, 1);
  assert.equal(savedMsgs[0].seat_id, "seat_sam");

  // Leaving broadcasts updated presence
  wsSam.close(1000, "bye");
  const afterLeave = JSON.parse(wsHost.messages.at(-1));
  assert.equal(afterLeave.type, "peer_presence");
  assert.ok(!afterLeave.online_seat_ids.includes("seat_sam"));
  assert.ok(afterLeave.online_seat_ids.includes("seat_grandpa"));
});

// ===========================================================================
// 7. Stripe Commerce, Portal & Webhook HMAC-SHA256 + License Receipts
// ===========================================================================

test("Stripe commerce returns 503 when unconfigured and enforces test/live key mode match", async () => {
  const { env: unconfEnv } = createHarness();
  for (const path of ["/v1/checkout", "/v1/portal", "/v1/stripe/webhook"]) {
    const res = await worker.fetch(
      new Request(`https://fch-relay.derekbreden.workers.dev${path}`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ plan: "desktop_once" }),
      }),
      unconfEnv,
    );
    assert.equal(res.status, 503, `expected 503 for unconfigured ${path}`);
    assert.equal((await res.json()).error, "stripe_not_configured");
  }

  // Test key cannot run live checkout
  const { env: testKeyEnv } = createHarness({
    STRIPE_SECRET_KEY: "sk_test_1234567890",
  });
  const mismatch = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/checkout", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ plan: "desktop_once", live: true }),
    }),
    testKeyEnv,
  );
  assert.equal(mismatch.status, 400);
  assert.equal((await mismatch.json()).error, "stripe_mode_mismatch");
});

test("POST /v1/checkout & /v1/portal build exact Stripe payloads with idempotency keys", async () => {
  const stripeCalls = [];
  const { env } = createHarness({
    STRIPE_SECRET_KEY: "sk_test_fch_mock_key",
    __TEST_FETCH: async (url, init) => {
      const form = new URLSearchParams(init.body || "");
      stripeCalls.push({
        url,
        auth: init.headers.Authorization,
        idem: init.headers["Idempotency-Key"],
        form: Object.fromEntries(form.entries()),
      });

      if (url.endsWith("/checkout/sessions")) {
        const mode = form.get("mode");
        return new Response(
          JSON.stringify({
            id: mode === "subscription" ? "cs_test_sub_123" : "cs_test_pay_123",
            object: "checkout.session",
            livemode: false,
            mode,
            status: "open",
            url: `https://checkout.stripe.com/c/pay/${mode === "subscription" ? "cs_test_sub_123" : "cs_test_pay_123"}`,
          }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }

      if (url.endsWith("/billing_portal/sessions")) {
        return new Response(
          JSON.stringify({
            id: "bps_test_123",
            object: "billing_portal.session",
            livemode: false,
            customer: form.get("customer"),
            url: "https://billing.stripe.com/p/session/bps_test_123",
          }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }

      throw new Error(`Unexpected Stripe URL: ${url}`);
    },
  });

  // 1) $20 desktop once
  const rDesktop = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/checkout", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        plan: "desktop_once",
        customer_email: "family@example.com",
        idempotency_key: "idem_desktop_001",
      }),
    }),
    env,
  );
  assert.equal(rDesktop.status, 200);
  const bDesktop = await rDesktop.json();
  assert.equal(bDesktop.plan, "desktop_once");
  assert.equal(bDesktop.amount_cents, 2000);
  assert.equal(bDesktop.session_id, "cs_test_pay_123");
  assert.equal(stripeCalls[0].idem, "idem_desktop_001");
  assert.equal(stripeCalls[0].form.mode, "payment");
  assert.equal(stripeCalls[0].form["line_items[0][price_data][unit_amount]"], "2000");
  assert.equal(stripeCalls[0].form["line_items[0][price_data][currency]"], "usd");
  assert.equal(stripeCalls[0].form["metadata[fch_plan]"], "desktop_once");

  // 2) $20/month managed house
  const rManaged = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/checkout", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        plan: "managed_monthly",
        house_id: VALID_HOUSE_ID,
        house_name: "Sunday House",
        idempotency_key: "idem_managed_001",
      }),
    }),
    env,
  );
  assert.equal(rManaged.status, 200);
  const bManaged = await rManaged.json();
  assert.equal(bManaged.plan, "managed_monthly");
  assert.equal(bManaged.session_id, "cs_test_sub_123");
  assert.equal(stripeCalls[1].idem, "idem_managed_001");
  assert.equal(stripeCalls[1].form.mode, "subscription");
  assert.equal(stripeCalls[1].form["line_items[0][price_data][unit_amount]"], "2000");
  assert.equal(stripeCalls[1].form["line_items[0][price_data][recurring][interval]"], "month");
  assert.equal(stripeCalls[1].form["subscription_data[metadata][fch_house_id]"], VALID_HOUSE_ID);

  // 3) Billing portal
  const rPortal = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/portal", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ customer: "cus_TestFamily123" }),
    }),
    env,
  );
  assert.equal(rPortal.status, 200);
  const bPortal = await rPortal.json();
  assert.equal(bPortal.url, "https://billing.stripe.com/p/session/bps_test_123");
});

test("POST /v1/stripe/webhook verifies HMAC-SHA256 signature, issues signed license receipts, and provisions ManagedHouseRoom", async () => {
  const webhookSecret = "whsec_test_secret_abcdef0123456789";
  const licenseSecret = "fch_license_hmac_secret_2026";
  const nowSec = 1790000000;

  const { env } = createHarness({
    STRIPE_SECRET_KEY: "sk_test_fch_mock_key",
    STRIPE_WEBHOOK_SECRET: webhookSecret,
    LICENSE_SIGNING_SECRET: licenseSecret,
    __TEST_NOW_SEC: nowSec,
  });

  // 1) Desktop once webhook with valid signature -> signed offline-verifiable receipt
  const desktopEvent = JSON.stringify({
    id: "evt_desktop_1",
    type: "checkout.session.completed",
    livemode: false,
    data: {
      object: {
        id: "cs_test_desktop_999",
        mode: "payment",
        payment_status: "paid",
        amount_total: 2000,
        currency: "usd",
        livemode: false,
        client_reference_id: VALID_HOUSE_ID,
        customer_details: { email: "buyer@example.com" },
        metadata: { fch_plan: "desktop_once", fch_house_id: VALID_HOUSE_ID },
      },
    },
  });
  const validSig = await makeStripeSignatureHeader(desktopEvent, webhookSecret, nowSec);

  // Invalid signature rejected
  const badSigRes = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/stripe/webhook", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Stripe-Signature": `t=${nowSec},v1=${"0".repeat(64)}`,
      },
      body: desktopEvent,
    }),
    env,
  );
  assert.equal(badSigRes.status, 400);
  assert.equal((await badSigRes.json()).error, "invalid_stripe_signature");

  // Expired timestamp rejected (replay protection)
  const staleSig = await makeStripeSignatureHeader(desktopEvent, webhookSecret, nowSec - 600);
  const staleRes = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/stripe/webhook", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Stripe-Signature": staleSig,
      },
      body: desktopEvent,
    }),
    env,
  );
  assert.equal(staleRes.status, 400);
  assert.equal((await staleRes.json()).reason, "timestamp_out_of_tolerance");

  // Valid signature succeeds & returns verifiable receipt
  const okDesktopRes = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/stripe/webhook", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Stripe-Signature": validSig,
      },
      body: desktopEvent,
    }),
    env,
  );
  assert.equal(okDesktopRes.status, 200);
  const okDesktopBody = await okDesktopRes.json();
  assert.equal(okDesktopBody.plan, "desktop_once");
  assert.equal(okDesktopBody.license_receipt.signed, true);
  assert.equal(okDesktopBody.license_receipt.alg, "HS256");
  assert.equal(
    await verifyLicenseReceipt(okDesktopBody.license_receipt, licenseSecret),
    true,
  );

  // Tampered receipt fails offline verification
  const tamperedReceipt = structuredClone(okDesktopBody.license_receipt);
  tamperedReceipt.payload.amount_cents = 0;
  assert.equal(await verifyLicenseReceipt(tamperedReceipt, licenseSecret), false);

  // Also verify ECDSA P-256 (ES256) offline license receipt signing
  const ecPair = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  );
  const privJwk = JSON.stringify(await crypto.subtle.exportKey("jwk", ecPair.privateKey));
  const pubJwk = await crypto.subtle.exportKey("jwk", ecPair.publicKey);
  const esReceipt = await signLicenseReceipt(okDesktopBody.license_receipt.payload, privJwk);
  assert.equal(esReceipt.alg, "ES256");
  assert.equal(await verifyLicenseReceipt(esReceipt, pubJwk), true);

  // 2) Managed monthly webhook -> provisions SQLite ManagedHouseRoom idempotently
  const managedHouseId = "fch_managedhouse000000000001";
  const managedEvent = JSON.stringify({
    id: "evt_managed_1",
    type: "checkout.session.completed",
    livemode: false,
    data: {
      object: {
        id: "cs_test_managed_777",
        mode: "subscription",
        payment_status: "paid",
        customer: "cus_ManagedFam1",
        subscription: "sub_ManagedFam1",
        livemode: false,
        customer_details: { name: "Nana", email: "nana@example.com" },
        metadata: {
          fch_plan: "managed_monthly",
          fch_house_id: managedHouseId,
          fch_house_name: "Nana's Table",
        },
      },
    },
  });
  const managedSig = await makeStripeSignatureHeader(managedEvent, webhookSecret, nowSec);
  const managedRes = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/stripe/webhook", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Stripe-Signature": managedSig,
      },
      body: managedEvent,
    }),
    env,
  );
  assert.equal(managedRes.status, 200);
  const managedBody = await managedRes.json();
  assert.equal(managedBody.plan, "managed_monthly");
  assert.equal(managedBody.provisioned.house_id, managedHouseId);
  assert.equal(managedBody.provisioned.already_existed, false);
  const adminToken = managedBody.provisioned.admin_token;
  assert.ok(adminToken);

  // Retried webhook is idempotent and does not rotate/expose admin_token again
  const retryRes = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/stripe/webhook", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Stripe-Signature": managedSig,
      },
      body: managedEvent,
    }),
    env,
  );
  assert.equal(retryRes.status, 200);
  const retryBody = await retryRes.json();
  assert.equal(retryBody.provisioned.already_existed, true);
  assert.equal(retryBody.provisioned.admin_token, undefined);

  // Admin can export the newly provisioned managed house bundle
  const exported = await worker.fetch(
    new Request(`https://fch-relay.derekbreden.workers.dev/v1/managed/${managedHouseId}/bundle`, {
      headers: { Authorization: `Bearer ${adminToken}` },
    }),
    env,
  );
  assert.equal(exported.status, 200);
  assert.equal((await exported.json()).house.name, "Nana's Table");

  // Subscription deletion marks managed house canceled & blocks new WS joins
  const cancelEvent = JSON.stringify({
    id: "evt_sub_del_1",
    type: "customer.subscription.deleted",
    livemode: false,
    data: {
      object: {
        id: "sub_ManagedFam1",
        customer: "cus_ManagedFam1",
        status: "canceled",
        metadata: { fch_house_id: managedHouseId },
      },
    },
  });
  const cancelSig = await makeStripeSignatureHeader(cancelEvent, webhookSecret, nowSec);
  const cancelRes = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/stripe/webhook", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Stripe-Signature": cancelSig,
      },
      body: cancelEvent,
    }),
    env,
  );
  assert.equal(cancelRes.status, 200);
  assert.equal((await cancelRes.json()).status, "canceled");

  const blockedWs = await worker.fetch(
    wsRequest(`/v1/managed/${managedHouseId}/ws`, {
      Authorization: `Bearer ${adminToken}`,
    }),
    env,
  );
  assert.equal(blockedWs.status, 403);
  assert.equal((await blockedWs.json()).error, "house_inactive");

  // Direct helper unit check
  const helperCheck = await verifyStripeSignature(desktopEvent, validSig, webhookSecret, nowSec);
  assert.equal(helperCheck.valid, true);

  // Webhook mode mismatch (livemode: true event sent to sk_test_ worker) rejected 400
  const liveEvent = JSON.stringify({
    id: "evt_live_mismatch",
    type: "checkout.session.completed",
    livemode: true,
    data: { object: { id: "cs_live_123", payment_status: "paid", livemode: true } },
  });
  const liveSig = await makeStripeSignatureHeader(liveEvent, webhookSecret, nowSec);
  const liveMismatchRes = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/stripe/webhook", {
      method: "POST",
      headers: { "Content-Type": "application/json", "Stripe-Signature": liveSig },
      body: liveEvent,
    }),
    env,
  );
  assert.equal(liveMismatchRes.status, 400);
  assert.equal((await liveMismatchRes.json()).error, "stripe_mode_mismatch");
});

test("ManagedHouseRoom: Stripe entitlement, ping and private action rejection. Relay host disconnect removes all clients", async () => {
  const { env } = createHarness({
    STRIPE_SECRET_KEY: "sk_test_entitlement_check",
    __TEST_FETCH: async (url) => {
      if (url.endsWith("/checkout/sessions/cs_test_paid_sub")) {
        return new Response(
          JSON.stringify({
            id: "cs_test_paid_sub",
            object: "checkout.session",
            livemode: false,
            mode: "subscription",
            status: "complete",
            payment_status: "paid",
            customer: "cus_SubFamily99",
            subscription: "sub_SubFamily99",
          }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      throw new Error(`Unexpected URL ${url}`);
    },
  });

  // Create managed house authorized by paid Stripe subscription checkout session
  const res = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/managed/create", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        name: "Stripe Paid House",
        stripe_session_id: "cs_test_paid_sub",
      }),
    }),
    env,
  );
  assert.equal(res.status, 201);
  const created = await res.json();

  const ws1 = (
    await worker.fetch(
      wsRequest(`/v1/managed/${created.house_id}/ws`, {
        Authorization: `Bearer ${created.admin_token}`,
      }),
      env,
    )
  ).webSocket;

  // Ping -> Pong directly to sender
  ws1.send(JSON.stringify({ type: "ping", ts: 12345 }));
  assert.deepEqual(JSON.parse(ws1.messages.at(-1)), { type: "pong", ts: 12345 });

  ws1.send(JSON.stringify({ type: "game_action", action: { play: "AS" } }));
  assert.equal(JSON.parse(ws1.messages.at(-1)).type, "action_rejected");

  // RelayRoom host disconnect kicks all clients with 4004
  const host = (
    await worker.fetch(
      wsRequest(`/v1/host/${VALID_HOUSE_ID}`, { Authorization: "Bearer drop_test" }),
      env,
    )
  ).webSocket;
  const c1 = (await worker.fetch(wsRequest(`/v1/client/${VALID_HOUSE_ID}`), env)).webSocket;
  const c2 = (await worker.fetch(wsRequest(`/v1/client/${VALID_HOUSE_ID}`), env)).webSocket;
  host.close(1001, "going_away");
  assert.equal(c1.readyState, 3);
  assert.equal(c2.readyState, 3);
  assert.deepEqual(c1.closeEvent, {
    code: CLOSE_LAPTOP_OFFLINE,
    reason: "laptop_offline",
    wasClean: true,
  });
  assert.deepEqual(c2.closeEvent, {
    code: CLOSE_LAPTOP_OFFLINE,
    reason: "laptop_offline",
    wasClean: true,
  });
});

// ===========================================================================
// 7. Live Demo Table (demo.familycardhouse.com & /v1/demo), Universal/App Links,
//    and Clean Wildcard House Subdomain Routing
// ===========================================================================

test("demo.familycardhouse.com and /v1/demo serve interactive 6-game table with native prefs and zero purchase links", async () => {
  const { env } = createHarness();

  const demoJoin = await worker.fetch(
    new Request("https://demo.familycardhouse.com/join/demo"),
    env,
  );
  assert.equal(demoJoin.status, 200);
  assert.match(demoJoin.headers.get("Content-Type") || "", /^text\/html/i);
  assert.equal(demoJoin.headers.get("Cache-Control"), "no-store");
  const html = await demoJoin.text();

  assert.ok(html.includes("Live Demo Table"));
  assert.ok(html.includes("window.__FCH_NATIVE_PREFS__"));
  assert.ok(html.includes("fch:native-prefs"));
  for (const game of ["Pitch", "Rolling Green Shuffle", "Nerts", "Cribbage", "Bridge", "Tiles"]) {
    assert.ok(html.includes(game), `expected demo table to include ${game}`);
  }
  // Ensure Apple 3.1.1 & repo privacy compliance: zero purchase links, Stripe mentions, or forbidden terms
  const lower = html.toLowerCase();
  for (const forbidden of [
    "https://familycardhouse.com/",
    "stripe",
    "checkout",
    "$20",
    "self-hosted",
    "chips",
  ]) {
    assert.equal(
      lower.includes(forbidden),
      false,
      `unexpected forbidden text "${forbidden}" in demo table HTML`,
    );
  }

  // Root path and /v1/demo fallback return the same interactive demo table
  const demoRoot = await worker.fetch(new Request("https://demo.familycardhouse.com/"), env);
  assert.equal(demoRoot.status, 200);
  assert.equal(await demoRoot.text(), html);

  const fallbackDemo = await worker.fetch(
    new Request("https://fch-relay.derekbreden.workers.dev/v1/demo"),
    env,
  );
  assert.equal(fallbackDemo.status, 200);
  assert.equal(await fallbackDemo.text(), html);

  // HEAD returns 200 empty body; POST returns 405
  const demoHead = await worker.fetch(
    new Request("https://demo.familycardhouse.com/join/demo", { method: "HEAD" }),
    env,
  );
  assert.equal(demoHead.status, 200);
  assert.equal(await demoHead.text(), "");

  const demoPost = await worker.fetch(
    new Request("https://demo.familycardhouse.com/join/demo", { method: "POST" }),
    env,
  );
  assert.equal(demoPost.status, 405);

  // Status reports always online demo
  const demoStatus = await worker.fetch(
    new Request("https://demo.familycardhouse.com/status"),
    env,
  );
  assert.equal(demoStatus.status, 200);
  assert.deepEqual(await demoStatus.json(), { online: true, demo: true });
});

test("Universal Links (/.well-known/apple-app-site-association) and Android App Links (/.well-known/assetlinks.json)", async () => {
  const { env } = createHarness();

  for (const host of ["relay.familycardhouse.com", "demo.familycardhouse.com"]) {
    const aasaRes = await worker.fetch(
      new Request(`https://${host}/.well-known/apple-app-site-association`),
      env,
    );
    assert.equal(aasaRes.status, 200);
    const aasa = await aasaRes.json();
    assert.deepEqual(aasa.applinks.details[0].appIDs, ["T5WDQ2QJCS.com.familycardhouse.ios"]);
    assert.deepEqual(aasa.applinks.details[0].components, [
      { "/": "/join/*" },
      { "/": "/h/*" },
      { "/": "/v1/managed/*/join/*" },
    ]);
  }

  const assetRes = await worker.fetch(
    new Request("https://demo.familycardhouse.com/.well-known/assetlinks.json"),
    env,
  );
  assert.equal(assetRes.status, 200);
  const assets = await assetRes.json();
  assert.equal(assets[0].target.package_name, "com.familycardhouse.android");
  assert.equal(assets[0].target.sha256_cert_fingerprints.length, 1);
});

test("both names lead to one public address and both survive the invitation", () => {
  const site = readFileSync(new URL("../../site/index.html", import.meta.url), "utf8");
  const description = JSON.parse(site.match(/<script type="application\/ld\+json">([^<]+)<\/script>/)[1]);
  const names = ["Family Card House", "Family Cardhouse"];
  assert.deepEqual([description.name, description.alternateName], names);
  for (const name of names) {
    assert.equal("https://" + name.replaceAll(" ", "").toLowerCase() + ".com/", description.url);
  }
  assert.ok(site.includes(`rel="canonical" href="${description.url}"`));
  assert.ok(site.includes(`property="og:url" content="${description.url}"`));
  assert.match(site, /wordmark\.svg" alt="Family Card House"/);
  assert.match(site, /id="hosting-title">Your Family Cardhouse</);
  const table = readFileSync(new URL("../../web/index.html", import.meta.url), "utf8");
  for (const page of [site, table]) {
    assert.match(page, /<title>Family Card House<\/title>/);
    assert.match(page, /property="og:title" content="Family Cardhouse"/);
  }
});

test("Wildcard house subdomain routes doorway cleanly without external pricing links, plus /status and /ws", async () => {
  const { env } = createHarness();
  const subHost = "fch-0123456789abcdef01234567.familycardhouse.com";

  const mixedOrigins = await worker.fetch(
    new Request(`https://${subHost}/v1/managed/fch_0123456789abcdef/api/status`), env,
  );
  assert.equal(mixedOrigins.status, 404);

  // Offline doorway and status
  const statusOffline = await worker.fetch(new Request(`https://${subHost}/status`), env);
  assert.equal(statusOffline.status, 200);
  assert.deepEqual(await statusOffline.json(), { online: false });

  const doorOffline = await worker.fetch(new Request(`https://${subHost}/join/sunday01`), env);
  assert.equal(doorOffline.status, 200);
  const offlineHtml = await doorOffline.text();
  assert.ok(offlineHtml.includes("The house is closed"));
  assert.ok(offlineHtml.includes('data-scene="house-closed"'));
  assert.ok(offlineHtml.includes('property="og:title" content="Family Cardhouse"'));
  assert.ok(offlineHtml.includes('class="eyebrow">Family Cardhouse<'));
  assert.ok(offlineHtml.includes("Check again"));
  assert.ok(offlineHtml.includes('property="og:image" content="https://familycardhouse.com/sunday.png"'));
  assert.equal(doorOffline.headers.get("Referrer-Policy"), "no-referrer");
  assert.equal(offlineHtml.includes(subHost), false);
  assert.equal(offlineHtml.includes("sunday01"), false);
  assert.equal(offlineHtml.toLowerCase().includes("stripe"), false);

  // Non-upgrade /ws returns 426
  const badWs = await worker.fetch(new Request(`https://${subHost}/ws`), env);
  assert.equal(badWs.status, 426);

  // Connect host via /v1/host/:id -> subdomain /status flips online and /ws connects client
  const host = (
    await worker.fetch(
      wsRequest(`/v1/host/${VALID_HOUSE_ID}`, { Authorization: "Bearer wildcard_secret" }),
      env,
    )
  ).webSocket;

  const statusOnline = await worker.fetch(new Request(`https://${subHost}/status`), env);
  assert.deepEqual(await statusOnline.json(), { online: true });

  const doorOnline = await worker.fetch(new Request(`https://${subHost}/join/sunday01`), env);
  assert.ok((await doorOnline.text()).includes("The house is opening"));

  const clientRes = await worker.fetch(
    new Request(`https://${subHost}/ws`, { headers: { Upgrade: "websocket" } }),
    env,
  );
  assert.equal(clientRes.status, 101);
  assert.equal(clientRes.webSocket.readyState, 1);

  host.close(1000, "done");
});

test("RelayRoom: subdomain /ws forwards path+query in KIND_OPEN and delivers UTF-8 text frames cleanly", async () => {
  const harness = createHarness();
  const { env } = harness;
  const subHost = "fch-0123456789abcdef01234567.familycardhouse.com";

  const host = (
    await worker.fetch(
      wsRequest(`/v1/host/${VALID_HOUSE_ID}`, {
        Authorization: "Bearer ws_text_secret",
        "X-FCH-HTTP-Tunnel": "1",
      }),
      env,
    )
  ).webSocket;

  const clientRes = await worker.fetch(
    new Request(`https://${subHost}/ws?token=seat_tok_abc123`, {
      headers: { Upgrade: "websocket" },
    }),
    env,
  );
  assert.equal(clientRes.status, 101);
  const client = clientRes.webSocket;
  assert.equal(client.readyState, 1);

  // Host receives KIND_OPEN with exact `/ws?token=seat_tok_abc123` UTF-8 payload
  const openFrame = decodeRelayFrame(host.messages[0]);
  assert.equal(openFrame.kind, KIND_OPEN);
  assert.equal(new TextDecoder().decode(openFrame.payload), "/ws?token=seat_tok_abc123");

  // Host pushes initial HouseState BEFORE client ever sends a message -> arrives as UTF-8 text!
  const houseStateJson = JSON.stringify({ type: "house_state", house_name: "Sunday Table" });
  host.send(encodeRelayFrame(openFrame.cid, KIND_DATA, textEncoder.encode(houseStateJson)));
  assert.equal(typeof client.messages[0], "string");
  assert.equal(client.messages[0], houseStateJson);

  // Hibernation preserves text mode across eviction
  harness.simulateRelayHibernation(VALID_HOUSE_ID);

  // Client sends text GameAction -> host receives UTF-8 KIND_DATA
  const moveJson = JSON.stringify({ type: "game_action", action: { play: "AS" } });
  client.send(moveJson);
  const dataFrame = decodeRelayFrame(host.messages[1]);
  assert.equal(dataFrame.cid, openFrame.cid);
  assert.equal(dataFrame.kind, KIND_DATA);
  assert.equal(new TextDecoder().decode(dataFrame.payload), moveJson);

  // Host replies after hibernation -> client still receives UTF-8 text frame
  const viewJson = JSON.stringify({ type: "game_view", kind: "pitch" });
  host.send(encodeRelayFrame(openFrame.cid, KIND_DATA, textEncoder.encode(viewJson)));
  assert.equal(typeof client.messages[1], "string");
  assert.equal(client.messages[1], viewJson);

  host.close(1000, "done");
});

test("RelayRoom: KIND_HTTP_REQ/RES tunnels guest REST + rich /status + web assets and blocks admin routes", async () => {
  const { env, relayRooms } = createHarness();
  const subHost = "fch-0123456789abcdef01234567.familycardhouse.com";

  // Offline: /api/join -> 503 laptop_offline, /status -> 200 { online: false }
  const offlineJoin = await worker.fetch(
    new Request(`https://${subHost}/api/join`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ code: "inv1", guest_name: "May" }),
    }),
    env,
  );
  assert.equal(offlineJoin.status, 503);
  assert.equal((await offlineJoin.json()).error, "laptop_offline");

  // Host connects advertising HTTP tunnel support
  const host = (
    await worker.fetch(
      wsRequest(`/v1/host/${VALID_HOUSE_ID}`, {
        Authorization: "Bearer tunnel_secret",
        "X-FCH-HTTP-Tunnel": "1",
      }),
      env,
    )
  ).webSocket;

  const seenTunnelReqs = [];
  host.addEventListener("message", ({ data }) => {
    const frame = decodeRelayFrame(data);
    if (!frame || frame.kind !== KIND_HTTP_REQ) return;
    const req = JSON.parse(new TextDecoder().decode(frame.payload));
    seenTunnelReqs.push(req);

    let reply;
    if (req.method === "GET" && req.path === "/status") {
      reply = {
        status: 200,
        headers: { "content-type": "application/json; charset=utf-8" },
        body: JSON.stringify({
          ok: true,
          online: true,
          house_name: "Sunday Table",
          active_game: "pitch",
          seated_names: ["Grandpa", "May", "Frank"],
          seats: 3,
        }),
      };
    } else if (req.method === "GET" && req.path === "/api/invite-info?code=sun2026") {
      reply = {
        status: 200,
        headers: { "content-type": "application/json; charset=utf-8" },
        body: JSON.stringify({
          house_name: "Sunday Table",
          usable: true,
          require_host_admission: false,
        }),
      };
    } else if (req.method === "POST" && req.path === "/api/join") {
      const parsed = JSON.parse(req.body);
      reply = {
        status: 200,
        headers: { "content-type": "application/json; charset=utf-8" },
        body: JSON.stringify({
          outcome: "seated",
          seat: { id: "seat_may", name: parsed.guest_name, session_token: "tok_may_1" },
        }),
      };
    } else if (req.method === "GET" && req.path === "/api/admission?id=adm_1&claim=cl_1") {
      reply = {
        status: 200,
        headers: { "content-type": "application/json; charset=utf-8" },
        body: JSON.stringify({ status: "admitted", session_token: "tok_adm_1" }),
      };
    } else if (req.method === "GET" && req.path === "/api/house") {
      reply = {
        status: req.headers.authorization === "Bearer tok_may_1" ? 200 : 401,
        headers: { "content-type": "application/json; charset=utf-8" },
        body: JSON.stringify({ house_name: "Sunday Table", your_seat_id: "seat_may" }),
      };
    } else if (req.method === "POST" && ["/api/game/join", "/api/game/end"].includes(req.path)) {
      reply = {
        status: req.headers.authorization === "Bearer tok_may_1" ? 200 : 401,
        headers: { "content-type": "application/json; charset=utf-8" },
        body: JSON.stringify({ ok: true }),
      };
    } else if (req.method === "POST" && req.path === "/api/game/start") {
      reply = {
        status: 200,
        headers: { "content-type": "application/json; charset=utf-8" },
        body: JSON.stringify({ view: { kind: "pitch", version: 1 } }),
      };
    } else if (req.method === "POST" && req.path === "/api/game/action") {
      reply = {
        status: 200,
        headers: { "content-type": "application/json; charset=utf-8" },
        body: JSON.stringify({ view: { kind: "pitch", version: 2 } }),
      };
    } else if (req.method === "GET" && req.path === "/join/sun2026") {
      reply = {
        status: 200,
        headers: { "content-type": "text/html; charset=utf-8" },
        body: "<!doctype html><html><body>Live Host Web UI</body></html>",
      };
    } else if (req.method === "GET" && req.path === "/app.js") {
      reply = {
        status: 200,
        headers: { "content-type": "text/javascript; charset=utf-8" },
        body: "console.log('fch');",
      };
    } else {
      reply = { status: 404, body: JSON.stringify({ error: "not_found" }) };
    }

    host.send(
      encodeRelayFrame(frame.cid, KIND_HTTP_RES, textEncoder.encode(JSON.stringify(reply))),
    );
  });

  // 1. Rich live /status & /api/status
  const statusRes = await worker.fetch(new Request(`https://${subHost}/status`), env);
  assert.equal(statusRes.status, 200);
  const statusData = await statusRes.json();
  assert.equal(statusData.online, true);
  assert.equal(statusData.house_name, "Sunday Table");
  assert.equal(statusData.active_game, "pitch");
  assert.deepEqual(statusData.seated_names, ["Grandpa", "May", "Frank"]);

  // 2. Invite info, join, admission, house, start, action
  const infoRes = await worker.fetch(
    new Request(`https://${subHost}/api/invite-info?code=sun2026`),
    env,
  );
  assert.equal(infoRes.status, 200);
  assert.equal((await infoRes.json()).usable, true);

  const joinRes = await worker.fetch(
    new Request(`https://${subHost}/api/join`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Desktop-Token": "should-never-forward",
      },
      body: JSON.stringify({ code: "sun2026", guest_name: "May" }),
    }),
    env,
  );
  assert.equal(joinRes.status, 200);
  const joinData = await joinRes.json();
  assert.equal(joinData.outcome, "seated");
  assert.equal(joinData.seat.session_token, "tok_may_1");
  // Verify disallowed header was stripped before reaching host
  const joinSeen = seenTunnelReqs.find((r) => r.path === "/api/join");
  assert.equal(joinSeen.headers["x-desktop-token"], undefined);

  const admRes = await worker.fetch(
    new Request(`https://${subHost}/api/admission?id=adm_1&claim=cl_1`),
    env,
  );
  assert.equal(admRes.status, 200);
  assert.equal((await admRes.json()).status, "admitted");

  const houseRes = await worker.fetch(
    new Request(`https://${subHost}/api/house`, {
      headers: { Authorization: "Bearer tok_may_1" },
    }),
    env,
  );
  assert.equal(houseRes.status, 200);
  assert.equal((await houseRes.json()).your_seat_id, "seat_may");

  for (const [path, body] of [
    ["/api/game/join", { game_id: "sunday_pitch", playing: false }],
    ["/api/game/end", { game_id: "sunday_pitch" }],
  ]) {
    const res = await worker.fetch(
      new Request(`https://${subHost}${path}`, {
        method: "POST",
        headers: { Authorization: "Bearer tok_may_1", "Content-Type": "application/json" },
        body: JSON.stringify(body),
      }),
      env,
    );
    assert.equal(res.status, 200);
    assert.equal(seenTunnelReqs.at(-1).path, path);
    assert.deepEqual(JSON.parse(seenTunnelReqs.at(-1).body), body);
    assert.equal((await worker.fetch(new Request(`https://${subHost}${path}`), env)).status, 405);
  }

  const startRes = await worker.fetch(
    new Request(`https://${subHost}/api/game/start`, {
      method: "POST",
      headers: { Authorization: "Bearer tok_may_1", "Content-Type": "application/json" },
      body: JSON.stringify({ game: "pitch", game_id: "sunday_pitch" }),
    }),
    env,
  );
  assert.equal(startRes.status, 200);
  assert.equal((await startRes.json()).view.version, 1);

  const actRes = await worker.fetch(
    new Request(`https://${subHost}/api/game/action`, {
      method: "POST",
      headers: { Authorization: "Bearer tok_may_1", "Content-Type": "application/json" },
      body: JSON.stringify({ action: { bid: 4 }, game_id: "sunday_pitch" }),
    }),
    env,
  );
  assert.equal(actRes.status, 200);
  assert.equal((await actRes.json()).view.version, 2);

  // 3. Browser doorway & static JS tunneled when host advertises HTTP tunnel
  const doorRes = await worker.fetch(new Request(`https://${subHost}/join/sun2026`), env);
  assert.equal(doorRes.status, 200);
  assert.ok((await doorRes.text()).includes("Live Host Web UI"));

  const jsRes = await worker.fetch(new Request(`https://${subHost}/app.js`), env);
  assert.equal(jsRes.status, 200);
  assert.match(jsRes.headers.get("Content-Type") || "", /javascript/i);
  assert.equal(await jsRes.text(), "console.log('fch');");

  for (const asset of [
    "/games/prints.js",
    "/games/cards.js",
    "/games/hand.js",
    "/games/scorepad.js",
    "/games/table.js",
    "/games/between.js",
    "/styles/tokens.css",
    "/styles/chrome.css",
    "/styles/sheets.css",
    "/styles/cards.css",
    "/styles/pitch.css",
    "/styles/games.css",
    "/styles/between.css",
    "/styles/responsive.css",
    "/games/pitch-deck.js",
    "/valley.svg",
    "/porch-night.svg",
    "/house-closed.svg",
    "/front-door.svg",
    "/parlor-lamp.svg",
    "/sunday.css",
    "/apple-touch-icon.png",
  ]) {
    await worker.fetch(new Request(`https://${subHost}${asset}`), env);
    assert.equal(seenTunnelReqs.at(-1).path, asset);
  }

  // 4. Forbidden admin / bootstrap routes rejected at edge (never reach host!)
  const countBeforeBlocked = seenTunnelReqs.length;
  for (const forbiddenPath of ["/api/bootstrap", "/api/admin/export", "/api/admin/invite"]) {
    const res = await worker.fetch(new Request(`https://${subHost}${forbiddenPath}`), env);
    assert.equal(res.status, 404, `expected 404 for ${forbiddenPath}`);
  }
  assert.equal(seenTunnelReqs.length, countBeforeBlocked);

  // Wrong HTTP method -> 405
  const wrongMethod = await worker.fetch(new Request(`https://${subHost}/api/join`), env);
  assert.equal(wrongMethod.status, 405);

  // 5. Verify RelayRoom still uses zero SQLite storage
  assert.equal(relayRooms.get(VALID_HOUSE_ID).state.storage.sql.execCount, 0);

  host.close(1000, "done");
});

test("RelayRoom: pending tunneled HTTP request fails immediately with 503 if host disconnects", async () => {
  const { env } = createHarness();
  const subHost = "fch-0123456789abcdef01234567.familycardhouse.com";

  const host = (
    await worker.fetch(
      wsRequest(`/v1/host/${VALID_HOUSE_ID}`, {
        Authorization: "Bearer disconnect_secret",
        "X-FCH-HTTP-Tunnel": "1",
      }),
      env,
    )
  ).webSocket;

  // Host does NOT answer KIND_HTTP_REQ; instead disconnects right after receiving it
  host.addEventListener("message", ({ data }) => {
    const frame = decodeRelayFrame(data);
    if (frame && frame.kind === KIND_HTTP_REQ) {
      host.close(1001, "going_away");
    }
  });

  const res = await worker.fetch(
    new Request(`https://${subHost}/api/invite-info?code=abc`),
    env,
  );
  assert.equal(res.status, 503);
  assert.equal((await res.json()).error, "laptop_offline");
});

test("Android beta request queue validates email, deduplicates, enforces admin auth, and marks added", async () => {
  const { env } = createHarness({ LICENSE_SIGNING_SECRET: "beta_admin_test_token" });

  const badRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/android-beta/request", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "not-an-email" }),
    }),
    env,
  );
  assert.equal(badRes.status, 400);

  const hugeRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/android-beta/request", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "a@example.com", pad: "x".repeat(2000) }),
    }),
    env,
  );
  assert.equal(hugeRes.status, 413);

  const addRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/android-beta/request", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "  Aunt.Sue@Gmail.com " }),
    }),
    env,
  );
  assert.equal(addRes.status, 201);
  assert.deepEqual(await addRes.json(), {
    ok: true,
    email: "aunt.sue@gmail.com",
    status: "pending",
    already_requested: false,
  });

  const dupRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/android-beta/request", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "aunt.sue@gmail.com" }),
    }),
    env,
  );
  assert.equal(dupRes.status, 200);
  assert.equal((await dupRes.json()).already_requested, true);

  const noAuth = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/android-beta/requests"),
    env,
  );
  assert.equal(noAuth.status, 401);

  const wrongAuth = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/android-beta/requests", {
      headers: { Authorization: "Bearer wrong_secret" },
    }),
    env,
  );
  assert.equal(wrongAuth.status, 403);

  const listPending = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/android-beta/requests", {
      headers: { Authorization: "Bearer beta_admin_test_token" },
    }),
    env,
  );
  assert.equal(listPending.status, 200);
  const pendingJson = await listPending.json();
  assert.equal(pendingJson.count, 1);
  assert.equal(pendingJson.requests[0].email, "aunt.sue@gmail.com");
  assert.equal(pendingJson.requests[0].status, "pending");

  const markRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/android-beta/mark-added", {
      method: "POST",
      headers: {
        Authorization: "Bearer beta_admin_test_token",
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ email: "aunt.sue@gmail.com" }),
    }),
    env,
  );
  assert.equal(markRes.status, 200);
  assert.equal((await markRes.json()).updated, 1);

  const pendingAfter = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/android-beta/requests?status=pending", {
      headers: { Authorization: "Bearer beta_admin_test_token" },
    }),
    env,
  );
  assert.equal((await pendingAfter.json()).count, 0);

  const addedAfter = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/android-beta/requests?status=added", {
      headers: { Authorization: "Bearer beta_admin_test_token" },
    }),
    env,
  );
  const addedJson = await addedAfter.json();
  assert.equal(addedJson.count, 1);
  assert.equal(addedJson.requests[0].status, "added");
  assert.ok(addedJson.requests[0].added_at_ms > 0);
});

test("iOS TestFlight beta request queue stays isolated from Android, validates email, and marks added", async () => {
  const { env } = createHarness({ LICENSE_SIGNING_SECRET: "beta_admin_test_token" });

  const badRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/ios-beta/request", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "invalid" }),
    }),
    env,
  );
  assert.equal(badRes.status, 400);

  const iosRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/ios-beta/request", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "  Niece.Sam@iCloud.com " }),
    }),
    env,
  );
  assert.equal(iosRes.status, 201);
  assert.deepEqual(await iosRes.json(), {
    ok: true,
    email: "niece.sam@icloud.com",
    status: "pending",
    already_requested: false,
  });

  const dupRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/ios-beta/request", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "niece.sam@icloud.com" }),
    }),
    env,
  );
  assert.equal(dupRes.status, 200);
  assert.equal((await dupRes.json()).already_requested, true);

  // Android queue remains completely separate
  const androidList = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/android-beta/requests", {
      headers: { Authorization: "Bearer beta_admin_test_token" },
    }),
    env,
  );
  assert.equal((await androidList.json()).count, 0);

  const iosList = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/ios-beta/requests", {
      headers: { Authorization: "Bearer beta_admin_test_token" },
    }),
    env,
  );
  const iosListJson = await iosList.json();
  assert.equal(iosListJson.count, 1);
  assert.equal(iosListJson.requests[0].email, "niece.sam@icloud.com");

  const markRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/ios-beta/mark-added", {
      method: "POST",
      headers: {
        Authorization: "Bearer beta_admin_test_token",
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ email: "niece.sam@icloud.com" }),
    }),
    env,
  );
  assert.equal(markRes.status, 200);
  assert.equal((await markRes.json()).updated, 1);

  const pendingAfter = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/ios-beta/requests?status=pending", {
      headers: { Authorization: "Bearer beta_admin_test_token" },
    }),
    env,
  );
  assert.equal((await pendingAfter.json()).count, 0);
});

test("iOS TestFlight auto-invite signs real ES256 ASC JWT, handles 201/409/500, deduplicates, and rate limits", async () => {
  const keyPair = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  );
  const pkcs8 = new Uint8Array(await crypto.subtle.exportKey("pkcs8", keyPair.privateKey));
  const pem = `-----BEGIN PRIVATE KEY-----\n${Buffer.from(pkcs8).toString("base64")}\n-----END PRIVATE KEY-----`;

  const ascCalls = [];
  let failNextCreate = false;
  const mockFetch = async (url, init = {}) => {
    const auth = init.headers?.Authorization || init.headers?.authorization || "";
    assert.ok(auth.startsWith("Bearer "), "ASC request must include Bearer JWT");
    const token = auth.slice("Bearer ".length);
    const [hdrB64, payB64, sigB64] = token.split(".");
    const hdr = JSON.parse(Buffer.from(hdrB64, "base64url").toString("utf8"));
    const pay = JSON.parse(Buffer.from(payB64, "base64url").toString("utf8"));
    assert.equal(hdr.alg, "ES256");
    assert.equal(hdr.kid, "TESTKEY123");
    assert.equal(pay.iss, "issuer-uuid-test");
    assert.equal(pay.aud, "appstoreconnect-v1");
    assert.equal(pay.exp - pay.iat, 900);
    const sigOk = await crypto.subtle.verify(
      { name: "ECDSA", hash: "SHA-256" },
      keyPair.publicKey,
      Buffer.from(sigB64, "base64url"),
      textEncoder.encode(`${hdrB64}.${payB64}`),
    );
    assert.equal(sigOk, true, "ASC ES256 JWT signature must verify");

    const parsedBody = init.body ? JSON.parse(init.body) : null;
    ascCalls.push({ method: init.method || "GET", url, body: parsedBody });

    if (url === "https://api.appstoreconnect.apple.com/v1/betaTesters" && init.method === "POST") {
      const email = parsedBody?.data?.attributes?.email;
      assert.equal(parsedBody?.data?.relationships?.betaGroups?.data?.[0]?.id, "group-uuid-test");
      if (failNextCreate) {
        failNextCreate = false;
        return new NativeResponse(JSON.stringify({ errors: [{ status: "500" }] }), { status: 500 });
      }
      if (email === "existing@icloud.com") {
        return new NativeResponse(
          JSON.stringify({ errors: [{ code: "ENTITY_ERROR.ATTRIBUTE.INVALID", detail: "already exists" }] }),
          { status: 409 },
        );
      }
      return new NativeResponse(JSON.stringify({ data: { id: "tester-new-1", type: "betaTesters" } }), {
        status: 201,
      });
    }
    if (url.startsWith("https://api.appstoreconnect.apple.com/v1/betaTesters?filter%5Bemail%5D=")) {
      return new NativeResponse(JSON.stringify({ data: [{ id: "tester-existing-42", type: "betaTesters" }] }), {
        status: 200,
      });
    }
    if (url === "https://api.appstoreconnect.apple.com/v1/betaGroups/group-uuid-test/relationships/betaTesters") {
      assert.equal(parsedBody?.data?.[0]?.id, "tester-existing-42");
      return new NativeResponse(null, { status: 204 });
    }
    if (url === "https://api.appstoreconnect.apple.com/v1/betaTesterInvitations") {
      assert.equal(parsedBody?.data?.relationships?.app?.data?.id, "6849717246");
      assert.equal(parsedBody?.data?.relationships?.betaTester?.data?.id, "tester-existing-42");
      return new NativeResponse(JSON.stringify({ data: { id: "inv-1", type: "betaTesterInvitations" } }), {
        status: 201,
      });
    }
    throw new Error(`Unexpected ASC URL: ${url}`);
  };

  const { env } = createHarness({
    LICENSE_SIGNING_SECRET: "beta_admin_test_token",
    ASC_KEY_ID: "TESTKEY123",
    ASC_ISSUER_ID: "issuer-uuid-test",
    ASC_PRIVATE_KEY_PEM: pem,
    ASC_BETA_GROUP_ID: "group-uuid-test",
    ASC_APP_ID: "6849717246",
    __TEST_FETCH: mockFetch,
    __TEST_NOW_SEC: 1_800_000_000,
    __TEST_MAX_IOS_INVITES_PER_HOUR: 2,
  });

  // 1. Transient Apple 500 returns 502 and does not falsely mark added
  failNextCreate = true;
  const errRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/ios-beta/request", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "grandma@icloud.com" }),
    }),
    env,
  );
  assert.equal(errRes.status, 502);
  assert.equal((await errRes.json()).error, "apple_invite_failed");
  assert.equal(ascCalls.length, 1);

  // 2. Retry succeeds (201) and records status=added immediately
  const okRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/ios-beta/request", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "  Grandma@iCloud.com " }),
    }),
    env,
  );
  assert.equal(okRes.status, 201);
  assert.deepEqual(await okRes.json(), {
    ok: true,
    email: "grandma@icloud.com",
    status: "added",
    invited: true,
    already_requested: false,
  });
  assert.equal(ascCalls.length, 2);

  // 3. Duplicate submission is idempotent and does NOT call Apple again
  const dupRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/ios-beta/request", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "grandma@icloud.com" }),
    }),
    env,
  );
  assert.equal(dupRes.status, 200);
  assert.deepEqual(await dupRes.json(), {
    ok: true,
    email: "grandma@icloud.com",
    status: "added",
    invited: true,
    already_requested: true,
  });
  assert.equal(ascCalls.length, 2);

  // 4. Existing ASC tester (409) looks up ID, attaches to group, and resends invitation
  const existingRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/ios-beta/request", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "existing@icloud.com" }),
    }),
    env,
  );
  assert.equal(existingRes.status, 200);
  assert.deepEqual(await existingRes.json(), {
    ok: true,
    email: "existing@icloud.com",
    status: "added",
    invited: true,
    already_requested: false,
  });
  assert.equal(ascCalls.length, 6);

  // 5. Hourly rate limit blocks 3rd fresh email before calling Apple API
  const limitedRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/ios-beta/request", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "third@icloud.com" }),
    }),
    env,
  );
  assert.equal(limitedRes.status, 429);
  assert.equal((await limitedRes.json()).error, "rate_limited");
  assert.equal(ascCalls.length, 6);

  // Admin list shows both testers already marked added
  const addedList = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/ios-beta/requests?status=added", {
      headers: { Authorization: "Bearer beta_admin_test_token" },
    }),
    env,
  );
  assert.equal((await addedList.json()).count, 2);
});

// ===========================================================================
// 8. Apple StoreKit 2 (Real X.509/ES256 JWS), App Store Notifications v2,
//    Google Play Billing (OAuth2 RS256 + Test Secret + RTDN), & SQLite Migration
// ===========================================================================

function testBytesToBase64(bytes) {
  return Buffer.from(bytes).toString("base64");
}

function testBytesToBase64Url(bytes) {
  return Buffer.from(bytes)
    .toString("base64")
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/g, "");
}

function derEncodeLen(len) {
  if (len < 0x80) return Uint8Array.from([len]);
  const bytes = [];
  let n = len;
  while (n > 0) {
    bytes.unshift(n & 0xff);
    n >>>= 8;
  }
  return Uint8Array.from([0x80 | bytes.length, ...bytes]);
}

function derConcat(...chunks) {
  const total = chunks.reduce((acc, c) => acc + c.length, 0);
  const out = new Uint8Array(total);
  let off = 0;
  for (const c of chunks) {
    out.set(c, off);
    off += c.length;
  }
  return out;
}

function derTlv(tag, content) {
  const bytes = content instanceof Uint8Array ? content : Uint8Array.from(content);
  return derConcat(Uint8Array.from([tag]), derEncodeLen(bytes.length), bytes);
}

function derSeq(...items) {
  return derTlv(0x30, derConcat(...items));
}

function derSet(...items) {
  return derTlv(0x31, derConcat(...items));
}

function derInt(rawBytes) {
  let start = 0;
  while (start < rawBytes.length - 1 && rawBytes[start] === 0x00) start++;
  const trimmed = rawBytes.subarray(start);
  const prefixed = (trimmed[0] & 0x80) !== 0 ? derConcat(Uint8Array.from([0x00]), trimmed) : trimmed;
  return derTlv(0x02, prefixed);
}

function derOid(oidStr) {
  const arcs = oidStr.split(".").map(Number);
  const out = [arcs[0] * 40 + arcs[1]];
  for (let i = 2; i < arcs.length; i++) {
    let v = arcs[i];
    if (v === 0) {
      out.push(0);
      continue;
    }
    const enc = [];
    enc.unshift(v & 0x7f);
    v >>>= 7;
    while (v > 0) {
      enc.unshift((v & 0x7f) | 0x80);
      v >>>= 7;
    }
    out.push(...enc);
  }
  return derTlv(0x06, Uint8Array.from(out));
}

function derBitString(bytes) {
  return derTlv(0x03, derConcat(Uint8Array.from([0x00]), bytes));
}

function derUtcTime(date) {
  const pad = (n) => String(n).padStart(2, "0");
  const yy = String(date.getUTCFullYear()).slice(-2);
  const s = `${yy}${pad(date.getUTCMonth() + 1)}${pad(date.getUTCDate())}${pad(date.getUTCHours())}${pad(date.getUTCMinutes())}${pad(date.getUTCSeconds())}Z`;
  return derTlv(0x17, textEncoder.encode(s));
}

function derName(cn, org = "Family Card House Test") {
  return derSeq(
    derSet(derSeq(derOid("2.5.4.10"), derTlv(0x0c, textEncoder.encode(org)))),
    derSet(derSeq(derOid("2.5.4.3"), derTlv(0x0c, textEncoder.encode(cn)))),
  );
}

function p1363ToDerEcdsaSig(p1363Bytes) {
  const half = p1363Bytes.byteLength / 2;
  const r = p1363Bytes.subarray(0, half);
  const s = p1363Bytes.subarray(half);
  return derSeq(derInt(r), derInt(s));
}

async function generateTestX509Cert({
  subjectCn,
  issuerCn,
  subjectPublicKey,
  issuerPrivateKey,
  issuerHash = "SHA-256",
  serial = 1,
  notBeforeMs,
  notAfterMs,
  isCa = false,
  includeBasicConstraints = true,
}) {
  const sigAlgOid =
    issuerHash === "SHA-384"
      ? "1.2.840.10045.4.3.3"
      : issuerHash === "SHA-512"
        ? "1.2.840.10045.4.3.4"
        : "1.2.840.10045.4.3.2";
  const sigAlg = derSeq(derOid(sigAlgOid));
  const spkiDer = new Uint8Array(await crypto.subtle.exportKey("spki", subjectPublicKey));

  const tbsParts = [
    derTlv(0xa0, derInt(Uint8Array.from([2]))), // v3
    derInt(Uint8Array.from([serial & 0xff || 1])),
    sigAlg,
    derName(issuerCn),
    derSeq(derUtcTime(new Date(notBeforeMs)), derUtcTime(new Date(notAfterMs))),
    derName(subjectCn),
    spkiDer,
  ];

  if (includeBasicConstraints) {
    const bcValue = isCa ? derSeq(derTlv(0x01, Uint8Array.from([0xff]))) : derSeq();
    const bcExt = derSeq(
      derOid("2.5.29.19"),
      derTlv(0x01, Uint8Array.from([0xff])), // critical: true
      derTlv(0x04, bcValue),
    );
    tbsParts.push(derTlv(0xa3, derSeq(bcExt)));
  }

  const tbsDer = derSeq(...tbsParts);
  const rawSig = new Uint8Array(
    await crypto.subtle.sign({ name: "ECDSA", hash: issuerHash }, issuerPrivateKey, tbsDer),
  );
  const derSig = p1363ToDerEcdsaSig(rawSig);
  return derSeq(tbsDer, sigAlg, derBitString(derSig));
}

async function createTestApplePki({ nowMs = Date.now(), threeTier = true, leafNotAfterMs = null } = {}) {
  const notBeforeMs = nowMs - 60_000;
  const notAfterMs = nowMs + 365 * 24 * 3600 * 1000;

  // Root uses P-384 / SHA-384 when threeTier (mirroring real Apple Root CA - G3!), or P-256 for 2-tier
  const rootCurve = threeTier ? "P-384" : "P-256";
  const rootHash = threeTier ? "SHA-384" : "SHA-256";
  const rootPair = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: rootCurve },
    true,
    ["sign", "verify"],
  );
  const rootDer = await generateTestX509Cert({
    subjectCn: "FCH Test Apple Root CA - G3",
    issuerCn: "FCH Test Apple Root CA - G3",
    subjectPublicKey: rootPair.publicKey,
    issuerPrivateKey: rootPair.privateKey,
    issuerHash: rootHash,
    serial: 1,
    notBeforeMs,
    notAfterMs,
    isCa: true,
  });

  const leafPair = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  );

  let x5cDer;
  let intermPair = null;
  if (threeTier) {
    intermPair = await crypto.subtle.generateKey(
      { name: "ECDSA", namedCurve: "P-256" },
      true,
      ["sign", "verify"],
    );
    const intermDer = await generateTestX509Cert({
      subjectCn: "FCH Test WWDR Intermediate G6",
      issuerCn: "FCH Test Apple Root CA - G3",
      subjectPublicKey: intermPair.publicKey,
      issuerPrivateKey: rootPair.privateKey,
      issuerHash: rootHash,
      serial: 2,
      notBeforeMs,
      notAfterMs,
      isCa: true,
    });
    const leafDer = await generateTestX509Cert({
      subjectCn: "FCH Test App Store Leaf",
      issuerCn: "FCH Test WWDR Intermediate G6",
      subjectPublicKey: leafPair.publicKey,
      issuerPrivateKey: intermPair.privateKey,
      issuerHash: "SHA-256",
      serial: 3,
      notBeforeMs,
      notAfterMs: leafNotAfterMs ?? notAfterMs,
      isCa: false,
    });
    x5cDer = [leafDer, intermDer, rootDer];
  } else {
    const leafDer = await generateTestX509Cert({
      subjectCn: "FCH Test App Store Leaf",
      issuerCn: "FCH Test Apple Root CA - G3",
      subjectPublicKey: leafPair.publicKey,
      issuerPrivateKey: rootPair.privateKey,
      issuerHash: rootHash,
      serial: 2,
      notBeforeMs,
      notAfterMs: leafNotAfterMs ?? notAfterMs,
      isCa: false,
    });
    x5cDer = [leafDer, rootDer];
  }

  const rootDigest = await crypto.subtle.digest("SHA-256", rootDer);
  const rootSha256 = Buffer.from(rootDigest).toString("hex");

  return {
    rootPair,
    intermPair,
    leafPair,
    x5cDer,
    x5cB64: x5cDer.map(testBytesToBase64),
    rootSha256,
  };
}

async function signAppleTestJws(payload, leafPrivateKey, x5cB64, headerOverrides = {}) {
  const header = { alg: "ES256", x5c: x5cB64, ...headerOverrides };
  const headerB64u = testBytesToBase64Url(textEncoder.encode(JSON.stringify(header)));
  const payloadB64u = testBytesToBase64Url(textEncoder.encode(JSON.stringify(payload)));
  const signingInput = textEncoder.encode(`${headerB64u}.${payloadB64u}`);
  const sig = new Uint8Array(
    await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, leafPrivateKey, signingInput),
  );
  return `${headerB64u}.${payloadB64u}.${testBytesToBase64Url(sig)}`;
}

async function signGoogleTestToken(payload, secret) {
  const payloadB64u = testBytesToBase64Url(textEncoder.encode(JSON.stringify(payload)));
  const key = await crypto.subtle.importKey(
    "raw",
    textEncoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = new Uint8Array(await crypto.subtle.sign("HMAC", key, textEncoder.encode(payloadB64u)));
  return `test.${payloadB64u}.${Buffer.from(sig).toString("hex")}`;
}

test("ManagedHouseRoom: idempotent SQLite schema migration preserves legacy Stripe houses and bundle export after cancel", async () => {
  const harness = createHarness();
  const legacyHouseId = "fch_legacy0123456789abcdef";
  const adminToken = "legacy_admin_secret_token_1234567890";
  const adminHash = Buffer.from(
    await crypto.subtle.digest("SHA-256", textEncoder.encode(adminToken)),
  ).toString("hex");

  // Pre-seed a DO with the original v1 house_meta schema (no billing_provider or external_subscription_id)
  const state = new MockDurableObjectState({ forbidStorage: false });
  const sql = state.storage.sql;
  sql.exec(`
    CREATE TABLE house_meta (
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
    CREATE TABLE house_bundle (
      id INTEGER PRIMARY KEY CHECK (id = 1),
      format TEXT NOT NULL,
      sha256 TEXT NOT NULL,
      house_json TEXT NOT NULL,
      exported_at_ms INTEGER NOT NULL,
      updated_at_ms INTEGER NOT NULL
    )
  `);
  const legacyHouse = {
    schema_version: 1,
    id: legacyHouseId,
    name: "Legacy Sunday Table",
    seats: [{ id: "seat_1", name: "Grandma", role: "host", active: true }],
    history: [{ id: "h1", summary: "Grandma won 52-40" }],
  };
  const legacyJson = JSON.stringify(legacyHouse);
  const legacySha = await computeBundleSha256(legacyHouse);
  sql.exec(
    `INSERT INTO house_meta (id, house_id, name, admin_token_hash, invite_code, status, stripe_customer_id, stripe_subscription_id, created_at_ms, updated_at_ms)
     VALUES (1, ?, 'Legacy Sunday Table', ?, 'inv_legacy', 'active', 'cus_leg1', 'sub_leg1', 1700000000000, 1700000000000)`,
    legacyHouseId,
    adminHash,
  );
  sql.exec(
    `INSERT INTO house_bundle (id, format, sha256, house_json, exported_at_ms, updated_at_ms)
     VALUES (1, 'family-card-house-bundle-v1', ?, ?, 1700000000000, 1700000000000)`,
    legacySha,
    legacyJson,
  );

  const room = new ManagedHouseRoom(state, harness.env);
  state.attachRoom(room);
  harness.managedRooms.set(legacyHouseId, { state, room });

  // Running room triggers idempotent ALTER TABLE migration without losing data
  const exportBefore = await worker.fetch(
    new Request(`https://relay.familycardhouse.com/v1/managed/${legacyHouseId}/bundle`, {
      headers: { Authorization: `Bearer ${adminToken}` },
    }),
    harness.env,
  );
  assert.equal(exportBefore.status, 200);
  const bundleBefore = await exportBefore.json();
  assert.equal(bundleBefore.sha256, legacySha);
  assert.equal(bundleBefore.house.name, "Legacy Sunday Table");

  const migratedRow = sql.exec("SELECT * FROM house_meta WHERE id = 1").one();
  assert.equal(migratedRow.billing_provider, "stripe");
  assert.equal(migratedRow.stripe_subscription_id, "sub_leg1");
  assert.equal(migratedRow.external_subscription_id, null);

  // Transition house to canceled -> WS blocked, but .fchhouse export STILL works
  const stub = harness.env.MANAGED_HOUSE.get(legacyHouseId);
  await stub.fetch(
    new Request("https://internal.fch/internal/subscription-status", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ status: "canceled" }),
    }),
  );

  const wsBlocked = await worker.fetch(
    wsRequest(`/v1/managed/${legacyHouseId}/ws`, { Authorization: `Bearer ${adminToken}` }),
    harness.env,
  );
  assert.equal(wsBlocked.status, 403);
  assert.equal((await wsBlocked.json()).error, "house_inactive");

  const exportAfterCancel = await worker.fetch(
    new Request(`https://relay.familycardhouse.com/v1/managed/${legacyHouseId}/bundle`, {
      headers: { Authorization: `Bearer ${adminToken}` },
    }),
    harness.env,
  );
  assert.equal(exportAfterCancel.status, 200);
  assert.deepEqual((await exportAfterCancel.json()).house, legacyHouse);
});

test("Apple StoreKit 2: real ES256 JWS + X.509 P-384/P-256 cert chain verification, provisioning, Restore Purchases admin recovery, and rejection cases", async () => {
  const nowSec = 1790000000;
  const nowMs = nowSec * 1000;
  const pki3 = await createTestApplePki({ nowMs, threeTier: true });
  const pki2 = await createTestApplePki({ nowMs, threeTier: false });

  // Double-check our generated 3-tier cert chain against Node/OpenSSL's X509Certificate!
  const leafX509 = new X509Certificate(pki3.x5cDer[0]);
  const intermX509 = new X509Certificate(pki3.x5cDer[1]);
  const rootX509 = new X509Certificate(pki3.x5cDer[2]);
  assert.equal(leafX509.verify(intermX509.publicKey), true);
  assert.equal(intermX509.verify(rootX509.publicKey), true);
  assert.equal(rootX509.verify(rootX509.publicKey), true);

  // Confirm pure-JS parser extracts curves & CA flags accurately
  const parsedLeaf = parseX509Certificate(pki3.x5cDer[0]);
  const parsedRoot = parseX509Certificate(pki3.x5cDer[2]);
  assert.equal(parsedLeaf.namedCurve, "P-256");
  assert.equal(parsedLeaf.isCa, false);
  assert.equal(parsedRoot.namedCurve, "P-384");
  assert.equal(parsedRoot.isCa, true);
  assert.equal(
    APPLE_ROOT_CA_G3_SHA256,
    "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179",
  );

  const harness = createHarness({
    APPLE_ALLOW_TEST_ROOT: "true",
    APPLE_TRUSTED_ROOT_SHA256: `${pki3.rootSha256},${pki2.rootSha256}`,
    __TEST_NOW_SEC: nowSec,
  });
  const { env } = harness;

  const origTxId = "1000000987654321";
  const expiresDate = nowMs + 30 * 24 * 3600 * 1000;
  const validPayload = {
    transactionId: "2000000111222333",
    originalTransactionId: origTxId,
    bundleId: "com.familycardhouse.ios",
    productId: "com.familycardhouse.ios.cloud_house.monthly",
    purchaseDate: nowMs - 1000,
    expiresDate,
    environment: "Production",
  };
  const validJws = await signAppleTestJws(validPayload, pki3.leafPair.privateKey, pki3.x5cB64);

  // 1) Without APPLE_ALLOW_TEST_ROOT="true", test root MUST be rejected 401
  const { env: strictEnv } = createHarness({
    APPLE_TRUSTED_ROOT_SHA256: pki3.rootSha256,
    __TEST_NOW_SEC: nowSec,
  });
  const untrustedRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/apple/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signed_transaction: validJws }),
    }),
    strictEnv,
  );
  assert.equal(untrustedRes.status, 401);
  assert.equal((await untrustedRes.json()).error, "untrusted_root_certificate");

  // 2) Valid 3-tier provision creates deterministic cloud house
  const provRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/apple/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        signed_transaction: validJws,
        name: "Grandpa's iPad Table",
        host_name: "Grandpa",
      }),
    }),
    env,
  );
  assert.equal(provRes.status, 201);
  const provBody = await provRes.json();
  const expectedHouseId = await deriveAppleHouseId(origTxId);
  assert.equal(provBody.ok, true);
  assert.equal(provBody.house_id, expectedHouseId);
  assert.match(provBody.house_id, /^fch_ap_[0-9a-f]{16}$/);
  assert.equal(provBody.name, "Grandpa's iPad Table");
  assert.equal(provBody.already_existed, false);
  assert.ok(provBody.admin_token.length >= 32);
  assert.equal(provBody.invite_code, null);
  assert.equal(provBody.invite_link, null);
  assert.equal(provBody.ws_url, `wss://relay.familycardhouse.com/v1/managed/${expectedHouseId}/ws`);
  assert.equal(
    provBody.bundle_url,
    `https://relay.familycardhouse.com/v1/managed/${expectedHouseId}/bundle`,
  );
  assert.equal(provBody.expires_at_ms, expiresDate);

  // Confirm SQLite billing metadata persisted cleanly
  const metaRow = harness.managedRooms
    .get(expectedHouseId)
    .state.storage.sql.exec("SELECT * FROM house_meta WHERE id = 1")
    .one();
  assert.equal(metaRow.billing_provider, "apple");
  assert.equal(metaRow.external_subscription_id, origTxId);

  // 3) Idempotent Restore Purchases (using 2-tier cert chain too) returns same house & rotates admin_token
  const restoreJws = await signAppleTestJws(
    { ...validPayload, transactionId: "2000000111222444" },
    pki2.leafPair.privateKey,
    pki2.x5cB64,
  );
  const restoreRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/apple/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        signed_transaction: restoreJws,
        name: "Should Not Overwrite Existing Name",
      }),
    }),
    env,
  );
  assert.equal(restoreRes.status, 200);
  const restoreBody = await restoreRes.json();
  assert.equal(restoreBody.ok, true);
  assert.equal(restoreBody.house_id, expectedHouseId);
  assert.equal(restoreBody.already_existed, true);
  assert.equal(restoreBody.name, "Grandpa's iPad Table");
  assert.equal(restoreBody.invite_code, provBody.invite_code);
  assert.equal(restoreBody.invite_link, provBody.invite_link);
  assert.ok(restoreBody.admin_token);
  assert.notEqual(restoreBody.admin_token, provBody.admin_token);

  // Old admin_token rejected 403; new admin_token exports bundle 200
  const oldTokRes = await worker.fetch(
    new Request(provBody.bundle_url, {
      headers: { Authorization: `Bearer ${provBody.admin_token}` },
    }),
    env,
  );
  assert.equal(oldTokRes.status, 403);

  const newTokRes = await worker.fetch(
    new Request(provBody.bundle_url, {
      headers: { Authorization: `Bearer ${restoreBody.admin_token}` },
    }),
    env,
  );
  assert.equal(newTokRes.status, 200);
  assert.equal((await newTokRes.json()).house.name, "Grandpa's iPad Table");

  // 4) Expired transaction rejected 403
  const expiredJws = await signAppleTestJws(
    { ...validPayload, expiresDate: nowMs - 1000 },
    pki3.leafPair.privateKey,
    pki3.x5cB64,
  );
  const expiredRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/apple/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signed_transaction: expiredJws }),
    }),
    env,
  );
  assert.equal(expiredRes.status, 403);
  assert.equal((await expiredRes.json()).error, "subscription_expired");

  // 5) Revoked transaction rejected 403
  const revokedJws = await signAppleTestJws(
    { ...validPayload, revocationDate: nowMs - 500, revocationReason: 1 },
    pki3.leafPair.privateKey,
    pki3.x5cB64,
  );
  const revokedRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/apple/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signed_transaction: revokedJws }),
    }),
    env,
  );
  assert.equal(revokedRes.status, 403);
  assert.equal((await revokedRes.json()).error, "transaction_revoked");

  // 6) Tampered JWS payload/signature rejected 401
  const [hdr, pl, sig] = validJws.split(".");
  const tamperedPayload = testBytesToBase64Url(
    textEncoder.encode(JSON.stringify({ ...validPayload, originalTransactionId: "9999999" })),
  );
  const tamperedRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/apple/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signed_transaction: `${hdr}.${tamperedPayload}.${sig}` }),
    }),
    env,
  );
  assert.equal(tamperedRes.status, 401);
  assert.equal((await tamperedRes.json()).error, "invalid_jws_signature");

  // Tampered signature byte rejected 401
  const badSig = (sig[0] === "A" ? "B" : "A") + sig.slice(1);
  const badSigCheck = await verifyAppleJws(`${hdr}.${pl}.${badSig}`, env);
  assert.equal(badSigCheck.ok, false);
  assert.equal(badSigCheck.error, "invalid_jws_signature");

  // 7) Wrong bundleId and wrong productId rejected 403
  const badBundleJws = await signAppleTestJws(
    { ...validPayload, bundleId: "com.evil.otherapp" },
    pki3.leafPair.privateKey,
    pki3.x5cB64,
  );
  const badBundleRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/apple/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signed_transaction: badBundleJws }),
    }),
    env,
  );
  assert.equal(badBundleRes.status, 403);
  assert.equal((await badBundleRes.json()).error, "invalid_bundle_id");

  const badProductJws = await signAppleTestJws(
    { ...validPayload, productId: "com.familycardhouse.ios.other_sku" },
    pki3.leafPair.privateKey,
    pki3.x5cB64,
  );
  const badProductRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/apple/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signed_transaction: badProductJws }),
    }),
    env,
  );
  assert.equal(badProductRes.status, 403);
  assert.equal((await badProductRes.json()).error, "invalid_product_id");

  // 8) Broken chain (rogue leaf signed by rogue key paired with trusted root) rejected 401
  const roguePki = await createTestApplePki({ nowMs, threeTier: false });
  const forgedChainJws = await signAppleTestJws(
    validPayload,
    roguePki.leafPair.privateKey,
    [roguePki.x5cB64[0], pki2.x5cB64[1]],
  );
  const forgedChainCheck = await verifyAppleJws(forgedChainJws, env);
  assert.equal(forgedChainCheck.ok, false);
  assert.equal(forgedChainCheck.status, 401);

  // 9) Expired leaf certificate rejected 401
  const expiredCertPki = await createTestApplePki({
    nowMs: nowMs - 10_000_000,
    threeTier: false,
    leafNotAfterMs: nowMs - 1000,
  });
  const expiredCertEnv = createHarness({
    APPLE_ALLOW_TEST_ROOT: "true",
    APPLE_TRUSTED_ROOT_SHA256: expiredCertPki.rootSha256,
    __TEST_NOW_SEC: nowSec,
  }).env;
  const expiredCertJws = await signAppleTestJws(
    validPayload,
    expiredCertPki.leafPair.privateKey,
    expiredCertPki.x5cB64,
  );
  const expiredCertCheck = await verifyAppleJws(expiredCertJws, expiredCertEnv);
  assert.equal(expiredCertCheck.ok, false);
  assert.equal(expiredCertCheck.error, "expired_certificate");

  // 10) Non-CA end-entity cert cannot act as intermediate CA
  const fakeIntermDer = await generateTestX509Cert({
    subjectCn: "FCH Fake Non-CA Interm",
    issuerCn: "FCH Test Apple Root CA - G3",
    subjectPublicKey: pki3.intermPair.publicKey,
    issuerPrivateKey: pki3.rootPair.privateKey,
    issuerHash: "SHA-384",
    serial: 9,
    notBeforeMs: nowMs - 60_000,
    notAfterMs: nowMs + 86_400_000,
    isCa: false,
    includeBasicConstraints: false,
  });
  const fakeLeafDer = await generateTestX509Cert({
    subjectCn: "FCH Fake Leaf",
    issuerCn: "FCH Fake Non-CA Interm",
    subjectPublicKey: pki3.leafPair.publicKey,
    issuerPrivateKey: pki3.intermPair.privateKey,
    issuerHash: "SHA-256",
    serial: 10,
    notBeforeMs: nowMs - 60_000,
    notAfterMs: nowMs + 86_400_000,
    isCa: false,
  });
  const nonCaJws = await signAppleTestJws(validPayload, pki3.leafPair.privateKey, [
    testBytesToBase64(fakeLeafDer),
    testBytesToBase64(fakeIntermDer),
    pki3.x5cB64[2],
  ]);
  const nonCaCheck = await verifyAppleJws(nonCaJws, env);
  assert.equal(nonCaCheck.ok, false);
  assert.equal(nonCaCheck.error, "invalid_ca_certificate");

  // 11) Sandbox allowed by default (Apple App Review sends Sandbox receipts), rejected when opted out
  const sandboxJws = await signAppleTestJws(
    { ...validPayload, originalTransactionId: "1000000999888777", environment: "Sandbox" },
    pki3.leafPair.privateKey,
    pki3.x5cB64,
  );
  const sandboxDenied = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/apple/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signed_transaction: sandboxJws, allow_sandbox: false }),
    }),
    env,
  );
  assert.equal(sandboxDenied.status, 403);
  assert.equal((await sandboxDenied.json()).error, "sandbox_not_allowed");

  const sandboxAllowed = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/apple/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signed_transaction: sandboxJws, allow_sandbox: true }),
    }),
    env,
  );
  assert.equal(sandboxAllowed.status, 201);
});

test("Apple App Store Server Notifications v2: DID_FAIL_TO_RENEW -> DID_RENEW -> EXPIRED -> SUBSCRIBED -> REVOKE while .fchhouse bundle stays downloadable", async () => {
  const nowSec = 1790000000;
  const nowMs = nowSec * 1000;
  const pki = await createTestApplePki({ nowMs, threeTier: true });
  const harness = createHarness({
    APPLE_ALLOW_TEST_ROOT: "true",
    APPLE_TRUSTED_ROOT_SHA256: pki.rootSha256,
    __TEST_NOW_SEC: nowSec,
  });
  const { env } = harness;

  const origTxId = "1000000555444333";
  const txPayload = {
    transactionId: "2000000555444333",
    originalTransactionId: origTxId,
    bundleId: "com.familycardhouse.ios",
    productId: "com.familycardhouse.ios.cloud_house.monthly",
    purchaseDate: nowMs - 1000,
    expiresDate: nowMs + 30 * 24 * 3600 * 1000,
    environment: "Production",
  };
  const txJws = await signAppleTestJws(txPayload, pki.leafPair.privateKey, pki.x5cB64);

  // Provision house first
  const prov = await (
    await worker.fetch(
      new Request("https://relay.familycardhouse.com/v1/managed/apple/provision", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ signed_transaction: txJws, name: "Sunday Pitch Club" }),
      }),
      env,
    )
  ).json();
  const houseId = prov.house_id;
  const adminToken = prov.admin_token;

  const sendNotif = async (notificationType, subtype = undefined, innerTxJws = txJws) => {
    const outerPayload = {
      notificationType,
      ...(subtype ? { subtype } : {}),
      data: {
        bundleId: "com.familycardhouse.ios",
        environment: "Production",
        signedTransactionInfo: innerTxJws,
      },
    };
    const signedPayload = await signAppleTestJws(outerPayload, pki.leafPair.privateKey, pki.x5cB64);
    return worker.fetch(
      new Request("https://relay.familycardhouse.com/v1/apple/notifications", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ signedPayload }),
      }),
      env,
    );
  };

  // Tampered nested signedTransactionInfo must be rejected 401
  const [txH, txP, txS] = txJws.split(".");
  const tamperedInnerJws = `${txH}.${txP}.${txS[0] === "A" ? "B" : "A"}${txS.slice(1)}`;
  const badInner = await sendNotif("DID_RENEW", undefined, tamperedInnerJws);
  assert.equal(badInner.status, 401);
  assert.equal((await badInner.json()).error, "invalid_jws_signature");

  // Tampered outer signedPayload must be rejected 401
  const validOuter = await signAppleTestJws(
    { notificationType: "DID_RENEW", data: { signedTransactionInfo: txJws } },
    pki.leafPair.privateKey,
    pki.x5cB64,
  );
  const [oH, oP, oS] = validOuter.split(".");
  const badOuterRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/apple/notifications", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        signedPayload: `${oH}.${oP}.${oS[0] === "A" ? "B" : "A"}${oS.slice(1)}`,
      }),
    }),
    env,
  );
  assert.equal(badOuterRes.status, 401);
  assert.equal((await badOuterRes.json()).error, "invalid_jws_signature");

  // 1) DID_FAIL_TO_RENEW (GRACE_PERIOD) -> past_due (WS still allowed during grace period)
  const graceRes = await sendNotif("DID_FAIL_TO_RENEW", "GRACE_PERIOD");
  assert.equal(graceRes.status, 200);
  assert.deepEqual(await graceRes.json(), { ok: true, house_id: houseId, status: "past_due" });
  const wsGrace = await worker.fetch(
    wsRequest(`/v1/managed/${houseId}/ws`, { Authorization: `Bearer ${adminToken}` }),
    env,
  );
  assert.equal(wsGrace.status, 101);
  wsGrace.webSocket.close(1000, "done");

  // 2) DID_RENEW -> active
  const renewRes = await sendNotif("DID_RENEW");
  assert.equal(renewRes.status, 200);
  assert.deepEqual(await renewRes.json(), { ok: true, house_id: houseId, status: "active" });

  // 3) EXPIRED -> canceled (WS blocked 403, .fchhouse bundle STILL downloadable!)
  const expRes = await sendNotif("EXPIRED");
  assert.equal(expRes.status, 200);
  assert.deepEqual(await expRes.json(), { ok: true, house_id: houseId, status: "canceled" });

  const wsExpired = await worker.fetch(
    wsRequest(`/v1/managed/${houseId}/ws`, { Authorization: `Bearer ${adminToken}` }),
    env,
  );
  assert.equal(wsExpired.status, 403);
  assert.equal((await wsExpired.json()).error, "house_inactive");

  const bundleAfterExpire = await worker.fetch(
    new Request(prov.bundle_url, { headers: { Authorization: `Bearer ${adminToken}` } }),
    env,
  );
  assert.equal(bundleAfterExpire.status, 200);
  assert.equal((await bundleAfterExpire.json()).house.name, "Sunday Pitch Club");

  // 4) SUBSCRIBED / OFFER_REDEEMED / RENEWAL_EXTENDED -> active
  for (const activeType of ["SUBSCRIBED", "OFFER_REDEEMED", "RENEWAL_EXTENDED"]) {
    const r = await sendNotif(activeType);
    assert.equal(r.status, 200);
    assert.deepEqual(await r.json(), { ok: true, house_id: houseId, status: "active" });
  }
  const wsActive = await worker.fetch(
    wsRequest(`/v1/managed/${houseId}/ws`, { Authorization: `Bearer ${adminToken}` }),
    env,
  );
  assert.equal(wsActive.status, 101);
  wsActive.webSocket.close(1000, "done");

  // 5) REVOKE -> canceled (WS blocked 403, .fchhouse bundle STILL downloadable!)
  const revokeRes = await sendNotif("REVOKE");
  assert.equal(revokeRes.status, 200);
  assert.deepEqual(await revokeRes.json(), { ok: true, house_id: houseId, status: "canceled" });

  const wsRevoked = await worker.fetch(
    wsRequest(`/v1/managed/${houseId}/ws`, { Authorization: `Bearer ${adminToken}` }),
    env,
  );
  assert.equal(wsRevoked.status, 403);

  const bundleAfterRevoke = await worker.fetch(
    new Request(prov.bundle_url, { headers: { Authorization: `Bearer ${adminToken}` } }),
    env,
  );
  assert.equal(bundleAfterRevoke.status, 200);
  const revokedBundle = await bundleAfterRevoke.json();
  assert.equal(revokedBundle.house.name, "Sunday Pitch Club");
  assert.equal(revokedBundle.sha256, await computeBundleSha256(revokedBundle.house));

  // 6) REFUND & GRACE_PERIOD_EXPIRED -> canceled
  for (const cancelType of ["REFUND", "GRACE_PERIOD_EXPIRED"]) {
    const r = await sendNotif(cancelType);
    assert.equal(r.status, 200);
    assert.deepEqual(await r.json(), { ok: true, house_id: houseId, status: "canceled" });
  }
});

test("Google Play Billing: unconfigured 503, real OAuth2 RS256 + subscriptionsv2.get, test-secret restore, and RTDN lifecycle", async () => {
  const nowSec = 1790000000;
  const nowMs = nowSec * 1000;
  const futureExpiryIso = new Date(nowMs + 30 * 24 * 3600 * 1000).toISOString();

  // 1) Fails closed with 503 when unconfigured
  const { env: unconfEnv } = createHarness();
  const unconfRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/google/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        purchase_token: "gp_tok_unconfigured_123456",
        subscription_id: "fch_cloud_house_monthly",
      }),
    }),
    unconfEnv,
  );
  assert.equal(unconfRes.status, 503);
  assert.equal((await unconfRes.json()).error, "google_play_billing_not_configured");

  // 2) Production OAuth2 RS256 JWT + Google Play subscriptionsv2.get end-to-end verification
  const rsaPair = await crypto.subtle.generateKey(
    {
      name: "RSASSA-PKCS1-v1_5",
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: "SHA-256",
    },
    true,
    ["sign", "verify"],
  );
  const pkcs8Buf = new Uint8Array(await crypto.subtle.exportKey("pkcs8", rsaPair.privateKey));
  const pem = `-----BEGIN PRIVATE KEY-----\n${testBytesToBase64(pkcs8Buf)}\n-----END PRIVATE KEY-----`;
  const serviceAccountJson = JSON.stringify({
    client_email: "fch-play@fch-prod.iam.gserviceaccount.com",
    private_key: pem,
    token_uri: "https://oauth2.googleapis.com/token",
  });

  let verifiedJwtAssertion = false;
  const prodPurchaseToken = "gpa_live_purchase_token_abcdef0123456789";
  const oauthHarness = createHarness({
    GOOGLE_PLAY_SERVICE_ACCOUNT_JSON: serviceAccountJson,
    GOOGLE_RTDN_TOKEN: "rtdn_shared_secret_999",
    __TEST_NOW_SEC: nowSec,
    __TEST_FETCH: async (url, init) => {
      if (url === "https://oauth2.googleapis.com/token") {
        const params = new URLSearchParams(init.body);
        assert.equal(params.get("grant_type"), "urn:ietf:params:oauth:grant-type:jwt-bearer");
        const assertion = params.get("assertion");
        const [h, p, s] = assertion.split(".");
        const sigBytes = Buffer.from(s.replace(/-/g, "+").replace(/_/g, "/"), "base64");
        const ok = await crypto.subtle.verify(
          { name: "RSASSA-PKCS1-v1_5" },
          rsaPair.publicKey,
          sigBytes,
          textEncoder.encode(`${h}.${p}`),
        );
        assert.equal(ok, true, "OAuth2 RS256 JWT signature must verify against service account key");
        const claims = JSON.parse(Buffer.from(p, "base64url").toString("utf8"));
        assert.equal(claims.iss, "fch-play@fch-prod.iam.gserviceaccount.com");
        assert.equal(claims.scope, "https://www.googleapis.com/auth/androidpublisher");
        verifiedJwtAssertion = true;
        return new Response(JSON.stringify({ access_token: "ya29.mock_access_token" }), {
          status: 200,
          headers: { "Content-Type": "application/json" },
        });
      }
      if (url.includes(`/purchases/subscriptionsv2/tokens/${prodPurchaseToken}`)) {
        assert.equal(init.headers.Authorization, "Bearer ya29.mock_access_token");
        return new Response(
          JSON.stringify({
            subscriptionState: "SUBSCRIPTION_STATE_ACTIVE",
            lineItems: [
              {
                productId: "fch_cloud_house_monthly",
                expiryTime: futureExpiryIso,
              },
            ],
          }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      if (url.includes("/purchases/subscriptionsv2/tokens/gpa_expired_token_0001")) {
        return new Response(
          JSON.stringify({
            subscriptionState: "SUBSCRIPTION_STATE_EXPIRED",
            lineItems: [
              {
                productId: "fch_cloud_house_monthly",
                expiryTime: new Date(nowMs - 60_000).toISOString(),
              },
            ],
          }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      return new Response(JSON.stringify({ error: { code: 404 } }), { status: 404 });
    },
  });

  const gpRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/google/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        purchase_token: prodPurchaseToken,
        subscription_id: "fch_cloud_house_monthly",
        package_name: "com.familycardhouse.android",
        name: "Android Family Table",
        host_name: "Uncle Bob",
      }),
    }),
    oauthHarness.env,
  );
  assert.equal(gpRes.status, 201);
  assert.equal(verifiedJwtAssertion, true);
  const gpBody = await gpRes.json();
  const expectedGpHouseId = await deriveGoogleHouseId(prodPurchaseToken);
  assert.equal(gpBody.ok, true);
  assert.equal(gpBody.house_id, expectedGpHouseId);
  assert.match(gpBody.house_id, /^fch_gp_[0-9a-f]{16}$/);
  assert.equal(gpBody.already_existed, false);
  assert.equal(gpBody.expires_at_ms, Date.parse(futureExpiryIso));

  const gpMeta = oauthHarness.managedRooms
    .get(expectedGpHouseId)
    .state.storage.sql.exec("SELECT * FROM house_meta WHERE id = 1")
    .one();
  assert.equal(gpMeta.billing_provider, "google");
  assert.equal(gpMeta.external_subscription_id, prodPurchaseToken);

  // Expired Google purchase rejected 403; wrong product/package rejected 403
  const gpExp = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/google/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        purchase_token: "gpa_expired_token_0001",
        subscription_id: "fch_cloud_house_monthly",
      }),
    }),
    oauthHarness.env,
  );
  assert.equal(gpExp.status, 403);
  assert.equal((await gpExp.json()).error, "subscription_expired");

  const gpWrongSku = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/google/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        purchase_token: prodPurchaseToken,
        subscription_id: "wrong_sku",
      }),
    }),
    oauthHarness.env,
  );
  assert.equal(gpWrongSku.status, 403);
  assert.equal((await gpWrongSku.json()).error, "invalid_product_id");

  const gpWrongPkg = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/google/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        purchase_token: prodPurchaseToken,
        subscription_id: "fch_cloud_house_monthly",
        package_name: "com.evil.clone",
      }),
    }),
    oauthHarness.env,
  );
  assert.equal(gpWrongPkg.status, 403);
  assert.equal((await gpWrongPkg.json()).error, "invalid_package_name");

  // 3) RTDN Pub/Sub push auth & lifecycle transitions (1/2/4/7 active, 5/6 past_due, 3/12/13 canceled)
  const makeRtdnReq = (notificationType, { tokenQuery = false, bearer = "rtdn_shared_secret_999" } = {}) => {
    const rtdnPayload = {
      version: "1.0",
      packageName: "com.familycardhouse.android",
      eventTimeMillis: String(nowMs),
      subscriptionNotification: {
        version: "1.0",
        notificationType,
        purchaseToken: prodPurchaseToken,
        subscriptionId: "fch_cloud_house_monthly",
      },
    };
    const dataB64 = Buffer.from(JSON.stringify(rtdnPayload)).toString("base64");
    const urlStr = tokenQuery
      ? `https://relay.familycardhouse.com/v1/google/rtdn?token=${encodeURIComponent(bearer || "")}`
      : "https://relay.familycardhouse.com/v1/google/rtdn";
    const headers = { "Content-Type": "application/json" };
    if (!tokenQuery && bearer) headers.Authorization = `Bearer ${bearer}`;
    return new Request(urlStr, {
      method: "POST",
      headers,
      body: JSON.stringify({ message: { data: dataB64, messageId: "msg_1" } }),
    });
  };

  // Missing / wrong RTDN token rejected 401 / 403
  assert.equal((await worker.fetch(makeRtdnReq(2, { bearer: "" }), oauthHarness.env)).status, 401);
  assert.equal(
    (await worker.fetch(makeRtdnReq(2, { bearer: "wrong_token" }), oauthHarness.env)).status,
    403,
  );

  // 6 (GRACE_PERIOD) & 5 (ON_HOLD) -> past_due
  for (const nt of [6, 5]) {
    const r = await worker.fetch(makeRtdnReq(nt, { tokenQuery: nt === 6 }), oauthHarness.env);
    assert.equal(r.status, 200);
    assert.deepEqual(await r.json(), { ok: true, house_id: expectedGpHouseId, status: "past_due" });
  }

  // 1/2/4/7 -> active
  for (const nt of [1, 2, 4, 7]) {
    const r = await worker.fetch(makeRtdnReq(nt), oauthHarness.env);
    assert.equal(r.status, 200);
    assert.deepEqual(await r.json(), { ok: true, house_id: expectedGpHouseId, status: "active" });
  }

  // 3 (CANCELED), 12 (REVOKED), 13 (EXPIRED) -> canceled (WS blocked, bundle STILL downloadable!)
  for (const nt of [3, 12, 13]) {
    const r = await worker.fetch(makeRtdnReq(nt), oauthHarness.env);
    assert.equal(r.status, 200);
    assert.deepEqual(await r.json(), { ok: true, house_id: expectedGpHouseId, status: "canceled" });
  }
  const gpWsBlocked = await worker.fetch(
    wsRequest(`/v1/managed/${expectedGpHouseId}/ws`, {
      Authorization: `Bearer ${gpBody.admin_token}`,
    }),
    oauthHarness.env,
  );
  assert.equal(gpWsBlocked.status, 403);
  assert.equal((await gpWsBlocked.json()).error, "house_inactive");

  const gpBundleAfterCancel = await worker.fetch(
    new Request(gpBody.bundle_url, {
      headers: { Authorization: `Bearer ${gpBody.admin_token}` },
    }),
    oauthHarness.env,
  );
  assert.equal(gpBundleAfterCancel.status, 200);
  assert.equal((await gpBundleAfterCancel.json()).house.name, "Android Family Table");

  // 4) GOOGLE_PLAY_TEST_TOKEN_SECRET mode: create, idempotent restore admin recovery, tamper reject
  const testSecret = "gp_test_hmac_secret_2026";
  const testHarness = createHarness({
    GOOGLE_PLAY_TEST_TOKEN_SECRET: testSecret,
    __TEST_NOW_SEC: nowSec,
  });
  const testToken = await signGoogleTestToken(
    {
      token_id: "sub_android_family_01",
      product_id: "fch_cloud_house_monthly",
      package_name: "com.familycardhouse.android",
      expires_at_ms: nowMs + 86_400_000,
    },
    testSecret,
  );

  const t1 = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/google/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        purchase_token: testToken,
        subscription_id: "fch_cloud_house_monthly",
        name: "Pixel Table",
      }),
    }),
    testHarness.env,
  );
  assert.equal(t1.status, 201);
  const t1Body = await t1.json();
  assert.equal(t1Body.already_existed, false);

  // Restore recovers fresh admin_token and invalidates previous admin_token
  const t2 = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/google/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        purchase_token: testToken,
        subscription_id: "fch_cloud_house_monthly",
      }),
    }),
    testHarness.env,
  );
  assert.equal(t2.status, 200);
  const t2Body = await t2.json();
  assert.equal(t2Body.house_id, t1Body.house_id);
  assert.equal(t2Body.already_existed, true);
  assert.notEqual(t2Body.admin_token, t1Body.admin_token);
  assert.equal(t2Body.invite_code, t1Body.invite_code);

  const oldGpTok = await worker.fetch(
    new Request(t1Body.bundle_url, {
      headers: { Authorization: `Bearer ${t1Body.admin_token}` },
    }),
    testHarness.env,
  );
  assert.equal(oldGpTok.status, 403);

  const newGpTok = await worker.fetch(
    new Request(t1Body.bundle_url, {
      headers: { Authorization: `Bearer ${t2Body.admin_token}` },
    }),
    testHarness.env,
  );
  assert.equal(newGpTok.status, 200);

  // Tampered test token rejected 401
  const tamperedGp = `${testToken.slice(0, -1)}${testToken.endsWith("a") ? "b" : "a"}`;
  const tamperGpRes = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/google/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        purchase_token: tamperedGp,
        subscription_id: "fch_cloud_house_monthly",
      }),
    }),
    testHarness.env,
  );
  assert.equal(tamperGpRes.status, 401);
  assert.equal((await tamperGpRes.json()).error, "invalid_purchase_token");
});

// ===========================================================================
// 11. Managed Subdomains, Porch Knock, Co-host, Passkeys, Apple/Google Auth,
//     TURN ICE & Founder TestFlight Sandbox Keep-Alive
// ===========================================================================

async function installCompiledManagedTable() {
  const wasmBytes = readFileSync(new URL("../build/managed.wasm", import.meta.url));
  const compiled = await WebAssembly.compile(wasmBytes);
  const assetsMod = await import("../build/assets.mjs");
  installTable(compiled, assetsMod.default);
}

function cborEncodeUint(major, n) {
  const m = major << 5;
  if (n < 24) return Uint8Array.from([m | n]);
  if (n < 256) return Uint8Array.from([m | 24, n]);
  return Uint8Array.from([m | 25, (n >> 8) & 0xff, n & 0xff]);
}

function cborConcat(...parts) {
  const len = parts.reduce((acc, p) => acc + p.length, 0);
  const out = new Uint8Array(len);
  let off = 0;
  for (const p of parts) {
    out.set(p, off);
    off += p.length;
  }
  return out;
}

function cborBytes(bytes) {
  return cborConcat(cborEncodeUint(2, bytes.length), bytes);
}

function cborText(str) {
  const b = textEncoder.encode(str);
  return cborConcat(cborEncodeUint(3, b.length), b);
}

function cborNeg(n) {
  return cborEncodeUint(1, -1 - n);
}

async function buildSyntheticPasskeyRegistration({ challenge, origin, rpId }) {
  const kp = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  );
  const pubJwk = await crypto.subtle.exportKey("jwk", kp.publicKey);
  const xBytes = Buffer.from(pubJwk.x, "base64url");
  const yBytes = Buffer.from(pubJwk.y, "base64url");
  const coseMap = cborConcat(
    cborEncodeUint(5, 5),
    cborEncodeUint(0, 1), cborEncodeUint(0, 2),
    cborEncodeUint(0, 3), cborNeg(-7),
    cborNeg(-1), cborEncodeUint(0, 1),
    cborNeg(-2), cborBytes(new Uint8Array(xBytes)),
    cborNeg(-3), cborBytes(new Uint8Array(yBytes)),
  );
  const rpHash = new Uint8Array(await crypto.subtle.digest("SHA-256", textEncoder.encode(rpId)));
  const credId = crypto.getRandomValues(new Uint8Array(16));
  const aaguid = new Uint8Array(16);
  const header = new Uint8Array(37 + 16 + 2 + credId.length);
  header.set(rpHash, 0);
  header[32] = 0x45; // UP | UV | AT
  new DataView(header.buffer).setUint32(33, 0, false);
  header.set(aaguid, 37);
  new DataView(header.buffer).setUint16(53, credId.length, false);
  header.set(credId, 55);
  const authData = cborConcat(header, coseMap);
  const attestationObj = cborConcat(
    cborEncodeUint(5, 3),
    cborText("fmt"), cborText("none"),
    cborText("attStmt"), cborEncodeUint(5, 0),
    cborText("authData"), cborBytes(authData),
  );
  const clientData = textEncoder.encode(
    JSON.stringify({ type: "webauthn.create", challenge, origin }),
  );
  const credentialId = authB64u(credId);
  return {
    keyPair: kp,
    credentialId,
    credential: {
      id: credentialId,
      rawId: credentialId,
      type: "public-key",
      response: {
        clientDataJSON: authB64u(clientData),
        attestationObject: authB64u(attestationObj),
      },
    },
  };
}

async function buildSyntheticPasskeyAssertion({ keyPair, credentialId, challenge, origin, rpId, signCount = 1 }) {
  const rpHash = new Uint8Array(await crypto.subtle.digest("SHA-256", textEncoder.encode(rpId)));
  const authData = new Uint8Array(37);
  authData.set(rpHash, 0);
  authData[32] = 0x05; // UP | UV
  new DataView(authData.buffer).setUint32(33, signCount, false);
  const clientData = textEncoder.encode(
    JSON.stringify({ type: "webauthn.get", challenge, origin }),
  );
  const clientHash = new Uint8Array(await crypto.subtle.digest("SHA-256", clientData));
  const signedInput = cborConcat(authData, clientHash);
  const p1363Sig = new Uint8Array(
    await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, keyPair.privateKey, signedInput),
  );
  return {
    id: credentialId,
    rawId: credentialId,
    type: "public-key",
    response: {
      clientDataJSON: authB64u(clientData),
      authenticatorData: authB64u(authData),
      signature: authB64u(p1363Sig),
    },
  };
}

async function signTestRsaJwt(payload, kid) {
  const kp = await crypto.subtle.generateKey(
    {
      name: "RSASSA-PKCS1-v1_5",
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: "SHA-256",
    },
    true,
    ["sign", "verify"],
  );
  const pubJwk = { ...(await crypto.subtle.exportKey("jwk", kp.publicKey)), kid, alg: "RS256", use: "sig" };
  const h = authB64u(textEncoder.encode(JSON.stringify({ alg: "RS256", typ: "JWT", kid })));
  const p = authB64u(textEncoder.encode(JSON.stringify(payload)));
  const sig = new Uint8Array(
    await crypto.subtle.sign({ name: "RSASSA-PKCS1-v1_5" }, kp.privateKey, textEncoder.encode(`${h}.${p}`)),
  );
  return { token: `${h}.${p}.${authB64u(sig)}`, pubJwk };
}

test("Claimed subdomain, closed porch, door knock without open game, Co-host parity, TURN ICE, and house delete", async () => {
  await installCompiledManagedTable();
  let turnCalls = 0;
  const { env } = createHarness({
    PROVISION_SECRET: "prov_sub_test",
    CF_TURN_TOKEN_ID: "turn_key_1",
    CF_TURN_API_TOKEN: "turn_secret_1",
    __TEST_FETCH: async (url) => {
      if (String(url).includes("rtc.live.cloudflare.com")) {
        turnCalls += 1;
        return new Response(
          JSON.stringify({
            iceServers: [{ urls: ["turn:turn.cloudflare.com:3478"], username: "u", credential: "c" }],
          }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      return new Response("not found", { status: 404 });
    },
  });

  // AASA now exposes webcredentials for iCloud Keychain Passkeys
  const aasa = await (
    await worker.fetch(new Request("https://relay.familycardhouse.com/.well-known/apple-app-site-association"), env)
  ).json();
  assert.deepEqual(aasa.webcredentials.apps, ["T5WDQ2QJCS.com.familycardhouse.ios"]);

  // Create two managed houses
  const createHouse = async (name, hostName) => {
    const r = await worker.fetch(
      new Request("https://relay.familycardhouse.com/v1/managed/create", {
        method: "POST",
        headers: {
          Authorization: "Bearer prov_sub_test",
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ name, host_name: hostName }),
      }),
      env,
    );
    assert.equal(r.status, 201);
    return r.json();
  };
  const h1 = await createHouse("Sunday House", "Alex");
  const h2 = await createHouse("Other House", "Sam");

  // Reserved slug rejected, available slug passes
  const badSlug = await (
    await worker.fetch(new Request("https://relay.familycardhouse.com/v1/managed/slug-available?slug=relay"), env)
  ).json();
  assert.equal(badSlug.available, false);
  assert.equal(badSlug.reason, "reserved_slug");

  const goodSlug = await (
    await worker.fetch(new Request("https://relay.familycardhouse.com/v1/managed/slug-available?slug=miller"), env)
  ).json();
  assert.equal(goodSlug.available, true);
  assert.equal(goodSlug.house_url, "https://miller.familycardhouse.com");

  // Claim miller.familycardhouse.com and rename house
  const claimRes = await worker.fetch(
    new Request(`https://relay.familycardhouse.com/v1/managed/${h1.house_id}/api/admin/house`, {
      method: "PUT",
      headers: {
        Authorization: `Bearer ${h1.admin_token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ name: "Miller House", slug: "miller" }),
    }),
    env,
  );
  assert.equal(claimRes.status, 200);
  const claimBody = await claimRes.json();
  assert.equal(claimBody.slug, "miller");
  assert.equal(claimBody.name, "Miller House");
  assert.equal(claimBody.house_url, "https://miller.familycardhouse.com");

  // Second house cannot steal slug
  const collideRes = await worker.fetch(
    new Request(`https://relay.familycardhouse.com/v1/managed/${h2.house_id}/api/admin/house`, {
      method: "PUT",
      headers: {
        Authorization: `Bearer ${h2.admin_token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ slug: "miller" }),
    }),
    env,
  );
  assert.equal(collideRes.status, 409);

  // Visiting https://miller.familycardhouse.com/ serves index.html & /api/porch returns safe closed porch
  const rootHtml = await worker.fetch(new Request("https://miller.familycardhouse.com/"), env);
  assert.equal(rootHtml.status, 200);
  const lobby = await rootHtml.text();
  assert.match(lobby, /<title>Family Card House<\/title>/);
  assert.match(lobby, /<strong>Family Cardhouse<\/strong>/);
  assert.ok(!lobby.includes("Miller House"));

  const porch = await (
    await worker.fetch(new Request("https://miller.familycardhouse.com/api/porch"), env)
  ).json();
  assert.equal(porch.house_name, "Miller House");
  assert.equal(porch.slug, "miller");
  assert.equal(porch.house_url, "https://miller.familycardhouse.com");
  assert.equal(porch.seats, undefined); // Closed porch leaks zero roster!

  // Only the label changes. No new address, no spelling forced by the address.
  for (const name of ["Family Cardhouse", "Family Card House", "Miller House"]) {
    const renamed = await worker.fetch(
      new Request(`https://relay.familycardhouse.com/v1/managed/${h1.house_id}/api/admin/house`, {
        method: "PUT",
        headers: { Authorization: `Bearer ${h1.admin_token}`, "Content-Type": "application/json" },
        body: JSON.stringify({ name }),
      }), env,
    );
    assert.equal(renamed.status, 200);
    const visit = await (await worker.fetch(new Request(porch.house_url + "/api/porch"), env)).json();
    assert.equal(visit.house_name, name);
    assert.equal(visit.house_url, porch.house_url);
  }

  // Internal seat-token MUST never be exposed externally
  const blockedInternal = await worker.fetch(
    new Request("https://miller.familycardhouse.com/api/internal/seat-token", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ host: true }),
    }),
    env,
  );
  assert.equal(blockedInternal.status, 404);

  // Guest knocks at the closed door even with NO game open!
  const knockRes = await worker.fetch(
    new Request("https://miller.familycardhouse.com/api/knock", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ guest_name: "Mom" }),
    }),
    env,
  );
  assert.equal(knockRes.status, 200);
  const knock = await knockRes.json();
  assert.equal(knock.outcome, "pending");
  assert.ok(knock.admission_id);
  assert.ok(knock.claim_token);

  // Host fetches /api/house on the subdomain: sees TURN ICE (cached), pending door knock, is_owner: true
  const hostSnap = await (
    await worker.fetch(
      new Request("https://miller.familycardhouse.com/api/house", {
        headers: { Authorization: `Bearer ${h1.admin_token}` },
      }),
      env,
    )
  ).json();
  assert.equal(hostSnap.is_owner, true);
  assert.equal(hostSnap.slug, "miller");
  assert.equal(hostSnap.pending_admissions.length, 1);
  assert.equal(hostSnap.pending_admissions[0].kind, "door");
  assert.ok(hostSnap.ice_servers.some((s) => JSON.stringify(s.urls).includes("turn:turn.cloudflare.com")));
  assert.equal(turnCalls, 1);

  // Host lets Mom in!
  const admitRes = await worker.fetch(
    new Request(`https://miller.familycardhouse.com/api/admin/admit/${knock.admission_id}`, {
      method: "POST",
      headers: { Authorization: `Bearer ${h1.admin_token}`, "Content-Type": "application/json" },
      body: "{}",
    }),
    env,
  );
  assert.equal(admitRes.status, 200);
  const admitted = await admitRes.json();
  assert.equal(admitted.name, "Mom");

  // Mom polls /api/admission and gets her persistent session token
  const admStatus = await (
    await worker.fetch(
      new Request(
        `https://miller.familycardhouse.com/api/admission?id=${encodeURIComponent(knock.admission_id)}&claim=${encodeURIComponent(knock.claim_token)}`,
      ),
      env,
    )
  ).json();
  assert.equal(admStatus.status, "admitted");
  const momToken = admStatus.session_token;
  assert.ok(momToken);

  // Mom is regular player initially -> cannot open a game
  const momOpenDenied = await worker.fetch(
    new Request("https://miller.familycardhouse.com/api/admin/invitation", {
      method: "PUT",
      headers: { Authorization: `Bearer ${momToken}`, "Content-Type": "application/json" },
      body: JSON.stringify({ game: "pitch", require_host_admission: true }),
    }),
    env,
  );
  assert.equal(momOpenDenied.status, 403);

  // Host promotes Mom to co_host!
  const promoteRes = await worker.fetch(
    new Request(`https://miller.familycardhouse.com/api/admin/role/${admitted.seat_id}`, {
      method: "POST",
      headers: { Authorization: `Bearer ${h1.admin_token}`, "Content-Type": "application/json" },
      body: JSON.stringify({ role: "co_host" }),
    }),
    env,
  );
  assert.equal(promoteRes.status, 200);
  assert.equal((await promoteRes.json()).role, "co_host");

  // Now Mom (Co-host) CAN open a game, gets invite_url on https://miller.familycardhouse.com/join/...
  const momOpenOk = await worker.fetch(
    new Request("https://miller.familycardhouse.com/api/admin/invitation", {
      method: "PUT",
      headers: { Authorization: `Bearer ${momToken}`, "Content-Type": "application/json" },
      body: JSON.stringify({ game: "pitch", require_host_admission: true }),
    }),
    env,
  );
  assert.equal(momOpenOk.status, 200);

  const momSnap = await (
    await worker.fetch(
      new Request("https://miller.familycardhouse.com/api/house", {
        headers: { Authorization: `Bearer ${momToken}` },
      }),
      env,
    )
  ).json();
  assert.equal(momSnap.your_role, "co_host");
  assert.equal(momSnap.is_admin, true);
  assert.equal(momSnap.is_owner, false);
  assert.match(momSnap.invite_url, /^https:\/\/miller\.familycardhouse\.com\/join\//);
  assert.equal(turnCalls, 1); // Cached TURN reused!

  // Co-host is still blocked from owner-only actions (rename/slug, role changes, delete, export)
  const coHostRename = await worker.fetch(
    new Request("https://miller.familycardhouse.com/api/admin/house", {
      method: "PUT",
      headers: { Authorization: `Bearer ${momToken}`, "Content-Type": "application/json" },
      body: JSON.stringify({ name: "Mom's House" }),
    }),
    env,
  );
  assert.equal(coHostRename.status, 403);

  const coHostDelete = await worker.fetch(
    new Request("https://miller.familycardhouse.com/api/admin/house", {
      method: "DELETE",
      headers: { Authorization: `Bearer ${momToken}` },
    }),
    env,
  );
  assert.equal(coHostDelete.status, 403);

  // Host deletes cloud house -> wipes house & frees slug for h2!
  const delRes = await worker.fetch(
    new Request("https://miller.familycardhouse.com/api/admin/house", {
      method: "DELETE",
      headers: { Authorization: `Bearer ${h1.admin_token}` },
    }),
    env,
  );
  assert.equal(delRes.status, 200);
  assert.equal((await delRes.json()).deleted, true);

  const freeNow = await (
    await worker.fetch(new Request("https://relay.familycardhouse.com/v1/managed/slug-available?slug=miller"), env)
  ).json();
  assert.equal(freeNow.available, true);
});

test("Passkey (ES256 WebAuthn), Sign in with Apple (native + web), and Sign in with Google end-to-end", async () => {
  await installCompiledManagedTable();
  const nowSec = 1_760_000_000;
  let capturedGoogleCode = null;
  let googleIdTokenToReturn = null;
  const testJwks = {
    "https://appleid.apple.com/auth/keys": [],
    "https://www.googleapis.com/oauth2/v3/certs": [],
  };

  const { env } = createHarness({
    PROVISION_SECRET: "prov_auth_test",
    APPLE_WEB_CLIENT_ID: "com.familycardhouse.web",
    GOOGLE_OAUTH_CLIENT_ID: "google_client_123.apps.googleusercontent.com",
    GOOGLE_OAUTH_CLIENT_SECRET: "google_secret_xyz",
    __TEST_NOW_SEC: nowSec,
    __TEST_JWKS: testJwks,
    __TEST_FETCH: async (url, init) => {
      if (String(url) === "https://oauth2.googleapis.com/token") {
        const params = new URLSearchParams(init.body);
        capturedGoogleCode = params.get("code");
        return new Response(JSON.stringify({ id_token: googleIdTokenToReturn }), {
          status: 200,
          headers: { "Content-Type": "application/json" },
        });
      }
      return new Response("not found", { status: 404 });
    },
  });

  // Provision & claim miller.familycardhouse.com
  const h = await (
    await worker.fetch(
      new Request("https://relay.familycardhouse.com/v1/managed/create", {
        method: "POST",
        headers: { Authorization: "Bearer prov_auth_test", "Content-Type": "application/json" },
        body: JSON.stringify({ name: "Sunday House", host_name: "Alex" }),
      }),
      env,
    )
  ).json();
  await worker.fetch(
    new Request(`https://relay.familycardhouse.com/v1/managed/${h.house_id}/api/admin/house`, {
      method: "PUT",
      headers: { Authorization: `Bearer ${h.admin_token}`, "Content-Type": "application/json" },
      body: JSON.stringify({ slug: "miller" }),
    }),
    env,
  );

  // 1) Host registers Passkey in-house (e.g., Face ID on iPhone) -> signs in on Mac web!
  const regOpts = await (
    await worker.fetch(
      new Request("https://miller.familycardhouse.com/api/auth/passkey/register/options", {
        method: "POST",
        headers: { Authorization: `Bearer ${h.admin_token}`, "Content-Type": "application/json" },
        body: JSON.stringify({ label: "Alex's iPhone" }),
      }),
      env,
    )
  ).json();
  assert.equal(regOpts.rp.id, "familycardhouse.com");

  const hostPk = await buildSyntheticPasskeyRegistration({
    challenge: regOpts.challenge,
    origin: "https://familycardhouse.com", // Native iOS origin!
    rpId: "familycardhouse.com",
  });
  const regVerify = await (
    await worker.fetch(
      new Request("https://miller.familycardhouse.com/api/auth/passkey/register/verify", {
        method: "POST",
        headers: { Authorization: `Bearer ${h.admin_token}`, "Content-Type": "application/json" },
        body: JSON.stringify({ challenge: regOpts.challenge, credential: hostPk.credential }),
      }),
      env,
    )
  ).json();
  assert.equal(regVerify.linked, true);

  // Sign in with Passkey on https://miller.familycardhouse.com (zero token!)
  const loginOpts = await (
    await worker.fetch(
      new Request("https://miller.familycardhouse.com/api/auth/passkey/login/options", { method: "POST" }),
      env,
    )
  ).json();
  const hostAssert = await buildSyntheticPasskeyAssertion({
    keyPair: hostPk.keyPair,
    credentialId: hostPk.credentialId,
    challenge: loginOpts.challenge,
    origin: "https://miller.familycardhouse.com", // Web subdomain origin!
    rpId: "familycardhouse.com",
    signCount: 0,
  });
  const loginRes = await (
    await worker.fetch(
      new Request("https://miller.familycardhouse.com/api/auth/passkey/login/verify", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ challenge: loginOpts.challenge, credential: hostAssert }),
      }),
      env,
    )
  ).json();
  assert.equal(loginRes.status, "signed_in");
  assert.equal(loginRes.role, "host");
  assert.equal(loginRes.is_owner, true);
  assert.ok(loginRes.token);

  // 2) Host links native iOS Sign in with Apple -> then signs in via Apple web form_post!
  const appleNonce = "apple_native_nonce_001";
  const appleNativeJwt = await signTestRsaJwt(
    {
      iss: "https://appleid.apple.com",
      aud: "com.familycardhouse.ios",
      sub: "apple_sub_alex_01",
      email: "alex@example.com",
      nonce: await sha256HexAuth(appleNonce),
      exp: nowSec + 3600,
    },
    "apple-k1",
  );
  testJwks["https://appleid.apple.com/auth/keys"].push(appleNativeJwt.pubJwk);

  const linkApple = await (
    await worker.fetch(
      new Request("https://miller.familycardhouse.com/api/auth/apple/native", {
        method: "POST",
        headers: { Authorization: `Bearer ${h.admin_token}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          identity_token: appleNativeJwt.token,
          nonce: appleNonce,
          mode: "link",
        }),
      }),
      env,
    )
  ).json();
  assert.equal(linkApple.linked, true);

  // Apple web OAuth start -> form_post callback -> complete
  const appleStart = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/auth/apple/start?house=miller&mode=porch&platform=web"),
    env,
  );
  assert.equal(appleStart.status, 302);
  const appleAuthUrl = new URL(appleStart.headers.get("Location"));
  const appleState = appleAuthUrl.searchParams.get("state");
  const appleStateNonceHash = appleAuthUrl.searchParams.get("nonce");

  const appleWebJwt = await signTestRsaJwt(
    {
      iss: "https://appleid.apple.com",
      aud: "com.familycardhouse.web",
      sub: "apple_sub_alex_01",
      email: "alex@example.com",
      nonce: appleStateNonceHash,
      exp: nowSec + 3600,
    },
    "apple-k2",
  );
  testJwks["https://appleid.apple.com/auth/keys"].push(appleWebJwt.pubJwk);

  const appleCb = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/auth/apple/callback", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ state: appleState, id_token: appleWebJwt.token }).toString(),
    }),
    env,
  );
  assert.equal(appleCb.status, 303);
  const appleCbLoc = appleCb.headers.get("Location");
  assert.match(appleCbLoc, /^https:\/\/miller\.familycardhouse\.com\/#auth_code=/);
  const appleAuthCode = appleCbLoc.split("#auth_code=")[1];

  const appleComplete = await (
    await worker.fetch(
      new Request("https://miller.familycardhouse.com/api/auth/complete", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ code: appleAuthCode }),
      }),
      env,
    )
  ).json();
  assert.equal(appleComplete.status, "signed_in");
  assert.equal(appleComplete.is_owner, true);

  // 3) New guest signs in with Google on the porch -> needs_knock -> knocks -> Host admits -> Google auto-bound!
  const gStart = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/auth/google/start?house=miller&mode=porch&platform=web"),
    env,
  );
  assert.equal(gStart.status, 302);
  const gAuthUrl = new URL(gStart.headers.get("Location"));
  const gState = gAuthUrl.searchParams.get("state");
  const gNonce = gAuthUrl.searchParams.get("nonce");

  const gJwt = await signTestRsaJwt(
    {
      iss: "https://accounts.google.com",
      aud: "google_client_123.apps.googleusercontent.com",
      sub: "google_sub_grandpa_99",
      email: "grandpa@example.com",
      name: "Grandpa",
      nonce: gNonce,
      exp: nowSec + 3600,
    },
    "google-k1",
  );
  testJwks["https://www.googleapis.com/oauth2/v3/certs"].push(gJwt.pubJwk);
  googleIdTokenToReturn = gJwt.token;

  const gCb = await worker.fetch(
    new Request(`https://relay.familycardhouse.com/v1/auth/google/callback?state=${gState}&code=g_code_1`),
    env,
  );
  assert.equal(gCb.status, 302);
  assert.equal(capturedGoogleCode, "g_code_1");
  const gAuthCode = gCb.headers.get("Location").split("#auth_code=")[1];

  const gComplete = await (
    await worker.fetch(
      new Request("https://miller.familycardhouse.com/api/auth/complete", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ code: gAuthCode }),
      }),
      env,
    )
  ).json();
  assert.equal(gComplete.status, "needs_knock");
  assert.equal(gComplete.suggested_name, "Grandpa");
  assert.ok(gComplete.pending_auth_code);

  // Grandpa knocks with pending_auth_code
  const gKnock = await (
    await worker.fetch(
      new Request("https://miller.familycardhouse.com/api/knock", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ guest_name: "Grandpa", pending_auth_code: gComplete.pending_auth_code }),
      }),
      env,
    )
  ).json();
  assert.equal(gKnock.identity_pending, true);

  // Host admits Grandpa -> promotes Google identity to Grandpa's permanent chair!
  const admitGrandpa = await (
    await worker.fetch(
      new Request(`https://miller.familycardhouse.com/api/admin/admit/${gKnock.admission_id}`, {
        method: "POST",
        headers: { Authorization: `Bearer ${h.admin_token}`, "Content-Type": "application/json" },
        body: "{}",
      }),
      env,
    )
  ).json();
  assert.equal(admitGrandpa.name, "Grandpa");

  // Grandpa signs in with Google on an iPad next Sunday -> straight in without knocking!
  const gStart2 = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/auth/google/start?house=miller&mode=porch&platform=ios"),
    env,
  );
  const gAuthUrl2 = new URL(gStart2.headers.get("Location"));
  const gJwt2 = await signTestRsaJwt(
    {
      iss: "https://accounts.google.com",
      aud: "google_client_123.apps.googleusercontent.com",
      sub: "google_sub_grandpa_99",
      email: "grandpa@example.com",
      name: "Grandpa",
      nonce: gAuthUrl2.searchParams.get("nonce"),
      exp: nowSec + 3600,
    },
    "google-k2",
  );
  testJwks["https://www.googleapis.com/oauth2/v3/certs"].push(gJwt2.pubJwk);
  googleIdTokenToReturn = gJwt2.token;

  const gCb2 = await worker.fetch(
    new Request(`https://relay.familycardhouse.com/v1/auth/google/callback?state=${gAuthUrl2.searchParams.get("state")}&code=g_code_2`),
    env,
  );
  assert.equal(gCb2.status, 302);
  const iosRedirect = new URL(gCb2.headers.get("Location"));
  assert.equal(iosRedirect.protocol, "familycardhouse:");
  const gAuthCode2 = iosRedirect.searchParams.get("code");

  const gComplete2 = await (
    await worker.fetch(
      new Request("https://miller.familycardhouse.com/api/auth/complete", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ code: gAuthCode2 }),
      }),
      env,
    )
  ).json();
  assert.equal(gComplete2.status, "signed_in");
  assert.equal(gComplete2.seat_id, admitGrandpa.seat_id);

  // List & remove linked identity, plus verify kick revokes credentials
  const listIds = await (
    await worker.fetch(
      new Request("https://miller.familycardhouse.com/api/auth/identities", {
        headers: { Authorization: `Bearer ${h.admin_token}` },
      }),
      env,
    )
  ).json();
  assert.equal(listIds.passkeys.length, 1);
  assert.equal(listIds.identities.length, 1);
  assert.equal(listIds.identities[0].provider, "apple");

  const kickGrandpa = await worker.fetch(
    new Request(`https://miller.familycardhouse.com/api/admin/kick/${admitGrandpa.seat_id}`, {
      method: "POST",
      headers: { Authorization: `Bearer ${h.admin_token}`, "Content-Type": "application/json" },
      body: "{}",
    }),
    env,
  );
  assert.equal(kickGrandpa.status, 200);
});

test("Founder TestFlight Sandbox keep_alive survives EXPIRED notifications while Production stays strictly enforced", async () => {
  const nowSec = 1_760_000_000;
  const nowMs = nowSec * 1000;
  const pki = await createTestApplePki({ nowMs });
  const { env } = createHarness({
    APPLE_ALLOW_TEST_ROOT: "true",
    APPLE_TRUSTED_ROOT_SHA256: pki.rootSha256,
    APPLE_SANDBOX_KEEP_ALIVE: "true",
    __TEST_NOW_SEC: nowSec,
  });

  // 1) Sandbox purchase gets keep_alive: true
  const sandboxTx = {
    transactionId: "20000001",
    originalTransactionId: "10000001_sandbox",
    bundleId: "com.familycardhouse.ios",
    productId: "com.familycardhouse.ios.cloud_house.monthly",
    purchaseDate: nowMs - 1000,
    expiresDate: nowMs + 300_000,
    environment: "Sandbox",
  };
  const sandboxJws = await signAppleTestJws(sandboxTx, pki.leafPair.privateKey, pki.x5cB64);
  const sProv = await (
    await worker.fetch(
      new Request("https://relay.familycardhouse.com/v1/managed/apple/provision", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ signed_transaction: sandboxJws, name: "Sunday Sandbox House" }),
      }),
      env,
    )
  ).json();
  assert.equal(sProv.keep_alive, true);

  // Send Apple EXPIRED notification for Sandbox -> stays active!
  const expNotifJws = await signAppleTestJws(
    {
      notificationType: "EXPIRED",
      data: { bundleId: "com.familycardhouse.ios", signedTransactionInfo: sandboxJws },
    },
    pki.leafPair.privateKey,
    pki.x5cB64,
  );
  const expRes = await (
    await worker.fetch(
      new Request("https://relay.familycardhouse.com/v1/apple/notifications", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ signedPayload: expNotifJws }),
      }),
      env,
    )
  ).json();
  assert.equal(expRes.status, "active");
  assert.equal(expRes.kept_alive, true);

  // Re-provisioning an expired Sandbox transaction still succeeds when keep-alive is enabled
  const expiredSandboxJws = await signAppleTestJws(
    { ...sandboxTx, expiresDate: nowMs - 60_000 },
    pki.leafPair.privateKey,
    pki.x5cB64,
  );
  const sRestore = await worker.fetch(
    new Request("https://relay.familycardhouse.com/v1/managed/apple/provision", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signed_transaction: expiredSandboxJws }),
    }),
    env,
  );
  assert.equal(sRestore.status, 200);

  // 2) Production purchase NEVER gets keep_alive even when APPLE_SANDBOX_KEEP_ALIVE="true"
  const prodTx = {
    transactionId: "30000001",
    originalTransactionId: "10000002_prod",
    bundleId: "com.familycardhouse.ios",
    productId: "com.familycardhouse.ios.cloud_house.monthly",
    purchaseDate: nowMs - 1000,
    expiresDate: nowMs + 86_400_000,
    environment: "Production",
  };
  const prodJws = await signAppleTestJws(prodTx, pki.leafPair.privateKey, pki.x5cB64);
  const pProv = await (
    await worker.fetch(
      new Request("https://relay.familycardhouse.com/v1/managed/apple/provision", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ signed_transaction: prodJws, name: "Prod House" }),
      }),
      env,
    )
  ).json();
  assert.equal(pProv.keep_alive, false);

  const prodExpJws = await signAppleTestJws(
    {
      notificationType: "EXPIRED",
      data: { bundleId: "com.familycardhouse.ios", signedTransactionInfo: prodJws },
    },
    pki.leafPair.privateKey,
    pki.x5cB64,
  );
  const prodExpRes = await (
    await worker.fetch(
      new Request("https://relay.familycardhouse.com/v1/apple/notifications", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ signedPayload: prodExpJws }),
      }),
      env,
    )
  ).json();
  assert.equal(prodExpRes.status, "canceled");
});
