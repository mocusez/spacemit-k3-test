#!/bin/bash
# Round 4 — Section 16: Java/JVM 性能
# 测试 JVM 启动、JIT 整数计算、矩阵乘法、多线程并发
# 运行方式: bash run_round4_java.sh 2>&1 | tee /root/k3_results/java_benchmarks.txt

set -e
OUTDIR="/root/k3_results"
mkdir -p "$OUTDIR"

log() { echo "[$(date +%H:%M:%S)] $*"; }

log "=== Round 4 Section 16: Java/JVM 性能 ==="

# ── 安装检查 ────────────────────────────────────────────────────────
log "--- 检查 Java 安装 ---"
if ! java -version 2>/dev/null; then
    log "Java 未安装，尝试 apt-get install openjdk-21-jdk ..."
    apt-get install -y openjdk-21-jdk 2>&1 | tail -10
fi
log "Java 版本:"
java -version 2>&1
echo ""

# ── 16.1: JVM 启动时间 ───────────────────────────────────────────────
log "--- 16.1 JVM 冷启动时间 ---"
cat > /tmp/Hello.java << 'EOF'
public class Hello {
    public static void main(String[] args) { System.out.println("hello"); }
}
EOF
cd /tmp && javac Hello.java

echo "=== X100 冷启动 5 次 (cpu0) ==="
for i in $(seq 1 5); do
    { time taskset -c 0 java -cp /tmp Hello; } 2>&1 | grep -E "real|hello"
done
echo ""

echo "=== A100 冷启动 3 次 (cpu8) ==="
for i in 1 2 3; do
    systemd-run --scope --unit=java-hello-a100-$(date +%s%N) --property=AllowedCPUs=8-8 \
        bash -c 'time java -cp /tmp Hello' 2>&1 | grep -E "real|hello" || true
    sleep 1
done
echo ""

# ── 16.2: JIT 整数计算 (Fibonacci) ──────────────────────────────────
log "--- 16.2 JIT 整数计算 Fibonacci fib(42)×10 ---"
cat > /tmp/FibBench.java << 'EOF'
public class FibBench {
    static long fib(int n) {
        if (n <= 1) return n;
        return fib(n-1) + fib(n-2);
    }
    public static void main(String[] args) {
        // JIT warmup: 5 rounds
        for (int i = 0; i < 5; i++) fib(40);
        long t = System.nanoTime();
        for (int i = 0; i < 10; i++) fib(42);
        System.out.printf("fib(42)x10: %d ms%n",
            (System.nanoTime() - t) / 1_000_000);
    }
}
EOF
cd /tmp && javac FibBench.java

echo "=== X100 Fibonacci (cpu0) ==="
taskset -c 0 java -cp /tmp FibBench
echo ""

echo "=== A100 Fibonacci (cpu8) ==="
systemd-run --scope --unit=java-fib-a100-$(date +%s) --property=AllowedCPUs=8-8 \
    java -cp /tmp FibBench 2>&1
echo ""

# ── 16.3: JIT 矩阵乘法 (512×512 float) ─────────────────────────────
log "--- 16.3 JIT 矩阵乘法 MatMul 512×512 ×5 ---"
cat > /tmp/MatMul.java << 'EOF'
public class MatMul {
    static final int N = 512;
    static float[][] A = new float[N][N], B = new float[N][N], C = new float[N][N];
    static void init() {
        for (int i = 0; i < N; i++) for (int j = 0; j < N; j++) {
            A[i][j] = (float)(i + j);
            B[i][j] = (float)(i - j);
        }
    }
    static void matmul() {
        for (int i = 0; i < N; i++) for (int k = 0; k < N; k++) {
            float a = A[i][k];
            for (int j = 0; j < N; j++) C[i][j] += a * B[k][j];
        }
    }
    public static void main(String[] args) {
        init();
        matmul(); // warmup JIT
        long t = System.nanoTime();
        for (int r = 0; r < 5; r++) matmul();
        double ms = (System.nanoTime() - t) / 1e6;
        System.out.printf("MatMul %dx%d x5: %.0f ms  %.3f GFLOPS%n",
            N, N, ms, 2.0 * N * N * N * 5 / ms / 1e6);
    }
}
EOF
cd /tmp && javac MatMul.java

echo "=== X100 MatMul 512x512 (cpu0) ==="
taskset -c 0 java -cp /tmp MatMul
echo ""

echo "=== A100 MatMul 512x512 (cpu8) ==="
systemd-run --scope --unit=java-mat-a100-$(date +%s) --property=AllowedCPUs=8-8 \
    java -cp /tmp MatMul 2>&1
echo ""

# ── 16.4: 多线程并发 (parallel stream) ──────────────────────────────
log "--- 16.4 多线程并发 ParallelBench 50M sum ---"
cat > /tmp/ParallelBench.java << 'EOF'
import java.util.stream.*;
public class ParallelBench {
    public static void main(String[] args) {
        int N = 50_000_000;
        // warmup
        IntStream.range(0, N).parallel().sum();
        long t = System.nanoTime();
        long s = IntStream.range(0, N).parallel().asLongStream().sum();
        System.out.printf("parallel sum %dM: %.0f ms (sum=%d)%n",
            N / 1_000_000, (System.nanoTime() - t) / 1e6, s);
    }
}
EOF
cd /tmp && javac ParallelBench.java

echo "=== X100 ParallelBench 8线程 (cpu0-7) ==="
taskset -c 0-7 java -cp /tmp \
    -Djava.util.concurrent.ForkJoinPool.common.parallelism=8 ParallelBench
echo ""

echo "=== A100 ParallelBench 8线程 (cpu8-15) ==="
systemd-run --scope --unit=java-par-a100-$(date +%s) --property=AllowedCPUs=8-15 \
    java -cp /tmp -Djava.util.concurrent.ForkJoinPool.common.parallelism=8 ParallelBench 2>&1
echo ""

log "=== Section 16 Java/JVM 测试完成 ==="
