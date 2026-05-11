#!/bin/bash
# exp15_zicbop_prefetch.sh — Experiment 15: Zicbop cache prefetch hints
# K3 supports Zicbop: prefetch.r / prefetch.w / prefetch.i instructions
# Compiler with -march=..._zicbop... can emit software prefetch hints
# This is fundamentally different from Zihintntl (non-temporal):
#   - Zihintntl: bypass cache for streaming (anti-cache)
#   - Zicbop: proactively warm cache for future accesses (pro-cache)
# For sequential TPC-H scans, prefetching ahead of computation may hide DRAM latency
#
# Baseline: rv64gcv_zicsr_zifencei_zihintpause_zvl256b (Exp2)
# Zicbop:   rv64gcv_zicsr_zifencei_zihintpause_zicbop_zvl256b

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp15_zicbop"
ensure_result_dir "$RESULT_DIR"

MARCH_ZICBOP="rv64gcv_zicsr_zifencei_zihintpause_zicbop_zvl256b"
BINARY_ZICBOP="$RESULT_DIR/duckdb_gcc_zicbop"

log "=== Experiment 15: Zicbop Software Prefetch Hints ==="
log "Hypothesis: Compiler-generated prefetch.r hints reduce DRAM access latency"
log "Context: Exp9 IPC=0.78 (memory-bound); Exp13 Zihintntl had no effect"
log "Distinction: Zicbop prefetches data INTO cache; Zihintntl bypasses it"
log "March: $MARCH_ZICBOP"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_ZICBOP" ]; then
    log "Compiling DuckDB with Zicbop..."
    compile_duckdb "gcc" "$MARCH_ZICBOP" "gcc_zicbop" "$BINARY_ZICBOP" > /dev/null
fi

log "Binary size: $(ls -lh "$BINARY_ZICBOP" | awk '{print $5}')"

# Check if compiler actually emitted prefetch instructions
PREFETCH_COUNT=$(objdump -d "$BINARY_ZICBOP" 2>/dev/null | grep -c 'prefetch' || echo 0)
log "Prefetch instructions in binary: $PREFETCH_COUNT"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_zicbop_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf} with Zicbop..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_ZICBOP" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

LOG_FILE="$RESULT_DIR/zicbop_comparison.log"
{
    echo "=== Experiment 15: Zicbop Prefetch vs Baseline ==="
    echo "Date: $(date)"
    echo "Baseline: $MARCH_FULL"
    echo "Zicbop:   $MARCH_ZICBOP"
    echo "Prefetch instructions emitted: $PREFETCH_COUNT"
    echo ""
    printf "%-6s %-18s %-18s %-10s\n" "SF" "Baseline(s)" "Zicbop(s)" "Speedup"
    printf "%-6s %-18s %-18s %-10s\n" "---" "-----------" "---------" "-------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        new_s="$RESULT_DIR/tpch_zicbop_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$new_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            new=$(grep '^Total' "$new_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base / $new" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s\n" "SF${sf}" "$base" "$new" "${speedup}x"
        fi
    done
    echo ""
    echo "Reference experiments:"
    echo "  Exp13 Zihintntl SF1: 0.9950x (non-temporal hints bypassed cache — no help)"
    echo "  Zicbop proactively prefetches → different mechanism, may help latency hiding"
} > "$LOG_FILE"

log "Experiment 15 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
