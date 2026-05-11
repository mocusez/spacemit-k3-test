#!/bin/bash
# Round 7: Filesystem Integrity & Performance Test (4 hours)
# Tests filesystem under various workloads

RESULT_DIR="$(dirname "$0")/../results/phase7_filesystem"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/fs_stress_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

log "=== Round 7: Filesystem Integrity & Performance Test ==="
log "Date: $(date)"
log "Duration: 4 hours"
log ""

TESTDIR=/tmp/fs_test_$$
mkdir -p $TESTDIR
cd $TESTDIR

# Test 1: Large file creation/deletion cycle
log "=== Test 1: Large File Cycle (4 hours) ==="
log "Creating and deleting 1GB files continuously..."

START=$(date +%s)
CYCLES=0

while [ $(date +%s) -lt $((START + 14400)) ]; do
    # Create 1GB file
    dd if=/dev/urandom of=$TESTDIR/largefile bs=1M count=1024 2>/dev/null
    
    # Verify checksum
    MD1=$(md5sum $TESTDIR/largefile | awk '{print $1}')
    
    # Copy
    cp $TESTDIR/largefile $TESTDIR/largefile_copy
    
    # Verify copy
    MD2=$(md5sum $TESTDIR/largefile_copy | awk '{print $1}')
    
    if [ "$MD1" != "$MD2" ]; then
        log "ERROR: Data corruption detected!"
        break
    fi
    
    # Delete
    rm $TESTDIR/largefile $TESTDIR/largefile_copy
    
    CYCLES=$((CYCLES + 1))
    
    if [ $CYCLES -eq 1 ] || [ $((CYCLES % 10)) -eq 0 ]; then
        ELAPSED=$(($(date +%s) - START))
        log "Cycles completed: $CYCLES, Elapsed: ${ELAPSED}s"
    fi
done &
CYCLE_PID=$!

# Test 2: Many small files
log ""
log "=== Test 2: Many Small Files Stress ==="
log "Creating 100000 small files..."

mkdir -p $TESTDIR/smallfiles
cd $TESTDIR/smallfiles

START2=$(date +%s)
for i in $(seq 1 100000); do
    echo "test data $i" > "file_$i.txt"
    
    if [ $i -eq 10000 ] || [ $i -eq 50000 ] || [ $i -eq 100000 ]; then
        log "Created $i files"
    fi
done

# Read all files
log "Reading all files..."
for i in $(seq 1 100000); do
    cat "file_$i.txt" > /dev/null
done

# Delete all
log "Deleting all files..."
rm -f file_*.txt

# Test 3: Directory tree stress
log ""
log "=== Test 3: Deep Directory Tree ==="

mkdir -p $TESTDIR/deep
CURRENT=$TESTDIR/deep

# Create deep tree
for i in $(seq 1 1000); do
    mkdir -p $CURRENT/level_$i
    echo "data" > $CURRENT/level_$i/file.txt
    CURRENT=$CURRENT/level_$i
    
    if [ $i -eq 100 ] || [ $i -eq 500 ] || [ $i -eq 1000 ]; then
        log "Created $i levels"
    fi
done

# Traverse and read
log "Traversing deep tree..."
find $TESTDIR/deep -type f -exec cat {} \; > /dev/null

# Clean up
rm -rf $TESTDIR/deep

# Test 4: Concurrent access simulation
log ""
log "=== Test 4: Concurrent File Access ==="

mkdir -p $TESTDIR/concurrent

# Start multiple writers
for i in 1 2 3 4; do
    (
        for j in $(seq 1 1000); do
            echo "Writer $i, Iteration $j, Time $(date +%s)" >> $TESTDIR/concurrent/shared_$i.log
            sleep 0.1
        done
    ) &
done

# Start readers
for i in 1 2; do
    (
        for j in $(seq 1 500); do
            for f in $TESTDIR/concurrent/shared_*.log; do
                if [ -f "$f" ]; then
                    wc -l "$f" > /dev/null 2>&1
                fi
            done
            sleep 0.5
        done
    ) &
done

# Wait for all
wait

# Verify no corruption
TOTAL_LINES=$(wc -l $TESTDIR/concurrent/shared_*.log 2>/dev/null | tail -1 | awk '{print $1}')
log "Total lines written: $TOTAL_LINES"

# Clean up
rm -rf $TESTDIR/concurrent

# Test 5: Filesystem benchmark with Bonnie++
log ""
log "=== Test 5: Bonnie++ Filesystem Benchmark ==="

if command -v bonnie++ &>/dev/null; then
    bonnie++ -d $TESTDIR -u root -r 16384 -s 32768 -n 16 -f -b 2>&1 | tee -a "$LOG"
else
    log "Bonnie++ not installed, skipping"
fi

# Wait for large file cycle
wait $CYCLE_PID 2>/dev/null

# Final cleanup
cd /
rm -rf $TESTDIR

log ""
log "=== Filesystem Test Complete ==="
log "Results: $LOG"
