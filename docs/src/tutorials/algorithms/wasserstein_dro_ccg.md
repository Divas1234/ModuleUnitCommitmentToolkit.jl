# 列与约束生成 (C&CG) 与 Wasserstein DRO

在风电预测误差分布难以精确已知的场景下，传统的样本平均近似 (SAA) 往往低估极端出力波动的风险。`ModuleUnitCommitmentToolkit.jl` 实现了面向两阶段随机与**分布鲁棒机组组合 (DRO-UC)** 的**列与约束生成算法 (Column-and-Constraint Generation, C&CG)**，内置基于 **Wasserstein 距离模糊集**的最恶劣概率分布分离器。

---

## 1. 算法与模糊集模型

### 1.1 有限风电场景支撑与 Wasserstein 模糊集

风电不确定性由 `genscenario` 生成的 $N_S$ 条归一化风电出力轨迹 $\{\xi_1, \dots, \xi_{N_S}\}$ 构成有限支撑，经验分布记为 $p_0 = (\frac{1}{N_S}, \dots, \frac{1}{N_S})$。

Wasserstein 模糊集定义为：

$$\mathcal{P}(\varepsilon) = \left\{ p \in \mathbb{R}_+^{N_S} \;\middle|\; \sum_{s=1}^{N_S} p_s = 1, \; W_r(p, p_0) \le \varepsilon \right\}$$

其中：
- $\varepsilon$ 由 `CCG_DRO_RADIUS` 控制（$\varepsilon = 0$ 或 `CCG_DRO_ENABLED = false` 时退化为普通随机规划 SAA）；
- 场景间距离矩阵 $d_{ij} = \|\xi_i - \xi_j\|_r^r$ 的范数幂次由 `CCG_WASSERSTEIN_POWER` 控制（`1.0` 对应 $L_1$ 轨迹距离，`2.0` 对应欧氏距离平方）；
- 给定各候选场景的 recourse 调度成本向量 $Q(x) = (Q_1(x), \dots, Q_{N_S}(x))$，内层通过**最优化传输 LP (Wasserstein Transport LP)** 精确求解最恶劣概率分布 $p^* \in \mathcal{P}(\varepsilon)$，使期望 recourse 成本 $\sum_s p_s Q_s(x)$ 最大化。

### 1.2 C&CG 主从迭代流程

```mermaid
flowchart LR
    A["1. 选择初始活跃场景子集<br/>(netload / first 策略)"] --> B["2. 求解 C&CG 主问题<br/>得到启停决策 x*(k) 与下界 LB"]
    B --> C["3. 固定 x*(k)，并行/串行评估<br/>全部候选单场景 recourse 成本 Q_s"]
    C --> D["4. 求解 Wasserstein 传输 LP<br/>计算最恶劣分布 p* 与上界 UB"]
    D --> E{"(UB - LB) / |UB| <= Gap?"}
    E -- 是 --> F["收敛输出 UCSolveResult"]
    E -- 否 --> G["将最恶劣的非活跃场景<br/>(连同其调度列与约束) 并入主问题"]
    G --> B
```

---

## 2. 使用 `solve_uc` 运行常规 C&CG 与 DRO-C&CG

### 2.1 标准多场景 C&CG（非 DRO，与扩展型基准一致）

```julia
using ModuleUnitCommitmentToolkit

res_ccg = solve_uc(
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
    output_dir = "output/tutorials/ccg_saa",
    verbosity = :summary,
)

println("状态: ", res_ccg.status, " | 目标: ", res_ccg.objective, " | 间隙: ", res_ccg.gap)
```

### 2.2 启用 Wasserstein DRO 分布鲁棒求解

```julia
res_dro = solve_uc(
    algorithm = :ccg,
    input = :excel,
    scenario_limit = 10,
    solver_options = SolverOptions(mip_gap = 1e-4, silent = true),
    calibration = (
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
        CCG_DRO_ENABLED = true,
        CCG_DRO_RADIUS = 0.05,
        CCG_WASSERSTEIN_POWER = 1.0,
        CCG_INITIAL_SCENARIOS = 3,
        CCG_SCENARIOS_PER_ITERATION = 2,
        CCG_MAX_ITERATIONS = 20,
        CCG_GAP_TOL = 1e-3,
    ),
    output_dir = "output/tutorials/ccg_dro_005",
    verbosity = :summary,
)
```

### 2.3 在 PowerSystems 算例上运行 DRO-C&CG

只需替换 `input = :powersystems` 并提供 `case_name` 或 `sys`，其余配置完全复用：

```julia
res_psy_dro = solve_uc(
    algorithm = :ccg,
    input = :powersystems,
    case_name = :ieee30,
    scenario_limit = 6,
    horizon = 24,
    calibration = (
        CCG_DRO_ENABLED = true,
        CCG_DRO_RADIUS = 0.05,
        CCG_INITIAL_SCENARIOS = 2,
        CCG_SCENARIOS_PER_ITERATION = 2,
        CCG_MAX_ITERATIONS = 10,
    ),
    output_dir = "output/tutorials/ccg_ieee30_dro",
    verbosity = :summary,
)
```

---

## 3. 定量分析模糊集半径 $\varepsilon$ 的保守度曲线

在论文实验中，通常需要绘制总成本随 Wasserstein 半径 $\varepsilon$ 变化的单调非降曲线（成本-鲁棒性权衡曲线）：

```julia
using ModuleUnitCommitmentToolkit
using DataFrames

rows = NamedTuple[]
for radius in (0.0, 0.01, 0.03, 0.05, 0.10, 0.20)
    r = solve_uc(
        algorithm = :ccg,
        input = :excel,
        scenario_limit = 8,
        calibration = (
            CCG_DRO_ENABLED = radius > 0,
            CCG_DRO_RADIUS = radius,
            CCG_INITIAL_SCENARIOS = 2,
            CCG_SCENARIOS_PER_ITERATION = 2,
            CCG_MAX_ITERATIONS = 15,
        ),
        output_dir = "output/tutorials/dro_curve/r_$(radius)",
        verbosity = :silent,
    )
    push!(rows, (
        epsilon = radius,
        status = r.status,
        upper_bound = r.upper_bound,
        lower_bound = r.lower_bound,
        gap = r.gap,
        runtime_s = round(r.runtime_seconds; digits = 2),
    ))
end

println(DataFrame(rows))
```

预期物理规律：随着 $\varepsilon$ 增大，模糊集扩大，最恶劣概率分布向高成本/高切负荷的极端风电场景倾斜，系统最优期望总成本单调上升，同时机组开机更充裕以抵御风电骤降。

---

## 4. 命令行快速启动与并行加速

使用多线程启动 `tools/ccg/driver.jl` 可并行评估候选 recourse 场景：

```bash
CCG_SCENARIO_LIMIT=20 \
CCG_INITIAL_SCENARIOS=3 \
CCG_SCENARIOS_PER_ITERATION=2 \
CCG_MAX_ITERATIONS=20 \
CCG_DRO_ENABLED=1 \
CCG_DRO_RADIUS=0.05 \
CCG_PARALLEL_RECOURSE=1 \
CCG_RECOURSE_THREADS=1 \
julia -t auto --project=. tools/ccg/driver.jl
```

## 关键参数速查

| 校准键 | 默认值 | 说明 |
| --- | --- | --- |
| `CCG_SCENARIO_LIMIT` | `2` | 候选风电场景池总大小 |
| `CCG_INITIAL_SCENARIOS` | `2` | 首轮主问题激活的场景数 |
| `CCG_INITIAL_POLICY` | `"netload"` | 初始场景选择策略：`"netload"`（极端净负荷优先）或 `"first"` |
| `CCG_SCENARIOS_PER_ITERATION` | `1` | 每轮加入主问题的最恶劣非活跃场景数 |
| `CCG_MAX_ITERATIONS` | `10` | 最大 C&CG 迭代次数 |
| `CCG_GAP_TOL` | `1e-3` | 收敛相对间隙容差 |
| `CCG_DRO_ENABLED` | `false` | 是否启用 Wasserstein DRO 模糊集 |
| `CCG_DRO_RADIUS` | `0.05` | Wasserstein 球半径 $\varepsilon$ |
| `CCG_WASSERSTEIN_POWER` | `1.0` | 轨迹距离范数幂次 |
| `CCG_PARALLEL_RECOURSE` | `false` | 是否使用 Julia 多线程并行求解 recourse 子问题 |
| `CCG_MASTER_MIP_GAP` / `CCG_RECOURSE_MIP_GAP` | `1e-4` | 主问题与 recourse 子问题 MIP 间隙 |
