/*
 * test_bitmanip.c - Verify Zba/Zbb/Zbc/Zbs extensions via inline assembly
 * Compile: gcc -O2 -march=rv64gcb -o test_bitmanip test_bitmanip.c
 */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>

static int failures = 0;

#define CHECK(name, got, expected) do { \
    if ((got) == (expected)) { \
        printf("  PASS: %-20s = 0x%lx\n", name, (unsigned long)(got)); \
    } else { \
        printf("  FAIL: %-20s = 0x%lx (expected 0x%lx)\n", name, \
               (unsigned long)(got), (unsigned long)(expected)); \
        failures++; \
    } \
} while(0)

/* Zbb: clz - count leading zeros */
static uint64_t test_clz(uint64_t x) {
    uint64_t result;
    __asm__ volatile("clz %0, %1" : "=r"(result) : "r"(x));
    return result;
}

/* Zba: sh1add - shift left 1 and add */
static uint64_t test_sh1add(uint64_t rs1, uint64_t rs2) {
    uint64_t result;
    __asm__ volatile("sh1add %0, %1, %2" : "=r"(result) : "r"(rs1), "r"(rs2));
    return result;
}

/* Zba: sh2add */
static uint64_t test_sh2add(uint64_t rs1, uint64_t rs2) {
    uint64_t result;
    __asm__ volatile("sh2add %0, %1, %2" : "=r"(result) : "r"(rs1), "r"(rs2));
    return result;
}

/* Zba: sh3add */
static uint64_t test_sh3add(uint64_t rs1, uint64_t rs2) {
    uint64_t result;
    __asm__ volatile("sh3add %0, %1, %2" : "=r"(result) : "r"(rs1), "r"(rs2));
    return result;
}

/* Zbs: bext - single bit extract */
static uint64_t test_bext(uint64_t rs1, uint64_t rs2) {
    uint64_t result;
    __asm__ volatile("bext %0, %1, %2" : "=r"(result) : "r"(rs1), "r"(rs2));
    return result;
}

/* Zbs: bset - single bit set */
static uint64_t test_bset(uint64_t rs1, uint64_t rs2) {
    uint64_t result;
    __asm__ volatile("bset %0, %1, %2" : "=r"(result) : "r"(rs1), "r"(rs2));
    return result;
}

/* Zbc: clmul - carry-less multiply */
static uint64_t test_clmul(uint64_t rs1, uint64_t rs2) {
    uint64_t result;
    __asm__ volatile("clmul %0, %1, %2" : "=r"(result) : "r"(rs1), "r"(rs2));
    return result;
}

/* Zbb: cpop - count population (popcount) */
static uint64_t test_cpop(uint64_t x) {
    uint64_t result;
    __asm__ volatile("cpop %0, %1" : "=r"(result) : "r"(x));
    return result;
}

/* Zbb: orc.b - or-combine bytes */
static uint64_t test_orcb(uint64_t x) {
    uint64_t result;
    __asm__ volatile("orc.b %0, %1" : "=r"(result) : "r"(x));
    return result;
}

/* Zbb: rev8 - byte reverse */
static uint64_t test_rev8(uint64_t x) {
    uint64_t result;
    __asm__ volatile("rev8 %0, %1" : "=r"(result) : "r"(x));
    return result;
}

/* Zbb: andn, orn, xnor */
static uint64_t test_andn(uint64_t rs1, uint64_t rs2) {
    uint64_t result;
    __asm__ volatile("andn %0, %1, %2" : "=r"(result) : "r"(rs1), "r"(rs2));
    return result;
}

/* Zbb: max, min */
static uint64_t test_max(uint64_t rs1, uint64_t rs2) {
    uint64_t result;
    __asm__ volatile("max %0, %1, %2" : "=r"(result) : "r"(rs1), "r"(rs2));
    return result;
}

/* Zbb: rol, ror - rotate */
static uint64_t test_rol(uint64_t rs1, uint64_t rs2) {
    uint64_t result;
    __asm__ volatile("rol %0, %1, %2" : "=r"(result) : "r"(rs1), "r"(rs2));
    return result;
}

int main(void) {
    printf("=== Bitmanip Extension Test (Zba/Zbb/Zbc/Zbs) ===\n\n");

    /* Zbb tests */
    printf("[Zbb] Basic bit manipulation:\n");
    CHECK("clz(0x80)", test_clz(0x80), 56);
    CHECK("clz(1)", test_clz(1), 63);
    CHECK("cpop(0xFF)", test_cpop(0xFF), 8);
    CHECK("cpop(0xAAAA)", test_cpop(0xAAAA), 8);
    CHECK("rev8(0x0102030405060708)", test_rev8(0x0102030405060708UL), 0x0807060504030201UL);
    CHECK("orc.b(0x0100FF00)", test_orcb(0x0100FF00UL), 0xFF00FF00UL);
    CHECK("andn(0xFF, 0x0F)", test_andn(0xFF, 0x0F), 0xF0);
    CHECK("max(5, 10)", test_max(5, 10), 10);
    CHECK("rol(1, 3)", test_rol(1, 3), 8);

    /* Zba tests */
    printf("\n[Zba] Address generation:\n");
    CHECK("sh1add(3, 10)", test_sh1add(3, 10), 16);   /* 3<<1 + 10 = 16 */
    CHECK("sh2add(3, 10)", test_sh2add(3, 10), 22);   /* 3<<2 + 10 = 22 */
    CHECK("sh3add(3, 10)", test_sh3add(3, 10), 34);   /* 3<<3 + 10 = 34 */

    /* Zbs tests */
    printf("\n[Zbs] Single-bit operations:\n");
    CHECK("bext(0xFF, 4)", test_bext(0xFF, 4), 1);
    CHECK("bext(0xF0, 2)", test_bext(0xF0, 2), 0);
    CHECK("bset(0, 5)", test_bset(0, 5), 32);

    /* Zbc tests */
    printf("\n[Zbc] Carry-less multiply:\n");
    uint64_t clmul_result = test_clmul(0x5, 0x3);
    /* clmul(5,3) = clmul(101b, 011b) = 101 XOR 1010 = 1111 = 0xF */
    CHECK("clmul(5, 3)", clmul_result, 0xF);

    printf("\n=== Result: %d failures ===\n", failures);
    return failures ? 1 : 0;
}
