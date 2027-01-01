# Copyright (c) 2024-2027 YipingYUAN and contributors                           #src
# Licensed under the MIT License. See LICENSE in the repository root.            #src

# # 强化多割 Benders 分解
#
# 本教程对应 JuMP.jl 中的 *Benders decomposition* 教程，深入展示 `ModuleUnitCommitmentToolkit.jl` 的强化多割 Benders 分解框架，包括：
#
# * 统一入口 `solve_uc(algorithm = :benders, ...)` 的推荐用法
# * 三大加强技术：**分组 Jensen 不等式加强割**、**单调频率启停逻辑割**与**储能逻辑割**
# * 底层调试接口 `build_benders_setup` 与 `multiple_benders_decomposition_scuc`

using ModuleUnitCommitmentToolkit
using JuMP

# ## 1. 强化多割 Benders 核心原理
#
# 主问题决策第一阶段启停二元变量 $(x, u, v)$ 与各场景 recourse 下界 $\theta_s$，固定启停后对各场景独立求解纯连续 LP 再调度子问题并回传割平面：
#
# 1. **多割最优性/可行性割 (`MODEL_CONSIDER_MULTI_CUTS = 1`)**：每个场景独立生成 $\theta_s$ 下界割，显著加快收敛。
# 2. **分组 Jensen 不等式加强割 (`BENDERS_ENABLE_JENSEN_CUTS = true`)**：将场景池划分为最多 `BENDERS_JENSEN_MAX_GROUPS`（默认 4）组 $G_m$，利用凸 recourse 函数性质
#
# ```math
# \frac{1}{|G_m|} \sum_{s \in G_m} Q_s(x) \ge Q_{\bar{\xi}_{G_m}}(x)
# ```
#
# 在组均值场景 $\bar{\xi}_{G_m}$ 上快速生成全局有效下界割，大幅抬升早期迭代下界。
#
# 3. **单调频率启停逻辑割 (`BENDERS_ENABLE_FREQUENCY_LOGIC_CUTS = true`)**：利用频率安全裕度关于启停向量的单调性，向主问题注入静态覆盖割与时序提升逻辑割，剪除频率不可行启停空间。

# ## 2. 推荐用法：通过统一入口 `solve_uc` 求解

result = solve_uc(
    algorithm = :benders,
    input = :excel,
    scenario_limit = 4,
    solver_options = SolverOptions(mip_gap = 1e-4, threads = 4, silent = true),
    calibration = (
        MODEL_CONSIDER_MULTI_CUTS = 1,
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = true,
        FREQUENCY_MODEL_MODE = "hd_region",
        FREQUENCY_NADIR_LIMIT_HZ = 0.8,
        BENDERS_MAX_ITERATIONS = 120,
        BENDERS_ENABLE_JENSEN_CUTS = true,
        BENDERS_JENSEN_MAX_GROUPS = 4,
        BENDERS_ENABLE_FREQUENCY_LOGIC_CUTS = true,
        BENDERS_PARALLEL_SUBPROBLEMS = false,
    ),
    output_dir = "output/tutorials/benders_strengthened",
    verbosity = :summary,
)

println("收敛状态 : ", result.status)
println("上界 UB  : ", result.upper_bound)
println("下界 LB  : ", result.lower_bound)
println("最终间隙 : ", result.gap)
println("迭代轮数 : ", result.iterations)

# ## 3. 底层研究与调试接口：`build_benders_setup`
#
# 当你需要检查主问题/子问题结构、注入自定义割平面或追踪每轮对偶信息时，可以直接使用 `build_benders_setup` 获取命名结构体 `BendersSetup`：

setup = build_benders_setup(
    input = :excel,
    scenario_limit = 2,
)

println("主问题变量数  : ", JuMP.num_variables(setup.master_model))
println("场景子问题数  : ", length(setup.batch_subproblems))
println("Jensen 分组数 : ", setup.jensen_groups === nothing ? 0 : length(setup.jensen_groups))

benders_raw = multiple_benders_decomposition_scuc(
    setup.master_model,
    setup.sub_model,
    setup.master_struct,
    setup.batch_subproblems,
    setup.winds,
    setup.config_param,
    setup.NG,
    setup.NT,
    length(setup.winds.index),
    setup.ND,
    setup.NL;
    jensen_subproblem_groups = setup.jensen_groups,
    units = setup.units,
)

println("底层求解状态: ", benders_raw.status, " | 迭代次数: ", benders_raw.iterations)

# !!! tip "并行子问题加速"
#     当场景数较多（如 `NS >= 8`）时，可使用 `julia -t auto` 启动，并在 `calibration` 中设置 `BENDERS_PARALLEL_SUBPROBLEMS = true` 与 `BENDERS_SUBPROBLEM_SOLVER_THREADS = 1`。
