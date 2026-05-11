#!/bin/bash
# Round 4 — Section 15: 非对称加密性能
# 测量 RSA/ECDH/Ed25519 的 sign/verify/keygen ops/s
# 运行方式: bash run_round4_asymcrypto.sh 2>&1 | tee /root/k3_results/asymcrypto_benchmarks.txt

set -e
OUTDIR="/root/k3_results"
mkdir -p "$OUTDIR"

log() { echo "[$(date +%H:%M:%S)] $*"; }

log "=== Round 4 Section 15: 非对称加密性能 ==="
log "硬件: X100 cpu0-7 @2.4GHz, A100 cpu8-15 @2.0GHz"
log "OpenSSL 版本:"
openssl version
echo ""

# ── Section 15.1: X100 单核 ──────────────────────────────────────────
log "--- 15.1 X100 单核 (cpu0) ---"
echo "=== X100 1T: rsa2048 rsa4096 ecdhp256 ed25519 ==="
taskset -c 0 openssl speed -seconds 5 rsa2048 rsa4096 ecdhp256 ed25519 2>&1
echo ""

# ── Section 15.2: X100 多核 ──────────────────────────────────────────
log "--- 15.2 X100 8核 (cpu0-7, -multi 8) ---"
echo "=== X100 8T: rsa2048 rsa4096 ecdhp256 ed25519 ==="
taskset -c 0-7 openssl speed -seconds 5 -multi 8 rsa2048 rsa4096 ecdhp256 ed25519 2>&1
echo ""

# ── Section 15.3: A100 单核 ──────────────────────────────────────────
log "--- 15.3 A100 单核 (cpu8) ---"
echo "=== A100 1T: rsa2048 rsa4096 ecdhp256 ed25519 ==="
systemd-run --scope --unit=asym-a100-1t-$(date +%s) --property=AllowedCPUs=8-8 \
    openssl speed -seconds 5 rsa2048 rsa4096 ecdhp256 ed25519 2>&1
echo ""

# ── Section 15.4: A100 多核 ──────────────────────────────────────────
log "--- 15.4 A100 8核 (cpu8-15, -multi 8) ---"
echo "=== A100 8T: rsa2048 rsa4096 ecdhp256 ed25519 ==="
systemd-run --scope --unit=asym-a100-8t-$(date +%s) --property=AllowedCPUs=8-15 \
    bash -c 'openssl speed -seconds 5 -multi 8 rsa2048 rsa4096 ecdhp256 ed25519' 2>&1
echo ""

log "=== Section 15 非对称加密测试完成 ==="
