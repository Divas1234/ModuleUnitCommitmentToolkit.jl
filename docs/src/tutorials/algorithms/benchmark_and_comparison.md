```@meta
EditURL = "benchmark_and_comparison.jl"
```

# 扩展型基准与多算法统一对比

在评估分解算法（强化 Benders、C&CG）的正确性与加速效果前，首要步骤是构建同数据、同惩罚口径的**扩展型基准 (Benchmark)** 对照组。本教程演示如何通过 `solve_uc` 一键对比 `:benchmark`、`:benders` 与 `:ccg`。

````julia
using ModuleUnitCommitmentToolkit
using DataFrames
````

## 1. 扩展型基准 (`:benchmark`) 简介

扩展型基准将全部 $N_S$ 个风电场景的第二阶段调度变量与约束展开在同一个 MILP 模型中直接求解：

```math
\min_{x, u, v, \{y_s\}_{s=1}^{N_S}} \; c^{\top} x + c^{\mathrm{su}} u + c^{\mathrm{sd}} v + \sum_{s=1}^{N_S} p_s \, q^{\top} y_s
```

- `BENCHMARK_UC_USE_DRO = false` 时采用均匀经验概率 $p_s = 1/N_S$；
- `BENCHMARK_UC_USE_DRO = true` 时支持切换为 DRO 概率分布，与开启 Wasserstein DRO 的 `:ccg` 形成严格对照。

## 2. 三算法同口径横向对比实验

保持完全相同的 `input`、`scenario_limit`、`solver_options` 与 `calibration`，仅轮换 `algorithm ∈ (:benchmark, :benders, :ccg)`：

````julia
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
        scenario_limit = 2,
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
        runtime_s = round(something(res.runtime_seconds, NaN); digits = 3),
    ))
end

compare_df = DataFrame(rows)
println(compare_df)
````

````
[ Info: Generating batch subproblems for multi-cut scenarios
[ Info: Batch subproblem dictionary successfully created with 2 independent entries.
3×6 DataFrame
 Row │ algorithm  status              objective  lower_bound  gap          runtime_s
     │ Symbol     String              Float64    Float64      Float64      Float64
─────┼───────────────────────────────────────────────────────────────────────────────
   1 │ benchmark  OPTIMAL             1.0066e6     1.0066e6   0.0             17.175
   2 │ benders    maximum_iterations  1.00683e6    1.00227e6  0.00453044      14.4
   3 │ ccg        converged           1.0066e6     1.0066e6   1.15652e-16      5.355

````

## 3. 校验三算法最优目标值一致性

在无 DRO 的有限场景设定下，三个算法的目标函数值应在数值容差内严格一致：

````julia
bench_obj = compare_df.objective[compare_df.algorithm .== :benchmark][1]
for row in eachrow(compare_df)
    if row.objective !== nothing && bench_obj !== nothing
        rel_err_pct = 100.0 * abs(row.objective - bench_obj) / max(abs(bench_obj), 1.0)
        println(rpad(String(row.algorithm), 12), " 相对基准偏差 = ", round(rel_err_pct; digits = 5), "%")
    end
end
````

````
benchmark    相对基准偏差 = 0.0%
benders      相对基准偏差 = 0.02274%
ccg          相对基准偏差 = 0.0%

````

## 4. 配套命令行批量对比脚本

```bash
# Excel 算例批量对比并生成 summary.csv + benchmark_report.md
julia --project=. tools/benchmark/run_algorithm_comparison.jl

# unified_api 三算法对比示例
julia --project=. examples/unified_api/03_three_algorithm_comparison.jl
```

---

*This page was generated using [Literate.jl](https://github.com/fredrikekre/Literate.jl).*

