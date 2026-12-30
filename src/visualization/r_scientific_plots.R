#!/usr/bin/env Rscript
# ==============================================================================
# ModuleUnitCommitmentToolkit.jl — Publication-Quality Scientific Plotting in R
# 出版级机组组合科研绘图脚本（支持中文字体嵌入、高分辨率 PNG & 矢量 PDF/SVG）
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
# 1. Command-line Argument Parsing
# ------------------------------------------------------------------------------
parse_cli_args <- function(args) {
  opts <- list(
    input_dir   = "output",
    output_dir  = file.path("output", "figures_r"),
    scenario    = 1L,
    formats     = c("pdf", "png"),
    dpi         = 600L,
    lang        = "zh",
    font_family = "auto",
    top_units   = 6L,
    width       = 7.2,
    height      = 4.6
  )

  i <- 1L
  n <- length(args)
  while (i <= n) {
    key <- args[i]
    val <- if (i < n) args[i + 1L] else NULL
    if (key == "--input-dir" && !is.null(val)) {
      opts$input_dir <- val; i <- i + 2L
    } else if (key == "--output-dir" && !is.null(val)) {
      opts$output_dir <- val; i <- i + 2L
    } else if (key == "--scenario" && !is.null(val)) {
      opts$scenario <- as.integer(val); i <- i + 2L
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
    } else if (key == "--top-units" && !is.null(val)) {
      opts$top_units <- as.integer(val); i <- i + 2L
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
# 2. CJK Font Detection & Registration (macOS / Linux / Windows)
# ------------------------------------------------------------------------------
setup_cjk_font <- function(requested = "auto") {
  family_name <- "pub_cjk"

  candidate_paths <- c(
    # macOS high-quality Chinese fonts (clean sans-serif & academic serif)
    "/System/Library/Fonts/Hiragino Sans GB.ttc",
    "/System/Library/Fonts/STHeiti Medium.ttc",
    "/System/Library/Fonts/STHeiti Light.ttc",
    "/System/Library/Fonts/Supplemental/Songti.ttc",
    "/System/Library/Fonts/PingFang.ttc",
    "/Library/Fonts/Arial Unicode.ttf",
    # Linux Noto / Source Han / WenQuanYi
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
    "/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc",
    "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc",
    "/usr/share/fonts/truetype/wqy/wqy-microhei.ttc",
    # Windows
    "C:/Windows/Fonts/msyh.ttc",
    "C:/Windows/Fonts/simsun.ttc",
    "C:/Windows/Fonts/simhei.ttf"
  )

  # Map friendly aliases to macOS/system font files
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
      if (length(existing) > 0L) {
        font_file <- existing[1L]
      }
    }

    if (!is.null(font_file)) {
      ok <- tryCatch({
        sysfonts::font_add(family = family_name, regular = font_file, bold = font_file)
        showtext::showtext_auto(enable = TRUE)
        TRUE
      }, error = function(e) FALSE)
      if (ok) {
        message(sprintf("[RPlot] Registered CJK font '%s' from: %s", family_name, font_file))
        return(family_name)
      }
    }
  }

  # Fallback to system device family name
  if (!identical(requested, "auto") && nzchar(requested)) {
    return(requested)
  }
  if (Sys.info()[["sysname"]] == "Darwin") {
    return("Hiragino Sans GB")
  }
  return("sans")
}

# ------------------------------------------------------------------------------
# 3. Publication-Grade Academic Theme & Color Palettes
# ------------------------------------------------------------------------------
PUB_COLORS <- list(
  thermal        = "#2B5B84", # Deep ocean blue
  wind           = "#2A9D8F", # Teal emerald
  bess_discharge = "#E9C46A", # Warm amber gold
  bess_charge    = "#7FA6C9", # Soft slate blue
  load_shed      = "#D64541", # Crimson alert
  wind_spill     = "#E76F51", # Burnt coral
  load_line      = "#1B263B", # Midnight charcoal
  reserve_up     = "#2B5B84", # Deep ocean blue
  reserve_down   = "#E76F51", # Burnt coral
  unit_on        = "#2B5B84", # Active unit fill
  unit_off       = "#F1F3F6", # Inactive unit fill
  accent_teal    = "#2A9D8F",
  grid_major     = "#E2E6EC",
  border_dark    = "#2B3440",
  text_primary   = "#1A202C",
  text_secondary = "#4A5568"
)

# Colorblind-friendly discrete palette (Okabe-Ito / NPG inspired)
DISPATCH_PALETTE <- c(
  "#2B5B84", "#2A9D8F", "#E9C46A", "#E76F51",
  "#6C5B7B", "#4EA8DE", "#A0AEC0"
)

theme_pub_scientific <- function(base_size = 10.5, base_family = "pub_cjk") {
  theme_bw(base_size = base_size, base_family = base_family) +
    theme(
      # Canvas & panel
      plot.background   = element_rect(fill = "#FFFFFF", color = NA),
      panel.background  = element_rect(fill = "#FFFFFF", color = NA),
      panel.border      = element_rect(color = PUB_COLORS$border_dark, fill = NA, linewidth = 0.65),
      panel.grid.major  = element_line(color = PUB_COLORS$grid_major, linewidth = 0.35, linetype = "dashed"),
      panel.grid.minor  = element_blank(),

      # Typography
      plot.title        = element_text(
        family = base_family, face = "bold", size = base_size + 2.0,
        color = PUB_COLORS$text_primary, hjust = 0, margin = margin(b = 4)
      ),
      plot.subtitle     = element_text(
        family = base_family, size = base_size - 0.8,
        color = PUB_COLORS$text_secondary, hjust = 0, margin = margin(b = 8)
      ),
      plot.caption      = element_text(
        family = base_family, size = base_size - 2.0,
        color = "#718096", hjust = 1, margin = margin(t = 6)
      ),
      axis.title.x      = element_text(
        family = base_family, face = "bold", size = base_size,
        color = PUB_COLORS$text_primary, margin = margin(t = 6)
      ),
      axis.title.y      = element_text(
        family = base_family, face = "bold", size = base_size,
        color = PUB_COLORS$text_primary, margin = margin(r = 6)
      ),
      axis.text         = element_text(
        family = base_family, size = base_size - 1.2,
        color = PUB_COLORS$text_secondary
      ),
      axis.ticks        = element_line(color = PUB_COLORS$border_dark, linewidth = 0.45),
      axis.ticks.length = unit(3.0, "pt"),

      # Legend
      legend.position   = "bottom",
      legend.direction  = "horizontal",
      legend.box        = "horizontal",
      legend.background = element_rect(fill = "transparent", color = NA),
      legend.key        = element_rect(fill = "transparent", color = NA),
      legend.key.size   = unit(10, "pt"),
      legend.title      = element_text(family = base_family, face = "bold", size = base_size - 1.0),
      legend.text       = element_text(family = base_family, size = base_size - 1.2, color = PUB_COLORS$text_primary),
      legend.margin     = margin(t = 2, b = 0),
      legend.spacing.x  = unit(8, "pt"),

      # Strip & margins
      strip.background  = element_rect(fill = "#F7F9FC", color = PUB_COLORS$border_dark, linewidth = 0.5),
      strip.text        = element_text(family = base_family, face = "bold", size = base_size - 0.5, color = PUB_COLORS$text_primary),
      plot.margin       = margin(t = 10, r = 12, b = 8, l = 10)
    )
}

# Bilingual label helper
lbl <- function(lang, zh, en) {
  if (identical(lang, "en")) en else zh
}

# Smart time-axis breaks
time_breaks <- function(t_vec) {
  t_max <- max(t_vec, na.rm = TRUE)
  if (t_max <= 12) return(seq(1, t_max, by = 1))
  if (t_max <= 24) return(c(1, seq(4, t_max, by = 4)))
  if (t_max <= 48) return(c(1, seq(6, t_max, by = 6)))
  if (t_max <= 96) return(c(1, seq(12, t_max, by = 12)))
  pretty(t_vec, n = 8)
}

# ------------------------------------------------------------------------------
# 4. High-Resolution Multi-Format Export Helper
# ------------------------------------------------------------------------------
save_publication_plot <- function(plot_obj, base_path, formats, width, height, dpi) {
  saved <- character(0)
  for (fmt in formats) {
    out_file <- paste0(base_path, ".", fmt)
    if (fmt == "pdf") {
      if (has_showtext) showtext::showtext_opts(dpi = 72)
      dev_fun <- if (capabilities("cairo")) grDevices::cairo_pdf else grDevices::pdf
      ggsave(
        filename = out_file, plot = plot_obj, device = dev_fun,
        width = width, height = height, units = "in", bg = "#FFFFFF"
      )
      saved <- c(saved, out_file)
    } else if (fmt == "png") {
      if (has_showtext) showtext::showtext_opts(dpi = dpi)
      ggsave(
        filename = out_file, plot = plot_obj, device = "png",
        width = width, height = height, units = "in", dpi = dpi, bg = "#FFFFFF"
      )
      saved <- c(saved, out_file)
    } else if (fmt == "svg") {
      if (has_showtext) showtext::showtext_opts(dpi = 96)
      if (requireNamespace("svglite", quietly = TRUE)) {
        ggsave(
          filename = out_file, plot = plot_obj, device = svglite::svglite,
          width = width, height = height, units = "in", bg = "#FFFFFF"
        )
        saved <- c(saved, out_file)
      } else if (capabilities("cairo")) {
        ggsave(
          filename = out_file, plot = plot_obj, device = grDevices::svg,
          width = width, height = height, units = "in", bg = "#FFFFFF"
        )
        saved <- c(saved, out_file)
      } else {
        warning("SVG export skipped: neither svglite nor cairo svg device available.")
      }
    } else if (fmt == "tiff" || fmt == "tif") {
      if (has_showtext) showtext::showtext_opts(dpi = dpi)
      ggsave(
        filename = out_file, plot = plot_obj, device = "tiff",
        width = width, height = height, units = "in", dpi = dpi,
        compression = "lzw", bg = "#FFFFFF"
      )
      saved <- c(saved, out_file)
    }
  }
  saved
}

# ------------------------------------------------------------------------------
# 5. Figure 1: System Active Power Balance (Stacked Area + Load Trajectory)
# ------------------------------------------------------------------------------
build_power_balance_plot <- function(csv_path, scenario_id, font_family, lang, compact = FALSE) {
  df <- read.csv(csv_path, check.names = FALSE, stringsAsFactors = FALSE)
  if ("scenario" %in% names(df)) {
    available_sc <- sort(unique(df$scenario))
    if (!(scenario_id %in% available_sc)) scenario_id <- available_sc[1L]
    df <- df[df$scenario == scenario_id, , drop = FALSE]
  }
  df <- df[order(df$time), , drop = FALSE]

  # Ensure optional columns exist
  get_col <- function(name) {
    if (name %in% names(df)) as.numeric(df[[name]]) else rep(0.0, nrow(df))
  }

  t_vec     <- as.numeric(df$time)
  thermal   <- pmax(get_col("thermal_generation"), 0)
  wind      <- pmax(get_col("wind_generation"), 0)
  bess_dis  <- pmax(get_col("bess_discharge"), 0)
  load_shed <- pmax(get_col("load_shed"), 0)
  bess_chg  <- pmax(get_col("bess_charge"), 0)
  wind_spl  <- pmax(get_col("wind_spill"), 0)
  served    <- get_col("served_load") + get_col("data_center_load")

  # Positive supply layers (keep only active layers or always keep thermal & wind)
  pos_defs <- list(
    list(key = "thermal",   label = lbl(lang, "火电机组出力", "Thermal Generation"),  vals = thermal,   color = PUB_COLORS$thermal,        always = TRUE),
    list(key = "wind",      label = lbl(lang, "风电机组出力", "Wind Generation"),     vals = wind,      color = PUB_COLORS$wind,           always = TRUE),
    list(key = "bess_dis",  label = lbl(lang, "储能放电功率", "BESS Discharge"),      vals = bess_dis,  color = PUB_COLORS$bess_discharge, always = FALSE),
    list(key = "load_shed", label = lbl(lang, "切负荷功率",   "Load Shedding"),       vals = load_shed, color = PUB_COLORS$load_shed,      always = FALSE)
  )

  active_pos <- Filter(function(x) x$always || any(x$vals > 1e-6), pos_defs)
  pos_rows <- list()
  cum_prev <- rep(0.0, length(t_vec))
  for (item in active_pos) {
    cum_next <- cum_prev + item$vals
    pos_rows[[length(pos_rows) + 1L]] <- data.frame(
      time   = t_vec,
      ymin   = cum_prev,
      ymax   = cum_next,
      source = item$label,
      stringsAsFactors = FALSE
    )
    cum_prev <- cum_next
  }
  pos_df <- do.call(rbind, pos_rows)

  # Negative layers (BESS charging, wind curtailment shown cleanly below 0 if present)
  neg_defs <- list(
    list(key = "bess_chg", label = lbl(lang, "储能充电功率", "BESS Charge"),      vals = bess_chg, color = PUB_COLORS$bess_charge),
    list(key = "wind_spl", label = lbl(lang, "弃风功率",     "Wind Curtailment"), vals = wind_spl, color = PUB_COLORS$wind_spill)
  )
  active_neg <- Filter(function(x) any(x$vals > 1e-6), neg_defs)
  neg_df <- NULL
  if (length(active_neg) > 0L) {
    neg_rows <- list()
    cum_neg <- rep(0.0, length(t_vec))
    for (item in active_neg) {
      next_neg <- cum_neg - item$vals
      neg_rows[[length(neg_rows) + 1L]] <- data.frame(
        time   = t_vec,
        ymin   = next_neg,
        ymax   = cum_neg,
        source = item$label,
        stringsAsFactors = FALSE
      )
      cum_neg <- next_neg
    }
    neg_df <- do.call(rbind, neg_rows)
  }

  fill_levels <- c(
    vapply(active_pos, function(x) x$label, character(1)),
    vapply(active_neg, function(x) x$label, character(1))
  )
  fill_colors <- setNames(
    c(
      vapply(active_pos, function(x) x$color, character(1)),
      vapply(active_neg, function(x) x$color, character(1))
    ),
    fill_levels
  )

  pos_df$source <- factor(pos_df$source, levels = fill_levels)
  if (!is.null(neg_df)) neg_df$source <- factor(neg_df$source, levels = fill_levels)

  load_label <- lbl(lang, "系统总负荷需求", "Total Load Demand")
  load_df <- data.frame(time = t_vec, load = served, series = load_label, stringsAsFactors = FALSE)

  peak_load <- max(served, na.rm = TRUE)
  wind_share <- if (sum(thermal + wind) > 0) 100 * sum(wind) / sum(thermal + wind) else 0

  p <- ggplot() +
    geom_ribbon(
      data = pos_df,
      aes(x = time, ymin = ymin, ymax = ymax, fill = source),
      alpha = 0.88, color = "#FFFFFF", linewidth = 0.18
    )

  if (!is.null(neg_df)) {
    p <- p +
      geom_ribbon(
        data = neg_df,
        aes(x = time, ymin = ymin, ymax = ymax, fill = source),
        alpha = 0.85, color = "#FFFFFF", linewidth = 0.18
      ) +
      geom_hline(yintercept = 0, color = PUB_COLORS$border_dark, linewidth = 0.45)
  }

  p <- p +
    geom_line(
      data = load_df,
      aes(x = time, y = load, color = series),
      linewidth = if (compact) 0.75 else 0.95
    ) +
    geom_point(
      data = load_df,
      aes(x = time, y = load, color = series),
      size = if (compact) 1.0 else 1.45, shape = 16
    ) +
    scale_fill_manual(values = fill_colors, name = NULL) +
    scale_color_manual(values = setNames(PUB_COLORS$load_line, load_label), name = NULL) +
    scale_x_continuous(
      breaks = time_breaks(t_vec),
      expand = expansion(mult = c(0.015, 0.015))
    ) +
    scale_y_continuous(
      labels = label_number(accuracy = 0.1),
      expand = expansion(mult = c(0.04, 0.08))
    ) +
    labs(
      title = lbl(lang, "系统有功功率平衡时序调度结果", "System Active Power Balance Dispatch"),
      subtitle = lbl(
        lang,
        sprintf("场景 %d | 调度周期 %d 时段 | 峰值负荷 %.2f p.u. | 风电电量占比 %.1f%%",
                scenario_id, length(t_vec), peak_load, wind_share),
        sprintf("Scenario %d | %d Periods | Peak Load %.2f p.u. | Wind Share %.1f%%",
                scenario_id, length(t_vec), peak_load, wind_share)
      ),
      x = lbl(lang, "调度时段 t (h)", "Time Period t (h)"),
      y = lbl(lang, "有功功率 (p.u.)", "Active Power (p.u.)")
    ) +
    guides(
      fill  = guide_legend(order = 1, nrow = 1, override.aes = list(alpha = 0.92)),
      color = guide_legend(order = 2, nrow = 1)
    ) +
    theme_pub_scientific(base_size = if (compact) 9.0 else 10.5, base_family = font_family)

  p
}

# ------------------------------------------------------------------------------
# 6. Figure 2: Unit Commitment Status Heatmap + Online Unit Count
# ------------------------------------------------------------------------------
build_commitment_plot <- function(csv_path, font_family, lang, compact = FALSE) {
  df <- read.csv(csv_path, check.names = FALSE, stringsAsFactors = FALSE)
  t_vec <- as.numeric(df$time)
  unit_cols <- setdiff(names(df), "time")
  mat <- as.matrix(df[, unit_cols, drop = FALSE])
  mat_bin <- ifelse(mat >= 0.5, 1L, 0L)
  total_units <- ncol(mat_bin)

  # Online unit count per period
  online_cnt <- rowSums(mat_bin)
  on_hours   <- colSums(mat_bin)

  # Keep units that were committed at least once (if all off, show first 12)
  active_idx <- which(on_hours > 0L)
  if (length(active_idx) == 0L) {
    active_idx <- seq_len(min(12L, total_units))
  } else {
    # Sort by total online hours descending, then unit index
    active_idx <- active_idx[order(-on_hours[active_idx], active_idx)]
  }

  unit_labels <- gsub("^unit_([0-9]+)_commitment$", "G\\1", unit_cols[active_idx])
  sub_mat <- mat_bin[, active_idx, drop = FALSE]

  # Long-format data frame using base R
  grid_df <- data.frame(
    time   = rep(t_vec, times = length(active_idx)),
    unit   = rep(unit_labels, each = length(t_vec)),
    status = as.vector(sub_mat),
    stringsAsFactors = FALSE
  )
  grid_df$unit <- factor(grid_df$unit, levels = rev(unit_labels))
  status_on  <- lbl(lang, "开机运行 (ON)", "Committed (ON)")
  status_off <- lbl(lang, "停机备用 (OFF)", "Offline (OFF)")
  grid_df$status_label <- factor(
    ifelse(grid_df$status == 1L, status_on, status_off),
    levels = c(status_on, status_off)
  )

  # Sparse Y-axis ticks when many units are active to prevent label overlap
  n_active <- length(active_idx)
  y_levels <- rev(unit_labels)
  step_y <- if (compact) {
    if (n_active > 40L) 6L else if (n_active > 24L) 4L else if (n_active > 16L) 2L else 1L
  } else {
    if (n_active > 40L) 3L else if (n_active > 28L) 2L else 1L
  }
  keep_idx <- unique(c(seq(1L, n_active, by = step_y), n_active))
  y_breaks <- y_levels[keep_idx]

  p_heat <- ggplot(grid_df, aes(x = time, y = unit, fill = status_label)) +
    geom_tile(color = "#FFFFFF", linewidth = if (n_active > 36L) 0.16 else 0.28) +
    scale_fill_manual(
      values = setNames(c(PUB_COLORS$unit_on, PUB_COLORS$unit_off), c(status_on, status_off)),
      name = NULL
    ) +
    scale_x_continuous(
      breaks = time_breaks(t_vec),
      expand = expansion(mult = c(0.008, 0.008))
    ) +
    scale_y_discrete(breaks = y_breaks) +
    labs(
      title = if (compact) lbl(lang, "活跃火电机组启停状态矩阵", "Active Thermal Unit Commitment Matrix") else NULL,
      subtitle = if (compact) lbl(
        lang,
        sprintf("共 %d 台机组，其中 %d 台参与运行（按运行时长排序）", total_units, length(active_idx)),
        sprintf("%d of %d thermal units active (sorted by online hours)", length(active_idx), total_units)
      ) else NULL,
      x = lbl(lang, "调度时段 t (h)", "Time Period t (h)"),
      y = lbl(lang, "火电机组编号", "Thermal Unit ID")
    ) +
    theme_pub_scientific(base_size = if (compact) 8.8 else 10.2, base_family = font_family) +
    theme(
      panel.grid.major = element_blank(),
      axis.text.y = element_text(size = if (compact) 7.5 else 8.0)
    )

  if (compact || !has_patchwork) {
    if (!compact) {
      p_heat <- p_heat + labs(
        title = lbl(lang, "火电机组启停组合状态热力图", "Thermal Unit Commitment Schedule"),
        subtitle = lbl(
          lang,
          sprintf("系统共 %d 台火电机组，周期内 %d 台参与启停调度（按在线时长降序排列）", total_units, length(active_idx)),
          sprintf("%d of %d thermal units active across horizon (sorted by online hours)", length(active_idx), total_units)
        )
      )
    }
    return(p_heat)
  }

  # Top panel: total online units step curve
  cnt_df <- data.frame(time = t_vec, online = online_cnt)
  p_top <- ggplot(cnt_df, aes(x = time, y = online)) +
    geom_area(fill = PUB_COLORS$accent_teal, alpha = 0.22) +
    geom_step(color = PUB_COLORS$accent_teal, linewidth = 0.85, direction = "mid") +
    geom_point(color = PUB_COLORS$accent_teal, size = 1.1) +
    scale_x_continuous(
      breaks = time_breaks(t_vec),
      expand = expansion(mult = c(0.008, 0.008))
    ) +
    scale_y_continuous(
      breaks = pretty_breaks(n = 4),
      expand = expansion(mult = c(0.05, 0.14))
    ) +
    labs(
      title = lbl(lang, "火电机组启停组合与在线台数演变", "Thermal Unit Commitment & Online Fleet Count"),
      subtitle = lbl(
        lang,
        sprintf("系统共 %d 台火电机组，周期内 %d 台参与运行 | 最高同时在线 %d 台，最低 %d 台",
                total_units, length(active_idx), max(online_cnt), min(online_cnt)),
        sprintf("%d of %d units active | Peak online: %d, Min online: %d",
                length(active_idx), total_units, max(online_cnt), min(online_cnt))
      ),
      x = NULL,
      y = lbl(lang, "在线台数", "Online Units")
    ) +
    theme_pub_scientific(base_size = 10.2, base_family = font_family) +
    theme(
      axis.text.x  = element_blank(),
      axis.ticks.x = element_blank(),
      plot.margin  = margin(t = 10, r = 12, b = 2, l = 10)
    )

  p_heat <- p_heat + theme(plot.margin = margin(t = 2, r = 12, b = 8, l = 10))
  patchwork::wrap_plots(p_top, p_heat, ncol = 1, heights = c(0.32, 0.68))
}

# ------------------------------------------------------------------------------
# 7. Figure 3: Scheduling Cost Breakdown (Horizontal Ranked Bar Chart)
# ------------------------------------------------------------------------------
build_cost_breakdown_plot <- function(csv_path, font_family, lang, compact = FALSE) {
  df <- read.csv(csv_path, check.names = FALSE, stringsAsFactors = FALSE)
  df$value <- as.numeric(df$value)

  total_row <- df[df$component == "total_cost", , drop = FALSE]
  comp_df   <- df[df$component != "total_cost", , drop = FALSE]
  total_val <- if (nrow(total_row) > 0L) total_row$value[1L] else sum(comp_df$value, na.rm = TRUE)

  # Keep positive cost components
  comp_df <- comp_df[comp_df$value > 1e-6, , drop = FALSE]
  if (nrow(comp_df) == 0L) {
    comp_df <- df[df$component != "total_cost", , drop = FALSE]
  }

  label_map_zh <- c(
    no_load_cost          = "空载运行成本",
    variable_fuel_cost    = "可变燃料成本",
    wind_curtailment_cost = "弃风惩罚成本",
    load_curtailment_cost = "切负荷惩罚成本",
    startup_cost          = "机组启动成本",
    shutdown_cost         = "机组停机成本",
    reserve_up_cost       = "上调备用成本",
    reserve_down_cost     = "下调备用成本"
  )
  label_map_en <- c(
    no_load_cost          = "No-Load Cost",
    variable_fuel_cost    = "Variable Fuel Cost",
    wind_curtailment_cost = "Wind Curtailment",
    load_curtailment_cost = "Load Shedding",
    startup_cost          = "Startup Cost",
    shutdown_cost         = "Shutdown Cost",
    reserve_up_cost       = "Up-Reserve Cost",
    reserve_down_cost     = "Down-Reserve Cost"
  )
  lmap <- if (identical(lang, "en")) label_map_en else label_map_zh
  comp_df$label <- ifelse(comp_df$component %in% names(lmap), lmap[comp_df$component], comp_df$component)

  # Smart scaling unit
  use_wan <- (!identical(lang, "en")) && (max(comp_df$value, na.rm = TRUE) >= 1e5)
  use_k   <- identical(lang, "en") && (max(comp_df$value, na.rm = TRUE) >= 1e4)
  scale_div <- if (use_wan) 1e4 else if (use_k) 1e3 else 1.0
  unit_str  <- if (use_wan) "万元" else if (use_k) "k$" else lbl(lang, "元", "$")

  comp_df$scaled <- comp_df$value / scale_div
  comp_df$share  <- if (total_val > 0) 100 * comp_df$value / total_val else 0
  comp_df <- comp_df[order(comp_df$scaled), , drop = FALSE]
  comp_df$label <- factor(comp_df$label, levels = comp_df$label)

  comp_df$text_anno <- ifelse(
    comp_df$share >= 0.1,
    sprintf("%.2f %s (%.2f%%)", comp_df$scaled, unit_str, comp_df$share),
    sprintf("%.3f %s (<0.1%%)", comp_df$scaled, unit_str)
  )

  # Highlight top cost drivers with deeper blue, minor components with muted teal/slate
  n_bars <- nrow(comp_df)
  bar_fills <- rev(colorRampPalette(c("#2B5B84", "#3E7FA6", "#649BB8", "#94B8CE"))(n_bars))

  total_str <- if (use_wan) {
    sprintf("%.2f 万元", total_val / 1e4)
  } else if (use_k) {
    sprintf("$%.2fk", total_val / 1e3)
  } else {
    sprintf("%.2f", total_val)
  }

  ggplot(comp_df, aes(x = label, y = scaled, fill = label)) +
    geom_col(width = 0.62, color = "#FFFFFF", linewidth = 0.3, show.legend = FALSE) +
    geom_text(
      aes(label = text_anno),
      hjust = -0.06,
      family = font_family,
      size = if (compact) 2.75 else 3.25,
      color = PUB_COLORS$text_primary
    ) +
    coord_flip(clip = "off") +
    scale_fill_manual(values = setNames(bar_fills, levels(comp_df$label))) +
    scale_y_continuous(
      labels = label_number(accuracy = 0.1),
      expand = expansion(mult = c(0, 0.36))
    ) +
    labs(
      title = lbl(lang, "机组组合调度成本构成分析", "Unit Commitment Cost Breakdown"),
      subtitle = lbl(
        lang,
        sprintf("系统总运行成本：%s（仅展示非零成本项，按金额降序排列）", total_str),
        sprintf("Total Operating Cost: %s (non-zero components ranked)", total_str)
      ),
      x = NULL,
      y = lbl(lang, sprintf("成本金额 (%s)", unit_str), sprintf("Cost (%s)", unit_str))
    ) +
    theme_pub_scientific(base_size = if (compact) 9.0 else 10.5, base_family = font_family) +
    theme(
      panel.grid.major.y = element_blank(),
      plot.margin = margin(t = 10, r = 20, b = 8, l = 10)
    )
}

# ------------------------------------------------------------------------------
# 8. Figure 4: Spinning Reserve & Top-K Thermal Dispatch Profiles
# ------------------------------------------------------------------------------
build_reserve_plot <- function(csv_path, scenario_id, font_family, lang, compact = FALSE) {
  df <- read.csv(csv_path, check.names = FALSE, stringsAsFactors = FALSE)
  if ("scenario" %in% names(df)) {
    available_sc <- sort(unique(df$scenario))
    if (!(scenario_id %in% available_sc)) scenario_id <- available_sc[1L]
    df <- df[df$scenario == scenario_id, , drop = FALSE]
  }

  agg_up   <- tapply(as.numeric(df$reserve_up),   df$time, sum, na.rm = TRUE)
  agg_down <- tapply(as.numeric(df$reserve_down), df$time, sum, na.rm = TRUE)
  t_vec    <- as.numeric(names(agg_up))
  ord      <- order(t_vec)
  t_vec    <- t_vec[ord]
  up_vec   <- as.numeric(agg_up)[ord]
  down_vec <- as.numeric(agg_down)[ord]

  lbl_up   <- lbl(lang, "上调旋转备用", "Upward Spinning Reserve")
  lbl_down <- lbl(lang, "下调旋转备用", "Downward Spinning Reserve")

  res_df <- data.frame(
    time  = c(t_vec, t_vec),
    value = c(up_vec, down_vec),
    type  = factor(c(rep(lbl_up, length(t_vec)), rep(lbl_down, length(t_vec))),
                   levels = c(lbl_up, lbl_down)),
    stringsAsFactors = FALSE
  )

  ggplot(res_df, aes(x = time, y = value, color = type, fill = type)) +
    geom_area(position = "identity", alpha = 0.22, linewidth = 0) +
    geom_line(linewidth = if (compact) 0.75 else 0.95) +
    geom_point(size = if (compact) 1.0 else 1.45, shape = 16) +
    scale_color_manual(values = setNames(c(PUB_COLORS$reserve_up, PUB_COLORS$reserve_down), c(lbl_up, lbl_down)), name = NULL) +
    scale_fill_manual(values = setNames(c(PUB_COLORS$reserve_up, PUB_COLORS$reserve_down), c(lbl_up, lbl_down)), name = NULL) +
    scale_x_continuous(breaks = time_breaks(t_vec), expand = expansion(mult = c(0.015, 0.015))) +
    scale_y_continuous(labels = label_number(accuracy = 0.1), expand = expansion(mult = c(0.02, 0.12))) +
    labs(
      title = lbl(lang, "系统旋转备用容量时序变化", "System Spinning Reserve Trajectory"),
      subtitle = lbl(
        lang,
        sprintf("场景 %d | 上调备用均值 %.2f p.u. | 下调备用均值 %.2f p.u.",
                scenario_id, mean(up_vec), mean(down_vec)),
        sprintf("Scenario %d | Mean Up: %.2f p.u. | Mean Down: %.2f p.u.",
                scenario_id, mean(up_vec), mean(down_vec))
      ),
      x = lbl(lang, "调度时段 t (h)", "Time Period t (h)"),
      y = lbl(lang, "旋转备用容量 (p.u.)", "Spinning Reserve (p.u.)")
    ) +
    theme_pub_scientific(base_size = if (compact) 9.0 else 10.5, base_family = font_family)
}

build_top_dispatch_plot <- function(csv_path, scenario_id, top_k, font_family, lang, compact = FALSE) {
  df <- read.csv(csv_path, check.names = FALSE, stringsAsFactors = FALSE)
  if ("scenario" %in% names(df)) {
    available_sc <- sort(unique(df$scenario))
    if (!(scenario_id %in% available_sc)) scenario_id <- available_sc[1L]
    df <- df[df$scenario == scenario_id, , drop = FALSE]
  }
  df <- df[order(df$time), , drop = FALSE]
  t_vec <- as.numeric(df$time)
  unit_cols <- setdiff(names(df), c("scenario", "time"))
  mat <- as.matrix(df[, unit_cols, drop = FALSE])
  totals <- colSums(mat, na.rm = TRUE)
  ord <- order(-totals)
  k <- min(as.integer(top_k), sum(totals > 1e-6))
  if (k == 0L) k <- min(as.integer(top_k), ncol(mat))

  top_idx   <- ord[seq_len(k)]
  other_idx <- setdiff(seq_len(ncol(mat)), top_idx)

  top_names <- gsub("^unit_([0-9]+)_dispatch$", "G\\1", unit_cols[top_idx])
  rows <- list()
  cum_prev <- rep(0.0, length(t_vec))

  for (j in seq_along(top_idx)) {
    vals <- pmax(as.numeric(mat[, top_idx[j]]), 0)
    cum_next <- cum_prev + vals
    rows[[length(rows) + 1L]] <- data.frame(
      time = t_vec, ymin = cum_prev, ymax = cum_next,
      group = top_names[j], stringsAsFactors = FALSE
    )
    cum_prev <- cum_next
  }

  other_label <- lbl(lang, "其余机组汇总", "Other Units")
  group_levels <- top_names
  if (length(other_idx) > 0L) {
    other_vals <- pmax(rowSums(mat[, other_idx, drop = FALSE], na.rm = TRUE), 0)
    if (any(other_vals > 1e-6)) {
      cum_next <- cum_prev + other_vals
      rows[[length(rows) + 1L]] <- data.frame(
        time = t_vec, ymin = cum_prev, ymax = cum_next,
        group = other_label, stringsAsFactors = FALSE
      )
      group_levels <- c(group_levels, other_label)
    }
  }

  disp_df <- do.call(rbind, rows)
  disp_df$group <- factor(disp_df$group, levels = group_levels)
  pal <- rep_len(DISPATCH_PALETTE, length(group_levels))
  if (other_label %in% group_levels) {
    pal[length(pal)] <- "#CBD5E0"
  }

  ggplot(disp_df, aes(x = time, ymin = ymin, ymax = ymax, fill = group)) +
    geom_ribbon(alpha = 0.90, color = "#FFFFFF", linewidth = 0.16) +
    scale_fill_manual(values = setNames(pal, group_levels), name = NULL) +
    scale_x_continuous(breaks = time_breaks(t_vec), expand = expansion(mult = c(0.015, 0.015))) +
    scale_y_continuous(labels = label_number(accuracy = 0.1), expand = expansion(mult = c(0.02, 0.08))) +
    labs(
      title = lbl(lang, sprintf("主力火电机组 (Top-%d) 出力贡献分布", k), sprintf("Top-%d Thermal Units Dispatch Contribution", k)),
      subtitle = lbl(
        lang,
        sprintf("场景 %d | 按周期累计发电量筛选前 %d 台主力机组", scenario_id, k),
        sprintf("Scenario %d | Top %d generators ranked by cumulative energy", scenario_id, k)
      ),
      x = lbl(lang, "调度时段 t (h)", "Time Period t (h)"),
      y = lbl(lang, "火电出力 (p.u.)", "Thermal Output (p.u.)")
    ) +
    guides(fill = guide_legend(nrow = 1)) +
    theme_pub_scientific(base_size = if (compact) 9.0 else 10.5, base_family = font_family)
}

# ------------------------------------------------------------------------------
# 9. Main Driver
# ------------------------------------------------------------------------------
main <- function() {
  opts <- parse_cli_args(commandArgs(trailingOnly = TRUE))
  dir.create(opts$output_dir, recursive = TRUE, showWarnings = FALSE)
  font_family <- setup_cjk_font(opts$font_family)

  pb_csv   <- file.path(opts$input_dir, "power_balance_summary.csv")
  uc_csv   <- file.path(opts$input_dir, "unit_commitment_status.csv")
  cost_csv <- file.path(opts$input_dir, "schedule_cost_summary.csv")
  res_csv  <- file.path(opts$input_dir, "reserve_schedule.csv")
  disp_csv <- file.path(opts$input_dir, "generator_dispatch.csv")

  generated_files <- character(0)
  panel_plots <- list()

  if (file.exists(pb_csv)) {
    p1 <- build_power_balance_plot(pb_csv, opts$scenario, font_family, opts$lang, compact = FALSE)
    generated_files <- c(generated_files, save_publication_plot(
      p1, file.path(opts$output_dir, "fig01_power_balance"),
      opts$formats, opts$width, opts$height, opts$dpi
    ))
    panel_plots$a <- build_power_balance_plot(pb_csv, opts$scenario, font_family, opts$lang, compact = TRUE)
  }

  if (file.exists(uc_csv)) {
    p2 <- build_commitment_plot(uc_csv, font_family, opts$lang, compact = FALSE)
    generated_files <- c(generated_files, save_publication_plot(
      p2, file.path(opts$output_dir, "fig02_unit_commitment_heatmap"),
      opts$formats, opts$width + 0.6, opts$height + 1.2, opts$dpi
    ))
    panel_plots$b <- build_commitment_plot(uc_csv, font_family, opts$lang, compact = TRUE)
  }

  if (file.exists(cost_csv)) {
    p3 <- build_cost_breakdown_plot(cost_csv, font_family, opts$lang, compact = FALSE)
    generated_files <- c(generated_files, save_publication_plot(
      p3, file.path(opts$output_dir, "fig03_cost_breakdown"),
      opts$formats, opts$width, opts$height - 0.3, opts$dpi
    ))
    panel_plots$c <- build_cost_breakdown_plot(cost_csv, font_family, opts$lang, compact = TRUE)
  }

  if (file.exists(res_csv)) {
    p4_res <- build_reserve_plot(res_csv, opts$scenario, font_family, opts$lang, compact = FALSE)
    if (file.exists(disp_csv) && has_patchwork) {
      p4_disp <- build_top_dispatch_plot(disp_csv, opts$scenario, opts$top_units, font_family, opts$lang, compact = FALSE)
      p4 <- patchwork::wrap_plots(p4_res, p4_disp, ncol = 1, heights = c(0.46, 0.54)) +
        patchwork::plot_annotation(
          tag_levels = "a", tag_prefix = "(", tag_suffix = ")",
          theme = theme(plot.tag = element_text(family = font_family, face = "bold", size = 11))
        )
      generated_files <- c(generated_files, save_publication_plot(
        p4, file.path(opts$output_dir, "fig04_reserve_and_dispatch"),
        opts$formats, opts$width + 0.4, opts$height + 2.4, opts$dpi
      ))
    } else {
      generated_files <- c(generated_files, save_publication_plot(
        p4_res, file.path(opts$output_dir, "fig04_reserve_schedule"),
        opts$formats, opts$width, opts$height, opts$dpi
      ))
    }
    panel_plots$d <- build_reserve_plot(res_csv, opts$scenario, font_family, opts$lang, compact = TRUE)
  }

  # Combined 2x2 publication overview panel
  if (length(panel_plots) >= 2L && has_patchwork) {
    source_tag <- basename(normalizePath(opts$input_dir, mustWork = FALSE))
    overview <- patchwork::wrap_plots(panel_plots, ncol = 2) +
      patchwork::plot_annotation(
        title = lbl(opts$lang, "安全约束机组组合 (SCUC) 调度结果综合分析", "Security-Constrained Unit Commitment (SCUC) Comprehensive Analysis"),
        subtitle = lbl(
          opts$lang,
          sprintf("数据目录：%s | 场景 %d | 出版级分辨率 %d DPI", source_tag, opts$scenario, opts$dpi),
          sprintf("Dataset: %s | Scenario %d | Publication Resolution %d DPI", source_tag, opts$scenario, opts$dpi)
        ),
        tag_levels = "a", tag_prefix = "(", tag_suffix = ")",
        theme = theme(
          plot.title = element_text(family = font_family, face = "bold", size = 14, color = PUB_COLORS$text_primary, hjust = 0.5),
          plot.subtitle = element_text(family = font_family, size = 10, color = PUB_COLORS$text_secondary, hjust = 0.5, margin = margin(b = 8)),
          plot.background = element_rect(fill = "#FFFFFF", color = NA),
          plot.margin = margin(10, 12, 10, 12)
        )
      ) &
      theme(plot.tag = element_text(family = font_family, face = "bold", size = 11, color = PUB_COLORS$text_primary))

    generated_files <- c(generated_files, save_publication_plot(
      overview, file.path(opts$output_dir, "fig05_uc_overview_panel"),
      opts$formats, width = 12.8, height = 9.2, dpi = opts$dpi
    ))
  }

  if (length(generated_files) == 0L) {
    stop(sprintf("No recognizable UC CSV files found in input directory: %s", opts$input_dir))
  }

  cat(paste0("GENERATED_FILE=", normalizePath(generated_files, mustWork = FALSE)), sep = "\n")
}

main()
