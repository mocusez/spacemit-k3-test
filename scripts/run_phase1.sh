#!/bin/bash
# Phase 1: ISA Extension Verification
# Uses pre-compiled binaries from /tmp/k3_test_build/ (built via src/Makefile)
# Run: cd ~/test-k3 && bash scripts/run_phase1.sh

RESULT_DIR="$(dirname "$0")/../results/phase1_isa"
BUILD_DIR="/tmp/k3_test_build"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/phase1_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }
record_temp() { echo "Temperature: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null || echo 'N/A')" | tee -a "$LOG"; }

run_on_a100() {
    if command -v ai &>/dev/null; then
        ai "$@" 2>&1
    else
        # fallback: set_ai_thread applies to all subsequent children of this shell
        (echo $$ > /proc/set_ai_thread 2>/dev/null; exec "$@") 2>&1
    fi
}

log "=== Phase 1: ISA Extension Verification ==="
log "Host: $(hostname), Date: $(date)"
record_temp

# --- 1. Bitmanip Test ---
log ""
log "--- 1. Bitmanip (Zba/Zbb/Zbc/Zbs) ---"

if [ ! -x "$BUILD_DIR/test_bitmanip" ]; then
    log "ERROR: $BUILD_DIR/test_bitmanip not found — run 'make -C src all' first"
else
    log "[X100] Bitmanip test:"
    "$BUILD_DIR/test_bitmanip" 2>&1 | tee -a "$LOG"

    log "[A100] Bitmanip test:"
    run_on_a100 "$BUILD_DIR/test_bitmanip" | tee -a "$LOG"
fi

# --- 2. RVV Vector Extension ---
log ""
log "--- 2. RVV Vector Extension ---"

if [ ! -x "$BUILD_DIR/test_rvv" ]; then
    log "ERROR: $BUILD_DIR/test_rvv not found"
else
    log "[X100] VLEN test (expected VLEN=256):"
    "$BUILD_DIR/test_rvv" 2>&1 | tee -a "$LOG"

    log "[A100] VLEN test (expected VLEN=1024):"
    run_on_a100 "$BUILD_DIR/test_rvv" | tee -a "$LOG"
fi

# --- 3. Zicond Conditional Operations ---
log ""
log "--- 3. Zicond (czero.eqz/czero.nez) ---"

if [ ! -x "$BUILD_DIR/test_zicond" ]; then
    log "ERROR: $BUILD_DIR/test_zicond not found"
else
    log "[X100] Zicond test:"
    "$BUILD_DIR/test_zicond" 2>&1 | tee -a "$LOG"

    log "[A100] Zicond test:"
    run_on_a100 "$BUILD_DIR/test_zicond" | tee -a "$LOG"
fi

# --- 4. Hypervisor/KVM ---
log ""
log "--- 4. Hypervisor/KVM Check ---"

if [ -e /dev/kvm ]; then
    log "  /dev/kvm: EXISTS ✓"
    ls -la /dev/kvm 2>&1 | tee -a "$LOG"
else
    log "  /dev/kvm: NOT FOUND"
fi

log "KVM modules:"
lsmod 2>/dev/null | grep -i kvm | tee -a "$LOG" || log "  No KVM modules loaded"

log "dmesg KVM entries:"
dmesg 2>/dev/null | grep -i kvm | tail -5 | tee -a "$LOG" || log "  (none)"

if command -v qemu-system-riscv64 &>/dev/null; then
    log "Testing qemu-system-riscv64 -accel kvm (5s timeout):"
    timeout 5 qemu-system-riscv64 -accel kvm -nographic -no-reboot \
        -machine virt -m 64M 2>&1 | head -10 | tee -a "$LOG" || true
else
    log "  qemu-system-riscv64 not installed (apt install qemu-system-misc)"
fi

# --- 5. Vector Crypto ---
log ""
log "--- 5. Vector Crypto: SM4 / SM3 ---"

log "OpenSSL detected RISC-V capabilities:"
openssl speed -evp aes-256-gcm 2>&1 | grep "CPUINFO:" | tee -a "$LOG" || true

log "[X100] SM4-CBC speed:"
openssl speed -evp sm4-cbc 2>&1 | tee -a "$LOG"

log "[X100] SM3 speed:"
openssl speed -evp sm3 2>&1 | tee -a "$LOG"

record_temp
log ""
log "=== Phase 1 Complete ==="
log "Results: $LOG"
