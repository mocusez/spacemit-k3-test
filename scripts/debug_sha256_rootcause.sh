#!/bin/bash
# debug_sha256_rootcause.sh
# SHA-256("abc") 根因调查：逐轮打印压缩函数中间状态
# 与参考值对比，确定首个偏差轮次
# 运行: bash debug_sha256_rootcause.sh
# 设备: ssh -p 2225 root@localhost

set -e
RESULT_DIR="/root/results/debug_sha256"
mkdir -p "$RESULT_DIR"
DATE=$(date '+%Y-%m-%d %H:%M')

cat > /tmp/sha256_debug.c << 'CSRC'
/*
 * SHA-256("abc") 中间状态调试程序
 * 编译: gcc -O0 -o /tmp/sha256_debug /tmp/sha256_debug.c
 * -O0 强制禁止编译器优化，确保与硬件直接交互
 *
 * 已知正确参考值 (NIST FIPS 180-4):
 *   H0=6a09e667, H1=bb67ae85, H2=3c6ef372, H3=a54ff53a (初始)
 *   ...
 *   最终 SHA-256("abc") = ba7816bf8f01cfea414140de5dae2ec73b00361bbef0469348423f656b83a17a
 *   H3 最终期望值 = 5dae2ec7
 *   H3 实测错误值 = 5dae2223 (差异: bit 17/18 反转)
 */
#include <stdio.h>
#include <stdint.h>
#include <string.h>

/* SHA-256 初始 Hash 值 */
static const uint32_t H0[8] = {
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
};

/* SHA-256 Round 常数 */
static const uint32_t K[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5,
    0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
    0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
    0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
    0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5,
    0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
};

#define ROTR(x, n) (((x) >> (n)) | ((x) << (32 - (n))))
#define CH(e,f,g)  (((e) & (f)) ^ (~(e) & (g)))
#define MAJ(a,b,c) (((a) & (b)) ^ ((a) & (c)) ^ ((b) & (c)))
#define S0(a) (ROTR(a,2) ^ ROTR(a,13) ^ ROTR(a,22))
#define S1(e) (ROTR(e,6) ^ ROTR(e,11) ^ ROTR(e,25))
#define s0(w) (ROTR(w,7) ^ ROTR(w,18) ^ ((w) >> 3))
#define s1(w) (ROTR(w,17) ^ ROTR(w,19) ^ ((w) >> 10))

int main(void) {
    /* "abc" 填充后的 512-bit 消息块 (大端) */
    uint32_t W[64] = {0};
    W[0]  = 0x61626380u;  /* 'a','b','c',0x80 */
    W[1]  = 0x00000000u;
    /* W[2..13] = 0 */
    W[14] = 0x00000000u;
    W[15] = 0x00000018u;  /* 长度 = 24 bit */

    /* 消息调度展开 W[16..63] */
    for (int t = 16; t < 64; t++) {
        W[t] = s1(W[t-2]) + W[t-7] + s0(W[t-15]) + W[t-16];
    }

    printf("=== 消息调度 W[0..15] ===\n");
    for (int i = 0; i < 16; i++)
        printf("W[%2d] = %08x\n", i, W[i]);

    printf("\n=== 已知正确的 W[16..23] (NIST 参考) ===\n");
    printf("W[16] = %08x  (应为 61626300)\n", W[16]);
    printf("W[17] = %08x  (应为 00000060)\n", W[17]);
    printf("W[18] = %08x  (应为 00000000)\n", W[18]);
    printf("W[19] = %08x  (应为 00000000)\n", W[19]);

    /* SHA-256 压缩函数，逐轮打印 */
    uint32_t a = H0[0], b = H0[1], c = H0[2], d = H0[3];
    uint32_t e = H0[4], f = H0[5], g = H0[6], h = H0[7];

    printf("\n=== 初始状态 ===\n");
    printf("a=%08x b=%08x c=%08x d=%08x\n", a, b, c, d);
    printf("e=%08x f=%08x g=%08x h=%08x\n", e, f, g, h);

    /* 已知 H3 期望最终值 = 5dae2ec7 (H0[3] + d_final = a54ff53a + ?)  */
    /* 打印前 20 轮，找到第一个偏差 */
    printf("\n=== 压缩轮次 (仅打印前 20 轮，d 值是与 H3 最终相关的关键状态) ===\n");
    printf("%-4s  %-10s %-10s %-10s %-10s  %-10s %-10s %-10s %-10s\n",
           "Rnd", "a", "b", "c", "d", "e", "f", "g", "h");

    for (int t = 0; t < 64; t++) {
        uint32_t T1 = h + S1(e) + CH(e,f,g) + K[t] + W[t];
        uint32_t T2 = S0(a) + MAJ(a,b,c);
        h = g; g = f; f = e; e = d + T1;
        d = c; c = b; b = a; a = T1 + T2;
        if (t < 20) {
            printf("%-4d  %08x %08x %08x %08x  %08x %08x %08x %08x\n",
                   t, a, b, c, d, e, f, g, h);
        }
    }

    uint32_t H[8];
    H[0] = H0[0] + a; H[1] = H0[1] + b;
    H[2] = H0[2] + c; H[3] = H0[3] + d;
    H[4] = H0[4] + e; H[5] = H0[5] + f;
    H[6] = H0[6] + g; H[7] = H0[7] + h;

    printf("\n=== 最终 Hash 值 ===\n");
    printf("实测: ");
    for (int i = 0; i < 8; i++) printf("%08x", H[i]);
    printf("\n期望: ba7816bf8f01cfea414140de5dae2ec73b00361bbef0469348423f656b83a17a\n");

    int ok = 1;
    uint32_t ref[8] = {
        0xba7816bfu, 0x8f01cfeau, 0x414140deu, 0x5dae2ec7u,
        0x3b00361bu, 0xbef04693u, 0x48423f65u, 0x6b83a17au
    };
    for (int i = 0; i < 8; i++) {
        if (H[i] != ref[i]) {
            printf("  H[%d]: 实测=%08x 期望=%08x  *** MISMATCH ***\n", i, H[i], ref[i]);
            ok = 0;
        }
    }
    if (ok) printf("  全部正确 — 本 C 实现 SHA-256 PASS\n");
    else     printf("  存在差异 — 可能是 CPU 整数运算 bug 或本实现有错误\n");

    /* 验证基本 32-bit 运算 */
    printf("\n=== 基础 32-bit 运算验证 ===\n");
    volatile uint32_t x = 0xdeadbeef;
    printf("ROTR(0xdeadbeef, 7)  = %08x  (期望 dbddd5b5)\n", ROTR(x, 7));
    printf("ROTR(0xdeadbeef, 17) = %08x  (期望 5f775ef7)\n", ROTR(x, 17));
    volatile uint32_t y = 0x12345678;
    volatile uint32_t z = y + x;
    printf("0x12345678 + 0xdeadbeef = %08x  (期望 f0e21567)\n", z);

    return ok ? 0 : 1;
}
CSRC

echo "=== SHA-256 根因调试 ===" | tee "$RESULT_DIR/sha256_debug.txt"
echo "日期: $DATE" | tee -a "$RESULT_DIR/sha256_debug.txt"
echo "" | tee -a "$RESULT_DIR/sha256_debug.txt"

# 编译 -O0 (禁止优化)
gcc -O0 -o /tmp/sha256_debug /tmp/sha256_debug.c 2>&1
echo "=== -O0 编译（禁止优化）===" | tee -a "$RESULT_DIR/sha256_debug.txt"
taskset -c 0 /tmp/sha256_debug 2>&1 | tee -a "$RESULT_DIR/sha256_debug.txt"

# 也尝试 -O2 对比
gcc -O2 -o /tmp/sha256_debug_O2 /tmp/sha256_debug.c 2>&1
echo "" | tee -a "$RESULT_DIR/sha256_debug.txt"
echo "=== -O2 编译（标准优化）===" | tee -a "$RESULT_DIR/sha256_debug.txt"
taskset -c 0 /tmp/sha256_debug_O2 2>&1 | tee -a "$RESULT_DIR/sha256_debug.txt"

# 系统 sha256sum 对比
echo "" | tee -a "$RESULT_DIR/sha256_debug.txt"
echo "=== 系统 sha256sum 结果 ===" | tee -a "$RESULT_DIR/sha256_debug.txt"
echo -n "abc" | sha256sum | tee -a "$RESULT_DIR/sha256_debug.txt"
echo "期望: ba7816bf8f01cfea414140de5dae2ec73b00361bbef0469348423f656b83a17a  -" | tee -a "$RESULT_DIR/sha256_debug.txt"

# 检查 sha512 是否正确（验证 CPU 未有广泛 64-bit 问题）
echo "" | tee -a "$RESULT_DIR/sha256_debug.txt"
echo "=== sha512sum 对比（验证 64-bit 无误）===" | tee -a "$RESULT_DIR/sha256_debug.txt"
echo -n "abc" | sha512sum | tee -a "$RESULT_DIR/sha256_debug.txt"
echo "期望: ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f  -" | tee -a "$RESULT_DIR/sha256_debug.txt"

echo "" | tee -a "$RESULT_DIR/sha256_debug.txt"
echo "结果已保存至 $RESULT_DIR/sha256_debug.txt"
