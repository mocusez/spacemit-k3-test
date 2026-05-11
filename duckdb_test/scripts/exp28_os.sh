#!/bin/bash
# exp28_os.sh — Experiment 28: -Os (optimize for size) vs -O3 (baseline)
#
# Exp17 (LTO): binary 40M→33M (-17.5%), SF1 +1.9%  — smaller binary helps ICache
# Exp27 (-funroll-loops): binary 40M→56M (+40%), SF1 -11.6% — larger binary hurts ICache
# This establishes a clear ICache sensitivity pattern on K3.
#
# Hypothesis: -Os produces even smaller binary than LTO, potentially beating it for
# memory-bound TPC-H workloads where ICache efficiency matters more than compute throughput.
#
# -Os vs -O3:
#   -O3: optimize for speed (may inline aggressively, unroll loops → larger code)
#   -Os: optimize for size (prefer smaller code sequences, avoid loop unrolling)
#   -Os still vectorizes when profitable, but avoids code bloat
#
# Baseline:  GCC -O3 -march=... → 40M binary
# Exp17 LTO: GCC -O3 -flto → 33M binary, +1.9% SF1
# Exp28 -Os: GCC -Os -march=... → ??? binary, ??? speedup

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp28_os"
ensure_result_dir "$RESULT_DIR"

BINARY_OS="$RESULT_DIR/duckdb_gcc_os"

log "=== Experiment 28: -Os (optimize for size) ==="
log "Hypothesis: smaller binary → better ICache → speedup on bandwidth-bound K3"
log "ICache evidence: LTO(33M)=+1.9%, baseline(40M)=0%, unroll(56M)=-11.6%"
log "March: $MARCH_FULL with -Os instead of default -O3"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_OS" ]; then
    log "Compiling DuckDB with -Os..."
    prepare_duckdb_src
    cd "$DUCKDB_SRC"
    rm -rf build/release 2>/dev/null || true

    START=$(date +%s%N)

    # Override CMake's Release flags (-O3) with -Os
    GEN=ninja \
        OVERRIDE_GIT_DESCRIBE="$OVERRIDE_GIT_DESCRIBE" \
        CC="gcc -march=$MARCH_FULL" \
        CXX="g++ -march=$MARCH_FULL" \
        BUILD_EXTENSIONS=tpch \
        CFLAGS="-Os" \
        CXXFLAGS="-Os" \
        make 2>&1 | tail -3

    END=$(date +%s%N)
    ELAPSED=$(echo "scale=1; ($END - $START) / 1000000000" | bc)

    if [ -f "$DUCKDB_SRC/build/release/duckdb" ]; then
        cp "$DUCKDB_SRC/build/release/duckdb" "$BINARY_OS"
        log "Compiled in ${ELAPSED}s"
    else
        log "ERROR: Build failed"; exit 1
    fi
fi

BINARY_SIZE=$(ls -lh "$BINARY_OS" | awk '{print $5}')
V_COUNT=$(objdump -d "$BINARY_OS" 2>/dev/null | grep -cE '^\s+[0-9a-f]+:\s+[0-9a-f ]+\s+v[slmafiorxe]' || echo 0)
log "Binary size: $BINARY_SIZE | V instructions: $V_COUNT (baseline: 236205, LTO: 292774)"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_os_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf}..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_OS" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

LTO_S1=$(grep '^Total' "$RESULT_BASE/exp17_lto/tpch_lto_sf1_summary.txt" 2>/dev/null | grep -oE '[0-9]+\.[0-9]+' || echo "N/A")
LTO_S10=$(grep '^Total' "$RESULT_BASE/exp17_lto/tpch_lto_sf10_summary.txt" 2>/dev/null | grep -oE '[0-9]+\.[0-9]+' || echo "N/A")

LOG_FILE="$RESULT_DIR/os_comparison.log"
{
    echo "=== Experiment 28: -Os vs Baseline vs LTO ==="
    echo "Date: $(date)"
    echo "Binary size:    $BINARY_SIZE"
    echo "V instructions: $V_COUNT"
    echo "Reference sizes: baseline=40M, LTO=33M, unroll=56M"
    echo ""
    printf "%-6s %-14s %-14s %-14s %-10s %-10s\n" "SF" "Baseline(s)" "LTO(s)" "-Os(s)" "vs_Base" "vs_LTO"
    printf "%-6s %-14s %-14s %-14s %-10s %-10s\n" "---" "-----------" "------" "-----" "-------" "------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        lto_s="$RESULT_BASE/exp17_lto/tpch_lto_sf${sf}_summary.txt"
        new_s="$RESULT_DIR/tpch_os_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$new_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            new=$(grep '^Total' "$new_s" | grep -oE '[0-9]+\.[0-9]+')
            sp_base=$(echo "scale=4; $base / $new" | bc 2>/dev/null || echo "N/A")
            lto_t="N/A"; sp_lto="N/A"
            [ -f "$lto_s" ] && lto_t=$(grep '^Total' "$lto_s" | grep -oE '[0-9]+\.[0-9]+') && \
                sp_lto=$(echo "scale=4; $lto_t / $new" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-14s %-14s %-14s %-10s %-10s\n" \
                "SF${sf}" "$base" "$lto_t" "$new" "${sp_base}x" "${sp_lto}x"
        fi
    done
    echo ""
    echo "If -Os > LTO: code size dominates (ICache > compute)"
    echo "If -Os < LTO: -O3 speed optimizations matter more than pure size"
} > "$LOG_FILE"

log "Experiment 28 complete."
cat "$LOG_FILE"
