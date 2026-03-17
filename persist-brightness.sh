#!/bin/bash
# persist-brightness.sh — Make brightness override survive reboots
#
# Appends a brightness write command to init.rockchip.rc, which is
# executed by the init system after boot completes.

set -euo pipefail

BRIGHTNESS="${1:-255}"

if ! adb get-state >/dev/null 2>&1; then
    echo "Error: No ADB device found."
    exit 1
fi

echo "=== Persistent Brightness Fix ==="
echo "Target brightness: $BRIGHTNESS/255"
echo ""

# Check if already patched
EXISTING=$(adb shell cat /system/etc/init/init.rockchip.rc | grep "backlight/brightness" || true)
if [ -n "$EXISTING" ]; then
    echo "init.rockchip.rc already contains a brightness override:"
    echo "  $EXISTING"
    echo ""
    echo "To update it, manually edit via:"
    echo "  adb shell mount -o rw,remount /dev/block/dm-0 /"
    echo "  adb shell vi /system/etc/init/init.rockchip.rc"
    exit 0
fi

echo "Remounting /system..."
adb shell mount -o rw,remount /dev/block/dm-0 /

echo "Appending brightness override to init.rockchip.rc..."
adb shell "cat >> /system/etc/init/init.rockchip.rc << EOF

on property:sys.boot_completed=1
    write /sys/devices/platform/backlight/backlight/backlight/brightness $BRIGHTNESS
EOF"

echo "Verifying..."
adb shell tail -5 /system/etc/init/init.rockchip.rc

echo ""
echo "Rebooting to apply..."
adb shell reboot

echo ""
echo "Done! Brightness will be set to $BRIGHTNESS after each boot."
echo "Note: The HomeUI app may still override this in standby mode."
echo "For a permanent fix, use: ./scripts/patch-apk.sh"
