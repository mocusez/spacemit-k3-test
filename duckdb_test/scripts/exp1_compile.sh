#!/bin/bash
# exp1_compile.sh — Experiment 1: GCC vs Clang compilation time comparison
# Records wall time and binary size for each compiler

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp1_compile"
ensure_result_dir "$RESULT_DIR"

LOG_FILE="$RESULT_DIR/compile_times.log"
SYSINFO_FILE="$RESULT_DIR/sysinfo.txt"

log "=== Experiment 1: Compilation Time (GCC vs Clang) ==="
record_sysinfo "$SYSINFO_FILE"

BINARY_GCC="$RESULT_DIR/duckdb_gcc_full"
BINARY_CLANG="$RESULT_DIR/duckdb_clang_full"

{
    echo "=== Experiment 1: Compilation Time ==="
    echo "Date: $(date)"
    echo "DuckDB version: v1.4.3"
    echo ""
    printf "%-10s %-50s %-15s %-15s\n" "Compiler" "March" "Wall_Time(s)" "Binary_Size"
    printf "%-10s %-50s %-15s %-15s\n" "--------" "-----" "-----------" "-----------"
} > "$LOG_FILE"

# ── GCC compilation ──
record_temp "gcc_pre"
if [ -f "$BINARY_GCC" ]; then
    log "GCC binary already exists, skipping compilation"
    gcc_time="(cached)"
else
    log "Starting GCC compilation..."
    gcc_time=$(compile_duckdb "gcc" "$MARCH_FULL" "gcc_full" "$BINARY_GCC")
    log "GCC compilation completed in ${gcc_time}s"
fi
record_temp "gcc_post"

gcc_size=$(ls -la "$BINARY_GCC" | awk '{print $5}')
gcc_size_human=$(ls -lh "$BINARY_GCC" | awk '{print $5}')

# ── Clang compilation ──
# Check if clang is available
if ! command -v clang &>/dev/null; then
    log "ERROR: clang not found. Skipping Clang compilation."
    clang_time="N/A"
    clang_size="N/A"
    clang_size_human="N/A"
else
    record_temp "clang_pre"
    if [ -f "$BINARY_CLANG" ]; then
        log "Clang binary already exists, skipping compilation"
        clang_time="(cached)"
    else
        log "Starting Clang compilation..."
        clang_time=$(compile_duckdb "clang" "$MARCH_FULL" "clang_full" "$BINARY_CLANG")
        log "Clang compilation completed in ${clang_time}s"
    fi
    record_temp "clang_post"
    clang_size=$(ls -la "$BINARY_CLANG" | awk '{print $5}')
    clang_size_human=$(ls -lh "$BINARY_CLANG" | awk '{print $5}')
fi

# ── Write results ──
{
    printf "%-10s %-50s %-15s %-15s\n" "GCC" "$MARCH_FULL" "$gcc_time" "$gcc_size_human ($gcc_size bytes)"
    printf "%-10s %-50s %-15s %-15s\n" "Clang" "$MARCH_FULL" "$clang_time" "${clang_size_human:-N/A} (${clang_size:-N/A} bytes)"
} >> "$LOG_FILE"

log "Experiment 1 complete. Results: $LOG_FILE"
