#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
export CARGO_TARGET_DIR="$PWD/target/solo"
export RUSTFLAGS='--cfg getrandom_backend="custom" -C panic=abort -C strip=symbols -C opt-level=s'
cargo build --locked -p fch-games --example solo --release --target wasm32-unknown-unknown
install -m 644 "$CARGO_TARGET_DIR/wasm32-unknown-unknown/release/examples/solo.wasm" site/solo/solo.wasm
npx --yes esbuild@0.25.12 web/solo/table.mjs --bundle --format=esm --minify --outfile=site/solo/table.js
npx --yes esbuild@0.25.12 web/solo/illustrations.mjs --bundle --format=esm --minify --outfile=site/art.js
