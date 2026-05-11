#!/bin/bash
# exp29_lto_full_isa.sh — Experiment 29: LTO + Full K3 ISA march
#
# Combines two proven optimizations:
#   Exp17 LTO (baseline march):  binary 33M, SF1 +1.9%
#   Exp21 LTO+THP (baseline):    SF1 +3.4%, SF10 +2.0%  ← best config so far
#   Exp10 Full K3 ISA (no LTO):  SF1 ~0%  (ISA extensions alone don't help)
#
# Question: Does full K3 ISA + LTO synergize?
#   LTO can see across compilation units → may use Zba/Zvbb/Zicond in more contexts
#   Full ISA gives GCC more instruction choices for hot loops
#   Combined binary may be even smaller than LTO alone (fewer fallback paths)
#
# Full K3 march (from /proc/cpuinfo, GCC-compatible subset):
#   rv64gcv_zicsr_zifencei_zihintpause_zba_zbb_zbc_zbs_zicond_zicbop_zvbb_zvbc_zvfh_zvl256b
#
# Note: excludes zicbom/zicboz (no benefit, Exp23), zfa (no benefit, Exp19),
#       zihintntl (no benefit, Exp13), and crypto extensions (irrelevant for TPC-H)

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp29_lto_full_isa"
ensure_result_dir "$RESULT_DIR"

MARCH_FULL_ISA="rv64gcv_zicsr_zifencei_zihintpause_zba_zbb_zbc_zbs_zicond_zicbop_zvbb_zvbc_zvfh_zvl256b"
BINARY_LTO_FULL="$RESULT_DIR/duckdb_gcc_lto_full_isa"
THP_PATH="/sys/kernel/mm/transparent_hugepage/enabled"

log "=== Experiment 29: LTO + Full K3 ISA ==="
log "Combining: GCC LTO + full K3 ISA extensions + THP=always"
log "March: $MARCH_FULL_ISA"
log "Reference: Exp21 LTO+THP(baseline march)=+3.4% SF1"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_LTO_FULL" ]; then
    log "Compiling DuckDB with LTO + Full ISA..."
    prepare_duckdb_src
    cd "$DUCKDB_SRC"
    rm -rf build/release 2>/dev/null || true

    START=$(date +%s%N)
    GEN=ninja \
        OVERRIDE_GIT_DESCRIBE="$OVERRIDE_GIT_DESCRIBE" \
        CC="gcc -march=$MARCH_FULL_ISA -flto" \
        CXX="g++ -march=$MARCH_FULL_ISA -flto" \
        BUILD_EXTENSIONS=tpch \
        make 2>&1 | tail -3
    END=$(date +%s%N)
    ELAPSED=$(echo "scale=1; ($END - $START) / 1000000000" | bc)

    if [ -f "$DUCKDB_SRC/build/release/duckdb" ]; then
        cp "$DUCKDB_SRC/build/release/duckdb" "$BINARY_LTO_FULL"
        log "Compiled in ${ELAPSED}s"
    else
        log "ERROR: Build failed"; exit 1
    fi
fi

BINARY_SIZE=$(ls -lh "$BINARY_LTO_FULL" | awk '{print $5}')
V_COUNT=$(objdump -d "$BINARY_LTO_FULL" 2>/dev/null | grep -cE '^\s+[0-9a-f]+:\s+[0-9a-f ]+\s+v[slmafiorxe]' || echo 0)
log "Binary size: $BINARY_SIZE (LTO baseline: 33M) | V instructions: $V_COUNT (LTO baseline: 292774)"

# Enable THP
[ -f "$THP_PATH" ] && echo "always" > "$THP_PATH" && log "THP=always enabled"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_lto_full_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf}..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_LTO_FULL" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

# Restore THP
[ -f "$THP_PATH" ] && echo "madvise" > "$THP_PATH" 2>/dev/null || true

LOG_FILE="$RESULT_DIR/lto_full_isa_comparison.log"
{
    echo "=== Experiment 29: LTO+Full ISA+THP vs Baseline vs Exp21 Best ==="
    echo "Date: $(date)"
    echo "March: $MARCH_FULL_ISA + -flto + THP=always"
    echo "Binary size:    $BINARY_SIZE"
    echo "V instructions: $V_COUNT"
    echo ""
    printf "%-6s %-14s %-14s %-14s %-10s %-10s\n" "SF" "Baseline(s)" "Exp21_Best(s)" "LTO_Full(s)" "vs_Base" "vs_Exp21"
    printf "%-6s %-14s %-14s %-14s %-10s %-10s\n" "---" "-----------" "-------------" "-----------" "-------" "--------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        exp21_s="$RESULT_BASE/exp21_best_config/tpch_best_sf${sf}_summary.txt"
        new_s="$RESULT_DIR/tpch_lto_full_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$new_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            new=$(grep '^Total' "$new_s" | grep -oE '[0-9]+\.[0-9]+')
            sp_base=$(echo "scale=4; $base / $new" | bc 2>/dev/null || echo "N/A")
            exp21_t="N/A"; sp_exp21="N/A"
            [ -f "$exp21_s" ] && exp21_t=$(grep '^Total' "$exp21_s" | grep -oE '[0-9]+\.[0-9]+') && \
                sp_exp21=$(echo "scale=4; $exp21_t / $new" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-14s %-14s %-14s %-10s %-10s\n" \
                "SF${sf}" "$base" "$exp21_t" "$new" "${sp_base}x" "${sp_exp21}x"
        fi
    done
    echo ""
    echo "Exp21 Best Config (for reference): SF1 +3.4%, SF3 +2.3%, SF10 +2.0%"
} > "$LOG_FILE"

log "Experiment 29 complete."
cat "$LOG_FILE"
