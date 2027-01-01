# ModuleUnitCommitmentToolkit.jl 文档中心

本目录提供参考 [JuMP.jl 官方文档结构](https://jump.dev/JuMP.jl/stable/) 组织的完整中文教程与参考文档，既可以直接在 GitHub / IDE 中阅读 Markdown 源文件，也可以通过 [Documenter.jl](https://documenter.juliadocs.org/) 构建为静态 HTML 文档站。

## 文档导航

### 一、简介 (Introduction)
- [首页与文档导览](src/index.md)
- [我应该使用 ModuleUnitCommitmentToolkit.jl 吗？](src/should_i_use.md)
- [安装与求解器配置指南](src/installation.md)

### 二、教程 (Tutorials)
- [教程总览与学习路径](src/tutorials/overview.md)
- **快速入门 (Getting Started)**
  1. [新手入门：第一次 SCUC 求解](src/tutorials/getting_started/getting_started_with_toolkit.md)
  2. [多源数据加载与 PowerSystems.jl 集成](src/tutorials/getting_started/data_and_powersystems.md)
  3. [配置体系、校准参数与结果报告](src/tutorials/getting_started/configuration_and_outputs.md)
  4. [调试、诊断与性能调优](src/tutorials/getting_started/debugging_and_performance.md)
- **物理建模 (Modeling)**
  1. [安全约束机组组合 (SCUC) 与直流潮流网络](src/tutorials/modeling/scuc_and_network.md)
  2. [储能系统 (BESS/PSS) 与柔性数据中心建模](src/tutorials/modeling/storage_and_data_centers.md)
  3. [频率安全约束与 H–D 频率安全域 (FRSR)](src/tutorials/modeling/frequency_security_hd_region.md)
- **求解算法 (Algorithms)**
  1. [扩展型基准与多算法统一对比](src/tutorials/algorithms/benchmark_and_comparison.md)
  2. [强化多割 Benders 分解](src/tutorials/algorithms/benders_decomposition.md)
  3. [列与约束生成 (C&CG) 与 Wasserstein 分布鲁棒优化 (DRO)](src/tutorials/algorithms/wasserstein_dro_ccg.md)
  4. [2×2 正交生产成本模拟 (PCM)](src/tutorials/algorithms/production_cost_modeling.md)
- **综合应用 (Applications)**
  1. [IEEE 30 节点含风电、调频与数据中心完整实战](src/tutorials/applications/ieee30_end_to_end.md)
  2. [本地 Web 控制台与批量实验工作流](src/tutorials/applications/web_dashboard.md)

### 三、使用手册 (Manual)
- [模型、求解器与统一调度](src/manual/models_and_solvers.md)
- [数据结构与标幺值约定](src/manual/data_and_inputs.md)
- [模块化约束装配与扩展](src/manual/constraints_and_formulation.md)
- [求解结果、调度导出与可视化](src/manual/solutions_and_outputs.md)
- [运行时配置完整手册](src/manual/configuration.md)

### 四、API 参考、背景与开发者文档
- [API 参考手册](src/api/reference.md)
- [数学建模与算法公式参考](src/background/mathematical_formulation.md)
- [架构设计、扩展机制与测试规范](src/developers/extending_and_contributing.md)

---

## 本地构建 HTML 文档（可选）

如果你希望使用 Documenter.jl 生成带侧边栏与搜索功能的本地 HTML 网站：

```bash
julia --project=docs -e '
    using Pkg
    Pkg.develop(PackageSpec(path = pwd()))
    Pkg.instantiate()
'
julia --project=docs docs/make.jl
```

构建完成后，打开 `docs/build/index.html` 即可浏览。

## 历史专题文档

项目原有的专题工程笔记继续保留在以下目录中供参考：
- [`docs/guides/`](guides/)：接口速查、运行时配置、PowerSystems 集成与聚类 PCM 工程笔记
- [`docs/algorithms/`](algorithms/)：Wasserstein DRO-CCG 专题说明
- [`docs/benchmarks/`](benchmarks/)：Benders 性能基准记录
- [`docs/development/`](development/)：测试规范、代码审查与 JuliaHub 发布指南
