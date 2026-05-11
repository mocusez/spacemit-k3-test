#!/bin/bash
# Auto-report generator for 4-hour continuous testing
# Runs in background, collects results every 10 minutes

START_TIME=$(date +%s)
END_TIME=$((START_TIME + 4 * 3600))  # 4 hours
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPORT_DIR="$SCRIPT_DIR/../reports"
RESULTS_DIR="$SCRIPT_DIR/../results"
REPORT_FILE="$REPORT_DIR/auto_report_$(date +%Y%m%d_%H%M%S).md"

mkdir -p "$REPORT_DIR"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$REPORT_DIR/auto_report.log"; }

# Initial report header
cat > "$REPORT_FILE" << EOF
# K3 Round 6 自动化测试报告

**开始时间**: $(date '+%Y-%m-%d %H:%M:%S')  
**计划结束**: $(date -d "@$END_TIME" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date -r $END_TIME '+%Y-%m-%d %H:%M:%S')  
**测试设备**: SpacemiT K3 X100/A100

---

## 测试进度跟踪

| 时间 | 已运行 | 已完成测试 | 状态 |
|------|--------|------------|------|
| $(date '+%H:%M') | 0分钟 | 初始化 | 🟢 运行中 |

EOF

log "Auto-report started. Will run for 4 hours."
log "Report file: $REPORT_FILE"

ITERATION=0
while [ $(date +%s) -lt $END_TIME ]; do
    ITERATION=$((ITERATION + 1))
    CURRENT_TIME=$(date +%s)
    ELAPSED=$((CURRENT_TIME - START_TIME))
    ELAPSED_MIN=$((ELAPSED / 60))
    
    log "=== Iteration $ITERATION (${ELAPSED_MIN} min elapsed) ==="
    
    # Check running processes
    ssh -p 2225 -o ConnectTimeout=5 root@localhost "ps aux | grep -E 'run_round6|sysbench|fio|stress' | grep -v grep | wc -l" 2>/dev/null > /tmp/running_tests.txt
    RUNNING_TESTS=$(cat /tmp/running_tests.txt 2>/dev/null || echo "0")
    
    # Collect results summary
    ssh -p 2225 -o ConnectTimeout=5 root@localhost "cd ~/test-k3/results && ls -la phase_*/ 2>/dev/null | grep -E '^-.*\.log' | wc -l" 2>/dev/null > /tmp/result_count.txt
    RESULT_COUNT=$(cat /tmp/result_count.txt 2>/dev/null || echo "0")
    
    # Get latest temperature
    ssh -p 2225 -o ConnectTimeout=5 root@localhost "cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null | awk '{print \$1/1000}'" 2>/dev/null > /tmp/temp.txt
    TEMP=$(cat /tmp/temp.txt 2>/dev/null || echo "N/A")
    
    # Update report
    cat >> "$REPORT_FILE" << EOF
| $(date '+%H:%M') | ${ELAPSED_MIN}分钟 | $RESULT_COUNT 个结果文件 | 🌡️ ${TEMP}°C |

EOF
    
    # Check disk space on remote
    ssh -p 2225 -o ConnectTimeout=5 root@localhost "df -h /root | tail -1" 2>/dev/null >> "$REPORT_FILE"
    
    # Every 30 minutes, do a full result sync
    if [ $((ITERATION % 3)) -eq 0 ]; then
        log "Syncing results..."
        rsync -avz --exclude='*.tmp' -e "ssh -p 2225 -o ConnectTimeout=10" root@localhost:~/test-k3/results/ "$RESULTS_DIR/" 2>/dev/null | tail -5 >> "$REPORT_DIR/auto_report.log"
    fi
    
    log "Running tests: $RUNNING_TESTS, Results: $RESULT_COUNT, Temp: ${TEMP}°C"
    
    # Sleep for 10 minutes
    sleep 600
done

log "4-hour testing period completed!"

# Final sync
rsync -avz -e "ssh -p 2225" root@localhost:~/test-k3/results/ "$RESULTS_DIR/" 2>/dev/null

cat >> "$REPORT_FILE" << EOF

## 测试完成

**结束时间**: $(date '+%Y-%m-%d %H:%M:%S')  
**总运行时间**: 4小时

---
EOF

log "Auto-report complete: $REPORT_FILE"
