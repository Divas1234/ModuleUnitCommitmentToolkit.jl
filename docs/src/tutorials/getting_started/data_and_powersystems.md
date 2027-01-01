# 多源数据加载与 PowerSystems.jl

本教程对应 JuMP 文档中的 *Getting started with data*，详细介绍 `ModuleUnitCommitmentToolkit.jl` 的统一数据适配层 `load_uc_data`、`UCInputSpec` 与强类型容器 `UCProblemData`，涵盖三大数据源：

1. **Excel 工作簿** (`input = :excel`)
2. **PowerSystems.jl 原生系统与内置算例库** (`input = :powersystems`)
3. **PowerSystems.jl + 项目扩展 CSV 目录** (`input = :powersystems_csv`)

---

## 1. 统一数据入口：`load_uc_data` 与 `UCInputSpec`

在真正开始求解之前，往往需要先加载并检查系统边界（节点数、机组数、线路数、负荷曲线、风电场景和有效配置）。最简单的方法是调用 `load_uc_data`：

```julia
using ModuleUnitCommitmentToolkit

# 使用默认 Excel 文件 (data/data.xlsx) 加载 3 个随机风电场景
data = load_uc_data(input = :excel, scenario_limit = 3)

# 也可以先封装为 UCInputSpec 再加载，便于在多算法间复用同一输入描述
spec = UCInputSpec(
    input = :excel,
    scenario_limit = 3,
    data_file = "data/data.xlsx",
)
data2 = load_uc_data(spec)
```

### 检查返回的数据结构

`load_uc_data` 返回包含以下稳定字段的命名对象（同时可用 `UCProblemData(data)` 封装为强类型结构体）：

```julia
println("节点数 NB = ", data.NB)
println("常规机组数 NG = ", data.NG)
println("输电线路数 NL = ", data.NL)
println("负荷数 ND = ", data.ND)
println("调度时段数 NT = ", data.NT)
println("储能数 NC = ", data.NC)
println("数据中心数 ND2 = ", data.ND2)
println("风电场数 NW = ", data.NW)
println("风电场景数 NS = ", data.NS)
println("均匀场景概率 = ", data.full_scenario_probability)

# 转换为强类型问题数据容器
prob = UCProblemData(data)
println("首台机组最大出力 (p.u.): ", prob.units.p_max[1])
println("当前有效配置: ", prob.config_param)
```

!!! tip "兼容别名说明"
    `UCProblemData` 中的储能字段名为 `storages`、数据中心字段名为 `data_centers`，并自动向前兼容旧字段名 `psses` 与 `DataCentras`。

---

## 2. 数据源一：Excel 工作簿 (`input = :excel`)

仓库 `data/` 目录自带多个标准测试工作簿：

| 文件路径 | 典型用途 |
| --- | --- |
| `data/data.xlsx` | 默认快速验证与随机 UC 教学算例 |
| `data/data_118.xlsx` | 118 节点大规模网络 SCUC 测试 |
| `data/data_118_clustered_pcm.xlsx` | 含严格同质机组簇的 118 节点（108 台热机 → 54 簇）PCM 算例 |
| `data/data_118_clustered_pcm_10x.xlsx` | 10 倍扩展规模（1080 台机组）压力测试算例 |

通过 `data_file` 参数指定任意自定义 Excel 文件：

```julia
data_118 = load_uc_data(
    input = :excel,
    data_file = "data/data_118.xlsx",
    scenario_limit = 2,
)
```

底层的两步读取流水线也可以单独调用用于调试：
- `read_excel_sheets(filepath)`（兼容别名 `readxlssheet`）：读取全部工作表原始矩阵；
- `format_uc_input_data(...)`（兼容别名 `forminputdata`）：构建 `UCConfig`、`ThermalUnits`、`TransmissionLines`、`Loads`、`StorageUnits`、`DataCenters`。

---

## 3. 数据源二：PowerSystems.jl 原生系统 (`input = :powersystems`)

本工具包内置了与 NREL [PowerSystems.jl](https://github.com/NREL-SIIP/PowerSystems.jl) 和 `PowerSystemCaseBuilder.jl` 的无缝桥接层，并提供**稳定算例目录**，屏蔽不同版本 `PowerSystemCaseBuilder` 的分类差异与冗长底层日志。

### 3.1 浏览内置算例目录

```julia
using ModuleUnitCommitmentToolkit

for c in list_powersystems_cases()
    println(rpad(c.alias, 24), " => ", rpad(c.case_name, 26), " | ", c.description)
end
```

常用内置算例别名：

| 别名 | 底层算例 | 典型用途 |
| --- | --- | --- |
| `:ieee6` | `matpower_case6_sys` | 冒烟测试、接口快速验证 |
| `:ieee14` | `matpower_case14_sys` | 小型网络拓扑与潮流实验 |
| `:ieee24` | `matpower_case24_sys` | 中型系统测试 |
| `:ieee30` | `matpower_case30_sys` | IEEE 30 节点三算法与频率/数据中心综合对比 |
| `:ieee118` | `PowerSystemsTestData/118-Bus` | 118 节点大规模网络与扩展性评估 |
| `:c_sys5_all_components` | `PSITestSystems` 5 节点全组件算例 | 含储能与新能源的快速桥接测试 |
| `:rts_gmlc` | `matpower_RTS_GMLC_sys` | 贴近工程的 RTS-GMLC 系统研究 |
| `:activsg2000` / `:activsg10k` | ACTIVSg 超大规模算例 | 超大电网规模压力测试 |

### 3.2 直接通过别名加载或求解

```julia
# 方式 A：直接加载并转换为 UC 数据
data_30 = load_uc_data(
    input = :powersystems,
    case_name = :ieee30,
    scenario_limit = 2,
    horizon = 24,
)

# 方式 B：直接传入 solve_uc 求解
res_30 = solve_uc(
    algorithm = :benchmark,
    input = :powersystems,
    case_name = :ieee30,
    scenario_limit = 1,
    horizon = 24,
    output_dir = "output/tutorials/ieee30_basic",
    verbosity = :summary,
)
```

### 3.3 先构建 `PowerSystems.System`，再自定义改造

当你需要往标准算例中动态添加风电场、修改机组参数、附加频率响应参数或挂载数据中心时，推荐先调用 `build_system_from_powersystems` 获取 `System` 对象：

```julia
using ModuleUnitCommitmentToolkit
using PowerSystems

# 1. 构建系统（也支持传入外部 MATPOWER .m 或 .raw 文件路径）
sys = build_system_from_powersystems(:ieee30)

# 2. 按燃料类型与名称启发式自动生成常规机组调频参数 (H, D, K, F, T, R)
freq_params = generate_frequency_parameters(
    sys;
    overrides = Dict(
        # 可对关键机组进行手工覆盖
        # "Gen-1" => (H = 6.5, D = 0.08, K = 0.95, F = 0.30, T = 7.0, R = 0.05),
    ),
)

# 3. 附加节点柔性数据中心（MW 单位，桥接层会自动折算为系统标幺值）
data_centers = [
    (
        bus = 5,
        p_max = 20.0,
        p_min = 0.0,
        idle_power = 4.0,
        server_energy = 0.5,
        lambda = 0.2,
        mu = 1.0,
        workload = fill(1.0, 24),
    ),
]

# 4. 传入 solve_uc（注意 sys 与 case_name 不可同时传入）
res = solve_uc(
    algorithm = :benchmark,
    input = :powersystems,
    sys = sys,
    scenario_limit = 1,
    horizon = 24,
    frequency_parameters = freq_params,
    data_centers = data_centers,
    calibration = (
        MODEL_CONSIDER_FREQUENCY_CONTROL = true,
        MODEL_CONSIDER_DATA_CENTER = true,
    ),
    verbosity = :summary,
)
```

!!! warning "标幺值 (Per-Unit) 黄金法则"
    - `PowerSystems.System` 内部组件（火电、负荷、储能、风电、线路）已经遵循 `SYSTEM_BASE` 标幺值，桥接层会**直接保留**，不会二次除以基准容量 `base_power`。
    - 外部通过 `data_centers` 关键字传入的功率参数（`p_max`, `p_min`, `idle_power`）使用 **MW** 单位，桥接层会在进入 UC 模型前自动按系统基准容量折算为标幺值。
    - 对于某些 MATPOWER 算例中 `active_power_limits.max == 0` 但 `rating > 0` 的机组，桥接层会自动回退使用 `rating` 作为 `p_max`。

---

## 4. 数据源三：PowerSystems + 扩展 CSV 目录 (`input = :powersystems_csv`)

如果你既有 `PowerSystems.System` 的网络与基础拓扑，又需要以表格文件形式维护项目专有的启停、调频、储能、风电出力与数据中心算力负荷数据，请使用 `:powersystems_csv` 模式：

```julia
sys = build_system_from_powersystems(:ieee30)

data_csv = load_uc_data(
    input = :powersystems_csv,
    sys = sys,
    case_dir = "/path/to/my_case_csv_dir",
    scenario_limit = 5,
)
```

该目录下按启用模块需要提供对应的 CSV 文件：
- **必选**：`thermal_uc.csv`
- **按开关启用时必选**：`frequency_parameters.csv`、`storage_uc.csv`、`renewable_profiles.csv`、`data_centers.csv`、`data_center_workloads.csv`。

## 5. 大规模算例渐进式验证建议

面对 `:ieee118` 或 `data_118.xlsx` 等较大网络时，推荐采用“三步验证法”：

1. **只检查数据桥接**：先调用 `load_uc_data(...; scenario_limit = 1)` 检查维度、总装机与总负荷是否合理；
2. **关闭复杂耦合跑单场景基准**：用 `scenario_limit = 1`、`MODEL_CONSIDER_FREQUENCY_CONTROL = false` 验证模型可行性与基准成本；
3. **逐步开启功能与多场景**：再开启频率约束、储能或扩大 `scenario_limit`，并切换至 `:benders` 或 `:ccg`。
