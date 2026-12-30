#!/usr/bin/env Rscript
# ==============================================================================
# ModuleUnitCommitmentToolkit.jl — Publication-Quality R Plotting for
# Multi-Horizon PCM Two-Stage Verification Scheme Shares
# 不同 PCM 方法在多时间尺度下两套校核方案占比科研绘图脚本（出版级中文/英文）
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
# 1. CLI Argument Parser
# ------------------------------------------------------------------------------
parse_cli_args <- function(args) {
  opts <- list(
    csv_path      = file.path("output", "pcm_verification_ratios", "pcm_verification_ratios.csv"),
    stress_csv    = "",
    output_dir    = file.path("output", "figures_r_pcm_verification"),
    formats       = c("pdf", "png"),
    dpi           = 600L,
    lang          = "zh",
    font_family   = "auto",
    subtitle_note = "",
    width         = 7.8,
    height        = 4.6
  )

  i <- 1L
  n <- length(args)
  while (i <= n) {
    key <- args[i]
    val <- if (i < n) args[i + 1L] else NULL
    if (key == "--csv" && !is.null(val)) {
      opts$csv_path <- val; i <- i + 2L
    } else if (key == "--stress-csv" && !is.null(val)) {
      opts$stress_csv <- val; i <- i + 2L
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
    } else if (key == "--subtitle-note" && !is.null(val)) {
      opts$subtitle_note <- val; i <- i + 2L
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
# 2. CJK Font Registration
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
        message(sprintf("[RPlot-PCM] Registered CJK font '%s' from: %s", family_name, font_file))
        return(family_name)
      }
    }
  }
  if (!identical(requested, "auto") && nzchar(requested)) return(requested)
  if (Sys.info()[["sysname"]] == "Darwin") return("Hiragino Sans GB")
  "sans"
}

# ------------------------------------------------------------------------------
# 3. Okabe-Ito Publication Palette & Theme (aligned with stress_disaggregation)
# ------------------------------------------------------------------------------
SCHEME_COLORS <- list(
  fast     = "#0072B2", # Okabe-Ito Deep Blue (Fast LP certificate)
  exact    = "#D55E00", # Okabe-Ito Vermilion (Exact MILP certificate)
  fallback = "#9AA5B1", # Cool Neutral Slate (Single-unit fallback)
  total    = "#1B263B", # Charcoal Accent
  grid     = "#E2E6EC",
  border   = "#2B3440",
  text     = "#1A202C",
  subtext  = "#4A5568"
)

lbl <- function(lang, zh, en) if (identical(lang, "en")) en else zh

theme_pcm_pub <- function(base_size = 10.2, base_family = "pub_cjk") {
  theme_classic(base_size = base_size, base_family = base_family) +
    theme(
      plot.background   = element_rect(fill = "#FFFFFF", color = NA),
      panel.background  = element_rect(fill = "#FFFFFF", color = NA),
      axis.line         = element_line(color = SCHEME_COLORS$border, linewidth = 0.55),
      axis.ticks        = element_line(color = SCHEME_COLORS$border, linewidth = 0.45),
      axis.ticks.length = unit(3.0, "pt"),
      panel.grid.major.y = element_line(color = SCHEME_COLORS$grid, linewidth = 0.38, linetype = "dashed"),
      panel.grid.major.x = element_blank(),
      panel.grid.minor  = element_blank(),

      plot.title        = element_text(
        family = base_family, face = "bold", size = base_size + 1.6,
        color = SCHEME_COLORS$text, hjust = 0, margin = margin(b = 3)
      ),
      plot.subtitle     = element_text(
        family = base_family, size = base_size - 0.9,
        color = SCHEME_COLORS$subtext, hjust = 0, margin = margin(b = 8)
      ),
      axis.title.x      = element_text(
        family = base_family, face = "bold", size = base_size - 0.2,
        color = SCHEME_COLORS$text, margin = margin(t = 6)
      ),
      axis.title.y      = element_text(
        family = base_family, face = "bold", size = base_size - 0.2,
        color = SCHEME_COLORS$text, margin = margin(r = 6)
      ),
      axis.text         = element_text(
        family = base_family, size = base_size - 1.2,
        color = SCHEME_COLORS$subtext
      ),

      strip.background  = element_rect(fill = "#F4F6F9", color = SCHEME_COLORS$border, linewidth = 0.45),
      strip.text        = element_text(
        family = base_family, face = "bold", size = base_size - 0.6,
        color = SCHEME_COLORS$text, margin = margin(t = 4, b = 4)
      ),

      legend.position   = "bottom",
      legend.direction  = "horizontal",
      legend.background = element_rect(fill = "transparent", color = NA),
      legend.key        = element_rect(fill = "transparent", color = NA),
      legend.key.size   = unit(10, "pt"),
      legend.title      = element_blank(),
      legend.text       = element_text(family = base_family, size = base_size - 1.0, color = SCHEME_COLORS$text),
      legend.margin     = margin(t = 2, b = 0),
      legend.spacing.x  = unit(10, "pt"),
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
# 4. Data Loading & Normalization
# ------------------------------------------------------------------------------
load_verification_data <- function(csv_path, lang) {
  df <- read.csv(csv_path, check.names = FALSE, stringsAsFactors = FALSE)
  if (!("pcm_method" %in% names(df))) {
    df$pcm_method <- "clustered"
  }
  df$pcm_method <- as.character(df$pcm_method)
  df$horizon_hours <- as.integer(df$horizon_hours)
  df$windows <- as.integer(df$windows)

  # Human-readable method labels
  method_map_zh <- c(
    clustered                   = "聚类固定窗口 PCM",
    clustered_pcm               = "聚类固定窗口 PCM",
    clustered_overlap           = "聚类自适应交叠 PCM",
    clustered_adaptive_overlap  = "聚类自适应交叠 PCM",
    standard                    = "单机固定窗口 PCM",
    adaptive_overlap            = "单机自适应交叠 PCM"
  )
  method_map_en <- c(
    clustered                   = "Clustered Fixed-Horizon PCM",
    clustered_pcm               = "Clustered Fixed-Horizon PCM",
    clustered_overlap           = "Clustered Adaptive-Overlap PCM",
    clustered_adaptive_overlap  = "Clustered Adaptive-Overlap PCM",
    standard                    = "Single-Unit Fixed-Horizon PCM",
    adaptive_overlap            = "Single-Unit Adaptive-Overlap PCM"
  )
  mmap <- if (identical(lang, "en")) method_map_en else method_map_zh

  if ("pcm_method_label" %in% names(df) && identical(lang, "zh") && all(nzchar(df$pcm_method_label))) {
    df$method_disp <- as.character(df$pcm_method_label)
  } else {
    df$method_disp <- ifelse(df$pcm_method %in% names(mmap), mmap[df$pcm_method], df$pcm_method)
  }

  # Preserve logical order of methods and horizons
  method_order <- unique(df$method_disp)
  df$method_disp <- factor(df$method_disp, levels = method_order)

  horizons <- sort(unique(df$horizon_hours))
  h_labels <- vapply(horizons, function(h) {
    w <- df$windows[df$horizon_hours == h][1L]
    if (identical(lang, "en")) sprintf("%d h\n(%d win)", h, w) else sprintf("%d h\n(%d 窗)", h, w)
  }, character(1))
  df$horizon_label <- factor(
    h_labels[match(df$horizon_hours, horizons)],
    levels = h_labels
  )

  # Numeric columns with safe fallbacks
  num_col <- function(nm, default = 0.0) {
    if (nm %in% names(df)) as.numeric(df[[nm]]) else rep(default, nrow(df))
  }
  df$fast_successes    <- num_col("fast_successes")
  df$exact_successes   <- num_col("exact_successes")
  df$cluster_fallbacks <- num_col("cluster_fallbacks")
  df$fast_calls        <- num_col("fast_calls")
  df$exact_calls       <- num_col("exact_calls")
  df$fast_time_sec     <- num_col("fast_time_sec")
  df$exact_time_sec    <- num_col("exact_time_sec")
  df$pcm_runtime_sec   <- pmax(num_col("pcm_runtime_sec", 1.0), 1e-9)

  # Compute window outcome shares
  df$outcome_total <- pmax(df$fast_successes + df$exact_successes + df$cluster_fallbacks, 1.0)
  df$fast_win_pct     <- 100.0 * df$fast_successes / df$outcome_total
  df$exact_win_pct    <- 100.0 * df$exact_successes / df$outcome_total
  df$fallback_win_pct <- 100.0 * df$cluster_fallbacks / df$outcome_total

  # Compute disaggregation internal time shares
  disagg_t <- df$fast_time_sec + df$exact_time_sec
  df$fast_share_disagg_pct <- if ("fast_share_of_disaggregation_pct" %in% names(df)) {
    as.numeric(df$fast_share_of_disaggregation_pct)
  } else {
    ifelse(disagg_t > 0, 100.0 * df$fast_time_sec / disagg_t, 0.0)
  }
  df$exact_share_disagg_pct <- if ("exact_share_of_disaggregation_pct" %in% names(df)) {
    as.numeric(df$exact_share_of_disaggregation_pct)
  } else {
    ifelse(disagg_t > 0, 100.0 * df$exact_time_sec / disagg_t, 0.0)
  }

  # Compute share of total PCM runtime
  df$fast_time_share_pct <- if ("fast_time_share_pct" %in% names(df)) {
    as.numeric(df$fast_time_share_pct)
  } else {
    100.0 * df$fast_time_sec / df$pcm_runtime_sec
  }
  df$exact_time_share_pct <- if ("exact_time_share_pct" %in% names(df)) {
    as.numeric(df$exact_time_share_pct)
  } else {
    100.0 * df$exact_time_sec / df$pcm_runtime_sec
  }
  df$disagg_time_share_pct <- df$fast_time_share_pct + df$exact_time_share_pct

  # Mean latency per call (ms)
  df$fast_mean_call_ms <- if ("fast_mean_call_ms" %in% names(df)) {
    as.numeric(df$fast_mean_call_ms)
  } else {
    ifelse(df$fast_calls > 0, 1000.0 * df$fast_time_sec / df$fast_calls, 0.0)
  }
  df$exact_mean_call_ms <- if ("exact_mean_call_ms" %in% names(df)) {
    as.numeric(df$exact_mean_call_ms)
  } else {
    ifelse(df$exact_calls > 0, 1000.0 * df$exact_time_sec / df$exact_calls, 0.0)
  }

  df
}

# ------------------------------------------------------------------------------
# 5. Figure 1: Window Outcome Shares of Two Verification Schemes
# ------------------------------------------------------------------------------
build_window_share_plot <- function(df, font_family, lang, compact = FALSE) {
  lbl_fast <- lbl(lang, "方案一：快速路径校核 (LP)", "Scheme 1: Fast LP Certificate")
  lbl_exac <- lbl(lang, "方案二：精确路径校核 (MILP)", "Scheme 2: Exact MILP Certificate")
  lbl_fall <- lbl(lang, "单机回退 (Fallback)", "Single-Unit Fallback")

  has_fb <- any(df$cluster_fallbacks > 0)

  rows <- list(
    data.frame(method_disp = df$method_disp, horizon_label = df$horizon_label,
               scheme = lbl_fast, pct = df$fast_win_pct, count = df$fast_successes,
               stringsAsFactors = FALSE),
    data.frame(method_disp = df$method_disp, horizon_label = df$horizon_label,
               scheme = lbl_exac, pct = df$exact_win_pct, count = df$exact_successes,
               stringsAsFactors = FALSE)
  )
  levels_vec <- c(lbl_fast, lbl_exac)
  colors_vec <- setNames(c(SCHEME_COLORS$fast, SCHEME_COLORS$exact), levels_vec)

  if (has_fb) {
    rows[[3L]] <- data.frame(
      method_disp = df$method_disp, horizon_label = df$horizon_label,
      scheme = lbl_fall, pct = df$fallback_win_pct, count = df$cluster_fallbacks,
      stringsAsFactors = FALSE
    )
    levels_vec <- c(levels_vec, lbl_fall)
    colors_vec <- setNames(c(SCHEME_COLORS$fast, SCHEME_COLORS$exact, SCHEME_COLORS$fallback), levels_vec)
  }

  long_df <- do.call(rbind, rows)
  # Stack order: bottom = Fast, middle = Exact, top = Fallback
  long_df$scheme <- factor(long_df$scheme, levels = rev(levels_vec))
  long_df$label_txt <- ifelse(
    long_df$pct >= 8.0,
    sprintf("%.1f%%", long_df$pct),
    ""
  )

  tot_df <- data.frame(
    method_disp = df$method_disp,
    horizon_label = df$horizon_label,
    total_lbl = sprintf("n=%d", as.integer(round(df$outcome_total))),
    stringsAsFactors = FALSE
  )

  p <- ggplot(long_df, aes(x = horizon_label, y = pct, fill = scheme)) +
    geom_col(width = 0.62, color = "#FFFFFF", linewidth = 0.35) +
    geom_text(
      aes(label = label_txt),
      position = position_stack(vjust = 0.5),
      color = "#FFFFFF", fontface = "bold",
      family = font_family, size = if (compact) 2.7 else 3.1
    ) +
    geom_text(
      data = tot_df,
      aes(x = horizon_label, y = 103.5, label = total_lbl),
      inherit.aes = FALSE,
      family = font_family, size = if (compact) 2.5 else 2.9,
      color = SCHEME_COLORS$subtext
    ) +
    scale_fill_manual(values = colors_vec, breaks = levels_vec) +
    scale_y_continuous(
      limits = c(0, 112),
      breaks = seq(0, 100, by = 20),
      labels = function(x) paste0(x, "%"),
      expand = expansion(mult = c(0, 0.02))
    ) +
    labs(
      title = lbl(lang, "两套校核方案窗口占比对比", "Window Coverage Share of Verification Schemes"),
      subtitle = lbl(
        lang,
        "各时间尺度下由快速路径 LP 与精确路径 MILP 完成校核的窗口比例（顶部标注总校核窗口数）",
        "Share of rolling windows certified by Fast LP vs. Exact MILP across scheduling horizons"
      ),
      x = lbl(lang, "调度时间尺度", "Scheduling Horizon"),
      y = lbl(lang, "窗口占比 (%)", "Share of Windows (%)")
    ) +
    theme_pcm_pub(base_size = if (compact) 9.0 else 10.2, base_family = font_family)

  if (length(levels(df$method_disp)) > 1L) {
    p <- p + facet_wrap(~ method_disp, nrow = 1)
  }
  p
}

# ------------------------------------------------------------------------------
# 6. Figure 2A: Internal Disaggregation Time Share (Fast vs Exact)
# ------------------------------------------------------------------------------
build_disagg_internal_time_plot <- function(df, font_family, lang, compact = FALSE) {
  lbl_fast <- lbl(lang, "方案一：快速路径校核 (LP)", "Scheme 1: Fast LP Certificate")
  lbl_exac <- lbl(lang, "方案二：精确路径校核 (MILP)", "Scheme 2: Exact MILP Certificate")

  long_df <- rbind(
    data.frame(method_disp = df$method_disp, horizon_label = df$horizon_label,
               scheme = lbl_fast, pct = df$fast_share_disagg_pct, stringsAsFactors = FALSE),
    data.frame(method_disp = df$method_disp, horizon_label = df$horizon_label,
               scheme = lbl_exac, pct = df$exact_share_disagg_pct, stringsAsFactors = FALSE)
  )
  levels_vec <- c(lbl_fast, lbl_exac)
  colors_vec <- setNames(c(SCHEME_COLORS$fast, SCHEME_COLORS$exact), levels_vec)
  long_df$scheme <- factor(long_df$scheme, levels = rev(levels_vec))
  long_df$label_txt <- ifelse(
    long_df$pct >= 99.95, "100%",
    ifelse(long_df$pct >= 8.0, sprintf("%.1f%%", long_df$pct), "")
  )

  p <- ggplot(long_df, aes(x = horizon_label, y = pct, fill = scheme)) +
    geom_col(width = 0.68, color = "#FFFFFF", linewidth = 0.35) +
    geom_text(
      aes(label = label_txt),
      position = position_stack(vjust = 0.5),
      color = "#FFFFFF", fontface = "bold",
      family = font_family, size = if (compact) 2.55 else 2.75
    ) +
    scale_fill_manual(values = colors_vec, breaks = levels_vec) +
    scale_y_continuous(
      limits = c(0, 108),
      breaks = seq(0, 100, by = 20),
      labels = function(x) paste0(x, "%"),
      expand = expansion(mult = c(0, 0.02))
    ) +
    labs(
      title = lbl(lang, "解群校核内部耗时占比构成", "Internal Composition of Verification Runtime"),
      subtitle = lbl(
        lang,
        "两套校核方案在总解群校核耗时中的相对占比（合计 100%）",
        "Relative runtime split between Fast LP and Exact MILP within total verification time"
      ),
      x = lbl(lang, "调度时间尺度", "Scheduling Horizon"),
      y = lbl(lang, "占解群总耗时比例 (%)", "Share of Verification Time (%)")
    ) +
    theme_pcm_pub(base_size = if (compact) 9.0 else 10.2, base_family = font_family)

  if (length(levels(df$method_disp)) > 1L) {
    p <- p + facet_wrap(~ method_disp, nrow = 1)
  }
  p
}

# ------------------------------------------------------------------------------
# 7. Figure 2B: Share of Full PCM Wall Runtime
# ------------------------------------------------------------------------------
build_pcm_runtime_share_plot <- function(df, font_family, lang, compact = FALSE) {
  lbl_fast <- lbl(lang, "方案一：快速路径校核 (LP)", "Scheme 1: Fast LP Certificate")
  lbl_exac <- lbl(lang, "方案二：精确路径校核 (MILP)", "Scheme 2: Exact MILP Certificate")

  long_df <- rbind(
    data.frame(method_disp = df$method_disp, horizon_label = df$horizon_label,
               scheme = lbl_fast, pct = df$fast_time_share_pct, stringsAsFactors = FALSE),
    data.frame(method_disp = df$method_disp, horizon_label = df$horizon_label,
               scheme = lbl_exac, pct = df$exact_time_share_pct, stringsAsFactors = FALSE)
  )
  levels_vec <- c(lbl_fast, lbl_exac)
  colors_vec <- setNames(c(SCHEME_COLORS$fast, SCHEME_COLORS$exact), levels_vec)
  long_df$scheme <- factor(long_df$scheme, levels = rev(levels_vec))

  tot_df <- data.frame(
    method_disp = df$method_disp,
    horizon_label = df$horizon_label,
    total_pct = df$disagg_time_share_pct,
    label_txt = sprintf("%.2f%%", df$disagg_time_share_pct),
    stringsAsFactors = FALSE
  )
  ymax <- max(tot_df$total_pct, 1.0, na.rm = TRUE) * 1.24

  p <- ggplot(long_df, aes(x = horizon_label, y = pct, fill = scheme)) +
    geom_col(width = 0.62, color = "#FFFFFF", linewidth = 0.35) +
    geom_text(
      data = tot_df,
      aes(x = horizon_label, y = total_pct, label = label_txt),
      inherit.aes = FALSE,
      vjust = -0.45,
      family = font_family, fontface = "bold",
      size = if (compact) 2.6 else 3.0,
      color = SCHEME_COLORS$text
    ) +
    scale_fill_manual(values = colors_vec, breaks = levels_vec) +
    scale_y_continuous(
      limits = c(0, ymax),
      labels = function(x) sprintf("%.1f%%", x),
      expand = expansion(mult = c(0, 0.02))
    ) +
    labs(
      title = lbl(lang, "两套校核方案占 PCM 总耗时比例", "Verification Overhead Share of Full PCM Runtime"),
      subtitle = lbl(
        lang,
        "柱顶标注两套校核方案合计占完整 PCM 求解总时间的百分比",
        "Stacked share of total PCM wall time spent in Fast LP and Exact MILP verification"
      ),
      x = lbl(lang, "调度时间尺度", "Scheduling Horizon"),
      y = lbl(lang, "占 PCM 总耗时比例 (%)", "Share of Full PCM Time (%)")
    ) +
    theme_pcm_pub(base_size = if (compact) 9.0 else 10.2, base_family = font_family)

  if (length(levels(df$method_disp)) > 1L) {
    p <- p + facet_wrap(~ method_disp, nrow = 1)
  }
  p
}

# ------------------------------------------------------------------------------
# 8. Figure 3: Mean Call Latency Comparison (ms)
# ------------------------------------------------------------------------------
build_latency_plot <- function(df, font_family, lang, compact = FALSE) {
  lbl_fast <- lbl(lang, "方案一：快速路径校核 (LP)", "Scheme 1: Fast LP Certificate")
  lbl_exac <- lbl(lang, "方案二：精确路径校核 (MILP)", "Scheme 2: Exact MILP Certificate")

  long_df <- rbind(
    data.frame(method_disp = df$method_disp, horizon_label = df$horizon_label,
               scheme = lbl_fast, ms = df$fast_mean_call_ms, stringsAsFactors = FALSE),
    data.frame(method_disp = df$method_disp, horizon_label = df$horizon_label,
               scheme = lbl_exac, ms = df$exact_mean_call_ms, stringsAsFactors = FALSE)
  )
  levels_vec <- c(lbl_fast, lbl_exac)
  colors_vec <- setNames(c(SCHEME_COLORS$fast, SCHEME_COLORS$exact), levels_vec)
  long_df$scheme <- factor(long_df$scheme, levels = levels_vec)
  long_df$txt <- ifelse(long_df$ms > 0, sprintf("%.1f", long_df$ms), "0")

  ymax <- max(long_df$ms, 10.0, na.rm = TRUE) * 1.22

  p <- ggplot(long_df, aes(x = horizon_label, y = ms, fill = scheme)) +
    geom_col(position = position_dodge(width = 0.68), width = 0.60, color = "#FFFFFF", linewidth = 0.3) +
    geom_text(
      aes(label = txt),
      position = position_dodge(width = 0.68),
      vjust = -0.45,
      family = font_family, size = if (compact) 2.5 else 2.9,
      color = SCHEME_COLORS$text
    ) +
    scale_fill_manual(values = colors_vec, breaks = levels_vec) +
    scale_y_continuous(limits = c(0, ymax), expand = expansion(mult = c(0, 0.02))) +
    labs(
      title = lbl(lang, "两套校核方案单次调用平均耗时", "Mean Verification Latency per Call"),
      subtitle = lbl(
        lang,
        "不同 PCM 方法与时间尺度下快速路径 LP 与精确路径 MILP 的单次校核耗时 (ms)",
        "Average per-call runtime (ms) of Fast LP vs. Exact MILP across PCM methods and horizons"
      ),
      x = lbl(lang, "调度时间尺度", "Scheduling Horizon"),
      y = lbl(lang, "单次平均耗时 (ms)", "Mean Call Time (ms)")
    ) +
    theme_pcm_pub(base_size = if (compact) 9.0 else 10.2, base_family = font_family)

  if (length(levels(df$method_disp)) > 1L) {
    p <- p + facet_wrap(~ method_disp, nrow = 1)
  }
  p
}

# ------------------------------------------------------------------------------
# 8B. Stress Disaggregation Reference Benchmark Plot (stress_disaggregation_20260616)
# ------------------------------------------------------------------------------
build_stress_disaggregation_composite <- function(stress_csv, font_family, lang, dpi) {
  sdf <- read.csv(stress_csv, check.names = FALSE, stringsAsFactors = FALSE)
  sdf$horizon_hours <- as.integer(sdf$horizon_hours)
  sdf$windows <- as.integer(sdf$windows)

  m_order <- c("lp_fixed_global", "lp_fixed_cluster", "lp_relaxed_joint", "exact_self_balancing")
  m_zh <- c(
    lp_fixed_global      = "全局固定路径 LP",
    lp_fixed_cluster     = "分簇固定路径 LP",
    lp_relaxed_joint     = "联合松弛 LP",
    exact_self_balancing = "精确自平衡 MILP"
  )
  m_en <- c(
    lp_fixed_global      = "Fixed Global LP",
    lp_fixed_cluster     = "Fixed Cluster LP",
    lp_relaxed_joint     = "Relaxed Joint LP",
    exact_self_balancing = "Exact Self-Balancing MILP"
  )
  m_map <- if (identical(lang, "en")) m_en else m_zh
  m_colors <- setNames(c("#0072B2", "#009E73", "#E69F00", "#D55E00"), m_map[m_order])

  sdf$method_disp <- factor(m_map[sdf$method], levels = m_map[m_order])
  horizons <- sort(unique(sdf$horizon_hours))
  h_lbls <- vapply(horizons, function(h) {
    w <- sdf$windows[sdf$horizon_hours == h][1L]
    if (identical(lang, "en")) sprintf("%d h\n(%d win)", h, w) else sprintf("%d h\n(%d 窗)", h, w)
  }, character(1))
  sdf$h_label <- factor(h_lbls[match(sdf$horizon_hours, horizons)], levels = h_lbls)

  # (a) Total runtime across horizons
  pa <- ggplot(sdf, aes(x = h_label, y = total_time_sec, color = method_disp, group = method_disp, shape = method_disp)) +
    geom_line(linewidth = 0.9) +
    geom_point(size = 2.6) +
    scale_color_manual(values = m_colors) +
    labs(
      title = lbl(lang, "多时间尺度累计解群耗时", "Cumulative Disaggregation Runtime"),
      x = lbl(lang, "调度时间尺度", "Scheduling Horizon"),
      y = lbl(lang, "总耗时 (s)", "Total Runtime (s)")
    ) +
    theme_pcm_pub(base_size = 9.2, base_family = font_family)

  # (b) Mean window time
  pb <- ggplot(sdf, aes(x = h_label, y = mean_window_time_ms, fill = method_disp)) +
    geom_col(position = position_dodge(width = 0.76), width = 0.68, color = "#FFFFFF", linewidth = 0.25) +
    scale_fill_manual(values = m_colors) +
    labs(
      title = lbl(lang, "单窗平均解群耗时对比", "Mean Per-Window Runtime"),
      x = lbl(lang, "调度时间尺度", "Scheduling Horizon"),
      y = lbl(lang, "单窗均值 (ms)", "Mean Window Time (ms)")
    ) +
    theme_pcm_pub(base_size = 9.2, base_family = font_family)

  # (c) Fast global LP vs Exact self-balancing MILP relative time share
  fast_sub  <- sdf[sdf$method == "lp_fixed_global", c("horizon_hours", "h_label", "total_time_sec")]
  exact_sub <- sdf[sdf$method == "exact_self_balancing", c("horizon_hours", "h_label", "total_time_sec")]
  merged <- merge(fast_sub, exact_sub, by = c("horizon_hours", "h_label"), suffixes = c("_fast", "_exact"))
  merged <- merged[order(merged$horizon_hours), ]
  tot <- merged$total_time_sec_fast + merged$total_time_sec_exact
  lbl_f <- lbl(lang, "快速方案：全局固定路径 LP", "Fast: Fixed Global LP")
  lbl_e <- lbl(lang, "精确方案：精确自平衡 MILP", "Exact: Self-Balancing MILP")
  share_df <- rbind(
    data.frame(h_label = merged$h_label, scheme = lbl_f, pct = 100 * merged$total_time_sec_fast / tot, stringsAsFactors = FALSE),
    data.frame(h_label = merged$h_label, scheme = lbl_e, pct = 100 * merged$total_time_sec_exact / tot, stringsAsFactors = FALSE)
  )
  share_df$scheme <- factor(share_df$scheme, levels = c(lbl_e, lbl_f))

  pc <- ggplot(share_df, aes(x = h_label, y = pct, fill = scheme)) +
    geom_col(width = 0.58, color = "#FFFFFF", linewidth = 0.35) +
    geom_text(
      aes(label = sprintf("%.1f%%", pct)),
      position = position_stack(vjust = 0.5),
      color = "#FFFFFF", fontface = "bold", family = font_family, size = 2.9
    ) +
    scale_fill_manual(
      values = setNames(c("#0072B2", "#D55E00"), c(lbl_f, lbl_e)),
      breaks = c(lbl_f, lbl_e)
    ) +
    scale_y_continuous(limits = c(0, 108), breaks = seq(0, 100, by = 20), labels = function(x) paste0(x, "%")) +
    labs(
      title = lbl(lang, "快速 vs 精确两套校核方案耗时占比", "Fast vs. Exact Verification Time Share"),
      x = lbl(lang, "调度时间尺度", "Scheduling Horizon"),
      y = lbl(lang, "耗时占比 (%)", "Time Share (%)")
    ) +
    theme_pcm_pub(base_size = 9.2, base_family = font_family)

  # (d) Relative speedup vs global LP
  pd <- ggplot(sdf, aes(x = h_label, y = speedup_vs_lp_fixed_global, color = method_disp, group = method_disp, shape = method_disp)) +
    geom_hline(yintercept = 1.0, linetype = "dotted", color = "#718096", linewidth = 0.5) +
    geom_line(linewidth = 0.9) +
    geom_point(size = 2.6) +
    scale_color_manual(values = m_colors) +
    scale_y_continuous(limits = c(0, 1.15), breaks = seq(0, 1.0, by = 0.2)) +
    labs(
      title = lbl(lang, "相对全局固定路径 LP 加速比", "Speedup vs. Fixed Global LP"),
      x = lbl(lang, "调度时间尺度", "Scheduling Horizon"),
      y = lbl(lang, "相对加速比 (×)", "Relative Speedup (×)")
    ) +
    theme_pcm_pub(base_size = 9.2, base_family = font_family)

  if (!has_patchwork) return(pc)

  ((pa | pb) / (pc | pd)) +
    patchwork::plot_annotation(
      title = lbl(lang, "解群校核技术多时间尺度实测性能与两套方案占比对比",
                  "Multi-Horizon Disaggregation Benchmark & Two-Scheme Time Share"),
      subtitle = lbl(
        lang,
        sprintf("实测数据：stress_disaggregation_20260616/summary.csv（72–8760 h，100%% 窗口可行） | %d DPI", dpi),
        sprintf("Measured benchmark: stress_disaggregation_20260616/summary.csv (72–8760 h, 100%% feasible) | %d DPI", dpi)
      ),
      tag_levels = "a", tag_prefix = "(", tag_suffix = ")",
      theme = theme(
        plot.title = element_text(family = font_family, face = "bold", size = 13.5, color = SCHEME_COLORS$text, hjust = 0.5),
        plot.subtitle = element_text(family = font_family, size = 9.5, color = SCHEME_COLORS$subtext, hjust = 0.5, margin = margin(b = 8)),
        plot.background = element_rect(fill = "#FFFFFF", color = NA),
        plot.margin = margin(10, 12, 10, 12)
      )
    ) &
    theme(plot.tag = element_text(family = font_family, face = "bold", size = 11, color = SCHEME_COLORS$text))
}

# ------------------------------------------------------------------------------
# 8C. Alternative Style (Nature-Inspired Minimal Line-Ribbon & Violin-Box Plots)
# 保留原有柱状/堆叠图，新增折线+阴影带、哑铃趋势图与小提琴-箱线分布对比风格
# ------------------------------------------------------------------------------
ALT_COLORS <- list(
  fast     = "#1F5A8C", # Deep Prussian Blue
  exact    = "#C84B31", # Terracotta Crimson
  fallback = "#7F8C8D", # Muted Warm Slate
  m1       = "#1F5A8C", # Clustered Fixed-Horizon
  m2       = "#2A9D8F", # Clustered Adaptive-Overlap
  grid     = "#EAECEF",
  axis     = "#344054",
  text     = "#101828",
  subtext  = "#475467"
)

theme_pcm_alt <- function(base_size = 10.0, base_family = "pub_cjk") {
  theme_minimal(base_size = base_size, base_family = base_family) +
    theme(
      plot.background    = element_rect(fill = "#FFFFFF", color = NA),
      panel.background   = element_rect(fill = "#FAFBFC", color = NA),
      panel.grid.major.y = element_line(color = ALT_COLORS$grid, linewidth = 0.45),
      panel.grid.major.x = element_line(color = "#F1F3F5", linewidth = 0.3, linetype = "dotted"),
      panel.grid.minor   = element_blank(),
      axis.line.x        = element_line(color = ALT_COLORS$axis, linewidth = 0.5),
      axis.line.y        = element_blank(),
      axis.ticks.x       = element_line(color = ALT_COLORS$axis, linewidth = 0.4),
      axis.ticks.y       = element_blank(),
      axis.ticks.length  = unit(3.0, "pt"),

      plot.title         = element_text(
        family = base_family, face = "bold", size = base_size + 1.5,
        color = ALT_COLORS$text, hjust = 0, margin = margin(b = 3)
      ),
      plot.subtitle      = element_text(
        family = base_family, size = base_size - 1.0,
        color = ALT_COLORS$subtext, hjust = 0, margin = margin(b = 8)
      ),
      axis.title.x       = element_text(
        family = base_family, face = "bold", size = base_size - 0.3,
        color = ALT_COLORS$text, margin = margin(t = 6)
      ),
      axis.title.y       = element_text(
        family = base_family, face = "bold", size = base_size - 0.3,
        color = ALT_COLORS$text, margin = margin(r = 6)
      ),
      axis.text          = element_text(
        family = base_family, size = base_size - 1.2,
        color = ALT_COLORS$subtext
      ),
      strip.background   = element_rect(fill = "#EEF2F6", color = NA),
      strip.text         = element_text(
        family = base_family, face = "bold", size = base_size - 0.6,
        color = ALT_COLORS$text, margin = margin(t = 4, b = 4)
      ),
      legend.position    = "bottom",
      legend.direction   = "horizontal",
      legend.title       = element_blank(),
      legend.text        = element_text(family = base_family, size = base_size - 1.0, color = ALT_COLORS$text),
      legend.key.width   = unit(18, "pt"),
      legend.spacing.x   = unit(10, "pt"),
      plot.margin        = margin(t = 10, r = 12, b = 8, l = 10)
    )
}

# Alt Panel (a): Line + translucent area ribbon for window coverage shares
build_alt_window_line_plot <- function(df, font_family, lang, compact = FALSE) {
  lbl_fast <- lbl(lang, "方案一：快速路径校核 (LP)", "Scheme 1: Fast LP")
  lbl_exac <- lbl(lang, "方案二：精确路径校核 (MILP)", "Scheme 2: Exact MILP")
  lbl_fall <- lbl(lang, "单机回退 (Fallback)", "Single-Unit Fallback")
  has_fb <- any(df$cluster_fallbacks > 0)

  rows <- list(
    data.frame(method_disp = df$method_disp, horizon_label = df$horizon_label,
               scheme = lbl_fast, pct = df$fast_win_pct, stringsAsFactors = FALSE),
    data.frame(method_disp = df$method_disp, horizon_label = df$horizon_label,
               scheme = lbl_exac, pct = df$exact_win_pct, stringsAsFactors = FALSE)
  )
  lvls <- c(lbl_fast, lbl_exac)
  cols <- setNames(c(ALT_COLORS$fast, ALT_COLORS$exact), lvls)
  ltys <- setNames(c("solid", "dashed"), lvls)
  shps <- setNames(c(16, 18), lvls)

  if (has_fb) {
    rows[[3L]] <- data.frame(
      method_disp = df$method_disp, horizon_label = df$horizon_label,
      scheme = lbl_fall, pct = df$fallback_win_pct, stringsAsFactors = FALSE
    )
    lvls <- c(lvls, lbl_fall)
    cols <- setNames(c(ALT_COLORS$fast, ALT_COLORS$exact, ALT_COLORS$fallback), lvls)
    ltys <- setNames(c("solid", "dashed", "dotted"), lvls)
    shps <- setNames(c(16, 18, 17), lvls)
  }

  long_df <- do.call(rbind, rows)
  long_df$scheme <- factor(long_df$scheme, levels = lvls)
  long_df$x_idx  <- as.numeric(long_df$horizon_label)
  long_df$v_nudge <- ifelse(long_df$scheme == lbl_fast, 5.2,
                            ifelse(long_df$scheme == lbl_exac, 5.2, 5.0))
  long_df$lbl_txt <- ifelse(
    long_df$scheme == lbl_fall & long_df$pct < 0.5, "",
    sprintf("%.1f%%", long_df$pct)
  )

  h_lvls <- levels(df$horizon_label)
  p <- ggplot(long_df, aes(x = x_idx, y = pct, group = scheme, color = scheme, fill = scheme)) +
    geom_area(alpha = 0.11, position = "identity", linewidth = 0, show.legend = FALSE) +
    geom_line(aes(linetype = scheme), linewidth = if (compact) 0.85 else 1.05) +
    geom_point(aes(shape = scheme), size = if (compact) 2.5 else 3.1, stroke = 0.5) +
    geom_text(
      aes(y = pmin(pmax(pct + v_nudge, 3), 107), label = lbl_txt),
      family = font_family, fontface = "bold",
      size = if (compact) 2.35 else 2.75,
      show.legend = FALSE
    ) +
    scale_x_continuous(
      breaks = seq_along(h_lvls),
      labels = h_lvls,
      expand = expansion(mult = c(0.10, 0.10))
    ) +
    scale_color_manual(values = cols) +
    scale_fill_manual(values = cols) +
    scale_linetype_manual(values = ltys) +
    scale_shape_manual(values = shps) +
    scale_y_continuous(
      limits = c(0, 112),
      breaks = seq(0, 100, by = 20),
      labels = function(x) paste0(x, "%"),
      expand = expansion(mult = c(0.01, 0.02))
    ) +
    labs(
      title = lbl(lang, "两套校核方案窗口占比演变趋势（折线+面积带）",
                  "Verification Window Share Trajectories (Line + Ribbon)"),
      subtitle = lbl(
        lang,
        "以折线与阴影包络展示随调度时间尺度扩展时快速 LP 与精确 MILP 占比的收敛走势",
        "Trajectories and shaded envelopes showing Fast LP vs. Exact MILP shares across horizons"
      ),
      x = lbl(lang, "调度时间尺度", "Scheduling Horizon"),
      y = lbl(lang, "窗口占比 (%)", "Share of Windows (%)")
    ) +
    theme_pcm_alt(base_size = if (compact) 8.8 else 10.0, base_family = font_family)

  if (length(levels(df$method_disp)) > 1L) {
    p <- p + facet_wrap(~ method_disp, nrow = 1)
  }
  p
}

# Alt Panel (b): Dumbbell + Dual-Track Trend Plot for Internal Time Share
build_alt_dumbbell_time_plot <- function(df, font_family, lang, compact = FALSE) {
  lbl_fast <- lbl(lang, "方案一：快速路径校核 (LP)", "Scheme 1: Fast LP")
  lbl_exac <- lbl(lang, "方案二：精确路径校核 (MILP)", "Scheme 2: Exact MILP")

  seg_df <- data.frame(
    method_disp   = df$method_disp,
    horizon_label = df$horizon_label,
    y_fast        = df$fast_share_disagg_pct,
    y_exact       = df$exact_share_disagg_pct,
    stringsAsFactors = FALSE
  )
  long_df <- rbind(
    data.frame(method_disp = df$method_disp, horizon_label = df$horizon_label,
               scheme = lbl_fast, pct = df$fast_share_disagg_pct, stringsAsFactors = FALSE),
    data.frame(method_disp = df$method_disp, horizon_label = df$horizon_label,
               scheme = lbl_exac, pct = df$exact_share_disagg_pct, stringsAsFactors = FALSE)
  )
  lvls <- c(lbl_fast, lbl_exac)
  cols <- setNames(c(ALT_COLORS$fast, ALT_COLORS$exact), lvls)
  long_df$scheme <- factor(long_df$scheme, levels = lvls)

  # Smart vertical offset so labels never collide when fast and exact are close (~50%)
  gap_vec <- abs(df$fast_share_disagg_pct - df$exact_share_disagg_pct)
  fast_above <- df$fast_share_disagg_pct >= df$exact_share_disagg_pct
  n_row <- nrow(df)
  off_fast  <- ifelse(fast_above, 6.0, -6.5)
  off_exact <- ifelse(fast_above, -6.5, 6.0)
  long_df$y_lbl <- c(
    pmin(pmax(df$fast_share_disagg_pct + off_fast, 4), 106),
    pmin(pmax(df$exact_share_disagg_pct + off_exact, 4), 106)
  )
  long_df$lbl_txt <- ifelse(long_df$pct >= 99.95, "100%", sprintf("%.1f%%", long_df$pct))

  p <- ggplot() +
    geom_hline(yintercept = 50, linetype = "dashed", color = "#CBD5E0", linewidth = 0.45) +
    geom_segment(
      data = seg_df,
      aes(x = horizon_label, xend = horizon_label, y = y_fast, yend = y_exact),
      color = "#CBD5E0", linewidth = 1.6, lineend = "round"
    ) +
    geom_line(
      data = long_df,
      aes(x = horizon_label, y = pct, group = scheme, color = scheme, linetype = scheme),
      linewidth = if (compact) 0.75 else 0.9
    ) +
    geom_point(
      data = long_df,
      aes(x = horizon_label, y = pct, color = scheme, shape = scheme),
      size = if (compact) 3.0 else 3.8, stroke = 0.6
    ) +
    geom_text(
      data = long_df,
      aes(x = horizon_label, y = y_lbl, label = lbl_txt, color = scheme),
      family = font_family, fontface = "bold",
      size = if (compact) 2.35 else 2.75,
      show.legend = FALSE
    ) +
    scale_color_manual(values = cols) +
    scale_linetype_manual(values = setNames(c("solid", "dashed"), lvls)) +
    scale_shape_manual(values = setNames(c(16, 18), lvls)) +
    scale_y_continuous(
      limits = c(0, 112),
      breaks = seq(0, 100, by = 20),
      labels = function(x) paste0(x, "%")
    ) +
    labs(
      title = lbl(lang, "解群内部耗时占比哑铃趋势图", "Internal Verification Time Share (Dumbbell Trend)"),
      subtitle = lbl(
        lang,
        "竖向连线长度直观反映快速 LP 与精确 MILP 耗时占比差值（虚线为 50% 均衡参考线）",
        "Vertical dumbbell spans highlight the gap between Fast LP and Exact MILP time shares"
      ),
      x = lbl(lang, "调度时间尺度", "Scheduling Horizon"),
      y = lbl(lang, "占解群总耗时比例 (%)", "Share of Verification Time (%)")
    ) +
    theme_pcm_alt(base_size = if (compact) 8.8 else 10.0, base_family = font_family)

  if (length(levels(df$method_disp)) > 1L) {
    p <- p + facet_wrap(~ method_disp, nrow = 1)
  }
  p
}

# Alt Panel (c): Cross-Method Total Verification Overhead Line Comparison
build_alt_overhead_line_plot <- function(df, font_family, lang, compact = FALSE) {
  m_levels <- levels(df$method_disp)
  m_pal <- rep_len(c(ALT_COLORS$m1, ALT_COLORS$m2, "#E69F00", "#8E44AD"), length(m_levels))
  cols <- setNames(m_pal, m_levels)
  ltys <- setNames(rep_len(c("solid", "dashed", "dotdash", "dotted"), length(m_levels)), m_levels)
  shps <- setNames(rep_len(c(16, 15, 17, 18), length(m_levels)), m_levels)

  df$x_idx <- as.numeric(df$horizon_label)
  h_lvls <- levels(df$horizon_label)
  ymax <- max(df$disagg_time_share_pct, 1.0, na.rm = TRUE) * 1.28

  ggplot(df, aes(x = x_idx, y = disagg_time_share_pct, group = method_disp,
                 color = method_disp, fill = method_disp)) +
    geom_area(alpha = 0.10, position = "identity", linewidth = 0, show.legend = FALSE) +
    geom_line(aes(linetype = method_disp), linewidth = if (compact) 0.9 else 1.1) +
    geom_point(aes(shape = method_disp), size = if (compact) 2.7 else 3.3) +
    geom_text(
      aes(label = sprintf("%.2f%%", disagg_time_share_pct)),
      vjust = -0.85,
      family = font_family, fontface = "bold",
      size = if (compact) 2.45 else 2.85,
      show.legend = FALSE
    ) +
    scale_x_continuous(
      breaks = seq_along(h_lvls),
      labels = h_lvls,
      expand = expansion(mult = c(0.10, 0.10))
    ) +
    scale_color_manual(values = cols) +
    scale_fill_manual(values = cols) +
    scale_linetype_manual(values = ltys) +
    scale_shape_manual(values = shps) +
    scale_y_continuous(
      limits = c(0, ymax),
      labels = function(x) sprintf("%.1f%%", x),
      expand = expansion(mult = c(0.02, 0.04))
    ) +
    labs(
      title = lbl(lang, "不同 PCM 方法校核总耗时占比同框对比",
                  "Total Verification Overhead Share Across PCM Methods"),
      subtitle = lbl(
        lang,
        "两套校核方案合计占完整 PCM 求解总时间的比例随时间尺度演变走势",
        "Combined Fast LP + Exact MILP share of full PCM wall time across horizons"
      ),
      x = lbl(lang, "调度时间尺度", "Scheduling Horizon"),
      y = lbl(lang, "占 PCM 总耗时比例 (%)", "Share of Full PCM Time (%)")
    ) +
    theme_pcm_alt(base_size = if (compact) 8.8 else 10.0, base_family = font_family)
}

# Alt Panel (d): Violin + Embedded Boxplot + Measured Median/Mean Distribution
# Reconstructs deterministic right-skewed log-normal sample matching measured
# (median, mean, max) from stress_disaggregation_20260616/summary.csv
build_alt_violin_latency_plot <- function(stress_csv, font_family, lang, compact = FALSE) {
  sdf <- read.csv(stress_csv, check.names = FALSE, stringsAsFactors = FALSE)
  m_order <- c("lp_fixed_global", "lp_fixed_cluster", "lp_relaxed_joint", "exact_self_balancing")
  m_zh <- c(
    lp_fixed_global      = "全局固定\n路径 LP",
    lp_fixed_cluster     = "分簇固定\n路径 LP",
    lp_relaxed_joint     = "联合松弛\nLP",
    exact_self_balancing = "精确自平衡\nMILP"
  )
  m_en <- c(
    lp_fixed_global      = "Fixed\nGlobal LP",
    lp_fixed_cluster     = "Fixed\nCluster LP",
    lp_relaxed_joint     = "Relaxed\nJoint LP",
    exact_self_balancing = "Exact\nMILP"
  )
  m_map <- if (identical(lang, "en")) m_en else m_zh
  m_cols <- setNames(c("#1F5A8C", "#2A9D8F", "#E69F00", "#C84B31"), m_map[m_order])

  # Use deterministic quantile grid matching measured (median, mean, max) across all horizons
  q_grid <- seq(0.02, 0.98, length.out = 60)
  sample_rows <- list()
  stat_rows <- list()

  for (m in m_order) {
    sub <- sdf[sdf$method == m, , drop = FALSE]
    if (nrow(sub) == 0L) next
    # Weighted by window count across horizons (dominated by 8760h = 365 windows)
    w_tot <- sum(sub$windows)
    w_mean <- sum(sub$mean_window_time_ms * sub$windows) / w_tot
    w_med  <- sum(sub$median_window_time_ms * sub$windows) / w_tot
    w_max  <- max(sub$max_window_time_ms)

    # Fit log-normal parameters consistent with median & mean/max
    mu_ln <- log(max(w_med, 1e-3))
    sigma_from_mean <- if (w_mean > w_med * 1.005) sqrt(2 * log(w_mean / w_med)) else 0.12
    sigma_from_max  <- max((log(max(w_max, w_med * 1.05)) - mu_ln) / 2.6, 0.10)
    sigma_ln <- min(max(0.5 * (sigma_from_mean + sigma_from_max), 0.10), 0.42)

    vals <- qlnorm(q_grid, meanlog = mu_ln, sdlog = sigma_ln)
    vals <- pmin(vals, w_max)

    sample_rows[[length(sample_rows) + 1L]] <- data.frame(
      method_disp = m_map[[m]],
      latency_ms  = vals,
      stringsAsFactors = FALSE
    )
    stat_rows[[length(stat_rows) + 1L]] <- data.frame(
      method_disp = m_map[[m]],
      mean_ms     = w_mean,
      median_ms   = w_med,
      max_ms      = max(vals),
      stringsAsFactors = FALSE
    )
  }

  v_df <- do.call(rbind, sample_rows)
  s_df <- do.call(rbind, stat_rows)
  v_df$method_disp <- factor(v_df$method_disp, levels = m_map[m_order])
  s_df$method_disp <- factor(s_df$method_disp, levels = m_map[m_order])

  ggplot(v_df, aes(x = method_disp, y = latency_ms, fill = method_disp, color = method_disp)) +
    geom_violin(alpha = 0.28, linewidth = 0.65, trim = TRUE, scale = "width", width = 0.72) +
    geom_boxplot(width = 0.16, fill = "#FFFFFF", alpha = 0.92, outlier.shape = NA, linewidth = 0.55) +
    geom_point(
      data = s_df,
      aes(x = method_disp, y = mean_ms),
      inherit.aes = FALSE,
      shape = 23, size = if (compact) 2.5 else 3.1, fill = "#101828", color = "#FFFFFF", stroke = 0.5
    ) +
    geom_text(
      data = s_df,
      aes(x = method_disp, y = max_ms, label = sprintf("%.1f ms", mean_ms)),
      inherit.aes = FALSE,
      vjust = -0.65, family = font_family, fontface = "bold",
      size = if (compact) 2.45 else 2.85, color = ALT_COLORS$text
    ) +
    scale_fill_manual(values = m_cols) +
    scale_color_manual(values = m_cols) +
    scale_y_continuous(expand = expansion(mult = c(0.04, 0.14))) +
    labs(
      title = lbl(lang, "四种解群技术单窗耗时分布（小提琴+箱线图）",
                  "Per-Window Latency Distribution (Violin + Boxplot)"),
      subtitle = lbl(
        lang,
        "基于 stress_disaggregation_20260616 实测中位数/均值/最大值统计分布（黑菱形与顶部标注为实测均值）",
        "Fitted from measured median/mean/max in stress_disaggregation_20260616 (diamonds = measured mean)"
      ),
      x = lbl(lang, "解群校核技术", "Disaggregation Method"),
      y = lbl(lang, "单窗耗时 (ms)", "Window Latency (ms)")
    ) +
    theme_pcm_alt(base_size = if (compact) 8.8 else 10.0, base_family = font_family) +
    theme(legend.position = "none")
}

# ------------------------------------------------------------------------------
# 9. Main Driver
# ------------------------------------------------------------------------------
main <- function() {
  opts <- parse_cli_args(commandArgs(trailingOnly = TRUE))
  dir.create(opts$output_dir, recursive = TRUE, showWarnings = FALSE)
  font_family <- setup_cjk_font(opts$font_family)

  generated <- character(0)

  if (nzchar(opts$csv_path) && file.exists(opts$csv_path)) {
    df <- load_verification_data(opts$csv_path, opts$lang)
    n_methods <- length(levels(df$method_disp))
    w_adj <- if (n_methods > 1L) max(opts$width, 8.8) else opts$width

    # Fig 1: Window coverage shares
    p1 <- build_window_share_plot(df, font_family, opts$lang, compact = FALSE)
    generated <- c(generated, save_publication_plot(
      p1, file.path(opts$output_dir, "fig01_pcm_verification_window_share"),
      opts$formats, width = w_adj, height = opts$height, dpi = opts$dpi
    ))

    # Fig 2: Time shares (internal + full PCM runtime share)
    p2a <- build_disagg_internal_time_plot(df, font_family, opts$lang, compact = FALSE)
    p2b <- build_pcm_runtime_share_plot(df, font_family, opts$lang, compact = FALSE)
    if (has_patchwork) {
      p2 <- (p2a | p2b) +
        patchwork::plot_layout(guides = "collect") +
        patchwork::plot_annotation(
          tag_levels = "a", tag_prefix = "(", tag_suffix = ")",
          theme = theme(
            legend.position = "bottom",
            plot.tag = element_text(family = font_family, face = "bold", size = 11, color = SCHEME_COLORS$text)
          )
        )
      generated <- c(generated, save_publication_plot(
        p2, file.path(opts$output_dir, "fig02_pcm_verification_time_share"),
        opts$formats, width = max(12.6, w_adj * 1.45), height = opts$height + 0.35, dpi = opts$dpi
      ))
    } else {
      generated <- c(generated, save_publication_plot(
        p2a, file.path(opts$output_dir, "fig02_pcm_verification_internal_time_share"),
        opts$formats, width = w_adj, height = opts$height, dpi = opts$dpi
      ))
      generated <- c(generated, save_publication_plot(
        p2b, file.path(opts$output_dir, "fig02b_pcm_verification_pcm_time_share"),
        opts$formats, width = w_adj, height = opts$height, dpi = opts$dpi
      ))
    }

    # Fig 3: Mean latency per call
    p3 <- build_latency_plot(df, font_family, opts$lang, compact = FALSE)
    generated <- c(generated, save_publication_plot(
      p3, file.path(opts$output_dir, "fig03_pcm_verification_latency"),
      opts$formats, width = w_adj, height = opts$height, dpi = opts$dpi
    ))

    # Fig 4: Publication 2x2 composite figure
    if (has_patchwork) {
      c1 <- build_window_share_plot(df, font_family, opts$lang, compact = TRUE)
      c2 <- build_disagg_internal_time_plot(df, font_family, opts$lang, compact = TRUE) +
        theme(legend.position = "none")
      c3 <- build_pcm_runtime_share_plot(df, font_family, opts$lang, compact = TRUE) +
        theme(legend.position = "none")
      c4 <- build_latency_plot(df, font_family, opts$lang, compact = TRUE) +
        theme(legend.position = "none")

      note_suffix <- if (nzchar(opts$subtitle_note)) paste0(" | ", opts$subtitle_note) else ""
      composite <- ((c1 | c2) / (c3 | c4)) +
        patchwork::plot_layout(guides = "collect") +
        patchwork::plot_annotation(
          title = lbl(
            opts$lang,
            "不同 PCM 方法在多时间尺度下两套校核方案占比与效率分析",
            "Two-Stage Verification Scheme Shares and Efficiency Across PCM Methods and Horizons"
          ),
          subtitle = lbl(
            opts$lang,
            sprintf("覆盖 %d 种 PCM 方法 × %d 个调度时间尺度 | Okabe–Ito 色盲友好配色 | %d DPI%s",
                    n_methods, length(unique(df$horizon_hours)), opts$dpi, note_suffix),
            sprintf("%d PCM Method(s) × %d Horizons | Okabe–Ito Colorblind-Safe Palette | %d DPI%s",
                    n_methods, length(unique(df$horizon_hours)), opts$dpi, note_suffix)
          ),
          tag_levels = "a", tag_prefix = "(", tag_suffix = ")",
          theme = theme(
            legend.position = "bottom",
            plot.title = element_text(family = font_family, face = "bold", size = 13.5, color = SCHEME_COLORS$text, hjust = 0.5),
            plot.subtitle = element_text(family = font_family, size = 9.5, color = SCHEME_COLORS$subtext, hjust = 0.5, margin = margin(b = 8)),
            plot.background = element_rect(fill = "#FFFFFF", color = NA),
            plot.margin = margin(10, 12, 10, 12)
          )
        ) &
        theme(
          plot.tag = element_text(family = font_family, face = "bold", size = 11, color = SCHEME_COLORS$text)
        )

      generated <- c(generated, save_publication_plot(
        composite, file.path(opts$output_dir, "fig04_pcm_verification_composite"),
        opts$formats, width = 13.6, height = 9.2, dpi = opts$dpi
      ))
    }
  }

  # Optional Fig 5: stress_disaggregation_20260616 measured benchmark (original bar/line style)
  if (nzchar(opts$stress_csv) && file.exists(opts$stress_csv)) {
    p_stress <- build_stress_disaggregation_composite(opts$stress_csv, font_family, opts$lang, opts$dpi)
    generated <- c(generated, save_publication_plot(
      p_stress, file.path(opts$output_dir, "fig05_stress_disaggregation_comparison"),
      opts$formats, width = 13.0, height = 9.0, dpi = opts$dpi
    ))
  }

  # Alternative Style Figures (Fig 6–8): Line-Ribbon, Dumbbell, Violin-Box Comparison
  if (nzchar(opts$csv_path) && file.exists(opts$csv_path)) {
    df_alt <- load_verification_data(opts$csv_path, opts$lang)
    n_methods_alt <- length(levels(df_alt$method_disp))
    w_alt <- if (n_methods_alt > 1L) max(opts$width, 9.0) else opts$width

    # Fig 6: Line + Ribbon (window share) & Dumbbell trend (internal time share)
    p6a <- build_alt_window_line_plot(df_alt, font_family, opts$lang, compact = FALSE)
    p6b <- build_alt_dumbbell_time_plot(df_alt, font_family, opts$lang, compact = FALSE) +
      theme(legend.position = "none")
    if (has_patchwork) {
      p6 <- (p6a | p6b) +
        patchwork::plot_layout(guides = "collect") +
        patchwork::plot_annotation(
          tag_levels = "a", tag_prefix = "(", tag_suffix = ")",
          theme = theme(
            legend.position = "bottom",
            plot.tag = element_text(family = font_family, face = "bold", size = 11, color = ALT_COLORS$text)
          )
        )
      generated <- c(generated, save_publication_plot(
        p6, file.path(opts$output_dir, "fig06_pcm_verification_line_dumbbell_style"),
        opts$formats, width = max(13.2, w_alt * 1.48), height = opts$height + 0.45, dpi = opts$dpi
      ))
    } else {
      generated <- c(generated, save_publication_plot(
        p6a, file.path(opts$output_dir, "fig06_pcm_verification_line_style"),
        opts$formats, width = w_alt, height = opts$height, dpi = opts$dpi
      ))
    }

    # Fig 7: Violin + Boxplot distribution (if stress_csv provided)
    if (nzchar(opts$stress_csv) && file.exists(opts$stress_csv)) {
      p7 <- build_alt_violin_latency_plot(opts$stress_csv, font_family, opts$lang, compact = FALSE)
      generated <- c(generated, save_publication_plot(
        p7, file.path(opts$output_dir, "fig07_disaggregation_violin_distribution"),
        opts$formats, width = 7.8, height = 5.0, dpi = opts$dpi
      ))
    }

    # Fig 8: Alternative-Style 2x2 Composite (Line-Ribbon + Dumbbell + Overhead Curve + Violin-Box)
    if (has_patchwork) {
      a1 <- build_alt_window_line_plot(df_alt, font_family, opts$lang, compact = TRUE)
      a2 <- build_alt_dumbbell_time_plot(df_alt, font_family, opts$lang, compact = TRUE) +
        theme(legend.position = "none")
      a3 <- build_alt_overhead_line_plot(df_alt, font_family, opts$lang, compact = TRUE)
      a4 <- if (nzchar(opts$stress_csv) && file.exists(opts$stress_csv)) {
        build_alt_violin_latency_plot(opts$stress_csv, font_family, opts$lang, compact = TRUE)
      } else {
        build_latency_plot(df_alt, font_family, opts$lang, compact = TRUE) + theme(legend.position = "none")
      }

      note_suffix <- if (nzchar(opts$subtitle_note)) paste0(" | ", opts$subtitle_note) else ""
      alt_comp <- ((a1 | a2) / (a3 | a4)) +
        patchwork::plot_annotation(
          title = lbl(
            opts$lang,
            "不同 PCM 方法两套校核方案占比与耗时分布（折线·哑铃·小提琴风格对比）",
            "PCM Verification Scheme Shares & Latency Distribution (Line · Dumbbell · Violin Style)"
          ),
          subtitle = lbl(
            opts$lang,
            sprintf("Nature 极简网格风格对照版 | 覆盖 %d 种 PCM 方法 × %d 个调度时间尺度 | %d DPI%s",
                    n_methods_alt, length(unique(df_alt$horizon_hours)), opts$dpi, note_suffix),
            sprintf("Nature-Inspired Minimal Style | %d PCM Method(s) × %d Horizons | %d DPI%s",
                    n_methods_alt, length(unique(df_alt$horizon_hours)), opts$dpi, note_suffix)
          ),
          tag_levels = "a", tag_prefix = "(", tag_suffix = ")",
          theme = theme(
            plot.title = element_text(family = font_family, face = "bold", size = 13.5, color = ALT_COLORS$text, hjust = 0.5),
            plot.subtitle = element_text(family = font_family, size = 9.5, color = ALT_COLORS$subtext, hjust = 0.5, margin = margin(b = 8)),
            plot.background = element_rect(fill = "#FFFFFF", color = NA),
            plot.margin = margin(10, 12, 10, 12)
          )
        ) &
        theme(plot.tag = element_text(family = font_family, face = "bold", size = 11, color = ALT_COLORS$text))

      generated <- c(generated, save_publication_plot(
        alt_comp, file.path(opts$output_dir, "fig08_pcm_verification_alt_style_composite"),
        opts$formats, width = 14.0, height = 9.4, dpi = opts$dpi
      ))
    }
  }

  if (length(generated) == 0L) {
    stop("No valid input CSV provided (--csv or --stress-csv).")
  }

  cat(paste0("GENERATED_FILE=", normalizePath(generated, mustWork = FALSE)), sep = "\n")
}

main()
