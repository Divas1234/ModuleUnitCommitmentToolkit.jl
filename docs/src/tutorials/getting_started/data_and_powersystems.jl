# Copyright (c) 2024-2027 YipingYUAN and contributors                           #src
# Licensed under the MIT License. See LICENSE in the repository root.            #src

# # 多源数据加载与 PowerSystems.jl
#
# 本教程对应 JuMP.jl 文档中的 *Getting started with data*，介绍 `ModuleUnitCommitmentToolkit.jl` 的统一数据适配层 `load_uc_data`、`UCInputSpec` 与强类型问题容器 `UCProblemData`，涵盖三种输入模式：
#
# 1. **Excel 工作簿** (`input = :excel`)
# 2. **PowerSystems.jl 原生系统与内置算例库** (`input = :powersystems`)
# 3. **PowerSystems.jl + 项目扩展 CSV 目录** (`input = :powersystems_csv`)

using ModuleUnitCommitmentToolkit
using PowerSystems

# ## 1. 统一数据入口：`load_uc_data` 与 `UCInputSpec`
#
# 在启动优化之前，建议先加载数据并检查系统维度与边界条件。可以先声明可复用的 `UCInputSpec`，再传给 `load_uc_data`：

spec = UCInputSpec(
    input = :excel,
    scenario_limit = 3,
    data_file = "data/data.xlsx",
)

data = load_uc_data(spec)
prob = UCProblemData(data)

println("节点数 NB = ", prob.NB)
println("常规机组数 NG = ", prob.NG)
println("输电线路数 NL = ", prob.NL)
println("负荷数 ND = ", prob.ND)
println("调度时段数 NT = ", prob.NT)
println("储能数 NC = ", prob.NC)
println("数据中心数 ND2 = ", prob.ND2)
println("风电场数 NW = ", prob.NW)
println("风电场景数 NS = ", prob.NS)
println("均匀场景概率 = ", data.full_scenario_probability)
println("首台常规机组最大出力 (p.u.) = ", prob.units.p_max[1])

# !!! tip "兼容字段别名"
#     `UCProblemData` 中的储能字段名为 `storages`、数据中心字段名为 `data_centers`，同时自动兼容历史字段 `psses` 与 `DataCentras`。

# ## 2. 数据源一：Excel 工作簿 (`input = :excel`)
#
# 仓库 `data/` 目录内置了多个不同规模的测试工作簿：
#
# | 文件路径 | 典型用途 |
# | --- | --- |
# | `data/data.xlsx` | 默认教学与随机 SCUC 验证算例 |
# | `data/data_118.xlsx` | 118 节点大规模网络 SCUC 算例 |
# | `data/data_118_clustered_pcm.xlsx` | 含严格同质机组簇（108 台物理机 → 54 簇）的 118 节点 PCM 算例 |
# | `data/data_118_clustered_pcm_10x.xlsx` | 10 倍扩展规模（1080 台机组）压力测试算例 |
#
# 通过 `data_file` 即可指定任意自定义工作簿路径：

data_118 = load_uc_data(
    input = :excel,
    data_file = "data/data_118.xlsx",
    scenario_limit = 1,
)
println("118 节点 Excel 算例: NB=$(data_118.NB), NG=$(data_118.NG), NL=$(data_118.NL)")

# ## 3. 数据源二：PowerSystems.jl 原生系统与算例目录 (`input = :powersystems`)
#
# 本工具包维护了稳定的 `PowerSystems.jl` 算例别名目录，屏蔽底层 `PowerSystemCaseBuilder` 版本差异和冗长的反序列化提示日志。
#
# ### 3.1 浏览全部内置算例别名

for c in list_powersystems_cases()
    println(rpad(String(c.alias), 24), " => ", rpad(c.case_name, 26), " | ", c.description)
end

# ### 3.2 按别名直接构建与加载 `:ieee30`

sys30 = build_system_from_powersystems(:ieee30)
println("IEEE 30 系统基准容量 (MVA): ", get_base_power(sys30))

data_ieee30 = load_uc_data(
    input = :powersystems,
    sys = sys30,
    scenario_limit = 1,
    horizon = 24,
)
println("IEEE 30 桥接维度: NB=$(data_ieee30.NB), NG=$(data_ieee30.NG), NL=$(data_ieee30.NL), ND=$(data_ieee30.ND)")

# ### 3.3 附加调频参数与柔性数据中心后直接求解
#
# `generate_frequency_parameters(sys; overrides = ...)` 会按燃料类型启发式自动为全部常规机组生成 `(H, D, K, F, T, R)` 参数；外部传入的 `data_centers` 功率参数单位为 **MW**，桥接层会自动换算为系统标幺值：

freq_params = generate_frequency_parameters(sys30)

data_centers = [
    (
        bus = 5,
        p_max = 20.0,
        p_min = 0.0,
        idle_power = 2.0,
        server_energy = 0.5,
        lambda = 0.2,
        mu = 1.0,
        workload = fill(1.0, 4),
    ),
]

res_ieee30 = solve_uc(
    algorithm = :benchmark,
    input = :powersystems,
    sys = sys30,
    scenario_limit = 1,
    horizon = 4,
    frequency_parameters = freq_params,
    data_centers = data_centers,
    solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
    calibration = (
        MODEL_CONSIDER_FREQUENCY_CONTROL = true,
        MODEL_CONSIDER_DATA_CENTER = true,
        FREQUENCY_CONTINGENCY_FRACTION = 0.05,
        FREQUENCY_NADIR_LIMIT_HZ = 0.8,
    ),
    output_dir = "output/tutorials/data_ieee30",
    verbosity = :summary,
)
println("IEEE 30 4h 冒烟求解状态: ", res_ieee30.status, " | 目标: ", res_ieee30.objective)

# !!! warning "标幺值 (Per-Unit) 黄金法则"
#     1. `PowerSystems.System` 内部组件已采用 `SYSTEM_BASE` 标幺值，桥接层直接保留，**不会**二次除以 `base_power`。
#     2. 仅外部传入的 `data_centers` 参数采用 **MW** 单位，并在桥接入口处自动折算为标幺值。
#     3. `sys` 与 `case_name` 不可同时传入；外部 `.m` / `.raw` 文件路径可直接传给 `build_system_from_powersystems("/path/to/case.m")`。

# ## 4. 数据源三：PowerSystems + 项目扩展 CSV 目录 (`input = :powersystems_csv`)
#
# 当需要从外部 CSV 维护机组启停、调频、储能、风电出力和数据中心算力负载时，同时传入 `sys` 与 `case_dir`：
#
# ```julia
# data_csv = load_uc_data(
#     input = :powersystems_csv,
#     sys = sys30,
#     case_dir = "/path/to/case_dir",
#     scenario_limit = 5,
# )
# ```
#
# 该目录至少需包含 `thermal_uc.csv`，启用对应模块时按需提供 `frequency_parameters.csv`、`storage_uc.csv`、`renewable_profiles.csv`、`data_centers.csv` 和 `data_center_workloads.csv`。
