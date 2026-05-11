#!/bin/bash
# exp22_clang_lto_thp.sh — Experiment 22: Clang LTO + THP (best Clang config)
# Combines Clang compiler + LTO + THP=always
# Closes the compiler comparison loop:
#   Exp17: GCC LTO (baseline march) → +1.9% SF1, -0.1% SF10 (ICache only)
#   Exp21: GCC LTO + THP=always     → +3.4% SF1, +2.0% SF10 (best GCC config)
#   Exp22: Clang LTO + THP=always   → ??? (best Clang config, this experiment)
#
# Clang differences vs GCC:
#   - More aggressive auto-vectorization (may generate more RVV instructions)
#   - ThinLTO (faster, different optimization scope than GCC full LTO)
#   - Different dead code elimination strategy → potentially even smaller binary
#
# If Clang LTO+THP ≈ GCC LTO+THP: compiler doesn't matter, only binary size/THP
# If Clang significantly better: Clang backend generates more efficient RISC-V code

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp22_clang_lto_thp"
ensure_result_dir "$RESULT_DIR"

MARCH_CLANG_LTO="$MARCH_FULL"
BINARY_CLANG_LTO="$RESULT_DIR/duckdb_clang_lto"
THP_PATH="/sys/kernel/mm/transparent_hugepage/enabled"

log "=== Experiment 22: Clang LTO + THP (Best Clang Config) ==="
log "Hypothesis: Clang LTO may generate more compact code, combined with THP"
log "March: $MARCH_CLANG_LTO + -flto (Clang ThinLTO)"
log "Reference: GCC LTO+THP gave +3.4% SF1, +2.0% SF10 (Exp21)"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_CLANG_LTO" ]; then
    log "Compiling DuckDB with Clang + LTO..."

    prepare_duckdb_src
    rm -rf "$DUCKDB_SRC/build/release" 2>/dev/null || true

    local_start=$(date +%s%N)

    GEN=ninja \
        OVERRIDE_GIT_DESCRIBE="$OVERRIDE_GIT_DESCRIBE" \
        CC="clang -march=$MARCH_CLANG_LTO -flto=thin -fuse-ld=lld" \
        CXX="clang++ -march=$MARCH_CLANG_LTO -flto=thin -fuse-ld=lld" \
        BUILD_EXTENSIONS=tpch \
        make -C "$DUCKDB_SRC"

    local_end=$(date +%s%N)
    elapsed=$(echo "scale=3; ($local_end - $local_start) / 1000000000" | bc)

    if [ -f "$DUCKDB_SRC/build/release/duckdb" ]; then
        cp "$DUCKDB_SRC/build/release/duckdb" "$BINARY_CLANG_LTO"
        log "Clang LTO binary compiled in ${elapsed}s"
    else
        log "ERROR: Clang LTO build failed"
        exit 1
    fi
fi

log "Binary size: $(ls -lh "$BINARY_CLANG_LTO" | awk '{print $5}')"
log "Reference sizes: GCC baseline=40M, GCC LTO=33M, Clang baseline=44M"

# Count V instructions (does Clang LTO expose more numerical vectorization?)
V_COUNT=$(objdump -d "$BINARY_CLANG_LTO" 2>/dev/null | grep -cE '^\s+[0-9a-f]+:\s+[0-9a-f ]+\s+v[slmafiorxe]' || echo 0)
GCC_LTO_V=292774
log "V instructions: $V_COUNT (GCC LTO: $GCC_LTO_V, GCC baseline: 236205)"

# Enable THP
if [ -f "$THP_PATH" ]; then
    log "Enabling THP=always..."
    echo "always" > "$THP_PATH"
fi

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_clang_lto_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf} with Clang LTO + THP=always..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_CLANG_LTO" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

# Restore THP
[ -f "$THP_PATH" ] && echo "madvise" > "$THP_PATH" 2>/dev/null || true

LOG_FILE="$RESULT_DIR/clang_lto_thp_comparison.log"
{
    echo "=== Experiment 22: Clang LTO+THP vs Baseline vs GCC Best Config ==="
    echo "Date: $(date)"
    echo "V instructions in Clang LTO binary: $V_COUNT"
    echo ""
    printf "%-6s %-14s %-14s %-14s %-10s %-10s\n" \
        "SF" "Baseline(s)" "GCC_Best(s)" "ClangLTO(s)" "vs_Base" "vs_GCC"
    printf "%-6s %-14s %-14s %-14s %-10s %-10s\n" \
        "---" "-----------" "-----------" "----------" "-------" "-------"

    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        gcc_s="$RESULT_BASE/exp21_best_config/tpch_best_sf${sf}_summary.txt"
        clang_s="$RESULT_DIR/tpch_clang_lto_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$clang_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            clang=$(grep '^Total' "$clang_s" | grep -oE '[0-9]+\.[0-9]+')
            gcc_best="N/A"
            [ -f "$gcc_s" ] && gcc_best=$(grep '^Total' "$gcc_s" | grep -oE '[0-9]+\.[0-9]+')
            sp_base=$(echo "scale=4; $base / $clang" | bc 2>/dev/null || echo "N/A")
            sp_gcc="N/A"
            [ "$gcc_best" != "N/A" ] && sp_gcc=$(echo "scale=4; $gcc_best / $clang" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-14s %-14s %-14s %-10s %-10s\n" \
                "SF${sf}" "$base" "$gcc_best" "$clang" "${sp_base}x" "${sp_gcc}x"
        fi
    done
    echo ""
    echo "Compiler binary sizes:"
    echo "  GCC baseline:  40M (Exp2)"
    echo "  GCC LTO:       33M (Exp17)"
    echo "  Clang baseline:44M (Exp1)"
    echo "  Clang LTO:     $(ls -lh "$BINARY_CLANG_LTO" | awk '{print $5}')"
} > "$LOG_FILE"

log "Experiment 22 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
