#!/bin/bash
# Phase 5: Crypto Performance Deep Test
# Run on the K3 device via SSH
set -euo pipefail

RESULT_DIR="$(dirname "$0")/../results/phase5_crypto"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/phase5_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }
record_temp() { echo "Temperature: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null || echo 'N/A')" | tee -a "$LOG"; }

log "=== Phase 5: Crypto Performance Deep Test ==="
log "Host: $(hostname), Date: $(date)"
log "OpenSSL version: $(openssl version)"
record_temp

# Algorithm list
ALGORITHMS=(
    "aes-128-gcm"
    "aes-256-gcm"
    "aes-256-cbc"
    "chacha20-poly1305"
    "sha256"
    "sha512"
    "sm3"
    "sm4-cbc"
)

# --- 1. Full Algorithm Matrix (X100, single core) ---
log ""
log "--- 1. Full Algorithm Matrix (X100, single core) ---"

for algo in "${ALGORITHMS[@]}"; do
    log ""
    log "[X100] openssl speed -evp $algo:"
    openssl speed -evp "$algo" 2>&1 | tee -a "$LOG"
done

# --- 2. X100 vs A100 Single Core ---
log ""
log "--- 2. X100 vs A100 Single Core Comparison ---"

KEY_ALGOS=("aes-256-gcm" "sha256" "sm4-cbc" "chacha20-poly1305")

if command -v ai &>/dev/null; then
    for algo in "${KEY_ALGOS[@]}"; do
        log ""
        log "[A100] openssl speed -evp $algo:"
        ai openssl speed -evp "$algo" 2>&1 | tee -a "$LOG"
    done
else
    log "WARNING: 'ai' command not found, skipping A100 tests"
fi

# --- 3. Vector Crypto Acceleration Quantification ---
log ""
log "--- 3. Vector Crypto Acceleration Quantification ---"
log "Testing with OPENSSL_riscvcap='' to disable hardware acceleration"

for algo in "${KEY_ALGOS[@]}"; do
    log ""
    log "[X100 NO-ACCEL] openssl speed -evp $algo (vector crypto disabled):"
    OPENSSL_riscvcap="" openssl speed -evp "$algo" 2>&1 | tee -a "$LOG"
done

# --- 4. Multi-core Scaling ---
log ""
log "--- 4. Multi-core Crypto Scaling ---"

for threads in 1 4 8; do
    log ""
    log "[X100] openssl speed -multi $threads -evp aes-256-gcm:"
    openssl speed -multi $threads -evp aes-256-gcm 2>&1 | tee -a "$LOG"
done

record_temp
log ""
log "=== Phase 5 Complete ==="
log "Results saved to: $RESULT_DIR"
