#!/usr/bin/env Rscript
# ==============================================================================
# ModuleUnitCommitmentToolkit.jl — PCM 算力（Compute / Runtime）对比分析 R 脚本
# Publication-grade R figures + derived metric tables for PCM compute analysis.
#
# 数据来源（当前分支 stress/disaggregation-horizon-benchmark 的既有结果）：
#   1. output/stress_disaggregation_20260616/summary.csv
#        —— 4 种解群方法 × 4 个调度时段（72/168/720/8760 h）实测耗时
#   2. output/pcm_verification_ratios/demo_pcm_verification_ratios.csv
#        —— 聚类固定 / 聚类自适应交叠 PCM 的算力构成与快/精路径拆分
#   3. output/pcm_verification_ratios/demo_pcm_3d_perf_accuracy.csv
#        —— 4 种 PCM 方法的加速比-成本误差权衡
#
# 用法：
#   Rscript src/visualization/r_pcm_compute_plots.R \
#     [--stress-csv ...] [--breakdown-csv ...] [--perf-csv ...] \
#     [--output-dir output/pcm_compute_analysis] \
#     [--formats pdf,png] [--dpi 300] [--lang zh] [--font-family auto]
# ==============================================================================

suppressPackageStartupMessages({
  library(ggplot2)
  library(scales)
  library(grid)
})

has_patchwork <- requireNamespace("patchwork", quietly = TRUE)
has_showtext  <- requireNamespace("showtext", quietly = TRUE) &&
                 requireNamespace("sysfonts", quietly = TRUE)

# ------------------------------------------------------------------------------
# 1. CLI 参数
# ------------------------------------------------------------------------------
parse_cli_args <- function(args) {
  opts <- list(
    stress_csv    = file.path("output", "stress_disaggregation_20260616", "summary.csv"),
    breakdown_csv = file.path("output", "pcm_verification_ratios", "demo_pcm_verification_ratios.csv"),
    perf_csv      = file.path("output", "pcm_verification_ratios", "demo_pcm_3d_perf_accuracy.csv"),
    output_dir    = file.path("output", "pcm_compute_analysis"),
    formats       = c("pdf", "png"),
    dpi           = 300L,
    lang          = "zh",
    font_family   = "auto",
    width         = 8.2,
    height        = 4.8
  )

  i <- 1L
  n <- length(args)
  while (i <= n) {
    key <- args[i]
    val <- if (i < n) args[i + 1L] else NULL
    if (key == "--stress-csv" && !is.null(val)) {
      opts$stress_csv <- val; i <- i + 2L
    } else if (key == "--breakdown-csv" && !is.null(val)) {
      opts$breakdown_csv <- val; i <- i + 2L
    } else if (key == "--perf-csv" && !is.null(val)) {
      opts$perf_csv <- val; i <- i + 2L
    } else if (key == "--output-dir" && !is.null(val)) {
      opts$output_dir <- val; i <- i + 2L
    } else if (key == "--formats" && !is.null(val)) {
      opts$formats <- tolower(trimws(strsplit(val, ",")[[1]]))
      opts$formats <- opts$formats[nzchar(opts$formats)]
      i <- i + 2L
    } else if (key == "--dpi" && !is.null(val)) {
      opts$dpi <- as.integer(val); i <- i + 2L
    } else if (key == "--lang" && !is.null(val)) {
      opts$lang <- tolower(val); i <- i + 2L
    } else if (key == "--font-family" && !is.null(val)) {
      opts$font_family <- val; i <- i + 2L
    } else if (key == "--width" && !is.null(val)) {
      opts$width <- as.numeric(val); i <- i + 2L
    } else if (key == "--height" && !is.null(val)) {
      opts$height <- as.numeric(val); i <- i + 2L
    } else {
      i <- i + 1L
    }
  }
  opts
}

# ------------------------------------------------------------------------------
# 2. 中文字体注册
# ------------------------------------------------------------------------------
setup_cjk_font <- function(requested = "auto") {
  family_name <- "pub_cjk"
  candidate_paths <- c(
    "/System/Library/Fonts/Hiragino Sans GB.ttc",
    "/System/Library/Fonts/STHeiti Medium.ttc",
    "/System/Library/Fonts/Supplemental/Songti.ttc",
    "/System/Library/Fonts/PingFang.ttc",
    "/Library/Fonts/Arial Unicode.ttf",
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
    "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc",
    "C:/Windows/Fonts/msyh.ttc",
    "C:/Windows/Fonts/simsun.ttc"
  )
  alias_map <- list(
    "Songti SC"        = "/System/Library/Fonts/Supplemental/Songti.ttc",
    "STSong"           = "/System/Library/Fonts/Supplemental/Songti.ttc",
    "Hiragino Sans GB" = "/System/Library/Fonts/Hiragino Sans GB.ttc",
    "PingFang SC"      = "/System/Library/Fonts/PingFang.ttc",
    "Heiti SC"         = "/System/Library/Fonts/STHeiti Medium.ttc"
  )

  if (has_showtext) {
    font_file <- NULL
    if (!identical(requested, "auto") && nzchar(requested)) {
      if (file.exists(requested)) {
        font_file <- requested
      } else if (requested %in% names(alias_map) && file.exists(alias_map[[requested]])) {
        font_file <- alias_map[[requested]]
      }
    }
    if (is.null(font_file)) {
      existing <- candidate_paths[file.exists(candidate_paths)]
      if (length(existing) > 0L) font_file <- existing[1L]
    }
    if (!is.null(font_file)) {
      ok <- tryCatch({
        sysfonts::font_add(family = family_name, regular = font_file, bold = font_file)
        showtext::showtext_auto(enable = TRUE)
        TRUE
      }, error = function(e) FALSE)
      if (ok) {
        message(sprintf("[RPlot-Compute] Registered CJK font '%s' from: %s", family_name, font_file))
        return(family_name)
      }
    }
  }
  if (!identical(requested, "auto") && nzchar(requested)) return(requested)
  if (Sys.info()[["sysname"]] == "Darwin") return("Hiragino Sans GB")
  "sans"
}

# ------------------------------------------------------------------------------
# 3. 配色、标签与主题（Okabe–Ito 色盲友好，跨图语义一致）
# ------------------------------------------------------------------------------
STRESS_ORDER <- c("lp_fixed_global", "lp_fixed_cluster", "lp_relaxed_joint", "exact_self_balancing")

STRESS_ZH <- c(
  lp_fixed_global      = "全局固定路径 LP",
  lp_fixed_cluster     = "分簇固定路径 LP",
  lp_relaxed_joint     = "联合松弛 LP",
  exact_self_balancing = "精确自平衡 MILP"
)
STRESS_EN <- c(
  lp_fixed_global      = "Global Fixed-Path LP",
  lp_fixed_cluster     = "Cluster-Decomposed Fixed-Path LP",
  lp_relaxed_joint     = "Relaxed Joint LP",
  exact_self_balancing = "Exact Self-Balancing MILP"
)
STRESS_COLORS <- c(
  lp_fixed_global      = "#0072B2",
  lp_fixed_cluster     = "#009E73",
  lp_relaxed_joint     = "#E69F00",
  exact_self_balancing = "#D55E00"
)
STRESS_SHAPES <- c(
  lp_fixed_global = 16, lp_fixed_cluster = 17,
  lp_relaxed_joint = 15, exact_self_balancing = 18
)
STRESS_LINETYPES <- c(
  lp_fixed_global = "solid", lp_fixed_cluster = "dashed",
  lp_relaxed_joint = "dotdash", exact_self_balancing = "dotted"
)

PCM_ORDER <- c("standard", "adaptive_overlap", "clustered", "clustered_overlap")

PCM_ZH <- c(
  standard          = "单机固定窗口 PCM",
  adaptive_overlap  = "单机自适应交叠 PCM",
  clustered         = "聚类固定窗口 PCM",
  clustered_overlap = "聚类自适应交叠 PCM"
)
PCM_EN <- c(
  standard          = "Single-Unit Fixed-Horizon PCM",
  adaptive_overlap  = "Single-Unit Adaptive-Overlap PCM",
  clustered         = "Clustered Fixed-Horizon PCM",
  clustered_overlap = "Clustered Adaptive-Overlap PCM"
)
PCM_COLORS <- c(
  standard          = "#0072B2",
  adaptive_overlap  = "#56B4E9",
  clustered         = "#009E73",
  clustered_overlap = "#CC79A7"
)
PCM_SHAPES <- c(standard = 16, adaptive_overlap = 17, clustered = 15, clustered_overlap = 18)

PATH_COLORS <- c(fast = "#0072B2", exact = "#D55E00")

COLORS_UI <- list(
  grid    = "#E2E6EC",
  border  = "#2B3440",
  text    = "#1A202C",
  subtext = "#4A5568",
  neutral = "#9AA5B1"
)

lbl <- function(lang, zh, en) if (identical(lang, "en")) en else zh

stress_disp_map <- function(lang) if (identical(lang, "en")) STRESS_EN else STRESS_ZH
pcm_disp_map <- function(lang) if (identical(lang, "en")) PCM_EN else PCM_ZH

horizon_labels <- function(horizons, windows, lang) {
  vapply(seq_along(horizons), function(k) {
    h <- horizons[k]
    w <- windows[match(h, horizons)]
    if (identical(lang, "en")) sprintf("%d h\n(%d win)", h, w)
    else sprintf("%d h\n(%d 窗)", h, w)
  }, character(1))
}

theme_compute_pub <- function(base_size = 10.2, base_family = "pub_cjk") {
  theme_classic(base_size = base_size, base_family = base_family) +
    theme(
      plot.background   = element_rect(fill = "#FFFFFF", color = NA),
      panel.background  = element_rect(fill = "#FFFFFF", color = NA),
      axis.line         = element_line(color = COLORS_UI$border, linewidth = 0.55),
      axis.ticks        = element_line(color = COLORS_UI$border, linewidth = 0.45),
      axis.ticks.length = unit(3.0, "pt"),
      panel.grid.major.y = element_line(color = COLORS_UI$grid, linewidth = 0.38, linetype = "dashed"),
      panel.grid.major.x = element_blank(),
      panel.grid.minor  = element_blank(),

      plot.title        = element_text(
        family = base_family, face = "bold", size = base_size + 1.4,
        color = COLORS_UI$text, hjust = 0, margin = margin(b = 3)
      ),
      plot.subtitle     = element_text(
        family = base_family, size = base_size - 1.0,
        color = COLORS_UI$subtext, hjust = 0, margin = margin(b = 8)
      ),
      plot.caption      = element_text(
        family = base_family, size = base_size - 1.8,
        color = COLORS_UI$subtext, hjust = 0, margin = margin(t = 6)
      ),
      axis.title.x      = element_text(
        family = base_family, face = "bold", size = base_size - 0.3,
        color = COLORS_UI$text, margin = margin(t = 6)
      ),
      axis.title.y      = element_text(
        family = base_family, face = "bold", size = base_size - 0.3,
        color = COLORS_UI$text, margin = margin(r = 6)
      ),
      axis.text         = element_text(
        family = base_family, size = base_size - 1.3,
        color = COLORS_UI$subtext
      ),

      strip.background  = element_rect(fill = "#F4F6F9", color = COLORS_UI$border, linewidth = 0.45),
      strip.text        = element_text(
        family = base_family, face = "bold", size = base_size - 0.9,
        color = COLORS_UI$text, margin = margin(t = 4, b = 4)
      ),

      legend.position   = "bottom",
      legend.direction  = "horizontal",
      legend.background = element_rect(fill = "transparent", color = NA),
      legend.key        = element_rect(fill = "transparent", color = NA),
      legend.key.size   = unit(11, "pt"),
      legend.title      = element_blank(),
      legend.text       = element_text(family = base_family, size = base_size - 1.1, color = COLORS_UI$text),
      legend.margin     = margin(t = 2, b = 0),
      legend.spacing.x  = unit(9, "pt"),
      plot.margin       = margin(t = 10, r = 12, b = 8, l = 10)
    )
}

save_publication_plot <- function(plot_obj, base_path, formats, width, height, dpi) {
  saved <- character(0)
  for (fmt in formats) {
    out_file <- paste0(base_path, ".", fmt)
    if (fmt == "pdf") {
      if (has_showtext) showtext::showtext_opts(dpi = 72)
      dev_fun <- if (capabilities("cairo")) grDevices::cairo_pdf else grDevices::pdf
      ggsave(filename = out_file, plot = plot_obj, device = dev_fun,
             width = width, height = height, units = "in", bg = "#FFFFFF")
      saved <- c(saved, out_file)
    } else if (fmt == "png") {
      if (has_showtext) showtext::showtext_opts(dpi = dpi)
      ggsave(filename = out_file, plot = plot_obj, device = "png",
             width = width, height = height, units = "in", dpi = dpi, bg = "#FFFFFF")
      saved <- c(saved, out_file)
    } else if (fmt == "svg") {
      if (has_showtext) showtext::showtext_opts(dpi = 96)
      dev_fun <- if (requireNamespace("svglite", quietly = TRUE)) svglite::svglite else grDevices::svg
      ggsave(filename = out_file, plot = plot_obj, device = dev_fun,
             width = width, height = height, units = "in", bg = "#FFFFFF")
      saved <- c(saved, out_file)
    }
  }
  saved
}

# ------------------------------------------------------------------------------
# 4. 数据加载与派生指标
# ------------------------------------------------------------------------------
stress_disp_scale <- function(df, lang) {
  m <- stress_disp_map(lang)
  present <- STRESS_ORDER[STRESS_ORDER %in% unique(as.character(df$method))]
  unknown <- setdiff(unique(as.character(df$method)), STRESS_ORDER)
  if (length(unknown) > 0L) {
    warning("Unknown stress method(s) in summary CSV: ", paste(unknown, collapse = ", "))
  }
  disp_for <- function(x) ifelse(x %in% names(m), unname(m[x]), x)
  df$method_disp <- factor(disp_for(as.character(df$method)),
                           levels = c(unname(m[present]), unknown))
  df$horizon_label <- factor(df$horizon_label,
                             levels = unique(df$horizon_label[order(df$horizon_hours)]))
  df
}

load_stress_data <- function(csv_path, lang) {
  df <- read.csv(csv_path, check.names = FALSE, stringsAsFactors = FALSE)
  df$method <- as.character(df$method)
  df$horizon_hours <- as.integer(df$horizon_hours)
  df$windows <- as.integer(df$windows)
  for (nm in c("total_time_sec", "mean_window_time_ms", "median_window_time_ms",
               "max_window_time_ms", "feasible_windows", "speedup_vs_lp_fixed_global")) {
    df[[nm]] <- as.numeric(df[[nm]])
  }

  horizons <- sort(unique(df$horizon_hours))
  win_of_h <- vapply(horizons, function(h) df$windows[df$horizon_hours == h][1L], integer(1))
  h_lab <- horizon_labels(horizons, setNames(win_of_h, horizons), lang)
  df$horizon_label <- h_lab[match(df$horizon_hours, horizons)]

  # 相对单窗耗时倍率（以同 horizon 的全局固定路径 LP 为 1.0）
  ref <- df[df$method == "lp_fixed_global", c("horizon_hours", "mean_window_time_ms")]
  names(ref)[2] <- "ref_mean_ms"
  df <- merge(df, ref, by = "horizon_hours", all.x = TRUE, sort = FALSE)
  df$relative_latency <- df$mean_window_time_ms / df$ref_mean_ms
  df$throughput_windows_per_sec <- df$windows / pmax(df$total_time_sec, 1e-12)
  df$window_feasibility_pct <- 100.0 * df$feasible_windows / df$windows

  # 线性扩展拟合：total_time_sec ~ windows（仅对数据中实际存在的方法拟合）
  present_methods <- STRESS_ORDER[STRESS_ORDER %in% unique(df$method)]
  fit_rows <- lapply(present_methods, function(m) {
    sub <- df[df$method == m, ]
    sub <- sub[order(sub$windows), ]
    if (nrow(sub) >= 2L) {
      fm <- lm(total_time_sec ~ windows, data = sub)
      sm <- summary(fm)
      data.frame(
        method = m,
        slope_sec_per_window = unname(coef(fm)[2]),
        intercept_sec = unname(coef(fm)[1]),
        r_squared = sm$r.squared,
        slope_ms_per_window = 1000 * unname(coef(fm)[2]),
        stringsAsFactors = FALSE
      )
    } else {
      data.frame(method = m, slope_sec_per_window = NA_real_, intercept_sec = NA_real_,
                 r_squared = NA_real_, slope_ms_per_window = NA_real_,
                 stringsAsFactors = FALSE)
    }
  })
  fit <- do.call(rbind, fit_rows)

  df <- stress_disp_scale(df, lang)
  df <- df[order(df$horizon_hours, df$method_disp), ]
  rownames(df) <- NULL
  list(df = df, fit = fit)
}

load_breakdown_data <- function(csv_path, lang) {
  df <- read.csv(csv_path, check.names = FALSE, stringsAsFactors = FALSE)
  df$pcm_method <- as.character(df$pcm_method)
  df$horizon_hours <- as.integer(df$horizon_hours)
  df$windows <- as.integer(df$windows)

  num_cols <- c(
    "pcm_runtime_sec", "cluster_attempts", "cluster_successes", "cluster_fallbacks",
    "fast_calls", "fast_successes", "fast_time_sec", "fast_time_share_pct", "fast_mean_call_ms",
    "exact_calls", "exact_successes", "exact_time_sec", "exact_time_share_pct", "exact_mean_call_ms",
    "disaggregation_time_sec", "disaggregation_time_share_pct",
    "fast_share_of_disaggregation_pct", "exact_share_of_disaggregation_pct"
  )
  for (nm in num_cols) {
    df[[nm]] <- if (nm %in% names(df)) as.numeric(df[[nm]]) else 0.0
  }

  m <- pcm_disp_map(lang)
  keep_order <- c("clustered", "clustered_overlap")
  keep_order <- keep_order[keep_order %in% df$pcm_method]
  df$method_disp <- factor(unname(m[df$pcm_method]), levels = unname(m[keep_order]))

  horizons <- sort(unique(df$horizon_hours))
  win_of_h <- vapply(horizons, function(h) df$windows[df$horizon_hours == h][1L], integer(1))
  h_lab <- horizon_labels(horizons, setNames(win_of_h, horizons), lang)
  df$horizon_label <- factor(h_lab[match(df$horizon_hours, horizons)], levels = h_lab)

  # 总耗时构成：解群之外的其余 PCM 耗时（聚类主问题 / 路径规划 / 滚动调度等）
  df$other_time_sec <- pmax(df$pcm_runtime_sec - df$disaggregation_time_sec, 0)
  df$other_time_share_pct <- 100.0 * df$other_time_sec / pmax(df$pcm_runtime_sec, 1e-12)
  df$disagg_share_recomputed_pct <- 100.0 * df$disaggregation_time_sec / pmax(df$pcm_runtime_sec, 1e-12)
  df$disagg_per_window_ms <- 1000.0 * df$disaggregation_time_sec / pmax(df$windows, 1)
  df$pcm_per_window_ms <- 1000.0 * df$pcm_runtime_sec / pmax(df$windows, 1)
  # 方案占比（快速成功 / 精确升级 / 单机回退）
  outcome_total <- pmax(df$fast_successes + df$exact_successes + df$cluster_fallbacks, 1.0)
  df$fast_win_pct <- 100.0 * df$fast_successes / outcome_total
  df$exact_win_pct <- 100.0 * df$exact_successes / outcome_total
  df$fallback_win_pct <- 100.0 * df$cluster_fallbacks / outcome_total
  df$outcome_total <- outcome_total

  df <- df[order(df$horizon_hours, df$method_disp), ]
  rownames(df) <- NULL
  df
}

load_perf_data <- function(csv_path, lang) {
  df <- read.csv(csv_path, check.names = FALSE, stringsAsFactors = FALSE)
  df$pcm_method <- as.character(df$pcm_method)
  df$horizon_hours <- as.integer(df$horizon_hours)
  df$windows <- as.integer(df$windows)
  df$speedup <- as.numeric(df$speedup)
  df$cost_error_pct <- as.numeric(df$cost_error_pct)

  m <- pcm_disp_map(lang)
  present <- PCM_ORDER[PCM_ORDER %in% df$pcm_method]
  df$method_disp <- factor(unname(m[df$pcm_method]), levels = unname(m[present]))

  horizons <- sort(unique(df$horizon_hours))
  win_of_h <- vapply(horizons, function(h) df$windows[df$horizon_hours == h][1L], integer(1))
  h_lab <- horizon_labels(horizons, setNames(win_of_h, horizons), lang)
  df$horizon_label <- factor(h_lab[match(df$horizon_hours, horizons)], levels = h_lab)
  # 每 1% 成本误差换取的加速比，用于性能-精度综合效率比较
  df$efficiency_speedup_per_pct_error <- df$speedup / pmax(df$cost_error_pct, 1e-9)

  df <- df[order(df$horizon_hours, df$method_disp), ]
  rownames(df) <- NULL
  df
}

# ------------------------------------------------------------------------------
# 5. 画布辅助：色标/形状映射
# ------------------------------------------------------------------------------
stress_colour_scale <- function(lang) {
  m <- stress_disp_map(lang)
  scale_colour_manual(values = setNames(unname(STRESS_COLORS[STRESS_ORDER]),
                                        unname(m[STRESS_ORDER])), drop = FALSE)
}
stress_fill_scale <- function(lang) {
  m <- stress_disp_map(lang)
  scale_fill_manual(values = setNames(unname(STRESS_COLORS[STRESS_ORDER]),
                                      unname(m[STRESS_ORDER])), drop = FALSE)
}
stress_shape_scale <- function(lang) {
  m <- stress_disp_map(lang)
  scale_shape_manual(values = setNames(unname(STRESS_SHAPES[STRESS_ORDER]),
                                       unname(m[STRESS_ORDER])), drop = FALSE)
}
stress_linetype_scale <- function(lang) {
  m <- stress_disp_map(lang)
  scale_linetype_manual(values = setNames(unname(STRESS_LINETYPES[STRESS_ORDER]),
                                          unname(m[STRESS_ORDER])), drop = FALSE)
}
pcm_colour_scale <- function(lang, methods = PCM_ORDER) {
  m <- pcm_disp_map(lang)
  scale_colour_manual(values = setNames(unname(PCM_COLORS[methods]),
                                        unname(m[methods])), drop = FALSE)
}
pcm_fill_scale <- function(lang, methods = PCM_ORDER) {
  m <- pcm_disp_map(lang)
  scale_fill_manual(values = setNames(unname(PCM_COLORS[methods]),
                                      unname(m[methods])), drop = FALSE)
}
pcm_shape_scale <- function(lang, methods = PCM_ORDER) {
  m <- pcm_disp_map(lang)
  scale_shape_manual(values = setNames(unname(PCM_SHAPES[methods]),
                                       unname(m[methods])), drop = FALSE)
}

# ------------------------------------------------------------------------------
# 6. 图 1：解群总耗时随时段扩展（对数纵轴）
# ------------------------------------------------------------------------------
build_fig01_total_runtime <- function(df, font_family, lang) {
  n_h <- nlevels(df$horizon_label)
  end_tbl <- df[df$horizon_hours == max(df$horizon_hours), ]
  y_mul <- c(lp_fixed_global = 1.05, lp_fixed_cluster = 1.05,
             lp_relaxed_joint = 1.70, exact_self_balancing = 0.66)
  end_tbl$label_y <- end_tbl$total_time_sec *
    ifelse(end_tbl$method %in% names(y_mul), y_mul[end_tbl$method], 1.05)
  end_tbl$x_num <- n_h + 0.12
  end_tbl$label <- sprintf("%.2f s", end_tbl$total_time_sec)
  positive_times <- df$total_time_sec[is.finite(df$total_time_sec) & df$total_time_sec > 0]
  y_lower <- if (length(positive_times) > 0L) max(min(positive_times) * 0.7, 1e-4) else 0.01
  y_upper <- max(df$total_time_sec, na.rm = TRUE) * 1.6
  feas_pct <- 100 * sum(df$feasible_windows, na.rm = TRUE) / max(sum(df$windows, na.rm = TRUE), 1)
  max_h <- max(df$horizon_hours)
  sub_txt <- if (identical(lang, "en")) {
    sprintf("24 h rolling windows, %.1f%% windows feasible; log y-axis; right labels = %d h total", feas_pct, max_h)
  } else {
    sprintf("24 h 滚动窗、%.1f%% 窗口可行；对数纵轴；右端标注 %d h 累计耗时", feas_pct, max_h)
  }

  ggplot(df, aes(x = horizon_label, y = total_time_sec, colour = method_disp,
                 shape = method_disp, linetype = method_disp, group = method_disp)) +
    geom_line(linewidth = 0.8) +
    geom_point(size = 2.3) +
    geom_text(data = end_tbl,
              aes(x = x_num, y = label_y, label = label, colour = method_disp),
              inherit.aes = FALSE, hjust = 0, size = 2.75,
              family = font_family, show.legend = FALSE) +
    scale_y_log10(limits = c(y_lower, y_upper)) +
    annotation_logticks(sides = "l", linewidth = 0.25, colour = "#8A94A6") +
    scale_x_discrete(expand = expansion(add = c(0.45, 1.05))) +
    stress_colour_scale(lang) + stress_shape_scale(lang) + stress_linetype_scale(lang) +
    labs(
      title = lbl(lang, "解群方法的累计耗时随调度时段扩展",
                  "Cumulative Disaggregation Runtime across Scheduling Horizons"),
      subtitle = sub_txt,
      x = lbl(lang, "滚动调度总时段（窗口数）", "Total horizon (windows)"),
      y = lbl(lang, "解群总耗时 (s，对数刻度)", "Total disaggregation time (s, log scale)")
    ) +
    theme_compute_pub(base_family = font_family)
}

# ------------------------------------------------------------------------------
# 7. 图 2：线性扩展拟合（total_time ~ windows）
# ------------------------------------------------------------------------------
build_fig02_scaling_fit <- function(df, fit, font_family, lang) {
  m <- stress_disp_map(lang)
  fit <- fit[is.finite(fit$slope_sec_per_window) & is.finite(fit$intercept_sec), , drop = FALSE]
  present_levels <- unname(m[unique(as.character(fit$method))])
  fit$method_disp <- factor(unname(m[fit$method]), levels = present_levels)

  x_max <- max(df$windows)
  fit_lines <- do.call(rbind, lapply(seq_len(nrow(fit)), function(i) {
    xs <- c(0, x_max)
    data.frame(
      method_disp = fit$method_disp[i],
      windows = xs,
      total_time_sec = fit$intercept_sec[i] + fit$slope_sec_per_window[i] * xs
    )
  }))
  y_max <- max(c(df$total_time_sec, fit_lines$total_time_sec), na.rm = TRUE) * 1.18
  y_min <- min(c(0, fit_lines$total_time_sec), na.rm = TRUE)

  ann <- data.frame(
    x = max(1, x_max * 0.02),
    y = seq(y_max * 0.95, y_max * 0.55, length.out = max(nrow(fit), 1L)),
    method_disp = fit$method_disp,
    label = sprintf("%s：%.1f ms/窗 · R²=%.6f",
                    as.character(fit$method), fit$slope_ms_per_window, fit$r_squared)
  )

  ggplot() +
    geom_line(data = fit_lines,
              aes(x = windows, y = total_time_sec, colour = method_disp, group = method_disp),
              linewidth = 0.85, alpha = 0.9) +
    geom_point(data = df,
               aes(x = windows, y = total_time_sec, colour = method_disp, shape = method_disp),
               size = 2.5) +
    geom_text(data = ann,
              aes(x = x, y = y, label = label, colour = method_disp),
              hjust = 0, size = 2.75, family = font_family, show.legend = FALSE) +
    coord_cartesian(xlim = c(0, x_max * 1.03), ylim = c(y_min, y_max)) +
    stress_colour_scale(lang) + stress_shape_scale(lang) +
    labs(
      title = lbl(lang, "解群总耗时与窗口数呈高度线性扩展",
                  "Disaggregation Runtime Scales Linearly with Window Count"),
      subtitle = lbl(lang,
                     "线性拟合：总耗时 = 截距 + 斜率 × 窗口数；斜率即单窗稳态算力开销",
                     "Linear fit: total time = intercept + slope x windows; slope = steady-state per-window cost"),
      x = lbl(lang, "滚动窗口数", "Number of rolling windows"),
      y = lbl(lang, "解群总耗时 (s)", "Total disaggregation time (s)")
    ) +
    theme_compute_pub(base_family = font_family)
}

# ------------------------------------------------------------------------------
# 8. 图 3：单窗耗时包络（柱=均值，竖线=中位数→最大值）
# ------------------------------------------------------------------------------
build_fig03_latency_envelope <- function(df, font_family, lang) {
  d <- position_dodge(width = 0.84)
  ggplot(df, aes(x = horizon_label)) +
    geom_linerange(aes(ymin = median_window_time_ms, ymax = max_window_time_ms,
                       colour = method_disp),
                   position = d, linewidth = 1.4, alpha = 0.55, show.legend = FALSE) +
    geom_col(aes(y = mean_window_time_ms, fill = method_disp),
             position = d, width = 0.19, alpha = 0.92) +
    geom_label(aes(y = mean_window_time_ms, label = sprintf("%.1f", mean_window_time_ms),
                   group = method_disp),
               position = d, vjust = -0.45, size = 2.1,
               family = font_family, colour = "#374151",
               fill = "#FFFFFF", linewidth = 0,
               label.padding = unit(0.35, "pt"), label.r = unit(0, "pt")) +
    stress_fill_scale(lang) +
    scale_colour_manual(values = setNames(unname(STRESS_COLORS[STRESS_ORDER]),
                                          unname(stress_disp_map(lang)[STRESS_ORDER])),
                        guide = "none") +
    scale_y_continuous(limits = c(0, max(df$max_window_time_ms, df$mean_window_time_ms, na.rm = TRUE) * 1.15),
                       expand = expansion(mult = c(0, 0.01))) +
    labs(
      title = lbl(lang, "单窗解群耗时：均值、中位数与最坏执行时间",
                  "Per-Window Disaggregation Latency: Mean, Median and Worst Case"),
      subtitle = lbl(lang,
                     "彩色柱=单窗均值(ms)；竖线=中位数→最大值区间；底部数值为均值",
                     "Colored bar = mean (ms); vertical line = median to max; labels = mean"),
      x = lbl(lang, "滚动调度总时段（窗口数）", "Total horizon (windows)"),
      y = lbl(lang, "单窗解群耗时 (ms)", "Per-window disaggregation time (ms)")
    ) +
    theme_compute_pub(base_family = font_family)
}

# ------------------------------------------------------------------------------
# 9. 图 4：相对全局固定路径 LP 的单窗耗时倍率
# ------------------------------------------------------------------------------
build_fig04_relative_overhead <- function(df, font_family, lang) {
  d <- position_dodge(width = 0.84)
  ggplot(df, aes(x = horizon_label, y = relative_latency, fill = method_disp)) +
    geom_hline(yintercept = 1.0, linetype = "dashed", linewidth = 0.38, colour = "#6B7280") +
    geom_col(position = d, width = 0.19, alpha = 0.94) +
    geom_text(aes(label = sprintf("%.2f×", relative_latency), group = method_disp),
              position = d, vjust = -0.42, size = 2.1,
              family = font_family, colour = "#374151") +
    stress_fill_scale(lang) +
    coord_cartesian(ylim = c(0, max(df$relative_latency, 1, na.rm = TRUE) * 1.15)) +
    labs(
      title = lbl(lang, "解群方法的相对算力开销（以全局固定路径 LP 为基准 1.00×）",
                  "Relative Compute Overhead vs Global Fixed-Path LP (baseline = 1.00x)"),
      subtitle = lbl(lang,
                     "按相同时段内的单窗均值耗时归一化；虚线为 1.00× 基准",
                     "Normalized by mean per-window latency at the same horizon; dashed line = 1.00x baseline"),
      x = lbl(lang, "滚动调度总时段（窗口数）", "Total horizon (windows)"),
      y = lbl(lang, "单窗耗时相对倍率 (×)", "Relative per-window latency (x)")
    ) +
    theme_compute_pub(base_family = font_family)
}

# ------------------------------------------------------------------------------
# 10. 图 5：PCM 总耗时与解群耗时构成（verification breakdown 数据）
# ------------------------------------------------------------------------------
build_fig05_runtime_breakdown <- function(bdf, font_family, lang) {
  method_ids <- c("clustered", "clustered_overlap")
  method_ids <- method_ids[method_ids %in% as.character(bdf$pcm_method)]
  # 面板 (a)：总 PCM 运行时间 vs 解群合计（对数纵轴）
  tot_a <- data.frame(
    method_disp = bdf$method_disp,
    horizon_label = bdf$horizon_label,
    sec = bdf$pcm_runtime_sec,
    component = lbl(lang, "PCM 总运行时间", "Total PCM runtime"),
    stringsAsFactors = FALSE
  )
  dis_a <- data.frame(
    method_disp = bdf$method_disp,
    horizon_label = bdf$horizon_label,
    sec = bdf$disaggregation_time_sec,
    component = lbl(lang, "解群耗时合计", "Disaggregation subtotal"),
    stringsAsFactors = FALSE
  )
  lines_df <- rbind(tot_a, dis_a)
  comp_levels <- c(lbl(lang, "PCM 总运行时间", "Total PCM runtime"),
                   lbl(lang, "解群耗时合计", "Disaggregation subtotal"))
  lines_df$component <- factor(lines_df$component, levels = comp_levels)

  end_tbl <- tot_a[tot_a$horizon_label == levels(bdf$horizon_label)[nlevels(bdf$horizon_label)], ]
  end_tbl$x_num <- nlevels(bdf$horizon_label) + 0.12
  end_tbl$label_y <- end_tbl$sec * 1.35
  end_tbl$label <- sprintf("%.0f s", end_tbl$sec)
  if (nrow(end_tbl) == 2L) end_tbl$label_y[2] <- end_tbl$sec[2] * 0.58

  p_a <- ggplot(lines_df, aes(x = horizon_label, y = sec, colour = method_disp,
                              linetype = component, group = interaction(method_disp, component))) +
    geom_line(linewidth = 0.85) +
    geom_point(aes(shape = method_disp), size = 2.2) +
    geom_text(data = end_tbl,
              aes(x = x_num, y = label_y, label = label, colour = method_disp),
              inherit.aes = FALSE, hjust = 0, size = 2.7,
              family = font_family, show.legend = FALSE) +
    scale_y_log10(breaks = c(0.1, 1, 10, 100, 1000),
                  labels = c("0.1", "1", "10", "100", "1000"),
                  limits = c(0.08, 9000)) +
    annotation_logticks(sides = "l", linewidth = 0.25, colour = "#8A94A6") +
    scale_x_discrete(expand = expansion(add = c(0.45, 1.1))) +
    pcm_colour_scale(lang, methods = method_ids) +
    pcm_shape_scale(lang, methods = method_ids) +
    scale_linetype_manual(values = setNames(c("solid", "dashed"), comp_levels), drop = FALSE) +
    labs(
      title = lbl(lang, "(a) PCM 总耗时与解群耗时（对数纵轴）",
                  "(a) Total PCM Runtime vs Disaggregation Subtotal (log y)"),
      x = lbl(lang, "滚动调度总时段（窗口数）", "Total horizon (windows)"),
      y = lbl(lang, "耗时 (s，对数刻度)", "Runtime (s, log scale)")
    ) +
    theme_compute_pub(base_family = font_family)

  # 面板 (b)：快速 LP / 精确 MILP 解群耗时堆叠柱
  fast_b <- data.frame(
    method_disp = bdf$method_disp,
    horizon_label = bdf$horizon_label,
    path = factor(lbl(lang, "快速路径 LP", "Fast-path LP"), levels = c(lbl(lang, "快速路径 LP", "Fast-path LP"), lbl(lang, "精确路径 MILP", "Exact-path MILP"))),
    sec = bdf$fast_time_sec,
    stringsAsFactors = FALSE
  )
  exact_b <- data.frame(
    method_disp = bdf$method_disp,
    horizon_label = bdf$horizon_label,
    path = factor(lbl(lang, "精确路径 MILP", "Exact-path MILP"), levels = c(lbl(lang, "快速路径 LP", "Fast-path LP"), lbl(lang, "精确路径 MILP", "Exact-path MILP"))),
    sec = bdf$exact_time_sec,
    stringsAsFactors = FALSE
  )
  stack_df <- rbind(fast_b, exact_b)
  tot_lbl <- aggregate(sec ~ method_disp + horizon_label, data = stack_df, FUN = sum)
  tot_lbl$label <- sprintf("%.2f", tot_lbl$sec)

  p_b <- ggplot(stack_df, aes(x = horizon_label, y = sec, fill = path)) +
    geom_col(width = 0.62) +
    geom_text(data = tot_lbl, aes(x = horizon_label, y = sec, label = label),
              inherit.aes = FALSE, vjust = -0.45, size = 2.55,
              family = font_family, colour = "#374151") +
    facet_wrap(~method_disp, nrow = 1) +
    scale_fill_manual(values = setNames(unname(PATH_COLORS[c("fast", "exact")]),
                                        levels(stack_df$path)), drop = FALSE) +
    scale_y_continuous(limits = c(0, max(bdf$fast_time_sec + bdf$exact_time_sec, na.rm = TRUE) * 1.2),
                       expand = expansion(mult = c(0, 0.01))) +
    labs(
      title = lbl(lang, "(b) 解群内部耗时构成：快速路径 vs 精确升级",
                  "(b) Disaggregation Subtotal: Fast Path vs Exact Escalation"),
      x = lbl(lang, "滚动调度总时段（窗口数）", "Total horizon (windows)"),
      y = lbl(lang, "解群耗时 (s)", "Disaggregation time (s)")
    ) +
    theme_compute_pub(base_family = font_family) +
    theme(strip.text = element_text(size = 8.2, family = font_family, face = "bold",
                                    color = COLORS_UI$text, margin = margin(t = 4, b = 4)))

  if (has_patchwork) {
    out <- (p_a | p_b) + patchwork::plot_layout(widths = c(1.08, 1))
    out
  } else {
    list(p_a, p_b)
  }
}

# ------------------------------------------------------------------------------
# 11. 图 6：解群占比与单次校核耗时（verification breakdown 数据）
# ------------------------------------------------------------------------------
build_fig06_share_and_path <- function(bdf, font_family, lang) {
  d <- position_dodge(width = 0.74)
  p_a <- ggplot(bdf, aes(x = horizon_label, y = disagg_share_recomputed_pct, fill = method_disp)) +
    geom_col(position = d, width = 0.34, alpha = 0.94) +
    geom_text(aes(label = sprintf("%.2f%%", disagg_share_recomputed_pct), group = method_disp),
              position = d, vjust = -0.42, size = 2.25,
              family = font_family, colour = "#374151") +
    pcm_fill_scale(lang, methods = c("clustered", "clustered_overlap")) +
    scale_y_continuous(limits = c(0, max(bdf$disagg_share_recomputed_pct, na.rm = TRUE) * 1.2),
                       expand = expansion(mult = c(0, 0.01))) +
    labs(
      title = lbl(lang, "(a) 解群耗时占 PCM 总耗时的比例",
                  "(a) Disaggregation Share of Total PCM Runtime"),
      x = lbl(lang, "滚动调度总时段（窗口数）", "Total horizon (windows)"),
      y = lbl(lang, "解群耗时占比 (%)", "Disaggregation time share (%)")
    ) +
    theme_compute_pub(base_family = font_family)

  fast_df <- data.frame(
    method_disp = bdf$method_disp, horizon_label = bdf$horizon_label,
    path = lbl(lang, "快速路径 LP", "Fast-path LP"),
    mean_call_ms = bdf$fast_mean_call_ms, calls = bdf$fast_calls,
    stringsAsFactors = FALSE
  )
  exact_df <- data.frame(
    method_disp = bdf$method_disp, horizon_label = bdf$horizon_label,
    path = lbl(lang, "精确路径 MILP", "Exact-path MILP"),
    mean_call_ms = bdf$exact_mean_call_ms, calls = bdf$exact_calls,
    stringsAsFactors = FALSE
  )
  exact_df <- exact_df[exact_df$calls > 0, ]
  call_df <- rbind(fast_df, exact_df)
  call_df$path <- factor(call_df$path, levels = c(lbl(lang, "快速路径 LP", "Fast-path LP"),
                                                  lbl(lang, "精确路径 MILP", "Exact-path MILP")))
  d2 <- position_dodge(width = 0.74)

  p_b <- ggplot(call_df, aes(x = horizon_label, y = mean_call_ms, fill = path)) +
    geom_col(position = d2, width = 0.34, alpha = 0.94) +
    geom_text(aes(label = sprintf("%.1f", mean_call_ms), group = path),
              position = d2, vjust = -0.42, size = 2.2,
              family = font_family, colour = "#374151") +
    facet_wrap(~method_disp, nrow = 1) +
    scale_fill_manual(values = setNames(unname(PATH_COLORS[c("fast", "exact")]),
                                        levels(call_df$path)), drop = FALSE) +
    scale_y_continuous(limits = c(0, max(call_df$mean_call_ms, na.rm = TRUE) * 1.2),
                       expand = expansion(mult = c(0, 0.01))) +
    labs(
      title = lbl(lang, "(b) 单次解群校核平均耗时：快/精路径对比",
                  "(b) Mean Per-Call Latency: Fast vs Exact Path"),
      x = lbl(lang, "滚动调度总时段（窗口数）", "Total horizon (windows)"),
      y = lbl(lang, "单次校核平均耗时 (ms)", "Mean latency per call (ms)")
    ) +
    theme_compute_pub(base_family = font_family) +
    theme(strip.text = element_text(size = 8.2, family = font_family, face = "bold",
                                    color = COLORS_UI$text, margin = margin(t = 4, b = 4)))

  if (has_patchwork) (p_a | p_b) + patchwork::plot_layout(widths = c(1, 1.12)) else list(p_a, p_b)
}

# ------------------------------------------------------------------------------
# 12. 图 7：性能-精度权衡轨迹（4 种 PCM 方法）
# ------------------------------------------------------------------------------
build_fig07_tradeoff <- function(pdf, font_family, lang) {
  method_ids <- PCM_ORDER[PCM_ORDER %in% as.character(pdf$pcm_method)]
  m <- pcm_disp_map(lang)
  end_tbl <- pdf[pdf$horizon_hours == max(pdf$horizon_hours), ]
  offsets <- list(
    standard          = c(dx = 0.45, dy = 0.10, hjust = 0),
    adaptive_overlap  = c(dx = 0.45, dy = 0.07, hjust = 0),
    clustered         = c(dx = -0.55, dy = 0.11, hjust = 1),
    clustered_overlap = c(dx = -0.50, dy = -0.155, hjust = 1)
  )
  end_tbl$tx <- vapply(seq_len(nrow(end_tbl)), function(i) {
    o <- offsets[[as.character(end_tbl$pcm_method[i])]]
    end_tbl$speedup[i] + as.numeric(o["dx"])
  }, numeric(1))
  end_tbl$ty <- vapply(seq_len(nrow(end_tbl)), function(i) {
    o <- offsets[[as.character(end_tbl$pcm_method[i])]]
    end_tbl$cost_error_pct[i] + as.numeric(o["dy"])
  }, numeric(1))
  end_tbl$thjust <- vapply(seq_len(nrow(end_tbl)), function(i) {
    as.numeric(offsets[[as.character(end_tbl$pcm_method[i])]]["hjust"])
  }, numeric(1))
  end_tbl$label <- sprintf("%.1f× / %.2f%%", end_tbl$speedup, end_tbl$cost_error_pct)

  start_tbl <- pdf[pdf$horizon_hours == min(pdf$horizon_hours), ]

  ggplot(pdf, aes(x = speedup, y = cost_error_pct, colour = method_disp,
                  shape = method_disp, group = method_disp)) +
    geom_path(linewidth = 0.8, alpha = 0.9) +
    geom_point(size = 2.4) +
    geom_point(data = start_tbl,
               aes(x = speedup, y = cost_error_pct, colour = method_disp),
               inherit.aes = FALSE, shape = 21, fill = "#FFFFFF",
               size = 3.2, stroke = 0.7, show.legend = FALSE) +
    geom_text(data = end_tbl,
              aes(x = tx, y = ty, label = label, hjust = thjust, colour = method_disp),
              inherit.aes = FALSE, size = 2.6, family = font_family, show.legend = FALSE) +
    annotate("text", x = 26.8, y = 0.505,
             label = lbl(lang, "更优方向：更快且更准 →", "Better: faster & more accurate"),
             hjust = 1, size = 2.75, family = font_family, colour = "#6B7280") +
    pcm_colour_scale(lang, methods = method_ids) +
    pcm_shape_scale(lang, methods = method_ids) +
    coord_cartesian(xlim = c(max(0.5, min(pdf$speedup, na.rm = TRUE) * 0.85),
                             max(pdf$speedup, na.rm = TRUE) * 1.18),
                    ylim = c(max(0, min(pdf$cost_error_pct, na.rm = TRUE) * 0.85),
                             max(pdf$cost_error_pct, na.rm = TRUE) * 1.18)) +
    labs(
      title = lbl(lang, "四种 PCM 方法的加速比-成本误差权衡轨迹",
                  "Speedup-Accuracy Trade-off Trajectories of Four PCM Methods"),
      subtitle = lbl(lang,
                     "轨迹自 72 h（空心起点）走向 8760 h（实心终点）；括号/斜杠后标注终点 加速比 / 成本误差",
                     "Trajectories run 72 h (open start) -> 8760 h (solid end); endpoint labels = speedup / cost error"),
      x = lbl(lang, "相对全域 benchmark 的加速比 (×)", "Speedup vs full-horizon benchmark (x)"),
      y = lbl(lang, "成本误差 (%)", "Cost error (%)")
    ) +
    theme_compute_pub(base_family = font_family)
}

# ------------------------------------------------------------------------------
# 13. 图 8：加速比与成本误差分时段柱状对比
# ------------------------------------------------------------------------------
build_fig08_perf_bars <- function(pdf, font_family, lang) {
  d <- position_dodge(width = 0.86)
  method_ids <- PCM_ORDER[PCM_ORDER %in% as.character(pdf$pcm_method)]

  p_a <- ggplot(pdf, aes(x = horizon_label, y = speedup, fill = method_disp)) +
    geom_col(position = d, width = 0.19, alpha = 0.94) +
    geom_text(aes(label = sprintf("%.1f", speedup), group = method_disp),
              position = d, vjust = -0.42, size = 2.05, family = font_family, colour = "#374151") +
    pcm_fill_scale(lang, methods = method_ids) +
    scale_y_continuous(limits = c(0, max(pdf$speedup, na.rm = TRUE) * 1.2),
                       expand = expansion(mult = c(0, 0.01))) +
    labs(
      title = lbl(lang, "(a) 相对全域 benchmark 的计算加速比",
                  "(a) Compute Speedup vs Full-Horizon Benchmark"),
      x = lbl(lang, "滚动调度总时段（窗口数）", "Total horizon (windows)"),
      y = lbl(lang, "加速比 (×)", "Speedup (x)")
    ) +
    theme_compute_pub(base_family = font_family)

  p_b <- ggplot(pdf, aes(x = horizon_label, y = cost_error_pct, fill = method_disp)) +
    geom_col(position = d, width = 0.19, alpha = 0.94) +
    geom_text(aes(label = sprintf("%.2f", cost_error_pct), group = method_disp),
              position = d, vjust = -0.42, size = 2.05, family = font_family, colour = "#374151") +
    pcm_fill_scale(lang, methods = method_ids) +
    scale_y_continuous(limits = c(0, max(pdf$cost_error_pct, na.rm = TRUE) * 1.2),
                       expand = expansion(mult = c(0, 0.01))) +
    labs(
      title = lbl(lang, "(b) 相对全域 benchmark 的成本误差",
                  "(b) Cost Error vs Full-Horizon Benchmark"),
      x = lbl(lang, "滚动调度总时段（窗口数）", "Total horizon (windows)"),
      y = lbl(lang, "成本误差 (%)", "Cost error (%)")
    ) +
    theme_compute_pub(base_family = font_family)

  if (has_patchwork) (p_a | p_b) + patchwork::plot_layout(widths = c(1, 1)) else list(p_a, p_b)
}

# ------------------------------------------------------------------------------
# 14. 图 9：算力分析总览（2×3 合图）
# ------------------------------------------------------------------------------
compact_theme <- function(font_family) {
  theme(
    legend.position = "bottom",
    legend.text = element_text(size = 6.3, family = font_family),
    legend.key.size = unit(7, "pt"),
    legend.spacing.x = unit(5, "pt"),
    plot.title = element_text(size = 8.8, family = font_family, face = "bold",
                              color = COLORS_UI$text, hjust = 0, margin = margin(b = 2)),
    plot.subtitle = element_blank(),
    plot.caption = element_blank(),
    axis.title = element_text(size = 7.2, family = font_family, face = "bold", color = COLORS_UI$text),
    axis.text = element_text(size = 6.5, family = font_family, color = COLORS_UI$subtext),
    strip.text = element_text(size = 6.8, family = font_family, face = "bold", color = COLORS_UI$text),
    plot.margin = margin(4, 6, 2, 4)
  )
}

build_fig09_overview <- function(sdf, sfit, bdf, pdf, font_family, lang) {
  if (!has_patchwork) return(NULL)

  m_s <- stress_disp_map(lang)
  m_p <- pcm_disp_map(lang)

  # (a) 累计耗时扩展
  pa <- ggplot(sdf, aes(x = horizon_label, y = total_time_sec, colour = method_disp,
                        shape = method_disp, group = method_disp)) +
    geom_line(linewidth = 0.7) + geom_point(size = 1.9) +
    scale_y_log10(breaks = c(0.1, 1, 10, 100), labels = c("0.1", "1", "10", "100")) +
    stress_colour_scale(lang) + stress_shape_scale(lang) +
    labs(title = lbl(lang, "(a) 解群累计耗时扩展", "(a) Cumulative disaggregation runtime"),
         x = NULL, y = lbl(lang, "总耗时 (s, log)", "Total (s, log)")) +
    theme_compute_pub(base_family = font_family) + compact_theme(font_family)

  # (b) 相对倍率
  d4 <- position_dodge(width = 0.84)
  d2b <- position_dodge(width = 0.74)
  pb <- ggplot(sdf, aes(x = horizon_label, y = relative_latency, fill = method_disp)) +
    geom_hline(yintercept = 1.0, linetype = "dashed", linewidth = 0.3, colour = "#6B7280") +
    geom_col(position = d4, width = 0.19) +
    stress_fill_scale(lang) +
    coord_cartesian(ylim = c(0, max(sdf$relative_latency, 1, na.rm = TRUE) * 1.15)) +
    labs(title = lbl(lang, "(b) 相对单窗耗时倍率 (基准=1×)", "(b) Relative per-window latency"),
         x = NULL, y = lbl(lang, "相对倍率 (×)", "Relative (x)")) +
    theme_compute_pub(base_family = font_family) + compact_theme(font_family)

  # (c) 单窗耗时均值柱 + 中位→最大线
  pc <- ggplot(sdf, aes(x = horizon_label)) +
    geom_linerange(aes(ymin = median_window_time_ms, ymax = max_window_time_ms,
                       colour = method_disp), position = d4, linewidth = 1.1,
                   alpha = 0.55, show.legend = FALSE) +
    geom_col(aes(y = mean_window_time_ms, fill = method_disp), position = d4, width = 0.19) +
    scale_colour_manual(values = setNames(unname(STRESS_COLORS[STRESS_ORDER]),
                                          unname(m_s[STRESS_ORDER])), guide = "none") +
    stress_fill_scale(lang) +
    scale_y_continuous(limits = c(0, max(sdf$max_window_time_ms, sdf$mean_window_time_ms, na.rm = TRUE) * 1.15),
                       expand = expansion(mult = c(0, 0.01))) +
    labs(title = lbl(lang, "(c) 单窗耗时均值与上界", "(c) Per-window latency mean & max"),
         x = NULL, y = lbl(lang, "单窗耗时 (ms)", "Latency (ms)")) +
    theme_compute_pub(base_family = font_family) + compact_theme(font_family)

  # (d) PCM 总耗时 vs 解群合计
  method_ids_b <- c("clustered", "clustered_overlap")
  method_ids_b <- method_ids_b[method_ids_b %in% as.character(bdf$pcm_method)]
  tot_a <- data.frame(method_disp = bdf$method_disp, horizon_label = bdf$horizon_label,
                      sec = bdf$pcm_runtime_sec,
                      component = lbl(lang, "PCM 总运行时间", "Total PCM runtime"))
  dis_a <- data.frame(method_disp = bdf$method_disp, horizon_label = bdf$horizon_label,
                      sec = bdf$disaggregation_time_sec,
                      component = lbl(lang, "解群耗时合计", "Disaggregation subtotal"))
  lines_df <- rbind(tot_a, dis_a)
  comp_levels <- c(lbl(lang, "PCM 总运行时间", "Total PCM runtime"),
                   lbl(lang, "解群耗时合计", "Disaggregation subtotal"))
  lines_df$component <- factor(lines_df$component, levels = comp_levels)
  pd <- ggplot(lines_df, aes(x = horizon_label, y = sec, colour = method_disp,
                             linetype = component, group = interaction(method_disp, component))) +
    geom_line(linewidth = 0.75) + geom_point(aes(shape = method_disp), size = 1.8) +
    scale_y_log10(breaks = c(0.1, 1, 10, 100, 1000), labels = c("0.1", "1", "10", "100", "1000")) +
    pcm_colour_scale(lang, methods = method_ids_b) +
    pcm_shape_scale(lang, methods = method_ids_b) +
    scale_linetype_manual(values = setNames(c("solid", "dashed"), comp_levels), drop = FALSE) +
    labs(title = lbl(lang, "(d) PCM 总耗时与解群耗时", "(d) PCM total vs disaggregation"),
         x = NULL, y = lbl(lang, "耗时 (s, log)", "Runtime (s, log)")) +
    theme_compute_pub(base_family = font_family) + compact_theme(font_family)

  # (e) 解群耗时占比
  pe <- ggplot(bdf, aes(x = horizon_label, y = disagg_share_recomputed_pct, fill = method_disp)) +
    geom_col(position = d2b, width = 0.34) +
    pcm_fill_scale(lang, methods = c("clustered", "clustered_overlap")) +
    scale_y_continuous(limits = c(0, max(bdf$disagg_share_recomputed_pct, na.rm = TRUE) * 1.2),
                       expand = expansion(mult = c(0, 0.01))) +
    labs(title = lbl(lang, "(e) 解群耗时占 PCM 总耗时比例", "(e) Disaggregation share of PCM runtime"),
         x = NULL, y = lbl(lang, "占比 (%)", "Share (%)")) +
    theme_compute_pub(base_family = font_family) + compact_theme(font_family)

  # (f) 性能-精度轨迹
  method_ids_p <- PCM_ORDER[PCM_ORDER %in% as.character(pdf$pcm_method)]
  pf <- ggplot(pdf, aes(x = speedup, y = cost_error_pct, colour = method_disp,
                        shape = method_disp, group = method_disp)) +
    geom_path(linewidth = 0.7) + geom_point(size = 1.9) +
    pcm_colour_scale(lang, methods = method_ids_p) +
    pcm_shape_scale(lang, methods = method_ids_p) +
    coord_cartesian(xlim = c(max(0.5, min(pdf$speedup, na.rm = TRUE) * 0.85),
                             max(pdf$speedup, na.rm = TRUE) * 1.15),
                    ylim = c(max(0, min(pdf$cost_error_pct, na.rm = TRUE) * 0.85),
                             max(pdf$cost_error_pct, na.rm = TRUE) * 1.15)) +
    labs(title = lbl(lang, "(f) 加速比-成本误差权衡", "(f) Speedup vs cost error"),
         x = lbl(lang, "加速比 (×)", "Speedup (x)"),
         y = lbl(lang, "成本误差 (%)", "Cost error (%)")) +
    theme_compute_pub(base_family = font_family) + compact_theme(font_family)

  feas_pct_sdf <- 100 * sum(sdf$feasible_windows, na.rm = TRUE) / max(sum(sdf$windows, na.rm = TRUE), 1)
  h_min <- min(sdf$horizon_hours)
  h_max <- max(sdf$horizon_hours)
  out <- ((pa | pb | pc) / (pd | pe | pf)) +
    patchwork::plot_annotation(
      title = lbl(lang, "PCM 算力分析总览：解群压力测试与四种 PCM 方法性能-精度对比",
                  "PCM Compute Overview: Disaggregation Stress & Perf-Accuracy of Four PCM Methods"),
      subtitle = lbl(lang,
                     sprintf("数据：stress 汇总 CSV 与 pcm_verification_ratios/*.csv | %d–%d h，24 h 滚动窗，%.1f%% 窗口可行",
                             h_min, h_max, feas_pct_sdf),
                     sprintf("Data: stress summary CSV and pcm_verification_ratios/*.csv | %d-%d h, 24 h windows, %.1f%% feasible",
                             h_min, h_max, feas_pct_sdf)),
      theme = theme(
        plot.title = element_text(family = font_family, face = "bold", size = 12.5,
                                  color = COLORS_UI$text, hjust = 0.5, margin = margin(b = 3)),
        plot.subtitle = element_text(family = font_family, size = 8.2,
                                     color = COLORS_UI$subtext, hjust = 0.5, margin = margin(b = 8)),
        plot.background = element_rect(fill = "#FFFFFF", color = NA),
        plot.margin = margin(10, 12, 8, 12)
      )
    ) &
    theme(plot.tag = element_text(family = font_family, face = "bold", size = 9.5,
                                  color = COLORS_UI$text))
  out
}

# ------------------------------------------------------------------------------
# 15. 主流程
# ------------------------------------------------------------------------------
main <- function() {
  opts <- parse_cli_args(commandArgs(trailingOnly = TRUE))
  font_family <- setup_cjk_font(opts$font_family)

  if (!file.exists(opts$stress_csv)) stop(sprintf("stress CSV not found: %s", opts$stress_csv))
  if (!file.exists(opts$breakdown_csv)) stop(sprintf("breakdown CSV not found: %s", opts$breakdown_csv))
  if (!file.exists(opts$perf_csv)) stop(sprintf("perf CSV not found: %s", opts$perf_csv))

  stress <- load_stress_data(opts$stress_csv, opts$lang)
  sdf <- stress$df
  sfit <- stress$fit
  bdf <- load_breakdown_data(opts$breakdown_csv, opts$lang)
  pdf <- load_perf_data(opts$perf_csv, opts$lang)

  figures_dir <- file.path(opts$output_dir, "figures")
  tables_dir <- file.path(opts$output_dir, "tables")
  dir.create(figures_dir, recursive = TRUE, showWarnings = FALSE)
  dir.create(tables_dir, recursive = TRUE, showWarnings = FALSE)

  # --- 派生指标表落盘 ---
  stress_out <- data.frame(
    method = sdf$method, method_label_zh = unname(STRESS_ZH[sdf$method]),
    method_label_en = unname(STRESS_EN[sdf$method]),
    horizon_hours = sdf$horizon_hours, windows = sdf$windows,
    total_time_sec = sdf$total_time_sec,
    mean_window_time_ms = sdf$mean_window_time_ms,
    median_window_time_ms = sdf$median_window_time_ms,
    max_window_time_ms = sdf$max_window_time_ms,
    feasible_windows = sdf$feasible_windows,
    window_feasibility_pct = round(sdf$window_feasibility_pct, 3),
    throughput_windows_per_sec = round(sdf$throughput_windows_per_sec, 4),
    speedup_vs_global_lp = sdf$speedup_vs_lp_fixed_global,
    relative_latency_vs_global_lp = round(sdf$relative_latency, 4),
    stringsAsFactors = FALSE
  )
  write.csv(stress_out, file.path(tables_dir, "stress_disaggregation_metrics.csv"), row.names = FALSE)

  fit_out <- data.frame(
    method = sfit$method, method_label_zh = unname(STRESS_ZH[sfit$method]),
    method_label_en = unname(STRESS_EN[sfit$method]),
    slope_sec_per_window = signif(sfit$slope_sec_per_window, 6),
    slope_ms_per_window = round(sfit$slope_ms_per_window, 3),
    intercept_sec = signif(sfit$intercept_sec, 6),
    r_squared = round(sfit$r_squared, 6),
    stringsAsFactors = FALSE
  )
  write.csv(fit_out, file.path(tables_dir, "stress_scaling_fit.csv"), row.names = FALSE)

  breakdown_out <- data.frame(
    pcm_method = bdf$pcm_method, method_label_zh = unname(PCM_ZH[bdf$pcm_method]),
    method_label_en = unname(PCM_EN[bdf$pcm_method]),
    horizon_hours = bdf$horizon_hours, windows = bdf$windows,
    pcm_runtime_sec = bdf$pcm_runtime_sec,
    pcm_per_window_ms = round(bdf$pcm_per_window_ms, 3),
    disaggregation_time_sec = bdf$disaggregation_time_sec,
    disagg_per_window_ms = round(bdf$disagg_per_window_ms, 3),
    disagg_share_of_pcm_pct = round(bdf$disagg_share_recomputed_pct, 4),
    other_time_sec = round(bdf$other_time_sec, 4),
    fast_calls = bdf$fast_calls, fast_successes = bdf$fast_successes,
    fast_time_sec = bdf$fast_time_sec, fast_mean_call_ms = bdf$fast_mean_call_ms,
    exact_calls = bdf$exact_calls, exact_successes = bdf$exact_successes,
    exact_time_sec = bdf$exact_time_sec, exact_mean_call_ms = bdf$exact_mean_call_ms,
    cluster_fallbacks = bdf$cluster_fallbacks,
    fast_win_pct = round(bdf$fast_win_pct, 3),
    exact_win_pct = round(bdf$exact_win_pct, 3),
    fallback_win_pct = round(bdf$fallback_win_pct, 3),
    stringsAsFactors = FALSE
  )
  write.csv(breakdown_out, file.path(tables_dir, "verification_breakdown_metrics.csv"), row.names = FALSE)

  perf_out <- data.frame(
    pcm_method = pdf$pcm_method, method_label_zh = unname(PCM_ZH[pdf$pcm_method]),
    method_label_en = unname(PCM_EN[pdf$pcm_method]),
    horizon_hours = pdf$horizon_hours, windows = pdf$windows,
    speedup_vs_benchmark = pdf$speedup,
    cost_error_pct = pdf$cost_error_pct,
    efficiency_speedup_per_pct_error = round(pdf$efficiency_speedup_per_pct_error, 3),
    stringsAsFactors = FALSE
  )
  write.csv(perf_out, file.path(tables_dir, "pcm_perf_accuracy_metrics.csv"), row.names = FALSE)

  # --- 图件生成 ---
  generated <- character(0)

  p1 <- build_fig01_total_runtime(sdf, font_family, opts$lang)
  generated <- c(generated, save_publication_plot(
    p1, file.path(figures_dir, "fig01_disaggregation_total_runtime"),
    opts$formats, width = opts$width, height = opts$height, dpi = opts$dpi))

  p2 <- build_fig02_scaling_fit(sdf, sfit, font_family, opts$lang)
  generated <- c(generated, save_publication_plot(
    p2, file.path(figures_dir, "fig02_scaling_linearity_fit"),
    opts$formats, width = opts$width, height = opts$height, dpi = opts$dpi))

  p3 <- build_fig03_latency_envelope(sdf, font_family, opts$lang)
  generated <- c(generated, save_publication_plot(
    p3, file.path(figures_dir, "fig03_window_latency_envelope"),
    opts$formats, width = opts$width + 0.4, height = opts$height, dpi = opts$dpi))

  p4 <- build_fig04_relative_overhead(sdf, font_family, opts$lang)
  generated <- c(generated, save_publication_plot(
    p4, file.path(figures_dir, "fig04_relative_overhead_vs_global_lp"),
    opts$formats, width = opts$width, height = opts$height, dpi = opts$dpi))

  p5 <- build_fig05_runtime_breakdown(bdf, font_family, opts$lang)
  if (is.list(p5) && !inherits(p5, "patchwork") && !inherits(p5, "ggplot")) {
    for (k in seq_along(p5)) {
      generated <- c(generated, save_publication_plot(
        p5[[k]], file.path(figures_dir, sprintf("fig05_runtime_breakdown_panel%d", k)),
        opts$formats, width = opts$width, height = opts$height, dpi = opts$dpi))
    }
  } else {
    generated <- c(generated, save_publication_plot(
      p5, file.path(figures_dir, "fig05_pcm_runtime_breakdown"),
      opts$formats, width = opts$width * 1.75, height = opts$height + 0.35, dpi = opts$dpi))
  }

  p6 <- build_fig06_share_and_path(bdf, font_family, opts$lang)
  if (is.list(p6) && !inherits(p6, "patchwork") && !inherits(p6, "ggplot")) {
    for (k in seq_along(p6)) {
      generated <- c(generated, save_publication_plot(
        p6[[k]], file.path(figures_dir, sprintf("fig06_share_path_panel%d", k)),
        opts$formats, width = opts$width, height = opts$height, dpi = opts$dpi))
    }
  } else {
    generated <- c(generated, save_publication_plot(
      p6, file.path(figures_dir, "fig06_disaggregation_share_and_call_latency"),
      opts$formats, width = opts$width * 1.78, height = opts$height + 0.35, dpi = opts$dpi))
  }

  p7 <- build_fig07_tradeoff(pdf, font_family, opts$lang)
  generated <- c(generated, save_publication_plot(
    p7, file.path(figures_dir, "fig07_perf_accuracy_tradeoff"),
    opts$formats, width = opts$width, height = opts$height, dpi = opts$dpi))

  p8 <- build_fig08_perf_bars(pdf, font_family, opts$lang)
  if (is.list(p8) && !inherits(p8, "patchwork") && !inherits(p8, "ggplot")) {
    for (k in seq_along(p8)) {
      generated <- c(generated, save_publication_plot(
        p8[[k]], file.path(figures_dir, sprintf("fig08_perf_bars_panel%d", k)),
        opts$formats, width = opts$width, height = opts$height, dpi = opts$dpi))
    }
  } else {
    generated <- c(generated, save_publication_plot(
      p8, file.path(figures_dir, "fig08_perf_accuracy_bars"),
      opts$formats, width = opts$width * 1.72, height = opts$height + 0.30, dpi = opts$dpi))
  }

  p9 <- build_fig09_overview(sdf, sfit, bdf, pdf, font_family, opts$lang)
  if (!is.null(p9)) {
    generated <- c(generated, save_publication_plot(
      p9, file.path(figures_dir, "fig09_compute_overview_composite"),
      opts$formats, width = 15.6, height = 10.6, dpi = opts$dpi))
  }

  cat(paste0("GENERATED_FILE=", normalizePath(generated, mustWork = FALSE)), sep = "\n")
  cat(paste0("GENERATED_TABLE=", normalizePath(
    c(file.path(tables_dir, "stress_disaggregation_metrics.csv"),
      file.path(tables_dir, "stress_scaling_fit.csv"),
      file.path(tables_dir, "verification_breakdown_metrics.csv"),
      file.path(tables_dir, "pcm_perf_accuracy_metrics.csv")), mustWork = FALSE)), sep = "\n")
}

main()
