#!/bin/bash
# swap-video.sh — Push a compatible video to the ROG Ryuo IV display
#
# Replaces both the standby video (/system) and the active preset (/sdcard).
# The standby video plays during boot and when the serial connection drops.
# The preset video plays during normal operation.

set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 <encoded_video.mp4> [--standby-only | --preset-only]"
    echo ""
    echo "Options:"
    echo "  --standby-only   Only replace the standby video (requires /system remount)"
    echo "  --preset-only    Only replace the active preset (no remount needed)"
    echo "  (default)        Replace both standby and preset"
    echo ""
    echo "The input video should already be encoded with encode-video.sh"
    exit 1
fi

INPUT="$1"
MODE="${2:---both}"

if [ ! -f "$INPUT" ]; then
    echo "Error: Input file '$INPUT' not found"
    exit 1
fi

# Verify ADB connection
if ! adb get-state >/dev/null 2>&1; then
    echo "Error: No ADB device found. Is the cooler connected?"
    exit 1
fi

echo "=== ROG Ryuo IV Video Swap ==="
echo "Input: $INPUT ($(ls -lh "$INPUT" | awk '{print $5}'))"
echo "Mode:  $MODE"
echo ""

# Replace preset video (always writable, no remount needed)
if [ "$MODE" != "--standby-only" ]; then
    echo "--- Pushing to preset slot ---"
    echo "Backing up current preset..."
    adb pull /sdcard/pcMediaPreset/RYUO_IV_HW_Info_04.mp4 /tmp/RYUO_IV_HW_Info_04.mp4.bak 2>/dev/null || true

    echo "Pushing new preset..."
    adb push "$INPUT" /sdcard/pcMediaPreset/RYUO_IV_HW_Info_04.mp4
    echo "Preset replaced. The app will pick it up on the next ~10s cycle."
    echo ""
fi

# Replace standby video (requires /system remount)
if [ "$MODE" != "--preset-only" ]; then
    echo "--- Pushing to standby slot ---"

    SIZE=$(stat -f%z "$INPUT" 2>/dev/null || stat -c%s "$INPUT")
    if [ "$SIZE" -gt 5000000 ]; then
        echo "WARNING: File is $(( SIZE / 1048576 ))MB. /system partition has very limited space."
        echo "         The standby video should be under 3MB. Continue? (y/N)"
        read -r CONFIRM
        if [ "$CONFIRM" != "y" ] && [ "$CONFIRM" != "Y" ]; then
            echo "Aborted."
            exit 1
        fi
    fi

    echo "Remounting /system as read-write..."
    adb shell mount -o rw,remount /dev/block/dm-0 /

    echo "Removing old standby video..."
    adb shell rm -f /system/media/video/standby.mp4

    echo "Checking available space..."
    AVAIL=$(adb shell df / | tail -1 | awk '{print $4}')
    echo "Available: ${AVAIL}"

    echo "Pushing new standby video..."
    if adb push "$INPUT" /system/media/video/standby.mp4; then
        adb shell chmod 644 /system/media/video/standby.mp4
        echo "Standby video replaced successfully."
    else
        echo "ERROR: Push failed (likely no space). Restoring empty placeholder..."
        adb shell touch /system/media/video/standby.mp4
        echo "You may need to delete unused screensavers first:"
        echo "  adb shell rm /system/media/video/Screensaver_left.mp4"
        echo "  adb shell rm /system/media/video/Screensaver_right.mp4"
    fi

    echo ""
fi

echo "--- Rebooting display ---"
adb shell reboot

echo ""
echo "Done! Display will restart in ~30 seconds."
echo "If the screen stays black, see README.md Troubleshooting section."
