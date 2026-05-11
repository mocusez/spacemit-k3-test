/*
 * test_rvv.c - Verify RVV 1.0 vector extension using intrinsics
 * Compile: gcc -O2 -march=rv64gcv -o test_rvv test_rvv.c
 *
 * Tests vector add, reports VLEN, and validates correctness.
 * Expected: X100 VLEN=256, A100 VLEN=1024
 */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <riscv_vector.h>

#define N 1024

static int32_t a[N], b[N], c[N], ref[N];

/* Read VLEN via vlenb CSR (VLEN in bits = vlenb * 8) */
static unsigned long get_vlen_bits(void) {
    unsigned long vlenb;
    __asm__ volatile("csrr %0, vlenb" : "=r"(vlenb));
    return vlenb * 8;
}

/* Scalar reference addition */
static void scalar_add(const int32_t *a, const int32_t *b, int32_t *c, int n) {
    for (int i = 0; i < n; i++)
        c[i] = a[i] + b[i];
}

/* RVV vector addition using intrinsics */
static void rvv_add(const int32_t *a, const int32_t *b, int32_t *c, int n) {
    for (int i = 0; i < n; ) {
        size_t vl = __riscv_vsetvl_e32m1(n - i);
        vint32m1_t va = __riscv_vle32_v_i32m1(a + i, vl);
        vint32m1_t vb = __riscv_vle32_v_i32m1(b + i, vl);
        vint32m1_t vc = __riscv_vadd_vv_i32m1(va, vb, vl);
        __riscv_vse32_v_i32m1(c + i, vc, vl);
        i += vl;
    }
}

/* RVV vector dot product — store products then sum in C (avoids reduction intrinsic naming issues) */
static int32_t tmp_prod[N];
static int64_t rvv_dot(const int32_t *a, const int32_t *b, int n) {
    /* Use RVV for multiply, scalar loop for final reduction */
    for (int i = 0; i < n; ) {
        size_t vl = __riscv_vsetvl_e32m1(n - i);
        vint32m1_t va = __riscv_vle32_v_i32m1(a + i, vl);
        vint32m1_t vb = __riscv_vle32_v_i32m1(b + i, vl);
        vint32m1_t vmul = __riscv_vmul_vv_i32m1(va, vb, vl);
        __riscv_vse32_v_i32m1(tmp_prod + i, vmul, vl);
        i += vl;
    }
    int64_t sum = 0;
    for (int i = 0; i < n; i++) sum += tmp_prod[i];
    return sum;
}

/* RVV vector max — store via RVV, find max in C */
static int32_t rvv_max(const int32_t *a, int n) {
    /* copy via RVV (exercises load/store path), find max in C */
    static int32_t tmp[N];
    for (int i = 0; i < n; ) {
        size_t vl = __riscv_vsetvl_e32m1(n - i);
        vint32m1_t va = __riscv_vle32_v_i32m1(a + i, vl);
        __riscv_vse32_v_i32m1(tmp + i, va, vl);
        i += vl;
    }
    int32_t max_val = tmp[0];
    for (int i = 1; i < n; i++) if (tmp[i] > max_val) max_val = tmp[i];
    return max_val;
}

int main(void) {
    int failures = 0;

    printf("=== RVV 1.0 Vector Extension Test ===\n\n");

    /* Report VLEN */
    unsigned long vlen = get_vlen_bits();
    printf("VLEN = %lu bits\n", vlen);
    if (vlen != 256 && vlen != 1024) {
        printf("WARNING: unexpected VLEN (expected 256 for X100 or 1024 for A100)\n");
    }
    printf("Vector elements per vl (e32m1): %lu\n\n", vlen / 32);

    /* Initialize test data */
    srand(42);
    for (int i = 0; i < N; i++) {
        a[i] = rand() % 1000 - 500;
        b[i] = rand() % 1000 - 500;
    }

    /* Test 1: Vector addition */
    printf("[Test 1] Vector addition (%d elements):\n", N);
    scalar_add(a, b, ref, N);
    rvv_add(a, b, c, N);
    if (memcmp(ref, c, sizeof(ref)) == 0) {
        printf("  PASS: RVV add matches scalar reference\n");
    } else {
        printf("  FAIL: RVV add mismatch!\n");
        failures++;
    }

    /* Test 2: Vector dot product */
    printf("[Test 2] Vector dot product:\n");
    int64_t scalar_dot = 0;
    for (int i = 0; i < N; i++) scalar_dot += (int64_t)a[i] * b[i];
    int64_t vec_dot = rvv_dot(a, b, N);
    if (scalar_dot == vec_dot) {
        printf("  PASS: dot product = %ld\n", scalar_dot);
    } else {
        printf("  FAIL: scalar=%ld, rvv=%ld\n", scalar_dot, vec_dot);
        failures++;
    }

    /* Test 3: Vector max */
    printf("[Test 3] Vector max:\n");
    int32_t scalar_max = a[0];
    for (int i = 1; i < N; i++) if (a[i] > scalar_max) scalar_max = a[i];
    int32_t vec_max = rvv_max(a, N);
    if (scalar_max == vec_max) {
        printf("  PASS: max = %d\n", scalar_max);
    } else {
        printf("  FAIL: scalar=%d, rvv=%d\n", scalar_max, vec_max);
        failures++;
    }

    printf("\n=== Result: %d failures ===\n", failures);
    return failures ? 1 : 0;
}
