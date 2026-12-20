#!/usr/bin/env node
/**
 * Repeatable International Pricing & Store Compliance CLI for Family Card House.
 *
 * Zero third-party dependencies (Node 22 built-in crypto + fetch).
 * Dry-run / read-only by default (`audit`, `plan`, `check-compliance`, `screenshots-plan`).
 * Mutations require explicit `apply --confirm`.
 *
 * Credentials are read strictly from environment / local private key path (never committed):
 *   Apple App Store Connect API:
 *     ASC_ISSUER_ID          (UUID from Users and Access -> Integrations -> App Store Connect API)
 *     ASC_KEY_ID             (10-char Key ID, e.g. 9F3Z5BJBXL)
 *     ASC_PRIVATE_KEY_PATH   (defaults to ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8)
 *     ASC_PRIVATE_KEY_PEM    (optional raw PEM string instead of file path, e.g. via lockbox)
 *     ASC_APP_ID             (optional override; defaults to policy.json)
 *     ASC_SUBSCRIPTION_ID    (optional override; defaults to policy.json)
 *
 *   Google Play Developer API v3 (optional until Google Payments merchant + service account ready):
 *     GOOGLE_PLAY_SERVICE_ACCOUNT_JSON   (raw JSON or file path via GOOGLE_PLAY_SERVICE_ACCOUNT_PATH)
 */

import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
export const DEFAULT_POLICY_PATH = path.join(__dirname, "policy.json");

export function loadPolicy(policyPath = DEFAULT_POLICY_PATH) {
  const raw = fs.readFileSync(policyPath, "utf8");
  const policy = JSON.parse(raw);
  if (!policy?.product?.base_territory || !policy?.product?.base_monthly_price) {
    throw new Error(`Invalid policy.json at ${policyPath}: missing product.base_territory or base_monthly_price`);
  }
  return policy;
}

export function base64UrlEncode(input) {
  const buf = Buffer.isBuffer(input) ? input : Buffer.from(input);
  return buf.toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

/**
 * Create a short-lived ES256 JWT for Apple App Store Connect API v1.
 * Node's `ieee-p1363` dsaEncoding outputs the exact 64-byte raw (r||s) signature required by RFC 7515.
 */
export function createAppleJwt({ issuerId, keyId, privateKeyPem, nowSec = Math.floor(Date.now() / 1000), ttlSec = 900 }) {
  if (!issuerId || !keyId || !privateKeyPem) {
    throw new Error("Missing ASC_ISSUER_ID, ASC_KEY_ID, or Apple .p8 private key PEM");
  }
  const header = { alg: "ES256", kid: keyId, typ: "JWT" };
  const payload = {
    iss: issuerId,
    iat: nowSec,
    exp: nowSec + ttlSec,
    aud: "appstoreconnect-v1",
  };
  const signingInput = `${base64UrlEncode(JSON.stringify(header))}.${base64UrlEncode(JSON.stringify(payload))}`;
  const sig = crypto.sign("sha256", Buffer.from(signingInput), {
    key: privateKeyPem,
    dsaEncoding: "ieee-p1363",
  });
  return `${signingInput}.${base64UrlEncode(sig)}`;
}

export function resolveAppleCredentials(env = process.env) {
  const issuerId = env.ASC_ISSUER_ID?.trim();
  const keyId = env.ASC_KEY_ID?.trim();
  let privateKeyPem = env.ASC_PRIVATE_KEY_PEM?.trim() || "";
  let keyPath = env.ASC_PRIVATE_KEY_PATH?.trim() || "";
  if (!privateKeyPem && !keyPath && keyId) {
    keyPath = path.join(os.homedir(), ".appstoreconnect", "private_keys", `AuthKey_${keyId}.p8`);
  }
  if (!privateKeyPem && keyPath && fs.existsSync(keyPath)) {
    privateKeyPem = fs.readFileSync(keyPath, "utf8");
  }
  return { issuerId, keyId, keyPath, privateKeyPem };
}

export function createGoogleServiceAccountJwt({ clientEmail, privateKey, scope = "https://www.googleapis.com/auth/androidpublisher", nowSec = Math.floor(Date.now() / 1000) }) {
  const header = { alg: "RS256", typ: "JWT" };
  const payload = {
    iss: clientEmail,
    scope,
    aud: "https://oauth2.googleapis.com/token",
    iat: nowSec,
    exp: nowSec + 3600,
  };
  const signingInput = `${base64UrlEncode(JSON.stringify(header))}.${base64UrlEncode(JSON.stringify(payload))}`;
  const sig = crypto.sign("RSA-SHA256", Buffer.from(signingInput), privateKey);
  return `${signingInput}.${base64UrlEncode(sig)}`;
}

async function ascFetch(urlOrPath, token, options = {}) {
  const url = urlOrPath.startsWith("http")
    ? urlOrPath
    : `https://api.appstoreconnect.apple.com${urlOrPath}`;
  const res = await fetch(url, {
    ...options,
    headers: {
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
      ...(options.headers || {}),
    },
  });
  const text = await res.text();
  let body = null;
  try {
    body = text ? JSON.parse(text) : null;
  } catch {
    body = { raw: text };
  }
  if (!res.ok) {
    const detail = body?.errors?.map((e) => `${e.code}: ${e.detail || e.title}`).join("; ") || text.slice(0, 300);
    throw new Error(`ASC API ${res.status} on ${url}: ${detail}`);
  }
  return body;
}

async function ascFetchAll(initialPath, token) {
  const data = [];
  const included = [];
  let next = initialPath;
  let pages = 0;
  while (next && pages < 30) {
    const page = await ascFetch(next, token);
    if (Array.isArray(page?.data)) data.push(...page.data);
    if (Array.isArray(page?.included)) included.push(...page.included);
    next = page?.links?.next || null;
    pages += 1;
  }
  return { data, included };
}

export function normalizeMoney(value) {
  const num = Number(value);
  if (!Number.isFinite(num)) return String(value ?? "");
  return num.toFixed(2);
}

/**
 * Build a deterministic territory diff comparing:
 *   - Apple's live equalized price points from base_territory/base_monthly_price
 *   - Policy availability_holds (e.g. CHN, RUS, BLR) & price_overrides
 *   - Current live App Store Connect prices & availability
 */
export function computeAppleDiff({ policy, equalizedByTerritory, currentPricesByTerritory, currentAvailableTerritories, allTerritories }) {
  const holds = policy.availability_holds || {};
  const overrides = policy.price_overrides || {};
  const preserveCurrentPrice = policy.product.preserve_current_price_for_existing_subscribers !== false;

  const availabilityChanges = [];
  const priceChanges = [];
  const unchanged = [];
  const missingEqualization = [];

  const territoryList = Array.from(new Set([
    ...allTerritories,
    ...Object.keys(equalizedByTerritory),
    ...Object.keys(holds),
    ...Object.keys(overrides),
  ])).sort();

  for (const code of territoryList) {
    const desiredAvailable = holds[code]?.available === false ? false : true;
    const isCurrentlyAvailable = currentAvailableTerritories.has(code);

    if (desiredAvailable !== isCurrentlyAvailable) {
      availabilityChanges.push({
        territory: code,
        currentAvailable: isCurrentlyAvailable,
        desiredAvailable,
        reason: holds[code]?.reason || "Enabled by global default policy",
      });
    }

    if (!desiredAvailable) continue;

    const eq = equalizedByTerritory[code];
    const override = overrides[code];
    const cur = currentPricesByTerritory[code] || null;

    if (!eq && !override) {
      missingEqualization.push(code);
      continue;
    }

    const desiredPrice = override?.customer_price
      ? normalizeMoney(override.customer_price)
      : normalizeMoney(eq.customerPrice);
    const currency = eq?.currency || cur?.currency || "";
    const currentPrice = cur ? normalizeMoney(cur.customerPrice) : null;

    if (currentPrice !== desiredPrice) {
      priceChanges.push({
        territory: code,
        currency,
        currentPrice,
        desiredPrice,
        desiredPricePointId: override?.apple_price_point_id || eq?.pricePointId || null,
        proceeds: eq?.proceeds || null,
        proceedsYear2: eq?.proceedsYear2 || null,
        preserveCurrentPrice,
        source: override?.customer_price ? "policy_override" : "apple_equalized",
      });
    } else {
      unchanged.push({
        territory: code,
        currency,
        customerPrice: currentPrice,
        proceeds: cur?.proceeds || eq?.proceeds || null,
        proceedsYear2: cur?.proceedsYear2 || eq?.proceedsYear2 || null,
      });
    }
  }

  return {
    baseTerritory: policy.product.base_territory,
    baseMonthlyPrice: policy.product.base_monthly_price,
    preserveCurrentPrice,
    totalTerritoriesEvaluated: territoryList.length,
    desiredAvailableCount: territoryList.filter((c) => holds[c]?.available !== false).length,
    currentAvailableCount: currentAvailableTerritories.size,
    availabilityChanges,
    priceChanges,
    unchangedCount: unchanged.length,
    missingEqualization,
    unchangedSample: unchanged.filter((u) => ["USA", "CAN", "GBR", "DEU", "FRA", "JPN", "KOR", "AUS", "IND", "BRA", "MEX", "CHE"].includes(u.territory)),
  };
}

/**
 * Build Google Play Android Publisher v3 `monetization.subscriptions` regionalConfigs payload
 * from a region-price map (`{ US: { currencyCode, units, nanos }, ... }`) + policy holds/overrides.
 */
export function buildGoogleRegionalConfigs({ policy, convertedByRegion }) {
  const holds = policy.availability_holds || {};
  const overrides = policy.price_overrides || {};
  // ISO-3 -> ISO-2 map for held territories
  const iso3To2 = { CHN: "CN", RUS: "RU", BLR: "BY", VNM: "VN", KOR: "KR", JPN: "JP", IND: "IN", GBR: "GB", DEU: "DE", FRA: "FR", USA: "US", CAN: "CA", AUS: "AU", BRA: "BR", MEX: "MX" };
  const heldIso2 = new Set(
    Object.entries(holds)
      .filter(([, cfg]) => cfg.available === false)
      .map(([iso3]) => iso3To2[iso3])
      .filter(Boolean),
  );

  const regionalConfigs = [];
  for (const [regionCode, price] of Object.entries(convertedByRegion).sort(([a], [b]) => a.localeCompare(b))) {
    const newSubscriberAvailability = !heldIso2.has(regionCode);
    const matchingIso3 = Object.entries(iso3To2).find(([, v]) => v === regionCode)?.[0];
    const override = matchingIso3 ? overrides[matchingIso3] : null;

    let finalPrice = price;
    if (override?.customer_price) {
      const [whole, frac = "00"] = normalizeMoney(override.customer_price).split(".");
      finalPrice = {
        currencyCode: price.currencyCode,
        units: String(Number(whole)),
        nanos: Number(frac.padEnd(9, "0")),
      };
    }

    regionalConfigs.push({
      regionCode,
      newSubscriberAvailability,
      price: finalPrice,
    });
  }
  return regionalConfigs;
}

export function buildScreenshotsLocaleMatrix(policy, livePricesByTerritory = {}) {
  const cfg = policy.strategy?.screenshot_pricing_policy || {};
  const rows = [];
  for (const [locale, rule] of Object.entries(cfg)) {
    if (locale === "default_non_us_mode" || typeof rule !== "object" || !rule) continue;
    const live = livePricesByTerritory[rule.territory];
    let priceLabel = null;
    if (rule.show_price) {
      if (live?.formattedMonthly) {
        priceLabel = live.formattedMonthly;
      } else {
        priceLabel = rule.fallback_label;
      }
    }
    rows.push({
      locale,
      territory: rule.territory,
      show_price: Boolean(rule.show_price),
      price_label: priceLabel,
      source: live?.formattedMonthly ? "live_store_api" : rule.show_price ? "policy_fallback" : "omitted_price_free",
    });
  }
  return rows;
}

function formatCurrencyMonthly(amountStr, currency) {
  const num = Number(amountStr);
  if (!Number.isFinite(num)) return `${amountStr} / month`;
  const zeroDec = ["JPY", "KRW", "VND", "CLP", "HUF", "IDR", "TWD"].includes(currency);
  try {
    const formatted = new Intl.NumberFormat("en-US", {
      style: "currency",
      currency,
      minimumFractionDigits: zeroDec || Number.isInteger(num) ? 0 : 2,
      maximumFractionDigits: zeroDec ? 0 : 2,
    }).format(num);
    return `${formatted} / month`;
  } catch {
    return `${currency} ${amountStr} / month`;
  }
}

async function fetchAppleLiveState(policy, env = process.env) {
  const creds = resolveAppleCredentials(env);
  const token = createAppleJwt(creds);
  const subscriptionId = env.ASC_SUBSCRIPTION_ID || policy.product.apple.default_subscription_id;
  const baseTerritory = policy.product.base_territory;
  const basePriceTarget = normalizeMoney(policy.product.base_monthly_price);

  // 1. Fetch subscription metadata
  const subResp = await ascFetch(`/v1/subscriptions/${subscriptionId}`, token);

  // 2. Fetch current availability (two-step paginated fetch — Apple caps included availableTerritories at 50)
  let currentAvailableTerritories = new Set();
  try {
    const availResp = await ascFetch(`/v1/subscriptions/${subscriptionId}/subscriptionAvailability`, token);
    const availId = availResp?.data?.id;
    if (availId) {
      const availTerrs = await ascFetchAll(`/v1/subscriptionAvailabilities/${availId}/availableTerritories?limit=200`, token);
      currentAvailableTerritories = new Set(availTerrs.data.map((t) => t.id));
    }
  } catch (err) {
    // Availability may not be set yet on a brand-new subscription
    console.error(`[warn] Could not fetch subscriptionAvailability: ${err.message}`);
  }

  // 3. Fetch all App Store territories
  const territoriesResp = await ascFetchAll(`/v1/territories?limit=200`, token);
  const territoryCurrency = {};
  const allTerritories = [];
  for (const t of territoriesResp.data) {
    allTerritories.push(t.id);
    territoryCurrency[t.id] = t.attributes?.currency || "";
  }

  // 4. Fetch current live prices on the subscription
  const curPricesResp = await ascFetchAll(
    `/v1/subscriptions/${subscriptionId}/prices?include=subscriptionPricePoint,territory&limit=200`,
    token,
  );
  const ppById = new Map();
  for (const inc of curPricesResp.included) {
    if (inc.type === "subscriptionPricePoints") ppById.set(inc.id, inc);
  }
  const currentPricesByTerritory = {};
  for (const item of curPricesResp.data) {
    // Only consider active/current prices (startDate null or <= today)
    const startDate = item.attributes?.startDate;
    const terrId = item.relationships?.territory?.data?.id;
    const ppId = item.relationships?.subscriptionPricePoint?.data?.id;
    const pp = ppById.get(ppId);
    if (!terrId || !pp) continue;
    if (!currentPricesByTerritory[terrId] || !startDate) {
      currentPricesByTerritory[terrId] = {
        priceId: item.id,
        pricePointId: pp.id,
        territory: terrId,
        currency: territoryCurrency[terrId] || "",
        customerPrice: pp.attributes?.customerPrice,
        proceeds: pp.attributes?.proceeds,
        proceedsYear2: pp.attributes?.proceedsYear2,
        formattedMonthly: formatCurrencyMonthly(pp.attributes?.customerPrice, territoryCurrency[terrId] || "USD"),
      };
    }
  }

  // 5. Find Apple's exact base territory price point (e.g. USA $20.00)
  const basePointsResp = await ascFetchAll(
    `/v1/subscriptions/${subscriptionId}/pricePoints?filter[territory]=${baseTerritory}&limit=200`,
    token,
  );
  const basePoint = basePointsResp.data.find((p) => normalizeMoney(p.attributes?.customerPrice) === basePriceTarget);
  if (!basePoint) {
    throw new Error(`Could not find Apple pricePoint ${basePriceTarget} in ${baseTerritory} (checked ${basePointsResp.data.length} price points)`);
  }

  // 6. Fetch Apple's LIVE 175-territory equalizations for that exact base price point
  const eqResp = await ascFetchAll(
    `/v1/subscriptionPricePoints/${basePoint.id}/equalizations?include=territory&limit=200`,
    token,
  );
  const equalizedByTerritory = {
    [baseTerritory]: {
      pricePointId: basePoint.id,
      territory: baseTerritory,
      currency: territoryCurrency[baseTerritory] || "USD",
      customerPrice: basePoint.attributes?.customerPrice,
      proceeds: basePoint.attributes?.proceeds,
      proceedsYear2: basePoint.attributes?.proceedsYear2,
      formattedMonthly: formatCurrencyMonthly(basePoint.attributes?.customerPrice, territoryCurrency[baseTerritory] || "USD"),
    },
  };
  for (const eq of eqResp.data) {
    const terrId = eq.relationships?.territory?.data?.id;
    if (!terrId) continue;
    const currency = territoryCurrency[terrId] || "";
    equalizedByTerritory[terrId] = {
      pricePointId: eq.id,
      territory: terrId,
      currency,
      customerPrice: eq.attributes?.customerPrice,
      proceeds: eq.attributes?.proceeds,
      proceedsYear2: eq.attributes?.proceedsYear2,
      formattedMonthly: formatCurrencyMonthly(eq.attributes?.customerPrice, currency),
    };
  }

  return {
    token,
    subscriptionId,
    subscription: {
      id: subResp.data?.id,
      name: subResp.data?.attributes?.name,
      productId: subResp.data?.attributes?.productId,
      state: subResp.data?.attributes?.state,
      subscriptionPeriod: subResp.data?.attributes?.subscriptionPeriod,
    },
    allTerritories,
    territoryCurrency,
    currentAvailableTerritories,
    currentPricesByTerritory,
    basePointId: basePoint.id,
    equalizedByTerritory,
  };
}

async function applyAppleChanges(policy, liveState, diff) {
  const { token, subscriptionId, allTerritories } = liveState;
  const results = { availabilityUpdated: false, pricesUpdated: [] };
  const holds = policy.availability_holds || {};

  // 1. Update availability if needed
  if (diff.availabilityChanges.length > 0) {
    const desiredIds = allTerritories.filter((code) => holds[code]?.available !== false);
    await ascFetch(`/v1/subscriptionAvailabilities`, token, {
      method: "POST",
      body: JSON.stringify({
        data: {
          type: "subscriptionAvailabilities",
          attributes: {
            availableInNewTerritories: true,
          },
          relationships: {
            subscription: { data: { type: "subscriptions", id: subscriptionId } },
            availableTerritories: {
              data: desiredIds.map((id) => ({ type: "territories", id })),
            },
          },
        },
      }),
    });
    results.availabilityUpdated = true;
  }

  // 2. Apply any individual price changes with preserveCurrentPrice = true
  for (const ch of diff.priceChanges) {
    if (!ch.desiredPricePointId) {
      throw new Error(`No Apple pricePointId resolved for override in ${ch.territory} (${ch.desiredPrice}). Run audit to inspect exact pricePointIds.`);
    }
    await ascFetch(`/v1/subscriptionPrices`, token, {
      method: "POST",
      body: JSON.stringify({
        data: {
          type: "subscriptionPrices",
          attributes: {
            preserveCurrentPrice: ch.preserveCurrentPrice,
          },
          relationships: {
            subscription: { data: { type: "subscriptions", id: subscriptionId } },
            subscriptionPricePoint: { data: { type: "subscriptionPricePoints", id: ch.desiredPricePointId } },
          },
        },
      }),
    });
    results.pricesUpdated.push({ territory: ch.territory, to: ch.desiredPrice, preserveCurrentPrice: ch.preserveCurrentPrice });
  }

  return results;
}

function parseArgs(argv) {
  const args = { _: [] };
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (a.startsWith("--")) {
      const k = a.slice(2);
      const next = argv[i + 1];
      if (!next || next.startsWith("--")) {
        args[k] = true;
      } else {
        args[k] = next;
        i += 1;
      }
    } else {
      args._.push(a);
    }
  }
  return args;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const cmd = args._[0] || "help";
  const policyPath = args.policy || DEFAULT_POLICY_PATH;
  const policy = loadPolicy(policyPath);

  if (cmd === "help" || args.help) {
    console.log(`Family Card House — International Pricing & Compliance Toolchain

Usage:
  node tools/store-pricing/cli.mjs check-compliance
  node tools/store-pricing/cli.mjs audit [--out /tmp/fch-pricing-snapshot.json]
  node tools/store-pricing/cli.mjs plan
  node tools/store-pricing/cli.mjs apply --platform apple --confirm
  node tools/store-pricing/cli.mjs screenshots-plan [--live]

Required env for live Apple ASC commands (audit / plan / apply):
  ASC_ISSUER_ID, ASC_KEY_ID, and ASC_PRIVATE_KEY_PATH (or ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8)
`);
    return;
  }

  if (cmd === "check-compliance") {
    console.log(`\n=== Family Card House — International Compliance & Holds (${policy.updated_at}) ===`);
    console.log(`Base price: ${policy.product.base_monthly_price} ${policy.product.base_currency} (${policy.product.base_territory}) | Grandfather existing subscribers: ${policy.product.preserve_current_price_for_existing_subscribers}`);
    console.log("\nAvailability Holds (excluded until explicitly lifted):");
    for (const [code, hold] of Object.entries(policy.availability_holds || {})) {
      console.log(`  - ${code}: ${hold.reason}`);
      console.log(`    Revisit when: ${hold.review_trigger}`);
    }
    console.log("\nActive Jurisdiction Watchpoints:");
    for (const wp of policy.compliance_watchpoints || []) {
      console.log(`  - [${wp.id}] (${wp.territories.length} territories, ${wp.tax_display}, ${wp.billing_mode})`);
      console.log(`    Before launch: ${wp.action_required_before_launch}`);
      console.log(`    Re-run triggers: ${wp.law_change_triggers.join(" | ")}`);
    }
    return;
  }

  if (cmd === "screenshots-plan") {
    let liveMap = {};
    if (args.live) {
      const live = await fetchAppleLiveState(policy);
      liveMap = live.equalizedByTerritory;
    }
    const matrix = buildScreenshotsLocaleMatrix(policy, liveMap);
    console.log(JSON.stringify({ generated_at: new Date().toISOString(), locales: matrix }, null, 2));
    return;
  }

  if (cmd === "audit" || cmd === "plan" || cmd === "apply") {
    const live = await fetchAppleLiveState(policy);
    const diff = computeAppleDiff({
      policy,
      equalizedByTerritory: live.equalizedByTerritory,
      currentPricesByTerritory: live.currentPricesByTerritory,
      currentAvailableTerritories: live.currentAvailableTerritories,
      allTerritories: live.allTerritories,
    });

    const summary = {
      audited_at: new Date().toISOString(),
      subscription: live.subscription,
      base_point_id: live.basePointId,
      diff,
      screenshots_matrix: buildScreenshotsLocaleMatrix(policy, live.equalizedByTerritory),
    };

    if (args.out) {
      fs.writeFileSync(args.out, JSON.stringify({ ...summary, equalized_all_175: live.equalizedByTerritory }, null, 2));
      console.error(`Wrote full 175-territory snapshot to ${args.out}`);
    }

    if (cmd === "audit" || cmd === "plan") {
      console.log(JSON.stringify(summary, null, 2));
      return;
    }

    if (cmd === "apply") {
      if (!args.confirm) {
        console.error("Refusing to mutate without --confirm. Run `plan` first to review the exact diff.");
        process.exit(2);
      }
      const platform = args.platform || "apple";
      if (platform !== "apple") {
        throw new Error(`Platform '${platform}' apply requires Google Payments merchant account + GOOGLE_PLAY_SERVICE_ACCOUNT_JSON first.`);
      }
      const applied = await applyAppleChanges(policy, live, diff);
      console.log(JSON.stringify({ applied, subscription: live.subscription }, null, 2));
    }
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((err) => {
    console.error(`ERROR: ${err.message}`);
    process.exit(1);
  });
}
