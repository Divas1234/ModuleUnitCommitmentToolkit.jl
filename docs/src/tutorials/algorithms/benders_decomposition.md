```@meta
EditURL = "benders_decomposition.jl"
```

# 强化多割 Benders 分解

本教程对应 JuMP.jl 中的 *Benders decomposition* 教程，深入展示 `ModuleUnitCommitmentToolkit.jl` 的强化多割 Benders 分解框架，包括：

* 统一入口 `solve_uc(algorithm = :benders, ...)` 的推荐用法
* 三大加强技术：**分组 Jensen 不等式加强割**、**单调频率启停逻辑割**与**储能逻辑割**
* 底层调试接口 `build_benders_setup` 与 `multiple_benders_decomposition_scuc`

````julia
using ModuleUnitCommitmentToolkit
using JuMP
````

## 1. 强化多割 Benders 核心原理

主问题决策第一阶段启停二元变量 $(x, u, v)$ 与各场景 recourse 下界 $\theta_s$，固定启停后对各场景独立求解纯连续 LP 再调度子问题并回传割平面：

1. **多割最优性/可行性割 (`MODEL_CONSIDER_MULTI_CUTS = 1`)**：每个场景独立生成 $\theta_s$ 下界割，显著加快收敛。
2. **分组 Jensen 不等式加强割 (`BENDERS_ENABLE_JENSEN_CUTS = true`)**：将场景池划分为最多 `BENDERS_JENSEN_MAX_GROUPS`（默认 4）组 $G_m$，利用凸 recourse 函数性质

```math
\frac{1}{|G_m|} \sum_{s \in G_m} Q_s(x) \ge Q_{\bar{\xi}_{G_m}}(x)
```

在组均值场景 $\bar{\xi}_{G_m}$ 上快速生成全局有效下界割，大幅抬升早期迭代下界。

3. **单调频率启停逻辑割 (`BENDERS_ENABLE_FREQUENCY_LOGIC_CUTS = true`)**：利用频率安全裕度关于启停向量的单调性，向主问题注入静态覆盖割与时序提升逻辑割，剪除频率不可行启停空间。

## 2. 推荐用法：通过统一入口 `solve_uc` 求解

````julia
result = solve_uc(
    algorithm = :benders,
    input = :excel,
    scenario_limit = 4,
    solver_options = SolverOptions(mip_gap = 1e-4, threads = 4, silent = true),
    calibration = (
        MODEL_CONSIDER_MULTI_CUTS = 1,
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = true,
        FREQUENCY_MODEL_MODE = "hd_region",
        FREQUENCY_NADIR_LIMIT_HZ = 0.8,
        BENDERS_MAX_ITERATIONS = 120,
        BENDERS_ENABLE_JENSEN_CUTS = true,
        BENDERS_JENSEN_MAX_GROUPS = 4,
        BENDERS_ENABLE_FREQUENCY_LOGIC_CUTS = true,
        BENDERS_PARALLEL_SUBPROBLEMS = false,
    ),
    output_dir = "output/tutorials/benders_strengthened",
    verbosity = :summary,
)

println("收敛状态 : ", result.status)
println("上界 UB  : ", result.upper_bound)
println("下界 LB  : ", result.lower_bound)
println("最终间隙 : ", result.gap)
println("迭代轮数 : ", result.iterations)
````

````
[ Info: Generating batch subproblems for multi-cut scenarios
[ Info: Batch subproblem dictionary successfully created with 4 independent entries.
========================================================================================
UNIFIED UC SOLVE RESULT
========================================================================================

========================================================================================
[Request]
========================================================================================
2×2 DataFrame
 Row │ parameter  value
     │ String     Any
─────┼────────────────────
   1 │ algorithm  benders
   2 │ input      excel
saved_csv       : /Users/yuanyiping/Documents/GitHub/02 Ongoing/ModuleUnitCommitmentToolkit.jl/output/tutorials/benders_strengthened/result/01_request.csv

========================================================================================
[Status]
========================================================================================
5×2 DataFrame
 Row │ parameter        value
     │ String           Any
─────┼──────────────────────────────
   1 │ status           converged
   2 │ objective        1.17791e9
   3 │ lower_bound      1.17733e9
   4 │ gap              0.000496023
   5 │ runtime_seconds  10.2875
saved_csv       : /Users/yuanyiping/Documents/GitHub/02 Ongoing/ModuleUnitCommitmentToolkit.jl/output/tutorials/benders_strengthened/result/02_status.csv

========================================================================================
[Progress]
========================================================================================
2×2 DataFrame
 Row │ parameter         value
     │ String            Any
─────┼─────────────────────────
   1 │ iterations        1
   2 │ active_scenarios  -
saved_csv       : /Users/yuanyiping/Documents/GitHub/02 Ongoing/ModuleUnitCommitmentToolkit.jl/output/tutorials/benders_strengthened/result/03_progress.csv
[Artifacts]
  output_dir      : /Users/yuanyiping/Documents/GitHub/02 Ongoing/ModuleUnitCommitmentToolkit.jl/output/tutorials/benders_strengthened
========================================================================================
收敛状态 : converged
上界 UB  : 1.177913254480739e9
下界 LB  : 1.1773289829911845e9
最终间隙 : 0.0004960225104285869
迭代轮数 : 1

````

## 3. 底层研究与调试接口：`build_benders_setup`

当你需要检查主问题/子问题结构、注入自定义割平面或追踪每轮对偶信息时，可以直接使用 `build_benders_setup` 获取命名结构体 `BendersSetup`：

````julia
setup = build_benders_setup(
    input = :excel,
    scenario_limit = 2,
)

println("主问题变量数  : ", JuMP.num_variables(setup.master_model))
println("场景子问题数  : ", length(setup.batch_subproblems))
println("Jensen 分组数 : ", setup.jensen_groups === nothing ? 0 : length(setup.jensen_groups))

benders_raw = multiple_benders_decomposition_scuc(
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

println("底层求解状态: ", benders_raw.status, " | 迭代次数: ", benders_raw.iterations)
````

````
Step-1: Pkgs and functions are loaded
Step-2: imput data are loaded

========================================================================================
Test System Boundary Summary
========================================================================================
14×2 DataFrame
 Row │ metric                       value
─────┼──────────────────────────────────────────────
   1 │ Buses (NB)                   6
   2 │ Transmission lines (NL)      7
   3 │ Thermal generators (NG)      3
   4 │ Loads (ND)                   3
   5 │ Time periods (NT)            24
   6 │ Wind units (NW)              2
   7 │ Wind scenarios (NS)          2
   8 │ Storage units (NC)           1
   9 │ Data center sites (ND2)      8
  10 │ Total generator Pmax         3.4000
  11 │ Total generator Pmin         1.1000
  12 │ Peak system load             3.2861
  13 │ Total wind capacity          5.0000
  14 │ Wind availability min / max  0.3514 / 0.4981

========================================================================================
Configuration Flags
========================================================================================
19×2 DataFrame
 Row │ flag                        value
─────┼──────────────────────────────────────
   1 │ is_network_con              1
   2 │ is_thermal_unit_con         1
   3 │ is_wind_unit_con            1
   4 │ is_system_con               1
   5 │ is_piecewise_linear         1
   6 │ num_segments                3
   7 │ alpha                       0.005
   8 │ beta                        0.005
   9 │ coal_price                  1
  10 │ is_active_load              1
  11 │ is_wind_integration         1
  12 │ load_cutting_coefficient    100000.0
  13 │ wind_cutting_coefficient    100000.0
  14 │ max_iterations              50
  15 │ calculation_precision       0.01
  16 │ consider_data_center        0
  17 │ consider_frequency_control  0
  18 │ consider_bess               0
  19 │ consider_multi_cuts         1

========================================================================================
Runtime Configuration (effective values)
========================================================================================
  config file:                         /Users/yuanyiping/Documents/GitHub/02 Ongoing/ModuleUnitCommitmentToolkit.jl/config/runtime_config.toml
91×3 DataFrame
 Row │ key                                           value           source
─────┼──────────────────────────────────────────────────────────────────────
   1 │ BENCHMARK_UC_USE_DRO                          0               toml
   2 │ BENDERS_COLLECT_DUAL_COEFFS                   0               toml
   3 │ BENDERS_COLLECT_DUAL_DETAILS                  0               toml
   4 │ BENDERS_CONSIDER_BESS                         0               toml
   5 │ BENDERS_CUT_VIOLATION_TOL                     1.0e-5          toml
   6 │ BENDERS_ENABLE_JENSEN_CUT                     0               toml
   7 │ BENDERS_ENABLE_PRESOLVE                       1               toml
   8 │ BENDERS_ENABLE_STORAGE_LOGIC_CUTS             1               toml
   9 │ BENDERS_ENABLE_WARM_START                     1               toml
  10 │ BENDERS_FAST_DIRECT_SOLVE                     0               toml
  11 │ BENDERS_FAST_MIP_GAP                          0.0001          toml
  12 │ BENDERS_FAST_NUMERIC_FOCUS                    1               toml
  13 │ BENDERS_JENSEN_CUT_TOL                        1.0e-5          toml
  14 │ BENDERS_LOGIC_BINARY_TOL                      0.5             toml
  15 │ BENDERS_LOGIC_POWER_TOL                       1.0e-7          toml
  16 │ BENDERS_MAX_ITERATIONS                        300             toml
  17 │ BENDERS_MAX_SCENARIO_CUTS_PER_ITERATION                       toml
  18 │ BENDERS_MAX_STORAGE_LOGIC_CUTS_PER_ITERATION  5               toml
  19 │ BENDERS_OPTIMALITY_CUT_MODE                   dual_safe       toml
  20 │ BENDERS_PARALLEL_CUT_CANDIDATES               1               toml
  21 │ BENDERS_PARALLEL_SUBPROBLEMS                  0               toml
  22 │ BENDERS_PRESOLVE_MAX_ITERATIONS               15              toml
  23 │ BENDERS_SCENARIO_LIMIT                        2               toml
  24 │ BENDERS_SHOW_MODEL_SUMMARY                    0               toml
  25 │ BENDERS_SUBPROBLEM_SOLVER_THREADS             1               toml
  26 │ BENDERS_VERBOSE_CUTS                          0               toml
  27 │ BOUNDARY_SHOW_PLOTS                           0               toml
  28 │ CCG_DRO_ENABLED                               0               toml
  29 │ CCG_DRO_RADIUS                                0.05            toml
  30 │ CCG_GAP_TOL                                   0.001           toml
  31 │ CCG_INITIAL_POLICY                            netload         toml
  32 │ CCG_INITIAL_SCENARIOS                         2               toml
  33 │ CCG_MASTER_MIP_GAP                            0.0001          toml
  34 │ CCG_MASTER_THREADS                            0               toml
  35 │ CCG_MAX_ITERATIONS                            10              toml
  36 │ CCG_NUMERIC_FOCUS                             1               toml
  37 │ CCG_PARALLEL_RECOURSE                         0               toml
  38 │ CCG_RECOURSE_MIP_GAP                          0.0001          toml
  39 │ CCG_RECOURSE_THREADS                          1               toml
  40 │ CCG_SCENARIOS_PER_ITERATION                   1               toml
  41 │ CCG_SCENARIO_LIMIT                            2               toml
  42 │ CCG_WASSERSTEIN_POWER                         1.0             toml
  43 │ CONSIDER_BESS                                 0               toml
  44 │ FREQUENCY_BASE_HZ                             50.0            toml
  45 │ FREQUENCY_CONTINGENCY_FRACTION                0.25            toml
  46 │ FREQUENCY_FCR_THRESHOLD                       0.025           toml
  47 │ FREQUENCY_HD_CONVERTER_ENABLED                1               toml
  48 │ FREQUENCY_HD_DAMPING_MAX                      15.0            toml
  49 │ FREQUENCY_HD_DAMPING_MIN                      0.0             toml
  50 │ FREQUENCY_HD_DAMPING_POINTS                   61              toml
  51 │ FREQUENCY_HD_ENFORCE_UPPER_BOUNDS             1               toml
  52 │ FREQUENCY_HD_EXPORT_REPORT                    0               toml
  53 │ FREQUENCY_HD_INERTIA_MAX                                      toml
  54 │ FREQUENCY_HD_MAX_CUTS                         6               toml
  55 │ FREQUENCY_HD_PLOT_ENABLED                     1               toml
  56 │ FREQUENCY_IMBALANCE_SCALING                   1.25            toml
  57 │ FREQUENCY_MODEL_MODE                          legacy          toml
  58 │ FREQUENCY_NADIR_COEFFICIENT_BOUND             10.0            toml
  59 │ FREQUENCY_NADIR_COEFFICIENT_REGULARIZATION    0.001           toml
  60 │ FREQUENCY_NADIR_FITTING_METHOD                max_min_affine  toml
  61 │ FREQUENCY_NADIR_FITTING_PARAMETERS                            toml
  62 │ FREQUENCY_NADIR_FIT_BIG_M                     100.0           toml
  63 │ FREQUENCY_NADIR_FIT_CONTINGENCY_FRACTION      1.0             toml
  64 │ FREQUENCY_NADIR_FIT_TOLERANCE                 0.0             toml
  65 │ FREQUENCY_NADIR_LIMIT_HZ                      0.5             toml
  66 │ FREQUENCY_NADIR_LS_UNDERESTIMATE              1               toml
  67 │ FREQUENCY_NADIR_MAX_CUTS                      4.0             toml
  68 │ FREQUENCY_QSS_LIMIT_HZ                        0.5             toml
  69 │ FREQUENCY_ROCOF_LIMIT_HZ_PER_S                4.5             toml
  70 │ MODEL_ALPHA                                   0.005           toml
  71 │ MODEL_BETA                                    0.005           toml
  72 │ MODEL_CALCULATION_PRECISION                   0.01            toml
  73 │ MODEL_COAL_PRICE                              1               toml
  74 │ MODEL_CONSIDER_BESS                           0               toml
  75 │ MODEL_CONSIDER_DATA_CENTER                    0               toml
  76 │ MODEL_CONSIDER_FREQUENCY_CONTROL              0               toml
  77 │ MODEL_CONSIDER_MULTI_CUTS                     1               toml
  78 │ MODEL_IS_ACTIVE_LOAD                          1               toml
  79 │ MODEL_IS_NETWORK_CON                          1               toml
  80 │ MODEL_IS_PIECE_LINEAR                         1               toml
  81 │ MODEL_IS_SYSTEM_CON                           1               toml
  82 │ MODEL_IS_THERMAL_UNIT_CON                     1               toml
  83 │ MODEL_IS_WIND_INTEGRATION                     1               toml
  84 │ MODEL_IS_WIND_UNIT_CON                        1               toml
  85 │ MODEL_LOAD_CUTTING_COEFFICIENT                100000.0        toml
  86 │ MODEL_MAX_ITERATIONS_NUM                      50              toml
  87 │ MODEL_NUM_SEGMENTS                            3               toml
  88 │ MODEL_WIND_CUTTING_COEFFICIENT                100000.0        toml
  89 │ MODULE_UC_TEST_ACTIVATE_LOCAL_PROJECT         0               toml
  90 │ PRINT_BOUNDARY_CONDITION                      1               toml
  91 │ UC_RELAX_ZERO_RAMP                            1               toml

========================================================================================
Thermal Units
========================================================================================

  [Capacity, Ramp & Initial Status]
3×13 DataFrame
 Row │ id  bus  p_max  p_min  ramp_up  ramp_dn  su_ramp  sd_ramp  min_up  min_dn  x0   t0   p0
─────┼──────────────────────────────────────────────────────────────────────────────────────────
   1 │  1    1    2.2    0.9      0.5      0.5      0.9      0.9     4.0     4.0  1.0  4.0  1.5
   2 │  2    2    1.0    0.1      0.4      0.4      0.1      0.1     2.0     3.0  0.0  3.0  0.0
   3 │  3    6    0.2    0.1      0.4      0.4      0.1      0.1     2.0     3.0  0.0  3.0  0.0

  [Cost & Frequency Response Parameters]
3×14 DataFrame
 Row │ id  a     b       c      su_hot  su_cold  sd_cost  cold_t  H    D      K     F     T    R
─────┼──────────────────────────────────────────────────────────────────────────────────────────────
   1 │  1   4.0  1350.0  176.9   560.0   1120.0    560.0    10.0  7.0  0.061  0.9   0.15  8.0  0.06
   2 │  2  10.0  3260.0  129.9   350.0    750.0    350.0     8.0  5.5  0.121  0.95  0.35  7.0  0.06
   3 │  3  50.0  1760.0  137.4   260.0    520.0    260.0     3.0  3.5  0.181  0.98  0.25  9.0  0.06

========================================================================================
Loads
========================================================================================

  [Load Bus Summary]
3×5 DataFrame
 Row │ id  bus  total_load  peak_load  min_load
─────┼──────────────────────────────────────────
   1 │  1    3     13.035      0.6572    0.4384
   2 │  2    4     26.0699     1.3144    0.8768
   3 │  3    5     26.0699     1.3144    0.8768

  [Load Curve by Hour (3 loads x 24 hours)]
24×5 DataFrame
 Row │ hour  system_total  load_1  load_2  load_3
─────┼────────────────────────────────────────────
   1 │    1        2.1919  0.4384  0.8768  0.8768
   2 │    2        2.3535  0.4707  0.9414  0.9414
   3 │    3        2.3467  0.4693  0.9387  0.9387
   4 │    4        2.3673  0.4735  0.9469  0.9469
   5 │    5        2.3906  0.4781  0.9562  0.9562
   6 │    6        2.4448  0.489   0.9779  0.9779
   7 │    7        2.7339  0.5468  1.0936  1.0936
   8 │    8        2.904   0.5808  1.1616  1.1616
   9 │    9        2.8356  0.5671  1.1342  1.1342
  10 │   10        2.812   0.5624  1.1248  1.1248
  11 │   11        3.2861  0.6572  1.3144  1.3144
  12 │   12        3.281   0.6562  1.3124  1.3124
  13 │   13        3.2618  0.6524  1.3047  1.3047
  14 │   14        3.236   0.6472  1.2944  1.2944
  15 │   15        3.2686  0.6537  1.3074  1.3074
  16 │   16        2.8779  0.5756  1.1512  1.1512
  17 │   17        2.6     0.52    1.04    1.04
  18 │   18        2.4674  0.4935  0.987   0.987
  19 │   19        2.5597  0.5119  1.0239  1.0239
  20 │   20        2.3735  0.4747  0.9494  0.9494
  21 │   21        2.4331  0.4866  0.9732  0.9732
  22 │   22        2.8314  0.5663  1.1326  1.1326
  23 │   23        2.8305  0.5661  1.1322  1.1322
  24 │   24        2.4875  0.4975  0.995   0.995

========================================================================================
Transmission Lines
========================================================================================
7×6 DataFrame
 Row │ id  from  to  x      p_max  p_min
─────┼───────────────────────────────────
   1 │  1     1   2  0.17     2.0   -2.0
   2 │  2     1   4  0.258    1.2   -1.2
   3 │  3     2   4  0.197    1.2   -1.2
   4 │  4     5   6  0.14     1.2   -1.2
   5 │  5     3   6  0.018    1.2   -1.2
   6 │  6     2   3  0.037    2.0   -2.0
   7 │  7     4   5  0.037    1.2   -1.2

========================================================================================
Wind Units and Scenarios
========================================================================================

  [Wind Units]
2×3 DataFrame
 Row │ id  bus  p_max
─────┼────────────────
   1 │  1    1    2.5
   2 │  2    1    2.5

  [Wind Scenarios Summary (NS=2)]
2×5 DataFrame
 Row │ scenario  prob  min_avail  mean_avail  max_avail
─────┼──────────────────────────────────────────────────
   1 │        1   0.5     0.3514      0.4352     0.4892
   2 │        2   0.5     0.3835      0.4427     0.4981

  [Wind Scenario Curves by Hour (2 scenarios x 24 hours)]
24×4 DataFrame
 Row │ hour  mean_avail  s1      s2
─────┼──────────────────────────────────
   1 │    1      0.4479  0.4368  0.459
   2 │    2      0.4221  0.4223  0.422
   3 │    3      0.4462  0.4601  0.4323
   4 │    4      0.4556  0.448   0.4632
   5 │    5      0.4328  0.4516  0.4141
   6 │    6      0.4937  0.4892  0.4981
   7 │    7      0.4572  0.4627  0.4516
   8 │    8      0.3674  0.3514  0.3835
   9 │    9      0.4589  0.4594  0.4583
  10 │   10      0.4413  0.4332  0.4495
  11 │   11      0.4474  0.433   0.4617
  12 │   12      0.4355  0.4242  0.4468
  13 │   13      0.4341  0.4343  0.4339
  14 │   14      0.4191  0.3941  0.4441
  15 │   15      0.4355  0.4406  0.4303
  16 │   16      0.4564  0.4515  0.4614
  17 │   17      0.4383  0.4316  0.445
  18 │   18      0.4479  0.441   0.4549
  19 │   19      0.4192  0.4185  0.4199
  20 │   20      0.4409  0.4388  0.4429
  21 │   21      0.4408  0.4456  0.436
  22 │   22      0.4549  0.45    0.4597
  23 │   23      0.4232  0.4139  0.4326
  24 │   24      0.4188  0.4125  0.425

========================================================================================
Storage Units
========================================================================================
1×12 DataFrame
 Row │ id  bus  Q_max  Q_min  p_chg  p_dis  P0   gamma_chg  gamma_dis  eta_chg  eta_dis  self_dis
─────┼────────────────────────────────────────────────────────────────────────────────────────────
   1 │  1    1    1.0    0.1    1.0    0.1  0.2        0.6        0.6     0.85      1.0      0.05

========================================================================================
Data Centers
========================================================================================

  [Data Center Sites (ND2=8)]
8×9 DataFrame
 Row │ id  bus  p_max  p_min  v_reg  idle_p  sv_const  lambda  mu
─────┼─────────────────────────────────────────────────────────────
   1 │  1    1    1.0    0.1    1.0    0.05       0.3     0.5  1.0
   2 │  2    1    1.0    0.1    1.0    0.05       0.3     0.2  1.0
   3 │  3    1    1.0    0.1    1.0    0.05       0.3     0.1  1.0
   4 │  4    1    1.0    0.1    1.0    0.05       0.3     0.3  1.0
   5 │  5    1    1.0    0.1    1.0    0.05       0.3     0.4  1.0
   6 │  6    1    1.0    0.1    1.0    0.05       0.3     0.4  1.0
   7 │  7    1    1.0    0.1    1.0    0.05       0.3     0.5  1.0
   8 │  8    1    1.0    0.1    1.0    0.05       0.3     0.2  1.0

  [Computational Power Tasks (24 x 1)]
24×2 DataFrame
 Row │ hour  task_1
─────┼──────────────
   1 │    1     0.2
   2 │    2     0.2
   3 │    3     0.2
   4 │    4     0.2
   5 │    5     0.2
   6 │    6     0.2
   7 │    7     0.2
   8 │    8     0.2
   9 │    9     0.2
  10 │   10     0.2
  11 │   11     0.2
  12 │   12     0.2
  13 │   13     0.2
  14 │   14     0.2
  15 │   15     0.2
  16 │   16     0.2
  17 │   17     0.2
  18 │   18     0.2
  19 │   19     0.2
  20 │   20     0.2
  21 │   21     0.2
  22 │   22     0.2
  23 │   23     0.2
  24 │   24     0.2

========================================================================================
Consistency Checks
========================================================================================
12×2 DataFrame
 Row │ status  check
─────┼───────────────────────────────────────────────────
   1 │ OK      NG matches length(units.index)
   2 │ OK      NL matches length(lines.index)
   3 │ OK      ND matches length(loads.index)
   4 │ OK      NW matches length(winds.index)
   5 │ OK      NT matches load_curve columns
   6 │ OK      ND matches load_curve rows
   7 │ OK      NS matches wind scenario rows
   8 │ OK      NT matches wind scenario columns
   9 │ OK      generator p_max >= p_min
  10 │ OK      line p_max >= 0
  11 │ OK      load curve is finite and nonnegative
  12 │ OK      wind scenarios are finite and nonnegative

Boundary condition report completed successfully.

Initializing Benders Master Problem construction...
Set parameter ServerPassword
Set parameter ServerTimeout to value 5
Set parameter TSPort to value 443
Set parameter LicenseID to value 900000100
Set parameter TokenServer to value "license.gurobi.de5.net"
	 MILP_type objective_function 						 done
	 constraints: 1) minimum shutup/shutdown time limits			 done
	 constraints: 2) binary variable logic					 done
	 constraints: 3) shutup/shutdown cost					 done
	 constraints: 13) frequency control constraints skipped (consider_frequency_control != 1)
Initializing Benders Subproblem (Recourse) construction...
Set parameter ServerPassword
Set parameter ServerTimeout to value 5
Set parameter TSPort to value 443
Set parameter LicenseID to value 900000100
Set parameter TokenServer to value "license.gurobi.de5.net"
	 LP_type subproblem objective_function 					 done
Objective function has been set.
	 constraints: 4) loadcurtailments and spoliedwinds			 done
	 constraints: 5) generatos power limits					 done
	 constraints: 6) system reserves limits					 done
	 constraints: 7) power balance constraints				 done
	 constraints: 8) ramp-up/ramp-down constraints				 done
	 constraints: 9) piece linearization constraints			 done
	 constraints: 10) transmissionline limits for basline			 done
[ Info: Generating batch subproblems for multi-cut scenarios
Initializing Benders Subproblem (Recourse) construction...
Set parameter ServerPassword
Set parameter ServerTimeout to value 5
Set parameter TSPort to value 443
Set parameter LicenseID to value 900000100
Set parameter TokenServer to value "license.gurobi.de5.net"
	 LP_type subproblem objective_function 					 done
Objective function has been set.
	 constraints: 4) loadcurtailments and spoliedwinds			 done
	 constraints: 5) generatos power limits					 done
	 constraints: 6) system reserves limits					 done
	 constraints: 7) power balance constraints				 done
	 constraints: 8) ramp-up/ramp-down constraints				 done
	 constraints: 9) piece linearization constraints			 done
	 constraints: 10) transmissionline limits for basline			 done
Initializing Benders Subproblem (Recourse) construction...
Set parameter ServerPassword
Set parameter ServerTimeout to value 5
Set parameter TSPort to value 443
Set parameter LicenseID to value 900000100
Set parameter TokenServer to value "license.gurobi.de5.net"
	 LP_type subproblem objective_function 					 done
Objective function has been set.
	 constraints: 4) loadcurtailments and spoliedwinds			 done
	 constraints: 5) generatos power limits					 done
	 constraints: 6) system reserves limits					 done
	 constraints: 7) power balance constraints				 done
	 constraints: 8) ramp-up/ramp-down constraints				 done
	 constraints: 9) piece linearization constraints			 done
	 constraints: 10) transmissionline limits for basline			 done
[ Info: Batch subproblem dictionary successfully created with 2 independent entries.
Initializing Benders Subproblem (Recourse) construction...
Set parameter ServerPassword
Set parameter ServerTimeout to value 5
Set parameter TSPort to value 443
Set parameter LicenseID to value 900000100
Set parameter TokenServer to value "license.gurobi.de5.net"
	 LP_type subproblem objective_function 					 done
Objective function has been set.
	 constraints: 4) loadcurtailments and spoliedwinds			 done
	 constraints: 5) generatos power limits					 done
	 constraints: 6) system reserves limits					 done
	 constraints: 7) power balance constraints				 done
	 constraints: 8) ramp-up/ramp-down constraints				 done
	 constraints: 9) piece linearization constraints			 done
	 constraints: 10) transmissionline limits for basline			 done
主问题变量数  : 362
场景子问题数  : 2
Jensen 分组数 : 1
Starting (Strengthen) Benders decomposition algorithm
iteration start ...

====================================================
ITER 	 LOWER_bound 	    UPPER_bound   	 GAP
----------------------------------------------------
Benders presolve: EV=false (LB=NaN, UB=NaN), LP=15 iters, 45 cuts (15 Jensen), LP_LB=979.128, warm_start=true (0.079s)
1              46545          3.86782e+09    0.999988       
2              46545          3.25498e+09    0.999986       
3              46980.3        2.63038e+09    0.999982       
4              53559.2        1.87801e+09    0.999971       
5              53760.4        1.87801e+09    0.999971       
6              54888.3        1.36793e+09    0.99996        
7              64471.2        1.36793e+09    0.999953       
8              72548.2        1.36793e+09    0.999947       
9              72782.1        1.36793e+09    0.999947       
10             73391.1        1.36793e+09    0.999946       
11             73991.7        1.36793e+09    0.999946       
12             74447.7        1.36793e+09    0.999946       
13             75191.3        1.36793e+09    0.999945       
14             75545.5        1.36793e+09    0.999945       
15             75545.5        1.36793e+09    0.999945       
16             75545.5        1.36793e+09    0.999945       
17             75807          1.36793e+09    0.999945       
18             81176.4        1.36793e+09    0.999941       
19             82490.4        1.36793e+09    0.99994        
20             82653.7        1.32184e+09    0.999937       
21             83842.9        1.32184e+09    0.999937       
22             84672.4        1.32184e+09    0.999936       
23             85768.3        1.32184e+09    0.999935       
24             85906.3        6.69856e+08    0.999872       
25             90664.1        6.69856e+08    0.999865       
26             91014.1        6.69856e+08    0.999864       
27             91982.4        6.69856e+08    0.999863       
28             92851.2        6.69856e+08    0.999861       
29             94173.6        6.69856e+08    0.999859       
30             94683.2        6.69856e+08    0.999859       
31             94694.2        6.69856e+08    0.999859       
32             94774.2        6.69856e+08    0.999859       
33             95139.2        5.5303e+08     0.999828       
34             95843.1        5.5303e+08     0.999827       
35             96012.1        4.97205e+08    0.999807       
36             96012.3        2.70955e+08    0.999646       
37             100865         2.70955e+08    0.999628       
38             101209         2.70955e+08    0.999626       
39             101576         2.70955e+08    0.999625       
40             102214         2.70955e+08    0.999623       
41             102817         2.70955e+08    0.999621       
42             102949         2.70955e+08    0.99962        
43             103208         2.70955e+08    0.999619       
44             103311         2.70955e+08    0.999619       
45             104150         2.70955e+08    0.999616       
46             104409         2.70955e+08    0.999615       
47             104786         2.70955e+08    0.999613       
48             104931         2.70955e+08    0.999613       
49             104960         2.70955e+08    0.999613       
50             105245         1.54129e+08    0.999317       
51             110825         1.54129e+08    0.999281       
52             111315         1.54129e+08    0.999278       
53             111447         1.54129e+08    0.999277       
54             111890         1.54129e+08    0.999274       
55             112028         1.54129e+08    0.999273       
56             112287         1.54129e+08    0.999271       
57             112320         1.54129e+08    0.999271       
58             112484         1.54129e+08    0.99927        
59             113322         1.54129e+08    0.999265       
60             114515         1.54129e+08    0.999257       
61             121553         1.54129e+08    0.999211       
62             121671         1.54129e+08    0.999211       
63             122555         1.54129e+08    0.999205       
64             122849         1.54129e+08    0.999203       
65             125665         1.31474e+08    0.999044       
66             127066         1.31474e+08    0.999034       
67             129970         6.35276e+07    0.997954       
68             131788         6.20761e+07    0.997877       
69             132404         2.06687e+07    0.993594       
70             132860         1.56316e+07    0.991501       
71             132860         1.56316e+07    0.991501       
72             132860         1.54178e+07    0.991383       
73             142458         1.54178e+07    0.99076        
74             152409         1.54178e+07    0.990115       
75             152612         1.54178e+07    0.990102       
76             152772         1.54178e+07    0.990091       
77             153228         1.54178e+07    0.990062       
78             172500         1.54178e+07    0.988812       
79             173122         1.18133e+07    0.985345       
80             173122         1.18133e+07    0.985345       
81             173578         1.06089e+07    0.983639       
82             183892         9.43521e+06    0.98051        
83             231760         9.43521e+06    0.975437       
84             234311         9.43521e+06    0.975166       
85             245127         9.43521e+06    0.97402        
86             246053         9.43521e+06    0.973922       
87             255286         9.43521e+06    0.972943       
88             255286         9.43521e+06    0.972943       
89             255286         9.43521e+06    0.972943       
90             255286         9.43521e+06    0.972943       
91             257696         9.43521e+06    0.972688       
92             260929         9.43521e+06    0.972345       
93             264519         7.97251e+06    0.966821       
94             264519         7.97251e+06    0.966821       
95             264519         7.97251e+06    0.966821       
96             264519         7.97251e+06    0.966821       
97             264975         7.97251e+06    0.966764       
98             264975         6.5543e+06     0.959572       
99             264975         6.5543e+06     0.959572       
100            315655         6.5543e+06     0.95184        
101            337451         6.5543e+06     0.948515       
102            337451         6.5543e+06     0.948515       
103            346683         6.5543e+06     0.947106       
104            346683         6.22944e+06    0.944348       
105            346683         6.22944e+06    0.944348       
106            346683         6.22944e+06    0.944348       
107            352326         6.22944e+06    0.943442       
108            352326         6.22944e+06    0.943442       
109            355916         6.22944e+06    0.942865       
110            355916         6.22944e+06    0.942865       
111            355916         5.75241e+06    0.938127       
112            356372         5.75241e+06    0.938048       
113            356372         5.68315e+06    0.937293       
114            356372         5.64119e+06    0.936827       
115            406436         5.64119e+06    0.927952       
116            418060         5.64119e+06    0.925891       
117            427306         5.64119e+06    0.924252       
118            437823         5.64119e+06    0.922388       
119            438081         5.35829e+06    0.918242       
120            441031         5.35829e+06    0.917692       
121            443724         5.35829e+06    0.917189       
122            446698         5.35829e+06    0.916634       
123            447102         5.35829e+06    0.916559       
124            447154         5.35829e+06    0.916549       
125            447314         4.88126e+06    0.908361       
126            447770         4.77003e+06    0.906129       
127            448279         4.77003e+06    0.906022       
128            448408         4.77003e+06    0.905995       
129            448538         4.77003e+06    0.905968       
130            458644         4.77003e+06    0.903849       
131            475157         4.77003e+06    0.900387       
132            481680         4.77003e+06    0.899019       
133            483598         4.77003e+06    0.898617       
134            492831         4.77003e+06    0.896682       
135            497377         4.77003e+06    0.895729       
136            497833         4.77003e+06    0.895633       
137            498953         4.77003e+06    0.895398       
138            506715         4.77003e+06    0.893771       
139            509007         4.77003e+06    0.893291       
140            528862         4.77003e+06    0.889128       
141            531272         4.77003e+06    0.888623       
142            538086         4.77003e+06    0.887194       
143            538086         4.49117e+06    0.88019        
144            538551         4.49117e+06    0.880087       
145            538551         3.07296e+06    0.824745       
146            539215         3.07296e+06    0.824529       
147            539479         3.07296e+06    0.824443       
148            539935         3.07296e+06    0.824295       
149            540287         3.07296e+06    0.82418        
150            546213         3.07296e+06    0.822252       
151            547539         3.07296e+06    0.821821       
152            549585         3.07296e+06    0.821155       
153            550041         3.07296e+06    0.821006       
154            564598         3.07296e+06    0.816269       
155            588775         3.07296e+06    0.808402       
156            589231         3.07296e+06    0.808253       
157            620260         2.7481e+06     0.774295       
158            621643         2.7481e+06     0.773792       
159            622670         2.7481e+06     0.773418       
160            629493         2.7481e+06     0.770935       
161            629493         2.27107e+06    0.722821       
162            629949         2.20181e+06    0.713895       
163            629949         2.15984e+06    0.708336       
164            639184         2.15984e+06    0.70406        
165            639547         2.15984e+06    0.703892       
166            639547         2.15984e+06    0.703892       
167            640003         2.15984e+06    0.703681       
168            640003         2.15927e+06    0.703603       
169            643330         1.79962e+06    0.642519       
170            643431         1.79962e+06    0.642463       
171            643656         1.79962e+06    0.642338       
172            646065         1.79962e+06    0.640999       
173            647010         1.79962e+06    0.640474       
174            647324         1.79962e+06    0.6403         
175            647714         1.19022e+06    0.455802       
176            737108         1.19022e+06    0.380694       
177            742051         1.19022e+06    0.376541       
178            746953         1.19022e+06    0.372423       
179            749361         1.19022e+06    0.370399       
180            750417         1.19022e+06    0.369512       
181            751896         1.19022e+06    0.36827        
182            752409         1.19022e+06    0.367839       
183            755360         1.19022e+06    0.365359       
184            757352         1.19022e+06    0.363686       
185            826128         1.19022e+06    0.305902       
186            830569         1.19022e+06    0.30217        
187            831071         1.19022e+06    0.301748       
188            834732         1.19022e+06    0.298672       
189            835972         1.19022e+06    0.29763        
190            839675         1.19022e+06    0.294519       
191            840413         1.19022e+06    0.293899       
192            840915         1.12763e+06    0.254265       
193            841428         1.12763e+06    0.25381        
194            845075         1.12763e+06    0.250576       
195            845869         1.12763e+06    0.249871       
196            846371         1.01641e+06    0.167291       
197            938139         1.01641e+06    0.0770048      
198            943949         1.01641e+06    0.0712878      
199            944091         1.01641e+06    0.0711487      
200            945172         1.01641e+06    0.0700847      
201            946622         1.01641e+06    0.0686585      
202            947913         1.01641e+06    0.0673878      
203            949477         1.01641e+06    0.0658491      
204            949477         1.01641e+06    0.0658491      
205            949668         1.01641e+06    0.0656613      
206            949695         1.01641e+06    0.0656351      
207            949919         1.01641e+06    0.0654145      
208            951125         1.01641e+06    0.0642278      
209            954106         1.01641e+06    0.0612948      
210            954684         1.01641e+06    0.0607268      
211            954810         1.01641e+06    0.0606024      
212            958710         1.01641e+06    0.0567652      
213            965477         1.01641e+06    0.0501073      
214            967783         1.01641e+06    0.0478384      
215            970942         1.01641e+06    0.0447308      
216            971246         1.01641e+06    0.0444314      
217            979301         1.01641e+06    0.0365067      
218            989737         1.01641e+06    0.0262391      
219            990088         1.0066e+06     0.0164064      
220            1.00165e+06    1.0066e+06     0.00492471     
221            1.00165e+06    1.0066e+06     0.00492471     
222            1.00198e+06    1.0066e+06     0.00459375     
223            1.00291e+06    1.0066e+06     0.00366639     
224            1.00305e+06    1.0066e+06     0.00353055     
225            1.00349e+06    1.0066e+06     0.00309435     
226            1.0042e+06     1.0066e+06     0.00238338     
227            1.00459e+06    1.0066e+06     0.00199787     
228            1.00472e+06    1.0066e+06     0.00186873     
229            1.00503e+06    1.0066e+06     0.00156138     
230            1.00512e+06    1.0066e+06     0.00147389     
231            1.00524e+06    1.0066e+06     0.00135057     
232            1.00541e+06    1.0066e+06     0.0011897      
233            1.00569e+06    1.0066e+06     0.000902529    


====================================================
Convergence achieved - Optimal solution found
FINAL UPPER BOUND: 1.0066032313887666e6
FINAL LOWER BOUND: 1.0056947424998776e6
FINAL GAP:         0.0009025292792222255
====================================================
底层求解状态: converged | 迭代次数: 233

````

!!! tip "并行子问题加速"
    当场景数较多（如 `NS >= 8`）时，可使用 `julia -t auto` 启动，并在 `calibration` 中设置 `BENDERS_PARALLEL_SUBPROBLEMS = true` 与 `BENDERS_SUBPROBLEM_SOLVER_THREADS = 1`。

---

*This page was generated using [Literate.jl](https://github.com/fredrikekre/Literate.jl).*

