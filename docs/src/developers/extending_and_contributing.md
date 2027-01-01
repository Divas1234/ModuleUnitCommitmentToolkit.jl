# 架构设计、扩展机制与测试规范 (Developer Docs)

本指南面向希望二次开发、扩展新物理设备/新求解算法或为 `ModuleUnitCommitmentToolkit.jl` 贡献代码的开发者。

---

## 1. 模块加载顺序与分层依赖

包入口文件 `src/ModuleUnitCommitmentToolkit.jl` 严格按**单向无环层次**加载子系统：

```mermaid
flowchart LR
    CORE["1. src/core/<br/>environment, runtime_config,<br/>optimizer_config, api_types, reporting"]
    REN["2. src/renewables/<br/>风电曲线与随机场景生成"]
    INP["3. src/input_data/<br/>Excel 与 PowerSystems 适配"]
    UC["4. src/unit_commitment/<br/>约束库、H-D 频率域、数据中心、校验"]
    PCM["5. src/production_cost/<br/>2×2 正交 PCM 引擎与解聚"]
    ALG["6. src/algorithms/<br/>Benchmark / 强化 Benders / DRO-CCG"]
    ORCH["7. src/core/<br/>solver_interface, diagnostics, deprecations"]

    CORE --> REN --> INP --> UC
    UC --> PCM
    UC --> ALG
    PCM --> ORCH
    ALG --> ORCH
```

### 目录职责边界

| 目录 | 职责 |
| --- | --- |
| `src/` | 预编译的核心领域类型、数据读取、SCUC 约束库、PCM 引擎、三大 UC 算法与统一编排层 |
| `tools/` | 命令行驱动、三算法批量对比脚本与 PCM 基准测试套件 |
| `config/` | 声明式运行时默认配置 (`config/runtime_config.toml`) |
| `examples/` | 面向用户的端到端可运行示例脚本（优先维护 `examples/unified_api/`） |
| `gui/` | 基于 Python 标准库的本地安全 Web 控制台与静态资源构建脚本 |
| `docs/` | Documenter.jl 文档源 (`docs/src/`) 与历史工程专题文档 |
| `test/` | 按 `core/`、`algorithms/`、`pcm/`、`powersystems/`、`gui/` 分层组织的自动化测试 |

---

## 2. 基于 Julia 多重派发的四大扩展点

本工具包遵循地道 Julia 设计哲学（Multiple Dispatch + Immutable Config），所有核心扩展点均可在**不修改核心源码**的情况下无缝接入：

### 扩展点 1：自定义求解器后端 (`SolverOptions` / `with_uc_optimizer`)

任意支持 [MathOptInterface.jl](https://jump.dev/MathOptInterface.jl/stable/) 的求解器（Gurobi、HiGHS、GLPK、CPLEX、SCIP、Xpress 等）都可以通过 `SolverOptions(optimizer = ...)` 或 `set_default_uc_optimizer!` 直接注入。

### 扩展点 2：自定义电网节点设备 (`device_net_injection`)

在 `src/unit_commitment/constraints/network.jl` 中，直流潮流线路约束通过泛型函数：

```julia
device_net_injection(model::Model, dev, s::Int, t::Int, gsdf_line::AbstractVector)
```

汇总所有节点设备净注入。新增氢能电解槽、电动汽车集群或虚拟电厂时，只需定义结构体并实现一个 `device_net_injection` 方法，然后通过 `add_transmission_constraints!(...; extra_devices = (dev,))` 传入。

### 扩展点 3：自定义求解算法类型 (`AbstractUCAlgorithm`)

继承 `AbstractUCAlgorithm` 并实现 `solve_uc(alg::MyCustomUCAlgorithm; kwargs...)`：

```julia
using ModuleUnitCommitmentToolkit

struct MyHeuristicUC <: AbstractUCAlgorithm
    max_time::Float64
end

function ModuleUnitCommitmentToolkit.solve_uc(
    alg::MyHeuristicUC;
    input = :excel,
    scenario_limit = 1,
    output_dir = "output/my_heuristic",
    kwargs...,
)
    data = load_uc_data(; input = input, scenario_limit = scenario_limit)
    # ... 执行自定义算法 ...
    details = (status = "OPTIMAL", objective = 0.0, lower_bound = 0.0, gap = 0.0)
    return UCSolveResult(:my_heuristic, Symbol(input), String(output_dir), details; runtime_seconds = 0.01)
end
```

### 扩展点 4：自定义 2×2 PCM 建模粒度或滚动策略

`run_pcm(formulation::AbstractPCMFormulation, policy::AbstractPCMHorizonPolicy; cfg, label)` 沿两条正交轴派发：
- 继承 `AbstractPCMFormulation` 可新增聚合/松弛建模方式；
- 继承 `AbstractPCMHorizonPolicy` 可新增新的前瞻交叠或随机滚动策略。

---

## 3. 测试套件组织与运行命令

开发或提交代码前，请按层次运行以下测试命令：

```bash
# 1. 全套轻量级单元测试（数秒完成，CI 必跑）
julia --project=. test/runtests.jl

# 2. 统一接口与强类型契约快速校验
julia --project=. test/core/test_fast_interface.jl

# 3. Benchmark / Benders / CCG 端到端单场景冒烟测试
julia --project=. test/algorithms/test_smoke_algorithms.jl

# 4. 2×2 PCM 与解聚专项测试
julia --project=. test/pcm/test_pcm_unified_entrypoints.jl
julia --project=. test/pcm/test_clustered_disaggregation.jl

# 5. PowerSystems 桥接专项测试
julia --project=. test/powersystems/test_powersystems_bridge.jl

# 6. 本地 Web 控制台安全与构建测试
python3 -m unittest discover -s test/gui -v
```

---

## 4. 代码与文档贡献规范

1. **命名规范**：公共导出 API 遵循 Julia BlueStyle（函数 `snake_case`、结构体 `PascalCase`、常量 `SCREAMING_SNAKE_CASE`），禁止在新增公共结构体或返回字典中引入新的 Unicode 键名；需要兼容历史键时请通过 `getproperty` 或 `UCScheduleResult` 转发。
2. **禁止全局状态泄漏**：所有新增运行时开关必须在 `config/runtime_config.toml` 或 `src/core/solver_interface.jl` 的 `_EXTRA_CALIBRATION_KEYS` 中注册，使其被 `known_uc_calibration_keys()` 识别；求解器属性优先通过 `SolverOptions` 传递而非在热循环中直接读 `ENV`。
3. **提交信息规范**：遵循 Conventional Commits（如 `feat(benders): ...`、`fix(pcm): ...`、`docs: ...`）。
4. **文档同步更新**：新增或修改公共导出接口、配置键或算法模式时，同步更新 `docs/src/` 中对应的教程、手册与 API 参考。
