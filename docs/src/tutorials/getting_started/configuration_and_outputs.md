```@meta
EditURL = "configuration_and_outputs.jl"
```

# 配置体系、校准参数与结果报告

本教程演示如何在不修改源码的前提下，通过四层配置体系、单次调用 `calibration` 覆写、四级终端日志 (`verbosity`) 以及结构化 CSV 产物，构建高度可复现的批量优化实验流。

```julia
using ModuleUnitCommitmentToolkit
using CSV
using DataFrames
```

## 1. 四层配置优先级

运行时配置集中在 `config/runtime_config.toml` 中，优先级从高到低依次为：
1. `solve_uc(...; calibration = (...))`（单次请求隔离生效，结束即还原，零全局泄漏）
2. 进程环境变量 `ENV`
3. `MODULE_UC_CONFIG_FILE` 指定的 TOML 配置文件（默认 `config/runtime_config.toml`）
4. 代码内硬编码回退默认值

```julia
cfg_info = load_runtime_config!()
println("配置文件路径: ", cfg_info.config_path)

valid_keys = known_uc_calibration_keys()
println("受支持的合法 calibration 键总数: ", length(valid_keys))
```

## 2. 使用 `calibration` 开展无污染参数扫描

`calibration` 支持 `NamedTuple` 或 `Dict`，并在 `UCSolveRequest` 构造阶段校验每个键名拼写。下面的代码扫描 3 组不同的 Wasserstein DRO 半径，每次运行互不干扰：

```julia
radii = [0.0, 0.02, 0.05]
sweep_rows = NamedTuple[]

for eps in radii
    res = solve_uc(
        algorithm = :ccg,
        input = :excel,
        scenario_limit = 4,
        solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
        calibration = (
            MODEL_CONSIDER_BESS = false,
            MODEL_CONSIDER_FREQUENCY_CONTROL = false,
            CCG_DRO_ENABLED = eps > 0,
            CCG_DRO_RADIUS = eps,
            CCG_INITIAL_SCENARIOS = 2,
            CCG_SCENARIOS_PER_ITERATION = 1,
            CCG_MAX_ITERATIONS = 10,
        ),
        output_dir = "output/tutorials/config_sweep/eps_$(eps)",
        verbosity = :silent,
    )
    push!(sweep_rows, (
        radius = eps,
        status = res.status,
        objective = res.objective,
        gap = res.gap,
        runtime_s = round(something(res.runtime_seconds, NaN); digits = 3),
    ))
end

sweep_df = DataFrame(sweep_rows)
println(sweep_df)
```

!!! note "键名拼写自动校验"
    如果误将 `MODEL_IS_NETWORK_CON` 写为 `MODEL_NETWORK_CONSTRAINT`，`UCSolveRequest` 会立刻抛出 `ArgumentError` 并提示正确键名，防止静默失效。

## 3. 四级日志模式 (`verbosity`) 与按需渲染报告

| 模式 | 适用场景 | 终端行为 |
| --- | --- | --- |
| `:detailed` | 默认交互运行 | 打印完整系统边界、有效配置与 9 层详细优化结果 |
| `:summary` | 快速反馈 | 仅打印 Request / Status / Progress / Artifacts 紧凑摘要 |
| `:verbose` | 底层调试 | 保留 Gurobi / HiGHS / Benders / CCG 原始求解器输出 |
| `:silent` | 批量扫描与服务封装 | 静默运行，由调用方自行决定是否渲染 |

批处理作业推荐采用 `verbosity = :silent`，随后对关心的结果调用 `print_uc_result(result; detail = true)`：

```julia
res_single = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
    calibration = (
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
    ),
    output_dir = "output/tutorials/report_demo",
    verbosity = :silent,
)

print_uc_result(res_single; detail = true)
```

## 4. 读取自动落盘的编号 CSV 产物

`print_uc_result(res; detail = true)` 会在 `res.output_dir/result/` 下写出 `01_request.csv` 至 `09_algorithm_diagnostics.csv`，字段与终端表格严格一致：

```julia
result_csv_dir = joinpath(res_single.output_dir, "result")
println("生成的 CSV 文件: ", sort(readdir(result_csv_dir)))

status_df = CSV.read(joinpath(result_csv_dir, "02_status.csv"), DataFrame)
cost_df = CSV.read(joinpath(result_csv_dir, "08_cost_breakdown.csv"), DataFrame)
println("\n--- 02_status.csv ---")
println(status_df)
println("\n--- 08_cost_breakdown.csv ---")
println(cost_df)
```

## 5. 用 `UCScheduleResult` 告别 Unicode 字典键

当你通过 `read_uc_results` 读取底层调度结果字典时，可用 `UCScheduleResult` 包装为规范 ASCII 属性容器：

```julia
mock_raw = Dict{String, Any}(
    "x₀" => ones(2, 4),
    "u₀" => zeros(2, 4),
    "v₀" => zeros(2, 4),
    "p₀" => fill(0.5, 2, 4),
    "pᵨ" => zeros(1, 4),
    "pᵩ" => zeros(1, 4),
    "total_cost" => 1234.5,
)
sched = UCScheduleResult(mock_raw)
println("调度矩阵维度: commitment=", size(sched.commitment), ", dispatch=", size(sched.dispatch))
println("总成本 (ASCII 访问): ", sched.total_cost)
println("兼容旧键访问 x₀[1,1]: ", sched["x₀"][1, 1])
```

---

*This page was generated using [Literate.jl](https://github.com/fredrikekre/Literate.jl).*

