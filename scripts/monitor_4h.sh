#!/bin/bash
# 4-hour continuous monitoring script

START_TIME=$(date +%s)
END_TIME=$((START_TIME + 4 * 3600))
REPORT="/Users/mocus/Code/test-k3/reports/round6_continuous_report.md"

log() { echo "[$(date '+%H:%M:%S')] $*"; }

while [ $(date +%s) -lt $END_TIME ]; do
    CURRENT=$(date +%s)
    ELAPSED=$((CURRENT - START_TIME))
    ELAPSED_MIN=$((ELAPSED / 60))
    REMAINING=$((4 * 60 - ELAPSED_MIN))
    
    log "=== 检查点: ${ELAPSED_MIN}分钟 / 240分钟 ==="
    
    # SSH check
    ssh -p 2225 -o ConnectTimeout=5 root@localhost "
        echo '--- 系统状态 ---' && \
        uptime && \
        echo '--- 温度 ---' && \
        cat /sys/class/thermal/thermal_zone0/temp | awk '{print int(\$1/1000)\"C\"}' && \
        echo '--- 运行测试 ---' && \
        ps aux | grep -E 'stress|sysbench|fio' | grep -v grep | wc -l
    " 2>/dev/null >> /tmp/monitor.log
    
    # Sync results every 30 min
    if [ $((ELAPSED_MIN % 30)) -eq 0 ] && [ $ELAPSED_MIN -gt 0 ]; then
        log "同步结果..."
        rsync -avz --exclude='*.tmp' -e "ssh -p 2225 -o ConnectTimeout=10" \
            root@localhost:~/test-k3/results/ \
            /Users/mocus/Code/test-k3/results/ 2>/dev/null | tail -3
        
        # Update report
        echo "" >> "$REPORT"
        echo "### 更新: ${ELAPSED_MIN}分钟" >> "$REPORT"
        echo "- 时间: $(date '+%H:%M:%S')" >> "$REPORT"
        echo "- 剩余: ${REMAINING}分钟" >> "$REPORT"
        tail -10 /tmp/monitor.log >> "$REPORT"
    fi
    
    # Sleep 5 minutes
    sleep 300
done

log "=== 4小时监控完成 ==="

# Final sync
rsync -avz -e "ssh -p 2225" root@localhost:~/test-k3/results/ /Users/mocus/Code/test-k3/results/

# Generate final summary
cat >> "$REPORT" << EOF

## 最终总结

**测试结束时间**: $(date '+%Y-%m-%d %H:%M:%S')

所有Round 6测试已完成。

EOF

log "报告已更新: $REPORT"
