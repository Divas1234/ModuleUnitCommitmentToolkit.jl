using Documenter
using Literate
using ModuleUnitCommitmentToolkit

DocMeta.setdocmeta!(
    ModuleUnitCommitmentToolkit,
    :DocTestSetup,
    :(using ModuleUnitCommitmentToolkit);
    recursive = true,
)

# 控制 Literate.jl 构建行为：
# - DOCS_EXECUTE_LITERATE=true  时执行所有教程中的 Julia 代码并嵌入真实运行输出
# - DOCS_BUILD_NOTEBOOKS=true   时同步导出 Jupyter Notebook (.ipynb) 与纯脚本 (.jl)
const EXECUTE_LITERATE = lowercase(get(ENV, "DOCS_EXECUTE_LITERATE", "false")) in ("1", "true", "yes")
const BUILD_NOTEBOOKS = lowercase(get(ENV, "DOCS_BUILD_NOTEBOOKS", "false")) in ("1", "true", "yes")

const TUTORIALS_DIR = joinpath(@__DIR__, "src", "tutorials")

"""
    literate_tutorials(; execute = EXECUTE_LITERATE, notebooks = BUILD_NOTEBOOKS)

仿照 JuMP.jl 文档流水线，遍历 `docs/src/tutorials/` 下全部 Literate `.jl` 源文件，
自动编译生成 Documenter 可用的 `.md` 页面（可选同步生成 `.ipynb` 笔记本）。
"""
function literate_tutorials(;
    execute::Bool = EXECUTE_LITERATE,
    notebooks::Bool = BUILD_NOTEBOOKS,
)
    for (root, _, files) in walkdir(TUTORIALS_DIR)
        for file in sort(files)
            endswith(file, ".jl") || continue
            input_path = joinpath(root, file)
            # 当 execute = false 时输出标准 ```julia 代码块，避免 Documenter 的 @example
            # 在无求解器或快速文档构建时触发全部 MILP/PCM 求解；
            # 当 DOCS_EXECUTE_LITERATE=true 时由 Literate 执行并嵌入真实输出。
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
    "简介 (Introduction)" => [
        "首页" => "index.md",
        "我应该使用本工具包吗？" => "should_i_use.md",
        "安装指南" => "installation.md",
    ],
    "教程 (Tutorials)" => [
        "教程总览" => "tutorials/overview.md",
        "快速入门 (Getting Started)" => [
            "新手入门：第一次 SCUC 求解" => "tutorials/getting_started/getting_started_with_toolkit.md",
            "多源数据加载与 PowerSystems.jl" => "tutorials/getting_started/data_and_powersystems.md",
            "配置体系、校准参数与结果报告" => "tutorials/getting_started/configuration_and_outputs.md",
            "调试、诊断与性能调优" => "tutorials/getting_started/debugging_and_performance.md",
        ],
        "物理建模 (Modeling)" => [
            "安全约束机组组合与直流潮流网络" => "tutorials/modeling/scuc_and_network.md",
            "储能系统 (BESS/PSS) 与柔性数据中心" => "tutorials/modeling/storage_and_data_centers.md",
            "频率安全约束与 H–D 频率安全域" => "tutorials/modeling/frequency_security_hd_region.md",
        ],
        "求解算法 (Algorithms)" => [
            "扩展型基准与多算法统一对比" => "tutorials/algorithms/benchmark_and_comparison.md",
            "强化多割 Benders 分解" => "tutorials/algorithms/benders_decomposition.md",
            "列与约束生成 (C&CG) 与 Wasserstein DRO" => "tutorials/algorithms/wasserstein_dro_ccg.md",
            "2×2 正交生产成本模拟 (PCM)" => "tutorials/algorithms/production_cost_modeling.md",
        ],
        "综合应用 (Applications)" => [
            "IEEE 30 节点含风电、调频与数据中心实战" => "tutorials/applications/ieee30_end_to_end.md",
            "本地 Web 控制台与批量实验流" => "tutorials/applications/web_dashboard.md",
        ],
    ],
    "使用手册 (Manual)" => [
        "模型、求解器与统一调度" => "manual/models_and_solvers.md",
        "数据结构与标幺值约定" => "manual/data_and_inputs.md",
        "模块化约束装配与扩展" => "manual/constraints_and_formulation.md",
        "求解结果、调度导出与可视化" => "manual/solutions_and_outputs.md",
        "运行时配置完整手册" => "manual/configuration.md",
    ],
    "API 参考 (API Reference)" => "api/reference.md",
    "背景知识 (Background)" => [
        "数学建模与算法公式参考" => "background/mathematical_formulation.md",
    ],
    "开发者文档 (Developer Docs)" => [
        "架构设计、扩展机制与测试规范" => "developers/extending_and_contributing.md",
    ],
]

const IS_CI = get(ENV, "CI", "false") == "true"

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
