#!/bin/bash
# Round 6: Power and Thermal Analysis
# Measures power consumption and temperature under different workloads
# Requires: power monitoring via /sys/class/power_supply (if available) or external meter
#
# Usage: ./run_round6_power.sh

RESULT_DIR="$(dirname "$0")/../results/phase_power"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/power_thermal_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }
read_temp() {
    local temp_file="/sys/class/thermal/thermal_zone0/temp"
    if [ -f "$temp_file" ]; then
        local temp_raw=$(cat "$temp_file" 2>/dev/null || echo "0")
        echo "scale=3; $temp_raw / 1000" | bc
    else
        echo "N/A"
    fi
}

read_power() {
    # Try different power monitoring interfaces
    local power="N/A"
    
    # Method 1: /sys/class/power_supply (if battery/PWR is exposed)
    if [ -f /sys/class/power_supply/BAT0/power_now ]; then
        power=$(cat /sys/class/power_supply/BAT0/power_now 2>/dev/null)
        [ -n "$power" ] && power=$(echo "scale=3; $power / 1000000" | bc)
    elif [ -f /sys/class/power_supply/axp20x-battery/power_now ]; then
        power=$(cat /sys/class/power_supply/axp20x-battery/power_now 2>/dev/null)
        [ -n "$power" ] && power=$(echo "scale=3; $power / 1000000" | bc)
    fi
    
    # Method 2: voltage * current (if available)
    if [ "$power" = "N/A" ] || [ -z "$power" ]; then
        local voltage="" current=""
        if [ -f /sys/class/power_supply/axp20x-battery/voltage_now ]; then
            voltage=$(cat /sys/class/power_supply/axp20x-battery/voltage_now 2>/dev/null)
            current=$(cat /sys/class/power_supply/axp20x-battery/current_now 2>/dev/null)
            if [ -n "$voltage" ] && [ -n "$current" ]; then
                power=$(echo "scale=3; ($voltage * $current) / 1000000000000" | bc)
            fi
        fi
    fi
    
    echo "${power:-N/A}"
}

monitor_thermal() {
    local duration=$1
    local interval=1
    local elapsed=0
    
    log "--- Thermal Monitoring (${duration}s) ---"
    log "Time(s), Temp(C), Power(W), Load"
    
    while [ $elapsed -lt $duration ]; do
        local temp=$(read_temp)
        local power=$(read_power)
        local load=$(uptime | awk -F'load average:' '{print $2}' | awk '{print $1}' | tr -d ',')
        log "${elapsed}, ${temp}, ${power}, ${load}"
        sleep $interval
        elapsed=$((elapsed + interval))
    done
}

log "=== Power & Thermal Analysis ==="
log "Date: $(date)"
log "Host: $(hostname)"
log "Kernel: $(uname -r)"
log ""

# Check available monitoring interfaces
log "--- Available Sensors ---"
log "Temperature sensors:"
ls /sys/class/thermal/thermal_zone*/temp 2>/dev/null | while read f; do
    log "  $f = $(cat $f 2>/dev/null || echo 'N/A')"
done

log ""
log "Power supplies:"
ls -la /sys/class/power_supply/ 2>/dev/null | tee -a "$LOG" || log "  No power_supply interface"

# Test 1: Idle baseline
log ""
log "=== Test 1: Idle Baseline (60s) ==="
log "Waiting 10s for system to settle..."
sleep 10
monitor_thermal 60

# Test 2: X100 CPU load
log ""
log "=== Test 2: X100 CPU Load (8 cores, 60s) ==="
log "Starting sysbench on X100 cores (0-7)..."
(taskset -c 0-7 sysbench cpu --cpu-max-prime=50000 --time=60 run &) >/dev/null 2>&1
CPU_PID=$!
monitor_thermal 60
kill $CPU_PID 2>/dev/null
wait $CPU_PID 2>/dev/null

# Test 3: A100 CPU load (if proper isolation available)
log ""
log "=== Test 3: A100 CPU Load (8 cores, 60s) ==="
if command -v systemd-run &>/dev/null; then
    log "Starting sysbench on A100 cores (8-15)..."
    systemd-run --scope --property=AllowedCPUs=8-15 -- sysbench cpu --cpu-max-prime=50000 --time=60 run &
    CPU_PID=$!
    monitor_thermal 60
    kill $CPU_PID 2>/dev/null
    wait $CPU_PID 2>/dev/null
else
    log "systemd-run not available, skipping A100 test"
fi

# Test 4: Memory bandwidth load
log ""
log "=== Test 4: Memory Bandwidth Load (STREAM-like, 60s) ==="
log "Starting memory stress..."
(
    cd /tmp
    # Create a simple memory bandwidth test if stream is not available
    taskset -c 0-7 sh -c '
        while true; do
            dd if=/dev/zero of=/tmp/memtest bs=1M count=512 2>/dev/null
            dd if=/tmp/memtest of=/dev/null bs=1M 2>/dev/null
        done
    ' &
)
DD_PID=$!
monitor_thermal 60
kill $DD_PID 2>/dev/null
wait $DD_PID 2>/dev/null
rm -f /tmp/memtest

# Test 5: Combined load (CPU + Memory)
log ""
log "=== Test 5: Combined Load (CPU + Memory, 60s) ==="
(taskset -c 0-3 sysbench cpu --cpu-max-prime=50000 --time=60 run &) >/dev/null 2>&1
CPU_PID1=$!
systemd-run --scope --property=AllowedCPUs=4-7 -- sysbench cpu --cpu-max-prime=50000 --time=60 run &>/dev/null &
CPU_PID2=$!
monitor_thermal 60
kill $CPU_PID1 $CPU_PID2 2>/dev/null
wait $CPU_PID1 $CPU_PID2 2>/dev/null

# Summary
log ""
log "=== Power & Thermal Analysis Complete ==="
log "Results: $LOG"
log ""
log "Note: If power readings show 'N/A', external power meter is required."
log "Thermal data is always available via thermal_zone sensors."
