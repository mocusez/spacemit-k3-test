#!/bin/bash
# run_tpch_queries.sh — Run TPC-H queries against a DuckDB database
# Usage: run_tpch_queries.sh <duckdb_binary> <db_file> <output_csv> [num_runs=3]

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

BINARY="$1"
DB_FILE="$2"
OUTPUT_CSV="$3"
NUM_RUNS="${4:-3}"

if [ ! -f "$BINARY" ]; then
    log "ERROR: DuckDB binary not found: $BINARY"
    exit 1
fi

if [ ! -f "$DB_FILE" ]; then
    log "ERROR: Database file not found: $DB_FILE"
    exit 1
fi

# Extract SF from db filename (e.g., tpch-sf1.db -> 1)
SF=$(echo "$(basename "$DB_FILE")" | grep -oP 'sf\K[0-9]+')

log "Running TPC-H queries: binary=$BINARY db=$DB_FILE sf=$SF runs=$NUM_RUNS"

# Write CSV header
echo "query,sf,run,time_seconds" > "$OUTPUT_CSV"

for q in $(seq 1 22); do
    SQL_FILE="$SQL_DIR/${q}.sql"
    if [ ! -f "$SQL_FILE" ]; then
        log "WARN: SQL file not found: $SQL_FILE, skipping"
        continue
    fi

    SQL_CONTENT=$(cat "$SQL_FILE")

    log "  Query $q: warmup..."
    record_temp "Q${q}_pre"
    drop_caches

    # Warmup run (discard result)
    taskset -c 0-7 "$BINARY" "$DB_FILE" -c "PRAGMA threads=$NUM_THREADS;" -c "$SQL_CONTENT" > /dev/null 2>&1 || true

    for run in $(seq 1 "$NUM_RUNS"); do
        drop_caches

        local_start=$(date +%s%N)
        taskset -c 0-7 "$BINARY" "$DB_FILE" -c "PRAGMA threads=$NUM_THREADS;" -c "$SQL_CONTENT" > /dev/null 2>&1
        local_end=$(date +%s%N)
        elapsed=$(echo "scale=6; ($local_end - $local_start) / 1000000000" | bc)

        echo "${q},${SF},${run},${elapsed}" >> "$OUTPUT_CSV"
        log "  Query $q run $run: ${elapsed}s"
    done

    record_temp "Q${q}_post"
done

# Generate summary with median times
SUMMARY_FILE="${OUTPUT_CSV%.csv}_summary.txt"
{
    echo "=== TPC-H Query Summary (SF=$SF, runs=$NUM_RUNS) ==="
    echo "Binary: $BINARY"
    echo "Database: $DB_FILE"
    echo "Date: $(date)"
    echo ""
    printf "%-8s %-12s %-12s %-12s\n" "Query" "Median(s)" "Min(s)" "Max(s)"
    printf "%-8s %-12s %-12s %-12s\n" "-----" "---------" "------" "------"

    for q in $(seq 1 22); do
        # Extract times for this query, sort them
        times=$(grep "^${q},${SF}," "$OUTPUT_CSV" | cut -d',' -f4 | sort -n)
        if [ -z "$times" ]; then
            printf "%-8s %-12s %-12s %-12s\n" "Q${q}" "N/A" "N/A" "N/A"
            continue
        fi
        count=$(echo "$times" | wc -l | tr -d ' ')
        min_t=$(echo "$times" | head -1)
        max_t=$(echo "$times" | tail -1)
        # Median: middle element (or average of two middle for even count)
        mid=$(( (count + 1) / 2 ))
        median=$(echo "$times" | sed -n "${mid}p")
        printf "%-8s %-12s %-12s %-12s\n" "Q${q}" "$median" "$min_t" "$max_t"
    done

    echo ""
    # Total median time
    total=$(grep -v "^query," "$OUTPUT_CSV" | cut -d',' -f4 | paste -sd+ | bc)
    echo "Total time (all runs summed): ${total}s"
} > "$SUMMARY_FILE"

log "Results saved to $OUTPUT_CSV"
log "Summary saved to $SUMMARY_FILE"
