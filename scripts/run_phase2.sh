#!/bin/bash
# Phase 2: CPU Benchmark Tests
# Run on the K3 device via SSH
set -euo pipefail

RESULT_DIR="$(dirname "$0")/../results/phase2_cpu"
SRC_DIR="$(dirname "$0")/../src"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/phase2_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }
record_temp() { echo "Temperature: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null || echo 'N/A')" | tee -a "$LOG"; }
drop_caches() { sync && echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true; }

log "=== Phase 2: CPU Benchmarks ==="
log "Host: $(hostname), Date: $(date)"
record_temp

COREMARK_DIR=""
if [ -d "$HOME/git/coremark" ]; then
    COREMARK_DIR="$HOME/git/coremark"
elif [ -d "/opt/coremark" ]; then
    COREMARK_DIR="/opt/coremark"
fi

# --- 1. CoreMark Multi-core ---
log ""
log "--- 1. CoreMark ---"

if [ -n "$COREMARK_DIR" ]; then
    run_coremark() {
        local march="$1" threads="$2" label="$3"
        log "[$label] CoreMark: march=$march, threads=$threads"
        drop_caches
        cd "$COREMARK_DIR"
        make clean >/dev/null 2>&1 || true
        make XCFLAGS="-O3 -march=$march -DMULTITHREAD=$threads -DUSE_PTHREAD -lpthread" compile 2>&1 | tee -a "$LOG"
        ./coremark.exe 2>&1 | tee -a "$LOG"
        cd - >/dev/null
    }

    # X100 tests
    run_coremark "rv64gcb_zicond" 1 "X100 1-core"
    run_coremark "rv64gcb_zicond" 4 "X100 4-core"
    run_coremark "rv64gcb_zicond" 8 "X100 8-core"

    # A100 tests (need ai command or /proc/set_ai_thread)
    log ""
    log "A100 CoreMark tests (via ai command):"
    if command -v ai &>/dev/null; then
        for threads in 1 8; do
            log "[A100 ${threads}-core] CoreMark:"
            drop_caches
            cd "$COREMARK_DIR"
            make clean >/dev/null 2>&1 || true
            make XCFLAGS="-O3 -march=rv64gcb_zicond -DMULTITHREAD=$threads -DUSE_PTHREAD -lpthread" compile 2>&1 | tee -a "$LOG"
            ai ./coremark.exe 2>&1 | tee -a "$LOG"
            cd - >/dev/null
        done
    else
        log "WARNING: 'ai' command not available, skipping A100 CoreMark"
    fi
else
    log "WARNING: CoreMark not found. Install: git clone https://github.com/eembc/coremark ~/git/coremark"
fi

# --- 2. Sysbench CPU ---
log ""
log "--- 2. Sysbench CPU ---"

if command -v sysbench &>/dev/null; then
    for threads in 1 8; do
        log "[X100] sysbench cpu, threads=$threads:"
        drop_caches
        sysbench cpu --cpu-max-prime=20000 --threads=$threads run 2>&1 | tee -a "$LOG"
    done

    if command -v ai &>/dev/null; then
        for threads in 1 8; do
            log "[A100] sysbench cpu, threads=$threads:"
            drop_caches
            ai sysbench cpu --cpu-max-prime=20000 --threads=$threads run 2>&1 | tee -a "$LOG"
        done
    fi
else
    log "WARNING: sysbench not found. Install: apt install sysbench"
fi

# --- 3. Sysbench Memory ---
log ""
log "--- 3. Sysbench Memory ---"

if command -v sysbench &>/dev/null; then
    for block_size in 1K 1M; do
        for oper in read write; do
            log "[X100] sysbench memory: block=$block_size, oper=$oper:"
            sysbench memory --memory-block-size=$block_size --memory-oper=$oper \
                --memory-total-size=4G --threads=1 run 2>&1 | tee -a "$LOG"
        done
    done
else
    log "WARNING: sysbench not found"
fi

# --- 4. Dhrystone ---
log ""
log "--- 4. Dhrystone ---"

if command -v dhrystone &>/dev/null; then
    log "[X100] Dhrystone:"
    dhrystone 2>&1 | tee -a "$LOG"

    if command -v ai &>/dev/null; then
        log "[A100] Dhrystone:"
        ai dhrystone 2>&1 | tee -a "$LOG"
    fi
else
    log "INFO: dhrystone binary not found, skipping (install from source if needed)"
fi

record_temp
log ""
log "=== Phase 2 Complete ==="
log "Results saved to: $RESULT_DIR"
