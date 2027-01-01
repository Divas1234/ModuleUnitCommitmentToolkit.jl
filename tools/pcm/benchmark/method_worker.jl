# 单个 PCM 基准实验进程：记录壁钟时间、Julia 分配量和进程峰值 RSS。
using Dates, CSV, DataFrames

const BENCHMARK_ROOT=dirname(dirname(dirname(@__DIR__)))
const METHOD=lowercase(get(ENV, "PCM_METHOD", "standard"))
const PROFILE=lowercase(get(ENV, "PCM_LOAD_PROFILE", "baseline"))
const METRICS_PATH=get(ENV, "PCM_BENCHMARK_METRICS", joinpath(BENCHMARK_ROOT, "output", "pcm_benchmark_metrics.csv"))
const INPUT_FILE=get(ENV, "PCM_INPUT_XLSX", get(ENV, "MODULE_UC_DATA_FILE", ""))
const WINDOW_HOURS=parse(Int, get(ENV, "PCM_WINDOW_HOURS", "24"))
const INTERVALS=parse(Int, get(ENV, "PCM_INTERVALS", "7"))

status="OK"
failure=""
timed=nothing
try
    global timed=@timed include(joinpath(@__DIR__, "..", "main.jl"))
catch err
    global status="FAILED"
    global failure=sprint(showerror, err)
end

res = (timed !== nothing && timed.value isa NamedTuple) ? timed.value : nothing
physical_units = if (res !== nothing && hasproperty(res, :physical_units))
    res.physical_units
else
    (isdefined(@__MODULE__, :NG) ? NG : missing)
end
units_obj = if (res !== nothing && hasproperty(res, :units))
    res.units
else
    (isdefined(@__MODULE__, :units) ? units : nothing)
end
_uc_pkg = isdefined(@__MODULE__, :ModuleUnitCommitmentToolkit) ? ModuleUnitCommitmentToolkit : @__MODULE__
virtual_units = if units_obj !== nothing && isdefined(_uc_pkg, :build_similar_pcm_clusters)
    length(_uc_pkg.build_similar_pcm_clusters(units_obj))
else
    missing
end
is_clustered_method = METHOD in
                      ("clustered", "clustered_pcm", "cluster", "clustered_overlap", "clustered_adaptive_overlap")
integer_variables = if physical_units === missing || virtual_units === missing
    missing
else
    3 * WINDOW_HOURS * (is_clustered_method ? virtual_units : physical_units)
end
total_cost = if (res !== nothing && hasproperty(res, :total_cost))
    res.total_cost
elseif isdefined(@__MODULE__, :PCM_TOTAL_SCHEDULED_COST)
    PCM_TOTAL_SCHEDULED_COST[end, 1]
elseif isdefined(@__MODULE__, :total_scheduled_cost)
    total_scheduled_cost[end, 1]
else
    missing
end
solver = try
    isdefined(_uc_pkg, :pcm_solver_name) ? _uc_pkg.pcm_solver_name() : get(ENV, "PCM_SOLVER", "unknown")
catch
    get(ENV, "PCM_SOLVER", "unknown")
end
cluster_stats = isdefined(_uc_pkg, :snapshot_pcm_cluster_stats) ? _uc_pkg.snapshot_pcm_cluster_stats() : nothing
cluster_attempts = cluster_stats !== nothing ? cluster_stats.attempts : 0
cluster_successes = cluster_stats !== nothing ? cluster_stats.successes : 0
cluster_fallbacks = cluster_stats !== nothing ? cluster_stats.fallbacks : 0
extended_integer_variables = cluster_stats !== nothing ? cluster_stats.extended_integer_variables : missing
simulation_time = if (res !== nothing && hasproperty(res, :simulation_time_sec))
    res.simulation_time_sec
elseif (res !== nothing && hasproperty(res, :runtime_seconds))
    res.runtime_seconds
else
    (timed === nothing ? missing : timed.time)
end
training_time = (res !== nothing && hasproperty(res, :offline_training_time_sec)) ? res.offline_training_time_sec : 0.0
preprocess_time = if (res !== nothing && hasproperty(res, :offline_preprocess_time_sec))
    res.offline_preprocess_time_sec
else
    0.0
end

row=DataFrame(; timestamp = [string(now())], method = [METHOD], load_profile = [PROFILE], status = [status],
    solver = [solver],
    wall_time_sec = [timed === nothing ? missing : timed.time], allocated_mb = [if timed === nothing
        missing
    else
        timed.bytes/1024^2
    end],
    simulation_time_sec = [simulation_time], offline_training_time_sec = [training_time], offline_preprocess_time_sec = [preprocess_time],
    gc_time_sec = [timed === nothing ? missing : timed.gctime], peak_rss_mb = [Sys.maxrss()/1024^2], input_file = [INPUT_FILE],
    window_hours = [WINDOW_HOURS], intervals = [INTERVALS], physical_units = [physical_units], virtual_units = [virtual_units],
    commitment_integer_variables = [integer_variables], cluster_attempts = [cluster_attempts], cluster_successes = [cluster_successes],
    extended_integer_variables = [extended_integer_variables],
    cluster_fallbacks = [cluster_fallbacks], total_cost = [total_cost], failure = [failure])
mkpath(dirname(METRICS_PATH))
CSV.write(METRICS_PATH, row; append = isfile(METRICS_PATH), writeheader = !isfile(METRICS_PATH))
status=="OK" || error(failure)
