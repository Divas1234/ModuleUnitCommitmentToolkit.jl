using Test

@testset "R Scientific Plotting Interface" begin
    @testset "RPlotConfig defaults and validation" begin
        cfg = RPlotConfig()
        @test cfg.dpi == 600
        @test cfg.lang == :zh
        @test cfg.formats == ["pdf", "png"]
        @test isfile(cfg.script_path)

        @test_throws ArgumentError ModuleUnitCommitmentToolkit._validate_r_plot_config(RPlotConfig(dpi = 0))
        @test_throws ArgumentError ModuleUnitCommitmentToolkit._validate_r_plot_config(RPlotConfig(lang = :fr))
        @test_throws ArgumentError ModuleUnitCommitmentToolkit._validate_r_plot_config(RPlotConfig(formats = String[]))
        @test_throws ArgumentError ModuleUnitCommitmentToolkit._validate_r_plot_config(RPlotConfig(formats = ["bmp"]))
        @test_throws ArgumentError ModuleUnitCommitmentToolkit._validate_r_plot_config(RPlotConfig(scenario = 0))
    end

    @testset "Environment probe and end-to-end figure generation" begin
        env = check_r_plotting_environment()
        @test haskey(env, :available)
        @test haskey(env, :rscript_bin)

        if env.available
            mktempdir() do tmpdir
                in_dir = joinpath(tmpdir, "in")
                out_dir = joinpath(tmpdir, "out")
                mkpath(in_dir)

                write(joinpath(in_dir, "power_balance_summary.csv"),
                    """
                    scenario,time,thermal_generation,wind_generation,served_load,data_center_load,bess_charge,bess_discharge,load_shed,wind_spill,net_balance
                    1,1,10.0,4.0,14.0,0.0,0.0,0.0,0.0,0.0,0.0
                    1,2,12.0,3.5,15.5,0.0,0.0,0.0,0.0,0.0,0.0
                    1,3,11.0,4.5,15.0,0.0,0.5,0.0,0.0,0.0,0.0
                    1,4,13.0,3.0,16.5,0.0,0.0,0.5,0.0,0.0,0.0
                    """)

                write(joinpath(in_dir, "unit_commitment_status.csv"),
                    """
                    time,unit_1_commitment,unit_2_commitment,unit_3_commitment
                    1,1.0,1.0,0.0
                    2,1.0,1.0,0.0
                    3,1.0,0.0,0.0
                    4,1.0,1.0,0.0
                    """)

                write(joinpath(in_dir, "schedule_cost_summary.csv"),
                    """
                    component,value
                    startup_cost,1200.0
                    shutdown_cost,400.0
                    variable_fuel_cost,85000.0
                    no_load_cost,62000.0
                    reserve_up_cost,300.0
                    reserve_down_cost,100.0
                    load_curtailment_cost,0.0
                    wind_curtailment_cost,500.0
                    total_cost,149500.0
                    """)

                write(joinpath(in_dir, "reserve_schedule.csv"),
                    """
                    scenario,unit_id,time,reserve_up,reserve_down
                    1,1,1,1.0,0.5
                    1,1,2,1.2,0.4
                    1,1,3,0.9,0.6
                    1,1,4,1.1,0.5
                    """)

                write(joinpath(in_dir, "generator_dispatch.csv"),
                    """
                    scenario,time,unit_1_dispatch,unit_2_dispatch,unit_3_dispatch
                    1,1,6.0,4.0,0.0
                    1,2,7.0,5.0,0.0
                    1,3,11.0,0.0,0.0
                    1,4,8.0,5.0,0.0
                    """)

                res = generate_r_scientific_plots(;
                    input_dir = in_dir,
                    output_dir = out_dir,
                    formats = ["pdf", "png"],
                    dpi = 150,
                    lang = :zh
                )

                @test res.output_dir == abspath(out_dir)
                @test !isempty(res.files)
                for f in res.files
                    @test isfile(f)
                    @test filesize(f) > 1000
                end
                @test isfile(joinpath(out_dir, "fig01_power_balance.pdf"))
                @test isfile(joinpath(out_dir, "fig01_power_balance.png"))
                @test isfile(joinpath(out_dir, "fig03_cost_breakdown.pdf"))

                pcm_csv = joinpath(in_dir, "pcm_verification.csv")
                write(pcm_csv,
                    """
                    pcm_method,horizon_hours,windows,pcm_runtime_sec,cluster_attempts,cluster_successes,cluster_fallbacks,fast_calls,fast_successes,fast_time_sec,exact_calls,exact_successes,exact_time_sec
                    clustered,72,3,18.4,3,3,0,3,2,0.13,1,1,0.16
                    clustered,168,7,44.8,7,6,1,7,5,0.29,2,1,0.33
                    clustered_overlap,72,3,24.6,3,3,0,3,3,0.16,0,0,0.0
                    clustered_overlap,168,7,59.2,7,7,0,7,6,0.46,1,1,0.16
                    """)
                pcm_out = joinpath(tmpdir, "pcm_out")
                pcm_res = generate_r_pcm_verification_plots(;
                    csv_path = pcm_csv,
                    output_dir = pcm_out,
                    formats = ["pdf", "png"],
                    dpi = 150,
                    lang = :zh
                )
                @test !isempty(pcm_res.files)
                @test isfile(joinpath(pcm_out, "fig01_pcm_verification_window_share.pdf"))
                @test isfile(joinpath(pcm_out, "fig01_pcm_verification_window_share.png"))
                @test isfile(joinpath(pcm_out, "fig04_pcm_verification_composite.png"))

                pcm3d_csv = joinpath(in_dir, "pcm_3d.csv")
                write(pcm3d_csv,
                    """
                    pcm_method,horizon_hours,windows,speedup,cost_error_pct
                    standard,72,3,2.4,1.81
                    standard,168,7,3.6,1.94
                    clustered,72,3,6.2,1.65
                    clustered,168,7,9.8,1.72
                    clustered_overlap,72,3,4.8,0.52
                    clustered_overlap,168,7,7.9,0.58
                    """)
                pcm3d_out = joinpath(tmpdir, "pcm3d_out")
                pcm3d_res = generate_r_pcm_3d_plots(;
                    csv_path = pcm3d_csv,
                    output_dir = pcm3d_out,
                    formats = ["pdf", "png"],
                    dpi = 150,
                    lang = :zh,
                )
                @test !isempty(pcm3d_res.files)
                @test isfile(joinpath(pcm3d_out, "fig01_pcm_3d_performance_ribbon.png"))
                @test isfile(joinpath(pcm3d_out, "fig03_pcm_3d_perf_accuracy_trajectories.png"))
                @test isfile(joinpath(pcm3d_out, "fig04_pcm_3d_composite_panel.pdf"))
            end
        end
    end
end
