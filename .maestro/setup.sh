#!/usr/bin/env bash
# The diary lock accepts the phone's own screen lock, so give the emulator one.
set -euo pipefail
adb shell svc power stayon true
adb shell locksettings set-pin 1234
