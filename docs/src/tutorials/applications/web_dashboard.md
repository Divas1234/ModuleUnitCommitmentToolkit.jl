# 本地 Web 控制台与批量实验流

除了 Julia REPL 与命令行脚本外，`ModuleUnitCommitmentToolkit.jl` 还内置了一个轻量级、经过安全加固的本地 Web 控制台 (`gui/server.py`)，支持在浏览器中可视化修改 `config/runtime_config.toml`、一键触发各类求解任务、实时跟踪终端日志并浏览结果图表。

---

## 1. 快速启动本地控制台

从仓库根目录运行对应平台的启动脚本：

```bash
# macOS / Linux
./gui/start.sh

# Windows PowerShell
.\gui\start.ps1

# Windows CMD
gui\start.bat
```

启动后，控制台默认监听本地回环地址 **`http://127.0.0.1:8080`**，打开浏览器访问即可使用。

> 控制台完全基于 Python 3.11+ 标准库构建，无需安装任何第三方 Python 包。

---

## 2. 支持的可视化任务列表

控制台后端 `RunManager` 暴露白名单校验的任务集合（定义于 `gui/server.py` 的 `VALID_TASKS`）：

| 任务 ID | 对应功能 |
| --- | --- |
| `boundary` | 仅运行输入数据边界检查与统计摘要 |
| `benchmark` | 运行三算法对比或扩展型基准求解 |
| `ccg` | 运行列与约束生成 (C&CG / Wasserstein DRO) |
| `benders` | 运行强化多割 Benders 分解 |
| `benders_fast` | 运行 Benders 快速直接求解对照路径 |
| `pcm_standard` | 运行单机固定滚动 PCM |
| `pcm_clustered` | 运行同质聚类固定滚动 PCM |
| `pcm_adaptive` | 运行单机自适应交叠 PCM |
| `pcm_clustered_adaptive` | 运行同质聚类自适应交叠 PCM |
| `pcm_suite` | 运行 2×2 PCM 基准对比套件 |
| `tests` | 运行项目轻量级测试套件 |

对于 PCM 类任务，控制台支持选择负荷形态 `baseline`、`smooth`、`extreme_ramp` 或 `all`。

---

## 3. 配置同步与安全边界

### 3.1 与 Julia 求解器共享同一份配置

控制台自动遵守 `MODULE_UC_CONFIG_FILE` 环境变量（未设置时读写 `config/runtime_config.toml`）。在网页上保存配置时，服务端会执行：
- 严格键名与数据类型校验；
- 线程锁保护 (`CONFIG_LOCK`)；
- 原子文件替换（避免并发读写导致 TOML 文件损坏）。

### 3.2 远程部署安全加固机制

默认情况下，控制台**只允许监听 `127.0.0.1` 回环地址**，杜绝误暴露至局域网或公网。如果确实需要在远程服务器（例如实验室计算节点）上开放访问，**必须同时显式配置三项安全参数**：

```bash
export MODULE_UC_GUI_HOST="0.0.0.0"
export MODULE_UC_GUI_PORT="8080"
export MODULE_UC_GUI_ALLOW_REMOTE="1"
export MODULE_UC_GUI_TOKEN="replace-with-a-strong-random-token"
export MODULE_UC_GUI_ALLOWED_ORIGINS="http://your-server-ip:8080"

./gui/start.sh
```

内置安全防线包括：
- **静态资源目录隔离**：仅允许访问 `gui/` 目录内的白名单静态资源，防止路径穿越；
- **令牌校验与来源白名单**：远程请求必须携带合法 Bearer Token 与允许的 `Origin`；
- **请求体大小与速率限制**：限制最大请求体为 1 MB，API 读写与任务触发均带滑动窗口速率限制；
- **任务超时与取消**：支持通过 `/api/cancel` 优雅终止正在运行的后台 Julia 进程，默认单任务超时为 3600 秒。

## 4. 验证控制台安全性

仓库提供了专门的 Python 单元测试套件，用于验证请求校验、路径隔离与远程安全策略：

```bash
python3 -m unittest discover -s test/gui -v
```
