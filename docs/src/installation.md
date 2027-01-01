# Installation Guide

This guide walks you through installing Julia, instantiating `ModuleUnitCommitmentToolkit.jl`, configuring a MILP/LP solver, and running verification checks.

## 1. Prerequisites

- **Julia `1.10+`** (installing via [juliaup](https://github.com/JuliaLang/juliaup) is recommended).
- **An MOI-compatible MILP/LP solver**:
  - **Recommended for large-scale studies**: [Gurobi](https://www.gurobi.com/) with `Gurobi.jl` (free academic licenses available).
  - **Open-source alternatives**: `GLPK.jl` (already included in `Project.toml`) or `HiGHS.jl`.
- **Python 3.11+** (optional): only required if you want to launch the local web dashboard (`gui/server.py`); no external Python packages are needed.

## 2. Clone and instantiate the project

From a local clone of the repository:

```sh
git clone <your-repo-url> ModuleUnitCommitmentToolkit.jl
cd ModuleUnitCommitmentToolkit.jl
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

To use `ModuleUnitCommitmentToolkit.jl` from another Julia environment or research repository:

```julia
using Pkg
Pkg.develop(path = "/absolute/path/to/ModuleUnitCommitmentToolkit.jl")
```

## 3. Configure and verify a solver

### 3.1 Gurobi (default)

Ensure `GUROBI_HOME` and your `gurobi.lic` license file are configured, then verify:

```sh
julia --project=. -e 'using Gurobi; println(Gurobi.Env())'
```

### 3.2 Open-source solvers (HiGHS or GLPK)

If Gurobi is not installed on your machine, inject an open-source optimizer via `set_default_uc_optimizer!`, `with_uc_optimizer`, or `solve_uc(...; optimizer = ...)` without editing any package source code:

```julia
using ModuleUnitCommitmentToolkit
using GLPK   # bundled in Project.toml; or Pkg.add("HiGHS") and `using HiGHS`

# Option A: set package-wide default for this Julia session
set_default_uc_optimizer!(GLPK.Optimizer)

# Option B: pass per-call optimizer (thread-safe)
result = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    optimizer = GLPK.Optimizer,
    solver_options = SolverOptions(mip_gap = 0.01, silent = true),
    verbosity = :summary,
)
```

!!! note "Solver attribute compatibility"
    `apply_solver_options!` maps `mip_gap`, `threads`, and `time_limit` through standard `MathOptInterface` attributes first and silently skips solver-specific attributes (such as Gurobi's `NumericFocus`) on backends that do not support them.

## 4. Verify your installation

Run the lightweight unit test suite and fast public-interface check:

```sh
# Full lightweight test suite (completes in a few seconds)
julia --project=. test/runtests.jl

# Fast unified-API contract check
julia --project=. test/core/test_fast_interface.jl
```

To run one-scenario end-to-end optimization smoke tests across Benchmark, Benders, and C&CG:

```sh
julia --project=. test/algorithms/test_smoke_algorithms.jl
```

## 5. REPL development note

!!! warning "Restart Julia after editing struct fields"
    `UCSolveRequest`, `UCProblemData`, `SolverOptions`, and `PCMConfig` are public structs. If you pull updates or modify struct definitions while a Julia REPL session already has `ModuleUnitCommitmentToolkit` loaded, quit and restart Julia before running examples again.

## Troubleshooting

- **`Gurobi.jl` build error**: verify `GUROBI_HOME` points to the platform subdirectory (for example `.../gurobi1100/macos_universal2`), then run `julia --project=. -e 'using Pkg; Pkg.build("Gurobi")'`.
- **Slow first `using ModuleUnitCommitmentToolkit`**: Julia precompiles `JuMP`, `PowerSystems`, `Plots`, and all core solver modules on first load; subsequent runs start much faster.
- **Relative paths**: default data (`data/data.xlsx`), config (`config/runtime_config.toml`), and output (`output/`) paths resolve relative to the package root regardless of your shell working directory.
