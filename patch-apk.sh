#!/bin/bash
# patch-apk.sh — Patch the HomeUI APK to remove standby brightness dimming
#
# This modifies the two hardcoded changeAppBrightness(50, ...) calls in
# MainActivity.smali to use 255 instead, eliminating the dim standby mode.
#
# Requirements:
#   - java (JDK 11+)
#   - apktool.jar (auto-downloaded if missing)
#   - adb

set -euo pipefail

APKTOOL_JAR="${APKTOOL_JAR:-$HOME/apktool.jar}"
APKTOOL_VERSION="2.10.0"
WORK_DIR="$(mktemp -d)"
BRIGHTNESS="${1:-255}"
BRIGHTNESS_HEX=$(printf '0x%x' "$BRIGHTNESS")

trap "rm -rf $WORK_DIR" EXIT

echo "=== ROG Ryuo IV APK Brightness Patcher ==="
echo "Target brightness: $BRIGHTNESS ($BRIGHTNESS_HEX)"
echo "Working directory: $WORK_DIR"
echo ""

# Check java
if ! command -v java &>/dev/null; then
    echo "Error: java not found. Install with: sudo pacman -S jdk-openjdk"
    exit 1
fi

# Download apktool if missing
if [ ! -f "$APKTOOL_JAR" ]; then
    echo "Downloading apktool v${APKTOOL_VERSION}..."
    curl -L -o "$APKTOOL_JAR" \
        "https://github.com/iBotPeaches/Apktool/releases/download/v${APKTOOL_VERSION}/apktool_${APKTOOL_VERSION}.jar"
fi

# Check ADB
if ! adb get-state >/dev/null 2>&1; then
    echo "Error: No ADB device found."
    exit 1
fi

# Pull APK
echo "--- Step 1: Pull original APK ---"
adb pull /system/app/HomeUI/HomeUI.apk "$WORK_DIR/HomeUI.apk"

# Decompile
echo "--- Step 2: Decompile ---"
java -jar "$APKTOOL_JAR" d "$WORK_DIR/HomeUI.apk" -f -o "$WORK_DIR/HomeUI_patch"

# Find MainActivity.smali
SMALI_FILE=$(find "$WORK_DIR/HomeUI_patch" -name "MainActivity.smali" -path "*/baiyi/*")
if [ -z "$SMALI_FILE" ]; then
    echo "Error: MainActivity.smali not found in decompiled APK"
    exit 1
fi
echo "Found: $SMALI_FILE"

# Verify the brightness values exist
MATCHES=$(grep -c "const/16 v[01], 0x32" "$SMALI_FILE" || true)
echo "Found $MATCHES brightness value(s) to patch"

if [ "$MATCHES" -lt 2 ]; then
    echo "Warning: Expected 2 brightness calls, found $MATCHES."
    echo "The APK may have already been patched or the structure changed."
    grep -n "changeAppBrightness\|0x32" "$SMALI_FILE" | head -20
    echo ""
    echo "Continue anyway? (y/N)"
    read -r CONFIRM
    if [ "$CONFIRM" != "y" ] && [ "$CONFIRM" != "Y" ]; then
        exit 1
    fi
fi

# Patch
echo "--- Step 3: Patch brightness values ---"
sed -i "s/const\/16 v0, 0x32/const\/16 v0, $BRIGHTNESS_HEX/" "$SMALI_FILE"
sed -i "s/const\/16 v1, 0x32/const\/16 v1, $BRIGHTNESS_HEX/" "$SMALI_FILE"

echo "Patched values:"
grep -n "$BRIGHTNESS_HEX" "$SMALI_FILE" | grep "const/16"

# Build patched dex
echo "--- Step 4: Rebuild dex ---"
java -jar "$APKTOOL_JAR" b "$WORK_DIR/HomeUI_patch" -o /tmp/temp_build.apk --no-res 2>/dev/null || true

# Find the patched classes7.dex
PATCHED_DEX=$(find "$WORK_DIR/HomeUI_patch/build" -name "classes7.dex" 2>/dev/null | head -1)
if [ -z "$PATCHED_DEX" ]; then
    echo "Error: Patched classes7.dex not found in build output"
    exit 1
fi

# Inject into original APK
echo "--- Step 5: Inject patched dex ---"
cp "$WORK_DIR/HomeUI.apk" "$WORK_DIR/HomeUI_patched.apk"
cd "$WORK_DIR"
zip -j HomeUI_patched.apk "$PATCHED_DEX"
cd -

# Push to device
echo "--- Step 6: Push to device ---"
echo "Remounting /system..."
adb shell mount -o rw,remount /dev/block/dm-0 /

echo "Checking space..."
adb shell df -h /

echo ""
echo "Pushing patched APK..."
if adb push "$WORK_DIR/HomeUI_patched.apk" /system/app/HomeUI/HomeUI.apk; then
    adb shell chmod 644 /system/app/HomeUI/HomeUI.apk
    adb shell rm -rf /data/dalvik-cache/arm64/system@app@HomeUI@HomeUI.apk*
    echo ""
    echo "Success! Rebooting..."
    adb shell reboot
else
    echo ""
    echo "ERROR: Push failed. Likely no space on /system."
    echo "Free space by removing unused screensavers:"
    echo "  adb shell rm /system/media/video/Screensaver_left.mp4"
    echo "  adb shell rm /system/media/video/Screensaver_right.mp4"
    echo "Then run this script again."
    exit 1
fi

echo ""
echo "Done! Standby mode will now use brightness $BRIGHTNESS/255."
echo ""
echo "If the display doesn't work after reboot, restore the original:"
echo "  adb shell mount -o rw,remount /dev/block/dm-0 /"
echo "  adb push $WORK_DIR/HomeUI.apk /system/app/HomeUI/HomeUI.apk"
echo "  adb shell chmod 644 /system/app/HomeUI/HomeUI.apk"
echo "  adb shell rm -rf /data/dalvik-cache/arm64/system@app@HomeUI@HomeUI.apk*"
echo "  adb shell reboot"
