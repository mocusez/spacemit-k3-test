#!/bin/bash
# Round 7: Large-Scale Compilation Test (4 hours)
# Tests GCC compilation performance with real-world projects

RESULT_DIR="$(dirname "$0")/../results/phase7_compile"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/compile_deep_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

log "=== Round 7: Large-Scale Compilation Test ==="
log "Date: $(date)"
log ""

# Test 1: Build Linux kernel headers
log "=== Test 1: Linux Kernel Build Test ==="
WORKDIR=/tmp/kernel_test_$$
mkdir -p $WORKDIR
cd $WORKDIR

log "Downloading Linux kernel source..."
wget -q https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.6.tar.xz 2>&1 | tee -a "$LOG" || \
    cp -r /usr/src/linux-headers-* $WORKDIR/linux 2>/dev/null || \
    git clone --depth 1 https://github.com/torvalds/linux.git 2>&1 | tee -a "$LOG"

if [ -d linux* ]; then
    cd linux*
    log "Configuring kernel..."
    make defconfig 2>&1 | tee -a "$LOG"
    
    log "Starting kernel compilation (4-hour limit)..."
    START=$(date +%s)
    timeout 14400 make -j$(nproc) 2>&1 | tee -a "$LOG"
    END=$(date +%s)
    
    ELAPSED=$((END - START))
    log "Kernel build time: ${ELAPSED}s"
    
    if [ -f vmlinux ]; then
        log "✅ Kernel build successful"
        ls -lh vmlinux | tee -a "$LOG"
    else
        log "⚠️ Kernel build incomplete (timeout or error)"
    fi
fi

# Test 2: Build LLVM/Clang (if space permits)
log ""
log "=== Test 2: LLVM Build Test ==="
WORKDIR2=/tmp/llvm_test_$$
mkdir -p $WORKDIR2
cd $WORKDIR2

log "Checking available space..."
FREE=$(df -BG . | tail -1 | awk '{print $4}' | tr -d 'G')
if [ "$FREE" -gt 20 ]; then
    log "Downloading LLVM..."
    git clone --depth 1 https://github.com/llvm/llvm-project.git 2>&1 | tee -a "$LOG"
    
    if [ -d llvm-project ]; then
        cd llvm-project
        mkdir build && cd build
        cmake -DCMAKE_BUILD_TYPE=Release -DLLVM_ENABLE_PROJECTS="clang" ../llvm 2>&1 | tee -a "$LOG"
        
        log "Starting LLVM build..."
        timeout 7200 make -j$(nproc) 2>&1 | tee -a "$LOG" || log "LLVM build incomplete"
    fi
else
    log "⚠️ Insufficient disk space for LLVM build (${FREE}GB available)"
fi

# Test 3: Build multiple smaller projects in parallel
log ""
log "=== Test 3: Parallel Compilation Test ==="

# Build OpenSSL
cd /tmp
wget -q https://www.openssl.org/source/openssl-3.2.0.tar.gz 2>&1 | tee -a "$LOG"
tar xzf openssl-3.2.0.tar.gz
cd openssl-3.2.0
./config 2>&1 | tee -a "$LOG"
log "Building OpenSSL..."
timeout 3600 make -j$(nproc) 2>&1 | tee -a "$LOG"

# Build zlib
cd /tmp
wget -q https://zlib.net/zlib-1.3.tar.gz 2>&1 | tee -a "$LOG"
tar xzf zlib-1.3.tar.gz
cd zlib-1.3
./configure 2>&1 | tee -a "$LOG"
log "Building zlib..."
timeout 1800 make -j$(nproc) 2>&1 | tee -a "$LOG"

# Test 4: Compilation performance metrics
log ""
log "=== Test 4: GCC Performance Metrics ==="

# Create test file
cat > /tmp/compile_test.c << 'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <math.h>

int main() {
    double sum = 0;
    for (int i = 0; i < 100000000; i++) {
        sum += sin(i) * cos(i);
    }
    printf("%f\n", sum);
    return 0;
}
EOF

log "Testing GCC optimization levels..."
for opt in O0 O1 O2 O3 Os; do
    log "Testing -$opt..."
    START=$(date +%s%N)
    gcc -$opt -o /tmp/compile_test_${opt} /tmp/compile_test.c -lm 2>&1 | tee -a "$LOG"
    END=$(date +%s%N)
    ELAPSED=$(( (END - START) / 1000000 ))
    log "  -$opt: ${ELAPSED}ms"
done

log ""
log "=== Compilation Test Complete ==="
log "Results: $LOG"

# Cleanup
rm -rf /tmp/kernel_test_* /tmp/llvm_test_* /tmp/openssl-* /tmp/zlib-* 2>/dev/null
log "Cleanup completed"
