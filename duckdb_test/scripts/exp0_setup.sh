#!/bin/bash
# exp0_setup.sh — Experiment 0: DuckDB Compilation + TPC-H Database Generation
# Records:
#   1. Compile time for DuckDB v1.4.3 with GCC + baseline march (with tpch extension)
#   2. TPC-H database generation time for SF1, SF3, SF10
#
# This is the mandatory setup step before any TPC-H experiments.
# Output binary: $RESULT_DIR/duckdb_baseline (symlinked as $RESULT_BASE/duckdb_baseline)

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp0_setup"
ensure_result_dir "$RESULT_DIR"

BINARY_BASELINE="$RESULT_DIR/duckdb_baseline"

log "=== Experiment 0: DuckDB Compilation + TPC-H DB Generation ==="
log "Compiler: GCC ${MARCH_FULL}"
log "TPC-H Scale Factors: SF1, SF3, SF10"

record_sysinfo "$RESULT_DIR/sysinfo.txt"

# Check ninja is installed
if ! command -v ninja &>/dev/null; then
    log "Installing ninja-build..."
    apt-get install -y ninja-build > /dev/null 2>&1 || true
fi

# ── Step 1: Compile DuckDB ──
LOG_COMPILE="$RESULT_DIR/compile_time.log"

if [ ! -f "$BINARY_BASELINE" ]; then
    log "--- Step 1: Compiling DuckDB v1.4.3 with GCC + $MARCH_FULL ---"
    prepare_duckdb_src

    cd "$DUCKDB_SRC"
    rm -rf build/release 2>/dev/null || true

    COMPILE_START=$(date +%s%N)
    COMPILE_START_HR=$(date '+%Y-%m-%d %H:%M:%S')

    GEN=ninja \
        OVERRIDE_GIT_DESCRIBE="$OVERRIDE_GIT_DESCRIBE" \
        CC="gcc -march=$MARCH_FULL" \
        CXX="g++ -march=$MARCH_FULL" \
        BUILD_EXTENSIONS=tpch \
        make 2>&1 | tee "$RESULT_DIR/compile_output.log"

    COMPILE_END=$(date +%s%N)
    COMPILE_END_HR=$(date '+%Y-%m-%d %H:%M:%S')
    COMPILE_ELAPSED=$(echo "scale=3; ($COMPILE_END - $COMPILE_START) / 1000000000" | bc)
    COMPILE_ELAPSED_MIN=$(echo "scale=2; $COMPILE_ELAPSED / 60" | bc)

    if [ -f "$DUCKDB_SRC/build/release/duckdb" ]; then
        cp "$DUCKDB_SRC/build/release/duckdb" "$BINARY_BASELINE"
        BINARY_SIZE=$(ls -lh "$BINARY_BASELINE" | awk '{print $5}')
        log "Compilation complete: ${COMPILE_ELAPSED}s (${COMPILE_ELAPSED_MIN} min), binary size: $BINARY_SIZE"
    else
        log "ERROR: Compiled binary not found"
        exit 1
    fi

    {
        echo "=== DuckDB Compilation Time ==="
        echo "Date start:      $COMPILE_START_HR"
        echo "Date end:        $COMPILE_END_HR"
        echo "Compiler:        GCC $(gcc --version | head -1)"
        echo "March:           $MARCH_FULL"
        echo "Extensions:      tpch"
        echo "Build system:    ninja"
        echo "Elapsed (s):     $COMPILE_ELAPSED"
        echo "Elapsed (min):   $COMPILE_ELAPSED_MIN"
        echo "Binary size:     $BINARY_SIZE"
        echo "Binary path:     $BINARY_BASELINE"
    } > "$LOG_COMPILE"
    cat "$LOG_COMPILE"
else
    log "Binary already exists: $BINARY_BASELINE — skipping compilation"
    BINARY_SIZE=$(ls -lh "$BINARY_BASELINE" | awk '{print $5}')
    log "Binary size: $BINARY_SIZE"
fi

# Create a symlink so other experiments can reference it easily
ln -sf "$BINARY_BASELINE" "$RESULT_BASE/duckdb_baseline" 2>/dev/null || true

# ── Step 2: Generate TPC-H Databases ──
LOG_DBGEN="$RESULT_DIR/dbgen_times.log"
DBGEN_RESULTS=()

{
    echo "=== TPC-H Database Generation Times ==="
    echo "Date: $(date)"
    echo "Binary: $BINARY_BASELINE"
    echo ""
    printf "%-6s %-12s %-12s %-12s\n" "SF" "Start" "Elapsed(s)" "DB_Size"
    printf "%-6s %-12s %-12s %-12s\n" "---" "-----" "----------" "-------"
} > "$LOG_DBGEN"

for sf in 1 3 10; do
    DB_FILE="$DB_DIR/tpch-sf${sf}.db"

    if [ -f "$DB_FILE" ]; then
        DB_SIZE=$(ls -lh "$DB_FILE" | awk '{print $5}')
        log "SF${sf} database already exists ($DB_SIZE) — skipping"
        printf "%-6s %-12s %-12s %-12s\n" "SF${sf}" "skipped" "-" "$DB_SIZE" >> "$LOG_DBGEN"
        continue
    fi

    log "--- Generating TPC-H SF${sf} database ---"
    DBGEN_START=$(date +%s%N)
    DBGEN_START_HR=$(date '+%H:%M:%S')

    # Generate TPC-H data into a persistent DB file
    "$BINARY_BASELINE" "$DB_FILE" -c "INSTALL tpch; LOAD tpch; CALL dbgen(sf=${sf});" \
        2>&1 | tee "$RESULT_DIR/dbgen_sf${sf}.log"

    DBGEN_END=$(date +%s%N)
    DBGEN_ELAPSED=$(echo "scale=3; ($DBGEN_END - $DBGEN_START) / 1000000000" | bc)
    DB_SIZE=$(ls -lh "$DB_FILE" | awk '{print $5}')

    log "SF${sf} generation complete: ${DBGEN_ELAPSED}s, DB size: $DB_SIZE"
    printf "%-6s %-12s %-12s %-12s\n" "SF${sf}" "$DBGEN_START_HR" "$DBGEN_ELAPSED" "$DB_SIZE" >> "$LOG_DBGEN"

    # Record row counts for validation
    log "Validating SF${sf} table row counts..."
    "$BINARY_BASELINE" "$DB_FILE" \
        -c "SELECT 'lineitem' as tbl, count(*) as rows FROM lineitem UNION ALL SELECT 'orders', count(*) FROM orders UNION ALL SELECT 'customer', count(*) FROM customer UNION ALL SELECT 'part', count(*) FROM part UNION ALL SELECT 'supplier', count(*) FROM supplier UNION ALL SELECT 'partsupp', count(*) FROM partsupp UNION ALL SELECT 'nation', count(*) FROM nation UNION ALL SELECT 'region', count(*) FROM region;" \
        2>&1 | tee "$RESULT_DIR/validate_sf${sf}.log"
done

echo "" >> "$LOG_DBGEN"
echo "Expected row counts (lineitem): SF1=6M, SF3=18M, SF10=60M" >> "$LOG_DBGEN"

log "=== Experiment 0 Complete ==="
log "Results: $RESULT_DIR/"
cat "$LOG_DBGEN"
