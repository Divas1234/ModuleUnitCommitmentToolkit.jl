#!/usr/bin/env julia
"""
Scientific-style figures for multi-horizon disaggregation timing stress results
(解群技术多时间尺度性能对比制图).

Reads `output/stress_disaggregation_20260616/summary.csv` by default (documented
2026-06-16 measurements) and writes PNG (300 dpi) + PDF figures into
`output/stress_disaggregation_20260616/figures`, plus a Chinese summary report.
"""

using CSV
using DataFrames
using Plots
using Printf

const PROJECT_ROOT = dirname(dirname(dirname(@__DIR__)))
const DEFAULT_ROOT = joinpath(PROJECT_ROOT, "output", "stress_disaggregation_20260616")
const DEFAULT_CSV = joinpath(DEFAULT_ROOT, "summary.csv")
const DEFAULT_OUT = joinpath(DEFAULT_ROOT, "figures")
const DEFAULT_REPORT = joinpath(DEFAULT_ROOT, "report_summary.md")

const METHOD_ORDER = ["lp_fixed_global", "lp_fixed_cluster", "lp_relaxed_joint", "exact_self_balancing"]
const METHOD_SHORT = Dict("lp_fixed_global" => "Global LP", "lp_fixed_cluster" => "Cluster LP",
    "lp_relaxed_joint" => "Relaxed LP", "exact_self_balancing" => "Exact MILP")
const METHOD_COLORS = Dict(
    "lp_fixed_global" => RGB(0 / 255, 114 / 255, 178 / 255), "lp_fixed_cluster" => RGB(0 / 255, 158 / 255, 115 / 255),
    "lp_relaxed_joint" => RGB(230 / 255, 159 / 255, 0 / 255),
    "exact_self_balancing" => RGB(213 / 255, 94 / 255, 0 / 255))
const C_GRID = RGB(210 / 255, 210 / 255, 210 / 255)

gr()

function sci_theme!()
    return default(fontfamily = "sans-serif", guidefontsize = 10, tickfontsize = 9, legendfontsize = 8,
        titlefontsize = 11, linewidth = 2.0, markersize = 5.5, grid = true, gridalpha = 0.35,
        gridlinewidth = 0.45, gridcolor = C_GRID, framestyle = :box, dpi = 300)
end

function ensure_summary_csv(csv_path::AbstractString)
    isfile(csv_path) && return csv_path
    mkpath(dirname(csv_path))
    open(csv_path, "w") do io
        println(io,
            "horizon_hours,windows,method,method_label,total_time_sec,mean_window_time_ms,median_window_time_ms,max_window_time_ms,feasible_windows,speedup_vs_lp_fixed_global")
        rows = [(72, 3, "lp_fixed_global", "fixed global LP", 0.1281, 42.703, 32.745, 65.142, 3, 1.000),
            (72, 3, "lp_fixed_cluster", "fixed cluster LP", 0.1570, 52.317, 52.406, 54.295, 3, 0.816),
            (72, 3, "lp_relaxed_joint", "relaxed joint LP", 0.5250, 175.007, 167.202, 191.295, 3, 0.244),
            (72, 3, "exact_self_balancing", "exact self-balancing", 0.4905, 163.492, 153.959, 184.846, 3, 0.261),
            (168, 7, "lp_fixed_global", "fixed global LP", 0.2850, 40.709, 32.745, 65.142, 7, 1.000),
            (168, 7, "lp_fixed_cluster", "fixed cluster LP", 0.4609, 65.842, 54.295, 87.073, 7, 0.618),
            (168, 7, "lp_relaxed_joint", "relaxed joint LP", 1.1006, 157.233, 154.221, 191.295, 7, 0.259),
            (168, 7, "exact_self_balancing", "exact self-balancing", 1.1499, 164.275, 153.959, 184.846, 7, 0.248),
            (720, 30, "lp_fixed_global", "fixed global LP", 1.0335, 34.449, 30.679, 65.142, 30, 1.000),
            (720, 30, "lp_fixed_cluster", "fixed cluster LP", 1.7307, 57.689, 50.681, 88.459, 30, 0.597),
            (720, 30, "lp_relaxed_joint", "relaxed joint LP", 4.3790, 145.967, 146.607, 191.295, 30, 0.236),
            (720, 30, "exact_self_balancing", "exact self-balancing", 4.8217, 160.723, 163.342, 184.846, 30, 0.214),
            (8760, 365, "lp_fixed_global", "fixed global LP", 12.1679, 33.337, 29.160, 67.565, 365, 1.000),
            (8760, 365, "lp_fixed_cluster", "fixed cluster LP", 19.6588, 53.860, 48.950, 94.945, 365, 0.619),
            (8760, 365, "lp_relaxed_joint", "relaxed joint LP", 48.9682, 134.159, 136.323, 191.295, 365, 0.248),
            (8760, 365, "exact_self_balancing", "exact self-balancing", 55.9210, 153.208, 150.022, 287.344, 365, 0.218)]
        for r in rows
            @printf(io, "%d,%d,%s,%s,%.4f,%.3f,%.3f,%.3f,%d,%.3f\n", r[1],
                r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9], r[10])
        end
    end
    return csv_path
end

function load_summary(csv_path::AbstractString)
    ensure_summary_csv(csv_path)
    df = CSV.read(csv_path, DataFrame)
    required = [:horizon_hours, :windows, :method, :total_time_sec,
        :mean_window_time_ms, :feasible_windows, :speedup_vs_lp_fixed_global]
    for col in required
        col in propertynames(df) || error("Missing column $(col) in $(csv_path)")
    end
    df.method = String.(df.method)
    sort!(df, [:horizon_hours, :method])
    return df
end

function horizons(df::DataFrame)
    return sort(unique(Int.(df.horizon_hours)))
end

function horizon_xtick(df::DataFrame)
    hs = horizons(df)
    labels = String[]
    for h in hs
        w = only(unique(df.windows[df.horizon_hours .== h]))
        push!(labels, @sprintf("%d h\n(%d win)", h, w))
    end
    return (collect(1:length(hs)), labels)
end

function series_for(df::DataFrame, method::AbstractString, col::Symbol)
    hs = horizons(df)
    vals = Float64[]
    for h in hs
        rows = df[(df.horizon_hours .== h) .& (df.method .== method), :]
        isempty(rows) && error("Missing $(method) at horizon=$(h)")
        push!(vals, Float64(only(rows[!, col])))
    end
    return vals
end

function save_pair(fig, outdir::AbstractString, stem::AbstractString)
    savefig(fig, joinpath(outdir, stem * ".png"))
    savefig(fig, joinpath(outdir, stem * ".pdf"))
    return nothing
end

function plot_fig1_total_runtime(df::DataFrame, outdir::String)
    x, labels = horizon_xtick(df)
    p = plot(; xlabel = "Scheduling horizon", ylabel = "Total disaggregation time (s)",
        xticks = (x, labels), legend = :topleft, size = (980, 560), left_margin = 7Plots.mm,
        bottom_margin = 8Plots.mm, ylims = (0, maximum(df.total_time_sec) * 1.15))
    for method in METHOD_ORDER
        y = series_for(df, method, :total_time_sec)
        plot!(p, x, y; seriestype = :line, markershape = :circle, color = METHOD_COLORS[method],
            label = METHOD_SHORT[method], linewidth = 2.2, markersize = 6)
    end
    plot!(p; plot_title = "Total disaggregation runtime across horizons", plot_titlefontsize = 12)
    save_pair(p, outdir, "fig1_total_runtime_by_horizon")
    return p
end

function plot_fig2_mean_window_time(df::DataFrame, outdir::String)
    x, labels = horizon_xtick(df)
    n_methods = length(METHOD_ORDER)
    group_width = 0.78
    bar_width = group_width / n_methods
    ymax = maximum(df.mean_window_time_ms) * 1.22

    p = plot(; xlabel = "Scheduling horizon", ylabel = "Mean window time (ms)",
        xticks = (x, labels), legend = :topright, size = (980, 560), left_margin = 7Plots.mm,
        bottom_margin = 8Plots.mm, ylims = (0, ymax), xlims = (0.4, length(x) + 0.6))
    for (i, method) in enumerate(METHOD_ORDER)
        y = series_for(df, method, :mean_window_time_ms)
        offset = (i - (n_methods + 1) / 2) * bar_width
        xi = x .+ offset
        bar!(p, xi, y; bar_width = bar_width * 0.92, color = METHOD_COLORS[method],
            linecolor = METHOD_COLORS[method], label = METHOD_SHORT[method])
    end
    plot!(p; plot_title = "Per-window mean disaggregation time by method", plot_titlefontsize = 12)
    save_pair(p, outdir, "fig2_mean_window_time_by_horizon")
    return p
end

function plot_fig3_speedup(df::DataFrame, outdir::String)
    x, labels = horizon_xtick(df)
    p = plot(; xlabel = "Scheduling horizon", ylabel = "Speedup vs global fixed-path LP (×)", xticks = (x, labels),
        legend = :bottomleft, size = (980, 560), left_margin = 7Plots.mm, bottom_margin = 8Plots.mm, ylims = (0, 1.15))
    hline!(p, [1.0]; color = :gray, linestyle = :dash, linewidth = 1.2, label = "Baseline = 1.0×")
    for method in METHOD_ORDER
        y = series_for(df, method, :speedup_vs_lp_fixed_global)
        plot!(p, x, y; seriestype = :line, markershape = :diamond, color = METHOD_COLORS[method],
            label = METHOD_SHORT[method], linewidth = 2.2, markersize = 6)
    end
    plot!(p; plot_title = "Relative speedup versus lp_fixed_global", plot_titlefontsize = 12)
    save_pair(p, outdir, "fig3_speedup_vs_global_lp")
    return p
end

function write_report(df::DataFrame, report_path::AbstractString; figures_dir::AbstractString)
    mkpath(dirname(report_path))
    hs = horizons(df)
    open(report_path, "w") do io
        println(io, "# 解群技术多时间尺度性能对比（梳理）")
        println(io)
        println(io, "- 数据来源：`docs/benchmarks/stress_disaggregation_horizon_timing.md`（2026-06-16 实测）")
        println(io, "- 滚动窗口：24 h 无交叠；时段 = $(join(string.(hs) .* " h", " / "))")
        println(io, "- 对比方法：`lp_fixed_global` / `lp_fixed_cluster` / `lp_relaxed_joint` / `exact_self_balancing`")
        println(io, "- 图件目录：`$(figures_dir)`")
        println(io)
        println(io, "## 关键结论")
        println(io)
        println(io, "1. 四种解群技术的累计耗时随总调度时段近似线性增长；8760 h（365 窗）全部可行。")
        println(io, "2. `lp_fixed_global` 始终最快：8760 h 累计约 12.17 s，适合作为生产快速路径。")
        println(io, "3. `lp_fixed_cluster` 总耗时约为全局 LP 的 1.6×（8760 h：19.66 / 12.17 ≈ 1.62）。")
        println(io, "4. `lp_relaxed_joint` 与 `exact_self_balancing` 接近，约为全局 LP 的 4×（8760 h：48.97 s / 55.92 s）。")
        println(io, "5. 单窗均值耗时基本不随总时段膨胀，说明扩展主要由窗口数量驱动。")
        println(io)
        println(io, "## 汇总表")
        println(io)
        println(io, "| 调度时段(h) | 窗口数 | 解群技术 | 总耗时(s) | 单窗均值(ms) | 可行窗口 | 相对全局LP加速 |")
        println(io, "|---:|---:|---|---:|---:|---:|---:|")
        method_rank = Dict(m => i for (i, m) in enumerate(METHOD_ORDER))
        order_idx = sortperm(collect(1:nrow(df)); by = i -> (
            Int(df.horizon_hours[i]), get(method_rank, String(df.method[i]), 999)))
        for i in order_idx
            row = df[i, :]
            @printf(io, "| %d | %d | `%s` | %.4f | %.3f | %d/%d | %.3fx |\n", row.horizon_hours,
                row.windows, row.method, row.total_time_sec, row.mean_window_time_ms,
                row.feasible_windows, row.windows, row.speedup_vs_lp_fixed_global)
        end
        println(io)
        println(io, "## 图件")
        println(io)
        println(io, "- `fig1_total_runtime_by_horizon.png/.pdf`：总解群耗时随时段变化")
        println(io, "- `fig2_mean_window_time_by_horizon.png/.pdf`：单窗均值耗时对比")
        return println(io, "- `fig3_speedup_vs_global_lp.png/.pdf`：相对 `lp_fixed_global` 加速比")
    end
    return report_path
end

function main(; csv_path = abspath(get(ENV, "PCM_STRESS_SUMMARY_CSV", DEFAULT_CSV)),
        outdir = abspath(get(ENV, "PCM_STRESS_FIG_DIR", DEFAULT_OUT)),
        report_path = abspath(get(ENV, "PCM_STRESS_REPORT", DEFAULT_REPORT)))
    df = load_summary(csv_path)
    mkpath(outdir)
    sci_theme!()
    plot_fig1_total_runtime(df, outdir)
    plot_fig2_mean_window_time(df, outdir)
    plot_fig3_speedup(df, outdir)
    write_report(df, report_path; figures_dir = outdir)
    println("Summary CSV : $(csv_path)")
    println("Figures     : $(outdir)")
    println("Report      : $(report_path)")
    return outdir
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
