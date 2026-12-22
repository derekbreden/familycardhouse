// Wrangler packages the desktop web client and the six Rust engines for managed rooms.
import { execFileSync } from "node:child_process";
import { readFile, mkdir, writeFile, copyFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { STATIC_WEB_ASSETS } from "./src/index.mjs";

const root = fileURLToPath(new URL("../", import.meta.url));
const target = root + "target/managed";
const output = root + "relay/build";
execFileSync("cargo", [
  "build", "--locked", "-p", "fch-games", "--example", "managed",
  "--release", "--target", "wasm32-unknown-unknown",
], {
  cwd: root, stdio: "inherit",
  env: {
    ...process.env,
    CARGO_TARGET_DIR: target,
    RUSTFLAGS: '--cfg getrandom_backend="custom" -C panic=abort -C strip=symbols -C opt-level=s',
  },
});
await mkdir(output, { recursive: true });
await copyFile(target + "/wasm32-unknown-unknown/release/examples/managed.wasm", output + "/managed.wasm");
const files = {};
for (const path of ["/index.html", ...STATIC_WEB_ASSETS]) {
  const source = {
    "/icon.svg": "site/icon.svg",
    "/valley.svg": "site/illustrations/valley.svg",
    "/porch-night.svg": "site/illustrations/porch-night.svg",
    "/house-closed.svg": "site/illustrations/house-closed.svg",
    "/front-door.svg": "site/illustrations/front-door.svg",
    "/parlor-lamp.svg": "site/illustrations/parlor-lamp.svg",
    "/apple-touch-icon.png": "site/apple-touch-icon.png",
  }[path] || "web" + path;
  files[path] = await readFile(root + source, path.endsWith(".png") ? "base64" : "utf8");
}
await writeFile(output + "/assets.mjs", "export default " + JSON.stringify(files) + ";\n");
