/*
 * test_zicond.c - Verify Zicond (conditional zero) extension
 * Compile: gcc -O2 -march=rv64gcb_zicond -o test_zicond test_zicond.c
 *
 * Tests czero.eqz and czero.nez instructions
 */
#include <stdio.h>
#include <stdint.h>

static int failures = 0;

#define CHECK(name, got, expected) do { \
    if ((got) == (expected)) { \
        printf("  PASS: %-30s = 0x%lx\n", name, (unsigned long)(got)); \
    } else { \
        printf("  FAIL: %-30s = 0x%lx (expected 0x%lx)\n", name, \
               (unsigned long)(got), (unsigned long)(expected)); \
        failures++; \
    } \
} while(0)

/*
 * czero.eqz rd, rs1, rs2
 * rd = (rs2 == 0) ? 0 : rs1
 */
static uint64_t test_czero_eqz(uint64_t rs1, uint64_t rs2) {
    uint64_t result;
    __asm__ volatile("czero.eqz %0, %1, %2" : "=r"(result) : "r"(rs1), "r"(rs2));
    return result;
}

/*
 * czero.nez rd, rs1, rs2
 * rd = (rs2 != 0) ? 0 : rs1
 */
static uint64_t test_czero_nez(uint64_t rs1, uint64_t rs2) {
    uint64_t result;
    __asm__ volatile("czero.nez %0, %1, %2" : "=r"(result) : "r"(rs1), "r"(rs2));
    return result;
}

int main(void) {
    printf("=== Zicond Conditional Zero Extension Test ===\n\n");

    /* czero.eqz: result = (cond == 0) ? 0 : value */
    printf("[czero.eqz] - zero output when condition is zero:\n");
    CHECK("czero.eqz(42, 0)", test_czero_eqz(42, 0), 0);
    CHECK("czero.eqz(42, 1)", test_czero_eqz(42, 1), 42);
    CHECK("czero.eqz(42, 99)", test_czero_eqz(42, 99), 42);
    CHECK("czero.eqz(0xDEAD, 0)", test_czero_eqz(0xDEAD, 0), 0);
    CHECK("czero.eqz(0xDEAD, 1)", test_czero_eqz(0xDEAD, 1), 0xDEAD);

    /* czero.nez: result = (cond != 0) ? 0 : value */
    printf("\n[czero.nez] - zero output when condition is nonzero:\n");
    CHECK("czero.nez(42, 0)", test_czero_nez(42, 0), 42);
    CHECK("czero.nez(42, 1)", test_czero_nez(42, 1), 0);
    CHECK("czero.nez(42, 99)", test_czero_nez(42, 99), 0);
    CHECK("czero.nez(0xBEEF, 0)", test_czero_nez(0xBEEF, 0), 0xBEEF);
    CHECK("czero.nez(0xBEEF, 1)", test_czero_nez(0xBEEF, 1), 0);

    /* Branchless conditional select: (cond) ? a : b
     * = czero.eqz(a, cond) | czero.nez(b, cond) */
    printf("\n[Conditional select] branchless cond ? a : b:\n");
    uint64_t a_val = 100, b_val = 200;
    for (int cond = 0; cond <= 1; cond++) {
        uint64_t result = test_czero_eqz(a_val, cond) | test_czero_nez(b_val, cond);
        uint64_t expected = cond ? a_val : b_val;
        char desc[64];
        snprintf(desc, sizeof(desc), "select(cond=%d, a=100, b=200)", cond);
        CHECK(desc, result, expected);
    }

    printf("\n=== Result: %d failures ===\n", failures);
    return failures ? 1 : 0;
}
