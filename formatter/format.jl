#!/usr/bin/env julia

# Cross-environment repository formatter for ModuleUnitCommitmentToolkit.jl.
# Works across macOS, Linux, and Windows, and across any active Julia environment
# without modifying the repository's Project.toml or Manifest.toml.

import Pkg
import TOML

const FORMATTER_DIR = normpath(@__DIR__)
const PROJECT_ROOT = normpath(joinpath(FORMATTER_DIR, ".."))
const CONFIG_PATH = joinpath(FORMATTER_DIR, ".JuliaFormatter.toml")
const FORMATTER_MODULE = Ref{Module}()
const FORMATTER_ENV_SOURCE = Ref{String}("active environment")

const DEFAULT_EXCLUDED_DIRS = Set([
    ".git", ".julia", ".pkg", ".Pkg", ".venv", "venv", "env", ".codegraph", ".kilo", ".reasonix",
    ".worktrees", "node_modules", "output", "out", "release", "Release", "dist", "ref"])

const DEFAULT_EXCLUDED_RELPATHS = Set(["docs/build", "docs/site", "dev/debug", "Tools/backup"])

const SHARED_ENV_CANDIDATES = ("juliaformatter", "vscode-julia-format")

function print_usage()
    return println("""
                   Usage:
                     julia formatter/format.jl [--check] [--verbose] [--all] [--no-install] [--env ENV] [PATH...]

                   Cross-environment JuliaFormatter runner using formatter/.JuliaFormatter.toml.
                   Automatically resolves JuliaFormatter from the current environment, a shared formatter
                   environment (@juliaformatter / @vscode-julia-format), or bootstraps @juliaformatter
                   without touching the project's Project.toml or Manifest.toml.

                   Modes:
                     default          Format Julia files in place.
                     --check          Check formatting without modifying files (exits 1 if changes needed).

                   Options:
                     -v, --verbose    Print every formatted or checked file.
                     --all            Include normally skipped cache/generated directories.
                     --no-install     Fail instead of auto-installing JuliaFormatter into @juliaformatter.
                     --env ENV        Use a specific shared Julia environment name (or JULIA_FORMATTER_ENV).
                     -h, --help       Show this help message.

                   Paths:
                     PATH... defaults to the project root. Files and directories are both accepted.
                   """)
end

function parse_args(args)
    check = false
    verbose = false
    include_all = false
    allow_install = true
    requested_env = strip(get(ENV, "JULIA_FORMATTER_ENV", ""))
    paths = String[]

    idx = 1
    while idx <= length(args)
        arg = args[idx]
        if arg == "--check"
            check = true
        elseif arg == "--verbose" || arg == "-v"
            verbose = true
        elseif arg == "--all"
            include_all = true
        elseif arg == "--no-install"
            allow_install = false
        elseif arg == "--env"
            if idx == length(args)
                println(stderr, "Missing value for --env")
                print_usage()
                exit(2)
            end
            idx += 1
            requested_env = strip(args[idx])
        elseif startswith(arg, "--env=")
            requested_env = strip(split(arg, "="; limit = 2)[2])
        elseif arg == "--help" || arg == "-h"
            print_usage()
            exit(0)
        elseif startswith(arg, "-")
            println(stderr, "Unknown option: $arg")
            print_usage()
            exit(2)
        else
            push!(paths, arg)
        end
        idx += 1
    end

    isempty(paths) && push!(paths, PROJECT_ROOT)
    return (; check, verbose, include_all, allow_install, requested_env, paths)
end

function load_config_dict!()
    if !isfile(CONFIG_PATH)
        println(stderr, "Configuration file not found: $CONFIG_PATH")
        exit(2)
    end
    try
        return TOML.parsefile(CONFIG_PATH)
    catch err
        println(stderr, "Invalid TOML in $CONFIG_PATH: ", sprint(showerror, err))
        exit(2)
    end
end

function resolve_style(mod::Module, style_name)
    style_name === nothing && return nothing
    style_key = lowercase(String(style_name))
    style_map = Dict("default" => :DefaultStyle, "yas" => :YASStyle, "blue" => :BlueStyle,
        "sciml" => :SciMLStyle, "minimal" => :MinimalStyle)
    if !haskey(style_map, style_key)
        println(stderr, "Unknown style in $CONFIG_PATH: $style_name")
        exit(2)
    end
    style_sym = style_map[style_key]
    if !isdefined(mod, style_sym)
        println(stderr, "Installed JuliaFormatter does not support style '$style_name' ($style_sym).")
        exit(2)
    end
    return Base.invokelatest(getfield(mod, style_sym))
end

function build_formatter_kwargs(mod::Module, config_dict::Dict{String, Any})
    style = resolve_style(mod, get(config_dict, "style", nothing))

    valid_option_names = if isdefined(mod, :Options)
        Set{Symbol}(fieldnames(getfield(mod, :Options)))
    else
        nothing
    end
    extra_supported = Set{Symbol}([:ignore, :format_markdown])

    kwargs = Pair{Symbol, Any}[]
    for (k, v) in config_dict
        k in ("style", "overwrite", "verbose") && continue
        sym = Symbol(k)
        if valid_option_names !== nothing && !(sym in valid_option_names || sym in extra_supported)
            continue
        end
        val = (v == "nothing") ? nothing : v
        push!(kwargs, sym => val)
    end
    return (; style, kwargs)
end

function env_has_formatter(env_dir::AbstractString)
    for filename in ("Project.toml", "JuliaProject.toml")
        project_file = joinpath(env_dir, filename)
        isfile(project_file) || continue
        try
            parsed = TOML.parsefile(project_file)
            deps = get(parsed, "deps", nothing)
            if deps isa Dict && haskey(deps, "JuliaFormatter")
                return true
            end
        catch
            continue
        end
    end
    return false
end

function find_shared_env_dir(env_name::AbstractString)
    isempty(env_name) && return nothing
    for depot in Base.DEPOT_PATH
        candidate = joinpath(depot, "environments", env_name)
        if isdir(candidate) && env_has_formatter(candidate)
            return candidate
        end
    end
    return nothing
end

function try_require_formatter()
    try
        FORMATTER_MODULE[] = Base.require(Main, :JuliaFormatter)
        return true
    catch err
        if err isa ArgumentError || err isa LoadError
            return false
        end
        rethrow()
    end
end

function load_formatter!(; requested_env::AbstractString = "", allow_install::Bool = true)
    # 1. If a specific shared environment was requested, try it first.
    if !isempty(requested_env)
        env_dir = find_shared_env_dir(requested_env)
        if env_dir !== nothing
            Pkg.activate(env_dir; io = devnull)
            if try_require_formatter()
                FORMATTER_ENV_SOURCE[] = "@$requested_env ($env_dir)"
                return nothing
            end
        end
    end

    # 2. Try the currently active Julia environment / LOAD_PATH.
    if Base.find_package("JuliaFormatter") !== nothing && try_require_formatter()
        FORMATTER_ENV_SOURCE[] = "current environment"
        return nothing
    end

    # 3. Probe known shared formatter environments in DEPOT_PATH.
    for env_name in SHARED_ENV_CANDIDATES
        env_dir = find_shared_env_dir(env_name)
        env_dir === nothing && continue
        Pkg.activate(env_dir; io = devnull)
        if try_require_formatter()
            FORMATTER_ENV_SOURCE[] = "@$env_name ($env_dir)"
            return nothing
        end
    end

    # 4. Bootstrap an isolated shared environment so Project.toml / Manifest.toml stay untouched.
    target_env = isempty(requested_env) ? "juliaformatter" : requested_env
    if !allow_install
        println(stderr, "JuliaFormatter is not available in the current or shared environments.")
        println(stderr, "Install it into a shared environment with:")
        println(stderr, "  julia -e 'import Pkg; Pkg.activate(\"$target_env\"; shared=true); Pkg.add(\"JuliaFormatter\")'")
        exit(2)
    end

    println("JuliaFormatter not found; bootstrapping isolated shared environment @$target_env ...")
    Pkg.activate(target_env; shared = true)
    Pkg.add("JuliaFormatter")
    if !try_require_formatter()
        println(stderr, "Failed to load JuliaFormatter after installing into @$target_env.")
        exit(2)
    end
    FORMATTER_ENV_SOURCE[] = "@$target_env (bootstrapped)"
    return nothing
end

function should_skip_dir(dir::AbstractString, include_all::Bool)
    include_all && return false
    norm_dir = normpath(dir)
    dir_name = basename(norm_dir)
    if startswith(dir_name, ".") || dir_name in DEFAULT_EXCLUDED_DIRS
        return true
    end
    rel = replace(relpath(norm_dir, PROJECT_ROOT), Base.Filesystem.path_separator => "/")
    return rel in DEFAULT_EXCLUDED_RELPATHS
end

function resolve_input_path(raw_path::AbstractString)
    if isabspath(raw_path)
        return normpath(raw_path)
    end
    cwd_path = normpath(abspath(raw_path))
    if ispath(cwd_path)
        return cwd_path
    end
    return normpath(abspath(PROJECT_ROOT, raw_path))
end

function collect_julia_files(paths::Vector{String}, include_all::Bool)
    files = String[]

    for raw_path in paths
        path = resolve_input_path(raw_path)
        if isfile(path)
            endswith(path, ".jl") && push!(files, path)
        elseif isdir(path)
            for (root, dirs, names) in walkdir(path)
                filter!(dir -> !should_skip_dir(joinpath(root, dir), include_all), dirs)
                for name in names
                    endswith(name, ".jl") && push!(files, joinpath(root, name))
                end
            end
        else
            println(stderr, "Path does not exist: $raw_path")
            exit(2)
        end
    end

    unique!(sort!(files))
    return files
end

function format_files(files::Vector{String}, config_dict::Dict{String, Any}; check::Bool, verbose::Bool)
    changed = String[]
    failed = Pair{String, Any}[]
    mod = FORMATTER_MODULE[]
    formatter = getfield(mod, :format)
    cfg = build_formatter_kwargs(mod, config_dict)

    for file in files
        if verbose
            action = check ? "Checking" : "Formatting"
            println("$action $(relpath(file, PROJECT_ROOT))")
        end
        try
            # Pass parsed options from formatter/.JuliaFormatter.toml explicitly so it always applies
            # regardless of where in the repository each target file lives.
            already_formatted = Base.invokelatest(
                formatter, file; style = cfg.style, overwrite = !check, throw_on_error = true, cfg.kwargs...)
            already_formatted || push!(changed, file)
        catch err
            push!(failed, file => err)
        end
    end

    return (; changed, failed)
end

function print_summary(files, changed, failed; check::Bool)
    println()
    println("JuliaFormatter summary")
    println("  Project: $(PROJECT_ROOT)")
    println("  Config:  $(CONFIG_PATH)")
    println("  Env:     $(FORMATTER_ENV_SOURCE[])")
    println("  Mode:    $(check ? "check" : "format")")
    println("  Files:   $(length(files))")
    println("  Changed: $(length(changed))")
    println("  Failed:  $(length(failed))")

    if !isempty(changed)
        println()
        println(check ? "Files that need formatting:" : "Files formatted:")
        for file in changed
            println("  ", relpath(file, PROJECT_ROOT))
        end
    end

    if !isempty(failed)
        println()
        println("Files that failed:")
        for (file, err) in failed
            msg = if hasproperty(err, :juliasyntax_error)
                strip(sprint(showerror, getproperty(err, :juliasyntax_error)))
            else
                sprint(showerror, err)
            end
            println("  ", relpath(file, PROJECT_ROOT), " :: ", msg)
        end
    end
    return nothing
end

function main(args)
    options = parse_args(args)
    config_dict = load_config_dict!()
    load_formatter!(; requested_env = options.requested_env, allow_install = options.allow_install)

    files = collect_julia_files(options.paths, options.include_all)
    if isempty(files)
        println("No Julia files found.")
        return nothing
    end

    result = format_files(files, config_dict; check = options.check, verbose = options.verbose)
    print_summary(files, result.changed, result.failed; check = options.check)

    if !isempty(result.failed)
        exit(2)
    elseif options.check && !isempty(result.changed)
        exit(1)
    end
    return nothing
end

if abspath(PROGRAM_FILE) == @__FILE__
    main(ARGS)
end
