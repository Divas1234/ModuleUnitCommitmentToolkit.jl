# 数学建模与算法公式参考 (Mathematical Formulation)

本页系统整理 `ModuleUnitCommitmentToolkit.jl` 中全部核心数学规划模型与算法公式，供论文撰写、审稿核对与二次开发参考。

---

## 1. 两阶段随机安全约束机组组合 (Two-Stage Stochastic SCUC)

### 1.1 目标函数

设常规机组集合为 $\mathcal{G} = \{1,\dots,N_G\}$，调度时段为 $\mathcal{T} = \{1,\dots,N_T\}$，随机风电场景为 $\mathcal{S} = \{1,\dots,N_S\}$，各场景概率为 $p_s$（默认均匀分布 $p_s = 1/N_S$）：

$$\min \; \underbrace{\sum_{t=1}^{N_T} \sum_{i=1}^{N_G} \left( c_i^{\mathrm{nl}} x_{i,t} + su_{i,t} + sd_{i,t} \right)}_{\text{第一阶段：启停与空载固定成本}} + \sum_{s=1}^{N_S} p_s \, Q_s(x, u, v)$$

其中场景 $s$ 的第二阶段 recourse 经济调度成本为：

$$Q_s(x, u, v) = \min \; \sum_{t=1}^{N_T} \left[ \sum_{i=1}^{N_G} \sum_{k=1}^{K} \gamma_{i,k} \, pg_{i,s,t,k} + \pi_{\mathrm{load}} \sum_{d=1}^{N_D} \Delta p^{\mathrm{d}}_{d,s,t} + \pi_{\mathrm{wind}} \sum_{w=1}^{N_W} \Delta p^{\mathrm{w}}_{w,s,t} \right]$$

- $\gamma_{i,k}$ 为由 `linearize_fuel_cost_curve` 计算的第 $k$ 段燃料斜率；
- $\pi_{\mathrm{load}}$ 由 `uc_load_curtailment_penalty(config_param)` 统一给出，$\pi_{\mathrm{wind}}$ 由 `uc_wind_curtailment_penalty(config_param)` 给出。

### 1.2 第一阶段机组启停约束

1. **状态转移逻辑**：
   $$x_{i,t} - x_{i,t-1} = u_{i,t} - v_{i,t}, \quad u_{i,t} + v_{i,t} \le 1, \quad x_{i,t}, u_{i,t}, v_{i,t} \in \{0, 1\}$$
2. **最小连续开机 / 停机时间**：
   $$\sum_{\tau = t - T_i^{\mathrm{on}} + 1}^{t} u_{i,\tau} \le x_{i,t}, \qquad \sum_{\tau = t - T_i^{\mathrm{off}} + 1}^{t} v_{i,\tau} \le 1 - x_{i,t}$$
   （含初始在线时长 $t_{0,i}$ 与初始离线时长 $t_{1,i}$ 边界处理。）

### 1.3 第二阶段运行、网络、储能与数据中心约束

1. **常规机组出力与分段重构**：
   $$P_i^{\min} x_{i,t} \le pg_{i,s,t} \le P_i^{\max} x_{i,t}, \qquad pg_{i,s,t} = P_i^{\min} x_{i,t} + \sum_{k=1}^{K} pg_{i,s,t,k}$$
2. **爬坡与启停爬坡**：
   $$pg_{i,s,t} - pg_{i,s,t-1} \le R_i^{\mathrm{up}} x_{i,t-1} + R_i^{\mathrm{su}} u_{i,t}, \qquad pg_{i,s,t-1} - pg_{i,s,t} \le R_i^{\mathrm{dn}} x_{i,t} + R_i^{\mathrm{sd}} v_{i,t}$$
3. **系统有功功率平衡**：
   $$\sum_{i=1}^{N_G} pg_{i,s,t} + \sum_{w=1}^{N_W} (P^{\mathrm{avail}}_{w,s,t} - \Delta p^{\mathrm{w}}_{w,s,t}) + \sum_{c=1}^{N_C} (p^{c,-}_{c,s,t} - p^{c,+}_{c,s,t}) = \sum_{d=1}^{N_D} (P^{\mathrm{load}}_{d,t} - \Delta p^{\mathrm{d}}_{d,s,t}) + \sum_{m=1}^{N_{D2}} P^{\mathrm{dc}}_{m,s,t}$$
4. **直流潮流线路热稳定限额 (GSDF)**：
   $$P_l^{\min} \le \sum_{b=1}^{N_B} \mathrm{GSDF}_{l,b} \, P^{\mathrm{net}}_{b,s,t} \le P_l^{\max}, \quad \forall l \in \{1,\dots,N_L\}$$
5. **储能系统 (BESS/PSS) 荷电状态与循环限制**：
   $$q_{c,s,t} = q_{c,s,t-1} + \eta_c^+ p^{c,+}_{c,s,t} - \frac{1}{\eta_c^-} p^{c,-}_{c,s,t}, \quad Q_c^{\min} \le q_{c,s,t} \le Q_c^{\max}, \quad 0.99 Q_{c,0} \le q_{c,s,N_T} \le 1.01 Q_{c,0}$$
   $$\kappa^+_{c,s,t} + \kappa^-_{c,s,t} \le 1, \quad \sum_{t=1}^{N_T} \alpha_{c,s,t} \le 5, \quad \sum_{t=1}^{N_T} \beta_{c,s,t} \le 5$$
6. **柔性数据中心功耗模型**：
   $$P^{\mathrm{dc}}_{m,s,t} = P^{\mathrm{idle}}_m + \frac{c_{\mathrm{sv}, m}}{\mu_m} W_{m,t} (f v^2 \lambda)_{m,s,t}, \qquad P^{\min}_m \le P^{\mathrm{dc}}_{m,s,t} \le P^{\max}_m$$
   双线性/二次项通过平方差重构与凸组合分段权重线性化。

---

## 2. 二阶 SFR 与 H–D 频率安全域 (FRSR)

在系统总视在基准容量 $S_{\mathrm{base}} = \sum_i P_i^{\max} + \sum_w P_w^{\max}$ 下，系统同步等效惯量与等效阻尼为启停变量 $x_{i,t}$ 的线性函数：

$$H_{\mathrm{sync}, t}(x) = \frac{\sum_{i=1}^{N_G} H_i P_i^{\max} x_{i,t}}{S_{\mathrm{base}}}, \qquad D_{\mathrm{sync}, t}(x) = \frac{\sum_{i=1}^{N_G} D_i P_i^{\max} x_{i,t}}{S_{\mathrm{base}}}$$

计入构网变流器/风电虚拟支撑 $(H_{\mathrm{vsm}}, D_{\mathrm{vsm}}, K_{\mathrm{conv}})$ 后，总等效参数为 $H = H_{\mathrm{sync}} + H_{\mathrm{vsm}}$、$D = D_{\mathrm{sync}} + D_{\mathrm{vsm}} + K_{\mathrm{conv}}$。二阶 SFR 传递函数为：

$$\frac{\Delta f(s)}{\Delta P(s)} = -\frac{1}{2 H T} \frac{1 + T s}{s^2 + 2\zeta \omega_n s + \omega_n^2}$$

其中：

$$\omega_n = \sqrt{\frac{D + K}{2 H T}}, \qquad \zeta = \frac{2 H + T(D + K F_H)}{2\sqrt{2 H T (D + K)}}$$

H–D 频率安全域由三条物理边界刻画，并通过纯线性割嵌入 MILP：
1. **RoCoF 同步惯量下界**：$H_{\mathrm{sync}, t} \ge \max\left(0, \frac{f_0 \Delta P_{\mathrm{pu}}}{2\,\mathrm{RoCoF}_{\max}} - H_{\mathrm{vsm}}\right)$
2. **QSS 同步阻尼下界**：$D_{\mathrm{sync}, t} \ge \max\left(0, \frac{f_0 \Delta P_{\mathrm{pu}}}{\Delta f_{\mathrm{qss,max}}} - K_{\mathrm{eq}} - D_{\mathrm{vsm}} - K_{\mathrm{conv}}\right)$
3. **Nadir H–D 耦合线性切平面割**（最多 $M$ 条）：
   $$H_{\mathrm{sync}, t} + \beta_m \, D_{\mathrm{sync}, t} \ge \alpha_m, \quad m = 1, \dots, M$$

---

## 3. 强化多割 Benders 分解

主问题引入每场景辅助下界变量 $\theta_s$（多割模式）：

$$\min \; c^{\mathrm{fix}}(x, u, v) + \sum_{s=1}^{N_S} p_s \theta_s$$

每轮固定 $(x^{(k)}, u^{(k)}, v^{(k)})$ 求解各场景连续 LP 子问题，并添加以下加强割：
1. **经典对偶最优性割与可行性割**（从子问题对偶乘子 $\pi_s^{(k)}$ 构造）：
   $$\theta_s \ge Q_s(x^{(k)}) + \nabla_x Q_s(x^{(k)})^{\top} (x - x^{(k)})$$
2. **分组 Jensen 不等式加强割**：将场景划分为组 $G_m$，利用凸 recourse 函数满足 $\frac{1}{|G_m|} \sum_{s \in G_m} Q_s(x) \ge Q_{\bar{\xi}_{G_m}}(x)$，对每组均值场景生成额外紧致下界割：
   $$\frac{1}{|G_m|} \sum_{s \in G_m} \theta_s \ge Q_{\bar{\xi}_{G_m}}(x^{(k)}) + \nabla_x Q_{\bar{\xi}_{G_m}}(x^{(k)})^{\top} (x - x^{(k)})$$
3. **单调频率启停逻辑割**：针对不满足频率安全要求的启停向量 $x^{(k)}$，利用频率裕度对 $x$ 的单调非降性质，构造覆盖割 $\sum_{i: x^{(k)}_{i,t}=0} x_{i,t} \ge 1$ 及其时序提升形式。

---

## 4. Wasserstein DRO-C&CG

在有限支撑 $\{\xi_1, \dots, \xi_{N_S}\}$ 上，Wasserstein 分布鲁棒两阶段问题写作：

$$\min_{x, u, v} \; c^{\mathrm{fix}}(x, u, v) + \sup_{p \in \mathcal{P}(\varepsilon)} \sum_{s=1}^{N_S} p_s Q_s(x, u, v)$$

其中模糊集 $\mathcal{P}(\varepsilon)$ 通过传输矩阵 $\Pi \in \mathbb{R}_+^{N_S \times N_S}$ 精确表示为线性规划：

$$\mathcal{P}(\varepsilon) = \left\{ p \ge 0 \;\middle|\; \exists \Pi \ge 0:\; \sum_{j=1}^{N_S} \Pi_{ij} = p_{0,i},\; \sum_{i=1}^{N_S} \Pi_{ij} = p_j,\; \sum_{i=1}^{N_S} \sum_{j=1}^{N_S} d_{ij} \Pi_{ij} \le \varepsilon \right\}$$

C&CG 算法迭代维护活跃场景集合 $\mathcal{A}^{(k)} \subseteq \mathcal{S}$，每轮将主问题最优启停代入全部候选场景求得 $Q_s(x^{(k)})$，求解上述传输 LP 得到最恶劣分布 $p^*$ 与全局上界，并将最恶劣的非活跃场景（及其完整调度变量列与约束）并入主问题直至相对间隙满足 `CCG_GAP_TOL`。

---

## 5. 同质聚类 PCM 状态计数与解聚条件

将 $N_g$ 台物理参数与初态严格一致的机组归为同质簇 $g$，主问题决策变量为整数计数 $U_{g,t}, Y_{g,t}, Z_{g,t} \in \{0, 1, \dots, N_g\}$：

$$U_{g,t} - U_{g,t-1} = Y_{g,t} - Z_{g,t}, \qquad 0 \le U_{g,t} \le N_g$$

在第二阶段解聚中，`ClusteredDisaggregation` 验证计数轨迹存在合法的匿名机组驻留流分解（满足单机最小开停机时间），将其一对一指派至物理机组并固定 $(x, u, v)$ 求解联合 PTDF 网络经济调度，形成完整的物理可行闭环。
