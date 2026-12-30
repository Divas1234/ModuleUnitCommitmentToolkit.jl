using GLPK
using .ClusteredDisaggregation

@testset "LP and exact self-balancing disaggregation techniques" begin
    units = [
        PhysicalUnitData(; id = 1, cluster = 1, bus = 1, p_min = 10.0, p_max = 100.0, ramp_up = 100.0,
            ramp_down = 100.0, startup_ramp = 100.0, shutdown_ramp = 100.0, initial_on = false,
            initial_duration = 3, initial_power = 0.0, min_up = 2, min_down = 2, marginal_cost = 20.0),
        PhysicalUnitData(; id = 2, cluster = 1, bus = 1, p_min = 10.0, p_max = 100.0, ramp_up = 100.0,
            ramp_down = 100.0, startup_ramp = 100.0, shutdown_ramp = 100.0, initial_on = false,
            initial_duration = 3, initial_power = 0.0, min_up = 2, min_down = 2, marginal_cost = 21.0)]
    clusters = [ClusterSpec(; id = 1, unit_indices = [1, 2], min_up = 2, min_down = 2)]
    initial = Dict(1 => [
        InitialUnitState(; unit = 1, on = false, duration = 3), InitialUnitState(; unit = 2, on = false, duration = 3)],)
    schedule = ClusterSchedule(;
        cluster = 1, commitment = [2, 2, 2, 1], startup = [2, 0, 0, 0], shutdown = [0, 0, 0, 1],
        power = [60.0, 100.0, 120.0, 50.0], reserve = [5.0, 5.0, 5.0, 5.0])
    network = NetworkData(; buses = [1], ptdf = zeros(0, 1), line_limits = Float64[],
        fixed_injection = reshape(-schedule.power, 1, length(schedule.power)))

    for method in (:lp_fixed_global, :lp_fixed_cluster, :lp_relaxed_joint, :exact_self_balancing)
        result = disaggregate_with_method(
            method, clusters, [schedule], initial, units, network; optimizer = GLPK.Optimizer, tolerance = 1e-7)
        @test result.feasible
        @test validate_disaggregation(result, schedule, units).valid
        @test vec(sum(result.commitment; dims = 1)) == schedule.commitment
        @test vec(sum(result.startup; dims = 1)) == schedule.startup
        @test vec(sum(result.shutdown; dims = 1)) == schedule.shutdown
        @test maximum(abs.(vec(sum(result.power; dims = 1)) .- schedule.power)) <= 1e-5
    end

    @test_throws ArgumentError disaggregate_with_method(:unknown_method, clusters, [schedule], initial, units, network)
    @test length(DISAGGREGATION_STRESS_METHODS) == 4
end
