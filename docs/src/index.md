# 简介 (Introduction)

欢迎使用 **ModuleUnitCommitmentToolkit.jl** 文档！

## 什么是 ModuleUnitCommitmentToolkit.jl？

`ModuleUnitCommitmentToolkit.jl` 是一个基于 [Julia](https://julialang.org/) 和 [JuMP.jl](https://jump.dev/JuMP.jl/stable/) 构建的工业级电力系统**安全约束机组组合 (SCUC)** 与**生产成本模拟 (PCM)** 统一工具包（当前版本 `v1.14.1`）。

它通过一套统一、线程安全的声明式接口 `solve_uc`，将多源电力系统数据接入、模块化物理约束库、四大核心优化算法族以及自动化报告导出整合在同一套工程框架中：

| 算法族 | 选择器 (`algorithm`) | 核心求解能力 |
| --- | --- | --- |
| **扩展型基准 (Benchmark)** | `:benchmark` | 全场景确定性等价 SCUC 基准求解（支持可选 Wasserstein DRO 概率分布） |
| **强化多割 Benders 分解** | `:benders` | 两阶段随机 SCUC 多割分解，集成**分组 Jensen 加强割**、**单调频率启停逻辑割**与储能状态割 |
| **列与约束生成 (DRO-C&CG)** | `:ccg` | 动态分离最恶劣风电场景的 C&CG 算法，支持经验分布与 **Wasserstein 模糊集**分布鲁棒优化 |
| **2×2 正交生产成本模拟 (PCM)** | `:pcm_standard` / `:pcm_clustered` / `:pcm_adaptive_overlap` / `:pcm_clustered_adaptive` / `:pcm_integrated` | **单机 / 同质聚类 × 固定滚动 / CART 自适应交叠**正交长周期模拟，外加全时域基准对照 |

下面是一个最小可运行示例：

```julia
using ModuleUnitCommitmentToolkit

result = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    solver_options = SolverOptions(mip_gap = 0.01, threads = 4, silent = true),
    calibration = (
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
        BENCHMARK_UC_USE_DRO = false,
    ),
    output_dir = "output/quickstart",
    verbosity = :summary,
)

println("求解状态: ", result.status)
println("目标函数值: ", result.objective)
println("运行耗时 (s): ", result.runtime_seconds)
println("结果目录: ", result.output_dir)
```

!!! tip "不确定是否适合你的课题或工程？"
    请先阅读 [我应该使用本工具包吗？](should_i_use.md) 以了解本工具包的适用边界与核心优势。

## 快速上手资源

推荐按以下顺序开启你的学习之旅：

1. 阅读 [安装指南](installation.md)，完成 Julia 环境、依赖包与 Gurobi / HiGHS / GLPK 求解器的安装验证。
2. 跟随 [新手入门：第一次 SCUC 求解](tutorials/getting_started/getting_started_with_toolkit.md) 跑通第一个优化模型并解读输出报告。
3. 通过 [多源数据加载与 PowerSystems.jl](tutorials/getting_started/data_and_powersystems.md) 学习如何加载 Excel 算例与 IEEE 6/14/24/30/118 节点标准系统。
4. 根据你的研究方向，直接进入：
   - **高比例新能源调频与新型负荷**：[频率安全约束与 H–D 频率安全域](tutorials/modeling/frequency_security_hd_region.md)、[储能系统与柔性数据中心](tutorials/modeling/storage_and_data_centers.md)
   - **大规模随机/分布鲁棒分解**：[强化多割 Benders 分解](tutorials/algorithms/benders_decomposition.md)、[C&CG 与 Wasserstein DRO](tutorials/algorithms/wasserstein_dro_ccg.md)
   - **多日/周/年生产成本模拟**：[2×2 正交生产成本模拟 (PCM)](tutorials/algorithms/production_cost_modeling.md)

## 文档结构说明

参照 [JuMP.jl 官方文档](https://jump.dev/JuMP.jl/stable/) 的四层知识架构，本文档按读者目标划分为五个部分：

- **教程 (Tutorials)**：由浅入深的实战案例。如果你是第一次使用本工具包，或者希望针对某一类物理模块或优化算法完成端到端建模与求解，请从这里开始。
- **使用手册 (Manual)**：面向具体任务的“怎么做 (How-to)”速查指南。当你需要查阅如何切换求解器、如何理解标幺值约定、如何读取调度结果或如何配置某个 `calibration` 键时，请查阅本部分。
- **API 参考 (API Reference)**：完整列出 `ModuleUnitCommitmentToolkit` 导出的所有函数、结构体、抽象类型与参数说明。
- **背景知识 (Background)**：给出两阶段随机 SCUC、H–D 二阶系统频率响应 (SFR) 安全域、强化 Benders 割平面、Wasserstein DRO 模糊集以及同质聚类 PCM 的完整数学公式推导。
- **开发者文档 (Developer Docs)**：面向二次开发与贡献者，说明模块依赖架构、基于 Julia 多重派发的扩展点、测试套件以及代码规范。

## 总体架构概览

```mermaid
flowchart TB
    subgraph Inputs["多源输入适配"]
        XLS["Excel 工作簿<br/>data/data.xlsx, data_118.xlsx"]
        PSY["PowerSystems.jl 原生 / CSV<br/>:ieee6 .. :ieee118, :rts_gmlc"]
        CFG["运行时配置与选项<br/>config/runtime_config.toml + SolverOptions"]
    end

    subgraph Core["核心编排层"]
        API["统一入口 solve_uc() / UCSolveRequest"]
        DATA["强类型数据容器 UCProblemData"]
        OPT["线程安全求解器配置 SolverOptions"]
    end

    subgraph Formulation["SCUC 模块化数学约束库"]
        CON["火电 / 网络 DC-OPF / 储能 / 柔性数据中心"]
        FREQ["频率安全约束 (Legacy 仿射拟合 & H-D 安全域)"]
        DEV["可扩展节点注入派发 device_net_injection()"]
    end

    subgraph Solvers["四大求解引擎"]
        BENCH["扩展型基准 Benchmark"]
        BEND["强化多割 Benders"]
        CCG["Wasserstein DRO-CCG"]
        PCM["2×2 正交 PCM 滚动引擎"]
    end

    subgraph Outputs["结果导出与交互"]
        RES["UCSolveResult / UCScheduleResult / CSV 报告"]
        GUI["本地安全 Web 控制台 gui/server.py"]
    end

    XLS --> DATA
    PSY --> DATA
    CFG --> OPT
    API --> DATA
    API --> OPT
    DATA --> Formulation
    OPT --> Solvers
    Formulation --> Solvers
    Solvers --> RES
    RES --> GUI
```

## 许可证

`ModuleUnitCommitmentToolkit.jl` 采用 **MIT License** 开源发布（详见仓库根目录 `LICENSE`）。第三方求解器（如 Gurobi、HiGHS、GLPK）及依赖包各自遵循其原有许可协议。
