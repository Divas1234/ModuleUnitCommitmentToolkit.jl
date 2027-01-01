using Documenter
using Literate
using ModuleUnitCommitmentToolkit

DocMeta.setdocmeta!(
    ModuleUnitCommitmentToolkit,
    :DocTestSetup,
    :(using ModuleUnitCommitmentToolkit);
    recursive = true,
)

# Literate.jl build controls:
# - DOCS_EXECUTE_LITERATE=true : execute tutorial Julia scripts and embed live outputs
# - DOCS_BUILD_NOTEBOOKS=true  : also export Jupyter notebooks (.ipynb)
const EXECUTE_LITERATE = lowercase(get(ENV, "DOCS_EXECUTE_LITERATE", "false")) in ("1", "true", "yes")
const BUILD_NOTEBOOKS = lowercase(get(ENV, "DOCS_BUILD_NOTEBOOKS", "false")) in ("1", "true", "yes")
const IS_CI = get(ENV, "CI", "false") == "true"

const TUTORIALS_DIR = joinpath(@__DIR__, "src", "tutorials")

"""
    literate_tutorials(; execute = EXECUTE_LITERATE, notebooks = BUILD_NOTEBOOKS)

Compile every Literate.jl `.jl` tutorial source under `docs/src/tutorials/` into
Documenter-compatible `.md` files (and optional `.ipynb` notebooks), following
the JuMP.jl documentation workflow.
"""
function literate_tutorials(;
    execute::Bool = EXECUTE_LITERATE,
    notebooks::Bool = BUILD_NOTEBOOKS,
)
    for (root, _, files) in walkdir(TUTORIALS_DIR)
        for file in sort(files)
            endswith(file, ".jl") || continue
            input_path = joinpath(root, file)
            # When `execute = false`, emit standard ```julia fences so Documenter does
            # not invoke MIP/PCM solvers during fast static builds.
            # When `DOCS_EXECUTE_LITERATE=true`, Literate executes each script and embeds output.
            md_kwargs = execute ?
                (; flavor = Literate.DocumenterFlavor(), execute = true, credit = true) :
                (; flavor = Literate.DocumenterFlavor(), execute = false, codefence = "```julia" => "```", credit = true)
            Literate.markdown(input_path, root; md_kwargs...)
            if notebooks
                Literate.notebook(
                    input_path,
                    root;
                    execute = execute,
                    credit = true,
                )
            end
        end
    end
    return nothing
end

@info "Compiling Literate.jl tutorials" execute = EXECUTE_LITERATE notebooks = BUILD_NOTEBOOKS
literate_tutorials()

const PAGES = [
    "Introduction" => [
        "Overview" => "index.md",
        "Should you use this toolkit?" => "should_i_use.md",
        "Installation Guide" => "installation.md",
    ],
    "Tutorials" => [
        "Tutorials Overview" => "tutorials/overview.md",
        "Getting started" => [
            "Getting started with ModuleUnitCommitmentToolkit" => "tutorials/getting_started/getting_started_with_toolkit.md",
            "Data loading and PowerSystems.jl" => "tutorials/getting_started/data_and_powersystems.md",
            "Configuration, calibration, and reporting" => "tutorials/getting_started/configuration_and_outputs.md",
            "Debugging and performance tips" => "tutorials/getting_started/debugging_and_performance.md",
        ],
        "Modeling" => [
            "SCUC and DC-OPF network constraints" => "tutorials/modeling/scuc_and_network.md",
            "Energy storage (BESS) and flexible data centers" => "tutorials/modeling/storage_and_data_centers.md",
            "Frequency security and H-D security regions" => "tutorials/modeling/frequency_security_hd_region.md",
        ],
        "Algorithms" => [
            "Extensive-form benchmark and comparison" => "tutorials/algorithms/benchmark_and_comparison.md",
            "Strengthened multi-cut Benders decomposition" => "tutorials/algorithms/benders_decomposition.md",
            "Column-and-constraint generation and Wasserstein DRO" => "tutorials/algorithms/wasserstein_dro_ccg.md",
            "2x2 Production Cost Modeling (PCM)" => "tutorials/algorithms/production_cost_modeling.md",
        ],
        "Applications" => [
            "IEEE 30-bus frequency and data-center study" => "tutorials/applications/ieee30_end_to_end.md",
            "Local web dashboard and batch workflows" => "tutorials/applications/web_dashboard.md",
        ],
    ],
    "Manual" => [
        "Models, solvers, and dispatch" => "manual/models_and_solvers.md",
        "Data structures and per-unit conventions" => "manual/data_and_inputs.md",
        "Modular constraints and extensions" => "manual/constraints_and_formulation.md",
        "Solutions, schedules, and visualization" => "manual/solutions_and_outputs.md",
        "Runtime configuration reference" => "manual/configuration.md",
    ],
    "API Reference" => "api/reference.md",
    "Background" => [
        "Mathematical formulation" => "background/mathematical_formulation.md",
    ],
    "Developer Docs" => [
        "Architecture, extensions, and testing" => "developers/extending_and_contributing.md",
    ],
]

makedocs(;
    modules = [ModuleUnitCommitmentToolkit],
    sitename = "ModuleUnitCommitmentToolkit.jl",
    authors = "YipingYUAN and contributors",
    repo = Documenter.Remotes.GitHub("Divas1234", "ModuleUnitCommitmentToolkit.jl"),
    remotes = IS_CI ? Dict() : nothing,
    format = Documenter.HTML(;
        prettyurls = IS_CI,
        repolink = "https://github.com/Divas1234/ModuleUnitCommitmentToolkit.jl",
        collapselevel = 2,
        sidebar_sitename = true,
        edit_link = "main",
    ),
    pages = PAGES,
    checkdocs = :none,
    warnonly = [:missing_docs, :cross_references],
)
