# Copyright (c) 2024-2027 YipingYUAN and contributors                           #src
# Licensed under the MIT License. See LICENSE in the repository root.            #src

# # 列与约束生成 (C&CG) 与 Wasserstein DRO
#
# 本教程演示如何使用列与约束生成算法 (`:ccg`) 求解两阶段随机机组组合与 **Wasserstein 分布鲁棒机组组合 (DRO-UC)**，并定量绘制成本随 Wasserstein 模糊集半径 $\varepsilon$ 变化的权衡曲线。

using ModuleUnitCommitmentToolkit
using DataFrames

# ## 1. Wasserstein 模糊集与 C&CG 主从结构
#
# 设风电场景池 $\{\xi_1, \dots, \xi_{N_S}\}$ 上的经验分布为 $p_0 = (1/N_S, \dots, 1/N_S)$，Wasserstein 模糊集定义为：
#
# ```math
# \mathcal{P}(\varepsilon) = \left\{ p \in \mathbb{R}_+^{N_S} \;\middle|\; \sum_{s=1}^{N_S} p_s = 1, \; W_r(p, p_0) \le \varepsilon \right\}
# ```
#
# - `CCG_DRO_ENABLED = false`（或 $\varepsilon = 0$）：标准有限场景 SAA 的 C&CG 求解；
# - `CCG_DRO_ENABLED = true`：每轮迭代固定启停方案 $x^{(k)}$ 后，评估全部候选场景 recourse 成本 $Q_s(x^{(k)})$，通过 Wasserstein 传输 LP 求解最恶劣概率分布 $p^* \in \mathcal{P}(\varepsilon)$，并将最恶劣的非活跃场景（连同其变量列与约束）动态并入主问题。

# ## 2. 运行标准 C&CG vs Wasserstein DRO-C&CG

res_saa = solve_uc(
    algorithm = :ccg,
    input = :excel,
    scenario_limit = 6,
    solver_options = SolverOptions(mip_gap = 1e-4, silent = true),
    calibration = (
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
        CCG_DRO_ENABLED = false,
        CCG_INITIAL_SCENARIOS = 2,
        CCG_INITIAL_POLICY = "netload",
        CCG_SCENARIOS_PER_ITERATION = 2,
        CCG_MAX_ITERATIONS = 15,
        CCG_GAP_TOL = 1e-3,
    ),
    output_dir = "output/tutorials/ccg/saa",
    verbosity = :summary,
)

res_dro = solve_uc(
    algorithm = :ccg,
    input = :excel,
    scenario_limit = 6,
    solver_options = SolverOptions(mip_gap = 1e-4, silent = true),
    calibration = (
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
        CCG_DRO_ENABLED = true,
        CCG_DRO_RADIUS = 0.05,
        CCG_WASSERSTEIN_POWER = 1.0,
        CCG_INITIAL_SCENARIOS = 2,
        CCG_INITIAL_POLICY = "netload",
        CCG_SCENARIOS_PER_ITERATION = 2,
        CCG_MAX_ITERATIONS = 15,
        CCG_GAP_TOL = 1e-3,
    ),
    output_dir = "output/tutorials/ccg/dro_005",
    verbosity = :summary,
)

println("SAA 目标值       : ", res_saa.objective)
println("DRO(ε=0.05) 目标值: ", res_dro.objective)

# ## 3. 扫描 Wasserstein 半径 $\varepsilon$ 绘制鲁棒保守度曲线
#
# 随着 $\varepsilon$ 增大，模糊集扩大，最恶劣期望调度成本呈单调非降趋势：

curve_rows = NamedTuple[]
for radius in (0.0, 0.01, 0.03, 0.05, 0.10)
    r = solve_uc(
        algorithm = :ccg,
        input = :excel,
        scenario_limit = 6,
        solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
        calibration = (
            MODEL_CONSIDER_BESS = false,
            MODEL_CONSIDER_FREQUENCY_CONTROL = false,
            CCG_DRO_ENABLED = radius > 0,
            CCG_DRO_RADIUS = radius,
            CCG_INITIAL_SCENARIOS = 2,
            CCG_SCENARIOS_PER_ITERATION = 2,
            CCG_MAX_ITERATIONS = 15,
        ),
        output_dir = "output/tutorials/ccg/curve_r_$(radius)",
        verbosity = :silent,
    )
    push!(curve_rows, (
        epsilon = radius,
        status = r.status,
        upper_bound = r.upper_bound,
        lower_bound = r.lower_bound,
        gap = r.gap,
        runtime_s = round(something(r.runtime_seconds, NaN); digits = 2),
    ))
end

println(DataFrame(curve_rows))

# ## 4. 多线程命令行驱动（大规模场景池）
#
# ```bash
# CCG_SCENARIO_LIMIT=20 CCG_INITIAL_SCENARIOS=3 CCG_SCENARIOS_PER_ITERATION=2 \
# CCG_MAX_ITERATIONS=20 CCG_DRO_ENABLED=1 CCG_DRO_RADIUS=0.05 \
# CCG_PARALLEL_RECOURSE=1 CCG_RECOURSE_THREADS=1 \
#   julia -t auto --project=. tools/ccg/driver.jl
# ```
