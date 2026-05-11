#!/bin/bash
# exp4a_clang_vs_gcc.sh — Experiment 4a: Clang vs GCC auto-vectorization (no V extension)
# Compiles with Clang using rv64gc (no V) and compares with exp3 (GCC no V)

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp4a_autovec"
ensure_result_dir "$RESULT_DIR"

BINARY="$RESULT_DIR/duckdb_clang_no_v"

log "=== Experiment 4a: Clang vs GCC Auto-Vectorization (no V) ==="

# Check clang availability
if ! command -v clang &>/dev/null; then
    log "ERROR: clang not found. Cannot run experiment 4a."
    exit 1
fi

# Compile with Clang, no V extension
if [ ! -f "$BINARY" ]; then
    log "Compiling DuckDB with Clang (march=$MARCH_NO_V)..."
    compile_duckdb "clang" "$MARCH_NO_V" "clang_no_v" "$BINARY" > /dev/null
fi

record_sysinfo "$RESULT_DIR/sysinfo.txt"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_clang_no_v_sf${sf}.csv"

    if [ -f "$OUTPUT" ]; then
        log "SF${sf} results already exist, skipping"
        continue
    fi

    if [ ! -f "$DB_FILE" ]; then
        log "WARN: $DB_FILE not found, skipping SF${sf}"
        continue
    fi

    log "Running TPC-H SF${sf} (Clang, no V)..."
    record_temp "sf${sf}_pre"

    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY" "$DB_FILE" "$OUTPUT" 3

    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

log "Experiment 4a complete. Results in $RESULT_DIR/"
