#!/bin/bash
# recon.sh — Dump system information from the ROG Ryuo IV embedded Android
#
# Useful for debugging, reverse engineering, or documenting a new firmware version.

set -euo pipefail

OUTPUT_DIR="${1:-ryuo_iv_recon_$(date +%Y%m%d_%H%M%S)}"
mkdir -p "$OUTPUT_DIR"

if ! adb get-state >/dev/null 2>&1; then
    echo "Error: No ADB device found."
    exit 1
fi

echo "=== ROG Ryuo IV Reconnaissance ==="
echo "Output directory: $OUTPUT_DIR"
echo ""

echo "[1/12] System properties..."
adb shell getprop > "$OUTPUT_DIR/getprop.txt"

echo "[2/12] Build info..."
{
    echo "--- Key Properties ---"
    adb shell getprop ro.build.display.id
    adb shell getprop ro.build.version.release
    adb shell getprop ro.product.model
    adb shell getprop ro.product.manufacturer
    adb shell getprop ro.build.version.sdk
    echo ""
    echo "--- All Baiyi/ASUS properties ---"
    adb shell getprop | grep -i "baiyi\|asus\|media\|video\|display\|screen\|rockchip"
} > "$OUTPUT_DIR/build_info.txt"

echo "[3/12] Package list..."
adb shell pm list packages -f > "$OUTPUT_DIR/packages.txt"

echo "[4/12] HomeUI package info..."
adb shell dumpsys package com.baiyi.homeui.hshomeui > "$OUTPUT_DIR/homeui_package.txt"

echo "[5/12] SerialService package info..."
adb shell dumpsys package com.baiyi.service.serialservice.serialdataservice > "$OUTPUT_DIR/serialservice_package.txt"

echo "[6/12] Running processes..."
adb shell ps -A > "$OUTPUT_DIR/processes.txt"

echo "[7/12] Running services..."
adb shell dumpsys activity services > "$OUTPUT_DIR/services.txt"

echo "[8/12] Mount points..."
adb shell mount > "$OUTPUT_DIR/mounts.txt"

echo "[9/12] Disk usage..."
adb shell df -h > "$OUTPUT_DIR/disk_usage.txt"

echo "[10/12] Video files..."
adb shell find / -name "*.mp4" -o -name "*.gif" -o -name "*.png" -o -name "*.jpg" -o -name "*.webm" 2>/dev/null > "$OUTPUT_DIR/media_files.txt"

echo "[11/12] Filesystem layout..."
{
    echo "--- /system/media/video/ ---"
    adb shell ls -la /system/media/video/
    echo ""
    echo "--- /sdcard/pcMediaPreset/ ---"
    adb shell ls -la /sdcard/pcMediaPreset/
    echo ""
    echo "--- /sdcard/pcMedia/ ---"
    adb shell ls -la /sdcard/pcMedia/
    echo ""
    echo "--- /system/app/ ---"
    adb shell ls -la /system/app/
    echo ""
    echo "--- /system/priv-app/ ---"
    adb shell ls -la /system/priv-app/
    echo ""
    echo "--- HomeUI shared_prefs ---"
    adb shell cat /data/user/0/com.baiyi.homeui.hshomeui/shared_prefs/hs_home_share.xml
    echo ""
    echo "--- init.rockchip.rc ---"
    adb shell cat /system/etc/init/init.rockchip.rc
    echo ""
    echo "--- Backlight ---"
    adb shell cat /sys/devices/platform/backlight/backlight/backlight/brightness
    adb shell cat /sys/devices/platform/backlight/backlight/backlight/max_brightness 2>/dev/null || echo "max_brightness not available"
} > "$OUTPUT_DIR/filesystem.txt"

echo "[12/12] Recent logs (last 200 lines)..."
adb shell tail -200 /sdcard/catchlog/log/home_log.txt > "$OUTPUT_DIR/home_log_tail.txt" 2>/dev/null || true
adb shell tail -200 /sdcard/catchlog/log/hidserver_log.txt > "$OUTPUT_DIR/hidserver_log_tail.txt" 2>/dev/null || true

echo ""
echo "=== Recon complete ==="
echo "Files saved to: $OUTPUT_DIR/"
ls -la "$OUTPUT_DIR/"
echo ""
echo "To pull APKs for decompilation:"
echo "  adb pull /system/app/HomeUI/HomeUI.apk $OUTPUT_DIR/"
echo "  adb pull /system/priv-app/SerialService/SerialService.apk $OUTPUT_DIR/"
