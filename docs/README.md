# ModuleUnitCommitmentToolkit.jl Documentation

This directory provides the official tutorials, user manual, API reference, mathematical formulation, and developer documentation for `ModuleUnitCommitmentToolkit.jl`, modeled after the [JuMP.jl documentation architecture](https://jump.dev/JuMP.jl/stable/) and built with **[Literate.jl](https://fredrikekre.github.io/Literate.jl/) + [Documenter.jl](https://documenter.juliadocs.org/)**.

- All code-driven tutorials are authored as executable **Literate.jl `.jl` files** (single source of truth).
- Each `.jl` tutorial can be executed directly with `julia --project=. docs/src/tutorials/.../*.jl`, or compiled into Markdown, HTML, and Jupyter Notebooks (`.ipynb`) via `docs/build_docs.sh`.

## Navigation

### Introduction
- [Overview](src/index.md)
- [Should you use this toolkit?](src/should_i_use.md)
- [Installation Guide](src/installation.md)

### Tutorials (Literate.jl)
- [Tutorials Overview](src/tutorials/overview.md)
- **Getting started**
  1. [Getting started with ModuleUnitCommitmentToolkit](src/tutorials/getting_started/getting_started_with_toolkit.md) ([`.jl` source](src/tutorials/getting_started/getting_started_with_toolkit.jl))
  2. [Data loading and PowerSystems.jl](src/tutorials/getting_started/data_and_powersystems.md) ([`.jl` source](src/tutorials/getting_started/data_and_powersystems.jl))
  3. [Configuration, calibration, and reporting](src/tutorials/getting_started/configuration_and_outputs.md) ([`.jl` source](src/tutorials/getting_started/configuration_and_outputs.jl))
  4. [Debugging and performance tips](src/tutorials/getting_started/debugging_and_performance.md) ([`.jl` source](src/tutorials/getting_started/debugging_and_performance.jl))
- **Modeling**
  1. [SCUC and DC-OPF network constraints](src/tutorials/modeling/scuc_and_network.md) ([`.jl` source](src/tutorials/modeling/scuc_and_network.jl))
  2. [Energy storage (BESS) and flexible data centers](src/tutorials/modeling/storage_and_data_centers.md) ([`.jl` source](src/tutorials/modeling/storage_and_data_centers.jl))
  3. [Frequency security and H-D security regions](src/tutorials/modeling/frequency_security_hd_region.md) ([`.jl` source](src/tutorials/modeling/frequency_security_hd_region.jl))
- **Algorithms**
  1. [Extensive-form benchmark and comparison](src/tutorials/algorithms/benchmark_and_comparison.md) ([`.jl` source](src/tutorials/algorithms/benchmark_and_comparison.jl))
  2. [Strengthened multi-cut Benders decomposition](src/tutorials/algorithms/benders_decomposition.md) ([`.jl` source](src/tutorials/algorithms/benders_decomposition.jl))
  3. [Column-and-constraint generation and Wasserstein DRO](src/tutorials/algorithms/wasserstein_dro_ccg.md) ([`.jl` source](src/tutorials/algorithms/wasserstein_dro_ccg.jl))
  4. [2x2 Production Cost Modeling (PCM)](src/tutorials/algorithms/production_cost_modeling.md) ([`.jl` source](src/tutorials/algorithms/production_cost_modeling.jl))
- **Applications**
  1. [IEEE 30-bus frequency and data-center study](src/tutorials/applications/ieee30_end_to_end.md) ([`.jl` source](src/tutorials/applications/ieee30_end_to_end.jl))
  2. [Local web dashboard and batch workflows](src/tutorials/applications/web_dashboard.md)

### Manual
- [Models, solvers, and dispatch](src/manual/models_and_solvers.md)
- [Data structures and per-unit conventions](src/manual/data_and_inputs.md)
- [Modular constraints and extensions](src/manual/constraints_and_formulation.md)
- [Solutions, schedules, and visualization](src/manual/solutions_and_outputs.md)
- [Runtime configuration reference](src/manual/configuration.md)

### API Reference, Background, and Developer Docs
- [API Reference](src/api/reference.md)
- [Mathematical formulation](src/background/mathematical_formulation.md)
- [Architecture, extensions, and testing](src/developers/extending_and_contributing.md)

---

## Building Locally

Use the POSIX `sh`-compatible helper script `docs/build_docs.sh` (works with `sh`, `bash`, `zsh`, or `./docs/build_docs.sh` from any directory):

```sh
# Fast static HTML build (auto-initializes docs/ environment on first run)
sh docs/build_docs.sh

# Build and open docs/build/index.html in your default browser
sh docs/build_docs.sh --open

# Build and start a local preview server at http://127.0.0.1:8000
sh docs/build_docs.sh --serve

# Execute all Literate tutorials with live solver output and export .ipynb notebooks
sh docs/build_docs.sh --execute --notebooks
```

## Legacy Engineering Notes

Earlier standalone guides remain available under:
- [`docs/guides/`](guides/): API notes, runtime configuration, PowerSystems integration, and clustered PCM engineering notes
- [`docs/algorithms/`](algorithms/): Wasserstein DRO-CCG technical note
- [`docs/benchmarks/`](benchmarks/): Benders benchmark notes
- [`docs/development/`](development/): testing, code review, and JuliaHub release guides
