#!/bin/bash
# exp10_march_native.sh — Experiment 10: -march=native vs manual march
# Lets GCC/Clang auto-detect all K3 ISA features (Zba, Zbb, Zbc, Zvfh, etc.)
# Compares with baseline (manual rv64gcv_zicsr_zifencei_zihintpause_zvl256b)

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp10_native"
ensure_result_dir "$RESULT_DIR"

BINARY_NATIVE_GCC="$RESULT_DIR/duckdb_gcc_native"
BINARY_NATIVE_CLANG="$RESULT_DIR/duckdb_clang_native"
BINARY_BASELINE="$RESULT_BASE/exp1_compile/duckdb_gcc_full"

log "=== Experiment 10: -march=native vs Manual March ==="

record_sysinfo "$RESULT_DIR/sysinfo.txt"

# Show what march=native resolves to on this hardware
log "Detecting native march..."
{
    echo "=== Native March Detection ==="
    echo "GCC native march:"
    gcc -march=native -Q --help=target 2>/dev/null | grep -E 'march|misa|arch' | head -5 || echo "N/A"
    echo ""
    echo "Clang native march expansion:"
    clang -march=native -### /dev/null 2>&1 | grep -o '\-march=[^ ]*' | head -3 || echo "N/A"
    echo ""
    echo "/proc/cpuinfo ISA string:"
    grep '^isa' /proc/cpuinfo | head -1 || echo "N/A"
} > "$RESULT_DIR/native_march_info.txt"
cat "$RESULT_DIR/native_march_info.txt"

# ── GCC native ──
if [ ! -f "$BINARY_NATIVE_GCC" ]; then
    log "Compiling DuckDB with GCC -march=native..."
    prepare_duckdb_src
    cd "$DUCKDB_SRC"
    rm -rf build/release 2>/dev/null || true

    start=$(date +%s%N)
    GEN=ninja \
        OVERRIDE_GIT_DESCRIBE="$OVERRIDE_GIT_DESCRIBE" \
        CC="gcc -march=native" \
        CXX="g++ -march=native" \
        BUILD_EXTENSIONS=tpch \
        make
    end=$(date +%s%N)
    gcc_native_time=$(echo "scale=3; ($end - $start) / 1000000000" | bc)

    cp "$DUCKDB_SRC/build/release/duckdb" "$BINARY_NATIVE_GCC"
    log "GCC native compile time: ${gcc_native_time}s"
fi

# ── Clang native ──
if [ ! -f "$BINARY_NATIVE_CLANG" ]; then
    log "Compiling DuckDB with Clang -march=native..."
    cd "$DUCKDB_SRC"
    rm -rf build/release 2>/dev/null || true

    start=$(date +%s%N)
    GEN=ninja \
        OVERRIDE_GIT_DESCRIBE="$OVERRIDE_GIT_DESCRIBE" \
        CC="clang -march=native" \
        CXX="clang++ -march=native" \
        BUILD_EXTENSIONS=tpch \
        make
    end=$(date +%s%N)
    clang_native_time=$(echo "scale=3; ($end - $start) / 1000000000" | bc)

    cp "$DUCKDB_SRC/build/release/duckdb" "$BINARY_NATIVE_CLANG"
    log "Clang native compile time: ${clang_native_time}s"
fi

# ── Run TPC-H ──
for binary_label in "gcc_native" "clang_native"; do
    BINARY="$RESULT_DIR/duckdb_${binary_label}"
    for sf in 1 3 10; do
        OUTPUT="$RESULT_DIR/tpch_${binary_label}_sf${sf}.csv"
        DB_FILE="$DB_DIR/tpch-sf${sf}.db"
        if [ -f "$OUTPUT" ]; then
            log "${binary_label} SF${sf} results exist, skipping"
            continue
        fi
        if [ ! -f "$DB_FILE" ]; then
            log "WARN: $DB_FILE not found, skipping"
            continue
        fi
        log "Running TPC-H SF${sf} with ${binary_label}..."
        record_temp "${binary_label}_sf${sf}_pre"
        bash "$SCRIPT_DIR/run_tpch_queries.sh" "$BINARY" "$DB_FILE" "$OUTPUT" 3
        record_temp "${binary_label}_sf${sf}_post"
    done
done

# Summary vs baseline
LOG_FILE="$RESULT_DIR/native_comparison.log"
{
    echo "=== Experiment 10: march=native vs Manual March Comparison ==="
    echo "Date: $(date)"
    echo ""
    printf "%-20s %-6s %-18s %-18s %-10s\n" "Config" "SF" "Total(s)" "Baseline(s)" "Speedup"
    printf "%-20s %-6s %-18s %-18s %-10s\n" "------" "--" "--------" "-----------" "-------"
    for binary_label in "gcc_native" "clang_native"; do
        for sf in 1 3 10; do
            summary="$RESULT_DIR/tpch_${binary_label}_sf${sf}_summary.txt"
            base_summary="$RESULT_BASE/exp2_tpch_baseline/tpch_baseline_sf${sf}_summary.txt"
            if [ -f "$summary" ] && [ -f "$base_summary" ]; then
                total=$(grep '^Total' "$summary" | grep -oE '[0-9]+\.[0-9]+')
                base=$(grep '^Total' "$base_summary" | grep -oE '[0-9]+\.[0-9]+')
                speedup=$(echo "scale=4; $base / $total" | bc 2>/dev/null || echo "N/A")
                printf "%-20s %-6s %-18s %-18s %-10s\n" "$binary_label" "SF${sf}" "$total" "$base" "${speedup}x"
            fi
        done
    done
} > "$LOG_FILE"

log "Experiment 10 complete. Results: $RESULT_DIR/"
cat "$LOG_FILE"
