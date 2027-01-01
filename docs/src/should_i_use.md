# 我应该使用 ModuleUnitCommitmentToolkit.jl 吗？

类似于 JuMP.jl 文档中的 *Should you use JuMP?*，本页帮助你快速判断 `ModuleUnitCommitmentToolkit.jl` 是否匹配你的科研课题或工程需求。

## 核心适用场景

如果你的工作符合以下任意一项，本工具包可以显著减少你的重复建模工作，并提供可复现的算法基准：

1. **需要在统一数据与统一口径下对比多种 UC 算法**
   - 用同一套输入数据（Excel 或 `PowerSystems.jl` 系统）一键切换 `:benchmark`（扩展型基准）、`:benders`（强化多割 Benders）与 `:ccg`（Wasserstein DRO-C&CG），自动保证负荷削减惩罚、弃风惩罚、目标函数口径和结果输出表格完全一致。
2. **研究高比例新能源电力系统的频率安全约束机组组合**
   - 需要同时考虑常规机组惯量/阻尼/调速器参数（`H, D, K, F, T, R`）与风电虚拟惯量/虚拟阻尼（`Fcmode, Kw, Rw, Mw, Dw, Tw`）；
   - 需要对比传统的三特征仿射拟合频率约束 (`"legacy"`) 与基于二阶系统频率响应 (SFR) 解析解构造的纯 MILP **惯量–阻尼频率安全域 (H–D FRSR)** 线性割平面 (`"hd_region"` / `"hybrid"`)，甚至开展多区域分群频率安全评估。
3. **研究储能 (BESS/PSS) 与柔性数据中心耦合调度**
   - 需要对储能充放电互斥、爬坡、荷电状态 (SoC) 循环次数限制以及 Benders 主子问题中的储能二元逻辑割进行联合建模；
   - 需要将具有算力负载与电压/频率响应特性的数据中心挂载至电网节点，考察其对直流潮流与系统调度的影响。
4. **研究不确定性优化（随机规划与 Wasserstein DRO）**
   - 需要基于风电场景池进行两阶段随机 SCUC 求解，或引入 Wasserstein 距离模糊集构造最恶劣概率分布，定量分析鲁棒半径 `CCG_DRO_RADIUS` 对调度成本与可靠性的影响。
5. **开展多日/周/长周期生产成本模拟 (PCM) 加速与精度权衡**
   - 需要在同一框架下系统对比 **单机 vs 同质机组聚类** 与 **固定滚动窗口 vs CART 自适应交叠窗口** 构成的 2×2 正交实验矩阵，并附带驻留流路径解聚与 PTDF 网络校验。
6. **希望用标准电力系统生态（PowerSystems.jl）快速验证算法**
   - 内置 `:ieee6`、`:ieee14`、`:ieee24`、`:ieee30`、`:ieee118`、`:c_sys5_all_components`、`:rts_gmlc` 等算例别名，无需手工拼接底层矩阵即可启动实验。

## 什么时候可能需要其他工具？

为了避免选型偏差，以下场景**不属于**本工具包的默认设计目标：

| 你的需求 | 现状与建议 |
| --- | --- |
| **交流最优潮流 (AC-OPF) / 非线性电压无功优化** | 本工具包网络模型采用基于发电转移分布因子 (GSDF / PTDF) 的**直流潮流 (DC-OPF)**。若需完整 AC-OPF 或二阶锥松弛，建议结合 [PowerModels.jl](https://github.com/lanl-ansi/PowerModels.jl)。 |
| **电磁暂态 (EMT) 或毫秒级机电暂态仿真** | 本工具包的频率安全模块基于二阶 SFR 准解析物理模型提取 MILP 线性割，用于日前/滚动调度决策而非时域波形仿真。 |
| **从零学习一般性数学规划语法** | 本工具包面向电力系统机组组合专业领域封装；若想学习通用 LP/MIP/NLP 语法，建议先阅读 [JuMP.jl 官方入门教程](https://jump.dev/JuMP.jl/stable/tutorials/getting_started/getting_started_with_JuMP/)。 |
| **完全脱离 Julia 生态的纯 Python 项目** | 求解内核全部基于 Julia + JuMP 编写。不过本工具包提供了基于 Python 标准库启动的本地 Web 控制台 (`gui/server.py`)，可在浏览器中配置参数、触发求解与查看结果。 |

## 核心设计原则

- **单一统一入口**：应用代码优先调用 `solve_uc(...)` 或 `solve_uc(UCSolveRequest(...))`，无需关心底层脚本加载顺序。
- **无全局状态污染**：通过 `SolverOptions`（基于 `task_local_storage`）与单次请求级 `calibration` 覆写参数，支持多线程并发参数扫描且不污染全局 `ENV`。
- **求解器无关**：默认支持 Gurobi，同时可无缝切换至开源求解器（如 HiGHS、GLPK）用于测试与轻量化实验。
- **科研可复现性**：每次求解默认将输入边界、有效配置、迭代历史、成本拆解与调度矩阵导出为结构化 CSV，便于直接绘图或写入论文表格。
