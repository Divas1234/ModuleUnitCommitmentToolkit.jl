# 安全约束机组组合 (SCUC) 与直流潮流网络

本教程详细介绍 `ModuleUnitCommitmentToolkit.jl` 中基础 SCUC 约束体系与直流最优潮流 (DC-OPF) 网络约束的建模方式，包括：

- 常规火电机组启停逻辑、最小启停时间、爬坡与分段线性燃料成本；
- 系统有功功率平衡、正负旋转备用、切负荷与弃风惩罚；
- 基于发电转移分布因子 (GSDF) 的直流潮流线路越限约束；
- 使用 `uc_variable` 读取决策变量以及通过 `device_net_injection` 扩展自定义节点设备。

---

## 1. 决策变量与 ASCII 统一访问接口

在底层 `JuMP.Model` 中，基础 SCUC 模型注册了以下核心变量（第一阶段启停决策与场景无关，第二阶段调度变量按场景 `s ∈ 1:NS` 展开）：

| 物理含义 | 内部符号 | 规范 ASCII 别名 (`uc_variable`) | 维度 |
| --- | --- | --- | --- |
| 机组在线状态 (0/1) | `:x` | `:commitment` | `NG × NT` |
| 机组启动指示 (0/1) | `:u` | `:startup` | `NG × NT` |
| 机组停机指示 (0/1) | `:v` | `:shutdown` | `NG × NT` |
| 机组有功出力 | `:pg₀` | `:p_gen` | `(NG * NS) × NT` |
| 分段线性出力 | `:pgₖ` | `:p_seg` | `(NG * NS) × NT × num_segments` |
| 启动成本 | `:su₀` | `:cost_startup` | `NG × NT` |
| 停机成本 | `:sd₀` | `:cost_shutdown` | `NG × NT` |
| 上旋转备用 | `:sr⁺` | `:reserve_up` | `(NG * NS) × NT` |
| 下旋转备用 | `:sr⁻` | `:reserve_down` | `(NG * NS) × NT` |
| 负荷削减量 | `:Δpd` | `:load_curtail` | `(ND * NS) × NT` |
| 弃风量 | `:Δpw` | `:wind_curtail` | `(NW * NS) × NT` |

通过 `uc_variable` 与 `has_uc_variable`，你可以完全用纯 ASCII 符号安全访问变量，避免输入 Unicode 下标：

```julia
using ModuleUnitCommitmentToolkit
using JuMP

result = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    calibration = (
        MODEL_IS_NETWORK_CON = true,
        MODEL_IS_PIECE_LINEAR = true,
        MODEL_NUM_SEGMENTS = 3,
    ),
    verbosity = :summary,
)

model = result.model
if has_uc_variable(model, :p_gen)
    x_val  = value.(uc_variable(model, :commitment))
    pg_val = value.(uc_variable(model, :p_gen))
    println("第 1 台机组 24 小时启停状态: ", round.(Int, x_val[1, :]))
    println("第 1 台机组 24 小时有功出力: ", round.(pg_val[1, :]; digits = 3))
end
```

---

## 2. 模块化物理约束开关

SCUC 约束在 `apply_scuc_constraints!` 中按 11 个独立模块顺序装配，并由 `UCConfig`（对应 `calibration` 键）精确控制：

| 约束模块 | 核心控制开关 | 作用 |
| --- | --- | --- |
| 机组启停、最小启停时间、启停成本 | `MODEL_IS_THERMAL_UNIT_CON` | `x[g,t] - x[g,t-1] = u[g,t] - v[g,t]` 及最小开停时间约束 |
| 出力上下限与爬坡/启停爬坡 | `MODEL_IS_THERMAL_UNIT_CON` | 保证常规机组运行在 $[P^{\min}, P^{\max}]$ 与爬坡速率内 |
| 二次燃料成本分段线性化 (PWL) | `MODEL_IS_PIECE_LINEAR`、`MODEL_NUM_SEGMENTS` | 将 $a P^2 + b P + c$ 离散为 `num_segments` 段线性出力之和 |
| 系统功率平衡与旋转备用 | `MODEL_IS_SYSTEM_CON`、`MODEL_ALPHA`、`MODEL_BETA` | 平衡总发电、风电、储能、数据中心与负荷，并留足备用裕度 |
| 弃风与切负荷松弛 | `MODEL_LOAD_CUTTING_COEFFICIENT`、`MODEL_WIND_CUTTING_COEFFICIENT` | 统一惩罚口径（参见 `uc_load_curtailment_penalty` 与 `uc_wind_curtailment_penalty`） |
| 直流潮流输电线路限额 | `MODEL_IS_NETWORK_CON` | 基于 GSDF 矩阵约束每条线路正反向潮汐限额 $[P_l^{\min}, P_l^{\max}]$ |

---

## 3. 对比“无网络约束”与“含 DC-OPF 网络约束”

通过 `calibration` 可以非常直观地定量评估输电阻塞造成的系统调度成本增量（阻塞成本）：

```julia
using ModuleUnitCommitmentToolkit

# 1. 无输电网络约束（铜板假设）
res_copper = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 2,
    calibration = (
        MODEL_IS_NETWORK_CON = false,
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
    ),
    output_dir = "output/tutorials/network/copper_plate",
    verbosity = :silent,
)

# 2. 开启 DC-OPF 直流潮流线路限额
res_dcopf = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 2,
    calibration = (
        MODEL_IS_NETWORK_CON = true,
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
    ),
    output_dir = "output/tutorials/network/dc_opf",
    verbosity = :silent,
)

println("无网络约束成本 : ", res_copper.objective)
println("DC-OPF 成本    : ", res_dcopf.objective)
println("阻塞附加成本   : ", res_dcopf.objective - res_copper.objective)
```

---

## 4. 直流潮流原理与 `device_net_injection` 扩展

在 `add_transmission_constraints!` 中，每条线路 $l$ 在场景 $s$、时段 $t$ 的潮流由节点净注入经 GSDF 矩阵线性映射得到：

$$F_{l,s,t} = \sum_{i=1}^{N_G} \mathrm{GSDF}_{l, b(i)} P_{i,s,t} + \sum_{w=1}^{N_W} \mathrm{GSDF}_{l, b(w)} (P^{\mathrm{avail}}_{w,s,t} - \Delta P^{\mathrm{wind}}_{w,s,t}) - \sum_{d=1}^{N_D} \mathrm{GSDF}_{l, b(d)} (P^{\mathrm{load}}_{d,t} - \Delta P^{\mathrm{load}}_{d,s,t}) + \sum_{\mathrm{dev}} \mathrm{device\_net\_injection}(\mathrm{model}, \mathrm{dev}, s, t, \mathrm{GSDF}_l)$$

并满足线路热稳定约束：

$$P_l^{\min} \le F_{l,s,t} \le P_l^{\max}$$

### 零侵入扩展新型节点设备

如果你正在研究制氢电解槽 (Electrolyzer)、虚拟电厂 (VPP) 或电动汽车聚合商，无需修改 `add_transmission_constraints!` 的核心代码，只需为你自定义的结构体添加一个 `device_net_injection` 方法：

```julia
using ModuleUnitCommitmentToolkit
using JuMP

struct ElectrolyzerFleet
    locatebus::Vector{Int}
end

# 约定：向电网注入为正，从电网取电为负
function ModuleUnitCommitmentToolkit.device_net_injection(
    model::Model,
    fleet::ElectrolyzerFleet,
    s::Int,
    t::Int,
    gsdf_line::AbstractVector,
)
    p_elec = model[:p_electrolyzer]
    n = length(fleet.locatebus)
    return -sum(gsdf_line[fleet.locatebus[k]] * p_elec[(s - 1) * n + k, t] for k in 1:n)
end
```

随后在调用 `add_transmission_constraints!(...; extra_devices = (my_fleet,))` 时，该设备的节点取电就会自动计入每一条输电线路的直流潮流！

## 5. 分段线性燃料成本检查

想单独查看火电机组二次燃料成本曲线 $a P^2 + b P + c$ 的分段斜率与截距，可直接调用 `linearize_fuel_cost_curve`：

```julia
data = load_uc_data(input = :excel, scenario_limit = 1)
refcost, eachslope = linearize_fuel_cost_curve(data.units, data.NG)
println("第 1 台机组零载基准成本: ", refcost[1])
println("第 1 台机组各段斜率: ", eachslope[1, :])
```
