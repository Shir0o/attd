#!/usr/bin/env bash
# Installs a release APK on the running emulator, opens it cold twice, and
# fails if the process dies, Android logs a crash or ANR for it, or the first
# screen never shows EXPECT_TEXT.
#
# Usage: tool/ci/android-launch-smoke.sh <app.apk> <application-id> [out-dir]
# Env:   EXPECT_TEXT    extended regex that must be on the first screen
#        SMOKE_SECONDS  how long the app must stay up (default 30)
set -euo pipefail

APK="${1:?path to the APK is required}"
APP_ID="${2:?application id is required}"
OUT="${3:-launch-smoke}"
SMOKE_SECONDS="${SMOKE_SECONDS:-30}"
mkdir -p "$OUT"

fail() {
  echo "::error::$1"
  adb logcat -d -b main,system,crash > "$OUT/logcat.txt" 2>/dev/null || true
  adb exec-out screencap -p > "$OUT/failure.png" 2>/dev/null || true
  echo "----- crash buffer -----"
  adb logcat -d -b crash | tail -n 80 || true
  echo "----- app errors -----"
  grep -E "flutter +:|AndroidRuntime|ANR in" "$OUT/logcat.txt" | tail -n 60 || true
  exit 1
}

# The text Flutter exposes to accessibility services, which is what is drawn.
screen_text() {
  adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1 || true
  adb shell cat /sdcard/ui.xml 2>/dev/null \
    | grep -oE '(text|content-desc)="[^"]+"' | sed -E 's/^[^"]*"//; s/"$//' || true
}

adb install -r -g "$APK"
adb logcat -c || true

for run in 1 2; do
  adb shell am force-stop "$APP_ID"
  adb shell monkey -p "$APP_ID" -c android.intent.category.LAUNCHER 1 > /dev/null
  found=false
  end=$((SECONDS + SMOKE_SECONDS))
  sleep 3
  while [ "$SECONDS" -lt "$end" ]; do
    adb shell pidof "$APP_ID" > /dev/null || fail "$APP_ID closed within ${SMOKE_SECONDS}s of launch $run."
    if [ "$found" = false ]; then
      screen_text > "$OUT/screen-$run.txt"
      if [ -z "${EXPECT_TEXT:-}" ] || grep -qE "$EXPECT_TEXT" "$OUT/screen-$run.txt"; then found=true; fi
    fi
    sleep 1
  done
  adb exec-out screencap -p > "$OUT/launch-$run.png" || true
  echo "Launch $run showed:"; cat "$OUT/screen-$run.txt"
  if adb logcat -d -b main,system,crash | grep -qE "FATAL EXCEPTION|Fatal signal|ANR in $APP_ID"; then
    adb logcat -d -b crash | grep -q "$APP_ID" && fail "Android logged a crash for $APP_ID on launch $run."
  fi
  [ "$found" = true ] || fail "Launch $run never showed '$EXPECT_TEXT'."
done
echo "Launch check passed: $APP_ID opened twice and stayed up."
