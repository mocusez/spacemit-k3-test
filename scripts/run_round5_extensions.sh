#!/bin/bash
# Round 5 — Section 21: 新扩展正确性验证
# 验证 zimop/zcmop/zicbom/zicboz/zawrs/svnapot/svinval
# 运行方式: bash run_round5_extensions.sh 2>&1 | tee /root/k3_results/new_ext_results.txt

set -e
OUTDIR="/root/k3_results"
mkdir -p "$OUTDIR"

log() { echo "[$(date +%H:%M:%S)] $*"; }

log "=== Round 5 Section 21: 新扩展正确性验证 ==="
log "硬件: X100 cpu0-7 @2.4GHz, A100 cpu8-15 @2.0GHz"
gcc --version 2>&1 | head -1
echo ""

# ── 写 C 程序 ────────────────────────────────────────────────────────
cat > /tmp/test_ext.c << 'CSRC'
/* 编译: gcc -O1 -o /tmp/test_ext /tmp/test_ext.c
 * 测试 zimop/zcmop/zicbom/zicboz/zawrs/svinval 新扩展
 * 使用 SIGILL + sigsetjmp 捕获非法指令
 */
#include <stdio.h>
#include <signal.h>
#include <setjmp.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <unistd.h>

static int fails = 0;
static int total = 0;
static volatile int trapped = 0;
static sigjmp_buf jbuf;

static void on_sigill(int s) { (void)s; trapped=1; siglongjmp(jbuf,1); }
static void on_alarm(int s) { (void)s; trapped=2; siglongjmp(jbuf,2); }

#define TRY_INSN(name, code) do { \
    trapped=0; total++; \
    signal(SIGILL,on_sigill); \
    if(sigsetjmp(jbuf,1)==0){ code; } \
    signal(SIGILL,SIG_DFL); \
    if(!trapped) printf("  PASS: %-32s not trap\n",name); \
    else { printf("  FAIL: %-32s SIGILL\n",name); fails++; } \
} while(0)

int main(void) {
    /* 1. zimop — MOP.R.0 and MOP.RR.0 must behave as NOPs (RISC-V ISA spec) */
    printf("\n[1] zimop (May-be-Operations):\n");
    TRY_INSN("MOP.R.0", ({
        uint64_t r;
        /* MOP.R.0: funct7=1000000, rs1=x0, funct3=100, rd=x0, opcode=0110011
         * = 0x40004033 (but zimop uses opcode 0110011 R-type encoding) */
        /* Encoding per spec: .insn r OPCODE, funct3, funct7, rd, rs1, rs2 */
        __asm__ volatile(".insn r 0x33,4,0x40,%0,x0,x0\n":"=r"(r));
    }));
    TRY_INSN("MOP.RR.0", ({
        uint64_t r, z=0;
        __asm__ volatile(".insn r 0x33,4,0x41,%0,%1,%1\n":"=r"(r):"r"(z));
    }));

    /* 2. zcmop — Compressed May-be-Operations */
    printf("\n[2] zcmop (Compressed May-be-Operations):\n");
    TRY_INSN("C.MOP.1 (0x6001)", ({
        __asm__ volatile(".option rvc\n.hword 0x6001\n");
    }));
    TRY_INSN("C.MOP.3 (0x6081)", ({
        __asm__ volatile(".option rvc\n.hword 0x6081\n");
    }));

    /* 3. zicbom — Cache Block Management */
    printf("\n[3] zicbom (Cache Block Management):\n");
    static volatile char buf[128] __attribute__((aligned(64)));
    memset((void*)buf,0xAA,64);
    TRY_INSN("cbo.clean", ({
        __asm__ volatile("cbo.clean (%0)"::"r"(buf):"memory");
    }));
    TRY_INSN("cbo.flush", ({
        __asm__ volatile("cbo.flush (%0)"::"r"(buf):"memory");
    }));
    TRY_INSN("cbo.inval", ({
        __asm__ volatile("cbo.inval (%0)"::"r"(buf):"memory");
    }));

    /* 4. zicboz — Cache Block Zero */
    printf("\n[4] zicboz (Cache Block Zero):\n");
    static volatile char zbuf[128] __attribute__((aligned(64)));
    memset((void*)zbuf,0xFF,64);
    TRY_INSN("cbo.zero", ({
        __asm__ volatile("cbo.zero (%0)"::"r"(zbuf):"memory");
    }));
    if(!trapped) {
        int ok=1; int i;
        for(i=0;i<64;i++) if(zbuf[i]) {ok=0;break;}
        total++;
        if(ok) printf("  PASS: %-32s memory zeroed\n","cbo.zero correctness");
        else   { printf("  FAIL: %-32s not zeroed\n","cbo.zero correctness"); fails++; }
    }

    /* 5. zawrs — Wait-on-Reservation-Set */
    printf("\n[5] zawrs (Wait-on-Reservation-Set):\n");
    signal(SIGALRM,on_alarm);
    alarm(2);  /* 2s timeout to prevent hang */
    TRY_INSN("WRS.NTO (0x00D00073)", ({
        /* WRS.NTO encoding: 0x00D00073 */
        __asm__ volatile(".word 0x00D00073\n");
    }));
    alarm(0); signal(SIGALRM,SIG_DFL);
    if(trapped == 2) printf("  NOTE: WRS.NTO triggered alarm (possible busy-wait impl)\n");

    /* 6. svinval — Fine-grained Address-Translation Cache Invalidation */
    printf("\n[6] svinval (Fine-grained SFENCE.VMA):\n");
    TRY_INSN("SINVAL.VMA x0,x0", ({
        /* sinval.vma: funct7=0001011, rs2=x0, rs1=x0, funct3=000, rd=x0, opcode=1110011 */
        __asm__ volatile(".word 0x16000073\n");
    }));
    TRY_INSN("SFENCE.W.INVAL", ({
        /* sfence.w.inval: 0x18000073 */
        __asm__ volatile(".word 0x18000073\n");
    }));
    TRY_INSN("SFENCE.INVAL.IR", ({
        /* sfence.inval.ir: 0x18100073 */
        __asm__ volatile(".word 0x18100073\n");
    }));

    /* 7. svnapot — NAPOT hugepages (kernel/OS feature) */
    printf("\n[7] svnapot (NAPOT hugepages — kernel feature check):\n");
    printf("  INFO: /sys/kernel/mm/hugepages/:\n");
    system("ls /sys/kernel/mm/hugepages/ 2>&1 | sed 's/^/    /'");
    printf("  INFO: /proc/meminfo hugepages:\n");
    system("grep -i huge /proc/meminfo 2>&1 | sed 's/^/    /'");

    printf("\n=== 新扩展验证: %d/%d PASS, %d FAIL ===\n", total-fails, total, fails);
    return fails > 0 ? 1 : 0;
}
CSRC

# ── 编译 ────────────────────────────────────────────────────────────
log "--- 编译 test_ext.c ---"
gcc -O1 -o /tmp/test_ext /tmp/test_ext.c
echo "编译成功"
echo ""

# ── X100 单核 ───────────────────────────────────────────────────────
log "--- 21.X100: 新扩展验证 (cpu0) ---"
echo "=== X100 (cpu0): New Extension Correctness ==="
taskset -c 0 /tmp/test_ext || true
echo ""

# ── A100 单核 ───────────────────────────────────────────────────────
log "--- 21.A100: 新扩展验证 (cpu8) ---"
echo "=== A100 (cpu8): New Extension Correctness ==="
systemd-run --scope --unit=ext-a100-$(date +%s) --property=AllowedCPUs=8-8 \
    /tmp/test_ext 2>&1 || true
echo ""

log "=== Section 21 新扩展正确性验证完成 ==="
