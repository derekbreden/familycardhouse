#!/bin/sh
set -eu
cd "$(dirname "$0")/../../.."
# The study supplies a seed for every deal. Only this standalone, local
# example uses this getrandom configuration and output directory.
export CARGO_TARGET_DIR="$PWD/target/pitch-study"
export RUSTFLAGS='--cfg getrandom_backend="unsupported" -C panic=abort -C strip=symbols'
cargo build --locked -p fch-games --example pitch_study --release --target wasm32-unknown-unknown
mkdir -p docs/studies/pitch/target
cp "$CARGO_TARGET_DIR/wasm32-unknown-unknown/release/examples/pitch_study.wasm" docs/studies/pitch/target/
