#!/bin/bash
# common.sh — Shared functions and constants for DuckDB TPC-H experiments

set -euo pipefail

# ── Constants ──
DUCKDB_SRC="/root/duckdb_test/duckdb-1.4.3"
DB_DIR="/root/duckdb_test"
SQL_DIR="/root/duckdb_test/TPC-H_SQL"
RESULT_BASE="/root/duckdb_test/results"
OVERRIDE_GIT_DESCRIBE="v1.4.3-0-g09ea97d0a9"
DUCKDB_ZIP="/root/duckdb_test/v1.4.3.zip"
NUM_THREADS=8

# Default march flags
MARCH_FULL="rv64gcv_zicsr_zifencei_zihintpause_zvl256b"
MARCH_NO_V="rv64gc_zicsr_zifencei_zihintpause"
MARCH_NO_C="rv64gv_zicsr_zifencei_zihintpause_zvl256b"

# ── Logging ──
log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"
}

# ── Temperature ──
record_temp() {
    local label="${1:-}"
    local temp_file="/sys/class/thermal/thermal_zone0/temp"
    if [ -f "$temp_file" ]; then
        local temp
        temp=$(cat "$temp_file")
        local temp_c
        temp_c=$(echo "scale=1; $temp / 1000" | bc 2>/dev/null || echo "$temp")
        log "TEMP [$label]: ${temp_c}°C"
    else
        log "TEMP [$label]: N/A (no thermal zone)"
    fi
}

# ── Drop Caches ──
drop_caches() {
    sync
    echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || log "WARN: Cannot drop caches (not root?)"
}

# ── System Info ──
record_sysinfo() {
    local outfile="$1"
    {
        echo "=== System Info ==="
        echo "Hostname: $(hostname)"
        echo "Kernel: $(uname -r)"
        echo "Date: $(date)"
        echo ""
        echo "=== GCC Version ==="
        gcc --version 2>/dev/null || echo "GCC not available"
        echo ""
        echo "=== Clang Version ==="
        clang --version 2>/dev/null || echo "Clang not available"
        echo ""
        echo "=== CPU Info ==="
        head -30 /proc/cpuinfo 2>/dev/null || echo "No cpuinfo"
        echo ""
        echo "=== Memory ==="
        free -m
    } > "$outfile"
    log "System info saved to $outfile"
}

# ── Timing ──
# Returns elapsed time in seconds (with nanosecond precision)
time_cmd() {
    local start end elapsed
    start=$(date +%s%N)
    "$@"
    local rc=$?
    end=$(date +%s%N)
    elapsed=$(echo "scale=3; ($end - $start) / 1000000000" | bc)
    echo "$elapsed"
    return $rc
}

# ── DuckDB Source Preparation ──
prepare_duckdb_src() {
    if [ ! -d "$DUCKDB_SRC" ]; then
        log "Extracting DuckDB v1.4.3 source..."
        cd /root/duckdb_test
        unzip -q "$DUCKDB_ZIP"
        # The zip might extract to duckdb-1.4.3 or duckdb
        if [ -d "duckdb" ] && [ ! -d "duckdb-1.4.3" ]; then
            mv duckdb duckdb-1.4.3
        fi
        log "Source extracted to $DUCKDB_SRC"
    else
        log "DuckDB source already exists at $DUCKDB_SRC"
    fi
}

# ── Compile DuckDB ──
# compile_duckdb <compiler> <march> <build_dir_suffix> <output_binary_path>
compile_duckdb() {
    local compiler="$1"
    local march="$2"
    local suffix="$3"
    local output_binary="$4"

    if [ -f "$output_binary" ]; then
        log "Binary already exists: $output_binary — skipping compilation"
        return 0
    fi

    prepare_duckdb_src

    local cc cxx
    if [ "$compiler" = "clang" ]; then
        cc="clang -march=$march"
        cxx="clang++ -march=$march"
    else
        cc="gcc -march=$march"
        cxx="g++ -march=$march"
    fi

    log "Compiling DuckDB: compiler=$compiler march=$march"
    cd "$DUCKDB_SRC"

    # Clean previous build
    rm -rf build/release 2>/dev/null || true

    local start end elapsed
    start=$(date +%s%N)

    GEN=ninja \
        OVERRIDE_GIT_DESCRIBE="$OVERRIDE_GIT_DESCRIBE" \
        CC="$cc" \
        CXX="$cxx" \
        BUILD_EXTENSIONS=tpch \
        make

    end=$(date +%s%N)
    elapsed=$(echo "scale=3; ($end - $start) / 1000000000" | bc)

    # Copy binary to designated path
    local built_binary="$DUCKDB_SRC/build/release/duckdb"
    if [ -f "$built_binary" ]; then
        cp "$built_binary" "$output_binary"
        log "Binary copied to $output_binary (compile time: ${elapsed}s)"
    else
        log "ERROR: Built binary not found at $built_binary"
        return 1
    fi

    echo "$elapsed"
}

# ── Ensure result directory ──
ensure_result_dir() {
    local dir="$1"
    mkdir -p "$dir"
}
