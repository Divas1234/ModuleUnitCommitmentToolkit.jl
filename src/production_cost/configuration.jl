"""
    src/production_cost/configuration.jl

Core orthogonal types, configuration, load-profile transforms, and Excel data
adapter for Production Cost Modeling (PCM).

Orthogonal 2x2 PCM Method Matrix + Benchmark Reference:
  Formulation Axis (Clustering):
    - SingleUnitFormulation  (physical single-unit SCUC, no clustering)
    - ClusteredFormulation   (homogeneous clustering + PTDF + disaggregation)
  Horizon Axis (Overlap):
    - FixedHorizonPolicy     (non-overlapping fixed rolling windows)
    - AdaptiveOverlapPolicy  (adaptive ML/rule-based overlapping windows)
  Reference Baseline:
    - Benchmark (Integrated Full-Horizon UC over `intervals * window_hours`)
"""

using Statistics

abstract type AbstractPCMFormulation end
struct SingleUnitFormulation <: AbstractPCMFormulation end
struct ClusteredFormulation <: AbstractPCMFormulation end

abstract type AbstractPCMHorizonPolicy end

Base.@kwdef struct FixedHorizonPolicy <: AbstractPCMHorizonPolicy
    window_hours::Int = 24
    intervals::Int = 7
end

Base.@kwdef struct AdaptiveOverlapPolicy <: AbstractPCMHorizonPolicy
    window_hours::Int = 24
    intervals::Int = 7
    max_overlap_hours::Int = 12
    overlap_mode::String = "ml_prediction"
end

Base.@kwdef struct PCMConfig
    window_hours::Int = parse(Int, get(ENV, "PCM_WINDOW_HOURS", "24"))
    intervals::Int = parse(Int, get(ENV, "PCM_INTERVALS", "7"))
    load_profile::String = lowercase(strip(get(ENV, "PCM_LOAD_PROFILE", "baseline")))
    performance_mode::String = lowercase(strip(get(ENV, "PCM_PERFORMANCE_MODE", "fast")))
    network_constraints::Bool = get(ENV, "PCM_NETWORK_CONSTRAINTS", "0") in ("1", "true", "yes")
    random_seed::Int = parse(Int, get(ENV, "PCM_RANDOM_SEED", "20260809"))
    data_file::Union{Nothing, String} = let f = strip(get(ENV, "MODULE_UC_DATA_FILE", ""))
        isempty(f) ? nothing : f
    end
    input::Symbol = Symbol(lowercase(strip(get(ENV, "PCM_INPUT", "excel"))))
    sys::Any = nothing
    case_name::Union{Nothing, String} = let c = strip(get(ENV, "PCM_CASE_NAME", ""))
        isempty(c) ? nothing : c
    end
    case_category::Any = nothing
    case_dir::String = strip(get(ENV, "PCM_CASE_DIR", ""))
    frequency_parameters::Any = nothing
    data_centers::Any = NamedTuple[]

    function PCMConfig(
            window_hours, intervals, load_profile, performance_mode, network_constraints, random_seed, data_file,
            input = :excel, sys = nothing, case_name = nothing, case_category = nothing,
            case_dir = "", frequency_parameters = nothing, data_centers = NamedTuple[]
    )
        window_hours > 0 || throw(ArgumentError("PCMConfig.window_hours must be positive; got $window_hours"))
        intervals > 0 || throw(ArgumentError("PCMConfig.intervals must be positive; got $intervals"))
        perf = lowercase(strip(String(performance_mode)))
        perf in ("fast", "balanced") ||
            throw(ArgumentError("PCM_PERFORMANCE_MODE must be fast or balanced; got '$performance_mode'"))
        norm_case = case_name === nothing ? nothing : (isempty(strip(String(case_name))) ? nothing : String(strip(String(case_name))))
        norm_dir = String(strip(String(case_dir)))
        raw_input = Symbol(lowercase(replace(strip(string(input)), '-' => '_')))
        if raw_input === :power_systems
            raw_input = :powersystems
        end
        resolved_input = if raw_input === :excel && (sys !== nothing || norm_case !== nothing || !isempty(norm_dir))
            isempty(norm_dir) ? :powersystems : :powersystems_csv
        elseif raw_input === :powersystems && !isempty(norm_dir)
            :powersystems_csv
        else
            raw_input
        end
        resolved_input in (:excel, :powersystems, :powersystems_csv) || throw(
            ArgumentError("PCMConfig.input must be :excel, :powersystems, or :powersystems_csv; got '$input'"),
        )
        return new(window_hours, intervals, lowercase(strip(String(load_profile))),
            perf, network_constraints, random_seed, data_file === nothing ? nothing : String(data_file),
            resolved_input, sys, norm_case, case_category, norm_dir, frequency_parameters, data_centers)
    end
end

"""
    pcm_method_spec(method) -> (name::Symbol, formulation::AbstractPCMFormulation, horizon::AbstractPCMHorizonPolicy, is_benchmark::Bool)

Resolve a canonical or alias PCM method name into its orthogonal
`(formulation, horizon)` pair or the full-horizon `:benchmark` reference.
"""
function pcm_method_spec(method; cfg::PCMConfig = PCMConfig())
    key = lowercase(replace(strip(string(method)), '-' => '_', ' ' => '_'))
    if key in ("benchmark", "integrated", "integrated_uc", "uc_reference", "pcm_integrated")
        total_h = parse(Int, get(ENV, "PCM_INTEGRATED_HORIZON_HOURS", string(cfg.intervals * cfg.window_hours)))
        return (:benchmark, SingleUnitFormulation(), FixedHorizonPolicy(window_hours = total_h, intervals = 1), true)
    elseif key in ("standard", "single", "single_unit", "pcm_standard")
        return (:standard, SingleUnitFormulation(),
            FixedHorizonPolicy(window_hours = cfg.window_hours, intervals = cfg.intervals), false)
    elseif key in ("clustered", "clustered_pcm", "cluster", "pcm_clustered")
        return (:clustered, ClusteredFormulation(),
            FixedHorizonPolicy(window_hours = cfg.window_hours, intervals = cfg.intervals), false)
    elseif key in ("adaptive_overlap", "adaptive", "overlap", "pcm_adaptive_overlap")
        return (:adaptive_overlap, SingleUnitFormulation(),
            AdaptiveOverlapPolicy(window_hours = cfg.window_hours, intervals = cfg.intervals), false)
    elseif key in ("clustered_overlap", "clustered_adaptive_overlap",
        "adaptive_clustered", "clustered_adaptive", "pcm_clustered_adaptive")
        return (:clustered_overlap, ClusteredFormulation(),
            AdaptiveOverlapPolicy(window_hours = cfg.window_hours, intervals = cfg.intervals), false)
    end
    return throw(ArgumentError(
        "Unsupported PCM method '$(method)'. Expected one of: standard, adaptive_overlap, clustered, clustered_overlap, benchmark",
    ))
end

# Load-profile transforms preserving total energy for fair cost comparison.
if !isdefined(@__MODULE__, :_PCM_LOAD_PROFILES_INCLUDED)
    const _PCM_LOAD_PROFILES_INCLUDED = true

    function _rescale_energy!(curve, target_energy)
        current_energy = sum(curve)
        current_energy > 0 && (curve .*= target_energy / current_energy)
        return curve
    end

    function apply_pcm_load_profile!(loads, profile::AbstractString)
        mode = lowercase(strip(profile))
        mode in ("", "baseline", "original") && return loads

        original = copy(loads.load_curve)
        target_energy = sum(original)
        hours = size(original, 2)

        if mode == "smooth"
            smoothed = similar(original)
            for t in 1:hours
                window = max(1, t - 2):min(hours, t + 2)
                smoothed[:, t] .= vec(mean(original[:, window]; dims = 2))
            end
            loads.load_curve .= _rescale_energy!(smoothed, target_energy)
        elseif mode in ("extreme_ramp", "ramp")
            factors = [isodd(div(t - 1, 4)) ? 1.30 : 0.70 for t in 1:hours]
            for t in 1:hours
                t % 12 == 0 && (factors[t] *= 1.15)
            end
            ramped = original .* reshape(factors, 1, :)
            loads.load_curve .= _rescale_energy!(ramped, target_energy)
        else
            throw(ArgumentError("Unsupported PCM_LOAD_PROFILE='$profile'. Use baseline, smooth, or extreme_ramp."))
        end
        return loads
    end
end

"""
    load_pcm_excel_data(; data_file = nothing, network_constraints = nothing)

Load Excel input data via the canonical 9-tuple `readxlssheet()` / 13-tuple
`forminputdata()` pipeline and return a PCM-ready NamedTuple (including empty
hydro placeholder when hydro sheets are absent).
"""
function load_pcm_excel_data(;
        data_file::Union{Nothing, AbstractString} = nothing,
        network_constraints::Union{Nothing, Bool} = nothing
)
    net_flag = if network_constraints === nothing
        get(ENV, "PCM_NETWORK_CONSTRAINTS", "0")
    else
        network_constraints ? "1" : "0"
    end
    raw = withenv("MODEL_IS_NETWORK_CON" => net_flag) do
        return data_file === nothing ? readxlssheet() : readxlssheet(String(data_file))
    end
    UnitsFreqParam, WindsFreqParam, StrogeData, DataGen, GenCost, DataBranch, LoadCurve, DataLoad,
    Datacentra_Data = raw[1:9]

    config_param, units, lines, loads, storages, NB, NG, NL, ND, NT, NC, ND2,
    data_centers = withenv("MODEL_IS_NETWORK_CON" => net_flag) do
        return forminputdata(
            DataGen, DataBranch, DataLoad, LoadCurve, GenCost, UnitsFreqParam, StrogeData, Datacentra_Data)
    end

    NH = 0
    hydros = (
        index = Int64[],
        locatebus = Int64[],
        p_min = Float64[],
        p_max = Float64[],
        inflow = zeros(Float64, 0, NT)
    )
    return (
        config_param = config_param,
        units = units,
        lines = lines,
        loads = loads,
        storages = storages,
        NB = NB,
        NG = NG,
        NL = NL,
        ND = ND,
        NT = NT,
        NC = NC,
        ND2 = ND2,
        NH = NH,
        data_centers = data_centers,
        hydros = hydros,
        WindsFreqParam = WindsFreqParam,
        winds = nothing,
        source_id = data_file === nothing ? unit_commitment_data_file() : abspath(String(data_file))
    )
end

"""
    load_pcm_powersystems_data(; sys = nothing, case_name = nothing, case_category = nothing,
        case_dir = "", horizon = 24, network_constraints = nothing,
        frequency_parameters = nothing, data_centers = NamedTuple[],
        data_center_buses = Int[], data_center_pmax = Float64[])

Adapt a native `PowerSystems.System`, a `PowerSystemCaseBuilder` catalog alias
(e.g. `:ieee6`, `:ieee30`, `:c_sys5_all_components`, `:ieee118`, `:rts_gmlc`),
or a Sienna CSV case directory into the PCM-ready NamedTuple consumed by
`execute_fixed_horizon_pcm` and `execute_adaptive_overlap_pcm`.
"""
function load_pcm_powersystems_data(;
        sys = nothing,
        case_name::Union{Nothing, Symbol, AbstractString} = nothing,
        case_category = nothing,
        case_dir::AbstractString = "",
        horizon::Int = 24,
        network_constraints::Union{Nothing, Bool} = nothing,
        frequency_parameters = nothing,
        data_centers = NamedTuple[],
        data_center_buses::Vector{Int} = Int[],
        data_center_pmax::Vector{Float64} = Float64[]
)
    net_flag = if network_constraints === nothing
        get(ENV, "PCM_NETWORK_CONSTRAINTS", "0")
    else
        network_constraints ? "1" : "0"
    end
    resolved_dir = String(strip(String(case_dir)))
    resolved_source = isempty(resolved_dir) ? :powersystems : :powersystems_csv
    resolved_category = case_category === nothing ? MatpowerTestSystems : case_category
    resolved_case = case_name === nothing ? nothing : String(strip(String(case_name)))

    data = withenv("MODEL_IS_NETWORK_CON" => net_flag) do
        return load_uc_data(;
            input = resolved_source,
            scenario_limit = 1,
            sys = sys,
            case_name = resolved_case,
            case_category = resolved_category,
            case_dir = resolved_dir,
            data_center_buses = data_center_buses,
            data_center_pmax = data_center_pmax,
            frequency_parameters = frequency_parameters,
            data_centers = data_centers,
            horizon = Int64(horizon)
        )
    end

    NT = Int64(data.NT)
    NH = 0
    hydros = (
        index = Int64[],
        locatebus = Int64[],
        p_min = Float64[],
        p_max = Float64[],
        inflow = zeros(Float64, 0, NT)
    )
    WindsFreqParam = zeros(Float64, Int(data.NW), 6)
    if data.NW > 0
        WindsFreqParam[:, 1] .= Float64.(data.winds.Fcmode)
        WindsFreqParam[:, 2] .= Float64.(data.winds.Kw)
        WindsFreqParam[:, 3] .= Float64.(data.winds.Rw)
        WindsFreqParam[:, 4] .= Float64.(data.winds.Mw)
        WindsFreqParam[:, 5] .= Float64.(data.winds.Dw)
        WindsFreqParam[:, 6] .= Float64.(data.winds.Tw)
    end
    label = resolved_case !== nothing ? resolved_case :
            (!isempty(resolved_dir) ? basename(normpath(resolved_dir)) : "custom_system")
    source_id = "powersystems://$(label)_NB$(data.NB)_NG$(data.NG)_NL$(data.NL)_ND$(data.ND)_NW$(data.NW)_NC$(data.NC)"

    return (
        config_param = data.config_param,
        units = data.units,
        lines = data.lines,
        loads = data.loads,
        storages = data.psses,
        NB = Int64(data.NB),
        NG = Int64(data.NG),
        NL = Int64(data.NL),
        ND = Int64(data.ND),
        NT = NT,
        NC = Int64(data.NC),
        ND2 = Int64(data.ND2),
        NH = NH,
        data_centers = data.data_centers,
        hydros = hydros,
        WindsFreqParam = WindsFreqParam,
        winds = data.winds,
        source_id = source_id
    )
end

"""
    load_pcm_data(cfg::PCMConfig; horizon = cfg.window_hours)

Dispatch PCM data ingestion according to `cfg.input` (`:excel`, `:powersystems`,
or `:powersystems_csv`), returning a uniform PCM-ready NamedTuple.
"""
function load_pcm_data(cfg::PCMConfig; horizon::Int = cfg.window_hours)
    if cfg.input === :excel
        return load_pcm_excel_data(; data_file = cfg.data_file, network_constraints = cfg.network_constraints)
    end
    return load_pcm_powersystems_data(;
        sys = cfg.sys,
        case_name = cfg.case_name,
        case_category = cfg.case_category,
        case_dir = cfg.case_dir,
        horizon = max(1, horizon),
        network_constraints = cfg.network_constraints,
        frequency_parameters = cfg.frequency_parameters,
        data_centers = cfg.data_centers
    )
end
