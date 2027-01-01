# 调试、诊断与性能调优

本教程对应 JuMP 文档中的 *Debugging* 与 *Performance tips*，汇总在运行大规模 SCUC、Benders、DRO-CCG、频率安全约束及 2×2 PCM 时最常遇到的排错方法与加速技巧。

---

## 1. 模型不可行 (INFEASIBLE) 排查清单

当你遇到求解状态为 `INFEASIBLE` 或抛出 `uc_require_feasible_solution!` 异常时，按以下顺序定位原因：

### 1.1 检查输入数据与边界条件

开启边界诊断报告并先做不求解的数据加载检查：

```julia
data = load_uc_data(input = :excel, scenario_limit = 1)
# 检查各时段总负荷是否超过系统总装机容量
max_load = maximum(sum(data.loads.load_curve; dims = 1))
total_pmax = sum(data.units.p_max)
println("峰值总负荷 = ", max_load, ", 常规总装机 = ", total_pmax)
```

### 1.2 分模块隔离定位

由于 `calibration` 可以一键开关物理约束模块，最快的二分排错法是逐项开启模块：

```julia
# 第一步：仅保留基础机组 + 功率平衡（关闭网络、储能、数据中心、调频）
base_cal = (
    MODEL_IS_NETWORK_CON = false,
    MODEL_CONSIDER_BESS = false,
    MODEL_CONSIDER_DATA_CENTER = false,
    MODEL_CONSIDER_FREQUENCY_CONTROL = false,
)
res = solve_uc(algorithm = :benchmark, input = :excel, scenario_limit = 1, calibration = base_cal, verbosity = :summary)
```

若基础模型可行，再依次把 `MODEL_IS_NETWORK_CON`、`MODEL_CONSIDER_BESS`、`MODEL_CONSIDER_DATA_CENTER`、`MODEL_CONSIDER_FREQUENCY_CONTROL` 设为 `true`，立刻定位触发不可行的模块。

### 1.3 频率安全约束不可行的常见原因

如果开启 `MODEL_CONSIDER_FREQUENCY_CONTROL = true` 后报错：
- **扰动量过大**：`FREQUENCY_CONTINGENCY_FRACTION`（默认 `0.25`）在小型系统（如 IEEE 30 节点）下可能超过系统最大可控惯量与调速器容量。尝试适当降低扰动比例（如 `0.05`）或放宽 `FREQUENCY_NADIR_LIMIT_HZ`（如从 `0.5` 调整至 `0.8`）。
- **调差系数 `R = 0` 导致除零**：不参与一次调频的机组，其 `R` **必须设为 `1.0`（且 `K = 0.0`）**，切勿设为 `0.0`。
- **H–D 安全域为空集**：调用 `assess_hd_frequency_region(extract_uc_hd_parameters(data.units, data.winds, Δp))` 单独查看 `feasible_indices` 是否为空，并检查 `FREQUENCY_HD_DAMPING_MAX` 与 `FREQUENCY_HD_INERTIA_MAX` 范围是否足够覆盖可行区域。

---

## 2. 切换 `:verbose` 查看底层求解器日志

默认 `:detailed` 和 `:summary` 会折叠求解器逐节点分支定界日志。排查数值病态（Numerical issues）、长时间卡在某个 MIP Gap 或 Benders 割平面振荡时，请切换为 `:verbose`：

```julia
res = solve_uc(
    algorithm = :benders,
    input = :excel,
    scenario_limit = 4,
    calibration = (
        BENDERS_VERBOSE_CUTS = true,
        BENDERS_MAX_ITERATIONS = 50,
    ),
    verbosity = :verbose,
)
```

---

## 3. 性能调优实战指南

### 3.1 合理配置 `SolverOptions`

- **放宽 MIP Gap**：工程级 SCUC 往往不需要 `1e-6` 的极致最优精度。将 `mip_gap` 设为 `1e-3` 或 `5e-3`（即 0.1%~0.5%）通常可将求解时间缩短 3~10 倍。
- **设定时间上限**：批量实验时务必配置 `time_limit`（如 `300.0` 秒）。`uc_has_feasible_solution(model)` 会自动接受在 `TIME_LIMIT` 下已找到可行解的当前最好解（incumbent），避免整批实验因单个难例崩溃。
- **避免线程争抢**：当开启外层 Julia 多线程（如 `BENDERS_PARALLEL_SUBPROBLEMS = true` 或 `CCG_PARALLEL_RECOURSE = true`）时，将内层单子问题线程数限制为 `1`（`BENDERS_SUBPROBLEM_SOLVER_THREADS = 1`、`CCG_RECOURSE_THREADS = 1`）。

```julia
opts = SolverOptions(
    mip_gap = 1e-3,
    threads = 4,
    time_limit = 300.0,
    silent = true,
)
```

### 3.2 加速 Benders 分解

1. **开启多割与分组 Jensen 加强割**：确保 `MODEL_CONSIDER_MULTI_CUTS = 1`（默认开启）且 `BENDERS_ENABLE_JENSEN_CUTS = true`（`BENDERS_JENSEN_MAX_GROUPS = 4`），可显著抬升前几轮迭代的下界。
2. **开启单调频率启停逻辑割**：在含频率约束时启用 `BENDERS_ENABLE_FREQUENCY_LOGIC_CUTS = true`，减少主问题反复生成不满足惯量/频率最低要求的无效启停组合。
3. **开启子问题并行**：当场景数 `NS >= 8` 时，使用 `julia -t auto` 启动并设置 `BENDERS_PARALLEL_SUBPROBLEMS = true`、`BENDERS_PARALLEL_CUT_CANDIDATES = true`。
4. **切忌混淆加速与直接求解**：`BENDERS_FAST_DIRECT_SOLVE = true` 实际上会路由回扩展型基准模型（用于调试校验上界），并非真正的 Benders 分解！

### 3.3 加速 C&CG 与 Wasserstein DRO

1. 使用 `CCG_INITIAL_POLICY = "netload"`（默认），优先选入净负荷最极端的初始场景，可减少前期无效迭代。
2. 调整每轮加入的场景数 `CCG_SCENARIOS_PER_ITERATION`（例如在 20 场景池中设为 `2` 或 `3`），平衡主问题规模与总迭代轮数。
3. 多场景评估时启用 `julia -t auto` 与 `CCG_PARALLEL_RECOURSE = true`。

### 3.4 加速长周期 PCM 模拟

- 面对 108~1080 台机组、168 小时及以上长周期模拟时：
  - 使用 `:pcm_clustered` 或 `:pcm_clustered_adaptive` 将同质机组聚合为计数整数变量；
  - 设置 `PCM_PERFORMANCE_MODE = "fast"`；
  - 若需要快速验证多组不同负荷曲线，开启自适应交叠训练缓存（自动复用 CART 预测模型）。

### 3.5 多线程并发参数扫描（零 `ENV` 竞争）

`SolverOptions` 基于 `task_local_storage` 实现，`solve_uc` 内部对 `ENV` 校准段加了 `ReentrantLock`。当你用 `with_solver_options` 搭配 `build_uc_model` 编写自定义并行循环时，不同 `Threads.@spawn` 任务可以各自拥有独立的 `mip_gap`、`threads` 和 `optimizer` 而互不干扰。

## 4. 内存与运行状态监控

工具包导出了 `process_memory_mb()` 辅助函数，可用于记录大规模实验的常驻内存峰值：

```julia
println("求解前内存 (MB): ", round(process_memory_mb(); digits = 1))
res = solve_uc(algorithm = :benchmark, input = :excel, scenario_limit = 2, verbosity = :silent)
println("求解后内存 (MB): ", round(process_memory_mb(); digits = 1))
```
