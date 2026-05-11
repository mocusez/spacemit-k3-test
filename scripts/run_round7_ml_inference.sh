#!/bin/bash
# Round 7: AI/ML Inference Performance Test (4 hours)
# Tests Python ML workloads and inference performance

RESULT_DIR="$(dirname "$0")/../results/phase7_ml_inference"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/ml_inference_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

log "=== Round 7: AI/ML Inference Performance Test ==="
log "Date: $(date)"
log ""

# Check Python and install packages
log "=== Setup: Installing Python packages ==="
pip3 install numpy scipy scikit-learn matplotlib --quiet 2>&1 | tee -a "$LOG"

# Test 1: NumPy/SciPy performance test
log ""
log "=== Test 1: NumPy/SciPy Sustained Test (4 hours) ==="

python3 << 'PYEOF' 2>&1 | tee -a "$LOG"
import numpy as np
import time
import sys

print("NumPy version:", np.__version__)
print("Starting 4-hour NumPy stress test...")

start = time.time()
iterations = 0

while time.time() - start < 14400:  # 4 hours
    # Large matrix operations
    a = np.random.randn(2000, 2000)
    b = np.random.randn(2000, 2000)
    
    # Matrix multiplication
    c = np.dot(a, b)
    
    # SVD
    u, s, vh = np.linalg.svd(a[:500, :500])
    
    # FFT
    fft = np.fft.fft2(a[:1024, :1024])
    
    # Eigenvalues
    eigvals = np.linalg.eigvals(a[:500, :500])
    
    iterations += 1
    
    if iterations % 10 == 0:
        elapsed = time.time() - start
        print(f"Iteration {iterations}, Elapsed: {elapsed:.0f}s, Temp: {np.mean(a):.2f}")

print(f"NumPy test complete: {iterations} iterations")
PYEOF

# Test 2: Scikit-learn ML training
log ""
log "=== Test 2: Scikit-learn Training Test ==="

python3 << 'PYEOF' 2>&1 | tee -a "$LOG"
import numpy as np
from sklearn.ensemble import RandomForestClassifier, GradientBoostingClassifier
from sklearn.svm import SVC
from sklearn.datasets import make_classification
from sklearn.model_selection import train_test_split
import time

print("Scikit-learn version test")

# Generate large dataset
X, y = make_classification(n_samples=100000, n_features=50, n_classes=5, random_state=42)
X_train, X_test, y_train, y_test = train_test_split(X, y, test_size=0.2)

models = {
    'RandomForest': RandomForestClassifier(n_estimators=100, n_jobs=-1),
    'GradientBoosting': GradientBoostingClassifier(n_estimators=100),
    'SVM': SVC(kernel='rbf')
}

for name, model in models.items():
    print(f"\nTraining {name}...")
    start = time.time()
    model.fit(X_train, y_train)
    train_time = time.time() - start
    
    # Predict
    start = time.time()
    predictions = model.predict(X_test)
    predict_time = time.time() - start
    
    accuracy = np.mean(predictions == y_test)
    print(f"  Train time: {train_time:.2f}s")
    print(f"  Predict time: {predict_time:.2f}s")
    print(f"  Accuracy: {accuracy:.4f}")

print("\nScikit-learn test complete")
PYEOF

# Test 3: Image processing simulation
log ""
log "=== Test 3: Image Processing Simulation ==="

python3 << 'PYEOF' 2>&1 | tee -a "$LOG"
import numpy as np
from scipy import ndimage
import time

print("Image processing simulation (4 hours)")
start = time.time()
iterations = 0

while time.time() - start < 14400:
    # Simulate 4K image
    img = np.random.randn(2160, 3840, 3)
    
    # Gaussian blur
    blurred = ndimage.gaussian_filter(img, sigma=2)
    
    # Sobel edge detection
    sobel_x = ndimage.sobel(img[:,:,0], axis=0)
    sobel_y = ndimage.sobel(img[:,:,0], axis=1)
    
    # Resize
    resized = img[::2, ::2, :]
    
    # FFT
    fft = np.fft.fft2(img[:,:,0])
    
    iterations += 1
    
    if iterations % 100 == 0:
        elapsed = time.time() - start
        print(f"Image processing: {iterations} frames, {elapsed:.0f}s elapsed")

print(f"Image processing complete: {iterations} frames")
PYEOF

# Test 4: Memory-intensive operations
log ""
log "=== Test 4: Memory-Intensive ML Operations ==="

python3 << 'PYEOF' 2>&1 | tee -a "$LOG"
import numpy as np
import gc
import time

print("Memory-intensive test")
start = time.time()
peak_memory = 0

while time.time() - start < 14400:
    # Large array allocation
    arrays = []
    for i in range(10):
        arr = np.random.randn(5000, 5000)
        arrays.append(arr)
        current_memory = arr.nbytes * len(arrays) / (1024**3)
        if current_memory > peak_memory:
            peak_memory = current_memory
    
    # Operations
    result = np.dot(arrays[0], arrays[1].T)
    
    # Cleanup
    del arrays
    gc.collect()
    
    if int(time.time() - start) % 300 == 0:  # Every 5 minutes
        print(f"Memory test: peak {peak_memory:.2f} GB, elapsed {time.time() - start:.0f}s")

print(f"Memory test complete. Peak usage: {peak_memory:.2f} GB")
PYEOF

log ""
log "=== ML Inference Test Complete ==="
log "Results: $LOG"
