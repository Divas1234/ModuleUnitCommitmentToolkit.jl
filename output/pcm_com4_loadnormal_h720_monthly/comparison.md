# PCM 三方案统一计算结果与性能对比

- 输入：`C:\Users\15703\orca\workspaces\ModuleUnitCommitmentToolkit.jl\电机\data\data_118_clustered_pcm.xlsx`
- 场景：baseline
- 方法：standard, clustered_pcm, adaptive_overlap, clustered_adaptive_overlap
- 滚动范围：30 × 24 h
- 成本、耗时和内存均按重复实验中位数汇总；失败样本不参与成本中位数。

## 汇总指标

| profile | method | solver | successful_runs | success_rate_pct | median_simulation_time_sec | median_offline_training_time_sec | median_offline_preprocess_time_sec | median_wall_time_sec | median_peak_rss_mb | median_total_cost | speedup_vs_standard | cost_delta_pct | cluster_fallbacks | mean_overlap_hours | ramp_event_intervals | reference_repairs | mean_pre_repair_cost_gap_pct |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| baseline | standard | gurobi | 0 | 0.0 | NA | 0.0 | 0.0 | NA | 1603.41796875 | 0.0 | NA | NA | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| baseline | clustered_pcm | gurobi | 0 | 0.0 | NA | 0.0 | 0.0 | NA | 3498.95703125 | 0.0 | NA | NA | 1.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| baseline | adaptive_overlap | gurobi | 1 | 100.0 | 434.0620000362396 | 126.33200001716614 | 0.0 | 596.5202883 | 2087.625 | 6.736769554024518e7 | NA | NA | 0.0 | 12.0 | 0.0 | 0.0 | 0.0 |
| baseline | clustered_adaptive_overlap | gurobi | 1 | 100.0 | 773.8120002746582 | 142.11299991607666 | 0.0009999275207519531 | 951.8268592 | 2490.1796875 | 6.726890317984709e7 | NA | NA | 0.0 | 12.0 | 0.0 | 0.0 | 0.0 |

## 规模与降维

| profile | method | physical_units | equivalent_units | state_reduction_pct | median_integer_variables | integer_reduction_pct | median_allocated_mb | allocated_delta_pct |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| baseline | standard | 108.0 | 108.0 | 0.0 | 7776.0 | 0.0 | NA | NA |
| baseline | clustered_pcm | 108.0 | 31.0 | 71.2962962962963 | 2232.0 | 71.2962962962963 | NA | NA |
| baseline | adaptive_overlap | 108.0 | 108.0 | 0.0 | 7776.0 | 0.0 | 392485.1543865204 | NA |
| baseline | clustered_adaptive_overlap | 108.0 | 31.0 | 71.2962962962963 | 2232.0 | 71.2962962962963 | 86417.71961402893 | NA |

## clustered_pcm 关键中间过程

该表保留每次聚类主问题尝试及其后验解群校核结果；`failed` 表示该聚合解未通过物理单机路径校核，随后进入安全回退。

| profile | run | interval | attempt | physical_units | equivalent_units | state_reduction_pct | status | failure_stage | diagnostic |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| baseline | 1 | 1 | 1 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 2 | 1 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |
| baseline | 1 | 3 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 4 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 5 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 6 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 7 | 1 | 108 | 34 | 68.5 | attempted |  |  |
| baseline | 1 | 7 | 2 | 108 | 34 | 68.5 | attempted |  |  |
| baseline | 1 | 7 | 3 | 108 | 34 | 68.5 | failed | cluster_master | INFEASIBLE |
| baseline | 1 | 0 | 1 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 0 | 2 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 0 | 3 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 0 | 4 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 0 | 5 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 0 | 6 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 0 | 7 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 0 | 8 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 0 | 9 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 0 | 10 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 0 | 11 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 0 | 12 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 0 | 13 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 0 | 14 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 0 | 15 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 0 | 16 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 0 | 17 | 108 | 38 | 64.8 | completed |  | ✓ True clustered UC completed (38 virtual units) |
| baseline | 1 | 0 | 18 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 0 | 19 | 108 | 39 | 63.9 | completed |  | ✓ True clustered UC completed (39 virtual units) |
| baseline | 1 | 0 | 20 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 0 | 21 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 0 | 22 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 0 | 23 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 0 | 24 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 0 | 25 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 0 | 26 | 108 | 39 | 63.9 | completed |  | ✓ True clustered UC completed (39 virtual units) |
| baseline | 1 | 0 | 27 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 0 | 28 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 0 | 29 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 0 | 30 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |
| baseline | 1 | 0 | 31 | 108 | 38 | 64.8 | completed |  | ✓ True clustered UC completed (38 virtual units) |
| baseline | 1 | 0 | 32 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 0 | 33 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 0 | 34 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 0 | 35 | 108 | 38 | 64.8 | completed |  | ✓ True clustered UC completed (38 virtual units) |
| baseline | 1 | 0 | 36 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 0 | 37 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 0 | 38 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |

## adaptive_overlap 关键中间过程

该表保留每个滚动区间的交叠窗决策来源、最终交叠长度和实际求解时域。

| profile | run | Interval_ID | Steady_State_Overlap_h | Unit_Dwell_Overlap_h | Ramp_Event_Detected | Ramp_Overlap_h | Limiting_Factor | Final_Adaptive_Overlap_h | Total_Solved_Horizon_h | Subproblem_SolveTime_sec | Optimization_Status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| baseline | 1 | 1 | 12 | 0 | false | 0 | steady | 12 | 36 | 23.693000078201294 | OK |
| baseline | 1 | 2 | 12 | 6 | false | 0 | steady | 12 | 36 | 5.808000087738037 | OK |
| baseline | 1 | 3 | 12 | 2 | false | 0 | steady | 12 | 36 | 9.979000091552734 | OK |
| baseline | 1 | 4 | 12 | 6 | false | 0 | steady | 12 | 36 | 9.71399998664856 | OK |
| baseline | 1 | 5 | 12 | 2 | false | 0 | steady | 12 | 36 | 16.874000072479248 | OK |
| baseline | 1 | 6 | 12 | 6 | false | 0 | steady | 12 | 36 | 7.733000040054321 | OK |
| baseline | 1 | 7 | 12 | 1 | false | 0 | steady | 12 | 36 | 11.32800006866455 | OK |
| baseline | 1 | 8 | 12 | 7 | false | 0 | steady | 12 | 36 | 12.666999816894531 | OK |
| baseline | 1 | 9 | 12 | 7 | false | 0 | steady | 12 | 36 | 8.174000024795532 | OK |
| baseline | 1 | 10 | 12 | 1 | false | 0 | steady | 12 | 36 | 9.519999980926514 | OK |
| baseline | 1 | 11 | 12 | 5 | false | 0 | steady | 12 | 36 | 11.431999921798706 | OK |
| baseline | 1 | 12 | 12 | 2 | false | 0 | steady | 12 | 36 | 19.85599994659424 | OK |
| baseline | 1 | 13 | 12 | 7 | false | 0 | steady | 12 | 36 | 16.895999908447266 | OK |
| baseline | 1 | 14 | 12 | 1 | false | 0 | steady | 12 | 36 | 27.30999994277954 | OK |
| baseline | 1 | 15 | 12 | 7 | false | 0 | steady | 12 | 36 | 17.973000049591064 | OK |
| baseline | 1 | 16 | 12 | 8 | false | 0 | steady | 12 | 36 | 10.10700011253357 | OK |
| baseline | 1 | 17 | 12 | 1 | false | 0 | steady | 12 | 36 | 16.15400004386902 | OK |
| baseline | 1 | 18 | 12 | 4 | false | 0 | steady | 12 | 36 | 13.82800006866455 | OK |
| baseline | 1 | 19 | 12 | 1 | false | 0 | steady | 12 | 36 | 19.540000200271606 | OK |
| baseline | 1 | 20 | 12 | 7 | false | 0 | steady | 12 | 36 | 16.688000202178955 | OK |
| baseline | 1 | 21 | 12 | 6 | false | 0 | steady | 12 | 36 | 14.42199993133545 | OK |
| baseline | 1 | 22 | 12 | 5 | false | 0 | steady | 12 | 36 | 16.691999912261963 | OK |
| baseline | 1 | 23 | 12 | 3 | false | 0 | steady | 12 | 36 | 10.875999927520752 | OK |
| baseline | 1 | 24 | 12 | 3 | false | 0 | steady | 12 | 36 | 13.736999988555908 | OK |
| baseline | 1 | 25 | 12 | 7 | false | 0 | steady | 12 | 36 | 14.921000003814697 | OK |
| baseline | 1 | 26 | 12 | 4 | false | 0 | steady | 12 | 36 | 20.617999792099 | OK |
| baseline | 1 | 27 | 12 | 7 | false | 0 | steady | 12 | 36 | 15.796000003814697 | OK |
| baseline | 1 | 28 | 12 | 3 | false | 0 | steady | 12 | 36 | 12.585999965667725 | OK |
| baseline | 1 | 29 | 12 | 7 | false | 0 | steady | 12 | 36 | 14.742000102996826 | OK |
| baseline | 1 | 30 | 12 | 6 | false | 0 | steady | 12 | 36 | 13.25 | OK |
| baseline | 1 | 1 | 12 | 0 | false | 0 | steady | 12 | 36 | 15.69700002670288 | OK |
| baseline | 1 | 2 | 12 | 6 | false | 0 | steady | 12 | 36 | 26.386000156402588 | OK |
| baseline | 1 | 3 | 12 | 1 | false | 0 | steady | 12 | 36 | 14.631999969482422 | OK |
| baseline | 1 | 4 | 12 | 5 | false | 0 | steady | 12 | 36 | 15.361000061035156 | OK |
| baseline | 1 | 5 | 12 | 0 | false | 0 | steady | 12 | 36 | 48.644999980926514 | OK |
| baseline | 1 | 6 | 12 | 6 | false | 0 | steady | 12 | 36 | 23.667999982833862 | OK |
| baseline | 1 | 7 | 12 | 1 | false | 0 | steady | 12 | 36 | 27.800999879837036 | OK |
| baseline | 1 | 8 | 12 | 6 | false | 0 | steady | 12 | 36 | 26.96299982070923 | OK |
| baseline | 1 | 9 | 12 | 3 | false | 0 | steady | 12 | 36 | 24.14299988746643 | OK |
| baseline | 1 | 10 | 12 | 1 | false | 0 | steady | 12 | 36 | 30.734999895095825 | OK |
| baseline | 1 | 11 | 12 | 5 | false | 0 | steady | 12 | 36 | 28.567999839782715 | OK |
| baseline | 1 | 12 | 12 | 1 | false | 0 | steady | 12 | 36 | 26.749000072479248 | OK |
| baseline | 1 | 13 | 12 | 6 | false | 0 | steady | 12 | 36 | 30.312000036239624 | OK |
| baseline | 1 | 14 | 12 | 1 | false | 0 | steady | 12 | 36 | 29.777999877929688 | OK |
| baseline | 1 | 15 | 12 | 7 | false | 0 | steady | 12 | 36 | 35.72000002861023 | OK |
| baseline | 1 | 16 | 12 | 3 | false | 0 | steady | 12 | 36 | 29.1010000705719 | OK |
| baseline | 1 | 17 | 12 | 1 | false | 0 | steady | 12 | 36 | 20.29100012779236 | OK |
| baseline | 1 | 18 | 12 | 4 | false | 0 | steady | 12 | 36 | 22.64199995994568 | OK |
| baseline | 1 | 19 | 12 | 0 | false | 0 | steady | 12 | 36 | 21.646999835968018 | OK |
| baseline | 1 | 20 | 12 | 6 | false | 0 | steady | 12 | 36 | 20.100000143051147 | OK |
| baseline | 1 | 21 | 12 | 1 | false | 0 | steady | 12 | 36 | 22.639999866485596 | OK |
| baseline | 1 | 22 | 12 | 6 | false | 0 | steady | 12 | 36 | 26.203999996185303 | OK |
| baseline | 1 | 23 | 12 | 3 | false | 0 | steady | 12 | 36 | 31.207000017166138 | OK |
| baseline | 1 | 24 | 12 | 1 | false | 0 | steady | 12 | 36 | 26.26699995994568 | OK |
| baseline | 1 | 25 | 12 | 3 | false | 0 | steady | 12 | 36 | 27.20300006866455 | OK |
| baseline | 1 | 26 | 12 | 6 | false | 0 | steady | 12 | 36 | 25.17300009727478 | OK |
| baseline | 1 | 27 | 12 | 6 | false | 0 | steady | 12 | 36 | 24.744999885559082 | OK |
| baseline | 1 | 28 | 12 | 1 | false | 0 | steady | 12 | 36 | 20.21399998664856 | OK |
| baseline | 1 | 29 | 12 | 6 | false | 0 | steady | 12 | 36 | 20.117999792099 | OK |
| baseline | 1 | 30 | 12 | 3 | false | 0 | steady | 12 | 36 | 29.91599988937378 | OK |

## 解释口径

- 存在 `integrated_uc` 时，成本误差以完整时域单机 UC 为基准；否则仅兼容性回退到 standard。
- `median_simulation_time_sec` 是在线 PCM 仿真时间；ML 训练和聚类预处理分别单列，不计入该指标。
- 聚类回退次数和 adaptive 的交叠窗来自各自运行日志/统计文件，不用缺失值替代。
- `reference_repairs` 表示组合方法因提交期物理成本偏差超限而采用单机参考解的窗口数；修复前偏差单独保留。

原始逐次计量见 `metrics.csv`，聚合结果见 `summary.csv`，相对基线结果见 `comparison.csv`。

