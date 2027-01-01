#!/usr/bin/env python3
"""
解群技术多时间尺度性能对比 — 按 scientific-plotting skill 重绘（中文）。

数据：output/stress_disaggregation_20260616/summary.csv
输出：同目录 figures/ 下 PNG + PDF（覆盖旧图）
"""

from __future__ import annotations

import os
import sys
from pathlib import Path

import matplotlib as mpl
import matplotlib.pyplot as plt
import pandas as pd

SKILL_SCRIPTS = Path.home() / ".config/magpie/library/skills/scientific-plotting/scripts"
sys.path.insert(0, str(SKILL_SCRIPTS))
from plot_style import (  # noqa: E402
    PALETTES,
    add_panel_label,
    create_figure,
    save_publication_figure,
    set_publication_theme,
)

PROJECT_ROOT = Path(__file__).resolve().parents[3]
DEFAULT_ROOT = PROJECT_ROOT / "output" / "stress_disaggregation_20260616"
DEFAULT_CSV = DEFAULT_ROOT / "summary.csv"
DEFAULT_OUT = DEFAULT_ROOT / "figures"

METHOD_ORDER = [
    "lp_fixed_global",
    "lp_fixed_cluster",
    "lp_relaxed_joint",
    "exact_self_balancing",
]
METHOD_ZH = {
    "lp_fixed_global": "全局固定路径 LP",
    "lp_fixed_cluster": "分簇固定路径 LP",
    "lp_relaxed_joint": "联合松弛 LP",
    "exact_self_balancing": "精确自平衡 MILP",
}
# Okabe–Ito：蓝 / 绿 / 橙 / 朱红（色盲友好，跨图语义一致）
METHOD_COLOR = {
    "lp_fixed_global": "#0072B2",
    "lp_fixed_cluster": "#009E73",
    "lp_relaxed_joint": "#E69F00",
    "exact_self_balancing": "#D55E00",
}
METHOD_MARKER = {
    "lp_fixed_global": "o",
    "lp_fixed_cluster": "s",
    "lp_relaxed_joint": "^",
    "exact_self_balancing": "D",
}
METHOD_LS = {
    "lp_fixed_global": "-",
    "lp_fixed_cluster": "--",
    "lp_relaxed_joint": "-.",
    "exact_self_balancing": ":",
}


def configure_chinese_font() -> None:
    """在 publication theme 之上叠加中文字体，并关闭负号乱码。"""
    candidates = [
        "PingFang SC",
        "Heiti SC",
        "STHeiti",
        "Songti SC",
        "Arial Unicode MS",
        "Noto Sans CJK SC",
        "Source Han Sans SC",
        "Microsoft YaHei",
        "SimHei",
        "DejaVu Sans",
    ]
    mpl.rcParams["font.family"] = "sans-serif"
    mpl.rcParams["font.sans-serif"] = candidates
    mpl.rcParams["axes.unicode_minus"] = False


def present_methods(df: pd.DataFrame) -> list[str]:
    return [m for m in METHOD_ORDER if m in set(df["method"].astype(str))]


def load_summary(csv_path: Path) -> pd.DataFrame:
    df = pd.read_csv(csv_path)
    df["method"] = df["method"].astype(str)
    missing = set(METHOD_ORDER) - set(df["method"].unique())
    if missing:
        print(f"Warning: summary.csv is missing method(s): {sorted(missing)}; plotting available methods only")
    if df.empty:
        raise ValueError("summary.csv is empty")
    return df.sort_values(["horizon_hours", "method"]).reset_index(drop=True)


def horizon_labels(df: pd.DataFrame) -> tuple[list[int], list[str]]:
    horizons = sorted(df["horizon_hours"].unique().tolist())
    labels = []
    for h in horizons:
        w = int(df.loc[df["horizon_hours"] == h, "windows"].iloc[0])
        labels.append(f"{h} h\n({w} 窗)")
    return horizons, labels


def series(df: pd.DataFrame, method: str, col: str) -> list[float]:
    horizons, _ = horizon_labels(df)
    vals = []
    for h in horizons:
        row = df[(df["horizon_hours"] == h) & (df["method"] == method)]
        if row.empty:
            raise ValueError(f"缺少 {method} @ horizon={h}")
        vals.append(float(row[col].iloc[0]))
    return vals


def style_axes(ax: plt.Axes) -> None:
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)
    ax.grid(True, axis="y", linestyle="--", linewidth=0.5, alpha=0.3)
    ax.tick_params(direction="out", length=3.0, width=0.7)


def plot_total_runtime(df: pd.DataFrame, outdir: Path) -> Path:
    horizons, labels = horizon_labels(df)
    x = list(range(len(horizons)))
    set_publication_theme(style="okabe_ito", font_family="sans-serif", base_font_size=8.0)
    configure_chinese_font()
    fig, ax = create_figure(width_type="one_and_half", aspect_ratio=0.72)
    for method in present_methods(df):
        y = series(df, method, "total_time_sec")
        ax.plot(
            x,
            y,
            color=METHOD_COLOR[method],
            marker=METHOD_MARKER[method],
            linestyle=METHOD_LS[method],
            linewidth=1.5,
            markersize=5.5,
            markeredgecolor="#222222",
            markeredgewidth=0.4,
            label=METHOD_ZH[method],
        )
    ax.set_xticks(x, labels)
    ax.set_xlabel("调度时段")
    ax.set_ylabel("解群总耗时 (s)")
    ax.set_ylim(0, max(df["total_time_sec"]) * 1.12)
    ax.legend(loc="upper left", frameon=False, fontsize=7)
    style_axes(ax)
    ax.set_title("不同解群技术的总耗时随时段变化", pad=6)
    paths = save_publication_figure(fig, "fig1_total_runtime_by_horizon", output_dir=str(outdir))
    plt.close(fig)
    return Path(paths[0])


def plot_mean_window_time(df: pd.DataFrame, outdir: Path) -> Path:
    horizons, labels = horizon_labels(df)
    x = list(range(len(horizons)))
    n = max(len(present_methods(df)), 1)
    group_w = 0.78
    bar_w = group_w / n
    set_publication_theme(style="okabe_ito", font_family="sans-serif", base_font_size=8.0)
    configure_chinese_font()
    fig, ax = create_figure(width_type="one_and_half", aspect_ratio=0.72)
    for i, method in enumerate(present_methods(df)):
        y = series(df, method, "mean_window_time_ms")
        offset = (i - (n - 1) / 2) * bar_w
        xi = [xi_ + offset for xi_ in x]
        ax.bar(
            xi,
            y,
            width=bar_w * 0.92,
            color=METHOD_COLOR[method],
            edgecolor="#222222",
            linewidth=0.5,
            label=METHOD_ZH[method],
        )
    ax.set_xticks(x, labels)
    ax.set_xlabel("调度时段")
    ax.set_ylabel("单窗平均耗时 (ms)")
    ax.set_ylim(0, max(df["mean_window_time_ms"]) * 1.18)
    ax.set_xlim(-0.6, len(x) - 0.4)
    ax.legend(loc="upper right", frameon=False, fontsize=7, ncol=1)
    style_axes(ax)
    ax.set_title("不同解群技术的单窗平均耗时", pad=6)
    paths = save_publication_figure(fig, "fig2_mean_window_time_by_horizon", output_dir=str(outdir))
    plt.close(fig)
    return Path(paths[0])


def plot_speedup(df: pd.DataFrame, outdir: Path) -> Path:
    horizons, labels = horizon_labels(df)
    x = list(range(len(horizons)))
    set_publication_theme(style="okabe_ito", font_family="sans-serif", base_font_size=8.0)
    configure_chinese_font()
    fig, ax = create_figure(width_type="one_and_half", aspect_ratio=0.72)
    ax.axhline(1.0, color="#666666", linestyle="--", linewidth=0.9, label="基准 = 1.0×")
    for method in present_methods(df):
        y = series(df, method, "speedup_vs_lp_fixed_global")
        ax.plot(
            x,
            y,
            color=METHOD_COLOR[method],
            marker=METHOD_MARKER[method],
            linestyle=METHOD_LS[method],
            linewidth=1.5,
            markersize=5.5,
            markeredgecolor="#222222",
            markeredgewidth=0.4,
            label=METHOD_ZH[method],
        )
    ax.set_xticks(x, labels)
    ax.set_xlabel("调度时段")
    ax.set_ylabel("相对全局固定路径 LP 的加速比 (×)")
    ax.set_ylim(0, max(1.15, max(df["speedup_vs_lp_fixed_global"]) * 1.15))
    ax.legend(loc="lower left", frameon=False, fontsize=7)
    style_axes(ax)
    ax.set_title("相对全局固定路径 LP 的加速比", pad=6)
    paths = save_publication_figure(fig, "fig3_speedup_vs_global_lp", output_dir=str(outdir))
    plt.close(fig)
    return Path(paths[0])


def plot_composite(df: pd.DataFrame, outdir: Path) -> Path:
    """三面板合图，便于论文/汇报一页展示。"""
    horizons, labels = horizon_labels(df)
    x = list(range(len(horizons)))
    n = max(len(present_methods(df)), 1)
    group_w = 0.78
    bar_w = group_w / n

    set_publication_theme(style="okabe_ito", font_family="sans-serif", base_font_size=8.0)
    configure_chinese_font()
    fig, axes = create_figure(
        width_type="double_column",
        aspect_ratio=0.36,
        nrows=1,
        ncols=3,
    )

    # (a) 总耗时
    ax = axes[0]
    for method in present_methods(df):
        ax.plot(
            x,
            series(df, method, "total_time_sec"),
            color=METHOD_COLOR[method],
            marker=METHOD_MARKER[method],
            linestyle=METHOD_LS[method],
            linewidth=1.4,
            markersize=4.8,
            markeredgecolor="#222222",
            markeredgewidth=0.35,
            label=METHOD_ZH[method],
        )
    ax.set_xticks(x, labels)
    ax.set_xlabel("调度时段")
    ax.set_ylabel("解群总耗时 (s)")
    ax.set_ylim(0, max(df["total_time_sec"]) * 1.12)
    style_axes(ax)
    add_panel_label(ax, "(a)", x=-0.12, y=1.04, fontsize=10)
    ax.legend(loc="upper left", frameon=False, fontsize=6)

    # (b) 单窗均值
    ax = axes[1]
    for i, method in enumerate(present_methods(df)):
        y = series(df, method, "mean_window_time_ms")
        offset = (i - (n - 1) / 2) * bar_w
        xi = [xi_ + offset for xi_ in x]
        ax.bar(
            xi,
            y,
            width=bar_w * 0.92,
            color=METHOD_COLOR[method],
            edgecolor="#222222",
            linewidth=0.45,
            label=METHOD_ZH[method],
        )
    ax.set_xticks(x, labels)
    ax.set_xlabel("调度时段")
    ax.set_ylabel("单窗平均耗时 (ms)")
    ax.set_ylim(0, max(df["mean_window_time_ms"]) * 1.18)
    ax.set_xlim(-0.6, len(x) - 0.4)
    style_axes(ax)
    add_panel_label(ax, "(b)", x=-0.12, y=1.04, fontsize=10)

    # (c) 加速比
    ax = axes[2]
    ax.axhline(1.0, color="#666666", linestyle="--", linewidth=0.9)
    for method in present_methods(df):
        ax.plot(
            x,
            series(df, method, "speedup_vs_lp_fixed_global"),
            color=METHOD_COLOR[method],
            marker=METHOD_MARKER[method],
            linestyle=METHOD_LS[method],
            linewidth=1.4,
            markersize=4.8,
            markeredgecolor="#222222",
            markeredgewidth=0.35,
            label=METHOD_ZH[method],
        )
    ax.set_xticks(x, labels)
    ax.set_xlabel("调度时段")
    ax.set_ylabel("相对加速比 (×)")
    ax.set_ylim(0, max(1.15, max(df["speedup_vs_lp_fixed_global"]) * 1.15))
    style_axes(ax)
    add_panel_label(ax, "(c)", x=-0.12, y=1.04, fontsize=10)

    fig.suptitle("解群技术多时间尺度计算性能对比", y=1.02, fontsize=10.5)
    paths = save_publication_figure(fig, "fig0_composite_chinese", output_dir=str(outdir))
    plt.close(fig)
    return Path(paths[0])


def update_report(df: pd.DataFrame, root: Path, outdir: Path) -> Path:
    report = root / "report_summary.md"
    horizons = sorted(int(h) for h in df["horizon_hours"].unique())
    methods = present_methods(df)
    max_h = max(horizons)
    max_df = df[df["horizon_hours"] == max_h].sort_values("total_time_sec")
    fastest = max_df.iloc[0]
    feas_pct = 100.0 * df["feasible_windows"].sum() / max(df["windows"].sum(), 1)
    base_rows = max_df[max_df["method"] == "lp_fixed_global"]
    if not base_rows.empty:
        base_t = float(base_rows.iloc[0]["total_time_sec"])
        ratios = "、".join(
            f"`{r.method}` {base_t / max(float(r.total_time_sec), 1e-12):.2f}×"
            for r in max_df.itertuples()
        )
    else:
        ratios = "无 `lp_fixed_global` 基准"
    table_rows = []
    for _, r in df.sort_values(["horizon_hours", "total_time_sec"]).iterrows():
        label = r["method_label"] if "method_label" in df.columns else r["method"]
        table_rows.append(
            f"| {int(r.horizon_hours)} | {int(r.windows)} | {label} | "
            f"{float(r.total_time_sec):.4f} | {float(r.mean_window_time_ms):.3f} | "
            f"{int(r.feasible_windows)}/{int(r.windows)} | "
            f"{float(r.speedup_vs_lp_fixed_global):.3f}× |"
        )
    text = f"""# 解群技术多时间尺度性能对比（梳理）

- 数据来源：所读取的 `summary.csv`（由 `run_disaggregation_stress.jl` 生成）
- 绘图规范：`scientific-plotting`（Okabe–Ito 色盲友好调色、矢量 PDF + 300 dpi PNG、去顶/右边框）
- 滚动窗口：24 h 无交叠；时段 = {" / ".join(str(h) for h in horizons)} h
- 对比方法：{" / ".join(methods)}
- 图件目录：`{outdir}`

## 关键结论（由数据动态计算）

1. 数据覆盖 {len(horizons)} 个调度时段、{len(methods)} 种解群技术；可行窗口占比 {feas_pct:.1f}%。
2. 在 {max_h} h（{int(fastest.windows)} 窗）下最快方法为 `{fastest.method}`，累计耗时 {float(fastest.total_time_sec):.4f} s。
3. 相对 `lp_fixed_global` 的累计耗时加速比（{max_h} h）：{ratios}。

## 汇总表

| 调度时段(h) | 窗口数 | 解群技术 | 总耗时(s) | 单窗均值(ms) | 可行窗口 | 相对全局LP加速 |
|---:|---:|---|---:|---:|---:|---:|
{chr(10).join(table_rows)}

## 图件

- `fig0_composite_chinese.png/.pdf`：三面板合图（总耗时 / 单窗均值 / 加速比）
- `fig1_total_runtime_by_horizon.png/.pdf`：总解群耗时随时段变化
- `fig2_mean_window_time_by_horizon.png/.pdf`：单窗平均耗时对比
- `fig3_speedup_vs_global_lp.png/.pdf`：相对全局固定路径 LP 加速比
"""
    report.write_text(text, encoding="utf-8")
    return report

def main(
    csv_path: Path = Path(os.environ.get("PCM_STRESS_SUMMARY_CSV", DEFAULT_CSV)),
    outdir: Path = Path(os.environ.get("PCM_STRESS_FIG_DIR", DEFAULT_OUT)),
) -> None:
    df = load_summary(csv_path)
    outdir.mkdir(parents=True, exist_ok=True)
    plot_total_runtime(df, outdir)
    plot_mean_window_time(df, outdir)
    plot_speedup(df, outdir)
    plot_composite(df, outdir)
    report = update_report(df, csv_path.parent, outdir)
    print(f"Summary CSV : {csv_path}")
    print(f"Figures     : {outdir}")
    print(f"Report      : {report}")
    for p in sorted(outdir.glob("fig*.png")):
        print(f"  - {p.name}")


if __name__ == "__main__":
    main()
