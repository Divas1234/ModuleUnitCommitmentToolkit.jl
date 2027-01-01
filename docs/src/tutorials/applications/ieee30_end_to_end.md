```@meta
EditURL = "ieee30_end_to_end.jl"
```

# IEEE 30 节点含风电、调频与数据中心实战

本综合教程对应仓库中的完整工程示例 `examples/unified_api/07_ieee30_frequency_datacenter_uc.jl`，展示如何从零组装一个覆盖多物理耦合的 7 阶段科研级 SCUC 工作流：

1. 通过稳定别名 `:ieee30` 构建 `PowerSystems.System`
2. 在 Bus 5 动态注入指定渗透率（5%）的 `RenewableDispatch` 风电场
3. 合并常规机组调频参数 (`H, D, K, F, T, R`) 与风电虚拟调频参数 (`Fcmode, Kw, Rw, Mw, Dw, Tw`)
4. 在 Bus 5 挂载 20 MW 柔性数据中心
5. 通过 `UCSolveRequest` 配置 H–D 频率安全域与数据中心约束
6. 调用 `solve_uc` 求解并输出 9 层结构化报告与 CSV 产物

```julia
using ModuleUnitCommitmentToolkit
using PowerSystems
```

## 阶段 1：构建 IEEE 30 节点系统

```julia
sys = build_system_from_powersystems(:ieee30)
base_mva = get_base_power(sys)
println("IEEE 30 系统基准容量 (MVA): ", base_mva)
```

## 阶段 2：注入 5% 渗透率风电场（Bus 5）

```julia
thermals = collect(get_components(ThermalStandard, sys))
total_thermal_pu = sum(
    get_active_power_limits(g).max > 0 ? get_active_power_limits(g).max : get_rating(g)
    for g in thermals
)
wind_rating_pu = 0.05 * total_thermal_pu

bus5 = first(b for b in get_components(ACBus, sys) if get_number(b) == 5)
wind_gen = RenewableDispatch(
    name = "Wind Farm 1",
    available = true,
    bus = bus5,
    active_power = 0.0,
    reactive_power = 0.0,
    rating = wind_rating_pu,
    prime_mover_type = PrimeMovers.WT,
    reactive_power_limits = (min = 0.0, max = 0.0),
    power_factor = 1.0,
    operation_cost = RenewableGenerationCost(nothing),
    base_power = base_mva,
)
add_component!(sys, wind_gen)
println("已添加风电场 Wind Farm 1: rating = ", round(wind_rating_pu * base_mva; digits = 2), " MW")
```

## 阶段 3：合并常规机组 + 风电虚拟调频参数

```julia
thermal_freq = generate_frequency_parameters(sys)
wind_freq = Dict(
    "Wind Farm 1" => (
        Fcmode = 1.0,
        Kw = 0.08,
        Rw = 0.10,
        Mw = 1.50,
        Dw = 0.40,
        Tw = 5.0,
    ),
)
frequency_parameters = merge(thermal_freq, wind_freq)
println("频率参数字典条目总数: ", length(frequency_parameters))
```

## 阶段 4：在 Bus 5 挂载 20 MW 柔性数据中心

```julia
horizon = 4   # 教学冒烟使用 4h；正式 24h 实验改为 24
data_centers = [
    (
        bus = 5,
        p_max = 20.0,
        p_min = 2.0,
        idle_power = 2.0,
        server_energy = 0.5,
        lambda = 0.2,
        mu = 1.0,
        workload = fill(1.0, horizon),
    ),
]
```

## 阶段 5 & 6：构造 `UCSolveRequest` 并执行统一求解

```julia
request = UCSolveRequest(
    algorithm = :benchmark,   # 可无缝切换为 :benders 或 :ccg
    input = :powersystems,
    sys = sys,
    scenario_limit = 1,
    horizon = horizon,
    frequency_parameters = frequency_parameters,
    data_centers = data_centers,
    solver_options = SolverOptions(mip_gap = 1e-3, threads = 4, silent = true),
    calibration = (
        MODEL_IS_NETWORK_CON = true,
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = true,
        MODEL_CONSIDER_DATA_CENTER = true,
        FREQUENCY_MODEL_MODE = "hd_region",
        FREQUENCY_CONTINGENCY_FRACTION = 0.05,
        FREQUENCY_NADIR_LIMIT_HZ = 0.8,
    ),
    output_dir = "output/tutorials/ieee30_e2e",
    verbosity = :silent,
)

result = solve_uc(request)
```

## 阶段 7：渲染分层报告并落盘 CSV

```julia
print_uc_result(result; detail = true)
```

## 运行完整 24 小时命令行示例脚本

```bash
# 仅导出 12 张输入快照 CSV（跳过优化）
UC_HORIZON=4 UC_RUN_SOLVE=0 \
  julia --project=. examples/unified_api/07_ieee30_frequency_datacenter_uc.jl

# 完整 24 小时优化（支持 benchmark / benders / ccg）
UC_HORIZON=24 UC_ALGORITHM=benchmark \
  julia --project=. examples/unified_api/07_ieee30_frequency_datacenter_uc.jl
```

---

*This page was generated using [Literate.jl](https://github.com/fredrikekre/Literate.jl).*

