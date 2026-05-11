#!/bin/bash
# exp12_zvbb_perf.sh — Experiment 12: Vector Bitmanip (Zvbb+Zvbc) performance
# K3 supports Zvbb (vector bit manipulation) and Zvbc (vector carry-less multiply)
# These are vector extensions that may enable better SIMD for hash/compression ops
# Compares: rv64gcv + zvbb + zvbc vs baseline (rv64gcv only)

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp12_zvbb"
ensure_result_dir "$RESULT_DIR"

MARCH_ZVBB="rv64gcv_zvbb_zvbc_zicsr_zifencei_zihintpause_zvl256b"
BINARY_ZVBB="$RESULT_DIR/duckdb_gcc_zvbb"

log "=== Experiment 12: Vector Bitmanip (Zvbb+Zvbc) Impact ==="
log "March: $MARCH_ZVBB"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_ZVBB" ]; then
    log "Compiling DuckDB with Zvbb+Zvbc..."
    compile_duckdb "gcc" "$MARCH_ZVBB" "gcc_zvbb" "$BINARY_ZVBB" > /dev/null
fi

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_zvbb_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf} with Zvbb+Zvbc..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_ZVBB" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
done

LOG_FILE="$RESULT_DIR/zvbb_comparison.log"
{
    echo "=== Experiment 12: Zvbb+Zvbc vs Baseline ==="
    echo "Date: $(date)"
    printf "%-6s %-18s %-18s %-10s\n" "SF" "Baseline(s)" "Zvbb(s)" "Speedup"
    printf "%-6s %-18s %-18s %-10s\n" "---" "-----------" "-------" "-------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        new_s="$RESULT_DIR/tpch_zvbb_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$new_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            new=$(grep '^Total' "$new_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base / $new" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s\n" "SF${sf}" "$base" "$new" "${speedup}x"
        fi
    done
} > "$LOG_FILE"

log "Experiment 12 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
