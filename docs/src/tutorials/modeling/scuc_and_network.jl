# Copyright (c) 2024-2027 YipingYUAN and contributors                           #src
# Licensed under the MIT License. See LICENSE in the repository root.            #src

# # 安全约束机组组合 (SCUC) 与直流潮流网络
#
# 本教程演示基础 SCUC 约束体系与基于发电转移分布因子 (GSDF) 的直流最优潮流 (DC-OPF) 网络约束，涵盖：
#
# * 使用 `uc_variable` / `has_uc_variable` 通过纯 ASCII 别名访问决策变量
# * 定量对比“无网络约束（铜板假设）”与“DC-OPF 线路限额”的阻塞成本
# * 检查火电机组二次燃料成本的分段线性化斜率
# * 通过 `device_net_injection` 多重派发零侵入扩展新型节点设备

using ModuleUnitCommitmentToolkit
using JuMP

# ## 1. 决策变量与 ASCII 统一访问接口
#
# SCUC 模型的第一阶段启停变量 (`x, u, v`) 与场景无关，第二阶段调度变量按场景 `s ∈ 1:NS` 展开：
#
# | 物理含义 | 内部符号 | ASCII 别名 (`uc_variable`) | 维度 |
# | --- | --- | --- | --- |
# | 机组在线状态 (0/1) | `:x` | `:commitment` | `NG × NT` |
# | 机组启动 / 停机指示 | `:u` / `:v` | `:startup` / `:shutdown` | `NG × NT` |
# | 机组有功出力 | `:pg₀` | `:p_gen` | `(NG * NS) × NT` |
# | 分段线性出力 | `:pgₖ` | `:p_seg` | `(NG * NS) × NT × num_segments` |
# | 上 / 下旋转备用 | `:sr⁺` / `:sr⁻` | `:reserve_up` / `:reserve_down` | `(NG * NS) × NT` |
# | 切负荷 / 弃风松弛 | `:Δpd` / `:Δpw` | `:load_curtail` / `:wind_curtail` | `(ND*NS)×NT` / `(NW*NS)×NT` |

res_dcopf = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
    calibration = (
        MODEL_IS_NETWORK_CON = true,
        MODEL_IS_PIECE_LINEAR = true,
        MODEL_NUM_SEGMENTS = 3,
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
    ),
    output_dir = "output/tutorials/network/dc_opf",
    verbosity = :summary,
)

model = res_dcopf.model
if has_uc_variable(model, :p_gen)
    x_val = value.(uc_variable(model, :commitment))
    pg_val = value.(uc_variable(model, :p_gen))
    println("第 1 台机组 24h 启停: ", round.(Int, x_val[1, :]))
    println("第 1 台机组 24h 出力: ", round.(pg_val[1, :]; digits = 3))
end

# ## 2. 铜板假设 vs DC-OPF 阻塞成本对比
#
# 只需切换 `MODEL_IS_NETWORK_CON = false/true`，即可在严格相同的数据边界下量化输电阻塞成本：

res_copper = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
    calibration = (
        MODEL_IS_NETWORK_CON = false,
        MODEL_IS_PIECE_LINEAR = true,
        MODEL_NUM_SEGMENTS = 3,
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
    ),
    output_dir = "output/tutorials/network/copper_plate",
    verbosity = :silent,
)

println("无网络约束成本 : ", res_copper.objective)
println("DC-OPF 成本    : ", res_dcopf.objective)
println("阻塞附加成本   : ", res_dcopf.objective - res_copper.objective)

# ## 3. 分段线性化燃料成本检查
#
# 工具包通过 `linearize_fuel_cost_curve` 将常规机组的二次燃料成本 $a P^2 + b P + c$ 离散化为 `MODEL_NUM_SEGMENTS` 段线性函数：

data = load_uc_data(input = :excel, scenario_limit = 1)
refcost, eachslope = linearize_fuel_cost_curve(data.units, data.NG)
println("第 1 台机组零载基准成本: ", refcost[1])
println("第 1 台机组各段斜率    : ", round.(eachslope[1, :]; digits = 4))

# ## 4. 直流潮流原理与 `device_net_injection` 多重派发扩展
#
# 在 `add_transmission_constraints!` 中，线路 $l$ 在场景 $s$、时段 $t$ 的直流潮流表达为：
#
# ```math
# F_{l,s,t} = \sum_{i=1}^{N_G} \mathrm{GSDF}_{l,b(i)} P_{i,s,t}
#   + \sum_{w=1}^{N_W} \mathrm{GSDF}_{l,b(w)} (P^{\mathrm{avail}}_{w,s,t} - \Delta P^{\mathrm{wind}}_{w,s,t})
#   - \sum_{d=1}^{N_D} \mathrm{GSDF}_{l,b(d)} (P^{\mathrm{load}}_{d,t} - \Delta P^{\mathrm{load}}_{d,s,t})
#   + \sum_{\mathrm{dev}} \mathrm{device\_net\_injection}(\mathrm{model}, \mathrm{dev}, s, t, \mathrm{GSDF}_l)
# ```
#
# 若要在不修改核心网络代码的前提下接入制氢电解槽、虚拟电厂等新型设备，只需为自定义结构体实现一个 `device_net_injection` 方法：

struct ElectrolyzerFleet
    locatebus::Vector{Int}
end

function ModuleUnitCommitmentToolkit.device_net_injection(
    model::Model,
    fleet::ElectrolyzerFleet,
    s::Int,
    t::Int,
    gsdf_line::AbstractVector,
)
    haskey(JuMP.object_dictionary(model), :p_electrolyzer) || return 0.0
    p_elec = model[:p_electrolyzer]
    n = length(fleet.locatebus)
    return -sum(gsdf_line[fleet.locatebus[k]] * p_elec[(s - 1) * n + k, t] for k in 1:n)
end

println("已注册自定义节点设备扩展: ElectrolyzerFleet")
