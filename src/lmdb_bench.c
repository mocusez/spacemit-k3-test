/*
 * lmdb_bench.c — LMDB (Lightning Memory-Mapped B-tree) benchmark
 *
 * LMDB is a memory-mapped embedded KV store: zero-copy reads, MVCC,
 * single-writer/multi-reader. Tests pure memory subsystem + B-tree
 * traversal efficiency (very different from RocksDB LSM).
 *
 * Compile: gcc -O2 -march=rv64gcb -o lmdb_bench lmdb_bench.c -llmdb
 * Requires: apt install liblmdb-dev
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <time.h>
#include <sys/stat.h>
#include <lmdb.h>

#define NUM_ENTRIES    2000000
#define VALUE_SIZE     100
#define BATCH_SIZE     10000      /* entries per write transaction */
#define DB_PATH        "/tmp/lmdb_bench"

static double get_time_sec(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec * 1e-9;
}

/* Simple 64-bit xorshift for key generation */
static uint64_t xorshift64(uint64_t *state) {
    uint64_t x = *state;
    x ^= x << 13; x ^= x >> 7; x ^= x << 17;
    return (*state = x);
}

static void check(int rc, const char *what) {
    if (rc != MDB_SUCCESS) {
        fprintf(stderr, "LMDB error in %s: %s\n", what, mdb_strerror(rc));
        exit(1);
    }
}

int main(void) {
    MDB_env *env;
    MDB_dbi dbi;
    MDB_txn *txn;
    MDB_val key, val;
    int rc;
    double t0, t1;

    printf("=== LMDB Benchmark ===\n");
    printf("Entries: %d, Value size: %d bytes\n\n", NUM_ENTRIES, VALUE_SIZE);

    /* Create DB directory */
    mkdir(DB_PATH, 0755);
    system("rm -f " DB_PATH "/data.mdb " DB_PATH "/lock.mdb");

    /* Open LMDB environment, map size = 4GB */
    check(mdb_env_create(&env), "env_create");
    check(mdb_env_set_mapsize(env, (size_t)4 * 1024 * 1024 * 1024), "set_mapsize");
    check(mdb_env_open(env, DB_PATH, 0, 0644), "env_open");

    char vbuf[VALUE_SIZE];
    memset(vbuf, 'x', VALUE_SIZE);
    val.mv_size = VALUE_SIZE;
    val.mv_data = vbuf;

    /* ---- 1. Sequential Write ---- */
    printf("[1] Sequential write (%d entries in batches of %d):\n",
           NUM_ENTRIES, BATCH_SIZE);
    t0 = get_time_sec();

    for (int batch = 0; batch < NUM_ENTRIES / BATCH_SIZE; batch++) {
        check(mdb_txn_begin(env, NULL, 0, &txn), "txn_begin");
        check(mdb_dbi_open(txn, NULL, 0, &dbi), "dbi_open");

        for (int i = 0; i < BATCH_SIZE; i++) {
            uint64_t k = (uint64_t)(batch * BATCH_SIZE + i);
            key.mv_size = sizeof(k);
            key.mv_data = &k;
            rc = mdb_put(txn, dbi, &key, &val, 0);
            if (rc != MDB_SUCCESS) { mdb_txn_abort(txn); check(rc, "put"); }
        }
        check(mdb_txn_commit(txn), "txn_commit");
    }

    t1 = get_time_sec();
    printf("  Time:  %.3f sec\n", t1 - t0);
    printf("  Ops/s: %.0f\n\n", NUM_ENTRIES / (t1 - t0));

    /* ---- 2. Sequential Read ---- */
    printf("[2] Sequential read (%d entries):\n", NUM_ENTRIES);
    check(mdb_txn_begin(env, NULL, MDB_RDONLY, &txn), "txn_begin_ro");
    check(mdb_dbi_open(txn, NULL, 0, &dbi), "dbi_open_ro");

    MDB_cursor *cursor;
    check(mdb_cursor_open(txn, dbi, &cursor), "cursor_open");

    t0 = get_time_sec();
    long count = 0;
    while ((rc = mdb_cursor_get(cursor, &key, &val, MDB_NEXT)) == MDB_SUCCESS)
        count++;
    t1 = get_time_sec();

    mdb_cursor_close(cursor);
    mdb_txn_abort(txn);
    printf("  Read %ld entries\n", count);
    printf("  Time:  %.3f sec\n", t1 - t0);
    printf("  Ops/s: %.0f\n\n", count / (t1 - t0));

    /* ---- 3. Random Read ---- */
    printf("[3] Random read (%d lookups):\n", NUM_ENTRIES);
    check(mdb_txn_begin(env, NULL, MDB_RDONLY, &txn), "txn_begin_ro2");
    check(mdb_dbi_open(txn, NULL, 0, &dbi), "dbi_open_ro2");

    uint64_t state = 0xdeadbeefcafe1234ULL;
    int found = 0;
    t0 = get_time_sec();

    for (int i = 0; i < NUM_ENTRIES; i++) {
        uint64_t k = xorshift64(&state) % NUM_ENTRIES;
        key.mv_size = sizeof(k);
        key.mv_data = &k;
        if (mdb_get(txn, dbi, &key, &val) == MDB_SUCCESS) found++;
    }

    t1 = get_time_sec();
    mdb_txn_abort(txn);
    printf("  Found %d / %d\n", found, NUM_ENTRIES);
    printf("  Time:  %.3f sec\n", t1 - t0);
    printf("  Ops/s: %.0f\n\n", NUM_ENTRIES / (t1 - t0));

    /* ---- 4. Random Write (unsorted, worst case for B-tree) ---- */
    /* Re-open fresh DB */
    mdb_env_close(env);
    system("rm -f " DB_PATH "/data.mdb " DB_PATH "/lock.mdb");
    check(mdb_env_create(&env), "env_create2");
    check(mdb_env_set_mapsize(env, (size_t)4 * 1024 * 1024 * 1024), "set_mapsize2");
    check(mdb_env_open(env, DB_PATH, 0, 0644), "env_open2");

    printf("[4] Random write (%d entries in batches of %d):\n",
           NUM_ENTRIES, BATCH_SIZE);
    state = 0xdeadbeefcafe1234ULL;
    t0 = get_time_sec();

    for (int batch = 0; batch < NUM_ENTRIES / BATCH_SIZE; batch++) {
        check(mdb_txn_begin(env, NULL, 0, &txn), "txn_begin3");
        check(mdb_dbi_open(txn, NULL, 0, &dbi), "dbi_open3");

        for (int i = 0; i < BATCH_SIZE; i++) {
            uint64_t k = xorshift64(&state);
            key.mv_size = sizeof(k);
            key.mv_data = &k;
            val.mv_size = VALUE_SIZE;
            val.mv_data = vbuf;
            rc = mdb_put(txn, dbi, &key, &val, 0);
            if (rc != MDB_SUCCESS) { mdb_txn_abort(txn); check(rc, "put2"); }
        }
        check(mdb_txn_commit(txn), "txn_commit3");
    }

    t1 = get_time_sec();
    printf("  Time:  %.3f sec\n", t1 - t0);
    printf("  Ops/s: %.0f\n\n", NUM_ENTRIES / (t1 - t0));

    mdb_env_close(env);
    system("rm -rf " DB_PATH);
    printf("=== LMDB Benchmark Complete ===\n");
    return 0;
}
