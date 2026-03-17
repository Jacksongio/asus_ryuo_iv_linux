#!/bin/bash
# encode-video.sh — Encode any video to ASUS ROG Ryuo IV compatible format
#
# The Rockchip SoC in the Ryuo IV requires:
#   - H.264 Main profile, Level 4.1
#   - yuv420p pixel format
#   - 1280x624 resolution (matches preset videos)
#   - 30fps
#   - Silent AAC audio track (required — app expects audio stream)
#   - MP4 container with faststart flag

set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 <input_video> [output_video]"
    echo ""
    echo "Encodes a video to be compatible with the ROG Ryuo IV's Rockchip decoder."
    echo "Output defaults to <input_name>_compat.mp4"
    exit 1
fi

INPUT="$1"
BASENAME="${INPUT%.*}"
OUTPUT="${2:-${BASENAME}_compat.mp4}"

if [ ! -f "$INPUT" ]; then
    echo "Error: Input file '$INPUT' not found"
    exit 1
fi

echo "=== ROG Ryuo IV Video Encoder ==="
echo "Input:  $INPUT"
echo "Output: $OUTPUT"
echo ""

# Show input info
echo "--- Input file info ---"
ffprobe -v quiet -show_format -show_streams "$INPUT" 2>/dev/null | grep -E "codec_name|width|height|duration|bit_rate|r_frame_rate" || true
echo ""

# Encode
echo "--- Encoding ---"
ffmpeg -y -i "$INPUT" \
    -f lavfi -i anullsrc=r=48000:cl=stereo \
    -c:v libx264 -profile:v main -level 4.1 \
    -pix_fmt yuv420p \
    -s 1280x624 \
    -b:v 1600k \
    -r 30 \
    -c:a aac -b:a 2k \
    -shortest \
    -movflags +faststart \
    "$OUTPUT"

echo ""
echo "--- Output file info ---"
ls -lh "$OUTPUT"
echo ""

SIZE=$(stat -f%z "$OUTPUT" 2>/dev/null || stat -c%s "$OUTPUT")
if [ "$SIZE" -gt 3000000 ]; then
    echo "WARNING: Output is $(( SIZE / 1048576 ))MB. Files pushed to /system must be <3MB."
    echo "         For /sdcard/pcMediaPreset/ there is more room, but keep under 15MB."
fi

echo ""
echo "Done! Next steps:"
echo "  ./scripts/swap-video.sh $OUTPUT"
