# PCM 三方案统一计算结果与性能对比

- 输入：`c:\Users\15703\orca\workspaces\ModuleUnitCommitmentToolkit.jl\电机\data\data_118_clustered_pcm_8760.xlsx`
- 场景：baseline
- 方法：standard, clustered_pcm, adaptive_overlap
- 滚动范围：365 × 24 h
- 成本、耗时和内存均按重复实验中位数汇总；失败样本不参与成本中位数。

## 汇总指标

| profile | method | solver | successful_runs | success_rate_pct | median_simulation_time_sec | median_offline_training_time_sec | median_offline_preprocess_time_sec | median_wall_time_sec | median_peak_rss_mb | median_total_cost | speedup_vs_standard | cost_delta_pct | cluster_fallbacks | mean_overlap_hours | ramp_event_intervals | reference_repairs | mean_pre_repair_cost_gap_pct |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| baseline | standard | gurobi | 1 | 100.0 | 1722.3040001392365 | 0.0 | 0.0 | 1742.1064092 | 1727.5546875 | 7.5909542046673e8 | 1.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| baseline | clustered_pcm | gurobi | 0 | 0.0 | NA | 0.0 | 0.0 | NA | 1936.0390625 | 0.0 | NA | -100.0 | 1.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| baseline | adaptive_overlap | gurobi | 0 | 0.0 | NA | 0.0 | 0.0 | NA | 2024.3984375 | NA | NA | NA | 0.0 | NA | 0.0 | 0.0 | NA |

## 规模与降维

| profile | method | physical_units | equivalent_units | state_reduction_pct | median_integer_variables | integer_reduction_pct | median_allocated_mb | allocated_delta_pct |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| baseline | standard | 108.0 | 108.0 | 0.0 | 7776.0 | 0.0 | 1.6940616627912521e6 | 0.0 |
| baseline | clustered_pcm | 108.0 | 31.0 | 71.2962962962963 | 2232.0 | 71.2962962962963 | NA | NA |
| baseline | adaptive_overlap | 108.0 | 108.0 | 0.0 | 7776.0 | 0.0 | NA | NA |

## clustered_pcm 关键中间过程

该表保留每次聚类主问题尝试及其后验解群校核结果；`failed` 表示该聚合解未通过物理单机路径校核，随后进入安全回退。

| profile | run | interval | attempt | physical_units | equivalent_units | state_reduction_pct | status | failure_stage | diagnostic |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| baseline | 1 | 1 | 1 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 2 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 3 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 4 | 1 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 5 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 6 | 1 | 108 | 37 | 65.7 | completed |  | ✓ True clustered UC completed (37 virtual units) |
| baseline | 1 | 7 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 8 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 9 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 10 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 11 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 12 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 13 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 14 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 15 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 16 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 17 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 18 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 19 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 20 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 21 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 22 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 23 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 24 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 25 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 26 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 27 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 28 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 29 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 30 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 31 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 32 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 33 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 34 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 35 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 36 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 37 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 38 | 1 | 108 | 37 | 65.7 | completed |  | ✓ True clustered UC completed (37 virtual units) |
| baseline | 1 | 39 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 40 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 41 | 1 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |
| baseline | 1 | 42 | 1 | 108 | 37 | 65.7 | completed |  | ✓ True clustered UC completed (37 virtual units) |
| baseline | 1 | 43 | 1 | 108 | 38 | 64.8 | completed |  | ✓ True clustered UC completed (38 virtual units) |
| baseline | 1 | 44 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 45 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 46 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 47 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 48 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 49 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 50 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 51 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 52 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 53 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 54 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 55 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 56 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 57 | 1 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |
| baseline | 1 | 58 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 59 | 1 | 108 | 37 | 65.7 | completed |  | ✓ True clustered UC completed (37 virtual units) |
| baseline | 1 | 60 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 61 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 62 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 63 | 1 | 108 | 37 | 65.7 | completed |  | ✓ True clustered UC completed (37 virtual units) |
| baseline | 1 | 64 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 65 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 66 | 1 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |
| baseline | 1 | 67 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 68 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 69 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 70 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 71 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 72 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 73 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 74 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 75 | 1 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 76 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 77 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 78 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 79 | 1 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |
| baseline | 1 | 80 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 81 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 82 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 83 | 1 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |
| baseline | 1 | 84 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 85 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 86 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 87 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 88 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 89 | 1 | 108 | 37 | 65.7 | completed |  | ✓ True clustered UC completed (37 virtual units) |
| baseline | 1 | 90 | 1 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |
| baseline | 1 | 91 | 1 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |
| baseline | 1 | 92 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 93 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 94 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 95 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 96 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 97 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 98 | 1 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 99 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 100 | 1 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |
| baseline | 1 | 101 | 1 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |
| baseline | 1 | 102 | 1 | 108 | 37 | 65.7 | completed |  | ✓ True clustered UC completed (37 virtual units) |
| baseline | 1 | 103 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 104 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 105 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 106 | 1 | 108 | 37 | 65.7 | completed |  | ✓ True clustered UC completed (37 virtual units) |
| baseline | 1 | 107 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 108 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 109 | 1 | 108 | 37 | 65.7 | completed |  | ✓ True clustered UC completed (37 virtual units) |
| baseline | 1 | 110 | 1 | 108 | 37 | 65.7 | completed |  | ✓ True clustered UC completed (37 virtual units) |
| baseline | 1 | 111 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 112 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 113 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 114 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 115 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 116 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 117 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 118 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 119 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 120 | 1 | 108 | 38 | 64.8 | completed |  | ✓ True clustered UC completed (38 virtual units) |
| baseline | 1 | 121 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 122 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 123 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 124 | 1 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |
| baseline | 1 | 125 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 126 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 127 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 128 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 129 | 1 | 108 | 37 | 65.7 | completed |  | ✓ True clustered UC completed (37 virtual units) |
| baseline | 1 | 130 | 1 | 108 | 37 | 65.7 | completed |  | ✓ True clustered UC completed (37 virtual units) |
| baseline | 1 | 131 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 132 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 133 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 134 | 1 | 108 | 34 | 68.5 | completed |  | ✓ True clustered UC completed (34 virtual units) |
| baseline | 1 | 135 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 136 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 137 | 1 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 138 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 139 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 140 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 141 | 1 | 108 | 33 | 69.4 | completed |  | ✓ True clustered UC completed (33 virtual units) |
| baseline | 1 | 142 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 143 | 1 | 108 | 35 | 67.6 | completed |  | ✓ True clustered UC completed (35 virtual units) |
| baseline | 1 | 144 | 1 | 108 | 31 | 71.3 | completed |  | ✓ True clustered UC completed (31 virtual units) |
| baseline | 1 | 145 | 1 | 108 | 32 | 70.4 | completed |  | ✓ True clustered UC completed (32 virtual units) |
| baseline | 1 | 146 | 1 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |
| baseline | 1 | 147 | 1 | 108 | 36 | 66.7 | completed |  | ✓ True clustered UC completed (36 virtual units) |
| baseline | 1 | 148 | 1 | 108 | 38 | 64.8 | completed |  | ✓ True clustered UC completed (38 virtual units) |
| baseline | 1 | 149 | 1 | 108 | 37 | 65.7 | completed |  | ✓ True clustered UC completed (37 virtual units) |
| baseline | 1 | 150 | 1 | 108 | 34 | 68.5 | failed | cluster_master | MEMORY_LIMIT |

## 解释口径

- 存在 `integrated_uc` 时，成本误差以完整时域单机 UC 为基准；否则仅兼容性回退到 standard。
- `median_simulation_time_sec` 是在线 PCM 仿真时间；ML 训练和聚类预处理分别单列，不计入该指标。
- 聚类回退次数和 adaptive 的交叠窗来自各自运行日志/统计文件，不用缺失值替代。
- `reference_repairs` 表示组合方法因提交期物理成本偏差超限而采用单机参考解的窗口数；修复前偏差单独保留。

原始逐次计量见 `metrics.csv`，聚合结果见 `summary.csv`，相对基线结果见 `comparison.csv`。

