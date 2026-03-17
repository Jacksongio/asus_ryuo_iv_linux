#!/bin/bash
# fix-brightness.sh — Set the Ryuo IV display to maximum brightness
#
# The HomeUI app hardcodes standby mode brightness to 50/255.
# This script overrides it at the hardware level via sysfs.
# NOTE: This is temporary — resets on reboot or mode change.
# For a persistent fix, use persist-brightness.sh or patch-apk.sh.

set -euo pipefail

BRIGHTNESS="${1:-255}"
SYSFS_PATH="/sys/devices/platform/backlight/backlight/backlight/brightness"

if ! adb get-state >/dev/null 2>&1; then
    echo "Error: No ADB device found."
    exit 1
fi

echo "Setting display brightness to $BRIGHTNESS/255..."
adb shell "echo $BRIGHTNESS > $SYSFS_PATH"

CURRENT=$(adb shell cat "$SYSFS_PATH" | tr -d '\r')
echo "Current brightness: $CURRENT/255"

if [ "$CURRENT" = "$BRIGHTNESS" ]; then
    echo "Success! (Note: this resets on reboot)"
else
    echo "Warning: Brightness may have been overridden by the app."
    echo "Try: ./scripts/persist-brightness.sh"
fi
