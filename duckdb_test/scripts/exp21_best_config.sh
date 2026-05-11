#!/bin/bash
# exp21_best_config.sh — Experiment 21: Best practical configuration
# Combines all effective optimizations found so far:
#   1. LTO binary (Exp17): +1.9% SF1, smaller binary → better ICache
#   2. THP=always (Exp18): +1.6% SF1, +2.0% SF10 → less TLB pressure
#
# Question: Are these improvements additive?
# Expected combined: ~3-4% SF1, ~2-3% SF10
# This defines the "K3 best practice" config for DuckDB TPC-H
#
# Reuses Exp17 LTO binary — no recompile needed

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp21_best_config"
ensure_result_dir "$RESULT_DIR"

BINARY_LTO="$RESULT_BASE/exp17_lto/duckdb_gcc_lto"
THP_PATH="/sys/kernel/mm/transparent_hugepage/enabled"

log "=== Experiment 21: Best Configuration (LTO + THP=always) ==="
log "Combining: LTO binary (Exp17) + THP=always (Exp18)"
log "Binary: $BINARY_LTO"

if [ ! -f "$BINARY_LTO" ]; then
    log "ERROR: LTO binary not found at $BINARY_LTO"
    log "Please run Exp17 first"
    exit 1
fi

if [ ! -f "$THP_PATH" ]; then
    log "ERROR: THP not available"
    exit 1
fi

record_sysinfo "$RESULT_DIR/sysinfo.txt"

# Enable THP
log "Enabling THP=always..."
echo "always" > "$THP_PATH"
log "THP: $(cat "$THP_PATH")"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_best_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf} with LTO+THP=always..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_LTO" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

# Restore THP
log "Restoring THP to madvise..."
echo "madvise" > "$THP_PATH" 2>/dev/null || true

LOG_FILE="$RESULT_DIR/best_config_comparison.log"
{
    echo "=== Experiment 21: Best Config vs Baseline ==="
    echo "Date: $(date)"
    echo "Best config: LTO binary + THP=always"
    echo ""
    printf "%-6s %-18s %-18s %-12s %-12s %-12s\n" \
        "SF" "Baseline(s)" "Best(s)" "Speedup" "LTO_only" "THP_only"
    printf "%-6s %-18s %-18s %-12s %-12s %-12s\n" \
        "---" "-----------" "-------" "-------" "--------" "--------"

    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        best_s="$RESULT_DIR/tpch_best_sf${sf}_summary.txt"
        lto_s="$RESULT_BASE/exp17_lto/tpch_lto_sf${sf}_summary.txt"
        thp_s="$RESULT_BASE/exp18_hugepages/tpch_thp_always_sf${sf}_summary.txt"

        if [ -f "$base_s" ] && [ -f "$best_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            best=$(grep '^Total' "$best_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base / $best" | bc 2>/dev/null || echo "N/A")

            lto_sp="N/A"
            thp_sp="N/A"
            [ -f "$lto_s" ] && lto_t=$(grep '^Total' "$lto_s" | grep -oE '[0-9]+\.[0-9]+') && \
                lto_sp=$(echo "scale=4; $base / $lto_t" | bc 2>/dev/null || echo "N/A")
            [ -f "$thp_s" ] && thp_t=$(grep '^Total' "$thp_s" | grep -oE '[0-9]+\.[0-9]+') && \
                thp_sp=$(echo "scale=4; $base / $thp_t" | bc 2>/dev/null || echo "N/A")

            printf "%-6s %-18s %-18s %-12s %-12s %-12s\n" \
                "SF${sf}" "$base" "$best" "${speedup}x" "${lto_sp}x" "${thp_sp}x"
        fi
    done
    echo ""
    echo "LTO_only = Exp17 speedup vs baseline"
    echo "THP_only = Exp18 THP=always speedup vs THP=never"
    echo "Combined > LTO*THP suggests synergistic effect"
    echo "Combined ≈ LTO*THP suggests additive/independent effects"
} > "$LOG_FILE"

log "Experiment 21 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
