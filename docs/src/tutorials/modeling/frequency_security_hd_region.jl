# Copyright (c) 2024-2027 YipingYUAN and contributors                           #src
# Licensed under the MIT License. See LICENSE in the repository root.            #src

# # 频率安全约束与 H–D 频率安全域 (FRSR)
#
# 本教程系统演示 `ModuleUnitCommitmentToolkit.jl` 中的纯 MILP 频率安全约束体系，涵盖：
#
# * 常规同步机组 (`H, D, K, F, T, R`) 与风电虚拟惯量/阻尼 (`Fcmode, Kw, Rw, Mw, Dw, Tw`) 参数构建
# * 二阶系统频率响应 (SFR) 解析物理与**惯量–阻尼频率安全域 (H–D FRSR)** 独立评估
# * 三种频率建模模式（`"legacy"`、`"hd_region"`、`"hybrid"`）同口径对比
# * 多区域分群 H–D 频率安全评估 (`extract_uc_hd_parameters_by_area`)

using ModuleUnitCommitmentToolkit

# ## 1. 二阶 SFR 物理基础与 H–D 频率安全域独立评估
#
# 在系统基准容量 $S_{\mathrm{base}} = \sum P_i^{\max} + \sum P_w^{\max}$ 下，系统频率动态由二阶 SFR 模型描述：
#
# ```math
# 2 H \frac{\mathrm{d}\Delta f}{\mathrm{d}t} = \Delta P_m - D \Delta f - \Delta P, \qquad
# \frac{\Delta P_m(s)}{\Delta f(s)} = -K \frac{1 + F_H T s}{1 + T s}
# ```
#
# 即使不启动完整优化求解器，也可以独立评估任意算例的 H–D 安全域并提取纯线性切平面割：

data = load_uc_data(input = :excel, scenario_limit = 1)
Δp_contingency = maximum(data.units.p_max) * 0.25

hd_params = extract_uc_hd_parameters(
    data.units,
    data.winds,
    Δp_contingency;
    f0_hz = 50.0,
    rocof_limit_hz_per_s = 4.5,
    nadir_limit_hz = 0.8,
    qss_limit_hz = 0.5,
)

hd_region = assess_hd_frequency_region(hd_params)
println("--- H-D 频率安全域摘要 ---")
println(hd_region_summary_dataframe(hd_region))

cuts = build_hd_linear_cuts(hd_region; max_cuts = 6)
println("\n--- 提取的纯 MILP 线性割 (H_sync + beta_m * D_sync >= alpha_m) ---")
println(hd_cuts_dataframe(cuts))

# ## 2. 在 `solve_uc` 中对比 `"legacy"` / `"hd_region"` / `"hybrid"`
#
# 通过 `FREQUENCY_MODEL_MODE` 一键切换三种频率约束模式：
# - **`"legacy"`**：经典三特征仿射拟合频率安全约束（RoCoF + QSS + Nadir 仿射割 + SFR 备用）
# - **`"hd_region"`**：基于二阶 SFR 物理构造的纯 MILP 惯量–阻尼安全域线性割
# - **`"hybrid"`**：同时启用两套约束用于保守校核

for mode in ("legacy", "hd_region", "hybrid")
    res = solve_uc(
        algorithm = :benchmark,
        input = :excel,
        scenario_limit = 1,
        solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
        calibration = (
            MODEL_CONSIDER_BESS = false,
            MODEL_CONSIDER_FREQUENCY_CONTROL = true,
            FREQUENCY_MODEL_MODE = mode,
            FREQUENCY_BASE_HZ = 50.0,
            FREQUENCY_ROCOF_LIMIT_HZ_PER_S = 4.5,
            FREQUENCY_NADIR_LIMIT_HZ = 0.8,
            FREQUENCY_QSS_LIMIT_HZ = 0.5,
            FREQUENCY_HD_MAX_CUTS = 6,
        ),
        output_dir = "output/tutorials/freq_mode/$(mode)",
        verbosity = :silent,
    )
    println(
        rpad(mode, 12),
        " | status=", rpad(res.status, 10),
        " | obj=", res.objective,
        " | time=", round(something(res.runtime_seconds, NaN); digits = 2), "s",
    )
end

# ## 3. 强化 Benders + H–D 频率安全域 + 单调频率逻辑割
#
# 在多场景随机 SCUC 中，结合 `FREQUENCY_MODEL_MODE = "hd_region"` 与 `BENDERS_ENABLE_FREQUENCY_LOGIC_CUTS = true`，可在主问题中直接剪除频率不可行的启停组合：

res_benders_hd = solve_uc(
    algorithm = :benders,
    input = :excel,
    scenario_limit = 3,
    solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
    calibration = (
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = true,
        FREQUENCY_MODEL_MODE = "hd_region",
        FREQUENCY_NADIR_LIMIT_HZ = 0.8,
        BENDERS_ENABLE_JENSEN_CUTS = true,
        BENDERS_ENABLE_FREQUENCY_LOGIC_CUTS = true,
        BENDERS_MAX_ITERATIONS = 100,
    ),
    output_dir = "output/tutorials/freq_hd_benders",
    verbosity = :summary,
)
println("H-D Benders 状态: ", res_benders_hd.status, " | 目标: ", res_benders_hd.objective)

# ## 4. 多区域分群 H–D 频率安全参数提取
#
# 当 `ThermalUnits.area` 包含多个分区编号时，可直接按区域提取独立等值参数并调用 `add_multi_area_hd_frequency_constraints!`：

params_by_area = extract_uc_hd_parameters_by_area(data.units, data.winds, Δp_contingency)
for (area_id, p) in sort(collect(params_by_area); by = first)
    println(
        "区域 ", area_id,
        " | delta_p_pu=", round(p.delta_p_pu; digits = 4),
        " | K_eq=", round(p.droop_gain_K; digits = 3),
        " | H_vsm=", round(p.H_vsm; digits = 3),
    )
end

# !!! warning "无一次调频机组参数规范"
#     不参与一次调频的常规机组（如核电、定出力火电），在 `frequency_parameters` 中应将 `K = 0.0`、**`R = 1.0`**（切勿将 `R` 设为 `0.0`），以防止等值计算时发生除零。
