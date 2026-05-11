#!/bin/bash
# LMDB (Lightning Memory-Mapped B-tree) Benchmark
#
# LMDB architecture: memory-mapped file, copy-on-write B+ tree, MVCC.
# Reads are zero-copy (page is directly in mmap), single-writer/multi-reader.
# Tests pure memory subsystem efficiency — very different from RocksDB (LSM)
# and SQLite (paged B-tree with locks).
#
# Run on the K3 device via SSH
set -euo pipefail

RESULT_DIR="$(dirname "$0")/../results/phase_db"
SRC_DIR="$(dirname "$0")/../src"
BUILD_DIR="/tmp/k3_test_build"
mkdir -p "$RESULT_DIR" "$BUILD_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/lmdb_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }
record_temp() { echo "Temperature: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null || echo 'N/A')" | tee -a "$LOG"; }
drop_caches() { sync && echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true; }

log "=== LMDB Benchmark ==="
log "Host: $(hostname), Date: $(date)"
record_temp

# --- Install liblmdb if needed ---
if ! pkg-config --exists lmdb 2>/dev/null && \
   ! [ -f /usr/include/lmdb.h ]; then
    log "Installing liblmdb-dev..."
    apt-get install -y liblmdb-dev lmdb-utils 2>&1 | tail -5 | tee -a "$LOG"
fi

# --- Build lmdb_bench ---
log "Building lmdb_bench..."
gcc -O2 -march=rv64gcb \
    -o "$BUILD_DIR/lmdb_bench" "$SRC_DIR/lmdb_bench.c" -llmdb
log "Built: $BUILD_DIR/lmdb_bench"

# --- X100 test ---
log ""
log "=============================="
log "--- X100 LMDB Benchmark ---"
log "=============================="
drop_caches
"$BUILD_DIR/lmdb_bench" 2>&1 | tee -a "$LOG"

# --- A100 test ---
log ""
log "=============================="
log "--- A100 LMDB Benchmark ---"
log "=============================="

if command -v ai &>/dev/null; then
    drop_caches
    ai "$BUILD_DIR/lmdb_bench" 2>&1 | tee -a "$LOG"
else
    log "INFO: 'ai' command not found, skipping A100 test"
fi

# --- mdb_stat: report DB structure ---
log ""
log "--- LMDB DB statistics (after seqwrite, if db exists) ---"
if [ -d /tmp/lmdb_bench ]; then
    mdb_stat /tmp/lmdb_bench 2>&1 | tee -a "$LOG" || true
fi

record_temp
log ""
log "=== LMDB Benchmark Complete ==="
log "Results saved to: $LOG"
