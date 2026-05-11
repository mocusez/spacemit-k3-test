#!/bin/bash
# Round 3 主控脚本 — 按顺序执行所有 Round 3 基准测试
# 运行方式: bash run_round3_all.sh 2>&1 | tee /root/k3_results/round3_master.log

set -e
OUTDIR="/root/k3_results"
mkdir -p "$OUTDIR"

log() { echo "[$(date +%H:%M:%S)] $*"; }

log "=== Round 3 基准测试开始 ==="
log "硬件: X100 cpu0-7 @2.4GHz, A100 cpu8-15 @2.0GHz"
log ""

# Step 1: 内存延迟
log "Step 1/5: 内存延迟测试..."
bash /root/k3_scripts/run_round3_memory_latency.sh
log "Step 1 完成"
echo ""

# Step 2: 压缩性能
log "Step 2/5: 压缩性能测试..."
bash /root/k3_scripts/run_round3_compression.sh
log "Step 2 完成"
echo ""

# Step 3: Python ML
log "Step 3/5: Python ML 工作负载..."
bash /root/k3_scripts/run_round3_ml.sh
log "Step 3 完成"
echo ""

# Step 4: 编译速度
log "Step 4/5: 编译速度基准..."
bash /root/k3_scripts/run_round3_build.sh
log "Step 4 完成"
echo ""

# Step 5: A100 perf stat 分析
log "Step 5/5: A100 微架构分析..."
bash /root/k3_scripts/run_round3_a100_perf.sh
log "Step 5 完成"
echo ""

log "=== Round 3 全部测试完成 ==="
log "结果目录: $OUTDIR"
ls -la "$OUTDIR"/
