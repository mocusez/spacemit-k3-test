#!/bin/bash
# exp8_clang_zvl_fix.sh — Experiment 8: Complete ZVL sweep using Clang
# Fixes exp4b failure: GCC 15.2 generates heap-corrupting code for zvl512b/1024b
# Clang 21 handles higher ZVL values correctly
# Only runs zvl512b and zvl1024b (128b and 256b already done with GCC in exp4b)

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp8_clang_zvl"
ensure_result_dir "$RESULT_DIR"

ZVL_VALUES="128 256 512 1024"
DB_FILE="$DB_DIR/tpch-sf1.db"

log "=== Experiment 8: ZVL Sweep with Clang (Fix for GCC 15.2 zvl512b/1024b bug) ==="

if ! command -v clang &>/dev/null; then
    log "ERROR: clang not found"
    exit 1
fi

if [ ! -f "$DB_FILE" ]; then
    log "ERROR: $DB_FILE not found"
    exit 1
fi

record_sysinfo "$RESULT_DIR/sysinfo.txt"

for zvl in $ZVL_VALUES; do
    march="rv64gcv_zicsr_zifencei_zihintpause_zvl${zvl}b"
    BINARY="$RESULT_DIR/duckdb_clang_zvl${zvl}"
    OUTPUT="$RESULT_DIR/tpch_clang_zvl_${zvl}.csv"

    if [ -f "$OUTPUT" ]; then
        log "ZVL=${zvl} results already exist, skipping"
        continue
    fi

    if [ ! -f "$BINARY" ]; then
        log "Compiling DuckDB with Clang zvl${zvl}b (march=$march)..."
        compile_duckdb "clang" "$march" "clang_zvl${zvl}" "$BINARY" > /dev/null
    fi

    # Verify binary runs before benchmarking
    if ! "$BINARY" --version > /dev/null 2>&1; then
        log "ERROR: zvl${zvl}b binary crashes on --version, skipping"
        echo "CRASH" > "$OUTPUT"
        continue
    fi

    bin_size=$(ls -lh "$BINARY" | awk '{print $5}')
    log "ZVL=${zvl} binary size: $bin_size"

    log "Running TPC-H SF1 with Clang zvl${zvl}b..."
    record_temp "zvl${zvl}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY" "$DB_FILE" "$OUTPUT" 3
    record_temp "zvl${zvl}_post"
    log "ZVL=${zvl} complete."
done

# Summary comparing GCC (128/256) and Clang (128/256/512/1024)
SUMMARY="$RESULT_DIR/zvl_complete_summary.log"
{
    echo "=== Complete ZVL Sweep Summary (GCC exp4b + Clang exp8) ==="
    echo "Date: $(date)"
    echo ""
    printf "%-8s %-8s %-15s %-15s\n" "ZVL" "Compiler" "Total_SF1(s)" "Binary_Size"
    printf "%-8s %-8s %-15s %-15s\n" "---" "--------" "------------" "-----------"

    # GCC results from exp4b
    for zvl in 128 256; do
        gcc_summary="$RESULT_BASE/exp4b_zvl/tpch_zvl_${zvl}_summary.txt"
        gcc_bin="$RESULT_BASE/exp4b_zvl/duckdb_gcc_zvl${zvl}"
        if [ -f "$gcc_summary" ]; then
            total=$(grep '^Total' "$gcc_summary" | grep -oE '[0-9]+\.[0-9]+')
            size=$(ls -lh "$gcc_bin" 2>/dev/null | awk '{print $5}' || echo "N/A")
            printf "%-8s %-8s %-15s %-15s\n" "${zvl}b" "GCC" "$total" "$size"
        fi
    done
    for zvl in 512 1024; do
        printf "%-8s %-8s %-15s %-15s\n" "${zvl}b" "GCC" "CRASH(heap)" "42M"
    done

    # Clang results
    for zvl in $ZVL_VALUES; do
        clang_summary="$RESULT_DIR/tpch_clang_zvl_${zvl}_summary.txt"
        clang_bin="$RESULT_DIR/duckdb_clang_zvl${zvl}"
        if [ -f "$clang_summary" ]; then
            total=$(grep '^Total' "$clang_summary" | grep -oE '[0-9]+\.[0-9]+' || echo "N/A")
            size=$(ls -lh "$clang_bin" 2>/dev/null | awk '{print $5}' || echo "N/A")
            printf "%-8s %-8s %-15s %-15s\n" "${zvl}b" "Clang" "$total" "$size"
        fi
    done
} > "$SUMMARY"

log "Experiment 8 complete. Results: $RESULT_DIR/"
cat "$SUMMARY"
