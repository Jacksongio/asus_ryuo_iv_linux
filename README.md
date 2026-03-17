# ROG Ryuo IV 360 ARGB — Linux LCD Control via ADB

> **First documented method for controlling the ASUS ROG Ryuo IV 360 ARGB AIO cooler's 6.67" AMOLED display from Linux without ASUS InfoHub.**

The ASUS ROG Ryuo IV 360 ARGB ships with a 2K (2240×1080) curved AMOLED display that ASUS officially supports only through their Windows-only **InfoHub** application. This project documents the reverse-engineered internals of the embedded Android system powering that display and provides reproducible scripts for customizing it entirely from Linux via ADB.

## Table of Contents

- [Discovery Summary](#discovery-summary)
- [Architecture](#architecture)
- [Prerequisites](#prerequisites)
- [Quick Start — Swap the Display Video](#quick-start--swap-the-display-video)
- [Detailed Findings](#detailed-findings)
- [File System Map](#file-system-map)
- [Display Modes](#display-modes)
- [Brightness Fix](#brightness-fix)
- [APK Patching (Permanent Brightness Fix)](#apk-patching-permanent-brightness-fix)
- [Serial Protocol](#serial-protocol)
- [Troubleshooting](#troubleshooting)
- [Scripts Reference](#scripts-reference)
- [Known Limitations](#known-limitations)
- [Contributing](#contributing)

---

## Discovery Summary

The Ryuo IV's LCD is **not** a standard USB HID device like the older Ryujin II/III series. It is a fully embedded **Android 13 system** running on a **Rockchip SoC** (device codename `cm16`), connected to the host PC via USB and exposing an **ADB (Android Debug Bridge) interface**. The display is driven by a custom launcher app built by **Baiyi** (白蚁), a Chinese OEM contracted by ASUS.

Key facts:
- **SoC**: Rockchip (manufacturer: `rockchip`, model: `cm16`)
- **Android version**: 13 (API 33)
- **Firmware ID**: `V1.0.7`
- **Display resolution**: 2240×1080 @ 160dpi, landscape
- **Root access**: Full root shell via `adb shell` (no rooting required)
- **Vendor packages**:
  - `com.baiyi.homeui.hshomeui` (v1.7.2) — Home launcher / display app
  - `com.baiyi.service.serialservice.serialdataservice` (v1.3.8) — Serial communication service
  - `com.baiyi.app.factorymode` — Factory test mode

---

## Architecture

```
┌─────────────────────────────────────────────────────┐
│                    Host PC (Linux)                   │
│                                                     │
│  adb push/pull ◄──── USB ────► ADB Interface        │
└─────────────────────────────────────────────────────┘
                         │
                         ▼
┌─────────────────────────────────────────────────────┐
│           Embedded Android 13 (Rockchip cm16)       │
│                                                     │
│  ┌─────────────────────────────────────────────┐    │
│  │  com.baiyi.homeui.hshomeui (HomeUI)         │    │
│  │  - Plays videos on the AMOLED display       │    │
│  │  - Reads from /sdcard/pcMediaPreset/        │    │
│  │  - Reads from /sdcard/pcMedia/              │    │
│  │  - Falls back to /system/media/video/       │    │
│  │  - Brightness controlled per-mode           │    │
│  └──────────────┬──────────────────────────────┘    │
│                 │ binds                              │
│  ┌──────────────▼──────────────────────────────┐    │
│  │  com.baiyi.service.serialservice (Serial)   │    │
│  │  - UART to cooler MCU (pump/fan/temp)       │    │
│  │  - Receives commands from InfoHub via HID   │    │
│  │  - Broadcasts BY_PC_ON / BY_PC_OFF          │    │
│  │  - Sends 'conn' heartbeat every 3 seconds   │    │
│  └─────────────────────────────────────────────┘    │
│                                                     │
│  Display: 2240x1080 AMOLED @ 160dpi (landscape)    │
│  Root filesystem: /dev/block/dm-0 (ext4, ~833MB)   │
│  User storage: /sdcard/ (writable, plenty of space) │
└─────────────────────────────────────────────────────┘
```

---

## Prerequisites

**Arch Linux** (other distros should work with equivalent packages):

```bash
sudo pacman -S android-tools ffmpeg
```

Verify ADB sees the device:

```bash
adb devices
# Should show a device (e.g., "XXXXXXXXX  device")

adb shell
# Should drop you into a root shell: "cm16:/ #"
```

If `adb devices` shows nothing, check `lsusb` for ASUS vendor ID `0b05` or a generic Android ADB descriptor. You may need a udev rule:

```bash
echo 'SUBSYSTEM=="usb", ATTR{idVendor}=="0b05", MODE="0666", GROUP="adbusers"' | \
  sudo tee /etc/udev/rules.d/51-android.rules
sudo udevadm control --reload-rules
```

> **Note**: The ADB interface is available after firmware has been flashed at least once via InfoHub on Windows. If you've never set up the cooler, you may need to do the initial firmware flash from Windows (even in a VM with USB passthrough) before ADB becomes accessible.

---

## Quick Start — Swap the Display Video

The fastest way to get your own content on the display:

```bash
# 1. Encode your video to match the cooler's expected format
./scripts/encode-video.sh my_animation.mp4

# 2. Swap it onto the cooler
./scripts/swap-video.sh my_animation_compat.mp4

# 3. (Optional) Fix standby brightness
./scripts/fix-brightness.sh
```

Or manually:

```bash
# Encode to Rockchip-compatible format
ffmpeg -i my_video.mp4 \
  -f lavfi -i anullsrc=r=48000:cl=stereo \
  -c:v libx264 -profile:v main -level 4.1 \
  -pix_fmt yuv420p -s 1280x624 -b:v 1600k -r 30 \
  -c:a aac -b:a 2k -shortest -movflags +faststart \
  my_video_compat.mp4

# Push as the active preset
adb push my_video_compat.mp4 /sdcard/pcMediaPreset/RYUO_IV_HW_Info_04.mp4

# Push as the standby video (requires remount)
adb shell mount -o rw,remount /dev/block/dm-0 /
adb shell rm /system/media/video/standby.mp4
adb push my_video_compat.mp4 /system/media/video/standby.mp4
adb shell chmod 644 /system/media/video/standby.mp4
adb shell reboot
```

---

## Detailed Findings

### How We Got In

The Ryuo IV shows up as an **ADB Interface** in device managers. On Linux, `adb devices` detects it immediately. Running `adb shell` drops into a **root shell** on the embedded Android — no unlocking, no rooting required. The device codename is `cm16`.

### System Properties

| Property | Value |
|----------|-------|
| `ro.build.display.id` | V1.0.7 |
| `ro.build.version.release` | 13 |
| `ro.product.model` | cm16 |
| `ro.product.manufacturer` | rockchip |
| Display | 2240×1080 @ 160dpi, landscape |
| CPU ABI | arm64-v8a |

### Installed Packages

The system runs a minimal Android with these vendor-specific packages:

| Package | Version | Location | Purpose |
|---------|---------|----------|---------|
| `com.baiyi.homeui.hshomeui` | 1.7.2 | `/system/app/HomeUI/HomeUI.apk` | Home launcher, video playback |
| `com.baiyi.service.serialservice.serialdataservice` | 1.3.8 | `/system/priv-app/SerialService/SerialService.apk` | Serial comm to cooler MCU |
| `com.baiyi.app.factorymode` | — | `/system/app/` | Factory testing |
| `android.rockchip.update.service` | — | `/system/` | OTA firmware updates |

All vendor packages share the `android.uid.system` (UID 1000) user and have full system permissions.

---

## File System Map

### Video Files

| Path | Purpose | Writable | Notes |
|------|---------|----------|-------|
| `/system/media/video/Screensaver.mp4` | Main screensaver (fullscreen) | Requires remount | 18.4MB, plays during mode transitions |
| `/system/media/video/Screensaver_left.mp4` | Left panel (split-screen mode) | Requires remount | 16.3MB |
| `/system/media/video/Screensaver_right.mp4` | Right panel (split-screen mode) | Requires remount | 8.6MB |
| `/system/media/video/standby.mp4` | Standby/boot animation | Requires remount | Plays at boot before serial connection |
| `/sdcard/pcMediaPreset/RYUO_IV_HW_Info_01-05.mp4` | Preset HW info animations | Yes | Pushed by firmware, ~2-15MB each |
| `/sdcard/pcMedia/` | User custom content | Yes | Empty by default, used by InfoHub |
| `/sdcard/animation.mp4` | User-uploaded animation | Yes | Custom content slot |

### Configuration

| Path | Purpose |
|------|---------|
| `/data/user/0/com.baiyi.homeui.hshomeui/shared_prefs/hs_home_share.xml` | App config (brightness only) |
| `/sdcard/catchlog/log/home_log.txt` | HomeUI debug log (~37MB) |
| `/sdcard/catchlog/log/hidserver_log.txt` | Serial service debug log (~45MB) |

### System Partition

The root filesystem (`/dev/block/dm-0`) is **833MB with almost no free space**. To write to `/system`, you must:

1. Remount: `mount -o rw,remount /dev/block/dm-0 /`
2. Free space by removing unused screensavers if needed
3. Re-lock when done (or reboot)

The `/sdcard` partition has ample free space and is always writable.

---

## Display Modes

The HomeUI app cycles through these modes based on serial commands from the PC:

### Standby Mode
- **Triggered**: On boot, before serial connection established; on serial disconnect
- **Video source**: `/system/media/video/standby.mp4`
- **Brightness**: Hardcoded to **50/255** (dim) — see [Brightness Fix](#brightness-fix)
- **Behavior**: Loops the standby video, clears all UI overlays

### Preset Mode
- **Triggered**: When serial `conn` heartbeat is active (PC connected, InfoHub not running)
- **Video source**: `/sdcard/pcMediaPreset/RYUO_IV_HW_Info_XX.mp4`
- **Brightness**: **217/255** (configurable via `hs_home_share.xml`)
- **Behavior**: Loops preset videos ~10 seconds each, cycles through playlist. Occasionally flashes `Screensaver.mp4` between cycles.

### Custom Media Mode
- **Triggered**: Via InfoHub serial commands (cmdType other than `conn`)
- **Video source**: `/sdcard/pcMedia/`
- **Behavior**: Plays user-uploaded content. Needs further reverse engineering of serial protocol to trigger from Linux.

### Split-Screen Mode
- **Video sources**: `Screensaver_left.mp4` + `Screensaver_right.mp4`
- **Behavior**: Displays two videos side-by-side on the curved screen

---

## Brightness Fix

### Problem

Standby mode hardcodes display brightness to 50/255, making custom standby videos appear very dim.

### Quick Fix (Temporary)

```bash
adb shell "echo 255 > /sys/devices/platform/backlight/backlight/backlight/brightness"
```

This resets on reboot or when the app changes modes.

### Persistent Fix (init.rc)

```bash
adb shell mount -o rw,remount /dev/block/dm-0 /

# Append brightness override to the Rockchip init script
adb shell 'cat >> /system/etc/init/init.rockchip.rc << EOF

on property:sys.boot_completed=1
    write /sys/devices/platform/backlight/backlight/backlight/brightness 255
EOF'

adb shell reboot
```

### Permanent Fix (APK Patch)

See [APK Patching](#apk-patching-permanent-brightness-fix) to change the hardcoded brightness value from 50 to 255 in the HomeUI app itself.

---

## APK Patching (Permanent Brightness Fix)

The HomeUI APK contains two hardcoded `changeAppBrightness(50, this)` calls that dim the display in standby mode. Patching changes them to 255.

### Requirements

```bash
sudo pacman -S android-tools
# Download apktool
curl -L -o ~/apktool.jar https://github.com/iBotPeaches/Apktool/releases/download/v2.10.0/apktool_2.10.0.jar
```

### Patch Process

```bash
# 1. Pull the APK
adb pull /system/app/HomeUI/HomeUI.apk

# 2. Decompile
java -jar ~/apktool.jar d HomeUI.apk -f -o HomeUI_patch

# 3. Find the brightness calls
grep -n "changeAppBrightness" $(find HomeUI_patch -name "MainActivity.smali")
# Output shows two locations in smali_classes7

# 4. Patch both brightness values from 0x32 (50) to 0xff (255)
SMALI_FILE=$(find HomeUI_patch -name "MainActivity.smali" -path "*/baiyi/*")
sed -i 's/const\/16 v0, 0x32/const\/16 v0, 0xff/' "$SMALI_FILE"
sed -i 's/const\/16 v1, 0x32/const\/16 v1, 0xff/' "$SMALI_FILE"

# 5. Verify
grep -n "0xff" "$SMALI_FILE" | grep "const/16"

# 6. Build patched dex (skip resource compilation)
java -jar ~/apktool.jar b HomeUI_patch -o /tmp/temp.apk --no-res 2>/dev/null || true

# 7. Inject patched dex into original APK
cp HomeUI.apk HomeUI_patched.apk
zip -j HomeUI_patched.apk HomeUI_patch/build/apk/classes7.dex

# 8. Free space on /system (delete unused screensavers)
adb shell mount -o rw,remount /dev/block/dm-0 /
adb shell rm /system/media/video/Screensaver_left.mp4
adb shell rm /system/media/video/Screensaver_right.mp4

# 9. Push patched APK
adb push HomeUI_patched.apk /system/app/HomeUI/HomeUI.apk
adb shell chmod 644 /system/app/HomeUI/HomeUI.apk
adb shell rm -rf /data/dalvik-cache/arm64/system@app@HomeUI@HomeUI.apk*
adb shell reboot
```

> **Warning**: If the patched APK causes boot loops, restore the original:
> ```bash
> adb shell mount -o rw,remount /dev/block/dm-0 /
> adb push HomeUI.apk /system/app/HomeUI/HomeUI.apk
> adb shell chmod 644 /system/app/HomeUI/HomeUI.apk
> adb shell rm -rf /data/dalvik-cache/arm64/system@app@HomeUI@HomeUI.apk*
> adb shell reboot
> ```

---

## Serial Protocol

The `SerialService` communicates with the cooler's MCU and the PC's InfoHub software via a serial/HID bridge. Messages are structured as:

```
SerialData {
  requestState: 'POST',
  cmdType: 'conn',          // heartbeat — sent every 3 seconds
  version: '1',
  dataHeader: {
    SeqNumber: <incrementing>,
    AckNumber: -1,
    ContentLength: -1,
    ContentType: '-1',
    FileName: '-1',
    FileSize: -1,
    ContentRange: -1,
    Counter: -1,
    Date: <unix_timestamp_ms>,
    msgId: -1
  },
  dataContent: ''
}
```

### Known cmdTypes

| cmdType | Purpose |
|---------|---------|
| `conn` | Heartbeat / keep-alive from PC |
| (others TBD) | Mode switching, file transfer, etc. |

### Broadcast Intents

The SerialService listens for these broadcasts:

| Intent | Purpose |
|--------|---------|
| `android.intent.action.BY_PC_ON` | InfoHub connected on PC |
| `android.intent.action.BY_PC_OFF` | InfoHub disconnected on PC |

```bash
# Simulate InfoHub connection
adb shell am broadcast -a android.intent.action.BY_PC_ON

# Simulate InfoHub disconnection
adb shell am broadcast -a android.intent.action.BY_PC_OFF
```

---

## Troubleshooting

### Black Screen After Video Swap

The video codec or container format is incompatible with the Rockchip hardware decoder. Re-encode:

```bash
ffmpeg -i your_video.mp4 \
  -f lavfi -i anullsrc=r=48000:cl=stereo \
  -c:v libx264 -profile:v main -level 4.1 \
  -pix_fmt yuv420p -s 1280x624 -b:v 1600k -r 30 \
  -c:a aac -b:a 2k -shortest -movflags +faststart \
  output_compat.mp4
```

**Required specs**: H.264 Main profile, yuv420p, 1280×624, 30fps, with a silent AAC audio track.

### White Flashing Screen

The standby.mp4 file is empty (0 bytes) or corrupt. Replace it with a valid video:

```bash
adb shell mount -o rw,remount /dev/block/dm-0 /
adb shell cp /sdcard/pcMediaPreset/RYUO_IV_HW_Info_05.mp4 /system/media/video/standby.mp4
adb shell reboot
```

### "No Space Left on Device" When Pushing to /system

The 833MB system partition is nearly full. Free space by removing unused screensaver files:

```bash
adb shell mount -o rw,remount /dev/block/dm-0 /
adb shell rm /system/media/video/Screensaver_left.mp4   # Frees 16MB
adb shell rm /system/media/video/Screensaver_right.mp4  # Frees 8.6MB
adb shell rm /system/media/video/Screensaver.mp4        # Frees 18.4MB (last resort)
adb shell df -h /
```

### Screen Stuck After force-stop

The app enters standby mode on restart, which is dimmer. Wait ~15 seconds for the serial heartbeat to re-establish preset mode. If stuck, reboot:

```bash
adb shell reboot
```

### Nuclear Recovery — PSU Power Cycle

If `adb shell reboot` doesn't work or the device becomes unresponsive:

1. Shut down your PC
2. Flip the PSU switch OFF
3. Press the PC power button to drain residual power
4. Flip the PSU switch back ON
5. Boot normally

This hard-resets the embedded Android and always restores the display.

---

## Scripts Reference

| Script | Purpose |
|--------|---------|
| `scripts/encode-video.sh` | Encode any video to Rockchip-compatible format |
| `scripts/swap-video.sh` | Push encoded video to standby + preset slots |
| `scripts/fix-brightness.sh` | Set display to max brightness (temporary) |
| `scripts/persist-brightness.sh` | Write init.rc brightness override (survives reboot) |
| `scripts/patch-apk.sh` | Full APK brightness patch workflow |
| `scripts/recon.sh` | Dump all system info for debugging/exploration |
| `scripts/backup.sh` | Backup all original video files and APKs |
| `scripts/restore.sh` | Restore everything to factory state |

---

## Known Limitations

1. **Custom Media mode** (`/sdcard/pcMedia/`) requires InfoHub serial commands to activate. The `cmdType` values beyond `conn` need further reverse engineering (decompile the SerialService APK with jadx).

2. **Split-screen mode** control is not yet documented. Likely requires specific serial commands.

3. **Hardware info overlay** (CPU temp, fan speed, etc.) is rendered by the app using data from the serial service. Replicating this on Linux would require sending the right serial data format.

4. **Video duration**: The app's media handler restarts playback every ~10 seconds for presets. Videos longer than 10 seconds play once then the handler may conflict on re-initialization. Keep custom videos ≤10 seconds for preset slot, or use standby slot (which loops independently).

5. **The `/system` partition** is extremely space-constrained (~833MB, nearly full). Custom standby videos must be small (~1-3MB). Use `/sdcard/pcMediaPreset/` for larger files.

6. **APK signature**: Patched APKs may fail signature verification on some firmware versions. The system currently accepts unsigned/re-signed APKs due to the `DEBUGGABLE` flag.

---

## Contributing

This is an active reverse-engineering effort. Key areas that need work:

- [ ] Full serial protocol documentation (decompile `SerialService.apk`)
- [ ] Custom Media mode activation from Linux
- [ ] Split-screen mode control
- [ ] Hardware monitoring data injection (fake sensor data to display CPU temp, etc.)
- [ ] Persistent brightness without APK patching
- [ ] scrcpy / screen mirroring as an alternative display method
- [ ] Fully custom HomeUI replacement app

Pull the APKs for analysis:

```bash
adb pull /system/app/HomeUI/HomeUI.apk
adb pull /system/priv-app/SerialService/SerialService.apk
jadx HomeUI.apk -d HomeUI_src
jadx SerialService.apk -d SerialService_src
```

---

## License

MIT

---

## Acknowledgments

- Reverse engineering performed on Arch Linux using only `adb`, `ffmpeg`, `jadx`, and `apktool`
- No Windows installation was required for any of the documented procedures
- The embedded Android grants root access by default — no exploits were used



# PERSIST BRIGHTNESS DUAL-BOOT
```bash
adb shell mount -o rw,remount /dev/block/dm-0 /

adb shell 'cat >> /system/etc/init/init.rockchip.rc << EOF

on property:sys.boot_completed=1
    write /sys/devices/platform/backlight/backlight/backlight/brightness 255
EOF'

adb shell cat /system/etc/init/init.rockchip.rc

adb shell reboot
```