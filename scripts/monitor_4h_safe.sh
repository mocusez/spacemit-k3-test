#!/bin/bash
# 4-hour continuous monitoring script with SSH failure detection

START_TIME=$(date +%s)
END_TIME=$((START_TIME + 4 * 3600))
REPORT="/Users/mocus/Code/test-k3/reports/round6_continuous_report.md"
SSH_FAIL_COUNT=0
MAX_SSH_FAILS=3  # 最多允许3次SSH失败

log() { echo "[$(date '+%H:%M:%S')] $*"; }

# 测试SSH连接
test_ssh() {
    ssh -p 2225 -o ConnectTimeout=5 -o StrictHostKeyChecking=no \
        root@localhost "echo 'OK'" 2>/dev/null
}

while [ $(date +%s) -lt $END_TIME ]; do
    CURRENT=$(date +%s)
    ELAPSED=$((CURRENT - START_TIME))
    ELAPSED_MIN=$((ELAPSED / 60))
    REMAINING=$((4 * 60 - ELAPSED_MIN))
    
    # 检查SSH连接
    if [ "$(test_ssh)" != "OK" ]; then
        SSH_FAIL_COUNT=$((SSH_FAIL_COUNT + 1))
        log "⚠️ SSH连接失败 (第 $SSH_FAIL_COUNT 次)"
        
        if [ $SSH_FAIL_COUNT -ge $MAX_SSH_FAILS ]; then
            log "❌ SSH连接失败 $MAX_SSH_FAILS 次，终止任务"
            echo "" >> "$REPORT"
            echo "## ⚠️ 测试异常终止" >> "$REPORT"
            echo "**终止时间**: $(date '+%Y-%m-%d %H:%M:%S')" >> "$REPORT"
            echo "**原因**: SSH连接失败 $MAX_SSH_FAILS 次" >> "$REPORT"
            exit 1
        fi
        
        sleep 60
        continue
    fi
    
    # SSH连接成功，重置失败计数
    SSH_FAIL_COUNT=0
    
    log "=== 检查点: ${ELAPSED_MIN}分钟 / 240分钟 ==="
    
    # 获取系统状态
    STATUS=$(ssh -p 2225 -o ConnectTimeout=10 root@localhost "
        TEMP=\$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null | awk '{print int(\$1/1000)}')
        LOAD=\$(uptime | awk -F'load average:' '{print \$2}' | awk '{print \$1}' | tr -d ',')
        RUNNING=\$(ps aux | grep -E 'stress|sysbench|fio|cyclictest' | grep -v grep | wc -l)
        echo \"TEMP:\${TEMP}C LOAD:\${LOAD} RUNNING:\${RUNNING}\"
    " 2>/dev/null)
    
    if [ -n "$STATUS" ]; then
        log "状态: $STATUS"
        echo "${ELAPSED_MIN}min: $STATUS" >> /tmp/monitor_status.log
    fi
    
    # 每30分钟同步结果
    if [ $((ELAPSED_MIN % 30)) -eq 0 ] && [ $ELAPSED_MIN -gt 0 ]; then
        log "同步结果..."
        SYNC_RESULT=$(rsync -avz --exclude='*.tmp' -e "ssh -p 2225 -o ConnectTimeout=10" \
            root@localhost:~/test-k3/results/ \
            /Users/mocus/Code/test-k3/results/ 2>&1)
        
        if [ $? -eq 0 ]; then
            log "✅ 同步成功"
            echo "" >> "$REPORT"
            echo "### 更新: ${ELAPSED_MIN}分钟" >> "$REPORT"
            echo "- 时间: $(date '+%H:%M:%S')" >> "$REPORT"
            echo "- 状态: $STATUS" >> "$REPORT"
            echo "- 剩余: ${REMAINING}分钟" >> "$REPORT"
        else
            log "⚠️ 同步失败"
        fi
    fi
    
    # 检查测试是否完成（如果没有运行的测试且已运行超过30分钟）
    if [ $ELAPSED_MIN -gt 30 ]; then
        RUNNING_COUNT=$(ssh -p 2225 -o ConnectTimeout=5 root@localhost \
            "ps aux | grep -E 'stress|sysbench|fio|run_round6' | grep -v grep | wc -l" 2>/dev/null)
        
        if [ "$RUNNING_COUNT" = "0" ]; then
            log "ℹ️ 检测到所有测试已完成"
            if [ $ELAPSED_MIN -gt 120 ]; then  # 如果已经运行超过2小时
                log "✅ 测试已完成，提前结束监控"
                break
            fi
        fi
    fi
    
    # 休眠5分钟
    sleep 300
done

log "=== 监控结束 ==="

# 最终同步
FINAL_STATUS=$(test_ssh)
if [ "$FINAL_STATUS" = "OK" ]; then
    rsync -avz -e "ssh -p 2225" root@localhost:~/test-k3/results/ /Users/mocus/Code/test-k3/results/ 2>/dev/null
    log "✅ 最终同步完成"
fi

# 生成报告结尾
cat >> "$REPORT" << EOF

## 测试完成

**结束时间**: $(date '+%Y-%m-%d %H:%M:%S')  
**实际运行**: ${ELAPSED_MIN}分钟

EOF

log "报告已更新: $REPORT"
