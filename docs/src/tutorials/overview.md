# 教程总览 (Tutorials Overview)

欢迎来到 **ModuleUnitCommitmentToolkit.jl** 教程库！本部分参照 [JuMP.jl Tutorials](https://jump.dev/JuMP.jl/stable/tutorials/getting_started/introduction/) 的渐进式设计思路，将全部学习内容划分为四大模块：**快速入门**、**物理建模**、**求解算法**与**综合应用**。

## 推荐学习路径

### 路径 A：零基础快速上手（约 30 分钟）
如果你是第一次接触本工具包，请严格按顺序阅读以下四篇入门教程：

1. [新手入门：第一次 SCUC 求解](getting_started/getting_started_with_toolkit.md) — 掌握 `solve_uc`、`UCSolveRequest`、`SolverOptions` 与 `UCSolveResult`。
2. [多源数据加载与 PowerSystems.jl](getting_started/data_and_powersystems.md) — 学会读取 Excel、`PowerSystems.jl` 标准算例库与扩展 CSV 目录。
3. [配置体系、校准参数与结果报告](getting_started/configuration_and_outputs.md) — 理解 `runtime_config.toml`、`calibration` 作用域、`verbosity` 分级输出与结构化 CSV 产物。
4. [调试、诊断与性能调优](getting_started/debugging_and_performance.md) — 解决不可行问题、收敛缓慢与大规模算例调参难题。

### 路径 B：面向新型电力系统物理建模
适合研究电网阻塞、储能、柔性负荷与高比例新能源频率稳定性的读者：

- [安全约束机组组合与直流潮流网络](modeling/scuc_and_network.md)
- [储能系统 (BESS/PSS) 与柔性数据中心](modeling/storage_and_data_centers.md)
- [频率安全约束与 H–D 频率安全域](modeling/frequency_security_hd_region.md)

### 路径 C：面向大规模优化与分解算法研究
适合研究两阶段随机规划、分布鲁棒优化与长周期生产成本模拟加速的读者：

- [扩展型基准与多算法统一对比](algorithms/benchmark_and_comparison.md)
- [强化多割 Benders 分解](algorithms/benders_decomposition.md)
- [列与约束生成 (C&CG) 与 Wasserstein DRO](algorithms/wasserstein_dro_ccg.md)
- [2×2 正交生产成本模拟 (PCM)](algorithms/production_cost_modeling.md)

### 路径 D：完整工程实战与可视化交互
- [IEEE 30 节点含风电、调频与数据中心实战](applications/ieee30_end_to_end.md)
- [本地 Web 控制台与批量实验流](applications/web_dashboard.md)

## 与仓库示例脚本的对应关系

仓库的 `examples/unified_api/` 目录中提供了与本教程配套的可直接运行脚本：

| 教程主题 | 对应可运行脚本 |
| --- | --- |
| 第一次 SCUC 求解 | `examples/unified_api/01_excel_single_solve.jl` |
| 数据加载与 `UCInputSpec` | `examples/unified_api/02_input_spec_and_data.jl` |
| 三算法同口径对比 | `examples/unified_api/03_three_algorithm_comparison.jl` |
| 原生 PowerSystems 求解 | `examples/unified_api/04_powersystems_native.jl` |
| Benders 命名接口与底层调试 | `examples/unified_api/05_benders_named_setup.jl` |
| PowerSystems 标准算例目录 | `examples/unified_api/06_powersystems_case_catalog.jl` |
| IEEE 30 节点综合实战 | `examples/unified_api/07_ieee30_frequency_datacenter_uc.jl` |
| 2×2 PCM 对比与基准测试 | `tools/pcm/main.jl`、`tools/pcm/benchmark/run_suite.jl` |
