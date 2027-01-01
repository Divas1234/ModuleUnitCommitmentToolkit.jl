# Should you use this toolkit?

Just like JuMP's *Should you use JuMP?* guide, this page clarifies when `ModuleUnitCommitmentToolkit.jl` is the right tool for your research or engineering workflow—and when another package may be a better fit.

## When ModuleUnitCommitmentToolkit.jl is a strong fit

1. **Apples-to-apples UC algorithm benchmarking**
   - Switch between `:benchmark` (extensive form), `:benders` (strengthened multi-cut Benders), and `:ccg` (column-and-constraint generation / Wasserstein DRO) over the exact same input dataset, scenario pool, penalty scaling, and structured CSV output schema.
2. **Frequency-constrained unit commitment for high-renewable grids**
   - Model conventional synchronous unit dynamics (`H, D, K, F, T, R`) alongside converter/wind virtual inertia and damping (`Fcmode, Kw, Rw, Mw, Dw, Tw`).
   - Compare legacy three-feature affine nadir fits (`"legacy"`) against pure-MILP **Inertia–Damping Frequency Security Region (H–D FRSR)** linear cuts (`"hd_region"` / `"hybrid"`), including multi-area frequency partitions.
3. **Coupled BESS/PSS storage and flexible data-center scheduling**
   - Enforce battery/pumped-storage power limits, ramping, state-of-charge (SoC) dynamics, cycle caps, and Benders storage binary logic cuts.
   - Attach flexible data-center workloads with linearized frequency-voltage response to network buses.
4. **Stochastic and Wasserstein distributionally robust optimization**
   - Evaluate finite-support wind uncertainty under uniform empirical probabilities or worst-case probability distributions inside a Wasserstein ball of configurable radius `CCG_DRO_RADIUS`.
5. **Long-horizon Production Cost Modeling (PCM) speed-accuracy studies**
   - Run the orthogonal 2×2 matrix (**Single-Unit vs. Strictly Homogeneous Clustered** × **Fixed Rolling vs. CART Adaptive Overlap**) alongside an integrated full-horizon reference, backed by residence-flow disaggregation and PTDF network dispatch verification.
6. **Seamless `PowerSystems.jl` integration**
   - Use curated aliases (`:ieee6`, `:ieee14`, `:ieee24`, `:ieee30`, `:ieee118`, `:c_sys5_all_components`, `:rts_gmlc`, `:activsg2000`, `:activsg10k`) without writing boilerplate matrix adapters.

## When you may want a different tool

| Requirement | Recommendation |
| --- | --- |
| **Full AC Optimal Power Flow (AC-OPF) / reactive power & voltage optimization** | This toolkit models transmission constraints via GSDF/PTDF **DC-OPF**. For nonlinear AC-OPF or conic relaxations, consider [PowerModels.jl](https://github.com/lanl-ansi/PowerModels.jl). |
| **Electromagnetic transient (EMT) or sub-second time-domain simulation** | Frequency security constraints are derived from a second-order System Frequency Response (SFR) analytical model for scheduling decisions, not waveform-level EMT simulation. |
| **Learning general-purpose mathematical optimization from scratch** | Start with the [JuMP.jl Getting Started tutorials](https://jump.dev/JuMP.jl/stable/tutorials/getting_started/getting_started_with_JuMP/) first, then return here for domain-specific UC modeling. |
| **Pure Python environment with no Julia runtime** | All optimization engines run in Julia/JuMP. However, an optional Python standard-library web dashboard (`gui/server.py`) is provided for browser-based configuration and job execution. |

## Core design principles

- **Unified entry point**: Application code calls `solve_uc(...)` or `solve_uc(UCSolveRequest(...))` without managing manual `include` ordering.
- **No global state leakage**: `SolverOptions` uses `task_local_storage` and per-call `calibration` overrides restore `ENV` automatically, enabling safe multi-threaded sweeps.
- **Solver-agnostic**: Uses Gurobi by default while supporting open-source MOI solvers (HiGHS, GLPK) with automatic fallback for backend-specific attributes.
- **Reproducible artifacts**: Every run can export input snapshots, effective configuration, iteration history, cost breakdowns, and schedule matrices as numbered CSV tables.
