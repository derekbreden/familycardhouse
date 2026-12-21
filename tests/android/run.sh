#!/usr/bin/env bash
set -euo pipefail

case "$1" in
  phone) size=1080x2400 density=440 orientation=0 light=4 dark=5 ;;
  tablet) size=1200x1920 density=240 orientation=1 light=5 dark=4 ;;
  *) exit 2 ;;
esac
out=artifacts/android-table
app=com.familycardhouse.android
apk=mobile/android/android/app/build/outputs/apk
mkdir -p "$out"
cp "$apk/debug/app-debug.apk" "$out/"
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
export ANDROID_SERIAL=emulator-5554
adb start-server
emulator -avd fch -port 5554 -accel on -no-window -no-snapshot -no-boot-anim -no-audio \
  -gpu swiftshader_indirect -camera-back none -camera-front none -memory 3072 -cores 2 \
  > "$out/emulator.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
timeout 300 adb wait-for-device
until [[ "$(adb shell getprop sys.boot_completed | tr -d '\r')" == 1 ]]; do
  kill -0 "$pid"
  (( SECONDS < 420 )) || exit 1
  sleep 2
done
adb shell input keyevent 82
adb shell wm size "$size"
adb shell wm density "$density"
adb shell settings put system accelerometer_rotation 0
adb shell settings put system user_rotation "$orientation"
adb shell svc power stayon true
adb install -r -t "$out/app-debug.apk"
adb install -r -t "$apk/androidTest/debug/app-debug-androidTest.apk"

result=0
for theme in light dark; do
  dest="$out/$theme"
  mkdir -p "$dest"
  adb shell pm clear "$app"
  if [[ $theme == light ]]; then
    adb shell cmd uimode night no
    players=$light
  else
    adb shell cmd uimode night yes
    players=$dark
  fi
  sleep 2
  adb logcat -c
  timeout 240 adb shell am instrument -w -e theme "$theme" -e players "$players" \
    -e class "$app.PitchTableTest" "$app.test/androidx.test.runner.AndroidJUnitRunner" \
    | tee "$dest/results.txt" || result=1
  while read -r name; do
    [[ "$name" == *.png ]] || continue
    adb exec-out run-as "$app" cat "files/pitch/$name" > "$dest/$name"
  done < <(adb shell run-as "$app" ls files/pitch | tr -d '\r')
  if ! grep -Fq 'OK (1 test)' "$dest/results.txt" || [[ ! -s "$dest/14-review.png" ]]; then
    adb exec-out screencap -p > "$dest/display.png"
    adb logcat -d -t 1200 > "$dest/logcat.txt"
    result=1
  fi
done
exit "$result"
