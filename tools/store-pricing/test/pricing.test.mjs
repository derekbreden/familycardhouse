import test from "node:test";
import assert from "node:assert/strict";
import crypto from "node:crypto";
import {
  DEFAULT_POLICY_PATH,
  loadPolicy,
  createAppleJwt,
  computeAppleDiff,
  buildGoogleRegionalConfigs,
  buildScreenshotsLocaleMatrix,
} from "../cli.mjs";

test("policy.json loads cleanly with flat $20 USD base, grandfathering enabled, and CHN/RUS/BLR holds", () => {
  const policy = loadPolicy(DEFAULT_POLICY_PATH);
  assert.equal(policy.product.base_territory, "USA");
  assert.equal(policy.product.base_monthly_price, "20.00");
  assert.equal(policy.product.preserve_current_price_for_existing_subscribers, true);
  assert.equal(policy.availability_holds.CHN.available, false);
  assert.equal(policy.availability_holds.RUS.available, false);
  assert.equal(policy.availability_holds.BLR.available, false);
  assert.equal(policy.product.apple.product_id, "com.familycardhouse.ios.cloud_house.monthly");
  assert.equal(policy.product.google.product_id, "fch_cloud_house_monthly");
});

test("createAppleJwt emits RFC 7515 ES256 JWT verifiable with P-256 public key", () => {
  const { privateKey, publicKey } = crypto.generateKeyPairSync("ec", { namedCurve: "prime256v1" });
  const pem = privateKey.export({ type: "pkcs8", format: "pem" }).toString();
  const token = createAppleJwt({
    issuerId: "00000000-0000-0000-0000-000000000001",
    keyId: "TESTKEY123",
    privateKeyPem: pem,
    nowSec: 1_766_268_000,
    ttlSec: 900,
  });
  const parts = token.split(".");
  assert.equal(parts.length, 3);
  const header = JSON.parse(Buffer.from(parts[0], "base64url").toString("utf8"));
  const payload = JSON.parse(Buffer.from(parts[1], "base64url").toString("utf8"));
  assert.equal(header.alg, "ES256");
  assert.equal(header.kid, "TESTKEY123");
  assert.equal(payload.aud, "appstoreconnect-v1");
  assert.equal(payload.exp - payload.iat, 900);

  const sig = Buffer.from(parts[2], "base64url");
  assert.equal(sig.length, 64);
  const ok = crypto.verify(
    "sha256",
    Buffer.from(`${parts[0]}.${parts[1]}`),
    { key: publicKey, dsaEncoding: "ieee-p1363" },
    sig,
  );
  assert.equal(ok, true);
});

test("computeAppleDiff flags held territories, drifted FX/VAT prices, and manual overrides with preserveCurrentPrice", () => {
  const policy = loadPolicy(DEFAULT_POLICY_PATH);
  policy.price_overrides = {
    DEU: { customer_price: "20.00", apple_price_point_id: "pp_deu_20" },
  };
  const diff = computeAppleDiff({
    policy,
    allTerritories: ["USA", "GBR", "DEU", "JPN", "CHN"],
    currentAvailableTerritories: new Set(["USA", "GBR", "DEU", "JPN", "CHN"]),
    equalizedByTerritory: {
      USA: { pricePointId: "pp_usa_20", currency: "USD", customerPrice: "20.00", proceeds: "14.00", proceedsYear2: "17.00" },
      GBR: { pricePointId: "pp_gbr_20", currency: "GBP", customerPrice: "20.00", proceeds: "11.67", proceedsYear2: "14.17" },
      DEU: { pricePointId: "pp_deu_22", currency: "EUR", customerPrice: "22.00", proceeds: "12.94", proceedsYear2: "15.71" },
      JPN: { pricePointId: "pp_jpn_3000", currency: "JPY", customerPrice: "3000.00", proceeds: "1909.00", proceedsYear2: "2318.00" },
      CHN: { pricePointId: "pp_chn_148", currency: "CNY", customerPrice: "148.00" },
    },
    currentPricesByTerritory: {
      USA: { customerPrice: "20.00", currency: "USD" },
      GBR: { customerPrice: "20.00", currency: "GBP" },
      DEU: { customerPrice: "22.00", currency: "EUR" },
      JPN: { customerPrice: "2800.00", currency: "JPY" },
      CHN: { customerPrice: "148.00", currency: "CNY" },
    },
  });

  // CHN should be flagged to disable due to availability_holds
  assert.equal(diff.availabilityChanges.length, 1);
  assert.equal(diff.availabilityChanges[0].territory, "CHN");
  assert.equal(diff.availabilityChanges[0].desiredAvailable, false);

  // DEU (override 22 -> 20) and JPN (Apple equalization drift 2800 -> 3000) flagged with grandfathering
  assert.equal(diff.priceChanges.length, 2);
  const deu = diff.priceChanges.find((c) => c.territory === "DEU");
  const jpn = diff.priceChanges.find((c) => c.territory === "JPN");
  assert.equal(deu.desiredPrice, "20.00");
  assert.equal(deu.source, "policy_override");
  assert.equal(deu.preserveCurrentPrice, true);
  assert.equal(jpn.desiredPrice, "3000.00");
  assert.equal(jpn.source, "apple_equalized");
  assert.equal(jpn.preserveCurrentPrice, true);

  // USA and GBR unchanged
  assert.equal(diff.unchangedCount, 2);
});

test("buildGoogleRegionalConfigs disables held regions and applies explicit overrides cleanly", () => {
  const policy = loadPolicy(DEFAULT_POLICY_PATH);
  policy.price_overrides = {
    GBR: { customer_price: "19.00" },
  };
  const configs = buildGoogleRegionalConfigs({
    policy,
    convertedByRegion: {
      US: { currencyCode: "USD", units: "20", nanos: 0 },
      GB: { currencyCode: "GBP", units: "20", nanos: 0 },
      CN: { currencyCode: "CNY", units: "148", nanos: 0 },
      RU: { currencyCode: "RUB", units: "1790", nanos: 0 },
    },
  });
  const byCode = Object.fromEntries(configs.map((c) => [c.regionCode, c]));
  assert.equal(byCode.US.newSubscriberAvailability, true);
  assert.equal(byCode.CN.newSubscriberAvailability, false);
  assert.equal(byCode.RU.newSubscriberAvailability, false);
  assert.equal(byCode.GB.price.units, "19");
  assert.equal(byCode.GB.price.nanos, 0);
});

test("buildScreenshotsLocaleMatrix resolves live store currency and keeps global fallback price-free", () => {
  const policy = loadPolicy(DEFAULT_POLICY_PATH);
  const rows = buildScreenshotsLocaleMatrix(policy, {
    GBR: { formattedMonthly: "£20 / month" },
    DEU: { formattedMonthly: "€22 / month" },
  });
  const gb = rows.find((r) => r.locale === "en-GB");
  const de = rows.find((r) => r.locale === "de-DE");
  const globalRow = rows.find((r) => r.locale === "global-fallback");
  assert.equal(gb.price_label, "£20 / month");
  assert.equal(gb.source, "live_store_api");
  assert.equal(de.price_label, "€22 / month");
  assert.equal(globalRow.show_price, false);
  assert.equal(globalRow.price_label, null);
  assert.equal(globalRow.source, "omitted_price_free");
});
