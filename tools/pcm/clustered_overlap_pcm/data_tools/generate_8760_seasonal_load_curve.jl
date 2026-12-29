# ============================================================================
# Generator: 8760-hour Annual Seasonal Load Curve (weekly envelopes all distinct)
#
# 生成一条 8760 小时（365 天）年度系统总负荷曲线，用于 8760 h PCM 计算：
# 1. 52 周包络（周峰值/周电量）各不相同，叠加周内随机形状扰动；
# 2. 显式刻画迎峰度夏（6–8 月）与迎峰度冬（12–1 月）双峰紧平衡工况；
# 3. 保留典型日负荷形态（早晚双峰 + 夜间深谷），并施加 AR(1) 随机漂移；
# 4. 输出到新的算例工作簿的 load_curve 表，不改动其它表。
# ============================================================================

using XLSX, Random, Statistics, Printf, DataFrames, CSV

function read_reference_daily_shape(vals::Vector{Float64})
    days = [vals[(d - 1) * 24 + 1:d * 24] for d ∈ 1:7]
    shapes = [d ./ mean(d) for d in days]
    avg = vec(mean(hcat(shapes...); dims = 2))
    return avg ./ mean(avg)
end

"""迎峰度夏/度冬的季节基准倍数（按年内日序号 day ∈ 1:365）。"""
function seasonal_level(day::Int)
    summer = exp(-((day - 196) / 28.0)^2)      # 约 7 月中旬迎峰度夏
    winter_dec = exp(-((day - 352) / 24.0)^2)   # 12 月中下旬迎峰度冬
    winter_jan = exp(-((day - 15) / 22.0)^2)    # 1 月上中旬迎峰度冬
    return 0.84 + 0.20 * summer + 0.22 * winter_dec + 0.24 * winter_jan
end

# --- 逐小时合成与全局缩放，使曲线峰值等于 target_peak，并约束日谷底不过深 ---
function finalize_curve(day_factor, shape, rng; target_peak)
    n_days = length(day_factor)
    raw = zeros(Float64, n_days * 24)
    drift = 0.0
    for day ∈ 1:n_days
        summer_amt = exp(-((day - 196) / 40.0)^2)
        winter_amt = max(exp(-((day - 352) / 35.0)^2), exp(-((day - 15) / 30.0)^2))
        tilt = 0.085 * summer_amt - 0.060 * winter_amt
        for hh ∈ 1:24
            hour = (day - 1) * 24 + hh
            drift = 0.86 * drift + randn(rng) * 0.010
            ramp_sensitive = (hh in 6:10 || hh in 16:21) ? 0.030 : 0.016
            noise = randn(rng) * ramp_sensitive
            s = shape[hh] * (1.0 + tilt * sin(2π * (hh - 14) / 24))
            s += shape[hh] * 0.10 * winter_amt * exp(-((hh - 10) / 1.6)^2)
            s += shape[hh] * 0.12 * summer_amt * exp(-((hh - 21) / 1.8)^2)
            raw[hour] = s * day_factor[day] * (1.0 + drift + noise)
        end
    end
    scale = target_peak / maximum(raw)
    vals = raw .* scale
    # 谷底保护：防止个别时刻跌破典型日谷底比例造成极端深谷
    floor_val = 0.32 * target_peak
    clamp!(vals, floor_val, target_peak)
    return round.(vals; digits = 2)
end

function curve_diagnostics(vals::Vector{Float64})
    n_days = length(vals) ÷ 24
    weekly_peak = [maximum(vals[(w - 1) * 168 + 1:min(w * 168, length(vals))]) for w ∈ 1:52]
    weekly_mean = [mean(vals[(w - 1) * 168 + 1:min(w * 168, length(vals))]) for w ∈ 1:52]
    monthly_mean = [mean(vals[(m - 1) * 730 + 1:min(m * 730, length(vals))]) for m ∈ 1:12] # 近似按 12 段
    annual_peak = maximum(vals)
    return (
        n = length(vals),
        annual_peak = annual_peak,
        annual_min = minimum(vals),
        load_factor = mean(vals) / annual_peak,
        weekly_peak = weekly_peak,
        weekly_mean = weekly_mean,
        weekly_peak_cv = std(weekly_peak) / mean(weekly_peak),
        weekly_peak_unique = length(unique(round.(weekly_peak; digits = 1))),
        summer_peak = maximum(vals[190*24+1:215*24]),
        winter_peak = max(maximum(vals[1:35*24]), maximum(vals[330*24+1:end])),
        tight_hours_90 = count(x -> x >= 0.90 * annual_peak, vals),
        tight_hours_95 = count(x -> x >= 0.95 * annual_peak, vals),
        monthly_mean = monthly_mean,
    )
end

function update_excel_load_curve(load_values::Vector{Float64}; excel_path::String)
    XLSX.openxlsx(excel_path; mode = "rw") do xf
        if !("load_curve" in XLSX.sheetnames(xf))
            error("Sheet 'load_curve' not found in $excel_path")
        end
        sh = xf["load_curve"]
        sh["A1"] = "time"
        sh["B1"] = "load_curve"
        for (i, val) ∈ enumerate(load_values)
            sh[i + 1, 1] = Float64(i)
            sh[i + 1, 2] = Float64(val)
        end
    end
    println("  ✓ Updated sheet 'load_curve' in $(excel_path) with $(length(load_values)) hours")
end

function build_8760_workbook(; src_xlsx::String, dst_xlsx::String, seed::Int = 20261229, target_peak::Float64 = 17600.0)
    xf = XLSX.readxlsx(src_xlsx)
    lc = xf["load_curve"][:]
    vals = Float64.(filter(!ismissing, lc[2:end, 2]))
    shape = read_reference_daily_shape(vals)

    rng = MersenneTwister(seed)
    n_days = 365
    n_weeks = 52
    week_factor = [exp(randn(rng) * 0.060) for _ ∈ 1:n_weeks]
    summer_weeks = collect(25:33)
    winter_weeks = vcat(collect(1:5), collect(48:52))
    for idx ∈ sort(randperm(rng, length(summer_weeks))[1:3])
        week_factor[summer_weeks[idx]] *= 1.0 + 0.09 + 0.06 * rand(rng)
    end
    for idx ∈ sort(randperm(rng, length(winter_weeks))[1:2])
        week_factor[winter_weeks[idx]] *= 1.0 + 0.09 + 0.06 * rand(rng)
    end
    week_factor .+= 1e-6 .* collect(1:n_weeks)

    day_factor = zeros(Float64, n_days)
    for day ∈ 1:n_days
        w = min(cld(day, 7), n_weeks)
        dow = mod(day - 1, 7) + 1
        weekend = (dow == 6 || dow == 7) ? 0.93 : 1.0
        day_factor[day] = seasonal_level(day) * week_factor[w] * weekend * exp(randn(rng) * 0.022)
    end

    curve = finalize_curve(day_factor, shape, rng; target_peak = target_peak)
    diag = curve_diagnostics(curve)

    cp(src_xlsx, dst_xlsx; force = true)
    update_excel_load_curve(curve; excel_path = dst_xlsx)
    return curve, diag
end

function main()
    src = joinpath(pwd(), "data", "data_118_clustered_pcm.xlsx")
    dst = joinpath(pwd(), "data", "data_118_clustered_pcm_8760.xlsx")
    curve, diag = build_8760_workbook(; src_xlsx = src, dst_xlsx = dst, seed = 20261229, target_peak = 17600.0)

    outdir = joinpath(pwd(), "output")
    mkpath(outdir)
    CSV.write(joinpath(outdir, "load_curve_8760_seasonal.csv"),
        DataFrame(hour = collect(1:length(curve)), load = curve))

    println("\n" * "="^80)
    println("8760h ANNUAL SEASONAL LOAD CURVE GENERATED")
    println("="^80)
    @printf("  Hours                : %d\n", diag.n)
    @printf("  Annual peak          : %.2f  (min %.2f)\n", diag.annual_peak, diag.annual_min)
    @printf("  Load factor          : %.3f\n", diag.load_factor)
    @printf("  Summer peak (Jul)    : %.2f\n", diag.summer_peak)
    @printf("  Winter peak (Jan)    : %.2f\n", diag.winter_peak)
    @printf("  Weekly peak unique   : %d / 52  (CV %.3f)\n", diag.weekly_peak_unique, diag.weekly_peak_cv)
    @printf("  Tight hours >=90%% pk : %d h   (>=95%% pk: %d h)\n", diag.tight_hours_90, diag.tight_hours_95)
    println("  Weekly peaks: ", round.(diag.weekly_peak; digits = 0))
    println("  Workbook written: ", dst)
    println("  Curve CSV: ", joinpath(outdir, "load_curve_8760_seasonal.csv"))
    println("="^80 * "\n")
end

abspath(PROGRAM_FILE) == abspath(@__FILE__) && main()
