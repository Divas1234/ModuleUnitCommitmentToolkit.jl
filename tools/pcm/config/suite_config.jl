"""
统一 PCM 批量运行配置。

所有开关均可由同名环境变量覆盖；这样入口文件本身保持稳定，Windows、Linux
和 macOS 均可用同一条 `julia --project=pkg tools/pcm/run_pcm_suite.jl` 命令。
"""
module PCMSuiteConfig

using Dates

const PROJECT_ROOT = dirname(dirname(dirname(@__DIR__)))

env_bool(name, default=false) = lowercase(strip(get(ENV, name, string(default)))) in ("1", "true", "yes", "on")
env_list(name, default) = filter(!isempty, strip.(split(get(ENV, name, default), ',')))

function load_config()
    preset = lowercase(strip(get(ENV, "PCM_HORIZON_PRESET", "")))
    if preset == "monthly"
        # 月度尺度：30 天 × 24 h = 720 h（30 个滚动区间）。自适应交叠窗的离线
        # 训练切换为 fast_max_overlap，避免 sweep 在月度时域枚举数百个起点。
        get!(ENV, "PCM_INTERVALS", "30")
        get!(ENV, "PCM_TRAINING_MODE", "fast_max_overlap")
        preset_label = "monthly (30 x 24 h = 720 h)"
    elseif preset == "yearly"
        # 年度尺度：365 天 × 24 h = 8760 h（365 个滚动区间），需配合 8760 h 负荷
        # 算例工作簿（如 data_118_clustered_pcm_8760.xlsx）使用。
        get!(ENV, "PCM_INTERVALS", "365")
        get!(ENV, "PCM_TRAINING_MODE", "fast_max_overlap")
        preset_label = "yearly (365 x 24 h = 8760 h)"
    elseif preset == ""
        preset_label = "default (3 x 24 h = 72 h)"
    else
        throw(ArgumentError("Unsupported PCM_HORIZON_PRESET='$preset'. Use monthly, yearly, or leave empty."))
    end

    intervals = parse(Int, get(ENV, "PCM_INTERVALS", "3"))
    window_hours = parse(Int, get(ENV, "PCM_WINDOW_HOURS", "24"))
    stamp = Dates.format(now(), "yyyymmdd_HHMMSS")
    profile_names = env_list("PCM_BENCHMARK_PROFILES", "baseline,smooth,extreme_ramp")
    return (;
        project_root = PROJECT_ROOT,
        julia_project = abspath(get(ENV, "PCM_JULIA_PROJECT", joinpath(PROJECT_ROOT, "pkg"))),
        input_file = abspath(get(ENV, "PCM_INPUT_XLSX", joinpath(PROJECT_ROOT, "data", "data_118_clustered_pcm.xlsx"))),
        output_root = abspath(get(ENV, "PCM_SUITE_OUTPUT", joinpath(PROJECT_ROOT, "output", "pcm_com4_loadall_h$(intervals * window_hours)_$stamp"))),
        profiles = profile_names,
        methods = env_list("PCM_BENCHMARK_METHODS", "standard,clustered_pcm,adaptive_overlap,clustered_adaptive_overlap"),
        runs = parse(Int, get(ENV, "PCM_BENCHMARK_RUNS", "1")),
        intervals,
        window_hours,
        network_constraints = get(ENV, "PCM_NETWORK_CONSTRAINTS", "0"),
        random_seed = get(ENV, "PCM_RANDOM_SEED", "20260809"),
        overlap_mode = get(ENV, "PCM_OVERLAP_MODE", "ml_prediction"),
        solver = get(ENV, "PCM_SOLVER", "gurobi"),
        export_results = env_bool("PCM_EXPORT_RESULT_CATALOG", true),
        resume = env_bool("PCM_BENCHMARK_RESUME", true),
        horizon_preset = preset_label,
    )
end

"""
打印影响建模与结果输出的 flag，便于日志审计。
"""
function print_config(c)
    println("\nPCM suite configuration")
    for key in propertynames(c)
        println("  ", key, " = ", getproperty(c, key))
    end
    println("  固定窗 PCM 求解策略 = 由 method 入口显式注入")
    println("  PCM_OVERLAP_MODE = ml_prediction（交叠窗方法强制使用 ML）")
end

end
