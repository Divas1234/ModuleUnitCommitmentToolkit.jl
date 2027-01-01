# Benders decomposition framework for stochastic SCUC.
#
# The master decides first-stage unit commitment and startup/shutdown variables.
# Scenario subproblems evaluate recourse dispatch, curtailment, network, storage,
# and auxiliary constraints under fixed commitment. Violated recourse estimates
# are returned as feasibility, optimality, Jensen, or logic-dominance cuts.
isdefined(@__MODULE__, :bd_masterfunction) || include("models/entry.jl")
isdefined(@__MODULE__, :add_benders_multicuts_constraints!) || include("cuts/entry.jl")

using Printf
using DataStructures

"""
`multiple_benders_decomposition_scuc(...)`

Execute the multi-cut Benders decomposition algorithm for two-stage stochastic SCUC.

The implementation prioritizes numerical robustness over aggressive cut volume:
it filters violated scenario cuts, supports conservative rollback when bounds
become inconsistent, and adds no-good or storage-logic cuts only when they guard
against cycling or dominated binary storage states.

# Arguments
- `scuc_masterproblem::Model`, `scuc_subproblem::Model`: JuMP models for the master and base subproblems.
- `master_model_struct::SCUC_Model`: Data structure associated with the master problem.
- `batch_scuc_subproblem_dic::OrderedDict`: Dictionary of scenario-specific subproblems.
- `winds::wind`: Stochastic wind scenario data.
- `config_param::config`: Configuration parameters for the algorithm.
- `NG::Int64`: Number of generators.
- `NT::Int64`: Number of time periods.
- `NW::Int64`: Number of wind units.
- `ND::Int64`: Number of loads/demand nodes.
- `NL::Int64`: Number of transmission lines.
"""

function multiple_benders_decomposition_scuc(
        scuc_masterproblem::Model,
        scuc_subproblem::Model,
        master_model_struct::SCUC_Model,
        batch_scuc_subproblem_dic::OrderedDict{Int64, SCUC_Model},
        winds::wind,
        config_param::config,
        NG::Int64,
        NT::Int64,
        NW::Int64,
        ND::Int64,
        NL::Int64,
        ;
        jensen_subproblem_struct = nothing,
        jensen_subproblem_groups = nothing,
        units = nothing,
        data = nothing
)

    # Algorithm tolerances. `ABSOLUTE_OPTIMIZATION_GAP` defines convergence;
    # `NUMERICAL_TOLERANCE` only protects comparisons from solver noise.
    MAXIMUM_ITERATIONS = parse(Int64, get(ENV, "BENDERS_MAX_ITERATIONS", "10000"))
    ABSOLUTE_OPTIMIZATION_GAP = 1e-3
    NUMERICAL_TOLERANCE = 1e-6

    # Initialize bounds
    best_upper_bound = Inf
    best_lower_bound = -Inf
    best_incumbent = nothing
    last_added_cut_refs = ConstraintRef[]
    last_ret_dic = nothing
    last_iter_value = nothing
    final_ret_dic = nothing
    seen_frequency_covers = Set{BitVector}()
    history = NamedTuple[]
    termination_reason = "maximum_iterations"
    NS = Int64(winds.scenarios_nums)
    scenarios_prob = 1.0 / winds.scenarios_nums

    is_mixed_integer_problem(scuc_subproblem) &&
        throw(ArgumentError("Benders recourse subproblem must be a continuous LP relaxation, not a MIP."))
    println("Starting (Strengthen) Benders decomposition algorithm")
    println("iteration start ...\n")
    println("====================================================")
    println("ITER \t LOWER_bound \t    UPPER_bound   \t GAP")
    println("----------------------------------------------------")

    # Optional two-stage presolve + warm-start:
    # 1) Expected-Value (1-scenario mean-wind) MILP presolve -> tight primal incumbent,
    #    supporting cuts at the optimal neighborhood, and valid global Jensen lower bound.
    # 2) In-Out stabilized McDaniel-Devine LP-relaxation root cuts + MIP start values.
    presolve_ub, presolve_incumbent, presolve_stats = _presolve_and_warmstart_benders!(
        scuc_masterproblem,
        batch_scuc_subproblem_dic,
        config_param,
        NG,
        NT,
        NS;
        data = data,
        max_milp_iterations = MAXIMUM_ITERATIONS,
        jensen_subproblem_struct = jensen_subproblem_struct,
        jensen_subproblem_groups = jensen_subproblem_groups,
        gap_tolerance = ABSOLUTE_OPTIMIZATION_GAP,
        numerical_tolerance = NUMERICAL_TOLERANCE
    )
    if isfinite(presolve_ub) && presolve_ub < best_upper_bound
        best_upper_bound = presolve_ub
        best_incumbent = presolve_incumbent
    end

    for iteration in 1:MAXIMUM_ITERATIONS
        if best_incumbent !== nothing && uc_env_bool("BENDERS_ENABLE_WARM_START", true)
            _set_master_warm_start!(
                scuc_masterproblem,
                best_incumbent.x,
                best_incumbent.u,
                best_incumbent.v;
                storage_binary_values = best_incumbent.storage
            )
        end
        optimize!(scuc_masterproblem)

        uc_require_feasible_solution!(scuc_masterproblem; context = "Benders master")

        # The master objective bound is a valid lower bound even with nonzero MIP gap or time limit.
        lower_bound = objective_bound(scuc_masterproblem)

        # Extract solution from master problem
        x⁽⁰⁾ = value.(scuc_masterproblem[:x])
        u⁽⁰⁾ = value.(scuc_masterproblem[:u])
        v⁽⁰⁾ = value.(scuc_masterproblem[:v])
        storage_binary_values = get_master_storage_binary_values(scuc_masterproblem)
        iter_value = (x⁽⁰⁾, u⁽⁰⁾, v⁽⁰⁾)

        # Evaluate recourse under the incumbent commitment. Multi-cut mode solves
        # every scenario separately so each scenario can generate its own theta cut.
        ret_dic = if (config_param.consider_multi_cuts == 1)
            batch_solve_subproblem_with_feasibility_cut(
                batch_scuc_subproblem_dic,
                x⁽⁰⁾,
                u⁽⁰⁾,
                v⁽⁰⁾,
                NG,
                NT,
                NS;
                storage_binary_values = storage_binary_values
            )
        else
            batch_solve_subproblem_with_feasibility_cut(
                batch_scuc_subproblem_dic,
                x⁽⁰⁾,
                u⁽⁰⁾,
                v⁽⁰⁾,
                NG,
                NT;
                storage_binary_values = storage_binary_values
            )
        end
        final_ret_dic = ret_dic

        # A mismatch here usually means scenario generation or model construction
        # changed without rebuilding the batch dictionary.
        batch_subproblem_nummber = length(ret_dic)
        if (
            if (config_param.consider_multi_cuts == 1)
            batch_subproblem_nummber == NS
        else
            batch_subproblem_nummber == Int64(1)
        end
        ) == false
            println("Error: The number of batch_subproblems does not match the expected number.")
            termination_reason = "subproblem_count_mismatch"
            return (
                status = termination_reason,
                model = scuc_masterproblem,
                history = history,
                subproblem_results = final_ret_dic,
                subproblem_models = batch_scuc_subproblem_dic,
                upper_bound = best_upper_bound,
                lower_bound = best_lower_bound,
                gap = Inf,
                iterations = iteration,
                incumbent = best_incumbent
            )
        end

        previous_best_upper_bound = best_upper_bound
        previous_best_lower_bound = best_lower_bound
        best_upper_bound, best_lower_bound, current_upper_bound,
        all_subproblems_feasibility_flag = get_upper_lower_bounds(
            scuc_masterproblem, ret_dic, best_upper_bound, best_lower_bound, lower_bound)
        if all_subproblems_feasibility_flag &&
           current_upper_bound !== missing &&
           current_upper_bound < previous_best_upper_bound - NUMERICAL_TOLERANCE
            best_incumbent = (x = copy(x⁽⁰⁾), u = copy(u⁽⁰⁾), v = copy(v⁽⁰⁾),
                storage = storage_binary_values, θ = Dict(s => ret.θ for (s, ret) in ret_dic))
        end
        if !all_subproblems_feasibility_flag
            feasible_count = count(ret -> ret.is_feasible, values(ret_dic))
            println(
                "ITER ",
                iteration,
                ": lower_bound=",
                lower_bound,
                ", feasible_subproblems=",
                feasible_count,
                "/",
                length(ret_dic),
                "; adding feasibility cuts"
            )
        end
        gap = if isfinite(best_upper_bound)
            abs(best_upper_bound - best_lower_bound) / (abs(best_upper_bound) + NUMERICAL_TOLERANCE)
        else
            Inf
        end
        push!(
            history,
            (
                iteration = iteration,
                lower_bound = best_lower_bound,
                upper_bound = best_upper_bound,
                current_upper_bound = current_upper_bound,
                gap = gap,
                feasible_subproblems = count(ret -> ret.is_feasible, values(ret_dic)),
                total_subproblems = length(ret_dic),
                added_cuts = 0,
                added_jensen_cuts = 0,
                added_logic_cuts = 0,
                memory_mb = process_memory_mb()
            )
        )
        if all_subproblems_feasibility_flag && best_lower_bound > best_upper_bound + NUMERICAL_TOLERANCE
            # Dual cuts can become numerically unsafe when a MIP incumbent changes
            # sharply. Roll back only the most recent cut batch and replace it with
            # conservative integer cuts to preserve progress without poisoning the
            # master bound sequence.
            println("WARNING: Benders lower bound exceeded upper bound at iteration ", iteration)
            println("  LOWER_bound = ", best_lower_bound)
            println("  UPPER_bound = ", best_upper_bound)
            if isempty(last_added_cut_refs) || last_ret_dic === nothing || last_iter_value === nothing
                println("  No previous cut batch is available for rollback; stopping diagnostic run.")
                termination_reason = "bound_inconsistency"
                break
            end
            rollback_cut_batch!(scuc_masterproblem, last_added_cut_refs)
            add_conservative_integer_optimality_cuts!(scuc_masterproblem, last_ret_dic, last_iter_value)
            empty!(last_added_cut_refs)
            last_ret_dic = nothing
            last_iter_value = nothing
            best_lower_bound = previous_best_lower_bound
            println("  Rolled back the last dual cut batch and added conservative integer cuts.")
            continue
        end

        # Check for convergence
        if all_subproblems_feasibility_flag &&
           check_Bender_convergence(
            best_upper_bound,
            best_lower_bound,
            current_upper_bound,
            iteration,
            ABSOLUTE_OPTIMIZATION_GAP,
            NUMERICAL_TOLERANCE
        ) == 1
            termination_reason = "converged"
            break
        end

        if config_param.consider_multi_cuts == 1
            # Candidate generation separates cut discovery from cut admission. This
            # keeps cut caps, violation tolerances, and parallel evaluation localized
            # in the cut library instead of spreading policy through the loop.
            candidate_cuts = collect_scenario_cut_candidates(
                scuc_masterproblem,
                ret_dic,
                value.(scuc_masterproblem[:θ]),
                NG,
                NT,
                NW,
                ND,
                NL;
                incumbent = best_incumbent
            )
            jensen_cut_refs = if jensen_subproblem_groups !== nothing && !isempty(jensen_subproblem_groups)
                add_jensen_cuts_if_violated!(scuc_masterproblem, jensen_subproblem_groups, iter_value, NG, NT)
            else
                ref = add_jensen_cut_if_violated!(scuc_masterproblem, jensen_subproblem_struct, iter_value, NG, NT)
                ref === nothing ? ConstraintRef[] : ConstraintRef[ref]
            end
            added_cuts, added_cut_refs = add_selected_scenario_optimality_cuts!(scuc_masterproblem, candidate_cuts)
            logic_cut_refs = add_storage_logic_based_dominance_cuts!(scuc_masterproblem, ret_dic, x⁽⁰⁾, u⁽⁰⁾, v⁽⁰⁾)
            freq_logic_refs = add_frequency_monotone_logic_cuts!(
                scuc_masterproblem, x⁽⁰⁾, units, config_param, seen_frequency_covers; winds = winds
            )
            append!(logic_cut_refs, freq_logic_refs)
            history[end] = merge(
                history[end],
                (
                    added_cuts = added_cuts,
                    added_jensen_cuts = length(jensen_cut_refs),
                    added_logic_cuts = length(logic_cut_refs)
                )
            )
            append!(added_cut_refs, jensen_cut_refs)
            # Only dual-derived cuts (optimality/Jensen) are rollback candidates.
            # Logic cuts are valid inequalities independent of the dual solution;
            # deleting them while keeping their masks in `seen_frequency_covers`
            # would silently lose valid cuts after a rollback.
            last_added_cut_refs = added_cut_refs
            last_ret_dic = (added_cuts > 0 || !isempty(jensen_cut_refs)) ? ret_dic : nothing
            last_iter_value = (added_cuts > 0 || !isempty(jensen_cut_refs)) ? iter_value : nothing
            if !all_subproblems_feasibility_flag
                add_no_good_cut!(scuc_masterproblem, x⁽⁰⁾, u⁽⁰⁾, v⁽⁰⁾; storage_binary_values = storage_binary_values)
            elseif added_cuts == 0 && isempty(jensen_cut_refs) && isempty(logic_cut_refs)
                println("No violated Benders cuts found at iteration ", iteration, "; stopping to avoid cycling.")
                termination_reason = "no_violated_cuts"
                break
            end
        else
            # Add appropriate Bender's cut based on subproblem feasibility
            for (s, ret) in ret_dic
                # Single-cut mode: use reduced-cost-based standard optimality/feasibility cuts
                if ret.is_feasible == true
                    scuc_masterproblem, _ = add_optimitycut_constraints!(scuc_masterproblem, batch_scuc_subproblem_dic[s], ret, iter_value)
                else
                    add_no_good_cut!(
                        scuc_masterproblem, x⁽⁰⁾, u⁽⁰⁾, v⁽⁰⁾; storage_binary_values = storage_binary_values)
                end
            end
        end
    end
    final_gap = if isfinite(best_upper_bound)
        abs(best_upper_bound - best_lower_bound) / (abs(best_upper_bound) + NUMERICAL_TOLERANCE)
    else
        Inf
    end
    return (
        status = termination_reason,
        model = scuc_masterproblem,
        history = history,
        subproblem_results = final_ret_dic,
        subproblem_models = batch_scuc_subproblem_dic,
        upper_bound = best_upper_bound,
        lower_bound = best_lower_bound,
        gap = final_gap,
        iterations = length(history),
        incumbent = best_incumbent,
        presolve = presolve_stats
    )
end

function _set_master_warm_start!(model::Model, x_val, u_val, v_val; storage_binary_values = nothing)
    obj_dict = JuMP.object_dictionary(model)
    for (sym, vals) in ((:x, x_val), (:u, u_val), (:v, v_val))
        haskey(obj_dict, sym) || continue
        vars = model[sym]
        size(vars) == size(vals) || continue
        for i in eachindex(vars)
            v = Float64(vals[i])
            isfinite(v) && set_start_value(vars[i], clamp(round(v), 0.0, 1.0))
        end
    end
    if storage_binary_values !== nothing && has_master_storage_binary_variables(model)
        for (sym, vals) in (
            (:κ⁺, storage_binary_values.charge),
            (:κ⁻, storage_binary_values.discharge),
            (:α, storage_binary_values.start),
            (:β, storage_binary_values.stop)
        )
            haskey(obj_dict, sym) || continue
            vars = model[sym]
            size(vars) == size(vals) || continue
            for i in eachindex(vars)
                v = Float64(vals[i])
                isfinite(v) && set_start_value(vars[i], clamp(round(v), 0.0, 1.0))
            end
        end
    end
    return nothing
end

function _build_and_solve_benders_ev_presolve(data)
    t0 = time()
    d = data
    mean_curve = if size(d.winds.scenarios_curve, 1) > 1
        Matrix{Float64}(mean(d.winds.scenarios_curve; dims = 1))
    else
        Matrix{Float64}(d.winds.scenarios_curve)
    end
    ev_winds = wind(
        d.winds.index,
        d.winds.locatebus,
        d.winds.p_max,
        1.0,
        1,
        mean_curve,
        d.winds.Fcmode,
        d.winds.Kw,
        d.winds.Rw,
        d.winds.Mw,
        d.winds.Dw,
        d.winds.Tw
    )
    gsdf = calculate_gsdf(d.config_param, d.NL, d.units, d.lines, d.loads, d.NG, d.NB, d.ND)
    refcost, eachslope = linearizationfuelcurve(d.units, d.NG; num_segments = d.config_param.num_segments)
    onoffinit = calculate_initial_unit_status(d.units, d.NG)
    contingency_size = define_contingency_size(d.units, d.NG)

    ev_gap = uc_env_float("BENDERS_PRESOLVE_EV_MIP_GAP", 5e-4)
    ev_time_limit = uc_env_float("BENDERS_PRESOLVE_EV_TIME_LIMIT", 10.0)
    ev_model = build_uc_model(;
        options = SolverOptions(mip_gap = ev_gap, time_limit = ev_time_limit, silent = true)
    )
    define_decision_variables!(
        ev_model, d.NT, d.NG, d.ND, d.NC, d.ND2, Int64(1), d.NW, d.config_param
    )
    # Mirror Benders subproblem reserve/ramp slacks so the EV MILP lower bound is
    # mathematically valid even when a Benders subproblem activates slack variables.
    @variable(ev_model, reserve_shortage⁺[1:1, 1:d.NT] >= 0)
    @variable(ev_model, reserve_shortage⁻[1:1, 1:d.NT] >= 0)
    @variable(ev_model, ramp_violation⁺[1:d.NG, 1:d.NT] >= 0)
    @variable(ev_model, ramp_violation⁻[1:d.NG, 1:d.NT] >= 0)

    c0 = d.config_param.coal_price
    load_penalty = uc_load_curtailment_penalty(d.config_param)
    wind_penalty = uc_wind_curtailment_penalty(d.config_param)
    slack_penalty = max(load_penalty / 100, c0 * 1.0)
    rho = 2 * c0
    x = ev_model[:x]
    su0 = ev_model[:su₀]
    sd0 = ev_model[:sd₀]
    pgk = ev_model[:pgₖ]
    srp = ev_model[:sr⁺]
    srn = ev_model[:sr⁻]
    dpd = ev_model[:Δpd]
    dpw = ev_model[:Δpw]
    @objective(ev_model, Min,
        sum(su0[i, t] + sd0[i, t] for i in 1:d.NG, t in 1:d.NT) +
        c0 * (
            sum(pgk[i, t, k] * eachslope[k, i] for i in 1:d.NG, t in 1:d.NT, k in axes(pgk, 3)) +
            sum(x[i, t] * refcost[i, 1] for i in 1:d.NG, t in 1:d.NT) +
            sum(rho * (srp[i, t] + srn[i, t]) for i in 1:d.NG, t in 1:d.NT)
        ) +
        slack_penalty * sum(reserve_shortage⁺[1, t] + reserve_shortage⁻[1, t] for t in 1:d.NT) +
        slack_penalty * sum(ramp_violation⁺[i, t] + ramp_violation⁻[i, t] for i in 1:d.NG, t in 1:d.NT) +
        (d.ND > 0 ? load_penalty * sum(dpd[idx, t] for idx in 1:d.ND, t in 1:d.NT) : 0.0) +
        (d.NW > 0 ? wind_penalty * sum(dpw[idx, t] for idx in 1:d.NW, t in 1:d.NT) : 0.0)
    )
    apply_scuc_constraints!(
        ev_model, d.NT, d.NB, d.NL, d.NG, d.ND, d.NC, d.ND2, Int64(1), d.NW,
        d.units, d.loads, ev_winds, d.lines, d.data_centers, d.psses, d.config_param,
        onoffinit, gsdf, contingency_size
    )
    optimize!(ev_model)
    uc_has_feasible_solution(ev_model) || return nothing

    x_ev = clamp.(round.(Float64.(value.(x))), 0.0, 1.0)
    u_ev = clamp.(round.(Float64.(value.(ev_model[:u]))), 0.0, 1.0)
    v_ev = clamp.(round.(Float64.(value.(ev_model[:v]))), 0.0, 1.0)
    first_stage_cost = Float64(sum(value.(su0)) + sum(value.(sd0)))
    ev_bound = try
        Float64(objective_bound(ev_model))
    catch
        NaN
    end
    return (
        x = x_ev,
        u = u_ev,
        v = v_ev,
        first_stage_cost = first_stage_cost,
        lower_bound = ev_bound,
        objective = Float64(objective_value(ev_model)),
        elapsed_seconds = time() - t0
    )
end

function _presolve_and_warmstart_benders!(
        scuc_masterproblem::Model,
        batch_scuc_subproblem_dic::OrderedDict{Int64, SCUC_Model},
        config_param::config,
        NG::Int64,
        NT::Int64,
        NS::Int64;
        data = nothing,
        max_milp_iterations::Int64 = 100,
        jensen_subproblem_struct = nothing,
        jensen_subproblem_groups = nothing,
        gap_tolerance::Float64 = 1e-3,
        numerical_tolerance::Float64 = 1e-6
)
    presolve_enabled = uc_env_bool("BENDERS_ENABLE_PRESOLVE", true)
    warm_start_enabled = uc_env_bool("BENDERS_ENABLE_WARM_START", true)
    presolve_max_iters = max(0, uc_env_int("BENDERS_PRESOLVE_MAX_ITERATIONS", 15))
    if !presolve_enabled || presolve_max_iters == 0
        return (
            Inf,
            nothing,
            (
                enabled = false,
                warm_start_enabled = warm_start_enabled,
                ev_presolve = false,
                iterations = 0,
                cuts_added = 0,
                jensen_cuts_added = 0,
                ev_lower_bound = NaN,
                ev_upper_bound = Inf,
                lp_lower_bound = NaN,
                lp_upper_bound = NaN,
                elapsed_seconds = 0.0
            )
        )
    end
    effective_max_iters = max_milp_iterations <= 2 ? min(presolve_max_iters, 5) : presolve_max_iters
    cut_tol = parse(Float64, get(ENV, "BENDERS_CUT_VIOLATION_TOL", "1e-5"))
    t0 = time()
    cuts_added = 0
    jensen_cuts_added = 0
    lp_iters = 0
    best_lp_lb = -Inf
    best_lp_ub = Inf
    ev_ub = Inf
    ev_lb = NaN
    ev_incumbent = nothing
    x_center = nothing
    u_center = nothing
    v_center = nothing
    last_x = nothing
    last_u = nothing
    last_v = nothing
    last_storage = nothing
    has_bess_master = has_master_storage_binary_variables(scuc_masterproblem)

    # --- Phase 1: Expected-Value (1-scenario mean-wind) MILP presolve ---
    # Produces an immediate near-optimal primal incumbent, cuts at the optimal
    # region, a stabilization center for In-Out LP cuts, and (when recourse is
    # a pure LP) an airtight global Jensen lower bound on the master objective.
    if warm_start_enabled && data !== nothing && !has_bess_master
        ev = try
            _build_and_solve_benders_ev_presolve(data)
        catch err
            @debug "Benders EV presolve skipped due to error" err
            nothing
        end
        if ev !== nothing
            x_center, u_center, v_center = ev.x, ev.u, ev.v
            ev_lb = ev.lower_bound
            ret_ev = if config_param.consider_multi_cuts == 1
                batch_solve_subproblem_with_feasibility_cut(
                    batch_scuc_subproblem_dic, ev.x, ev.u, ev.v, NG, NT, NS
                )
            else
                batch_solve_subproblem_with_feasibility_cut(
                    batch_scuc_subproblem_dic, ev.x, ev.u, ev.v, NG, NT
                )
            end
            if all(ret.is_feasible for ret in values(ret_ev))
                ev_ub = ev.first_stage_cost + sum(Float64(ret.θ) for ret in values(ret_ev))
                ev_incumbent = (
                    x = copy(ev.x),
                    u = copy(ev.u),
                    v = copy(ev.v),
                    storage = nothing,
                    θ = Dict(s => ret.θ for (s, ret) in ret_ev)
                )
                iter_ev = (ev.x, ev.u, ev.v)
                for (s, ret) in ret_ev
                    all(isfinite, ret.ray_x) && all(isfinite, ret.ray_u) && all(isfinite, ret.ray_v) || continue
                    cut_expr = get_reduced_cost_optimality_cut_expression(
                        scuc_masterproblem, ret, iter_ev; scenario_id = s)
                    if config_param.consider_multi_cuts == 1
                        @constraint(scuc_masterproblem, scuc_masterproblem[:θ][s] >= cut_expr)
                    else
                        @constraint(scuc_masterproblem, scuc_masterproblem[:θ] >= cut_expr)
                    end
                    cuts_added += 1
                end
            end
            # By Jensen's inequality on convex LP recourse, the mean-scenario MILP
            # bound is a valid global lower bound on the stochastic objective when
            # there are no second-stage binaries (no BESS / no DC SOS binaries).
            if config_param.consider_bess == 0 && config_param.consider_data_center == 0 &&
               isfinite(ev_lb) && ev_lb > 0.0
                recourse_sum = config_param.consider_multi_cuts == 1 ?
                               sum(scuc_masterproblem[:θ][s] for s in 1:NS) : scuc_masterproblem[:θ]
                su0_m = scuc_masterproblem[:su₀]
                sd0_m = scuc_masterproblem[:sd₀]
                @constraint(scuc_masterproblem,
                    sum(su0_m[i, t] + sd0_m[i, t] for i in 1:NG, t in 1:NT) + recourse_sum >=
                    ev_lb - 1e-6 * (abs(ev_lb) + 1.0))
                cuts_added += 1
            end
        end
    end

    # --- Phase 2: In-Out Stabilized McDaniel-Devine LP-Relaxation Presolve ---
    undo_relax = JuMP.relax_integrality(scuc_masterproblem)
    try
        for p_iter in 1:effective_max_iters
            optimize!(scuc_masterproblem)
            uc_has_feasible_solution(scuc_masterproblem) || break

            lp_iters = p_iter
            lp_lb = Float64(objective_value(scuc_masterproblem))
            best_lp_lb = max(best_lp_lb, lp_lb)

            x_lp = value.(scuc_masterproblem[:x])
            u_lp = value.(scuc_masterproblem[:u])
            v_lp = value.(scuc_masterproblem[:v])
            storage_lp = get_master_storage_binary_values(scuc_masterproblem)
            theta_var = scuc_masterproblem[:θ]
            theta_vals = theta_var isa AbstractArray ? Float64.(value.(theta_var)) : Float64[Float64(value(theta_var))]
            last_x, last_u, last_v, last_storage = x_lp, u_lp, v_lp, storage_lp

            lambdas = (x_center !== nothing && !has_bess_master) ? (0.5, 1.0) : (1.0,)
            iter_cuts = 0
            for λ in lambdas
                x_s = λ == 1.0 ? x_lp : (λ .* x_lp .+ (1.0 - λ) .* x_center)
                u_s = λ == 1.0 ? u_lp : (λ .* u_lp .+ (1.0 - λ) .* u_center)
                v_s = λ == 1.0 ? v_lp : (λ .* v_lp .+ (1.0 - λ) .* v_center)
                iter_s = (x_s, u_s, v_s)

                ret_dic = if config_param.consider_multi_cuts == 1
                    batch_solve_subproblem_with_feasibility_cut(
                        batch_scuc_subproblem_dic, x_s, u_s, v_s, NG, NT, NS;
                        storage_binary_values = storage_lp
                    )
                else
                    batch_solve_subproblem_with_feasibility_cut(
                        batch_scuc_subproblem_dic, x_s, u_s, v_s, NG, NT;
                        storage_binary_values = storage_lp
                    )
                end

                if λ == 1.0 && all(ret.is_feasible for ret in values(ret_dic))
                    lp_ub = lp_lb - sum(theta_vals) + sum(Float64(ret.θ) for ret in values(ret_dic))
                    best_lp_ub = min(best_lp_ub, lp_ub)
                end

                if config_param.consider_multi_cuts == 1
                    if λ == 1.0 && iter_cuts == 0
                        jensen_refs = if jensen_subproblem_groups !== nothing && !isempty(jensen_subproblem_groups)
                            add_jensen_cuts_if_violated!(scuc_masterproblem, jensen_subproblem_groups, iter_s, NG, NT)
                        else
                            ref = add_jensen_cut_if_violated!(scuc_masterproblem, jensen_subproblem_struct, iter_s, NG, NT)
                            ref === nothing ? ConstraintRef[] : ConstraintRef[ref]
                        end
                        jensen_cuts_added += length(jensen_refs)
                        iter_cuts += length(jensen_refs)
                    end
                    for (s, ret) in ret_dic
                        ret.is_feasible == true || continue
                        all(isfinite, ret.ray_x) && all(isfinite, ret.ray_u) && all(isfinite, ret.ray_v) || continue
                        val_at_lp = Float64(ret.θ) +
                                    sum(ret.ray_x .* (x_lp .- x_s)) +
                                    sum(ret.ray_u .* (u_lp .- u_s)) +
                                    sum(ret.ray_v .* (v_lp .- v_s))
                        if val_at_lp - theta_vals[s] > cut_tol
                            cut_expr = get_reduced_cost_optimality_cut_expression(
                                scuc_masterproblem, ret, iter_s; scenario_id = s)
                            @constraint(scuc_masterproblem, scuc_masterproblem[:θ][s] >= cut_expr)
                            iter_cuts += 1
                        end
                    end
                else
                    for (s, ret) in ret_dic
                        ret.is_feasible == true || continue
                        all(isfinite, ret.ray_x) && all(isfinite, ret.ray_u) && all(isfinite, ret.ray_v) || continue
                        val_at_lp = Float64(ret.θ) +
                                    sum(ret.ray_x .* (x_lp .- x_s)) +
                                    sum(ret.ray_u .* (u_lp .- u_s)) +
                                    sum(ret.ray_v .* (v_lp .- v_s))
                        if val_at_lp - theta_vals[1] > cut_tol
                            cut_expr = get_reduced_cost_optimality_cut_expression(
                                scuc_masterproblem, ret, iter_s; scenario_id = s)
                            @constraint(scuc_masterproblem, scuc_masterproblem[:θ] >= cut_expr)
                            iter_cuts += 1
                        end
                    end
                end
                iter_cuts > 0 && break
            end
            cuts_added += iter_cuts

            ref_ub = min(best_lp_ub, ev_ub)
            lp_gap = if isfinite(ref_ub) && isfinite(best_lp_lb)
                abs(ref_ub - best_lp_lb) / (abs(ref_ub) + numerical_tolerance)
            else
                Inf
            end
            (iter_cuts == 0 || lp_gap <= gap_tolerance) && break
        end
    finally
        undo_relax()
    end

    # Seed MILP start values from the exact feasible EV incumbent if available,
    # otherwise from the rounded LP-relaxation iterate.
    ws_applied = false
    if warm_start_enabled
        if ev_incumbent !== nothing
            _set_master_warm_start!(scuc_masterproblem, ev_incumbent.x, ev_incumbent.u, ev_incumbent.v)
            ws_applied = true
        elseif last_x !== nothing
            _set_master_warm_start!(
                scuc_masterproblem, last_x, last_u, last_v; storage_binary_values = last_storage)
            ws_applied = true
        end
    end

    elapsed = time() - t0
    @printf("Benders presolve: EV=%s (LB=%.6g, UB=%.6g), LP=%d iters, %d cuts (%d Jensen), LP_LB=%.6g, warm_start=%s (%.3fs)\n",
        string(ev_incumbent !== nothing),
        ev_lb,
        isfinite(ev_ub) ? ev_ub : NaN,
        lp_iters, cuts_added, jensen_cuts_added,
        isfinite(best_lp_lb) ? best_lp_lb : NaN,
        string(ws_applied),
        elapsed)
    return (
        ev_ub,
        ev_incumbent,
        (
            enabled = true,
            warm_start_enabled = ws_applied,
            ev_presolve = ev_incumbent !== nothing,
            iterations = lp_iters,
            cuts_added = cuts_added,
            jensen_cuts_added = jensen_cuts_added,
            ev_lower_bound = ev_lb,
            ev_upper_bound = ev_ub,
            lp_lower_bound = best_lp_lb,
            lp_upper_bound = best_lp_ub,
            elapsed_seconds = elapsed
        )
    )
end

process_memory_mb() = Sys.maxrss() / 1024.0^2

function add_storage_logic_based_dominance_cuts!(
        model::Model,
        ret_dic::OrderedDict{Int64, Any},
        x_value,
        u_value,
        v_value;
        binary_tolerance::Float64 = parse(Float64, get(ENV, "BENDERS_LOGIC_BINARY_TOL", "0.5")),
        power_tolerance::Float64 = parse(Float64, get(ENV, "BENDERS_LOGIC_POWER_TOL", "1e-7"))
)
    # These cuts remove storage mode patterns that were active in binaries but did
    # not materially dispatch energy. They are heuristic dominance cuts, not
    # valid inequalities: when the storage model has transition binaries (α/β)
    # and cycle limits, an "idle" charge/discharge mode can be required to avoid
    # an extra transition. Keep them opt-in and bounded per iteration.
    if get(ENV, "BENDERS_ENABLE_STORAGE_LOGIC_CUTS", "0") == "0" || !has_master_storage_binary_variables(model)
        return ConstraintRef[]
    end
    max_cuts = parse(Int64, get(ENV, "BENDERS_MAX_STORAGE_LOGIC_CUTS_PER_ITERATION", "5"))
    max_cuts <= 0 && return ConstraintRef[]

    cut_refs = ConstraintRef[]
    for (s, ret) in ret_dic
        length(cut_refs) >= max_cuts && break
        if ret.is_feasible == true && has_storage_link_values(ret) && haskey(ret, :storage_dispatch)
            unused_charge = find_unused_active_storage_modes(
                ret.storage_values.charge, ret.storage_dispatch.charge_power, binary_tolerance, power_tolerance)
            unused_discharge = find_unused_active_storage_modes(
                ret.storage_values.discharge,
                ret.storage_dispatch.discharge_power,
                binary_tolerance,
                power_tolerance
            )
            if !isempty(unused_charge) || !isempty(unused_discharge)
                push!(
                    cut_refs,
                    add_storage_mode_dominance_cut!(
                        model,
                        s,
                        ret,
                        x_value,
                        u_value,
                        v_value,
                        unused_charge,
                        unused_discharge;
                        tolerance = binary_tolerance
                    )
                )
            end
        end
    end
    if get(ENV, "BENDERS_VERBOSE_CUTS", "0") == "1" && !isempty(cut_refs)
        println("Added storage logic-based dominance cuts: ", length(cut_refs))
    end
    return cut_refs
end

function find_unused_active_storage_modes(status_values, dispatch_values, binary_tolerance::Float64, power_tolerance::Float64)
    unused = CartesianIndex{2}[]
    for idx in CartesianIndices(status_values)
        if status_values[idx] >= binary_tolerance && abs(dispatch_values[idx]) <= power_tolerance
            push!(unused, idx)
        end
    end
    return unused
end

function add_storage_mode_dominance_cut!(
        model::Model,
        scenario_id::Int64,
        ret,
        x_value,
        u_value,
        v_value,
        unused_charge,
        unused_discharge;
        tolerance::Float64 = 0.5
)
    x = model[:x]
    u = model[:u]
    v = model[:v]
    charge = get_master_storage_variable_slice(model, :κ⁺, scenario_id, size(ret.storage_values.charge, 1))
    discharge = get_master_storage_variable_slice(model, :κ⁻, scenario_id, size(ret.storage_values.discharge, 1))
    start = get_master_storage_variable_slice(model, :α, scenario_id, size(ret.storage_values.start, 1))
    stop = get_master_storage_variable_slice(model, :β, scenario_id, size(ret.storage_values.stop, 1))

    mismatch_expr = sum((x_value[i] >= tolerance) ? (1 - x[i]) : x[i] for i in eachindex(x)) +
                    sum((u_value[i] >= tolerance) ? (1 - u[i]) : u[i] for i in eachindex(u)) +
                    sum((v_value[i] >= tolerance) ? (1 - v[i]) : v[i] for i in eachindex(v))
    mismatch_expr += storage_mismatch_expression(charge, ret.storage_values.charge, Set(unused_charge), tolerance)
    mismatch_expr += storage_mismatch_expression(discharge, ret.storage_values.discharge, Set(unused_discharge), tolerance)
    mismatch_expr += storage_mismatch_expression(start, ret.storage_values.start, Set{CartesianIndex{2}}(), tolerance)
    mismatch_expr += storage_mismatch_expression(stop, ret.storage_values.stop, Set{CartesianIndex{2}}(), tolerance)

    prune_expr = sum((1 - charge[idx] for idx in unused_charge); init = AffExpr(0.0)) +
                 sum((1 - discharge[idx] for idx in unused_discharge); init = AffExpr(0.0))
    return @constraint(model, mismatch_expr + prune_expr >= 1)
end

function storage_mismatch_expression(vars, values, excluded_indices::Set{CartesianIndex{2}}, tolerance::Float64)
    vars === nothing && return AffExpr(0.0)
    return sum(if (idx in excluded_indices)
                   0.0
               else
                   ((values[idx] >= tolerance) ? (1 - vars[idx]) : vars[idx])
               end for idx in CartesianIndices(values))
end

function collect_scenario_cut_candidates(
        model::Model,
        ret_dic::OrderedDict{Int64, Any},
        theta_values,
        NG::Int64,
        NT::Int64,
        NW::Int64,
        ND::Int64,
        NL::Int64;
        tolerance::Float64 = parse(Float64, get(ENV, "BENDERS_CUT_VIOLATION_TOL", "1e-5")),
        incumbent = nothing
)
    candidate_cuts = Tuple{Float64, Int64, AffExpr}[]
    cut_mode = get(ENV, "BENDERS_OPTIMALITY_CUT_MODE", "dual_safe")
    for s in keys(ret_dic)
        ret = ret_dic[s]
        if ret.is_feasible == true
            cut_expr = if cut_mode == "dual"
                get_reduced_cost_optimality_cut_expression(model, ret, nothing; scenario_id = s)
            elseif cut_mode == "integer"
                get_binary_integer_optimality_cut_expression(model, ret, nothing; scenario_id = s)
            elseif cut_mode == "coefficient"
                if isempty(ret.dual_coeffs)
                    get_binary_integer_optimality_cut_expression(model, ret, nothing; scenario_id = s)
                else
                    _, expr = get_benders_cumulative_multicuts_expression(model, ret.dual_coeffs, NG, NT, NW, ND, NL)
                    expr
                end
            elseif cut_mode == "dual_safe"
                dual_cut_at_incumbent = if incumbent === nothing
                    -Inf
                else
                    evaluate_reduced_cost_optimality_cut(ret, incumbent)
                end
                if incumbent !== nothing && dual_cut_at_incumbent > incumbent.θ[s] + tolerance
                    get_binary_integer_optimality_cut_expression(model, ret, nothing; scenario_id = s)
                else
                    get_reduced_cost_optimality_cut_expression(model, ret, nothing; scenario_id = s)
                end
            else
                error("Unsupported BENDERS_OPTIMALITY_CUT_MODE=$(cut_mode). Use 'integer', 'dual', 'dual_safe', or 'coefficient'.")
            end
            violation = Float64(value(cut_expr) - theta_values[s])
            if violation > tolerance
                push!(candidate_cuts, (violation, s, cut_expr))
            end
        end
    end

    sort!(candidate_cuts; by = cut -> cut[1], rev = true)
    max_cuts = max(0, parse(Int64, get(ENV, "BENDERS_MAX_SCENARIO_CUTS_PER_ITERATION", string(length(candidate_cuts)))))
    if max_cuts < length(candidate_cuts)
        resize!(candidate_cuts, max_cuts)
    end
    return candidate_cuts
end

function should_build_cut_candidates_in_parallel(candidate_count::Int64)
    return candidate_count > 1 && Threads.nthreads() > 1 && get(ENV, "BENDERS_PARALLEL_CUT_CANDIDATES", "1") != "0"
end

function add_selected_scenario_optimality_cuts!(model::Model, selected_candidates)
    added = 0
    added_cut_refs = ConstraintRef[]
    for (_, s, cut_expr) in selected_candidates
        cut_ref = @constraint(model, model[:θ][s] >= cut_expr)
        push!(added_cut_refs, cut_ref)
        added += 1
    end
    if get(ENV, "BENDERS_VERBOSE_CUTS", "0") == "1"
        println("Added scenario optimality cuts: ", added)
    end
    return added, added_cut_refs
end

function rollback_cut_batch!(model::Model, cut_refs::Vector{ConstraintRef})
    for cut_ref in cut_refs
        if is_valid(model, cut_ref)
            delete(model, cut_ref)
        end
    end
    return nothing
end

function add_conservative_integer_optimality_cuts!(model::Model, ret_dic::OrderedDict{Int64, Any}, iter_value)
    added = 0
    for (s, ret) in ret_dic
        if ret.is_feasible == true
            cut_expr = get_binary_integer_optimality_cut_expression(model, ret, iter_value; scenario_id = s)
            @constraint(model, model[:θ][s] >= cut_expr)
            added += 1
        end
    end
    return added
end

function add_violated_scenario_optimality_cuts!(
        model::Model,
        candidate_cuts;
        tolerance::Float64 = parse(Float64, get(ENV, "BENDERS_CUT_VIOLATION_TOL", "1e-5"))
)
    if isempty(candidate_cuts)
        return 0
    end
    sort!(candidate_cuts; by = cut -> cut[1], rev = true)
    max_cuts = parse(Int64, get(ENV, "BENDERS_MAX_SCENARIO_CUTS_PER_ITERATION", string(length(candidate_cuts))))
    added = 0
    for (violation, s, cut_expr) in candidate_cuts
        if violation <= tolerance || added >= max_cuts
            break
        end
        @constraint(model, model[:θ][s] >= cut_expr)
        added += 1
    end
    return added
end

function add_jensen_cut_if_violated!(
        model::Model,
        jensen_subproblem_struct,
        iter_value,
        NG::Int64,
        NT::Int64;
        tolerance::Float64 = parse(Float64, get(ENV, "BENDERS_JENSEN_CUT_TOL", "1e-5"))
)
    if jensen_subproblem_struct === nothing
        return nothing
    end
    if has_master_storage_binary_variables(model)
        @debug "Skipping Jensen cut because storage binary decisions are carried by the master."
        return nothing
    end
    x⁽⁰⁾, u⁽⁰⁾, v⁽⁰⁾ = iter_value
    ret = solve_subproblem_with_feasibility_cut(jensen_subproblem_struct, x⁽⁰⁾, u⁽⁰⁾, v⁽⁰⁾, NG, NT)
    if ret.is_feasible != true
        return nothing
    end
    jensen_cut = get_reduced_cost_optimality_cut_expression(model, ret, iter_value)
    theta_sum = sum(value.(model[:θ]))
    cut_value = value(jensen_cut)
    if cut_value - theta_sum > tolerance
        return @constraint(model, sum(model[:θ]) >= jensen_cut)
    end
    return nothing
end

"""
    add_jensen_cuts_if_violated!(model, jensen_groups, iter_value, NG, NT; tolerance = ...) -> Vector{ConstraintRef}

Solve all Jensen-inequality scenario-group subproblems (global mean + local quantile groups
covering every scenario) in parallel when multi-threaded, and add violated cuts:
`sum(θ[s] for s in group.scenarios) >= Q(x, E[ξ | group]) + π'(x - x̂)`.
"""
function add_jensen_cuts_if_violated!(
        model::Model,
        jensen_groups,
        iter_value,
        NG::Int64,
        NT::Int64;
        tolerance::Float64 = parse(Float64, get(ENV, "BENDERS_JENSEN_CUT_TOL", "1e-5"))
)
    added_refs = ConstraintRef[]
    (jensen_groups === nothing || isempty(jensen_groups)) && return added_refs
    has_master_storage_binary_variables(model) && return added_refs

    x⁽⁰⁾, u⁽⁰⁾, v⁽⁰⁾ = iter_value
    theta_vals = value.(model[:θ])
    n_groups = length(jensen_groups)
    rets = Vector{Any}(undef, n_groups)

    if should_solve_subproblems_in_parallel(Int64(n_groups))
        parent_opts = isdefined(@__MODULE__, :current_solver_options) ? current_solver_options() : nothing
        parent_opt = isdefined(@__MODULE__, :default_uc_optimizer) ? default_uc_optimizer() : nothing
        Threads.@threads :dynamic for idx in 1:n_groups
            sub = jensen_groups[idx].subproblem
            run_jensen = () -> solve_subproblem_with_feasibility_cut(sub, x⁽⁰⁾, u⁽⁰⁾, v⁽⁰⁾, NG, NT)
            rets[idx] = if isdefined(@__MODULE__, :with_solver_options) && isdefined(@__MODULE__, :with_uc_optimizer)
                with_solver_options(parent_opts) do
                    with_uc_optimizer(run_jensen, parent_opt)
                end
            else
                run_jensen()
            end
        end
    else
        for idx in 1:n_groups
            rets[idx] = solve_subproblem_with_feasibility_cut(jensen_groups[idx].subproblem, x⁽⁰⁾, u⁽⁰⁾, v⁽⁰⁾, NG, NT)
        end
    end

    for idx in 1:n_groups
        ret = rets[idx]
        ret.is_feasible == true || continue
        scenarios = jensen_groups[idx].scenarios
        group_theta_val = sum(theta_vals[s] for s in scenarios)
        # At the current master iterate (x⁽⁰⁾, u⁽⁰⁾, v⁽⁰⁾), all linear terms vanish so cut_value == ret.θ.
        if ret.θ - group_theta_val > tolerance
            jensen_cut = get_reduced_cost_optimality_cut_expression(model, ret, iter_value)
            ref = @constraint(model, sum(model[:θ][s] for s in scenarios) >= jensen_cut)
            push!(added_refs, ref)
        end
    end
    return added_refs
end

"""
    add_frequency_monotone_logic_cuts!(model, x_val, units, config_param, seen_covers; winds = nothing) -> Vector{ConstraintRef}

Dynamically check candidate commitment `x_val[:, t]` against RoCoF / QSS frequency margins.
Because frequency security is monotone in `x[:, t]` and time-invariant across `t = 1..NT`,
any frequency-infeasible commitment pattern `x_val[:, t₀]` generates a time-lifted monotone
cover logic cut `sum(x[i, t] for i where x_val[i, t₀] == 0) >= 1` for all `t = 1..NT`.
"""
function add_frequency_monotone_logic_cuts!(
        model::Model,
        x_val,
        units,
        config_param,
        seen_covers::Set{BitVector};
        winds = nothing
)
    added_refs = ConstraintRef[]
    if units === nothing ||
       config_param.consider_frequency_control == 0 ||
       !haskey(JuMP.object_dictionary(model), :x) ||
       !uc_env_bool("BENDERS_ENABLE_FREQUENCY_LOGIC_CUTS", true)
        return added_refs
    end
    x = model[:x]
    NG, NT = size(x_val)
    f0_hz = frequency_env_float("FREQUENCY_BASE_HZ", 50.0)
    rocof_limit = frequency_env_float("FREQUENCY_ROCOF_LIMIT_HZ_PER_S", 5.0)
    qss_limit = frequency_env_float("FREQUENCY_QSS_LIMIT_HZ", 5.0)
    # Use the same contingency convention as the master and subproblem frequency
    # constraints. `define_contingency_size` is the base contingency passed to
    # `add_frequency_constraints!`; feeding `maximum(units.p_max)` directly here
    # would generate logic cuts for a 100% contingency and can cut off the true
    # optimum whenever the model uses the default 30% contingency.
    base_contingency = if isdefined(@__MODULE__, :define_contingency_size)
        define_contingency_size(units, NG)
    else
        maximum(units.p_max)
    end
    contingency = if isdefined(@__MODULE__, :frequency_contingency_size)
        frequency_contingency_size(units, base_contingency)
    else
        base_contingency
    end
    wind_support = wind_frequency_capacity_support(winds)
    damping_pu = qss_limit / max(f0_hz, eps(Float64))
    rocof_req = max(0.0, contingency * f0_hz / max(rocof_limit, eps(Float64)) - wind_support.inertia)

    for t0 in 1:NT
        inertia_t = sum(
            2.0 * safe_frequency_coeff(units.Hg, i) * safe_frequency_coeff(units.p_max, i) *
            (x_val[i, t0] >= 0.5 ? 1.0 : 0.0) for i in 1:NG
        )
        qss_t = sum(
            (max(0.0, safe_frequency_coeff(units.p_max, i) - safe_frequency_coeff(units.p_min, i)) +
             safe_frequency_coeff(units.Dg, i) * safe_frequency_coeff(units.p_max, i) * damping_pu) *
            (x_val[i, t0] >= 0.5 ? 1.0 : 0.0) for i in 1:NG
        )
        if inertia_t + 1.0e-7 < rocof_req || qss_t + 1.0e-7 < contingency
            off_mask = BitVector(x_val[i, t0] < 0.5 for i in 1:NG)
            if any(off_mask) && !(off_mask in seen_covers)
                push!(seen_covers, off_mask)
                off_idxs = findall(off_mask)
                for t in 1:NT
                    push!(added_refs, @constraint(model, sum(x[i, t] for i in off_idxs) >= 1))
                end
            end
        end
    end
    return added_refs
end

function get_reduced_cost_optimality_cut_expression(model::Model, ret, iter_value; scenario_id::Int64 = 1)
    if iter_value === nothing
        x⁽⁰⁾ = value.(model[:x])
        u⁽⁰⁾ = value.(model[:u])
        v⁽⁰⁾ = value.(model[:v])
    else
        x⁽⁰⁾, u⁽⁰⁾, v⁽⁰⁾ = iter_value
    end
    cut_expr = @expression(model,
        ret.θ + sum(ret.ray_x .* (model[:x] - x⁽⁰⁾)) + sum(ret.ray_u .* (model[:u] - u⁽⁰⁾)) +
        sum(ret.ray_v .* (model[:v] - v⁽⁰⁾)))
    cut_expr = add_storage_reduced_cost_terms!(cut_expr, model, ret, scenario_id)
    return cut_expr
end

function get_binary_integer_optimality_cut_expression(
        model::Model, ret, iter_value; scenario_id::Int64 = 1, tolerance::Float64 = 0.5)
    if iter_value === nothing
        x⁽⁰⁾ = value.(model[:x])
        u⁽⁰⁾ = value.(model[:u])
        v⁽⁰⁾ = value.(model[:v])
    else
        x⁽⁰⁾, u⁽⁰⁾, v⁽⁰⁾ = iter_value
    end

    x = model[:x]
    u = model[:u]
    v = model[:v]
    matches_current_solution = sum((x⁽⁰⁾[i] >= tolerance) ? x[i] : (1 - x[i]) for i in eachindex(x)) +
                               sum((u⁽⁰⁾[i] >= tolerance) ? u[i] : (1 - u[i]) for i in eachindex(u)) +
                               sum((v⁽⁰⁾[i] >= tolerance) ? v[i] : (1 - v[i]) for i in eachindex(v))
    binary_count = length(x) + length(u) + length(v)
    storage_matches, storage_binary_count = get_storage_binary_match_expression(model, ret, scenario_id, tolerance)
    matches_current_solution += storage_matches
    binary_count += storage_binary_count
    return @expression(model, ret.θ * (matches_current_solution - binary_count + 1))
end

function evaluate_reduced_cost_optimality_cut(ret, incumbent)
    cut_value = ret.θ +
                sum(ret.ray_x .* (incumbent.x .- ret.x⁽⁰⁾)) +
                sum(ret.ray_u .* (incumbent.u .- ret.u⁽⁰⁾)) +
                sum(ret.ray_v .* (incumbent.v .- ret.v⁽⁰⁾))
    if incumbent.storage !== nothing && has_storage_link_values(ret)
        incumbent_storage = select_storage_binary_values_for_subproblem(incumbent.storage, ret.scenario_id, ret.storage_values)
        cut_value += sum(ret.storage_rays.charge .* (incumbent_storage.charge .- ret.storage_values.charge))
        cut_value += sum(ret.storage_rays.discharge .* (incumbent_storage.discharge .- ret.storage_values.discharge))
        cut_value += sum(ret.storage_rays.start .* (incumbent_storage.start .- ret.storage_values.start))
        cut_value += sum(ret.storage_rays.stop .* (incumbent_storage.stop .- ret.storage_values.stop))
    end
    return cut_value
end

function add_no_good_cut!(
        model::Model, x_value, u_value, v_value; tolerance::Float64 = 0.5, storage_binary_values = nothing)
    x = model[:x]
    u = model[:u]
    v = model[:v]
    expr = sum((x_value[i] >= tolerance) ? (1 - x[i]) : x[i] for i in eachindex(x)) +
           sum((u_value[i] >= tolerance) ? (1 - u[i]) : u[i] for i in eachindex(u)) +
           sum((v_value[i] >= tolerance) ? (1 - v[i]) : v[i] for i in eachindex(v))
    if storage_binary_values !== nothing && has_master_storage_binary_variables(model)
        empty_excl = Set{CartesianIndex{2}}()
        expr += storage_mismatch_expression(model[:κ⁺], storage_binary_values.charge, empty_excl, tolerance)
        expr += storage_mismatch_expression(model[:κ⁻], storage_binary_values.discharge, empty_excl, tolerance)
        expr += storage_mismatch_expression(model[:α], storage_binary_values.start, empty_excl, tolerance)
        expr += storage_mismatch_expression(model[:β], storage_binary_values.stop, empty_excl, tolerance)
    end
    return @constraint(model, expr >= 1)
end

function has_master_storage_binary_variables(model::Model)
    object_dict = JuMP.object_dictionary(model)
    return haskey(object_dict, :κ⁺) && haskey(object_dict, :κ⁻) && haskey(object_dict, :α) && haskey(object_dict, :β) &&
           !isempty(model[:κ⁺])
end

function get_master_storage_binary_values(model::Model)
    if !has_master_storage_binary_variables(model)
        return nothing
    end
    return (charge = value.(model[:κ⁺]), discharge = value.(model[:κ⁻]),
        start = value.(model[:α]), stop = value.(model[:β]))
end

function has_storage_link_values(storage_values::NamedTuple)
    if haskey(storage_values, :storage_values)
        return storage_values.storage_values !== nothing && has_storage_link_values(storage_values.storage_values)
    elseif haskey(storage_values, :charge)
        return !isempty(storage_values.charge)
    end
    return false
end

function has_storage_link_values(storage_values)
    return storage_values !== nothing
end

function select_storage_binary_values_for_subproblem(storage_values, scenario_id::Int64, subproblem_storage_values)
    storage_values === nothing && return nothing
    rows = size(subproblem_storage_values.charge, 1)
    return slice_storage_binary_values(storage_values, scenario_id, rows)
end

function select_storage_binary_values_for_subproblem(storage_values, scenario_id::Int64, subproblem_model::Model)
    storage_values === nothing && return nothing
    object_dict = JuMP.object_dictionary(subproblem_model)
    if !haskey(object_dict, :κ⁺) || isempty(subproblem_model[:κ⁺])
        return nothing
    end
    rows = size(subproblem_model[:κ⁺], 1)
    return slice_storage_binary_values(storage_values, scenario_id, rows)
end

function slice_storage_binary_values(storage_values, scenario_id::Int64, rows::Int64)
    rows == 0 && return empty_storage_link_values()
    start_idx = size(storage_values.charge, 1) == rows ? 1 : (scenario_id - 1) * rows + 1
    stop_idx = start_idx + rows - 1
    return (
        charge = storage_values.charge[start_idx:stop_idx, :],
        discharge = storage_values.discharge[start_idx:stop_idx, :],
        start = storage_values.start[start_idx:stop_idx, :],
        stop = storage_values.stop[start_idx:stop_idx, :]
    )
end

function empty_storage_link_values()
    return (charge = zeros(0, 0), discharge = zeros(0, 0), start = zeros(0, 0), stop = zeros(0, 0))
end

function get_storage_dispatch_values(model::Model)
    object_dict = JuMP.object_dictionary(model)
    if !haskey(object_dict, :pc⁺) || !haskey(object_dict, :pc⁻) || isempty(model[:pc⁺])
        return (charge_power = zeros(0, 0), discharge_power = zeros(0, 0))
    end
    return (charge_power = value.(model[:pc⁺]), discharge_power = value.(model[:pc⁻]))
end

function get_master_storage_variable_slice(model::Model, symbol::Symbol, scenario_id::Int64, rows::Int64)
    rows == 0 && return nothing
    object_dict = JuMP.object_dictionary(model)
    if !haskey(object_dict, symbol) || isempty(model[symbol])
        return nothing
    end
    vars = model[symbol]
    start_idx = size(vars, 1) == rows ? 1 : (scenario_id - 1) * rows + 1
    stop_idx = start_idx + rows - 1
    return vars[start_idx:stop_idx, :]
end

function add_storage_reduced_cost_terms!(cut_expr, model::Model, ret, scenario_id::Int64)
    has_storage_link_values(ret) || return cut_expr
    charge = get_master_storage_variable_slice(model, :κ⁺, scenario_id, size(ret.storage_values.charge, 1))
    discharge = get_master_storage_variable_slice(model, :κ⁻, scenario_id, size(ret.storage_values.discharge, 1))
    start = get_master_storage_variable_slice(model, :α, scenario_id, size(ret.storage_values.start, 1))
    stop = get_master_storage_variable_slice(model, :β, scenario_id, size(ret.storage_values.stop, 1))
    charge === nothing && return cut_expr
    cut_expr += sum(ret.storage_rays.charge .* (charge .- ret.storage_values.charge))
    cut_expr += sum(ret.storage_rays.discharge .* (discharge .- ret.storage_values.discharge))
    cut_expr += sum(ret.storage_rays.start .* (start .- ret.storage_values.start))
    cut_expr += sum(ret.storage_rays.stop .* (stop .- ret.storage_values.stop))
    return cut_expr
end

function get_storage_binary_match_expression(model::Model, ret, scenario_id::Int64, tolerance::Float64)
    has_storage_link_values(ret) || return (AffExpr(0.0), 0)
    charge = get_master_storage_variable_slice(model, :κ⁺, scenario_id, size(ret.storage_values.charge, 1))
    discharge = get_master_storage_variable_slice(model, :κ⁻, scenario_id, size(ret.storage_values.discharge, 1))
    start = get_master_storage_variable_slice(model, :α, scenario_id, size(ret.storage_values.start, 1))
    stop = get_master_storage_variable_slice(model, :β, scenario_id, size(ret.storage_values.stop, 1))
    charge === nothing && return (AffExpr(0.0), 0)
    matches = sum((ret.storage_values.charge[i] >= tolerance) ? charge[i] : (1 - charge[i])
              for i in eachindex(charge)) +
              sum(if (ret.storage_values.discharge[i] >= tolerance)
                      discharge[i]
                  else
                      (1 - discharge[i])
                  end for i in eachindex(discharge)) +
              sum((ret.storage_values.start[i] >= tolerance) ? start[i] : (1 - start[i]) for i in eachindex(start)) +
              sum((ret.storage_values.stop[i] >= tolerance) ? stop[i] : (1 - stop[i]) for i in eachindex(stop))
    return matches, length(charge) + length(discharge) + length(start) + length(stop)
end

function add_violated_feasibility_cut!(model::Model, cut_expr, cut_value; tolerance::Float64 = 1e-7)
    if cut_value < -tolerance
        return @constraint(model, cut_expr >= 0)
    elseif cut_value > tolerance
        return @constraint(model, cut_expr <= 0)
    else
        @debug "Skipping nearly inactive feasibility cut" cut_value
        return nothing
    end
end

"""
`get_upper_lower_bounds(...)`

Calculates and updates the global upper and lower bounds for the Benders decomposition across all scenarios.

# Returns
- `best_upper_bound`, `best_lower_bound`: Updated global best bounds.
- `current_upper_bound`: The upper bound for the current iteration (missing if any subproblem is infeasible).
- `flag`: A boolean indicating if all subproblems are jointly feasible.
"""

function get_upper_lower_bounds(
        scuc_masterproblem::Model, ret_dic::OrderedDict{Int64, Any}, best_upper_bound, best_lower_bound, lower_bound)
    # flag = all(s -> s.is_feasible, ret_dic)
    flag = all(ret.is_feasible for ret in values(ret_dic))
    # The master objective bound is a valid global lower bound regardless of
    # whether recourse turned out to be feasible.
    best_lower_bound = max(best_lower_bound, lower_bound)

    if flag == true
        expected_θ = sum(ret.θ for ret in values(ret_dic))
        theta_value = scuc_masterproblem[:θ]
        recourse_estimate = theta_value isa AbstractArray ? sum(value.(theta_value)) : value(theta_value)
        current_upper_bound = objective_value(scuc_masterproblem) - recourse_estimate + expected_θ
        best_upper_bound = min(best_upper_bound, current_upper_bound)
    else
        current_upper_bound = missing
    end

    return best_upper_bound, best_lower_bound, current_upper_bound, flag
end

"""
`check_Bender_convergence(...)`

Evaluates the relative gap between the best upper and lower bounds to determine if the algorithm has converged.
Returns 1 if convergence criteria are successfully met.
"""

function check_Bender_convergence(best_upper_bound, best_lower_bound, current_upper_bound,
        iteration, ABSOLUTE_OPTIMIZATION_GAP, NUMERICAL_TOLERANCE)
    flag = 0
    # Calculate gap with best bounds
    gap = abs(best_upper_bound - best_lower_bound) / (abs(best_upper_bound) + NUMERICAL_TOLERANCE)

    # Print iteration results
    print_iteration([iteration, best_lower_bound, best_upper_bound, gap])

    # Check convergence
    if gap < ABSOLUTE_OPTIMIZATION_GAP || abs(best_upper_bound - best_lower_bound) < NUMERICAL_TOLERANCE
        println("\n")
        println("====================================================")
        println("Convergence achieved - Optimal solution found")
        println("FINAL UPPER BOUND: ", best_upper_bound)
        println("FINAL LOWER BOUND: ", best_lower_bound)
        println("FINAL GAP:         ", gap)
        println("====================================================")
        flag = 1
    end
    return flag
end

"""Canonical BlueStyle alias for `check_Bender_convergence` (标准命名入口: 检查 Benders 收敛判据)."""
const check_benders_convergence = check_Bender_convergence

"""
`batch_solve_subproblem_with_feasibility_cut(...)`

Solves a batch of scenario subproblems iteratively with fixed first-stage variables.
Returns a dictionary containing feasibility status, objective values, and duals for each scenario.
"""
function batch_solve_subproblem_with_feasibility_cut(
        batch_scuc_subproblem_dic::OrderedDict,
        x,
        u,
        v,
        NG::Int64,
        NT::Int64,
        NS::Int64 = 1;
        storage_binary_values = nothing
)
    ret_dic = OrderedDict{Int64, Any}()
    if should_solve_subproblems_in_parallel(NS)
        # Pre-extract scenario models into a concrete vector so worker threads never
        # touch the OrderedDict hash table concurrently, and use :dynamic scheduling
        # to load-balance heterogeneous LP solve times.
        submodels = SCUC_Model[batch_scuc_subproblem_dic[s] for s in 1:NS]
        ret_vec = Vector{Any}(undef, NS)
        parent_opts = isdefined(@__MODULE__, :current_solver_options) ? current_solver_options() : nothing
        parent_opt = isdefined(@__MODULE__, :default_uc_optimizer) ? default_uc_optimizer() : nothing
        Threads.@threads :dynamic for s in 1:NS
            submodel = submodels[s]
            scenario_storage_values = select_storage_binary_values_for_subproblem(storage_binary_values, s, submodel.model)
            run_sub = () -> solve_subproblem_with_feasibility_cut(
                submodel,
                x,
                u,
                v,
                NG,
                NT;
                scenario_id = s,
                storage_binary_values = scenario_storage_values
            )
            ret_vec[s] = if isdefined(@__MODULE__, :with_solver_options) && isdefined(@__MODULE__, :with_uc_optimizer)
                with_solver_options(parent_opts) do
                    with_uc_optimizer(run_sub, parent_opt)
                end
            else
                run_sub()
            end
        end
        for s in 1:NS
            ret_dic[s] = ret_vec[s]
        end
    else
        for s in 1:NS
            scenario_storage_values = select_storage_binary_values_for_subproblem(
                storage_binary_values, s, batch_scuc_subproblem_dic[s].model)
            ret = solve_subproblem_with_feasibility_cut(
                batch_scuc_subproblem_dic[s]::SCUC_Model,
                x,
                u,
                v,
                NG,
                NT;
                scenario_id = s,
                storage_binary_values = scenario_storage_values
            )
            ret_dic[s] = ret
        end
    end
    return ret_dic
end

function should_solve_subproblems_in_parallel(NS::Int64)
    return NS > 1 && Threads.nthreads() > 1 && get(ENV, "BENDERS_PARALLEL_SUBPROBLEMS", "1") != "0"
end

function should_collect_dual_coefficients()
    return get(ENV, "BENDERS_COLLECT_DUAL_COEFFS", "0") == "1"
end

function should_collect_dual_details()
    return get(ENV, "BENDERS_COLLECT_DUAL_DETAILS", "0") == "1"
end

function maybe_get_dual_coefficients(scuc_subproblem_dic::SCUC_Model, opti_termination_status::Bool, NT::Int64, NG::Int64)
    if !should_collect_dual_coefficients()
        return Dict{Symbol, dual_subprob_expr_coefficient}()
    end
    constraints = scuc_subproblem_dic.reformated_constraints
    res_smaller_than = get_dual_constrs_coefficient(
        scuc_subproblem_dic, constraints._smaller_than, opti_termination_status, NT, NG)
    res_equal_to = get_dual_constrs_coefficient(
        scuc_subproblem_dic, constraints._equal_to, opti_termination_status, NT, NG)
    res_greater_than = get_dual_constrs_coefficient(
        scuc_subproblem_dic, constraints._greater_than, opti_termination_status, NT, NG)
    return merge(res_equal_to, res_smaller_than, res_greater_than)
end

function maybe_get_dual_detail_dictionaries(scuc_subproblem_dic::SCUC_Model, opti_termination_status::Bool)
    if !should_collect_dual_details()
        return (smaller = Dict{Symbol, Any}(), greater = Dict{Symbol, Any}(), equal = Dict{Symbol, Any}())
    end
    dual_getter = dual
    return (
        smaller = Dict(k => dual_getter.(v) for (k, v) in scuc_subproblem_dic.reformated_constraints._smaller_than),
        greater = Dict(k => dual_getter.(v) for (k, v) in scuc_subproblem_dic.reformated_constraints._greater_than),
        equal = Dict(k => dual_getter.(v) for (k, v) in scuc_subproblem_dic.reformated_constraints._equal_to)
    )
end

"""
`solve_subproblem_with_feasibility_cut(...)`

Fixes the first-stage variables for a single scenario subproblem, evaluates it, and extracts the corresponding dual variables (or Farkas duals if infeasible) to form Benders cuts.
"""

function solve_subproblem_with_feasibility_cut(
        scuc_subproblem_dic::SCUC_Model,
        x,
        u,
        v,
        NG::Int64,
        NT::Int64;
        scenario_id::Int64 = 1,
        storage_binary_values = nothing
)
    scuc_subproblem = scuc_subproblem_dic.model

    # Link first-stage variables explicitly so the duals of these equalities form
    # stable Benders subgradients. Reduced costs of fixed variable bounds are
    # solver-dependent when both bounds are active.
    link_x, link_u, link_v, storage_links = ensure_benders_linking_constraints!(scuc_subproblem)
    set_normalized_rhs.(link_x, x)
    set_normalized_rhs.(link_u, u)
    set_normalized_rhs.(link_v, v)
    storage_values = normalize_storage_link_values(storage_binary_values, storage_links)
    if storage_links !== nothing
        set_normalized_rhs.(storage_links.charge, storage_values.charge)
        set_normalized_rhs.(storage_links.discharge, storage_values.discharge)
        set_normalized_rhs.(storage_links.start, storage_values.start)
        set_normalized_rhs.(storage_links.stop, storage_values.stop)
    end
    # fix.(scuc_subproblem[:relaxed_su₀], su₀) # commented out
    # fix.(scuc_subproblem[:relaxed_sd₀], sd₀) # commented out

    set_optimizer_attribute_if_supported(scuc_subproblem, "InfUnbdInfo", 1)
    set_optimizer_attribute_if_supported(scuc_subproblem, "DualReductions", 0)
    opts = isdefined(@__MODULE__, :current_solver_options) ? current_solver_options() : nothing
    if opts !== nothing && opts.time_limit !== nothing && opts.time_limit > 0
        set_optimizer_attribute_if_supported(scuc_subproblem, "TimeLimit", opts.time_limit)
    end
    if opts !== nothing && opts.threads !== nothing && opts.threads > 0
        set_optimizer_attribute_if_supported(scuc_subproblem, "Threads", opts.threads)
    elseif Threads.nthreads() > 1
        subproblem_threads = parse(Int64, get(ENV, "BENDERS_SUBPROBLEM_SOLVER_THREADS", "1"))
        if subproblem_threads > 0
            set_optimizer_attribute_if_supported(scuc_subproblem, "Threads", subproblem_threads)
        end
    end
    # Optimize subproblem
    optimize!(scuc_subproblem)

    # Check if subproblem is solved and feasible
    opti_termination_status = is_solved_and_feasible(scuc_subproblem; dual = true)

    # constrs_smaller_than = scuc_subproblem_dic.reformated_constraints._smaller_than
    # res_smaller_than = get_dual_constrs_coefficient(
    # 	scuc_subproblem_dic, constrs_smaller_than, opti_termination_status)

    # constrs_equal_to = scuc_subproblem_dic.reformated_constraints._equal_to
    # res_equal_to = get_dual_constrs_coefficient(scuc_subproblem_dic, constrs_equal_to, opti_termination_status)

    # constrs_greater_than = scuc_subproblem_dic.reformated_constraints._greater_than
    # res_greater_than = get_dual_constrs_coefficient(
    # 	scuc_subproblem_dic, constrs_greater_than, opti_termination_status)

    final_dual_subproblem_coefficient_results = maybe_get_dual_coefficients(scuc_subproblem_dic, opti_termination_status, NT, NG)
    dual_details = maybe_get_dual_detail_dictionaries(scuc_subproblem_dic, opti_termination_status)

    if opti_termination_status == true
        # Return solution information with scaled duals for numerical stability

        return (
            is_feasible = true,
            θ = objective_value(scuc_subproblem),
            scenario_id = scenario_id,
            x⁽⁰⁾ = copy(x),
            u⁽⁰⁾ = copy(u),
            v⁽⁰⁾ = copy(v),
            ray_x = dual.(link_x),
            ray_u = dual.(link_u),
            ray_v = dual.(link_v),
            storage_values = storage_values,
            storage_rays = get_storage_link_duals(storage_links, true),
            storage_dispatch = get_storage_dispatch_values(scuc_subproblem),

            # NOTE - strong convex duality
            dual_coeffs = final_dual_subproblem_coefficient_results,

            # NOTE - additional dual info
            dual_smaller_than_constr_dic = dual_details.smaller,
            dual_greater_than_constr_dic = dual_details.greater,
            dual_equal_to_constr_dic = dual_details.equal
        )
    else
        # Get Farkas certificate (dual rays) for infeasibility
        # farkas_dual = MOI.get(scuc_subproblem, MOI.FarkasDual())

        # Extract Farkas certificate (dual rays) safely; never call shadow_price on EqualTo or value on infeasible models
        duals_available = has_duals(scuc_subproblem)
        return (
            is_feasible = false,
            dual_θ = duals_available ? dual_objective_value(scuc_subproblem) : 0.0,
            scenario_id = scenario_id,
            x⁽⁰⁾ = copy(x),
            u⁽⁰⁾ = copy(u),
            v⁽⁰⁾ = copy(v),
            ray_x = duals_available ? dual.(link_x) : zeros(size(link_x)),
            ray_u = duals_available ? dual.(link_u) : zeros(size(link_u)),
            ray_v = duals_available ? dual.(link_v) : zeros(size(link_v)),
            storage_values = storage_values,
            storage_rays = duals_available ? get_storage_link_duals(storage_links, false) : empty_storage_link_values(),
            storage_dispatch = (charge_power = zeros(0, 0), discharge_power = zeros(0, 0)),

            # NOTE - farkas_dual process
            dual_coeffs = final_dual_subproblem_coefficient_results,

            # NOTE - additional dual info
            dual_smaller_than_constr_dic = dual_details.smaller,
            dual_greater_than_constr_dic = dual_details.greater,
            dual_equal_to_constr_dic = dual_details.equal
        )
    end
end

function ensure_benders_linking_constraints!(model::Model)
    object_dict = JuMP.object_dictionary(model)
    if !haskey(object_dict, :benders_link_x)
        x = model[:x]
        u = model[:u]
        v = model[:v]
        @constraint(model, benders_link_x[g = axes(x, 1), t = axes(x, 2)], x[g, t] == 0.0)
        @constraint(model, benders_link_u[g = axes(u, 1), t = axes(u, 2)], u[g, t] == 0.0)
        @constraint(model, benders_link_v[g = axes(v, 1), t = axes(v, 2)], v[g, t] == 0.0)
    end
    if haskey(object_dict, :κ⁺) && !isempty(model[:κ⁺]) &&
       !haskey(JuMP.object_dictionary(model), :benders_link_kappa_charge)
        κ⁺ = model[:κ⁺]
        κ⁻ = model[:κ⁻]
        α = model[:α]
        β = model[:β]
        @constraint(model, benders_link_kappa_charge[i = axes(κ⁺, 1), t = axes(κ⁺, 2)], κ⁺[i, t] == 0.0)
        @constraint(model, benders_link_kappa_discharge[i = axes(κ⁻, 1), t = axes(κ⁻, 2)], κ⁻[i, t] == 0.0)
        @constraint(model, benders_link_storage_start[i = axes(α, 1), t = axes(α, 2)], α[i, t] == 0.0)
        @constraint(model, benders_link_storage_stop[i = axes(β, 1), t = axes(β, 2)], β[i, t] == 0.0)
    end
    storage_links = if haskey(JuMP.object_dictionary(model), :benders_link_kappa_charge)
        (
            charge = model[:benders_link_kappa_charge],
            discharge = model[:benders_link_kappa_discharge],
            start = model[:benders_link_storage_start],
            stop = model[:benders_link_storage_stop]
        )
    else
        nothing
    end
    return model[:benders_link_x], model[:benders_link_u], model[:benders_link_v], storage_links
end

function normalize_storage_link_values(storage_binary_values, storage_links)
    if storage_links === nothing
        return empty_storage_link_values()
    end
    if storage_binary_values === nothing
        return (
            charge = zeros(size(storage_links.charge)),
            discharge = zeros(size(storage_links.discharge)),
            start = zeros(size(storage_links.start)),
            stop = zeros(size(storage_links.stop))
        )
    end
    return storage_binary_values
end

function get_storage_link_duals(storage_links, opti_termination_status::Bool)
    if storage_links === nothing
        return empty_storage_link_values()
    end
    return (
        charge = dual.(storage_links.charge),
        discharge = dual.(storage_links.discharge),
        start = dual.(storage_links.start),
        stop = dual.(storage_links.stop)
    )
end

function set_optimizer_attribute_if_supported(model::Model, attribute_name::String, value)
    try
        set_optimizer_attribute(model, attribute_name, value)
    catch err
        @debug "Skipping unsupported optimizer attribute" attribute_name value err
    end
    return nothing
end

"""
`print_iteration(numbers, col_width=15)`

Prints formatted algorithmic progress including iteration count and computed gaps.
"""

function print_iteration(numbers, col_width = 15)
    # f(x) = Printf.@sprintf("%12.4e", x)
    # println(lpad(k, 9), " ", join(f.(args), " "))
    for num in numbers
        print(rpad(@sprintf("%.*g", 6, num), col_width))
    end
    println()
    return nothing
end

"""
`scale_duals(duals; scale_factor=1e3, min_magnitude=1e-10)`

Scales dual values to improve numerical stability in resolving extreme constraint coefficients, explicitly preserving their signs.
"""

function scale_duals(duals; scale_factor = 1e3, min_magnitude = 1e-10)
    scaled_duals = similar(duals)
    for i in eachindex(duals)
        magnitude = abs(duals[i])
        if magnitude > scale_factor
            scaled_duals[i] = sign(duals[i]) * (magnitude / scale_factor)
        elseif magnitude < min_magnitude
            scaled_duals[i] = 0.0
        else
            scaled_duals[i] = duals[i]
        end
    end
    return scaled_duals
end

# Backward-compatible alias for legacy callers
const multiple_bender_decomposition_scuc = multiple_benders_decomposition_scuc
