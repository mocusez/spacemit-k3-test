#!/bin/bash
# exp16_warm_cache.sh — Experiment 16: Warm cache vs cold cache performance
# Quantifies how much of DuckDB TPC-H slowdown is pure DRAM latency vs computation
# Cold: drop caches before each query (forces DRAM access) — current methodology
# Warm: NO cache drop between runs (data stays in page cache / LLC)
#
# Expected: warm cache significantly faster → confirms DRAM bandwidth is the bottleneck
# If warm ≈ cold: bottleneck is CPU compute, not memory
# Magnitude of warm/cold gap = "memory bottleneck depth"
#
# No recompile needed — reuses baseline binary

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp16_warm_cache"
ensure_result_dir "$RESULT_DIR"

BINARY="$RESULT_BASE/exp1_compile/duckdb_gcc_full"

log "=== Experiment 16: Warm Cache vs Cold Cache ==="
log "Hypothesis: Warm cache eliminates DRAM bottleneck, revealing CPU-bound ceiling"
log "Binary: $BINARY (reusing baseline, no recompile)"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY" ]; then
    log "ERROR: Baseline binary not found: $BINARY"
    exit 1
fi

run_warm() {
    local sf="$1"
    local DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    local OUTPUT="$RESULT_DIR/tpch_warm_sf${sf}.csv"

    if [ -f "$OUTPUT" ]; then log "warm SF${sf} exists, skipping"; return; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; return; fi

    log "Running TPC-H SF${sf} WARM CACHE (no drop_caches)..."
    record_temp "warm_sf${sf}_pre"

    echo "query,sf,run,time_seconds" > "$OUTPUT"

    # Single warmup run with cache drop to prime the page cache
    drop_caches
    log "  Priming page cache with warmup run..."
    for q in $(seq 1 22); do
        SQL_FILE="$SQL_DIR/${q}.sql"
        [ -f "$SQL_FILE" ] || continue
        SQL_CONTENT=$(cat "$SQL_FILE")
        taskset -c 0-7 "$BINARY" "$DB_FILE" \
            -c "PRAGMA threads=$NUM_THREADS;" \
            -c "$SQL_CONTENT" > /dev/null 2>&1 || true
    done
    log "  Page cache primed. Running 5 timed runs WITHOUT drop_caches..."

    # 5 timed runs without cache drops
    for run in $(seq 1 5); do
        for q in $(seq 1 22); do
            SQL_FILE="$SQL_DIR/${q}.sql"
            [ -f "$SQL_FILE" ] || continue
            SQL_CONTENT=$(cat "$SQL_FILE")

            t_start=$(date +%s%N)
            taskset -c 0-7 "$BINARY" "$DB_FILE" \
                -c "PRAGMA threads=$NUM_THREADS;" \
                -c "$SQL_CONTENT" > /dev/null 2>&1
            t_end=$(date +%s%N)
            elapsed=$(echo "scale=6; ($t_end - $t_start) / 1000000000" | bc)
            echo "${q},${sf},${run},${elapsed}" >> "$OUTPUT"
        done
        # Sum this run
        run_total=$(grep ",${sf},${run}," "$OUTPUT" | cut -d',' -f4 | paste -sd+ | bc)
        log "  Run ${run}: ${run_total}s"
    done

    # Summary
    SUMMARY="${OUTPUT%.csv}_summary.txt"
    {
        echo "=== TPC-H Warm Cache Summary (SF=${sf}, runs=5, NO drop_caches) ==="
        echo "Binary: $BINARY"
        printf "%-8s %-12s %-12s %-12s\n" "Query" "Median(s)" "Min(s)" "Max(s)"
        printf "%-8s %-12s %-12s %-12s\n" "-----" "---------" "------" "------"
        for q in $(seq 1 22); do
            times=$(grep "^${q},${sf}," "$OUTPUT" | cut -d',' -f4 | sort -n)
            [ -z "$times" ] && continue
            count=$(echo "$times" | wc -l | tr -d ' ')
            mid=$(( (count + 1) / 2 ))
            median=$(echo "$times" | sed -n "${mid}p")
            min_t=$(echo "$times" | head -1)
            max_t=$(echo "$times" | tail -1)
            printf "%-8s %-12s %-12s %-12s\n" "Q${q}" "$median" "$min_t" "$max_t"
        done
        total=$(grep -v "^query," "$OUTPUT" | cut -d',' -f4 | paste -sd+ | bc)
        echo ""
        echo "Total time (all runs summed): ${total}s"
    } > "$SUMMARY"

    record_temp "warm_sf${sf}_post"
    log "warm SF${sf} complete."
}

for sf in 1 10; do
    run_warm "$sf"
done

LOG_FILE="$RESULT_DIR/warm_vs_cold.log"
{
    echo "=== Experiment 16: Warm Cache vs Cold Cache ==="
    echo "Date: $(date)"
    echo "Methodology:"
    echo "  Cold: drop_caches before every query run (current baseline)"
    echo "  Warm: page cache primed once, then 5 runs with NO drop_caches"
    echo "  Warm median = 5-run median; Cold median = from exp2 (3-run median)"
    echo ""
    printf "%-6s %-18s %-18s %-10s %-12s\n" "SF" "Cold(s/run)" "Warm(s/run)" "Speedup" "Bottleneck%"
    printf "%-6s %-18s %-18s %-10s %-12s\n" "---" "-----------" "-----------" "-------" "-----------"

    for sf in 1 10; do
        cold_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        warm_s="$RESULT_DIR/tpch_warm_sf${sf}_summary.txt"
        if [ -f "$cold_s" ] && [ -f "$warm_s" ]; then
            cold_total=$(grep '^Total' "$cold_s" | grep -oE '[0-9]+\.[0-9]+')
            warm_total=$(grep '^Total' "$warm_s" | grep -oE '[0-9]+\.[0-9]+')
            # cold_total = sum of 3 runs; warm_total = sum of 5 runs
            # normalize to per-run time
            cold_per=$(echo "scale=4; $cold_total / 3" | bc)
            warm_per=$(echo "scale=4; $warm_total / 5" | bc)
            speedup=$(echo "scale=4; $cold_per / $warm_per" | bc 2>/dev/null || echo "N/A")
            # bottleneck% = how much time is attributable to DRAM access
            # = (cold - warm) / cold * 100
            bottleneck=$(echo "scale=1; ($cold_per - $warm_per) / $cold_per * 100" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s %-12s\n" \
                "SF${sf}" "${cold_per}" "${warm_per}" "${speedup}x" "${bottleneck}%"
        fi
    done
    echo ""
    echo "Speedup = cold/warm per-run time"
    echo "Bottleneck% = fraction of cold execution time spent on DRAM access"
    echo "(warm cache ≈ LLC-only, so bottleneck% ≈ DRAM contribution)"
} > "$LOG_FILE"

log "Experiment 16 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
