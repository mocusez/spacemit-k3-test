#!/bin/bash
# exp19_zfa.sh — Experiment 19: Zfa floating-point additions
# K3 supports Zfa extension: adds fli.s/d, fminm.s/d, fmaxm.s/d, fround.s/d etc.
# These provide IEEE 754-2019 conformant min/max and floating-point immediate loads
#
# TPC-H relevance:
#   Q1: SUM(l_extendedprice * (1-l_discount)), SUM(l_extendedprice * (1-l_discount) * (1+l_tax))
#   Q6: SUM(l_extendedprice * l_discount) — pure FP aggregation
#   Q14: 100.00 * SUM(CASE WHEN ...) / SUM(l_extendedprice * (1 - l_discount))
# fminm/fmaxm (IEEE min/max ignoring NaN) may help comparison-heavy paths
#
# Baseline: rv64gcv_zicsr_zifencei_zihintpause_zvl256b
# Zfa:      rv64gcv_zfa_zicsr_zifencei_zihintpause_zvl256b

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp19_zfa"
ensure_result_dir "$RESULT_DIR"

MARCH_ZFA="rv64gcv_zfa_zicsr_zifencei_zihintpause_zvl256b"
BINARY_ZFA="$RESULT_DIR/duckdb_gcc_zfa"

log "=== Experiment 19: Zfa Floating-Point Extension ==="
log "Hypothesis: fminm/fmaxm/fli improve FP-heavy queries (Q1, Q6, Q14)"
log "March: $MARCH_ZFA"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_ZFA" ]; then
    log "Compiling DuckDB with Zfa..."
    compile_duckdb "gcc" "$MARCH_ZFA" "gcc_zfa" "$BINARY_ZFA" > /dev/null
fi

log "Binary size: $(ls -lh "$BINARY_ZFA" | awk '{print $5}')"

# Count Zfa instructions emitted
ZFA_COUNT=$(objdump -d "$BINARY_ZFA" 2>/dev/null | grep -cE '^\s+[0-9a-f]+:\s+[0-9a-f ]+\s+(fli|fminm|fmaxm|fround|fleq|fltq)' || echo 0)
log "Zfa instructions in binary: $ZFA_COUNT"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_zfa_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf} with Zfa..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_ZFA" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

LOG_FILE="$RESULT_DIR/zfa_comparison.log"
{
    echo "=== Experiment 19: Zfa vs Baseline ==="
    echo "Date: $(date)"
    echo "Baseline: $MARCH_FULL"
    echo "Zfa:      $MARCH_ZFA"
    echo "Zfa instructions emitted: $ZFA_COUNT"
    echo ""
    printf "%-6s %-18s %-18s %-10s\n" "SF" "Baseline(s)" "Zfa(s)" "Speedup"
    printf "%-6s %-18s %-18s %-10s\n" "---" "-----------" "------" "-------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        new_s="$RESULT_DIR/tpch_zfa_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$new_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            new=$(grep '^Total' "$new_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base / $new" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s\n" "SF${sf}" "$base" "$new" "${speedup}x"
        fi
    done
    echo ""
    echo "FP-heavy queries to watch: Q1, Q6, Q14"
} > "$LOG_FILE"

log "Experiment 19 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
