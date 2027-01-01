# ModuleUnitCommitmentToolkit.jl 文档中心

本目录参考 [JuMP.jl 官方文档架构](https://jump.dev/JuMP.jl/stable/)，采用 **[Literate.jl](https://fredrikekre.github.io/Literate.jl/) + [Documenter.jl](https://documenter.juliadocs.org/)** 构建完整的中文教程与参考文档：

- 所有包含 Julia 实战代码的教程均以 **Literate.jl 可执行 `.jl` 文件**作为单一事实源（Single Source of Truth）；
- 既可以直接运行 `julia --project=. docs/src/tutorials/.../*.jl`，也可以通过 `docs/make.jl` 一键编译为 Documenter Markdown / HTML 文档站与 Jupyter Notebook (`.ipynb`)。

## 文档导航

### 一、简介 (Introduction)
- [首页与文档导览](src/index.md)
- [我应该使用 ModuleUnitCommitmentToolkit.jl 吗？](src/should_i_use.md)
- [安装与求解器配置指南](src/installation.md)

### 二、教程 (Tutorials — Literate.jl 驱动)
- [教程总览与学习路径](src/tutorials/overview.md)
- **快速入门 (Getting Started)**
  1. [新手入门：第一次 SCUC 求解](src/tutorials/getting_started/getting_started_with_toolkit.md)（[Literate 源码](src/tutorials/getting_started/getting_started_with_toolkit.jl)）
  2. [多源数据加载与 PowerSystems.jl](src/tutorials/getting_started/data_and_powersystems.md)（[Literate 源码](src/tutorials/getting_started/data_and_powersystems.jl)）
  3. [配置体系、校准参数与结果报告](src/tutorials/getting_started/configuration_and_outputs.md)（[Literate 源码](src/tutorials/getting_started/configuration_and_outputs.jl)）
  4. [调试、诊断与性能调优](src/tutorials/getting_started/debugging_and_performance.md)（[Literate 源码](src/tutorials/getting_started/debugging_and_performance.jl)）
- **物理建模 (Modeling)**
  1. [安全约束机组组合与直流潮流网络](src/tutorials/modeling/scuc_and_network.md)（[Literate 源码](src/tutorials/modeling/scuc_and_network.jl)）
  2. [储能系统 (BESS/PSS) 与柔性数据中心](src/tutorials/modeling/storage_and_data_centers.md)（[Literate 源码](src/tutorials/modeling/storage_and_data_centers.jl)）
  3. [频率安全约束与 H–D 频率安全域](src/tutorials/modeling/frequency_security_hd_region.md)（[Literate 源码](src/tutorials/modeling/frequency_security_hd_region.jl)）
- **求解算法 (Algorithms)**
  1. [扩展型基准与多算法统一对比](src/tutorials/algorithms/benchmark_and_comparison.md)（[Literate 源码](src/tutorials/algorithms/benchmark_and_comparison.jl)）
  2. [强化多割 Benders 分解](src/tutorials/algorithms/benders_decomposition.md)（[Literate 源码](src/tutorials/algorithms/benders_decomposition.jl)）
  3. [列与约束生成 (C&CG) 与 Wasserstein DRO](src/tutorials/algorithms/wasserstein_dro_ccg.md)（[Literate 源码](src/tutorials/algorithms/wasserstein_dro_ccg.jl)）
  4. [2×2 正交生产成本模拟 (PCM)](src/tutorials/algorithms/production_cost_modeling.md)（[Literate 源码](src/tutorials/algorithms/production_cost_modeling.jl)）
- **综合应用 (Applications)**
  1. [IEEE 30 节点含风电、调频与数据中心实战](src/tutorials/applications/ieee30_end_to_end.md)（[Literate 源码](src/tutorials/applications/ieee30_end_to_end.jl)）
  2. [本地 Web 控制台与批量实验流](src/tutorials/applications/web_dashboard.md)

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

## 使用 Literate.jl + Documenter.jl 构建文档

### 快捷脚本（推荐，支持任意工作目录与带空格路径）

```bash
# 快速构建 HTML 文档站（首次运行自动初始化 docs/ 环境）
./docs/build_docs.sh

# 构建并在浏览器中自动打开
./docs/build_docs.sh --open

# 构建并启动本地预览服务（http://127.0.0.1:8000，支持站内全文检索）
./docs/build_docs.sh --serve

# 执行全部 Literate 教程嵌入真实求解输出，并导出 Jupyter Notebook (.ipynb)
./docs/build_docs.sh --execute --notebooks
```

### 手动命令

```bash
# 1. 初始化文档环境（仅首次需要）
julia --project=docs -e '
    using Pkg
    Pkg.develop(PackageSpec(path = pwd()))
    Pkg.instantiate()
'

# 2. 快速编译 Markdown 与 HTML 站点（默认不执行求解器）
julia --project=docs docs/make.jl

# 3. 执行全部 Literate 教程并嵌入真实运行输出（需可用求解器）
DOCS_EXECUTE_LITERATE=true julia --project=docs docs/make.jl

# 4. 同步导出 Jupyter Notebook (.ipynb)
DOCS_BUILD_NOTEBOOKS=true julia --project=docs docs/make.jl
```

构建完成后，在浏览器中打开 `docs/build/index.html` 即可浏览完整文档站（`docs/build/` 已列入 `.gitignore`）。

---

## 历史专题文档

项目原有的专题工程笔记继续保留在以下目录中供参考：
- [`docs/guides/`](guides/)：接口速查、运行时配置、PowerSystems 集成与聚类 PCM 工程笔记
- [`docs/algorithms/`](algorithms/)：Wasserstein DRO-CCG 专题说明
- [`docs/benchmarks/`](benchmarks/)：Benders 性能基准记录
- [`docs/development/`](development/)：测试规范、代码审查与 JuliaHub 发布指南
