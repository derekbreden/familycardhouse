#!/usr/bin/env node
/**
 * Family Card House — Beta Invite Queue CLI (iOS TestFlight + Android Closed Beta)
 *
 * Lists or marks pending email invite requests stored in fch-relay.
 *
 * Usage:
 *   lockbox run -e fch-license-signing-secret -- node tools/beta-queue.mjs
 *   lockbox run -e fch-license-signing-secret -- node tools/beta-queue.mjs --platform ios --status all
 *   lockbox run -e fch-license-signing-secret -- node tools/beta-queue.mjs mark-added ios niece@example.com
 *   lockbox run -e fch-license-signing-secret -- node tools/beta-queue.mjs mark-added android cousin@gmail.com
 */

const RELAY_BASE = (process.env.FCH_RELAY_URL || "https://fch-relay.derekbreden.workers.dev").replace(/\/$/, "");
const TOKEN = (
  process.env.BETA_ADMIN_SECRET ||
  process.env.PROVISION_SECRET ||
  process.env.LICENSE_SIGNING_SECRET ||
  ""
).trim();

function usage(code = 1) {
  console.error(
    [
      "Usage:",
      "  node tools/beta-queue.mjs [list] [--platform all|ios|android] [--status pending|added|all]",
      "  node tools/beta-queue.mjs mark-added <ios|android> <email> [email...]",
      "",
      "Auth env: BETA_ADMIN_SECRET, PROVISION_SECRET, or LICENSE_SIGNING_SECRET",
      "Example:  lockbox run -e fch-license-signing-secret -- node tools/beta-queue.mjs",
    ].join("\n"),
  );
  process.exit(code);
}

if (!TOKEN) {
  console.error("Missing admin token (pass via `lockbox run -e fch-license-signing-secret -- ...`).");
  usage(1);
}

const args = process.argv.slice(2);
const cmd = args[0] === "mark-added" ? "mark-added" : "list";
const rest = args[0] === "list" || args[0] === "mark-added" ? args.slice(1) : args;

async function fetchJson(path, options = {}) {
  const res = await fetch(`${RELAY_BASE}${path}`, {
    ...options,
    headers: {
      Authorization: `Bearer ${TOKEN}`,
      ...(options.body ? { "Content-Type": "application/json" } : {}),
      ...(options.headers || {}),
    },
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new Error(`${path} -> HTTP ${res.status}: ${data.error || JSON.stringify(data)}`);
  }
  return data;
}

if (cmd === "mark-added") {
  const [platform, ...emails] = rest;
  if ((platform !== "ios" && platform !== "android") || emails.length === 0) {
    usage(1);
  }
  const data = await fetchJson(`/v1/${platform}-beta/mark-added`, {
    method: "POST",
    body: JSON.stringify({ emails }),
  });
  console.log(`Marked ${data.updated} ${platform} beta request(s) as added.`);
  process.exit(0);
}

let platformArg = "all";
let statusArg = "pending";
for (let i = 0; i < rest.length; i += 1) {
  if (rest[i] === "--platform" && rest[i + 1]) {
    platformArg = rest[++i];
  } else if (rest[i] === "--status" && rest[i + 1]) {
    statusArg = rest[++i];
  } else if (rest[i] === "--help" || rest[i] === "-h") {
    usage(0);
  }
}

const platforms =
  platformArg === "all"
    ? ["ios", "android"]
    : platformArg === "ios" || platformArg === "android"
      ? [platformArg]
      : usage(1);

for (const platform of platforms) {
  const data = await fetchJson(`/v1/${platform}-beta/requests?status=${encodeURIComponent(statusArg)}`);
  const label = platform === "ios" ? "iOS (TestFlight)" : "Android (Google Play)";
  console.log(`\n=== ${label} [${statusArg}] (${data.count}) ===`);
  if (!data.requests || data.requests.length === 0) {
    console.log("  (none)");
    continue;
  }
  for (const row of data.requests) {
    const when = row.requested_at_ms ? new Date(row.requested_at_ms).toISOString().slice(0, 16).replace("T", " ") : "";
    console.log(`  ${row.email}  [${row.status}]  ${when}Z`);
  }
}
