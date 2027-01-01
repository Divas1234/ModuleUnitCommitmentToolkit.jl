# 扩展型基准与多算法统一对比

在研究分解算法（Benders、C&CG）时，最重要的第一步是建立一个**精确、同口径的基准参照 (Benchmark)**，确保：
1. 所有算法读取完全相同的数据、风电场景与惩罚系数；
2. 在有限场景、无 DRO 条件下，Benchmark、Benders 与 C&CG 的最优目标值在容差范围内严格一致；
3. 算法对比结果可自动导出为结构化表格。

本教程介绍扩展型基准 (`:benchmark`) 的工作原理，以及如何用统一入口完成三算法同口径对比。

---

## 1. 扩展型基准 (`:benchmark`) 原理

两阶段随机 SCUC 的扩展型（Extensive Form / Deterministic Equivalent）将所有 $N_S$ 个风电场景的第二阶段调度变量与约束一次性展开到同一个大型 MILP 中直接求解：

$$\min_{x, u, v, \{y_s\}_{s=1}^{N_S}} \; c^{\top} x + c^{\mathrm{su}} u + c^{\mathrm{sd}} v + \sum_{s=1}^{N_S} p_s \, q^{\top} y_s$$

- 当 `BENCHMARK_UC_USE_DRO = false`（默认）时，$p_s = 1 / N_S$（均匀经验分布）；
- 当 `BENCHMARK_UC_USE_DRO = true` 时，基准模型支持引入 DRO 概率分布，便于和启用 Wasserstein DRO 的 `:ccg` 进行对照。

适用定位：
- 小到中等场景数（例如 `NS = 1..10`）时的精确最优参照；
- 验证 Benders / C&CG 割平面正确性的黄金标准（Ground Truth）。

---

## 2. 一键完成三算法同口径对比

通过 `solve_uc`，只需循环切换 `algorithm ∈ (:benchmark, :benders, :ccg)` 并保持 `input`、`scenario_limit` 与 `calibration` 相同，即可完成严格公平的横向对比：

```julia
using ModuleUnitCommitmentToolkit
using DataFrames

shared_calibration = (
    MODEL_IS_NETWORK_CON = true,
    MODEL_CONSIDER_BESS = false,
    MODEL_CONSIDER_FREQUENCY_CONTROL = false,
    MODEL_CONSIDER_DATA_CENTER = false,
    BENCHMARK_UC_USE_DRO = false,
    CCG_DRO_ENABLED = false,
    CCG_INITIAL_SCENARIOS = 1,
    CCG_SCENARIOS_PER_ITERATION = 1,
    CCG_MAX_ITERATIONS = 15,
    BENDERS_MAX_ITERATIONS = 100,
)

opts = SolverOptions(mip_gap = 1e-4, threads = 4, silent = true)
algorithms = (:benchmark, :benders, :ccg)

rows = NamedTuple[]
for alg in algorithms
    res = solve_uc(
        algorithm = alg,
        input = :excel,
        scenario_limit = 3,
        solver_options = opts,
        calibration = shared_calibration,
        output_dir = "output/tutorials/compare/$(alg)",
        verbosity = :silent,
    )
    push!(rows, (
        algorithm = alg,
        status = res.status,
        objective = res.objective,
        lower_bound = res.lower_bound,
        gap = res.gap,
        runtime_s = round(res.runtime_seconds; digits = 3),
    ))
end

df = DataFrame(rows)
println(df)
```

### 校验三算法一致性

在默认 2~3 场景无 DRO 条件下，你可以直接断言三者的最优目标值一致：

```julia
bench_obj = df.objective[df.algorithm .== :benchmark][1]
for row in eachrow(df)
    rel_diff = abs(row.objective - bench_obj) / max(abs(bench_obj), 1.0)
    println(row.algorithm, " 相对基准偏差 = ", round(rel_diff * 100; digits = 5), "%")
end
```

---

## 3. 使用内置批量对比命令行工具

仓库自带了成熟的命令行批量对比脚本，适合直接生成汇总 CSV 与 Markdown 对比报告：

```bash
# Excel 算例批量对比 Benchmark / Benders / CCG
julia --project=. tools/benchmark/run_algorithm_comparison.jl

# 运行 unified_api 配套三算法对比示例
julia --project=. examples/unified_api/03_three_algorithm_comparison.jl
```

批量报告默认输出至 `output/comparison/<run_id>/summary.csv` 和 `output/comparison/<run_id>/benchmark_report.md`。

!!! tip "独立输出目录习惯"
    在循环调用多个算法进行对比时，务必为每个算法指定独立的 `output_dir`（如 `"output/compare/$(alg)"`），避免结果目录覆盖。
