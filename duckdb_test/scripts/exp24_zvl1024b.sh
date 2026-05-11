#!/bin/bash
# exp24_zvl1024b.sh — Experiment 24: ZVL1024b vs ZVL256b
#
# K3 has actual VLEN=1024, but our baseline uses zvl256b (min vector length hint = 256b).
# With zvl1024b, GCC knows vectors are at least 1024b wide and can:
#   - Eliminate runtime vsetvl overhead in tight loops
#   - Generate wider unrolled vector sequences
#   - Skip dynamic-length guards around vectorized code
#
# Hypothesis: zvl1024b → better static vectorization → measurable speedup on scan-heavy TPC-H
# Baseline: rv64gcv_zicsr_zifencei_zihintpause_zvl256b
# Exp24:    rv64gcv_zicsr_zifencei_zihintpause_zvl1024b

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp24_zvl1024b"
ensure_result_dir "$RESULT_DIR"

MARCH_ZVL1024="rv64gcv_zicsr_zifencei_zihintpause_zvl1024b"
BINARY_ZVL1024="$RESULT_DIR/duckdb_gcc_zvl1024b"

log "=== Experiment 24: ZVL1024b (match actual K3 VLEN) ==="
log "Baseline: zvl256b (conservative min-width hint)"
log "Exp24:    zvl1024b (match actual VLEN=1024, enable wider vectorization)"
log "March: $MARCH_ZVL1024"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_ZVL1024" ]; then
    log "Compiling DuckDB with zvl1024b..."
    compile_duckdb "gcc" "$MARCH_ZVL1024" "gcc_zvl1024b" "$BINARY_ZVL1024" > /dev/null
fi

BINARY_SIZE=$(ls -lh "$BINARY_ZVL1024" | awk '{print $5}')
log "Binary size: $BINARY_SIZE"

# Count V instructions — zvl1024b should produce more/wider vector sequences
V_COUNT=$(objdump -d "$BINARY_ZVL1024" 2>/dev/null | grep -cE '^\s+[0-9a-f]+:\s+[0-9a-f ]+\s+v[slmafiorxe]' || echo 0)
BASE_V=236205  # from exp2 baseline
log "V instructions: $V_COUNT (zvl256b baseline: $BASE_V)"

# Count vsetvl instructions — should decrease with zvl1024b (less dynamic length queries)
VSETVL_COUNT=$(objdump -d "$BINARY_ZVL1024" 2>/dev/null | grep -cE 'vsetvl' || echo 0)
log "vsetvl instructions: $VSETVL_COUNT"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_zvl1024b_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf} with zvl1024b..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_ZVL1024" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

LOG_FILE="$RESULT_DIR/zvl1024b_comparison.log"
{
    echo "=== Experiment 24: ZVL1024b vs ZVL256b (Baseline) ==="
    echo "Date: $(date)"
    echo "Baseline march: $MARCH_FULL (zvl256b)"
    echo "Exp24 march:    $MARCH_ZVL1024"
    echo "V instructions:    $V_COUNT (baseline: $BASE_V)"
    echo "vsetvl instructions: $VSETVL_COUNT"
    echo "Binary size:       $BINARY_SIZE (baseline: 40M)"
    echo ""
    printf "%-6s %-18s %-18s %-10s\n" "SF" "Baseline(s)" "ZVL1024b(s)" "Speedup"
    printf "%-6s %-18s %-18s %-10s\n" "---" "-----------" "-----------" "-------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        new_s="$RESULT_DIR/tpch_zvl1024b_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$new_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            new=$(grep '^Total' "$new_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base / $new" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s\n" "SF${sf}" "$base" "$new" "${speedup}x"
        fi
    done
    echo ""
    echo "K3 actual VLEN=1024; zvl1024b informs GCC of true vector width."
    echo "Speedup > 1.0 confirms compiler was leaving width-related perf on the table."
} > "$LOG_FILE"

log "Experiment 24 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
