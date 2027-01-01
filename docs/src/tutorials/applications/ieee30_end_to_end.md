# IEEE 30 节点含风电、调频与数据中心完整实战

本教程对照仓库中的综合示例脚本 `examples/unified_api/07_ieee30_frequency_datacenter_uc.jl`，演示如何从零组装一个贴近真实科研论文标准的 7 阶段端到端工作流：

1. 加载 `:ieee30` 标准化 `PowerSystems.System`；
2. 检查并导出节点、火电、线路、负荷基础边界；
3. 自动生成常规机组 6 项调频参数 (`H, D, K, F, T, R`)；
4. 在指定节点注入指定渗透率（如 5%）的风电场，并配置虚拟惯量与一次调频 (`Fcmode, Kw, Rw, Mw, Dw, Tw`)；
5. 在指定节点挂载 20 MW 柔性数据中心；
6. 调用 `load_uc_data` 核对归一化数据维度与有效配置；
7. 通过 `UCSolveRequest` 一键在 `:benchmark` / `:benders` / `:ccg` 间切换求解，并将所有输入与结果落盘为结构化 CSV。

---

## 1. 快速运行现成脚本

你可以先用 4 小时快速窗口验证完整链路：

```bash
# 仅检查数据桥接与导出 12 张输入快照 CSV（不启动优化器）
UC_HORIZON=4 UC_RUN_SOLVE=0 \
  julia --project=. examples/unified_api/07_ieee30_frequency_datacenter_uc.jl

# 启动 4 小时冒烟优化（默认 benchmark）
UC_HORIZON=4 UC_ALGORITHM=benchmark \
  julia --project=. examples/unified_api/07_ieee30_frequency_datacenter_uc.jl

# 切换为完整 24 小时 + Benders 或 CCG
UC_HORIZON=24 UC_ALGORITHM=benders UC_SCENARIO_LIMIT=3 \
  julia --project=. examples/unified_api/07_ieee30_frequency_datacenter_uc.jl
```

脚本支持通过环境变量灵活调整实验边界：
- `UC_ALGORITHM`：`benchmark` | `benders` | `ccg`
- `UC_HORIZON`：调度时段数（默认 `24`）
- `UC_SCENARIO_LIMIT`：随机风电场景数（默认 `1`）
- `UC_WIND_PENETRATION`：风电装机占常规装机比例（默认 `0.05`）
- `UC_FREQUENCY_CONTINGENCY_FRACTION`：频率扰动比例（默认 `0.05`）
- `UC_RUN_SOLVE`：`1` 求解 / `0` 仅检查并导出输入快照

---

## 2. 完整分步代码拆解

下面展示如何在你自己的脚本中复现上述 7 阶段流程：

```julia
using ModuleUnitCommitmentToolkit
using PowerSystems

# === 阶段 1：构建标准 IEEE 30 节点系统 ===
sys = build_system_from_powersystems(:ieee30)
base_mva = get_base_power(sys)
println("IEEE 30 系统基准容量 = ", base_mva, " MVA")

# === 阶段 2：在 Bus 5 添加 5% 渗透率风电场 ===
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

# === 阶段 3：合并常规机组 + 风电虚拟调频参数 ===
thermal_freq = generate_frequency_parameters(sys)
wind_freq = Dict(
    "Wind Farm 1" => (Fcmode = 1.0, Kw = 0.08, Rw = 0.10, Mw = 1.50, Dw = 0.40, Tw = 5.0),
)
frequency_parameters = merge(thermal_freq, wind_freq)

# === 阶段 4：在 Bus 5 挂载 20 MW 柔性数据中心 ===
horizon = 24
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

# === 阶段 5：预检查统一桥接数据 ===
calibration = (
    MODEL_IS_NETWORK_CON = true,
    MODEL_CONSIDER_BESS = false,
    MODEL_CONSIDER_FREQUENCY_CONTROL = true,
    MODEL_CONSIDER_DATA_CENTER = true,
    FREQUENCY_MODEL_MODE = "hd_region",
    FREQUENCY_CONTINGENCY_FRACTION = 0.05,
    FREQUENCY_NADIR_LIMIT_HZ = 0.8,
)

# === 阶段 6：构造 UCSolveRequest 并求解 ===
req = UCSolveRequest(
    algorithm = :benchmark,
    input = :powersystems,
    sys = sys,
    scenario_limit = 1,
    horizon = horizon,
    frequency_parameters = frequency_parameters,
    data_centers = data_centers,
    solver_options = SolverOptions(mip_gap = 1e-3, threads = 4, silent = true),
    calibration = calibration,
    output_dir = "output/tutorials/ieee30_e2e",
    verbosity = :silent,
)

result = solve_uc(req)

# === 阶段 7：渲染标准分层报告并导出 CSV ===
print_uc_result(result; detail = true)
```

---

## 3. 输出目录结构解读

运行 `07_ieee30_frequency_datacenter_uc.jl` 后，输入快照与优化结果清晰分层保存，便于论文复现与交叉审校：

```text
output/examples/powersystems/ieee30/<algorithm>/<run_id>/
├── input/                                # 求解前冻结的 12 张完整输入边界快照
│   ├── 01_buses.csv
│   ├── 02_thermal_generators.csv         # 同时保留 source_p_max_pu、rating_pu 与 uc_p_max_pu
│   ├── 03_wind_generators.csv
│   ├── 04_branches.csv
│   ├── 05_loads.csv
│   ├── 06_thermal_frequency_parameters.csv
│   ├── 07_wind_frequency_parameters.csv
│   ├── 08_data_centers.csv
│   ├── 09_model_dimensions.csv
│   ├── 10_effective_config.csv           # load_uc_data 实际生效的配置
│   ├── 11_unified_wind_parameters.csv
│   └── 12_wind_availability.csv
├── result/                               # print_uc_result 导出的 01..09 结果汇总表
└── benchmark_uc/<run_id>/scheduling/     # 详细机组启停、出力与频率轨迹文件
```

!!! tip "从教学示例迁移到正式研究"
    示例中的 `UC_WIND_PENETRATION = 0.05` 与 `UC_FREQUENCY_CONTINGENCY_FRACTION = 0.05` 是为了保证 30 节点小系统轻松产生多机组启停组合的教学参数。正式研究时请根据实际规划新能源渗透率与最大单机/直流闭锁 $N-1$ 扰动重新设定。
