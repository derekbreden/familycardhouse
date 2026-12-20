import test from "node:test";
import assert from "node:assert/strict";
import { DatabaseSync } from "node:sqlite";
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
  assert.ok(created.invite_link.includes(created.invite_code));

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

test("ManagedHouseRoom: create via Stripe session entitlement + ping/game_action broadcast + host disconnect kicks all clients", async () => {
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
  const ws2 = (
    await worker.fetch(
      wsRequest(`/v1/managed/${created.house_id}/ws?invite=${created.invite_code}&name=Pat`),
      env,
    )
  ).webSocket;

  // Ping -> Pong directly to sender
  ws1.send(JSON.stringify({ type: "ping", ts: 12345 }));
  assert.deepEqual(JSON.parse(ws1.messages.at(-1)), { type: "pong", ts: 12345 });

  // game_action broadcasts to other connected members
  ws1.send(JSON.stringify({ type: "game_action", action: { play: "AS" } }));
  const atWs2 = JSON.parse(ws2.messages.at(-1));
  assert.equal(atWs2.type, "game_action");
  assert.deepEqual(atWs2.action, { play: "AS" });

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

test("Wildcard house subdomain routes doorway cleanly without external pricing links, plus /status and /ws", async () => {
  const { env } = createHarness();
  const subHost = "fch-0123456789abcdef01234567.familycardhouse.com";

  // Offline doorway and status
  const statusOffline = await worker.fetch(new Request(`https://${subHost}/status`), env);
  assert.equal(statusOffline.status, 200);
  assert.deepEqual(await statusOffline.json(), { online: false });

  const doorOffline = await worker.fetch(new Request(`https://${subHost}/join/sunday01`), env);
  assert.equal(doorOffline.status, 200);
  const offlineHtml = await doorOffline.text();
  assert.ok(offlineHtml.includes("Host laptop is currently offline"));
  assert.ok(offlineHtml.includes(subHost));
  assert.equal(offlineHtml.includes("https://familycardhouse.com/"), false);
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
  assert.ok((await doorOnline.text()).includes("House is open right now"));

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

  const startRes = await worker.fetch(
    new Request(`https://${subHost}/api/game/start`, {
      method: "POST",
      headers: { Authorization: "Bearer tok_may_1", "Content-Type": "application/json" },
      body: JSON.stringify({ game: "pitch" }),
    }),
    env,
  );
  assert.equal(startRes.status, 200);
  assert.equal((await startRes.json()).view.version, 1);

  const actRes = await worker.fetch(
    new Request(`https://${subHost}/api/game/action`, {
      method: "POST",
      headers: { Authorization: "Bearer tok_may_1", "Content-Type": "application/json" },
      body: JSON.stringify({ action: { bid: 4 } }),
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
