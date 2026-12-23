#!/usr/bin/env bash
set -euo pipefail

family=${1:?Expected iPhone or iPad}
out="artifacts/ios-table/$family"
derived="$RUNNER_TEMP/ios"
result="$RUNNER_TEMP/$family.xcresult"
mkdir -p "$out"

# Select an installed model on the newest available iOS runtime.
device=$(xcrun simctl list devices available --json | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
choices = [(tuple(map(int, runtime.split("iOS-")[-1].split("-"))), d["name"], d["udid"])
           for runtime, models in devices.items() if ".iOS-" in runtime
           for d in models if d["name"].startswith(sys.argv[1])]
if not choices:
    sys.exit("No available " + sys.argv[1] + " simulator")
version, name, udid = max(choices)
print(name, "iOS", ".".join(map(str, version)), file=sys.stderr)
print(udid)
' "$family")
xcrun simctl bootstatus "$device" -b
trap 'xcrun simctl shutdown "$device" || true' EXIT

status=0
xcodebuild -quiet -project mobile/ios/FamilyCardHouse.xcodeproj -scheme FamilyCardHouse \
  -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$derived" \
  -parallel-testing-enabled NO -resultBundlePath "$result" test-without-building || status=$?
if [[ -d "$result" ]]; then
  xcrun xcresulttool export attachments --path "$result" --output-path "$out/attachments"
  xcrun xcresulttool get test-results summary --path "$result" | tee "$out/summary.json"
  python3 -c 'import json, sys; sys.exit(not json.load(sys.stdin)["totalTestCount"])' < "$out/summary.json" || status=1
fi

xcrun simctl install "$device" "$derived/Build/Products/Debug-iphonesimulator/FamilyCardHouse.app"
for theme in light dark; do
  xcrun simctl ui "$device" appearance "$theme"
  mkdir -p "$out/$theme"
  for scene in coldLaunch returningLaunch atYourHouseShot alwaysOnDetail hostedHouseAdmin; do
    process=$(xcrun simctl launch --terminate-running-process "$device" com.familycardhouse.ios -fch-snapshot "$scene")
    sleep 3
    kill -0 "${process##* }"
    xcrun simctl io "$device" screenshot "$out/$theme/$scene.png"
  done
done
exit "$status"
