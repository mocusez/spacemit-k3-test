#!/bin/bash
# exp9_perf_stat.sh — Experiment 9: Runtime perf stat analysis
# Measures actual executed instruction mix during TPC-H queries
# Confirms whether V extension code paths are exercised at runtime
# Requires: perf tool on device

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp9_perf_stat"
ensure_result_dir "$RESULT_DIR"

LOG_FILE="$RESULT_DIR/perf_stat.log"
BINARY="$RESULT_BASE/exp1_compile/duckdb_gcc_full"
DB_SF1="$DB_DIR/tpch-sf1.db"

log "=== Experiment 9: Runtime perf stat Analysis ==="

if ! command -v perf &>/dev/null; then
    log "ERROR: perf not found. Install with: apt install linux-perf"
    exit 1
fi

if [ ! -f "$BINARY" ]; then
    log "ERROR: binary not found: $BINARY"
    exit 1
fi

record_sysinfo "$RESULT_DIR/sysinfo.txt"

# Queries to profile: Q1 (scan/agg heavy), Q6 (filter/agg), Q9 (join heavy)
PROFILE_QUERIES="1 6 9"

{
    echo "=== Experiment 9: Runtime Instruction Mix (perf stat) ==="
    echo "Date: $(date)"
    echo "Binary: $BINARY"
    echo "Purpose: Determine if V extension instructions actually execute during TPC-H"
    echo ""

    for q in $PROFILE_QUERIES; do
        SQL_FILE="$SQL_DIR/${q}.sql"
        if [ ! -f "$SQL_FILE" ]; then
            log "WARN: SQL file not found: $SQL_FILE"
            continue
        fi
        SQL_CONTENT=$(cat "$SQL_FILE")

        echo "=== Query $q ==="
        log "Profiling Q${q} with perf stat..."

        # Warmup
        drop_caches
        taskset -c 0-7 "$BINARY" "$DB_SF1" \
            -c "PRAGMA threads=$NUM_THREADS;" \
            -c "$SQL_CONTENT" > /dev/null 2>&1 || true

        drop_caches
        # perf stat with V-relevant counters
        { perf stat -e instructions,cycles,cache-misses,cache-references \
            taskset -c 0-7 "$BINARY" "$DB_SF1" \
            -c "PRAGMA threads=$NUM_THREADS;" \
            -c "$SQL_CONTENT" > /dev/null; } 2>&1
        echo ""
    done

    # Full TPC-H SF1 perf stat (all 22 queries via single run_tpch call)
    echo "=== Full TPC-H SF1 perf stat summary ==="
    log "Running full SF1 with perf stat..."
    drop_caches

    # Build a combined SQL with all 22 queries
    ALL_SQL=""
    for q in $(seq 1 22); do
        if [ -f "$SQL_DIR/${q}.sql" ]; then
            ALL_SQL="$ALL_SQL $(cat "$SQL_DIR/${q}.sql")"
        fi
    done

    { perf stat -e instructions,cycles,cache-misses \
        taskset -c 0-7 "$BINARY" "$DB_SF1" \
        -c "PRAGMA threads=$NUM_THREADS;" \
        -c "$ALL_SQL" > /dev/null; } 2>&1

    echo ""
    echo "Note: RISC-V perf may not expose V-specific hardware counters."
    echo "IPC (instructions/cycles) indicates compute vs memory bound workload."

} > "$LOG_FILE" 2>&1

log "Experiment 9 complete. Results: $LOG_FILE"
cat "$LOG_FILE"
