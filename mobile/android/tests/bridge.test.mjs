import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import {
  BRIDGE_VERSION,
  CLOUD_HOUSE_PRODUCT_ID,
  DEFAULT_PERSONAL_PREFS,
  InviteLinkError,
  MAX_PLAYER_NAME_LENGTH,
  createMemoryStorageAdapter,
  installFchAndroidBridge,
  isAllowedNavigationURL,
  isSameHouseOrigin,
  loadSavedHouses,
  loadPersonalPrefs,
  normalizePersonalPrefs,
  parseInviteLink,
  playerNameFontSize,
  recordHouseVisit,
  savedHouseURL,
  savePersonalPrefs,
} from "../dist/index.js";

test("Settings start around the table and normalize only the supported equipment preferences", async () => {
  const storage = createMemoryStorageAdapter();
  const initial = await loadPersonalPrefs(storage);
  assert.deepEqual(initial, DEFAULT_PERSONAL_PREFS);
  assert.equal(initial.video_layout, "around_table");
  assert.equal(initial.appearance, "system");

  const saved = await savePersonalPrefs(storage, {
    displayName: "  Table Guest \n",
    handedness: "left",
    appearance: "dark",
    cardSort: "suit_then_rank",
    indexSize: "extra_large",
    highContrast: true,
    videoLayout: "side_dock",
    autoJoinAudio: true,
    autoJoinCamera: false,
    preferLowBandwidth: true,
  });

  assert.equal(saved.display_name, "Table Guest");
  assert.equal(saved.handedness, "left");
  assert.equal(saved.appearance, "dark");
  assert.equal("card_sort" in saved, false);
  assert.equal(saved.index_size, "extra_large");
  assert.equal(saved.high_contrast, true);
  assert.equal(saved.video_layout, "side_dock");
  assert.equal(saved.auto_join_audio, true);
  assert.equal(saved.auto_join_camera, false);
  assert.equal(saved.prefer_low_bandwidth, true);

  const reloaded = await loadPersonalPrefs(storage);
  assert.deepEqual(reloaded, saved);

  // Untrusted enum values fall back safely to defaults.
  const sanitized = normalizePersonalPrefs({
    handedness: "ambidextrous",
    appearance: "invalid",
    index_size: "huge",
    video_layout: "vr",
    high_contrast: "yes",
  });
  assert.deepEqual(sanitized, DEFAULT_PERSONAL_PREFS);

  // Hard rendered-width player name limit and 2-tier scale stay aligned with Web/iOS/Rust.
  assert.equal(MAX_PLAYER_NAME_LENGTH, 24);
  const clamped = normalizePersonalPrefs({ display_name: "  Grandma Margaret Rose  " });
  assert.equal(clamped.display_name, "Grandma M");
  assert.equal(normalizePersonalPrefs({ display_name: "Christopher" }).display_name, "Christopher");
  assert.equal(normalizePersonalPrefs({ display_name: "Bredenstein" }).display_name, "Bredenstein");
  assert.equal(normalizePersonalPrefs({ display_name: "WWWWWWWW" }).display_name, "WWWWWW");
  assert.equal(normalizePersonalPrefs({ display_name: "iiiiiiiiiiii" }).display_name, "iiiiiiiiiiii");
  assert.equal(playerNameFontSize("May"), 16);
  assert.equal(playerNameFontSize("Grandpa"), 16);
  assert.equal(playerNameFontSize("Uncle Bill"), 16);
  assert.equal(playerNameFontSize("Uncle Bob"), 12);
  assert.equal(playerNameFontSize("GRANDPA"), 12);
  assert.equal(playerNameFontSize("Christopher"), 12);
  assert.equal(playerNameFontSize("Bredenstein"), 12);
  assert.equal(playerNameFontSize("iiiiiiiiiiii"), 16);
  assert.equal(playerNameFontSize("WWWWWW"), 12);
});

test("parseInviteLink accepts App Links, direct HTTPS IP:port, LAN/loopback, and custom scheme", () => {
  const appLink = parseInviteLink("https://familycardhouse.com/join/sunday_pitch_1#seat=south");
  assert.equal(appLink.sourceKind, "app_link");
  assert.equal(appLink.origin.displayString, "https://familycardhouse.com");
  assert.equal(appLink.inviteCode, "sunday_pitch_1");
  assert.equal(appLink.seatFragment, "seat=south");
  assert.equal(appLink.destinationURL, "https://familycardhouse.com/join/sunday_pitch_1#seat=south");

  const subpath = parseInviteLink("https://familycardhouse.com/h/fch_sunday/join/abc12345");
  assert.equal(subpath.housePath, "/h/fch_sunday");
  assert.equal(subpath.inviteCode, "abc12345");

  const direct = parseInviteLink("https://203.0.113.42:8443/join/direct_9988");
  assert.equal(direct.sourceKind, "direct_https");
  assert.equal(direct.origin.displayString, "https://203.0.113.42:8443");
  assert.equal(direct.inviteCode, "direct_9988");

  const lan = parseInviteLink("http://192.168.1.25:43100/join/lan_code_1");
  assert.equal(lan.sourceKind, "local_network_http");
  assert.equal(lan.origin.isLocalNetwork, true);

  const emulatorLoopback = parseInviteLink("http://10.0.2.2:49000/join/emu_code_1");
  assert.equal(emulatorLoopback.sourceKind, "loopback_http");
  assert.equal(emulatorLoopback.origin.isLoopback, true);

  const custom = parseInviteLink("familycardhouse://join?code=sunday_77#seat=west");
  assert.equal(custom.sourceKind, "custom_scheme");
  assert.equal(custom.origin.displayString, "https://familycardhouse.com");
  assert.equal(custom.inviteCode, "sunday_77");
  assert.equal(custom.seatFragment, "seat=west");

  const customWithHost = parseInviteLink(
    "familycardhouse://join?host=https://198.51.100.12:8443&code=table_42",
  );
  assert.equal(customWithHost.origin.displayString, "https://198.51.100.12:8443");
  assert.equal(customWithHost.inviteCode, "table_42");
});

test("parseInviteLink rejects untrusted schemes, plain public HTTP, credentials, and bad codes", () => {
  assert.throws(
    () => parseInviteLink("javascript:alert(1)"),
    (err) => err instanceof InviteLinkError && err.code === "UNTRUSTED_SCHEME",
  );
  assert.throws(
    () => parseInviteLink("file:///etc/passwd"),
    (err) => err instanceof InviteLinkError && err.code === "UNTRUSTED_SCHEME",
  );
  assert.throws(
    () => parseInviteLink("http://familycardhouse.com/join/abcd1234"),
    (err) => err instanceof InviteLinkError && err.code === "INSECURE_PUBLIC_HTTP",
  );
  assert.throws(
    () => parseInviteLink("http://0.0.0.0:8080/join/abcd1234"),
    (err) => err instanceof InviteLinkError && err.code === "INSECURE_PUBLIC_HTTP",
  );
  assert.throws(
    () => parseInviteLink("https://user:pass@familycardhouse.com/join/abcd1234"),
    (err) => err instanceof InviteLinkError && err.code === "EMBEDDED_CREDENTIALS",
  );
  assert.throws(
    () => parseInviteLink("https://familycardhouse.com/join/ab"),
    (err) => err instanceof InviteLinkError && err.code === "INVALID_INVITE_CODE",
  );
  assert.throws(
    () => parseInviteLink("https://familycardhouse.com/no-join-here"),
    (err) => err instanceof InviteLinkError && err.code === "MISSING_INVITE_CODE",
  );
  assert.throws(
    () => parseInviteLink("familycardhouse://join?host=http://evil.example.com&code=abcd1234"),
    (err) => err instanceof InviteLinkError && err.code === "INSECURE_PUBLIC_HTTP",
  );
});

test("a private seat opens the right house without putting its credential in saved tables", async () => {
  const store = createMemoryStorageAdapter();
  const token = "ab".repeat(16);
  const url = "http://192.168.1.10:43941/#seat=" + token;
  const seat = parseInviteLink(url);
  assert.equal(seat.destinationURL, url);
  const saved = await recordHouseVisit(store, seat);
  assert.equal(saved.seatFragment, null);
  assert.equal(saved.lastInviteCode, null);
  assert.ok(!JSON.stringify(saved).includes(token));
  assert.throws(() => parseInviteLink("http://192.168.1.10:43941/#seat=short"), InviteLinkError);
  assert.throws(() => parseInviteLink("http://example.org/#seat=" + token), InviteLinkError);
});

test("a relay invitation keeps the house address separate from the invitation code", async () => {
  const link = "https://relay.example.org/join/house_10?invite=keep_this";
  const invite = parseInviteLink(link);
  assert.equal(invite.inviteCode, "keep_this");
  assert.equal(invite.destinationURL, link);
  const saved = await recordHouseVisit(createMemoryStorageAdapter(), invite);
  assert.equal(saved.relayHouseID, "house_10");
  assert.equal(saved.lastInviteCode, "keep_this");
  assert.equal(savedHouseURL(saved), "https://relay.example.org/join/house_10#return=keep_this");
});

test("a new spelling leaves one saved table at the same address", async () => {
  const storage = createMemoryStorageAdapter();
  const invite = parseInviteLink("https://familycardhouse.com/h/sunday/join/code_1111");
  for (const name of ["Family Card House", "Family Cardhouse", "Family Card House"]) {
    const saved = await recordHouseVisit(storage, invite, { name });
    assert.equal(saved.name, name);
    const houses = await loadSavedHouses(storage);
    assert.equal(houses.length, 1);
    assert.equal(houses[0].id, saved.id);
    assert.equal(houses[0].name, name);
  }
});

test("origin confinement checks exact scheme, host, and port", () => {
  const invite = parseInviteLink("https://familycardhouse.com/join/sunday_1234");
  assert.equal(isSameHouseOrigin("https://familycardhouse.com/table/pitch", invite.origin), true);
  assert.equal(isSameHouseOrigin("https://familycardhouse.com:443/table/pitch", invite.origin), true);
  assert.equal(isAllowedNavigationURL("about:blank", invite.origin), true);

  assert.equal(isSameHouseOrigin("https://evil.example.com/table/pitch", invite.origin), false);
  assert.equal(isSameHouseOrigin("https://familycardhouse.com:8443/table/pitch", invite.origin), false);
  assert.equal(isSameHouseOrigin("http://familycardhouse.com/table/pitch", invite.origin), false);
  assert.equal(isAllowedNavigationURL("file:///tmp/index.html", invite.origin), false);
});

test("installFchAndroidBridge injects window.__FCH_NATIVE_PREFS__, handles App Links, and persists houses", async () => {
  const storage = createMemoryStorageAdapter();
  const attrs = new Map();
  const events = [];
  const navigated = [];
  const invalidLinks = [];
  let appUrlHandler = null;

  const fakeWindow = {
    matchMedia: () => ({ matches: true }),
    location: {
      href: "https://app.familycardhouse.local/",
      hash: "",
      assign(url) {
        this.href = url;
      },
    },
    document: {
      documentElement: {
        setAttribute(name, value) {
          attrs.set(name, value);
        },
      },
    },
    dispatchEvent(event) {
      events.push(event);
      return true;
    },
  };

  const bridge = await installFchAndroidBridge(fakeWindow, {
    storage,
    appVersion: "0.3.6",
    now: () => new Date("2026-12-19T18:00:00.000Z"),
    app: {
      async addListener(_name, fn) {
        appUrlHandler = fn;
        return { async remove() {} };
      },
    },
    onNavigateToHouse(invite, bookmark) {
      navigated.push({ invite, bookmark });
    },
    onInvalidDeepLink(rawUrl, error) {
      invalidLinks.push({ rawUrl, error });
    },
  });

  assert.equal(fakeWindow.fchNative, bridge);
  assert.equal(bridge.platform, "android");
  assert.equal(bridge.bridgeVersion, BRIDGE_VERSION);
  assert.equal(attrs.get("data-native-shell"), "android");
  assert.equal(attrs.get("data-theme"), "dark");
  assert.equal(attrs.get("data-appearance"), "system");
  assert.equal(fakeWindow.__FCH_NATIVE_PREFS__.index_size, "large");

  const info = await bridge.getPlatformInfo();
  assert.equal(info.pictureInPictureSupported, true);

  // Updating personal prefs immediately syncs `window.__FCH_NATIVE_PREFS__` and attributes.
  await bridge.savePersonalPrefs({
    handedness: "left",
    high_contrast: true,
    appearance: "light",
    index_size: "extra_large",
  });
  assert.equal(fakeWindow.__FCH_NATIVE_PREFS__.handedness, "left");
  assert.equal(attrs.get("data-handedness"), "left");
  assert.equal(attrs.get("data-contrast"), "true");
  assert.equal(attrs.get("data-theme"), "light");
  assert.equal(attrs.get("data-index-size"), "extra_large");
  assert.ok(events.length >= 2);
  assert.deepEqual(await bridge.resetPersonalPrefs(), DEFAULT_PERSONAL_PREFS);
  assert.equal(attrs.get("data-theme"), "dark");
  assert.equal(attrs.get("data-contrast"), "false");

  // App Link deep-link event routes directly to the player's seat and saves the house bookmark.
  assert.ok(appUrlHandler);
  appUrlHandler({ url: "https://familycardhouse.com/join/sunday_pitch_1#seat=north" });
  await new Promise((resolve) => setTimeout(resolve, 10));

  assert.equal(navigated.length, 1);
  assert.equal(
    navigated[0].invite.destinationURL,
    "https://familycardhouse.com/join/sunday_pitch_1#seat=north",
  );
  const houses = await bridge.listSavedHouses();
  assert.equal(houses.length, 1);
  assert.equal(houses[0].seatFragment, "seat=north");

  // Untrusted deep link is rejected cleanly.
  appUrlHandler({ url: "javascript:alert(1)" });
  await new Promise((resolve) => setTimeout(resolve, 10));
  assert.equal(invalidLinks.length, 1);

  await bridge.dispose();
});

test("bundled web/index.html matches the 4-path cold launch and Google Play review standards", async () => {
  const storage = createMemoryStorageAdapter();
  const demoInvite = parseInviteLink("https://demo.familycardhouse.com/join/demo");
  assert.equal(demoInvite.sourceKind, "app_link");
  assert.equal(demoInvite.origin.displayString, "https://demo.familycardhouse.com");
  assert.equal(demoInvite.inviteCode, "demo");

  const bookmark = await recordHouseVisit(storage, demoInvite);
  assert.equal(bookmark.name, "Live Demo House");

  const html = readFileSync(new URL("../web/index.html", import.meta.url), "utf8");
  assert.match(html, /alt="Family Card House"/);
  assert.match(html, /class="join-eyebrow">Family Cardhouse</);
  assert.match(html, /id="settings"[^>]*>Settings/);
  assert.match(html, /id="house-rules"[^>]*>House Rules/);
  const table = readFileSync(new URL("../web/solo/index.html", import.meta.url), "utf8");
  assert.ok(table.includes('src="../native.js"'));
  assert.ok(table.includes('href="../index.html#solo"'));
  assert.ok(!table.includes('href="../index.html"'));
  assert.ok(WebAssembly.validate(readFileSync(new URL("../web/solo/solo.wasm", import.meta.url))));

  const hostsSvg = readFileSync(new URL("../web/generated/hosts.svg", import.meta.url), "utf8");
  assert.ok(hostsSvg.includes('id="laptop"'));
  assert.ok(hostsSvg.includes('id="laptop-felt"'));
  assert.ok(hostsSvg.includes('id="cloud"'));
  assert.ok(hostsSvg.includes('id="guests"'));

  // 4-path cold launch copy & structural parity
  assert.ok(html.includes("All 6 games · Free offline"));
  assert.ok(html.includes("One host opens it · Everyone else plays free"));
  const words = (markup) => markup?.replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim();
  const laptop = html.match(/<div class="host-local">[\s\S]*?<\/div>/)?.[0];
  const cloud = html.match(/<button[^>]*id="open-cloud"[^>]*>[\s\S]*?<\/button>/)?.[0];
  assert.equal(words(laptop), "At your house Mac or Windows Laptop is the server Keep it awake");
  assert.equal(words(cloud), "Always-on house $20 / month Play even when your laptop is closed");
  assert.doesNotMatch(cloud, /\bdisabled\b/);
  assert.ok(html.includes("Already invited?"));
  assert.ok(html.includes("Join a table"));
  assert.ok(html.includes("Cancel anytime in Google Play Subscriptions"));
  assert.ok(html.includes("Subscribe · $20 / month"));
  assert.ok(html.includes("Guests still play free"));
  assert.ok(html.includes(CLOUD_HOUSE_PRODUCT_ID));

  // Fixed legal URLs matching familycardhouse.com & iOS CloudSubscriptionManager
  assert.ok(html.includes('href="https://familycardhouse.com/terms.html"'));
  assert.ok(html.includes('href="https://familycardhouse.com/-/privacy"'));
  assert.equal(html.includes('href="https://familycardhouse.com/terms"'), false);
  assert.equal(html.includes('href="https://familycardhouse.com/privacy"'), false);

  // Offline Solo picker marks solo mode for shelf.mjs without disabling solo/table.css
  assert.ok(html.includes('id="solo-style"'));
  assert.match(html, /<link rel="stylesheet" href="solo\/table\.css">/);

  // No external demo button dependency for Play Store review
  assert.equal(html.includes("Try Live Demo Table"), false);
  assert.equal(html.includes("demo.familycardhouse.com"), false);

  for (const game of ["Pitch", "Rolling Green Shuffle", "Nerts", "Cribbage", "Bridge", "Tiles"]) {
    assert.ok(html.includes(game), `expected offline web/index.html to mention ${game}`);
  }
  // Zero external web checkout links or disallowed wording inside the Android companion bundle
  for (const forbidden of [
    "stripe",
    "checkout",
    "self-hosted",
    "chips",
  ]) {
    assert.equal(
      html.toLowerCase().includes(forbidden),
      false,
      `unexpected forbidden term "${forbidden}" in web/index.html`,
    );
  }
});

test("subscribeCloudHouse handles unavailable preview, cancellation, and Google Play provisioning", async () => {
  const storage = createMemoryStorageAdapter();
  const baseWindow = {
    matchMedia: () => ({ matches: true }),
    document: { documentElement: { setAttribute() {} } },
  };

  // Plain browser preview / pre-SKU build returns honest unavailable status without throwing.
  const previewBridge = await installFchAndroidBridge({ ...baseWindow }, { storage });
  const unavailable = await previewBridge.subscribeCloudHouse();
  assert.equal(unavailable.status, "unavailable");
  assert.match(unavailable.message, /Google Play/i);

  // User cancels in Google Play Billing sheet.
  const cancelBridge = await installFchAndroidBridge(
    { ...baseWindow },
    {
      storage,
      billing: {
        async purchaseSubscription() {
          return { cancelled: true };
        },
      },
    },
  );
  const cancelled = await cancelBridge.subscribeCloudHouse();
  assert.equal(cancelled.status, "cancelled");

  // Successful Play Billing token posts to /v1/managed/google/provision and bookmarks the new house.
  const calls = [];
  const managedId = "fch_gp_9922334455667788";
  const house = "https://relay.familycardhouse.com/v1/managed/" + managedId;
  const owner = "a7".repeat(24);
  const navigations = [];
  const response = {
    house_id: managedId,
    admin_token: owner,
    invite_link: null,
    name: "Sunday Table",
  };
  const liveBridge = await installFchAndroidBridge(
    { ...baseWindow },
    {
      storage,
      now: () => new Date("2026-12-20T22:00:00.000Z"),
      onNavigateToHouse: (invite) => navigations.push(invite.destinationURL),
      billing: {
        async purchaseSubscription({ productId }) {
          assert.equal(productId, CLOUD_HOUSE_PRODUCT_ID);
          return {
            purchaseToken: "play_tok_abc123",
            orderId: "GPA.1234-5678-9012-34567",
            packageName: "com.familycardhouse.android",
            productId,
          };
        },
      },
      async fetchImpl(url, init) {
        calls.push({ url, init });
        return new Response(
          JSON.stringify(response),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      },
    },
  );

  const provisioned = await liveBridge.subscribeCloudHouse();
  assert.equal(provisioned.status, "provisioned");
  assert.equal(provisioned.houseId, managedId);
  assert.deepEqual(navigations, [house + "/#admin=" + owner]);
  assert.ok(!JSON.stringify(provisioned).includes(owner));
  assert.equal(calls.length, 1);
  assert.match(String(calls[0].url), /\/v1\/managed\/google\/provision$/);
  const payload = JSON.parse(String(calls[0].init.body));
  assert.equal(payload.subscription_id, CLOUD_HOUSE_PRODUCT_ID);
  assert.equal(payload.purchase_token, "play_tok_abc123");
  assert.equal(payload.package_name, "com.familycardhouse.android");

  const saved = await liveBridge.listSavedHouses();
  assert.equal(saved.length, 1);
  assert.equal(saved[0].name, "Sunday Table");
  assert.equal(savedHouseURL(saved[0]), house + "/");
  assert.ok(!JSON.stringify(saved).includes(owner));

  // A purchase restore during play gets a fresh owner token, even if
  // this Android device opened an earlier game as a guest.
  const guest = await recordHouseVisit(storage, parseInviteLink(house + "/join/past_game"));
  assert.equal(savedHouseURL(guest), house + "/#return=past_game");
  response.invite_link = house + "/join/current_game";
  response.admin_token = "b1".repeat(24);
  assert.equal((await liveBridge.subscribeCloudHouse()).status, "provisioned");
  assert.equal(navigations.at(-1), house + "/#admin=" + response.admin_token);
  const [restored] = await liveBridge.listSavedHouses();
  assert.equal(savedHouseURL(restored), house + "/");
  assert.ok(!JSON.stringify(restored).includes(response.admin_token));

  response.admin_token = null;
  assert.equal((await liveBridge.subscribeCloudHouse()).status, "error");
  assert.equal(navigations.length, 2);
});

test("managed invitations and private returns keep houses on the same server separate", async () => {
  const storage = createMemoryStorageAdapter();
  const host = "https://house.example.org/v1/managed/";
  const prefix = "a1".repeat(16);
  const ticket = "c3".repeat(16);
  const url = host + prefix + "/#seat=" + ticket;
  const seat = parseInviteLink(url);
  assert.equal(seat.destinationURL, url);
  const first = await recordHouseVisit(storage, seat);
  const second = await recordHouseVisit(storage, parseInviteLink(host + "b2".repeat(16) + "/join/example"));
  assert.notEqual(first.id, second.id);
  assert.equal(first.housePath, "/v1/managed/" + prefix);
  assert.ok(!JSON.stringify(first).includes(ticket));
  assert.throws(() => parseInviteLink(host + "short/#seat=" + ticket), InviteLinkError);
});

test("native.js hardware Back returns to Solo picker when #menu is disabled after a failed load", async () => {
  const savedGlobals = {
    window: globalThis.window,
    document: globalThis.document,
    location: globalThis.location,
    localStorage: globalThis.localStorage,
    sessionStorage: globalThis.sessionStorage,
  };

  async function runNativeCase({ menuDisabled, hasMenu, hash, tableBackHandled = false }) {
    let backHandler = null;
    const replaced = [];
    let navBackClicks = 0;
    let minimized = 0;
    const navBack = { click() { navBackClicks += 1; } };
    const menuEl = hasMenu ? { disabled: menuDisabled } : null;
    const mem = new Map();
    const sess = new Map();

    const loc = {
      href: "https://app.familycardhouse.local/" + (hasMenu ? "solo/index.html" : "index.html") + hash,
      hash,
      assign(url) { this.href = url; },
      replace(url) { replaced.push(url); this.href = url; },
    };
    const doc = {
      documentElement: { setAttribute() {} },
      getElementById(id) {
        if (id === "menu") return menuEl;
        if (id === "nav-back") return navBack;
        return null;
      },
    };
    const win = {
      Capacitor: {
        Plugins: {
          App: {
            addListener(name, fn) {
              if (name === "backButton") backHandler = fn;
              return Promise.resolve({ remove: async () => {} });
            },
            minimizeApp() { minimized += 1; },
            getLaunchUrl: async () => ({}),
          },
        },
      },
      matchMedia: () => ({ matches: false }),
      location: loc,
      document: doc,
      dispatchEvent: () => true,
      fchTableBack: () => tableBackHandled,
    };

    globalThis.window = win;
    globalThis.document = doc;
    globalThis.location = loc;
    globalThis.localStorage = {
      getItem: (k) => (mem.has(k) ? mem.get(k) : null),
      setItem: (k, v) => { mem.set(k, String(v)); },
      removeItem: (k) => { mem.delete(k); },
    };
    globalThis.sessionStorage = {
      getItem: (k) => (sess.has(k) ? sess.get(k) : null),
      setItem: (k, v) => { sess.set(k, String(v)); },
    };

    const suffix = `${hasMenu}-${menuDisabled}-${hash}-${tableBackHandled}-${Math.random()}`;
    await import(new URL(`../web/native.js?case=${suffix}`, import.meta.url).href);
    await win.fchNativeReady;
    assert.ok(backHandler, "expected backButton listener to register");
    backHandler();
    return { replaced, navBackClicks, minimized };
  }

  try {
    const failedWasm = await runNativeCase({ hasMenu: true, menuDisabled: true, hash: "" });
    assert.deepEqual(failedWasm.replaced, ["../index.html#solo"]);
    assert.equal(failedWasm.minimized, 0);

    const activeSolo = await runNativeCase({ hasMenu: true, menuDisabled: false, hash: "" });
    assert.deepEqual(activeSolo.replaced, []);
    assert.equal(activeSolo.minimized, 0);

    const subView = await runNativeCase({ hasMenu: false, menuDisabled: false, hash: "#solo" });
    assert.equal(subView.navBackClicks, 1);
    assert.equal(subView.minimized, 0);

    const homeView = await runNativeCase({ hasMenu: false, menuDisabled: false, hash: "" });
    assert.equal(homeView.navBackClicks, 0);
    assert.equal(homeView.minimized, 1);
  } finally {
    for (const [k, v] of Object.entries(savedGlobals)) {
      if (v === undefined) delete globalThis[k];
      else globalThis[k] = v;
    }
  }
});

test("Android shell config, manifest, styling, and MainActivity enforce security and UX guards", () => {
  const mainActivity = readFileSync(
    new URL("../android/app/src/main/java/com/familycardhouse/android/MainActivity.java", import.meta.url),
    "utf8",
  );
  assert.ok(mainActivity.includes("new BridgeWebChromeClient(bridge)"));
  assert.equal(mainActivity.includes("new WebChromeClient()"), false);
  assert.ok(mainActivity.includes("extends BridgeWebViewClient"));
  assert.equal(mainActivity.includes("public void onStart()"), false);
  assert.ok(mainActivity.includes("origin.getHost()"));
  assert.ok(mainActivity.includes("fch-relay.derekbreden.workers.dev"));
  assert.ok(mainActivity.includes("liveCallActive"));
  assert.ok(mainActivity.includes("Leave the call?"));

  const manifest = readFileSync(
    new URL("../android/app/src/main/AndroidManifest.xml", import.meta.url),
    "utf8",
  );
  assert.ok(manifest.includes('android:pathPrefix="/v1/managed/"'));

  const capConfig = readFileSync(new URL("../capacitor.config.ts", import.meta.url), "utf8");
  assert.ok(capConfig.includes('"fch-relay.derekbreden.workers.dev"'));
  assert.ok(capConfig.includes('"FamilyCardHouseAndroid/0.3.6"'));

  const netSec = readFileSync(
    new URL("../android/app/src/main/res/xml/network_security_config.xml", import.meta.url),
    "utf8",
  );
  assert.ok(netSec.includes('cleartextTrafficPermitted="false"'));
  assert.ok(netSec.includes("familycardhouse.com"));

  const css = readFileSync(new URL("../web/companion.css", import.meta.url), "utf8");
  assert.ok(css.includes(':root[data-theme="dark"] .view-join'));
  assert.ok(css.includes(':root:not([data-theme="light"]) .view-join'));

  const invitesJs = readFileSync(new URL("../web/invites.js", import.meta.url), "utf8");
  assert.ok(invitesJs.includes("dispatchEvent(new Event('hashchange'))"));
});
