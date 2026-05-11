#!/bin/bash
# exp10_full_isa.sh — Experiment 10 (revised): Full K3 ISA vs baseline
# GCC does NOT support -march=native on RISC-V; use explicit curated ISA string
# K3 cpuinfo ISA: rv64imafdcvh_zba_zbb_zbc_zbs_zicond_zvbb_zvbc_zvfh_...
# Adds over baseline: zba(already in Zbb test)+zbc+zicond+zvbb+zvbc+zvfh

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp10_full_isa"
ensure_result_dir "$RESULT_DIR"

# Full curated ISA: baseline + zbc (bitmanip carry-less mult) + zicond (cond ops)
#                  + zvbb+zvbc (vector bitmanip) + zvfh (vector half-precision)
MARCH_FULL_ISA="rv64gcv_zba_zbb_zbc_zbs_zicond_zvbb_zvbc_zvfh_zicsr_zifencei_zihintpause_zvl256b"
BINARY_FULL_ISA="$RESULT_DIR/duckdb_gcc_full_isa"
BINARY_BASELINE="$RESULT_BASE/exp1_compile/duckdb_gcc_full"

log "=== Experiment 10: Full K3 ISA Performance ==="
log "Baseline: $MARCH_FULL"
log "Full ISA: $MARCH_FULL_ISA"
log "New extensions vs baseline: +zba +zbc +zicond +zvbb +zvbc +zvfh"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_FULL_ISA" ]; then
    log "Compiling DuckDB with full K3 ISA..."
    compile_duckdb "gcc" "$MARCH_FULL_ISA" "gcc_full_isa" "$BINARY_FULL_ISA" > /dev/null
fi

log "Binary sizes:"
log "  Baseline: $(ls -lh "$BINARY_BASELINE" | awk '{print $5}')"
log "  Full ISA: $(ls -lh "$BINARY_FULL_ISA" | awk '{print $5}')"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_full_isa_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then
        log "SF${sf} results exist, skipping"
        continue
    fi
    if [ ! -f "$DB_FILE" ]; then
        log "WARN: $DB_FILE not found, skipping SF${sf}"
        continue
    fi
    log "Running TPC-H SF${sf} with full ISA..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_FULL_ISA" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

LOG_FILE="$RESULT_DIR/full_isa_comparison.log"
{
    echo "=== Experiment 10: Full K3 ISA vs Baseline ==="
    echo "Date: $(date)"
    echo "Baseline: $MARCH_FULL"
    echo "Full ISA: $MARCH_FULL_ISA"
    echo ""
    printf "%-6s %-18s %-18s %-10s\n" "SF" "Baseline(s)" "Full_ISA(s)" "Speedup"
    printf "%-6s %-18s %-18s %-10s\n" "---" "-----------" "-----------" "-------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        new_s="$RESULT_DIR/tpch_full_isa_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$new_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            new=$(grep '^Total' "$new_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base / $new" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s\n" "SF${sf}" "$base" "$new" "${speedup}x"
        fi
    done
} > "$LOG_FILE"

log "Experiment 10 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
