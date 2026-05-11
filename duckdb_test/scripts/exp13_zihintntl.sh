#!/bin/bash
# exp13_zihintntl.sh — Experiment 13: Zihintntl (non-temporal memory hints)
# K3 supports Zihintntl: hints compiler to use non-temporal (streaming) loads/stores
# Non-temporal hints bypass cache for large sequential scans — ideal for TPC-H
# This directly targets the memory bandwidth bottleneck shown by Exp9 IPC data
# IPC data: Q9=0.58, Full SF1=0.78 → memory bound, not compute bound
#
# Baseline already uses zihintpause (spin-wait hint); this adds zihintntl

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp13_zihintntl"
ensure_result_dir "$RESULT_DIR"

# Add zihintntl to baseline march
MARCH_NTL="rv64gcv_zicsr_zifencei_zihintpause_zihintntl_zvl256b"
BINARY_NTL="$RESULT_DIR/duckdb_gcc_ntl"

log "=== Experiment 13: Zihintntl Non-Temporal Memory Hints ==="
log "Hypothesis: Non-temporal hints reduce cache pollution during TPC-H sequential scans"
log "Evidence: Exp9 IPC=0.78 (full SF1) — memory bandwidth limited workload"
log "March: $MARCH_NTL"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_NTL" ]; then
    log "Compiling DuckDB with Zihintntl..."
    compile_duckdb "gcc" "$MARCH_NTL" "gcc_ntl" "$BINARY_NTL" > /dev/null
fi

log "Binary size: $(ls -lh "$BINARY_NTL" | awk '{print $5}')"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_ntl_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf} with Zihintntl..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_NTL" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

LOG_FILE="$RESULT_DIR/ntl_comparison.log"
{
    echo "=== Experiment 13: Zihintntl vs Baseline ==="
    echo "Date: $(date)"
    echo "Baseline: $MARCH_FULL"
    echo "NTL:      $MARCH_NTL"
    echo ""
    printf "%-6s %-18s %-18s %-10s\n" "SF" "Baseline(s)" "NTL(s)" "Speedup"
    printf "%-6s %-18s %-18s %-10s\n" "---" "-----------" "------" "-------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        ntl_s="$RESULT_DIR/tpch_ntl_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$ntl_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            ntl=$(grep '^Total' "$ntl_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base / $ntl" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s\n" "SF${sf}" "$base" "$ntl" "${speedup}x"
        fi
    done
} > "$LOG_FILE"

log "Experiment 13 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
