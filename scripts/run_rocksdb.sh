#!/bin/bash
# RocksDB / LevelDB Benchmark
#
# RocksDB (LSM-tree) tests: sequential/random write, read, compaction.
# Different from Redis (in-memory) and SQLite (b-tree): tests write amplification,
# compression (Zstd/Snappy), and bloom filter performance — all benefit from
# Bitmanip (hash/CRC) and potentially RVV (compression codecs).
#
# Run on the K3 device via SSH
set -euo pipefail

RESULT_DIR="$(dirname "$0")/../results/phase_db"
BUILD_DIR="/tmp/rocksdb_build"
mkdir -p "$RESULT_DIR" "$BUILD_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/rocksdb_${TIMESTAMP}.log"
DB_PATH="/tmp/rocksdb_bench_$$"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }
record_temp() { echo "Temperature: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null || echo 'N/A')" | tee -a "$LOG"; }
drop_caches() { sync && echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true; }

log "=== RocksDB Benchmark ==="
log "Host: $(hostname), Date: $(date)"
record_temp

# --- Locate or build db_bench ---
DB_BENCH=""

if command -v db_bench &>/dev/null; then
    DB_BENCH=$(command -v db_bench)
    log "Found db_bench: $DB_BENCH"
elif [ -f "$BUILD_DIR/db_bench" ]; then
    DB_BENCH="$BUILD_DIR/db_bench"
    log "Found pre-built db_bench: $DB_BENCH"
else
    log "db_bench not found. Attempting to build RocksDB from source..."

    # Check build dependencies
    MISSING_DEPS=()
    for dep in cmake make g++ libsnappy-dev libzstd-dev liblz4-dev libgflags-dev; do
        if ! dpkg -l "$dep" &>/dev/null 2>&1 && ! command -v "${dep%%-dev}" &>/dev/null; then
            MISSING_DEPS+=("$dep")
        fi
    done
    if [ ${#MISSING_DEPS[@]} -gt 0 ]; then
        log "Installing build dependencies: ${MISSING_DEPS[*]}"
        apt-get install -y "${MISSING_DEPS[@]}" 2>&1 | tail -5 | tee -a "$LOG"
    fi

    ROCKSDB_VER="v9.7.4"
    ROCKSDB_SRC="$BUILD_DIR/rocksdb-src"
    if [ ! -d "$ROCKSDB_SRC/.git" ]; then
        log "Cloning RocksDB $ROCKSDB_VER..."
        git clone --depth=1 --branch "$ROCKSDB_VER" \
            https://github.com/facebook/rocksdb.git "$ROCKSDB_SRC" 2>&1 | tail -5 | tee -a "$LOG"
    fi

    log "Building db_bench (this takes ~5-15 min on K3)..."
    cd "$ROCKSDB_SRC"
    # Use -march=rv64gcb for Bitmanip (CRC32B, CLMUL used in bloom filters/checksums)
    EXTRA_CXXFLAGS="-march=rv64gcb -O2" \
    EXTRA_CFLAGS="-march=rv64gcb -O2" \
    make -j$(nproc) db_bench 2>&1 | tail -20 | tee -a "$LOG"
    cp db/db_bench "$BUILD_DIR/db_bench"
    DB_BENCH="$BUILD_DIR/db_bench"
    cd - >/dev/null
fi

if [ -z "$DB_BENCH" ] || [ ! -x "$DB_BENCH" ]; then
    log "ERROR: db_bench not available. To install manually:"
    log "  apt install rocksdb-tools  (if available)"
    log "  or build from source: https://github.com/facebook/rocksdb"
    exit 1
fi

log "Using: $DB_BENCH"

# --- Common db_bench options ---
COMMON_OPTS="--db=$DB_PATH --value_size=100 --num=10000000 --statistics=false"

run_bench() {
    local label="$1" bench="$2"
    shift 2
    local extra=("$@")
    log ""
    log "[$label]"
    drop_caches
    rm -rf "$DB_PATH"
    "$DB_BENCH" $COMMON_OPTS --benchmarks="$bench" "${extra[@]}" 2>&1 | tee -a "$LOG"
}

# --- 1. Sequential write (fillseq) ---
log ""
log "=============================="
log "--- 1. Sequential Write ---"
log "=============================="

run_bench "X100 fillseq (no compression)" "fillseq" \
    --compression_type=none --threads=1

run_bench "X100 fillseq (Zstd)" "fillseq" \
    --compression_type=zstd --threads=1

# --- 2. Random write (fillrandom) ---
log ""
log "=============================="
log "--- 2. Random Write ---"
log "=============================="

run_bench "X100 fillrandom (no compression, 1 thread)" "fillrandom" \
    --compression_type=none --threads=1

run_bench "X100 fillrandom (no compression, 4 threads)" "fillrandom" \
    --compression_type=none --threads=4

run_bench "X100 fillrandom (Zstd, 4 threads)" "fillrandom" \
    --compression_type=zstd --threads=4

# --- 3. Read benchmarks (requires pre-filled DB) ---
log ""
log "=============================="
log "--- 3. Read Benchmarks ---"
log "=============================="

log "Pre-filling DB for read tests..."
rm -rf "$DB_PATH"
"$DB_BENCH" $COMMON_OPTS --benchmarks="fillseq" \
    --compression_type=zstd 2>&1 | tail -3 | tee -a "$LOG"

# readseq
log ""
log "[X100] readseq:"
drop_caches
"$DB_BENCH" $COMMON_OPTS --benchmarks="readseq" \
    --use_existing_db=true --threads=1 2>&1 | tee -a "$LOG"

# readrandom
log ""
log "[X100] readrandom (1 thread):"
"$DB_BENCH" $COMMON_OPTS --benchmarks="readrandom" \
    --use_existing_db=true --threads=1 2>&1 | tee -a "$LOG"

log ""
log "[X100] readrandom (8 threads):"
"$DB_BENCH" $COMMON_OPTS --benchmarks="readrandom" \
    --use_existing_db=true --threads=8 2>&1 | tee -a "$LOG"

# --- 4. Mixed read/write ---
log ""
log "=============================="
log "--- 4. Mixed Read/Write ---"
log "=============================="

log "[X100] readwhilewriting (reads + background writes, 4 threads):"
"$DB_BENCH" $COMMON_OPTS --benchmarks="readwhilewriting" \
    --use_existing_db=true \
    --threads=4 --duration=60 2>&1 | tee -a "$LOG"

# --- 5. Compaction performance ---
log ""
log "=============================="
log "--- 5. Compaction Performance ---"
log "=============================="

log "[X100] fillrandom + compact (measures compaction + Zstd CPU usage):"
rm -rf "$DB_PATH"
"$DB_BENCH" $COMMON_OPTS \
    --benchmarks="fillrandom,compact" \
    --compression_type=zstd \
    --threads=4 2>&1 | tee -a "$LOG"

# --- 6. A100 comparison ---
log ""
log "=============================="
log "--- 6. X100 vs A100 Comparison ---"
log "=============================="

if command -v ai &>/dev/null; then
    log "[A100] fillseq (no compression):"
    drop_caches
    rm -rf "$DB_PATH"
    ai "$DB_BENCH" $COMMON_OPTS --benchmarks="fillseq" \
        --compression_type=none --threads=1 2>&1 | tee -a "$LOG"

    # Re-fill for read test
    rm -rf "$DB_PATH"
    "$DB_BENCH" $COMMON_OPTS --benchmarks="fillseq" \
        --compression_type=none 2>&1 | tail -2 | tee -a "$LOG"

    log "[A100] readrandom (1 thread):"
    ai "$DB_BENCH" $COMMON_OPTS --benchmarks="readrandom" \
        --use_existing_db=true --threads=1 2>&1 | tee -a "$LOG"
else
    log "ai command not available, skipping A100 comparison"
fi

rm -rf "$DB_PATH"
record_temp
log ""
log "=== RocksDB Benchmark Complete ==="
log "Results saved to: $LOG"
