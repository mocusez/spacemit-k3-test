#!/bin/bash
# exp7_zbb_bitmanip.sh — Experiment 7: Zbb bitmanip extension impact on TPC-H
# Tests rv64gcv + Zba+Zbb+Zbs vs baseline (rv64gcv no bitmanip)
# Zbb: min/max, popcount, clz, byte-reverse — useful for comparisons/hash in TPC-H

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp7_zbb"
ensure_result_dir "$RESULT_DIR"

# Zba: address generation, Zbb: basic bitmanip, Zbs: bit set/clear
MARCH_ZBB="rv64gcv_zba_zbb_zbs_zicsr_zifencei_zihintpause_zvl256b"
BINARY_ZBB="$RESULT_DIR/duckdb_gcc_zbb"
BINARY_BASELINE="$RESULT_BASE/exp1_compile/duckdb_gcc_full"

log "=== Experiment 7: Zbb/Zba/Zbs Bitmanip Extension Impact ==="
log "Comparing: $MARCH_ZBB vs $MARCH_FULL"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

# Compile with Zbb
if [ ! -f "$BINARY_ZBB" ]; then
    log "Compiling DuckDB with Zbb (march=$MARCH_ZBB)..."
    compile_duckdb "gcc" "$MARCH_ZBB" "gcc_zbb" "$BINARY_ZBB" > /dev/null
fi

# Ensure baseline exists
if [ ! -f "$BINARY_BASELINE" ]; then
    log "Baseline binary not found at $BINARY_BASELINE, compiling..."
    BINARY_BASELINE="$RESULT_DIR/duckdb_gcc_baseline"
    compile_duckdb "gcc" "$MARCH_FULL" "gcc_baseline_ref" "$BINARY_BASELINE" > /dev/null
fi

log "Binary sizes:"
log "  Baseline (no Zbb): $(ls -lh "$BINARY_BASELINE" | awk '{print $5}')"
log "  With Zbb:          $(ls -lh "$BINARY_ZBB" | awk '{print $5}')"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_zbb_sf${sf}.csv"

    if [ -f "$OUTPUT" ]; then
        log "SF${sf} results already exist, skipping"
        continue
    fi

    if [ ! -f "$DB_FILE" ]; then
        log "WARN: $DB_FILE not found, skipping SF${sf}"
        continue
    fi

    log "Running TPC-H SF${sf} with Zbb..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_ZBB" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

# Comparison summary
LOG_FILE="$RESULT_DIR/zbb_comparison.log"
{
    echo "=== Experiment 7: Zbb Bitmanip Impact Summary ==="
    echo "Date: $(date)"
    echo "Baseline march: $MARCH_FULL"
    echo "Zbb march:      $MARCH_ZBB"
    echo ""
    printf "%-6s %-18s %-18s %-10s\n" "SF" "Baseline_total(s)" "Zbb_total(s)" "Speedup"
    printf "%-6s %-18s %-18s %-10s\n" "---" "-----------------" "------------" "-------"
    for sf in 1 3 10; do
        base_summary="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        zbb_summary="$RESULT_DIR/tpch_zbb_sf${sf}_summary.txt"
        if [ -f "$base_summary" ] && [ -f "$zbb_summary" ]; then
            base_total=$(grep '^Total' "$base_summary" | grep -oE '[0-9]+\.[0-9]+')
            zbb_total=$(grep '^Total' "$zbb_summary" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base_total / $zbb_total" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s\n" "SF${sf}" "$base_total" "$zbb_total" "${speedup}x"
        fi
    done
} > "$LOG_FILE"

log "Experiment 7 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
