# 频率安全约束与 H–D 频率安全域 (FRSR)

高比例新能源并网显著降低了系统同步转动惯量与机械阻尼，使预想 $N-1$ 功率缺额扰动后的**初始频率变化率 (RoCoF)**、**最大频率跌落 (Nadir)** 和**准稳态频差 (QSS)** 成为关键运行瓶颈。

`ModuleUnitCommitmentToolkit.jl` 内置了完整、纯 MILP 线性化的频率安全约束体系，并支持三种建模模式（由 `FREQUENCY_MODEL_MODE` 控制）：

1. **`"legacy"`**：经典三特征仿射拟合频率安全约束（RoCoF + QSS + 仿射拟合 Nadir + SFR 备用）；
2. **`"hd_region"`**：基于二阶系统频率响应 (SFR) 解析物理构建的**惯量–阻尼频率安全域 (H–D FRSR)** 纯线性切平面割集（支持单区域与多区域分群评估）；
3. **`"hybrid"`**：同时施加 `"legacy"` 与 `"hd_region"` 两套约束，用于保守校核与对比分析。

---

## 1. 常规机组与风电场的调频参数

### 1.1 常规同步机组参数 (`H, D, K, F, T, R`)

每台同步机组包含 6 个动态调频参数：
- `H`：转动惯量时间常数 (s)
- `D`：阻尼系数 (p.u.)
- `K`：调速器增益（通常取一次调频参与系数）
- `F`：高压缸做功比例 $F_H \in [0, 1)$
- `T`：再热/调速时间常数 (s)
- `R`：调差系数 / 下垂系数 (p.u.)

!!! warning "严禁将不参与调频机组的 `R` 设为 `0.0`"
    对于不提供一次调频的机组（如核电或定出力机组），应设置 **`K = 0.0, R = 1.0`**，避免拟合与等值聚合时发生除零错误。

对于中大型 `PowerSystems.System`，推荐使用内置启发式生成器 `generate_frequency_parameters(sys; overrides = ...)` 按燃料类型（煤电、气电、水电、核电、默认）一键生成，并仅覆写关键机组：

```julia
using ModuleUnitCommitmentToolkit

sys = build_system_from_powersystems(:ieee30)
freq_params = generate_frequency_parameters(
    sys;
    overrides = Dict(
        "generator-1-1" => (H = 6.5, D = 0.08, K = 0.95, F = 0.30, T = 7.0, R = 0.05),
    ),
)
```

### 1.2 风电/构网型变流器虚拟调频参数 (`Fcmode, Kw, Rw, Mw, Dw, Tw`)

同一个 `frequency_parameters` 字典也可以为风电场配置虚拟惯量与一次调频支撑：

```julia
freq_params_with_wind = merge(
    freq_params,
    Dict(
        "Wind Farm 1" => (
            Fcmode = 1.0,  # >= 0.5 启用虚拟惯量与虚拟阻尼
            Kw = 0.08,     # 虚拟一次调频增益
            Rw = 0.10,     # 虚拟下垂系数
            Mw = 1.50,     # 虚拟惯量 (2*H_vsm)
            Dw = 0.40,     # 虚拟阻尼
            Tw = 5.0,      # 响应时间常数
        ),
    ),
)
```

---

## 2. H–D 频率安全域 (FRSR) 物理与纯 MILP 线性化

### 2.1 二阶 SFR 物理基础

在系统基准容量 $S_{\mathrm{base}} = \sum P_i^{\max} + \sum P_w^{\max}$ 下，系统频率动态由二阶 SFR 模型描述：

$$2 H \frac{\mathrm{d}\Delta f}{\mathrm{d}t} = \Delta P_m - D \Delta f - \Delta P, \qquad \frac{\Delta P_m(s)}{\Delta f(s)} = -K \frac{1 + F_H T s}{1 + T s}$$

工具包在 `src/unit_commitment/frequency/hd_estimation/hd_physics.jl` 中实现了全套零外部依赖的解析计算函数：

- `hd_rocof_min_inertia(ΔP, RoCoF_max; f0)`：初始 RoCoF 要求的最小总惯量 $H_{\min} = \frac{f_0 \Delta P}{2\,\mathrm{RoCoF}_{\max}}$；
- `hd_rocof_min_inertia_axis(ΔP, RoCoF_max, H_vsm; f0)`：扣除变流器虚拟惯量 $H_{\mathrm{vsm}}$ 后的同步惯量下限；
- `hd_qss_min_damping(ΔP, Δf_qss_max, K; f0)`：准稳态频差要求的最小总阻尼 $D_{\min} = \max\left(0, \frac{f_0 \Delta P}{\Delta f_{\mathrm{qss,max}}} - K\right)$；
- `hd_sfr_damping_parameters(H, D, K, T, F_H)`：阻尼比 $\zeta$ 与自然频率 $\omega_n$；
- `hd_sfr_underdamped_window(D, K, T, F_H)`：欠阻尼 ($\zeta < 1$) 惯量区间；
- `hd_sfr_nadir_pu` / `hd_effective_nadir_pu`：解析频率最低点（兼顾欠阻尼振荡与过阻尼单调衰减）。

### 2.2 独立评估 H–D 安全域并提取线性割平面

你甚至可以在不运行完整 SCUC 优化的情况下，单独评估任意算例的 H–D 频率安全域并查看其生成的线性割：

```julia
using ModuleUnitCommitmentToolkit

# 1. 加载算例数据
data = load_uc_data(input = :excel, scenario_limit = 1)

# 2. 提取等值单区域 H-D 频率参数（设扰动为最大单机容量的 25%）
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

# 3. 扫描阻尼轴并计算精确 H-D 频率安全域
hd_region = assess_hd_frequency_region(hd_params)
println(hd_region_summary_dataframe(hd_region))

# 4. 生成至多 6 条纯线性切平面割: H_sync[t] + beta_m * D_sync[t] >= alpha_m
cuts = build_hd_linear_cuts(hd_region; max_cuts = 6)
println(hd_cuts_dataframe(cuts))
```

### 2.3 在 `solve_uc` 中启用 H–D 安全域模式

只需要将 `MODEL_CONSIDER_FREQUENCY_CONTROL = true` 且 `FREQUENCY_MODEL_MODE = "hd_region"`，即可在 Benchmark、Strengthened Benders 或 CCG 中自动嵌入 H–D 线性割：

```julia
res_hd = solve_uc(
    algorithm = :benders,
    input = :excel,
    scenario_limit = 4,
    solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
    calibration = (
        MODEL_CONSIDER_FREQUENCY_CONTROL = true,
        FREQUENCY_MODEL_MODE = "hd_region",
        FREQUENCY_BASE_HZ = 50.0,
        FREQUENCY_ROCOF_LIMIT_HZ_PER_S = 4.5,
        FREQUENCY_NADIR_LIMIT_HZ = 0.8,
        FREQUENCY_QSS_LIMIT_HZ = 0.5,
        FREQUENCY_HD_MAX_CUTS = 6,
        FREQUENCY_HD_EXPORT_REPORT = true,
        BENDERS_ENABLE_FREQUENCY_LOGIC_CUTS = true,
    ),
    output_dir = "output/tutorials/hd_frequency_benders",
    verbosity = :summary,
)
```

求解完成后，工具包还可以自动或手动调用 `evaluate_uc_hd_trajectory`、`plot_hd_time_varying_region` 与 `export_hd_frequency_analysis`，输出每个时段的同步惯量/阻尼轨迹、实时安全裕度表与时变安全域可视化图！

---

## 3. 对比 `"legacy"` 与 `"hd_region"` 模式

```julia
for mode in ("legacy", "hd_region", "hybrid")
    res = solve_uc(
        algorithm = :benchmark,
        input = :excel,
        scenario_limit = 1,
        calibration = (
            MODEL_CONSIDER_FREQUENCY_CONTROL = true,
            FREQUENCY_MODEL_MODE = mode,
            FREQUENCY_NADIR_LIMIT_HZ = 0.8,
        ),
        output_dir = "output/tutorials/freq_compare/$(mode)",
        verbosity = :silent,
    )
    println(rpad(mode, 12), " | status=", res.status, " | obj=", res.objective, " | t=", round(res.runtime_seconds; digits = 2), "s")
end
```

---

## 4. 多区域分群 H–D 频率安全约束

当 `ThermalUnits.area` 包含多个互联/分区编号（例如区域 `1` 和区域 `2`）时，工具包提供了原生多区域分群频率安全评估与约束注入接口：

```julia
# 按 area ID 自动分组提取各区域 H-D 参数
params_by_area = extract_uc_hd_parameters_by_area(data.units, data.winds, Δp_contingency)
for (aid, p) in sort(collect(params_by_area); by = first)
    println("区域 $aid: delta_p_pu=$(round(p.delta_p_pu; digits=4)), K_eq=$(round(p.droop_gain_K; digits=3))")
end

# 在自定义 JuMP 模型中直接注入多区域 H-D 安全约束
# add_multi_area_hd_frequency_constraints!(model, NT, NG, NC, NS, units, storages, config_param, Δp_contingency; winds = winds)
```

## 关键频率配置参数速查

| 校准键 | 默认值 | 含义 |
| --- | --- | --- |
| `MODEL_CONSIDER_FREQUENCY_CONTROL` | `0` | 频率约束总开关 |
| `FREQUENCY_MODEL_MODE` | `"legacy"` | 模式选择：`"legacy"` / `"hd_region"` / `"hybrid"` |
| `FREQUENCY_BASE_HZ` | `50.0` | 系统额定频率 $f_0$ (Hz) |
| `FREQUENCY_ROCOF_LIMIT_HZ_PER_S` | `4.5` | 最大允许初始 RoCoF (Hz/s) |
| `FREQUENCY_NADIR_LIMIT_HZ` | `0.5` | 最大允许频率最低点偏差 (Hz) |
| `FREQUENCY_QSS_LIMIT_HZ` | `0.5` | 最大允许准稳态频差 (Hz) |
| `FREQUENCY_CONTINGENCY_FRACTION` | `0.25` | 预想功率扰动占最大单机容量比例 |
| `FREQUENCY_NADIR_FITTING_METHOD` | `"max_min_affine"` | Legacy 模式拟合方法（`"max_min_affine"` 或 `"least_squares"`） |
| `FREQUENCY_HD_MAX_CUTS` | `6` | H–D 安全域最大线性切平面数量 |
| `FREQUENCY_HD_CONVERTER_ENABLED` | `true` | 是否计入风电/构网变流器虚拟惯量与阻尼 |
