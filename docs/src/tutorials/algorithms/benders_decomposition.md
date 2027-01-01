# 强化多割 Benders 分解

当随机风电场景数 $N_S$ 增加时，扩展型 MILP 的连续调度变量和网络约束呈线性膨胀。**强化多割 Benders 分解 (`:benders`)** 将两阶段随机 SCUC 拆解为：

- **主问题 (Master Problem)**：仅包含第一阶段启停二元变量 $(x, u, v)$（及储能/频率辅助主问题约束）与各场景第二阶段 recourse 成本估计变量 $\theta_s$；
- **场景子问题 (Scenario Subproblems)**：固定当前启停方案 $(x^{(k)}, u^{(k)}, v^{(k)})$ 后，对每个场景 $s = 1, \dots, N_S$ 独立求解连续 LP 再调度问题，提取对偶乘子构造**可行性割**与**最优性割**。

本工具包不仅实现了经典多割 Benders，还内置了三项面向电力系统 SCUC 的核心加强技术：
1. **分组 Jensen 不等式加强割 (`BENDERS_ENABLE_JENSEN_CUTS`)**；
2. **单调频率启停逻辑割 (`BENDERS_ENABLE_FREQUENCY_LOGIC_CUTS`)**；
3. **储能感知主问题与二元逻辑割 (`BENDERS_ENABLE_STORAGE_LOGIC_CUTS`)**。

---

## 1. 通过 `solve_uc` 运行强化 Benders

推荐应用代码始终优先调用统一入口 `solve_uc`：

```julia
using ModuleUnitCommitmentToolkit

result = solve_uc(
    algorithm = :benders,
    input = :excel,
    scenario_limit = 6,
    solver_options = SolverOptions(mip_gap = 1e-4, threads = 4, silent = true),
    calibration = (
        MODEL_CONSIDER_MULTI_CUTS = 1,
        MODEL_CONSIDER_FREQUENCY_CONTROL = true,
        FREQUENCY_MODEL_MODE = "hd_region",
        FREQUENCY_NADIR_LIMIT_HZ = 0.8,
        BENDERS_MAX_ITERATIONS = 150,
        BENDERS_ENABLE_JENSEN_CUTS = true,
        BENDERS_JENSEN_MAX_GROUPS = 4,
        BENDERS_ENABLE_FREQUENCY_LOGIC_CUTS = true,
        BENDERS_PARALLEL_SUBPROBLEMS = false,
    ),
    output_dir = "output/tutorials/benders_strengthened",
    verbosity = :summary,
)

println("求解状态 : ", result.status)
println("上界 UB  : ", result.upper_bound)
println("下界 LB  : ", result.lower_bound)
println("收敛间隙 : ", result.gap)
println("迭代次数 : ", result.iterations)
```

也可以通过强类型算法对象调用：

```julia
result = solve_uc(
    BendersAlgorithm(fast_direct = false);
    input = :excel,
    scenario_limit = 4,
    verbosity = :summary,
)
```

---

## 2. 核心加强技术原理解析

### 2.1 多割 (Multi-Cut) vs 单割 (Single-Cut)

- 当 `MODEL_CONSIDER_MULTI_CUTS = 1`（默认）时，主问题为每个场景分配独立的 $\theta_s$，每轮迭代可同时向主问题添加多条有效违约场景割，显著减少迭代次数；
- 当 `MODEL_CONSIDER_MULTI_CUTS = 0` 时退化为聚合单割。

### 2.2 分组 Jensen 不等式加强割

对凸 recourse 函数 $Q(x, \xi_s)$，按风电场景特征将场景池划分为最多 `BENDERS_JENSEN_MAX_GROUPS`（默认 4）个子组 $G_m$，根据 Jensen 不等式：

$$\frac{1}{|G_m|} \sum_{s \in G_m} Q(x, \xi_s) \ge Q\!\left(x, \bar{\xi}_{G_m}\right)$$

因此在每个场景组均值 $\bar{\xi}_{G_m}$ 处构造廉价的组均值子问题，即可生成紧致且全局有效的加强下界割。该机制默认在多割无储能且 $N_S \ge 2$ 时启用（由 `BENDERS_ENABLE_JENSEN_CUTS` 控制）。

### 2.3 单调频率启停逻辑割

开启频率安全约束时，若当前启停组合 $x^{(k)}$ 在某些时段无法满足惯量或频率最低点要求，工具包利用频率安全裕度关于启停向量的单调性，自动向主问题添加**静态基数/覆盖割**与**时序提升逻辑割**，直接剪除整片频率不可行的启停组合空间，避免子问题反复触发无意义的不可行回退。

### 2.4 数值稳健性保护

在 `src/algorithms/benders/decomposition.jl` 中实现了多项工业级数值保护：
- **LP 严格校验**：启动前强制检验子问题不是 MIP（`is_mixed_integer_problem(scuc_subproblem)`），确保对偶乘子数学合法；
- **违约过滤**：仅添加违约量超过 `BENDERS_CUT_VIOLATION_TOL`（默认 `1e-5`）的有效割；
- **保守回滚**：当因数值容差引起上下界短暂交错时自动触发保守回滚与无好割/逻辑割保护，防止迭代震荡。

---

## 3. 底层调试接口：`build_benders_setup` 与 `BendersSetup`

如果你需要做算法研究（例如检查主问题变量、自定义割平面或逐轮跟踪子问题对偶乘子），可以直接调用 `build_benders_setup` 获取命名结构体 `BendersSetup`：

```julia
using ModuleUnitCommitmentToolkit

# 1. 构建主问题、基础子问题、多割子问题字典与 Jensen 场景组
setup = build_benders_setup(
    input = :excel,
    scenario_limit = 4,
)

println("主问题变量数: ", JuMP.num_variables(setup.master_model))
println("场景子问题数: ", length(setup.batch_subproblems))
println("Jensen 分组数: ", setup.jensen_groups === nothing ? 0 : length(setup.jensen_groups))

# 2. 执行多割 Benders 主循环
benders_res = multiple_benders_decomposition_scuc(
    setup.master_model,
    setup.sub_model,
    setup.master_struct,
    setup.batch_subproblems,
    setup.winds,
    setup.config_param,
    setup.NG,
    setup.NT,
    length(setup.winds.index),
    setup.ND,
    setup.NL;
    jensen_subproblem_groups = setup.jensen_groups,
    units = setup.units,
)

println("最终收敛状态: ", benders_res.status)
println("总迭代轮次  : ", benders_res.iterations)
```

!!! note "旧版 20 元组解包迁移提示"
    历史代码曾使用 `a, b, ... = main()` 解包 20 个位置返回值。`BendersSetup` 保留了向前兼容迭代器，但**新代码务必使用命名字段访问**（如 `setup.master_model`、`setup.data`、`setup.jensen_groups`）。

---

## 4. 关键调参速查

| 校准键 | 默认值 | 说明 |
| --- | --- | --- |
| `BENDERS_MAX_ITERATIONS` | `300` | 最大 Benders 迭代次数 |
| `BENDERS_CUT_VIOLATION_TOL` | `1e-5` | 最优性割违约添加阈值 |
| `BENDERS_OPTIMALITY_CUT_MODE` | `"dual_safe"` | 最优性割对偶构造模式 |
| `BENDERS_ENABLE_JENSEN_CUTS` | `true` | 启用分组 Jensen 加强割 |
| `BENDERS_JENSEN_MAX_GROUPS` | `4` | Jensen 加强割最大场景分组数 |
| `BENDERS_ENABLE_FREQUENCY_LOGIC_CUTS` | `true` | 启用单调频率启停逻辑割 |
| `BENDERS_ENABLE_STORAGE_LOGIC_CUTS` | `true` | 启用储能二元逻辑割 |
| `BENDERS_PARALLEL_SUBPROBLEMS` | `false` | 多线程并行求解各场景子问题（需 `julia -t auto`） |
| `BENDERS_SUBPROBLEM_SOLVER_THREADS` | `1` | 单个子问题求解器线程数 |
| `BENDERS_VERBOSE_CUTS` | `false` | 打印每轮割平面诊断详情 |
