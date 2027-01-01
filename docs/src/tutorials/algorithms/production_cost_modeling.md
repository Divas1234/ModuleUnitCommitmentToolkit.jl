# 2×2 正交生产成本模拟 (PCM)

生产成本模拟 (Production Cost Modeling, PCM) 面向多日、一周（168 小时）甚至全年的长周期电力系统经济调度仿真。直接求解全时域单机 MILP 计算量极大，而简单缩短滚动窗口或粗放聚类又会引入边界效应和物理不可行风险。

`ModuleUnitCommitmentToolkit.jl` 将长周期 PCM 抽象为**两个完全正交的设计维度**，形成标准的 **2×2 方法矩阵 + 全时域基准参照**：

| 建模粒度 ＼ 滚动时域策略 | 固定无交叠滚动 (`FixedHorizonPolicy`) | 自适应交叠滚动 (`AdaptiveOverlapPolicy`) |
| --- | --- | --- |
| **物理单机建模 (`SingleUnitFormulation`)** | `:standard` / `:pcm_standard` | `:adaptive_overlap` / `:pcm_adaptive_overlap` |
| **同质聚类+解聚 (`ClusteredFormulation`)** | `:clustered` / `:pcm_clustered` | `:clustered_overlap` / `:pcm_clustered_adaptive` |
| **全时域精确参照 (Integrated UC)** | `:benchmark` / `:pcm_integrated`（单窗口覆盖 `intervals × window_hours`） | — |

---

## 1. 两种核心加速机理

### 1.1 建模粒度轴：严格同质聚类与两阶段物理解聚

在 `ClusteredFormulation()` 下，系统首先将节点、容量、爬坡、最小启停时间、燃料成本和初始状态**严格相同**的物理机组归并为同质簇（例如 `data/data_118_clustered_pcm.xlsx` 中 108 台物理机组聚合为 54 个虚拟机组），用整数计数变量 $U_{g,t}, Y_{g,t}, Z_{g,t}$ 替代逐台二进制变量：

$$U_{g,t} - U_{g,t-1} = Y_{g,t} - Z_{g,t}$$

随后执行完整的**物理可行性闭环验证**：
1. **连续驻留流检查 (`ClusteredDisaggregation`)**：验证计数轨迹可分解为满足每台机组最小开停机时间的合法匿名路径（`ON_MATURE` / `OFF_MATURE`）；
2. **匿名路径映射到物理机组**：考虑初始在线/离线历史时长完成一对一指派；
3. **固定启停后的 PTDF 联合网络调度 (`network_dispatch.jl`)**：检验全线路热稳定限额；若越限则将冲突线路反馈回主问题迭代；若仍无可行物理调度则**自动安全回退至单机 SCUC**，绝不输出需切负荷才能成立的伪解。

### 1.2 滚动时域轴：固定滚动 vs CART 自适应交叠

- **`FixedHorizonPolicy`**：每次求解固定长度 `window_hours`（如 24h）并推进整个窗口，跨窗口存在终端储能/机组启停短视效应；
- **`AdaptiveOverlapPolicy`**：结合系统净负荷爬坡特征与 CART 机器学习模型 (`OverlapPredictor`) 动态预测最优前瞻交叠长度（最多 `max_overlap_hours`，默认 12h），在负荷剧烈爬坡阶段自动延长前瞻视野、在平稳阶段缩短窗口，兼顾精度与速度。

---

## 2. 三种运行方式

### 方式一：通过统一入口 `solve_uc` 运行

```julia
using ModuleUnitCommitmentToolkit

# 使用算法选择器
res = solve_uc(
    algorithm = :pcm_clustered_adaptive,
    input = :excel,
    data_file = "data/data_118_clustered_pcm.xlsx",
    calibration = (
        PCM_INTERVALS = 3,
        PCM_WINDOW_HOURS = 24,
        PCM_LOAD_PROFILE = "baseline",     # "baseline" | "smooth" | "extreme_ramp"
        PCM_PERFORMANCE_MODE = "fast",     # "fast" | "balanced"
        PCM_RANDOM_SEED = 20260809,
    ),
    verbosity = :summary,
)

# 或者使用强类型 PCMAlgorithm 派发
res_typed = solve_uc(
    PCMAlgorithm(
        method = :clustered_overlap,
        profile = :extreme_ramp,
        intervals = 3,
        window_hours = 24,
        performance_mode = :fast,
    );
    data_file = "data/data_118_clustered_pcm.xlsx",
    verbosity = :summary,
)
```

### 方式二：直接调用正交引擎 `run_pcm`（基于 Julia 多重派发）

```julia
using ModuleUnitCommitmentToolkit

cfg = PCMConfig(
    window_hours = 24,
    intervals = 3,
    load_profile = "baseline",
    performance_mode = "fast",
    network_constraints = false,
    random_seed = 20260809,
    data_file = "data/data_118_clustered_pcm.xlsx",
)

# 1. 按方法名调用
r_std  = run_pcm(:standard; cfg = cfg)
r_clus = run_pcm(:clustered; cfg = cfg)

# 2. 按正交类型组合直接派发
r_custom = run_pcm(
    ClusteredFormulation(),
    AdaptiveOverlapPolicy(window_hours = 24, intervals = 3, max_overlap_hours = 12);
    cfg = cfg,
    label = "my_clustered_adaptive",
)

# 3. 求解全时域精确基准 (3 × 24 = 72h 一次性求解)
r_bench = run_pcm_benchmark(; cfg = cfg)
```

### 方式三：一键执行 2×2 四方法 vs 全时域基准完整对比 (`compare_pcm_methods`)

```julia
using ModuleUnitCommitmentToolkit

cfg = PCMConfig(
    window_hours = 24,
    intervals = 2,
    load_profile = "extreme_ramp",
    performance_mode = "fast",
    random_seed = 20260809,
    data_file = "data/data_118_clustered_pcm.xlsx",
)

summary_df, results, csv_path = compare_pcm_methods(
    methods = PCM_MATRIX_METHODS,   # (:standard, :adaptive_overlap, :clustered, :clustered_overlap)
    include_benchmark = true,
    cfg = cfg,
    output_dir = "output/tutorials/pcm_2x2_compare",
)

println(summary_df)
println("对比汇总表已保存至: ", csv_path)
```

`summary_df` 自动给出 8 个核心评价指标：
`method`、`formulation`、`horizon_policy`、`status`、`total_cost`、`cost_error_pct`（相对全时域基准的成本误差百分比）、`runtime_s` 与 `speedup_vs_bench`（相对全时域基准的加速比）。

---

## 3. 内置负荷形态变换（保持总电量严格守恒）

`apply_pcm_load_profile!` 支持三种等电量负荷曲线模式，确保不同实验条件下的经济性对比绝对公平：

- **`"baseline"`**：原始负荷曲线；
- **`"smooth"`**：5 点滑动平均平滑负荷（再按总电量归一化）；
- **`"extreme_ramp"`**：交替放大/缩小 4 小时阶跃爬坡与 12 小时峰值冲击（再按总电量归一化），专门用于检验自适应交叠窗口在剧烈爬坡下的优势。

---

## 4. 独立使用同质聚类解聚子模块 (`ClusteredDisaggregation`)

如果你的研究聚焦于“集群启停轨迹 → 物理单机路径指派”的解聚算法本身，可以直接调用导出的 `ClusteredDisaggregation` 接口：

- `check_cluster_trajectory_feasibility`：检查驻留流可行性
- `decompose_state_flow_to_paths`：将计数流分解为匿名机组路径
- `assign_paths_to_physical_units`：将匿名路径映射至具体物理机组
- `solve_unit_disaggregation` / `run_cluster_disaggregation`：执行完整解聚流程
- `validate_disaggregation`：校验解聚结果的最小启停与功率一致性

## 5. 命令行基准套件

```bash
# 运行单一 PCM 方法
PCM_METHOD=clustered_overlap PCM_INTERVALS=3 PCM_WINDOW_HOURS=24 \
  MODULE_UC_DATA_FILE=data/data_118_clustered_pcm.xlsx \
  julia --project=. tools/pcm/main.jl

# 运行全套多尺度/多负荷形态基准套件并自动出图
julia --project=. tools/pcm/benchmark/run_suite.jl
```
