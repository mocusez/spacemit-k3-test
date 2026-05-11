#!/bin/bash
# exp2_tpch_baseline.sh — Experiment 2: TPC-H baseline with GCC + V extension
# Runs TPC-H queries at SF1, SF3, SF10 with the full march (including V + zvl256b)

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp2_tpch_baseline"
ensure_result_dir "$RESULT_DIR"

BINARY="$RESULT_BASE/exp1_compile/duckdb_gcc_full"

log "=== Experiment 2: TPC-H Baseline (GCC + V Extension) ==="

# Ensure the GCC full binary exists (from exp1)
if [ ! -f "$BINARY" ]; then
    log "GCC baseline binary not found, compiling..."
    BINARY="$RESULT_DIR/duckdb_gcc_full"
    compile_duckdb "gcc" "$MARCH_FULL" "gcc_full" "$BINARY" > /dev/null
fi

record_sysinfo "$RESULT_DIR/sysinfo.txt"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_baseline_sf${sf}.csv"

    if [ -f "$OUTPUT" ]; then
        log "SF${sf} results already exist, skipping"
        continue
    fi

    if [ ! -f "$DB_FILE" ]; then
        log "WARN: $DB_FILE not found, skipping SF${sf}"
        continue
    fi

    log "Running TPC-H SF${sf}..."
    record_temp "sf${sf}_pre"

    # Monitor memory for SF10
    if [ "$sf" -eq 10 ]; then
        log "Memory before SF10:"
        free -m
    fi

    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY" "$DB_FILE" "$OUTPUT" 3

    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

log "Experiment 2 complete. Results in $RESULT_DIR/"
