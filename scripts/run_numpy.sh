#!/bin/bash
# NumPy / SciPy Scientific Computing Benchmark
#
# Tests the Python scientific stack which uses OpenBLAS (RVV-accelerated)
# under the hood. Relevant for edge AI and data processing workloads on K3.
#
# Key tests:
#   - numpy matmul (→ OpenBLAS DGEMM)
#   - numpy FFT (→ pocketfft, may use SIMD)
#   - numpy random (PCG64 PRNG)
#   - scipy SVD (→ LAPACK/OpenBLAS)
#
# Run on the K3 device via SSH
set -euo pipefail

RESULT_DIR="$(dirname "$0")/../results/phase4_vector"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/numpy_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }
record_temp() { echo "Temperature: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null || echo 'N/A')" | tee -a "$LOG"; }

log "=== NumPy / SciPy Scientific Computing Benchmark ==="
log "Host: $(hostname), Date: $(date)"

if ! command -v python3 &>/dev/null; then
    log "ERROR: python3 not found"
    exit 1
fi

PY_VER=$(python3 --version 2>&1)
log "Python: $PY_VER"

# Install numpy/scipy if missing
python3 -c "import numpy" 2>/dev/null || {
    log "Installing numpy..."
    pip3 install numpy 2>&1 | tail -3 | tee -a "$LOG"
}
python3 -c "import scipy" 2>/dev/null || {
    log "Installing scipy..."
    pip3 install scipy 2>&1 | tail -3 | tee -a "$LOG"
}

record_temp

run_bench() {
    local label="$1" core_type="$2"
    log ""
    log "=============================="
    log "--- $label ---"
    log "=============================="
    python3 - <<'PYEOF' 2>&1 | tee -a "$LOG"
import numpy as np
import time
import sys

try:
    import scipy.linalg
    has_scipy = True
except ImportError:
    has_scipy = False

def bench(label, func, repeats=5):
    times = []
    for _ in range(repeats):
        t0 = time.perf_counter()
        result = func()
        t1 = time.perf_counter()
        times.append(t1 - t0)
    best = min(times)
    print(f"  {label:<40s}: {best*1000:8.2f} ms  (best of {repeats})")
    return result, best

print(f"NumPy version: {np.__version__}")
print(f"NumPy config (BLAS):")
np.show_config()
print()

np.random.seed(42)

# --- 1. Matrix multiplication (tests OpenBLAS DGEMM via RVV) ---
print("[1] Matrix Multiplication (DGEMM via OpenBLAS):")
for N in [256, 512, 1024]:
    A = np.random.randn(N, N).astype(np.float64)
    B = np.random.randn(N, N).astype(np.float64)
    _, t = bench(f"matmul float64 {N}x{N}", lambda: np.dot(A, B))
    flops = 2 * N**3
    gflops = flops / t / 1e9
    print(f"    => {gflops:.3f} GFLOPS")

# Float32 (benefits more from RVV f32)
for N in [512, 1024]:
    A = np.random.randn(N, N).astype(np.float32)
    B = np.random.randn(N, N).astype(np.float32)
    _, t = bench(f"matmul float32 {N}x{N}", lambda: np.dot(A, B))
    flops = 2 * N**3
    gflops = flops / t / 1e9
    print(f"    => {gflops:.3f} GFLOPS")

# --- 2. FFT (pocketfft) ---
print("\n[2] FFT (pocketfft):")
for N in [2**16, 2**20, 2**24]:
    x = np.random.randn(N).astype(np.float64)
    bench(f"fft float64 N={N}", lambda: np.fft.fft(x))

# --- 3. Random number generation ---
print("\n[3] Random Number Generation (PCG64):")
rng = np.random.default_rng(42)
for N in [10_000_000, 100_000_000]:
    bench(f"randn float64 N={N}", lambda: rng.standard_normal(N))
    bench(f"randint uint64 N={N}", lambda: rng.integers(0, 2**63, N, dtype=np.uint64))

# --- 4. Element-wise operations (tests RVV vectorization) ---
print("\n[4] Element-wise Operations (RVV vectorization):")
N = 50_000_000
x = np.random.randn(N).astype(np.float32)
y = np.random.randn(N).astype(np.float32)
bench(f"x + y float32 N={N}", lambda: x + y)
bench(f"x * y float32 N={N}", lambda: x * y)
bench(f"np.exp(x) float32 N={N//10}", lambda: np.exp(x[:N//10]))
bench(f"np.sqrt(x**2) N={N}", lambda: np.sqrt(x**2))

# --- 5. SVD decomposition (tests LAPACK/OpenBLAS) ---
print("\n[5] SVD Decomposition (LAPACK/OpenBLAS):")
if has_scipy:
    for N in [256, 512]:
        A = np.random.randn(N, N).astype(np.float64)
        bench(f"scipy.linalg.svd float64 {N}x{N}", lambda: scipy.linalg.svd(A))
else:
    for N in [256, 512]:
        A = np.random.randn(N, N).astype(np.float64)
        bench(f"numpy.linalg.svd float64 {N}x{N}", lambda: np.linalg.svd(A))

# --- 6. Sorting (tests branch prediction + memory) ---
print("\n[6] Sort (argsort, tests memory/branch patterns):")
N = 10_000_000
arr = rng.integers(0, 2**32, N, dtype=np.uint64)
bench(f"argsort uint64 N={N}", lambda: np.argsort(arr))
bench(f"sort float64 N={N}", lambda: np.sort(arr.astype(np.float64)))

print("\nDone.")
PYEOF
}

# Run on X100
log ""
log "=========================================="
log "X100 NumPy Benchmark"
log "=========================================="
run_bench "X100 NumPy/SciPy" "X100"

# Run on A100
if command -v ai &>/dev/null; then
    log ""
    log "=========================================="
    log "A100 NumPy Benchmark"
    log "=========================================="
    ai python3 - <<'PYEOF' 2>&1 | tee -a "$LOG"
import numpy as np, time
print(f"NumPy {np.__version__} on A100 core")
np.random.seed(42)

def bench(label, func, repeats=3):
    times = [None] * repeats
    for i in range(repeats):
        t0 = time.perf_counter(); func(); times[i] = time.perf_counter() - t0
    print(f"  {label:<40s}: {min(times)*1000:8.2f} ms")

A = np.random.randn(1024,1024).astype(np.float64)
B = np.random.randn(1024,1024).astype(np.float64)
_, t = (lambda: (np.dot(A,B), time.perf_counter()))()
bench("matmul float64 1024x1024", lambda: np.dot(A,B))
A32 = A.astype(np.float32); B32 = B.astype(np.float32)
bench("matmul float32 1024x1024", lambda: np.dot(A32,B32))
x = np.random.randn(50_000_000).astype(np.float32)
bench("x+x float32 N=50M", lambda: x+x)
PYEOF
fi

record_temp
log ""
log "=== NumPy Benchmark Complete ==="
log "Results saved to: $LOG"
