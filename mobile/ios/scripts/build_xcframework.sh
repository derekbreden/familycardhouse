#!/usr/bin/env bash
set -euo pipefail

# Build the pure-Rust Family Card House mobile engine static libraries for
# iOS device, iOS Simulator, and macOS (SwiftUI snapshot / test harness),
# then bundle them into mobile/ios/Frameworks/FCHEngine.xcframework.

export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
TARGET_DIR="${CARGO_TARGET_DIR:-$REPO_ROOT/target}"
HEADERS_DIR="$REPO_ROOT/crates/fch-mobile-ffi/include"
OUT_DIR="$REPO_ROOT/mobile/ios/Frameworks"
XCFRAMEWORK="$OUT_DIR/FCHEngine.xcframework"

TARGETS=(
  "aarch64-apple-ios"
  "aarch64-apple-ios-sim"
  "aarch64-apple-darwin"
)

for tool in cargo rustup xcodebuild; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "error: required tool '$tool' not found on PATH" >&2
    exit 1
  fi
done

for req_header in "$HEADERS_DIR/fch_mobile_ffi.h" "$HEADERS_DIR/module.modulemap"; do
  if [[ ! -f "$req_header" ]]; then
    echo "error: missing required FFI header file: $req_header" >&2
    exit 1
  fi
done

INSTALLED_TARGETS="$(rustup target list --installed)"
for target in "${TARGETS[@]}"; do
  if ! grep -qx "$target" <<<"$INSTALLED_TARGETS"; then
    echo "==> Installing Rust target $target"
    rustup target add "$target"
  fi
done

export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-17.0}"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.0}"

for target in "${TARGETS[@]}"; do
  echo "==> Building fch-mobile-ffi (release staticlib, fat LTO) for $target"
  CARGO_PROFILE_RELEASE_LTO=fat \
  CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1 \
  CARGO_PROFILE_RELEASE_OPT_LEVEL=s \
  cargo rustc \
    --manifest-path "$REPO_ROOT/Cargo.toml" \
    -p fch-mobile-ffi \
    --release \
    --target "$target" \
    --lib \
    --crate-type staticlib
done

IOS_LIB="$TARGET_DIR/aarch64-apple-ios/release/libfch_mobile_ffi.a"
SIM_LIB="$TARGET_DIR/aarch64-apple-ios-sim/release/libfch_mobile_ffi.a"
MAC_LIB="$TARGET_DIR/aarch64-apple-darwin/release/libfch_mobile_ffi.a"

for lib in "$IOS_LIB" "$SIM_LIB" "$MAC_LIB"; do
  if [[ ! -f "$lib" ]]; then
    echo "error: expected static library not found: $lib" >&2
    exit 1
  fi
done

mkdir -p "$OUT_DIR"
rm -rf "$XCFRAMEWORK"

echo "==> Creating $XCFRAMEWORK"
xcodebuild -create-xcframework \
  -library "$IOS_LIB" -headers "$HEADERS_DIR" \
  -library "$SIM_LIB" -headers "$HEADERS_DIR" \
  -library "$MAC_LIB" -headers "$HEADERS_DIR" \
  -output "$XCFRAMEWORK"

echo "==> Built XCFramework:"
du -sh "$XCFRAMEWORK"
ls -la "$XCFRAMEWORK"
