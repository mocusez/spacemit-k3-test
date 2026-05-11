#!/bin/bash
# Round 3 Section 11: 内存延迟测试 (lmbench / pointer chasing)
set -e

OUTDIR="/root/k3_results/phase_memory_latency"
mkdir -p "$OUTDIR"
LOG="$OUTDIR/latency_benchmarks.txt"

echo "=== K3 内存延迟测试 ===" | tee "$LOG"
echo "日期: $(date)" | tee -a "$LOG"
echo "" | tee -a "$LOG"

# --- 检查 lmbench ---
if command -v lat_mem_rd &>/dev/null; then
    echo "=== lmbench 可用 ===" | tee -a "$LOG"

    echo "" | tee -a "$LOG"
    echo "--- X100 内存延迟 (lat_mem_rd, cpu0) ---" | tee -a "$LOG"
    taskset -c 0 lat_mem_rd -t 1 -P 1 512 0.5 2>&1 | tee -a "$LOG"

    echo "" | tee -a "$LOG"
    echo "--- A100 内存延迟 (lat_mem_rd, cpu8) ---" | tee -a "$LOG"
    taskset -c 8 lat_mem_rd -t 1 -P 1 512 0.5 2>&1 | tee -a "$LOG"

    echo "" | tee -a "$LOG"
    echo "--- lat_syscall (X100 cpu0) ---" | tee -a "$LOG"
    taskset -c 0 lat_syscall null 2>&1 | tee -a "$LOG"

    echo "" | tee -a "$LOG"
    echo "--- lat_ctx (X100) ---" | tee -a "$LOG"
    taskset -c 0-1 lat_ctx -s 0 2 4 8 2>&1 | tee -a "$LOG"
else
    echo "lmbench 不可用，使用自定义 pointer-chasing benchmark" | tee -a "$LOG"
fi

# --- 自定义 pointer-chasing benchmark ---
BENCH_C="/tmp/lat_mem_pc.c"
BENCH_BIN="/tmp/lat_mem_pc"

cat > "$BENCH_C" << 'CSRC'
/*
 * Pointer-chasing memory latency benchmark for RISC-V
 * 构建随机链表（cache-line stride），测量各工作集大小的平均访问延迟
 * 每个数组元素存放下一个要访问的元素的地址（随机排列）
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <stdint.h>

#define CACHE_LINE 64   /* cache line size in bytes */

static uint64_t ns_now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + ts.tv_nsec;
}

/*
 * build_chain: 分配 n_lines 个 cache line，每个 cache line 的首 8 字节
 * 存放下一个访问位置的地址（随机排列形成环形链表）
 * 返回链表头指针
 */
static char *build_chain(size_t n_lines) {
    /* 分配对齐内存 */
    char *buf = NULL;
    if (posix_memalign((void**)&buf, CACHE_LINE, n_lines * CACHE_LINE) != 0)
        return NULL;
    memset(buf, 0, n_lines * CACHE_LINE);

    /* Fisher-Yates shuffle of line indices */
    size_t *perm = malloc(n_lines * sizeof(size_t));
    if (!perm) { free(buf); return NULL; }
    for (size_t i = 0; i < n_lines; i++) perm[i] = i;
    for (size_t i = n_lines - 1; i > 0; i--) {
        size_t j = (size_t)rand() % (i + 1);
        size_t tmp = perm[i]; perm[i] = perm[j]; perm[j] = tmp;
    }

    /* 链接: perm[i] 的首 8 字节 = 指向 perm[(i+1)%n] cache line 的指针 */
    for (size_t i = 0; i < n_lines; i++) {
        char *src = buf + perm[i] * CACHE_LINE;
        char *dst = buf + perm[(i + 1) % n_lines] * CACHE_LINE;
        /* 将目标地址写入当前 cache line 的首 8 字节 */
        memcpy(src, &dst, sizeof(char *));
    }

    free(perm);
    /* 返回链表中第一个 cache line 的地址 */
    return buf + perm[0] * CACHE_LINE; /* perm already shuffled, use index 0 */
}

/* 返回链表的实际起始元素（perm[0]的地址已在链中，从buf[0]开始trace即可） */
static char *build_chain_v2(size_t n_lines) {
    char *buf = NULL;
    if (posix_memalign((void**)&buf, CACHE_LINE, n_lines * CACHE_LINE) != 0)
        return NULL;
    memset(buf, 0, n_lines * CACHE_LINE);

    size_t *idx = malloc(n_lines * sizeof(size_t));
    if (!idx) { free(buf); return NULL; }
    for (size_t i = 0; i < n_lines; i++) idx[i] = i;
    /* shuffle */
    for (size_t i = n_lines - 1; i > 0; i--) {
        size_t j = (size_t)rand() % (i + 1);
        size_t tmp = idx[i]; idx[i] = idx[j]; idx[j] = tmp;
    }
    /* build cyclic: idx[0]->idx[1]->...->idx[n-1]->idx[0] */
    for (size_t i = 0; i < n_lines; i++) {
        char *cur  = buf + idx[i] * CACHE_LINE;
        char *next = buf + idx[(i + 1) % n_lines] * CACHE_LINE;
        memcpy(cur, &next, sizeof(char *));
    }
    free(idx);
    return buf; /* 从 buf[0] cache line 开始即可（它在链中） */
}

int main(void) {
    /* 工作集大小列表 (KB) — 覆盖 L1/L2/主存 */
    static const size_t sizes_kb[] = {
        4, 8, 16, 32,            /* L1 cache */
        64, 128, 256, 512,       /* L2 cache */
        1024, 2048, 4096,        /* L2/L3 boundary */
        8192, 16384, 32768,      /* DRAM */
        65536, 131072, 262144    /* 大 DRAM */
    };
    const int n_sizes = (int)(sizeof(sizes_kb) / sizeof(sizes_kb[0]));

    printf("%-14s  %-8s  %s\n", "WorkingSet", "Level", "Latency(ns)");
    printf("%-14s  %-8s  %s\n", "--------------", "--------", "-----------");
    fflush(stdout);

    srand(12345);

    for (int si = 0; si < n_sizes; si++) {
        size_t bytes   = sizes_kb[si] * 1024UL;
        size_t n_lines = bytes / CACHE_LINE;
        if (n_lines < 4) continue;

        char *head = build_chain_v2(n_lines);
        if (!head) { fprintf(stderr, "malloc failed for %zu KB\n", sizes_kb[si]); continue; }

        /* 选择迭代次数：小数组多迭代，大数组少迭代 */
        long iters;
        if      (bytes <=   128*1024UL) iters = 20000000L;
        else if (bytes <=  2048*1024UL) iters = 10000000L;
        else if (bytes <= 32768*1024UL) iters =  2000000L;
        else                            iters =   500000L;

        /* warmup：至少遍历链表 3 次 */
        long warmup = (long)(n_lines * 3);
        if (warmup < 100000) warmup = 100000;
        {
            char *p = head;
            for (long w = 0; w < warmup; w++) {
                char *next;
                memcpy(&next, p, sizeof(char *));
                p = next;
            }
            (void)p;
        }

        /* 计时 */
        uint64_t t0 = ns_now();
        char *p = head;
        for (long i = 0; i < iters; i++) {
            char *next;
            __builtin_memcpy(&next, p, sizeof(char *)); /* force load */
            p = next;
        }
        uint64_t t1 = ns_now();
        /* 防止 dead-code elimination */
        if (p == NULL) fprintf(stderr, "null\n");

        double elapsed_ns = (double)(t1 - t0);
        double lat_ns = elapsed_ns / (double)iters;

        const char *level;
        if      (bytes <=  48UL*1024)        level = "L1";
        else if (bytes <=   2UL*1024*1024)   level = "L2";
        else if (bytes <=  12UL*1024*1024)   level = "L2/L3";
        else                                  level = "DRAM";

        char ws_str[32];
        if (bytes < 1024*1024UL)
            snprintf(ws_str, sizeof(ws_str), "%4zu KB", sizes_kb[si]);
        else
            snprintf(ws_str, sizeof(ws_str), "%4zu MB", sizes_kb[si]/1024);

        printf("%-14s  %-8s  %.2f\n", ws_str, level, lat_ns);
        fflush(stdout);

        free(head);  /* posix_memalign memory freed via free() */
    }
    return 0;
}
CSRC

echo "" | tee -a "$LOG"
echo "--- 编译 pointer-chasing benchmark ---" | tee -a "$LOG"
gcc -O2 -o "$BENCH_BIN" "$BENCH_C" && echo "编译成功" | tee -a "$LOG"

echo "" | tee -a "$LOG"
echo "--- X100 内存延迟 (pointer-chasing, cpu0) ---" | tee -a "$LOG"
taskset -c 0 "$BENCH_BIN" 2>&1 | tee -a "$LOG"

echo "" | tee -a "$LOG"
echo "--- A100 内存延迟 (pointer-chasing, cpu8 via systemd-run) ---" | tee -a "$LOG"
systemd-run --scope --unit=latmem-a100-bench --property=AllowedCPUs=8-8 \
    "$BENCH_BIN" 2>&1 | tee -a "$LOG"

echo "" | tee -a "$LOG"
echo "=== 内存延迟测试完成 ===" | tee -a "$LOG"
echo "结果保存至: $LOG"
