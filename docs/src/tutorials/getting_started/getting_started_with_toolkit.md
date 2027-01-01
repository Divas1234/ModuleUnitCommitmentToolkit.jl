```@meta
EditURL = "getting_started_with_toolkit.jl"
```

# 新手入门：第一次 SCUC 求解

本教程对应 JuMP.jl 官方文档中的 *Getting started with JuMP*，采用 [Literate.jl](https://fredrikekre.github.io/Literate.jl/) 编写，既可作为文档阅读，也可直接作为 Julia 脚本或 Jupyter Notebook 运行。

**学习目标：**
* 使用统一入口 `solve_uc` 完成一次完整的安全约束机组组合 (SCUC) 求解
* 掌握三种调用风格：关键字调用、`UCSolveRequest` 与强类型 `AbstractUCAlgorithm` 多重派发
* 使用线程安全的 `SolverOptions` 灵活控制求解器与参数
* 规范读取统一返回对象 `UCSolveResult` 中的公共字段与算法专有详情

## 1. 加载工具包

从仓库根目录启动 Julia（`julia --project=.`），只需加载单一模块即可使用全部预编译算法与数据适配器，无需手工管理 `include` 顺序：

```julia
using ModuleUnitCommitmentToolkit
using JuMP
```

## 2. 你的第一次 SCUC 求解

下面使用内置默认算例（`data/data.xlsx`），通过扩展型基准算法 (`:benchmark`) 求解 1 个风电场景的 24 小时 SCUC 问题：

```julia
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

### 核心参数说明

- **`algorithm = :benchmark`**：算法选择器，支持 `:benchmark`、`:benders`、`:ccg` 及 5 个 PCM 选择器（`:pcm_standard`、`:pcm_clustered`、`:pcm_adaptive_overlap`、`:pcm_clustered_adaptive`、`:pcm_integrated`）。也接受常见字符串别名（如 `"extensive-form"` 自动映射为 `:benchmark`）。
- **`input = :excel`**：数据源选择器，支持 `:excel`、`:powersystems` 与 `:powersystems_csv`。
- **`scenario_limit = 1`**：限制随机风电场景数。初次验证新算例时建议先从单场景开始。
- **`solver_options = SolverOptions(...)`**：基于 `task_local_storage` 的不可变求解选项，线程安全且不污染全局 `ENV`。
- **`calibration = (...)`**：单次请求作用域的模型与算法开关覆写（支持 `NamedTuple` 或 `Dict`，布尔值自动转为 `1/0`，拼写错误会在建模前立即报错）。
- **`verbosity = :summary`**：控制终端日志层级（`:detailed` / `:summary` / `:verbose` / `:silent`）。

## 3. 解读统一返回对象 `UCSolveResult`

无论调用四大算法族中的哪一个，`solve_uc` 始终返回遵循同一字段契约的 `UCSolveResult`：

```julia
println("算法类型   : ", result.algorithm)
println("数据源     : ", result.input)
println("求解状态   : ", result.status)
println("目标函数值 : ", result.objective)
println("下界       : ", result.lower_bound)
println("收敛间隙   : ", result.gap)
println("总耗时 (s) : ", result.runtime_seconds)
println("输出目录   : ", result.output_dir)
```

不同算法产生的附加字段保存在 `result.details` 中，并支持属性转发。访问专有字段时推荐先使用 `hasproperty` 检查：

```julia
println("details 包含字段: ", keys(result.details))

if hasproperty(result, :cost_summary) && result.cost_summary !== nothing
    println("成本拆解: ", result.cost_summary)
end

if hasproperty(result, :model) && result.model !== nothing
    println("JuMP 模型变量数: ", JuMP.num_variables(result.model))
end
```

## 4. 三种等价调用风格

### 风格 A：显式请求对象 `UCSolveRequest`（推荐用于批量实验与服务封装）

`UCSolveRequest` 会在构造阶段立即校验算法名称、输入组合与 `calibration` 键的合法性：

```julia
request = UCSolveRequest(
    algorithm = :benders,
    input = :excel,
    scenario_limit = 2,
    solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
    calibration = Dict(
        "MODEL_CONSIDER_BESS" => false,
        "MODEL_CONSIDER_FREQUENCY_CONTROL" => false,
        "BENDERS_MAX_ITERATIONS" => 50,
        "BENDERS_PARALLEL_SUBPROBLEMS" => 0,
    ),
    output_dir = "output/tutorials/benders_req",
    verbosity = :summary,
)

result_benders = solve_uc(request)
println("Benders 状态: ", result_benders.status, " | 目标: ", result_benders.objective)
```

### 风格 B：强类型算法对象多重派发 (`AbstractUCAlgorithm`)

你可以直接构造强类型算法对象，通过 Julia 多重派发调度不同求解引擎：

```julia
result_ccg = solve_uc(
    CCGAlgorithm();
    input = :excel,
    scenario_limit = 2,
    solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
    calibration = (
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
        CCG_DRO_ENABLED = false,
        CCG_MAX_ITERATIONS = 10,
    ),
    output_dir = "output/tutorials/ccg_typed",
    verbosity = :summary,
)
println("CCG 状态: ", result_ccg.status, " | 目标: ", result_ccg.objective)
```

## 5. 切换开源求解器（无需 Gurobi）

如果本机未安装 Gurobi，只需传入 `optimizer = GLPK.Optimizer`（或 `HiGHS.Optimizer`），无需修改任何源码：

```julia
using GLPK

result_glpk = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    optimizer = GLPK.Optimizer,
    solver_options = SolverOptions(mip_gap = 0.02, silent = true),
    calibration = (
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
        MODEL_CONSIDER_DATA_CENTER = false,
    ),
    output_dir = "output/tutorials/first_solve_glpk",
    verbosity = :summary,
)
println("GLPK 求解状态: ", result_glpk.status, " | 目标: ", result_glpk.objective)
```

## 下一步

- 学习读取自定义 Excel、IEEE 标准算例库与 `PowerSystems.jl` 桥接：请阅读 [多源数据加载与 PowerSystems.jl](data_and_powersystems.md)
- 学习 `runtime_config.toml`、参数扫描与 CSV 结果导出：请阅读 [配置体系、校准参数与结果报告](configuration_and_outputs.md)

---

*This page was generated using [Literate.jl](https://github.com/fredrikekre/Literate.jl).*

