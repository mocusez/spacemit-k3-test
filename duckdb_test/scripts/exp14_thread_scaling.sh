#!/bin/bash
# exp14_thread_scaling.sh — Experiment 14: Thread scaling analysis
# Tests TPC-H SF1/SF10 with 1/2/4/8 threads using the baseline binary (no recompile)
# Hypothesis: Memory bandwidth saturates before reaching 8 threads
# Evidence from Exp9: IPC=0.78 (memory-bound), peak IPC=4.0
# If bandwidth saturates at N<8 threads, speedup plateaus — confirming memory bottleneck

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp14_thread_scaling"
ensure_result_dir "$RESULT_DIR"

BINARY="$RESULT_BASE/exp1_compile/duckdb_gcc_full"

log "=== Experiment 14: Thread Scaling Analysis ==="
log "Hypothesis: Memory bandwidth saturates at N < 8 threads (IPC bottleneck)"
log "Binary: $BINARY (reusing baseline GCC+V, no recompile)"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY" ]; then
    log "ERROR: Baseline binary not found: $BINARY"
    exit 1
fi

run_with_threads() {
    local threads="$1"
    local sf="$2"
    local DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    local OUTPUT="$RESULT_DIR/tpch_t${threads}_sf${sf}.csv"

    if [ -f "$OUTPUT" ]; then
        log "t${threads} SF${sf} exists, skipping"
        return
    fi
    if [ ! -f "$DB_FILE" ]; then
        log "WARN: $DB_FILE missing, skipping SF${sf}"
        return
    fi

    log "Running TPC-H SF${sf} with ${threads} threads..."
    record_temp "t${threads}_sf${sf}_pre"

    echo "query,sf,run,time_seconds" > "$OUTPUT"

    for q in $(seq 1 22); do
        SQL_FILE="$SQL_DIR/${q}.sql"
        [ -f "$SQL_FILE" ] || continue
        SQL_CONTENT=$(cat "$SQL_FILE")

        drop_caches
        # Warmup
        taskset -c 0-7 "$BINARY" "$DB_FILE" \
            -c "PRAGMA threads=${threads};" \
            -c "$SQL_CONTENT" > /dev/null 2>&1 || true

        for run in 1 2 3; do
            drop_caches
            t_start=$(date +%s%N)
            taskset -c 0-7 "$BINARY" "$DB_FILE" \
                -c "PRAGMA threads=${threads};" \
                -c "$SQL_CONTENT" > /dev/null 2>&1
            t_end=$(date +%s%N)
            elapsed=$(echo "scale=6; ($t_end - $t_start) / 1000000000" | bc)
            echo "${q},${sf},${run},${elapsed}" >> "$OUTPUT"
        done

        log "  Q${q} (${threads}T, SF${sf}): done"
    done

    # Generate summary (format compatible with other experiments)
    SUMMARY="${OUTPUT%.csv}_summary.txt"
    {
        echo "=== TPC-H Query Summary (SF=${sf}, threads=${threads}) ==="
        echo "Binary: $BINARY"
        printf "%-8s %-12s %-12s %-12s\n" "Query" "Median(s)" "Min(s)" "Max(s)"
        printf "%-8s %-12s %-12s %-12s\n" "-----" "---------" "------" "------"
        for q in $(seq 1 22); do
            times=$(grep "^${q},${sf}," "$OUTPUT" | cut -d',' -f4 | sort -n)
            [ -z "$times" ] && printf "%-8s %-12s %-12s %-12s\n" "Q${q}" "N/A" "N/A" "N/A" && continue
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

    record_temp "t${threads}_sf${sf}_post"
    log "t${threads} SF${sf} complete."
}

# Run sequentially: each thread count, each SF
for threads in 1 2 4 8; do
    for sf in 1 10; do
        run_with_threads "$threads" "$sf"
    done
done

# Generate scaling comparison report
LOG_FILE="$RESULT_DIR/thread_scaling.log"
{
    echo "=== Experiment 14: Thread Scaling Results ==="
    echo "Date: $(date)"
    echo "Binary: GCC baseline (rv64gcv_zicsr_zifencei_zihintpause_zvl256b)"
    echo ""

    for sf in 1 10; do
        echo "--- SF${sf} (Sequential TPC-H, 22 queries) ---"
        printf "%-10s %-18s %-12s %-12s\n" "Threads" "Total(s)" "Speedup" "Efficiency"
        printf "%-10s %-18s %-12s %-12s\n" "-------" "--------" "-------" "----------"

        ref_s="$RESULT_DIR/tpch_t1_sf${sf}_summary.txt"
        ref=$(grep '^Total' "$ref_s" 2>/dev/null | grep -oE '[0-9]+\.[0-9]+' || echo "")

        for threads in 1 2 4 8; do
            s="$RESULT_DIR/tpch_t${threads}_sf${sf}_summary.txt"
            if [ -f "$s" ]; then
                total=$(grep '^Total' "$s" | grep -oE '[0-9]+\.[0-9]+')
                if [ -n "$ref" ] && [ -n "$total" ]; then
                    speedup=$(echo "scale=3; $ref / $total" | bc 2>/dev/null || echo "N/A")
                    efficiency=$(echo "scale=3; $speedup / $threads * 100" | bc 2>/dev/null || echo "N/A")
                    printf "%-10s %-18s %-12s %-12s\n" "${threads}T" "$total" "${speedup}x" "${efficiency}%"
                else
                    printf "%-10s %-18s %-12s %-12s\n" "${threads}T" "${total:-N/A}" "N/A" "N/A"
                fi
            fi
        done
        echo ""
    done

    echo "Note: Linear scaling = compute-bound; sub-linear = memory-bound"
    echo "Efficiency = speedup / threads * 100% (100% = perfect linear scaling)"
} > "$LOG_FILE"

log "Experiment 14 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
