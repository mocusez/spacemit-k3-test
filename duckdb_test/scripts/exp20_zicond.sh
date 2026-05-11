#!/bin/bash
# exp20_zicond.sh — Experiment 20: Zicond integer conditional operations (standalone)
# K3 supports Zicond: czero.eqz rd,rs1,rs2 and czero.nez rd,rs1,rs2
# These produce branch-free conditional zero operations, eliminating branch mispredictions
#
# TPC-H relevance (queries with heavy conditionals):
#   Q1:  GROUP BY l_returnflag, l_linestatus + CASE WHEN
#   Q6:  WHERE clause with 4 range conditions (branch-intensive filter)
#   Q14: 100.00 * SUM(CASE WHEN p_type LIKE 'PROMO%' THEN ... END)
#   Q12: CASE WHEN l_shipmode IN ('MAIL','SHIP') THEN ...
#
# Note: Exp10 (full ISA) included zicond but showed <1% overall.
# This standalone test isolates zicond's specific contribution.
#
# Baseline: rv64gcv_zicsr_zifencei_zihintpause_zvl256b
# Zicond:   rv64gcv_zicond_zicsr_zifencei_zihintpause_zvl256b

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp20_zicond"
ensure_result_dir "$RESULT_DIR"

MARCH_ZICOND="rv64gcv_zicond_zicsr_zifencei_zihintpause_zvl256b"
BINARY_ZICOND="$RESULT_DIR/duckdb_gcc_zicond"

log "=== Experiment 20: Zicond Integer Conditional Operations ==="
log "Hypothesis: Branch-free conditionals reduce misprediction penalty in filters"
log "Target queries: Q1, Q6, Q12, Q14 (CASE WHEN / multi-condition WHERE)"
log "March: $MARCH_ZICOND"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_ZICOND" ]; then
    log "Compiling DuckDB with Zicond..."
    compile_duckdb "gcc" "$MARCH_ZICOND" "gcc_zicond" "$BINARY_ZICOND" > /dev/null
fi

log "Binary size: $(ls -lh "$BINARY_ZICOND" | awk '{print $5}')"

# Count Zicond instructions
ZICOND_COUNT=$(objdump -d "$BINARY_ZICOND" 2>/dev/null | grep -cE '^\s+[0-9a-f]+:\s+[0-9a-f ]+\s+czero\.' || echo 0)
log "Zicond instructions emitted: $ZICOND_COUNT"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_zicond_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf} with Zicond..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_ZICOND" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

LOG_FILE="$RESULT_DIR/zicond_comparison.log"
{
    echo "=== Experiment 20: Zicond vs Baseline ==="
    echo "Date: $(date)"
    echo "Baseline: $MARCH_FULL"
    echo "Zicond:   $MARCH_ZICOND"
    echo "Zicond instructions emitted: $ZICOND_COUNT"
    echo ""
    printf "%-6s %-18s %-18s %-10s\n" "SF" "Baseline(s)" "Zicond(s)" "Speedup"
    printf "%-6s %-18s %-18s %-10s\n" "---" "-----------" "---------" "-------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        new_s="$RESULT_DIR/tpch_zicond_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$new_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            new=$(grep '^Total' "$new_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base / $new" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s\n" "SF${sf}" "$base" "$new" "${speedup}x"
        fi
    done
    echo ""
    echo "Per-query analysis for conditional-heavy queries:"
    for q in 1 6 12 14; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf1_summary.txt"
        new_s="$RESULT_DIR/tpch_zicond_sf1_summary.txt"
        if [ -f "$base_s" ] && [ -f "$new_s" ]; then
            base_q=$(grep "^Q${q} " "$base_s" | awk '{print $2}')
            new_q=$(grep "^Q${q} " "$new_s" | awk '{print $2}')
            if [ -n "$base_q" ] && [ -n "$new_q" ]; then
                sp=$(echo "scale=4; $base_q / $new_q" | bc 2>/dev/null || echo "N/A")
                printf "  Q%-3s baseline=%-10s zicond=%-10s speedup=%s\n" "$q" "$base_q" "$new_q" "${sp}x"
            fi
        fi
    done
} > "$LOG_FILE"

log "Experiment 20 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
