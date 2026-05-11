#!/bin/bash
# Round 7: Database Deep Performance Test (4 hours)
# Tests PostgreSQL and Redis under sustained load

RESULT_DIR="$(dirname "$0")/../results/phase7_database"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/db_deep_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

log "=== Round 7: Database Deep Performance Test ==="
log "Date: $(date)"
log "Duration: 4 hours"
log ""

# Test 1: PostgreSQL pgbench 4-hour sustained test
log "=== Test 1: PostgreSQL 4-Hour Sustained Test ==="
log "Initializing pgbench with scale=100..."
sudo -u postgres pgbench -i -s 100 2>&1 | tee -a "$LOG"

log "Starting 4-hour read-write test..."
sudo -u postgres pgbench -c 10 -j 4 -T 14400 --progress=300 2>&1 | tee -a "$LOG" &
PG_PID=$!

# Test 2: Redis long-duration benchmark
log ""
log "=== Test 2: Redis 4-Hour Benchmark ==="
log "Starting redis-benchmark with pipelining..."
redis-benchmark -t set,get,lpush -n 10000000 -P 16 -q 2>&1 | tee -a "$LOG" &
REDIS_PID=$!

# Test 3: SQLite stress test
log ""
log "=== Test 3: SQLite Stress Test ==="
log "Running 4-hour SQLite stress..."
(
    cd /tmp
    cat > sqlite_stress.c << 'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <sqlite3.h>
#include <time.h>

int main() {
    sqlite3 *db;
    char *err = 0;
    int rc;
    int count = 0;
    time_t start = time(NULL);
    
    rc = sqlite3_open("/tmp/stress.db", &db);
    if (rc) return 1;
    
    sqlite3_exec(db, "CREATE TABLE IF NOT EXISTS test (id INTEGER PRIMARY KEY, data TEXT, ts INTEGER);", 0, 0, &err);
    
    while (time(NULL) - start < 14400) {  // 4 hours
        char sql[256];
        snprintf(sql, sizeof(sql), "INSERT INTO test (data, ts) VALUES ('test_data_%d', %ld);", count, time(NULL));
        sqlite3_exec(db, sql, 0, 0, &err);
        
        if (count % 1000 == 0) {
            sqlite3_exec(db, "SELECT COUNT(*) FROM test;", 0, 0, &err);
        }
        
        count++;
        if (count % 10000 == 0) {
            printf("SQLite: %d ops completed\n", count);
        }
    }
    
    sqlite3_close(db);
    printf("SQLite stress complete: %d ops\n", count);
    return 0;
}
EOF
    gcc -o sqlite_stress sqlite_stress.c -lsqlite3 2>/dev/null && ./sqlite_stress
) 2>&1 | tee -a "$LOG" &
SQLITE_PID=$!

log "All database tests running:"
log "  PostgreSQL PID: $PG_PID"
log "  Redis PID: $REDIS_PID"
log "  SQLite PID: $SQLITE_PID"

# Wait for all tests
wait $PG_PID
wait $REDIS_PID
wait $SQLITE_PID

log ""
log "=== Database Deep Test Complete ==="
log "Results: $LOG"
