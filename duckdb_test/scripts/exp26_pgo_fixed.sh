#!/bin/bash
# exp26_pgo_fixed.sh — Experiment 26: Fixed PGO (corrected profiling strategy)
#
# Exp25 PGO failed due to two issues:
#   1. Profiling used -f SQL_FILE (file mode), benchmark uses -c SQL_CONTENT (inline)
#      → different DuckDB CLI code paths → critical paths not profiled
#   2. Only 1 pass of each query → insufficient sample counts → GCC de-vectorizes hot loops
#      (V instructions dropped 236k→77k, causing segfault on Q4)
#
# Fixes in Exp26:
#   1. Use IDENTICAL execution pattern as run_tpch_queries.sh: -c SQL_CONTENT + taskset
#   2. Multiple profiling passes (3 passes of all 22 queries on SF1 + SF3)
#   3. -fprofile-correction to handle any inconsistencies
#
# Expected: +5-15% for branch-heavy queries (Q1, Q6, Q12), smaller for memory-bound queries

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp26_pgo_fixed"
ensure_result_dir "$RESULT_DIR"

BINARY_PGO="$RESULT_DIR/duckdb_gcc_pgo_fixed"
PROFILE_DIR="$RESULT_DIR/pgo_profiles"

log "=== Experiment 26: Fixed PGO (corrected profiling strategy) ==="
log "Fix 1: profiling uses same -c SQL path as benchmark"
log "Fix 2: 3 profiling passes over SF1+SF3 for better coverage"
log "March: $MARCH_FULL + -fprofile-generate/-fprofile-use"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_PGO" ]; then
    prepare_duckdb_src
    mkdir -p "$PROFILE_DIR"

    # ── Phase 1: Instrumented build ──
    log "Phase 1: Building instrumented binary (-fprofile-generate)..."
    cd "$DUCKDB_SRC"
    rm -rf build/release 2>/dev/null || true

    P1_START=$(date +%s%N)
    GEN=ninja \
        OVERRIDE_GIT_DESCRIBE="$OVERRIDE_GIT_DESCRIBE" \
        CC="gcc -march=$MARCH_FULL -fprofile-generate=$PROFILE_DIR" \
        CXX="g++ -march=$MARCH_FULL -fprofile-generate=$PROFILE_DIR" \
        BUILD_EXTENSIONS=tpch \
        make 2>&1 | tail -5
    P1_END=$(date +%s%N)
    P1_ELAPSED=$(echo "scale=1; ($P1_END - $P1_START) / 1000000000" | bc)
    log "Phase 1 compile: ${P1_ELAPSED}s"

    BINARY_INSTR="$RESULT_DIR/duckdb_instrumented"
    cp "$DUCKDB_SRC/build/release/duckdb" "$BINARY_INSTR"
    log "Instrumented binary: $(ls -lh $BINARY_INSTR | awk '{print $5}')"

    # ── Phase 1b: Profiling run — same pattern as run_tpch_queries.sh ──
    log "Phase 1b: Profiling run (3 passes × 22 queries × SF1+SF3)..."
    for pass in 1 2 3; do
        for sf in 1 3; do
            DB_FILE="$DB_DIR/tpch-sf${sf}.db"
            [ -f "$DB_FILE" ] || continue
            log "  Pass $pass SF${sf}..."
            for q in $(seq 1 22); do
                SQL_FILE="$SQL_DIR/${q}.sql"
                [ -f "$SQL_FILE" ] || continue
                SQL_CONTENT=$(cat "$SQL_FILE")
                # Use identical invocation to run_tpch_queries.sh
                taskset -c 0-7 "$BINARY_INSTR" "$DB_FILE" \
                    -c "PRAGMA threads=$NUM_THREADS;" \
                    -c "$SQL_CONTENT" > /dev/null 2>&1 || true
            done
        done
    done
    log "Profiling complete: $(ls $PROFILE_DIR/*.gcda 2>/dev/null | wc -l) gcda files"

    # ── Phase 2: PGO-optimized build ──
    log "Phase 2: Building PGO-optimized binary (-fprofile-use)..."
    cd "$DUCKDB_SRC"
    rm -rf build/release 2>/dev/null || true

    P2_START=$(date +%s%N)
    GEN=ninja \
        OVERRIDE_GIT_DESCRIBE="$OVERRIDE_GIT_DESCRIBE" \
        CC="gcc -march=$MARCH_FULL -fprofile-use=$PROFILE_DIR -fprofile-correction" \
        CXX="g++ -march=$MARCH_FULL -fprofile-use=$PROFILE_DIR -fprofile-correction" \
        BUILD_EXTENSIONS=tpch \
        make 2>&1 | grep -E '^\[|error:|ERROR' | tail -10
    P2_END=$(date +%s%N)
    P2_ELAPSED=$(echo "scale=1; ($P2_END - $P2_START) / 1000000000" | bc)
    log "Phase 2 compile: ${P2_ELAPSED}s"

    if [ ! -f "$DUCKDB_SRC/build/release/duckdb" ]; then
        log "ERROR: Phase 2 build failed"
        exit 1
    fi
    cp "$DUCKDB_SRC/build/release/duckdb" "$BINARY_PGO"
    log "PGO binary ready: $(ls -lh $BINARY_PGO | awk '{print $5}')"

    {
        echo "Phase 1 (instrumented): ${P1_ELAPSED}s"
        echo "Phase 2 (optimized):    ${P2_ELAPSED}s"
        echo "Total:                  $(echo "scale=1; ($P1_ELAPSED + $P2_ELAPSED)" | bc)s"
    } > "$RESULT_DIR/build_times.log"
    cat "$RESULT_DIR/build_times.log"
fi

BINARY_SIZE=$(ls -lh "$BINARY_PGO" | awk '{print $5}')
V_COUNT=$(objdump -d "$BINARY_PGO" 2>/dev/null | grep -cE '^\s+[0-9a-f]+:\s+[0-9a-f ]+\s+v[slmafiorxe]' || echo 0)
log "Binary size: $BINARY_SIZE | V instructions: $V_COUNT (baseline: 236205, exp25 bad PGO: 76962)"

# Sanity check — Q1 must not crash
log "Sanity check: running Q1..."
Q1_SQL=$(cat "$SQL_DIR/1.sql")
if taskset -c 0-7 "$BINARY_PGO" "$DB_DIR/tpch-sf1.db" \
    -c "PRAGMA threads=$NUM_THREADS;" -c "$Q1_SQL" > /dev/null 2>&1; then
    log "Sanity check PASS"
else
    log "ERROR: Q1 crashed — PGO still broken. Aborting."
    exit 1
fi

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_pgo_fixed_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf}..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_PGO" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

LOG_FILE="$RESULT_DIR/pgo_fixed_comparison.log"
{
    echo "=== Experiment 26: Fixed PGO vs Baseline ==="
    echo "Date: $(date)"
    echo "Profiling: 3 passes × 22 queries × SF1+SF3 (same -c invocation as benchmark)"
    echo "Binary size:    $BINARY_SIZE (baseline: 40M)"
    echo "V instructions: $V_COUNT (baseline: 236205)"
    echo ""
    printf "%-6s %-18s %-18s %-10s\n" "SF" "Baseline(s)" "PGO_Fixed(s)" "Speedup"
    printf "%-6s %-18s %-18s %-10s\n" "---" "-----------" "------------" "-------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        new_s="$RESULT_DIR/tpch_pgo_fixed_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$new_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            new=$(grep '^Total' "$new_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base / $new" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s\n" "SF${sf}" "$base" "$new" "${speedup}x"
        fi
    done
} > "$LOG_FILE"

log "Experiment 26 complete."
cat "$LOG_FILE"
