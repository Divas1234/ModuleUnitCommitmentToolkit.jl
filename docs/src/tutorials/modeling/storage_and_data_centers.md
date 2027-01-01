# 储能系统 (BESS/PSS) 与柔性数据中心建模

现代新型电力系统包含大量源网荷储互动资源。本教程介绍如何在 `ModuleUnitCommitmentToolkit.jl` 中启用并配置两大核心柔性资源模块：

1. **电池/抽蓄储能系统 (BESS / PSS)**：`MODEL_CONSIDER_BESS = true`
2. **空间耦合柔性数据中心 (Data Centers)**：`MODEL_CONSIDER_DATA_CENTER = true`

---

## 1. 储能系统 (BESS / PSS) 建模

### 1.1 物理约束与变量

开启 `MODEL_CONSIDER_BESS = true` 后，当系统包含储能单元（`NC > 0`）时，模型会自动注册以下决策变量（按场景 `s` 与储能索引 `c` 展开）：

| 物理含义 | 内部符号 | ASCII 别名 (`uc_variable`) | 类型 |
| --- | --- | --- | --- |
| 充电状态指示 | `:κ⁺` | `:bess_charge_bin` | Binary |
| 放电状态指示 | `:κ⁻` | `:bess_discharge_bin` | Binary |
| 充电功率 | `:pc⁺` | `:bess_charge` | $\ge 0$ |
| 放电功率 | `:pc⁻` | `:bess_discharge` | $\ge 0$ |
| 荷电状态 (SoC) 电量 | `:qc` | `:bess_soc` | $\ge 0$ |
| 充放电循环起止辅助标志 | `:α`, `:β` | — | Binary |

`add_storage_constraints!` 施加完整的储能运行物理约束：

1. **充放电功率上下限**：$0 \le p^c_+ \le P^{\max}_+ \kappa^+$，$0 \le p^c_- \le P^{\max}_- \kappa^-$；
2. **时段间充放电爬坡约束**：$|p^c_{\pm, t} - p^c_{\pm, t-1}| \le \gamma_{\pm}$；
3. **充放电状态互斥**：$\kappa^+_{c,t} + \kappa^-_{c,t} \le 1$；
4. **荷电状态 (SoC) 能量递推**：
   $$q_{c,t} = q_{c,t-1} + \eta^+_c p^c_{+,t} - \frac{1}{\eta^-_c} p^c_{-,t}, \quad Q_c^{\min} \le q_{c,t} \le Q_c^{\max}$$
5. **始末电量平衡**：$0.99\, Q_{c,0} \le q_{c, N_T} \le 1.01\, Q_{c,0}$；
6. **日内充放电循环次数限制**：基于 $\alpha, \beta$ 计数限制单日循环次数 $\le 5$，保护电池寿命。

同时，储能净注入 $p^c_- - p^c_+$ 会自动通过 `device_net_injection` 参与系统功率平衡和直流潮流线路计算。

### 1.2 启用储能求解并提取 SoC 曲线

```julia
using ModuleUnitCommitmentToolkit
using JuMP

res_bess = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 2,
    solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
    calibration = (
        MODEL_CONSIDER_BESS = true,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
        MODEL_CONSIDER_DATA_CENTER = false,
    ),
    output_dir = "output/tutorials/bess_demo",
    verbosity = :summary,
)

model = res_bess.model
if has_uc_variable(model, :bess_soc)
    soc = value.(uc_variable(model, :bess_soc))
    p_chg = value.(uc_variable(model, :bess_charge))
    p_dis = value.(uc_variable(model, :bess_discharge))
    println("场景 1 首台储能 SoC 轨迹: ", round.(soc[1, :]; digits = 3))
    println("场景 1 首台储能充电功率 : ", round.(p_chg[1, :]; digits = 3))
    println("场景 1 首台储能放电功率 : ", round.(p_dis[1, :]; digits = 3))
end
```

!!! note "Benders 分解中的储能处理"
    在 `:benders` 模式下启用储能时，二元状态变量（`κ⁺, κ⁻`）会提升至主问题或由**储能逻辑割 (`BENDERS_ENABLE_STORAGE_LOGIC_CUTS = true`)** 协同约束，以保证子问题始终是纯连续 LP 松弛，从而合法提取对偶乘子生成 Benders 割平面。

---

## 2. 柔性数据中心 (Data Centers) 建模

### 2.1 物理功率与频率-电压算力响应模型

数据中心不仅是普通用电负荷，其功耗与服务器集群的静息功耗、算力任务到达率、工作频率 $f$ 及电压 $v$ 密切相关。在 `src/unit_commitment/data_centers/model.jl` 中，数据中心有功功耗建模为：

$$P_{\mathrm{dc}, s, t} = P^{\mathrm{idle}}_{\mathrm{dc}} + \frac{c_{\mathrm{sv}, \mathrm{dc}}}{\mu_{\mathrm{dc}}} \cdot W_{\mathrm{dc}, t} \cdot (f v^2 \lambda)_{\mathrm{dc}, s, t}$$

并满足功率上下限 $P^{\min}_{\mathrm{dc}} \le P_{\mathrm{dc}, s, t} \le P^{\max}_{\mathrm{dc}}$。其中二次项与双线性乘积项（$f v^2$ 与 $f v^2 \lambda$）通过**平方差重构**与 **SOS2 / 凸组合分段网格权重**（网格分段数由 `DATA_CENTER_NUM_SOS` 控制）转化为精确的混合整数线性约束，从而保持整个 SCUC 问题为纯 MILP。

此外，数据中心功耗 `-dc_p` 通过 `device_net_injection(scuc, data_centers, s, t, gsdf_row)` 自动计入所在节点的直流潮流与系统功率平衡。

### 2.2 在 PowerSystems 算例中挂载数据中心

向 `load_uc_data` 或 `solve_uc` 传入 `data_centers` 向量即可把数据中心挂载到任意指定节点：

```julia
using ModuleUnitCommitmentToolkit

# 定义两个位于节点 3 和节点 5 的数据中心（功率单位：MW）
data_centers = [
    (
        bus = 3,
        p_max = 15.0,
        p_min = 2.0,
        idle_power = 2.0,
        server_energy = 0.4,
        lambda = 0.25,
        mu = 1.0,
        workload = vcat(fill(0.6, 8), fill(1.0, 10), fill(0.7, 6)),
    ),
    (
        bus = 5,
        p_max = 20.0,
        p_min = 3.0,
        idle_power = 3.0,
        server_energy = 0.5,
        lambda = 0.20,
        mu = 1.0,
        workload = fill(0.85, 24),
    ),
]

res_dc = solve_uc(
    algorithm = :benchmark,
    input = :powersystems,
    case_name = :ieee30,
    scenario_limit = 1,
    horizon = 24,
    data_centers = data_centers,
    calibration = (
        MODEL_CONSIDER_DATA_CENTER = true,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
        MODEL_CONSIDER_BESS = false,
    ),
    output_dir = "output/tutorials/datacenter_ieee30",
    verbosity = :summary,
)

# 读取数据中心最优有功功率轨迹
dc_power = value.(res_dc.model[:dc_p])
println("节点 3 数据中心调度功耗 (p.u.): ", round.(dc_power[1, :]; digits = 4))
println("节点 5 数据中心调度功耗 (p.u.): ", round.(dc_power[2, :]; digits = 4))
```

### 字段约定速查

| 字段 | 必选性 | 说明 |
| --- | --- | --- |
| `bus` | 必选 | 接入节点编号（正整数） |
| `p_max` | 必选 | 最大有功功耗 (MW) |
| `p_min` | 可选 | 最小有功功耗 (MW，默认 `0.0`) |
| `idle_power` | 可选 | 静息/空载基础功耗 (MW) |
| `server_energy` | 可选 | 服务器算力能耗系数 $c_{\mathrm{sv}}$ |
| `lambda` / `mu` | 可选 | 任务到达与服务效率参数 |
| `workload` | 可选 | 长度至多为 `horizon` 的算力负载序列（若短于 `horizon`，自动以末值填充） |
| `voltage_regulation` | 可选 | 电压调节参数 |

## 3. 储能 + 数据中心联合调度实验

只需在 `calibration` 中同时启用两个开关，即可研究“储能平抑风电波动 + 数据中心参与削峰填谷”的联合效益：

```julia
res_joint = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 2,
    calibration = (
        MODEL_CONSIDER_BESS = true,
        MODEL_CONSIDER_DATA_CENTER = true,
        MODEL_IS_NETWORK_CON = true,
    ),
    verbosity = :summary,
)
```
