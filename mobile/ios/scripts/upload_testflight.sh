#!/usr/bin/env bash
set -euo pipefail

# Archive, export, and upload Family Card House (iOS/iPadOS) to App Store Connect / TestFlight.
#
# Usage:
#   # Dry-run check (validates toolchain, signing team, and App Store Connect key without building):
#   mobile/ios/scripts/upload_testflight.sh --dry-run
#
#   # Archive only (no upload to Apple):
#   mobile/ios/scripts/upload_testflight.sh --archive-only
#
#   # Full archive + upload to TestFlight (uses ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8):
#   ASC_ISSUER_ID="<uuid>" ASC_KEY_ID="9F3Z5BJBXL" mobile/ios/scripts/upload_testflight.sh
#
# Optional flags:
#   --skip-rust      Skip rebuilding FCHEngine.xcframework (use existing Frameworks/FCHEngine.xcframework)
#   --bump-build     Increment CURRENT_PROJECT_VERSION in mobile/ios/project.yml before regenerating Xcodeproj
#   --archive-only   Build and sign the .xcarchive without uploading to App Store Connect
#   --dry-run        Validate inputs and print exact commands without running xcodebuild

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
TEAM_ID="${APPLE_TEAM_ID:-T5WDQ2QJCS}"
SCHEME="FamilyCardHouse"
PROJECT="${IOS_DIR}/FamilyCardHouse.xcodeproj"

SKIP_RUST=0
BUMP_BUILD=0
ARCHIVE_ONLY=0
DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-rust) SKIP_RUST=1; shift ;;
    --bump-build) BUMP_BUILD=1; shift ;;
    --archive-only) ARCHIVE_ONLY=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help)
      sed -n '3,22p' "$0"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

# Auto-detect single .p8 key in ~/.appstoreconnect/private_keys if ASC_KEY_ID is unset.
if [[ -z "${ASC_KEY_ID:-}" ]]; then
  key_matches=("$HOME"/.appstoreconnect/private_keys/AuthKey_*.p8)
  if [[ ${#key_matches[@]} -eq 1 && -f "${key_matches[0]}" ]]; then
    base="$(basename "${key_matches[0]}")"
    ASC_KEY_ID="${base#AuthKey_}"
    ASC_KEY_ID="${ASC_KEY_ID%.p8}"
  fi
fi

ASC_KEY_PATH="${ASC_PRIVATE_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID:-}.p8}"

for cmd in xcodebuild xcodegen xcrun; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Missing required tool: $cmd" >&2
    exit 1
  fi
done

if [[ "$ARCHIVE_ONLY" -eq 0 ]]; then
  if [[ -z "${ASC_KEY_ID:-}" || ! -f "$ASC_KEY_PATH" ]]; then
    echo "Missing App Store Connect API key (.p8). Expected: $ASC_KEY_PATH" >&2
    echo "Set ASC_KEY_ID and ASC_PRIVATE_KEY_PATH (or run with --archive-only)." >&2
    exit 1
  fi
  if [[ -z "${ASC_ISSUER_ID:-}" ]]; then
    echo "Missing ASC_ISSUER_ID (UUID from App Store Connect -> Users and Access -> Integrations -> API)." >&2
    echo "Pass ASC_ISSUER_ID=... or run with --archive-only." >&2
    exit 1
  fi
fi

CURRENT_VERSION="$(awk -F'"' '/MARKETING_VERSION:/ {print $2; exit}' "${IOS_DIR}/project.yml")"
CURRENT_BUILD="$(awk -F'"' '/CURRENT_PROJECT_VERSION:/ {print $2; exit}' "${IOS_DIR}/project.yml")"
NEXT_BUILD="$CURRENT_BUILD"
if [[ "$BUMP_BUILD" -eq 1 ]]; then
  NEXT_BUILD="$((CURRENT_BUILD + 1))"
fi

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/fch-testflight.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT
ARCHIVE_PATH="${IOS_DIR}/build/FamilyCardHouse-${CURRENT_VERSION}-b${NEXT_BUILD}.xcarchive"
EXPORT_PLIST="${STAGE_DIR}/ExportOptions-AppStore.plist"

cat > "$EXPORT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>destination</key>
  <string>upload</string>
  <key>method</key>
  <string>app-store-connect</string>
  <key>signingStyle</key>
  <string>automatic</string>
  <key>teamID</key>
  <string>${TEAM_ID}</string>
  <key>stripSwiftSymbols</key>
  <true/>
  <key>uploadSymbols</key>
  <true/>
  <key>manageAppVersionAndBuildNumber</key>
  <false/>
</dict>
</plist>
EOF

echo "Family Card House TestFlight pipeline"
echo "  Version:      ${CURRENT_VERSION} (build ${NEXT_BUILD})"
echo "  Team ID:      ${TEAM_ID}"
echo "  Archive:      ${ARCHIVE_PATH}"
echo "  Rust rebuild: $([[ "$SKIP_RUST" -eq 1 ]] && echo "skipped" || echo "yes")"
echo "  Upload:       $([[ "$ARCHIVE_ONLY" -eq 1 ]] && echo "no (--archive-only)" || echo "yes (key ${ASC_KEY_ID})")"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "Dry-run OK."
  exit 0
fi

if [[ "$BUMP_BUILD" -eq 1 ]]; then
  python3 -c '
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
text = p.read_text()
updated, n = re.subn(r"(CURRENT_PROJECT_VERSION:\s*\")([0-9]+)(\")", lambda m: f"{m.group(1)}{sys.argv[2]}{m.group(3)}", text, count=1)
assert n == 1, "CURRENT_PROJECT_VERSION not found"
p.write_text(updated)
' "${IOS_DIR}/project.yml" "$NEXT_BUILD"
  echo "Bumped CURRENT_PROJECT_VERSION -> ${NEXT_BUILD} in project.yml"
fi

if [[ "$SKIP_RUST" -eq 0 ]]; then
  "${SCRIPT_DIR}/build_xcframework.sh"
fi

(cd "$IOS_DIR" && xcodegen generate)

mkdir -p "${IOS_DIR}/build"
rm -rf "$ARCHIVE_PATH"

AUTH_ARGS=()
if [[ "$ARCHIVE_ONLY" -eq 0 ]]; then
  AUTH_ARGS=(
    -authenticationKeyPath "$ASC_KEY_PATH"
    -authenticationKeyID "$ASC_KEY_ID"
    -authenticationKeyIssuerID "$ASC_ISSUER_ID"
  )
fi

xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE_PATH" \
  -allowProvisioningUpdates \
  "${AUTH_ARGS[@]}" \
  archive

echo "Archive created: ${ARCHIVE_PATH}"

if [[ "$ARCHIVE_ONLY" -eq 1 ]]; then
  echo "Stopping after archive (--archive-only)."
  exit 0
fi

xcodebuild \
  -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportOptionsPlist "$EXPORT_PLIST" \
  -exportPath "${STAGE_DIR}/export" \
  -allowProvisioningUpdates \
  "${AUTH_ARGS[@]}"

echo "Uploaded Family Card House ${CURRENT_VERSION} (${NEXT_BUILD}) to App Store Connect / TestFlight."
