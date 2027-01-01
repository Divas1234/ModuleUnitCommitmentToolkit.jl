# 模块化约束装配与扩展 (Constraints & Formulation)

当你需要基于底层 `JuMP.Model` 定制新的物理约束、构造独立子问题或接入新型分布式资源时，本手册说明约束库的装配顺序与官方扩展接口。

---

## 1. 模块化约束入口：`apply_scuc_constraints!`

`apply_scuc_constraints!` 既支持传统的展开参数签名，也支持更简洁的 **`UCProblemData` 强类型重载**：

```julia
using ModuleUnitCommitmentToolkit

data = UCProblemData(load_uc_data(input = :excel, scenario_limit = 2))
model = build_uc_model(options = SolverOptions(silent = true))

# 1. 注册全部决策变量
define_decision_variables!(
    model, data.NT, data.NG, data.ND, data.NC, data.ND2, data.NS, data.NW, data.config_param
)

# 2. 按需计算初态、GSDF 与预想扰动后一次性装配 11 类 SCUC 约束
# constrs = apply_scuc_constraints!(
#     model, data, onoffinit, gsdf, contingency_size;
#     include_unit_operation = true,
#     include_binary_logic_for_storage = true,
#     include_frequency_constraints = true,
# )
```

返回值是一个包含 11 个命名字段的 `NamedTuple`：
`unit_operation`, `curtailment`, `generator_power`, `reserve`, `power_balance`, `ramp`, `pwl`, `transmission`, `storage`, `datacentra`, `frequency`。

---

## 2. 按模块控制子问题松弛

在编写自定义分解算法（例如 Benders 或拉格朗日松弛）时，可以利用 `apply_scuc_constraints!` 的三个布尔开关精细裁剪子问题约束：

- `include_unit_operation = false`：跳过启停二元逻辑与最小启停时间约束（已移至主问题）；
- `include_binary_logic_for_storage = false`：跳过储能充放电互斥与循环计数二元约束，保持子问题为纯连续 LP；
- `include_frequency_constraints = false`：跳过仅依赖第一阶段启停变量 $x$ 的频率约束（已在主问题强制满足）。

---

## 3. 决策变量安全访问 (`uc_variable` / `has_uc_variable`)

推荐使用 ASCII 别名访问模型变量，避免硬编码 Unicode 下标：

```julia
x   = uc_variable(model, :commitment)    # 等价于 model[:x]
pg  = uc_variable(model, :p_gen)         # 等价于 model[:pg₀]
srp = uc_variable(model, :reserve_up)    # 等价于 model[:sr⁺]
dpd = uc_variable(model, :load_curtail)  # 等价于 model[:Δpd]
dpw = uc_variable(model, :wind_curtail)  # 等价于 model[:Δpw]

if has_uc_variable(model, :bess_soc)
    qc = uc_variable(model, :bess_soc)   # 等价于 model[:qc]
end
```

---

## 4. 通过 `device_net_injection` 扩展新型节点设备

`add_transmission_constraints!` 使用 Julia 多重派发收集所有附加节点设备对直流潮流的净注入：

```julia
# 签名约定：
# device_net_injection(model::Model, dev, s::Int, t::Int, gsdf_line::AbstractVector)
```

- **默认回退**：任何未特化的设备返回 `0.0`；
- **内置实现**：
  - `StorageUnits`：返回 $+\sum_c \mathrm{GSDF}_{l, b(c)} (p^c_{-, s, t} - p^c_{+, s, t})$
  - `DataCenters`：返回 $-\sum_c \mathrm{GSDF}_{l, b(c)} P_{\mathrm{dc}, s, t}$
- **自定义扩展**：为你自己的设备结构体实现一个 `ModuleUnitCommitmentToolkit.device_net_injection` 方法，并在调用 `add_transmission_constraints!(...; extra_devices = (my_dev,))` 时传入即可，零修改核心源码。

---

## 5. H–D 频率安全约束独立装配

除了由 `apply_scuc_constraints!` 自动触发外，也可以直接调用以下函数进行单区域或多区域 H–D 频率安全域建模：

```julia
# 单区域纯 MILP H-D 频率安全约束（RoCoF + QSS + Nadir 线性割 + SFR 备用）
add_hd_frequency_constraints!(
    model, NT, NG, NC, NS, units, storages, config_param, Δp_contingency;
    winds = winds,
)

# 多区域分群 H-D 频率安全约束（按 units.area 自动分组）
add_multi_area_hd_frequency_constraints!(
    model, NT, NG, NC, NS, units, storages, config_param, Δp_contingency;
    winds = winds,
)
```
