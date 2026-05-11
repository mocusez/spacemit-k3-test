#!/bin/bash
# exp4b_zvl_sweep.sh — Experiment 4b: ZVL parameter sweep
# Tests different zvl values (128, 256, 512, 1024) with GCC + V extension on SF1

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp4b_zvl"
ensure_result_dir "$RESULT_DIR"

ZVL_VALUES="128 256 512 1024"
DB_FILE="$DB_DIR/tpch-sf1.db"

log "=== Experiment 4b: ZVL Parameter Sweep ==="

if [ ! -f "$DB_FILE" ]; then
    log "ERROR: $DB_FILE not found"
    exit 1
fi

record_sysinfo "$RESULT_DIR/sysinfo.txt"

for zvl in $ZVL_VALUES; do
    march="rv64gcv_zicsr_zifencei_zihintpause_zvl${zvl}b"
    BINARY="$RESULT_DIR/duckdb_gcc_zvl${zvl}"
    OUTPUT="$RESULT_DIR/tpch_zvl_${zvl}.csv"

    if [ -f "$OUTPUT" ]; then
        log "ZVL=${zvl} results already exist, skipping"
        continue
    fi

    # Compile with this ZVL value
    if [ ! -f "$BINARY" ]; then
        log "Compiling DuckDB with zvl${zvl}b (march=$march)..."
        compile_duckdb "gcc" "$march" "gcc_zvl${zvl}" "$BINARY" > /dev/null
    fi

    # Record binary size
    bin_size=$(ls -la "$BINARY" | awk '{print $5}')
    bin_size_h=$(ls -lh "$BINARY" | awk '{print $5}')
    log "ZVL=${zvl} binary size: $bin_size_h ($bin_size bytes)"

    log "Running TPC-H SF1 with zvl${zvl}b..."
    record_temp "zvl${zvl}_pre"

    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY" "$DB_FILE" "$OUTPUT" 3

    record_temp "zvl${zvl}_post"
    log "ZVL=${zvl} complete."
done

# ── Summary ──
SUMMARY="$RESULT_DIR/zvl_sweep_summary.log"
{
    echo "=== ZVL Parameter Sweep Summary ==="
    echo "Date: $(date)"
    echo ""
    printf "%-8s %-15s %-50s\n" "ZVL" "Binary_Size" "March"
    printf "%-8s %-15s %-50s\n" "---" "-----------" "-----"
    for zvl in $ZVL_VALUES; do
        BINARY="$RESULT_DIR/duckdb_gcc_zvl${zvl}"
        if [ -f "$BINARY" ]; then
            bin_size_h=$(ls -lh "$BINARY" | awk '{print $5}')
            march="rv64gcv_zicsr_zifencei_zihintpause_zvl${zvl}b"
            printf "%-8s %-15s %-50s\n" "$zvl" "$bin_size_h" "$march"
        fi
    done
} > "$SUMMARY"

log "Experiment 4b complete. Results in $RESULT_DIR/"
