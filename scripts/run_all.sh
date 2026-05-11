#!/bin/bash
# Master orchestration script — runs all test phases in order
# Usage: ./run_all.sh [phase...]
#   ./run_all.sh              # run all phases
#   ./run_all.sh 1 2 5        # run only selected phases
#   ./run_all.sh db duckdb    # run DB benchmarks only
#
# Run in tmux to survive disconnects:
#   tmux new -s k3test './scripts/run_all.sh | tee results/master.log'
#
# NOTE: individual phase failures are logged and skipped — the suite continues.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LOG_DIR="$SCRIPT_DIR/../results"
TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
MASTER_LOG="$LOG_DIR/run_all_${TIMESTAMP}.log"
mkdir -p "$LOG_DIR"

# Track pass/fail per phase
PASSED=()
FAILED=()
SKIPPED=()

log()       { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$MASTER_LOG"; }
separator() { log ""; log "========================================"; log "$*"; log "========================================"; }

run_phase() {
    local name="$1" script="$2"
    separator "Starting: $name"
    if [ ! -f "$script" ]; then
        log "SKIP: $script not found"
        SKIPPED+=("$name")
        return
    fi
    if [ ! -x "$script" ]; then
        chmod +x "$script"
    fi
    if bash "$script" 2>&1 | tee -a "$MASTER_LOG"; then
        log "DONE: $name ✓"
        PASSED+=("$name")
    else
        log "FAILED: $name ✗ (exit code $?) — continuing with next phase"
        FAILED+=("$name")
    fi
}

# Determine which phases to run
RUN_PHASES=("$@")
if [ ${#RUN_PHASES[@]} -eq 0 ]; then
    RUN_PHASES=(1 2 3 4 5 6 7 db duckdb rocksdb lmdb numpy ffmpeg round6)
fi

log "=== K3 X100/A100 Complete Test Suite ==="
log "Date:   $(date)"
log "Host:   $(hostname)"
log "Phases: ${RUN_PHASES[*]}"
log "Log:    $MASTER_LOG"

# Build test programs — failure is non-fatal
log ""
log "--- Building test programs (src/Makefile) ---"
if [ -f "$SCRIPT_DIR/../src/Makefile" ]; then
    if make -C "$SCRIPT_DIR/../src" all 2>&1 | tee -a "$MASTER_LOG"; then
        log "Build: OK"
    else
        log "Build: some targets failed — individual scripts will handle missing binaries"
    fi
fi

for phase in "${RUN_PHASES[@]}"; do
    case "$phase" in
        1)      run_phase "Phase 1: ISA Extension Verification" "$SCRIPT_DIR/run_phase1.sh" ;;
        2)      run_phase "Phase 2: CPU Benchmarks"             "$SCRIPT_DIR/run_phase2.sh" ;;
        3)      run_phase "Phase 3: Memory Subsystem"           "$SCRIPT_DIR/run_phase3.sh" ;;
        4)      run_phase "Phase 4: Vector Computation"         "$SCRIPT_DIR/run_phase4.sh" ;;
        5)      run_phase "Phase 5: Crypto Performance"         "$SCRIPT_DIR/run_phase5.sh" ;;
        6)      run_phase "Phase 6: X100 vs A100 Summary"       "$SCRIPT_DIR/run_phase6.sh" ;;
        7)      run_phase "Phase 7: System & Storage"           "$SCRIPT_DIR/run_phase7.sh" ;;
        db)     run_phase "Phase DB: SQLite/Redis/pg/sysbench"  "$SCRIPT_DIR/run_phase_db.sh" ;;
        duckdb) run_phase "Phase DuckDB: OLAP TPC-H"            "$SCRIPT_DIR/run_duckdb.sh" ;;
        rocksdb)run_phase "Phase RocksDB: LSM-tree KV"          "$SCRIPT_DIR/run_rocksdb.sh" ;;
        lmdb)   run_phase "Phase LMDB: Memory-mapped B-tree"    "$SCRIPT_DIR/run_lmdb.sh" ;;
        numpy)  run_phase "Phase NumPy: Python scientific stack" "$SCRIPT_DIR/run_numpy.sh" ;;
        ffmpeg) run_phase "Phase FFmpeg: Video Encode/Decode"   "$SCRIPT_DIR/run_ffmpeg.sh" ;;
        round6) run_phase "Round 6: Extended Tests"             "$SCRIPT_DIR/run_round6_all.sh" ;;
        *)      log "WARNING: Unknown phase '$phase', skipping" ; SKIPPED+=("$phase") ;;
    esac
done

# Final summary
separator "Test Suite Complete"
log "PASSED  (${#PASSED[@]}): ${PASSED[*]:-none}"
log "FAILED  (${#FAILED[@]}): ${FAILED[*]:-none}"
log "SKIPPED (${#SKIPPED[@]}): ${SKIPPED[*]:-none}"
log ""
log "Phase logs:"
find "$LOG_DIR" -name "*.log" ! -name "run_all_*" -newer "$MASTER_LOG" 2>/dev/null \
    | sort | while read -r f; do log "  $f"; done || true
log ""
log "Next step: fill in results at:"
log "  $(cd "$SCRIPT_DIR/.." && pwd)/reports/K3_test_report.md"
log ""
log "Or run the extractor:"
log "  $SCRIPT_DIR/extract_results.sh"
