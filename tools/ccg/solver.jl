# Thin backward-compatible wrapper; C&CG core now lives precompiled in `src/algorithms/ccg/`.
if !isdefined(@__MODULE__, :solve_ccg_unit_commitment)
    using ModuleUnitCommitmentToolkit
end
# Driver helpers may still need an explicit import when the parent module already
# defined `solve_ccg_unit_commitment` without bringing the resolver into scope.
if !isdefined(@__MODULE__, :resolve_ccg_driver_scenario_limit)
    using ModuleUnitCommitmentToolkit: resolve_ccg_driver_scenario_limit
end
load_runtime_config!()
