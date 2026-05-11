#!/bin/bash
# Quick test all - runs in parallel

RESULT_DIR=~/test-k3/results/phase7_quick
mkdir -p $RESULT_DIR

# Test 1: Database
echo "=== Quick Database Test ===" > $RESULT_DIR/db_quick.log
date >> $RESULT_DIR/db_quick.log
redis-benchmark -t set,get -n 100000 -P 16 -q >> $RESULT_DIR/db_quick.log 2>&1
echo "Redis done" >> $RESULT_DIR/db_quick.log

# Test 2: Compile
echo "=== Quick Compile Test ===" > $RESULT_DIR/compile_quick.log
date >> $RESULT_DIR/compile_quick.log
cd /tmp
echo 'int main(){return 0;}' > test.c
for opt in O0 O1 O2 O3; do
  echo -n "gcc -$opt: " >> $RESULT_DIR/compile_quick.log
  (time gcc -$opt -o test_$opt test.c) 2>&1 | grep real >> $RESULT_DIR/compile_quick.log
done
echo "Compile done" >> $RESULT_DIR/compile_quick.log

# Test 3: Python
echo "=== Quick Python Test ===" > $RESULT_DIR/python_quick.log
date >> $RESULT_DIR/python_quick.log
python3 -c "
import numpy as np
import time
print('NumPy:', np.__version__)
start = time.time()
a = np.random.randn(2000, 2000)
b = np.dot(a, a.T)
print('Matrix 2000x2000:', f'{time.time()-start:.3f}s')
" >> $RESULT_DIR/python_quick.log 2>&1
echo "Python done" >> $RESULT_DIR/python_quick.log

# Test 4: Network
echo "=== Quick Network Test ===" > $RESULT_DIR/network_quick.log
date >> $RESULT_DIR/network_quick.log
echo "Loopback test..." >> $RESULT_DIR/network_quick.log
iperf3 -c 127.0.0.1 -t 30 2>&1 | tail -5 >> $RESULT_DIR/network_quick.log
echo "Network done" >> $RESULT_DIR/network_quick.log

# Test 5: Filesystem
echo "=== Quick Filesystem Test ===" > $RESULT_DIR/fs_quick.log
date >> $RESULT_DIR/fs_quick.log
dd if=/dev/zero of=/tmp/test_1g bs=1M count=1024 2>&1 | tail -3 >> $RESULT_DIR/fs_quick.log
rm -f /tmp/test_1g
echo "Filesystem done" >> $RESULT_DIR/fs_quick.log

echo "All quick tests completed!"
