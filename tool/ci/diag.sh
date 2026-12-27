#!/usr/bin/env bash
set -uo pipefail
APP=com.attd.tracker; APK=apk/app-release.apk; mode="$1"
if [ "$mode" = launch ]; then EXPECT_TEXT="Skip|Next" bash tool/ci/android-launch-smoke.sh "$APK" "$APP"; exit $?; fi
adb install -g "$APK"; adb logcat -c
adb shell monkey -p "$APP" -c android.intent.category.LAUNCHER 1 >/dev/null; sleep 15
if [ "$mode" = update ]; then
  adb install -r -g "$APK"; sleep 10
  adb root; sleep 3
  adb shell am broadcast -a android.intent.action.BOOT_COMPLETED -p "$APP"; sleep 5
else
  adb shell monkey -p "$APP" -s "${mode#monkey-}7" --throttle 150 --pct-syskeys 0 --pct-anyevent 0 -v 4000 2>&1 | tail -40
fi
echo "===== crash buffer"; adb logcat -d -b crash | tail -120
echo "===== flutter"; adb logcat -d | grep -E "flutter|AndroidRuntime" | tail -60
if adb logcat -d -b crash | grep -q "$APP"; then echo "::error::crashed in $mode"; exit 1; fi
