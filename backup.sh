#!/bin/bash
# backup.sh — Backup all original video files and APKs from the Ryuo IV
#
# Run this BEFORE making any modifications. These files are needed to
# restore the cooler to factory state.

set -euo pipefail

BACKUP_DIR="${1:-ryuo_iv_backup_$(date +%Y%m%d_%H%M%S)}"
mkdir -p "$BACKUP_DIR"

if ! adb get-state >/dev/null 2>&1; then
    echo "Error: No ADB device found."
    exit 1
fi

echo "=== ROG Ryuo IV Factory Backup ==="
echo "Backup directory: $BACKUP_DIR"
echo ""

echo "[1/5] Backing up system videos..."
mkdir -p "$BACKUP_DIR/system_media_video"
adb pull /system/media/video/ "$BACKUP_DIR/system_media_video/" 2>/dev/null || {
    echo "  Pulling individual files..."
    for f in Screensaver.mp4 Screensaver_left.mp4 Screensaver_right.mp4 standby.mp4; do
        adb pull "/system/media/video/$f" "$BACKUP_DIR/system_media_video/$f" 2>/dev/null || echo "  Skipped: $f (not found)"
    done
}

echo "[2/5] Backing up preset videos..."
mkdir -p "$BACKUP_DIR/pcMediaPreset"
adb pull /sdcard/pcMediaPreset/ "$BACKUP_DIR/pcMediaPreset/" 2>/dev/null || echo "  No presets found"

echo "[3/5] Backing up APKs..."
mkdir -p "$BACKUP_DIR/apks"
adb pull /system/app/HomeUI/HomeUI.apk "$BACKUP_DIR/apks/HomeUI.apk"
adb pull /system/priv-app/SerialService/SerialService.apk "$BACKUP_DIR/apks/SerialService.apk"

echo "[4/5] Backing up config..."
mkdir -p "$BACKUP_DIR/config"
adb pull /data/user/0/com.baiyi.homeui.hshomeui/shared_prefs/hs_home_share.xml "$BACKUP_DIR/config/" 2>/dev/null || true
adb shell cat /system/etc/init/init.rockchip.rc > "$BACKUP_DIR/config/init.rockchip.rc"

echo "[5/5] Recording system info..."
{
    echo "Backup date: $(date)"
    echo "Firmware: $(adb shell getprop ro.build.display.id)"
    echo "Android: $(adb shell getprop ro.build.version.release)"
    echo "Model: $(adb shell getprop ro.product.model)"
    echo "HomeUI version: $(adb shell dumpsys package com.baiyi.homeui.hshomeui | grep versionName | head -1)"
    echo "SerialService version: $(adb shell dumpsys package com.baiyi.service.serialservice.serialdataservice | grep versionName | head -1)"
} > "$BACKUP_DIR/system_info.txt"

echo ""
echo "=== Backup complete ==="
echo ""
ls -laR "$BACKUP_DIR/"
echo ""
echo "Total size: $(du -sh "$BACKUP_DIR" | cut -f1)"
echo ""
echo "IMPORTANT: Keep this backup safe. You'll need it to restore to factory state."
echo "Restore with: ./scripts/restore.sh $BACKUP_DIR"
