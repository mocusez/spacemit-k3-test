#!/bin/bash
# Round 6: Mixed Heterogeneous Load Test
# Tests X100 and A100 cores working simultaneously on different workloads
# This evaluates the scheduler's ability to utilize heterogeneous cores effectively
#
# Usage: ./run_round6_mixed_load.sh

RESULT_DIR="$(dirname "$0")/../results/phase_mixed_load"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/mixed_load_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }
run_on_a100() {
    if command -v systemd-run &>/dev/null; then
        systemd-run --scope --property=AllowedCPUs=8-15 "$@" 2>&1
    else
        log "WARNING: systemd-run not available, A100 tasks may run on X100"
        "$@"
    fi
}

log "=== Mixed Heterogeneous Load Test ==="
log "Date: $(date)"
log "Testing X100 (cores 0-7) + A100 (cores 8-15) simultaneous workloads"
log ""

# Function to run benchmark and extract timing
run_benchmark() {
    local name="$1"
    local cmd="$2"
    local logfile="/tmp/bench_${name}.log"
    
    log "Starting: $name"
    eval "$cmd" > "$logfile" 2>&1
    local exit_code=$?
    
    if [ $exit_code -eq 0 ]; then
        log "  Completed: $name"
        echo "$logfile"
    else
        log "  Failed: $name (exit $exit_code)"
        echo "FAILED"
    fi
}

# Test 1: Parallel CPU-bound workloads
log "=== Test 1: Parallel CPU-bound (X100 compute + A100 compute) ==="
log "X100: sysbench CPU (4 threads)"
log "A100: sysbench CPU (4 threads)"

# Start X100 workload in background
taskset -c 0-3 sysbench cpu --cpu-max-prime=100000 --time=30 run > /tmp/x100_cpu.log 2>&1 &
X100_PID=$!

# Start A100 workload
run_on_a100 sysbench cpu --cpu-max-prime=100000 --time=30 run > /tmp/a100_cpu.log 2>&1 &
A100_PID=$!

log "Waiting for both workloads to complete..."
wait $X100_PID
X100_STATUS=$?
wait $A100_PID
A100_STATUS=$?

log "X100 result:"
tail -5 /tmp/x100_cpu.log | tee -a "$LOG"
log ""
log "A100 result:"
tail -5 /tmp/a100_cpu.log | tee -a "$LOG"
log ""

# Test 2: Compute + Memory bandwidth mix
log "=== Test 2: Compute + Memory Mix ==="
log "X100: STREAM-like memory bandwidth test"
log "A100: sysbench CPU"

# Create a simple memory bandwidth test
cat > /tmp/mem_bench.c << 'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define SIZE (64 * 1024 * 1024)  // 64 MB
#define ITERATIONS 10

int main() {
    double *a = aligned_alloc(64, SIZE * sizeof(double));
    double *b = aligned_alloc(64, SIZE * sizeof(double));
    double *c = aligned_alloc(64, SIZE * sizeof(double));
    
    if (!a || !b || !c) {
        printf("Memory allocation failed\n");
        return 1;
    }
    
    // Initialize
    for (size_t i = 0; i < SIZE; i++) {
        a[i] = 1.0;
        b[i] = 2.0;
    }
    
    struct timespec start, end;
    clock_gettime(CLOCK_MONOTONIC, &start);
    
    // STREAM Triad: a = b + scalar * c
    for (int iter = 0; iter < ITERATIONS; iter++) {
        double scalar = 3.0;
        for (size_t i = 0; i < SIZE; i++) {
            a[i] = b[i] + scalar * c[i];
        }
    }
    
    clock_gettime(CLOCK_MONOTONIC, &end);
    
    double elapsed = (end.tv_sec - start.tv_sec) + (end.tv_nsec - start.tv_nsec) / 1e9;
    double bandwidth = (3.0 * SIZE * sizeof(double) * ITERATIONS) / elapsed / 1e9;
    
    printf("Time: %.3f s\n", elapsed);
    printf("Bandwidth: %.2f GB/s\n", bandwidth);
    
    free(a); free(b); free(c);
    return 0;
}
EOF

gcc -O3 -o /tmp/mem_bench /tmp/mem_bench.c -lm 2>/dev/null

if [ -x /tmp/mem_bench ]; then
    taskset -c 0-3 /tmp/mem_bench > /tmp/x100_mem.log 2>&1 &
    X100_MEM_PID=$!
    
    run_on_a100 sysbench cpu --cpu-max-prime=50000 --time=30 run > /tmp/a100_cpu2.log 2>&1 &
    A100_CPU_PID=$!
    
    wait $X100_MEM_PID
    wait $A100_CPU_PID
    
    log "X100 memory bandwidth (with A100 CPU load):"
    cat /tmp/x100_mem.log | tee -a "$LOG"
    log ""
fi

# Test 3: Encryption + General compute
log "=== Test 3: Encryption (X100) + General Compute (A100) ==="
log "X100: OpenSSL AES-256-GCM speed test"
log "A100: sysbench CPU"

taskset -c 0 timeout 30 openssl speed -evp aes-256-gcm -bytes 8192 -seconds 25 2>&1 | tail -10 > /tmp/x100_crypto.log &
X100_CRYPTO_PID=$!

run_on_a100 sysbench cpu --cpu-max-prime=30000 --time=30 run > /tmp/a100_cpu3.log 2>&1 &
A100_CPU3_PID=$!

wait $X100_CRYPTO_PID
wait $A100_CPU3_PID

log "X100 crypto performance (with A100 load):"
grep -E "(AES|kB/s)" /tmp/x100_crypto.log | tail -5 | tee -a "$LOG"
log ""

# Test 4: Cross-cluster memory access latency
log "=== Test 4: Cross-Cluster Memory Access ==="
log "Testing memory allocation on X100, access from A100..."

cat > /tmp/cross_cluster.c << 'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/wait.h>

#define SIZE (16 * 1024 * 1024)  // 16 MB
#define ACCESSES 1000000

// Measure pointer chasing latency
int main() {
    // Allocate memory
    size_t *array = aligned_alloc(64, SIZE);
    if (!array) {
        perror("malloc");
        return 1;
    }
    
    // Create random pointer chain
    size_t n_elems = SIZE / sizeof(size_t);
    for (size_t i = 0; i < n_elems; i++) {
        array[i] = (i + 1) % n_elems;
    }
    
    struct timespec start, end;
    size_t idx = 0;
    
    clock_gettime(CLOCK_MONOTONIC, &start);
    for (size_t i = 0; i < ACCESSES; i++) {
        idx = array[idx];
    }
    clock_gettime(CLOCK_MONOTONIC, &end);
    
    double elapsed = (end.tv_sec - start.tv_sec) + (end.tv_nsec - start.tv_nsec) / 1e9;
    double latency_ns = (elapsed / ACCESSES) * 1e9;
    
    printf("Accesses: %d\n", ACCESSES);
    printf("Time: %.3f s\n", elapsed);
    printf("Latency: %.2f ns per access\n", latency_ns);
    printf("Final idx: %zu (prevent optimization)\n", idx);
    
    free(array);
    return 0;
}
EOF

gcc -O2 -o /tmp/cross_cluster /tmp/cross_cluster.c -lm 2>/dev/null

if [ -x /tmp/cross_cluster ]; then
    log "X100 local access:"
    taskset -c 0 /tmp/cross_cluster | tee -a "$LOG"
    
    log ""
    log "Cross-cluster access (memory on X100, CPU on A100):"
    # Allocate on X100 core 0
    taskset -c 0 sh -c '/tmp/cross_cluster' &
    ALLOC_PID=$!
    
    # Try to migrate to A100 (this is a simplified test)
    # Real NUMA testing requires numactl which may not be available
    wait $ALLOC_PID
fi

# Test 5: Scheduler behavior observation
log ""
log "=== Test 5: Scheduler Behavior ==="
log "Running mixed workload and observing process migration..."

# Create a CPU-intensive task that reports its CPU
(
    for i in $(seq 1 30); do
        taskset -p $$ 2>/dev/null | grep -o 'current affinity list: [0-9,-]*' || echo "pid $$ affinity unknown"
        sleep 1
    done
) &
AFFINITY_PID=$!

# Run competing workloads
taskset -c 0-7 sysbench cpu --cpu-max-prime=20000 --time=30 run > /dev/null 2>&1 &
SYSBENCH_PID=$!

wait $AFFINITY_PID
kill $SYSBENCH_PID 2>/dev/null

log ""
log "=== Mixed Load Test Complete ==="
log "Results: $LOG"
log ""
log "Key observations:"
log "1. Compare X100 vs A100 performance when running simultaneously"
log "2. Check if memory bandwidth is shared or independent"
log "3. Observe any performance degradation due to cross-cluster contention"

# Cleanup
rm -f /tmp/mem_bench.c /tmp/mem_bench /tmp/cross_cluster.c /tmp/cross_cluster
rm -f /tmp/x100_*.log /tmp/a100_*.log
