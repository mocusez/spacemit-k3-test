# SpacemiT K3 X100/A100 Test Repository

English | [简体中文](README.zh-CN.md)

This repository collects test scripts, source snippets, generated results, and report artifacts for SpacemiT K3 / X100 / A100 RISC-V evaluation work. It is organized as a navigation index for RISC-V software developers who want to find the final report, supporting reports, raw outputs, or reproduction scripts.

## Start Here

**Main final report:** [`reports/FINAL_REPORT_4HOURS_COMPLETE.md`](reports/FINAL_REPORT_4HOURS_COMPLETE.md)

Use this file as the primary entry point for the overall K3/X100/A100 test report. The README intentionally points to report locations instead of restating benchmark conclusions.

## Quick Navigation for RISC-V Developers

| If you want to... | Go to |
| --- | --- |
| Read the primary final report | [`reports/FINAL_REPORT_4HOURS_COMPLETE.md`](reports/FINAL_REPORT_4HOURS_COMPLETE.md) |
| Browse final summaries and round reports | [`reports/`](reports/) |
| Inspect raw benchmark outputs by phase | [`results/`](results/) |
| Review or rerun benchmark scripts | [`scripts/`](scripts/) |
| Inspect small C/RISC-V test programs | [`src/`](src/) |
| Explore DuckDB/TPC-H ISA experiments | [`duckdb_test/`](duckdb_test/) |
| Open hardware/reference PDFs | [`k3.pdf`](k3.pdf), [`K3_brief_zh.pdf`](K3_brief_zh.pdf) |

## Repository Structure

```text
.
├── README.md                 # English navigation README
├── README.zh-CN.md           # Simplified Chinese navigation README
├── k3.pdf                    # K3 reference PDF
├── K3_brief_zh.pdf           # Chinese K3 brief PDF
├── reports/                  # Human-readable final, round, and quality reports
├── results/                  # Generated benchmark outputs grouped by test phase
├── scripts/                  # Shell scripts for running benchmark phases and monitors
├── src/                      # Small benchmark/test source programs and Makefile
└── duckdb_test/              # DuckDB TPC-H experiments, SQL, scripts, and results
```

## Report Map

### Primary Report

- [`reports/FINAL_REPORT_4HOURS_COMPLETE.md`](reports/FINAL_REPORT_4HOURS_COMPLETE.md) — the main final report entry point.

### Additional Final and Summary Reports

- [`reports/FINAL_SUMMARY_ALL_ROUNDS.md`](reports/FINAL_SUMMARY_ALL_ROUNDS.md)
- [`reports/ULTIMATE_FINAL_REPORT_4HOURS.md`](reports/ULTIMATE_FINAL_REPORT_4HOURS.md)
- [`reports/K3_TEST_REPORT_FINAL_ROUND6.md`](reports/K3_TEST_REPORT_FINAL_ROUND6.md)
- [`reports/K3_test_report.md`](reports/K3_test_report.md)

### Round-Specific and Quality Notes

- [`reports/ROUND7_QUICK_COMPLETE.md`](reports/ROUND7_QUICK_COMPLETE.md)
- [`reports/ROUND7_PROGRESS.md`](reports/ROUND7_PROGRESS.md)
- [`reports/round6_new_tests.md`](reports/round6_new_tests.md)
- [`reports/data_quality_issues.md`](reports/data_quality_issues.md)

### DuckDB / TPC-H Focused Reports

- [`duckdb_test/analysis_report.md`](duckdb_test/analysis_report.md)
- [`duckdb_test/zvl_crash_report.md`](duckdb_test/zvl_crash_report.md)
- [`duckdb_test/aim.md`](duckdb_test/aim.md)

## Directory Guide

### [`reports/`](reports/)

Markdown reports and a small number of report-generation logs. Start here when you need a human-readable test narrative or a final/round-specific report.

### [`results/`](results/)

Generated benchmark outputs grouped by phase, such as ISA checks, CPU and memory benchmarks, vector tests, crypto tests, database tests, power/thermal logs, stress tests, and round-specific output folders. This directory is intentionally not expanded file-by-file in this README.

### [`scripts/`](scripts/)

Shell entry points for running benchmark phases, round-specific tests, monitoring, report extraction, and focused workloads such as DuckDB, FFmpeg, LMDB, NumPy, RocksDB, and related test groups.

### [`src/`](src/)

Small source-level tests and benchmarks, including the [`Makefile`](src/Makefile), LMDB benchmark code, matrix multiplication, BLAS, RVV, bit-manipulation, and Zicond-oriented test programs.

### [`duckdb_test/`](duckdb_test/)

DuckDB/TPC-H experiment workspace. It contains TPC-H SQL files, experiment scripts, generated results, and analysis reports for RISC-V ISA and compiler/configuration investigations.

## Notes for Visitors

- The repository contains generated artifacts; prefer the report map above before drilling into raw logs.
- Raw results are grouped by phase and experiment so they can be inspected when a report references a specific test area.
- The experiments were completed with assistance from Google Gemini and Claude Opus.
- The experiments were run by SpacemiT through remote SSH operations on the test platform and are provided for reference only.
- The external repository [https://github.com/sanderjo/SpacemiT-K3-X100-A100](https://github.com/sanderjo/SpacemiT-K3-X100-A100) also provides reference data for comparison.
