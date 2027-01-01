# 求解结果、调度导出与可视化 (Solutions & Outputs)

本页说明如何统一解析 `UCSolveResult`、读写详细调度文件以及调用内置的可视化与 H–D 频率轨迹分析工具。

---

## 1. `UCSolveResult` 统一字段契约

每次调用 `solve_uc` 都返回 `UCSolveResult{T}`，保证所有算法族拥有一致的最小顶层字段：

| 字段 | 类型 | 含义 |
| --- | --- | --- |
| `algorithm` | `Symbol` | 实际执行的算法标识（如 `:benchmark`, `:benders`, `:ccg`, `:pcm_clustered`） |
| `input` | `Symbol` | 输入数据源（`:excel`, `:powersystems`, `:powersystems_csv`） |
| `output_dir` | `String` | 本次运行实际写入的结果根目录 |
| `status` | `String` | 规范化的求解状态（如 `"OPTIMAL"`, `"CONVERGED"`） |
| `objective` | `Union{Nothing, Float64}` | 最优或当前最好可行目标函数值 |
| `lower_bound` | `Union{Nothing, Float64}` | 全局下界（若算法提供） |
| `gap` | `Union{Nothing, Float64}` | 相对或绝对收敛间隙 |
| `runtime_seconds` | `Union{Nothing, Float64}` | 端到端求解耗时（秒） |
| `details` | `NamedTuple` | 算法专有底层返回字典（支持属性转发与 `result[:key]` 访问） |

```julia
# 推荐写法：读取公共字段 + hasproperty 防御性访问专有字段
println(result.status, " => ", result.objective)
if hasproperty(result, :history) && result.history !== nothing
    println("记录迭代步数: ", length(result.history))
end
```

---

## 2. 分层报告打印与 CSV 落盘

```julia
# 仅打印紧凑 4 段摘要（不生成完整详细表）
print_uc_result(result; detail = false)

# 打印完整 9 层报告，并将每张 DataFrame 写入 result.output_dir/result/01_*.csv .. 09_*.csv
print_uc_result(result; detail = true)
```

生成的 CSV 文件列表：
- `01_request.csv`：算法与输入请求信息
- `02_status.csv`：状态、目标值、下界、间隙、运行时间
- `03_progress.csv`：迭代次数与收敛状态
- `04_input_data.csv`：系统各维度计数
- `05_effective_config.csv`：实际生效的 `UCConfig`
- `06_model_solver.csv`：模型规模与求解器信息
- `07_iteration_history.csv`：逐轮迭代上下界轨迹
- `08_cost_breakdown.csv`：燃料、启停、切负荷、弃风等分项成本
- `09_algorithm_diagnostics.csv`：算法附加诊断指标（如有）

---

## 3. 详细调度矩阵的保存、读取与 `UCScheduleResult`

底层提供了调度结果与功率平衡的持久化辅助函数：

- `save_uc_results(...)`（兼容别名 `save_details_scheduled_results`）：将机组启停、出力、备用、弃风与切负荷矩阵导出至 `<output_dir>/<algorithm>/<run_id>/scheduling/`；
- `read_uc_results(...)`：从磁盘重新加载已保存的调度字典；
- `save_power_balance_result(...)`：导出各时段有功功率平衡分项表；
- `UCScheduleResult(raw_dict)`：将含 Unicode 键（`"x₀"`, `"u₀"`, `"v₀"`, `"p₀"`, `"pᵨ"`, `"pᵩ"`, `"seq_sr⁺"`, `"seq_sr⁻"`）的字典包装为纯 ASCII 属性对象（`commitment`, `startup`, `shutdown`, `dispatch`, `load_shed`, `wind_curtail`, `reserve_up`, `reserve_down`, `total_cost`），同时保留 `res["x₀"]` 字典索引兼容。

---

## 4. 内置可视化与 H–D 频率轨迹导出

### 终端快速 Unicode 曲线

在无图形界面的 SSH 服务器终端中，可直接用 `plot_unicode_profiles` 打印负荷/风电/出力 ASCII 曲线。

### H–D 时变频率安全域评估与可视化

在完成含频率约束的 SCUC 求解后，可提取最优启停矩阵 `x_sol` 并生成完整的时变 H–D 安全轨迹分析与图表：

```julia
# 1. 计算每个时段的系统同步惯量 H_sync(t)、阻尼 D_sync(t) 与频率安全裕度
traj_df = evaluate_uc_hd_trajectory(units, winds, x_sol, hd_params)

# 2. 绘制时变 H-D 频率安全域与 24 小时运行点轨迹
plt = plot_hd_time_varying_region(hd_region, traj_df; cuts = cuts)

# 3. 一键导出轨迹 CSV、割平面 CSV、摘要表与图像文件
export_hd_frequency_analysis(
    units,
    winds,
    x_sol;
    output_dir = "output/hd_analysis",
    file_prefix = "my_case",
)
```
