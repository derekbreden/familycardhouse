#!/usr/bin/env bash
set -euo pipefail

case "$1" in
  phone) width=864 height=1920 density=352 light=4 dark=5 ;;
  tablet) width=1600 height=1000 density=200 light=5 dark=4 ;;
  *) exit 2 ;;
esac
flow=${2:-classic}
last=14-review
if [[ $flow == exchange ]]; then
  last=09-lead
elif [[ $flow == tiles ]]; then
  last=06-sheet
elif [[ $flow == rolling ]]; then
  last=06-discarded
fi
out=artifacts/android-table
app=com.familycardhouse.android
apk=mobile/android/android/app/build/outputs/apk
mkdir -p "$out"
cp "$apk/debug/app-debug.apk" "$out/"
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
export ANDROID_SERIAL=emulator-5554
# Set the display before boot. Resizing the framebuffer of a running emulator
# can leave stale GPU buffers or reset the tablet back to portrait.
config="$ANDROID_AVD_HOME/fch.avd/config.ini"
sed -i -E '/^(hw.lcd.(width|height|density)|skin.(name|path)|hw.initialOrientation)[[:space:]]*=/d' "$config"
printf '\nhw.lcd.width=%s\nhw.lcd.height=%s\nhw.lcd.density=%s\nskin.name=%sx%s\nskin.path=_no_skin\n' \
  "$width" "$height" "$density" "$width" "$height" >> "$config"

start_emulator() {
  local deadline=$((SECONDS + 300))
  adb start-server
  emulator -avd fch -port 5554 -accel on -no-window -no-snapshot -no-boot-anim -no-audio \
    -gpu swiftshader_indirect -feature -Vulkan -camera-back none -camera-front none -memory 3072 -cores 2 \
    >> "$out/emulator.log" 2>&1 &
  pid=$!
  timeout 180 adb wait-for-device
  until [[ "$(adb shell getprop sys.boot_completed | tr -d '\r')" == 1 ]]; do
    kill -0 "$pid"
    (( SECONDS < deadline )) || exit 1
    sleep 2
  done
  adb shell input keyevent 82
  adb shell svc power stayon true
  adb shell wm user-rotation lock 0
  adb shell wm size
  adb shell wm density
  adb install -r -t "$out/app-debug.apk"
  adb install -r -t "$apk/androidTest/debug/app-debug-androidTest.apk"
}

stop_emulator() {
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
}

result=0
play_hand() {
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
  timeout 360 adb shell am instrument -w -e flow "$flow" -e theme "$theme" -e players "$players" \
    -e class "$app.PitchTableTest" "$app.test/androidx.test.runner.AndroidJUnitRunner" \
    | tee "$dest/results.txt" || instrument_failed=1
}

trap stop_emulator EXIT
start_emulator
for theme in light dark; do
  dest="$out/$theme"
  mkdir -p "$dest"
  instrument_failed=0
  play_hand
  # Retry a lost emulator once. An assertion failure on a connected device is final.
  if [[ "$(timeout 10 adb get-state 2>/dev/null || true)" != device ]]; then
    mv "$dest/results.txt" "$dest/disconnected.txt"
    stop_emulator
    start_emulator
    instrument_failed=0
    play_hand
  fi
  while read -r name; do
    [[ "$name" == *.png ]] || continue
    adb exec-out run-as "$app" cat "files/pitch/$name" > "$dest/$name"
  done < <(adb shell run-as "$app" ls files/pitch | tr -d '\r')
  if (( instrument_failed )) || ! grep -Fq 'OK (1 test)' "$dest/results.txt" || [[ ! -s "$dest/$last.png" ]]; then
    adb exec-out screencap -p > "$dest/display.png"
    adb logcat -d -t 1200 > "$dest/logcat.txt"
    result=1
  fi
done
exit "$result"
