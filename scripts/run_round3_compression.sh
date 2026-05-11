#!/bin/bash
# Round 3 Section 12: 压缩性能测试 (zstd/lz4/gzip/bzip2)
set -e

OUTDIR="/root/k3_results/phase_compression"
mkdir -p "$OUTDIR"
LOG="$OUTDIR/compression_benchmarks.txt"
CORPUS="/tmp/test_corpus.tar"

echo "=== K3 压缩性能测试 ===" | tee "$LOG"
echo "日期: $(date)" | tee -a "$LOG"
echo "" | tee -a "$LOG"

# --- 准备测试语料 ---
echo "--- 准备测试语料 ---" | tee -a "$LOG"
if [ ! -f "$CORPUS" ] || [ $(stat -c%s "$CORPUS" 2>/dev/null || echo 0) -lt 50000000 ]; then
    echo "构建语料..." | tee -a "$LOG"
    tar cf "$CORPUS" /usr/share/doc /usr/share/man 2>/dev/null || true
    # 补充二进制文件直到约 200MB
    CURRENT_SIZE=$(stat -c%s "$CORPUS" 2>/dev/null || echo 0)
    if [ "$CURRENT_SIZE" -lt 100000000 ]; then
        find /usr/lib /usr/bin -type f -size +10k 2>/dev/null | head -300 | xargs tar rf "$CORPUS" 2>/dev/null || true
    fi
fi
CORPUS_SIZE_MB=$(( $(stat -c%s "$CORPUS") / 1048576 ))
echo "语料大小: ${CORPUS_SIZE_MB} MB" | tee -a "$LOG"

# --- 辅助函数：计算吞吐量 ---
run_compress() {
    local label="$1"
    local cmd="$2"
    local outfile="$3"
    local infile="${4:-$CORPUS}"

    echo -n "$label 压缩: " | tee -a "$LOG"
    local t_start=$( date +%s%N )
    eval "taskset -c 0 $cmd < \"$infile\" > \"$outfile\" 2>/dev/null"
    local t_end=$( date +%s%N )
    local elapsed_ms=$(( (t_end - t_start) / 1000000 ))
    local in_bytes=$(stat -c%s "$infile")
    local out_bytes=$(stat -c%s "$outfile")
    local ratio=$(echo "scale=2; $in_bytes / $out_bytes" | bc -l)
    local mb_s=$(echo "scale=1; $in_bytes / $elapsed_ms / 1048.576" | bc -l)
    printf "%.1f MB/s  压缩比 %.2f:1  (%d ms)\n" "$mb_s" "$ratio" "$elapsed_ms" | tee -a "$LOG"
}

run_decompress() {
    local label="$1"
    local cmd="$2"
    local infile="$3"

    echo -n "$label 解压: " | tee -a "$LOG"
    local t_start=$( date +%s%N )
    eval "taskset -c 0 $cmd < \"$infile\" > /dev/null 2>/dev/null"
    local t_end=$( date +%s%N )
    local elapsed_ms=$(( (t_end - t_start) / 1000000 ))
    local in_bytes=$(stat -c%s "$infile")
    # 解压输出大小 ≈ 原始 corpus 大小
    local out_bytes=$(stat -c%s "$CORPUS")
    local mb_s=$(echo "scale=1; $out_bytes / $elapsed_ms / 1048.576" | bc -l)
    printf "%.1f MB/s  (%d ms)\n" "$mb_s" "$elapsed_ms" | tee -a "$LOG"
}

echo "" | tee -a "$LOG"
echo "=== X100 单核压缩测试 (taskset -c 0) ===" | tee -a "$LOG"
echo "" | tee -a "$LOG"

# lz4
echo "--- lz4 ---" | tee -a "$LOG"
run_compress "lz4 (default)" "lz4 -1 -q" "/tmp/out.lz4"
run_decompress "lz4" "lz4 -d -q" "/tmp/out.lz4"

echo "" | tee -a "$LOG"
# zstd 各压缩级别
echo "--- zstd ---" | tee -a "$LOG"
for level in 1 3 6 9; do
    run_compress "zstd -$level (1T)" "zstd -$level -T1 -q" "/tmp/out_zstd${level}.zst"
    run_decompress "zstd -$level" "zstd -d -q" "/tmp/out_zstd${level}.zst"
    echo "" | tee -a "$LOG"
done

# gzip
echo "--- gzip ---" | tee -a "$LOG"
run_compress "gzip -1 (fastest)" "gzip -1 -c" "/tmp/out.gz"
run_decompress "gzip -1" "gzip -d -c" "/tmp/out.gz"
echo "" | tee -a "$LOG"
run_compress "gzip -6 (default)" "gzip -6 -c" "/tmp/out6.gz"
run_decompress "gzip -6" "gzip -d -c" "/tmp/out6.gz"

echo "" | tee -a "$LOG"
# bzip2
echo "--- bzip2 ---" | tee -a "$LOG"
run_compress "bzip2 -9" "bzip2 -9 -c" "/tmp/out.bz2"
run_decompress "bzip2 -9" "bzip2 -d -c" "/tmp/out.bz2"

echo "" | tee -a "$LOG"
echo "=== 多线程 zstd 对比 (X100 8T vs A100 8T) ===" | tee -a "$LOG"
echo "" | tee -a "$LOG"

echo -n "zstd -3 X100 8T: " | tee -a "$LOG"
t_start=$( date +%s%N )
taskset -c 0-7 zstd -3 -T8 -q "$CORPUS" -o /tmp/out_x100_8t.zst 2>/dev/null
t_end=$( date +%s%N )
elapsed_ms=$(( (t_end - t_start) / 1000000 ))
in_bytes=$(stat -c%s "$CORPUS")
mb_s=$(echo "scale=1; $in_bytes / $elapsed_ms / 1048.576" | bc -l)
printf "%.1f MB/s  (%d ms)\n" "$mb_s" "$elapsed_ms" | tee -a "$LOG"

echo -n "zstd -3 A100 8T: " | tee -a "$LOG"
t_start=$( date +%s%N )
systemd-run --scope --unit=zstd-a100-bench --property=AllowedCPUs=8-15 \
    zstd -3 -T8 -q "$CORPUS" -o /tmp/out_a100_8t.zst 2>/dev/null
t_end=$( date +%s%N )
elapsed_ms=$(( (t_end - t_start) / 1000000 ))
mb_s=$(echo "scale=1; $in_bytes / $elapsed_ms / 1048.576" | bc -l)
printf "%.1f MB/s  (%d ms)\n" "$mb_s" "$elapsed_ms" | tee -a "$LOG"

echo -n "zstd -3 A100 1T (cpu8): " | tee -a "$LOG"
t_start=$( date +%s%N )
taskset -c 8 zstd -3 -T1 -q "$CORPUS" -o /tmp/out_a100_1t.zst 2>/dev/null
t_end=$( date +%s%N )
elapsed_ms=$(( (t_end - t_start) / 1000000 ))
mb_s=$(echo "scale=1; $in_bytes / $elapsed_ms / 1048.576" | bc -l)
printf "%.1f MB/s  (%d ms)\n" "$mb_s" "$elapsed_ms" | tee -a "$LOG"

echo "" | tee -a "$LOG"
echo "=== 压缩性能测试完成 ===" | tee -a "$LOG"
echo "结果保存至: $LOG"
