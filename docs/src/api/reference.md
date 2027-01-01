# API 参考手册 (API Reference)

本页按功能模块分类列出 `ModuleUnitCommitmentToolkit.jl`（`src/ModuleUnitCommitmentToolkit.jl`）的全部公开导出符号，便于快速检索函数、结构体与兼容别名。

---

## 1. 统一求解编排与请求/结果类型

| 符号 | 类别 | 说明 |
| --- | --- | --- |
| `solve_uc` | 函数 | 统一顶层求解入口，支持关键字、`UCSolveRequest` 与 `AbstractUCAlgorithm` 多重派发 |
| `UCSolveRequest` | 结构体 | 不可变求解请求对象，在构造时校验算法、数据源与全部 `calibration` 键 |
| `UCSolveResult` | 结构体 | 统一返回结果信封（含 `algorithm`, `input`, `output_dir`, `status`, `objective`, `lower_bound`, `gap`, `runtime_seconds`, `details`） |
| `UCScheduleResult` | 结构体 | 纯 ASCII 字段封装的调度矩阵容器（`commitment`, `startup`, `shutdown`, `dispatch`, `load_shed`, `wind_curtail`, `reserve_up`, `reserve_down`, `total_cost`） |
| `AbstractUCAlgorithm` | 抽象类型 | 算法规格抽象超类型 |
| `BenchmarkUCAlgorithm` | 结构体 | 扩展型基准算法规格 |
| `BendersAlgorithm` | 结构体 | Benders 分解算法规格（含 `fast_direct::Bool`） |
| `CCGAlgorithm` | 结构体 | C&CG / Wasserstein DRO 算法规格 |
| `PCMAlgorithm` | 结构体 | 生产成本模拟算法规格（含 `method`, `profile`, `intervals`, `window_hours`, `performance_mode`） |
| `print_uc_result` | 函数 | 渲染分层终端报告并将 `01..09` 结果表写入 `result/` CSV 目录 |
| `process_memory_mb` | 函数 | 返回当前 Julia 进程常驻内存 (MB) |

---

## 2. 求解器工厂与线程安全选项

| 符号 | 类别 | 说明 |
| --- | --- | --- |
| `SolverOptions` | 结构体 | 不可变任务局部求解选项（`optimizer`, `mip_gap`, `threads`, `time_limit`, `silent`） |
| `current_solver_options` | 函数 | 获取当前任务局部绑定的 `SolverOptions` |
| `with_solver_options` | 函数 | 在 `do` 块内绑定任务局部 `SolverOptions` |
| `solver_options_from_env` | 函数 | 从环境变量快照一次性构造 `SolverOptions` |
| `apply_solver_options!` | 函数 | 后端安全地将 `SolverOptions` 写入 `JuMP.Model` |
| `default_uc_optimizer` | 函数 | 按任务局部 → 包默认 → `Gurobi.Optimizer` 顺序解析当前求解器工厂 |
| `set_default_uc_optimizer!` | 函数 | 设置包级默认 JuMP 优化器工厂 |
| `with_uc_optimizer` | 函数 | 在 `do` 块内绑定任务局部优化器 |
| `build_uc_model` | 函数 | 使用当前优化器与 `SolverOptions` 构造 `JuMP.Model` |
| `uc_has_feasible_solution` | 函数 | 判断模型是否具备最优解或超限下可用可行原解 |
| `uc_require_feasible_solution!` | 函数 | 若无可用可行解则抛出带上下文的异常 |

---

## 3. 配置与环境变量

| 符号 | 类别 | 说明 |
| --- | --- | --- |
| `load_runtime_config!` | 函数 | 将 TOML 配置文件加载到 `ENV`（不覆盖已有环境变量） |
| `runtime_config_entries` | 函数 | 读取 TOML 配置项键值列表 |
| `known_uc_calibration_keys` | 函数 | 返回全部受支持的 `calibration` 合法键集合 (`Set{String}`) |
| `config_from_env` | 函数 | 根据当前 `ENV` 构造 `UCConfig` |
| `uc_env_bool` / `uc_env_int` / `uc_env_float` | 函数 | 带默认值的安全环境变量解析器 |
| `uc_load_curtailment_penalty` | 函数 | 统一负荷削减惩罚系数（所有算法一致口径） |
| `uc_wind_curtailment_penalty` | 函数 | 统一弃风惩罚系数（所有算法一致口径） |

---

## 4. 数据加载、领域类型与 PowerSystems 桥接

| 符号 | 类别 | 说明 |
| --- | --- | --- |
| `load_uc_data` | 函数 | 统一数据加载入口（支持 `:excel`、`:powersystems`、`:powersystems_csv` 与 `UCInputSpec`） |
| `UCInputSpec` | 结构体 | 可复用的数据源规格描述 |
| `UCProblemData` | 结构体 | 强类型 SCUC 问题数据容器 |
| `UCConfig` | 结构体 | 模型开关与参数配置（兼容别名 `config`） |
| `ThermalUnits` | 结构体 | 常规/火电机组参数集合（兼容别名 `unit`） |
| `TransmissionLines` | 结构体 | 输电线路集合 |
| `Loads` | 结构体 | 负荷与时序曲线集合 |
| `StorageUnits` | 结构体 | 储能/抽蓄参数集合 |
| `DataCenters` | 结构体 | 柔性数据中心参数与算力负载集合 |
| `WindUnits` | 结构体 | 风电场与多场景出力曲线集合 |
| `read_excel_sheets` / `readxlssheet` | 函数 | 读取 Excel 工作簿原始矩阵 |
| `format_uc_input_data` / `forminputdata` | 函数 | 将原始表格格式化为 SCUC 领域结构体 |
| `genscenario` | 函数 | 生成随机风电场景曲线矩阵 |
| `validate_inputs` | 函数 | 检查输入数据维度与物理边界合法性 |

> 注：`build_system_from_powersystems`、`list_powersystems_cases`、`powersystems_case_catalog`、`load_native_powersystems_case`、`extract_uc_data_from_powersystems`、`generate_frequency_parameters`、`generate_wind_scenarios_from_system` 均在 `src/input_data/powersystems_bridge.jl` 中提供并导出供 `PowerSystems.jl` 桥接使用。

---

## 5. 底层建模、约束与变量访问

| 符号 | 类别 | 说明 |
| --- | --- | --- |
| `solve_scuc_model` / `SUC_scucmodel` | 函数 | 底层单体 SCUC 模型构建与求解入口 |
| `linearize_fuel_cost_curve` | 函数 | 对火电二次燃料成本曲线进行分段线性化 |
| `device_net_injection` | 泛型函数 | 直流潮流节点净注入多重派发扩展钩子 |
| `uc_variable` / `has_uc_variable` | 函数 | 通过规范 ASCII 别名或数学符号访问/检查 JuMP 变量 |
| `save_uc_results` / `save_details_scheduled_results` | 函数 | 持久化详细调度结果矩阵 |
| `read_uc_results` | 函数 | 从磁盘读取调度结果 |
| `save_power_balance_result` | 函数 | 导出有功功率平衡分项表 |
| `plot_unicode_profiles` | 函数 | 在终端输出 Unicode 曲线图 |

---

## 6. 核心求解算法与兼容接口

| 符号 | 类别 | 说明 |
| --- | --- | --- |
| `solve_benchmark_uc` | 函数 | Excel 扩展型基准 SCUC 求解 |
| `solve_benchmark_uc_powersystems` | 函数 | PowerSystems 扩展型基准 SCUC 求解 |
| `BendersSetup` | 结构体 | Benders 主子问题、场景字典与 Jensen 分组命名容器 |
| `build_benders_setup` | 函数 | 构造 Benders 全套模型与 `BendersSetup` |
| `build_benders_master` / `build_benders_subproblem` | 函数 | 单独构造 Benders 主问题或子问题 |
| `check_benders_convergence` | 函数 | 检查 Benders 上下界收敛条件 |
| `multiple_benders_decomposition_scuc` | 函数 | 执行强化多割 Benders 主循环 |
| `solve_ccg_unit_commitment` | 函数 | 执行 C&CG / Wasserstein DRO 求解 |

---

## 7. H–D 频率安全域 (FRSR) 模块

| 符号 | 类别 | 说明 |
| --- | --- | --- |
| `HDFrequencyParameters` | 结构体 | 等值区域二阶 SFR 物理与扫描参数 |
| `HDFrequencyRegionResult` | 结构体 | H–D 频率安全域评估结果（可行集与边界曲线） |
| `HDLinearCutSet` | 结构体 | 纯 MILP 线性切平面割集合 |
| `frequency_model_mode` | 函数 | 返回当前生效频率模式（`:legacy` / `:hd_region` / `:hybrid`） |
| `hd_rocof_min_inertia` / `hd_rocof_min_inertia_axis` | 函数 | 计算 RoCoF 最小总惯量 / 同步惯量下限 |
| `hd_qss_min_damping` | 函数 | 计算准稳态频差最小总阻尼下限 |
| `hd_nadir_threshold_pu` | 函数 | 将 Nadir 限值由 Hz 转换为 p.u. |
| `hd_sfr_damping_parameters` / `hd_sfr_underdamped_window` | 函数 | 计算 SFR 阻尼比 $\zeta$、自然频率 $\omega_n$ 与欠阻尼区间 |
| `hd_sfr_nadir_time` / `hd_sfr_nadir_pu` / `hd_effective_nadir_pu` | 函数 | 计算解析频率最低点到达时间与深度 |
| `hd_fit_quadratic_boundary` | 函数 | 拟合 H–D 安全域二次边界 |
| `assess_hd_frequency_region` | 函数 | 扫描评估完整 H–D 频率安全域 |
| `hd_region_summary_dataframe` / `hd_cuts_dataframe` | 函数 | 将安全域摘要或线性割转为 `DataFrame` |
| `build_hd_linear_cuts` | 函数 | 从安全域提取最多 `max_cuts` 条纯线性割 |
| `extract_uc_hd_parameters` / `extract_uc_hd_parameters_by_area` | 函数 | 从 UC 数据提取单区域或按 `area` 分组的多区域 H–D 参数 |
| `add_hd_frequency_constraints!` / `add_multi_area_hd_frequency_constraints!` | 函数 | 向 JuMP 模型注入单区域或多区域 H–D 纯 MILP 频率安全约束 |
| `evaluate_uc_hd_trajectory` | 函数 | 基于最优启停解计算各时段同步惯量、阻尼与安全裕度 |
| `plot_hd_time_varying_region` / `export_hd_frequency_analysis` | 函数 | 绘制时变 H–D 安全域图与一键导出分析报告 |

---

## 8. 2×2 正交生产成本模拟 (PCM) 与同质聚类解聚

| 符号 | 类别 | 说明 |
| --- | --- | --- |
| `AbstractPCMFormulation` | 抽象类型 | 建模粒度轴抽象超类型 |
| `SingleUnitFormulation` / `ClusteredFormulation` | 结构体 | 物理单机 / 同质聚类建模策略 |
| `AbstractPCMHorizonPolicy` | 抽象类型 | 滚动时域轴抽象超类型 |
| `FixedHorizonPolicy` / `AdaptiveOverlapPolicy` | 结构体 | 固定无交叠 / CART 自适应交叠策略 |
| `PCMConfig` / `PCMRunStats` | 结构体 | PCM 运行配置与聚类执行统计快照 |
| `PCM_MATRIX_METHODS` / `pcm_method_spec` | 常量 / 函数 | 2×2 方法列表与别名解析器 |
| `apply_pcm_load_profile!` / `load_pcm_excel_data` | 函数 | 等电量负荷形态变换与 PCM 专用数据加载 |
| `run_pcm` / `run_pcm_benchmark` / `compare_pcm_methods` | 函数 | 统一执行单一 PCM、全时域基准或 2×2 全矩阵对比 |
| `ClusteredDisaggregation` | 子模块 | 连续驻留流与物理机组解聚子模块（导出 `ClusterSpec`, `InitialUnitState`, `PhysicalUnitData`, `NetworkData`, `ClusterSchedule`, `AnonymousUnitPath`, `TrajectoryCheckResult`, `DisaggregationFeedback`, `UnitDisaggregationResult`, `check_cluster_trajectory_feasibility`, `decompose_state_flow_to_paths`, `assign_paths_to_physical_units`, `solve_unit_disaggregation`, `run_cluster_disaggregation`, `validate_disaggregation`） |

---

## 9. 示例 CLI 工作流与迁移辅助

| 符号 | 类别 | 说明 |
| --- | --- | --- |
| `UCExampleOptions` / `parse_example_run_args` / `resolve_uc_example_options` / `print_example_run_usage` / `run_uc_example_workflow` | 结构体 / 函数 | 统一示例与驱动命令行解析与工作流执行框架 |
| `LEGACY_NAMING_MIGRATION` | 常量 | 旧版符号/字段名到规范 BlueStyle 命名的映射表 |
