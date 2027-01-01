# Copyright (c) 2024-2027 YipingYUAN and contributors                           #src
# Licensed under the MIT License. See LICENSE in the repository root.            #src

# # 2×2 正交生产成本模拟 (PCM)
#
# 本教程演示 `ModuleUnitCommitmentToolkit.jl` 的长周期生产成本模拟 (Production Cost Modeling, PCM) 引擎。它沿两条正交轴组织：
#
# | 建模粒度 ＼ 滚动时域策略 | 固定无交叠 (`FixedHorizonPolicy`) | CART 自适应交叠 (`AdaptiveOverlapPolicy`) |
# | --- | --- | --- |
# | **物理单机 (`SingleUnitFormulation`)** | `:standard` / `:pcm_standard` | `:adaptive_overlap` / `:pcm_adaptive_overlap` |
# | **同质聚类+解聚 (`ClusteredFormulation`)** | `:clustered` / `:pcm_clustered` | `:clustered_overlap` / `:pcm_clustered_adaptive` |
# | **全时域精确参照 (Integrated UC)** | `:benchmark` / `:pcm_integrated` | — |

using ModuleUnitCommitmentToolkit

# ## 1. 构造 `PCMConfig` 并查看正交方法映射
#
# 使用 `data/data_118_clustered_pcm.xlsx`（108 台物理火电机组可严格归并为 54 个同质虚拟机组）配置一个 2 天（`2 × 24h`）快速对比实验：

cfg = PCMConfig(
    window_hours = 24,
    intervals = 2,
    load_profile = "baseline",       # 可选 "baseline" | "smooth" | "extreme_ramp"
    performance_mode = "fast",       # 可选 "fast" | "balanced"
    network_constraints = false,
    random_seed = 20260809,
    data_file = "data/data_118_clustered_pcm.xlsx",
)

for m in PCM_MATRIX_METHODS
    name, form, policy, is_bench = pcm_method_spec(m; cfg = cfg)
    println(rpad(String(name), 20), " => (", typeof(form), ", ", typeof(policy), ")")
end

# ## 2. 通过 `solve_uc` 或 `run_pcm` 运行单一 PCM 方法
#
# ### 方式 A：通过强类型 `PCMAlgorithm` 调用 `solve_uc`

res_uc_pcm = solve_uc(
    PCMAlgorithm(
        method = :clustered,
        profile = :baseline,
        intervals = 2,
        window_hours = 24,
        performance_mode = :fast,
    );
    data_file = "data/data_118_clustered_pcm.xlsx",
    verbosity = :summary,
)
println("solve_uc(PCMAlgorithm) 目标成本: ", res_uc_pcm.objective)

# ### 方式 B：使用正交类型直接派发 `run_pcm`

res_direct = run_pcm(
    ClusteredFormulation(),
    AdaptiveOverlapPolicy(window_hours = 24, intervals = 2, max_overlap_hours = 12);
    cfg = cfg,
    label = "clustered_adaptive_demo",
)
println("直接派发总成本: ", res_direct.total_cost, " | 耗时 (s): ", res_direct.runtime_seconds)

# ## 3. 一键执行 2×2 全矩阵 vs 全时域精确基准对比 (`compare_pcm_methods`)
#
# `compare_pcm_methods` 在完全相同的负荷形态和风电种子下，依次求解全时域基准（`intervals × window_hours`）以及 4 种 PCM 方法，自动计算成本误差百分比 (`cost_error_pct`) 与加速比 (`speedup_vs_bench`)：

summary_df, pcm_results, csv_path = compare_pcm_methods(
    methods = PCM_MATRIX_METHODS,
    include_benchmark = true,
    cfg = cfg,
    output_dir = "output/tutorials/pcm_2x2_compare",
)

println("对比结果已导出至: ", csv_path)

# ## 4. 同质聚类物理解聚机制说明
#
# `ClusteredFormulation()` 的状态计数满足：
#
# ```math
# U_{g,t} - U_{g,t-1} = Y_{g,t} - Z_{g,t}, \qquad 0 \le U_{g,t} \le N_g
# ```
#
# 求解聚类主问题后，引擎会自动执行完整的物理闭环验证：
# 1. **连续驻留流可行性检查** (`check_cluster_trajectory_feasibility`)；
# 2. **匿名路径分解与物理机组指派** (`decompose_state_flow_to_paths`, `assign_paths_to_physical_units`)；
# 3. **固定物理启停后的 PTDF 网络联合调度**（越限线路反馈主问题，仍不可行时自动安全回退单机 SCUC）。
#
# ## 5. 命令行套件入口
#
# ```bash
# # 单一方法 CLI 入口
# PCM_METHOD=clustered_overlap PCM_INTERVALS=3 PCM_WINDOW_HOURS=24 \
# MODULE_UC_DATA_FILE=data/data_118_clustered_pcm.xlsx \
#   julia --project=. tools/pcm/main.jl
#
# # 全套多尺度/多负荷形态基准对比与自动制图
# julia --project=. tools/pcm/benchmark/run_suite.jl
# ```
