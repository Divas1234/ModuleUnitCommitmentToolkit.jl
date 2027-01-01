# 运行时配置完整手册 (Configuration)

本手册完整记录 `config/runtime_config.toml` 的全部配置分组、`calibration` 合法键名以及环境变量控制规则。

---

## 1. 配置文件加载与优先级

默认配置文件路径为 `config/runtime_config.toml`。优先级由高到低为：

1. `solve_uc(...; calibration = (...))`（单次调用有效，线程安全隔离）
2. 进程环境变量 `ENV[key]`
3. `MODULE_UC_CONFIG_FILE` 指定的 TOML 文件（默认 `config/runtime_config.toml`）
4. 代码内默认回退值

常用辅助函数：

```julia
load_runtime_config!()                 # 加载默认 TOML 到 ENV（不覆盖已有 ENV）
runtime_config_entries()               # 列出配置文件中全部键值条目
known_uc_calibration_keys()            # 返回所有合法的 calibration 键集合
config_from_env()                      # 由当前 ENV 构造 UCConfig 结构体
```

诊断配置加载来源时，可设置 `MODULE_UC_CONFIG_VERBOSE=1`。

---

## 2. 全量配置分节速查表

### `[boundary]` — 边界报告与终端图

| 键名 | 默认值 | 说明 |
| --- | --- | --- |
| `PRINT_BOUNDARY_CONDITION` | `true` | 导入数据后打印紧凑数据质量报告 |
| `BOUNDARY_SHOW_PLOTS` | `false` | 是否显示边界图（CI/批量任务请保持 `false`） |

### `[common]` — 通用开关

| 键名 | 默认值 | 说明 |
| --- | --- | --- |
| `CONSIDER_BESS` | `0` | 兼容旧版全局储能开关（优先使用 `MODEL_CONSIDER_BESS`） |
| `BENCHMARK_UC_USE_DRO` | `false` | 在扩展型基准 `:benchmark` 中启用 DRO 场景概率 |

### `[model]` — SCUC 物理模型开关（映射到 `UCConfig`）

| 键名 | 默认值 | 对应 `UCConfig` 字段 | 说明 |
| --- | --- | --- | --- |
| `MODEL_IS_NETWORK_CON` | `1` | `is_network_con` | 启用 DC-OPF 直流潮流线路限额 |
| `MODEL_IS_THERMAL_UNIT_CON` | `1` | `is_thermal_unit_con` | 启用常规机组启停/出力/爬坡约束 |
| `MODEL_IS_WIND_UNIT_CON` | `1` | `is_wind_unit_con` | 启用风电可用出力与弃风约束 |
| `MODEL_IS_SYSTEM_CON` | `1` | `is_system_con` | 启用系统功率平衡与旋转备用约束 |
| `MODEL_IS_PIECE_LINEAR` | `1` | `is_piecewise_linear` | 启用分段线性燃料成本 |
| `MODEL_NUM_SEGMENTS` | `3` | `num_segments` | 燃料成本分段线性化段数 |
| `MODEL_ALPHA` / `MODEL_BETA` | `0.005` | `alpha` / `beta` | 系统备用与加权系数 |
| `MODEL_COAL_PRICE` | `1` | `coal_price` | 燃料价格乘数 |
| `MODEL_IS_ACTIVE_LOAD` | `1` | `is_active_load` | 启用有功负荷约束 |
| `MODEL_IS_WIND_INTEGRATION` | `1` | `is_wind_integration` | 启用随机风电并网 |
| `MODEL_LOAD_CUTTING_COEFFICIENT` | `100000.0` | `load_cutting_coefficient` | 切负荷惩罚基准系数（实际惩罚 × 10⁴） |
| `MODEL_WIND_CUTTING_COEFFICIENT` | `100000.0` | `wind_cutting_coefficient` | 弃风惩罚系数 |
| `MODEL_MAX_ITERATIONS_NUM` | `50` | `max_iterations` | 模型迭代上限 |
| `MODEL_CALCULATION_PRECISION` | `0.01` | `calculation_precision` | 精度容差 |
| `MODEL_CONSIDER_DATA_CENTER` | `0` | `consider_data_center` | 启用柔性数据中心约束 |
| `MODEL_CONSIDER_FREQUENCY_CONTROL` | `0` | `consider_frequency_control` | 启用频率安全约束 |
| `MODEL_CONSIDER_BESS` | `0` | `consider_bess` | 启用储能 (BESS/PSS) 约束 |
| `MODEL_CONSIDER_MULTI_CUTS` | `1` | `consider_multi_cuts` | 启用多割 Benders |

### `[benders]` / `[benders.cuts]` / `[benders.subproblems]`

| 键名 | 默认值 | 说明 |
| --- | --- | --- |
| `BENDERS_SCENARIO_LIMIT` | `2` | Benders 驱动脚本默认场景数 |
| `BENDERS_MAX_ITERATIONS` | `300` | Benders 最大迭代次数 |
| `BENDERS_VERBOSE_CUTS` | `false` | 打印割平面调试日志 |
| `BENDERS_ENABLE_JENSEN_CUTS` | `true`（在 `setup.jl` 中默认启用） | 启用分组 Jensen 不等式加强割 |
| `BENDERS_JENSEN_MAX_GROUPS` | `4` | Jensen 加强割最大场景分组数 |
| `BENDERS_ENABLE_FREQUENCY_LOGIC_CUTS` | `true` | 启用单调频率启停逻辑割 |
| `BENDERS_FAST_DIRECT_SOLVE` | `false` | 调试用快速直解（转调扩展型基准，非分解） |
| `BENDERS_CUT_VIOLATION_TOL` | `1.0e-5` | 最优性割添加违约容差 |
| `BENDERS_OPTIMALITY_CUT_MODE` | `"dual_safe"` | 对偶最优性割模式 |
| `BENDERS_MAX_SCENARIO_CUTS_PER_ITERATION` | `""` | 每轮最多添加场景割条数（空表示不限） |
| `BENDERS_PARALLEL_CUT_CANDIDATES` | `true` | 并行构造候选割表达式 |
| `BENDERS_ENABLE_STORAGE_LOGIC_CUTS` | `true` | 启用储能二元逻辑割 |
| `BENDERS_MAX_STORAGE_LOGIC_CUTS_PER_ITERATION` | `5` | 每轮最大储能逻辑割数 |
| `BENDERS_PARALLEL_SUBPROBLEMS` | `false` | 多线程并行求解场景子问题 |
| `BENDERS_SUBPROBLEM_SOLVER_THREADS` | `1` | 单子问题线程数 |

### `[ccg]` 与 `[dro]`

| 键名 | 默认值 | 说明 |
| --- | --- | --- |
| `CCG_SCENARIO_LIMIT` | `2` | 候选场景总数 |
| `CCG_INITIAL_SCENARIOS` | `2` | 首轮主问题场景数 |
| `CCG_INITIAL_POLICY` | `"netload"` | 初始场景挑选策略（`"netload"` 或 `"first"`） |
| `CCG_SCENARIOS_PER_ITERATION` | `1` | 每轮新增最恶劣场景数 |
| `CCG_MAX_ITERATIONS` | `10` | 最大迭代轮次 |
| `CCG_GAP_TOL` | `1.0e-3` | 收敛间隙容差 |
| `CCG_PARALLEL_RECOURSE` | `false` | 并行评估 recourse 子问题 |
| `CCG_MASTER_MIP_GAP` / `CCG_RECOURSE_MIP_GAP` | `1.0e-4` | 主问题/子问题 MIP 间隙 |
| `CCG_MASTER_THREADS` / `CCG_RECOURSE_THREADS` | `0` / `1` | 主问题/子问题线程数 |
| `CCG_DRO_ENABLED` | `false` | 启用 Wasserstein DRO 模糊集 |
| `CCG_DRO_RADIUS` | `0.05` | Wasserstein 球半径 $\varepsilon$ |
| `CCG_WASSERSTEIN_POWER` | `1.0` | 轨迹距离范数幂次 |

### `[frequency]` — 频率安全与 H–D 安全域

| 键名 | 默认值 | 说明 |
| --- | --- | --- |
| `FREQUENCY_MODEL_MODE` | `"legacy"` | 模式：`"legacy"` / `"hd_region"` / `"hybrid"` |
| `FREQUENCY_BASE_HZ` | `50.0` | 额定频率 $f_0$ (Hz) |
| `FREQUENCY_ROCOF_LIMIT_HZ_PER_S` | `4.5` | 最大 RoCoF (Hz/s) |
| `FREQUENCY_QSS_LIMIT_HZ` | `0.5` | 最大准稳态频差 (Hz) |
| `FREQUENCY_NADIR_LIMIT_HZ` | `0.5` | 最大频率最低点跌落 (Hz) |
| `FREQUENCY_CONTINGENCY_FRACTION` | `0.25` | 扰动占最大单机容量比例 |
| `FREQUENCY_IMBALANCE_SCALING` | `1.25` | 扰动不平衡缩放因子 |
| `FREQUENCY_FCR_THRESHOLD` | `0.025` | 一次调频死区/阈值 |
| `FREQUENCY_NADIR_FITTING_METHOD` | `"max_min_affine"` | Legacy 拟合算法 |
| `FREQUENCY_NADIR_MAX_CUTS` | `4.0` | Legacy 仿射割最大数量 |
| `FREQUENCY_HD_DAMPING_MIN` / `MAX` / `POINTS` | `0.0` / `15.0` / `61` | H–D 安全域阻尼轴扫描范围与点数 |
| `FREQUENCY_HD_MAX_CUTS` | `6` | H–D 线性割平面最大条数 |
| `FREQUENCY_HD_CONVERTER_ENABLED` | `true` | 计入变流器虚拟惯量与阻尼 |
| `FREQUENCY_HD_EXPORT_REPORT` / `PLOT_ENABLED` | `false` / `true` | H–D 报告打印与绘图开关 |

### 扩展包级与 PCM 运行时键

以下键同样被 `known_uc_calibration_keys()` 识别，可直接用于 `calibration` 或环境变量：
- 路径与种子：`MODULE_UC_CONFIG_FILE`、`MODULE_UC_DATA_FILE`、`MODULE_UC_OUTPUT_DIR`、`MODULE_UC_RUN_ID`、`MODULE_UC_SEED_RNG`、`MODULE_UC_VERBOSE_LOAD`、`DATA_CENTER_NUM_SOS`
- PCM 专用：`PCM_METHOD`、`PCM_LOAD_PROFILE`、`PCM_INTERVALS`、`PCM_WINDOW_HOURS`、`PCM_PERFORMANCE_MODE`、`PCM_NETWORK_CONSTRAINTS`、`PCM_RANDOM_SEED`、`PCM_INTEGRATED_HORIZON_HOURS`、`PCM_MIP_GAP`、`PCM_SOLVER_THREADS`、`PCM_SOLVER_TIME_LIMIT_SECONDS`、`PCM_OVERLAP_MODE`、`PCM_TRAINING_FORMULATION`
