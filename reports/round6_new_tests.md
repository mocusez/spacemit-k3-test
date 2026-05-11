# Round 6: 扩展实验测试说明

## 概述

Round 6 是针对 SpacemiT K3 芯片的补充测试阶段，专注于以下尚未充分测试的领域：

1. **功耗与温度特性**
2. **实时性能**
3. **异构负载混合**
4. **IO接口性能**
5. **长时间稳定性**
6. **安全特性**
7. **容器与虚拟化**

---

## 测试脚本说明

### 1. 功耗与温度测试 (`run_round6_power.sh`)

**目的**：测量不同负载下的功耗效率和温度变化。

**测试内容**：
- 空闲状态基线（60秒）
- X100 CPU 满载（8核，60秒）
- A100 CPU 满载（8核，60秒）
- 内存带宽负载（60秒）
- 混合负载（CPU + 内存，60秒）

**输出**：
- 温度曲线（CSV格式）
- 功耗读数（如果硬件支持）
- 负载平均值

**注意**：功耗读数需要硬件支持。K3 开发板如果具有电源管理IC（如AXP20x），可以通过 `/sys/class/power_supply/` 读取。

---

### 2. 实时性能测试 (`run_round6_realtime.sh`)

**目的**：评估 RISC-V AIA（高级中断架构）的实时响应能力。

**测试内容**：
- 空闲系统延迟（cyclictest）
- CPU负载下的延迟
- 内存负载下的延迟
- 多线程延迟（8核X100）
- A100延迟测试

**安装依赖**：
```bash
apt install rt-tests
```

**关键指标**：
- Min Latency: 最佳中断响应时间
- Avg Latency: 典型中断响应时间
- Max Latency: 最坏情况（调度抖动）

---

### 3. 异构负载混合测试 (`run_round6_mixed_load.sh`)

**目的**：测试 X100 和 A100 核心同时运行不同工作负载的调度效率。

**测试内容**：
- X100计算 + A100计算（并行CPU负载）
- X100内存带宽 + A100计算
- X100加密 + A100计算
- 跨集群内存访问延迟
- 调度器行为观察

**关键发现点**：
- 混合负载时 X100 vs A100 性能比例变化
- 内存带宽是否共享或独立
- 跨集群内存访问惩罚

---

### 4. IO接口测试 (`run_round6_io.sh`)

**目的**：测试 USB3.0、Ethernet、PCIe等外设性能。

**测试内容**：
- 以太网吞吐量（iperf3）
- USB存储设备性能（如果连接）
- SD/eMMC 随机读写（fio）
- 网络延迟（ping）
- IO调度器设置

**使用说明**：
- 连接USB存储设备后自动检测并测试
- 需要外部 iperf3 服务器进行网络测试
- 需要 root 权限访问 block 设备

---

### 5. 长时间稳定性测试 (`run_round6_stress.sh`)

**目的**：验证系统在高负载下的稳定性。

**测试内容**：
- CPU、内存、IO、硬盘综合压力测试
- 温度监控（每10秒记录）
- 系统资源使用跟踪

**用法**：
```bash
# 默认1小时
./run_round6_stress.sh

# 自定义时长（例如24小时）
./run_round6_stress.sh 24
```

**输出**：
- 测试前后系统状态对比
- 温度统计（最小/平均/最大）
- 内核错误检查

---

### 6. 安全特性测试 (`run_round6_security.sh`)

**目的**：测试 RISC-V 安全扩展（PMP、smepmp等）。

**测试内容**：
- ISA安全扩展检测
- PMP配置信息
- ASLR状态
- mprotect功能测试
- 内核安全特性（SELinux/AppArmor）
- 容器安全能力

**限制**：
- 完整PMP测试需要M-mode访问（固件级别）
- 某些测试需要特定内核配置

---

### 7. 容器与虚拟化测试 (`run_round6_container.sh`)

**目的**：评估 Docker 和 KVM 在 K3 上的性能。

**测试内容**：
- KVM 可用性检查
- Docker 容器启动时间
- 容器内CPU性能对比
- QEMU/KVM 初始化测试
- cgroups 和 namespaces 支持

**依赖安装**：
```bash
apt install docker.io qemu-system-misc
```

---

## 运行方式

### 运行全部 Round 6 测试
```bash
cd ~/test-k3
bash scripts/run_round6_all.sh
```

### 运行单个测试
```bash
bash scripts/run_round6_power.sh
bash scripts/run_round6_realtime.sh
bash scripts/run_round6_mixed_load.sh
bash scripts/run_round6_io.sh
bash scripts/run_round6_stress.sh 2  # 2小时
bash scripts/run_round6_security.sh
bash scripts/run_round6_container.sh
```

### 运行指定子集
```bash
bash scripts/run_round6_all.sh power realtime security
```

---

## 预期结果与解读

### 功耗与温度
- **预期**：X100满载温度 < 85°C，A100温度略低
- **功耗**：典型 5-15W，满载可能 20-30W（取决于具体硬件配置）

### 实时性能
- **优秀**：Max latency < 100μs
- **良好**：Max latency < 500μs
- **一般**：Max latency < 1000μs
- K3的AIA应该提供较好的实时性能

### 异构负载
- X100在混合负载下应保持其单核性能的 90%+
- A100的STREAM带宽优势在混合负载中应更明显

### 长时间稳定性
- 24小时测试无崩溃/错误
- 温度稳定在合理范围内（无持续上升）
- 无内存泄漏（内存使用稳定）

---

## 数据收集

所有测试结果保存在 `results/` 目录：
- `phase_power/` - 功耗温度数据
- `phase_realtime/` - 实时延迟数据
- `phase_mixed_load/` - 混合负载结果
- `phase_io/` - IO性能数据
- `phase_stress/` - 稳定性测试日志
- `phase_security/` - 安全特性信息
- `phase_container/` - 容器虚拟化数据

---

## 注意事项

1. **权限**：部分测试需要 root 权限（IO测试、容器测试）
2. **时间**：stress测试默认1小时，可调整
3. **硬件依赖**：功耗测试需要硬件支持
4. **网络**：IO测试中的网络部分需要外部服务器
5. **中断**：实时测试最好在低负载系统上运行

---

*生成日期：2026-03-18*
*版本：Round 6.0*
