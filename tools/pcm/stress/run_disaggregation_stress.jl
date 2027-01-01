#!/usr/bin/env julia
"""
Stress benchmark for clustered-unit disaggregation techniques over rolling
scheduling horizons (解群技术多时间尺度压力测试).

Horizons (total scheduling hours, non-overlapping 24 h windows):
  72 h (3 d), 168 h (7 d), 720 h (30 d), 8760 h (365 d).

Techniques compared:
  - lp_fixed_global     : fixed residence paths + one global dispatch LP
  - lp_fixed_cluster    : fixed residence paths + cluster-decoupled dispatch LPs
  - lp_relaxed_joint    : joint LP relaxation + integral rounding/repair
  - exact_self_balancing: exact per-cluster MILP with strict self-balancing

Only the disaggregation call is timed; the rolling clustered schedule is
generated as a reproducible physically feasible witness so that master-solver
time does not contaminate the disaggregation comparison.
"""

module PCMDisaggregationStress

using ModuleUnitCommitmentToolkit
using JuMP
using GLPK
using Gurobi
using CSV
using DataFrames
using Dates
using Printf
using Statistics
using Random
import MathOptInterface as MOI

export DEFAULT_HORIZONS, parse_horizons, parse_methods, resolve_optimizer, generate_stress_window,
       aggregate_stress_summary, write_stress_report, main

const PROJECT_ROOT = dirname(dirname(dirname(@__DIR__)))
const DEFAULT_HORIZONS = [72, 168, 720, 8760]
const DEFAULT_METHODS = ["lp_fixed_global", "lp_fixed_cluster", "lp_relaxed_joint", "exact_self_balancing"]

function parse_horizons(value::AbstractString; window_hours::Integer = 24)
    raw = [strip(item) for item in split(value, ',') if !isempty(strip(item))]
    isempty(raw) && throw(ArgumentError("At least one horizon must be provided"))
    values = sort!(unique(parse.(Int, raw)))
    all(>(0), values) || throw(ArgumentError("Horizons must be positive; got $values"))
    all(v -> v % window_hours == 0, values) ||
        throw(ArgumentError("Horizons must be divisible by window_hours=$window_hours; got $values"))
    return values
end

function parse_methods(value::AbstractString)
    raw = [strip(item) for item in split(value, ',') if !isempty(strip(item))]
    isempty(raw) && throw(ArgumentError("At least one method must be provided"))
    canonical = String[]
    for item in raw
        key = Symbol(lowercase(replace(item, "-" => "_", " " => "_")))
        key in first.(ModuleUnitCommitmentToolkit.DISAGGREGATION_STRESS_METHODS) ||
            throw(ArgumentError("Unsupported method '$item'"))
        push!(canonical, String(key))
    end
    return canonical
end

method_label(method::AbstractString) = Dict(string(k) => v
for (k, v) in ModuleUnitCommitmentToolkit.DISAGGREGATION_STRESS_METHODS)[String(Symbol(lowercase(replace(
    strip(method), "-" => "_", " " => "_"))),)]

function resolve_optimizer(name::AbstractString)
    key = lowercase(strip(name))
    key in ("gurobi", "glpk", "auto") ||
        throw(ArgumentError("PCM_STRESS_SOLVER must be gurobi, glpk, or auto; got '$name'"))
    key == "glpk" && return GLPK.Optimizer
    if key == "auto"
        try
            env = Gurobi.Env()
            factory = () -> Gurobi.Optimizer(env)
            m = Model(factory)
            set_silent(m)
            @variable(m, x >= 0)
            @objective(m, Min, x)
            optimize!(m)
            return factory
        catch
            return GLPK.Optimizer
        end
    end
    # Share one Gurobi environment across all small models so license setup is
    # not repeated for every cluster/window.
    env = Gurobi.Env()
    return () -> Gurobi.Optimizer(env)
end

function _with_boundary(u, initial_on::Bool, initial_duration::Int, initial_power::Float64)
    return PhysicalUnitData(;
        id = u.id, cluster = u.cluster, bus = u.bus, p_min = u.p_min, p_max = u.p_max, ramp_up = u.ramp_up,
        ramp_down = u.ramp_down, startup_ramp = u.startup_ramp, shutdown_ramp = u.shutdown_ramp,
        initial_on = initial_on, initial_duration = initial_duration, initial_power = initial_power,
        min_up = u.min_up, min_down = u.min_down, marginal_cost = u.marginal_cost,
        availability = u.availability, must_run = u.must_run, must_off = u.must_off)
end

"""
Generate one rolling window of feasible clustered schedules and the matching
physical boundary states. Returns `(schedules, initial_states, physical_units,
network, next_state)`.
"""
function generate_stress_window(physical_units, clusters, hour_start::Int, window_hours::Int,
        load_ratio::Vector{Float64}, state, optimizer; reserve_fraction::Float64 = 0.05)
    NG = length(physical_units)
    T = window_hours
    on_state = copy(state.on)
    elapsed_state = copy(state.elapsed)
    power_state = copy(state.power)

    U_all = zeros(Int, NG, T)
    Y_all = zeros(Int, NG, T)
    Z_all = zeros(Int, NG, T)
    P_all = zeros(Float64, NG, T)
    R_all = zeros(Float64, NG, T)
    schedules = ClusterSchedule[]

    initial_states = Dict{Int, Vector{InitialUnitState}}()
    for c in clusters
        L = max(1, c.min_up)
        D = max(1, c.min_down)
        initial_states[c.id] = [InitialUnitState(; unit = gid, on = on_state[gid],
                                    duration = min(elapsed_state[gid], on_state[gid] ? L : D))
                                for gid in c.unit_indices]
    end
    physical_window = [_with_boundary(physical_units[gid], on_state[gid],
                           min(elapsed_state[gid], if on_state[gid]
                               max(1, physical_units[gid].min_up)
                           else
                               max(1, physical_units[gid].min_down)
                           end),
                           on_state[gid] ?
                           clamp(power_state[gid], physical_units[gid].p_min, physical_units[gid].p_max) : 0.0) for gid in 1:NG]

    next_on = copy(on_state)
    next_elapsed = copy(elapsed_state)
    next_power = copy(power_state)

    for c in clusters
        members = c.unit_indices
        I = length(members)
        L = max(1, c.min_up)
        D = max(1, c.min_down)
        local_on = [on_state[gid] for gid in members]
        local_elapsed = [elapsed_state[gid] for gid in members]
        local_u = zeros(Int, I, T)
        local_y = zeros(Int, I, T)
        local_z = zeros(Int, I, T)
        local_elapsed_end = zeros(Int, I)

        # Build a valid per-unit commitment trajectory for the cluster.
        bias = 0.12 * sin(0.7 * c.id)
        for t in 1:T
            ratio = load_ratio[mod1(hour_start - 1 + t, length(load_ratio))]
            fraction = clamp(0.32 + 0.58 * ratio + bias, 0.12, 0.95)
            target = clamp(round(Int, I * fraction), 0, I)
            current = count(local_on)
            if current < target
                eligible = sort([j for j in 1:I if !local_on[j] && local_elapsed[j] >= D]; by = j -> (
                    -local_elapsed[j], j))
                for j in eligible[1:min(target - current, length(eligible))]
                    local_on[j] = true
                    local_elapsed[j] = 1
                    local_y[j, t] = 1
                end
            elseif current > target
                eligible = sort([j for j in 1:I if local_on[j] && local_elapsed[j] >= L]; by = j -> (
                    -local_elapsed[j], j))
                for j in eligible[1:min(current - target, length(eligible))]
                    local_on[j] = false
                    local_elapsed[j] = 1
                    local_z[j, t] = 1
                end
            end
            for j in 1:I
                local_u[j, t] = local_on[j] ? 1 : 0
                if local_y[j, t] == 0 && local_z[j, t] == 0
                    local_elapsed[j] += 1
                end
            end
        end
        for j in 1:I
            local_elapsed_end[j] = min(local_elapsed[j], local_on[j] ? L : D)
        end

        commit = vec(sum(local_u; dims = 1))
        startup = vec(sum(local_y; dims = 1))
        shutdown = vec(sum(local_z; dims = 1))

        # Derive the same constructed paths the fixed-path LP techniques will use,
        # then build a physically feasible power profile on top of them.
        q = check_cluster_trajectory_feasibility(c, commit, startup, shutdown, initial_states[c.id])
        q.feasible || error("Stress generator produced infeasible cluster trajectory $(c.id): $(q.diagnostic_message)")
        mapping = assign_paths_to_physical_units(c, q.paths, physical_window)
        mapping === nothing && error("Stress generator path assignment failed for cluster $(c.id)")
        path_by_gid = Dict{Int, AnonymousUnitPath}()
        for path in q.paths
            path_by_gid[mapping[path.id]] = path
        end

        m = Model(optimizer)
        set_silent(m)
        @variable(m, p[1:I, 1:T] >= 0)
        @variable(m, dev_plus[1:I, 1:T] >= 0)
        @variable(m, dev_minus[1:I, 1:T] >= 0)
        path_u = zeros(Int, I, T)
        path_y = zeros(Int, I, T)
        path_z = zeros(Int, I, T)
        for (j, gid) in enumerate(members)
            unit = physical_window[gid]
            path = path_by_gid[gid]
            path_u[j, :] .= path.u
            path_y[j, :] .= path.y
            path_z[j, :] .= path.z
            for t in 1:T
                ratio = load_ratio[mod1(hour_start - 1 + t, length(load_ratio))]
                target_frac = clamp(0.28 + 0.52 * ratio + 0.10 * sin(0.9 * gid + 0.15 * t), 0.05, 0.88)
                target_power = unit.p_min * path_u[j, t] + target_frac * (unit.p_max - unit.p_min) * path_u[j, t]
                prev_power = t == 1 ? unit.initial_power : p[j, t - 1]
                prev_u = t == 1 ? Int(unit.initial_on) : path_u[j, t - 1]
                @constraint(m, p[j, t] >= unit.p_min * path_u[j, t])
                @constraint(m, p[j, t] <= unit.p_max * path_u[j, t])
                @constraint(m, p[j, t] - target_power == dev_plus[j, t] - dev_minus[j, t])
                @constraint(m, p[j, t] - prev_power <= unit.ramp_up * prev_u + unit.startup_ramp * path_y[j, t])
                @constraint(m,
                    prev_power - p[j, t] <= unit.ramp_down * path_u[j, t] + unit.shutdown_ramp * path_z[j, t])
            end
        end
        @objective(m, Min, sum(dev_plus) + sum(dev_minus))
        optimize!(m)
        status = termination_status(m)
        status in (MOI.OPTIMAL, MOI.LOCALLY_SOLVED, MOI.TIME_LIMIT) && has_values(m) ||
            error("Stress schedule generator power LP failed for cluster $(c.id): $(status)")
        pval = value.(p)

        for (j, gid) in enumerate(members)
            unit = physical_window[gid]
            u_vec = path_u[j, :]
            p_vec = pval[j, :]
            r_vec = [max(0.0, min(unit.p_max * u_vec[t] - p_vec[t], reserve_fraction * unit.p_max * u_vec[t]))
                     for t in 1:T]
            U_all[gid, :] .= u_vec
            Y_all[gid, :] .= path_y[j, :]
            Z_all[gid, :] .= path_z[j, :]
            P_all[gid, :] .= p_vec
            R_all[gid, :] .= r_vec
            # The physical unit follows the assigned residence path, which may
            # differ from the unassigned local_on trajectory. Persist the path's
            # boundary state so the next window is consistent with this window.
            boundary_path = path_by_gid[gid]
            next_on[gid] = boundary_path.u[T] == 1
            next_elapsed[gid] = boundary_path.age[T]
            next_power[gid] = p_vec[T]
        end

        push!(schedules,
            ClusterSchedule(; cluster = c.id, commitment = commit, startup = startup, shutdown = shutdown,
                power = vec(sum(pval; dims = 1)), reserve = vec(sum(R_all[members, :]; dims = 1))))
    end

    thermal_total = vec(sum(P_all; dims = 1))
    network = NetworkData(; buses = [1], ptdf = zeros(0, 1), line_limits = Float64[], fixed_injection = reshape(-thermal_total, 1, T))

    next_state = (on = next_on, elapsed = next_elapsed, power = next_power)
    return schedules, initial_states, physical_window, network, next_state
end

function initial_stress_state(physical_units)
    on = [u.initial_on for u in physical_units]
    elapsed = [u.initial_on ? max(1, u.min_up) : max(1, u.min_down) for u in physical_units]
    power = [u.initial_on ? u.p_min : 0.0 for u in physical_units]
    return (on = on, elapsed = elapsed, power = power)
end

function aggregate_stress_summary(window_rows::DataFrame, horizons::Vector{Int}, methods::Vector{String}, window_hours::Int)
    rows = NamedTuple[]
    for horizon in horizons
        n_windows = horizon ÷ window_hours
        subset_h = window_rows[window_rows.window .<= n_windows, :]
        horizon_totals = Dict{String, Float64}()
        for method in methods
            m_subset = subset_h[subset_h.method .== method, :]
            horizon_totals[method] = sum(Float64.(m_subset.elapsed_sec); init = 0.0)
        end
        fastest = minimum(values(horizon_totals); init = Inf)
        base = get(horizon_totals, "lp_fixed_global", NaN)
        for method in methods
            m_subset = subset_h[subset_h.method .== method, :]
            total = horizon_totals[method]
            elapsed = Float64.(m_subset.elapsed_sec)
            feasible_windows = count(Bool.(m_subset.feasible))
            n_actual = max(nrow(m_subset), 1)
            push!(rows,
                (horizon_hours = horizon, windows = n_windows, method = method, method_label = method_label(method),
                    total_time_sec = total, mean_window_time_sec = total / max(n_actual, 1),
                    mean_window_time_ms = 1000.0 * total / max(n_actual, 1),
                    median_window_time_ms = isempty(elapsed) ? NaN : 1000.0 * median(elapsed),
                    max_window_time_ms = 1000.0 * maximum(elapsed; init = 0.0), feasible_windows = feasible_windows,
                    success_rate_pct = 100.0 * feasible_windows / n_actual,
                    speedup_vs_lp_fixed_global = isfinite(base) && total > 0 ? base / total : NaN,
                    relative_to_fastest = total > 0 ? total / fastest : NaN))
        end
    end
    return DataFrame(rows)
end

function write_stress_report(path::AbstractString, summary::DataFrame; config)
    open(path, "w") do io
        println(io, "# 解群技术多时间尺度压力测试报告\n")
        println(io, "- 输入算例：`$(config.data_file)`")
        println(io, "- 求解器：`$(config.solver)`；滚动窗口：$(config.window_hours) h（无交叠）")
        println(io, "- 调度时段：$(join(config.horizons, ", ")) h")
        println(io, "- 解群技术：$(join(config.methods, ", "))")
        println(io, "- 精确自平衡单群时限：$(config.exact_time_limit) s")
        println(io, "- 计时口径：仅统计每个窗口的解群调用耗时（含建模与求解）；滚动聚类计划由可复现的物理可行构造生成，不混入主问题时间。")
        println(io, "- 网络约束：关闭（铜板系统，隔离解群规模效应）。\n")
        println(io, "## 总耗时对比\n")
        println(io,
            "| 调度时段(h) | 窗口数 | 解群技术 | 总耗时(s) | 单窗均值(ms) | 单窗中位数(ms) | 单窗最大(ms) | 可行窗口 | 相对最快 | 相对固定全局LP加速 |")
        println(io, "|---:|---:|---|---:|---:|---:|---:|---:|---:|---:|")
        for row in eachrow(summary)
            @printf(io, "| %d | %d | `%s` (%s) | %.4f | %.3f | %.3f | %.3f | %d/%d | %.3fx | %.3fx |\n",
                row.horizon_hours,
                row.windows,
                row.method,
                row.method_label,
                row.total_time_sec,
                row.mean_window_time_ms,
                row.median_window_time_ms,
                row.max_window_time_ms,
                row.feasible_windows,
                row.windows,
                isfinite(row.relative_to_fastest) ? row.relative_to_fastest : NaN,
                isfinite(row.speedup_vs_lp_fixed_global) ? row.speedup_vs_lp_fixed_global : NaN)
        end
        println(io, "\n## 技术口径\n")
        println(io, "- `lp_fixed_global`：固定整数驻留路径 + 单次全局连续调度 LP（生产快速路径）。")
        println(io, "- `lp_fixed_cluster`：固定整数驻留路径 + 按簇解耦的多个小 LP；每簇严格保持自身功率平衡。")
        println(io,
            "- `lp_relaxed_joint`：将精确解群 MILP 的 0/1 启停变量松弛为连续变量求解联合 LP，再执行整数化路径修复与固定路径调度 LP。")
        return println(io,
            "- `exact_self_balancing`：按簇独立求解精确 MILP，严格满足 `sum(U)=U_c, sum(Y)=Y_c, sum(Z)=Z_c, sum(p)=P_c`，不进行跨簇功率交换。")
    end
    return path
end

function main(; project_root = PROJECT_ROOT,
        data_file = abspath(get(ENV, "PCM_STRESS_DATA_FILE", joinpath(project_root, "data", "data_118_clustered_pcm.xlsx")),),
        window_hours = parse(Int, get(ENV, "PCM_STRESS_WINDOW_HOURS", "24")),
        horizons = parse_horizons(get(ENV, "PCM_STRESS_HORIZONS", "72,168,720,8760"); window_hours = window_hours),
        methods = parse_methods(get(ENV, "PCM_STRESS_METHODS", join(DEFAULT_METHODS, ","))),
        solver = lowercase(strip(get(ENV, "PCM_STRESS_SOLVER", "gurobi"))),
        exact_time_limit = parse(Float64, get(ENV, "PCM_STRESS_EXACT_TIME_LIMIT_SECONDS", "30")),
        output_root = abspath(get(ENV,
            "PCM_STRESS_OUTPUT",
            joinpath(project_root, "output", string("stress_disaggregation_", Dates.format(now(), "yyyymmdd_HHMMSS")))),),
        tolerance = parse(Float64, get(ENV, "PCM_STRESS_TOLERANCE", "1e-6")),
        warmup = lowercase(strip(get(ENV, "PCM_STRESS_WARMUP", "true"))) in ("1", "true", "yes", "on"))
    isfile(data_file) || error("Input file not found: $data_file")
    optimizer = resolve_optimizer(solver)
    mkpath(output_root)

    # Isolate scheduling dependencies from the disaggregation timing.
    d = load_pcm_excel_data(; data_file = data_file, network_constraints = false)
    clusters = ModuleUnitCommitmentToolkit.build_similar_pcm_clusters(d.units; require_same_bus = false)
    physical = ModuleUnitCommitmentToolkit._pcm_physical_units(clusters, d.units)
    load_series = vec(sum(d.loads.load_curve; dims = 1))
    max_load = maximum(load_series; init = 1.0)
    load_ratio = Float64.(load_series ./ max(1e-12, max_load))

    # Warm up JIT and solver paths on a discarded window.
    if warmup
        state = initial_stress_state(physical)
        clock = time()
        schedules, initial_states, physical_window, network, _ = generate_stress_window(
            physical, clusters, 1, window_hours, load_ratio, state, optimizer)
        for method in methods
            disaggregate_with_method(method, clusters, schedules, initial_states, physical_window, network;
                optimizer = optimizer, tolerance = tolerance, time_limit_seconds = exact_time_limit)
        end
        println("Warmup completed in $(round(time() - clock; digits = 2)) s")
    end

    max_windows = maximum(horizons) ÷ window_hours
    window_rows = NamedTuple[]
    state = initial_stress_state(physical)
    clock_all = time()
    for window in 1:max_windows
        hour_start = (window - 1) * window_hours + 1
        schedules, initial_states, physical_window, network, next_state = generate_stress_window(
            physical, clusters, hour_start, window_hours, load_ratio, state, optimizer)
        for method in methods
            t0 = time_ns()
            result = disaggregate_with_method(method, clusters, schedules, initial_states, physical_window, network;
                optimizer = optimizer, tolerance = tolerance, time_limit_seconds = exact_time_limit)
            elapsed = (time_ns() - t0) / 1e9
            push!(window_rows,
                (window = window, start_hour = hour_start, method = method, elapsed_sec = elapsed,
                    feasible = result.feasible, status = result.feedback.message))
        end
        state = next_state
        window % max(1, div(max_windows, 10)) == 0 &&
            println("  window $window/$max_windows completed ($(round(time() - clock_all; digits = 1)) s)")
    end

    window_df = DataFrame(window_rows)
    summary = aggregate_stress_summary(window_df, horizons, methods, window_hours)
    CSV.write(joinpath(output_root, "window_timings.csv"), window_df)
    CSV.write(joinpath(output_root, "summary.csv"), summary)
    report_path = joinpath(output_root, "report.md")
    write_stress_report(report_path,
        summary;
        config = (data_file = data_file, solver = solver, window_hours = window_hours,
            horizons = horizons, methods = methods, exact_time_limit = exact_time_limit))

    println("\nDisaggregation stress summary:")
    for horizon in horizons
        println("  Horizon $(horizon) h ($(horizon ÷ window_hours) windows)")
        for method in methods
            row = only(eachrow(summary[(summary.horizon_hours .== horizon) .& (summary.method .== method), :]))
            @printf("    %-22s total=%9.4f s  mean=%8.3f ms/window  feasible=%d/%d\n",
                method, row.total_time_sec, row.mean_window_time_ms, row.feasible_windows, row.windows)
        end
    end
    println("\nOutputs: $(output_root)")
    println("Report : $(report_path)")
    return summary
end

end

if abspath(PROGRAM_FILE) == abspath(@__FILE__)
    PCMDisaggregationStress.main()
end
