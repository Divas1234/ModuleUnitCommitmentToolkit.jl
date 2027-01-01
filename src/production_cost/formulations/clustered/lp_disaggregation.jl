# ==============================================================================
# Stress-test disaggregation techniques (压力测试用解群技术)
#
# Three LP disaggregation ideas plus exact self-balancing intra-group MILP:
#   1. `lp_fixed_global`   : fixed integral paths + one global dispatch LP
#   2. `lp_fixed_cluster`  : fixed integral paths + cluster-decoupled dispatch LPs
#   3. `lp_relaxed_joint`  : joint LP relaxation of the exact model + integral repair
#   4. `exact_self_balancing`: exact per-cluster MILP with strict cluster power
#                              equality (each cluster self-balances internally)
# ==============================================================================

const DISAGGREGATION_STRESS_METHODS = (
    :lp_fixed_global => "固定路径-全局LP解群", :lp_fixed_cluster => "固定路径-分群解耦LP解群",
    :lp_relaxed_joint => "联合松弛LP解群", :exact_self_balancing => "精确自平衡群内优化")

function _stress_failure(stage::Symbol, message::AbstractString)
    return UnitDisaggregationResult(; feasible = false, diagnostic = true,
        feedback = DisaggregationFeedback(; feasible = false, failure_stage = stage, message = String(message)))
end

"""
Build the deterministic integral residence paths and physical-unit assignment
shared by the fixed-path LP techniques.
"""
function _build_stress_fixed_paths(clusters, schedules, initial, units; unit_scores = nothing)
    checks = Dict{Int, TrajectoryCheckResult}()
    assigned = Pair{AnonymousUnitPath, Int}[]
    for c in clusters
        schedule = only(s for s in schedules if s.cluster == c.id)
        q = check_cluster_trajectory_feasibility(
            c, schedule.commitment, schedule.startup, schedule.shutdown, get(initial, c.id, nothing))
        checks[c.id] = q
        if !q.feasible
            return (ok = false,
                checks = checks,
                assigned = assigned,
                feedback = DisaggregationFeedback(; feasible = false, failure_stage = :residence_flow,
                    affected_clusters = [c.id], affected_periods = [q.conflict_period],
                    suggested_cuts = q.suggested_cuts, message = q.diagnostic_message))
        end
        T_local = length(schedule.commitment)
        if unit_scores === nothing
            mapping = assign_paths_to_physical_units(c, q.paths, units)
        else
            pref = Dict{Tuple{Int, Int}, Float64}()
            for p in q.paths, gid in c.unit_indices
                u_lp = unit_scores[gid]
                pref[(p.id, gid)] = sum((p.u[t] > 0.5 ? u_lp[t] : 0.0) for t in 1:T_local) -
                                    sum((p.u[t] < 0.5 ? u_lp[t] : 0.0) for t in 1:T_local)
            end
            mapping = assign_paths_to_physical_units(c, q.paths, units; unit_preference = pref)
        end
        if mapping === nothing
            return (ok = false,
                checks = checks,
                assigned = assigned,
                feedback = DisaggregationFeedback(; feasible = false, failure_stage = :physical_assignment,
                    affected_clusters = [c.id], message = "path assignment infeasible"))
        end
        for p in q.paths
            global_path = AnonymousUnitPath(;
                id = c.id * 10000 + p.id, initial_on = p.initial_on, initial_duration = p.initial_duration,
                u = p.u, y = p.y, z = p.z, age = p.age, states = p.states)
            push!(assigned, global_path => mapping[p.id])
        end
    end
    return (ok = true, checks = checks, assigned = assigned,
        feedback = DisaggregationFeedback(; feasible = true, message = "fixed paths and physical assignment ready"))
end

"""
LP technique 1: fixed integral residence paths + global continuous dispatch LP.

This is the production fast path (`solve_unit_disaggregation`) wrapped as a
standalone stress-test technique.
"""
function solve_lp_fixed_global(
        clusters, schedules, initial, units, network; optimizer = GLPK.Optimizer, tolerance = 1e-7)
    prep = _build_stress_fixed_paths(clusters, schedules, initial, units)
    prep.ok || return UnitDisaggregationResult(; feasible = false, diagnostic = true, feedback = prep.feedback)
    return solve_unit_disaggregation(
        schedules, prep.assigned, units; network_data = network, optimizer = optimizer, tolerance = tolerance)
end

"""
LP technique 2: fixed integral paths + cluster-decoupled dispatch LPs.

Once the unit commitment paths are fixed, each cluster's physical dispatch is
an independent small LP because all cluster members are homogeneous and the
cluster aggregate power is fixed. The technique solves one LP per cluster and
then only checks global power balance and PTDF feasibility.
"""
function solve_lp_fixed_cluster(
        clusters, schedules, initial, units, network; optimizer = GLPK.Optimizer, tolerance = 1e-7)
    prep = _build_stress_fixed_paths(clusters, schedules, initial, units)
    prep.ok || return UnitDisaggregationResult(; feasible = false, diagnostic = true, feedback = prep.feedback)

    NG = length(units)
    T = length(first(schedules).power)
    unit_by_id = Dict(u.id => u for u in units)
    position = Dict(u.id => i for (i, u) in enumerate(units))
    paths_by_unit = Dict{Int, AnonymousUnitPath}()
    for (path, unit_id) in prep.assigned
        paths_by_unit[unit_id] = path
    end

    U = zeros(Int, NG, T)
    Y = zeros(Int, NG, T)
    Z = zeros(Int, NG, T)
    P = zeros(Float64, NG, T)
    R = zeros(Float64, NG, T)

    for c in clusters
        schedule = only(s for s in schedules if s.cluster == c.id)
        members = c.unit_indices
        I = length(members)
        m = Model(optimizer)
        set_silent(m)
        @variable(m, p[1:I, 1:T] >= 0)
        @variable(m, r[1:I, 1:T] >= 0)

        cluster_scale = max(maximum(abs(unit_by_id[units[gid].id].marginal_cost) for gid in members; init = 1.0), 1.0)
        for (j, gid) in enumerate(members)
            path = paths_by_unit[gid]
            unit = units[gid]
            u_vec = path.u
            y_vec = path.y
            z_vec = path.z
            U[gid, :] .= u_vec
            Y[gid, :] .= y_vec
            Z[gid, :] .= z_vec
            for t in 1:T
                prev_power = t == 1 ? unit.initial_power : p[j, t - 1]
                prev_u = t == 1 ? Int(unit.initial_on) : u_vec[t - 1]
                @constraint(m, p[j, t] >= unit.p_min * u_vec[t])
                @constraint(m, p[j, t] + r[j, t] <= unit.p_max * u_vec[t])
                @constraint(m, p[j, t] - prev_power <= unit.ramp_up * prev_u + unit.startup_ramp * y_vec[t])
                @constraint(m, prev_power - p[j, t] <= unit.ramp_down * u_vec[t] + unit.shutdown_ramp * z_vec[t])
            end
        end
        for t in 1:T
            # Strict cluster self-balance: the cluster's physical units must
            # reproduce the clustered power trajectory without external exchange.
            @constraint(m, sum(p[j, t] for j in 1:I) == schedule.power[t])
            @constraint(m, sum(r[j, t] for j in 1:I) >= schedule.reserve[t])
        end
        @objective(m, Min,
            sum((unit_by_id[units[gid].id].marginal_cost / cluster_scale) * p[j, t]
            for (j, gid) in enumerate(members), t in 1:T))
        optimize!(m)
        status = termination_status(m)
        if !(status in (MOI.OPTIMAL, MOI.LOCALLY_SOLVED) && has_values(m))
            return _stress_failure(:cluster_lp, "cluster $(c.id) LP status $status")
        end
        for (j, gid) in enumerate(members)
            i = position[unit_by_id[units[gid].id].id]
            P[i, :] .= value.(p[j, :])
            R[i, :] .= value.(r[j, :])
        end
    end

    # Verify global balance and (when present) PTDF line limits with the
    # cluster-decoupled physical dispatch.
    fixed = size(network.fixed_injection, 2) == 0 ? zeros(length(network.buses), T) : network.fixed_injection
    max_balance = 0.0
    for t in 1:T
        max_balance = max(max_balance, abs(sum(P[:, t]) + sum(fixed[:, t])))
    end
    if max_balance > tolerance
        return _stress_failure(:balance, "cluster-decoupled LP balance residual $max_balance")
    end

    L = size(network.ptdf, 1)
    line_flow = zeros(Float64, L, T)
    if L > 0
        bpos = Dict(b => i for (i, b) in enumerate(network.buses))
        for l in 1:L, t in 1:T

            flow = sum(network.ptdf[l, bpos[units[i].bus]] * P[i, t] for i in 1:NG) +
                   sum(network.ptdf[l, b] * fixed[b, t] for b in eachindex(network.buses))
            line_flow[l, t] = flow
            abs(flow) <= network.line_limits[l] + tolerance ||
                return _stress_failure(:network, "cluster-decoupled LP line $l overloaded at period $t")
        end
    end

    assignment = Dict(path.id => unit_id for (path, unit_id) in prep.assigned)
    return UnitDisaggregationResult(; feasible = true,
        diagnostic = false,
        commitment = U,
        startup = Y,
        shutdown = Z,
        power = P,
        reserve = R,
        line_flow = line_flow,
        assignment = assignment,
        feedback = DisaggregationFeedback(;
            feasible = true, failure_stage = :none, message = "cluster-decoupled fixed-path LP dispatch feasible"))
end

"""
LP technique 3: joint LP relaxation of the exact disaggregation MILP followed
by an integral rounding/repair pass.

The continuous LP keeps all unit state variables in [0,1] and all aggregate
count/power equalities, ramps, minimum up/down times and PTDF constraints.
After solving the relaxation, the integral trajectory and dispatch are
recovered with the fixed-path repair so the returned result is physically
usable.
"""
function solve_lp_relaxed_joint(
        clusters, schedules, initial, units, network; optimizer = GLPK.Optimizer, tolerance = 1e-7)
    I = length(units)
    T = length(first(schedules).power)
    bpos = Dict(b => i for (i, b) in enumerate(network.buses))
    L = size(network.ptdf, 1)
    m = Model(optimizer)
    set_silent(m)

    @variable(m, 0 <= u[1:I, 1:T] <= 1)
    @variable(m, 0 <= y[1:I, 1:T] <= 1)
    @variable(m, 0 <= z[1:I, 1:T] <= 1)
    @variable(m, p[1:I, 1:T] >= 0)
    @variable(m, r[1:I, 1:T] >= 0)
    C = length(clusters)
    @variable(m, dp[1:C, 1:T] >= 0)
    @variable(m, dm[1:C, 1:T] >= 0)
    @variable(m, balance_plus[1:T] >= 0)
    @variable(m, balance_minus[1:T] >= 0)
    @variable(m, line_plus[1:L, 1:T] >= 0)
    @variable(m, line_minus[1:L, 1:T] >= 0)

    for i in 1:I, t in 1:T

        unit = units[i]
        prev_u = t == 1 ? (unit.initial_on ? 1.0 : 0.0) : u[i, t - 1]
        prev_power = t == 1 ? unit.initial_power : p[i, t - 1]
        @constraint(m, u[i, t] - prev_u == y[i, t] - z[i, t])
        @constraint(m, y[i, t] + z[i, t] <= 1)
        @constraint(m, p[i, t] >= unit.p_min * u[i, t])
        @constraint(m, p[i, t] + r[i, t] <= unit.p_max * u[i, t])
        @constraint(m, p[i, t] - prev_power <= unit.ramp_up * prev_u + unit.startup_ramp * y[i, t])
        @constraint(m, prev_power - p[i, t] <= unit.ramp_down * u[i, t] + unit.shutdown_ramp * z[i, t])
        min_up_i = max(1, unit.min_up)
        min_down_i = max(1, unit.min_down)
        @constraint(m, sum(y[i, k] for k in max(1, t - min_up_i + 1):t) <= u[i, t])
        @constraint(m, sum(z[i, k] for k in max(1, t - min_down_i + 1):t) <= 1 - u[i, t])
        if unit.initial_duration > 0
            remaining = if unit.initial_on
                max(0, min_up_i - unit.initial_duration)
            else
                max(0, min_down_i - unit.initial_duration)
            end
            t <= remaining && @constraint(m, u[i, t] == (unit.initial_on ? 1.0 : 0.0))
        end
    end

    for (ci, c) in enumerate(clusters)
        schedule = only(s for s in schedules if s.cluster == c.id)
        members = c.unit_indices
        for t in 1:T
            @constraint(m, sum(u[i, t] for i in members) == schedule.commitment[t])
            @constraint(m, sum(y[i, t] for i in members) == schedule.startup[t])
            @constraint(m, sum(z[i, t] for i in members) == schedule.shutdown[t])
            @constraint(m, sum(p[i, t] for i in members) == schedule.power[t] + dp[ci, t] - dm[ci, t])
        end
    end
    for t in 1:T
        @constraint(m, sum(r[:, t]) >= sum(schedule.reserve[t] for schedule in schedules))
    end

    fixed = size(network.fixed_injection, 2) == 0 ? zeros(length(network.buses), T) : network.fixed_injection
    flows = Matrix{AffExpr}(undef, L, T)
    for t in 1:T
        @constraint(m, sum(p[:, t]) + sum(fixed[:, t]) + balance_plus[t] - balance_minus[t] == 0)
        for l in 1:L
            flows[l, t] = @expression(m,
                sum(network.ptdf[l, bpos[units[i].bus]] * p[i, t] for i in 1:I) +
                sum(network.ptdf[l, b] * fixed[b, t] for b in eachindex(network.buses)))
            @constraint(m, flows[l, t] <= network.line_limits[l] + line_plus[l, t])
            @constraint(m, -flows[l, t] <= network.line_limits[l] + line_minus[l, t])
        end
    end

    marginal_scale = max(maximum(abs(unit.marginal_cost) for unit in units; init = 1.0), 1.0)
    line_slack = L == 0 ? 0.0 : sum(line_plus) + sum(line_minus)
    @objective(m, Min,
        1e6 * (sum(balance_plus) + sum(balance_minus)) +
        1e4 * line_slack +
        1e3 * (sum(dp) + sum(dm)) +
        sum((units[i].marginal_cost / marginal_scale) * p[i, t] for i in 1:I, t in 1:T))
    optimize!(m)
    status = termination_status(m)
    status in (MOI.OPTIMAL, MOI.LOCALLY_SOLVED) ||
        return _stress_failure(:lp_relaxation, "joint LP relaxation status $status")

    # Integral rounding/repair pass. Use the LP solution's unit commitment
    # probabilities as the assignment preference so the repair rounding is
    # guided by the relaxation instead of discarding the solved LP.
    lp_unit_scores = value.(u)
    lp_objective = objective_value(m)
    unit_position = Dict(u.id => i for (i, u) in enumerate(units))
    lp_unit_scores_by_gid = Dict(u.id => lp_unit_scores[unit_position[u.id], :] for u in units)
    prep = _build_stress_fixed_paths(clusters, schedules, initial, units; unit_scores = lp_unit_scores_by_gid)
    prep.ok || return UnitDisaggregationResult(; feasible = false, diagnostic = true, feedback = prep.feedback)
    result = solve_unit_disaggregation(
        schedules, prep.assigned, units; network_data = network, optimizer = optimizer, tolerance = tolerance)
    return UnitDisaggregationResult(; feasible = result.feasible,
        diagnostic = true,
        commitment = result.commitment,
        startup = result.startup,
        shutdown = result.shutdown,
        power = result.power,
        reserve = result.reserve,
        line_flow = result.line_flow,
        assignment = result.assignment,
        requires_continuous_redispatch = result.requires_continuous_redispatch,
        feedback = DisaggregationFeedback(; feasible = result.feasible, failure_stage = result.feedback.failure_stage,
            affected_clusters = result.feedback.affected_clusters, affected_periods = result.feedback.affected_periods,
            affected_buses = result.feedback.affected_buses, affected_lines = result.feedback.affected_lines,
            dispatch_deviation = result.feedback.dispatch_deviation, suggested_cuts = result.feedback.suggested_cuts,
            suggested_cluster_splits = result.feedback.suggested_cluster_splits,
            message = "joint LP relaxation ($(status), objective=$(round(lp_objective; sigdigits=6))) + LP-guided integral repair: $(result.feedback.message)"))
end

"""
Exact self-balancing intra-group optimization.

Each cluster is optimized independently as an exact MILP over its physical
units. The model enforces exact aggregate commitment counts and an exact
cluster power equality (`sum(p) == P_cluster`), so every cluster balances its
own physical units internally without cross-cluster dispatch exchange.
"""
function solve_exact_self_balancing(clusters, schedules, initial, units; optimizer = GLPK.Optimizer,
        tolerance = 1e-7, time_limit_seconds::Union{Nothing, Real} = nothing)
    _ = initial
    NG = length(units)
    T = length(first(schedules).power)
    U_out = zeros(Int, NG, T)
    Y_out = zeros(Int, NG, T)
    Z_out = zeros(Int, NG, T)
    P_out = zeros(Float64, NG, T)
    R_out = zeros(Float64, NG, T)
    all_feasible = true
    any_time_limit = false
    messages = String[]

    for c in clusters
        schedule = only(s for s in schedules if s.cluster == c.id)
        members = c.unit_indices
        I = length(members)
        m = Model(optimizer)
        set_silent(m)
        time_limit_seconds !== nothing && time_limit_seconds > 0 && set_time_limit_sec(m, Float64(time_limit_seconds))

        @variable(m, U[1:I, 1:T], Bin)
        @variable(m, V[1:I, 1:T], Bin)
        @variable(m, W[1:I, 1:T], Bin)
        @variable(m, p[1:I, 1:T] >= 0)
        @variable(m, r[1:I, 1:T] >= 0)

        for (j, gid) in enumerate(members)
            unit = units[gid]
            min_up_i = max(1, unit.min_up)
            min_down_i = max(1, unit.min_down)
            for t in 1:T
                prev_u = t == 1 ? Int(unit.initial_on) : U[j, t - 1]
                prev_power = t == 1 ? unit.initial_power : p[j, t - 1]
                @constraint(m, U[j, t] - prev_u == V[j, t] - W[j, t])
                @constraint(m, V[j, t] + W[j, t] <= 1)
                @constraint(m, p[j, t] >= unit.p_min * U[j, t])
                @constraint(m, p[j, t] + r[j, t] <= unit.p_max * U[j, t])
                @constraint(m, p[j, t] - prev_power <= unit.ramp_up * prev_u + unit.startup_ramp * V[j, t])
                @constraint(m, prev_power - p[j, t] <= unit.ramp_down * U[j, t] + unit.shutdown_ramp * W[j, t])
                @constraint(m, sum(V[j, k] for k in max(1, t - min_up_i + 1):t) <= U[j, t])
                @constraint(m, sum(W[j, k] for k in max(1, t - min_down_i + 1):t) <= 1 - U[j, t])
                if unit.initial_duration > 0
                    remaining = if unit.initial_on
                        max(0, min_up_i - unit.initial_duration)
                    else
                        max(0, min_down_i - unit.initial_duration)
                    end
                    t <= remaining && @constraint(m, U[j, t] == Int(unit.initial_on))
                end
            end
        end

        for t in 1:T
            @constraint(m, sum(U[:, t]) == schedule.commitment[t])
            @constraint(m, sum(V[:, t]) == schedule.startup[t])
            @constraint(m, sum(W[:, t]) == schedule.shutdown[t])
            # Exact self-balancing power equality: no dp/dm slack and no
            # cross-cluster power exchange.
            @constraint(m, sum(p[:, t]) == schedule.power[t])
            @constraint(m, sum(r[:, t]) >= schedule.reserve[t])
        end

        marginal_scale = max(maximum(abs(units[gid].marginal_cost) for gid in members; init = 1.0), 1.0)
        @objective(m, Min,
            sum((units[gid].marginal_cost / marginal_scale) * p[j, t] for (j, gid) in enumerate(members), t in 1:T))
        optimize!(m)
        status = termination_status(m)
        acceptable = status in (MOI.OPTIMAL, MOI.LOCALLY_SOLVED) || (status == MOI.TIME_LIMIT && has_values(m))
        if !acceptable
            all_feasible = false
            push!(messages, "cluster $(c.id): $(status)")
            continue
        end
        status == MOI.TIME_LIMIT && (any_time_limit = true)
        for (j, gid) in enumerate(members)
            U_out[gid, :] .= round.(Int, value.(U[j, :]))
            Y_out[gid, :] .= round.(Int, value.(V[j, :]))
            Z_out[gid, :] .= round.(Int, value.(W[j, :]))
            P_out[gid, :] .= value.(p[j, :])
            R_out[gid, :] .= value.(r[j, :])
        end
    end

    feasible = all_feasible && isempty(messages)
    if feasible
        for c in clusters
            schedule = only(s for s in schedules if s.cluster == c.id)
            members = c.unit_indices
            maximum(abs.(vec(sum(P_out[members, :]; dims = 1)) .- schedule.power); init = 0.0) <= tolerance ||
                (feasible = false; push!(messages, "cluster $(c.id): power equality residual"))
            vec(sum(U_out[members, :]; dims = 1)) == schedule.commitment ||
                (feasible = false; push!(messages, "cluster $(c.id): commitment count mismatch"))
        end
    end

    return UnitDisaggregationResult(; feasible = feasible,
        diagnostic = any_time_limit || !feasible,
        commitment = U_out,
        startup = Y_out,
        shutdown = Z_out,
        power = P_out,
        reserve = R_out,
        line_flow = zeros(Float64, 0, T),
        assignment = Dict{Int, Int}(),
        feedback = DisaggregationFeedback(;
            feasible = feasible, failure_stage = feasible ? :none : :exact_self_balancing,
            message = if feasible
                (if any_time_limit
                    "exact self-balancing solved feasible within time limit"
                else
                    "exact self-balancing intra-group optimization feasible"
                end)
            else
                "exact self-balancing failed: $(join(messages, "; "))"
            end))
end

function disaggregate_with_method(method, clusters, schedules, initial, units, network; optimizer = GLPK.Optimizer,
        tolerance = 1e-7, time_limit_seconds::Union{Nothing, Real} = nothing)
    key = Symbol(lowercase(replace(strip(string(method)), "-" => "_", " " => "_")))
    if key in (:lp_fixed_global, :lp_global, :fixed_global)
        return solve_lp_fixed_global(
            clusters, schedules, initial, units, network; optimizer = optimizer, tolerance = tolerance)
    elseif key in (:lp_fixed_cluster, :lp_cluster, :cluster_decoupled, :lp_fixed_cluster_decoupled)
        return solve_lp_fixed_cluster(
            clusters, schedules, initial, units, network; optimizer = optimizer, tolerance = tolerance)
    elseif key in (:lp_relaxed_joint, :lp_relaxed, :relaxed_joint)
        return solve_lp_relaxed_joint(
            clusters, schedules, initial, units, network; optimizer = optimizer, tolerance = tolerance)
    elseif key in (:exact_self_balancing, :exact, :self_balancing)
        return solve_exact_self_balancing(clusters, schedules, initial, units; optimizer = optimizer,
            tolerance = tolerance, time_limit_seconds = time_limit_seconds)
    end
    return throw(ArgumentError("Unsupported disaggregation stress method '$method'. Expected one of: " *
                               join(first.(DISAGGREGATION_STRESS_METHODS), ", "),),)
end
