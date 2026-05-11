#!/bin/bash
# exp5_no_c_ext.sh — Experiment 5: C extension impact on binary size
# Compiles without C extension and compares binary size with baseline

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp5_c_ext"
ensure_result_dir "$RESULT_DIR"

BINARY_NO_C="$RESULT_DIR/duckdb_gcc_no_c"
BINARY_BASELINE="$RESULT_BASE/exp1_compile/duckdb_gcc_full"

log "=== Experiment 5: C Extension Impact on Binary Size ==="

# Compile without C extension
if [ ! -f "$BINARY_NO_C" ]; then
    log "Compiling DuckDB without C extension (march=$MARCH_NO_C)..."
    compile_duckdb "gcc" "$MARCH_NO_C" "gcc_no_c" "$BINARY_NO_C" > /dev/null
fi

# Ensure baseline binary exists
if [ ! -f "$BINARY_BASELINE" ]; then
    log "Baseline binary not found, compiling..."
    BINARY_BASELINE="$RESULT_DIR/duckdb_gcc_baseline"
    compile_duckdb "gcc" "$MARCH_FULL" "gcc_full_ref" "$BINARY_BASELINE" > /dev/null
fi

record_sysinfo "$RESULT_DIR/sysinfo.txt"

# ── Collect binary size data ──
LOG_FILE="$RESULT_DIR/binary_sizes.log"
{
    echo "=== Experiment 5: C Extension Binary Size Comparison ==="
    echo "Date: $(date)"
    echo ""

    echo "--- Baseline (with C extension) ---"
    echo "March: $MARCH_FULL"
    echo "Binary: $BINARY_BASELINE"
    ls -la "$BINARY_BASELINE"
    echo ""
    echo "Section sizes:"
    size "$BINARY_BASELINE" 2>/dev/null || echo "size command not available"
    echo ""

    echo "--- Without C extension ---"
    echo "March: $MARCH_NO_C"
    echo "Binary: $BINARY_NO_C"
    ls -la "$BINARY_NO_C"
    echo ""
    echo "Section sizes:"
    size "$BINARY_NO_C" 2>/dev/null || echo "size command not available"
    echo ""

    # Text section comparison via objdump
    echo "--- Text Section (objdump) ---"
    baseline_text=$(objdump -h "$BINARY_BASELINE" 2>/dev/null | awk '/.text/{print strtonum("0x"$3)}' || echo "0")
    no_c_text=$(objdump -h "$BINARY_NO_C" 2>/dev/null | awk '/.text/{print strtonum("0x"$3)}' || echo "0")
    echo "Baseline .text size: $baseline_text bytes"
    echo "No-C .text size:     $no_c_text bytes"

    if [ "$baseline_text" -gt 0 ] 2>/dev/null; then
        increase=$(echo "scale=2; ($no_c_text - $baseline_text) * 100 / $baseline_text" | bc 2>/dev/null || echo "N/A")
        echo "Increase: ${increase}%"
    fi
    echo ""

    # Overall file size comparison
    baseline_size=$(stat -c%s "$BINARY_BASELINE" 2>/dev/null || stat -f%z "$BINARY_BASELINE" 2>/dev/null || echo "0")
    no_c_size=$(stat -c%s "$BINARY_NO_C" 2>/dev/null || stat -f%z "$BINARY_NO_C" 2>/dev/null || echo "0")
    echo "--- Overall File Size ---"
    echo "Baseline: $baseline_size bytes"
    echo "No-C:     $no_c_size bytes"
    if [ "$baseline_size" -gt 0 ] 2>/dev/null; then
        increase=$(echo "scale=2; ($no_c_size - $baseline_size) * 100 / $baseline_size" | bc 2>/dev/null || echo "N/A")
        echo "Increase: ${increase}%"
    fi
} > "$LOG_FILE"

log "Experiment 5 complete. Results: $LOG_FILE"
cat "$LOG_FILE"
