/*
 * test_blas.c - OpenBLAS SGEMM benchmark
 * Compile: gcc -O2 -o test_blas test_blas.c -lopenblas -lm
 *
 * Measures SGEMM performance on 1024x1024 matrices.
 * Requires: apt install libopenblas-dev
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <cblas.h>

#ifndef N
#define N 1024
#endif

static float *alloc_matrix(int n) {
    float *m = (float *)malloc(sizeof(float) * n * n);
    if (!m) {
        fprintf(stderr, "Failed to allocate %dx%d matrix\n", n, n);
        exit(1);
    }
    return m;
}

static void init_matrix(float *m, int n, unsigned int seed) {
    srand(seed);
    for (int i = 0; i < n * n; i++)
        m[i] = (float)(rand() % 100) / 10.0f;
}

static double get_time_sec(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec * 1e-9;
}

int main(void) {
    printf("=== OpenBLAS SGEMM Benchmark ===\n");
    printf("Matrix size: %dx%d (float)\n", N, N);

    /* Print OpenBLAS config */
    printf("OpenBLAS config: %s\n", openblas_get_config());
    printf("OpenBLAS threads: %d\n", openblas_get_num_threads());

    float *A = alloc_matrix(N);
    float *B = alloc_matrix(N);
    float *C = alloc_matrix(N);

    init_matrix(A, N, 1);
    init_matrix(B, N, 2);
    memset(C, 0, sizeof(float) * N * N);

    /* Warmup */
    cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans,
                N, N, N, 1.0f, A, N, B, N, 0.0f, C, N);

    /* Timed runs */
    int repeats = 5;
    double best = 1e9;
    for (int r = 0; r < repeats; r++) {
        memset(C, 0, sizeof(float) * N * N);
        double t0 = get_time_sec();
        cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans,
                    N, N, N, 1.0f, A, N, B, N, 0.0f, C, N);
        double t1 = get_time_sec();
        double elapsed = t1 - t0;
        if (elapsed < best) best = elapsed;
        printf("  Run %d: %.3f sec\n", r + 1, elapsed);
    }

    double flops = 2.0 * N * N * N;
    double gflops = flops / best / 1e9;
    printf("\nBest time:   %.3f sec\n", best);
    printf("Performance: %.3f GFLOPS\n", gflops);

    free(A);
    free(B);
    free(C);
    return 0;
}
