#!/bin/bash
# Round 3 Section 13: 编译速度基准 (Redis j1/j4/j8, X100 vs A100)

OUTDIR="/root/k3_results/phase_build"
mkdir -p "$OUTDIR"
LOG="$OUTDIR/build_benchmarks.txt"
REDIS_SRC="/tmp/redis_build_bench"

echo "=== K3 编译速度基准测试 ===" | tee "$LOG"
echo "日期: $(date)" | tee -a "$LOG"
echo "" | tee -a "$LOG"

# --- 环境信息 ---
echo "--- 编译器版本 ---" | tee -a "$LOG"
gcc --version | head -1 | tee -a "$LOG"
make --version | head -1 | tee -a "$LOG"
nproc | xargs echo "CPU cores:" | tee -a "$LOG"

echo "" | tee -a "$LOG"

# --- 获取 Redis 源码 ---
echo "--- 准备 Redis 源码 ---" | tee -a "$LOG"
if [ ! -d "$REDIS_SRC" ]; then
    # 尝试 git clone，超时 60s
    echo "克隆 Redis..." | tee -a "$LOG"
    timeout 120 git clone --depth=1 https://github.com/redis/redis "$REDIS_SRC" 2>&1 | tee -a "$LOG" || {
        echo "克隆失败，尝试 apt source..." | tee -a "$LOG"
        mkdir -p "$REDIS_SRC"
        cd /tmp && apt-get source redis 2>&1 | head -5 | tee -a "$LOG"
        # 找解压的 redis 源码目录
        REDIS_APT=$(find /tmp -maxdepth 1 -type d -name "redis-*" 2>/dev/null | head -1)
        if [ -n "$REDIS_APT" ]; then
            REDIS_SRC="$REDIS_APT"
        else
            echo "Redis 源码获取失败，跳过编译基准" | tee -a "$LOG"
            exit 1
        fi
    }
else
    echo "Redis 源码已存在: $REDIS_SRC" | tee -a "$LOG"
fi

echo "Redis 源码路径: $REDIS_SRC" | tee -a "$LOG"

# --- 辅助函数 ---
do_build() {
    local label="$1"
    local cores_taskset="$2"
    local jobs="$3"
    local use_a100="${4:-no}"

    cd "$REDIS_SRC"
    make distclean 2>/dev/null || true

    echo -n "$label (make -j$jobs): " | tee -a "$LOG"
    local t_start=$( date +%s%N )

    if [ "$use_a100" = "yes" ]; then
        systemd-run --scope --unit="build-a100-j${jobs}" --property=AllowedCPUs=8-15 \
            bash -c "cd '$REDIS_SRC' && make -j$jobs" 2>&1 | tail -3 >> "$LOG"
    else
        taskset -c "$cores_taskset" make -j"$jobs" 2>&1 | tail -3 >> "$LOG"
    fi
    local status=$?

    local t_end=$( date +%s%N )
    local elapsed_s=$(echo "scale=1; (${t_end} - ${t_start}) / 1000000000" | bc -l)

    if [ $status -eq 0 ]; then
        printf "%.1fs ✓\n" "$elapsed_s" | tee -a "$LOG"
    else
        printf "%.1fs ✗ (error)\n" "$elapsed_s" | tee -a "$LOG"
    fi
}

echo "" | tee -a "$LOG"
echo "=== Redis 编译基准 ===" | tee -a "$LOG"
echo "" | tee -a "$LOG"

# X100 j1
do_build "X100 j1 (cpu0)" "0" "1"

# X100 j4
cd "$REDIS_SRC" && make distclean 2>/dev/null || true
do_build "X100 j4 (cpu0-3)" "0-3" "4"

# X100 j8
cd "$REDIS_SRC" && make distclean 2>/dev/null || true
do_build "X100 j8 (cpu0-7)" "0-7" "8"

# A100 j8
cd "$REDIS_SRC" && make distclean 2>/dev/null || true
echo -n "A100 j8 (cpu8-15): " | tee -a "$LOG"
t_start=$( date +%s%N )
systemd-run --scope --unit="build-a100-j8" --property=AllowedCPUs=8-15 \
    bash -c "cd '$REDIS_SRC' && make distclean 2>/dev/null; make -j8" 2>&1 | tail -2 >> "$LOG"
t_end=$( date +%s%N )
elapsed_s=$(echo "scale=1; (${t_end} - ${t_start}) / 1000000000" | bc -l)
printf "%.1fs\n" "$elapsed_s" | tee -a "$LOG"

echo "" | tee -a "$LOG"
echo "=== 编译并行加速比分析 ===" | tee -a "$LOG"
echo "(见上方各 j1/j4/j8 时间对比)" | tee -a "$LOG"

# --- 可选：Linux kernel tinyconfig ---
echo "" | tee -a "$LOG"
echo "--- Linux kernel tinyconfig（可选）---" | tee -a "$LOG"

LINUX_SRC=$(find /tmp /usr/src -maxdepth 2 -type d -name "linux-*" 2>/dev/null | head -1)
if [ -n "$LINUX_SRC" ]; then
    echo "Linux kernel 源码: $LINUX_SRC" | tee -a "$LOG"
    cd "$LINUX_SRC"
    make distclean 2>/dev/null | tail -1
    make tinyconfig 2>&1 | tail -2 | tee -a "$LOG"
    echo -n "kernel tinyconfig X100 j8: " | tee -a "$LOG"
    t_start=$( date +%s%N )
    taskset -c 0-7 make -j8 2>&1 | tail -2 >> "$LOG"
    t_end=$( date +%s%N )
    elapsed_s=$(echo "scale=1; (${t_end} - ${t_start}) / 1000000000" | bc -l)
    printf "%.1fs\n" "$elapsed_s" | tee -a "$LOG"
else
    echo "未找到 Linux kernel 源码，跳过" | tee -a "$LOG"
    echo "(可用 'apt source linux-image-$(uname -r)' 获取)" | tee -a "$LOG"
fi

echo "" | tee -a "$LOG"
echo "=== 编译速度测试完成 ===" | tee -a "$LOG"
echo "结果保存至: $LOG"
