# 新手入门：第一次 SCUC 求解

本教程相当于 JuMP 文档中的 *Getting started with JuMP*。通过本篇教程，你将学会：

1. 使用统一入口 `solve_uc` 完成一次完整的安全约束机组组合 (SCUC) 求解；
2. 掌握三种调用风格（关键字参数、`UCSolveRequest`、强类型算法对象派发）；
3. 使用线程安全的 `SolverOptions` 控制求解器参数；
4. 读取 `UCSolveResult` 中的统一字段与算法专有详情。

## 1. 环境准备

从仓库根目录启动 Julia REPL 或脚本：

```bash
julia --project=.
```

加载核心包：

```julia
using ModuleUnitCommitmentToolkit
```

!!! note "首次加载说明"
    `using ModuleUnitCommitmentToolkit` 会加载核心编排层、SCUC 约束库、2×2 PCM 引擎以及预编译好的 Benchmark / Benders / CCG 算法模块，不再需要手工管理任何 `include(...)` 顺序。

## 2. 你的第一次 SCUC 求解

下面使用仓库内置的默认 Excel 算例 (`data/data.xlsx`)，以扩展型基准算法 (`:benchmark`) 求解 1 个风电场景的 24 小时 SCUC 问题：

```julia
using ModuleUnitCommitmentToolkit

result = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    solver_options = SolverOptions(
        mip_gap = 0.01,
        threads = 4,
        time_limit = 120.0,
        silent = true,
    ),
    calibration = (
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
        MODEL_CONSIDER_DATA_CENTER = false,
        BENCHMARK_UC_USE_DRO = false,
    ),
    output_dir = "output/tutorials/first_solve",
    verbosity = :summary,
)
```

### 逐项参数解析

- **`algorithm = :benchmark`**：选择求解算法。支持 `:benchmark`、`:benders`、`:ccg`，以及五个 PCM 算法选择器（`:pcm_standard`、`:pcm_clustered`、`:pcm_adaptive_overlap`、`:pcm_clustered_adaptive`、`:pcm_integrated`）。也接受字符串别名（如 `"extensive-form"` 自动规范化为 `:benchmark`）。
- **`input = :excel`**：选择输入数据源。支持 `:excel`、`:powersystems`、`:powersystems_csv`。
- **`scenario_limit = 1`**：限制使用的随机风电场景数。初次跑通新算例时，建议始终从 `scenario_limit = 1` 开始验证可行性。
- **`solver_options = SolverOptions(...)`**：以**不可变、任务局部 (task-local)** 的方式指定 MIP 相对间隙、线程数、时间上限及静默开关，不会修改全局 `ENV`。
- **`calibration = (...)`**：仅在本次 `solve_uc` 调用期间生效的模型与算法开关覆写（支持 `NamedTuple` 或 `Dict`）。布尔值 `true/false` 会自动转换为 `1/0`。如果键名拼写错误，构造阶段就会立即抛出 `ArgumentError` 并给出拼写建议。
- **`output_dir`**：指定本次运行的输出根目录（相对路径自动基于仓库根目录解析）。
- **`verbosity = :summary`**：控制终端日志层级（可选 `:detailed`、`:summary`、`:verbose`、`:silent`）。

## 3. 解读统一返回对象 `UCSolveResult`

无论你调用哪个算法族，`solve_uc` 都会返回一个遵循统一契约的 `UCSolveResult` 对象：

```julia
println("算法类型   : ", result.algorithm)        # :benchmark
println("数据源     : ", result.input)            # :excel
println("求解状态   : ", result.status)           # 如 "OPTIMAL"
println("目标函数值 : ", result.objective)        # 最优/当前最好可行目标值
println("下界       : ", result.lower_bound)      # 若算法提供下界
println("收敛间隙   : ", result.gap)              # 相对或绝对间隙
println("总耗时 (s) : ", result.runtime_seconds)  # 端到端墙钟时间
println("输出目录   : ", result.output_dir)       # 实际写入路径
```

### 访问算法专有字段

不同算法产生的额外信息保存在 `result.details`（一个 `NamedTuple`）中，同时 `UCSolveResult` 支持属性转发：

```julia
# 查看本次算法返回的所有附加字段名
println(keys(result.details))

# 安全读取算法专有字段（推荐先检查 hasproperty）
if hasproperty(result, :cost_summary)
    println("成本拆解: ", result.cost_summary)
end

if hasproperty(result, :model)
    println("JuMP 模型变量数: ", JuMP.num_variables(result.model))
end
```

## 4. 三种调用风格对比

本工具包为不同工程层次提供了三种等价的调用方式：

### 风格一：关键字调用（适合脚本与交互探索）

```julia
res = solve_uc(algorithm = :benchmark, input = :excel, scenario_limit = 2)
```

### 风格二：显式请求对象 `UCSolveRequest`（适合批量实验与服务编排）

```julia
req = UCSolveRequest(
    algorithm = :benders,
    input = :excel,
    scenario_limit = 3,
    solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
    calibration = Dict(
        "BENDERS_MAX_ITERATIONS" => 50,
        "BENDERS_PARALLEL_SUBPROBLEMS" => 0,
    ),
    output_dir = "output/tutorials/benders_req",
    verbosity = :summary,
)

res = solve_uc(req)
```

`UCSolveRequest` 会在构造时立即校验 `algorithm`、输入来源组合以及所有 `calibration` 键的合法性，避免在批量任务跑了一半才发现拼写错误。

### 风格三：强类型算法对象多重派发（适合 Julia 泛型编程与扩展）

```julia
# 使用 AbstractUCAlgorithm 的具体子类型进行多重派发
res_bench = solve_uc(BenchmarkUCAlgorithm(); input = :excel, scenario_limit = 2, verbosity = :summary)
res_bend  = solve_uc(BendersAlgorithm(fast_direct = false); input = :excel, scenario_limit = 2, verbosity = :summary)
res_ccg   = solve_uc(CCGAlgorithm(); input = :excel, scenario_limit = 2, verbosity = :summary)
res_pcm   = solve_uc(PCMAlgorithm(method = :clustered, intervals = 2, window_hours = 24); verbosity = :summary)
```

## 5. 无 Gurobi 时快速切换开源求解器

如果你希望用 `GLPK` 或 `HiGHS` 运行上述示例，只需传入 `optimizer` 参数：

```julia
using GLPK

result_glpk = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    optimizer = GLPK.Optimizer,
    solver_options = SolverOptions(mip_gap = 0.02, silent = true),
    calibration = (MODEL_CONSIDER_BESS = false, MODEL_CONSIDER_FREQUENCY_CONTROL = false),
    verbosity = :summary,
)
```

## 下一步

- 想接入 IEEE 6/14/24/30/118 标准算例或自定义 Excel？请继续阅读 [多源数据加载与 PowerSystems.jl](data_and_powersystems.md)。
- 想了解 `runtime_config.toml`、`verbosity` 与导出 CSV 文件格式？请阅读 [配置体系、校准参数与结果报告](configuration_and_outputs.md)。
