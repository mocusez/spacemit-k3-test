#!/bin/bash
# Final monitoring until 4 hours (until 16:15)

START="12:15"
TARGET="16:15"
LOG="/Users/mocus/Code/test-k3/reports/continuous_update.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

log "=== 最终阶段监控开始 ==="
log "目标结束时间: $TARGET"
log "当前时间: $(date '+%H:%M:%S')"

while [ $(date '+%H:%M' | tr -d ':') -lt 1615 ]; do
    CURRENT=$(date '+%H:%M')
    MINUTES_PAST=$(echo "$(date '+%H') * 60 + $(date '+%M') - 735" | bc)  # 735 = 12*15 + 15
    
    log "--- 检查点: $CURRENT (${MINUTES_PAST}分钟过去) ---"
    
    # SSH check with retry
    for retry in 1 2 3; do
        if ssh -p 2225 -o ConnectTimeout=5 root@localhost "echo OK" 2>/dev/null | grep -q OK; then
            break
        fi
        log "SSH retry $retry..."
        sleep 5
    done
    
    # Get status
    STATUS=$(ssh -p 2225 -o ConnectTimeout=10 root@localhost "
        TEMP=\$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null | awk '{print int(\$1/1000)}')
        LOAD=\$(uptime | awk -F'load average:' '{print \$2}' | awk '{print \$1}' | tr -d ',')
        RUNNING=\$(ps aux | grep -E 'run_round6|stress|container|cyclictest' | grep -v grep | wc -l)
        echo \"\${TEMP}C,负载:\${LOAD},运行:\${RUNNING}\"
    " 2>/dev/null)
    
    if [ -n "$STATUS" ]; then
        log "状态: $STATUS"
    else
        log "⚠️ SSH连接失败"
    fi
    
    # Sync results every 15 minutes
    if [ $(($(date '+%M') % 15)) -eq 0 ]; then
        log "同步结果..."
        rsync -avz --exclude='*.tmp' -e "ssh -p 2225 -o ConnectTimeout=10" \
            root@localhost:~/test-k3/results/ \
            /Users/mocus/Code/test-k3/results/ 2>/dev/null | grep -E '\.log|sending|total' | head -5
    fi
    
    # Update report every 30 minutes
    if [ $(($(date '+%M') % 30)) -eq 0 ] && [ $(date '+%M') -ne 0 ]; then
        cat >> /Users/mocus/Code/test-k3/reports/hourly_update.md << EOF

## $(date '+%H:%M') 更新
- 运行时间: ${MINUTES_PAST}分钟
- 系统状态: ${STATUS:-N/A}
- 检查结果: $(ssh -p 2225 root@localhost "ls ~/test-k3/results/phase_*/" 2>/dev/null | wc -l) 个文件
EOF
    fi
    
    # Sleep 10 minutes
    sleep 600
done

log "=== 4小时测试结束 ==="
log "最终时间: $(date '+%H:%M:%S')"

# Final sync
log "最终同步..."
rsync -avz -e "ssh -p 2225" root@localhost:~/test-k3/results/ /Users/mocus/Code/test-k3/results/ 2>/dev/null | tail -5

log "监控完成"
