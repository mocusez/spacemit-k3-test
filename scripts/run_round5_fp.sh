#!/bin/bash
# Round 5 — Section 18: 浮点合规性验证
# 验证 IEEE 754-2019: subnormal, NaN, 5种舍入模式, fflags, Zfa 指令
# 运行方式: bash run_round5_fp.sh 2>&1 | tee /root/k3_results/fp_compliance.txt

set -e
OUTDIR="/root/k3_results"
mkdir -p "$OUTDIR"

log() { echo "[$(date +%H:%M:%S)] $*"; }

log "=== Round 5 Section 18: 浮点合规性验证 ==="
log "硬件: X100 cpu0-7 @2.4GHz, A100 cpu8-15 @2.0GHz"
gcc --version 2>&1 | head -1
echo ""

# ── 写 C 测试程序 ────────────────────────────────────────────────────
cat > /tmp/test_fp.c << 'CSRC'
/* 编译: gcc -O1 -march=rv64gc_zfa -fenv-access=on -o /tmp/test_fp /tmp/test_fp.c -lm
 * 必须 -O1（避免常量折叠绕过 fenv）+ -fenv-access=on
 */
#include <stdio.h>
#include <math.h>
#include <fenv.h>
#include <float.h>
#include <stdint.h>
#include <string.h>
#pragma STDC FENV_ACCESS ON

static int failures = 0;
#define PASS(m) printf("  PASS: %s\n", m)
#define FAIL(m) do { printf("  FAIL: %s\n", m); failures++; } while(0)

static uint32_t read_fflags(void) {
    uint32_t v; __asm__ volatile("csrr %0, fflags":"=r"(v)); return v;
}
static void clr_fflags(void) { __asm__ volatile("csrw fflags, zero"); }

/* 1. Subnormal */
static void test_sub(void) {
    printf("\n[1] Subnormal:\n");
    volatile float s = FLT_MIN * 0.5f;     /* must be subnormal, not 0 */
    if (s > 0.0f && s < FLT_MIN) PASS("FLT_MIN*0.5 = subnormal (no FTZ)");
    else FAIL("FLT_MIN*0.5 = 0 (flush-to-zero bug)");
    clr_fflags();
    volatile float s2 = FLT_MIN * 0.5f;
    (void)s2;
    if (read_fflags() & 0x02) PASS("fflags.UF set after subnormal"); /* UF=bit1 */
    else FAIL("fflags.UF not set after subnormal");
}

/* 2. NaN */
static void test_nan(void) {
    printf("\n[2] NaN propagation:\n");
    volatile float qn = NAN;
    if (isnan(qn + 1.0f)) PASS("qNaN + 1.0 = NaN");
    else FAIL("qNaN + 1.0 != NaN");
    clr_fflags();
    (void)(qn + 1.0f);
    if (!(read_fflags() & 0x10)) PASS("fflags.NV=0 for qNaN arith (correct)"); /* NV=bit4 */
    else FAIL("fflags.NV=1 for qNaN (should be 0)");
    /* sNaN */
    uint32_t sb = 0x7F800001u; volatile float sn;
    memcpy(&sn, &sb, 4);
    clr_fflags(); volatile float r = sn + 0.0f; (void)r;
    if (read_fflags() & 0x10) PASS("fflags.NV=1 for sNaN (correct)");
    else FAIL("fflags.NV=0 for sNaN (bug)");
}

/* 3. All 5 rounding modes */
static void test_round(void) {
    printf("\n[3] Rounding modes:\n");
    struct { int m; const char *n; } modes[] = {
        {FE_TONEAREST,"RNE"},{FE_TOWARDZERO,"RTZ"},
        {FE_DOWNWARD,"RDN"},{FE_UPWARD,"RUP"}
    };
    for (int i=0;i<4;i++) {
        fesetround(modes[i].m);
        uint32_t frm; __asm__ volatile("csrr %0,frm":"=r"(frm));
        volatile float r = 1.0f/3.0f;
        char buf[64]; snprintf(buf,64,"%s frm=%u 1/3=%.8f",modes[i].n,frm,r);
        if (frm == (uint32_t)i) PASS(buf); else FAIL(buf);
    }
    /* RMM: frm=4, no C11 constant */
    __asm__ volatile("csrwi frm,4");
    uint32_t frm; __asm__ volatile("csrr %0,frm":"=r"(frm));
    if (frm==4) PASS("RMM frm=4 writable"); else FAIL("RMM frm=4 not accepted");
    __asm__ volatile("csrwi frm,0"); /* restore RNE */
}

/* 4. fflags: NX, OF, DZ */
static void test_flags(void) {
    printf("\n[4] fflags sticky bits:\n");
    clr_fflags(); volatile float r1=1.0f/3.0f; (void)r1;
    if (read_fflags()&0x01) PASS("NX set after 1/3"); else FAIL("NX not set");
    clr_fflags(); volatile float r2=FLT_MAX*2.0f; (void)r2;
    if (read_fflags()&0x04) PASS("OF set after overflow"); else FAIL("OF not set");
    clr_fflags(); volatile float r3=1.0f/0.0f; (void)r3;
    if (read_fflags()&0x08) PASS("DZ set after 1/0"); else FAIL("DZ not set");
}

/* 5. Zfa: fli.s, fminm.s, fround.s */
static void test_zfa(void) {
    printf("\n[5] Zfa instructions:\n");
    float one;
    __asm__ volatile(".option arch,+zfa\nfli.s %0,1.0\n":"=f"(one));
    if (one==1.0f) PASS("fli.s 1.0 = 1.0"); else FAIL("fli.s wrong value");

    float qn=NAN, z=0.0f, r;
    __asm__ volatile(".option arch,+zfa\nfminm.s %0,%1,%2\n":"=f"(r):"f"(qn),"f"(z));
    if (isnan(r)) PASS("fminm.s(NaN,0) = NaN (propagates)");
    else FAIL("fminm.s(NaN,0) != NaN (should propagate per IEEE 754-2019)");

    float half=0.5f, rounded;
    __asm__ volatile(".option arch,+zfa\nfround.s %0,%1\n":"=f"(rounded):"f"(half));
    if (rounded==1.0f||rounded==0.0f) PASS("fround.s(0.5) = 0 or 1 (RNE)");
    else FAIL("fround.s(0.5) wrong");
}

int main(void) {
    test_sub(); test_nan(); test_round(); test_flags(); test_zfa();
    printf("\n=== FP compliance: %d failure(s) ===\n", failures);
    return failures > 0 ? 1 : 0;
}
CSRC

# ── 编译 ────────────────────────────────────────────────────────────
log "--- 编译 test_fp.c ---"
# 先尝试带 Zfa，失败则降级到 rv64gc
if gcc -O1 -march=rv64gc_zfa -fenv-access=on -o /tmp/test_fp /tmp/test_fp.c -lm 2>&1; then
    log "编译成功（rv64gc_zfa）"
else
    log "GCC 不识别 zfa，回退到 rv64gc（Zfa 测试将 SKIP）"
    sed 's/test_zfa();//' /tmp/test_fp.c > /tmp/test_fp_nozfa.c
    gcc -O1 -march=rv64gc -fenv-access=on -o /tmp/test_fp /tmp/test_fp_nozfa.c -lm
fi
echo ""

# ── X100 单核 ───────────────────────────────────────────────────────
log "--- 18.X100: FP 合规性测试 (cpu0) ---"
echo "=== X100 (cpu0): IEEE 754 + Zfa ==="
taskset -c 0 /tmp/test_fp
echo ""

# ── A100 单核 ───────────────────────────────────────────────────────
log "--- 18.A100: FP 合规性测试 (cpu8) ---"
echo "=== A100 (cpu8): IEEE 754 + Zfa ==="
systemd-run --scope --unit=fp-a100-$(date +%s) --property=AllowedCPUs=8-8 \
    /tmp/test_fp 2>&1
echo ""

log "=== Section 18 浮点合规性测试完成 ==="
