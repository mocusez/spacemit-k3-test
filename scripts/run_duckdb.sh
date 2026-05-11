#!/bin/bash
# DuckDB OLAP Benchmark — best test of RVV vectorized query execution
# DuckDB uses vectorized execution engine; RVV 1.0 should accelerate column scans,
# aggregations, hash joins, and filter pushdown.
#
# Run on the K3 device via SSH
set -euo pipefail

RESULT_DIR="$(dirname "$0")/../results/phase_db"
BUILD_DIR="/tmp/duckdb_build"
mkdir -p "$RESULT_DIR" "$BUILD_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/duckdb_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }
record_temp() { echo "Temperature: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null || echo 'N/A')" | tee -a "$LOG"; }
drop_caches() { sync && echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true; }

log "=== DuckDB OLAP Benchmark (RVV vectorized query execution) ==="
log "Host: $(hostname), Date: $(date)"
record_temp

# --- Install / locate DuckDB ---
DUCKDB_BIN=""

if command -v duckdb &>/dev/null; then
    DUCKDB_BIN=$(command -v duckdb)
    log "Found duckdb: $DUCKDB_BIN ($(duckdb --version 2>&1 | head -1))"
elif [ -f "$BUILD_DIR/duckdb" ]; then
    DUCKDB_BIN="$BUILD_DIR/duckdb"
    log "Found pre-built duckdb at $DUCKDB_BIN"
else
    log "DuckDB not found. Attempting to build from source..."
    log "(This takes 10-20 minutes on the K3; run in tmux)"

    # Try to get pre-built binary for riscv64 first (much faster)
    DUCKDB_VER="v1.1.3"
    DUCKDB_URL="https://github.com/duckdb/duckdb/releases/download/${DUCKDB_VER}/duckdb_cli-linux-riscv64.zip"

    log "Trying pre-built binary: $DUCKDB_URL"
    if curl -fsSL "$DUCKDB_URL" -o "$BUILD_DIR/duckdb.zip" 2>/dev/null || \
       wget -q "$DUCKDB_URL" -O "$BUILD_DIR/duckdb.zip" 2>/dev/null; then
        unzip -o "$BUILD_DIR/duckdb.zip" -d "$BUILD_DIR" 2>&1 | tee -a "$LOG"
        chmod +x "$BUILD_DIR/duckdb"
        DUCKDB_BIN="$BUILD_DIR/duckdb"
        log "Pre-built binary installed: $DUCKDB_BIN"
    else
        log "Pre-built binary unavailable, building from source..."
        if ! command -v cmake &>/dev/null; then
            log "ERROR: cmake required. Install: apt install cmake ninja-build"
            exit 1
        fi

        DUCKDB_SRC="$BUILD_DIR/src"
        if [ ! -d "$DUCKDB_SRC/.git" ]; then
            git clone --depth=1 --branch "$DUCKDB_VER" \
                https://github.com/duckdb/duckdb.git "$DUCKDB_SRC" 2>&1 | tee -a "$LOG"
        fi

        mkdir -p "$DUCKDB_SRC/build"
        cd "$DUCKDB_SRC/build"
        cmake .. -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_CXX_FLAGS="-march=rv64gcv -O3" \
            -DCMAKE_C_FLAGS="-march=rv64gcv -O3" \
            -GNinja 2>&1 | tee -a "$LOG"
        ninja -j$(nproc) 2>&1 | tee -a "$LOG"
        DUCKDB_BIN="$DUCKDB_SRC/build/duckdb"
        cd - >/dev/null
    fi
fi

if [ -z "$DUCKDB_BIN" ] || [ ! -x "$DUCKDB_BIN" ]; then
    log "ERROR: DuckDB binary not available. Exiting."
    exit 1
fi

log "DuckDB version: $($DUCKDB_BIN --version 2>&1 | head -1)"

# --- TPC-H Benchmark ---
# TPC-H is the gold standard OLAP benchmark:
# column scans, aggregations, hash joins, subqueries
# Scale factor 1 = ~1GB data, SF 10 = ~10GB
log ""
log "=============================="
log "--- TPC-H Benchmark (SF=1) ---"
log "=============================="

TPCH_DB="/tmp/tpch_k3_sf1.duckdb"
rm -f "$TPCH_DB"

log "Generating TPC-H SF=1 data (approx 1GB)..."
drop_caches
$DUCKDB_BIN "$TPCH_DB" <<'SQL' 2>&1 | tee -a "$LOG"
INSTALL tpch;
LOAD tpch;
CALL dbgen(sf=1);
SELECT 'Tables created:' as status;
SELECT table_name, estimated_size FROM duckdb_tables() ORDER BY table_name;
SQL

log ""
log "Running all 22 TPC-H queries and timing each..."
drop_caches
$DUCKDB_BIN "$TPCH_DB" <<'SQL' 2>&1 | tee -a "$LOG"
LOAD tpch;
-- Enable progress reporting
PRAGMA threads=8;
PRAGMA enable_progress_bar=false;

-- Run benchmark via built-in pragma
PRAGMA tpch(1);
PRAGMA tpch(2);
PRAGMA tpch(3);
PRAGMA tpch(4);
PRAGMA tpch(5);
PRAGMA tpch(6);
PRAGMA tpch(7);
PRAGMA tpch(8);
PRAGMA tpch(9);
PRAGMA tpch(10);
PRAGMA tpch(11);
PRAGMA tpch(12);
PRAGMA tpch(13);
PRAGMA tpch(14);
PRAGMA tpch(15);
PRAGMA tpch(16);
PRAGMA tpch(17);
PRAGMA tpch(18);
PRAGMA tpch(19);
PRAGMA tpch(20);
PRAGMA tpch(21);
PRAGMA tpch(22);
SQL

# Time full run with 1, 4, 8 threads
for nthreads in 1 4 8; do
    log ""
    log "--- TPC-H SF=1, $nthreads thread(s) ---"
    drop_caches
    START_TIME=$(date +%s%N)
    $DUCKDB_BIN "$TPCH_DB" <<SQL 2>&1 | tee -a "$LOG"
LOAD tpch;
PRAGMA threads=$nthreads;
PRAGMA tpch_answers();
SQL
    END_TIME=$(date +%s%N)
    ELAPSED=$(( (END_TIME - START_TIME) / 1000000 ))
    log "TPC-H SF=1 total wall time ($nthreads threads): ${ELAPSED}ms"
done

# --- Micro-benchmarks: specific query patterns ---
log ""
log "======================================"
log "--- DuckDB Micro-benchmarks ---"
log "======================================"

$DUCKDB_BIN "$TPCH_DB" <<'SQL' 2>&1 | tee -a "$LOG"
LOAD tpch;
PRAGMA threads=8;

-- Q6: pure column scan + filter + aggregation (best RVV showcase)
SELECT 'Q6 (column scan+filter+agg):' as query;
.timer on
SELECT
    sum(l_extendedprice * l_discount) as revenue
FROM lineitem
WHERE l_shipdate >= DATE '1994-01-01'
  AND l_shipdate < DATE '1994-01-01' + INTERVAL 1 YEAR
  AND l_discount BETWEEN 0.06 - 0.01 AND 0.06 + 0.01
  AND l_quantity < 24;

-- Q1: heavy aggregation with multiple groups
SELECT 'Q1 (grouped agg):' as query;
SELECT
    l_returnflag, l_linestatus,
    sum(l_quantity), sum(l_extendedprice),
    sum(l_extendedprice * (1 - l_discount)),
    sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)),
    avg(l_quantity), avg(l_extendedprice), avg(l_discount),
    count(*)
FROM lineitem
WHERE l_shipdate <= DATE '1998-12-01' - INTERVAL 90 DAY
GROUP BY l_returnflag, l_linestatus
ORDER BY l_returnflag, l_linestatus;

-- Hash join
SELECT 'Hash join (orders x lineitem):' as query;
SELECT count(*)
FROM orders o JOIN lineitem l ON o.o_orderkey = l.l_orderkey
WHERE o.o_orderstatus = 'F';

-- String operations (tests Bitmanip for hashing)
SELECT 'String hash (Bitmanip):' as query;
SELECT count(DISTINCT l_comment) as unique_comments FROM lineitem;
SQL

rm -f "$TPCH_DB"

# --- A100 comparison ---
if command -v ai &>/dev/null; then
    log ""
    log "======================================"
    log "--- A100 DuckDB TPC-H comparison ---"
    log "======================================"
    TPCH_DB_A100="/tmp/tpch_k3_sf1_a100.duckdb"
    rm -f "$TPCH_DB_A100"

    log "Generating TPC-H SF=1 data for A100..."
    ai $DUCKDB_BIN "$TPCH_DB_A100" <<'SQL' 2>&1 | tee -a "$LOG"
INSTALL tpch;
LOAD tpch;
CALL dbgen(sf=1);
SQL

    for nthreads in 1 8; do
        log "[A100] TPC-H SF=1, $nthreads thread(s):"
        drop_caches
        START_TIME=$(date +%s%N)
        ai $DUCKDB_BIN "$TPCH_DB_A100" <<SQL 2>&1 | tee -a "$LOG"
LOAD tpch;
PRAGMA threads=$nthreads;
PRAGMA tpch(6);
PRAGMA tpch(1);
SQL
        END_TIME=$(date +%s%N)
        ELAPSED=$(( (END_TIME - START_TIME) / 1000000 ))
        log "[A100] TPC-H Q1+Q6 wall time ($nthreads threads): ${ELAPSED}ms"
    done
    rm -f "$TPCH_DB_A100"
fi

record_temp
log ""
log "=== DuckDB Benchmark Complete ==="
log "Results saved to: $LOG"
