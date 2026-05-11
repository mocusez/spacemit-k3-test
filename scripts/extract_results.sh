#!/bin/bash
# extract_results.sh — Parse all phase logs and print a summary table
# Run locally after syncing results from the device, or directly on device.
#
# Usage: ./scripts/extract_results.sh
#        ./scripts/extract_results.sh results/phase2_cpu/phase2_*.log  # specific log

RESULT_DIR="$(cd "$(dirname "$0")/../results" && pwd)"

sep() { printf '%s\n' "---"; }
header() { printf '\n### %s\n' "$*"; }
row() { printf '%-35s %s\n' "$1" "$2"; }

echo "# K3 Test Results Summary"
echo "Generated: $(date)"
echo ""

# ── Phase 2: CoreMark ──────────────────────────────────────────────────────
header "CoreMark"
printf '%-40s %-15s %s\n' "Config" "Score" "Score/MHz"
sep
find "$RESULT_DIR/phase2_cpu" -name "*.log" 2>/dev/null | sort | while read -r f; do
    grep -E "^CoreMark 1\.0" "$f" 2>/dev/null | while read -r line; do
        score=$(echo "$line" | grep -oP '[\d.]+' | head -1)
        flags=$(echo "$line" | grep -oP '(?<=/ ).*(?= /)' | head -1)
        printf '%-40s %-15s\n' "$flags" "$score"
    done
done

# ── Phase 5: Crypto (OpenSSL) ──────────────────────────────────────────────
header "OpenSSL AES-256-GCM (8192-byte blocks)"
printf '%-15s %s\n' "Threads" "kB/s"
sep
find "$RESULT_DIR/phase5_crypto" "$RESULT_DIR/phase_db" -name "*.log" 2>/dev/null \
    | sort | while read -r f; do
    grep "AES-256-GCM" "$f" 2>/dev/null | while read -r line; do
        last=$(echo "$line" | awk '{print $NF}')
        echo "  $last  (from $(basename "$f"))"
    done
done

# ── Phase 3: STREAM ────────────────────────────────────────────────────────
header "STREAM (MB/s)"
printf '%-10s %-12s %-12s %-12s %s\n' "Threads" "Copy" "Scale" "Add" "Triad"
sep
find "$RESULT_DIR/phase3_memory" -name "*.log" 2>/dev/null | sort | while read -r f; do
    copy=$(grep  "^Copy:"  "$f" 2>/dev/null | awk '{print $2}' | tail -1)
    scale=$(grep "^Scale:" "$f" 2>/dev/null | awk '{print $2}' | tail -1)
    add=$(grep   "^Add:"   "$f" 2>/dev/null | awk '{print $2}' | tail -1)
    triad=$(grep "^Triad:" "$f" 2>/dev/null | awk '{print $2}' | tail -1)
    if [ -n "$triad" ]; then
        printf '%-10s %-12s %-12s %-12s %s\n' \
            "$(basename "$f")" "${copy:--}" "${scale:--}" "${add:--}" "${triad:--}"
    fi
done

# ── Phase 4: matmul GFLOPS ────────────────────────────────────────────────
header "Matrix Multiplication GFLOPS"
sep
find "$RESULT_DIR/phase4_vector" -name "*.log" 2>/dev/null | sort | while read -r f; do
    grep -E "Performance:|GFLOPS" "$f" 2>/dev/null | while read -r line; do
        echo "  $(basename "$f"): $line"
    done
done

# ── Phase DB: Redis ────────────────────────────────────────────────────────
header "Redis (ops/sec)"
sep
find "$RESULT_DIR/phase_db" -name "*.log" 2>/dev/null | sort | while read -r f; do
    grep -E "^(SET|GET|INCR|LPUSH|LPOP|SADD)" "$f" 2>/dev/null | head -6 | while read -r line; do
        echo "  $line"
    done
done

# ── Phase DB: pgbench ─────────────────────────────────────────────────────
header "pgbench TPS"
sep
find "$RESULT_DIR/phase_db" -name "*.log" 2>/dev/null | sort | while read -r f; do
    grep "tps = " "$f" 2>/dev/null | while read -r line; do
        echo "  $(basename "$f"): $line"
    done
done

# ── Phase DB: DuckDB TPC-H ────────────────────────────────────────────────
header "DuckDB TPC-H Wall Time"
sep
find "$RESULT_DIR/phase_db" -name "duckdb_*.log" 2>/dev/null | sort | while read -r f; do
    grep "TPC-H.*wall time" "$f" 2>/dev/null | while read -r line; do
        echo "  $line"
    done
done

# ── Phase DB: RocksDB ─────────────────────────────────────────────────────
header "RocksDB ops/sec"
sep
find "$RESULT_DIR/phase_db" -name "rocksdb_*.log" 2>/dev/null | sort | while read -r f; do
    grep -E "(fillseq|fillrandom|readrandom|readseq).*ops/sec" "$f" 2>/dev/null | \
        grep -v "^#" | head -10 | while read -r line; do
        echo "  $line"
    done
done

# ── Phase DB: LMDB ────────────────────────────────────────────────────────
header "LMDB ops/sec"
sep
find "$RESULT_DIR/phase_db" -name "lmdb_*.log" 2>/dev/null | sort | while read -r f; do
    grep "Ops/s:" "$f" 2>/dev/null | while read -r line; do
        echo "  $(basename "$f"): $line"
    done
done

# ── NumPy GFLOPS ──────────────────────────────────────────────────────────
header "NumPy matmul GFLOPS"
sep
find "$RESULT_DIR/phase4_vector" -name "numpy_*.log" 2>/dev/null | sort | while read -r f; do
    grep "GFLOPS" "$f" 2>/dev/null | while read -r line; do
        echo "  $line"
    done
done

# ── FFmpeg fps ────────────────────────────────────────────────────────────
header "FFmpeg encode/decode fps"
sep
find "$RESULT_DIR/phase7_system" -name "ffmpeg_*.log" 2>/dev/null | sort | while read -r f; do
    grep "fps$\|=> .* fps" "$f" 2>/dev/null | while read -r line; do
        echo "  $line"
    done
done

echo ""
echo "---"
echo "To fill in the report, copy numbers above into:"
echo "  $(cd "$(dirname "$0")/.." && pwd)/reports/K3_test_report.md"
