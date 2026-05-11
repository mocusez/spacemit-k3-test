#!/bin/bash
# Phase 7: System-level and Storage Tests
# Run on the K3 device via SSH
set -euo pipefail

RESULT_DIR="$(dirname "$0")/../results/phase7_system"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/phase7_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }
record_temp() { echo "Temperature: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null || echo 'N/A')" | tee -a "$LOG"; }
drop_caches() { sync && echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true; }

log "=== Phase 7: System-level & Storage Tests ==="
log "Host: $(hostname), Date: $(date)"
record_temp

# --- 1. fio Storage I/O ---
log ""
log "--- 1. Storage I/O (fio) ---"

FIO_DIR="/tmp/fio_test"
mkdir -p "$FIO_DIR"

if command -v fio &>/dev/null; then
    log "Storage device info:"
    lsblk 2>&1 | tee -a "$LOG"
    log ""

    # Sequential read 128K
    log "[fio] Sequential read 128K:"
    drop_caches
    fio --name=seq_read --rw=read --bs=128k --size=512M \
        --numjobs=1 --runtime=30 --time_based \
        --directory="$FIO_DIR" --output-format=normal 2>&1 | tee -a "$LOG"

    # 4K random read
    log ""
    log "[fio] 4K random read:"
    drop_caches
    fio --name=rand_read_4k --rw=randread --bs=4k --size=256M \
        --numjobs=1 --runtime=30 --time_based --iodepth=32 \
        --directory="$FIO_DIR" --output-format=normal 2>&1 | tee -a "$LOG"

    # 4K random write
    log ""
    log "[fio] 4K random write:"
    drop_caches
    fio --name=rand_write_4k --rw=randwrite --bs=4k --size=256M \
        --numjobs=1 --runtime=30 --time_based --iodepth=32 --fsync=1 \
        --directory="$FIO_DIR" --output-format=normal 2>&1 | tee -a "$LOG"

    # Sequential write 128K
    log ""
    log "[fio] Sequential write 128K:"
    drop_caches
    fio --name=seq_write --rw=write --bs=128k --size=512M \
        --numjobs=1 --runtime=30 --time_based \
        --directory="$FIO_DIR" --output-format=normal 2>&1 | tee -a "$LOG"

    rm -rf "$FIO_DIR"
else
    log "WARNING: fio not found. Install: apt install fio"
fi

# --- 2. Software Package Ecosystem Check ---
log ""
log "--- 2. Software Package Ecosystem ---"

PACKAGES=(
    gcc g++ clang
    python3 python3-pip
    rust rustc cargo
    golang-go
    nodejs npm
    openjdk-21-jdk java
    cmake ninja-build meson
    git make
    docker docker.io podman
    qemu-system-riscv64
    ffmpeg
    nginx
    postgresql mysql-server redis-server
    libopenblas-dev
    sysbench fio
)

log "Checking package availability:"
for pkg in "${PACKAGES[@]}"; do
    if command -v "$pkg" &>/dev/null; then
        version=$($pkg --version 2>/dev/null | head -1 || echo "installed")
        log "  [OK] $pkg: $version"
    elif dpkg -l "$pkg" &>/dev/null 2>&1; then
        log "  [OK] $pkg: installed (dpkg)"
    else
        log "  [--] $pkg: not found"
    fi
done | tee -a "$LOG"

# --- 3. Compilation Performance ---
log ""
log "--- 3. Compilation Performance ---"

log "GCC version:"
gcc --version 2>&1 | head -2 | tee -a "$LOG"

# Compile a non-trivial test to measure compile speed
log ""
log "Compile speed test (building coremark as proxy):"
COREMARK_DIR=""
if [ -d "$HOME/git/coremark" ]; then
    COREMARK_DIR="$HOME/git/coremark"
fi

if [ -n "$COREMARK_DIR" ]; then
    cd "$COREMARK_DIR"

    log "[8-core] make -j8:"
    make clean >/dev/null 2>&1 || true
    time_output=$( { time make -j8 XCFLAGS="-O3 -march=rv64gcb_zicond" compile; } 2>&1 )
    echo "$time_output" | tee -a "$LOG"

    log "[16-core] make -j16:"
    make clean >/dev/null 2>&1 || true
    time_output=$( { time make -j16 XCFLAGS="-O3 -march=rv64gcb_zicond" compile; } 2>&1 )
    echo "$time_output" | tee -a "$LOG"

    cd - >/dev/null
else
    log "INFO: No large project available for compile benchmark"
fi

# System info summary
log ""
log "--- System Info Summary ---"
uname -a 2>&1 | tee -a "$LOG"
free -h 2>&1 | tee -a "$LOG"
df -h / 2>&1 | tee -a "$LOG"

record_temp
log ""
log "=== Phase 7 Complete ==="
log "Results saved to: $RESULT_DIR"
