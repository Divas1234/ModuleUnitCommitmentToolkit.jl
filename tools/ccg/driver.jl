# CCG production entry point.
#%%
# Runtime configuration is loaded by `solver.jl` via `load_runtime_config!()`,
# so `[model]`, `[ccg]`, and `[dro]` TOML sections fill missing ENV keys before
# Excel data is converted into solver structures. Existing shell/CI variables
# still win over TOML (see `load_runtime_config!` precedence).

# Capture shell limits before TOML fill-in so the Benders-only compatibility
# fallback remains reachable when `CCG_SCENARIO_LIMIT` is absent from the shell.
shell_ccg_scenario_limit = get(ENV, "CCG_SCENARIO_LIMIT", nothing)
shell_benders_scenario_limit = get(ENV, "BENDERS_SCENARIO_LIMIT", nothing)

include("solver.jl")

scenario_limit = resolve_ccg_driver_scenario_limit(shell_ccg_scenario_limit, shell_benders_scenario_limit)
solve_ccg_unit_commitment(; scenario_limit = scenario_limit)
