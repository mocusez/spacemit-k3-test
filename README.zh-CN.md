# SpacemiT K3 X100/A100 测试仓库

[English](README.md) | 简体中文

本仓库汇集了 SpacemiT K3 / X100 / A100 RISC-V 评测相关的测试脚本、源码片段、生成结果和报告材料。本文档的定位是仓库导航，面向希望快速找到最终报告、补充报告、原始结果或复现实验脚本的 RISC-V 软件开发人员。

## 从这里开始

**主要最终报告：** [`reports/FINAL_REPORT_4HOURS_COMPLETE.md`](reports/FINAL_REPORT_4HOURS_COMPLETE.md)

建议将该文件作为阅读 K3/X100/A100 综合测试报告的主入口。README 只提供导航，不重复展开基准测试结论。

## RISC-V 开发者快速导航

| 如果你想要…… | 请查看 |
| --- | --- |
| 阅读主要最终报告 | [`reports/FINAL_REPORT_4HOURS_COMPLETE.md`](reports/FINAL_REPORT_4HOURS_COMPLETE.md) |
| 浏览最终总结和各轮测试报告 | [`reports/`](reports/) |
| 按阶段查看原始基准测试输出 | [`results/`](results/) |
| 查看或复现实验脚本 | [`scripts/`](scripts/) |
| 查看小型 C/RISC-V 测试程序 | [`src/`](src/) |
| 查看 DuckDB/TPC-H ISA 实验 | [`duckdb_test/`](duckdb_test/) |
| 打开硬件/资料 PDF | [`k3.pdf`](k3.pdf)、[`K3_brief_zh.pdf`](K3_brief_zh.pdf) |

## 仓库结构

```text
.
├── README.md                 # 英文导航 README
├── README.zh-CN.md           # 简体中文导航 README
├── k3.pdf                    # K3 参考 PDF
├── K3_brief_zh.pdf           # K3 中文简版 PDF
├── reports/                  # 最终报告、分轮报告和数据质量说明
├── results/                  # 按测试阶段组织的生成结果
├── scripts/                  # 运行测试阶段和监控任务的 Shell 脚本
├── src/                      # 小型基准/测试源码和 Makefile
└── duckdb_test/              # DuckDB TPC-H 实验、SQL、脚本和结果
```

## 报告导航

### 主报告

- [`reports/FINAL_REPORT_4HOURS_COMPLETE.md`](reports/FINAL_REPORT_4HOURS_COMPLETE.md) — 主要最终报告入口。

### 其他最终报告和总结

- [`reports/FINAL_SUMMARY_ALL_ROUNDS.md`](reports/FINAL_SUMMARY_ALL_ROUNDS.md)
- [`reports/ULTIMATE_FINAL_REPORT_4HOURS.md`](reports/ULTIMATE_FINAL_REPORT_4HOURS.md)
- [`reports/K3_TEST_REPORT_FINAL_ROUND6.md`](reports/K3_TEST_REPORT_FINAL_ROUND6.md)
- [`reports/K3_test_report.md`](reports/K3_test_report.md)

### 分轮报告和质量说明

- [`reports/ROUND7_QUICK_COMPLETE.md`](reports/ROUND7_QUICK_COMPLETE.md)
- [`reports/ROUND7_PROGRESS.md`](reports/ROUND7_PROGRESS.md)
- [`reports/round6_new_tests.md`](reports/round6_new_tests.md)
- [`reports/data_quality_issues.md`](reports/data_quality_issues.md)

### DuckDB / TPC-H 专项报告

- [`duckdb_test/analysis_report.md`](duckdb_test/analysis_report.md)
- [`duckdb_test/zvl_crash_report.md`](duckdb_test/zvl_crash_report.md)
- [`duckdb_test/aim.md`](duckdb_test/aim.md)

## 目录说明

### [`reports/`](reports/)

Markdown 报告和少量报告生成日志。需要阅读人类可读的测试叙述、最终报告或分轮报告时，从这里开始。

### [`results/`](results/)

按阶段归档的基准测试输出，例如 ISA 检查、CPU 和内存基准、向量测试、密码学测试、数据库测试、功耗/温度日志、压力测试以及分轮输出目录。README 不逐个展开这些生成文件。

### [`scripts/`](scripts/)

用于运行基准测试阶段、分轮测试、监控、报告提取以及 DuckDB、FFmpeg、LMDB、NumPy、RocksDB 等专项负载的 Shell 入口脚本。

### [`src/`](src/)

小型源码级测试和基准程序，包括 [`Makefile`](src/Makefile)、LMDB 基准代码、矩阵乘法、BLAS、RVV、位操作和 Zicond 相关测试程序。

### [`duckdb_test/`](duckdb_test/)

DuckDB/TPC-H 实验工作区，包含 TPC-H SQL、实验脚本、生成结果，以及面向 RISC-V ISA 和编译器/配置影响分析的报告。

## 给访问者的提示

- 仓库包含大量生成产物；建议先通过上面的报告导航定位目标，再进入原始日志或结果目录。
- 原始结果按阶段和实验组织，适合在报告引用某个测试区域时进一步核对。
- 实验在 Google Gemini 和 Claude Opus 协助下完成。
- 实验由 SpacemiT 在测试平台通过远程 SSH 操作完成，仅供参考。
- 外部仓库 [https://github.com/sanderjo/SpacemiT-K3-X100-A100](https://github.com/sanderjo/SpacemiT-K3-X100-A100) 也提供了一些可供对照的参考数据。
