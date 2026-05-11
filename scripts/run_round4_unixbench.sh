#!/bin/bash
# Round 4 — Section 17: UnixBench 综合评分
# 建议在 tmux 会话中运行（每轮约 15-20 分钟，共 ~45-60 分钟）
# 运行方式:
#   tmux new -s unixbench
#   bash run_round4_unixbench.sh 2>&1 | tee /root/k3_results/unixbench_results.txt

set -e
OUTDIR="/root/k3_results"
mkdir -p "$OUTDIR"

log() { echo "[$(date +%H:%M:%S)] $*"; }

log "=== Round 4 Section 17: UnixBench 综合评分 ==="
log "预计耗时: ~45-60 分钟（建议在 tmux 中运行）"
echo ""

# ── 安装 UnixBench ───────────────────────────────────────────────────
UB=""

# 优先 apt
log "尝试 apt-get install unixbench ..."
if apt-get install -y unixbench 2>&1 | grep -q "unixbench"; then
    # 寻找 Run 脚本
    for d in /usr/lib/unixbench /usr/share/unixbench; do
        [ -x "$d/Run" ] && UB="$d" && break
    done
    # 也可能在 /usr/bin
    if [ -z "$UB" ] && command -v Run >/dev/null 2>&1; then
        UB=$(dirname $(which Run))
    fi
fi

if [ -z "$UB" ]; then
    log "apt 无 UnixBench，从源码编译 ..."
    apt-get install -y git build-essential libperl-dev 2>&1 | tail -5

    if [ ! -d /tmp/unixbench ]; then
        git clone --depth=1 https://github.com/kdlucas/byte-unixbench /tmp/unixbench
    fi
    cd /tmp/unixbench/UnixBench
    make -j8 2>&1 | tail -10
    UB="/tmp/unixbench/UnixBench"
fi

log "UnixBench 路径: $UB"
ls "$UB/" | head -10
echo ""

# ── 17.1: X100 单核 (-c 1) ──────────────────────────────────────────
log "--- 17.1 X100 单核 (cpu0, -i 3 -c 1) ---"
log "预计耗时: ~15-20 分钟 ..."
echo "=== UnixBench X100 1C ==="
cd "$UB"
taskset -c 0 ./Run -i 3 -c 1 2>&1
echo ""

# ── 17.2: X100 8核 (-c 8) ──────────────────────────────────────────
log "--- 17.2 X100 8核 (cpu0-7, -i 3 -c 8) ---"
log "预计耗时: ~15-20 分钟 ..."
echo "=== UnixBench X100 8C ==="
cd "$UB"
taskset -c 0-7 ./Run -i 3 -c 8 2>&1
echo ""

# ── 17.3: A100 8核 (-c 8) ──────────────────────────────────────────
log "--- 17.3 A100 8核 (cpu8-15, -i 3 -c 8) ---"
log "预计耗时: ~15-20 分钟 ..."
echo "=== UnixBench A100 8C ==="
systemd-run --scope --unit=ub-a100-8c-$(date +%s) --property=AllowedCPUs=8-15 \
    bash -c "cd $UB && ./Run -i 3 -c 8" 2>&1
echo ""

log "=== Section 17 UnixBench 测试完成 ==="
log "结果文件: $OUTDIR/unixbench_results.txt"
