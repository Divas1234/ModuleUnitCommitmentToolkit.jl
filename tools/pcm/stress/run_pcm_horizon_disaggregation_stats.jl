#!/usr/bin/env julia
"""
Actual PCM horizon benchmark for the two built-in clustered disaggregation
techniques (内置解群技术多时间尺度 PCM 统计).

For each total scheduling horizon (default: 72, 168, 720, 8760 h) this runs the
real fixed-horizon clustered PCM solver (`run_pcm(:clustered; cfg = ...)`) and
reports, for the fast dispatch certificate and the exact cluster-internal MILP
certificate:

  - invocation count (`*_calls`)
  - success count (`*_successes`)
  - accumulated runtime (`*_time_sec`)
  - share of the full PCM run wall time (`*_time_share_pct`)

The PCM run itself uses non-overlapping `PCM_STATS_WINDOW_HOURS` (default 24 h)
windows. Counters are reset by `execute_fixed_horizon_pcm` at the start of each
horizon run and read back from the returned `disaggregation_stats` snapshot.
"""

using ModuleUnitCommitmentToolkit
using CSV
using DataFrames
using Dates
using Printf

const PROJECT_ROOT = dirname(dirname(dirname(@__DIR__)))

function parse_horizons(value::AbstractString; window_hours::Integer = 24)
    raw = [strip(item) for item in split(value, ',') if !isempty(strip(item))]
    isempty(raw) && throw(ArgumentError("At least one horizon must be provided"))
    values = sort!(unique(parse.(Int, raw)))
    all(>(0), values) || throw(ArgumentError("Horizons must be positive; got $values"))
    all(v -> v % window_hours == 0, values) ||
        throw(ArgumentError("Horizons must be divisible by window_hours=$window_hours; got $values"))
    return values
end

function _run_one_horizon(horizon::Int, window_hours::Int, data_file::String, load_profile::String,
        network_constraints::Bool, performance_mode::String)
    n_windows = horizon ÷ window_hours
    cfg = PCMConfig(window_hours = window_hours, intervals = n_windows, load_profile = load_profile,
        performance_mode = performance_mode, network_constraints = network_constraints,
        random_seed = parse(Int, get(ENV, "PCM_RANDOM_SEED", "20260809")), data_file = data_file)
    started = time()
    result = run_pcm(:clustered; cfg = cfg)
    wall = time() - started
    stats = result.disaggregation_stats
    cluster_stats = result.cluster_stats
    total_runtime = max(Float64(result.runtime_seconds), eps())
    fast_time = Float64(stats.fast_time_sec)
    exact_time = Float64(stats.exact_time_sec)
    disagg_time = fast_time + exact_time
    fast_calls = Int(stats.fast_calls)
    exact_calls = Int(stats.exact_calls)
    fast_successes = Int(stats.fast_successes)
    exact_successes = Int(stats.exact_successes)
    return (horizon_hours = horizon, windows = n_windows, window_hours = window_hours,
        physical_units = Int(result.physical_units), status = String(result.status),
        total_cost = Float64(result.total_cost), pcm_runtime_sec = total_runtime,
        caller_wall_sec = wall, cluster_attempts = cluster_stats === nothing ? 0 : Int(cluster_stats.attempts),
        cluster_successes = cluster_stats === nothing ? 0 : Int(cluster_stats.successes),
        cluster_fallbacks = cluster_stats === nothing ? 0 : Int(cluster_stats.fallbacks),
        fast_calls = fast_calls, fast_successes = fast_successes, fast_failures = fast_calls - fast_successes,
        fast_time_sec = fast_time, fast_time_share_pct = 100.0 * fast_time / total_runtime,
        fast_mean_call_ms = fast_calls > 0 ? 1000.0 * fast_time / fast_calls : 0.0,
        exact_calls = exact_calls, exact_successes = exact_successes, exact_failures = exact_calls - exact_successes,
        exact_time_sec = exact_time, exact_time_share_pct = 100.0 * exact_time / total_runtime,
        exact_mean_call_ms = exact_calls > 0 ? 1000.0 * exact_time / exact_calls : 0.0,
        disaggregation_calls = fast_calls + exact_calls, disaggregation_successes = fast_successes + exact_successes,
        disaggregation_time_sec = disagg_time, disaggregation_time_share_pct = 100.0 * disagg_time / total_runtime,
        fast_share_of_disaggregation_pct = disagg_time > 0 ? 100.0 * fast_time / disagg_time : 0.0,
        exact_share_of_disaggregation_pct = disagg_time > 0 ? 100.0 * exact_time / disagg_time : 0.0)
end

function _warmup_exact_path(data_file::String, window_hours::Int, network_constraints::Bool)
    d = ModuleUnitCommitmentToolkit.load_pcm_excel_data(; data_file = data_file, network_constraints = network_constraints)
    clusters = ModuleUnitCommitmentToolkit.build_similar_pcm_clusters(d.units; require_same_bus = network_constraints)
    physical = ModuleUnitCommitmentToolkit._pcm_physical_units(clusters, d.units)
    schedules = [ModuleUnitCommitmentToolkit.ClusterSchedule(; cluster = c.id, commitment = zeros(Int, window_hours),
                     startup = zeros(Int, window_hours), shutdown = zeros(Int, window_hours),
                     power = zeros(Float64, window_hours), reserve = zeros(Float64, window_hours)) for c in clusters]
    net = ModuleUnitCommitmentToolkit.NetworkData(; buses = collect(1:d.NB), ptdf = zeros(Float64, 0, d.NB),
        line_limits = Float64[], fixed_injection = zeros(Float64, d.NB, window_hours))
    started = time()
    ModuleUnitCommitmentToolkit.solve_exact_unit_disaggregation(
        schedules, physical; network_data = net, optimizer = ModuleUnitCommitmentToolkit.default_uc_optimizer(),
        tolerance = 1e-7, diagnose_counts = false)
    return time() - started
end

function write_report(path::AbstractString, rows::DataFrame; data_file, solver, window_hours,
        load_profile, network_constraints, performance_mode, solver_time_limit)
    open(path, "w") do io
        println(io, "# 不同时间尺度 PCM 求解中的内置解群技术统计\n")
        println(io, "- 输入算例：`$(data_file)`")
        println(io, "- 求解器：`$(solver)`")
        println(io, "- PCM 方法：`clustered`（真实聚类主问题 + 内置解群证书；失败窗口按现有逻辑回退标准单机 SCUC）")
        println(io, "- 滚动窗口：$(window_hours) h（固定无交叠）")
        println(io,
            "- 单窗求解时限（`PCM_SOLVER_TIME_LIMIT_SECONDS`）：`$(isempty(solver_time_limit) ? "未设置/默认" : solver_time_limit * " s")`")
        println(io, "- 负荷场景：`$(load_profile)`；网络约束：`$(network_constraints)`；性能模式：`$(performance_mode)`")
        println(io, "- 运行时间占比分母：该时间尺度完整 PCM 运行的 `runtime_seconds`（包含主问题、解群、回退与滚动推进）\n")
        println(io, "## 汇总结果\n")
        println(io,
            "| 时间尺度(h) | 窗口数 | PCM总时间(s) | 聚类尝试/成功/回退 | 快速解群被调 | 快速解群成功 | 快速解群时间(s) | 快速解群占全部时间 | 精确解群被调 | 精确解群成功 | 精确解群时间(s) | 精确解群占全部时间 | 解群合计占全部时间 |")
        println(io, "|---:|---:|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
        for row in eachrow(rows)
            @printf(io, "| %d | %d | %.4f | %d/%d/%d | %d | %d | %.4f | %.3f%% | %d | %d | %.4f | %.3f%% | %.3f%% |\n",
                row.horizon_hours, row.windows, row.pcm_runtime_sec, row.cluster_attempts,
                row.cluster_successes, row.cluster_fallbacks, row.fast_calls, row.fast_successes,
                row.fast_time_sec, row.fast_time_share_pct, row.exact_calls, row.exact_successes,
                row.exact_time_sec, row.exact_time_share_pct, row.disaggregation_time_share_pct)
        end
        println(io, "\n## 统计口径\n")
        println(io, "- 快速路径（`solve_unit_disaggregation`）：匿名驻留路径分配 + 固定整数轨迹的连续调度 LP（必要时含诊断重调度）。")
        println(io,
            "- 精确路径（`solve_exact_unit_disaggregation`）：簇内精确 MILP 证书；严格计数模型失败时可能再调用一次偏差归因模型，两次调用均计入被调次数，只有可行结果计入成功次数。")
        println(io, "- 时间按函数调用前后 `time_ns()` 累加；占比按对应时间尺度完整 PCM 运行时间折算。")
        return println(io, "- `cluster_attempts/successes/fallbacks` 为聚类主问题尝试、成功和回退标准单机的窗口计数。")
    end
    return path
end

function main(;
        data_file = abspath(get(ENV, "PCM_STATS_DATA_FILE", joinpath(PROJECT_ROOT, "data", "data_118_clustered_pcm.xlsx"))),
        window_hours = parse(Int, get(ENV, "PCM_STATS_WINDOW_HOURS", "24")),
        horizons = parse_horizons(get(ENV, "PCM_STATS_HORIZONS", "72,168,720,8760"); window_hours = window_hours),
        load_profile = lowercase(strip(get(ENV, "PCM_LOAD_PROFILE", "baseline"))),
        network_constraints = get(ENV, "PCM_NETWORK_CONSTRAINTS", "0") in ("1", "true", "yes", "on"),
        performance_mode = lowercase(strip(get(ENV, "PCM_PERFORMANCE_MODE", "fast"))),
        output_root = abspath(get(ENV,
            "PCM_STATS_OUTPUT",
            joinpath(PROJECT_ROOT, "output", string("pcm_disaggregation_stats_", Dates.format(now(), "yyyymmdd_HHMMSS")))),),
        warmup = lowercase(strip(get(ENV, "PCM_STATS_WARMUP", "true"))) in ("1", "true", "yes", "on"))
    isfile(data_file) || error("Input file not found: $data_file")
    isfile(data_file) && (ENV["MODULE_UC_DATA_FILE"] = data_file)
    haskey(ENV, "PCM_SOLVER_THREADS") || (ENV["PCM_SOLVER_THREADS"] = string(min(Sys.CPU_THREADS, 8)))
    haskey(ENV, "PCM_SOLVER_TIME_LIMIT_SECONDS") || (ENV["PCM_SOLVER_TIME_LIMIT_SECONDS"] = "60")
    mkpath(output_root)

    if warmup
        warm_started = time()
        warm_cfg = PCMConfig(window_hours = window_hours, intervals = 1, load_profile = load_profile,
            performance_mode = performance_mode, network_constraints = network_constraints, data_file = data_file)
        run_pcm(:clustered; cfg = warm_cfg)
        exact_warm = _warmup_exact_path(data_file, window_hours, network_constraints)
        println("Warmup (one $(window_hours) h clustered PCM window + exact path compile) completed in $(round(time() - warm_started; digits = 2)) s (exact warmup $(round(exact_warm; digits = 2)) s)",)
    end

    rows = NamedTuple[]
    for horizon in horizons
        n_windows = horizon ÷ window_hours
        println("\n=== PCM horizon $(horizon) h ($(n_windows) windows × $(window_hours) h) ===")
        row = _run_one_horizon(horizon, window_hours, data_file, load_profile, network_constraints, performance_mode)
        push!(rows, row)
        @printf("  PCM runtime %.3f s | fast: %d calls, %d ok, %.4f s (%.3f%%) | exact: %d calls, %d ok, %.4f s (%.3f%%) | disagg share %.3f%%\n",
            row.pcm_runtime_sec, row.fast_calls, row.fast_successes, row.fast_time_sec,
            row.fast_time_share_pct, row.exact_calls, row.exact_successes,
            row.exact_time_sec, row.exact_time_share_pct, row.disaggregation_time_share_pct)
    end

    summary = DataFrame(rows)
    csv_path = joinpath(output_root, "pcm_disaggregation_stats.csv")
    report_path = joinpath(output_root, "pcm_disaggregation_stats.md")
    CSV.write(csv_path, summary)
    solver = if isdefined(ModuleUnitCommitmentToolkit, :pcm_solver_name)
        ModuleUnitCommitmentToolkit.pcm_solver_name()
    else
        get(ENV, "PCM_SOLVER", "unknown")
    end
    write_report(report_path, summary; data_file = data_file, solver = solver, window_hours = window_hours,
        load_profile = load_profile, network_constraints = network_constraints,
        performance_mode = performance_mode, solver_time_limit = get(ENV, "PCM_SOLVER_TIME_LIMIT_SECONDS", ""))
    println("\nCSV: $(csv_path)")
    println("Report: $(report_path)")
    return summary
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
