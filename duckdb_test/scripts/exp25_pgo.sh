#!/bin/bash
# exp25_pgo.sh — Experiment 25: Profile-Guided Optimization (PGO)
#
# GCC PGO uses runtime profiling data to optimize hot paths:
#   - Better branch prediction (eliminates mispredictions in scan/filter loops)
#   - Inlining decisions based on actual call frequencies
#   - Code layout optimization (hot code grouped for ICache efficiency)
#   - Loop unrolling tuned to actual trip counts
#
# TPC-H relevance:
#   DuckDB has complex query processing with many branches (filter eval, hash probes).
#   PGO should improve branch prediction for Q1/Q6/Q12 (scan+filter) patterns.
#   Combined with our bandwidth bottleneck, even small IPC improvements matter.
#
# Two-phase build:
#   Phase 1: compile with -fprofile-generate, run SF1 TPC-H (profiling run)
#   Phase 2: compile with -fprofile-use, use gathered profile data
#
# Baseline: rv64gcv_zicsr_zifencei_zihintpause_zvl256b (standard GCC)
# Exp25:    rv64gcv_zicsr_zifencei_zihintpause_zvl256b + PGO

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp25_pgo"
ensure_result_dir "$RESULT_DIR"

BINARY_PGO="$RESULT_DIR/duckdb_gcc_pgo"
PROFILE_DIR="$RESULT_DIR/pgo_profiles"

log "=== Experiment 25: Profile-Guided Optimization (PGO) ==="
log "Phase 1: compile with -fprofile-generate, run SF1 profiling"
log "Phase 2: compile with -fprofile-use, benchmark"
log "March: $MARCH_FULL + PGO"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_PGO" ]; then
    prepare_duckdb_src
    mkdir -p "$PROFILE_DIR"

    # ── Phase 1: Instrumented build ──
    log "Phase 1: Building instrumented binary with -fprofile-generate..."
    cd "$DUCKDB_SRC"
    rm -rf build/release 2>/dev/null || true

    P1_START=$(date +%s%N)

    GEN=ninja \
        OVERRIDE_GIT_DESCRIBE="$OVERRIDE_GIT_DESCRIBE" \
        CC="gcc -march=$MARCH_FULL -fprofile-generate=$PROFILE_DIR" \
        CXX="g++ -march=$MARCH_FULL -fprofile-generate=$PROFILE_DIR" \
        BUILD_EXTENSIONS=tpch \
        make 2>&1 | tee "$RESULT_DIR/phase1_compile.log"

    P1_END=$(date +%s%N)
    P1_ELAPSED=$(echo "scale=1; ($P1_END - $P1_START) / 1000000000" | bc)
    log "Phase 1 compile: ${P1_ELAPSED}s"

    BINARY_INSTR="$RESULT_DIR/duckdb_instrumented"
    cp "$DUCKDB_SRC/build/release/duckdb" "$BINARY_INSTR"

    # ── Phase 1b: Profiling run (SF1 only, 1 warm + 1 timed) ──
    log "Phase 1b: Running profiling workload (SF1)..."
    DB_FILE="$DB_DIR/tpch-sf1.db"

    for q in $(seq 1 22); do
        SQL_FILE="$SQL_DIR/${q}.sql"
        if [ ! -f "$SQL_FILE" ]; then continue; fi
        "$BINARY_INSTR" "$DB_FILE" \
            -c "PRAGMA threads=$NUM_THREADS; LOAD tpch;" \
            -f "$SQL_FILE" > /dev/null 2>&1 || true
    done
    log "Profiling run complete. Profile data in $PROFILE_DIR/"
    ls "$PROFILE_DIR/" | head -5

    # ── Phase 2: Optimized build using profile data ──
    log "Phase 2: Building optimized binary with -fprofile-use..."
    cd "$DUCKDB_SRC"
    rm -rf build/release 2>/dev/null || true

    P2_START=$(date +%s%N)

    GEN=ninja \
        OVERRIDE_GIT_DESCRIBE="$OVERRIDE_GIT_DESCRIBE" \
        CC="gcc -march=$MARCH_FULL -fprofile-use=$PROFILE_DIR -fprofile-correction" \
        CXX="g++ -march=$MARCH_FULL -fprofile-use=$PROFILE_DIR -fprofile-correction" \
        BUILD_EXTENSIONS=tpch \
        make 2>&1 | tee "$RESULT_DIR/phase2_compile.log"

    P2_END=$(date +%s%N)
    P2_ELAPSED=$(echo "scale=1; ($P2_END - $P2_START) / 1000000000" | bc)
    log "Phase 2 compile: ${P2_ELAPSED}s"

    if [ -f "$DUCKDB_SRC/build/release/duckdb" ]; then
        cp "$DUCKDB_SRC/build/release/duckdb" "$BINARY_PGO"
        log "PGO binary ready: $BINARY_PGO"
    else
        log "ERROR: PGO build failed"
        exit 1
    fi

    {
        echo "=== PGO Build Times ==="
        echo "Phase 1 (instrumented): ${P1_ELAPSED}s"
        echo "Phase 2 (optimized):    ${P2_ELAPSED}s"
        echo "Total build time:       $(echo "scale=1; ($P1_ELAPSED + $P2_ELAPSED)" | bc)s"
    } > "$RESULT_DIR/build_times.log"
    cat "$RESULT_DIR/build_times.log"
fi

BINARY_SIZE=$(ls -lh "$BINARY_PGO" | awk '{print $5}')
log "PGO binary size: $BINARY_SIZE"

# Count V instructions in PGO binary
V_COUNT=$(objdump -d "$BINARY_PGO" 2>/dev/null | grep -cE '^\s+[0-9a-f]+:\s+[0-9a-f ]+\s+v[slmafiorxe]' || echo 0)
log "V instructions: $V_COUNT (baseline: 236205)"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_pgo_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf} with PGO binary..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_PGO" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

LOG_FILE="$RESULT_DIR/pgo_comparison.log"
{
    echo "=== Experiment 25: PGO vs Baseline ==="
    echo "Date: $(date)"
    echo "Baseline: standard GCC + $MARCH_FULL"
    echo "PGO:      GCC -fprofile-generate/-fprofile-use + $MARCH_FULL"
    echo "PGO profile source: SF1 TPC-H (22 queries, 1 pass)"
    echo "V instructions: $V_COUNT (baseline: 236205)"
    echo "Binary size:    $BINARY_SIZE (baseline: 40M)"
    echo ""
    printf "%-6s %-18s %-18s %-10s\n" "SF" "Baseline(s)" "PGO(s)" "Speedup"
    printf "%-6s %-18s %-18s %-10s\n" "---" "-----------" "------" "-------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        new_s="$RESULT_DIR/tpch_pgo_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$new_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            new=$(grep '^Total' "$new_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base / $new" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s\n" "SF${sf}" "$base" "$new" "${speedup}x"
        fi
    done
    echo ""
    echo "PGO typically gives 5-15% on branch-heavy workloads."
    echo "On memory-bound K3 TPC-H, benefit may be smaller but still meaningful."
} > "$LOG_FILE"

log "Experiment 25 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
