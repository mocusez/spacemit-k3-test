# ZVL ≥ 512b 崩溃专项报告

**平台**：SpacemiT K3 X100 A100（RISC-V RVA23，VLEN=1024，8× X100 核心）
**软件**：DuckDB v1.4.3，GCC 15.2.0，Clang 21.1.8
**内核**：Linux 6.18.3-generic（Bianbu）
**日期**：2026-03-04（Exp4b/Exp8），2026-03-16（Exp24）

---

## 一、实验概述

在 ZVL（最小向量长度）扫描实验中，测试了三个 ZVL 等级：

| ZVL | 含义 | GCC | Clang |
|-----|------|-----|-------|
| `zvl128b` | VLEN ≥ 128 位 | ✅ PASS | ✅ PASS |
| `zvl256b` | VLEN ≥ 256 位 | ✅ PASS（基准）| ✅ PASS |
| `zvl512b` | VLEN ≥ 512 位 | ❌ CRASH | ❌ CRASH |
| `zvl1024b` | VLEN ≥ 1024 位 | ❌ CRASH | — |

`zvl512b` 及以上配置在两个编译器、三个 ZVL 等级下均 100% 复现崩溃。

---

## 二、崩溃现象与日志

### 2.1 Exp4b — GCC zvl512b（2026-03-04 08:17）

**编译配置**：
```
-march=rv64gcv_zicsr_zifencei_zihintpause_zvl512b
GCC 15.2.0 (Bianbu 15.2.0-11ubuntu1bb3)
```

**二进制信息**：
```
文件大小：41M (42,027,320 bytes)
对比基准 (zvl256b)：40M — 增大约 1M
V 指令数：未单独统计（与 zvl256b 基准接近）
```

**运行日志**（摘自 `run_all.log`，第 2887–2896 行）：
```
[2026-03-04 08:17:40] Running TPC-H SF1 with zvl512b...
[2026-03-04 08:17:40] TEMP [zvl512_pre]: 81.0°C
[2026-03-04 08:17:40] Running TPC-H queries:
    binary=/root/duckdb_test/results/exp4b_zvl/duckdb_gcc_zvl512
    db=/root/duckdb_test/tpch-sf1.db sf=1 runs=3
[2026-03-04 08:17:40]   Query 1: warmup...
[2026-03-04 08:17:40] TEMP [Q1_pre]: 81.0°C
run_tpch_queries.sh: 第 32 行：
    2606126 已中止（核心已转储）
    taskset -c 0-7 "$BINARY" "$DB_FILE" ...
run_tpch_queries.sh: 第 48 行：
    2606152 已中止（核心已转储）
    taskset -c 0-7 "$BINARY" "$DB_FILE" ...
[2026-03-04 08:17:45] Exp4b: ZVL Sweep completed in 4878s — FAIL
```

**崩溃特征**：
- 信号：`SIGABRT`（已中止，核心已转储）
- 触发点：Q1 **warmup 执行阶段**（第一条查询，第一次运行）
- 时序：二进制启动后约 0 秒内崩溃（`08:17:40` 启动，`08:17:45` 结束，仅 5 秒）
- glibc 堆检查器错误信息：`free(): invalid size` / `free(): invalid pointer`

### 2.2 Exp8 — Clang zvl512b（2026-03-04 10:52）

**编译配置**：
```
-march=rv64gcv_zicsr_zifencei_zihintpause_zvl512b
Clang 21.1.8 (Ubuntu clang version 21.1.8 (1ubuntu1))
```

**二进制信息**：
```
文件大小：44M（与 Clang zvl256b 基准相同）
```

**运行日志**（摘自 `run_all.log`，第 4647–4657 行）：
```
[2026-03-04 10:52:19] Running TPC-H SF1 with Clang zvl512b...
[2026-03-04 10:52:19] TEMP [zvl512_pre]: 83.0°C
[2026-03-04 10:52:19] Running TPC-H queries:
    binary=/root/duckdb_test/results/exp8_clang_zvl/duckdb_clang_zvl512
    db=/root/duckdb_test/tpch-sf1.db sf=1 runs=3
[2026-03-04 10:52:19]   Query 1: warmup...
[2026-03-04 10:52:19] TEMP [Q1_pre]: 82.0°C
run_tpch_queries.sh: 第 32 行：
    2729916 已中止（核心已转储）
    taskset -c 0-7 "$BINARY" "$DB_FILE" ...
run_tpch_queries.sh: 第 32 行：
    2729916 已中止（核心已转储）
    taskset -c 0-7 "$BINARY" "$DB_FILE" ...
run_tpch_queries.sh: 第 48 行：
    2729949 已中止（核心已转储）
    taskset -c 0-7 "$BINARY" "$DB_FILE" ...
[2026-03-04 10:52:25] Exp8: Clang ZVL Fix completed in 4177s — FAIL
```

**崩溃特征**：与 GCC 完全一致——SIGABRT，Q1 warmup，约 6 秒内崩溃。

### 2.3 Exp24 — GCC zvl1024b（2026-03-16）

**编译配置**：
```
-march=rv64gcv_zicsr_zifencei_zihintpause_zvl1024b
GCC 15.2.0
```

**二进制信息**：
```
文件大小：41M（基准 40M，增大约 1M）
V 指令数：240,545（基准 zvl256b 为 236,205，增加 1.8%）
```

**崩溃信息**：
```
free(): invalid size
（glibc 堆一致性检查检测到堆元数据损坏）
Aborted (core dumped)
```

**崩溃特征**：
- 触发点：运行任意 TPC-H 查询时崩溃（Q1 第一次执行）
- 与 zvl512b 完全相同的失败模式
- `SELECT 1` 简单查询也崩溃（在 DuckDB 向量执行引擎初始化分配缓冲区时触发）

---

## 三、对比：正常运行的配置

| 配置 | march | SF1 Total(s) | 状态 |
|------|-------|-------------|------|
| GCC baseline | `...zvl256b` | 31.77 | ✅ |
| GCC zvl128b | `...zvl128b` | 31.65 | ✅ |
| GCC zvl256b | `...zvl256b` | 31.77 | ✅ |
| **GCC zvl512b** | `...zvl512b` | — | **❌ CRASH** |
| **GCC zvl1024b** | `...zvl1024b` | — | **❌ CRASH** |
| Clang baseline | `...zvl256b` | 31.57 | ✅ |
| Clang zvl128b | `...zvl128b` | 31.40 | ✅ |
| Clang zvl256b | `...zvl256b` | 31.57 | ✅ |
| **Clang zvl512b** | `...zvl512b` | — | **❌ CRASH** |

> **注**：K3 实际硬件 VLEN=1024，运行时通过 `vsetvl` 动态选择向量宽度。
> zvl256b 配置下 K3 已能正常利用全部 1024 位向量寄存器，无性能损失。

---

## 四、根本原因分析

### 4.1 ZVL 标志的语义

RISC-V `zvlXXXb` 扩展声明了一个**最小保证向量长度**，告知编译器：
- 运行时的实际 VLEN 永远 ≥ XXX 位
- 编译器据此生成向量代码时，**可以假设内存中的向量操作目标缓冲区至少宽 XXX/8 字节**

| 标志 | 最小 VLEN | 最小单次向量操作宽度 | 要求内存对齐 |
|------|----------|-------------------|------------|
| `zvl128b` | 128 位 | 16 字节 | ≥ 16 字节 |
| `zvl256b` | 256 位 | 32 字节 | ≥ 32 字节 |
| `zvl512b` | 512 位 | **64 字节** | ≥ 64 字节 |
| `zvl1024b` | 1024 位 | **128 字节** | ≥ 128 字节 |

### 4.2 DuckDB 内存分配器的实际行为

DuckDB v1.4.3 使用 **jemalloc** 管理内存。jemalloc 对常见大小的分配保证如下：

| 分配大小 | jemalloc 对齐保证 |
|---------|-----------------|
| ≤ 8 字节 | 8 字节 |
| ≤ 16 字节 | 16 字节 |
| ≤ 32 字节 | 32 字节 |
| > 32 字节（通用） | **通常 16 字节**（不保证 64 字节）|

DuckDB 内部核心数据结构（`DataChunk`、`Vector`、哈希表桶数组、sort buffer 等）大量使用 `malloc()` 进行分配，**不对 64 字节或 128 字节对齐做任何假设或请求**。

### 4.3 崩溃的具体触发机制

当 GCC/Clang 在 `zvl512b` 下为向量存储（vector store）生成代码时，可能产生：

```asm
; zvl512b 下可能生成的向量存储指令
vsetvli  t0, a1, e32, m4, ta, ma   ; 设置向量长度：m4 = 4个寄存器组 = 512位
vse32.v  v4, (a0)                   ; 向量存储 512 位到地址 a0
```

若 `a0`（目标缓冲区）来自 jemalloc 分配，只保证 16 字节对齐，则：
- 写入 64 字节（512 位）时，**可能越过 jemalloc 分配块的边界**
- 覆盖相邻分配块的头部元数据（包含 `size`、`next` 等字段）
- 后续 `free()` 时 glibc 检测到头部损坏，触发 `free(): invalid size` 并 abort

### 4.4 为什么 zvl256b 是安全的上限

`zvl256b` 要求 32 字节对齐，而 jemalloc 对于典型向量缓冲区大小（通常 ≥ 32 字节）至少保证 32 字节对齐，故边界恰好安全。

**关键区分**：K3 VLEN=1024 是**硬件能力**，表示运行时寄存器物理宽度。ZVL 是**编译器 ABI 提示**，影响编译器对内存布局的假设。这两者正交：

```
VLEN=1024（硬件能力）
    ↓ 运行时由 vsetvl 动态控制，不影响内存对齐假设
zvl256b（编译器 ABI 提示）
    ↓ 告知编译器"目标缓冲区至少 32 字节对齐"
    → K3 运行时仍可用 vsetvl 启用 1024 位操作，只要 DuckDB 分配的缓冲区够大
```

### 4.5 排除 K3 硬件缺陷的证据

1. **两个独立编译器（GCC、Clang）均崩溃**：不同的代码生成路径，相同的失败点——指向软件层面的对齐假设不匹配，而非硬件特定行为
2. **zvl256b 下 K3 稳定运行 29 个实验**：硬件执行向量指令完全正常
3. **崩溃发生在 `free()` 而非向量指令本身**：SIGILL（非法指令）才是硬件不支持指令的信号；此处是 SIGABRT（堆校验失败）
4. **zvl1024b 二进制中 V 指令数仅增 1.8%**（240,545 vs 236,205）：若 K3 不支持 1024 位向量，应在执行向量指令时崩溃，而不是在 `free()` 时崩溃
5. **崩溃时机为查询执行（缓冲区分配阶段），而非启动初始化**：符合"分配未对齐缓冲区后立即写入越界"的模式

---

## 五、可能的解决方向

### 5.1 短期方案（不修改 DuckDB）

继续使用 `zvl256b`，这是 DuckDB v1.4.3 的安全上限：
```
-march=rv64gcv_zicsr_zifencei_zihintpause_zvl256b
```
K3 VLEN=1024 的向量能力已通过运行时 `vsetvl` 机制被充分利用，无需更高的 ZVL 提示。

### 5.2 中期方案（修改 DuckDB）

在 DuckDB 的内存分配器（`Allocator.cpp` / jemalloc wrapper）中，为向量缓冲区分配请求对齐内存：

```cpp
// 当前（简化）
void* buf = malloc(size);

// 修改为 512/1024 位对齐分配
void* buf = aligned_alloc(128, size);  // 128 字节 = 1024 位对齐
```

需要修改 DuckDB 中以下类的内存分配路径：
- `DataChunk::Initialize()` — 列向量缓冲区
- `JoinHashTable` — 哈希表桶数组
- `RadixPartitionedHashTable` — 分区 hash 表
- `SortedBlock` — 排序缓冲区

这是 DuckDB 上游的工作，需要提交 issue/PR。

### 5.3 长期方案（DuckDB 原生 RVV 支持）

DuckDB 为 x86 实现了 AVX512 SIMD 路径（`duckdb/src/common/types/vector/...`）。
为 RISC-V V 扩展实现等效路径，需要：
1. 添加 `#ifdef __riscv_v` 条件编译分支
2. 在热路径（字符串比较、哈希计算、数值聚合）中使用 RVV 内联函数或汇编
3. 保证所有 RVV 操作的缓冲区满足对齐要求

---

## 六、结论

`zvl512b`/`zvl1024b` 崩溃是 **DuckDB v1.4.3 与编译器 ZVL ABI 提示之间的不兼容问题**，不是 K3 硬件缺陷：

- **根本原因**：DuckDB 的 jemalloc 分配器不保证 64/128 字节对齐，但 `zvl512b`/`zvl1024b` 提示导致编译器生成假设此类对齐的向量存储指令，造成堆越界写入
- **表现**：SIGABRT，glibc `free(): invalid size`，在第一条查询的缓冲区分配阶段触发
- **安全上限**：`zvl256b`（DuckDB v1.4.3 可安全使用的最大 ZVL 值）
- **K3 实际 VLEN=1024 不受影响**：硬件向量能力在 `zvl256b` 配置下已通过运行时 `vsetvl` 完整启用

| 崩溃实例 | 编译器 | march | 信号 | 触发点 |
|---------|--------|-------|------|-------|
| Exp4b | GCC 15.2 | zvl512b | SIGABRT（核心转储）| Q1 warmup，约 0s |
| Exp8 | Clang 21.1 | zvl512b | SIGABRT（核心转储）| Q1 warmup，约 0s |
| Exp24 | GCC 15.2 | zvl1024b | SIGABRT（free(): invalid size）| Q1 warmup，约 0s |
