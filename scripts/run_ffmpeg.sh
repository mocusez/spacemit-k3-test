#!/bin/bash
# FFmpeg Encode Benchmark — tests RVV SIMD for multimedia / RPi5 comparison
#
# The K3 also has hardware H.264/H.265 4K60 encode (VPU).
# This script benchmarks BOTH software (libx264/libx265, uses RVV) and
# hardware encode (if available via V4L2/FFmpeg hwaccel).
#
# Run on the K3 device via SSH
set -euo pipefail

RESULT_DIR="$(dirname "$0")/../results/phase7_system"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/ffmpeg_${TIMESTAMP}.log"
WORK_DIR="/tmp/ffmpeg_bench_$$"
mkdir -p "$WORK_DIR"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }
record_temp() { echo "Temperature: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null || echo 'N/A')" | tee -a "$LOG"; }

log "=== FFmpeg Encode Benchmark ==="
log "Host: $(hostname), Date: $(date)"

if ! command -v ffmpeg &>/dev/null; then
    log "ERROR: ffmpeg not found. Install: apt install ffmpeg"
    exit 1
fi

FFMPEG_VER=$(ffmpeg -version 2>&1 | head -1)
log "FFmpeg: $FFMPEG_VER"
record_temp

# --- Generate test source: synthetic 1080p and 4K video ---
# Use lavfi testsrc — no file needed, generated on the fly
log ""
log "--- Generating synthetic test sources ---"

# 1080p, 300 frames (10 sec @ 30fps)
log "Creating 1080p test source (300 frames)..."
ffmpeg -y -f lavfi -i "testsrc2=size=1920x1080:rate=30:duration=10" \
    -c:v rawvideo -pix_fmt yuv420p \
    "$WORK_DIR/src_1080p.yuv" 2>&1 | tail -3 | tee -a "$LOG"

# 4K, 150 frames (5 sec @ 30fps) — smaller for time
log "Creating 4K test source (150 frames)..."
ffmpeg -y -f lavfi -i "testsrc2=size=3840x2160:rate=30:duration=5" \
    -c:v rawvideo -pix_fmt yuv420p \
    "$WORK_DIR/src_4k.yuv" 2>&1 | tail -3 | tee -a "$LOG"

# --- Helper: run ffmpeg encode and report fps + time ---
bench_encode() {
    local label="$1" input="$2" width="$3" height="$4" frames="$5"
    shift 5
    local extra_args=("$@")

    log ""
    log "[$label]"
    local out="$WORK_DIR/out_$(echo "$label" | tr ' /' '__').mp4"
    local start_ns end_ns elapsed_ms fps

    start_ns=$(date +%s%N)
    ffmpeg -y \
        -f rawvideo -pix_fmt yuv420p -video_size "${width}x${height}" -framerate 30 \
        -i "$input" \
        "${extra_args[@]}" \
        -frames:v "$frames" \
        "$out" 2>&1 | tee -a "$LOG"
    end_ns=$(date +%s%N)

    elapsed_ms=$(( (end_ns - start_ns) / 1000000 ))
    fps=$(echo "scale=1; $frames * 1000 / $elapsed_ms" | bc 2>/dev/null || echo "?")
    log "  => $frames frames in ${elapsed_ms}ms = ${fps} fps"
    rm -f "$out"
}

# --- 1. Software H.264 (libx264) ---
log ""
log "=============================="
log "--- 1. H.264 (libx264, software) ---"
log "=============================="

bench_encode "1080p libx264 ultrafast" \
    "$WORK_DIR/src_1080p.yuv" 1920 1080 300 \
    -c:v libx264 -preset ultrafast -crf 23

bench_encode "1080p libx264 medium" \
    "$WORK_DIR/src_1080p.yuv" 1920 1080 300 \
    -c:v libx264 -preset medium -crf 23

bench_encode "4K libx264 ultrafast" \
    "$WORK_DIR/src_4k.yuv" 3840 2160 150 \
    -c:v libx264 -preset ultrafast -crf 23

# --- 2. Software H.265 (libx265) ---
log ""
log "=============================="
log "--- 2. H.265/HEVC (libx265, software) ---"
log "=============================="

if ffmpeg -encoders 2>/dev/null | grep -q libx265; then
    bench_encode "1080p libx265 ultrafast" \
        "$WORK_DIR/src_1080p.yuv" 1920 1080 300 \
        -c:v libx265 -preset ultrafast -crf 28

    bench_encode "4K libx265 ultrafast" \
        "$WORK_DIR/src_4k.yuv" 3840 2160 150 \
        -c:v libx265 -preset ultrafast -crf 28
else
    log "libx265 not available. Install: apt install libx265-dev"
fi

# --- 3. Hardware encode (VPU) ---
log ""
log "=============================="
log "--- 3. Hardware VPU Encode ---"
log "=============================="

log "Available hardware encoders:"
ffmpeg -encoders 2>/dev/null | grep -E "(h264|hevc|h265)" | tee -a "$LOG"

# Try V4L2 M2M (common on SoC)
if ffmpeg -encoders 2>/dev/null | grep -q h264_v4l2m2m; then
    bench_encode "1080p h264_v4l2m2m (HW)" \
        "$WORK_DIR/src_1080p.yuv" 1920 1080 300 \
        -c:v h264_v4l2m2m -b:v 10M

    bench_encode "4K h264_v4l2m2m (HW)" \
        "$WORK_DIR/src_4k.yuv" 3840 2160 150 \
        -c:v h264_v4l2m2m -b:v 30M
else
    log "V4L2 M2M H.264 encoder not available in FFmpeg build"
fi

# --- 4. A100 core comparison ---
log ""
log "=============================="
log "--- 4. X100 vs A100 Core Comparison ---"
log "=============================="

if command -v ai &>/dev/null; then
    log "[A100] 1080p libx264 ultrafast:"
    ai ffmpeg -y \
        -f rawvideo -pix_fmt yuv420p -video_size 1920x1080 -framerate 30 \
        -i "$WORK_DIR/src_1080p.yuv" \
        -c:v libx264 -preset ultrafast -crf 23 \
        -frames:v 300 /dev/null 2>&1 | tee -a "$LOG"
else
    log "ai command not available, skipping A100 comparison"
fi

# --- 5. Decode benchmark ---
log ""
log "=============================="
log "--- 5. H.264 Decode (software) ---"
log "=============================="

# First encode a reference file
log "Encoding reference H.264 file..."
ffmpeg -y \
    -f lavfi -i "testsrc2=size=1920x1080:rate=30:duration=30" \
    -c:v libx264 -preset ultrafast -crf 23 \
    "$WORK_DIR/ref_1080p_30s.mp4" 2>&1 | tail -3 | tee -a "$LOG"

log "Decoding reference file (900 frames):"
START_NS=$(date +%s%N)
ffmpeg -y -i "$WORK_DIR/ref_1080p_30s.mp4" \
    -f null - 2>&1 | tee -a "$LOG"
END_NS=$(date +%s%N)
ELAPSED_MS=$(( (END_NS - START_NS) / 1000000 ))
DECODE_FPS=$(echo "scale=1; 900 * 1000 / $ELAPSED_MS" | bc 2>/dev/null || echo "?")
log "  1080p H.264 decode: 900 frames / ${ELAPSED_MS}ms = ${DECODE_FPS} fps"

record_temp
rm -rf "$WORK_DIR"
log ""
log "=== FFmpeg Benchmark Complete ==="
log "Results saved to: $LOG"
