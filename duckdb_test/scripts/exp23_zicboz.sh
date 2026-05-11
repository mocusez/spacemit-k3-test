#!/bin/bash
# exp23_zicboz.sh — Experiment 23: Zicboz cache block zero instruction
# K3 supports Zicboz: cbo.zero instruction zeros a cache block directly to DRAM
# bypassing the cache (unlike regular stores which go through cache)
#
# Mechanism:
#   Regular memset: CPU → L1/L2/L3 cache → DRAM  (pollutes cache with zeros)
#   cbo.zero:       CPU → DRAM directly            (cache not used for zeros)
#
# TPC-H relevance:
#   DuckDB allocates and zeros large hash tables, sort buffers, and result vectors
#   for each query. If cbo.zero is used, these zero-initializations don't evict
#   hot data from LLC, reducing cache pollution for the ACTUAL query data.
#
# Expected: marginal benefit (~1-2%) if DuckDB has significant memset overhead
#           Zero benefit if DuckDB's hot data already fits in cache after allocation
#
# Unlike other ISA experiments, this helps a MEMORY-BOUND workload by reducing
# cache pollution — orthogonal to compute throughput.
#
# Baseline: rv64gcv_zicsr_zifencei_zihintpause_zvl256b
# Zicboz:   rv64gcv_zicsr_zifencei_zihintpause_zicbom_zicboz_zvl256b

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp23_zicboz"
ensure_result_dir "$RESULT_DIR"

# zicbom provides cbo.clean/flush/inval; zicboz adds cbo.zero
MARCH_ZICBOZ="rv64gcv_zicsr_zifencei_zihintpause_zicbom_zicboz_zvl256b"
BINARY_ZICBOZ="$RESULT_DIR/duckdb_gcc_zicboz"

log "=== Experiment 23: Zicboz Cache Block Zero ==="
log "Hypothesis: cbo.zero reduces cache pollution from DuckDB buffer init"
log "Context: Per-query analysis shows Q6(78%)/Q15(75%)/Q14(74%) most DRAM-bound"
log "Mechanism: cbo.zero bypasses LLC for zero-writes → more LLC for query data"
log "March: $MARCH_ZICBOZ"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_ZICBOZ" ]; then
    log "Compiling DuckDB with Zicboz..."
    compile_duckdb "gcc" "$MARCH_ZICBOZ" "gcc_zicboz" "$BINARY_ZICBOZ" > /dev/null
fi

log "Binary size: $(ls -lh "$BINARY_ZICBOZ" | awk '{print $5}')"

# Count cbo.zero instructions emitted
CBOZ_COUNT=$(objdump -d "$BINARY_ZICBOZ" 2>/dev/null | grep -cE 'cbo\.zero' || echo 0)
log "cbo.zero instructions emitted: $CBOZ_COUNT"

# Also count total cbo.* instructions
CBO_ALL=$(objdump -d "$BINARY_ZICBOZ" 2>/dev/null | grep -cE 'cbo\.' || echo 0)
log "Total cache block ops (cbo.*): $CBO_ALL"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_zicboz_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf} with Zicboz..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_ZICBOZ" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

LOG_FILE="$RESULT_DIR/zicboz_comparison.log"
{
    echo "=== Experiment 23: Zicboz vs Baseline ==="
    echo "Date: $(date)"
    echo "Baseline: $MARCH_FULL"
    echo "Zicboz:   $MARCH_ZICBOZ"
    echo "cbo.zero instructions emitted: $CBOZ_COUNT"
    echo "Total cbo.* instructions: $CBO_ALL"
    echo ""
    printf "%-6s %-18s %-18s %-10s\n" "SF" "Baseline(s)" "Zicboz(s)" "Speedup"
    printf "%-6s %-18s %-18s %-10s\n" "---" "-----------" "---------" "-------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        new_s="$RESULT_DIR/tpch_zicboz_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$new_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            new=$(grep '^Total' "$new_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base / $new" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s\n" "SF${sf}" "$base" "$new" "${speedup}x"
        fi
    done
    echo ""
    echo "Per-query DRAM% from Exp16 (most DRAM-bound = most likely to benefit):"
    echo "  Q6=78.1%, Q15=75.3%, Q14=74.2%, Q20=70.2%, Q19=69.3%"
    echo "Queries that benefit most = Zicboz helped reduce LLC pollution"
} > "$LOG_FILE"

log "Experiment 23 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
