#!/bin/bash
# exp6_v_usage_analysis.sh — Experiment 6: Static analysis of V instruction usage in DuckDB binaries
# Checks whether GCC/Clang actually emit RVV instructions in compiled DuckDB
# This explains why V extension shows negligible TPC-H performance impact

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

RESULT_DIR="$RESULT_BASE/exp6_v_usage"
ensure_result_dir "$RESULT_DIR"

LOG_FILE="$RESULT_DIR/v_usage_analysis.log"

log "=== Experiment 6: V Instruction Usage Analysis ==="

BINARY_GCC_V="$RESULT_BASE/exp1_compile/duckdb_gcc_full"
BINARY_GCC_NOV="$RESULT_BASE/exp3_no_v_ext/duckdb_gcc_no_v"
BINARY_CLANG_V="$RESULT_BASE/exp1_compile/duckdb_clang_full"

{
    echo "=== Experiment 6: RVV Instruction Usage Static Analysis ==="
    echo "Date: $(date)"
    echo "Purpose: Verify whether DuckDB binaries actually use RISC-V V instructions"
    echo "Context: V extension showed <1% TPC-H performance improvement — why?"
    echo ""

    # RVV instruction prefixes/patterns in objdump output
    # V instructions start with: vl, vs, vadd, vsub, vmul, vfadd, vset, etc.
    V_PATTERN='^\s+[0-9a-f]+:\s+[0-9a-f ]+\s+v[lsafmdorxe]'
    V_SIMPLE='\bv[lsafmdorxe][a-z]'

    for BINARY in "$BINARY_GCC_V" "$BINARY_GCC_NOV" "$BINARY_CLANG_V"; do
        if [ ! -f "$BINARY" ]; then
            echo "--- $(basename $BINARY): NOT FOUND ---"
            continue
        fi
        echo "=== Binary: $BINARY ==="
        echo "Size: $(ls -lh "$BINARY" | awk '{print $5}')"
        echo ""

        # Count V instructions via objdump disassembly
        echo "--- Counting RVV instructions (objdump -d) ---"
        V_COUNT=$(objdump -d "$BINARY" 2>/dev/null | grep -cE '^\s+[0-9a-f]+:\s+[0-9a-f ]+\s+v[slafmdiorxe]' || echo 0)
        TOTAL_INSN=$(objdump -d "$BINARY" 2>/dev/null | grep -cE '^\s+[0-9a-f]+:\s+[0-9a-f]+' || echo 0)
        echo "Total instructions: $TOTAL_INSN"
        echo "V instructions: $V_COUNT"
        if [ "$TOTAL_INSN" -gt 0 ] 2>/dev/null && [ "$V_COUNT" -ge 0 ] 2>/dev/null; then
            pct=$(echo "scale=4; $V_COUNT * 100 / $TOTAL_INSN" | bc 2>/dev/null || echo "N/A")
            echo "V instruction ratio: ${pct}%"
        fi
        echo ""

        # Sample V instructions found
        echo "--- Sample V instructions (first 20) ---"
        objdump -d "$BINARY" 2>/dev/null | grep -E '^\s+[0-9a-f]+:\s+[0-9a-f ]+\s+v[slafmdiorxe]' | head -20 || echo "(none found)"
        echo ""

        # Check vsetvli specifically (sets vector length — fundamental to RVV use)
        VSETVLI=$(objdump -d "$BINARY" 2>/dev/null | grep -c 'vsetvli\|vsetivli' || echo 0)
        echo "vsetvli/vsetivli count: $VSETVLI (fundamental RVV setup instruction)"
        echo ""

        # Check sections that contain V code
        echo "--- Top functions with V instructions ---"
        objdump -d "$BINARY" 2>/dev/null | awk '
            /^[0-9a-f]+ <.*>:/ { func=$0 }
            /v[slafmdiorxe]/ { print func; func="" }
        ' | grep -v '^$' | sort -u | head -20 || echo "(none found)"
        echo ""
        echo "============================================================"
        echo ""
    done

    # Summary comparison
    echo "=== Summary ==="
    echo "Hypothesis: If V_COUNT ≈ 0, GCC/Clang auto-vectorization did not generate RVV code"
    echo "for DuckDB's hot paths — explaining the <1% performance difference."
    echo ""
    echo "Possible reasons:"
    echo "1. DuckDB uses its own runtime SIMD dispatch (x86 SSE/AVX paths, not RISC-V V)"
    echo "2. DuckDB code structure prevents auto-vectorization (complex loops, pointer aliasing)"
    echo "3. GCC/Clang need explicit hints or intrinsics for V extension"

} > "$LOG_FILE" 2>&1

log "Experiment 6 complete. Results: $LOG_FILE"
cat "$LOG_FILE"
