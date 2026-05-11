#!/bin/bash
# Round 3 Section 14: Python ML 工作负载 (sklearn/pandas)

OUTDIR="/root/k3_results/phase_ml"
mkdir -p "$OUTDIR"
LOG="$OUTDIR/ml_benchmarks.txt"

echo "=== K3 Python ML 工作负载测试 ===" | tee "$LOG"
echo "日期: $(date)" | tee -a "$LOG"
echo "" | tee -a "$LOG"

# --- 检查依赖 ---
echo "--- 环境信息 ---" | tee -a "$LOG"
python3 --version 2>&1 | tee -a "$LOG"
python3 -c "import sklearn; print('sklearn:', sklearn.__version__)" 2>&1 | tee -a "$LOG"
python3 -c "import pandas; print('pandas:', pandas.__version__)" 2>&1 | tee -a "$LOG"
python3 -c "import numpy; print('numpy:', numpy.__version__)" 2>&1 | tee -a "$LOG"

# 尝试 PyTorch（预期失败）
echo -n "PyTorch: " | tee -a "$LOG"
python3 -c "import torch; print(torch.__version__)" 2>/dev/null | tee -a "$LOG" || echo "未安装（无 riscv64 预编译包）" | tee -a "$LOG"

echo "" | tee -a "$LOG"

# --- 写 ML benchmark 脚本 ---
cat > /tmp/ml_bench.py << 'EOF'
import time
import os
import numpy as np

print(f"NumPy: {np.__version__}")

try:
    from sklearn.ensemble import RandomForestClassifier
    from sklearn.datasets import make_classification
    from sklearn.linear_model import LogisticRegression
    from sklearn.cluster import KMeans
    from sklearn.preprocessing import StandardScaler
    HAS_SKLEARN = True
    import sklearn
    print(f"sklearn: {sklearn.__version__}")
except ImportError:
    HAS_SKLEARN = False
    print("sklearn: 未安装")

try:
    import pandas as pd
    HAS_PANDAS = True
    print(f"pandas: {pd.__version__}")
except ImportError:
    HAS_PANDAS = False
    print("pandas: 未安装")

N = 100_000
F = 50
JOBS = int(os.environ.get('BENCH_JOBS', '1'))
print(f"\n--- 测试参数: N={N}, F={F}, jobs={JOBS} ---")
print()

if HAS_SKLEARN:
    X, y = make_classification(n_samples=N, n_features=F, random_state=42)

    # 1. Random Forest 单线程
    t = time.perf_counter()
    rf = RandomForestClassifier(n_estimators=100, n_jobs=1, random_state=42)
    rf.fit(X, y)
    dur = time.perf_counter() - t
    print(f"RandomForest 100T n_jobs=1: {dur:.2f}s")

    # 2. Random Forest 多线程
    if JOBS > 1:
        t = time.perf_counter()
        rf8 = RandomForestClassifier(n_estimators=100, n_jobs=JOBS, random_state=42)
        rf8.fit(X, y)
        dur8 = time.perf_counter() - t
        print(f"RandomForest 100T n_jobs={JOBS}: {dur8:.2f}s  ({dur/dur8:.2f}x speedup)")

    # 3. KMeans
    t = time.perf_counter()
    km = KMeans(n_clusters=10, n_init=3, random_state=42, n_jobs=1 if hasattr(KMeans, '_check_n_jobs') else None)
    km.fit(X)
    print(f"KMeans 10C 3init: {time.perf_counter()-t:.2f}s")

    # 4. Logistic Regression
    scaler = StandardScaler()
    Xs = scaler.fit_transform(X)
    t = time.perf_counter()
    lr = LogisticRegression(max_iter=200, n_jobs=1, solver='lbfgs')
    lr.fit(Xs, y)
    print(f"LogisticRegression lbfgs 200iter: {time.perf_counter()-t:.2f}s")

    # 5. Predict throughput
    t = time.perf_counter()
    for _ in range(10):
        rf.predict(X)
    dur = time.perf_counter() - t
    print(f"RF predict 10× {N} samples: {dur:.3f}s  ({N*10/dur:.0f} samples/s)")

    print()

if HAS_PANDAS:
    # 6. Pandas groupby
    df = pd.DataFrame({
        'a': np.random.randint(0, 100, 1_000_000),
        'b': np.random.randn(1_000_000),
        'c': np.random.randn(1_000_000)
    })
    t = time.perf_counter()
    _ = df.groupby('a').agg({'b': 'mean', 'c': 'sum'})
    print(f"Pandas groupby 1M rows (100 groups): {time.perf_counter()-t:.3f}s")

    # 7. Pandas sort
    t = time.perf_counter()
    _ = df.sort_values('b')
    print(f"Pandas sort_values 1M rows: {time.perf_counter()-t:.3f}s")

    # 8. Pandas merge
    df1 = pd.DataFrame({'key': np.random.randint(0, 10000, 500_000), 'val': np.random.randn(500_000)})
    df2 = pd.DataFrame({'key': np.random.randint(0, 10000, 500_000), 'val2': np.random.randn(500_000)})
    t = time.perf_counter()
    _ = df1.merge(df2, on='key')
    print(f"Pandas merge 500K×500K: {time.perf_counter()-t:.3f}s")

    # 9. Apply (Python scalar loop)
    df_small = df.head(10_000)
    t = time.perf_counter()
    _ = df_small['b'].apply(lambda x: x * x + 1.0)
    print(f"Pandas apply λ 10K rows: {time.perf_counter()-t:.4f}s")

print("\nDone.")
EOF

echo "" | tee -a "$LOG"
echo "=== X100 单核 (cpu0, n_jobs=1) ===" | tee -a "$LOG"
BENCH_JOBS=1 taskset -c 0 python3 /tmp/ml_bench.py 2>&1 | tee -a "$LOG"

echo "" | tee -a "$LOG"
echo "=== X100 多核 (cpu0-7, n_jobs=8) ===" | tee -a "$LOG"
BENCH_JOBS=8 taskset -c 0-7 python3 /tmp/ml_bench.py 2>&1 | tee -a "$LOG"

echo "" | tee -a "$LOG"
echo "=== A100 单核 (cpu8, n_jobs=1) ===" | tee -a "$LOG"
systemd-run --scope --unit=ml-a100-1t-bench --property=AllowedCPUs=8-8 \
    bash -c 'BENCH_JOBS=1 python3 /tmp/ml_bench.py' 2>&1 | tee -a "$LOG"

echo "" | tee -a "$LOG"
echo "=== A100 多核 (cpu8-15, n_jobs=8) ===" | tee -a "$LOG"
BENCH_JOBS=8 systemd-run --scope --unit=ml-a100-bench --property=AllowedCPUs=8-15 \
    bash -c 'BENCH_JOBS=8 python3 /tmp/ml_bench.py' 2>&1 | tee -a "$LOG"

echo "" | tee -a "$LOG"
echo "=== Python ML 测试完成 ===" | tee -a "$LOG"
echo "结果保存至: $LOG"
