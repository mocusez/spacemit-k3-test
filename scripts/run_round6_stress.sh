#!/bin/bash
# Round 6: Long-duration Stress Testing
# Tests system stability under sustained load
#
# Usage: ./run_round6_stress.sh [duration_hours]
#   Default: 1 hour
#   Example: ./run_round6_stress.sh 24 (for 24-hour test)

DURATION_HOURS=${1:-1}
DURATION_SEC=$((DURATION_HOURS * 3600))

RESULT_DIR="$(dirname "$0")/../results/phase_stress"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/stress_${DURATION_HOURS}h_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

log "=== Long-duration Stress Test ==="
log "Duration: $DURATION_HOURS hour(s) ($DURATION_SEC seconds)"
log "Start time: $(date)"
log ""

# Install stress/stress-ng if needed
if ! command -v stress-ng &>/dev/null; then
    log "Installing stress-ng..."
    apt-get update && apt-get install -y stress-ng 2>&1 | tail -5 | tee -a "$LOG"
fi

if ! command -v stress-ng &>/dev/null; then
    log "ERROR: stress-ng installation failed"
    log "Falling back to basic stress test using sysbench"
    USE_SYSBENCH=1
fi

# System state before test
log "--- Pre-test System State ---"
log "Uptime: $(uptime)"
log "Temperature: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | head -1 || echo 'N/A')"
log "Memory:"
free -h | tee -a "$LOG"
log ""

# Start monitoring in background
log "Starting thermal monitoring..."
(
    echo "timestamp,temp_millicelsius,load1,load5,load15" > "$RESULT_DIR/thermal_log_${TIMESTAMP}.csv"
    while true; do
        TEMP=$(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | head -1 || echo "0")
        LOAD=$(uptime | awk -F'load average:' '{print $2}' | tr -d ' ')
        echo "$(date +%s),$TEMP,$LOAD" >> "$RESULT_DIR/thermal_log_${TIMESTAMP}.csv"
        sleep 10
    done
) &
MONITOR_PID=$!

# Run stress test
log "--- Starting Stress Test ---"
END_TIME=$((SECONDS + DURATION_SEC))

if [ -z "$USE_SYSBENCH" ]; then
    log "Using stress-ng with CPU, memory, and IO stress..."
    
    # stress-ng: 16 workers (match core count), various stressors
    timeout $DURATION_SEC stress-ng \
        --cpu 16 --cpu-load 100 \
        --vm 4 --vm-bytes 25% \
        --io 4 \
        --hdd 2 --hdd-bytes 1G \
        --timeout ${DURATION_SEC}s \
        --metrics-brief \
        --log-file "$RESULT_DIR/stress_ng_${TIMESTAMP}.log" \
        2>&1 | tee -a "$LOG" &
    STRESS_PID=$!
    
    # Wait for completion
    wait $STRESS_PID
    STRESS_EXIT=$?
else
    log "Using sysbench fallback..."
    
    # CPU stress on all cores
    for i in $(seq 0 15); do
        taskset -c $i sysbench cpu --cpu-max-prime=100000 run > /dev/null 2>&1 &
    done
    CPU_PIDS=$!
    
    # Memory stress
    sysbench memory --memory-block-size=1M --memory-total-size=0 run > /dev/null 2>&1 &
    MEM_PID=$!
    
    # Wait
    sleep $DURATION_SEC
    
    # Cleanup
    kill $(jobs -p) 2>/dev/null
    wait 2>/dev/null
    STRESS_EXIT=0
fi

# Stop monitoring
kill $MONITOR_PID 2>/dev/null
wait $MONITOR_PID 2>/dev/null

# System state after test
log ""
log "--- Post-test System State ---"
log "End time: $(date)"
log "Uptime: $(uptime)"
log "Temperature: $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | head -1 || echo 'N/A')"
log "Memory:"
free -h | tee -a "$LOG"
log ""

# Check for errors
log "--- Error Check ---"
log "Kernel messages (errors/warnings during test):"
dmesg | tail -1000 | grep -iE "(error|fail|warn|overheat|throttle)" | tail -20 | tee -a "$LOG" || log "No errors found"
log ""

# Summary
log "=== Stress Test Complete ==="
if [ $STRESS_EXIT -eq 0 ] || [ $STRESS_EXIT -eq 124 ]; then  # 124 is timeout exit code
    log "Result: PASSED"
    log "System remained stable for $DURATION_HOURS hour(s)"
else
    log "Result: FAILED (exit code $STRESS_EXIT)"
    log "Stress test encountered errors"
fi

log ""
log "Results:"
log "  Main log: $LOG"
log "  Thermal log: $RESULT_DIR/thermal_log_${TIMESTAMP}.csv"
log "  stress-ng log: $RESULT_DIR/stress_ng_${TIMESTAMP}.log"

# Generate thermal plot data summary
if [ -f "$RESULT_DIR/thermal_log_${TIMESTAMP}.csv" ]; then
    log ""
    log "Temperature statistics:"
    tail -n +2 "$RESULT_DIR/thermal_log_${TIMESTAMP}.csv" | \
        awk -F',' '{sum+=$2; count++; if(min==0||$2<min)min=$2; if($2>max)max=$2} END {print "  Min: "min/1000" C"; print "  Avg: "sum/count/1000" C"; print "  Max: "max/1000" C"}' | tee -a "$LOG"
fi
