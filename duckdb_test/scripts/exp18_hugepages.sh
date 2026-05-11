#!/bin/bash
# exp18_hugepages.sh — Experiment 18: Transparent Hugepages (THP) impact
# TPC-H scans large datasets; TLB miss overhead adds latency on top of DRAM latency
# Hugepages (2MB) reduce TLB misses vs standard pages (4KB)
#   - SF1 ~1GB data: ~256K 4KB pages → ~512 2MB pages → much fewer TLB entries needed
#   - SF10 ~10GB data: ~2.5M 4KB pages → ~5000 2MB pages
# No recompile needed — OS-level setting only
#
# Tests: THP=always vs THP=never (current system default)

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp18_hugepages"
ensure_result_dir "$RESULT_DIR"

BINARY="$RESULT_BASE/exp1_compile/duckdb_gcc_full"
THP_PATH="/sys/kernel/mm/transparent_hugepage/enabled"

log "=== Experiment 18: Transparent Hugepages (THP) Impact ==="
log "Hypothesis: 2MB pages reduce TLB pressure for large TPC-H scans"
log "Binary: $BINARY (reusing baseline, no recompile)"

if [ ! -f "$THP_PATH" ]; then
    log "ERROR: THP not available at $THP_PATH"
    exit 1
fi

CURRENT_THP=$(cat "$THP_PATH")
log "Current THP setting: $CURRENT_THP"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

run_with_thp() {
    local thp_mode="$1"   # "always" or "never"
    local sf="$2"
    local DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    local OUTPUT="$RESULT_DIR/tpch_thp_${thp_mode}_sf${sf}.csv"

    if [ -f "$OUTPUT" ]; then log "THP=${thp_mode} SF${sf} exists, skipping"; return; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; return; fi

    log "Setting THP=$thp_mode ..."
    echo "$thp_mode" > "$THP_PATH"
    log "THP is now: $(cat "$THP_PATH")"

    log "Running TPC-H SF${sf} with THP=$thp_mode..."
    record_temp "thp_${thp_mode}_sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY" "$DB_FILE" "$OUTPUT" 3
    record_temp "thp_${thp_mode}_sf${sf}_post"
    log "THP=$thp_mode SF${sf} complete."
}

# Run THP=never first (baseline-equivalent), then THP=always
for thp_mode in never always; do
    for sf in 1 3 10; do
        run_with_thp "$thp_mode" "$sf"
    done
done

# Restore original THP setting
log "Restoring THP to default (madvise)..."
echo "madvise" > "$THP_PATH" 2>/dev/null || echo "always" > "$THP_PATH" 2>/dev/null || true

LOG_FILE="$RESULT_DIR/hugepages_comparison.log"
{
    echo "=== Experiment 18: Transparent Hugepages (THP) Impact ==="
    echo "Date: $(date)"
    echo "Hypothesis: 2MB pages reduce TLB miss overhead for large scans"
    echo ""
    printf "%-6s %-18s %-18s %-10s\n" "SF" "THP=never(s)" "THP=always(s)" "Speedup"
    printf "%-6s %-18s %-18s %-10s\n" "---" "------------" "-------------" "-------"
    for sf in 1 3 10; do
        never_s="$RESULT_DIR/tpch_thp_never_sf${sf}_summary.txt"
        always_s="$RESULT_DIR/tpch_thp_always_sf${sf}_summary.txt"
        if [ -f "$never_s" ] && [ -f "$always_s" ]; then
            never=$(grep '^Total' "$never_s" | grep -oE '[0-9]+\.[0-9]+')
            always=$(grep '^Total' "$always_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $never / $always" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s\n" "SF${sf}" "$never" "$always" "${speedup}x"
        fi
    done
    echo ""
    echo "Note: THP=never forces 4KB pages (maximum TLB pressure)"
    echo "      THP=always uses 2MB pages where possible (minimum TLB pressure)"
    echo "      Speedup > 1.0 means TLB pressure was contributing to slowdown"
} > "$LOG_FILE"

log "Experiment 18 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
