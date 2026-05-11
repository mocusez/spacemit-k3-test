#!/bin/bash
# exp17_lto.sh — Experiment 17: Link Time Optimization (LTO) impact
# GCC -flto enables whole-program optimization across all translation units
# Benefits: better inlining, better vectorization visibility, better ISA utilization
# This is the last major compiler optimization not yet tested
#
# LTO could help because:
#   - DuckDB splits compute kernels across many .cpp files
#   - Inlining across modules may expose loops to vectorizer that were opaque before
#   - Better register allocation and code layout globally
#
# March stays the same as baseline (rv64gcv_zicsr_zifencei_zihintpause_zvl256b)
# Only difference: -flto flag added

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp17_lto"
ensure_result_dir "$RESULT_DIR"

# LTO build: same march as baseline, adds -flto
MARCH_LTO="$MARCH_FULL"
BINARY_LTO="$RESULT_DIR/duckdb_gcc_lto"

log "=== Experiment 17: Link Time Optimization (LTO) ==="
log "Hypothesis: LTO enables cross-module vectorization, better ISA utilization"
log "March: $MARCH_LTO (same as baseline)"
log "Extra flags: -flto (whole-program optimization)"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

if [ ! -f "$BINARY_LTO" ]; then
    log "Compiling DuckDB with LTO..."

    prepare_duckdb_src
    rm -rf "$DUCKDB_SRC/build/release" 2>/dev/null || true

    local_start=$(date +%s%N)

    GEN=ninja \
        OVERRIDE_GIT_DESCRIBE="$OVERRIDE_GIT_DESCRIBE" \
        CC="gcc -march=$MARCH_LTO -flto" \
        CXX="g++ -march=$MARCH_LTO -flto" \
        BUILD_EXTENSIONS=tpch \
        make -C "$DUCKDB_SRC"

    local_end=$(date +%s%N)
    elapsed=$(echo "scale=3; ($local_end - $local_start) / 1000000000" | bc)

    if [ -f "$DUCKDB_SRC/build/release/duckdb" ]; then
        cp "$DUCKDB_SRC/build/release/duckdb" "$BINARY_LTO"
        log "LTO binary compiled in ${elapsed}s"
        log "Binary size: $(ls -lh "$BINARY_LTO" | awk '{print $5}')"
    else
        log "ERROR: LTO build failed"
        exit 1
    fi
fi

log "Binary size: $(ls -lh "$BINARY_LTO" | awk '{print $5}')"

# Count V instructions — LTO might expose more numerical loops to vectorizer
V_COUNT=$(objdump -d "$BINARY_LTO" 2>/dev/null | grep -cE '^\s+[0-9a-f]+:\s+[0-9a-f ]+\s+v[slmafiorxe]' || echo 0)
BASELINE_V=236205
log "V instruction count: $V_COUNT (baseline: $BASELINE_V)"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"
    OUTPUT="$RESULT_DIR/tpch_lto_sf${sf}.csv"
    if [ -f "$OUTPUT" ]; then log "SF${sf} exists, skipping"; continue; fi
    if [ ! -f "$DB_FILE" ]; then log "WARN: $DB_FILE missing"; continue; fi
    log "Running TPC-H SF${sf} with LTO binary..."
    record_temp "sf${sf}_pre"
    bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY_LTO" "$DB_FILE" "$OUTPUT" 3
    record_temp "sf${sf}_post"
    log "SF${sf} complete."
done

LOG_FILE="$RESULT_DIR/lto_comparison.log"
{
    echo "=== Experiment 17: LTO vs Baseline ==="
    echo "Date: $(date)"
    echo "Baseline: GCC + march=$MARCH_FULL (no LTO)"
    echo "LTO:      GCC + march=$MARCH_LTO + -flto"
    echo "V instructions in LTO binary: $V_COUNT (baseline: $BASELINE_V)"
    echo ""
    printf "%-6s %-18s %-18s %-10s\n" "SF" "Baseline(s)" "LTO(s)" "Speedup"
    printf "%-6s %-18s %-18s %-10s\n" "---" "-----------" "------" "-------"
    for sf in 1 3 10; do
        base_s="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
        new_s="$RESULT_DIR/tpch_lto_sf${sf}_summary.txt"
        if [ -f "$base_s" ] && [ -f "$new_s" ]; then
            base=$(grep '^Total' "$base_s" | grep -oE '[0-9]+\.[0-9]+')
            new=$(grep '^Total' "$new_s" | grep -oE '[0-9]+\.[0-9]+')
            speedup=$(echo "scale=4; $base / $new" | bc 2>/dev/null || echo "N/A")
            printf "%-6s %-18s %-18s %-10s\n" "SF${sf}" "$base" "$new" "${speedup}x"
        fi
    done
    echo ""
    echo "LTO binary size vs baseline:"
    echo "  Baseline: $(ls -lh "$RESULT_BASE/exp1_compile/duckdb_gcc_full" | awk '{print $5}')"
    echo "  LTO:      $(ls -lh "$BINARY_LTO" | awk '{print $5}')"
} > "$LOG_FILE"

log "Experiment 17 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
