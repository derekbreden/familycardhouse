import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import {
  BRIDGE_VERSION,
  DEFAULT_PERSONAL_PREFS,
  InviteLinkError,
  createMemoryStorageAdapter,
  installFchAndroidBridge,
  isAllowedNavigationURL,
  isSameHouseOrigin,
  loadPersonalPrefs,
  normalizePersonalPrefs,
  parseInviteLink,
  recordHouseVisit,
  savePersonalPrefs,
} from "../dist/index.js";

test("My Deck starts around the table and normalizes only the supported equipment settings", async () => {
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
    appVersion: "0.2.0",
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

test("demo.familycardhouse.com invite parses cleanly and bundled web/index.html meets companion review standards", async () => {
  const storage = createMemoryStorageAdapter();
  const demoInvite = parseInviteLink("https://demo.familycardhouse.com/join/demo");
  assert.equal(demoInvite.sourceKind, "app_link");
  assert.equal(demoInvite.origin.displayString, "https://demo.familycardhouse.com");
  assert.equal(demoInvite.inviteCode, "demo");

  const bookmark = await recordHouseVisit(storage, demoInvite);
  assert.equal(bookmark.name, "Live Demo House");

  const html = readFileSync(new URL("../web/index.html", import.meta.url), "utf8");
  assert.match(html, /id="my-deck"[^>]*>My Deck/);
  assert.match(html, /id="house-rules"[^>]*>House Rules/);
  const table = readFileSync(new URL("../web/solo/index.html", import.meta.url), "utf8");
  assert.ok(table.includes('src="../native.js"'));
  assert.ok(table.includes('href="../index.html#solo"'));
  assert.ok(!table.includes('href="../index.html"'));
  assert.ok(WebAssembly.validate(readFileSync(new URL("../web/solo/solo.wasm", import.meta.url))));
  assert.ok(html.includes("https://demo.familycardhouse.com/join/demo"));
  assert.ok(html.includes("Try Live Demo Table"));
  for (const game of ["Pitch", "Rolling Green Shuffle", "Nerts", "Cribbage", "Bridge", "Tiles"]) {
    assert.ok(html.includes(game), `expected offline web/index.html to mention ${game}`);
  }
  // Zero external pricing/checkout links or disallowed wording inside the Android companion bundle
  for (const forbidden of [
    "stripe",
    "checkout",
    "$20",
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
