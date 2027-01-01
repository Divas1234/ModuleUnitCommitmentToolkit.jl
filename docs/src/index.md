# Introduction

Welcome to the documentation for **ModuleUnitCommitmentToolkit.jl**.

## What is ModuleUnitCommitmentToolkit.jl?

`ModuleUnitCommitmentToolkit.jl` is an industrial-grade [Julia](https://julialang.org/) package built on [JuMP.jl](https://jump.dev/JuMP.jl/stable/) for **Security-Constrained Unit Commitment (SCUC)**, **Stochastic and Distributionally Robust Unit Commitment**, **Strengthened Multi-Cut Benders Decomposition**, **Inertia–Damping (H–D) Frequency Security Region Modeling**, and **2×2 Production Cost Modeling (PCM)** (version `1.14.1`).

Through a single, thread-safe entry point `solve_uc`, it unifies multi-source power system data ingestion, a modular algebraic constraint library, four solver algorithm families, and structured CSV reporting:

| Algorithm Family | Selector (`algorithm`) | What It Solves |
| --- | --- | --- |
| **Benchmark (Extensive Form)** | `:benchmark` | Full-scenario deterministic-equivalent SCUC reference solve (with optional Wasserstein DRO probabilities). |
| **Strengthened Multi-Cut Benders** | `:benders` | Two-stage stochastic SCUC decomposition with **per-group Jensen inequality cuts**, **monotone frequency commitment logic cuts**, and storage logic cuts. |
| **C&CG / Wasserstein DRO** | `:ccg` | Column-and-constraint generation dynamically separating worst-case wind scenarios under empirical or **Wasserstein ambiguity sets**. |
| **2×2 Production Cost Modeling (PCM)** | `:pcm_standard`, `:pcm_clustered`, `:pcm_adaptive_overlap`, `:pcm_clustered_adaptive`, `:pcm_integrated` | Orthogonal **Single-Unit / Homogeneous-Clustered × Fixed / CART Adaptive-Overlap** rolling-horizon PCM plus full-horizon benchmark. |

Here is a minimal working example:

```julia
using ModuleUnitCommitmentToolkit

result = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    solver_options = SolverOptions(mip_gap = 0.01, threads = 4, silent = true),
    calibration = (
        MODEL_CONSIDER_BESS = false,
        MODEL_CONSIDER_FREQUENCY_CONTROL = false,
        BENCHMARK_UC_USE_DRO = false,
    ),
    output_dir = "output/quickstart",
    verbosity = :summary,
)

println("Status    : ", result.status)
println("Objective : ", result.objective)
println("Runtime   : ", result.runtime_seconds, " s")
println("Artifacts : ", result.output_dir)
```

!!! tip "Not sure if this toolkit fits your project?"
    Read [Should you use this toolkit?](should_i_use.md) for a quick overview of scope and design trade-offs.

## Resources for getting started

Follow this recommended path to get productive quickly:

- Read the [Installation Guide](installation.md) to set up Julia `1.10+`, dependencies, and a compatible solver (Gurobi, HiGHS, or GLPK).
- Complete [Getting started with ModuleUnitCommitmentToolkit](tutorials/getting_started/getting_started_with_toolkit.md) to run your first SCUC model and inspect `UCSolveResult`.
- Read [Data loading and PowerSystems.jl](tutorials/getting_started/data_and_powersystems.md) to work with Excel workbooks and built-in IEEE 6/14/24/30/118-bus systems.
- Dive into specialized tutorials by research topic:
  - **Frequency security & flexible resources**: [Frequency security and H-D security regions](tutorials/modeling/frequency_security_hd_region.md), [Energy storage (BESS) and flexible data centers](tutorials/modeling/storage_and_data_centers.md).
  - **Large-scale stochastic & DRO decomposition**: [Strengthened multi-cut Benders decomposition](tutorials/algorithms/benders_decomposition.md), [Column-and-constraint generation and Wasserstein DRO](tutorials/algorithms/wasserstein_dro_ccg.md).
  - **Multi-day / multi-week simulation**: [2x2 Production Cost Modeling (PCM)](tutorials/algorithms/production_cost_modeling.md).

## How the documentation is structured

Following the [JuMP.jl documentation](https://jump.dev/JuMP.jl/stable/) layout, this site is organized into six sections:

- **Tutorials** contain worked, executable Literate.jl examples solving realistic unit commitment and production cost modeling problems. Start here if you are new to the toolkit or exploring a specific modeling feature or algorithm.
- The **Manual** provides concise task-oriented recipes explaining how to switch solvers, inspect per-unit data conventions, assemble modular constraints, parse outputs, and configure runtime keys.
- The **API Reference** catalogs every exported function, struct, abstract type, and compatibility alias in `ModuleUnitCommitmentToolkit`.
- **Background** presents the complete mathematical formulation for two-stage stochastic SCUC, second-order SFR H–D frequency security regions, strengthened Benders cuts, Wasserstein DRO-CCG, and clustered PCM.
- **Developer Docs** explain the acyclic module architecture, Julia multiple-dispatch extension points, test suites, and contribution guidelines.

## Architecture Overview

```text
Inputs (Excel / PowerSystems.jl / runtime_config.toml + SolverOptions)
  └──► Core Orchestration: solve_uc() / UCSolveRequest / UCProblemData
        └──► Modular SCUC Formulation: Thermal, DC-OPF GSDF, BESS, Data Centers, H-D FRSR
              ├──► Extensive-Form Benchmark (:benchmark)
              ├──► Strengthened Multi-Cut Benders (:benders)
              ├──► Wasserstein DRO-CCG (:ccg)
              └──► 2×2 Orthogonal PCM Engine (:pcm_*)
                    └──► UCSolveResult / UCScheduleResult / CSV Reports / Local Web GUI
```

## License

`ModuleUnitCommitmentToolkit.jl` is licensed under the **MIT License** (see `LICENSE` in the repository root). Third-party solvers (Gurobi, HiGHS, GLPK) and Julia dependencies retain their own licenses.
