# International Pricing & Store Compliance Runbook

Family Card House prices **Always-on house** from one honest base anchor — **`$20.00/month` USD** — and uses Apple App Store Connect (175 territories) and Google Play Console regional pricing as Merchant of Record for local currency conversion, VAT/GST/sales-tax collection, and remittance.

Because Apple and Google regularly email tax, FX, and country-law updates (EU DSA/DMA, UK DMCC, Japan MSCA, Korea RCN/billing, India RBI, China Mainland ICP/AIGC), all storefront rules live in one declarative file ([`tools/store-pricing/policy.json`](../tools/store-pricing/policy.json)) driven by a zero-dependency repeatable CLI ([`tools/store-pricing/cli.mjs`](../tools/store-pricing/cli.mjs)).

---

## Core Design Principles

1. **Runtime UI never hardcodes `$20`:**
   - **iOS (`CloudSubscriptionManager.swift`):** Reads `product.displayPrice` live from StoreKit 2 so players in the UK, EU, Canada, Australia, or Japan see their exact Apple-localized, tax-inclusive price automatically.
   - **Android (`mobile/android/src/bridge.ts`):** Reads `formattedPrice` from Play Billing (`ProductDetails`), falling back to `$20 / month` only before Play Billing connects.
2. **Existing families are always grandfathered:**
   - `preserve_current_price_for_existing_subscribers: true` is locked in `policy.json`. Whenever Apple or Google adjusts a country's FX/VAT price point, **only new subscribers** see the new tier; existing Sunday tables keep their original monthly rate.
3. **Stay on standard native IAP worldwide (no regional external-link hacks):**
   - Keeping **At your house** as a borderless, non-interactive contrast on felt (no price, no checkout link) and **Always-on house** as 100% pure StoreKit 2 / Play Billing avoids DMA/MSCA/Korea external-checkout entitlement contracts, Core Technology Fee exposure, and country-forked UIs.
4. **Screenshots never lie about local currency (Apple Guideline 2.3.7):**
   - Each storefront locale renders either its exact synced local price from `screenshots-plan --live` or omits currency (`global-fallback` price-free mode) for unlocalized storefronts.

---

## One-Time Credential Setup (Local Keychain / Lockbox)

Never commit `.p8` keys, Issuer IDs, Key IDs, or Google service-account JSON to this public repo.

- **Apple App Store Connect API:**
  - `.p8` file: `~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8` (chmod `600`).
  - Pass `ASC_ISSUER_ID` and `ASC_KEY_ID` via environment or `lockbox` (`lockbox set asc-issuer-id`, `lockbox set asc-key-id`).
- **Google Play Developer API v3** (once Google Payments merchant profile is active):
  - Store the Play Console API service-account JSON in `lockbox` (`GOOGLE_PLAY_SERVICE_ACCOUNT_JSON`) and grant it **Manage store presence** + **View financial data / Manage orders & subscriptions** in Google Play Console.

---

## Repeatable Workflow (Run Whenever Apple or Google Emails a Country Law or Tax Update)

### 1. Inspect compliance watchpoints & holds
```bash
node tools/store-pricing/cli.mjs check-compliance
```
Reviews every held territory (currently `CHN` due to China Mainland ICP/Security Assessment/AIGC filings, plus `RUS`/`BLR` payment suspensions) and every high-scrutiny jurisdiction (`EU`, `GBR`, `JPN`, `KOR`, `IND`, `VNM`).

### 2. Audit live 175-territory App Store pricing against Apple's latest FX/VAT table (Read-Only)
```bash
ASC_ISSUER_ID="<uuid>" ASC_KEY_ID="<key_id>" \
  node tools/store-pricing/cli.mjs audit --out /tmp/fch-pricing-snapshot.json
```
Fetches live subscription state, live availability, current prices, and Apple's live 175-country equalizations for `$20.00 USD`, printing an exact diff of:
- Any territory whose availability disagrees with `availability_holds` in `policy.json`.
- Any territory whose live price drifted from Apple's latest VAT/FX equalization or your `price_overrides`.

### 3. Update `tools/store-pricing/policy.json` (if a law change requires action)
- **Hold a country** until a new legal filing is complete → add it under `availability_holds` with `available: false`, `reason`, and `review_trigger`.
- **Override a local price** (e.g., rounding or capping under a local rule like India's RBI threshold) → add `"<ISO3>": { "customer_price": "<amount>", "apple_price_point_id": "<id-from-snapshot>" }` under `price_overrides`.
- **Record a new regional compliance notice** → add/update its entry in `compliance_watchpoints`.

### 4. Preview exact mutations (`plan`), then apply (`apply --confirm`)
```bash
# Dry-run diff (mutates nothing)
ASC_ISSUER_ID="<uuid>" ASC_KEY_ID="<key_id>" \
  node tools/store-pricing/cli.mjs plan

# Apply to Apple App Store Connect (with preserveCurrentPrice: true)
ASC_ISSUER_ID="<uuid>" ASC_KEY_ID="<key_id>" \
  node tools/store-pricing/cli.mjs apply --platform apple --confirm
```

### 5. Regenerate localized screenshot price labels (when updating non-US Store listings)
```bash
ASC_ISSUER_ID="<uuid>" ASC_KEY_ID="<key_id>" \
  node tools/store-pricing/cli.mjs screenshots-plan --live
```
Outputs the live currency labels per locale (`en-US`, `en-CA`, `en-GB`, `en-AU`, `de-DE`, `fr-FR`, `ja`, and price-free `global-fallback`) for iPhone (`1206×2622`), iPad 13" (`2752×2064`), and Android (`1080×1920`) screenshot captures.

---

## Tests

```bash
node --test tools/store-pricing/test/pricing.test.mjs
```
