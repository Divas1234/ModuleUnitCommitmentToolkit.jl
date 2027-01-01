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
    isfile(csv_path) ||
        error("Summary CSV not found: $csv_path. Run tools/pcm/stress/run_disaggregation_stress.jl first; plotting never fabricates benchmark data.")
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
    speedup_max = maximum(Float64.(df.speedup_vs_lp_fixed_global); init = 1.0)
    p = plot(; xlabel = "Scheduling horizon", ylabel = "Speedup vs global fixed-path LP (×)", xticks = (x, labels),
        legend = :bottomleft, size = (980, 560), left_margin = 7Plots.mm, bottom_margin = 8Plots.mm,
        ylims = (0, max(1.15, speedup_max * 1.15)))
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
    max_h = maximum(hs)
    max_df = df[df.horizon_hours .== max_h, :]
    fastest = max_df[argmin(Float64.(max_df.total_time_sec)), :]
    all_feasible = all(Int.(df.feasible_windows) .== Int.(df.windows))
    base_idx = findfirst(String.(max_df.method) .== "lp_fixed_global")
    ratio_text = if base_idx !== nothing
        base_t = Float64(max_df[base_idx, :total_time_sec])
        join(["`$(r.method)` $(round(base_t / max(Float64(r.total_time_sec), eps()); digits = 2))×"
              for r in eachrow(max_df)], "、")
    else
        "无 `lp_fixed_global` 基准"
    end
    open(report_path, "w") do io
        println(io, "# 解群技术多时间尺度性能对比（梳理）")
        println(io)
        println(io, "- 数据来源：所读取的 `summary.csv`（由 `run_disaggregation_stress.jl` 生成）")
        println(io, "- 滚动窗口：24 h 无交叠；时段 = $(join(string.(hs) .* " h", " / "))")
        println(io, "- 对比方法：$(join(["`$(m)`" for m in sort(unique(String.(df.method)))], " / "))")
        println(io, "- 图件目录：`$(figures_dir)`")
        println(io)
        println(io, "## 关键结论（由数据动态计算）")
        println(io)
        println(io, "1. 数据覆盖 $(length(hs)) 个调度时段、$(length(unique(String.(df.method)))) 种解群技术；全部记录的可行窗口比例均为 100%：$(all_feasible ? "是" : "否")。")
        println(io, "2. 在 $(max_h) h（$(Int(fastest.windows)) 窗）下最快方法为 `$(fastest.method)`，累计耗时 $(round(Float64(fastest.total_time_sec); digits = 4)) s。")
        println(io, "3. 相对 `lp_fixed_global` 的累计耗时加速比（$(max_h) h）：$(ratio_text)。")
        mean_fast = Float64(fastest.mean_window_time_ms)
        println(io, "4. 最快方法的单窗均值耗时为 $(round(mean_fast; digits = 3)) ms；扩展主要随窗口数增加。")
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
