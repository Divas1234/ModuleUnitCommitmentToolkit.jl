```@meta
EditURL = "debugging_and_performance.jl"
```

# 调试、诊断与性能调优

本教程对应 JuMP.jl 文档中的 *Debugging* 与 *Performance tips*，总结在运行复杂 SCUC、Benders、DRO-CCG、频率安全约束与 2×2 PCM 时的系统化排错方法与性能优化最佳实践。

```julia
using ModuleUnitCommitmentToolkit
```

## 1. 求解前数据体检：快速排除数据不可行

遇到 `INFEASIBLE` 时，先在不启动优化器的情况下加载数据并检查装机裕度与峰值负荷：

```julia
data = load_uc_data(input = :excel, scenario_limit = 1)
peak_load = maximum(vec(sum(data.loads.load_curve; dims = 1)))
total_thermal_cap = sum(data.units.p_max)

println("系统峰值负荷 (p.u.) : ", round(peak_load; digits = 4))
println("常规总装机容量 (p.u.): ", round(total_thermal_cap; digits = 4))
println("静态装机裕度比      : ", round(total_thermal_cap / max(peak_load, eps()); digits = 3))
```

## 2. 分模块二分隔离定位不可行源

借助 `calibration` 可一键关闭全部高级物理模块，先确认最小基础 SCUC 可行，再逐个打开网络、储能、数据中心与频率安全模块：

```julia
base_cal = (
    MODEL_IS_NETWORK_CON = false,
    MODEL_CONSIDER_BESS = false,
    MODEL_CONSIDER_DATA_CENTER = false,
    MODEL_CONSIDER_FREQUENCY_CONTROL = false,
)

res_base = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    solver_options = SolverOptions(mip_gap = 1e-2, silent = true),
    calibration = base_cal,
    output_dir = "output/tutorials/debug_base",
    verbosity = :summary,
)
println("最小基线模型状态: ", res_base.status)
```

### 频率安全约束不可行的常见排查点

1. **调差系数 `R = 0`**：不参与一次调频的机组必须设 `K = 0.0, R = 1.0`，绝不可设 `R = 0.0`。
2. **扰动过大**：在小型系统中，`FREQUENCY_CONTINGENCY_FRACTION = 0.25` 可能超出物理极限，可尝试调整至 `0.05..0.15` 或放宽 `FREQUENCY_NADIR_LIMIT_HZ`。
3. **单独体检 H–D 频率安全域**：在调用 `solve_uc` 之前直接运行 `assess_hd_frequency_region` 检查 `feasible_indices` 是否非空：

```julia
Δp_test = maximum(data.units.p_max) * 0.25
hd_params = extract_uc_hd_parameters(
    data.units,
    data.winds,
    Δp_test;
    nadir_limit_hz = 0.8,
)
hd_region = assess_hd_frequency_region(hd_params)
println("H-D 安全域可行采样点数: ", length(hd_region.feasible_indices))
```

## 3. 性能调优四大法则

### 法则 1：使用 `SolverOptions` 设定务实的 MIP Gap 与时间上限

工程 SCUC 通常将 `mip_gap` 设为 `1e-3 ~ 5e-3`，并配置 `time_limit` 防止难例无限挂起。本工具包的 `uc_has_feasible_solution` 会自动接受 `TIME_LIMIT` 下的可行当前最好解。

```julia
opts_fast = SolverOptions(
    mip_gap = 1e-3,
    threads = 4,
    time_limit = 300.0,
    silent = true,
)
```

### 法则 2：合理组合线程，避免外层多线程与内层求解器线程争抢

当以 `julia -t auto` 启动并启用 `BENDERS_PARALLEL_SUBPROBLEMS = true` 或 `CCG_PARALLEL_RECOURSE = true` 时，务必把单个子问题线程设为 `1`（`BENDERS_SUBPROBLEM_SOLVER_THREADS = 1` / `CCG_RECOURSE_THREADS = 1`）。

### 法则 3：启用强化割加速 Benders 收敛

- 开启多割：`MODEL_CONSIDER_MULTI_CUTS = 1`
- 开启分组 Jensen 加强割：`BENDERS_ENABLE_JENSEN_CUTS = true`（`BENDERS_JENSEN_MAX_GROUPS = 4`）
- 含调频时开启单调频率逻辑割：`BENDERS_ENABLE_FREQUENCY_LOGIC_CUTS = true`

### 法则 4：使用 `:verbose` 排查数值问题与监控常驻内存

当需要诊断求解器内部数值病态或 Benders 割平面行为时，切换 `verbosity = :verbose` 并开启 `BENDERS_VERBOSE_CUTS = true`。同时可用 `process_memory_mb()` 监控实验内存峰值：

```julia
mem_before = process_memory_mb()
res_timed = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    solver_options = opts_fast,
    calibration = base_cal,
    output_dir = "output/tutorials/debug_mem",
    verbosity = :silent,
)
mem_after = process_memory_mb()
println("内存变化 (MB): ", round(mem_before; digits = 1), " -> ", round(mem_after; digits = 1))
```

---

*This page was generated using [Literate.jl](https://github.com/fredrikekre/Literate.jl).*

