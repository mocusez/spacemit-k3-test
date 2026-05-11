#!/bin/bash
# Phase DB: Database Benchmark Tests
# Covers: SQLite speedtest1, sysbench OLTP, pgbench, redis-benchmark
# Run on the K3 device via SSH
set -euo pipefail

RESULT_DIR="$(dirname "$0")/../results/phase_db"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/phase_db_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }
record_temp() { echo "Temperature: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null || echo 'N/A')" | tee -a "$LOG"; }
drop_caches() { sync && echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true; }

log "=== Phase DB: Database Benchmarks ==="
log "Host: $(hostname), Date: $(date)"
record_temp

# --- 1. SQLite speedtest1 ---
log ""
log "=============================="
log "--- 1. SQLite speedtest1 ---"
log "=============================="
log "Tests pure SQLite I/O + SQL execution, entirely in userspace (no server)."

SQLITE_SPEEDTEST=""
# Try to find or build sqlite speedtest1
if command -v sqlite3 &>/dev/null; then
    SQLITE_VER=$(sqlite3 --version 2>&1 | head -1)
    log "SQLite version: $SQLITE_VER"
fi

# Download and build speedtest1 if needed
SQLITE_BUILD="/tmp/sqlite_speedtest"
if [ ! -f "$SQLITE_BUILD/speedtest1" ]; then
    mkdir -p "$SQLITE_BUILD"
    if [ -f /usr/share/doc/sqlite3/speedtest1.c ] || \
       [ -f /usr/share/sqlite3/speedtest1.c ]; then
        SRC=$(find /usr/share -name "speedtest1.c" 2>/dev/null | head -1)
        log "Found speedtest1.c at $SRC, building..."
        gcc -O2 -o "$SQLITE_BUILD/speedtest1" "$SRC" -lsqlite3
    else
        log "Downloading SQLite speedtest1.c..."
        curl -sL "https://www.sqlite.org/src/raw/test/speedtest1.c" \
            -o "$SQLITE_BUILD/speedtest1.c" 2>/dev/null || \
        wget -q "https://www.sqlite.org/src/raw/test/speedtest1.c" \
            -O "$SQLITE_BUILD/speedtest1.c" 2>/dev/null || true

        if [ -f "$SQLITE_BUILD/speedtest1.c" ]; then
            gcc -O2 -o "$SQLITE_BUILD/speedtest1" \
                "$SQLITE_BUILD/speedtest1.c" -lsqlite3
        fi
    fi
fi

if [ -f "$SQLITE_BUILD/speedtest1" ]; then
    SQLITE_DB="/tmp/sqlite_bench_$$.db"

    log ""
    log "[X100] SQLite speedtest1 (in-memory):"
    drop_caches
    "$SQLITE_BUILD/speedtest1" --size 100 --journal wal \
        --stats "$SQLITE_DB" 2>&1 | tee -a "$LOG"
    rm -f "$SQLITE_DB"

    log ""
    log "[X100] SQLite speedtest1 (on-disk):"
    drop_caches
    "$SQLITE_BUILD/speedtest1" --size 100 --journal wal \
        --nosync --stats /tmp/sqlite_disk_bench_$$.db 2>&1 | tee -a "$LOG"
    rm -f /tmp/sqlite_disk_bench_$$.db

    if command -v ai &>/dev/null; then
        log ""
        log "[A100] SQLite speedtest1 (in-memory):"
        drop_caches
        ai "$SQLITE_BUILD/speedtest1" --size 100 --journal wal \
            --stats "$SQLITE_DB" 2>&1 | tee -a "$LOG"
        rm -f "$SQLITE_DB"
    fi
else
    log "WARNING: Could not build SQLite speedtest1"
    log "  Manual: apt install sqlite3 && gcc -O2 speedtest1.c -lsqlite3 -o speedtest1"
fi

# --- 2. Sysbench OLTP (SQLite / MySQL / PostgreSQL) ---
log ""
log "===================================="
log "--- 2. Sysbench OLTP Benchmarks ---"
log "===================================="

if command -v sysbench &>/dev/null; then
    SYSBENCH_VER=$(sysbench --version 2>&1 | head -1)
    log "Sysbench version: $SYSBENCH_VER"

    # 2a. Sysbench fileio (raw I/O, useful DB comparison baseline)
    log ""
    log "--- 2a. Sysbench fileio (DB-like random I/O) ---"
    FILEIO_DIR="/tmp/sysbench_fileio_$$"
    mkdir -p "$FILEIO_DIR"
    cd "$FILEIO_DIR"

    log "Preparing fileio test files (512MB total)..."
    sysbench fileio --file-total-size=512M \
        --file-test-mode=rndrw prepare 2>&1 | tail -3 | tee -a "$LOG"

    log "[X100] sysbench fileio rndrd:"
    drop_caches
    sysbench fileio --file-total-size=512M \
        --file-test-mode=rndrd \
        --file-block-size=16384 \
        --threads=4 --time=30 run 2>&1 | tee -a "$LOG"

    log ""
    log "[X100] sysbench fileio rndwr:"
    drop_caches
    sysbench fileio --file-total-size=512M \
        --file-test-mode=rndwr \
        --file-block-size=16384 \
        --threads=4 --time=30 run 2>&1 | tee -a "$LOG"

    sysbench fileio --file-total-size=512M cleanup 2>&1 | tail -1 | tee -a "$LOG"
    cd - >/dev/null
    rm -rf "$FILEIO_DIR"

    # 2b. Sysbench MySQL OLTP (if MySQL/MariaDB available)
    if command -v mysql &>/dev/null && mysqladmin ping -u root --silent &>/dev/null; then
        log ""
        log "--- 2b. Sysbench MySQL OLTP ---"
        log "MySQL version: $(mysql --version 2>&1 | head -1)"

        SBTEST_USER="sbtest"
        SBTEST_PASS="sbtest123"
        SBTEST_DB="sbtest"

        mysql -u root -e "CREATE DATABASE IF NOT EXISTS $SBTEST_DB;" 2>/dev/null || true
        mysql -u root -e "CREATE USER IF NOT EXISTS '$SBTEST_USER'@'localhost' \
            IDENTIFIED BY '$SBTEST_PASS';" 2>/dev/null || true
        mysql -u root -e "GRANT ALL ON $SBTEST_DB.* TO '$SBTEST_USER'@'localhost';" 2>/dev/null || true

        log "Preparing sysbench OLTP data (10 tables, 100k rows each)..."
        sysbench oltp_read_write \
            --db-driver=mysql \
            --mysql-user=$SBTEST_USER --mysql-password=$SBTEST_PASS \
            --mysql-db=$SBTEST_DB \
            --tables=10 --table-size=100000 \
            prepare 2>&1 | tail -5 | tee -a "$LOG"

        for test in oltp_read_only oltp_write_only oltp_read_write; do
            for threads in 1 4 8; do
                log ""
                log "[X100] sysbench $test --threads=$threads:"
                drop_caches
                sysbench $test \
                    --db-driver=mysql \
                    --mysql-user=$SBTEST_USER --mysql-password=$SBTEST_PASS \
                    --mysql-db=$SBTEST_DB \
                    --tables=10 --table-size=100000 \
                    --threads=$threads --time=60 run 2>&1 | tee -a "$LOG"
            done
        done

        sysbench oltp_read_write \
            --db-driver=mysql \
            --mysql-user=$SBTEST_USER --mysql-password=$SBTEST_PASS \
            --mysql-db=$SBTEST_DB \
            cleanup 2>&1 | tail -1 | tee -a "$LOG"

    else
        log "INFO: MySQL/MariaDB not available or not running, skipping OLTP MySQL test"
        log "  Install: apt install mariadb-server && systemctl start mariadb"
    fi

    # 2c. Sysbench PostgreSQL OLTP
    if command -v psql &>/dev/null && pg_isready -q 2>/dev/null; then
        log ""
        log "--- 2c. Sysbench PostgreSQL OLTP ---"
        log "PostgreSQL version: $(psql --version 2>&1 | head -1)"

        PGTEST_DB="sbtest_pg"
        createdb "$PGTEST_DB" 2>/dev/null || true

        log "Preparing sysbench PostgreSQL OLTP data..."
        sysbench oltp_read_write \
            --db-driver=pgsql \
            --pgsql-db=$PGTEST_DB \
            --tables=10 --table-size=100000 \
            prepare 2>&1 | tail -5 | tee -a "$LOG"

        for threads in 1 4 8; do
            log ""
            log "[X100] sysbench oltp_read_write PostgreSQL --threads=$threads:"
            drop_caches
            sysbench oltp_read_write \
                --db-driver=pgsql \
                --pgsql-db=$PGTEST_DB \
                --tables=10 --table-size=100000 \
                --threads=$threads --time=60 run 2>&1 | tee -a "$LOG"
        done

        sysbench oltp_read_write \
            --db-driver=pgsql \
            --pgsql-db=$PGTEST_DB \
            cleanup 2>&1 | tail -1 | tee -a "$LOG"
        dropdb "$PGTEST_DB" 2>/dev/null || true
    else
        log "INFO: PostgreSQL not available or not running, skipping"
        log "  Install: apt install postgresql && systemctl start postgresql"
    fi
else
    log "WARNING: sysbench not found. Install: apt install sysbench"
fi

# --- 3. pgbench (PostgreSQL built-in TPC-B) ---
log ""
log "====================================="
log "--- 3. pgbench (PostgreSQL TPC-B) ---"
log "====================================="

if command -v pgbench &>/dev/null && pg_isready -q 2>/dev/null; then
    log "pgbench version: $(pgbench --version 2>&1 | head -1)"

    PGBENCH_DB="pgbench_k3"
    createdb "$PGBENCH_DB" 2>/dev/null || true

    log "Initializing pgbench (scale=50, ~7.2M rows)..."
    pgbench -i -s 50 "$PGBENCH_DB" 2>&1 | tee -a "$LOG"

    for threads in 1 4 8; do
        log ""
        log "[X100] pgbench read-write --jobs=$threads --time=60:"
        drop_caches
        pgbench -j $threads -c $threads -T 60 \
            --progress=10 "$PGBENCH_DB" 2>&1 | tee -a "$LOG"

        log ""
        log "[X100] pgbench read-only --jobs=$threads --time=60:"
        drop_caches
        pgbench -j $threads -c $threads -T 60 -S \
            --progress=10 "$PGBENCH_DB" 2>&1 | tee -a "$LOG"
    done

    dropdb "$PGBENCH_DB" 2>/dev/null || true
else
    log "INFO: pgbench/PostgreSQL not available"
    log "  Install: apt install postgresql-client"
fi

# --- 4. Redis benchmark ---
log ""
log "=============================="
log "--- 4. Redis Benchmark ---"
log "=============================="

if command -v redis-benchmark &>/dev/null; then
    # Start Redis server if not running
    REDIS_STARTED=0
    if ! redis-cli ping &>/dev/null 2>&1; then
        log "Starting Redis server..."
        redis-server --daemonize yes --save "" --appendonly no \
            --loglevel warning 2>&1
        sleep 2
        REDIS_STARTED=1
    fi

    log "Redis version: $(redis-server --version 2>&1 | head -1)"

    log ""
    log "[X100] redis-benchmark: SET/GET/INCR/LPUSH/LPOP (single thread):"
    redis-benchmark -n 500000 -d 256 -t get,set,incr,lpush,lpop,sadd \
        -q 2>&1 | tee -a "$LOG"

    log ""
    log "[X100] redis-benchmark: pipelined (--pipe-mode disabled, -P 16):"
    redis-benchmark -n 500000 -d 256 -t get,set -P 16 \
        -q 2>&1 | tee -a "$LOG"

    log ""
    log "[X100] redis-benchmark: multi-threaded (--threads 4):"
    redis-benchmark -n 1000000 -d 256 --threads 4 \
        -t get,set -q 2>&1 | tee -a "$LOG"

    if [ $REDIS_STARTED -eq 1 ]; then
        redis-cli shutdown nosave 2>/dev/null || true
    fi

    if command -v ai &>/dev/null; then
        log ""
        log "--- Redis on A100 cores ---"
        # Start a separate Redis on different port for A100 test
        redis-server --daemonize yes --save "" --appendonly no \
            --loglevel warning --port 6380 2>&1
        sleep 2

        log "[A100] redis-benchmark SET/GET (single thread):"
        ai redis-benchmark -p 6380 -n 500000 -d 256 \
            -t get,set -q 2>&1 | tee -a "$LOG"

        redis-cli -p 6380 shutdown nosave 2>/dev/null || true
    fi
else
    log "INFO: redis-benchmark not found. Install: apt install redis-tools redis-server"
fi

record_temp
log ""
log "=== Phase DB Complete ==="
log "Results saved to: $RESULT_DIR"
