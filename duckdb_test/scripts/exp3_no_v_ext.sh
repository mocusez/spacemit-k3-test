#!/bin/bash
# exp3_no_v_ext.sh — Experiment 3: TPC-H without V extension
# Compiles with rv64gc (no v, no zvl) and compares with exp2 baseline

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp3_no_v_ext"
ensure_result_dir "$RESULT_DIR"

BINARY="$RESULT_DIR/duckdb_gcc_no_v"

log "=== Experiment 3: TPC-H without V Extension ==="

# Compile without V extension
if [ ! -f "$BINARY" ]; then
    log "Compiling DuckDB without V extension (march=$MARCH_NO_V)..."
    compile_duckdb "gcc" "$MARCH_NO_V" "gcc_no_v" "$BINARY" > /dev/null
fi

record_sysinfo "$RESULT_DIR/sysinfo.txt"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_no_v_sf${sf}.csv"

    if [ -f "$OUTPUT" ]; then
        log "SF${sf} results already exist, skipping"
        continue
    fi

    if [ ! -f "$DB_FILE" ]; then
        log "WARN: $DB_FILE not found, skipping SF${sf}"
        continue
    fi

    log "Running TPC-H SF${sf} (no V extension)..."
    record_temp "sf${sf}_pre"

    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY" "$DB_FILE" "$OUTPUT" 3

    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

# ── Comparison with exp2 ──
BASELINE_DIR="$RESULT_BASE/exp2_tpch_baseline"
if [ -f "$BASELINE_DIR/tpch_baseline_sf1_summary.txt" ] && [ -f "$RESULT_DIR/tpch_no_v_sf1_summary.txt" ]; then
    log "=== V Extension Impact Comparison ==="
    log "Baseline (with V):"
    cat "$BASELINE_DIR/tpch_baseline_sf1_summary.txt"
    log "Without V:"
    cat "$RESULT_DIR/tpch_no_v_sf1_summary.txt"
fi

log "Experiment 3 complete. Results in $RESULT_DIR/"
