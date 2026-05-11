#!/bin/bash
# Round 3 Section 6.2/15: A100 多线程架构分析 (perf stat + SGEMM 扩展性)

OUTDIR="/root/k3_results/phase_a100_analysis"
mkdir -p "$OUTDIR"
LOG="$OUTDIR/a100_perf_analysis.txt"

echo "=== K3 A100 微架构分析 ===" | tee "$LOG"
echo "日期: $(date)" | tee -a "$LOG"
echo "" | tee -a "$LOG"

# --- SGEMM Python 脚本 ---
cat > /tmp/sgemm_perf.py << 'EOF'
import numpy as np
import os
import time

threads = int(os.environ.get('OMP_NUM_THREADS', '1'))
np.show_config() if os.environ.get('SHOW_CONFIG') else None

# 使用较大矩阵确保内存带宽成为瓶颈
SIZE = int(os.environ.get('SGEMM_SIZE', '1024'))
DTYPE = np.float32  # SGEMM
REPS = int(os.environ.get('SGEMM_REPS', '10'))

print(f"SGEMM {SIZE}x{SIZE} float32, {REPS} reps, threads={threads}")
A = np.random.randn(SIZE, SIZE).astype(DTYPE)
B = np.random.randn(SIZE, SIZE).astype(DTYPE)

# warmup
for _ in range(3):
    np.dot(A, B)

# measure
t = time.perf_counter()
for _ in range(REPS):
    C = np.dot(A, B)
elapsed = time.perf_counter() - t

gflops = 2.0 * SIZE**3 * REPS / elapsed / 1e9
print(f"Result: Threads={threads}, GFLOPS={gflops:.3f}, Time={elapsed:.3f}s")
EOF

# --- perf 事件检查 ---
echo "--- perf 可用事件检查 ---" | tee -a "$LOG"
perf list 2>&1 | grep -E "cache-misses|LLC|branch-miss|instructions|cycles" | head -10 | tee -a "$LOG"

echo "" | tee -a "$LOG"

# --- SGEMM 扩展性：X100 ---
echo "=== X100 SGEMM 扩展性分析 ===" | tee -a "$LOG"
echo "" | tee -a "$LOG"

for t in 1 2 4 8; do
    echo "--- X100 ${t}T (cpu0-$((t-1))) ---" | tee -a "$LOG"
    OPENBLAS_NUM_THREADS=$t OMP_NUM_THREADS=$t \
        taskset -c "0-$((t-1))" python3 /tmp/sgemm_perf.py 2>&1 | tee -a "$LOG"
    echo "" | tee -a "$LOG"
done

echo "" | tee -a "$LOG"

# --- SGEMM 扩展性：A100 ---
echo "=== A100 SGEMM 扩展性分析 ===" | tee -a "$LOG"
echo "" | tee -a "$LOG"

for t in 1 2 4 8; do
    echo "--- A100 ${t}T (cpu8-$((8+t-1))) ---" | tee -a "$LOG"
    systemd-run --scope --unit="sgemm-a100-${t}t" \
        --property=AllowedCPUs="8-$((8+t-1))" \
        bash -c "OPENBLAS_NUM_THREADS=$t OMP_NUM_THREADS=$t python3 /tmp/sgemm_perf.py" \
        2>&1 | tee -a "$LOG"
    echo "" | tee -a "$LOG"
done

echo "" | tee -a "$LOG"

# --- perf stat：X100 vs A100 各线程数 ---
echo "=== perf stat: X100 vs A100 LLC-miss 对比 ===" | tee -a "$LOG"
echo "" | tee -a "$LOG"

PERF_EVENTS="cache-misses,cache-references,LLC-load-misses,branch-misses,branches,instructions,cycles"

for t in 1 4 8; do
    echo "--- perf stat X100 ${t}T ---" | tee -a "$LOG"
    OPENBLAS_NUM_THREADS=$t OMP_NUM_THREADS=$t \
        taskset -c "0-$((t-1))" \
        perf stat -e "$PERF_EVENTS" \
        python3 /tmp/sgemm_perf.py 2>&1 | tee -a "$LOG"
    echo "" | tee -a "$LOG"
done

for t in 1 4 8; do
    echo "--- perf stat A100 ${t}T ---" | tee -a "$LOG"
    systemd-run --scope --unit="perfstat-a100-${t}t" \
        --property=AllowedCPUs="8-$((8+t-1))" \
        bash -c "OPENBLAS_NUM_THREADS=$t OMP_NUM_THREADS=$t \
            perf stat -e '$PERF_EVENTS' \
            python3 /tmp/sgemm_perf.py" \
        2>&1 | tee -a "$LOG"
    echo "" | tee -a "$LOG"
done

echo "" | tee -a "$LOG"

# --- CoreMark IPC 对比 ---
echo "=== CoreMark IPC 对比 ===" | tee -a "$LOG"
echo "" | tee -a "$LOG"

COREMARK_BIN=$(find /root /tmp -name "coremark.exe" 2>/dev/null | head -1)
if [ -n "$COREMARK_BIN" ]; then
    echo "--- X100 1T CoreMark perf stat ---" | tee -a "$LOG"
    taskset -c 0 perf stat -e instructions,cycles,branch-misses,cache-misses \
        "$COREMARK_BIN" 2>&1 | grep -E "CoreMark|IPC|instructions|cycles|branch|cache" | tee -a "$LOG"

    echo "" | tee -a "$LOG"
    echo "--- A100 1T CoreMark perf stat ---" | tee -a "$LOG"
    systemd-run --scope --unit="coremark-a100-perf" \
        --property=AllowedCPUs=8-15 \
        bash -c "taskset -c 8 perf stat -e instructions,cycles,branch-misses,cache-misses '$COREMARK_BIN'" \
        2>&1 | grep -E "CoreMark|IPC|instructions|cycles|branch|cache" | tee -a "$LOG"
else
    echo "coremark.exe 未找到，跳过 CoreMark perf 测试" | tee -a "$LOG"
    echo "(运行 'find / -name coremark.exe 2>/dev/null' 定位)" | tee -a "$LOG"
fi

echo "" | tee -a "$LOG"

# --- 额外：Sysbench CPU perf stat（分支密集型）---
echo "=== Sysbench CPU perf stat (X100 vs A100) ===" | tee -a "$LOG"
echo "" | tee -a "$LOG"

echo "--- X100 1T sysbench perf stat ---" | tee -a "$LOG"
taskset -c 0 perf stat -e instructions,cycles,branch-misses,branches,cache-misses \
    sysbench cpu --threads=1 --time=10 run 2>&1 | tee -a "$LOG"

echo "" | tee -a "$LOG"
echo "--- A100 1T sysbench perf stat ---" | tee -a "$LOG"
systemd-run --scope --unit="sysbench-a100-perf" \
    --property=AllowedCPUs=8-15 \
    bash -c "taskset -c 8 perf stat -e instructions,cycles,branch-misses,branches,cache-misses \
        sysbench cpu --threads=1 --time=10 run" \
    2>&1 | tee -a "$LOG"

echo "" | tee -a "$LOG"
echo "=== A100 微架构分析完成 ===" | tee -a "$LOG"
echo "结果保存至: $LOG"
