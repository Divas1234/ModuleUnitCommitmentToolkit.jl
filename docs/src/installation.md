# 安装指南 (Installation Guide)

本指南将带你完成 Julia 运行环境、`ModuleUnitCommitmentToolkit.jl` 以及 MIP/LP 求解器的安装与验证。

## 1. 环境要求

- **Julia**：`1.10` 及以上版本（推荐通过 [juliaup](https://github.com/JuliaLang/juliaup) 管理 Julia 版本）。
- **求解器**：
  - **推荐（生产与大规模实验）**：[Gurobi](https://www.gurobi.com/)（学术用户可免费申请 Academic License）搭配 `Gurobi.jl`。
  - **开源替代（轻量测试与无商业许可环境）**：`GLPK.jl`（已在 `Project.toml` 中内置）或 `HiGHS.jl`（推荐的开源高性能 MILP 求解器）。
- **Python 3.11+**（可选）：仅在启动本地 Web 控制台 (`gui/server.py`) 时需要，不依赖第三方 Python 包。

## 2. 获取仓库与实例化环境

从本地克隆目录初始化项目依赖：

```bash
git clone <your-repo-url> ModuleUnitCommitmentToolkit.jl
cd ModuleUnitCommitmentToolkit.jl
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

如果你想在**其他 Julia 项目或研究脚本**中以开发模式引用本工具包：

```julia
using Pkg
Pkg.develop(path = "/绝对路径/ModuleUnitCommitmentToolkit.jl")
```

## 3. 配置与验证求解器

### 3.1 使用 Gurobi（默认）

确保本机已安装 Gurobi 并正确设置 `GUROBI_HOME` 与许可证文件（`gurobi.lic`），然后验证：

```bash
julia --project=. -e 'using Gurobi; println(Gurobi.Env())'
```

如果顺利打印出 Gurobi 环境对象且无许可证报错，说明默认求解器已就绪。

### 3.2 使用开源求解器（HiGHS 或 GLPK）

若当前机器未安装 Gurobi，可以随时通过 `SolverOptions`、`with_uc_optimizer` 或 `set_default_uc_optimizer!` 切换为开源求解器，**无需修改任何工具包源码**：

```julia
using ModuleUnitCommitmentToolkit
using GLPK   # 已包含在 Project.toml 中；或先 Pkg.add("HiGHS") 后 using HiGHS

# 方式一：设置为当前会话的默认求解器
set_default_uc_optimizer!(GLPK.Optimizer)

# 方式二：仅在单次 solve_uc 调用中指定求解器（线程安全）
result = solve_uc(
    algorithm = :benchmark,
    input = :excel,
    scenario_limit = 1,
    optimizer = GLPK.Optimizer,
    solver_options = SolverOptions(mip_gap = 0.01, silent = true),
    verbosity = :summary,
)
```

!!! note "关于开源求解器的性能与特性说明"
    - 对于小规模算例（例如 3~30 节点、`scenario_limit = 1..3`），HiGHS 和 GLPK 均可顺利完成求解。
    - 对于 118 节点大规模 MILP、多场景 Benders/CCG 或 168 小时 PCM 基准对比，强烈推荐使用 **Gurobi** 或 **HiGHS**。
    - 本工具包的 `apply_solver_options!` 会通过 `MathOptInterface` 标准属性自动屏蔽后端不支持的私有参数（例如在 GLPK/HiGHS 下自动跳过 Gurobi 专用的 `NumericFocus`），不会引发报错。

## 4. 验证安装是否成功

运行轻量级单元测试套件和快速统一接口校验：

```bash
# 运行完整轻量测试套件（通常数秒完成）
julia --project=. test/runtests.jl

# 运行统一接口快速自检
julia --project=. test/core/test_fast_interface.jl
```

如果希望运行包含端到端优化求解的冒烟测试（Benchmark / Benders / CCG 各 1 场景）：

```bash
julia --project=. test/algorithms/test_smoke_algorithms.jl
```

## 5. REPL 交互式开发提示

在 Julia REPL 中调试或更新源码后，请注意：

!!! warning "修改结构体字段后需重启 REPL"
    `UCSolveRequest`、`UCProblemData`、`SolverOptions`、`PCMConfig` 等均为公共结构体。如果在拉取代码或修改结构体定义后仍在旧的 Julia REPL 会话中执行代码，Julia 无法热替换已有 `struct` 定义。遇到字段不匹配或方法签名异常时，请退出并重启 Julia 会话。

## 常见问题排查

- **`Gurobi.jl` 编译失败**：确认 `GUROBI_HOME` 环境变量指向 Gurobi 安装目录的对应平台子目录（例如 `.../gurobi1100/macos_universal2`），然后运行 `julia --project=. -e 'using Pkg; Pkg.build("Gurobi")'`。
- **首次加载较慢**：Julia 会在首次 `using ModuleUnitCommitmentToolkit` 时对 `JuMP`、`PowerSystems`、`Plots` 及本包核心算法进行预编译；后续加载速度会大幅提升。
- **默认算例文件缺失**：确认 `data/data.xlsx` 存在于项目根目录。工具包内部路径解析以项目根目录为基准，无论你从哪个工作目录启动 Julia，只要 `--project=` 指向仓库根目录即可正确定位数据与默认配置。
