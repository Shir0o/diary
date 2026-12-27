#!/usr/bin/env bash
# One-time check: an entry written in 0.9.2 is still there after 0.10.0 and the fix.
set -uo pipefail
APKS="$1"; D=tool/ci/update
export MAESTRO_CLI_NO_ANALYTICS=1 MAESTRO_DRIVER_STARTUP_TIMEOUT=120000
adb shell settings put global hide_error_dialogs 1
adb shell svc power stayon true
step() {
  echo "===== $1: $2 ====="
  adb install -r "$APKS/$1.apk" || exit 1
  adb shell dumpsys package com.shir0o.diary | grep versionName
  for try in 1 2; do
    maestro test "$D/$2.yaml" && return 0
    echo "----- on screen (try $try) -----"
    adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1
    adb shell cat /sdcard/ui.xml | sed 's/<node/\n&/g' | grep -oE '(text|content-desc|hint)="[^"]+"'
    adb logcat -d | grep -E " flutter +:" | tail -n 30
  done
  echo "::error::$2 failed"; exit 1
}
step v0.9.2 1-write
step v0.10.0 2-broken
step fixed 3-fixed
# The same update, straight from 0.9.2.
adb uninstall com.shir0o.diary
step v0.9.2 1-write
step fixed 3-fixed
echo "Update check passed."
