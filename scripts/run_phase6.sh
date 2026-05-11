#!/bin/bash
# Phase 6: X100 vs A100 Heterogeneous Core Comparison Summary
# Parses previous phase logs and generates a comparison table
# Run on the K3 device (or locally after collecting results)
set -euo pipefail

RESULT_DIR="$(dirname "$0")/../results"
PHASE6_DIR="$RESULT_DIR/phase6_summary"
mkdir -p "$PHASE6_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$PHASE6_DIR/phase6_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

log "=== Phase 6: X100 vs A100 Comparison Summary ==="
log "Host: $(hostname), Date: $(date)"

# --- Collect VLEN information from Phase 1 ---
log ""
log "--- Extracting VLEN from Phase 1 logs ---"
PHASE1_LOG=$(ls -t "$RESULT_DIR/phase1_isa/"*.log 2>/dev/null | head -1 || echo "")
if [ -n "$PHASE1_LOG" ]; then
    log "Phase 1 log: $PHASE1_LOG"
    log "VLEN results:"
    grep "VLEN" "$PHASE1_LOG" | tee -a "$LOG"
else
    log "No Phase 1 log found. Run run_phase1.sh first."
fi

# --- Collect CoreMark from Phase 2 ---
log ""
log "--- Extracting CoreMark from Phase 2 logs ---"
PHASE2_LOG=$(ls -t "$RESULT_DIR/phase2_cpu/"*.log 2>/dev/null | head -1 || echo "")
if [ -n "$PHASE2_LOG" ]; then
    log "Phase 2 log: $PHASE2_LOG"
    log "CoreMark results:"
    grep -E "(Iterations/Sec|CoreMark 1\.0)" "$PHASE2_LOG" | tee -a "$LOG"
else
    log "No Phase 2 log found."
fi

# --- Collect STREAM from Phase 3 ---
log ""
log "--- Extracting STREAM Triad from Phase 3 logs ---"
PHASE3_LOG=$(ls -t "$RESULT_DIR/phase3_memory/"*.log 2>/dev/null | head -1 || echo "")
if [ -n "$PHASE3_LOG" ]; then
    log "Phase 3 log: $PHASE3_LOG"
    log "STREAM Triad results:"
    grep -E "^Triad" "$PHASE3_LOG" | tee -a "$LOG"
else
    log "No Phase 3 log found."
fi

# --- Collect matmul GFLOPS from Phase 4 ---
log ""
log "--- Extracting matmul GFLOPS from Phase 4 logs ---"
PHASE4_LOG=$(ls -t "$RESULT_DIR/phase4_vector/"*.log 2>/dev/null | head -1 || echo "")
if [ -n "$PHASE4_LOG" ]; then
    log "Phase 4 log: $PHASE4_LOG"
    log "GFLOPS results:"
    grep "GFLOPS\|Performance" "$PHASE4_LOG" | tee -a "$LOG"
else
    log "No Phase 4 log found."
fi

# --- Collect crypto from Phase 5 ---
log ""
log "--- Extracting crypto throughput from Phase 5 logs ---"
PHASE5_LOG=$(ls -t "$RESULT_DIR/phase5_crypto/"*.log 2>/dev/null | head -1 || echo "")
if [ -n "$PHASE5_LOG" ]; then
    log "Phase 5 log: $PHASE5_LOG"
    log "AES-256-GCM (8192B block) results:"
    grep "AES-256-GCM" "$PHASE5_LOG" | awk '{print $NF, "kB/s (8192B)"}' | head -20 | tee -a "$LOG"
else
    log "No Phase 5 log found."
fi

# --- Live comparison: run quick benchmarks on both core types ---
log ""
log "--- Live Quick Comparison: X100 vs A100 ---"
log ""
log "Running sysbench on X100 and A100 for direct comparison..."

if command -v sysbench &>/dev/null; then
    log "[X100] sysbench cpu --threads=1:"
    sysbench cpu --cpu-max-prime=10000 --threads=1 run 2>&1 | grep "events per second" | tee -a "$LOG"

    if command -v ai &>/dev/null; then
        log "[A100] sysbench cpu --threads=1:"
        ai sysbench cpu --cpu-max-prime=10000 --threads=1 run 2>&1 | grep "events per second" | tee -a "$LOG"
    fi
fi

log ""
log "Running openssl AES-256-GCM on X100 and A100..."
log "[X100] AES-256-GCM (8192 bytes):"
openssl speed -evp aes-256-gcm 2>&1 | grep "AES-256-GCM" | tee -a "$LOG"

if command -v ai &>/dev/null; then
    log "[A100] AES-256-GCM (8192 bytes):"
    ai openssl speed -evp aes-256-gcm 2>&1 | grep "AES-256-GCM" | tee -a "$LOG"
fi

# --- Generate summary table ---
log ""
log "=== Summary Table ==="
cat <<'EOF' | tee -a "$LOG"
+---------------------------+------------------+------------------+
| Metric                    | X100 (@2.4GHz)   | A100 (@2.0GHz)   |
+---------------------------+------------------+------------------+
| VLEN                      | 256 bit          | 1024 bit         |
| ISA Profile               | RVA23            | RVA23            |
| CoreMark/MHz              | 6.25             | (see log)        |
| STREAM Triad (1-core)     | (see log)        | (see log)        |
| STREAM Triad (8-core)     | (see log)        | (see log)        |
| Matmul scalar GFLOPS      | (see log)        | (see log)        |
| Matmul RVV GFLOPS         | (see log)        | (see log)        |
| AES-256-GCM (8192B, 1c)   | (see log)        | (see log)        |
+---------------------------+------------------+------------------+
EOF

log ""
log "=== Phase 6 Complete ==="
log "Fill in the table above from individual phase logs."
log "Results saved to: $PHASE6_DIR"
