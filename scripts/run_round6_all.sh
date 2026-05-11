#!/bin/bash
# Master script for Round 6: Extended Testing
# Runs all new experimental tests
#
# Usage: ./run_round6_all.sh [test_subset]
#   ./run_round6_all.sh              # Run all Round 6 tests
#   ./run_round6_all.sh power        # Run only power test
#   ./run_round6_all.sh realtime     # Run only realtime test
#   ./run_round6_all.sh mixed        # Run only mixed load test
#   ./run_round6_all.sh io           # Run only IO test
#   ./run_round6_all.sh stress       # Run only stress test
#   ./run_round6_all.sh security     # Run only security test
#   ./run_round6_all.sh container    # Run only container test

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RESULT_DIR="$SCRIPT_DIR/../results"
TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
MASTER_LOG="$RESULT_DIR/round6_master_${TIMESTAMP}.log"

mkdir -p "$RESULT_DIR"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$MASTER_LOG"; }
separator() { log ""; log "========================================"; log "$*"; log "========================================"; }

run_test() {
    local name="$1"
    local script="$2"
    
    separator "Starting: $name"
    
    if [ ! -f "$script" ]; then
        log "ERROR: Script not found: $script"
        return 1
    fi
    
    chmod +x "$script"
    
    if bash "$script" 2>&1 | tee -a "$MASTER_LOG"; then
        log "✓ $name completed"
        return 0
    else
        log "✗ $name failed (exit code $?)"
        return 1
    fi
}

# Determine which tests to run
TESTS=("$@")
if [ ${#TESTS[@]} -eq 0 ]; then
    TESTS=(power realtime mixed io stress security container)
fi

log "=== Round 6: Extended Testing ==="
log "Date: $(date)"
log "Host: $(hostname)"
log "Tests to run: ${TESTS[*]}"
log ""

# Track results
PASS=()
FAIL=()

for test in "${TESTS[@]}"; do
    case "$test" in
        power)
            if run_test "Power & Thermal" "$SCRIPT_DIR/run_round6_power.sh"; then
                PASS+=("power")
            else
                FAIL+=("power")
            fi
            ;;
        realtime)
            if run_test "Real-time Performance" "$SCRIPT_DIR/run_round6_realtime.sh"; then
                PASS+=("realtime")
            else
                FAIL+=("realtime")
            fi
            ;;
        mixed)
            if run_test "Mixed Heterogeneous Load" "$SCRIPT_DIR/run_round6_mixed_load.sh"; then
                PASS+=("mixed")
            else
                FAIL+=("mixed")
            fi
            ;;
        io)
            if run_test "IO Interface Performance" "$SCRIPT_DIR/run_round6_io.sh"; then
                PASS+=("io")
            else
                FAIL+=("io")
            fi
            ;;
        stress)
            log "Note: Stress test runs for 1 hour by default. Use run_round6_stress.sh [hours] for custom duration."
            if run_test "Long-duration Stress (1h)" "$SCRIPT_DIR/run_round6_stress.sh"; then
                PASS+=("stress")
            else
                FAIL+=("stress")
            fi
            ;;
        security)
            if run_test "Security Features" "$SCRIPT_DIR/run_round6_security.sh"; then
                PASS+=("security")
            else
                FAIL+=("security")
            fi
            ;;
        container)
            if run_test "Container & Virtualization" "$SCRIPT_DIR/run_round6_container.sh"; then
                PASS+=("container")
            else
                FAIL+=("container")
            fi
            ;;
        *)
            log "WARNING: Unknown test '$test', skipping"
            ;;
    esac
    log ""
done

# Summary
separator "Round 6 Testing Complete"
log "Passed (${#PASS[@]}): ${PASS[*]:-none}"
log "Failed (${#FAIL[@]}): ${FAIL[*]:-none}"
log ""
log "Master log: $MASTER_LOG"
log ""
log "Individual results in:"
ls -d "$RESULT_DIR"/phase_* 2>/dev/null | while read d; do
    log "  $d"
done
