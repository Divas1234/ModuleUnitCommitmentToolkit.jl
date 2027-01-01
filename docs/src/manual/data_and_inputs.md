# 数据结构与标幺值约定 (Data & Inputs)

本页汇总 `ModuleUnitCommitmentToolkit.jl` 的核心领域结构体字段、输入加载方式与单位制约定。

---

## 1. 统一数据容器 `UCProblemData`

`UCProblemData` 将全部组件结构体和系统维度打包为一个强类型容器，避免在函数间传递 15~20 个位置参数：

```julia
data = load_uc_data(input = :excel, scenario_limit = 2)
prob = UCProblemData(data)
```

| 字段 | 类型 / 说明 |
| --- | --- |
| `config_param` | `UCConfig`：模型开关、权重、惩罚与收敛参数 |
| `units` | `ThermalUnits`：火电/常规同步机组集合 |
| `lines` | `TransmissionLines`：输电线路参数与限额 |
| `loads` | `Loads`：节点与时段负荷曲线 |
| `storages`（兼容 `psses`） | `StorageUnits`：储能/抽蓄参数 |
| `winds` | `WindUnits`：风电场装机、位置与多场景归一化曲线 |
| `data_centers`（兼容 `DataCentras`） | `DataCenters`：柔性数据中心参数与算力负载 |
| `NB, NG, NL, ND, NT, NC, ND2, NW, NS` | 节点、常规机组、线路、负荷、时段、储能、数据中心、风电、场景数 |

---

## 2. 核心领域结构体字段说明

### `UCConfig`（兼容别名 `config`）

控制全部 SCUC 物理模块开关与系数，由 `config_from_env()` 自动从环境变量与 `config/runtime_config.toml` 构建：

- **结构开关**：`is_network_con`、`is_thermal_unit_con`、`is_wind_unit_con`、`is_system_con`、`is_piecewise_linear`、`num_segments`、`is_active_load`、`is_wind_integration`
- **惩罚与权重**：`alpha`、`beta`、`coal_price`、`load_cutting_coefficient`、`wind_cutting_coefficient`
- **高级模块开关**：`consider_data_center`、`consider_frequency_control`、`consider_bess`、`consider_multi_cuts`
- **迭代控制**：`max_iterations`、`calculation_precision`

> 惩罚口径统一由 `uc_load_curtailment_penalty(cfg)`（$= \text{load\_cutting\_coefficient} \times 10^4$）与 `uc_wind_curtailment_penalty(cfg)` 给出，确保 Benchmark、Benders、CCG 与结果导出模块口径严格一致。

### `ThermalUnits`（兼容别名 `unit`）

- **拓扑**：`index`, `locatebus`, `area`（频率分区 ID，默认全为 `1`）
- **出力与爬坡**：`p_max`, `p_min`, `ramp_up`, `ramp_down`, `startup_ramp`, `shutdown_ramp`
- **启停时序与初态**：`min_up_time`, `min_down_time`, `x_0`, `t_0`（历史连续开机时长）, `t_1`（历史连续停机时长）, `p_0`
- **成本**：`coeff_a`, `coeff_b`, `coeff_c`, `coeff_hot_startup`, `coeff_cold_startup`, `coeff_shutdown`, `cold_start_time_limit`
- **动态调频**：`Hg`, `Dg`, `Kg`, `Fg`, `Tg`, `Rg`

### `StorageUnits` / `DataCenters` / `TransmissionLines` / `Loads` / `WindUnits`

- **`StorageUnits`**：包含接入节点 `locatebus`、充放电功率上限 `p⁺, p⁻`、爬坡 `γ⁺, γ⁻`、SoC 上下限与初值 `Q_max, Q_min, P₀`、充放电效率 `η⁺, η⁻`。
- **`DataCenters`**：包含接入节点 `locatebus`、功率上下限 `p_max, p_min`、静息功耗 `idle_power`、能耗系数 `sv_constant`、服务参数 `λ, μ` 以及算力负载矩阵。
- **`WindUnits`**：包含 `index`, `locatebus`, `p_max`, `scenarios_nums`, `scenarios_curve`（`NS × NT` 归一化出力矩阵）及虚拟调频参数。

---

## 3. 标幺值 (Per-Unit) 与输入单位约定

| 数据源 | 组件功率单位 | 注意事项 |
| --- | --- | --- |
| Excel 工作簿 (`:excel`) | 按工作簿约定经 `format_uc_input_data` 归一化为内部标幺值 | 默认读取 `data/data.xlsx`，可通过 `data_file` 覆盖 |
| `PowerSystems.jl` 原生组件 (`:powersystems`) | 内部组件已处于 `SYSTEM_BASE` 标幺值 | 桥接层直接保留，**不会**二次除以 `base_power` |
| 外部传入的 `data_centers` 参数 | **MW** | 桥接层自动按系统基准容量换算为标幺值 |
| `frequency_parameters` | `H, T` 为秒 (s)；`D, K, F, R` 为标幺/无量纲 | 不参与一次调频的机组必须设 `K = 0.0, R = 1.0` |

---

## 4. `UCInputSpec` 与输入校验规则

- `input = :powersystems` 时，必须提供 `sys` 或 `case_name` 二者之一，且**不能同时提供**；
- `input = :powersystems_csv` 时，必须同时提供 `sys` 和 `case_dir`；
- `horizon` 必须为正整数；数据中心 `workload` 若短于 `horizon`，会自动使用末值填充；
- 独立数据校验可调用 `validate_inputs(...)` 提前检查维度与边界合理性。
