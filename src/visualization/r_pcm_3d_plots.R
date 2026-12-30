#!/usr/bin/env Rscript
# ==============================================================================
# ModuleUnitCommitmentToolkit.jl — Publication-Quality 3D Scientific Plotting in R
# 三维视角展示不同 PCM 方案随时间尺度增加的计算性能与精度变化
# (Pure ggplot2 + Exact 3D Isometric/Perspective Projection + Painter's Algorithm)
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
# 1. CLI Argument Parsing
# ------------------------------------------------------------------------------
parse_cli_args <- function(args) {
  opts <- list(
    csv_path      = file.path("output", "pcm_verification_ratios", "demo_pcm_3d_perf_accuracy.csv"),
    output_dir    = file.path("output", "figures_r_pcm_3d"),
    formats       = c("pdf", "png"),
    dpi           = 600L,
    lang          = "zh",
    font_family   = "auto",
    subtitle_note = "",
    azimuth       = -38.0,
    elevation     = 24.0
  )

  i <- 1L
  n <- length(args)
  while (i <= n) {
    key <- args[i]
    val <- if (i < n) args[i + 1L] else NULL
    if (key == "--csv" && !is.null(val)) {
      opts$csv_path <- val; i <- i + 2L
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
    } else if (key == "--azimuth" && !is.null(val)) {
      opts$azimuth <- as.numeric(val); i <- i + 2L
    } else if (key == "--elevation" && !is.null(val)) {
      opts$elevation <- as.numeric(val); i <- i + 2L
    } else {
      i <- i + 1L
    }
  }
  opts
}

# ------------------------------------------------------------------------------
# 2. CJK Font Setup & Export Helper
# ------------------------------------------------------------------------------
setup_cjk_font <- function(requested = "auto") {
  family_name <- "pub_cjk"
  candidates <- c(
    "/System/Library/Fonts/Hiragino Sans GB.ttc",
    "/System/Library/Fonts/STHeiti Medium.ttc",
    "/System/Library/Fonts/Supplemental/Songti.ttc",
    "/System/Library/Fonts/PingFang.ttc",
    "/Library/Fonts/Arial Unicode.ttf",
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
    "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc",
    "C:/Windows/Fonts/msyh.ttc"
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
      if (file.exists(requested)) font_file <- requested
      else if (requested %in% names(alias_map) && file.exists(alias_map[[requested]])) font_file <- alias_map[[requested]]
    }
    if (is.null(font_file)) {
      existing <- candidates[file.exists(candidates)]
      if (length(existing) > 0L) font_file <- existing[1L]
    }
    if (!is.null(font_file)) {
      ok <- tryCatch({
        sysfonts::font_add(family = family_name, regular = font_file, bold = font_file)
        showtext::showtext_auto(enable = TRUE)
        TRUE
      }, error = function(e) FALSE)
      if (ok) {
        message(sprintf("[RPlot-3D] Registered CJK font '%s' from: %s", family_name, font_file))
        return(family_name)
      }
    }
  }
  if (!identical(requested, "auto") && nzchar(requested)) return(requested)
  if (Sys.info()[["sysname"]] == "Darwin") return("Hiragino Sans GB")
  "sans"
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

lbl <- function(lang, zh, en) if (identical(lang, "en")) en else zh

# ------------------------------------------------------------------------------
# 3. Exact 3D Orthographic Projection Engine (Normalized Box [0,1]^3)
# ------------------------------------------------------------------------------
# Maps (x, y, z) in [0, 1]^3 into 2D screen coordinates (u, v) + depth for sorting
project_3d <- function(x, y, z, azim_deg = -38, elev_deg = 24, z_scale = 0.85) {
  a <- azim_deg * pi / 180
  e <- elev_deg * pi / 180
  # Center box at (0.5, 0.5, 0.5)
  xc <- x - 0.5
  yc <- y - 0.5
  zc <- (z - 0.5) * z_scale

  # Rotate around Z by azimuth
  xr <- xc * cos(a) - yc * sin(a)
  yr <- xc * sin(a) + yc * cos(a)

  # Rotate around X by elevation
  u     <- xr
  v     <- yr * sin(e) + zc * cos(e)
  depth <- yr * cos(e) - zc * sin(e) # smaller depth = further back (drawn first)
  data.frame(u = u, v = v, depth = depth)
}

# Build 3D bounding box walls (floor + two back walls) & gridlines
build_3d_box_layers <- function(p, x_ticks, y_ticks, z_ticks,
                                x_labels, y_labels, z_labels,
                                x_title, y_title, z_title,
                                azim = -38, elev = 24, z_scale = 0.85,
                                font_family = "pub_cjk", base_size = 9.0) {
  proj <- function(x, y, z) project_3d(x, y, z, azim, elev, z_scale)

  # 3 visible back/floor faces for standard azim in (-90, 0), elev > 0:
  # Floor: z = 0; Back-left wall: y = 1; Back-right wall: x = 0
  # Wait: for azim = -38, cos(-38)=0.788, sin(-38)=-0.616
  # Check corner depths:
  # (x=0, y=1) -> yr = 0.5*0.788 - 0.5*(-0.616) = +0.70 (back!)
  # Let's determine back walls dynamically from (0,0,0) vs (1,1,0)
  d_x0 <- proj(0, 0.5, 0.5)$depth
  d_x1 <- proj(1, 0.5, 0.5)$depth
  x_back <- if (d_x0 > d_x1) 0 else 1
  x_front <- 1 - x_back

  d_y0 <- proj(0.5, 0, 0.5)$depth
  d_y1 <- proj(0.5, 1, 0.5)$depth
  y_back <- if (d_y0 > d_y1) 0 else 1
  y_front <- 1 - y_back

  # Face polygons
  make_poly <- function(xs, ys, zs, id) {
    pr <- proj(xs, ys, zs)
    data.frame(u = pr$u, v = pr$v, id = id, stringsAsFactors = FALSE)
  }

  floor_poly <- make_poly(c(0, 1, 1, 0), c(0, 0, 1, 1), c(0, 0, 0, 0), "floor")
  wall_x     <- make_poly(rep(x_back, 4), c(0, 1, 1, 0), c(0, 0, 1, 1), "wall_x")
  wall_y     <- make_poly(c(0, 1, 1, 0), rep(y_back, 4), c(0, 0, 1, 1), "wall_y")

  p <- p +
    geom_polygon(data = wall_x, aes(x = u, y = v), fill = "#F4F6F9", color = "#CBD5E0", linewidth = 0.35) +
    geom_polygon(data = wall_y, aes(x = u, y = v), fill = "#F8FAFC", color = "#CBD5E0", linewidth = 0.35) +
    geom_polygon(data = floor_poly, aes(x = u, y = v), fill = "#EFF3F8", color = "#94A3B8", linewidth = 0.45)

  # Gridlines on walls & floor
  seg_rows <- list()
  add_seg <- function(x0, y0, z0, x1, y1, z1, kind) {
    p0 <- proj(x0, y0, z0); p1 <- proj(x1, y1, z1)
    seg_rows[[length(seg_rows) + 1L]] <<- data.frame(
      u0 = p0$u, v0 = p0$v, u1 = p1$u, v1 = p1$v, kind = kind, stringsAsFactors = FALSE
    )
  }

  for (xt in x_ticks) {
    add_seg(xt, 0, 0, xt, 1, 0, "grid")
    add_seg(xt, y_back, 0, xt, y_back, 1, "grid")
  }
  for (yt in y_ticks) {
    add_seg(0, yt, 0, 1, yt, 0, "grid")
    add_seg(x_back, yt, 0, x_back, yt, 1, "grid")
  }
  for (zt in z_ticks) {
    add_seg(0, y_back, zt, 1, y_back, zt, "grid")
    add_seg(x_back, 0, zt, x_back, 1, zt, "grid")
  }

  # Primary visible axes (front edges)
  add_seg(0, y_front, 0, 1, y_front, 0, "axis")
  add_seg(x_front, 0, 0, x_front, 1, 0, "axis")
  add_seg(x_back, y_front, 0, x_back, y_front, 1, "axis")

  seg_df <- do.call(rbind, seg_rows)
  grid_df <- seg_df[seg_df$kind == "grid", , drop = FALSE]
  axis_df <- seg_df[seg_df$kind == "axis", , drop = FALSE]

  p <- p +
    geom_segment(data = grid_df, aes(x = u0, y = v0, xend = u1, yend = v1),
                 color = "#D8DFE8", linewidth = 0.32, linetype = "dashed") +
    geom_segment(data = axis_df, aes(x = u0, y = v0, xend = u1, yend = v1),
                 color = "#334155", linewidth = 0.65)

  # Tick labels along front X edge (y = y_front, z = 0)
  y_off_x <- if (y_front == 0) -0.085 else 1.085
  xt_pos <- proj(x_ticks, rep(y_off_x, length(x_ticks)), rep(-0.02, length(x_ticks)))
  xt_df  <- data.frame(u = xt_pos$u, v = xt_pos$v, lbl = x_labels, stringsAsFactors = FALSE)

  # Tick labels along front Y edge (x = x_front, z = 0)
  x_off_y <- if (x_front == 1) 1.085 else -0.085
  yt_pos <- proj(rep(x_off_y, length(y_ticks)), y_ticks, rep(-0.02, length(y_ticks)))
  yt_df  <- data.frame(u = yt_pos$u, v = yt_pos$v, lbl = y_labels, stringsAsFactors = FALSE)

  # Tick labels along left Z edge (x = x_back, y = y_front)
  x_off_z <- if (x_back == 0) -0.075 else 1.075
  zt_pos <- proj(rep(x_off_z, length(z_ticks)), rep(y_front, length(z_ticks)), z_ticks)
  zt_df  <- data.frame(u = zt_pos$u, v = zt_pos$v, lbl = z_labels, stringsAsFactors = FALSE)

  # Axis titles (generous offset to avoid tick-label overlap)
  x_tpos <- proj(0.5, if (y_front == 0) -0.32 else 1.32, -0.08)
  y_tpos <- proj(if (x_front == 1) 1.38 else -0.38, 0.5, -0.08)
  z_tpos <- proj(if (x_back == 0) -0.34 else 1.34, y_front, 0.55)

  p <- p +
    geom_text(data = xt_df, aes(x = u, y = v, label = lbl),
              family = font_family, size = base_size * 0.28, color = "#334155", hjust = 0.5, vjust = 1.0) +
    geom_text(data = yt_df, aes(x = u, y = v, label = lbl),
              family = font_family, size = base_size * 0.27, color = "#334155",
              hjust = if (x_front == 1) 0.0 else 1.0, vjust = 0.5) +
    geom_text(data = zt_df, aes(x = u, y = v, label = lbl),
              family = font_family, size = base_size * 0.28, color = "#334155",
              hjust = if (x_back == 0) 1.0 else 0.0, vjust = 0.5) +
    annotate("text", x = x_tpos$u, y = x_tpos$v, label = x_title,
             family = font_family, fontface = "bold", size = base_size * 0.33, color = "#0F172A") +
    annotate("text", x = y_tpos$u, y = y_tpos$v, label = y_title,
             family = font_family, fontface = "bold", size = base_size * 0.33, color = "#0F172A",
             hjust = if (x_front == 1) 0.0 else 1.0) +
    annotate("text", x = z_tpos$u, y = z_tpos$v, label = z_title,
             family = font_family, fontface = "bold", size = base_size * 0.33, color = "#0F172A", angle = 90)

  p
}

theme_3d_canvas <- function(base_size = 10.0, base_family = "pub_cjk") {
  theme_void(base_size = base_size, base_family = base_family) +
    theme(
      plot.background  = element_rect(fill = "#FFFFFF", color = NA),
      panel.background = element_rect(fill = "#FFFFFF", color = NA),
      plot.title       = element_text(
        family = base_family, face = "bold", size = base_size + 1.8,
        color = "#0F172A", hjust = 0.5, margin = margin(b = 3)
      ),
      plot.subtitle    = element_text(
        family = base_family, size = base_size - 0.8,
        color = "#475569", hjust = 0.5, margin = margin(b = 4)
      ),
      legend.position  = "bottom",
      legend.direction = "horizontal",
      legend.title     = element_blank(),
      legend.text      = element_text(family = base_family, size = base_size - 0.8, color = "#1E293B"),
      legend.key.width = unit(16, "pt"),
      legend.spacing.x = unit(10, "pt"),
      plot.margin      = margin(t = 10, r = 14, b = 8, l = 14)
    )
}

# ------------------------------------------------------------------------------
# 4. Data Preparation
# ------------------------------------------------------------------------------
METHOD_PALETTE <- c(
  standard          = "#64748B", # Slate gray-blue
  adaptive_overlap  = "#E69F00", # Warm amber
  clustered         = "#0072B2", # Deep ocean blue
  clustered_overlap = "#009E73"  # Emerald teal
)

load_3d_data <- function(csv_path, lang) {
  df <- read.csv(csv_path, check.names = FALSE, stringsAsFactors = FALSE)
  df$horizon_hours <- as.integer(df$horizon_hours)
  df$speedup       <- as.numeric(df$speedup)
  df$cost_error_pct <- as.numeric(df$cost_error_pct)
  if (!("accuracy_pct" %in% names(df))) {
    df$accuracy_pct <- 100.0 - abs(df$cost_error_pct)
  } else {
    df$accuracy_pct <- as.numeric(df$accuracy_pct)
  }

  m_zh <- c(
    standard          = "单机固定窗口",
    adaptive_overlap  = "单机自适应交叠",
    clustered         = "聚类固定窗口",
    clustered_overlap = "聚类自适应交叠"
  )
  m_en <- c(
    standard          = "Single Fixed",
    adaptive_overlap  = "Single Adaptive",
    clustered         = "Clustered Fixed",
    clustered_overlap = "Clustered Adaptive"
  )
  mmap <- if (identical(lang, "en")) m_en else m_zh
  m_order <- intersect(c("standard", "adaptive_overlap", "clustered", "clustered_overlap"), unique(df$pcm_method))
  if (length(m_order) == 0L) m_order <- unique(df$pcm_method)

  df$method_key  <- df$pcm_method
  df$method_disp <- ifelse(df$pcm_method %in% names(mmap), mmap[df$pcm_method], df$pcm_method)
  df$method_disp <- factor(df$method_disp, levels = ifelse(m_order %in% names(mmap), mmap[m_order], m_order))
  df$color_hex   <- ifelse(df$method_key %in% names(METHOD_PALETTE), METHOD_PALETTE[df$method_key], "#2B5B84")

  horizons <- sort(unique(df$horizon_hours))
  df$h_idx <- match(df$horizon_hours, horizons)
  df$m_idx <- as.integer(df$method_disp)
  df
}

# ------------------------------------------------------------------------------
# 5. 3D Ribbon-Wall Surface Plot (Horizon × PCM Method × Metric)
# ------------------------------------------------------------------------------
build_3d_ribbon_plot <- function(df, z_col, z_title, plot_title, plot_subtitle,
                                 z_fmt = "%.1f", z_min = 0, z_max = NULL,
                                 azim = -38, elev = 24, font_family = "pub_cjk",
                                 lang = "zh", compact = FALSE) {
  horizons <- sort(unique(df$horizon_hours))
  n_h <- length(horizons)
  m_levels <- levels(df$method_disp)
  n_m <- length(m_levels)

  x_ticks <- seq(0.08, 0.92, length.out = n_h)
  y_ticks <- seq(0.12, 0.88, length.out = n_m)
  z_vals  <- df[[z_col]]
  if (is.null(z_max)) z_max <- max(z_vals, na.rm = TRUE) * 1.15
  z_ticks_raw <- pretty(c(z_min, z_max), n = 5)
  z_ticks_raw <- z_ticks_raw[z_ticks_raw >= z_min & z_ticks_raw <= z_max * 1.05]
  z_max_eff <- max(z_max, max(z_ticks_raw))
  z_ticks <- (z_ticks_raw - z_min) / max(z_max_eff - z_min, 1e-9)

  df$xn <- x_ticks[df$h_idx]
  df$yn <- y_ticks[df$m_idx]
  df$zn <- pmin(pmax((z_vals - z_min) / max(z_max_eff - z_min, 1e-9), 0), 1)

  p <- ggplot()
  p <- build_3d_box_layers(
    p,
    x_ticks  = x_ticks,
    y_ticks  = y_ticks,
    z_ticks  = z_ticks,
    x_labels = paste0(horizons, " h"),
    y_labels = m_levels,
    z_labels = sprintf(z_fmt, z_ticks_raw),
    x_title  = lbl(lang, "调度时间尺度", "Horizon"),
    y_title  = lbl(lang, "PCM 方案", "PCM Method"),
    z_title  = z_title,
    azim = azim, elev = elev, z_scale = 0.85,
    font_family = font_family, base_size = if (compact) 8.4 else 9.6
  )

  # Painter's algorithm: draw methods from back to front by average depth
  proj <- function(x, y, z) project_3d(x, y, z, azim, elev, 0.85)
  m_depths <- vapply(seq_len(n_m), function(mi) {
    proj(0.5, y_ticks[mi], 0.3)$depth
  }, numeric(1))
  draw_order <- order(m_depths, decreasing = TRUE) # largest depth = farthest back

  pal_named <- setNames(
    vapply(m_levels, function(ml) df$color_hex[df$method_disp == ml][1L], character(1)),
    m_levels
  )

  for (mi in draw_order) {
    sub <- df[df$m_idx == mi, , drop = FALSE]
    sub <- sub[order(sub$h_idx), , drop = FALSE]
    col_hex <- sub$color_hex[1L]
    m_lbl   <- as.character(sub$method_disp[1L])

    # Vertical translucent ribbon wall under the 3D curve
    poly_x <- c(sub$xn, rev(sub$xn))
    poly_y <- c(sub$yn, rev(sub$yn))
    poly_z <- c(sub$zn, rep(0, nrow(sub)))
    pr_poly <- proj(poly_x, poly_y, poly_z)
    poly_df <- data.frame(u = pr_poly$u, v = pr_poly$v, method = factor(m_lbl, levels = m_levels))

    # Top ridge line & points
    pr_top  <- proj(sub$xn, sub$yn, sub$zn)
    pr_base <- proj(sub$xn, sub$yn, rep(0, nrow(sub)))
    top_df  <- data.frame(
      u = pr_top$u, v = pr_top$v,
      u0 = pr_base$u, v0 = pr_base$v,
      val = sub[[z_col]],
      lbl = sprintf(z_fmt, sub[[z_col]]),
      method = factor(m_lbl, levels = m_levels)
    )

    p <- p +
      geom_polygon(data = poly_df, aes(x = u, y = v, fill = method),
                   alpha = 0.24, color = NA) +
      geom_segment(data = top_df, aes(x = u0, y = v0, xend = u, yend = v, color = method),
                   linetype = "dotted", linewidth = 0.42, alpha = 0.65, show.legend = FALSE) +
      geom_path(data = top_df, aes(x = u, y = v, color = method),
                linewidth = if (compact) 1.05 else 1.25) +
      geom_point(data = top_df, aes(x = u, y = v, color = method),
                 size = if (compact) 2.4 else 3.0, shape = 16) +
      geom_point(data = top_df, aes(x = u, y = v),
                 size = if (compact) 1.0 else 1.2, shape = 16, color = "#FFFFFF") +
      geom_text(data = top_df, aes(x = u, y = v + 0.032, label = lbl, color = method),
                family = font_family, fontface = "bold",
                size = if (compact) 2.15 else 2.55, show.legend = FALSE)
  }

  p +
    scale_color_manual(values = pal_named, drop = FALSE) +
    scale_fill_manual(values = pal_named, drop = FALSE) +
    coord_fixed(ratio = 1.0, xlim = c(-1.06, 1.18), ylim = c(-0.86, 0.74), clip = "off") +
    labs(title = plot_title, subtitle = plot_subtitle) +
    theme_3d_canvas(base_size = if (compact) 9.0 else 10.2, base_family = font_family)
}

# ------------------------------------------------------------------------------
# 6. 3D Performance–Accuracy–Horizon Joint Trajectory Space
#    X = Horizon, Y = Speedup (Performance), Z = Cost Error % (Accuracy)
# ------------------------------------------------------------------------------
build_3d_pareto_trajectory_plot <- function(df, azim = -36, elev = 23,
                                            font_family = "pub_cjk", lang = "zh", compact = FALSE) {
  horizons <- sort(unique(df$horizon_hours))
  n_h <- length(horizons)
  m_levels <- levels(df$method_disp)

  x_ticks <- seq(0.08, 0.92, length.out = n_h)
  y_max <- max(df$speedup, na.rm = TRUE) * 1.15
  y_ticks_raw <- pretty(c(0, y_max), n = 4)
  y_max_eff <- max(y_max, max(y_ticks_raw))
  y_ticks <- y_ticks_raw / y_max_eff

  z_max <- max(df$cost_error_pct, na.rm = TRUE) * 1.22
  z_ticks_raw <- pretty(c(0, z_max), n = 4)
  z_max_eff <- max(z_max, max(z_ticks_raw))
  z_ticks <- z_ticks_raw / z_max_eff

  df$xn <- x_ticks[df$h_idx]
  df$yn <- pmin(pmax(df$speedup / y_max_eff, 0), 1)
  df$zn <- pmin(pmax(df$cost_error_pct / z_max_eff, 0), 1)

  p <- ggplot()
  p <- build_3d_box_layers(
    p,
    x_ticks  = x_ticks,
    y_ticks  = y_ticks,
    z_ticks  = z_ticks,
    x_labels = paste0(horizons, " h"),
    y_labels = sprintf("%.0f×", y_ticks_raw),
    z_labels = sprintf("%.1f%%", z_ticks_raw),
    x_title  = lbl(lang, "调度时间尺度", "Horizon"),
    y_title  = lbl(lang, "计算加速比 (×)", "Speedup (×)"),
    z_title  = lbl(lang, "成本相对误差 (%)", "Cost Error (%)"),
    azim = azim, elev = elev, z_scale = 0.85,
    font_family = font_family, base_size = if (compact) 8.4 else 9.6
  )

  proj <- function(x, y, z) project_3d(x, y, z, azim, elev, 0.85)
  pal_named <- setNames(
    vapply(m_levels, function(ml) df$color_hex[df$method_disp == ml][1L], character(1)),
    m_levels
  )

  # Draw floor projection shadows first, then drop-lines & 3D trajectories sorted by depth
  m_depths <- vapply(seq_along(m_levels), function(mi) {
    sub <- df[df$m_idx == mi, , drop = FALSE]
    mean(proj(sub$xn, sub$yn, sub$zn)$depth)
  }, numeric(1))
  draw_order <- order(m_depths, decreasing = TRUE)

  for (mi in draw_order) {
    sub <- df[df$m_idx == mi, , drop = FALSE]
    sub <- sub[order(sub$h_idx), , drop = FALSE]
    m_lbl <- as.character(sub$method_disp[1L])

    pr_top   <- proj(sub$xn, sub$yn, sub$zn)
    pr_floor <- proj(sub$xn, sub$yn, rep(0, nrow(sub)))

    traj_df <- data.frame(
      u = pr_top$u, v = pr_top$v,
      uf = pr_floor$u, vf = pr_floor$v,
      h_lbl = paste0(sub$horizon_hours, "h"),
      err_lbl = sprintf("%.2f%%", sub$cost_error_pct),
      method = factor(m_lbl, levels = m_levels)
    )
    end_pt <- traj_df[nrow(traj_df), , drop = FALSE]

    p <- p +
      # Floor shadow path
      geom_path(data = traj_df, aes(x = uf, y = vf, color = method),
                linewidth = 0.65, linetype = "dashed", alpha = 0.45, show.legend = FALSE) +
      geom_point(data = traj_df, aes(x = uf, y = vf, color = method),
                 size = 1.4, alpha = 0.45, show.legend = FALSE) +
      # Vertical drop-lines connecting 3D point to floor
      geom_segment(data = traj_df, aes(x = uf, y = vf, xend = u, yend = v, color = method),
                   linewidth = 0.42, linetype = "dotted", alpha = 0.60, show.legend = FALSE) +
      # 3D trajectory curve + nodes
      geom_path(data = traj_df, aes(x = u, y = v, color = method),
                linewidth = if (compact) 1.1 else 1.35) +
      geom_point(data = traj_df, aes(x = u, y = v, color = method),
                 size = if (compact) 2.6 else 3.3, shape = 16) +
      geom_point(data = traj_df, aes(x = u, y = v),
                 size = if (compact) 1.1 else 1.3, shape = 16, color = "#FFFFFF") +
      # Annotate 8760h terminal point
      geom_text(data = end_pt, aes(x = u + 0.03, y = v + 0.035, label = err_lbl, color = method),
                family = font_family, fontface = "bold", hjust = 0,
                size = if (compact) 2.25 else 2.65, show.legend = FALSE)
  }

  p +
    scale_color_manual(values = pal_named, drop = FALSE) +
    coord_fixed(ratio = 1.0, xlim = c(-1.06, 1.18), ylim = c(-0.86, 0.74), clip = "off") +
    labs(
      title = lbl(lang, "三维性能–精度–时间尺度联合演变轨迹",
                  "3D Performance–Accuracy–Horizon Joint Trajectories"),
      subtitle = lbl(
        lang,
        "底面虚线为加速比投影，垂线高度代表成本误差（越低越优、越靠右前方加速比越高）",
        "Floor projection shows speedup; vertical drop-lines encode cost error (lower = more accurate)"
      )
    ) +
    theme_3d_canvas(base_size = if (compact) 9.0 else 10.2, base_family = font_family)
}

# ------------------------------------------------------------------------------
# 7. Main Driver
# ------------------------------------------------------------------------------
main <- function() {
  opts <- parse_cli_args(commandArgs(trailingOnly = TRUE))
  if (!file.exists(opts$csv_path)) {
    stop(sprintf("3D PCM performance/accuracy CSV not found: %s", opts$csv_path))
  }
  dir.create(opts$output_dir, recursive = TRUE, showWarnings = FALSE)
  font_family <- setup_cjk_font(opts$font_family)

  df <- load_3d_data(opts$csv_path, opts$lang)
  note_suffix <- if (nzchar(opts$subtitle_note)) paste0(" | ", opts$subtitle_note) else ""

  generated <- character(0)

  # Fig 1: 3D Performance Ribbon Wall (Speedup across Horizons & PCM Methods)
  p1 <- build_3d_ribbon_plot(
    df, z_col = "speedup",
    z_title = lbl(opts$lang, "相对加速比 (×)", "Speedup (×)"),
    plot_title = lbl(opts$lang, "不同 PCM 方案计算性能随时间尺度演变（三维丝带图）",
                     "3D Computational Speedup Across PCM Methods and Horizons"),
    plot_subtitle = lbl(
      opts$lang,
      sprintf("Z 轴为相对全周期基准的加速比（越高越快） | %d DPI%s", opts$dpi, note_suffix),
      sprintf("Z-axis: Speedup vs. full-horizon benchmark (higher = faster) | %d DPI%s", opts$dpi, note_suffix)
    ),
    z_fmt = "%.1f×", z_min = 0,
    azim = opts$azimuth, elev = opts$elevation,
    font_family = font_family, lang = opts$lang, compact = FALSE
  )
  generated <- c(generated, save_publication_plot(
    p1, file.path(opts$output_dir, "fig01_pcm_3d_performance_ribbon"),
    opts$formats, width = 8.4, height = 6.2, dpi = opts$dpi
  ))

  # Fig 2: 3D Accuracy Ribbon Wall (Cost Error % across Horizons & PCM Methods)
  p2 <- build_3d_ribbon_plot(
    df, z_col = "cost_error_pct",
    z_title = lbl(opts$lang, "总成本相对误差 (%)", "Cost Error (%)"),
    plot_title = lbl(opts$lang, "不同 PCM 方案调度精度随时间尺度演变（三维丝带图）",
                     "3D Cost Accuracy Deviation Across PCM Methods and Horizons"),
    plot_subtitle = lbl(
      opts$lang,
      sprintf("Z 轴为相对全周期基准的成本误差百分比（越低精度越高） | %d DPI%s", opts$dpi, note_suffix),
      sprintf("Z-axis: Relative cost error vs. benchmark (lower = more accurate) | %d DPI%s", opts$dpi, note_suffix)
    ),
    z_fmt = "%.2f%%", z_min = 0,
    azim = opts$azimuth, elev = opts$elevation,
    font_family = font_family, lang = opts$lang, compact = FALSE
  )
  generated <- c(generated, save_publication_plot(
    p2, file.path(opts$output_dir, "fig02_pcm_3d_accuracy_ribbon"),
    opts$formats, width = 8.4, height = 6.2, dpi = opts$dpi
  ))

  # Fig 3: 3D Joint Performance–Accuracy–Horizon Trajectory Space
  p3 <- build_3d_pareto_trajectory_plot(
    df, azim = opts$azimuth + 2, elev = opts$elevation,
    font_family = font_family, lang = opts$lang, compact = FALSE
  )
  generated <- c(generated, save_publication_plot(
    p3, file.path(opts$output_dir, "fig03_pcm_3d_perf_accuracy_trajectories"),
    opts$formats, width = 8.6, height = 6.4, dpi = opts$dpi
  ))

  # Fig 4: Publication 3D Composite Panel (Performance 3D + Accuracy 3D + Joint Pareto 3D)
  if (has_patchwork) {
    c1 <- build_3d_ribbon_plot(
      df, z_col = "speedup",
      z_title = lbl(opts$lang, "加速比 (×)", "Speedup (×)"),
      plot_title = lbl(opts$lang, "计算性能三维演变（加速比）", "3D Speedup Surface"),
      plot_subtitle = lbl(opts$lang, "随时间尺度扩展的相对加速比变化", "Speedup scaling across horizons"),
      z_fmt = "%.1f×", z_min = 0,
      azim = opts$azimuth, elev = opts$elevation,
      font_family = font_family, lang = opts$lang, compact = TRUE
    )
    c2 <- build_3d_ribbon_plot(
      df, z_col = "cost_error_pct",
      z_title = lbl(opts$lang, "成本误差 (%)", "Cost Error (%)"),
      plot_title = lbl(opts$lang, "调度精度三维演变（成本误差）", "3D Cost Error Surface"),
      plot_subtitle = lbl(opts$lang, "相对全周期基准的成本误差变化（越低越优）", "Cost deviation vs. benchmark"),
      z_fmt = "%.2f%%", z_min = 0,
      azim = opts$azimuth, elev = opts$elevation,
      font_family = font_family, lang = opts$lang, compact = TRUE
    ) + theme(legend.position = "none")

    c3 <- build_3d_pareto_trajectory_plot(
      df, azim = opts$azimuth + 2, elev = opts$elevation,
      font_family = font_family, lang = opts$lang, compact = TRUE
    ) + theme(legend.position = "none")

    comp <- (c1 | c2 | c3) +
      patchwork::plot_layout(guides = "collect") +
      patchwork::plot_annotation(
        title = lbl(
          opts$lang,
          "不同 PCM 方案多时间尺度性能与精度演变三维综合分析",
          "3D Multi-Horizon Performance and Accuracy Analysis Across PCM Formulations"
        ),
        subtitle = lbl(
          opts$lang,
          sprintf("三维丝带曲面与性能–精度联合轨迹空间 | 72–8760 h | 出版级分辨率 %d DPI%s", opts$dpi, note_suffix),
          sprintf("3D Ribbon Surfaces & Joint Performance–Accuracy Trajectories | 72–8760 h | %d DPI%s", opts$dpi, note_suffix)
        ),
        tag_levels = "a", tag_prefix = "(", tag_suffix = ")",
        theme = theme(
          legend.position = "bottom",
          plot.title = element_text(family = font_family, face = "bold", size = 14.0, color = "#0F172A", hjust = 0.5),
          plot.subtitle = element_text(family = font_family, size = 9.8, color = "#475569", hjust = 0.5, margin = margin(b = 8)),
          plot.background = element_rect(fill = "#FFFFFF", color = NA),
          plot.margin = margin(10, 12, 10, 12)
        )
      ) &
      theme(plot.tag = element_text(family = font_family, face = "bold", size = 11.5, color = "#0F172A"))

    generated <- c(generated, save_publication_plot(
      comp, file.path(opts$output_dir, "fig04_pcm_3d_composite_panel"),
      opts$formats, width = 16.2, height = 6.2, dpi = opts$dpi
    ))
  }

  cat(paste0("GENERATED_FILE=", normalizePath(generated, mustWork = FALSE)), sep = "\n")
}

main()
