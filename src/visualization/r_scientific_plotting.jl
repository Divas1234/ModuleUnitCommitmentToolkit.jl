"""
Publication-quality scientific plotting bridge calling R (`ggplot2` + `showtext` + `patchwork`)
with full Chinese (CJK) font support and journal-ready PDF/PNG/SVG/TIFF export.
"""

const DEFAULT_R_SCIENTIFIC_PLOT_SCRIPT = normpath(joinpath(@__DIR__, "r_scientific_plots.R"))
const DEFAULT_R_PCM_VERIFICATION_PLOT_SCRIPT = normpath(joinpath(@__DIR__, "r_pcm_verification_plots.R"))
const DEFAULT_R_PCM_3D_PLOT_SCRIPT = normpath(joinpath(@__DIR__, "r_pcm_3d_plots.R"))

"""
    RPlotConfig(; kwargs...)

Configuration struct controlling publication-grade R scientific plotting.

# Keyword Arguments
- `rscript_bin::Union{Nothing, String} = nothing`: Path to `Rscript` executable (auto-detected if `nothing`).
- `script_path::String = DEFAULT_R_SCIENTIFIC_PLOT_SCRIPT`: Path to the R plotting script.
- `formats::Vector{String} = ["pdf", "png"]`: Output formats (`"pdf"`, `"png"`, `"svg"`, `"tiff"`).
- `dpi::Int = 600`: Raster export resolution in DPI (publication standard: 300–600).
- `lang::Symbol = :zh`: Plot language (`:zh` for Chinese, `:en` for English).
- `font_family::String = "auto"`: CJK font family name or font file path (`"auto"` detects system CJK fonts).
- `scenario::Int = 1`: Scenario index to plot for stochastic results.
- `top_units::Int = 6`: Number of top-contributing thermal units shown individually in dispatch plot.
- `width::Float64 = 7.2`: Base figure width in inches.
- `height::Float64 = 4.6`: Base figure height in inches.
"""
Base.@kwdef struct RPlotConfig
    rscript_bin::Union{Nothing, String} = nothing
    script_path::String = DEFAULT_R_SCIENTIFIC_PLOT_SCRIPT
    formats::Vector{String} = String["pdf", "png"]
    dpi::Int = 600
    lang::Symbol = :zh
    font_family::String = "auto"
    scenario::Int = 1
    top_units::Int = 6
    width::Float64 = 7.2
    height::Float64 = 4.6
end

"""
    find_rscript(; rscript_bin = nothing) -> Union{Nothing, String}

Locate the `Rscript` executable via explicit path, `RSCRIPT_BIN` environment variable,
`Sys.which`, or standard macOS/Linux/Windows installation directories.
"""
function find_rscript(; rscript_bin::Union{Nothing, AbstractString} = nothing)
    if rscript_bin !== nothing && !isempty(strip(String(rscript_bin)))
        candidate = String(rscript_bin)
        isfile(candidate) && return candidate
        found = Sys.which(candidate)
        found !== nothing && return found
        return nothing
    end

    env_bin = strip(get(ENV, "RSCRIPT_BIN", ""))
    if !isempty(env_bin)
        isfile(env_bin) && return env_bin
        found = Sys.which(env_bin)
        found !== nothing && return found
    end

    on_path = Sys.which("Rscript")
    on_path !== nothing && return on_path

    fallback_candidates = String[
        "/opt/homebrew/bin/Rscript",
        "/usr/local/bin/Rscript",
        "/Library/Frameworks/R.framework/Resources/bin/Rscript",
        "/usr/bin/Rscript"
    ]
    for path in fallback_candidates
        isfile(path) && return path
    end
    return nothing
end

"""
    check_r_plotting_environment(; rscript_bin = nothing) -> NamedTuple

Inspect whether `Rscript` and required R plotting packages (`ggplot2`, `scales`,
optional `patchwork`, `showtext`, `sysfonts`) are available in the current environment.
"""
function check_r_plotting_environment(; rscript_bin::Union{Nothing, AbstractString} = nothing)
    bin = find_rscript(; rscript_bin = rscript_bin)
    if bin === nothing
        return (
            available = false,
            rscript_bin = nothing,
            r_version = nothing,
            required_packages = Dict("ggplot2" => false, "scales" => false),
            optional_packages = Dict("patchwork" => false, "showtext" => false, "sysfonts" => false),
            missing_required = ["ggplot2", "scales"]
        )
    end

    probe_expr = """
    cat("R_VERSION=", R.version.string, "\\n", sep="")
    pkgs <- c("ggplot2", "scales", "patchwork", "showtext", "sysfonts")
    installed <- rownames(installed.packages())
    for (p in pkgs) {
      cat("PKG_", p, "=", p %in% installed, "\\n", sep="")
    }
    """
    output = try
        read(Cmd([bin, "-e", probe_expr]), String)
    catch err
        return (
            available = false,
            rscript_bin = bin,
            r_version = nothing,
            required_packages = Dict("ggplot2" => false, "scales" => false),
            optional_packages = Dict("patchwork" => false, "showtext" => false, "sysfonts" => false),
            missing_required = ["ggplot2", "scales"],
            error = sprint(showerror, err)
        )
    end

    r_version = nothing
    pkg_status = Dict{String, Bool}()
    for raw_line in split(output, '\n')
        line = strip(raw_line)
        if startswith(line, "R_VERSION=")
            r_version = line[(length("R_VERSION=") + 1):end]
        elseif startswith(line, "PKG_") && occursin('=', line)
            kv = split(line[5:end], '='; limit = 2)
            pkg_status[String(kv[1])] = lowercase(strip(kv[2])) == "true"
        end
    end

    req = Dict(k => get(pkg_status, k, false) for k in ("ggplot2", "scales"))
    opt = Dict(k => get(pkg_status, k, false) for k in ("patchwork", "showtext", "sysfonts"))
    missing_req = sort([k for (k, ok) in req if !ok])

    return (
        available = isempty(missing_req),
        rscript_bin = bin,
        r_version = r_version,
        required_packages = req,
        optional_packages = opt,
        missing_required = missing_req
    )
end

function _validate_r_plot_config(config::RPlotConfig)
    config.dpi > 0 || throw(ArgumentError("RPlotConfig.dpi must be positive; got $(config.dpi)"))
    config.scenario >= 1 || throw(ArgumentError("RPlotConfig.scenario must be >= 1; got $(config.scenario)"))
    config.top_units >= 1 || throw(ArgumentError("RPlotConfig.top_units must be >= 1; got $(config.top_units)"))
    config.width > 0 && config.height > 0 ||
        throw(ArgumentError("RPlotConfig width and height must be positive; got ($(config.width), $(config.height))"))
    config.lang in (:zh, :en) ||
        throw(ArgumentError("RPlotConfig.lang must be :zh or :en; got :$(config.lang)"))
    isempty(config.formats) && throw(ArgumentError("RPlotConfig.formats must not be empty"))
    valid_formats = Set(["pdf", "png", "svg", "tiff", "tif"])
    for fmt in config.formats
        lowercase(strip(fmt)) in valid_formats ||
            throw(ArgumentError("Unsupported export format '$(fmt)'; expected one of pdf, png, svg, tiff"))
    end
    isfile(config.script_path) ||
        throw(ArgumentError("R plotting script not found at: $(config.script_path)"))
    return nothing
end

function _build_r_plot_command(
        rscript_bin::AbstractString, input_dir::AbstractString, output_dir::AbstractString, config::RPlotConfig)
    formats_arg = join([lowercase(strip(f)) for f in config.formats], ",")
    args = String[
        String(rscript_bin),
        config.script_path,
        "--input-dir", String(input_dir),
        "--output-dir", String(output_dir),
        "--scenario", string(config.scenario),
        "--formats", formats_arg,
        "--dpi", string(config.dpi),
        "--lang", string(config.lang),
        "--font-family", config.font_family,
        "--top-units", string(config.top_units),
        "--width", string(config.width),
        "--height", string(config.height)
    ]
    return Cmd(args)
end

"""
    generate_r_scientific_plots(;
        input_dir = "output",
        output_dir = joinpath("output", "figures_r"),
        config = RPlotConfig(),
        kwargs...,
    ) -> NamedTuple

Invoke R (`ggplot2` + `showtext` + `patchwork`) to generate publication-quality
scientific figures with full Chinese (CJK) typography from UC result CSV files,
saving all exported files under `output_dir`.

Returns a `NamedTuple` with fields:
- `output_dir::String`: Directory where figures were written.
- `files::Vector{String}`: Paths to all generated figure files.
- `command::Cmd`: Exact `Rscript` command executed.
- `stdout::String`: Captured standard output from R.
- `stderr::String`: Captured standard error / log messages from R.
"""
function generate_r_scientific_plots(;
        input_dir::AbstractString = "output",
        output_dir::AbstractString = joinpath("output", "figures_r"),
        config::RPlotConfig = RPlotConfig(),
        rscript_bin::Union{Nothing, AbstractString} = nothing,
        formats::Union{Nothing, AbstractVector{<:AbstractString}} = nothing,
        dpi::Union{Nothing, Integer} = nothing,
        lang::Union{Nothing, Symbol} = nothing,
        font_family::Union{Nothing, AbstractString} = nothing,
        scenario::Union{Nothing, Integer} = nothing,
        top_units::Union{Nothing, Integer} = nothing,
        width::Union{Nothing, Real} = nothing,
        height::Union{Nothing, Real} = nothing)
    effective_config = RPlotConfig(
        rscript_bin = rscript_bin === nothing ? config.rscript_bin : String(rscript_bin),
        script_path = config.script_path,
        formats = formats === nothing ? config.formats : String[String(f) for f in formats],
        dpi = dpi === nothing ? config.dpi : Int(dpi),
        lang = lang === nothing ? config.lang : lang,
        font_family = font_family === nothing ? config.font_family : String(font_family),
        scenario = scenario === nothing ? config.scenario : Int(scenario),
        top_units = top_units === nothing ? config.top_units : Int(top_units),
        width = width === nothing ? config.width : Float64(width),
        height = height === nothing ? config.height : Float64(height)
    )

    _validate_r_plot_config(effective_config)
    isdir(input_dir) || throw(ArgumentError("Input directory does not exist: $(input_dir)"))

    resolved_bin = find_rscript(; rscript_bin = effective_config.rscript_bin)
    if resolved_bin === nothing
        error(
            "Rscript executable was not found. Install R (e.g., `brew install r` on macOS) " *
            "or specify `rscript_bin` / `ENV[\"RSCRIPT_BIN\"]`."
        )
    end

    mkpath(output_dir)
    cmd = _build_r_plot_command(resolved_bin, abspath(input_dir), abspath(output_dir), effective_config)

    stdout_buf = IOBuffer()
    stderr_buf = IOBuffer()
    proc = run(pipeline(ignorestatus(cmd); stdout = stdout_buf, stderr = stderr_buf))
    out_str = String(take!(stdout_buf))
    err_str = String(take!(stderr_buf))

    if !success(proc)
        error(
            "R scientific plotting script failed (exit code $(proc.exitcode)).\n" *
            "Command: $(cmd)\n" *
            "Stderr:\n$(err_str)\n" *
            "Hint: Ensure R packages `ggplot2`, `scales`, `patchwork`, `showtext`, `sysfonts` are installed."
        )
    end

    files = String[]
    for raw_line in split(out_str, '\n')
        line = strip(raw_line)
        if startswith(line, "GENERATED_FILE=")
            fpath = line[(length("GENERATED_FILE=") + 1):end]
            !isempty(fpath) && push!(files, fpath)
        end
    end

    return (
        output_dir = abspath(output_dir),
        files = files,
        command = cmd,
        stdout = out_str,
        stderr = err_str
    )
end

"""
    generate_r_scientific_plots(result::UCSolveResult; output_dir = nothing, kwargs...)

Convenience method that plots the CSV artifacts generated in `result.output_dir`
and saves publication-grade R figures into `joinpath(result.output_dir, "figures_r")`
(or a custom `output_dir`).
"""
function generate_r_scientific_plots(result::UCSolveResult;
        output_dir::Union{Nothing, AbstractString} = nothing, kwargs...)
    in_dir = result.output_dir
    out_dir = output_dir === nothing ? joinpath(in_dir, "figures_r") : String(output_dir)
    return generate_r_scientific_plots(; input_dir = in_dir, output_dir = out_dir, kwargs...)
end

const _PCM_METHOD_LABELS_ZH = Dict{Symbol, String}(
    :clustered => "聚类固定窗口 PCM",
    :clustered_overlap => "聚类自适应交叠 PCM",
    :standard => "单机固定窗口 PCM",
    :adaptive_overlap => "单机自适应交叠 PCM"
)

"""
    collect_pcm_verification_stats(;
        methods = (:clustered, :clustered_overlap),
        horizons = [72, 168, 720],
        window_hours = 24,
        data_file = nothing,
        load_profile = "baseline",
        network_constraints = false,
        performance_mode = "fast",
        random_seed = 20260809,
        output_csv = joinpath("output", "pcm_verification_ratios", "pcm_verification_ratios.csv"),
    ) -> NamedTuple

Run multiple PCM methods across multiple scheduling horizons and collect the
built-in two-stage disaggregation verification statistics (Scheme 1: Fast LP
certificate vs. Scheme 2: Exact MILP certificate, plus single-unit fallbacks).
Writes the aggregated table to `output_csv` and returns `(df, csv_path)`.
"""
function collect_pcm_verification_stats(;
        methods = (:clustered, :clustered_overlap),
        horizons::AbstractVector{<:Integer} = Int[72, 168, 720],
        window_hours::Integer = 24,
        data_file::Union{Nothing, AbstractString} = nothing,
        load_profile::AbstractString = "baseline",
        network_constraints::Bool = false,
        performance_mode::AbstractString = "fast",
        random_seed::Integer = 20260809,
        output_csv::AbstractString = joinpath("output", "pcm_verification_ratios", "pcm_verification_ratios.csv"))
    resolved_data = if data_file !== nothing
        abspath(String(data_file))
    else
        abspath(get(ENV, "PCM_STATS_DATA_FILE",
            joinpath(dirname(dirname(@__DIR__)), "data", "data_118_clustered_pcm.xlsx")))
    end
    isfile(resolved_data) || throw(ArgumentError("PCM data file not found: $(resolved_data)"))
    wh = Int(window_hours)
    wh > 0 || throw(ArgumentError("window_hours must be positive; got $(wh)"))

    rows = NamedTuple[]
    for raw_method in methods
        method_sym = Symbol(raw_method)
        method_label = get(_PCM_METHOD_LABELS_ZH, method_sym, string(method_sym))
        for raw_h in horizons
            horizon = Int(raw_h)
            horizon > 0 && horizon % wh == 0 ||
                throw(ArgumentError("horizon=$(horizon) must be a positive multiple of window_hours=$(wh)"))
            n_windows = horizon ÷ wh
            cfg = PCMConfig(
                window_hours = wh,
                intervals = n_windows,
                load_profile = String(load_profile),
                performance_mode = String(performance_mode),
                network_constraints = network_constraints,
                random_seed = Int(random_seed),
                data_file = resolved_data
            )
            t0 = time()
            result = run_pcm(method_sym; cfg = cfg)
            wall = time() - t0
            stats = if hasproperty(result, :disaggregation_stats) && result.disaggregation_stats !== nothing
                result.disaggregation_stats
            else
                (fast_calls = 0, fast_successes = 0, fast_time_sec = 0.0,
                    exact_calls = 0, exact_successes = 0, exact_time_sec = 0.0)
            end
            cstats = hasproperty(result, :cluster_stats) ? result.cluster_stats : nothing

            total_runtime = max(Float64(result.runtime_seconds), eps())
            fast_time = Float64(stats.fast_time_sec)
            exact_time = Float64(stats.exact_time_sec)
            disagg_time = fast_time + exact_time
            fast_calls = Int(stats.fast_calls)
            exact_calls = Int(stats.exact_calls)
            fast_successes = Int(stats.fast_successes)
            exact_successes = Int(stats.exact_successes)
            attempts = cstats === nothing ? n_windows : Int(cstats.attempts)
            c_succ = cstats === nothing ? (fast_successes + exact_successes) : Int(cstats.successes)
            fallbacks = cstats === nothing ? 0 : Int(cstats.fallbacks)
            outcome_tot = max(fast_successes + exact_successes + fallbacks, 1)

            push!(rows,
                (
                    pcm_method = string(method_sym),
                    pcm_method_label = method_label,
                    horizon_hours = horizon,
                    windows = n_windows,
                    window_hours = wh,
                    status = string(result.status),
                    total_cost = Float64(result.total_cost),
                    pcm_runtime_sec = total_runtime,
                    caller_wall_sec = wall,
                    cluster_attempts = attempts,
                    cluster_successes = c_succ,
                    cluster_fallbacks = fallbacks,
                    fast_calls = fast_calls,
                    fast_successes = fast_successes,
                    fast_time_sec = fast_time,
                    fast_time_share_pct = 100.0 * fast_time / total_runtime,
                    fast_mean_call_ms = fast_calls > 0 ? 1000.0 * fast_time / fast_calls : 0.0,
                    exact_calls = exact_calls,
                    exact_successes = exact_successes,
                    exact_time_sec = exact_time,
                    exact_time_share_pct = 100.0 * exact_time / total_runtime,
                    exact_mean_call_ms = exact_calls > 0 ? 1000.0 * exact_time / exact_calls : 0.0,
                    disaggregation_time_sec = disagg_time,
                    disaggregation_time_share_pct = 100.0 * disagg_time / total_runtime,
                    fast_share_of_disaggregation_pct = disagg_time > 0 ? 100.0 * fast_time / disagg_time : 0.0,
                    exact_share_of_disaggregation_pct = disagg_time > 0 ? 100.0 * exact_time / disagg_time : 0.0,
                    fast_window_share_pct = 100.0 * fast_successes / outcome_tot,
                    exact_window_share_pct = 100.0 * exact_successes / outcome_tot,
                    fallback_window_share_pct = 100.0 * fallbacks / outcome_tot
                ))
        end
    end

    df = DataFrame(rows)
    csv_abs = abspath(String(output_csv))
    mkpath(dirname(csv_abs))
    CSV.write(csv_abs, df)
    return (df = df, csv_path = csv_abs)
end

"""
    generate_r_pcm_verification_plots(;
        csv_path,
        output_dir = joinpath("output", "figures_r_pcm_verification"),
        config = RPlotConfig(),
        kwargs...,
    ) -> NamedTuple

Invoke R (`r_pcm_verification_plots.R`) to render publication-quality Chinese/English
figures comparing the two verification schemes (Fast LP certificate vs. Exact MILP
certificate, plus single-unit fallback) across PCM methods and scheduling horizons.
"""
function generate_r_pcm_verification_plots(;
        csv_path::Union{Nothing, AbstractString} = nothing,
        stress_csv::Union{Nothing, AbstractString} = nothing,
        output_dir::AbstractString = joinpath("output", "figures_r_pcm_verification"),
        config::RPlotConfig = RPlotConfig(script_path = DEFAULT_R_PCM_VERIFICATION_PLOT_SCRIPT),
        rscript_bin::Union{Nothing, AbstractString} = nothing,
        formats::Union{Nothing, AbstractVector{<:AbstractString}} = nothing,
        dpi::Union{Nothing, Integer} = nothing,
        lang::Union{Nothing, Symbol} = nothing,
        font_family::Union{Nothing, AbstractString} = nothing,
        subtitle_note::AbstractString = "",
        width::Union{Nothing, Real} = nothing,
        height::Union{Nothing, Real} = nothing)
    script_path = if config.script_path == DEFAULT_R_SCIENTIFIC_PLOT_SCRIPT
        DEFAULT_R_PCM_VERIFICATION_PLOT_SCRIPT
    else
        config.script_path
    end
    effective_config = RPlotConfig(
        rscript_bin = rscript_bin === nothing ? config.rscript_bin : String(rscript_bin),
        script_path = script_path,
        formats = formats === nothing ? config.formats : String[String(f) for f in formats],
        dpi = dpi === nothing ? config.dpi : Int(dpi),
        lang = lang === nothing ? config.lang : lang,
        font_family = font_family === nothing ? config.font_family : String(font_family),
        scenario = config.scenario,
        top_units = config.top_units,
        width = width === nothing ? max(config.width, 7.8) : Float64(width),
        height = height === nothing ? config.height : Float64(height)
    )

    _validate_r_plot_config(effective_config)
    (csv_path !== nothing || stress_csv !== nothing) ||
        throw(ArgumentError("At least one of `csv_path` or `stress_csv` must be provided."))
    csv_path === nothing || isfile(csv_path) ||
        throw(ArgumentError("PCM verification CSV not found: $(csv_path)"))
    stress_csv === nothing || isfile(stress_csv) ||
        throw(ArgumentError("Stress disaggregation CSV not found: $(stress_csv)"))

    resolved_bin = find_rscript(; rscript_bin = effective_config.rscript_bin)
    if resolved_bin === nothing
        error(
            "Rscript executable was not found. Install R (e.g., `brew install r` on macOS) " *
            "or specify `rscript_bin` / `ENV[\"RSCRIPT_BIN\"]`."
        )
    end

    mkpath(output_dir)
    formats_arg = join([lowercase(strip(f)) for f in effective_config.formats], ",")
    args = String[
        String(resolved_bin),
        effective_config.script_path,
        "--output-dir", abspath(String(output_dir)),
        "--formats", formats_arg,
        "--dpi", string(effective_config.dpi),
        "--lang", string(effective_config.lang),
        "--font-family", effective_config.font_family,
        "--width", string(effective_config.width),
        "--height", string(effective_config.height)
    ]
    if csv_path !== nothing
        append!(args, ["--csv", abspath(String(csv_path))])
    else
        append!(args, ["--csv", ""])
    end
    if stress_csv !== nothing
        append!(args, ["--stress-csv", abspath(String(stress_csv))])
    end
    if !isempty(strip(String(subtitle_note)))
        append!(args, ["--subtitle-note", String(subtitle_note)])
    end
    cmd = Cmd(args)

    stdout_buf = IOBuffer()
    stderr_buf = IOBuffer()
    proc = run(pipeline(ignorestatus(cmd); stdout = stdout_buf, stderr = stderr_buf))
    out_str = String(take!(stdout_buf))
    err_str = String(take!(stderr_buf))

    if !success(proc)
        error(
            "R PCM verification plotting script failed (exit code $(proc.exitcode)).\n" *
            "Command: $(cmd)\n" *
            "Stderr:\n$(err_str)"
        )
    end

    files = String[]
    for raw_line in split(out_str, '\n')
        line = strip(raw_line)
        if startswith(line, "GENERATED_FILE=")
            fpath = line[(length("GENERATED_FILE=") + 1):end]
            !isempty(fpath) && push!(files, fpath)
        end
    end

    return (
        output_dir = abspath(String(output_dir)),
        files = files,
        command = cmd,
        stdout = out_str,
        stderr = err_str
    )
end

"""
    generate_r_pcm_3d_plots(;
        csv_path,
        output_dir = joinpath("output", "figures_r_pcm_3d"),
        config = RPlotConfig(script_path = DEFAULT_R_PCM_3D_PLOT_SCRIPT),
        azimuth = -38.0,
        elevation = 24.0,
        subtitle_note = "",
        kwargs...,
    ) -> NamedTuple

Invoke R (`r_pcm_3d_plots.R`) to render publication-quality 3D ribbon surfaces
and 3D performance–accuracy–horizon joint trajectory plots comparing PCM
formulations across scheduling horizons.
"""
function generate_r_pcm_3d_plots(;
        csv_path::AbstractString,
        output_dir::AbstractString = joinpath("output", "figures_r_pcm_3d"),
        config::RPlotConfig = RPlotConfig(script_path = DEFAULT_R_PCM_3D_PLOT_SCRIPT),
        rscript_bin::Union{Nothing, AbstractString} = nothing,
        formats::Union{Nothing, AbstractVector{<:AbstractString}} = nothing,
        dpi::Union{Nothing, Integer} = nothing,
        lang::Union{Nothing, Symbol} = nothing,
        font_family::Union{Nothing, AbstractString} = nothing,
        azimuth::Real = -38.0,
        elevation::Real = 24.0,
        subtitle_note::AbstractString = "")
    script_path = config.script_path == DEFAULT_R_SCIENTIFIC_PLOT_SCRIPT ?
        DEFAULT_R_PCM_3D_PLOT_SCRIPT : config.script_path
    effective_config = RPlotConfig(
        rscript_bin = rscript_bin === nothing ? config.rscript_bin : String(rscript_bin),
        script_path = script_path,
        formats = formats === nothing ? config.formats : String[String(f) for f in formats],
        dpi = dpi === nothing ? config.dpi : Int(dpi),
        lang = lang === nothing ? config.lang : lang,
        font_family = font_family === nothing ? config.font_family : String(font_family),
        scenario = config.scenario,
        top_units = config.top_units,
        width = config.width,
        height = config.height,
    )

    _validate_r_plot_config(effective_config)
    isfile(csv_path) || throw(ArgumentError("3D PCM performance/accuracy CSV not found: $(csv_path)"))

    resolved_bin = find_rscript(; rscript_bin = effective_config.rscript_bin)
    if resolved_bin === nothing
        error(
            "Rscript executable was not found. Install R (e.g., `brew install r` on macOS) " *
            "or specify `rscript_bin` / `ENV[\"RSCRIPT_BIN\"]`."
        )
    end

    mkpath(output_dir)
    formats_arg = join([lowercase(strip(f)) for f in effective_config.formats], ",")
    args = String[
        String(resolved_bin),
        effective_config.script_path,
        "--csv", abspath(String(csv_path)),
        "--output-dir", abspath(String(output_dir)),
        "--formats", formats_arg,
        "--dpi", string(effective_config.dpi),
        "--lang", string(effective_config.lang),
        "--font-family", effective_config.font_family,
        "--azimuth", string(Float64(azimuth)),
        "--elevation", string(Float64(elevation)),
    ]
    if !isempty(strip(String(subtitle_note)))
        append!(args, ["--subtitle-note", String(subtitle_note)])
    end
    cmd = Cmd(args)

    stdout_buf = IOBuffer()
    stderr_buf = IOBuffer()
    proc = run(pipeline(ignorestatus(cmd); stdout = stdout_buf, stderr = stderr_buf))
    out_str = String(take!(stdout_buf))
    err_str = String(take!(stderr_buf))

    if !success(proc)
        error(
            "R PCM 3D plotting script failed (exit code $(proc.exitcode)).\n" *
            "Command: $(cmd)\n" *
            "Stderr:\n$(err_str)"
        )
    end

    files = String[]
    for raw_line in split(out_str, '\n')
        line = strip(raw_line)
        if startswith(line, "GENERATED_FILE=")
            fpath = line[(length("GENERATED_FILE=") + 1):end]
            !isempty(fpath) && push!(files, fpath)
        end
    end

    return (
        output_dir = abspath(String(output_dir)),
        files = files,
        command = cmd,
        stdout = out_str,
        stderr = err_str,
    )
end
