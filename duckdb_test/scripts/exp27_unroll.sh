#!/bin/bash
# exp27_unroll.sh — Experiment 27: -funroll-loops compiler flag
#
# DuckDB TPC-H hot paths are vectorized table scans (lineitem, orders).
# -funroll-loops tells GCC to unroll loops more aggressively beyond default:
#   - Reduces loop-control overhead (branch + counter decrement)
#   - Enables better instruction scheduling across unrolled iterations
#   - Pairs well with RVV: wider effective vector chunks per loop iteration
#
# On memory-bound K3 workloads, the benefit is limited by bandwidth, but:
#   - Smaller loops → more ILP → better pipelining → slightly higher IPC
#   - Less branch misprediction in inner scan loops
#
# Baseline: rv64gcv_zicsr_zifencei_zihintpause_zvl256b (no unroll flag)
# Exp27:    same march + -funroll-loops

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp27_unroll"
ensure_result_dir "$RESULT_DIR"

MARCH_UNROLL="$MARCH_FULL"
BINARY_UNROLL="$RESULT_DIR/duckdb_gcc_unroll"

log "=== Experiment 27: -funroll-loops (aggressive loop unrolling) ==="
log "Hypothesis: unrolled inner scan loops reduce branch overhead + improve ILP"
log "March: $MARCH_UNROLL + -funroll-loops"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_UNROLL" ]; then
    log "Compiling DuckDB with -funroll-loops..."
    prepare_duckdb_src
    cd "$DUCKDB_SRC"
    rm -rf build/release 2>/dev/null || true

    START=$(date +%s%N)
    GEN=ninja \
        OVERRIDE_GIT_DESCRIBE="$OVERRIDE_GIT_DESCRIBE" \
        CC="gcc -march=$MARCH_UNROLL -funroll-loops" \
        CXX="g++ -march=$MARCH_UNROLL -funroll-loops" \
        BUILD_EXTENSIONS=tpch \
        make 2>&1 | tail -3
    END=$(date +%s%N)
    ELAPSED=$(echo "scale=1; ($END - $START) / 1000000000" | bc)

    if [ -f "$DUCKDB_SRC/build/release/duckdb" ]; then
        cp "$DUCKDB_SRC/build/release/duckdb" "$BINARY_UNROLL"
        log "Compiled in ${ELAPSED}s"
    else
        log "ERROR: Build failed"; exit 1
    fi
fi

BINARY_SIZE=$(ls -lh "$BINARY_UNROLL" | awk '{print $5}')
V_COUNT=$(objdump -d "$BINARY_UNROLL" 2>/dev/null | grep -cE '^\s+[0-9a-f]+:\s+[0-9a-f ]+\s+v[slmafiorxe]' || echo 0)
log "Binary size: $BINARY_SIZE (baseline: 40M) | V instructions: $V_COUNT (baseline: 236205)"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_unroll_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf}..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_UNROLL" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

LOG_FILE="$RESULT_DIR/unroll_comparison.log"
{
    echo "=== Experiment 27: -funroll-loops vs Baseline ==="
    echo "Date: $(date)"
    echo "Binary size:    $BINARY_SIZE (baseline: 40M)"
    echo "V instructions: $V_COUNT (baseline: 236205)"
    echo ""
    printf "%-6s %-18s %-18s %-10s\n" "SF" "Baseline(s)" "Unroll(s)" "Speedup"
    printf "%-6s %-18s %-18s %-10s\n" "---" "-----------" "---------" "-------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        new_s="$RESULT_DIR/tpch_unroll_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$new_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            new=$(grep '^Total' "$new_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base / $new" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s\n" "SF${sf}" "$base" "$new" "${speedup}x"
        fi
    done
    echo ""
    echo "Note: -funroll-loops increases binary size but reduces loop-control branches."
    echo "On bandwidth-bound K3 TPC-H, benefit depends on IPC improvement vs cache pressure."
} > "$LOG_FILE"

log "Experiment 27 complete."
cat "$LOG_FILE"
