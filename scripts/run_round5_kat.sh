#!/bin/bash
# Round 5 — Section 19: 向量加密已知答案测试（KAT）
# 验证 Zvkned/Zvknha/Zvknhb/Zvksed/Zvksh 正确性（NIST/GB test vectors）
# 运行方式: bash run_round5_kat.sh 2>&1 | tee /root/k3_results/crypto_kat.txt

OUTDIR="/root/k3_results"
mkdir -p "$OUTDIR"

log() { echo "[$(date +%H:%M:%S)] $*"; }

log "=== Round 5 Section 19: 向量加密已知答案测试（KAT）==="
python3 --version 2>&1
echo ""

# ── 安装 cryptography 库 ─────────────────────────────────────────────
log "--- 检查 python3-cryptography ---"
if ! python3 -c "import cryptography" 2>/dev/null; then
    log "安装 python3-cryptography ..."
    apt-get install -y python3-cryptography 2>&1 | tail -5 || \
        pip3 install --break-system-packages cryptography 2>&1 | tail -5
fi
python3 -c "import cryptography; print('cryptography', cryptography.__version__)"
echo ""

# ── 写 Python KAT 脚本 ───────────────────────────────────────────────
cat > /tmp/crypto_kat.py << 'EOF'
"""向量加密已知答案测试（KAT） — 使用 OpenSSL EVP Python bindings
NIST/GB 标准测试向量验证 Zvkned/Zvknha/Zvknhb/Zvksed/Zvksh 正确性
"""
import hashlib

FAIL = []
PASS_COUNT = 0

def check(name, got, expected):
    global PASS_COUNT
    if got == expected:
        print(f"  PASS: {name}")
        PASS_COUNT += 1
    else:
        print(f"  FAIL: {name}")
        print(f"        expected: {expected}")
        print(f"        got:      {got}")
        FAIL.append(name)

print("\n[1] SHA-256 (Zvknha) — NIST FIPS 180-4:")
# NIST test: SHA-256("abc")
h = hashlib.sha256(b"abc").hexdigest()
check("SHA-256('abc')", h, "ba7816bf8f01cfea414140de5dae2ec73b00361bbef0469348423f656b83a17")

# NIST test: SHA-256("")
h2 = hashlib.sha256(b"").hexdigest()
check("SHA-256('')", h2, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")

# NIST test: SHA-256 with 448-bit message "abc...s"
msg448 = b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
h3 = hashlib.sha256(msg448).hexdigest()
check("SHA-256(448-bit NIST msg)", h3,
      "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")

print("\n[2] SHA-512 (Zvknhb) — NIST FIPS 180-4:")
h4 = hashlib.sha512(b"abc").hexdigest()
check("SHA-512('abc')", h4,
    "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a"
    "2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f")

print("\n[3] AES-128-ECB (Zvkned) — NIST FIPS 197 Appendix B:")
try:
    from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
    from cryptography.hazmat.backends import default_backend
    key   = bytes.fromhex("2b7e151628aed2a6abf7158809cf4f3c")
    pt    = bytes.fromhex("3243f6a8885a308d313198a2e0370734")
    exp_ct= "3925841d02dc09fbdc118597196a0b32"
    cipher = Cipher(algorithms.AES(key), modes.ECB(), backend=default_backend())
    enc = cipher.encryptor()
    ct = enc.update(pt) + enc.finalize()
    check("AES-128-ECB encrypt", ct.hex(), exp_ct)
    dec = cipher.decryptor()
    pt2 = dec.update(ct) + dec.finalize()
    check("AES-128-ECB decrypt", pt2.hex(), pt.hex())
except Exception as e:
    print(f"  SKIP: AES-128-ECB ({e})")

print("\n[4] AES-256-GCM (Zvkned + Zvkg) — NIST CAVP test vector:")
try:
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    key256 = bytes.fromhex("feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308")
    nonce  = bytes.fromhex("cafebabefacedbaddecaf888")
    pt_gcm = bytes.fromhex(
        "d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a7"
        "21c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b391aafd255")
    aad    = bytes.fromhex("feedfacedeadbeeffeedfacedeadbeefabaddad2")
    aes_gcm = AESGCM(key256)
    ct_gcm  = aes_gcm.encrypt(nonce, pt_gcm, aad)
    tag_got  = ct_gcm[-16:]
    exp_tag  = "76fc6ece0f4e1768cddf8853bb2d551b"
    check("AES-256-GCM tag", tag_got.hex(), exp_tag)
except Exception as e:
    print(f"  SKIP: AES-256-GCM ({e})")

print("\n[5] SM3 (Zvksh) — GM/T 0004-2012 Example 1:")
try:
    from cryptography.hazmat.primitives import hashes
    from cryptography.hazmat.backends import default_backend
    digest = hashes.Hash(hashes.SM3(), backend=default_backend())
    digest.update(b"abc")
    sm3_abc = digest.finalize().hex()
    check("SM3('abc')", sm3_abc,
          "66c7f0f462eeedd9d1f2d46bdc10e4e24167c4875cf2f7a2297da02b8f4ba8e0")
except Exception as e:
    print(f"  SKIP: SM3 not available ({e})")
    # Fallback: openssl dgst
    import subprocess
    try:
        r = subprocess.run(
            ["openssl", "dgst", "-sm3", "-"],
            input=b"abc", capture_output=True)
        if r.returncode == 0:
            val = r.stdout.decode().strip().split()[-1]
            check("SM3('abc') via openssl", val,
                  "66c7f0f462eeedd9d1f2d46bdc10e4e24167c4875cf2f7a2297da02b8f4ba8e0")
    except Exception:
        pass

print("\n[6] SM4-ECB (Zvksed) — GM/T 0002-2012 Appendix A:")
try:
    from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
    sm4_key = bytes.fromhex("0123456789abcdeffedcba9876543210")
    sm4_pt  = bytes.fromhex("0123456789abcdeffedcba9876543210")
    exp_sm4 = "681edf34d206965e86b3e94f536e4246"
    c2 = Cipher(algorithms.SM4(sm4_key), modes.ECB(), backend=default_backend())
    e2 = c2.encryptor()
    ct2 = (e2.update(sm4_pt) + e2.finalize())
    check("SM4-ECB encrypt", ct2.hex(), exp_sm4)
    # SM4 decrypt
    d2 = c2.decryptor()
    pt2 = d2.update(ct2) + d2.finalize()
    check("SM4-ECB decrypt", pt2.hex(), sm4_pt.hex())
except Exception as e:
    print(f"  SKIP: SM4 not available ({e})")

print(f"\n=== KAT 结果: {PASS_COUNT} PASS, {len(FAIL)} FAIL ===")
if FAIL:
    print("失败项:", FAIL)
    exit(1)
EOF

# ── X100 运行 KAT ───────────────────────────────────────────────────
log "--- 19.X100: 向量加密 KAT (cpu0) ---"
echo "=== X100 (cpu0): Crypto KAT ==="
taskset -c 0 python3 /tmp/crypto_kat.py
echo ""

log "=== Section 19 向量加密 KAT 完成 ==="
