# Copyright (c) 2024-2027 YipingYUAN and contributors                           #src
# Licensed under the MIT License. See LICENSE in the repository root.            #src

# # 储能系统 (BESS/PSS) 与柔性数据中心建模
#
# 本教程演示如何在 `ModuleUnitCommitmentToolkit.jl` 中启用并联合调度两类核心灵活性资源：
#
# 1. **电池 / 抽蓄储能系统 (BESS / PSS)**：`MODEL_CONSIDER_BESS = true`
# 2. **空间耦合柔性数据中心 (Data Centers)**：`MODEL_CONSIDER_DATA_CENTER = true`

using ModuleUnitCommitmentToolkit
using JuMP

# ## 1. 储能系统 (BESS / PSS) 物理约束与调度
#
# 开启 `MODEL_CONSIDER_BESS = true` 且系统存在储能单元 (`NC > 0`) 时，`add_storage_constraints!` 会施加完整的储能运行约束：
#
# - 充放电功率上限与互斥状态：$\kappa^+_{c,t} + \kappa^-_{c,t} \le 1$
# - 时段间充放电爬坡约束：$|p^c_{\pm,t} - p^c_{\pm,t-1}| \le \gamma_{\pm}$
# - 荷电状态 (SoC) 能量平衡与上下限：
#
# ```math
# q_{c,t} = q_{c,t-1} + \eta^+_c p^c_{+,t} - \frac{1}{\eta^-_c} p^c_{-,t}, \qquad Q_c^{\min} \le q_{c,t} \le Q_c^{\max}
# ```
#
# - 始末电量闭合约束：$0.99 Q_{c,0} \le q_{c,N_T} \le 1.01 Q_{c,0}$
# - 日内充放电循环次数上限（$\le 5$ 次）

res_bess = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
    calibration = (
        MODEL_CONSIDER_BESS = true,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
        MODEL_CONSIDER_DATA_CENTER = false,
    ),
    output_dir = "output/tutorials/bess_demo",
    verbosity = :summary,
)

model_bess = res_bess.model
if has_uc_variable(model_bess, :bess_soc)
    soc = value.(uc_variable(model_bess, :bess_soc))
    p_chg = value.(uc_variable(model_bess, :bess_charge))
    p_dis = value.(uc_variable(model_bess, :bess_discharge))
    println("首台储能 SoC 轨迹 : ", round.(soc[1, :]; digits = 3))
    println("首台储能充电功率  : ", round.(p_chg[1, :]; digits = 3))
    println("首台储能放电功率  : ", round.(p_dis[1, :]; digits = 3))
end

# !!! note "Benders 分解中的储能协同"
#     在 `:benders` 模式下启用储能时，二元充放电逻辑由主问题与**储能逻辑割 (`BENDERS_ENABLE_STORAGE_LOGIC_CUTS = true`)** 协同处理，从而保持场景子问题为纯连续 LP。

# ## 2. 柔性数据中心 (Data Centers) 建模
#
# 数据中心功耗由静息功耗、算力任务到达与服务器频率-电压响应共同决定（详见 `src/unit_commitment/data_centers/model.jl`）：
#
# ```math
# P_{\mathrm{dc},s,t} = P^{\mathrm{idle}}_{\mathrm{dc}} + \frac{c_{\mathrm{sv},\mathrm{dc}}}{\mu_{\mathrm{dc}}} \cdot W_{\mathrm{dc},t} \cdot (f v^2 \lambda)_{\mathrm{dc},s,t}, \qquad P^{\min}_{\mathrm{dc}} \le P_{\mathrm{dc},s,t} \le P^{\max}_{\mathrm{dc}}
# ```
#
# 其中非线性项通过平方差重构和分段凸组合网格权重（网格点数由 `DATA_CENTER_NUM_SOS` 控制）线性化为纯 MILP，并通过 `device_net_injection` 自动计入节点潮流。
#
# 下面在 `:ieee30` 算例的节点 3 与节点 5 分别挂载一座柔性数据中心（功率单位 **MW**）：

data_centers = [
    (
        bus = 3,
        p_max = 15.0,
        p_min = 2.0,
        idle_power = 2.0,
        server_energy = 0.4,
        lambda = 0.25,
        mu = 1.0,
        workload = [0.6, 0.8, 1.0, 0.7],
    ),
    (
        bus = 5,
        p_max = 20.0,
        p_min = 3.0,
        idle_power = 3.0,
        server_energy = 0.5,
        lambda = 0.20,
        mu = 1.0,
        workload = fill(0.85, 4),
    ),
]

res_dc = solve_uc(
    algorithm = :benchmark,
    input = :powersystems,
    case_name = :ieee30,
    scenario_limit = 1,
    horizon = 4,
    data_centers = data_centers,
    solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
    calibration = (
        MODEL_CONSIDER_DATA_CENTER = true,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
        MODEL_CONSIDER_BESS = false,
    ),
    output_dir = "output/tutorials/datacenter_ieee30",
    verbosity = :summary,
)

dc_power = value.(res_dc.model[:dc_p])
println("节点 3 数据中心功耗 (p.u.): ", round.(dc_power[1, :]; digits = 4))
println("节点 5 数据中心功耗 (p.u.): ", round.(dc_power[2, :]; digits = 4))

# ## 3. 储能与数据中心联合调度
#
# 在 `calibration` 中同时开启 `MODEL_CONSIDER_BESS = true` 与 `MODEL_CONSIDER_DATA_CENTER = true` 即可在同一个模型中评估源网荷储协同效益：

res_joint = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
    calibration = (
        MODEL_CONSIDER_BESS = true,
        MODEL_CONSIDER_DATA_CENTER = true,
        MODEL_IS_NETWORK_CON = true,
    ),
    output_dir = "output/tutorials/bess_dc_joint",
    verbosity = :summary,
)
println("储能 + 数据中心联合调度状态: ", res_joint.status, " | 目标: ", res_joint.objective)
