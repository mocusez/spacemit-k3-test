#!/bin/bash
# Round 6: Real-time Performance Testing
# Uses cyclictest to measure interrupt latency
# This tests the RISC-V AIA (Advanced Interrupt Architecture) effectiveness
#
# Usage: ./run_round6_realtime.sh

RESULT_DIR="$(dirname "$0")/../results/phase_realtime"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/realtime_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

log "=== Real-time Performance Analysis ==="
log "Date: $(date)"
log "Host: $(hostname)"
log "Kernel: $(uname -r)"
log ""

# Check if running with real-time kernel or standard kernel
log "--- Kernel Configuration ---"
log "Kernel version: $(uname -r)"
log "PREEMPT status: $(grep PREEMPT /boot/config-$(uname -r) 2>/dev/null | head -3 || echo 'Config not available')"
log ""

# Install rt-tests if not available
if ! command -v cyclictest &>/dev/null; then
    log "cyclictest not found. Installing rt-tests..."
    apt-get update && apt-get install -y rt-tests 2>&1 | tee -a "$LOG" || {
        log "ERROR: Failed to install rt-tests. Attempting to build from source..."
        # Build from source as fallback
        TMP_DIR=$(mktemp -d)
        cd "$TMP_DIR"
        git clone --depth 1 https://git.kernel.org/pub/scm/utils/rt-tests/rt-tests.git 2>&1 | tee -a "$LOG" || {
            log "ERROR: Failed to clone rt-tests repository"
            exit 1
        }
        cd rt-tests
        make -j$(nproc) 2>&1 | tee -a "$LOG"
        make install PREFIX=/usr/local 2>&1 | tee -a "$LOG"
        cd /
        rm -rf "$TMP_DIR"
    }
fi

if ! command -v cyclictest &>/dev/null; then
    log "ERROR: cyclictest installation failed"
    exit 1
fi

log "cyclictest version: $(cyclictest --version 2>&1 | head -1)"
log ""

# Test 1: Baseline latency (idle system)
log "=== Test 1: Idle System Latency ==="
log "Running 60s test with 1 thread on X100 core 0..."
timeout 65 taskset -c 0 cyclictest -m -p 99 -i 1000 -l 60000 -q 2>&1 | tee -a "$LOG" || true
log ""

# Test 2: Latency under CPU load
log "=== Test 2: Latency Under CPU Load ==="
log "Starting background CPU load on cores 1-7..."
for i in 1 2 3 4 5 6 7; do
    taskset -c $i sh -c 'while :; do :; done' &
done
CPU_PIDS=$!

log "Running 60s latency test on core 0 (with load on other cores)..."
timeout 65 taskset -c 0 cyclictest -m -p 99 -i 1000 -l 60000 -q 2>&1 | tee -a "$LOG" || true

# Kill background processes
kill $(jobs -p) 2>/dev/null
wait 2>/dev/null
log ""

# Test 3: Latency under memory load
log "=== Test 3: Latency Under Memory Load ==="
log "Starting memory bandwidth load..."
(
    while :; do
        dd if=/dev/zero of=/tmp/memload bs=1M count=256 2>/dev/null
        dd if=/tmp/memload of=/dev/null bs=1M 2>/dev/null
    done
) &
MEM_PID=$!

log "Running 60s latency test on core 0 (with memory load)..."
timeout 65 taskset -c 0 cyclictest -m -p 99 -i 1000 -l 60000 -q 2>&1 | tee -a "$LOG" || true

kill $MEM_PID 2>/dev/null
wait $MEM_PID 2>/dev/null
rm -f /tmp/memload
log ""

# Test 4: Multi-thread latency (all X100 cores)
log "=== Test 4: Multi-thread Latency (X100 cores 0-7) ==="
log "Running 60s test on all 8 X100 cores simultaneously..."
timeout 65 taskset -c 0-7 cyclictest -m -p 99 -i 1000 -l 60000 -t 8 -q 2>&1 | tee -a "$LOG" || true
log ""

# Test 5: A100 latency (if available)
log "=== Test 5: A100 Latency Test ==="
if command -v systemd-run &>/dev/null; then
    log "Running 60s test on A100 cores (8-15)..."
    timeout 65 systemd-run --scope --property=AllowedCPUs=8-15 -- cyclictest -m -p 99 -i 1000 -l 60000 -t 8 -q 2>&1 | tee -a "$LOG" || true
else
    log "Skipping A100 test (systemd-run not available)"
fi
log ""

# Test 6: Interrupt distribution test
log "=== Test 6: Interrupt Distribution ==="
log "Checking /proc/interrupts distribution..."
cat /proc/interrupts | head -20 | tee -a "$LOG"
log ""

# Summary analysis
log "=== Summary Analysis ==="
log "Latency test results:"
grep -E "(Min|Avg|Max)" "$LOG" | tail -20 | tee -a "$LOG"
log ""
log "Results saved to: $LOG"
log ""
log "Interpretation:"
log "  - Min latency: Best-case interrupt response"
log "  - Avg latency: Typical interrupt response"
log "  - Max latency: Worst-case (indicates scheduling jitter)"
log "  - AIA effectiveness: Compare X100 vs A100 latency patterns"
