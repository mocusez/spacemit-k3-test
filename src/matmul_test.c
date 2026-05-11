/*
 * matmul_test.c - Matrix multiplication benchmark: scalar vs auto-vectorized
 *
 * Scalar build:  gcc -O2 -march=rv64gc -fno-tree-vectorize -o matmul_scalar matmul_test.c -lm
 * Vector build:  gcc -O2 -march=rv64gcv -ftree-vectorize -o matmul_vector matmul_test.c -lm
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <math.h>

#ifndef N
#define N 512
#endif

static float A[N][N], B[N][N], C[N][N];

static void init_matrix(float m[N][N], unsigned int seed) {
    srand(seed);
    for (int i = 0; i < N; i++)
        for (int j = 0; j < N; j++)
            m[i][j] = (float)(rand() % 100) / 10.0f;
}

static void matmul(const float A[N][N], const float B[N][N], float C[N][N]) {
    memset(C, 0, sizeof(float) * N * N);
    for (int i = 0; i < N; i++)
        for (int k = 0; k < N; k++)
            for (int j = 0; j < N; j++)
                C[i][j] += A[i][k] * B[k][j];
}

static double get_time_sec(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec * 1e-9;
}

int main(void) {
    printf("=== Matrix Multiplication Benchmark ===\n");
    printf("Matrix size: %dx%d (float)\n", N, N);

#ifdef __riscv_v
    printf("RVV: enabled (auto-vectorization)\n");
#else
    printf("RVV: disabled (scalar)\n");
#endif

    init_matrix(A, 1);
    init_matrix(B, 2);

    /* Warmup */
    matmul(A, B, C);

    /* Timed run */
    int repeats = 3;
    double best = 1e9;
    for (int r = 0; r < repeats; r++) {
        double t0 = get_time_sec();
        matmul(A, B, C);
        double t1 = get_time_sec();
        double elapsed = t1 - t0;
        if (elapsed < best) best = elapsed;
        printf("  Run %d: %.3f sec\n", r + 1, elapsed);
    }

    double flops = 2.0 * N * N * N;
    double gflops = flops / best / 1e9;
    printf("\nBest time: %.3f sec\n", best);
    printf("Performance: %.3f GFLOPS\n", gflops);

    /* Checksum for validation */
    double checksum = 0;
    for (int i = 0; i < N; i++)
        for (int j = 0; j < N; j++)
            checksum += C[i][j];
    printf("Checksum: %.2f\n", checksum);

    return 0;
}
