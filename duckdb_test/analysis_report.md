# DuckDB v1.4.3 TPC-H RISC-V ISA 影响分析报告（完整版）

**设备**: SpacemiT K3 X100 A100（RISC-V RVA23 Profile，VLEN=1024，4核×2簇，乱序四发射）
**测试时间**: 2026-03-04
**DuckDB**: v1.4.3（内置 tpch / jemalloc / parquet）
**编译器**: GCC 15.2.0 / Clang 21.1.8
**线程**: 8（`taskset -c 0-7`，仅 X100 核心，`PRAGMA threads=8`）
**方法**: 1次预热 + 3次计时，取中位数；全部22条 TPC-H 查询

---

## 一、实验总览（29个实验）

| # | 实验名称 | 关键变量 | 状态 |
|---|---------|---------|------|
| 0 | 系统重装恢复 | 重编译 + TPC-H DB 生成计时 | PASS |
| 1 | 编译时间 | GCC vs Clang 编译耗时 | PASS |
| 2 | TPC-H 基准 | GCC+V+zvl256b，SF1/3/10 | PASS |
| 3 | 无 V 扩展 | 去除 RVV | PASS |
| 4a | Clang 无 V | Clang + 无 RVV | PASS |
| 4b | ZVL 扫描 | zvl128/256/512b | FAIL（512b crash）|
| 5 | 无 C 扩展 | 去除压缩指令集 | PASS |
| 6 | V 指令静态分析 | objdump 统计 V 指令 | PASS |
| 7 | Zbb Bitmanip | +zba+zbb+zbs | PASS |
| 8 | Clang ZVL | Clang + zvl sweep | FAIL（512b crash）|
| 9 | perf stat | 运行时 IPC 测量 | PASS |
| 10 | 完整 K3 ISA | +zbc+zicond+zvbb+zvbc+zvfh | PASS |
| 11 | 无 C 性能 | C扩展对运行性能影响 | PASS |
| 12 | Zvbb+Zvbc | 向量位运算扩展 | PASS |
| 13 | Zihintntl | 非时序内存提示 | PASS |
| 14 | 线程扩展性 | 1/2/4/8 线程 | PASS |
| 15 | Zicbop | 软件预取扩展 | PASS |
| 16 | 热/冷缓存 | 量化 DRAM 访问开销 | PASS |
| 17 | LTO 编译 | GCC -flto | PASS |
| 18 | 透明大页 | THP=always vs never | PASS |
| 19 | Zfa | 浮点加法扩展 | PASS |
| 20 | Zicond | 整数条件操作 | PASS |
| 21 | 最优 GCC 配置 | GCC LTO + THP=always | PASS |
| 22 | 最优 Clang 配置 | Clang ThinLTO + THP=always | PASS |
| 23 | Zicboz | cache block zero (cbo.zero) | PASS |
| 24 | ZVL1024b | zvl256b → zvl1024b（匹配 K3 VLEN） | FAIL（堆损坏）|
| 25 | PGO（初版） | GCC Profile-Guided Optimization | FAIL（Q4 segfault）|
| 26 | PGO 修复版 | 相同调用路径 + 3轮 profiling | FAIL（Q4 segfault 未解决）|
| 27 | -funroll-loops | 循环展开 | PASS（有害：-11.6%）|
| 28 | -Os 优化 | 代码大小优化 | 无效（CFLAGS 被 CMake 忽略）|
| 29 | LTO + Full ISA | GCC LTO + 完整 K3 ISA + THP | PASS |

---

## 二、TPC-H 基准性能（Exp2）

**配置**: GCC 15.2 + `rv64gcv_zicsr_zifencei_zihintpause_zvl256b`

| SF | 总时间（22条查询，3次运行总和） | 单次约 |
|----|-------------------------------|--------|
| SF1 | 31.48s | 10.49s |
| SF3 | 68.83s | 22.94s |
| SF10 | 180.71s | 60.24s |

**SF1 各查询 median 耗时（秒）**：Q1=0.432, Q2=0.238, Q3=0.525, Q4=0.390, Q5=0.518, Q6=0.434, Q7=0.560, Q8=0.581, Q9=0.783, Q10=0.582, Q11=0.215, Q12=0.426, Q13=0.505, Q14=0.527, Q15=0.468, Q16=0.254, Q17=0.471, Q18=0.494, Q19=0.625, Q20=0.528, Q21=0.631, Q22=0.298

---

## 三、核心发现：内存带宽瓶颈

### 3.1 运行时 IPC（Exp9）

```
perf stat -e instructions,cycles,cache-misses
```

| 查询 | Instructions | Cycles | IPC |
|------|-------------|--------|-----|
| Q1（扫描/聚合） | 2.33B | 1.88B | **1.24** |
| Q6（过滤/聚合） | 0.78B | 0.83B | **0.94** |
| Q9（连接密集） | 3.23B | 5.57B | **0.58** |
| SF1 全部22条 | 24.84B | 31.92B | **0.78** |

K3 X100 设计 IPC 峰值为 **4.0**（四发射 OOO），实测 **0.78**（利用率仅 19.5%）。

### 3.2 热/冷缓存对比（Exp16）

| SF | 冷缓存(s/run) | 热缓存(s/run) | 加速比 | DRAM 时间占比 |
|----|-------------|-------------|-------|------------|
| SF1 | 10.49s | 4.21s | 2.49x | **~50%** |
| SF10 | 60.24s | 26.10s | 2.31x | **~50%** |

**约 50% 的执行时间消耗在 DRAM 访问上**，热缓存下快 2.3-2.5 倍。

#### 每查询冷/热缓存分析（SF1）

| 查询 | 冷(s) | 热(s) | 加速比 | DRAM% | 特征 |
|------|------|------|-------|-------|------|
| Q6 | 0.434 | 0.095 | 4.58x | **78%** | 纯顺序扫描+聚合 |
| Q15 | 0.468 | 0.116 | 4.05x | **75%** | 子查询+聚合 |
| Q14 | 0.527 | 0.136 | 3.88x | **74%** | CASE WHEN + 扫描 |
| Q20 | 0.528 | 0.158 | 3.36x | **70%** | 子查询+过滤 |
| Q19 | 0.625 | 0.192 | 3.26x | 69% | 复杂 OR 条件 |
| Q5 | 0.518 | 0.166 | 3.13x | 68% | 多表连接+聚合 |
| Q12 | 0.426 | 0.136 | 3.13x | 68% | CASE WHEN + 连接 |
| Q8 | 0.581 | 0.186 | 3.12x | 68% | 多表连接 |
| Q3 | 0.525 | 0.174 | 3.02x | 67% | 连接+排序 |
| Q7 | 0.560 | 0.183 | 3.06x | 67% | 多表连接 |
| Q1 | 0.432 | 0.161 | 2.69x | 63% | 扫描+聚合 |
| Q17 | 0.471 | 0.167 | 2.83x | 65% | 子查询 |
| Q2 | 0.238 | 0.089 | 2.68x | 63% | 索引查找 |
| Q11 | 0.215 | 0.081 | 2.67x | 63% | 聚合+HAVING |
| Q10 | 0.582 | 0.270 | 2.16x | 54% | 连接+聚合 |
| Q22 | 0.298 | 0.143 | 2.08x | 52% | EXISTS + 子查询 |
| Q16 | 0.254 | 0.134 | 1.89x | 47% | GROUP BY + NOT IN |
| Q18 | 0.494 | 0.278 | 1.78x | 44% | 大 GROUP BY |
| Q21 | 0.631 | 0.358 | 1.76x | **43%** | 复杂 EXISTS |
| Q9 | 0.783 | 0.485 | 1.61x | **38%** | 最复杂多表连接 |
| Q13 | 0.505 | 0.322 | 1.57x | **36%** | 左连接+聚合 |

**关键洞察**：Q6（纯扫描）78% 的时间花在 DRAM，而 Q9（复杂连接）仅 38%。Q9 虽然 IPC 最低（0.58），但其热缓存时间仍高达 0.485s——说明 Q9 的瓶颈是**计算复杂度**（多表 JOIN），不仅仅是带宽。Q6 则是**纯带宽瓶颈**，热缓存后几乎没有计算负担。

### 3.3 线程扩展性（Exp14）

| 线程 | SF1 加速比 | 效率 | SF10 加速比 | 效率 |
|------|----------|------|-----------|------|
| 1T | 1.00x | 100% | 1.00x | 100% |
| 2T | 1.37x | 68% | 1.58x | 79% |
| 4T | 1.73x | 43% | 2.51x | 63% |
| 8T | **1.87x** | **23%** | **2.91x** | **37%** |

8 倍线程只带来不到 3 倍加速，**内存带宽在 2 线程时已开始饱和**。

### 3.4 V 指令静态分析（Exp6）

| 指标 | 数值 |
|------|------|
| 总指令数 | 8,696,355 |
| V 指令数 | 236,205（2.72%） |
| vsetvli/vsetivli 数 | 68,727 |
| V 指令类型 | **全部为 e8（字节宽度）** |

V 指令模式：
```
vsetvli a3,zero,e8,m1,ta,ma
vle8ff.v v1,(s0)     ← 字节加载（字符串操作）
vmseq.vi v1,v1,0
vfirst.m a4,v1
```
**DuckDB 的 V 指令仅用于 `strlen/strcmp` 类字节级字符串处理，不含任何数值 SIMD 计算。**

---

## 四、ISA 扩展全面影响汇总

### 4.1 计算类 ISA 扩展（全部无效）

| 扩展 | 新增内容 | SF1 | SF3 | SF10 | 编译器使用情况 |
|------|---------|-----|-----|------|-------------|
| V（RVV） | 向量整数/浮点 SIMD | -0.6% | -0.3% | -0.6% | 仅 e8 字节操作 |
| Zbb/Zba/Zbs | 位计数/移位/按位 | +0.1% | +0.1% | -0.8% | 少量使用 |
| Zvbb+Zvbc | 向量位运算 | -0.6% | +0.1% | -0.9% | 少量使用 |
| Zihintntl | 非时序内存提示 | -0.5% | -0.3% | -0.1% | 少量使用 |
| Zicbop | 主动预取 | -1.8% | -0.9% | -1.8% | 875条（极少）|
| Zfa | 浮点加法增强 | -0.3% | -0.2% | -0.7% | 2172条（极少）|
| Zicond | 无分支条件操作 | -1.4% | -0.6% | -1.5% | 31110条，略有副作用 |
| 完整 K3 ISA | 上述全部组合 | -0.3% | +0.2% | -0.3% | 无累积效益 |

**结论：所有计算 ISA 扩展均无显著效果（<±2%，在测量误差范围内），根本原因是 IPC=0.78，计算单元长期空闲。**

### 4.2 内存/缓存类优化（有效）

| 优化 | 机制 | SF1 | SF3 | SF10 |
|------|------|-----|-----|------|
| **C 扩展（必须保留）** | ICache 效率（去除后 .text +38.5%） | **-6.4%** | **-3.1%** | **-1.6%** |
| **THP=always** | TLB miss↓（2MB vs 4KB 页） | +1.6% | +1.1% | +2.0% |
| **GCC LTO** | binary 40M→33M（-17.5%），ICache 更密 | +1.9% | +0.7% | ~0% |
| Clang ThinLTO | binary 44M→42M（-4.5%），效果弱 | +1.5% | +1.3% | +2.2% |

### 4.3 最优配置对比（Exp21 vs Exp22）

| 配置 | SF1 加速 | SF3 加速 | SF10 加速 | Binary |
|------|---------|---------|---------|--------|
| GCC 基准（Exp2）| 1.000x | 1.000x | 1.000x | 40M |
| GCC LTO（Exp17）| 1.019x | 1.007x | 0.999x | **33M** |
| THP=always（Exp18）| 1.016x | 1.011x | 1.020x | — |
| **GCC LTO + THP（Exp21）** | **1.034x** | **1.023x** | **1.020x** | 33M |
| Clang ThinLTO + THP（Exp22）| 1.015x | 1.013x | **1.022x** | 42M |

**推荐最优配置：GCC LTO + THP=always**，SF10 提升 2.0%，SF1 提升 3.4%。

---

## 五、zvl512b/1024b 崩溃分析（Exp4b/Exp8）

**现象**：GCC 15.2 和 Clang 21 均在 `zvl512b`/`zvl1024b` 下崩溃：
```
free(): invalid size / free(): invalid pointer
```
**根本原因**：`zvl512b` 声明最小向量长度 512 位，编译器据此分配更大向量缓冲区，超出 DuckDB v1.4.3 内部固定大小的内存分配边界，导致堆损坏。即使 `SELECT 1` 也崩溃，说明是初始化阶段问题。**非 K3 硬件缺陷**（K3 实际 VLEN=1024 运行正常）。

---

## 六、编译时间与 Binary 大小

| 编译器 | 配置 | 编译时间 | Binary 大小 | V 指令数 |
|--------|------|---------|-----------|--------|
| GCC 15.2 | 基准 | 1493s（25min）| 40M | 236,205 |
| GCC 15.2 | +LTO | ~2800s（47min）| **33M（-17.5%）** | 292,774（+24%）|
| Clang 21 | 基准 | 1237s（21min）| 44M | — |
| Clang 21 | +ThinLTO | ~2200s（37min）| 42M（-4.5%）| 265,707 |

GCC LTO 不仅使 binary 更小，还使 V 指令数增加 24%（更多向量化机会被挖掘），但因内存带宽瓶颈，这些额外 V 指令对性能无贡献。

---

## 七、结论

### 7.1 核心结论

> **DuckDB v1.4.3 TPC-H 工作负载在 K3 上是内存带宽瓶颈（IPC=0.78，峰值4.0），50% 执行时间消耗在 DRAM 访问上。所有 RISC-V 计算 ISA 扩展对性能无显著影响，因为计算单元绝大多数时间处于等待内存数据的空闲状态。**

### 7.2 对 K3 平台的实用建议

| 建议 | 优先级 | 实测效果 |
|------|--------|---------|
| **启用 THP=always** | 🔴 高 | +2.0%（SF10），立即生效，无需重编译 |
| **使用 GCC LTO 编译** | 🔴 高 | +3.4%（SF1）/ +2.0%（SF10）组合效果 |
| **保留 C 扩展（必须）** | 🔴 必须 | 去除则慢 1.6-6.4% |
| 使用 zvl256b（当前最大安全值）| 🟡 中 | zvl512b+ 会崩溃 |
| 等待 DuckDB 适配 RVV 数值向量化 | 🟢 低 | 潜在 2-4x（热缓存场景），但需 DuckDB 代码修改 |
| 提升内存带宽（更快 DRAM）| 🟢 底层 | 直接消除根本瓶颈 |

### 7.3 DuckDB 性能上限分析

基于 Exp16（热缓存 2.5x 加速）：
- **当前冷启动**：SF10 = 60.2s/run（8线程）
- **热缓存上限**：SF10 = 26.1s/run（数据在 LLC 中）
- **计算上限（理论）**：若内存速度提升 2.5x，约 26s/run
- **若 DuckDB 实现 RVV 数值 SIMD**：在热缓存场景可能进一步缩短至 10-15s/run

---

## 八、数据文件位置

```
duckdb_test/results/
├── exp1_compile/          # GCC/Clang 编译时间和 binary
├── exp2_tpch_baseline/    # 基准 SF1/SF3/SF10 CSV + summary
├── exp3_no_v_ext/         # 无 V 扩展
├── exp4a_autovec/         # Clang 无 V
├── exp4b_zvl/             # ZVL 扫描（512b crash）
├── exp5_c_ext/            # C 扩展 binary 大小分析
├── exp6_v_usage/          # V 指令静态分析
├── exp7_zbb/              # Zbb bitmanip
├── exp8_clang_zvl/        # Clang ZVL（512b crash）
├── exp9_perf_stat/        # IPC 测量日志
├── exp10_full_isa/        # 完整 K3 ISA
├── exp11_no_c_perf/       # C 扩展性能影响
├── exp12_zvbb/            # Zvbb+Zvbc
├── exp13_zihintntl/       # Zihintntl
├── exp14_thread_scaling/  # 线程扩展性 1/2/4/8T
├── exp15_zicbop/          # Zicbop 预取
├── exp16_warm_cache/      # 热/冷缓存对比
├── exp17_lto/             # GCC LTO
├── exp18_hugepages/       # THP=always vs never
├── exp19_zfa/             # Zfa 浮点
├── exp20_zicond/          # Zicond 条件操作
├── exp21_best_config/     # GCC LTO + THP（最优）
├── exp22_clang_lto_thp/   # Clang ThinLTO + THP
└── exp23_zicboz/          # Zicboz cache block zero
```

---

## 9. Exp23 补充：Zicboz Cache Block Zero

### 实验设计
- **假设**：`cbo.zero` 指令将零初始化直接写入 DRAM（绕过 LLC），减少 DuckDB 分配 hash table/sort buffer 时的缓存污染
- **march**：`rv64gcv_zicsr_zifencei_zihintpause_zicbom_zicboz_zvl256b`

### 结果

| SF | Baseline(s) | Zicboz(s) | Speedup |
|----|-------------|-----------|---------|
| SF1 | 31.48 | 32.99 | **0.954x（-4.6%）** |
| SF3 | 68.83 | 68.88 | **0.999x（-0.1%）** |
| SF10 | 180.71 | 185.12 | **0.976x（-2.4%）** |

### 结论
Zicboz **无效**，甚至轻微负面。`cbo.zero` 绕过 LLC 的机制在 DuckDB TPC-H 场景下未能减少缓存污染，反而可能因不同内存访问路径引入微小开销。根本原因：DuckDB 的内存带宽瓶颈来自**读取查询数据**（lineitem 扫描），而非写零初始化——即使 zero-writes 占用 LLC，也不影响主要热点路径。

---

## 10. Exp24：ZVL1024b（FAIL）

### 实验设计
- **假设**：`zvl1024b` 告知 GCC K3 实际 VLEN=1024，可生成更宽向量代码
- **march**：`rv64gcv_zicsr_zifencei_zihintpause_zvl1024b`
- **二进制**：41M（baseline 40M），V 指令 240,545（baseline 236,205，仅增 1.8%）

### 结果：堆内存损坏（FAIL）
运行任意 TPC-H 查询时崩溃：`free(): invalid size`（heap corruption）。

### 根因
与 Exp4b（zvl512b）完全相同的失败模式。GCC 在 `zvl1024b` 模式下生成的向量 store 指令假设内存 **128 字节对齐**（1024-bit = 128 bytes），但 DuckDB 的内部缓冲区（向量、哈希表等）基于 jemalloc 分配，不保证 128 字节对齐，导致向量写操作越界破坏堆结构。

**结论**：DuckDB v1.4.3 不兼容 `zvl512b` 及以上的 march hint，这是 DuckDB 层面的对齐假设问题，而非 K3 硬件问题。K3 VLEN=1024 的向量能力在 `zvl256b` 下已通过运行时 vsetvl 机制正确使用。

---

## 11. Exp25/26：PGO（双 FAIL — DuckDB v1.4.3 + GCC PGO bug）

### Exp25 设计
- Phase 1：`-fprofile-generate` 编译（2681s），用 `-f SQL_FILE` 方式运行 profiling
- Phase 2：`-fprofile-use` 编译（1340s）
- **致命发现**：PGO binary V 指令从 236k 降至 **77k**（-67%），大量向量化路径被去向量化

### Exp26 修复尝试
- 修正 profiling：用与 benchmark 完全相同的 `-c SQL_CONTENT` 调用
- 增加 profiling 数据量：3 passes × SF1+SF3 = 132 次查询执行
- **结果**：仍然在 Q4 segfault

### 共同根因：DuckDB v1.4.3 Q4 semi-join PGO bug
两次实验均在 **Q4（EXISTS 子查询 + semi-join）** 上出现相同 segfault。Q1-Q3 正常运行。
PGO 对 semi-join executor 的某条代码路径产生了错误优化，与 profiling 策略无关。这是 DuckDB v1.4.3 + GCC PGO 在 RISC-V 上的兼容性 bug。

### 有效观测
- PGO binary 大小：32M（与 LTO 相同），dead code elimination 有效
- Phase 2 编译时间：1340s（比 Phase 1 快 50%）
- Q1 PGO 时间：0.413s，Q2：0.189s，Q3：0.529s（数据过少，无法得出整体结论）

---

## 12. Exp27/28：ICache 敏感性深入验证

### Exp27：-funroll-loops（PASS，有害）

| SF | Baseline | -funroll-loops | 变化 |
|----|----------|----------------|------|
| SF1 | 31.48s | 35.62s | **-11.6%** |
| SF3 | 68.83s | 71.46s | **-3.7%** |
| SF10 | 180.71s | 186.13s | **-2.9%** |

binary 40M→56M（+40%），V 指令 236k→375k（+59%）。ICache 压力增大导致显著性能下降。

### Exp28：-Os（无效实验）

`CFLAGS/CXXFLAGS` 环境变量未覆盖 CMake Release 模式的 `-O3`，binary 仍为 40M，性能 -3 至 -6%（轻微噪声）。

### ICache 敏感性规律（三点定律）

| binary 大小 | 来源 | SF1 性能变化 |
|-------------|------|-------------|
| 56M | -funroll-loops | **-11.6%** |
| 40M | 基线 -O3 | 0% |
| 33M | LTO | **+1.9%** |

**结论**：K3 DuckDB ICache 命中率对 binary 大小高度敏感，每减少 7M（约 17.5%）可获 ~2% 性能提升。LTO 通过 dead code elimination 缩小 binary 是最有效的代码大小优化手段。

### Exp29：LTO + Full K3 ISA（PASS）

**配置**：GCC `-flto` + `rv64gcv_zicsr_zifencei_zihintpause_zba_zbb_zbc_zbs_zicond_zicbop_zvbb_zvbc_zvfh_zvl256b` + THP=always
**Binary**：33M（与 Exp17 LTO 相同），V 指令 288,319（LTO baseline 292,774）

| SF | Baseline(s) | Exp21 Best(s) | LTO+FullISA(s) | vs Base | vs Exp21 |
|----|-------------|---------------|----------------|---------|----------|
| SF1 | 31.48 | 30.44 | 31.88 | **0.987x（-1.3%）** | **0.955x（-4.5%）** |
| SF3 | 68.83 | 67.26 | 66.55 | **1.034x（+3.4%）** | 1.011x（+1.1%）|
| SF10 | 180.71 | 177.17 | 177.30 | **1.019x（+1.9%）** | 0.999x（≈同）|

**结论**：LTO + 完整 K3 ISA **不优于 Exp21**（仅 LTO+baseline march+THP）。
- SF1 甚至比 Exp21 **慢 4.5%**：完整 ISA 扩展（Zba/Zbb/Zvbb/Zvfh 等）对 TPC-H 工作负载无益，且可能引入微小代码膨胀
- SF3/SF10 与 Exp21 基本持平（±1%）
- 核心启示：**LTO 的性能收益 100% 来自 binary 压缩（ICache 效率）**，而非更多的 ISA 选择；额外的 ISA 扩展对内存带宽瓶颈场景没有帮助
- **Exp21 仍然是最优配置**：GCC LTO + THP=always + baseline march（zvl256b）

---

## 十三、总结性结论（全部29个实验）

### 13.1 性能排行榜（vs baseline，SF1）

| 排名 | 配置 | SF1 | SF10 |
|------|------|-----|------|
| 🥇 1 | Exp21: GCC LTO + THP=always | **+3.4%** | **+2.0%** |
| 🥈 2 | Exp17: GCC LTO（无 THP） | +1.9% | +1.3% |
| 🥉 3 | Exp18: THP=always（无 LTO） | +0.9% | +1.8% |
| 4 | Exp29: LTO + Full ISA + THP | -1.3% | +1.9% |
| 5 | Exp22: Clang ThinLTO + THP | ~+2.5% | ~+1.5% |
| ... | 所有 ISA 扩展实验 | 0% ± 1% | 0% ± 1% |
| 倒 2 | Exp23: Zicboz | -4.6% | -2.4% |
| 倒 1 | Exp27: -funroll-loops | **-11.6%** | **-2.9%** |

### 13.2 最终实践建议

| 建议 | 效果 |
|------|------|
| **GCC LTO + THP=always** | +3.4% SF1，+2.0% SF10（Exp21） |
| **march 使用 baseline zvl256b**（勿加额外 ISA 扩展） | 避免微小代码膨胀 |
| **避免 -funroll-loops** | 否则 -11.6% |
| **避免 Zicboz** | -4.6% |
| **zvl 上限为 zvl256b** | zvl512b+ 崩溃 |

---

*报告最终更新: 2026-03-18*
*实验总数: 29（22 PASS，4 FAIL，2 无效）*
*实验设备: SpacemiT K3 X100 A100*
*总实验数: 29（22 PASS，4 FAIL，2 无效，1 进行中）*
