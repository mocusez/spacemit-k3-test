#!/bin/bash
# Phase 4: Vector Computation Comparison (scalar vs RVV, OpenBLAS)
# Run on the K3 device via SSH
set -euo pipefail

RESULT_DIR="$(dirname "$0")/../results/phase4_vector"
SRC_DIR="$(dirname "$0")/../src"
BUILD_DIR="/tmp/k3_test_build"
mkdir -p "$RESULT_DIR" "$BUILD_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/phase4_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }
record_temp() { echo "Temperature: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null || echo 'N/A')" | tee -a "$LOG"; }
drop_caches() { sync && echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true; }

log "=== Phase 4: Vector Computation Comparison ==="
log "Host: $(hostname), Date: $(date)"
record_temp

# --- 1. Matrix Multiplication: Scalar vs RVV ---
log ""
log "--- 1. Matrix Multiplication (512x512) ---"

log "Building scalar version (no vectorization)..."
gcc -O2 -march=rv64gc -fno-tree-vectorize -o "$BUILD_DIR/matmul_scalar" "$SRC_DIR/matmul_test.c" -lm
log "Building RVV version (auto-vectorize)..."
gcc -O2 -march=rv64gcv -ftree-vectorize -o "$BUILD_DIR/matmul_vector" "$SRC_DIR/matmul_test.c" -lm

log ""
log "[X100] Scalar matmul:"
drop_caches
"$BUILD_DIR/matmul_scalar" 2>&1 | tee -a "$LOG"

log ""
log "[X100] RVV matmul:"
drop_caches
"$BUILD_DIR/matmul_vector" 2>&1 | tee -a "$LOG"

if command -v ai &>/dev/null; then
    log ""
    log "[A100] Scalar matmul:"
    drop_caches
    ai "$BUILD_DIR/matmul_scalar" 2>&1 | tee -a "$LOG"

    log ""
    log "[A100] RVV matmul:"
    drop_caches
    ai "$BUILD_DIR/matmul_vector" 2>&1 | tee -a "$LOG"
fi

# --- 2. OpenBLAS SGEMM ---
log ""
log "--- 2. OpenBLAS SGEMM (1024x1024) ---"

if pkg-config --exists openblas 2>/dev/null || [ -f /usr/include/cblas.h ]; then
    log "Building test_blas..."
    gcc -O2 -o "$BUILD_DIR/test_blas" "$SRC_DIR/test_blas.c" -lopenblas -lm

    log "[X100] OpenBLAS SGEMM (1 thread):"
    drop_caches
    OPENBLAS_NUM_THREADS=1 "$BUILD_DIR/test_blas" 2>&1 | tee -a "$LOG"

    log ""
    log "[X100] OpenBLAS SGEMM (8 threads):"
    drop_caches
    OPENBLAS_NUM_THREADS=8 "$BUILD_DIR/test_blas" 2>&1 | tee -a "$LOG"

    if command -v ai &>/dev/null; then
        log ""
        log "[A100] OpenBLAS SGEMM (1 thread):"
        drop_caches
        OPENBLAS_NUM_THREADS=1 ai "$BUILD_DIR/test_blas" 2>&1 | tee -a "$LOG"

        log ""
        log "[A100] OpenBLAS SGEMM (8 threads):"
        drop_caches
        OPENBLAS_NUM_THREADS=8 ai "$BUILD_DIR/test_blas" 2>&1 | tee -a "$LOG"
    fi
else
    log "WARNING: OpenBLAS not found. Install: apt install libopenblas-dev"
fi

record_temp
log ""
log "=== Phase 4 Complete ==="
log "Results saved to: $RESULT_DIR"
