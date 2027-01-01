#!/usr/bin/env julia
"""
Scientific-style figures for the multi-horizon clustered PCM disaggregation
statistics (真实 PCM 多时间尺度解群统计绘图).

Reads `output/pcm_disaggregation_stats_5s_final_fixed/pcm_disaggregation_stats.csv`
by default and writes PNG (300 dpi) + PDF figures into `output/.../figures`.
"""

using CSV
using DataFrames
using Plots
using Printf

const PROJECT_ROOT = dirname(dirname(dirname(@__DIR__)))
const DEFAULT_CSV = joinpath(PROJECT_ROOT, "output", "pcm_disaggregation_stats_5s_final_fixed", "pcm_disaggregation_stats.csv")
const DEFAULT_OUT = joinpath(PROJECT_ROOT, "output", "pcm_disaggregation_stats_5s_final_fixed", "figures")

gr()
const C_FAST = RGB(0 / 255, 114 / 255, 178 / 255)
const C_EXACT = RGB(213 / 255, 94 / 255, 0 / 255)
const C_FALLBACK = RGB(150 / 255, 150 / 255, 150 / 255)
const C_TOTAL = RGB(0 / 255, 0 / 255, 0 / 255)
const C_GRID = RGB(210 / 255, 210 / 255, 210 / 255)

function sci_theme!()
    return default(fontfamily = "sans-serif", guidefontsize = 10, tickfontsize = 9, legendfontsize = 8,
        titlefontsize = 11, linewidth = 2.0, markersize = 5.5, grid = true, gridalpha = 0.35,
        gridlinewidth = 0.45, gridcolor = C_GRID, framestyle = :box, dpi = 300)
end

function horizon_labels(df::DataFrame)
    return [@sprintf("%d h\n(%d win)", row.horizon_hours, row.windows) for row in eachrow(df)]
end

function annotate_bars!(p, x, y; fmt = "%.2f", dy = 0.02, yspan = maximum(y) * 1.0, color = :black, fontsize = 8)
    formatter = Printf.Format(fmt)
    for (xi, yi) in zip(x, y)
        annotate!(p, xi, yi + dy * max(yspan, 1.0), text(
            Printf.format(formatter, yi), fontsize, color, :center, :bottom, rotation = 0))
    end
    return p
end

function plot_fig1_overview(df::DataFrame, outdir::String)
    x = collect(1:nrow(df))
    labels = horizon_labels(df)
    xt = (x, labels)
    n_h = nrow(df)
    share_max = max(maximum(Float64.(df.fast_time_share_pct); init = 0.0),
        maximum(Float64.(df.exact_time_share_pct); init = 0.0),
        maximum(Float64.(df.disaggregation_time_share_pct); init = 0.0), 0.1)

    # (a) Disaggregation runtime share of the full PCM runtime
    p1 = bar(
        x .- 0.25, df.fast_time_share_pct; bar_width = 0.23, color = C_FAST, label = "Fast path", legend = :topright,
        title = "(a) Share of full PCM runtime", ylabel = "Share of PCM runtime (%)", xticks = xt,
        xlims = (0.4, n_h + 0.6))
    bar!(p1, x, df.exact_time_share_pct; bar_width = 0.23, color = C_EXACT, label = "Exact path")
    bar!(p1, x .+ 0.25, df.disaggregation_time_share_pct; bar_width = 0.23,
        color = C_TOTAL, label = "Disaggregation total")
    annotate_bars!(p1, x .- 0.25, df.fast_time_share_pct; fmt = "%.2f", dy = 0.04, yspan = share_max, fontsize = 7)
    annotate_bars!(p1, x, df.exact_time_share_pct; fmt = "%.2f", dy = 0.04, yspan = share_max, fontsize = 7)
    annotate_bars!(p1, x .+ 0.25, df.disaggregation_time_share_pct; fmt = "%.2f", dy = 0.04, yspan = share_max, fontsize = 7)
    plot!(p1; ylims = (0, share_max * 1.25))

    # (b) Mean runtime per disaggregation call
    call_max = max(maximum(Float64.(df.fast_mean_call_ms); init = 0.0),
        maximum(Float64.(df.exact_mean_call_ms); init = 0.0), 1.0)
    p2 = bar(
        x .- 0.18, df.fast_mean_call_ms; bar_width = 0.33, color = C_FAST, label = "Fast path", legend = :topright,
        title = "(b) Mean runtime per call", ylabel = "Mean call time (ms)", xticks = xt, xlims = (0.4, n_h + 0.6))
    bar!(p2, x .+ 0.18, df.exact_mean_call_ms; bar_width = 0.33, color = C_EXACT, label = "Exact path")
    annotate_bars!(p2, x .- 0.18, df.fast_mean_call_ms; fmt = "%.0f", dy = 0.02, yspan = call_max, fontsize = 7)
    annotate_bars!(p2, x .+ 0.18, df.exact_mean_call_ms; fmt = "%.0f", dy = 0.02, yspan = call_max, fontsize = 7)
    plot!(p2; ylims = (0, call_max * 1.25))

    # (c) PCM runtime vs number of rolling windows (log-scale x)
    windows = Float64.(df.windows)
    runtime = Float64.(df.pcm_runtime_sec)
    win_min, win_max = extrema(windows)
    run_max = maximum(runtime; init = 1.0)
    tick_vals = collect(windows)
    tick_labels = [@sprintf("%d\n%d h", Int(round(w)), Int(h))
                   for (w, h) in zip(df.windows, df.horizon_hours)]
    p3 = plot(
        windows, runtime; seriestype = :scatter, color = C_TOTAL, markersize = 6.5, markershape = :circle, label = "",
        title = "(c) PCM runtime scaling", xlabel = "Number of rolling windows", ylabel = "Full PCM runtime (s)",
        xscale = :log10, xticks = (tick_vals, tick_labels),
        xlims = (win_min / 1.35, win_max * 1.35), ylims = (0, run_max * 1.18), legend = false)
    plot!(p3, windows, runtime; seriestype = :line, color = C_TOTAL, linewidth = 1.4, label = "")
    for (xi, yi) in zip(windows, runtime)
        annotate!(p3, xi, yi + run_max * 0.08, text(@sprintf("%.1f s", yi), 8, :black, :center, :bottom))
    end

    # (d) Composition of disaggregation time (fast vs exact)
    fast_share = Float64.(df.fast_share_of_disaggregation_pct)
    exact_share = Float64.(df.exact_share_of_disaggregation_pct)
    comp_max = max(maximum(fast_share .+ exact_share; init = 100.0), 1.0)
    p4 = bar(x, fast_share; bar_width = 0.58, color = C_FAST, label = "Fast path",
        title = "(d) Composition of disaggregation time", ylabel = "Share of disaggregation time (%)",
        xticks = xt, xlims = (0.4, n_h + 0.6), ylims = (0, comp_max * 1.2))
    bar!(p4, x, exact_share; bar_width = 0.58, bottom = fast_share, color = C_EXACT, label = "Exact path")
    for (i, (fs, es)) in enumerate(zip(fast_share, exact_share))
        if fs > 10
            annotate!(p4, i, fs / 2, text(@sprintf("%.1f%%", fs), 7, :white, :center))
        end
        if es > 10
            annotate!(p4, i, fs + es / 2, text(@sprintf("%.1f%%", es), 7, :white, :center))
        end
    end
    plot!(p4; legend = :topright)

    fig = plot(p1, p2, p3, p4; layout = (2, 2), size = (1180, 820),
        plot_title = "Built-in disaggregation performance of clustered PCM across scheduling horizons",
        plot_titlefontsize = 12, margin = 6Plots.mm, left_margin = 7Plots.mm)
    savefig(fig, joinpath(outdir, "fig1_pcm_disaggregation_overview.png"))
    savefig(fig, joinpath(outdir, "fig1_pcm_disaggregation_overview.pdf"))
    return fig
end

function plot_fig2_window_resolution(df::DataFrame, outdir::String)
    x = collect(1:nrow(df))
    labels = horizon_labels(df)
    fast_success = Int.(df.fast_successes)
    exact_success = Int.(df.exact_successes)
    fallback = Int.(df.cluster_fallbacks)
    totals = fast_success .+ exact_success .+ fallback

    fast_pct = 100 .* fast_success ./ totals
    exact_pct = 100 .* exact_success ./ totals
    fallback_pct = 100 .* fallback ./ totals

    n_h = nrow(df)
    pct_max = max(maximum(fast_pct .+ exact_pct .+ fallback_pct; init = 100.0), 100.0)
    p = bar(x, fast_pct; bar_width = 0.58, color = C_FAST, label = "Fast-path success",
        title = "(a) Resolution of clustered PCM windows across horizons", ylabel = "Share of windows (%)",
        xlabel = "Scheduling horizon", xticks = (x, labels), xlims = (0.45, n_h + 0.55),
        ylims = (0, pct_max * 1.18), legend = :top)
    bar!(p, x, exact_pct; bar_width = 0.58, bottom = fast_pct, color = C_EXACT, label = "Exact-path resolution")
    bar!(p, x, fallback_pct; bar_width = 0.58, bottom = fast_pct .+ exact_pct,
        color = C_FALLBACK, label = "Single-unit fallback")

    for i in x
        fs, es, fb = fast_pct[i], exact_pct[i], fallback_pct[i]
        if fs > 12
            annotate!(p, i, fs / 2, text(@sprintf("%d\n%.1f%%", fast_success[i], fs), 7, :white, :center))
        end
        if es > 12
            annotate!(p, i, fs + es / 2, text(@sprintf("%d\n%.1f%%", exact_success[i], es), 7, :white, :center))
        end
        if fb > 3
            annotate!(p, i + 0.37, fs + es + fb / 2, text(@sprintf("%d (%.1f%%)", fallback[i], fb), 7, :black, :left))
        end
        annotate!(p, i, pct_max * 1.02, text(@sprintf("n = %d", totals[i]), 8, :black, :center))
    end

    # Inset-style companion: absolute window counts
    total_max = max(maximum(totals; init = 1), 1)
    p2 = bar(x, fast_success; bar_width = 0.58, color = C_FAST, label = "Fast-path success",
        title = "(b) Absolute number of windows", ylabel = "Number of PCM windows", xlabel = "Scheduling horizon",
        xticks = (x, labels), xlims = (0.45, n_h + 0.55), ylims = (0, total_max * 1.22), legend = :topleft)
    bar!(
        p2, x, exact_success; bar_width = 0.58, bottom = fast_success, color = C_EXACT, label = "Exact-path resolution")
    bar!(p2, x, fallback; bar_width = 0.58, bottom = fast_success .+ exact_success,
        color = C_FALLBACK, label = "Single-unit fallback")
    for i in x
        annotate!(p2, i, totals[i] + maximum(totals) * 0.025, text(
            @sprintf("%d", totals[i]), 8, :black, :center, :bottom))
    end

    fig = plot(p, p2; layout = (1, 2), size = (1180, 500), margin = 6Plots.mm, left_margin = 7Plots.mm,
        plot_title = "Clustered PCM window outcomes and disaggregation coverage", plot_titlefontsize = 12)
    savefig(fig, joinpath(outdir, "fig2_window_resolution.png"))
    savefig(fig, joinpath(outdir, "fig2_window_resolution.pdf"))
    return fig
end

function plot_fig3_workload(df::DataFrame, outdir::String)
    x = collect(1:nrow(df))
    labels = horizon_labels(df)
    n_h = nrow(df)
    time_max = max(maximum(Float64.(df.fast_time_sec) .+ Float64.(df.exact_time_sec); init = 1.0), 0.1)

    # (a) Accumulated disaggregation runtime by technique
    p1 = bar(x .- 0.18, Float64.(df.fast_time_sec); bar_width = 0.33, color = C_FAST, label = "Fast path",
        title = "(a) Disaggregation runtime by technique", ylabel = "Accumulated call time (s)",
        xlabel = "Scheduling horizon", xticks = (x, labels), xlims = (0.45, n_h + 0.55),
        ylims = (0, time_max * 1.25), legend = :topleft)
    bar!(p1, x .+ 0.18, Float64.(df.exact_time_sec); bar_width = 0.33, color = C_EXACT, label = "Exact path")
    for i in x
        fast_t = Float64(df.fast_time_sec[i])
        exact_t = Float64(df.exact_time_sec[i])
        annotate!(p1, i - 0.18, fast_t + time_max * 0.03, text(@sprintf("%.2f", fast_t), 7, :black, :center, :bottom))
        annotate!(p1, i + 0.18, exact_t + time_max * 0.03, text(@sprintf("%.2f", exact_t), 7, :black, :center, :bottom))
        annotate!(p1, i, max(fast_t, exact_t) + time_max * 0.16, text(
            @sprintf("total %.2f s", fast_t + exact_t), 7, :black, :center, :bottom))
    end
    plot!(p1; ylims = (0, time_max * 1.35))

    # (b) Invocation and success counts (log scale)
    counts_fast_calls = Float64.(df.fast_calls)
    counts_fast_succ = Float64.(df.fast_successes)
    counts_exact_calls = Float64.(df.exact_calls)
    counts_exact_succ = Float64.(df.exact_successes)
    count_max = max(maximum(vcat(counts_fast_calls, counts_exact_calls); init = 1.0), 1.0)
    count_min = max(minimum(vcat(counts_fast_calls, counts_exact_calls, counts_fast_succ, counts_exact_succ);
        init = 1.0), 0.5)
    p2 = plot(x, counts_fast_calls; seriestype = :line, color = C_FAST, markershape = :circle, label = "Fast calls",
        title = "(b) Invocation and success counts", ylabel = "Count (log scale)", xlabel = "Scheduling horizon",
        xticks = (x, labels), xlims = (0.6, n_h + 0.75), yscale = :log10,
        ylims = (max(0.1, count_min * 0.8), count_max * 2.0), legend = :topleft)
    plot!(p2, x, counts_fast_succ; seriestype = :line, color = C_FAST,
        linestyle = :dash, markershape = :square, label = "Fast successes")
    plot!(
        p2, x, counts_exact_calls; seriestype = :line, color = C_EXACT, markershape = :utriangle, label = "Exact calls")
    plot!(p2, x, counts_exact_succ; seriestype = :line, color = C_EXACT,
        linestyle = :dash, markershape = :diamond, label = "Exact successes")
    for i in x
        annotate!(p2, i + 0.06, counts_fast_calls[i] * 1.18, text(
            @sprintf("%d", Int(counts_fast_calls[i])), 7, C_FAST, :left, :center))
        annotate!(p2, i + 0.06, counts_exact_calls[i] * 0.80, text(
            @sprintf("%d", Int(counts_exact_calls[i])), 7, C_EXACT, :left, :center))
    end

    fig = plot(p1, p2; layout = (1, 2), size = (1180, 500), margin = 6Plots.mm, left_margin = 7Plots.mm,
        plot_title = "Disaggregation workload and certificate usage across horizons", plot_titlefontsize = 12)
    savefig(fig, joinpath(outdir, "fig3_workload_and_certificates.png"))
    savefig(fig, joinpath(outdir, "fig3_workload_and_certificates.pdf"))
    return fig
end

function main(; csv_path = abspath(get(ENV, "PCM_STATS_CSV", DEFAULT_CSV)), outdir = abspath(get(ENV, "PCM_STATS_FIG_DIR", DEFAULT_OUT)))
    isfile(csv_path) || error("Statistics CSV not found: $csv_path")
    df = CSV.read(csv_path, DataFrame)
    sort!(df, :horizon_hours)
    mkpath(outdir)
    sci_theme!()
    plot_fig1_overview(df, outdir)
    plot_fig2_window_resolution(df, outdir)
    plot_fig3_workload(df, outdir)
    println("Figures written to: $outdir")
    return outdir
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
