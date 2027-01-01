# 配置体系、校准参数与结果报告

在科研和工程实验中，如何“不改一行源码就能切换物理约束、调整算法超参数、复现历史实验并自动沉淀结果表格”至关重要。本教程将系统讲解本工具包的配置优先级、单次调用校准机制 (`calibration`)、日志分级 (`verbosity`) 以及结果持久化体系。

---

## 1. 四层配置优先级体系

`ModuleUnitCommitmentToolkit.jl` 的运行时参数集中在 `config/runtime_config.toml` 中，生效优先级从高到低如下：

1. **单次调用的 `calibration` 参数**（最高优先级，仅在本次 `solve_uc` 调用期间生效，结束后自动还原，绝不泄漏到后续调用）；
2. **Shell 环境变量 (`ENV`)**（适合在终端或集群脚本中临时覆盖）；
3. **配置文件**（`MODULE_UC_CONFIG_FILE` 指定的文件，默认为 `config/runtime_config.toml`）；
4. **函数内硬编码回退默认值**（最低优先级）。

```julia
using ModuleUnitCommitmentToolkit

# 显式加载默认 TOML（不覆盖已设置的 ENV）
cfg_info = load_runtime_config!()
println("已加载配置: ", cfg_info.config_path)

# 查看所有受支持的合法校准键集合
valid_keys = known_uc_calibration_keys()
println("已知校准参数总数: ", length(valid_keys))
```

---

## 2. 使用 `calibration` 进行无污染参数扫描

相比手工修改 `ENV` 或反复编辑 TOML 文件，`calibration` 提供了**锁保护、作用域隔离且自动校验拼写**的实验方式：

```julia
using ModuleUnitCommitmentToolkit

# 示例：扫描不同的 Wasserstein DRO 半径，而不互相污染
radii = [0.0, 0.02, 0.05, 0.10]
summary_rows = NamedTuple[]

for eps in radii
    res = solve_uc(
        algorithm = :ccg,
        input = :excel,
        scenario_limit = 6,
        solver_options = SolverOptions(mip_gap = 1e-3, silent = true),
        calibration = (
            MODEL_CONSIDER_BESS = false,
            MODEL_CONSIDER_FREQUENCY_CONTROL = false,
            CCG_DRO_ENABLED = eps > 0,
            CCG_DRO_RADIUS = eps,
            CCG_INITIAL_SCENARIOS = 2,
            CCG_SCENARIOS_PER_ITERATION = 2,
            CCG_MAX_ITERATIONS = 15,
        ),
        output_dir = "output/tutorials/dro_sweep/eps_$(eps)",
        verbosity = :silent,
    )
    push!(summary_rows, (
        radius = eps,
        status = res.status,
        objective = res.objective,
        gap = res.gap,
        runtime_s = res.runtime_seconds,
    ))
end

for row in summary_rows
    println(row)
end
```

### 键名拼写保护

如果你不小心写错了校准键名（例如把 `MODEL_IS_NETWORK_CON` 写成了 `MODEL_NETWORK_CONSTRAINT`），`UCSolveRequest` 会在建模前立即报错并给出修正提示：

```text
ArgumentError: Unknown calibration key `MODEL_NETWORK_CONSTRAINT`. Did you mean `MODEL_IS_NETWORK_CON`?
See `known_uc_calibration_keys()` or `config/runtime_config.toml`.
```

---

## 3. 四级终端输出模式 (`verbosity`)

`solve_uc` 默认使用 `verbosity = :detailed`，同时支持四种终端详细度（**四种模式绝不改变 `UCSolveResult` 的内容，仅控制终端打印**）：

| 模式 | 适用场景 | 终端行为 |
| --- | --- | --- |
| `:detailed` | 交互式分析与单次实验（默认） | 打印完整系统边界、有效 `UCConfig`、运行时配置、分层优化结果与详细表格 |
| `:summary` | 快速反馈 | 仅打印 Request / Status / Progress / Artifacts 紧凑摘要 |
| `:verbose` | 底层算法与求解器调试 | 保留 Gurobi/HiGHS/Benders/CCG 的原始求解器输出流 |
| `:silent` | 批量扫描、CI 或上层服务封装 | 不输出任何终端文本，由调用方自行决定何时渲染报告 |

### 静默求解 + 按需生成标准报告

```julia
result = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 2,
    verbosity = :silent,
)

# 按需在终端渲染分层报告并同时落盘 CSV
print_uc_result(result; detail = true)
```

---

## 4. 自动生成的结构化结果文件

每次调用 `solve_uc`（或在 `:silent` 后调用 `print_uc_result(result; detail = true)`），都会在 `result.output_dir/result/` 下生成与终端展示字段完全一致的编号 CSV 文件，可直接被 `CSV.read(..., DataFrame)` 读取用于绘图或论文制表：

```text
<output_dir>/
├── result/
│   ├── 01_request.csv                 # 请求元信息（算法、数据源、输出路径）
│   ├── 02_status.csv                  # 求解状态、目标值、上下界、Gap、耗时
│   ├── 03_progress.csv                # 迭代轮次与收敛摘要
│   ├── 04_input_data.csv              # 系统维度 NB/NG/NL/ND/NT/NC/ND2/NW/NS
│   ├── 05_effective_config.csv        # 本次实际生效的 UCConfig 全部字段
│   ├── 06_model_solver.csv            # 求解器规模（变量数、约束数、求解器名）
│   ├── 07_iteration_history.csv       # 逐轮迭代上下界与 Gap（Benders/CCG）
│   ├── 08_cost_breakdown.csv          # 燃料/启停/切负荷/弃风分项成本
│   └── 09_algorithm_diagnostics.csv   # 算法特有诊断信息（若提供）
└── <algorithm>/<run_id>/scheduling/   # 机组启停、出力、备用、风电与切负荷详细矩阵
```

### 读取结果到 DataFrame

```julia
using CSV, DataFrames

status_df = CSV.read(joinpath(result.output_dir, "result", "02_status.csv"), DataFrame)
cost_df   = CSV.read(joinpath(result.output_dir, "result", "08_cost_breakdown.csv"), DataFrame)
println(cost_df)
```

### 用 `UCScheduleResult` 避免 Unicode 字典键

读取底层导出的调度字典时，推荐用 `UCScheduleResult` 包装，以标准 ASCII 属性访问矩阵，避免记忆 `"x₀"`、`"pᵨ"`、`"pᵩ"` 等 Unicode 键：

```julia
sched = UCScheduleResult(raw_schedule_dict)
sched.commitment     # 机组启停矩阵 (NG × NT)
sched.startup        # 启动动作矩阵
sched.shutdown       # 停机动作矩阵
sched.dispatch       # 有功出力矩阵
sched.load_shed      # 负荷削减矩阵
sched.wind_curtail   # 弃风矩阵
sched.reserve_up     # 上备用矩阵
sched.reserve_down   # 下备用矩阵
sched.total_cost     # 总调度成本
```

## 5. 固定运行编号与隔离输出目录

在 CI 或批量对比脚本中，可以通过 `output_dir` 与环境变量 `MODULE_UC_RUN_ID` 精确定位输出目录：

```bash
MODULE_UC_OUTPUT_DIR=/tmp/uc_exp MODULE_UC_RUN_ID=exp_001 \
    julia --project=. examples/unified_api/01_excel_single_solve.jl
```

在应用代码中，始终读取 `result.output_dir`，避免硬编码拼接内部算法目录名。
