#!/bin/bash
# Round 5 — Section 20: 微架构特征测量
# 测量 BTB 大小、I-cache 大小、LR/SC 预留集
# 运行方式: bash run_round5_microarch.sh 2>&1 | tee /root/k3_results/microarch_benchmarks.txt

set -e
OUTDIR="/root/k3_results"
mkdir -p "$OUTDIR"

log() { echo "[$(date +%H:%M:%S)] $*"; }

log "=== Round 5 Section 20: 微架构特征测量 ==="
log "硬件: X100 cpu0-7 @2.4GHz, A100 cpu8-15 @2.0GHz"
gcc --version 2>&1 | head -1
echo ""

# ── 写 C 程序 ────────────────────────────────────────────────────────
cat > /tmp/test_uarch.c << 'CSRC'
/*
 * 微架构特征测量
 * 编译: gcc -O2 -o /tmp/test_uarch /tmp/test_uarch.c
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include <sys/mman.h>

static inline uint64_t now_ns(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec*1000000000ULL + t.tv_nsec;
}

/* ---- 1. BTB 压力测试（间接分支目标数 vs ns/call） ---- */
static volatile int sink = 0;
static void dummy_fn(void) { sink++; }

#define MAX_TARGETS 4096
static void (*target_arr[MAX_TARGETS])(void);

static double measure_indirect_ns(int n) {
    for (int i = 0; i < n; i++) target_arr[i] = dummy_fn;
    int ITERS = 2000000;
    /* warmup */
    for (int i = 0; i < ITERS/10; i++) target_arr[i % n]();
    uint64_t t0 = now_ns();
    for (int i = 0; i < ITERS; i++) {
        target_arr[i % n]();
    }
    uint64_t t1 = now_ns();
    return (double)(t1 - t0) / ITERS;
}

static void test_btb(void) {
    printf("\n[1] BTB 压力测试（间接分支目标数 vs ns/call）:\n");
    printf("  %-8s  %8s\n", "N", "ns/call");
    int sizes[] = {1,2,4,8,16,32,64,128,256,512,1024,2048,4096,0};
    double prev = 0;
    for (int i = 0; sizes[i]; i++) {
        double ns = measure_indirect_ns(sizes[i]);
        int cliff = (prev > 0 && ns > prev * 1.5) ? 1 : 0;
        printf("  %-8d  %8.2f%s\n", sizes[i], ns,
               cliff ? "  <-- cliff" : "");
        prev = ns;
    }
    printf("  (BTB 容量 ≈ cliff 前最大 N 值)\n");
}

/* ---- 2. LR/SC 预留集大小 ---- */
static void test_lrsc(void) {
    printf("\n[2] LR/SC 预留集大小:\n");
    static volatile int64_t arena[8192] __attribute__((aligned(64)));
    memset((void*)arena, 0, sizeof(arena));
    printf("  %-10s  %s\n", "stride(B)", "SC success?");
    int found_boundary = 0;
    for (int stride = 0; stride <= 512; stride = stride ? stride*2 : 1) {
        volatile int64_t *base  = &arena[0];
        volatile int64_t *other = &arena[stride/8 + (stride==0?0:0)];
        if (stride == 0) other = base + 0;
        int64_t loaded, sc_result;
        __asm__ volatile(
            "lr.d %1, (%2)\n"
            "sd   %3, (%4)\n"
            "sc.d %0, %1, (%2)\n"
            : "=r"(sc_result), "=&r"(loaded)
            : "r"(base), "r"((int64_t)0), "r"(other)
            : "memory"
        );
        printf("  %-10d  %s\n", stride,
               sc_result == 0 ? "YES (in reservation)" : "NO  (outside)");
        if (sc_result != 0 && stride > 0 && !found_boundary) {
            printf("  --> 预留集大小 < %d bytes (>= %d bytes)\n", stride, stride/2);
            found_boundary = 1;
        }
    }
    if (!found_boundary)
        printf("  --> 预留集 >= 512 bytes（或 LR/SC 不受 store 破坏）\n");
}

/* ---- 3. I-cache 大小（NOP sled 扫描） ---- */
#define MAX_SLED (1024*1024)

static void test_icache(void) {
    printf("\n[3] I-cache 大小（NOP sled 扫描）:\n");
    uint8_t *sled = mmap(NULL, MAX_SLED+64, PROT_READ|PROT_WRITE|PROT_EXEC,
                         MAP_PRIVATE|MAP_ANONYMOUS, -1, 0);
    if (sled == MAP_FAILED) { printf("  SKIP: mmap failed\n"); return; }

    int ITERS = 500;
    printf("  %-10s  %10s\n", "sled_KB", "ns/iter");
    double prev_ns = 0;
    for (int kb = 1; kb <= 1024; kb *= 2) {
        size_t sz = (size_t)kb * 1024;
        /* Fill with RISC-V compressed NOP (c.nop = 0x0001) */
        for (size_t i = 0; i < sz-4; i += 2)
            *(uint16_t*)(sled+i) = 0x0001;
        /* ret = jalr x0, x1, 0 = 0x00008067 */
        *(uint32_t*)(sled+sz-4) = 0x00008067;
        __builtin___clear_cache((char*)sled, (char*)(sled+sz));

        void (*fn)(void) = (void(*)(void))sled;
        for (int i = 0; i < 10; i++) fn();

        uint64_t t0 = now_ns();
        for (int i = 0; i < ITERS; i++) fn();
        uint64_t t1 = now_ns();
        double ns = (double)(t1-t0)/ITERS;
        int cliff = (prev_ns > 0 && ns > prev_ns * 2.0) ? 1 : 0;
        printf("  %-10d  %10.0f%s\n", kb, ns,
               cliff ? "  <-- I-cache miss cliff" : "");
        prev_ns = ns;
    }
    munmap(sled, MAX_SLED+64);
}

int main(void) {
    test_btb();
    test_lrsc();
    test_icache();
    return 0;
}
CSRC

# ── 编译 ────────────────────────────────────────────────────────────
log "--- 编译 test_uarch.c ---"
gcc -O2 -o /tmp/test_uarch /tmp/test_uarch.c
echo "编译成功"
echo ""

# ── X100 单核 ───────────────────────────────────────────────────────
log "--- 20.X100: 微架构测量 (cpu0) ---"
echo "=== X100 (cpu0): BTB + LR/SC + I-cache ==="
taskset -c 0 /tmp/test_uarch
echo ""

# ── A100 单核 ───────────────────────────────────────────────────────
log "--- 20.A100: 微架构测量 (cpu8) ---"
echo "=== A100 (cpu8): BTB + LR/SC + I-cache ==="
systemd-run --scope --unit=uarch-a100-$(date +%s) --property=AllowedCPUs=8-8 \
    /tmp/test_uarch 2>&1
echo ""

log "=== Section 20 微架构特征测量完成 ==="
