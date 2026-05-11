#!/bin/bash
# exp11_no_c_perf.sh — Experiment 11: C extension performance impact
# Exp5 measured binary size only; this measures TPC-H performance
# C extension (compressed 16-bit instructions) → smaller code → better ICache?
# No-C binary is ~38.5% larger in .text → may stress ICache differently

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp11_no_c_perf"
ensure_result_dir "$RESULT_DIR"

BINARY_NO_C="$RESULT_BASE/exp5_c_ext/duckdb_gcc_no_c"
BINARY_BASELINE="$RESULT_BASE/exp1_compile/duckdb_gcc_full"

log "=== Experiment 11: C Extension Performance Impact ==="
log "Baseline (with C): rv64gcv...zvl256b"
log "No-C binary:       rv64gv...zvl256b (38.5%% larger .text)"

if [ ! -f "$BINARY_NO_C" ]; then
    log "No-C binary not found, compiling..."
    BINARY_NO_C="$RESULT_DIR/duckdb_gcc_no_c"
    compile_duckdb "gcc" "$MARCH_NO_C" "gcc_no_c_ref" "$BINARY_NO_C" > /dev/null
fi

record_sysinfo "$RESULT_DIR/sysinfo.txt"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_no_c_sf${sf}.csv"

    if [ -f "$OUTPUT" ]; then
        log "SF${sf} results already exist, skipping"
        continue
    fi

    if [ ! -f "$DB_FILE" ]; then
        log "WARN: $DB_FILE not found, skipping SF${sf}"
        continue
    fi

    log "Running TPC-H SF${sf} (no C extension)..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_NO_C" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

# Comparison summary
LOG_FILE="$RESULT_DIR/c_ext_perf_comparison.log"
{
    echo "=== Experiment 11: C Extension Performance Comparison ==="
    echo "Date: $(date)"
    echo "Hypothesis: Larger no-C binary may hurt ICache, slowing TPC-H"
    echo ""
    printf "%-6s %-18s %-18s %-12s\n" "SF" "Baseline_C(s)" "No-C(s)" "Speedup"
    printf "%-6s %-18s %-18s %-12s\n" "---" "-------------" "-------" "-------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        no_c_s="$RESULT_DIR/tpch_no_c_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$no_c_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            no_c=$(grep '^Total' "$no_c_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base / $no_c" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-12s\n" "SF${sf}" "$base" "$no_c" "${speedup}x"
        fi
    done
    echo ""
    echo "Binary sizes:"
    echo "  With C:  $(ls -lh "$BINARY_BASELINE" 2>/dev/null | awk '{print $5}') (baseline)"
    echo "  No-C:    $(ls -lh "$BINARY_NO_C" | awk '{print $5}') (+23.25% overall, +38.5%% .text)"
} > "$LOG_FILE"

log "Experiment 11 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
