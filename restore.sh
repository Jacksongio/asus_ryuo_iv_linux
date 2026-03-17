#!/bin/bash
# restore.sh — Restore the ROG Ryuo IV to factory state from a backup
#
# Usage: ./scripts/restore.sh <backup_directory>

set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 <backup_directory>"
    echo ""
    echo "Restores all original video files, APKs, and configuration."
    echo "Create a backup first with: ./scripts/backup.sh"
    exit 1
fi

BACKUP_DIR="$1"

if [ ! -d "$BACKUP_DIR" ]; then
    echo "Error: Backup directory '$BACKUP_DIR' not found"
    exit 1
fi

if ! adb get-state >/dev/null 2>&1; then
    echo "Error: No ADB device found."
    exit 1
fi

echo "=== ROG Ryuo IV Factory Restore ==="
echo "Backup: $BACKUP_DIR"
echo ""

if [ -f "$BACKUP_DIR/system_info.txt" ]; then
    echo "--- Backup Info ---"
    cat "$BACKUP_DIR/system_info.txt"
    echo ""
fi

echo "This will restore the cooler display to factory state."
echo "Continue? (y/N)"
read -r CONFIRM
if [ "$CONFIRM" != "y" ] && [ "$CONFIRM" != "Y" ]; then
    echo "Aborted."
    exit 0
fi

echo ""
echo "Remounting /system..."
adb shell mount -o rw,remount /dev/block/dm-0 /

echo "[1/4] Restoring APKs..."
if [ -f "$BACKUP_DIR/apks/HomeUI.apk" ]; then
    adb push "$BACKUP_DIR/apks/HomeUI.apk" /system/app/HomeUI/HomeUI.apk
    adb shell chmod 644 /system/app/HomeUI/HomeUI.apk
    adb shell rm -rf /data/dalvik-cache/arm64/system@app@HomeUI@HomeUI.apk*
    echo "  HomeUI.apk restored"
fi

echo "[2/4] Restoring system videos..."
for f in Screensaver.mp4 Screensaver_left.mp4 Screensaver_right.mp4 standby.mp4; do
    if [ -f "$BACKUP_DIR/system_media_video/$f" ]; then
        adb push "$BACKUP_DIR/system_media_video/$f" "/system/media/video/$f"
        adb shell chmod 644 "/system/media/video/$f"
        echo "  $f restored"
    else
        echo "  $f not in backup, skipping"
    fi
done

echo "[3/4] Restoring preset videos..."
if [ -d "$BACKUP_DIR/pcMediaPreset" ]; then
    for f in "$BACKUP_DIR/pcMediaPreset/"*.mp4; do
        [ -f "$f" ] || continue
        BASENAME=$(basename "$f")
        adb push "$f" "/sdcard/pcMediaPreset/$BASENAME"
        echo "  $BASENAME restored"
    done
fi

echo "[4/4] Restoring config..."
if [ -f "$BACKUP_DIR/config/init.rockchip.rc" ]; then
    adb push "$BACKUP_DIR/config/init.rockchip.rc" /system/etc/init/init.rockchip.rc
    echo "  init.rockchip.rc restored"
fi

# Remove any custom brightness.rc we may have created
adb shell rm -f /system/etc/init/brightness.rc 2>/dev/null || true

echo ""
echo "Rebooting..."
adb shell reboot

echo ""
echo "=== Factory restore complete ==="
echo "The display should return to normal within 30-60 seconds."
echo "If it doesn't, perform a PSU power cycle (see README.md)."
