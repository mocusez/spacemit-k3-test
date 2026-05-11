#!/bin/bash
# Phase 3: Memory Subsystem Tests (STREAM, cache latency)
# Run on the K3 device via SSH
set -euo pipefail

RESULT_DIR="$(dirname "$0")/../results/phase3_memory"
BUILD_DIR="/tmp/k3_test_build"
mkdir -p "$RESULT_DIR" "$BUILD_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/phase3_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }
record_temp() { echo "Temperature: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null || echo 'N/A')" | tee -a "$LOG"; }
drop_caches() { sync && echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true; }

log "=== Phase 3: Memory Subsystem Tests ==="
log "Host: $(hostname), Date: $(date)"
record_temp

STREAM_SRC=""
if [ -f "$HOME/git/STREAM/stream.c" ]; then
    STREAM_SRC="$HOME/git/STREAM/stream.c"
elif [ -f "/opt/STREAM/stream.c" ]; then
    STREAM_SRC="/opt/STREAM/stream.c"
fi

# --- 1. STREAM Benchmark ---
log ""
log "--- 1. STREAM Benchmark ---"

if [ -n "$STREAM_SRC" ]; then
    run_stream() {
        local threads="$1" label="$2" array_size="${3:-10000000}"
        log "[$label] STREAM: threads=$threads, STREAM_ARRAY_SIZE=$array_size"
        drop_caches

        gcc -O2 -march=rv64gcv -fopenmp \
            -DSTREAM_ARRAY_SIZE=$array_size -DNTIMES=10 \
            -o "$BUILD_DIR/stream_${threads}_${array_size}" "$STREAM_SRC" -lm

        OMP_NUM_THREADS=$threads "$BUILD_DIR/stream_${threads}_${array_size}" 2>&1 | tee -a "$LOG"
    }

    # X100 tests
    run_stream 1 "X100 1-core" 10000000
    run_stream 8 "X100 8-core" 10000000

    # A100 tests
    if command -v ai &>/dev/null; then
        log ""
        log "A100 STREAM tests:"
        for threads in 1 8; do
            log "[A100 ${threads}-core] STREAM:"
            drop_caches
            OMP_NUM_THREADS=$threads ai "$BUILD_DIR/stream_${threads}_10000000" 2>&1 | tee -a "$LOG"
        done
    fi

    # Cache hierarchy probing with different array sizes
    log ""
    log "--- Cache Hierarchy Probing (different array sizes) ---"
    for size in 8000 32000 500000 2000000 10000000; do
        run_stream 1 "X100 cache-probe" $size
    done
else
    log "WARNING: STREAM not found. Install: git clone https://github.com/jeffhammond/STREAM ~/git/STREAM"
fi

# --- 2. Cache Latency ---
log ""
log "--- 2. Cache Latency ---"

if command -v tinymembench &>/dev/null; then
    log "[X100] tinymembench:"
    tinymembench 2>&1 | tee -a "$LOG"

    if command -v ai &>/dev/null; then
        log "[A100] tinymembench:"
        ai tinymembench 2>&1 | tee -a "$LOG"
    fi
elif command -v lat_mem_rd &>/dev/null; then
    log "[X100] lmbench lat_mem_rd (stride 64):"
    for size in 0.001 0.004 0.032 0.256 1 4 16 64; do
        lat_mem_rd -t ${size}m 64 2>&1 | tail -1 | tee -a "$LOG"
    done
else
    log "INFO: Neither tinymembench nor lmbench found"
    log "  Install tinymembench: apt install tinymembench"
    log "  Or lmbench: apt install lmbench"
fi

record_temp
log ""
log "=== Phase 3 Complete ==="
log "Results saved to: $RESULT_DIR"
