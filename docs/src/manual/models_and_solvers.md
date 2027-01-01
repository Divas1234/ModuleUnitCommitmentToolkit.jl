# 模型、求解器与统一调度 (Models & Solvers)

本页提供面向具体任务的短代码片段，说明如何配置求解器、构造 `JuMP.Model` 以及通过统一接口调度不同算法。

---

## 1. 求解器优先级与切换

`default_uc_optimizer()` 按以下优先级解析当前生效的 JuMP 优化器工厂：

1. **任务局部覆写**（通过 `with_uc_optimizer` 或 `with_solver_options` 绑定到 `task_local_storage()`，线程安全）；
2. **包级默认覆写**（通过 `set_default_uc_optimizer!` 设置）；
3. **内置默认**：若当前模块加载了 `Gurobi`，自动返回 `Gurobi.Optimizer`。

### 切换包级默认求解器

```julia
using ModuleUnitCommitmentToolkit
using GLPK # 或 HiGHS

set_default_uc_optimizer!(GLPK.Optimizer)
# 恢复自动默认：
set_default_uc_optimizer!(nothing)
```

### 在局部作用域内临时切换求解器（线程安全）

```julia
result = with_uc_optimizer(GLPK.Optimizer) do
    solve_uc(algorithm = :benchmark, input = :excel, scenario_limit = 1, verbosity = :summary)
end
```

---

## 2. 使用 `SolverOptions` 配置求解参数

`SolverOptions` 是一个不可变配置结构，用来替代循环内零散读取 `ENV`：

```julia
opts = SolverOptions(
    optimizer = nothing,   # 可选：指定局部优化器工厂
    mip_gap = 1e-3,        # 相对 MIP 间隙
    threads = 4,           # 求解器线程数
    time_limit = 300.0,    # 求解时间上限（秒）
    silent = true,         # 关闭底层求解器输出
)
```

### 从环境变量快照一次性构造 `SolverOptions`

```julia
# 读取 UC_MIP_GAP / UC_SOLVER_THREADS / UC_SOLVER_TIME_LIMIT_SECONDS
opts = solver_options_from_env(prefix = "UC", silent = true)
```

### 在自定义循环中绑定 `SolverOptions` 并构建 JuMP 模型

```julia
with_solver_options(opts) do
    model = build_uc_model(attributes = ("NumericFocus" => 1,))
    # ... 添加变量、约束和目标 ...
end
```

`build_uc_model` 会通过 `apply_solver_options!` 优先设置标准 `MathOptInterface` 属性（`MOI.RelativeGapTolerance()`、`MOI.NumberOfThreads()`、`MOI.TimeLimitSec()`），在不支持时自动回退至各后端的兼容属性名，并安全跳过后端不支持的私有属性（例如在 GLPK/HiGHS 上自动跳过 `NumericFocus`）。

---

## 3. 检查求解终止状态

面对设置了 `time_limit` 的大规模 MILP，直接判断 `termination_status(model) == MOI.OPTIMAL` 过于严格。请使用内置辅助函数：

```julia
# 当达到 OPTIMAL / LOCALLY_SOLVED，或在 TIME_LIMIT/ITERATION_LIMIT 下已有可行原解时返回 true
if uc_has_feasible_solution(model)
    println("存在可用可行解")
end

# 若无任何可用可行解则抛出带上下文的清晰异常
uc_require_feasible_solution!(model; context = "Custom SCUC")
```

---

## 4. 统一调度 `solve_uc` 与算法别名

### 支持的 `algorithm` 选择器与别名

| 规范选择器 | 接受的字符串别名 | 对应强类型对象 (`AbstractUCAlgorithm`) |
| --- | --- | --- |
| `:benchmark` | `"benchmark_uc"`, `"extensive"`, `"extensive_form"` | `BenchmarkUCAlgorithm()` |
| `:benders` | `"benders"` | `BendersAlgorithm(fast_direct = false)` |
| `:ccg` | `"column_constraint_generation"` | `CCGAlgorithm()` |
| `:pcm_standard` | `"pcm_standard"` | `PCMAlgorithm(method = :standard)` |
| `:pcm_clustered` | `"pcm_clustered"` | `PCMAlgorithm(method = :clustered)` |
| `:pcm_adaptive_overlap` | `"pcm_adaptive_overlap"` | `PCMAlgorithm(method = :adaptive_overlap)` |
| `:pcm_clustered_adaptive` | `"pcm_clustered_adaptive"` | `PCMAlgorithm(method = :clustered_overlap)` |
| `:pcm_integrated` | `"pcm_integrated"` | `PCMAlgorithm(method = :benchmark)` |

### 使用 `UCSolveRequest` 复用与序列化请求

```julia
req = UCSolveRequest(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 2,
    solver_options = opts,
    calibration = (MODEL_IS_NETWORK_CON = true,),
    output_dir = "output/manual/demo",
    verbosity = :summary,
)
res = solve_uc(req)
```
