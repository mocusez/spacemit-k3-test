#!/bin/bash
# run_all_experiments.sh — Master control script for all DuckDB TPC-H experiments
# Usage: ./run_all_experiments.sh [exp_numbers...]
#   e.g., ./run_all_experiments.sh 1 2 3    — run only experiments 1, 2, 3
#         ./run_all_experiments.sh           — run all experiments (1-5)

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

# ── Parse arguments ──
if [ $# -gt 0 ]; then
    EXPERIMENTS="$*"
else
    EXPERIMENTS="1 2 3 4a 4b 5 6 7 8 9 10 11 12 13 14 15"
fi

GLOBAL_LOG="$RESULT_BASE/run_all.log"
ensure_result_dir "$RESULT_BASE"

log "=== DuckDB TPC-H Experiment Suite ===" | tee -a "$GLOBAL_LOG"
log "Experiments to run: $EXPERIMENTS" | tee -a "$GLOBAL_LOG"
log "Results directory: $RESULT_BASE" | tee -a "$GLOBAL_LOG"

# Recommend tmux
if [ -z "${TMUX:-}" ]; then
    log "WARNING: Not running inside tmux. Long experiments may be interrupted."
    log "Consider: tmux new -s duckdb"
fi

# ── Run experiments ──
declare -A EXP_STATUS

run_experiment() {
    local exp_id="$1"
    local script="$2"
    local name="$3"

    log "────────────────────────────────────────" | tee -a "$GLOBAL_LOG"
    log "Starting $name (exp $exp_id)..." | tee -a "$GLOBAL_LOG"

    local start end elapsed
    start=$(date +%s)

    if bash "$SCRIPT_DIR/$script" 2>&1 | tee -a "$GLOBAL_LOG"; then
        EXP_STATUS[$exp_id]="PASS"
    else
        EXP_STATUS[$exp_id]="FAIL"
    fi

    end=$(date +%s)
    elapsed=$(( end - start ))
    log "$name completed in ${elapsed}s — ${EXP_STATUS[$exp_id]}" | tee -a "$GLOBAL_LOG"
}

for exp in $EXPERIMENTS; do
    case "$exp" in
        1)  run_experiment "1"  "exp1_compile.sh"      "Exp1: Compilation Time" ;;
        2)  run_experiment "2"  "exp2_tpch_baseline.sh" "Exp2: TPC-H Baseline" ;;
        3)  run_experiment "3"  "exp3_no_v_ext.sh"      "Exp3: No V Extension" ;;
        4a) run_experiment "4a" "exp4a_clang_vs_gcc.sh"  "Exp4a: Clang vs GCC" ;;
        4b) run_experiment "4b" "exp4b_zvl_sweep.sh"     "Exp4b: ZVL Sweep" ;;
        5)  run_experiment "5"  "exp5_no_c_ext.sh"           "Exp5: No C Extension" ;;
        6)  run_experiment "6"  "exp6_v_usage_analysis.sh"   "Exp6: V Usage Analysis" ;;
        7)  run_experiment "7"  "exp7_zbb_bitmanip.sh"       "Exp7: Zbb Bitmanip" ;;
        8)  run_experiment "8"  "exp8_clang_zvl_fix.sh"      "Exp8: Clang ZVL Fix" ;;
        9)  run_experiment "9"  "exp9_perf_stat.sh"          "Exp9: Perf Stat" ;;
        10) run_experiment "10" "exp10_full_isa.sh"           "Exp10: Full K3 ISA" ;;
        11) run_experiment "11" "exp11_no_c_perf.sh"         "Exp11: No-C Performance" ;;
        12) run_experiment "12" "exp12_zvbb_perf.sh"         "Exp12: Zvbb+Zvbc" ;;
        13) run_experiment "13" "exp13_zihintntl.sh"         "Exp13: Zihintntl" ;;
        14) run_experiment "14" "exp14_thread_scaling.sh"   "Exp14: Thread Scaling" ;;
        15) run_experiment "15" "exp15_zicbop_prefetch.sh"  "Exp15: Zicbop Prefetch" ;;
        16) run_experiment "16" "exp16_warm_cache.sh"       "Exp16: Warm Cache" ;;
        17) run_experiment "17" "exp17_lto.sh"              "Exp17: LTO" ;;
        18) run_experiment "18" "exp18_hugepages.sh"       "Exp18: Hugepages" ;;
        19) run_experiment "19" "exp19_zfa.sh"             "Exp19: Zfa FP" ;;
        20) run_experiment "20" "exp20_zicond.sh"         "Exp20: Zicond" ;;
        21) run_experiment "21" "exp21_best_config.sh"    "Exp21: Best Config" ;;
        22) run_experiment "22" "exp22_clang_lto_thp.sh" "Exp22: Clang LTO+THP" ;;
        23) run_experiment "23" "exp23_zicboz.sh"       "Exp23: Zicboz" ;;
        *)  log "Unknown experiment: $exp" | tee -a "$GLOBAL_LOG" ;;
    esac
done

# ── Summary ──
log "" | tee -a "$GLOBAL_LOG"
log "════════════════════════════════════════" | tee -a "$GLOBAL_LOG"
log "  Experiment Results Summary" | tee -a "$GLOBAL_LOG"
log "════════════════════════════════════════" | tee -a "$GLOBAL_LOG"
for exp in $EXPERIMENTS; do
    status="${EXP_STATUS[$exp]:-SKIPPED}"
    log "  Exp $exp: $status" | tee -a "$GLOBAL_LOG"
done
log "════════════════════════════════════════" | tee -a "$GLOBAL_LOG"
log "Global log: $GLOBAL_LOG" | tee -a "$GLOBAL_LOG"
log "All done." | tee -a "$GLOBAL_LOG"
