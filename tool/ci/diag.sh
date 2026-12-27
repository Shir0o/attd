#!/usr/bin/env bash
set -uo pipefail
APP=com.attd.tracker; mode="$1"
adb install -g apk/app-release.apk; adb logcat -c
export PATH="$PATH:$HOME/.maestro/bin" MAESTRO_CLI_NO_ANALYTICS=1
maestro test ".maestro/$mode.yaml" 2>&1 | tail -80; rc=${PIPESTATUS[0]}
echo "===== screen"; adb shell uiautomator dump /sdcard/ui.xml >/dev/null; adb shell cat /sdcard/ui.xml | grep -oE '(text|content-desc|hint)="[^"]+"'
echo "===== crash buffer"; adb logcat -d -b crash | tail -120
echo "===== flutter"; adb logcat -d | grep -E " flutter +:| E Android|Crashlytics" | tail -40
echo "===== END"
adb logcat -d -b crash | grep -q "$APP" && { echo "::error::crashed in $mode"; exit 1; }
exit $rc
