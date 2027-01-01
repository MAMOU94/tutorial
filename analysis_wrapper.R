# R script wrapper - Conditional Analysis Workflow (Step-by-Step)
options(show.error.messages = TRUE)
options(repos = c(CRAN = "https://cloud.r-project.org"))

# Capture base R graphics display list so every PNG plot also emits a vector SVG companion.
.ngr_active_plot_meta <- NULL
# Use svglite when installed so SVG plots keep real editable <text> nodes (not Cairo glyph outlines).
ngr_svg_device_fn <- function() {
  if (requireNamespace("svglite", quietly = TRUE)) svglite::svglite else grDevices::svg
}
ngr_open_png_with_svg <- function(filename, width = 800, height = 600, ...) {
  grDevices::png(filename, width = width, height = height, ...)
  try(grDevices::dev.control(displaylist = "enable"), silent = TRUE)
  .ngr_active_plot_meta <<- list(filename = filename, width = width, height = height)
}
ngr_close_png_with_svg <- function() {
  meta <- .ngr_active_plot_meta
  .ngr_active_plot_meta <<- NULL
  rp <- NULL
  if (!is.null(meta) && grepl("\\.png$", meta$filename, ignore.case = TRUE)) {
    rp <- tryCatch(grDevices::recordPlot(), error = function(e) NULL)
  }
  res <- try(grDevices::dev.off(), silent = TRUE)
  if (!is.null(rp) && !is.null(meta)) {
    svg_path <- sub("\\.png$", ".svg", meta$filename, ignore.case = TRUE)
    tryCatch({
      svg_dev <- ngr_svg_device_fn()
      svg_dev(svg_path, width = as.numeric(meta$width) / 96, height = as.numeric(meta$height) / 96, bg = "white")
      grDevices::replayPlot(rp)
      grDevices::dev.off()
    }, error = function(e) {
      if (grDevices::dev.cur() > 1L) try(grDevices::dev.off(), silent = TRUE)
      invisible(NULL)
    })
  }
  invisible(res)
}
# Match RStudio: use the R installation and user library configured for the
# system Rscript. Missing packages may be installed into that user library,
# never into the project directory.

active_r_minor <- paste(R.version$major, strsplit(R.version$minor, "\\.")[[1]][1], sep = ".")
r_library_minor <- function(path) {
  leaf <- basename(normalizePath(path.expand(path), winslash = "/", mustWork = FALSE))
  if (grepl("^[0-9]+\\.[0-9]+$", leaf)) leaf else ""
}
is_other_r_library <- function(path) {
  library_minor <- r_library_minor(path)
  nzchar(library_minor) && !identical(library_minor, active_r_minor)
}

r_user_library <- {
  configured <- strsplit(Sys.getenv("R_LIBS_USER", unset = ""), .Platform$path.sep, fixed = TRUE)[[1]]
  configured <- configured[nzchar(trimws(configured))]
  fallback <- file.path(
    path.expand("~"),
    "R",
    paste0(R.version$platform, "-library"),
    active_r_minor
  )
  configured <- configured[!vapply(configured, is_other_r_library, logical(1))]
  candidate <- if (length(configured) > 0) path.expand(configured[[1]]) else fallback
  if (!dir.exists(candidate)) {
    tryCatch(dir.create(candidate, recursive = TRUE, showWarnings = FALSE), error = function(e) NULL)
  }
  candidate
}
compatible_libraries <- .libPaths()
compatible_libraries <- compatible_libraries[!vapply(compatible_libraries, is_other_r_library, logical(1))]
if (dir.exists(r_user_library)) {
  .libPaths(unique(c(r_user_library, compatible_libraries)))
}

invisible(dummy_msg_sink <- textConnection("dummy", "w"))
# sink(dummy_msg_sink, type = "message") # allow messages/errors to surface

load_system_package <- function(package) {
  tryCatch({
    if (isNamespaceLoaded(package)) return(TRUE)
    if (!requireNamespace(package, quietly = TRUE)) return(FALSE)
    suppressMessages(library(package, character.only = TRUE, logical.return = TRUE))
  }, error = function(e) {
    return(FALSE)
  })
}

load_or_install_system_package <- function(package) {
  if (isTRUE(load_system_package(package))) return(TRUE)
  tryCatch({
    if (!dir.exists(r_user_library)) return(FALSE)
    install.packages(
      package,
      lib = r_user_library,
      repos = getOption("repos"),
      dependencies = NA,
      quiet = TRUE
    )
    isTRUE(load_system_package(package))
  }, error = function(e) {
    FALSE
  })
}

# Selective dependencies
base_deps         <- c("openxlsx", "readxl", "jsonlite", "RColorBrewer", "viridisLite")
shapiro_deps      <- c("stats")
posthoc_deps      <- c("dunn.test", "ggplot2", "multcompView", "cluster", "reshape2")

# Per-mode package groups (loaded lazily inside each mode branch)
# Per-mode package groups (loaded lazily inside each mode branch)
descriptive_pkgs    <- c("stats", "ggplot2")  # reshape2 is explicitly loaded later if correlation heatmap is created
regression_pkgs     <- c("stats", "ggplot2")
multivariate_pkgs   <- c("stats", "ggplot2", "cluster") # PCA/CA/MCA/BCA/kmeans/hclust

# Per-workflow package groups inside inferential mode
# Optional post-hoc packages are loaded on-demand only when a branch needs them.
wf_group_cmp_pkgs   <- c("stats", "ggplot2")
wf_anova_pkgs       <- c("stats", "ggplot2")
wf_one_value_pkgs   <- c("stats", "ggplot2")                                # simple parametric/binomial
wf_corr_pkgs        <- c("stats", "ggplot2", "reshape2")                    # inferential correlation matrices
wf_predict_log_pkgs <- c("stats", "ggplot2")                                # logistic prediction

# Kept for backward-compat references elsewhere
inferential_pkgs    <- wf_group_cmp_pkgs

load_pkgs <- function(pkgs) {
  failed <- c()
  for (pkg in pkgs) {
    if (pkg == "stats") {
      library(stats)
    } else {
      res <- load_or_install_system_package(pkg)
      if (!res) failed <- c(failed, pkg)
    }
  }
  return(failed)
}

ensure_optional_pkg <- function(pkg_name, context = "analysis branch") {
  if (pkg_name == "stats") return(TRUE)
  if (requireNamespace(pkg_name, quietly = TRUE)) return(TRUE)
  if (isTRUE(load_or_install_system_package(pkg_name))) return(TRUE)
  if (requireNamespace(pkg_name, quietly = TRUE)) return(TRUE)
  stop(sprintf("Missing required package '%s' for %s.", pkg_name, context))
}

has_significant_factorial_effect <- function(main_A, main_B, interaction_effect) {
  isTRUE(main_A$is_significant) || isTRUE(main_B$is_significant) || isTRUE(interaction_effect$is_significant)
}

invisible(sink(type = "message"))
invisible(close(dummy_msg_sink))

args <- commandArgs(trailingOnly = TRUE)

get_excel_sheet_names <- function(path) {
  sheets <- tryCatch(readxl::excel_sheets(path), error = function(e) character(0))
  if (length(sheets) == 0) {
    sheets <- tryCatch(getSheetNames(path), error = function(e) character(0))
  }
  sheets
}

read_any_file <- function(path, sheet = NULL) {
  ext <- tolower(tools::file_ext(path))
  if (ext == "csv") {
    header_line <- readLines(path, n = 1, warn = FALSE)
    if (length(header_line) == 0 || !nzchar(trimws(header_line[[1]]))) {
      return(data.frame(check.names = FALSE))
    }
    header_parts <- if (length(header_line) > 0) strsplit(header_line, ",", fixed = TRUE)[[1]] else character(0)
    first_header <- if (length(header_parts) > 0) trimws(header_parts[[1]]) else ""
    first_header <- sub('^"(.*)"$', '\\1', first_header)
    has_leading_empty_header <- length(header_parts) > 0 && !nzchar(first_header)
    # Force row names off to avoid: "duplicate 'row.names' are not allowed".
    # A leading blank header is a real data column in the explorer, so use the
    # manual parser whenever R tries to reinterpret it as row names.
    data <- read.csv(
      path,
      stringsAsFactors = FALSE,
      check.names = FALSE,
      row.names = NULL,
      comment.char = ""
    )

    if (has_leading_empty_header || "row.names" %in% colnames(data)) {
      if (has_leading_empty_header || !("row.names" %in% header_parts)) {
        raw <- read.table(
          path,
          header = FALSE,
          sep = ",",
          quote = "\"",
          comment.char = "",
          fill = TRUE,
          stringsAsFactors = FALSE,
          check.names = FALSE
        )
        if (nrow(raw) >= 2) {
          hdr <- as.character(raw[1, , drop = TRUE])
          hdr[is.na(hdr)] <- ""
          hdr <- make.unique(hdr, sep = "_")
          data <- raw[-1, , drop = FALSE]
          colnames(data) <- hdr
          data[] <- lapply(data, function(col) type.convert(col, as.is = TRUE))
        }
      }
    }

    return(data)
  } else if (ext %in% c("xlsx", "xls", "xlsm", "xlsb")) {
    sheets <- get_excel_sheet_names(path)
    if (length(sheets) == 0) stop("No sheets found in workbook.")
    sheet_to_use <- if (!is.null(sheet) && sheet != "" && sheet %in% sheets) sheet else sheets[[1]]
    data <- as.data.frame(
      readxl::read_excel(path, sheet = sheet_to_use, col_names = TRUE),
      check.names = FALSE,
      stringsAsFactors = FALSE
    )
    attr(data, "sheet_names") <- sheets
    attr(data, "active_sheet") <- sheet_to_use
    excel_header <- tryCatch(
      readxl::read_excel(path, sheet = sheet_to_use, col_names = FALSE, n_max = 1),
      error = function(e) NULL
    )
    if (!is.null(excel_header) && ncol(data) > 0 && ncol(excel_header) > 0) {
      first_header <- excel_header[[1]][1]
      if (is.na(first_header) || !nzchar(trimws(as.character(first_header)))) {
        colnames(data)[1] <- ""
      }
    }
    return(data)
  } else {
    stop(paste("Unsupported file extension:", ext, ". Please use .xlsx/.xls/.xlsm/.xlsb or .csv"))
  }
}

normalize_input_missing_values <- function(data) {
  if (!is.data.frame(data)) return(data)

  for (column_name in names(data)) {
    column <- data[[column_name]]
    if (is.character(column)) {
      trimmed <- trimws(column)
      missing_tokens <- !is.na(column) & tolower(trimmed) %in% c("", "na", "nan")
      column[missing_tokens] <- NA_character_
      data[[column_name]] <- column
    } else if (is.numeric(column)) {
      column[is.nan(column)] <- NA_real_
      data[[column_name]] <- column
    }
  }

  data
}

if (length(args) == 0) {
  invisible(load_pkgs(base_deps))
  cat(toJSON(list(error = "No arguments provided"), auto_unbox = TRUE))
  quit(save = "no")
}


# cat("DEBUG: Starting script...\n", file = stderr())
# cat(paste("DEBUG: Args:", paste(args, collapse=" "), "\n"), file=stderr())

# Mode 0: Data Preview & Metadata
if (args[1] == "--get-metadata") {
  input_file <- args[2]
  requested_sheet <- if (length(args) >= 3 && args[3] != "") args[3] else NULL
  input_ext <- tolower(tools::file_ext(input_file))
  # Metadata loading does not need the analysis/plot packages. Loading only the
  # parser and JSON package avoids several seconds of startup for CSV files.
  metadata_deps <- if (input_ext == "xlsb") {
    c("readxl", "openxlsx", "jsonlite")
  } else if (input_ext %in% c("xlsx", "xls", "xlsm")) {
    c("readxl", "jsonlite")
  } else {
    c("jsonlite")
  }
  invisible(load_pkgs(metadata_deps))
  tryCatch({
    if (!file.exists(input_file)) stop("File not found.")
    ext <- input_ext
    csv_sheet_name <- tools::file_path_sans_ext(basename(input_file))
    sheets <- if (ext == "csv") {
      csv_sheet_name
    } else if (ext %in% c("xlsx", "xls", "xlsm", "xlsb")) {
      get_excel_sheet_names(input_file)
    } else {
      character(0)
    }
    data <- read_any_file(input_file, requested_sheet)
    if (ext != "csv" && (nrow(data) == 0 || ncol(data) == 0)) stop("File is empty.")
    data_for_json <- data
    rownames(data_for_json) <- NULL
    active_sheet <- if (ext == "csv") {
      csv_sheet_name
    } else if (ext %in% c("xlsx", "xls", "xlsm", "xlsb")) {
      if (!is.null(requested_sheet) && requested_sheet %in% sheets) requested_sheet else if (length(sheets) > 0) sheets[[1]] else ""
    } else {
      ""
    }
    cat(toJSON(list(
      columns = colnames(data),
      fullData = data_for_json,
      row_names = attr(data, "row_names"),
      sheets = sheets,
      active_sheet = active_sheet
    ), auto_unbox = TRUE, na = "null", nan = "null", inf = "null"))
  }, error = function(e) {
    cat(toJSON(list(error = e$message), auto_unbox = TRUE))
  })
  quit(save = "no")
}

# Mode 1: Analysis Flow
# Load only base packages upfront; mode-specific packages are loaded inside each branch below.
invisible(load_pkgs(base_deps))

# ── Reaction-time instrumentation ────────────────────────────────────────────
t_start      <- proc.time()   # wall-clock start (after base packages loaded)
t_mode_label <- "unknown"     # updated when mode is resolved below
embedded_mode <- identical(Sys.getenv("ANALYSIS_WRAPPER_EMBEDDED", "0"), "1")

profile_msg <- function(step_name) {
  elapsed <- round((proc.time() - t_start)[["elapsed"]], 3)
  message(sprintf("PROFILE | %-30s | %.3f s", step_name, elapsed))
}

# Override quit() so every exit path auto-emits a TIMING line first.
quit <- function(save = "default", status = 0L, runLast = TRUE) {
  elapsed <- round((proc.time() - t_start)[["elapsed"]], 3)
  message(sprintf("TIMING | mode: %-40s | %.3f s", t_mode_label, elapsed))
  if (isTRUE(embedded_mode)) {
    safe_status <- suppressWarnings(as.integer(status[1]))
    if (!is.finite(safe_status)) safe_status <- 0L
    stop(structure(
      list(message = "analysis_wrapper requested quit", status = safe_status, call = NULL),
      class = c("analysis_wrapper_quit", "condition")
    ))
  }
  base::quit(save = save, status = status, runLast = runLast)
}
# ─────────────────────────────────────────────────────────────────────────────

input_file <- args[1]
output_image <- args[2] 
group_var <- args[3]    
response_var <- args[4] 
alpha_val <- if (length(args) >= 5) as.numeric(args[5]) else 0.05
if (is.na(alpha_val)) alpha_val <- 0.05
if (!is.finite(alpha_val) || alpha_val <= 0 || alpha_val >= 1) alpha_val <- 0.05

resolve_conf_level_from_alpha <- function(alpha, fallback = 0.95) {
  a <- suppressWarnings(as.numeric(alpha))
  if (!is.finite(a) || a <= 0 || a >= 1) return(fallback)
  max(0.5, min(0.9999, 1 - a))
}
selected_ci_level <- resolve_conf_level_from_alpha(alpha_val)
selected_ci_prob <- (1 + selected_ci_level) / 2
selected_ci_percent <- as.integer(round(selected_ci_level * 100))

# Optional second grouping variable for factorial designs
group_var2 <- if (length(args) >= 6 && args[6] != "" && !is.na(args[6])) args[6] else NULL
is_factorial <- !is.null(group_var2)

# Analysis mode: "descriptive" or "inferential" (default: inferential)
analysis_mode <- if (length(args) >= 7 && args[7] != "" && !is.na(args[7])) args[7] else "inferential"
base_analysis_mode <- sub("_color_only$", "", analysis_mode)

# Color scheme (for plots) - now accepts JSON for plot-specific colors
plot_colors_json <- if (length(args) >= 8 && args[8] != "" && !is.na(args[8])) args[8] else "{}"
plot_colors_list <- tryCatch({
  if (plot_colors_json == "{}") {
    list()
  } else {
    parsed_colors <- fromJSON(plot_colors_json)
    if (is.null(parsed_colors)) {
      list()
    } else if (is.list(parsed_colors)) {
      parsed_colors
    } else {
      as.list(parsed_colors)
    }
  }
}, error = function(e) {
  # If JSON parsing fails, treat as a single palette name.
  list(default = plot_colors_json)
})

# Is Paired Analysis? (Argument 9)
is_paired_arg <- if (length(args) >= 9 && args[9] != "" && !is.na(args[9])) args[9] else "FALSE"
is_paired <- as.logical(is_paired_arg)
if (is.na(is_paired)) is_paired <- FALSE

# Factorial Design Type (Argument 10, NEW)
factorial_design <- if (length(args) >= 10 && args[10] != "" && !is.na(args[10])) args[10] else "between"

# Optional scatter plot variables (Arg 11, 12)
scatter_var_x <- if (length(args) >= 11 && !is.na(args[11]) && args[11] != "") args[11] else NULL
scatter_var_y <- if (length(args) >= 12 && !is.na(args[12]) && args[12] != "") args[12] else NULL

# Subject Variable for Repeated Measures (Arg 13)
subject_var <- if (length(args) >= 13 && !is.na(args[13]) && args[13] != "") args[13] else NULL

# Chi-square continuity correction option (Arg 14)
# Supported values: "auto" (default), "yates", "none"
chi_square_adjustment <- if (length(args) >= 14 && !is.na(args[14]) && args[14] != "") {
  tolower(trimws(args[14]))
} else {
  "auto"
}
if (!(chi_square_adjustment %in% c("auto", "yates", "none"))) {
  chi_square_adjustment <- "auto"
}

# Inferential workflow selector (Arg 15)
# Supported values: "group_comparison" (default), "anova_factorial", "one_value_comparison", "correlation_matrix"
inferential_workflow <- if (length(args) >= 15 && !is.na(args[15]) && args[15] != "") {
  tolower(trimws(args[15]))
} else {
  "group_comparison"
}
if (!(inferential_workflow %in% c("group_comparison", "anova_factorial", "one_value_comparison", "correlation_matrix"))) {
  inferential_workflow <- "group_comparison"
}

# Keep factorial routing tied to explicit inferential workflow selection.
# This avoids stale Factor 2 values from forcing factorial logic outside the ANOVA Factorial path.
if (base_analysis_mode == "inferential") {
  if (inferential_workflow == "anova_factorial") {
    is_factorial <- !is.null(group_var2)
  } else {
    is_factorial <- FALSE
    group_var2 <- NULL
  }
}

# One-value comparison inputs (Args 16-18)
one_value_reference_raw <- if (length(args) >= 16 && !is.na(args[16])) trimws(args[16]) else ""
one_value_proportions_raw <- if (length(args) >= 17 && !is.na(args[17])) trimws(args[17]) else ""
one_value_success_level <- if (length(args) >= 18 && !is.na(args[18])) trimws(args[18]) else ""

# Correlation override (Arg 19): when TRUE, return both Pearson and Spearman regardless of normality
correlation_force_both <- FALSE
if (length(args) >= 19 && !is.na(args[19]) && args[19] != "") {
  force_raw <- tolower(trimws(args[19]))
  correlation_force_both <- force_raw %in% c("true", "t", "1", "yes", "y")
}

# Significant results only (Arg 20)
inferential_significant_only <- FALSE
if (length(args) >= 20 && !is.na(args[20]) && args[20] != "") {
  sig_raw <- tolower(trimws(args[20]))
  inferential_significant_only <- sig_raw %in% c("true", "t", "1", "yes", "y")
}

# Custom Plot Labels JSON (Arg 21)
custom_plot_labels <- list()
analysis_plot_cache <- list()
if (length(args) >= 21 && !is.na(args[21]) && args[21] != "" && args[21] != "{}") {
  tryCatch({
    if (requireNamespace("jsonlite", quietly = TRUE)) {
      custom_plot_labels <- jsonlite::fromJSON(args[21])
    }
  }, error = function(e) {
    message("Warning: Failed to parse custom plot labels JSON: ", e$message)
  })
}

# Regression train split percentage (Arg 22)
# Expected values are percentages such as 80 (train 80 / test 20).
regression_train_percent <- if (length(args) >= 22 && !is.na(args[22]) && args[22] != "") {
  suppressWarnings(as.numeric(args[22]))
} else {
  80
}
if (!is.finite(regression_train_percent)) regression_train_percent <- 80
regression_train_percent <- round(regression_train_percent)
if (regression_train_percent < 50) regression_train_percent <- 50
if (regression_train_percent > 95) regression_train_percent <- 95
regression_test_percent <- as.numeric(100 - regression_train_percent)
regression_train_fraction <- as.numeric(regression_train_percent / 100)
regression_test_fraction <- as.numeric(1 - regression_train_fraction)

# Logistic classification threshold (Arg 23)
regression_classification_threshold <- if (length(args) >= 23 && !is.na(args[23]) && args[23] != "") {
  suppressWarnings(as.numeric(args[23]))
} else {
  0.5
}
if (!is.finite(regression_classification_threshold)) regression_classification_threshold <- 0.5
if (regression_classification_threshold < 0.01) regression_classification_threshold <- 0.01
if (regression_classification_threshold > 0.99) regression_classification_threshold <- 0.99
regression_classification_threshold <- round(as.numeric(regression_classification_threshold), 4)

# Regression predictor standardization toggle (Arg 24)
regression_standardize_predictors <- FALSE
if (length(args) >= 24 && !is.na(args[24]) && args[24] != "") {
  std_raw <- tolower(trimws(args[24]))
  regression_standardize_predictors <- std_raw %in% c("true", "t", "1", "yes", "y", "on")
}

to_plain_list <- function(x) {
  if (is.null(x)) return(list())
  if (is.atomic(x) && !is.null(names(x))) return(as.list(x))
  if (is.data.frame(x)) {
    if (nrow(x) == 1) {
      one_row <- as.list(x[1, , drop = FALSE])
      return(lapply(one_row, function(v) if (length(v) > 0) v[[1]] else NULL))
    }
    return(as.list(x))
  }
  if (is.list(x)) return(x)
  list()
}

extract_labels_by_plot <- function(x) {
  out <- list()
  if (is.null(x)) return(out)
  if (!(is.list(x) && !is.data.frame(x))) return(out)
  key_names <- names(x)
  if (is.null(key_names) || length(key_names) == 0) return(out)
  for (k in key_names) {
    normalized_key <- tolower(trimws(as.character(k)))
    if (normalized_key == "") next
    out[[normalized_key]] <- to_plain_list(x[[k]])
  }
  out
}

custom_plot_labels <- to_plain_list(custom_plot_labels)
custom_plot_labels_by_plot <- extract_labels_by_plot(custom_plot_labels$labels_by_plot)
has_labels_by_plot <- length(custom_plot_labels_by_plot) > 0
custom_plot_target <- if (!is.null(custom_plot_labels$target_plot)) {
  tolower(trimws(as.character(custom_plot_labels$target_plot[1])))
} else {
  ""
}

# Utility function to apply custom labels before saving
normalize_position <- function(value, allowed = c("center"), fallback = "center") {
  if (is.null(value)) return(fallback)
  candidate <- tolower(trimws(as.character(value[1])))
  if (candidate %in% allowed) return(candidate)
  fallback
}

normalize_steps <- function(value, fallback = 0L, max_val = 40L) {
  if (is.null(value) || length(value) == 0) return(as.integer(fallback))
  numeric_val <- suppressWarnings(as.numeric(value[1]))
  if (length(numeric_val) == 0 || !is.finite(numeric_val[1])) return(as.integer(fallback))
  bounded <- max(0, min(max_val, round(numeric_val[1])))
  as.integer(bounded)
}

normalize_position_percent <- function(value, fallback = 50) {
  if (is.null(value) || length(value) == 0) return(as.numeric(fallback))
  numeric_val <- suppressWarnings(as.numeric(value[1]))
  if (length(numeric_val) == 0 || !is.finite(numeric_val[1])) return(as.numeric(fallback))
  max(0, min(100, numeric_val[1]))
}

resolve_horizontal_justification <- function(position, steps, unit = 0.05) {
  base <- 0.5
  offset <- switch(
    position,
    "left" = -steps * unit,
    "right" = steps * unit,
    0
  )
  max(0, min(1, base + offset))
}

resolve_vertical_justification <- function(position, steps, unit = 0.08) {
  base <- 0.5
  offset <- switch(
    position,
    "up" = -steps * unit,
    "down" = steps * unit,
    0
  )
  base + offset
}

infer_plot_key_from_filename <- function(filename) {
  fn <- tolower(basename(filename))
  if (grepl("shapiro_group_qq", fn, fixed = TRUE)) return("shapiro_group_qq_plot")
  if (grepl("residual_qq", fn, fixed = TRUE)) return("residual_qq_plot")
  if (grepl("anova_residuals", fn, fixed = TRUE)) return("anova_residual_plot")
  if (grepl("ttest_mean_ci", fn, fixed = TRUE)) return("ttest_mean_ci_plot")
  if (grepl("mean_ci", fn, fixed = TRUE)) return("mean_ci_plot")
  if (grepl("rm_spaghetti_ci", fn, fixed = TRUE)) return("rm_spaghetti_ci_plot")
  if (grepl("friedman_spaghetti_iqr", fn, fixed = TRUE)) return("friedman_spaghetti_iqr_plot")
  if (grepl("mann_whitney", fn, fixed = TRUE)) return("mann_whitney_boxplot")
  if (grepl("interaction", fn, fixed = TRUE)) return("interaction_plot")
  if (grepl("games_howell", fn, fixed = TRUE) || grepl("games-howell", fn, fixed = TRUE)) return("games_howell_plot")
  if (grepl("tukey", fn, fixed = TRUE)) return("tukey_plot")
  if (grepl("dunn", fn, fixed = TRUE)) return("dunn_plot")
  if (grepl("one_value", fn, fixed = TRUE)) return("one_value_plot")
  if (grepl("three_group_publication", fn, fixed = TRUE)) return("three_group_publication_plot")
  if (grepl("two_group_publication", fn, fixed = TRUE)) return("two_group_publication_plot")
  if (grepl("regression_scatter", fn, fixed = TRUE)) return("regression_scatter_plot")
  if (grepl("regression_publication", fn, fixed = TRUE)) return("regression_publication_plot")
  if (grepl("spearman_linearity", fn, fixed = TRUE)) return("spearman_linearity_plot")
  if (grepl("linearity", fn, fixed = TRUE)) return("linearity_plot")
  if (grepl("spearman", fn, fixed = TRUE) && grepl("heatmap", fn, fixed = TRUE)) return("spearman_heatmap_plot")
  if (grepl("heatmap", fn, fixed = TRUE)) return("heatmap_plot")
  if (grepl("sphericity", fn, fixed = TRUE)) return("sphericity_plot")
  if (grepl("scree", fn, fixed = TRUE)) return("scree_plot")
  if (grepl("elbow", fn, fixed = TRUE)) return("elbow_plot")
  if (grepl("silhouette_trend", fn, fixed = TRUE)) return("silhouette_trend_plot")
  if (grepl("silhouette", fn, fixed = TRUE)) return("silhouette_plot")
  if (grepl("_anova.png", fn, fixed = TRUE)) return("anova_plot")
  "default"
}

compute_elbow_k <- function(k_values, metric_values) {
  ks <- suppressWarnings(as.numeric(k_values))
  ys <- suppressWarnings(as.numeric(metric_values))
  if (length(ks) == 0 || length(ys) == 0) return(NA_integer_)
  n <- min(length(ks), length(ys))
  if (n < 3) return(NA_integer_)

  ks <- ks[seq_len(n)]
  ys <- ys[seq_len(n)]
  valid_idx <- which(is.finite(ks) & is.finite(ys))
  if (length(valid_idx) < 3) return(NA_integer_)
  ks <- ks[valid_idx]
  ys <- ys[valid_idx]

  x1 <- ks[1]
  y1 <- ys[1]
  x2 <- ks[length(ks)]
  y2 <- ys[length(ys)]
  denom <- sqrt((y2 - y1)^2 + (x2 - x1)^2)
  if (!is.finite(denom) || denom <= 0) return(NA_integer_)

  distances <- abs((y2 - y1) * ks - (x2 - x1) * ys + x2 * y1 - y2 * x1) / denom
  if (length(distances) == 0 || !any(is.finite(distances))) return(NA_integer_)
  as.integer(ks[which.max(distances)])
}

normalize_cluster_optimization_method <- function(method_value, default = "both") {
  fallback <- if (is.null(default) || !nzchar(trimws(as.character(default[1])))) "both" else tolower(trimws(as.character(default[1])))
  if (!(fallback %in% c("both", "elbow", "silhouette"))) fallback <- "both"
  if (is.null(method_value) || length(method_value) == 0) return(fallback)
  raw <- tolower(trimws(as.character(method_value[1])))
  if (!nzchar(raw)) return(fallback)
  if (raw %in% c("both", "combined", "auto", "elbow_silhouette", "elbow+silhouette", "elbow_and_silhouette")) return("both")
  if (raw %in% c("elbow", "knee", "elbow_only")) return("elbow")
  if (raw %in% c("silhouette", "sil", "silhouette_only")) return("silhouette")
  fallback
}

normalize_mca_auto_cluster_method <- function(method_value, default = "kmeans") {
  fallback <- if (is.null(default) || !nzchar(trimws(as.character(default[1])))) "kmeans" else tolower(trimws(as.character(default[1])))
  if (!(fallback %in% c("kmeans", "hierarchical"))) fallback <- "kmeans"
  if (is.null(method_value) || length(method_value) == 0) return(fallback)
  raw <- tolower(trimws(as.character(method_value[1])))
  if (!nzchar(raw)) return(fallback)
  if (raw %in% c("kmeans", "k-mean", "kmean", "km", "lloyd")) return("kmeans")
  if (raw %in% c("hierarchical", "hclust", "ward", "ward.d2", "agnes")) return("hierarchical")
  fallback
}

normalize_pca_auto_cluster_method <- function(method_value, default = "kmeans") {
  normalize_mca_auto_cluster_method(method_value, default = default)
}

normalize_cluster_stage <- function(stage_value, default = "before") {
  fallback <- if (is.null(default) || !nzchar(trimws(as.character(default[1])))) "before" else tolower(trimws(as.character(default[1])))
  if (!(fallback %in% c("before", "after"))) fallback <- "before"
  if (is.null(stage_value) || length(stage_value) == 0) return(fallback)
  raw <- tolower(trimws(as.character(stage_value[1])))
  if (!nzchar(raw)) return(fallback)
  if (raw %in% c("before", "pre", "pre_pca", "pre_mca")) return("before")
  if (raw %in% c("after", "post", "post_pca", "post_mca")) return("after")
  fallback
}

normalize_hclust_linkage_method <- function(method_value, default = "ward.d2") {
  fallback_raw <- if (is.null(default) || !nzchar(trimws(as.character(default[1])))) "ward.d2" else tolower(trimws(as.character(default[1])))
  fallback <- switch(
    fallback_raw,
    "ward" = "ward.D2",
    "ward.d2" = "ward.D2",
    "single" = "single",
    "complete" = "complete",
    "average" = "average",
    "upgma" = "average",
    "centroid" = "centroid",
    "upgmc" = "centroid",
    "median" = "median",
    "wpgmc" = "median",
    "mcquitty" = "mcquitty",
    "wpgma" = "mcquitty",
    "ward.D2"
  )
  if (!(fallback %in% c("ward.D2", "single", "complete", "average", "centroid", "median", "mcquitty"))) {
    fallback <- "ward.D2"
  }
  if (is.null(method_value) || length(method_value) == 0) return(fallback)
  raw <- tolower(trimws(as.character(method_value[1])))
  if (!nzchar(raw)) return(fallback)
  if (raw %in% c("ward", "wards", "ward.d", "ward.d2", "wards method", "ward's method")) return("ward.D2")
  if (raw %in% c("single", "single linkage", "nearest", "nearest neighbor", "nearest-neighbor")) return("single")
  if (raw %in% c("complete", "complete linkage", "farthest", "farthest neighbor", "farthest-neighbor")) return("complete")
  if (raw %in% c("average", "average linkage", "upgma")) return("average")
  if (raw %in% c("centroid", "centroid linkage", "upgmc")) return("centroid")
  if (raw %in% c("median", "median linkage", "wpgmc")) return("median")
  if (raw %in% c("mcquitty", "mcquitty's method", "mcquittys method", "wpgma")) return("mcquitty")
  fallback
}

hclust_linkage_method_label <- function(method_value) {
  method_norm <- normalize_hclust_linkage_method(method_value, default = "ward.d2")
  switch(
    method_norm,
    "ward.D2" = "Ward.D2",
    "single" = "Single",
    "complete" = "Complete",
    "average" = "Average (UPGMA)",
    "centroid" = "Centroid (UPGMC)",
    "median" = "Median (WPGMC)",
    "mcquitty" = "McQuitty (WPGMA)",
    method_norm
  )
}

choose_k_from_elbow_silhouette <- function(elbow_k, silhouette_values, k_values = NULL, method = "both") {
  method_norm <- normalize_cluster_optimization_method(method, default = "both")
  sil <- suppressWarnings(as.numeric(silhouette_values))
  if (length(sil) == 0) sil <- numeric(0)

  if (is.null(k_values) || length(k_values) != length(sil)) {
    k_values <- seq_along(sil)
  }
  ks <- suppressWarnings(as.integer(k_values))

  valid_idx <- which(is.finite(sil) & is.finite(ks) & ks >= 2)
  elbow_int <- if (is.finite(suppressWarnings(as.numeric(elbow_k)))) as.integer(elbow_k) else NA_integer_
  elbow_valid <- !is.na(elbow_int) && elbow_int >= 2 && (length(ks) == 0 || elbow_int %in% ks)

  has_silhouette <- length(valid_idx) > 0
  if (has_silhouette) {
    valid_k <- as.integer(ks[valid_idx])
    valid_s <- as.numeric(sil[valid_idx])
    sil_best_idx <- which.max(valid_s)
    sil_k <- as.integer(valid_k[sil_best_idx])
    sil_best <- as.numeric(valid_s[sil_best_idx])
  } else {
    valid_k <- integer(0)
    valid_s <- numeric(0)
    sil_k <- NA_integer_
    sil_best <- NA_real_
  }

  if (identical(method_norm, "elbow")) {
    if (isTRUE(elbow_valid)) {
      return(list(
        k = as.integer(elbow_int),
        rule = "elbow_selected",
        elbow_k = elbow_int,
        silhouette_k = if (is.finite(sil_k)) sil_k else NA_integer_,
        silhouette_best = if (is.finite(sil_best)) sil_best else NA_real_,
        decision_score = 1
      ))
    }
    if (has_silhouette) {
      return(list(
        k = sil_k,
        rule = "elbow_selected_fallback_silhouette",
        elbow_k = elbow_int,
        silhouette_k = sil_k,
        silhouette_best = sil_best,
        decision_score = 1
      ))
    }
    return(list(
      k = 2L,
      rule = "elbow_selected_fallback_min_k",
      elbow_k = elbow_int,
      silhouette_k = NA_integer_,
      silhouette_best = NA_real_,
      decision_score = NA_real_
    ))
  }

  if (identical(method_norm, "silhouette")) {
    if (has_silhouette) {
      return(list(
        k = sil_k,
        rule = "silhouette_selected",
        elbow_k = elbow_int,
        silhouette_k = sil_k,
        silhouette_best = sil_best,
        decision_score = 1
      ))
    }
    if (isTRUE(elbow_valid)) {
      return(list(
        k = as.integer(elbow_int),
        rule = "silhouette_selected_fallback_elbow",
        elbow_k = elbow_int,
        silhouette_k = NA_integer_,
        silhouette_best = NA_real_,
        decision_score = 1
      ))
    }
    return(list(
      k = 2L,
      rule = "silhouette_selected_fallback_min_k",
      elbow_k = elbow_int,
      silhouette_k = NA_integer_,
      silhouette_best = NA_real_,
      decision_score = NA_real_
    ))
  }

  if (!has_silhouette) {
    fallback_k <- if (isTRUE(elbow_valid)) as.integer(elbow_int) else 2L
    return(list(
      k = fallback_k,
      rule = if (isTRUE(elbow_valid)) "elbow_only" else "fallback_min_k",
      elbow_k = elbow_int,
      silhouette_k = NA_integer_,
      silhouette_best = NA_real_,
      decision_score = NA_real_
    ))
  }

  if (!isTRUE(elbow_valid)) {
    return(list(
      k = sil_k,
      rule = "silhouette_only",
      elbow_k = elbow_int,
      silhouette_k = sil_k,
      silhouette_best = sil_best,
      decision_score = 1
    ))
  }

  if (elbow_int == sil_k) {
    return(list(
      k = sil_k,
      rule = "elbow_silhouette_agree",
      elbow_k = elbow_int,
      silhouette_k = sil_k,
      silhouette_best = sil_best,
      decision_score = 1
    ))
  }

  s_min <- suppressWarnings(min(valid_s, na.rm = TRUE))
  s_max <- suppressWarnings(max(valid_s, na.rm = TRUE))
  sil_norm <- if (is.finite(s_max - s_min) && (s_max - s_min) > 1e-9) {
    (valid_s - s_min) / (s_max - s_min)
  } else {
    rep(1, length(valid_s))
  }

  k_span <- suppressWarnings(max(valid_k, na.rm = TRUE) - min(valid_k, na.rm = TRUE))
  if (!is.finite(k_span) || k_span <= 0) k_span <- 1
  elbow_closeness <- 1 - pmin(1, abs(valid_k - elbow_int) / k_span)

  combined_score <- 0.65 * sil_norm + 0.35 * elbow_closeness
  best_combined <- suppressWarnings(max(combined_score, na.rm = TRUE))
  top_idx <- which(combined_score == best_combined)
  chosen_idx <- if (length(top_idx) > 1) top_idx[which.min(valid_k[top_idx])] else top_idx[1]
  chosen_k <- as.integer(valid_k[chosen_idx])

  list(
    k = chosen_k,
    rule = "weighted_elbow_silhouette",
    elbow_k = elbow_int,
    silhouette_k = sil_k,
    silhouette_best = sil_best,
    decision_score = as.numeric(combined_score[chosen_idx])
  )
}

build_silhouette_table_payload <- function(sil_obj, observation_ids = NULL, cluster_label_map = NULL, max_rows = 1000L, scope = "full_rows") {
  if (is.null(sil_obj)) return(NULL)

  sil_df <- tryCatch(as.data.frame(unclass(sil_obj), stringsAsFactors = FALSE), error = function(e) NULL)
  if (is.null(sil_df) || nrow(sil_df) == 0) return(NULL)

  expected_names <- c("cluster", "neighbor", "sil_width")
  if (!all(expected_names %in% colnames(sil_df)) && ncol(sil_df) >= 3) {
    colnames(sil_df)[seq_len(3)] <- expected_names
  }
  if (!all(expected_names %in% colnames(sil_df))) return(NULL)

  obs_values <- observation_ids
  if (is.null(obs_values) || length(obs_values) != nrow(sil_df)) {
    obs_values <- rownames(sil_df)
  }
  obs_values <- as.character(obs_values)
  if (length(obs_values) != nrow(sil_df) || any(!nzchar(obs_values))) {
    obs_values <- as.character(seq_len(nrow(sil_df)))
  }

  format_cluster_labels <- function(raw_values) {
    raw_chr <- trimws(as.character(raw_values))
    raw_chr[is.na(raw_chr) | raw_chr == ""] <- NA_character_
    raw_int <- suppressWarnings(as.integer(raw_values))
    mapped_chr <- rep(NA_character_, length(raw_chr))
    if (!is.null(cluster_label_map) && length(cluster_label_map) > 0) {
      mapped_chr <- unname(cluster_label_map[as.character(raw_int)])
    }
    fallback_chr <- ifelse(is.finite(raw_int), paste0("Cluster ", raw_int), raw_chr)
    fallback_chr[is.na(fallback_chr) | fallback_chr == ""] <- "N/A"
    out <- ifelse(!is.na(mapped_chr) & mapped_chr != "", mapped_chr, fallback_chr)
    as.character(out)
  }

  sil_width_values <- suppressWarnings(as.numeric(sil_df$sil_width))
  out_df <- data.frame(
    Observation = obs_values,
    Cluster = format_cluster_labels(sil_df$cluster),
    Neighbor_Cluster = format_cluster_labels(sil_df$neighbor),
    Silhouette_Width = sil_width_values,
    stringsAsFactors = FALSE,
    check.names = FALSE
  )

  max_rows_int <- suppressWarnings(as.integer(max_rows[1]))
  if (!is.finite(max_rows_int) || max_rows_int < 1) max_rows_int <- 1000L
  preview_n <- min(nrow(out_df), max_rows_int)

  list(
    rows = out_df[seq_len(preview_n), , drop = FALSE],
    truncated = nrow(out_df) > max_rows_int,
    total_rows = as.numeric(nrow(out_df)),
    scope = as.character(scope[1])
  )
}

run_manual_kmeans_verification <- function(
  cluster_input,
  requested_k,
  output_image,
  plot_suffix = "_manual_kmeans_verification_silhouette.png",
  plot_title_prefix = "Manual K-Means Verification",
  observation_ids = NULL,
  palette_main = "#2563eb",
  max_eval_rows = 3000L
) {
  verification <- list(
    requested_k = suppressWarnings(as.integer(requested_k[1])),
    total_rows = if (!is.null(cluster_input)) as.numeric(NROW(cluster_input)) else 0
  )

  mat <- tryCatch(as.matrix(cluster_input), error = function(e) NULL)
  if (is.null(mat) || !is.matrix(mat) || nrow(mat) < 3 || ncol(mat) < 1) {
    verification$error <- "Manual k-means verification needs at least 3 complete rows and 1 numeric dimension."
    return(verification)
  }
  storage.mode(mat) <- "double"

  k_requested <- suppressWarnings(as.integer(requested_k[1]))
  max_allowed_k <- as.integer(nrow(mat) - 1L)
  if (!is.finite(k_requested) || k_requested < 2L) {
    verification$error <- "Manual k-means verification needs an integer k of at least 2."
    return(verification)
  }
  if (!is.finite(max_allowed_k) || max_allowed_k < 2L) {
    verification$error <- "Manual k-means verification needs at least 3 complete rows."
    return(verification)
  }

  used_k <- as.integer(max(2L, min(k_requested, max_allowed_k)))
  verification$used_k <- used_k
  if (!identical(used_k, k_requested)) {
    verification$warning <- paste0(
      "Requested k = ", k_requested,
      " was adjusted to ", used_k,
      " to match the available rows."
    )
  }

  set.seed(123)
  km_res <- tryCatch(stats::kmeans(mat, centers = used_k, nstart = 25), error = function(e) NULL)
  if (is.null(km_res) || length(km_res$cluster) != nrow(mat)) {
    verification$error <- "Manual k-means verification failed while fitting the requested partition."
    return(verification)
  }

  cluster_levels <- seq_len(used_k)
  cluster_label_map <- setNames(
    paste0("Cluster ", cluster_levels),
    as.character(cluster_levels)
  )
  cluster_sizes <- table(factor(as.integer(km_res$cluster), levels = cluster_levels))
  verification$cluster_sizes <- as.list(as.numeric(cluster_sizes))
  names(verification$cluster_sizes) <- unname(cluster_label_map[as.character(cluster_levels)])
  verification$tot_withinss <- if (is.finite(km_res$tot.withinss)) as.numeric(km_res$tot.withinss) else NA_real_

  max_eval_rows_int <- suppressWarnings(as.integer(max_eval_rows[1]))
  if (!is.finite(max_eval_rows_int) || max_eval_rows_int < 10L) {
    max_eval_rows_int <- 3000L
  }
  eval_idx <- if (nrow(mat) > max_eval_rows_int) {
    sort(sample(seq_len(nrow(mat)), max_eval_rows_int))
  } else {
    seq_len(nrow(mat))
  }
  eval_input <- mat[eval_idx, , drop = FALSE]
  eval_assign <- as.integer(km_res$cluster[eval_idx])
  eval_obs_ids <- if (!is.null(observation_ids) && length(observation_ids) == nrow(mat)) {
    observation_ids[eval_idx]
  } else {
    NULL
  }
  verification$evaluation_rows <- as.numeric(length(eval_idx))
  verification$evaluation_scope <- if (length(eval_idx) < nrow(mat)) "sampled_rows" else "full_rows"
  if (length(unique(eval_assign)) < 2L) {
    verification$error <- "Manual k-means verification sample does not contain at least 2 clusters for silhouette validation."
    return(verification)
  }

  dist_eval <- tryCatch(stats::dist(eval_input, method = "euclidean"), error = function(e) NULL)
  if (is.null(dist_eval)) {
    verification$error <- "Manual k-means verification failed while computing distances for silhouette validation."
    return(verification)
  }

  sil_obj <- tryCatch(cluster::silhouette(eval_assign, dist_eval), error = function(e) NULL)
  if (is.null(sil_obj)) {
    verification$error <- "Manual k-means verification failed while computing silhouette validation."
    return(verification)
  }

  verification$avg_silhouette <- as.numeric(mean(sil_obj[, 3], na.rm = TRUE))
  verification$silhouette_table <- build_silhouette_table_payload(
    sil_obj,
    observation_ids = eval_obs_ids,
    cluster_label_map = cluster_label_map,
    scope = verification$evaluation_scope
  )

  sil_path <- gsub("\\.png$", plot_suffix, output_image)
  tryCatch({
    label_cfg <- resolve_base_label_config(
      "silhouette_plot",
      default_title = paste0(plot_title_prefix, " Silhouette Plot (k = ", used_k, ")"),
      default_x = "",
      default_y = ""
    )
    ngr_open_png_with_svg(sil_path, width = 650, height = 430)
    plot(sil_obj, main = "", col = palette_main, border = NA)
    render_base_label_config(label_cfg, title_line = 1.1, x_line = 2.6, y_line = 2.8, caption_line = 4.1)
    ngr_close_png_with_svg()
    verification$silhouette_plot_path <- sil_path
  }, error = function(e) {
    verification$silhouette_error <- e$message
  })

  verification
}

run_manual_cluster_validation <- function(
  cluster_input,
  selected_k,
  output_image,
  plot_suffix = "_manual_validation_silhouette_trend.png",
  plot_title_prefix = "Manual K Validation",
  palette_main = "#2563eb",
  palette_accent = "#0f766e",
  selected_color = "#dc2626",
  max_eval_rows = 3000L
) {
  validation <- list(
    selected_k = suppressWarnings(as.integer(selected_k[1])),
    total_rows = if (!is.null(cluster_input)) as.numeric(NROW(cluster_input)) else 0
  )

  mat <- tryCatch(as.matrix(cluster_input), error = function(e) NULL)
  if (is.null(mat) || !is.matrix(mat) || nrow(mat) < 3 || ncol(mat) < 1) {
    validation$error <- "Manual k validation needs at least 3 complete rows and 1 numeric dimension."
    return(validation)
  }
  storage.mode(mat) <- "double"

  selected_k_int <- suppressWarnings(as.integer(selected_k[1]))
  if (!is.finite(selected_k_int) || selected_k_int < 2L) {
    validation$error <- "Manual k validation needs an integer k of at least 2."
    return(validation)
  }

  max_eval_rows_int <- suppressWarnings(as.integer(max_eval_rows[1]))
  if (!is.finite(max_eval_rows_int) || max_eval_rows_int < 10L) {
    max_eval_rows_int <- 3000L
  }

  set.seed(123)
  eval_idx <- if (nrow(mat) > max_eval_rows_int) {
    sort(sample(seq_len(nrow(mat)), max_eval_rows_int))
  } else {
    seq_len(nrow(mat))
  }
  eval_input <- mat[eval_idx, , drop = FALSE]
  validation$evaluation_rows <- as.numeric(nrow(eval_input))
  validation$evaluation_scope <- if (length(eval_idx) < nrow(mat)) "sampled_rows" else "full_rows"

  max_k_eval <- as.integer(min(10L, nrow(eval_input) - 1L))
  if (!is.finite(max_k_eval) || max_k_eval < 2L) {
    validation$error <- "Manual k validation needs at least 3 rows after evaluation sampling."
    return(validation)
  }

  selected_k_used <- as.integer(max(2L, min(selected_k_int, max_k_eval)))
  validation$selected_k_used <- selected_k_used
  if (!identical(selected_k_used, selected_k_int)) {
    validation$warning <- paste0(
      "Manual k = ", selected_k_int,
      " was adjusted to ", selected_k_used,
      " for validation because the evaluation subset allows at most ", max_k_eval, " clusters."
    )
  }

  wss_eval <- rep(NA_real_, max_k_eval)
  sil_eval <- rep(NA_real_, max_k_eval)

  eval_center <- suppressWarnings(colMeans(eval_input, na.rm = TRUE))
  centered_eval <- sweep(eval_input, 2, eval_center, "-")
  wss_eval[1] <- sum(rowSums(centered_eval^2), na.rm = TRUE)
  dist_eval <- tryCatch(stats::dist(eval_input, method = "euclidean"), error = function(e) NULL)

  for (k_try in 2:max_k_eval) {
    km_try <- tryCatch(stats::kmeans(eval_input, centers = k_try, nstart = 10), error = function(e) NULL)
    if (is.null(km_try) || length(km_try$cluster) != nrow(eval_input)) next
    wss_eval[k_try] <- sum(km_try$withinss, na.rm = TRUE)
    if (!is.null(dist_eval) && length(unique(km_try$cluster)) >= 2L) {
      sil_val <- tryCatch({
        sil_obj <- cluster::silhouette(as.integer(km_try$cluster), dist_eval)
        mean(sil_obj[, 3], na.rm = TRUE)
      }, error = function(e) NA_real_)
      if (is.finite(sil_val)) sil_eval[k_try] <- sil_val
    }
  }

  if (!is.finite(wss_eval[1])) {
    wss_eval[1] <- sum(rowSums(centered_eval^2), na.rm = TRUE)
  }
  if (max_k_eval >= 2L) {
    for (k_fill in 2:max_k_eval) {
      if (!is.finite(wss_eval[k_fill])) {
        wss_eval[k_fill] <- wss_eval[k_fill - 1L]
      }
    }
  }

  valid_sil_idx <- which(is.finite(sil_eval) & seq_along(sil_eval) >= 2L)
  silhouette_k <- if (length(valid_sil_idx) > 0L) {
    as.integer(valid_sil_idx[which.max(sil_eval[valid_sil_idx])])
  } else {
    NA_integer_
  }
  validation$silhouette_k <- silhouette_k
  validation$avg_silhouette_selected <- if (selected_k_used <= length(sil_eval) && is.finite(sil_eval[selected_k_used])) {
    as.numeric(sil_eval[selected_k_used])
  } else {
    NA_real_
  }
  validation$avg_silhouette_best <- if (is.finite(silhouette_k) && silhouette_k <= length(sil_eval) && is.finite(sil_eval[silhouette_k])) {
    as.numeric(sil_eval[silhouette_k])
  } else {
    NA_real_
  }
  validation$optimization_data <- list(
    k_values = as.numeric(seq_len(max_k_eval)),
    wss = as.numeric(wss_eval),
    silhouette = as.numeric(sil_eval)
  )

  sil_trend_path <- gsub("\\.png$", plot_suffix, output_image)
  tryCatch({
    label_cfg <- resolve_base_label_config(
      "silhouette_trend_plot",
      default_title = paste0(plot_title_prefix, " Silhouette Method"),
      default_x = "Number of Clusters K",
      default_y = "Avg Silhouette Width"
    )
    ngr_open_png_with_svg(sil_trend_path, width = 700, height = 450)
    if (max_k_eval >= 2L) {
      plot(
        2:max_k_eval,
        sil_eval[2:max_k_eval],
        type = "b",
        pch = 19,
        frame = FALSE,
        xlab = "",
        ylab = "",
        main = "",
        col = palette_accent
      )
      if (is.finite(silhouette_k) && is.finite(validation$avg_silhouette_best)) {
        points(silhouette_k, validation$avg_silhouette_best, col = palette_main, pch = 19, cex = 1.5)
      }
      if (is.finite(selected_k_used) && is.finite(validation$avg_silhouette_selected)) {
        points(selected_k_used, validation$avg_silhouette_selected, col = selected_color, pch = 17, cex = 1.5)
      }
      legend_items <- c()
      legend_cols <- c()
      legend_pch <- c()
      if (is.finite(selected_k_used) && is.finite(validation$avg_silhouette_selected)) {
        legend_items <- c(legend_items, paste0("Manual k = ", selected_k_used))
        legend_cols <- c(legend_cols, selected_color)
        legend_pch <- c(legend_pch, 17)
      }
      if (is.finite(silhouette_k) && is.finite(validation$avg_silhouette_best)) {
        legend_items <- c(legend_items, paste0("Silhouette best k = ", silhouette_k))
        legend_cols <- c(legend_cols, palette_main)
        legend_pch <- c(legend_pch, 19)
      }
      if (length(legend_items) > 0L) {
        legend("bottomright", legend = legend_items, col = legend_cols, pch = legend_pch, bty = "n", cex = 0.82)
      }
    } else {
      plot.new()
      text(0.5, 0.5, "Silhouette trend unavailable (need at least k=2).")
    }
    render_base_label_config(label_cfg, title_line = 1.1, x_line = 2.6, y_line = 2.8, caption_line = 4.1)
    ngr_close_png_with_svg()
    validation$silhouette_trend_plot_path <- sil_trend_path
  }, error = function(e) {
    validation$silhouette_trend_plot_error <- e$message
  })

  validation
}

select_pca_clustering_scores <- function(pca_res, max_dims = 2L) {
  scores_mat <- tryCatch(as.matrix(pca_res$x), error = function(e) NULL)
  if (is.null(scores_mat) || !is.matrix(scores_mat) || nrow(scores_mat) < 1L || ncol(scores_mat) < 1L) {
    return(list(
      scores = NULL,
      dims_used = 0L,
      total_dims = 0L,
      retained_variance_percent = NA_real_,
      variance_threshold_percent = NA_real_,
      rule = "pca_scores_unavailable"
    ))
  }

  total_dims <- as.integer(ncol(scores_mat))
  max_dims_int <- suppressWarnings(as.integer(max_dims[1]))
  if (!is.finite(max_dims_int) || max_dims_int < 1L) max_dims_int <- 2L
  max_dims_int <- as.integer(max(1L, min(max_dims_int, total_dims)))

  eig_vals <- suppressWarnings(as.numeric(pca_res$sdev)^2)
  valid_eigs <- length(eig_vals) >= total_dims && sum(eig_vals[seq_len(total_dims)], na.rm = TRUE) > 0

  dims_used <- as.integer(max_dims_int)
  rule <- if (dims_used >= 2L) "first_two_pcs" else "single_pc_only"

  retained_variance_percent <- if (isTRUE(valid_eigs) && dims_used >= 1L) {
    as.numeric(sum(eig_vals[seq_len(dims_used)]) / sum(eig_vals[seq_len(total_dims)]) * 100)
  } else {
    NA_real_
  }

  list(
    scores = scores_mat[, seq_len(dims_used), drop = FALSE],
    dims_used = as.integer(dims_used),
    total_dims = total_dims,
    retained_variance_percent = retained_variance_percent,
    variance_threshold_percent = NA_real_,
    rule = rule
  )
}

resolve_manual_k_override <- function(enabled, requested_k, max_allowed_k) {
  enabled_flag <- isTRUE(enabled)
  requested_int <- suppressWarnings(as.integer(requested_k[1]))
  max_allowed_int <- suppressWarnings(as.integer(max_allowed_k[1]))

  if (!enabled_flag || !is.finite(requested_int) || requested_int < 2L || !is.finite(max_allowed_int) || max_allowed_int < 2L) {
    return(list(
      enabled = FALSE,
      requested_k = if (is.finite(requested_int)) requested_int else NA_integer_,
      used_k = NA_integer_,
      warning = NULL
    ))
  }

  used_k <- as.integer(max(2L, min(requested_int, max_allowed_int)))
  warning_text <- NULL
  if (!identical(used_k, requested_int)) {
    warning_text <- paste0(
      "Manual k = ", requested_int,
      " was adjusted to ", used_k,
      " to match the available rows."
    )
  }

  list(
    enabled = TRUE,
    requested_k = requested_int,
    used_k = used_k,
    warning = warning_text
  )
}

cluster_optimization_method <- normalize_cluster_optimization_method(
  plot_colors_list[["cluster_optimization_method"]],
  default = "both"
)

mca_auto_cluster_method <- normalize_mca_auto_cluster_method(
  plot_colors_list[["mca_auto_cluster_method"]],
  default = "kmeans"
)

mca_cluster_optimization_method <- normalize_cluster_optimization_method(
  plot_colors_list[["mca_cluster_optimization_method"]],
  default = "both"
)

pca_auto_cluster_method <- normalize_pca_auto_cluster_method(
  plot_colors_list[["pca_auto_cluster_method"]],
  default = "kmeans"
)

hclust_linkage_method <- normalize_hclust_linkage_method(
  plot_colors_list[["hclust_linkage_method"]],
  default = "ward.d2"
)

pca_auto_cluster_stage <- normalize_cluster_stage(
  plot_colors_list[["pca_auto_cluster_stage"]],
  default = "before"
)

mca_auto_cluster_stage <- normalize_cluster_stage(
  plot_colors_list[["mca_auto_cluster_stage"]],
  default = "after"
)

zscore_matrix_safe <- function(df_or_matrix) {
  mat <- as.matrix(df_or_matrix)
  storage.mode(mat) <- "double"
  if (!is.matrix(mat) || nrow(mat) == 0 || ncol(mat) == 0) {
    return(mat)
  }
  col_means <- suppressWarnings(colMeans(mat, na.rm = TRUE))
  col_sds <- suppressWarnings(apply(mat, 2, stats::sd, na.rm = TRUE))
  safe_sds <- ifelse(is.finite(col_sds) & col_sds > 0, col_sds, 1)
  centered <- sweep(mat, 2, col_means, "-")
  scaled <- sweep(centered, 2, safe_sds, "/")
  scaled[!is.finite(scaled)] <- 0
  scaled
}

robust_zscore_matrix_safe <- function(df_or_matrix) {
  mat <- as.matrix(df_or_matrix)
  storage.mode(mat) <- "double"
  if (!is.matrix(mat) || nrow(mat) == 0 || ncol(mat) == 0) {
    return(mat)
  }
  col_medians <- suppressWarnings(apply(mat, 2, stats::median, na.rm = TRUE))
  col_mads <- suppressWarnings(apply(mat, 2, stats::mad, na.rm = TRUE, constant = 1))
  col_sds <- suppressWarnings(apply(mat, 2, stats::sd, na.rm = TRUE))
  safe_scales <- ifelse(is.finite(col_mads) & col_mads > 0, col_mads, col_sds)
  safe_scales <- ifelse(is.finite(safe_scales) & safe_scales > 0, safe_scales, 1)
  centered <- sweep(mat, 2, col_medians, "-")
  scaled <- sweep(centered, 2, safe_scales, "/")
  scaled[!is.finite(scaled)] <- 0
  scaled
}

as_numeric_vector_safe <- function(x) {
  raw <- x
  if (is.factor(raw)) raw <- as.character(raw)
  suppressWarnings(as.numeric(raw))
}

make_unique_colname <- function(existing_names, desired_name) {
  base_name <- trimws(as.character(desired_name))
  if (!nzchar(base_name)) base_name <- "derived_feature"
  if (!(base_name %in% existing_names)) return(base_name)
  idx <- 2L
  repeat {
    candidate <- paste0(base_name, "_", idx)
    if (!(candidate %in% existing_names)) return(candidate)
    idx <- idx + 1L
  }
}

prepare_hclust_feature_matrix <- function(df_input, max_factor_levels = 20L, max_dummy_cols = 600L) {
  feature_notes <- character(0)
  dropped_columns <- character(0)
  encoded_factor_columns <- character(0)
  numeric_columns <- character(0)

  df <- as.data.frame(df_input, stringsAsFactors = FALSE)
  if (!is.data.frame(df) || nrow(df) == 0 || ncol(df) == 0) {
    return(list(
      matrix = matrix(numeric(0), nrow = nrow(df), ncol = 0),
      feature_notes = feature_notes,
      dropped_columns = dropped_columns,
      encoded_factor_columns = encoded_factor_columns,
      numeric_columns = numeric_columns
    ))
  }

  processed <- list()
  for (col_name in colnames(df)) {
    raw_col <- df[[col_name]]
    numeric_col <- as_numeric_vector_safe(raw_col)
    finite_numeric <- is.finite(numeric_col)
    numeric_share <- if (length(raw_col) > 0) mean(finite_numeric, na.rm = TRUE) else 0
    treat_as_numeric <- is.numeric(raw_col) || numeric_share >= 0.95

    if (isTRUE(treat_as_numeric)) {
      if (sum(finite_numeric) < 2) {
        dropped_columns <- c(dropped_columns, col_name)
        next
      }
      median_val <- suppressWarnings(stats::median(numeric_col[finite_numeric], na.rm = TRUE))
      numeric_col[!finite_numeric] <- median_val
      if (length(unique(numeric_col)) < 2) {
        dropped_columns <- c(dropped_columns, col_name)
        next
      }
      processed[[col_name]] <- numeric_col
      numeric_columns <- c(numeric_columns, col_name)
      if (any(!finite_numeric)) {
        feature_notes <- c(feature_notes, paste0("Imputed missing/non-numeric values in ", col_name, " with median."))
      }
      next
    }

    txt <- trimws(as.character(raw_col))
    txt[txt == ""] <- NA_character_
    observed <- txt[!is.na(txt)]
    if (length(observed) < 2) {
      dropped_columns <- c(dropped_columns, col_name)
      next
    }
    freq <- sort(table(observed), decreasing = TRUE)
    levels_keep <- names(freq)
    if (length(levels_keep) > max_factor_levels) {
      levels_keep <- levels_keep[1:max_factor_levels]
      txt[!(txt %in% levels_keep) & !is.na(txt)] <- "__OTHER__"
      levels_keep <- c(levels_keep, "__OTHER__")
      feature_notes <- c(feature_notes, paste0("Column ", col_name, " had many categories; rare levels grouped into __OTHER__."))
    }
    txt[is.na(txt)] <- "__MISSING__"
    levels_final <- unique(c(levels_keep, "__MISSING__"))
    fac <- factor(txt, levels = levels_final)
    if (nlevels(fac) < 2) {
      dropped_columns <- c(dropped_columns, col_name)
      next
    }
    processed[[col_name]] <- fac
    encoded_factor_columns <- c(encoded_factor_columns, col_name)
  }

  if (length(processed) == 0) {
    return(list(
      matrix = matrix(numeric(0), nrow = nrow(df), ncol = 0),
      feature_notes = unique(feature_notes),
      dropped_columns = unique(dropped_columns),
      encoded_factor_columns = unique(encoded_factor_columns),
      numeric_columns = unique(numeric_columns)
    ))
  }

  processed_df <- as.data.frame(processed, stringsAsFactors = FALSE, check.names = FALSE)
  design <- tryCatch(stats::model.matrix(~ . - 1, data = processed_df), error = function(e) NULL)
  if (is.null(design) || ncol(design) == 0) {
    return(list(
      matrix = matrix(numeric(0), nrow = nrow(df), ncol = 0),
      feature_notes = c(unique(feature_notes), "Unable to create design matrix from selected predictors."),
      dropped_columns = unique(dropped_columns),
      encoded_factor_columns = unique(encoded_factor_columns),
      numeric_columns = unique(numeric_columns)
    ))
  }

  design <- as.matrix(design)
  storage.mode(design) <- "double"
  finite_mask <- apply(design, 2, function(col) all(is.finite(col)))
  variance_mask <- apply(design, 2, function(col) stats::sd(col) > 0)
  keep_mask <- finite_mask & variance_mask
  if (!all(keep_mask)) {
    design <- design[, keep_mask, drop = FALSE]
  }

  if (ncol(design) > max_dummy_cols) {
    col_vars <- apply(design, 2, stats::var)
    ranked <- order(col_vars, decreasing = TRUE, na.last = NA)
    keep_cols <- ranked[seq_len(max_dummy_cols)]
    design <- design[, keep_cols, drop = FALSE]
    feature_notes <- c(feature_notes, paste0("Feature space truncated to top ", max_dummy_cols, " variance columns for stability."))
  }

  rownames(design) <- rownames(df)
  list(
    matrix = design,
    feature_notes = unique(feature_notes),
    dropped_columns = unique(dropped_columns),
    encoded_factor_columns = unique(encoded_factor_columns),
    numeric_columns = unique(numeric_columns)
  )
}

derive_biological_process_features <- function(df_numeric) {
  feature_df <- as.data.frame(df_numeric, stringsAsFactors = FALSE)
  if (!is.data.frame(feature_df) || ncol(feature_df) == 0) {
    return(list(
      data = feature_df,
      notes = character(0),
      added_features = character(0)
    ))
  }

  original_names <- colnames(feature_df)
  notes <- character(0)
  lower_names <- tolower(original_names)

  h1_idx <- match("hemoglobin1", lower_names)
  h2_idx <- match("hemoglobin2", lower_names)
  if (!is.na(h1_idx) && !is.na(h2_idx)) {
    h1 <- as_numeric_vector_safe(feature_df[[h1_idx]])
    h2 <- as_numeric_vector_safe(feature_df[[h2_idx]])
    if (length(h1) == nrow(feature_df) && length(h2) == nrow(feature_df)) {
      if (all(is.finite(h1)) && all(is.finite(h2))) {
        feature_df$hemoglobin_delta <- h2 - h1
        denom <- ifelse(abs(h1) < 1e-6, NA_real_, h1)
        ratio <- h2 / denom
        ratio[!is.finite(ratio)] <- NA_real_
        finite_ratio <- ratio[is.finite(ratio)]
        if (length(finite_ratio) >= 5) {
          q_bounds <- suppressWarnings(stats::quantile(finite_ratio, probs = c(0.01, 0.99), na.rm = TRUE, names = FALSE))
          if (length(q_bounds) == 2 && all(is.finite(q_bounds))) {
            ratio <- pmin(pmax(ratio, q_bounds[1]), q_bounds[2])
          }
        }
        ratio[!is.finite(ratio)] <- 0
        feature_df$hemoglobin_ratio <- ratio
        notes <- c(
          notes,
          "Biology-aware features added from hemoglobin process: hemoglobin_delta (hemoglobin2 - hemoglobin1) and hemoglobin_ratio (hemoglobin2 / hemoglobin1)."
        )
      }
    }
  }

  # Generic process-aware deltas/ratios for paired timepoint-like variables
  parsed <- lapply(original_names, function(name_value) {
    match_obj <- regexec("^(.+?)(\\d+)$", tolower(name_value))
    parts <- regmatches(tolower(name_value), match_obj)[[1]]
    if (length(parts) != 3) return(NULL)
    list(base = parts[2], idx = suppressWarnings(as.integer(parts[3])), original = name_value)
  })
  parsed <- parsed[!vapply(parsed, is.null, logical(1))]
  if (length(parsed) > 0) {
    by_base <- split(parsed, vapply(parsed, function(x) x$base, character(1)))
    for (base_key in names(by_base)) {
      seq_cols <- by_base[[base_key]]
      seq_cols <- seq_cols[order(vapply(seq_cols, function(x) x$idx, integer(1)))]
      if (length(seq_cols) < 2) next

      first_name <- seq_cols[[1]]$original
      last_name <- seq_cols[[length(seq_cols)]]$original
      if (identical(first_name, last_name)) next
      if (tolower(first_name) == "hemoglobin1" && tolower(last_name) == "hemoglobin2") next

      first_vals <- as_numeric_vector_safe(feature_df[[first_name]])
      last_vals <- as_numeric_vector_safe(feature_df[[last_name]])
      if (!(all(is.finite(first_vals)) && all(is.finite(last_vals)))) next

      safe_base <- gsub("[^a-z0-9]+", "_", base_key)
      safe_base <- gsub("^_+|_+$", "", safe_base)
      if (!nzchar(safe_base)) safe_base <- "series"
      existing_names <- colnames(feature_df)

      delta_name <- make_unique_colname(existing_names, paste0(safe_base, "_delta"))
      feature_df[[delta_name]] <- last_vals - first_vals
      existing_names <- colnames(feature_df)

      ratio_name <- make_unique_colname(existing_names, paste0(safe_base, "_ratio"))
      denom <- ifelse(abs(first_vals) < 1e-6, NA_real_, first_vals)
      ratio_vals <- last_vals / denom
      ratio_vals[!is.finite(ratio_vals)] <- 0
      feature_df[[ratio_name]] <- ratio_vals

      notes <- c(
        notes,
        paste0(
          "Process-aware features added for series '", base_key,
          "': ", delta_name, " (", last_name, " - ", first_name, "), ",
          ratio_name, " (", last_name, " / ", first_name, ")."
        )
      )
    }
  }

  added_features <- setdiff(colnames(feature_df), original_names)
  list(
    data = feature_df,
    notes = notes,
    added_features = added_features
  )
}

resolve_labels_for_plot <- function(plot_key = "default") {
  key <- tolower(trimws(as.character(plot_key[1])))
  if (key == "") key <- "default"

  if (!is.null(custom_plot_target) && custom_plot_target != "" && key != custom_plot_target) {
    return(list())
  }

  if (has_labels_by_plot) {
    if (!is.null(custom_plot_labels_by_plot[[key]]) && length(custom_plot_labels_by_plot[[key]]) > 0) {
      return(custom_plot_labels_by_plot[[key]])
    }
    if (!is.null(custom_plot_labels_by_plot[["default"]]) && length(custom_plot_labels_by_plot[["default"]]) > 0) {
      return(custom_plot_labels_by_plot[["default"]])
    }
    return(list())
  }

  # Backward-compatible fallback for legacy flat payload.
  fallback_fields <- c(
    "title", "x", "y", "caption",
    "title_color", "x_color", "y_color", "caption_color",
    "title_x_position", "title_y_position",
    "x_label_x_position", "x_label_y_position",
    "y_label_x_position", "y_label_y_position",
    "title_size", "x_size", "y_size", "axis_tick_size",
    "x_scale_type", "y_scale_type",
    "x_tick_mode", "y_tick_mode",
    "x_tick_count", "y_tick_count",
    "x_tick_interval", "y_tick_interval",
    "x_min", "x_max", "y_min", "y_max",
    "title_position", "title_steps",
    "x_position", "x_steps",
    "y_position", "y_steps",
    "legend",
    "legend_title",
    "legend_title_color",
    "legend_text_color",
    "legend_items",
    "elements",
    "custom_elements"
  )
  out <- list()
  for (field_name in fallback_fields) {
    if (!is.null(custom_plot_labels[[field_name]])) {
      out[[field_name]] <- custom_plot_labels[[field_name]]
    }
  }
  out
}

parse_logical_flag <- function(value, default = TRUE) {
  if (is.null(value) || length(value) == 0) return(isTRUE(default))
  if (is.logical(value)) return(isTRUE(value[1]))
  if (is.numeric(value)) {
    num_val <- suppressWarnings(as.numeric(value[1]))
    if (!is.finite(num_val)) return(isTRUE(default))
    return(num_val != 0)
  }
  txt <- tolower(trimws(as.character(value[1])))
  if (txt %in% c("true", "t", "1", "yes", "y", "on")) return(TRUE)
  if (txt %in% c("false", "f", "0", "no", "n", "off")) return(FALSE)
  isTRUE(default)
}

pca_auto_clustering_enabled <- parse_logical_flag(
  plot_colors_list[["pca_auto_clustering_enabled"]],
  default = FALSE
)

manual_cluster_k_enabled <- parse_logical_flag(
  plot_colors_list[["manual_kmeans_verification_enabled"]],
  default = FALSE
)
manual_cluster_k_requested <- if (!is.null(plot_colors_list[["manual_kmeans_verification_k"]])) {
  suppressWarnings(as.integer(plot_colors_list[["manual_kmeans_verification_k"]][1]))
} else {
  NA_integer_
}

resolve_plot_element_flag <- function(labels_cfg, element_key, default = TRUE) {
  cfg <- to_plain_list(labels_cfg)
  elements_cfg <- to_plain_list(cfg$elements)
  if (!is.null(elements_cfg[[element_key]])) {
    return(parse_logical_flag(elements_cfg[[element_key]], default))
  }
  if (!is.null(cfg[[element_key]])) {
    return(parse_logical_flag(cfg[[element_key]], default))
  }
  isTRUE(default)
}

resolve_plot_legend_symbol_shape <- function(symbol) {
  normalized <- tolower(trimws(as.character(symbol)[1]))
  if (length(normalized) == 0 || is.na(normalized) || !nzchar(normalized)) normalized <- "circle"
  normalized <- gsub("[[:space:]-]+", "_", normalized)
  if (normalized %in% c("arrow_down", "downarrow", "arrowdown", "down_triangle", "downward_arrow", "downwards_arrow")) {
    normalized <- "down_arrow"
  }
  switch(
    normalized,
    square = 15,
    diamond = 18,
    triangle = 17,
    down_arrow = 25,
    plus = 3,
    cross = 4,
    circle = 16,
    16
  )
}

resolve_plot_legend_item_style <- function(labels_cfg, analysis_key) {
  first_value <- function(value, fallback = "") {
    text <- if (is.null(value) || length(value) == 0) "" else trimws(as.character(value[1]))
    if (is.na(text) || !nzchar(text)) fallback else text
  }
  legend_cfg <- to_plain_list(to_plain_list(labels_cfg)$legend)
  items <- extract_legend_items_config(legend_cfg$items)
  for (item_raw in items) {
    item <- to_plain_list(item_raw)
    item_key <- first_value(item$analysis_key, first_value(item$key))
    if (!identical(item_key, analysis_key) || !parse_logical_flag(item$enabled, TRUE)) next
    mark_type <- tolower(first_value(item$mark_type, "point"))
    if (!mark_type %in% c("point", "line", "box", "boxplot", "boxplot_solid", "fill")) mark_type <- "point"
    symbol <- first_value(item$symbol, "circle")
    shape <- resolve_plot_legend_symbol_shape(symbol)
    if (identical(mark_type, "box")) shape <- 22
    if (identical(mark_type, "fill")) shape <- 15
    color <- trimws(as.character(if (is.null(item$color)) "" else item$color[1]))
    if (!is_valid_color_value(color)) color <- NA_character_
    line_type <- tolower(first_value(item$line_type, "solid"))
    if (!line_type %in% c("solid", "dashed", "dotted", "dotdash", "longdash", "twodash")) line_type <- "solid"
    line_width <- suppressWarnings(as.numeric(item$line_width))
    if (length(line_width) == 0 || !is.finite(line_width[1])) line_width <- 0.8
    return(list(
      mark_type = mark_type,
      shape = shape,
      color = color,
      color_override = parse_logical_flag(item$color_override, FALSE),
      line_type = line_type,
      line_width = max(0.2, min(2, line_width[1]))
    ))
  }
  NULL
}

apply_legend_item_style_to_plot <- function(plot, analysis_key, style, color = NA_character_) {
  if (is.null(style) || is.null(plot$layers)) return(plot)
  key <- sub("^element::", "", analysis_key)
  target_geoms <- switch(key,
    box = "GeomBoxplot", inner_box = "GeomBoxplot", outliers = "GeomBoxplot",
    violin = "GeomViolin", mean_ci = "GeomErrorbar", mean_point = "GeomPoint",
    median = "GeomPoint", raw_points = "GeomPoint", points_left = "GeomPoint",
    points = "GeomPoint", frequency_points = "GeomPoint", observations = "GeomPoint",
    posthoc_letters = "GeomText", density = "GeomDensity", histogram = "GeomBar",
    bars = c("GeomBar", "GeomCol"), slices = "GeomBar", tiles = c("GeomTile", "GeomRect"),
    area = "GeomArea", line = "GeomLine", frequency_line = "GeomLine", mean_line = "GeomLine",
    character()
  )
  tagged_indexes <- which(vapply(plot$layers, function(layer) analysis_key %in% layer$ngr_legend_keys || identical(layer$ngr_legend_key, analysis_key), logical(1)))
  if (length(target_geoms) == 0 && length(tagged_indexes) == 0) return(plot)
  layer_geom <- function(layer) class(layer$geom)[1]
  target_indexes <- if (length(tagged_indexes) > 0) tagged_indexes else which(vapply(plot$layers, function(layer) layer_geom(layer) %in% target_geoms, logical(1)))
  if (length(tagged_indexes) == 0 && key %in% c("mean_point", "median")) {
    column <- if (key == "mean_point") "mean" else "median"
    target_indexes <- target_indexes[vapply(target_indexes, function(index) {
      layer <- plot$layers[[index]]
      data <- layer$data
      if (!is.data.frame(data)) data <- plot$data
      is.data.frame(data) && column %in% names(data)
    }, logical(1))]
  } else if (key %in% c("raw_points", "points_left")) {
    position_name <- if (key == "raw_points") "PositionJitter" else "PositionNudge"
    target_indexes <- target_indexes[vapply(target_indexes, function(index) {
      position_name %in% class(plot$layers[[index]]$position)
    }, logical(1))]
  } else if (key %in% c("points", "frequency_points", "observations")) {
    target_indexes <- target_indexes[vapply(target_indexes, function(index) {
      data <- plot$layers[[index]]$data
      is.null(data) || inherits(data, "waiver") || identical(data, plot$data)
    }, logical(1))]
  }
  if (length(target_indexes) != 1) return(plot)

  layer <- plot$layers[[target_indexes]]
  if (is.null(layer$aes_params)) layer$aes_params <- list()
  current_geom <- layer_geom(layer)
  layer_mapping <- if (is.null(layer$mapping) || length(layer$mapping) == 0) plot$mapping else layer$mapping
  has_xy_mapping <- !is.null(layer_mapping$x) && !is.null(layer_mapping$y)
  can_switch_point_line <- inherits(layer$stat, "StatIdentity") && has_xy_mapping
  if (!is.na(color)) {
    if (identical(key, "outliers") && identical(current_geom, "GeomBoxplot")) {
      if (is.null(layer$geom_params)) layer$geom_params <- list()
      layer$geom_params$outlier.colour <- color
    } else {
      layer$aes_params$colour <- color
      layer$aes_params$fill <- color
    }
  }
  if (length(tagged_indexes) > 0) {
    if (identical(style$mark_type, "line")) {
      layer$aes_params$linetype <- style$line_type
      layer$aes_params$linewidth <- style$line_width
    } else {
      if (is.data.frame(layer$data) && all(c("x", "xend", "y") %in% names(layer$data))) {
        layer$data$x <- (as.numeric(layer$data$x) + as.numeric(layer$data$xend)) / 2
      }
      layer$geom <- ggplot2::GeomPoint
      layer$mapping <- ggplot2::aes(x = x, y = y)
      layer$aes_params[c("linetype", "linewidth")] <- NULL
      layer$aes_params$shape <- style$shape
    }
  } else if (identical(style$mark_type, "line")) {
    if (identical(current_geom, "GeomPoint") && can_switch_point_line) {
      layer$geom <- ggplot2::GeomLine
      layer$mapping$group <- rlang::quo(1)
      layer$aes_params[c("shape", "size", "stroke")] <- NULL
    }
    if (current_geom %in% c("GeomPoint", "GeomLine", "GeomPath", "GeomSegment", "GeomErrorbar")) {
      layer$aes_params$linetype <- style$line_type
      layer$aes_params$linewidth <- style$line_width
    }
  } else if (identical(style$mark_type, "point")) {
    if (identical(key, "outliers") && identical(current_geom, "GeomBoxplot")) {
      if (is.null(layer$geom_params)) layer$geom_params <- list()
      layer$geom_params$outlier.shape <- style$shape
    } else if (current_geom %in% c("GeomLine", "GeomPath") && can_switch_point_line) {
      layer$geom <- ggplot2::GeomPoint
      layer$aes_params[c("linetype", "linewidth")] <- NULL
    }
    if (current_geom == "GeomPoint" || (current_geom %in% c("GeomLine", "GeomPath") && can_switch_point_line)) {
      layer$aes_params$shape <- style$shape
    }
  } else if (identical(style$mark_type, "box")) {
    if (current_geom == "GeomPoint") layer$aes_params$shape <- 22
  } else if (identical(style$mark_type, "fill")) {
    if (current_geom == "GeomPoint") layer$aes_params$shape <- 15
  }
  point_shape <- suppressWarnings(as.numeric(layer$aes_params$shape[1]))
  if (length(point_shape) == 1 && is.finite(point_shape) && point_shape %in% c(21, 22, 23, 24, 25)) {
    if (is.null(layer$aes_params$fill) && !is.null(layer$aes_params$colour)) {
      layer$aes_params$fill <- layer$aes_params$colour
    }
    mapping_is_empty <- function(value) is.null(value) || inherits(value, "waiver") || length(value) == 0
    layer_fill_mapping <- if (mapping_is_empty(layer$mapping)) NULL else layer$mapping$fill
    plot_fill_mapping <- if (mapping_is_empty(plot$mapping)) NULL else plot$mapping$fill
    if (is.null(layer_fill_mapping) && is.null(plot_fill_mapping)) {
      color_mapping <- if (mapping_is_empty(layer$mapping)) NULL else layer$mapping$colour
      if (is.null(color_mapping) && !mapping_is_empty(layer$mapping)) color_mapping <- layer$mapping$color
      if (is.null(color_mapping) && !mapping_is_empty(plot$mapping)) color_mapping <- plot$mapping$colour
      if (is.null(color_mapping) && !mapping_is_empty(plot$mapping)) color_mapping <- plot$mapping$color
      if (!is.null(color_mapping)) {
        if (mapping_is_empty(layer$mapping)) layer$mapping <- ggplot2::aes()
        layer$mapping$fill <- color_mapping
      }
    }
  }
  plot$layers[[target_indexes]] <- layer
  plot
}

apply_legend_item_symbol_to_plot <- function(plot, use_fill = FALSE) {
  if (is.null(plot$layers)) return(plot)
  for (index in seq_along(plot$layers)) {
    layer <- plot$layers[[index]]
    if (!identical(class(layer$geom)[1], "GeomPoint")) next
    layer_mapping <- layer$mapping
    plot_mapping <- plot$mapping
    mapping_is_empty <- function(value) is.null(value) || inherits(value, "waiver") || length(value) == 0
    if (mapping_is_empty(layer_mapping)) layer_mapping <- list()
    if (mapping_is_empty(plot_mapping)) plot_mapping <- list()
    # A layer can define its own x/y mappings and still inherit color grouping
    # from the plot. Resolve each grouping aesthetic independently so that
    # local mappings do not hide inherited color/fill mappings.
    group_mapping <- layer_mapping$colour
    if (is.null(group_mapping)) group_mapping <- layer_mapping$color
    if (is.null(group_mapping)) group_mapping <- layer_mapping$fill
    if (is.null(group_mapping)) group_mapping <- plot_mapping$colour
    if (is.null(group_mapping)) group_mapping <- plot_mapping$color
    if (is.null(group_mapping)) group_mapping <- plot_mapping$fill
    if (is.null(group_mapping)) next
    if (mapping_is_empty(layer$mapping)) layer$mapping <- ggplot2::aes()
    layer$mapping$shape <- group_mapping
    if (isTRUE(use_fill) && is.null(layer_mapping$fill) && is.null(plot_mapping$fill)) {
      layer$mapping$fill <- group_mapping
    }
    plot$layers[[index]] <- layer
  }
  plot
}

resolve_plot_element_numeric <- function(labels_cfg, element_key, default = 0, min_val = -5, max_val = 5) {
  cfg <- to_plain_list(labels_cfg)
  elements_cfg <- to_plain_list(cfg$elements)
  raw_value <- NULL
  if (!is.null(elements_cfg[[element_key]])) {
    raw_value <- elements_cfg[[element_key]]
  } else if (!is.null(cfg[[element_key]])) {
    raw_value <- cfg[[element_key]]
  }
  numeric_value <- suppressWarnings(as.numeric(raw_value[1]))
  if (length(numeric_value) == 0 || !is.finite(numeric_value[1])) {
    numeric_value <- as.numeric(default)
  }
  numeric_value <- numeric_value[1]
  numeric_value <- max(as.numeric(min_val), min(as.numeric(max_val), numeric_value))
  as.numeric(numeric_value)
}

extract_custom_elements_config <- function(value) {
  out <- list()
  if (is.null(value)) return(out)

  if (is.data.frame(value)) {
    if (nrow(value) == 0) return(out)
    for (i in seq_len(nrow(value))) {
      out[[length(out) + 1]] <- to_plain_list(value[i, , drop = FALSE])
    }
    return(out)
  }

  if (!is.list(value)) return(out)
  if (length(value) == 0) return(out)

  if (is.null(names(value))) {
    for (item in value) {
      if (is.null(item)) next
      if (is.data.frame(item)) {
        if (nrow(item) == 0) next
        for (i in seq_len(nrow(item))) {
          out[[length(out) + 1]] <- to_plain_list(item[i, , drop = FALSE])
        }
      } else if (is.list(item)) {
        out[[length(out) + 1]] <- to_plain_list(item)
      }
    }
    return(out)
  }

  child_is_object <- vapply(value, function(item) is.list(item) || is.data.frame(item), logical(1))
  if (any(child_is_object)) {
    for (item in value) {
      if (is.null(item)) next
      if (is.data.frame(item)) {
        if (nrow(item) == 0) next
        for (i in seq_len(nrow(item))) {
          out[[length(out) + 1]] <- to_plain_list(item[i, , drop = FALSE])
        }
      } else if (is.list(item)) {
        out[[length(out) + 1]] <- to_plain_list(item)
      }
    }
    if (length(out) > 0) return(out)
  }

  out[[1]] <- to_plain_list(value)
  out
}


extract_legend_items_config <- function(value) {
  out <- list()
  if (is.null(value)) return(out)

  if (is.data.frame(value)) {
    if (nrow(value) == 0) return(out)
    for (i in seq_len(nrow(value))) {
      out[[length(out) + 1]] <- to_plain_list(value[i, , drop = FALSE])
    }
    return(out)
  }

  if (!is.list(value)) return(out)
  if (length(value) == 0) return(out)

  if (is.null(names(value))) {
    for (item in value) {
      if (is.null(item)) next
      if (is.data.frame(item)) {
        if (nrow(item) == 0) next
        for (i in seq_len(nrow(item))) {
          out[[length(out) + 1]] <- to_plain_list(item[i, , drop = FALSE])
        }
      } else if (is.list(item)) {
        out[[length(out) + 1]] <- to_plain_list(item)
      }
    }
    return(out)
  }

  child_is_object <- vapply(value, function(item) is.list(item) || is.data.frame(item), logical(1))
  if (any(child_is_object)) {
    for (item in value) {
      if (is.null(item)) next
      if (is.data.frame(item)) {
        if (nrow(item) == 0) next
        for (i in seq_len(nrow(item))) {
          out[[length(out) + 1]] <- to_plain_list(item[i, , drop = FALSE])
        }
      } else if (is.list(item)) {
        out[[length(out) + 1]] <- to_plain_list(item)
      }
    }
    if (length(out) > 0) return(out)
  }

  out[[1]] <- to_plain_list(value)
  out
}

apply_custom_labels <- function(p, plot_key = "default") {
  if (is.null(p) || !inherits(p, "ggplot")) return(p)
  labels_cfg <- to_plain_list(resolve_labels_for_plot(plot_key))
  show_caption <- resolve_plot_element_flag(labels_cfg, "show_caption", TRUE)
  new_labs <- list()
  if (!is.null(labels_cfg$title) && labels_cfg$title != "") {
    new_labs$title <- labels_cfg$title
  }
  if (!is.null(labels_cfg$x) && labels_cfg$x != "") {
    new_labs$x <- labels_cfg$x
  }
  if (!is.null(labels_cfg$y) && labels_cfg$y != "") {
    new_labs$y <- labels_cfg$y
  }
  if (!show_caption) {
    new_labs$caption <- NULL
  } else if (!is.null(labels_cfg$caption) && labels_cfg$caption != "") {
    new_labs$caption <- labels_cfg$caption
  }
  if (length(new_labs) > 0) {
    p <- p + do.call(ggplot2::labs, new_labs)
  }
  title_position <- normalize_position(labels_cfg$title_position, c("left", "center", "right"), "center")
  title_steps <- normalize_steps(labels_cfg$title_steps, fallback = 0L)
  x_position <- normalize_position(labels_cfg$x_position, c("left", "center", "right"), "center")
  x_steps <- normalize_steps(labels_cfg$x_steps, fallback = 0L)
  y_position <- normalize_position(labels_cfg$y_position, c("up", "center", "down"), "center")
  y_steps <- normalize_steps(labels_cfg$y_steps, fallback = 0L)
  title_x <- normalize_position_percent(labels_cfg$title_x_position, fallback = resolve_horizontal_justification(title_position, title_steps) * 100)
  title_y <- normalize_position_percent(labels_cfg$title_y_position, fallback = resolve_vertical_justification("center", 0) * 100)
  x_label_x <- normalize_position_percent(labels_cfg$x_label_x_position, fallback = resolve_horizontal_justification(x_position, x_steps) * 100)
  x_label_y <- normalize_position_percent(labels_cfg$x_label_y_position, fallback = 50)
  y_label_x <- normalize_position_percent(labels_cfg$y_label_x_position, fallback = 50)
  y_label_y <- normalize_position_percent(labels_cfg$y_label_y_position, fallback = resolve_vertical_justification(y_position, y_steps) * 100)
  title_size <- suppressWarnings(as.numeric(labels_cfg$title_size))
  x_size <- suppressWarnings(as.numeric(labels_cfg$x_size))
  y_size <- suppressWarnings(as.numeric(labels_cfg$y_size))
  axis_tick_size <- suppressWarnings(as.numeric(labels_cfg$axis_tick_size))
  if ((length(axis_tick_size) == 0 || !is.finite(axis_tick_size[1])) && !is.null(labels_cfg$tick_size)) {
    axis_tick_size <- suppressWarnings(as.numeric(labels_cfg$tick_size))
  }
  first_text_or_fallback <- function(value, fallback = "") {
    if (is.null(value) || length(value) == 0) return(fallback)
    txt <- trimws(as.character(value[1]))
    if (!nzchar(txt)) return(fallback)
    txt
  }
  normalize_axis_scale_type <- function(value, fallback = "auto") {
    txt <- tolower(first_text_or_fallback(value, fallback))
    if (txt %in% c("auto", "linear", "log10")) return(txt)
    fallback
  }
  normalize_axis_tick_mode <- function(value, fallback = "auto") {
    txt <- tolower(first_text_or_fallback(value, fallback))
    if (txt %in% c("auto", "count", "interval")) return(txt)
    fallback
  }
  parse_positive_number <- function(value) {
    if (is.null(value) || length(value) == 0) return(NA_real_)
    num <- suppressWarnings(as.numeric(value[1]))
    if (length(num) == 0 || !is.finite(num[1]) || num[1] <= 0) return(NA_real_)
    as.numeric(num[1])
  }
  parse_optional_number <- function(value) {
    if (is.null(value) || length(value) == 0) return(NA_real_)
    num <- suppressWarnings(as.numeric(value[1]))
    if (length(num) == 0 || !is.finite(num[1])) return(NA_real_)
    as.numeric(num[1])
  }
  normalize_tick_count <- function(value, fallback = 6L) {
    if (is.null(value) || length(value) == 0) return(as.integer(fallback))
    num <- suppressWarnings(as.numeric(value[1]))
    if (length(num) == 0 || !is.finite(num[1])) num <- fallback
    as.integer(max(2, min(40, round(num[1]))))
  }

  x_scale_type <- normalize_axis_scale_type(labels_cfg$x_scale_type, "auto")
  y_scale_type <- normalize_axis_scale_type(labels_cfg$y_scale_type, "auto")
  x_tick_mode <- normalize_axis_tick_mode(labels_cfg$x_tick_mode, "auto")
  y_tick_mode <- normalize_axis_tick_mode(labels_cfg$y_tick_mode, "auto")
  x_tick_count <- normalize_tick_count(labels_cfg$x_tick_count, fallback = 6L)
  y_tick_count <- normalize_tick_count(labels_cfg$y_tick_count, fallback = 6L)
  x_tick_interval <- parse_positive_number(labels_cfg$x_tick_interval)
  y_tick_interval <- parse_positive_number(labels_cfg$y_tick_interval)
  if (is.finite(x_tick_interval) && x_tick_interval > 0) x_tick_mode <- "interval"
  if (is.finite(y_tick_interval) && y_tick_interval > 0) y_tick_mode <- "interval"
  x_min <- parse_optional_number(labels_cfg$x_min)
  x_max <- parse_optional_number(labels_cfg$x_max)
  y_min <- parse_optional_number(labels_cfg$y_min)
  y_max <- parse_optional_number(labels_cfg$y_max)

  if (length(title_size) == 0 || !is.finite(title_size[1])) title_size <- NA_real_ else title_size <- max(6, min(72, title_size[1]))
  if (length(x_size) == 0 || !is.finite(x_size[1])) x_size <- NA_real_ else x_size <- max(6, min(72, x_size[1]))
  if (length(y_size) == 0 || !is.finite(y_size[1])) y_size <- NA_real_ else y_size <- max(6, min(72, y_size[1]))
  if (length(axis_tick_size) == 0 || !is.finite(axis_tick_size[1])) axis_tick_size <- NA_real_ else axis_tick_size <- max(6, min(72, axis_tick_size[1]))

  title_theme_args <- list(
    hjust = title_x / 100,
    vjust = 0.5 + (50 - title_y) * 0.05
  )
  optional_label_color <- function(value) {
    if (is.null(value) || length(value) == 0) return(NULL)
    candidate <- trimws(as.character(value[1]))
    if (!nzchar(candidate) || !is_valid_color_value(candidate)) return(NULL)
    candidate
  }
  title_color <- optional_label_color(labels_cfg$title_color)
  x_color <- optional_label_color(labels_cfg$x_color)
  y_color <- optional_label_color(labels_cfg$y_color)
  caption_color <- optional_label_color(labels_cfg$caption_color)
  if (!is.null(title_color)) title_theme_args$color <- title_color
  if (!is.na(title_size)) title_theme_args$size <- title_size

  x_theme_args <- list(
    hjust = x_label_x / 100,
    vjust = 0.5 + (50 - x_label_y) * 0.05
  )
  if (!is.null(x_color)) x_theme_args$color <- x_color
  if (!is.na(x_size)) x_theme_args$size <- x_size

  y_theme_args <- list(
    hjust = 1 - y_label_y / 100,
    vjust = 1 + (50 - y_label_x) * 0.04
  )
  if (!is.null(y_color)) y_theme_args$color <- y_color
  if (!is.na(y_size)) y_theme_args$size <- y_size

  theme_args <- list(
    plot.title = do.call(ggplot2::element_text, title_theme_args),
    axis.title.x = do.call(ggplot2::element_text, x_theme_args),
    axis.title.y = do.call(ggplot2::element_text, y_theme_args)
  )
  theme_args$axis.title.y.left <- do.call(ggplot2::element_text, y_theme_args)
  right_y_theme_args <- y_theme_args
  right_y_theme_args$hjust <- y_label_y / 100
  right_y_theme_args$vjust <- 1 - (50 - y_label_x) * 0.04
  theme_args$axis.title.y.right <- do.call(ggplot2::element_text, right_y_theme_args)
  if (!is.null(caption_color)) theme_args$plot.caption <- ggplot2::element_text(color = caption_color)
  if (!is.na(axis_tick_size)) {
    theme_args$axis.text <- ggplot2::element_text(size = axis_tick_size)
  }

  p <- p + do.call(ggplot2::theme, theme_args)

  resolved_plot_key <- tolower(trimws(as.character(plot_key[1])))
  if (!nzchar(resolved_plot_key)) resolved_plot_key <- "default"

  # Apply global grid styles from Plot Elements for all non-exploratory plots.
  # Exploratory charts already manage grid style internally with color-aware logic.
  if (resolved_plot_key != "exploratory_chart_plot") {
    grid_keys <- c("show_grid", "show_paper_grid", "show_dashed_grid", "show_dotted_grid", "show_x_grid_only", "show_y_grid_only")
    elements_cfg <- to_plain_list(labels_cfg$elements)
    has_grid_control <- any(grid_keys %in% names(elements_cfg)) || any(grid_keys %in% names(labels_cfg))

    if (isTRUE(has_grid_control)) {
      show_grid <- resolve_plot_element_flag(labels_cfg, "show_grid", TRUE)
      show_paper_grid <- resolve_plot_element_flag(labels_cfg, "show_paper_grid", FALSE)
      show_dashed_grid <- resolve_plot_element_flag(labels_cfg, "show_dashed_grid", FALSE)
      show_dotted_grid <- resolve_plot_element_flag(labels_cfg, "show_dotted_grid", FALSE)
      show_x_grid_only <- resolve_plot_element_flag(labels_cfg, "show_x_grid_only", FALSE)
      show_y_grid_only <- resolve_plot_element_flag(labels_cfg, "show_y_grid_only", FALSE)

      grid_linetype <- if (isTRUE(show_dotted_grid)) "dotted" else if (isTRUE(show_dashed_grid)) "dashed" else "solid"
      minor_linetype <- if (isTRUE(show_dotted_grid) || isTRUE(show_dashed_grid)) "dotted" else "solid"

      if (!isTRUE(show_grid)) {
        p <- p + ggplot2::theme(
          panel.grid.major = ggplot2::element_blank(),
          panel.grid.minor = ggplot2::element_blank()
        )
      } else if (isTRUE(show_paper_grid)) {
        p <- p + ggplot2::theme(
          panel.background = ggplot2::element_rect(fill = "#fffdf2", color = "#d8d2b6", linewidth = 0.42),
          plot.background = ggplot2::element_rect(fill = "#fffef8", color = NA),
          panel.grid.major = ggplot2::element_line(color = "#d6d0b4", linewidth = 0.42, linetype = grid_linetype),
          panel.grid.minor = ggplot2::element_line(color = "#ece5c7", linewidth = 0.26, linetype = minor_linetype),
          panel.border = ggplot2::element_rect(color = "#d8d2b6", fill = NA, linewidth = 0.42)
        )
      } else {
        p <- p + ggplot2::theme(
          panel.grid.major = ggplot2::element_line(color = "#cbd5e1", linewidth = 0.42, linetype = grid_linetype),
          panel.grid.minor = ggplot2::element_line(color = "#e2e8f0", linewidth = 0.26, linetype = minor_linetype)
        )
      }

      if (isTRUE(show_x_grid_only) && !isTRUE(show_y_grid_only)) {
        p <- p + ggplot2::theme(
          panel.grid.major.y = ggplot2::element_blank(),
          panel.grid.minor.y = ggplot2::element_blank()
        )
      } else if (isTRUE(show_y_grid_only) && !isTRUE(show_x_grid_only)) {
        p <- p + ggplot2::theme(
          panel.grid.major.x = ggplot2::element_blank(),
          panel.grid.minor.x = ggplot2::element_blank()
        )
      }
    }
  }

  parse_optional_color <- function(value) {
    if (is.null(value) || length(value) == 0) return(NA_character_)
    color_text <- trimws(as.character(value[1]))
    if (!nzchar(color_text)) return(NA_character_)
    if (!is_valid_color_value(color_text)) return(NA_character_)
    color_text
  }

  legend_cfg <- to_plain_list(labels_cfg$legend)
  legend_title <- first_text_or_fallback(
    if (!is.null(legend_cfg$title)) legend_cfg$title else labels_cfg$legend_title,
    ""
  )
  legend_title_color <- parse_optional_color(
    if (!is.null(legend_cfg$title_color)) legend_cfg$title_color else labels_cfg$legend_title_color
  )
  legend_text_color <- parse_optional_color(
    if (!is.null(legend_cfg$text_color)) legend_cfg$text_color else labels_cfg$legend_text_color
  )
  legend_position <- tolower(trimws(first_text_or_fallback(legend_cfg$position, "auto")))
  if (!legend_position %in% c("right", "left", "top", "bottom", "inside", "none")) legend_position <- "auto"
  legend_inside_x <- suppressWarnings(as.numeric(legend_cfg$r_x))
  legend_inside_y <- suppressWarnings(as.numeric(legend_cfg$r_y))
  if (length(legend_inside_x) == 0 || !is.finite(legend_inside_x[1])) legend_inside_x <- 98
  if (length(legend_inside_y) == 0 || !is.finite(legend_inside_y[1])) legend_inside_y <- 98
  legend_inside_x <- max(0, min(100, legend_inside_x[1])) / 100
  legend_inside_y <- max(0, min(100, legend_inside_y[1])) / 100

  legend_items_raw <- extract_legend_items_config(
    if (!is.null(legend_cfg$items)) legend_cfg$items else labels_cfg$legend_items
  )
  legend_item_values <- c()
  legend_item_labels <- c()
  legend_item_configs <- list()
  legend_item_group_ids <- character(0)
  legend_item_analysis_keys <- character(0)
  legend_item_color_keys <- character(0)
  legend_groups_raw <- extract_legend_items_config(legend_cfg$groups)
  legend_group_titles <- character(0)
  legend_group_configs <- list()
  for (group_raw in legend_groups_raw) {
    group_cfg <- to_plain_list(group_raw)
    group_id <- first_text_or_fallback(group_cfg$id, "")
    group_title <- first_text_or_fallback(group_cfg$title, "")
    group_position <- tolower(trimws(first_text_or_fallback(group_cfg$position, "right")))
    if (!group_position %in% c("right", "left", "top", "bottom", "inside")) group_position <- "right"
    group_x <- suppressWarnings(as.numeric(group_cfg$x))
    group_y <- suppressWarnings(as.numeric(group_cfg$y))
    group_width <- suppressWarnings(as.numeric(group_cfg$width))
    if (length(group_x) == 0) group_x <- NA_real_
    if (length(group_y) == 0) group_y <- NA_real_
    if (length(group_width) == 0) group_width <- NA_real_
    group_x <- group_x[1]
    group_y <- group_y[1]
    group_width <- group_width[1]
    if (!is.finite(group_x)) group_x <- 50
    if (!is.finite(group_y)) group_y <- 50
    if (!is.finite(group_width)) group_width <- 1.8
    group_x <- max(0, min(100, group_x)) / 100
    group_y <- max(0, min(100, group_y)) / 100
    group_width <- max(0.8, min(3.2, group_width))
    if (nzchar(group_id)) {
      legend_group_titles[group_id] <- group_title
      legend_group_configs[[group_id]] <- list(
        title = group_title,
        position = group_position,
        x = group_x,
        y = group_y,
        width = group_width
      )
    }
  }
  if (length(legend_items_raw) > 0) {
    for (item_raw in legend_items_raw) {
      item_cfg <- to_plain_list(item_raw)
      if (!parse_logical_flag(item_cfg$enabled, TRUE)) next
      key_text <- first_text_or_fallback(
        if (!is.null(item_cfg$key)) item_cfg$key else item_cfg$id,
        ""
      )
      if (!nzchar(key_text)) next
      analysis_key_text <- first_text_or_fallback(item_cfg$analysis_key, key_text)
      color_key_text <- first_text_or_fallback(item_cfg$color_key, "")
      label_text <- first_text_or_fallback(item_cfg$label, key_text)
      color_text <- parse_optional_color(item_cfg$color)
      color_override <- parse_logical_flag(item_cfg$color_override, FALSE)
      legend_item_analysis_keys[key_text] <- analysis_key_text
      legend_item_color_keys[key_text] <- color_key_text
      legend_item_labels[key_text] <- label_text
      if (!is.na(color_text)) {
        legend_item_values[key_text] <- color_text
      }
      mark_type <- tolower(trimws(as.character(if (is.null(item_cfg$mark_type)) "point" else item_cfg$mark_type)))
      symbol <- tolower(trimws(as.character(if (is.null(item_cfg$symbol)) "circle" else item_cfg$symbol)))
      line_type <- tolower(trimws(as.character(if (is.null(item_cfg$line_type)) "solid" else item_cfg$line_type)))
      line_width <- suppressWarnings(as.numeric(if (is.null(item_cfg$line_width)) 0.8 else item_cfg$line_width))
      group_id <- first_text_or_fallback(item_cfg$group_id, "")
      legend_item_group_ids[key_text] <- group_id
      legend_item_configs[[key_text]] <- list(
        mark_type = mark_type,
        symbol = symbol,
        line_type = line_type,
        line_width = line_width,
        group_id = group_id,
        color_override = color_override
      )
    }
  }

  if (nzchar(legend_title)) {
    p <- p + ggplot2::labs(color = legend_title, fill = legend_title)
  }
  legend_theme_args <- list()
  if (!is.na(legend_title_color)) {
    legend_theme_args$legend.title <- ggplot2::element_text(color = legend_title_color)
  }
  if (!is.na(legend_text_color)) {
    legend_theme_args$legend.text <- ggplot2::element_text(color = legend_text_color)
  }
  if (length(legend_theme_args) > 0) {
    p <- p + do.call(ggplot2::theme, legend_theme_args)
  }

  is_discrete_scale <- function(scale_obj) {
    if (is.null(scale_obj)) return(FALSE)
    discrete_flag <- tryCatch(scale_obj$is_discrete(), error = function(e) NA)
    if (is.logical(discrete_flag) && length(discrete_flag) > 0 && !is.na(discrete_flag[1])) {
      return(isTRUE(discrete_flag[1]))
    }
    cls <- paste(class(scale_obj), collapse = " ")
    if (grepl("Discrete", cls)) return(TRUE)
    if (grepl("Continuous", cls)) return(FALSE)
    FALSE
  }

  get_scale_levels <- function(scale_obj) {
    if (is.null(scale_obj)) return(character(0))
    levels <- character(0)
    levels <- tryCatch(as.character(scale_obj$get_limits()), error = function(e) character(0))
    levels <- levels[nzchar(levels)]
    if (length(levels) == 0) {
      levels <- tryCatch(as.character(scale_obj$range$range), error = function(e) character(0))
      levels <- levels[nzchar(levels)]
    }
    unique(levels)
  }

  get_scale_colors <- function(scale_obj, levels_vec) {
    if (is.null(scale_obj) || length(levels_vec) == 0) return(setNames(character(0), character(0)))
    mapped <- tryCatch(scale_obj$map(levels_vec), error = function(e) rep(NA_character_, length(levels_vec)))
    mapped <- as.character(mapped)
    names(mapped) <- levels_vec
    mapped
  }

  build_manual_scale_values <- function(scale_obj, levels_vec, legend_values_named) {
    values <- setNames(rep(NA_character_, length(levels_vec)), levels_vec)
    existing_colors <- get_scale_colors(scale_obj, levels_vec)
    if (length(existing_colors) > 0) {
      values[names(existing_colors)] <- existing_colors
    }
    if (length(legend_values_named) > 0) {
      matched <- intersect(names(legend_values_named), levels_vec)
      if (length(matched) > 0) values[matched] <- as.character(legend_values_named[matched])
    }
    missing_idx <- which(is.na(values) | !nzchar(values))
    if (length(missing_idx) > 0) {
      fallback_cols <- grDevices::hcl.colors(length(missing_idx), palette = "Dark 3")
      values[missing_idx] <- fallback_cols
    }
    values
  }

  apply_manual_legend_scale <- function(plot_obj, scale_obj, aesthetic = c("colour", "fill"), legend_values_named, legend_labels_named, legend_name_text = "") {
    aesthetic <- match.arg(aesthetic)
    if (!is_discrete_scale(scale_obj)) return(plot_obj)
    existing_levels <- get_scale_levels(scale_obj)
    custom_keys <- unique(c(names(legend_values_named), names(legend_labels_named)))
    all_levels <- unique(c(existing_levels, custom_keys))
    all_levels <- all_levels[nzchar(all_levels)]
    if (length(all_levels) == 0) return(plot_obj)

    values <- build_manual_scale_values(scale_obj, all_levels, legend_values_named)
    labels <- all_levels
    names(labels) <- all_levels
    if (length(legend_labels_named) > 0) {
      matched_labels <- intersect(names(legend_labels_named), all_levels)
      if (length(matched_labels) > 0) {
        labels[matched_labels] <- as.character(legend_labels_named[matched_labels])
      }
    }

    scale_args <- list(
      values = values,
      limits = all_levels,
      breaks = if (identical(aesthetic, "colour") && length(legend_labels_named) > 0) names(legend_labels_named) else all_levels,
      labels = unname(labels[if (identical(aesthetic, "colour") && length(legend_labels_named) > 0) names(legend_labels_named) else all_levels]),
      drop = FALSE
    )
    if (length(legend_labels_named) > 0) scale_args$name <- legend_name_text
    if (identical(aesthetic, "fill")) scale_args$guide <- "none"

    tryCatch(
      if (identical(aesthetic, "colour")) {
        plot_obj + do.call(ggplot2::scale_colour_manual, scale_args)
      } else {
        plot_obj + do.call(ggplot2::scale_fill_manual, scale_args)
      },
      error = function(e) plot_obj
    )
  }

  legend_keys <- names(legend_item_labels)
  if (is.null(legend_keys)) legend_keys <- character(0)

  # Legend groups are the only legend source. Each group is built by ggplot2
  # itself, then its native guide grob is placed at that group's chosen anchor.
  source_build <- tryCatch(ggplot2::ggplot_build(p), error = function(e) NULL)
  source_colour_scale <- tryCatch(if (!is.null(source_build)) source_build$plot$scales$get_scales("colour") else NULL, error = function(e) NULL)
  if (is.null(source_colour_scale)) {
    source_colour_scale <- tryCatch(if (!is.null(source_build)) source_build$plot$scales$get_scales("color") else NULL, error = function(e) NULL)
  }
  source_fill_scale <- tryCatch(if (!is.null(source_build)) source_build$plot$scales$get_scales("fill") else NULL, error = function(e) NULL)
  source_shape_scale <- tryCatch(if (!is.null(source_build)) source_build$plot$scales$get_scales("shape") else NULL, error = function(e) NULL)

  for (key in legend_keys) {
    analysis_key_value <- legend_item_analysis_keys[key]
    analysis_key <- if (length(analysis_key_value) > 0 && !is.na(analysis_key_value[1])) as.character(analysis_key_value[1]) else ""
    color_key_value <- legend_item_color_keys[key]
    color_key <- if (length(color_key_value) > 0 && !is.na(color_key_value[1])) as.character(color_key_value[1]) else ""
    source_color <- NA_character_
    item_cfg <- legend_item_configs[[key]]
    item_color <- legend_item_values[key]
    is_fixed_plot_element <- startsWith(analysis_key, "element::")
    is_boxplot_key <- !startsWith(analysis_key, "element::") && !is.null(item_cfg) && item_cfg$mark_type %in% c("boxplot", "boxplot_solid")
    if ((!is_boxplot_key && !is.null(item_cfg) && isTRUE(item_cfg$color_override)) || is_fixed_plot_element) {
      if (length(item_color) > 0 && !is.na(item_color[1]) && is_valid_color_value(item_color[1])) {
        source_color <- as.character(item_color[1])
      }
    }

    # Resolve palette overrides with the same key used by get_level_color_map().
    if (is.na(source_color) && !is_boxplot_key && nzchar(color_key)) {
      source_color <- tryCatch(as.character(plot_colors_list[[color_key]][1]), error = function(e) NA_character_)
      if (length(source_color) == 0 || is.na(source_color[1]) || !is_valid_color_value(source_color[1])) {
        source_color <- NA_character_
      }
    }

    # Fixed plot elements (mean/median/Q1/Q3, whiskers, and outliers) already
    # carry their rendered color in the detected item config. Mapping their
    # synthetic element key through a category scale gives them a false swatch.
    if (is.na(source_color) && nzchar(analysis_key) && !is_fixed_plot_element) {
      prefer_fill <- !is.null(item_cfg) && item_cfg$mark_type %in% c("fill", "box", "boxplot", "boxplot_solid")
      primary_scale <- if (prefer_fill) source_fill_scale else source_colour_scale
      secondary_scale <- if (prefer_fill) source_colour_scale else source_fill_scale
      source_colors <- get_scale_colors(primary_scale, analysis_key)
      if (length(source_colors) == 0 || is.na(source_colors[1]) || !nzchar(source_colors[1])) {
        source_colors <- get_scale_colors(secondary_scale, analysis_key)
      }
      if (length(source_colors) > 0 && !is.na(source_colors[1]) && is_valid_color_value(source_colors[1])) {
        source_color <- source_colors[1]
      }
    }

    if (!is.na(source_color) && is_valid_color_value(source_color)) {
      legend_item_values[key] <- source_color
    }
  }
  legend_analysis_keys <- as.character(legend_item_analysis_keys[legend_keys])
  legend_item_colors <- as.character(legend_item_values[legend_keys])
  valid_group_colors <- !startsWith(legend_analysis_keys, "element::") & !is.na(legend_item_colors) & nzchar(legend_item_colors)
  group_colors <- stats::setNames(character(0), character(0))
  if (any(valid_group_colors)) {
    group_colors <- setNames(legend_item_colors[valid_group_colors], legend_analysis_keys[valid_group_colors])
    group_labels <- setNames(as.character(legend_item_labels[legend_keys][valid_group_colors]), legend_analysis_keys[valid_group_colors])
    p <- apply_manual_legend_scale(p, source_colour_scale, "colour", group_colors, group_labels, legend_title)
    p <- apply_manual_legend_scale(p, source_fill_scale, "fill", group_colors, group_labels, legend_title)
  }
  group_symbol_overrides <- setNames(numeric(0), character(0))
  element_uses_fill_shape <- FALSE
  for (key in legend_keys) {
    analysis_key_value <- legend_item_analysis_keys[key]
    analysis_key <- if (length(analysis_key_value) > 0 && !is.na(analysis_key_value[1])) as.character(analysis_key_value[1]) else ""
    style <- resolve_plot_legend_item_style(labels_cfg, analysis_key)
    if (startsWith(analysis_key, "element::")) {
      plot_color <- if (!is.null(style) && isTRUE(style$color_override)) legend_item_values[key] else NA_character_
      if (!is.null(style) && identical(style$mark_type, "point") && style$shape %in% c(21, 22, 23, 24, 25)) {
        element_uses_fill_shape <- TRUE
      }
      p <- apply_legend_item_style_to_plot(p, analysis_key, style, plot_color)
    } else if (!is.null(style) && identical(style$mark_type, "point")) {
      group_symbol_overrides[analysis_key] <- style$shape
    }
  }
  symbol_levels <- character(0)
  if (length(group_symbol_overrides) > 0) {
    uses_fill_shape <- any(group_symbol_overrides %in% c(21, 22, 23, 24, 25))
    can_use_fill_scale <- (uses_fill_shape || element_uses_fill_shape) && (is.null(source_fill_scale) || is_discrete_scale(source_fill_scale))
    p <- apply_legend_item_symbol_to_plot(p, use_fill = uses_fill_shape && can_use_fill_scale)
    symbol_levels <- unique(c(
      get_scale_levels(source_shape_scale),
      get_scale_levels(source_colour_scale),
      get_scale_levels(source_fill_scale),
      names(group_symbol_overrides)
    ))
    symbol_levels <- symbol_levels[nzchar(symbol_levels)]
    default_shapes <- setNames(rep(c(16, 17, 15, 3, 7, 8), length.out = length(symbol_levels)), symbol_levels)
    existing_shapes <- tryCatch(as.numeric(source_shape_scale$map(symbol_levels)), error = function(e) numeric(0))
    if (length(existing_shapes) == length(symbol_levels) && all(is.finite(existing_shapes))) {
      default_shapes[] <- existing_shapes
    }
    default_shapes[names(group_symbol_overrides)] <- group_symbol_overrides
    p <- tryCatch(
      p + ggplot2::scale_shape_manual(values = default_shapes, limits = symbol_levels, drop = FALSE, guide = "none"),
      error = function(e) p
    )
  }
  uses_fill_shape <- element_uses_fill_shape || (length(group_symbol_overrides) > 0 && any(group_symbol_overrides %in% c(21, 22, 23, 24, 25)))
  if (uses_fill_shape && is.null(source_fill_scale)) {
    fill_levels <- unique(c(
      symbol_levels,
      get_scale_levels(source_shape_scale),
      get_scale_levels(source_colour_scale),
      get_scale_levels(source_fill_scale)
    ))
    fill_levels <- fill_levels[nzchar(fill_levels)]
    if (length(fill_levels) > 0) {
      fill_values <- build_manual_scale_values(source_colour_scale, fill_levels, group_colors)
      p <- tryCatch(
        p + ggplot2::scale_fill_manual(values = fill_values, limits = fill_levels, drop = FALSE, guide = "none"),
        error = function(e) p
      )
    }
  }
  legend_item_values <- legend_item_values[legend_keys]
  p <- p + ggplot2::theme(legend.position = "none")
  native_legend_guides <- list()
  wrap_legend_text <- function(value, width = 22L) {
    text <- trimws(as.character(value[1]))
    if (!nzchar(text)) return("")
    words <- unlist(strsplit(text, "\\s+", perl = TRUE), use.names = FALSE)
    lines <- character(0)
    current <- ""
    for (word in words) {
      word_chunks <- if (nchar(word, type = "chars") > width) {
        starts <- seq.int(1L, nchar(word, type = "chars"), by = width)
        substring(word, starts, pmin(starts + width - 1L, nchar(word, type = "chars")))
      } else {
        word
      }
      for (chunk in word_chunks) {
        candidate <- if (nzchar(current)) paste(current, chunk) else chunk
        if (nzchar(current) && nchar(candidate, type = "chars") > width) {
          lines <- c(lines, current)
          current <- chunk
        } else {
          current <- candidate
        }
      }
    }
    if (nzchar(current)) lines <- c(lines, current)
    paste(lines, collapse = "\n")
  }

  for (group_id in names(legend_group_configs)) {
    group_cfg <- legend_group_configs[[group_id]]
    group_keys <- legend_keys[legend_item_group_ids[legend_keys] == group_id]
    if (length(group_keys) == 0) next

    shape_for_key <- function(key) {
      item <- legend_item_configs[[key]]
      if (is.null(item)) item <- list()
      analysis_key_value <- legend_item_analysis_keys[key]
      analysis_key <- if (length(analysis_key_value) > 0 && !is.na(analysis_key_value[1])) as.character(analysis_key_value[1]) else key
      if (identical(item$mark_type, "line")) return(NA_real_)
      if (!startsWith(analysis_key, "element::") && identical(item$mark_type, "boxplot")) return(21)
      if (!startsWith(analysis_key, "element::") && identical(item$mark_type, "boxplot_solid")) return(23)
      if (identical(item$mark_type, "box")) return(22)
      if (identical(item$mark_type, "fill")) return(15)
      symbol <- if (is.null(item$symbol)) "circle" else item$symbol
      resolve_plot_legend_symbol_shape(symbol)
    }
    line_type_for_key <- function(key) {
      item <- legend_item_configs[[key]]
      if (is.null(item) || !identical(item$mark_type, "line")) return("blank")
      line_type <- item$line_type
      if (!line_type %in% c("solid", "dashed", "dotted", "dotdash", "longdash", "twodash")) "solid" else line_type
    }
    line_width_for_key <- function(key) {
      item <- legend_item_configs[[key]]
      width <- suppressWarnings(as.numeric(if (is.null(item$line_width)) 0.8 else item$line_width))
      if (!is.finite(width)) width <- 0.8
      min(2, max(0.2, width))
    }

    legend_data <- data.frame(
      key = factor(group_keys, levels = group_keys),
      x = seq_along(group_keys),
      y = rep(1, length(group_keys)),
      xend = seq_along(group_keys) + 0.5,
      yend = rep(1, length(group_keys)),
      stringsAsFactors = FALSE
    )
    wrap_width <- max(4L, min(40L, as.integer(floor((group_cfg$width - 0.48) / 0.075))))
    group_title <- wrap_legend_text(group_cfg$title, width = wrap_width)
    group_labels <- vapply(legend_item_labels[group_keys], wrap_legend_text, character(1), width = wrap_width)
    group_colors <- as.character(legend_item_values[group_keys])
    names(group_colors) <- group_keys
    group_shapes <- setNames(vapply(group_keys, shape_for_key, numeric(1)), group_keys)
    group_line_types <- setNames(vapply(group_keys, line_type_for_key, character(1)), group_keys)
    group_line_widths <- setNames(vapply(group_keys, line_width_for_key, numeric(1)), group_keys)
    group_legend_position <- if (group_cfg$position %in% c("top", "bottom")) group_cfg$position else "right"

    draw_group_legend_key <- function(data, params, size) {
      shape <- suppressWarnings(as.numeric(data$shape[1]))
      if (length(shape) > 0 && is.finite(shape) && shape %in% c(21, 23)) {
        if (shape == 23) {
          data$fill <- data$colour
          data$alpha <- 1
        } else {
          data$alpha <- 0.3
        }
        return(ggplot2::draw_key_boxplot(data, params, size))
      }
      ggplot2::draw_key_point(data, params, size)
    }
    group_plot <- ggplot2::ggplot(legend_data, ggplot2::aes(x = x, y = y)) +
      ggplot2::geom_point(
        ggplot2::aes(colour = key, shape = key, fill = key),
        key_glyph = draw_group_legend_key,
        size = 2.8,
        show.legend = TRUE
      ) +
      ggplot2::geom_segment(
        ggplot2::aes(xend = xend, yend = yend, colour = key, linetype = key, linewidth = key),
        show.legend = TRUE
      ) +
      ggplot2::scale_colour_manual(name = group_title, values = group_colors, breaks = group_keys, labels = group_labels, drop = FALSE) +
      ggplot2::scale_fill_manual(values = group_colors, breaks = group_keys, labels = group_labels, guide = "none", drop = FALSE) +
      ggplot2::scale_shape_manual(name = group_title, values = group_shapes, breaks = group_keys, labels = group_labels, drop = FALSE) +
      ggplot2::scale_linetype_manual(name = group_title, values = group_line_types, breaks = group_keys, labels = group_labels, drop = FALSE) +
      ggplot2::scale_linewidth_manual(name = group_title, values = group_line_widths, breaks = group_keys, labels = group_labels, drop = FALSE) +
      ggplot2::guides(
        colour = ggplot2::guide_legend(title = group_title),
        shape = ggplot2::guide_legend(title = group_title),
        linetype = ggplot2::guide_legend(title = group_title),
        linewidth = ggplot2::guide_legend(title = group_title)
      ) +
      ggplot2::theme_void() +
      ggplot2::theme(
        legend.position = group_legend_position,
        legend.title = if (is.na(legend_title_color)) ggplot2::element_text() else ggplot2::element_text(color = legend_title_color),
        legend.text = if (is.na(legend_text_color)) ggplot2::element_text() else ggplot2::element_text(color = legend_text_color),
        legend.background = ggplot2::element_rect(fill = "#ffffff", colour = NA),
        legend.box.background = ggplot2::element_rect(fill = "#ffffff", colour = NA),
        legend.key = ggplot2::element_rect(fill = "#ffffff", colour = NA)
      )

    legend_table <- tryCatch(ggplot2::ggplotGrob(group_plot), error = function(e) NULL)
    if (is.null(legend_table)) next
    preferred_guide <- paste0("guide-box-", group_legend_position)
    guide_index <- match(preferred_guide, legend_table$layout$name)
    if (is.na(guide_index)) guide_index <- match("guide-box", legend_table$layout$name)
    if (is.na(guide_index)) {
      candidates <- grep("^guide-box", legend_table$layout$name)
      candidates <- candidates[!vapply(legend_table$grobs[candidates], inherits, logical(1), "zeroGrob")]
      if (length(candidates) > 0) guide_index <- candidates[1]
    }
    if (is.na(guide_index)) next
    guide_grob <- legend_table$grobs[[guide_index]]

    position <- group_cfg$position
    if (identical(position, "inside")) {
      positioned_guide <- grid::grobTree(
        guide_grob,
        vp = grid::viewport(
          x = grid::unit(group_cfg$x, "npc"),
          y = grid::unit(1 - group_cfg$y, "npc")
        )
      )
      p <- p + ggplot2::annotation_custom(
        grob = positioned_guide,
        xmin = -Inf,
        xmax = Inf,
        ymin = -Inf,
        ymax = Inf
      )
    } else {
      native_legend_guides[[length(native_legend_guides) + 1L]] <- list(
        grob = guide_grob,
        position = position,
        x = group_cfg$x,
        y = group_cfg$y,
        width = group_cfg$width
      )
    }
  }

  is_continuous_axis <- function(scale_obj) {
    if (is.null(scale_obj)) return(FALSE)
    discrete_flag <- tryCatch(scale_obj$is_discrete(), error = function(e) NA)
    if (is.logical(discrete_flag) && length(discrete_flag) > 0 && !is.na(discrete_flag[1])) {
      return(!isTRUE(discrete_flag[1]))
    }
    cls <- paste(class(scale_obj), collapse = " ")
    if (grepl("Discrete", cls)) return(FALSE)
    if (grepl("Continuous", cls)) return(TRUE)
    FALSE
  }
  resolve_breaks_spec <- function(mode, count_n, interval_val, scale_type = "linear") {
    if (mode == "count") {
      if (identical(scale_type, "log10") && requireNamespace("scales", quietly = TRUE)) {
        return(scales::log_breaks(n = max(2, as.integer(count_n))))
      }
      return(function(lims) {
        lims <- suppressWarnings(as.numeric(lims))
        lims <- lims[is.finite(lims)]
        if (length(lims) < 2) return(NULL)
        stats::pretty(range(lims), n = max(2, as.integer(count_n)))
      })
    }
    if (mode == "interval" && is.finite(interval_val) && interval_val > 0) {
      return(function(lims) {
        lims <- suppressWarnings(as.numeric(lims))
        lims <- lims[is.finite(lims)]
        if (length(lims) < 2) return(NULL)
        lo <- min(lims)
        hi <- max(lims)
        if (identical(scale_type, "log10")) lo <- max(lo, .Machine$double.eps)
        if (!is.finite(lo) || !is.finite(hi) || hi < lo) return(NULL)
        start <- floor(lo / interval_val) * interval_val
        end <- ceiling(hi / interval_val) * interval_val
        out <- seq(start, end, by = interval_val)
        out[is.finite(out)]
      })
    }
    ggplot2::waiver()
  }
  sanitize_limits <- function(min_val, max_val, scale_type = "auto") {
    lo <- if (is.finite(min_val)) as.numeric(min_val) else NA_real_
    hi <- if (is.finite(max_val)) as.numeric(max_val) else NA_real_
    if (identical(scale_type, "log10")) {
      if (is.finite(lo) && lo <= 0) lo <- NA_real_
      if (is.finite(hi) && hi <= 0) hi <- NA_real_
    }
    if (is.finite(lo) && is.finite(hi) && lo >= hi) {
      return(NULL)
    }
    if (!is.finite(lo) && !is.finite(hi)) return(NULL)
    c(lo, hi)
  }

  built_plot <- tryCatch(ggplot2::ggplot_build(p), error = function(e) NULL)
  x_scale_obj <- tryCatch(if (!is.null(built_plot)) built_plot$layout$panel_scales_x[[1]] else NULL, error = function(e) NULL)
  y_scale_obj <- tryCatch(if (!is.null(built_plot)) built_plot$layout$panel_scales_y[[1]] else NULL, error = function(e) NULL)
  x_is_continuous <- is_continuous_axis(x_scale_obj)
  y_is_continuous <- is_continuous_axis(y_scale_obj)

  if (isTRUE(x_is_continuous)) {
    x_scale_args <- list()
    if (x_scale_type == "log10") x_scale_args$trans <- "log10"
    x_breaks <- resolve_breaks_spec(x_tick_mode, x_tick_count, x_tick_interval, x_scale_type)
    if (!inherits(x_breaks, "waiver")) x_scale_args$breaks <- x_breaks
    x_limits <- sanitize_limits(x_min, x_max, x_scale_type)
    if (!is.null(x_limits)) x_scale_args$limits <- x_limits
    if (length(x_scale_args) > 0) {
      p <- tryCatch(
        p + do.call(ggplot2::scale_x_continuous, x_scale_args),
        error = function(e) p
      )
    }
  }

  if (isTRUE(y_is_continuous)) {
    y_scale_args <- list()
    if (y_scale_type == "log10") y_scale_args$trans <- "log10"
    y_breaks <- resolve_breaks_spec(y_tick_mode, y_tick_count, y_tick_interval, y_scale_type)
    if (!inherits(y_breaks, "waiver")) y_scale_args$breaks <- y_breaks
    y_limits <- sanitize_limits(y_min, y_max, y_scale_type)
    if (!is.null(y_limits)) y_scale_args$limits <- y_limits
    if (length(y_scale_args) > 0) {
      p <- tryCatch(
        p + do.call(ggplot2::scale_y_continuous, y_scale_args),
        error = function(e) p
      )
    }
  }

  parse_numeric_or_na <- function(value) {
    if (is.null(value) || length(value) == 0) return(NA_real_)
    num <- suppressWarnings(as.numeric(value[1]))
    if (length(num) == 0 || !is.finite(num[1])) return(NA_real_)
    as.numeric(num[1])
  }
  normalize_custom_line_type <- function(value, fallback = "dashed") {
    if (is.null(value) || length(value) == 0) return(fallback)
    candidate <- tolower(trimws(as.character(value[1])))
    if (!nzchar(candidate)) return(fallback)
    if (candidate %in% c("solid", "dashed", "dotted", "dotdash", "longdash", "twodash")) {
      return(candidate)
    }
    fallback
  }
  normalize_custom_color <- function(value, fallback = "#334155") {
    if (is.null(value) || length(value) == 0) return(fallback)
    candidate <- trimws(as.character(value[1]))
    if (!nzchar(candidate)) return(fallback)
    if (is_valid_color_value(candidate)) return(candidate)
    fallback
  }
  normalize_custom_line_width <- function(value, fallback = 0.8) {
    numeric_val <- parse_numeric_or_na(value)
    if (!is.finite(numeric_val) || numeric_val <= 0) return(fallback)
    max(0.2, min(4, numeric_val))
  }
  normalize_custom_text_size <- function(value, fallback = 3.6) {
    numeric_val <- parse_numeric_or_na(value)
    if (!is.finite(numeric_val) || numeric_val <= 0) return(fallback)
    max(2, min(16, numeric_val))
  }

  custom_elements_cfg <- extract_custom_elements_config(labels_cfg$custom_elements)
  if (length(custom_elements_cfg) > 0) {
    for (element_cfg_raw in custom_elements_cfg) {
      element_cfg <- to_plain_list(element_cfg_raw)
      if (!parse_logical_flag(element_cfg$enabled, TRUE)) next
      element_type <- tolower(trimws(as.character(element_cfg$type[1])))
      if (!(element_type %in% c("hline", "vline", "text"))) {
        element_type <- "hline"
      }

      if (element_type %in% c("hline", "vline")) {
        intercept_value <- parse_numeric_or_na(element_cfg$value)
        if (!is.finite(intercept_value)) next
        line_color <- normalize_custom_color(element_cfg$color, "#334155")
        line_type <- normalize_custom_line_type(element_cfg$lineType, "dashed")
        line_width <- normalize_custom_line_width(element_cfg$lineWidth, 0.8)
        p <- tryCatch(
          if (element_type == "hline") {
            p + ggplot2::geom_hline(
              yintercept = intercept_value,
              color = line_color,
              linetype = line_type,
              linewidth = line_width
            )
          } else {
            p + ggplot2::geom_vline(
              xintercept = intercept_value,
              color = line_color,
              linetype = line_type,
              linewidth = line_width
            )
          },
          error = function(e) p
        )
      } else {
        annotation_text <- if (is.null(element_cfg$text) || length(element_cfg$text) == 0) "" else as.character(element_cfg$text[1])
        annotation_text <- trimws(annotation_text)
        if (!nzchar(annotation_text)) next
        text_x <- parse_numeric_or_na(element_cfg$x)
        text_y <- parse_numeric_or_na(element_cfg$y)
        if (!is.finite(text_x) || !is.finite(text_y)) next
        text_color <- normalize_custom_color(element_cfg$color, "#0f172a")
        text_size <- normalize_custom_text_size(element_cfg$size, 3.6)
        p <- tryCatch(
          p + ggplot2::annotate(
            "text",
            x = text_x,
            y = text_y,
            label = annotation_text,
            color = text_color,
            size = text_size
          ),
          error = function(e) p
        )
      }
    }
  }

  if (length(native_legend_guides) == 0) return(p)

  plot_table <- tryCatch(ggplot2::ggplotGrob(p), error = function(e) NULL)
  if (is.null(plot_table)) return(p)

  add_guides_to_table_edge <- function(plot_table, guides, edge) {
    if (length(guides) == 0) return(plot_table)
    if (edge %in% c("left", "right")) {
      edge_width <- grid::unit(max(vapply(guides, function(entry) entry$width, numeric(1))), "in")
      if (identical(edge, "left")) {
        plot_table <- gtable::gtable_add_cols(plot_table, widths = edge_width, pos = 0)
        edge_col <- 1L
      } else {
        plot_table <- gtable::gtable_add_cols(plot_table, widths = edge_width, pos = ncol(plot_table))
        edge_col <- ncol(plot_table)
      }
      stack_heights <- list()
      for (index in seq_along(guides)) {
        stack_heights[[length(stack_heights) + 1L]] <- grid::grobHeight(guides[[index]]$grob)
        if (index < length(guides)) stack_heights[[length(stack_heights) + 1L]] <- grid::unit(0.1, "in")
      }
      guide_stack <- gtable::gtable(
        widths = edge_width,
        heights = do.call(grid::unit.c, stack_heights)
      )
      edge_contents <- list(grid::rectGrob(gp = grid::gpar(fill = "#ffffff", col = NA)))
      stack_row <- 1L
      for (entry in guides) {
        stack_justification <- if (identical(edge, "left")) c("left", "center") else c("right", "center")
        stacked_guide <- grid::grobTree(
          entry$grob,
          vp = grid::viewport(x = grid::unit(if (identical(edge, "left")) 0 else 1, "npc"), y = grid::unit(0.5, "npc"), just = stack_justification)
        )
        guide_stack <- gtable::gtable_add_grob(guide_stack, stacked_guide, t = stack_row, b = stack_row, l = 1, r = 1, clip = "off")
        stack_row <- stack_row + 2L
      }
      stack_y <- 1 - guides[[1]]$y
      stack_x_justification <- if (identical(edge, "left")) "left" else "right"
      edge_contents[[length(edge_contents) + 1L]] <- grid::grobTree(
        guide_stack,
        vp = grid::viewport(
          x = grid::unit(if (identical(edge, "left")) 0 else 1, "npc"),
          y = grid::unit(stack_y, "npc"),
          just = c(stack_x_justification, "center")
        )
      )
      plot_table <- gtable::gtable_add_grob(
        plot_table,
        do.call(grid::grobTree, edge_contents),
        t = 1,
        b = nrow(plot_table),
        l = edge_col,
        r = edge_col,
        clip = "off",
        z = Inf
      )
    } else {
      guide_heights <- lapply(guides, function(entry) grid::grobHeight(entry$grob))
      edge_height <- do.call(grid::unit.pmax, guide_heights) + grid::unit(0.12, "in")
      if (identical(edge, "top")) {
        plot_table <- gtable::gtable_add_rows(plot_table, heights = edge_height, pos = 0)
        edge_row <- 1L
      } else {
        plot_table <- gtable::gtable_add_rows(plot_table, heights = edge_height, pos = nrow(plot_table))
        edge_row <- nrow(plot_table)
      }
      edge_contents <- list(grid::rectGrob(gp = grid::gpar(fill = "#ffffff", col = NA)))
      for (entry in guides) {
        edge_contents[[length(edge_contents) + 1L]] <- grid::grobTree(
          entry$grob,
          vp = grid::viewport(x = grid::unit(entry$x, "npc"), y = grid::unit(if (identical(edge, "top")) 1 else 0, "npc"), just = c("center", if (identical(edge, "top")) "top" else "bottom"))
        )
      }
      plot_table <- gtable::gtable_add_grob(
        plot_table,
        do.call(grid::grobTree, edge_contents),
        t = edge_row,
        b = edge_row,
        l = 1,
        r = ncol(plot_table),
        clip = "off",
        z = Inf
      )
    }
    plot_table
  }

  for (edge in c("left", "right", "top", "bottom")) {
    edge_guides <- Filter(function(entry) identical(entry$position, edge), native_legend_guides)
    plot_table <- add_guides_to_table_edge(plot_table, edge_guides, edge)
  }
  return(plot_table)
}

# Custom ggsave wrapper to automatically apply labels
custom_ggsave <- function(filename, plot = ggplot2::last_plot(), plot_key = NULL, ...) {
  explicit_key <- ""
  if (!is.null(plot_key) && length(plot_key) > 0) {
    explicit_key <- tolower(trimws(as.character(plot_key[1])))
  }

  resolved_plot_key <- if (nzchar(explicit_key)) {
    explicit_key
  } else {
    infer_plot_key_from_filename(filename)
  }
  if (!nzchar(resolved_plot_key)) resolved_plot_key <- "default"

  # Generic temp filenames (e.g. r_plot_*.png) cannot infer a stable key.
  # For targeted fullscreen refreshes, reuse target key so label edits apply.
  if (resolved_plot_key == "default" && !is.null(custom_plot_target) && nzchar(custom_plot_target)) {
    resolved_plot_key <- custom_plot_target
  }

  # Cache the unedited ggplot so the persistent worker can redraw only this plot
  # after editor changes. Plots that do not use custom_ggsave keep the full-run fallback.
  if (exists("analysis_plot_cache", inherits = TRUE) && inherits(plot, "ggplot")) {
    analysis_plot_cache[[resolved_plot_key]] <<- list(plot = plot, save_args = list(...))
  }

  plot <- apply_custom_labels(plot, plot_key = resolved_plot_key)
  ggplot2::ggsave(filename, plot = plot, ...)

  # Keep the existing PNG for display, and always write a vector SVG companion.
  if (grepl("\\.png$", filename, ignore.case = TRUE)) {
    vector_filename <- sub("\\.png$", ".svg", filename, ignore.case = TRUE)
    vector_args <- list(...)
    vector_args$device <- NULL
    tryCatch(
      do.call(ggplot2::ggsave, c(list(filename = vector_filename, plot = plot, device = if (requireNamespace("svglite", quietly = TRUE)) svglite::svglite else "svg"), vector_args)),
      error = function(e) invisible(NULL)
    )
  }
}

# Deterministic jitter keeps raw points stable across preview refreshes.
stable_jitter_position <- function(width = 0.14, height = 0, seed = 20260302L) {
  if (!requireNamespace("ggplot2", quietly = TRUE)) return(NULL)
  pos_formals <- tryCatch(names(formals(ggplot2::position_jitter)), error = function(e) character(0))
  if ("seed" %in% pos_formals) {
    return(ggplot2::position_jitter(width = width, height = height, seed = as.integer(seed)))
  }
  set.seed(as.integer(seed))
  ggplot2::position_jitter(width = width, height = height)
}

resolve_text_value <- function(value, fallback = "") {
  candidate <- if (is.null(value) || length(value) == 0) "" else as.character(value[1])
  candidate <- trimws(candidate)
  if (nzchar(candidate)) candidate else fallback
}

resolve_cex_value <- function(value, fallback_pt = 12) {
  numeric_val <- suppressWarnings(as.numeric(value[1]))
  if (length(numeric_val) == 0 || !is.finite(numeric_val[1])) {
    numeric_val <- fallback_pt
  } else {
    numeric_val <- max(6, min(72, numeric_val[1]))
  }
  as.numeric(numeric_val / 12)
}

resolve_base_label_config <- function(plot_key = "default", default_title = "", default_x = "", default_y = "", default_caption = "") {
  labels_cfg <- to_plain_list(resolve_labels_for_plot(plot_key))
  show_caption <- resolve_plot_element_flag(labels_cfg, "show_caption", TRUE)
  title_position <- normalize_position(labels_cfg$title_position, c("left", "center", "right"), "center")
  title_steps <- normalize_steps(labels_cfg$title_steps, fallback = 0L)
  x_position <- normalize_position(labels_cfg$x_position, c("left", "center", "right"), "center")
  x_steps <- normalize_steps(labels_cfg$x_steps, fallback = 0L)
  y_position <- normalize_position(labels_cfg$y_position, c("up", "center", "down"), "center")
  y_steps <- normalize_steps(labels_cfg$y_steps, fallback = 0L)
  title_x <- normalize_position_percent(labels_cfg$title_x_position, fallback = resolve_horizontal_justification(title_position, title_steps) * 100)
  title_y <- normalize_position_percent(labels_cfg$title_y_position, fallback = 50)
  x_label_x <- normalize_position_percent(labels_cfg$x_label_x_position, fallback = resolve_horizontal_justification(x_position, x_steps) * 100)
  x_label_y <- normalize_position_percent(labels_cfg$x_label_y_position, fallback = 50)
  y_label_x <- normalize_position_percent(labels_cfg$y_label_x_position, fallback = 50)
  y_label_y <- normalize_position_percent(labels_cfg$y_label_y_position, fallback = resolve_vertical_justification(y_position, y_steps) * 100)
  resolve_color <- function(value) {
    if (is.null(value) || !is_valid_color_value(value)) return("#111111")
    trimws(as.character(value[1]))
  }

  list(
    title = resolve_text_value(labels_cfg$title, default_title),
    x = resolve_text_value(labels_cfg$x, default_x),
    y = resolve_text_value(labels_cfg$y, default_y),
    caption = if (isTRUE(show_caption)) resolve_text_value(labels_cfg$caption, default_caption) else "",
    title_color = resolve_color(labels_cfg$title_color),
    x_color = resolve_color(labels_cfg$x_color),
    y_color = resolve_color(labels_cfg$y_color),
    caption_color = resolve_color(labels_cfg$caption_color),
    title_cex = resolve_cex_value(labels_cfg$title_size, fallback_pt = 14),
    x_cex = resolve_cex_value(labels_cfg$x_size, fallback_pt = 12),
    y_cex = resolve_cex_value(labels_cfg$y_size, fallback_pt = 12),
    title_adj = title_x / 100,
    title_line_offset = (title_y - 50) / -10,
    x_adj = x_label_x / 100,
    x_line_offset = (x_label_y - 50) / 10,
    y_adj = 1 - y_label_y / 100,
    y_line_offset = (y_label_x - 50) / -10
  )
}

render_base_label_config <- function(cfg, title_line = 1.2, x_line = 2.6, y_line = 2.8, caption_line = 4.4) {
  if (!is.list(cfg)) return(invisible(NULL))
  if (nzchar(cfg$title)) {
    mtext(cfg$title, side = 3, line = title_line + cfg$title_line_offset, cex = cfg$title_cex, font = 2, adj = cfg$title_adj, col = cfg$title_color)
  }
  if (nzchar(cfg$x)) {
    mtext(cfg$x, side = 1, line = x_line + cfg$x_line_offset, cex = cfg$x_cex, font = 2, adj = cfg$x_adj, col = cfg$x_color)
  }
  if (nzchar(cfg$y)) {
    mtext(cfg$y, side = 2, line = y_line + cfg$y_line_offset, cex = cfg$y_cex, font = 2, adj = cfg$y_adj, col = cfg$y_color)
  }
  if (nzchar(cfg$caption)) {
    mtext(cfg$caption, side = 1, line = caption_line, cex = 0.85, adj = 1, col = cfg$caption_color)
  }
  invisible(NULL)
}

message("ARGS: ", paste(args, collapse=" | "))
message("inferential_significant_only is: ", inferential_significant_only)
message("Custom Labels target_plot: ", ifelse(is.null(custom_plot_target) || custom_plot_target == "", "none", custom_plot_target))
message("Custom Labels map keys: ", if (length(custom_plot_labels_by_plot) > 0) paste(names(custom_plot_labels_by_plot), collapse = ",") else "none")

profile_msg("Top level ~line 500")
run_chisq_with_adjustment <- function(cont_table, adjustment_mode = "auto") {
  profile_msg("Parsed early functions (~line 500)")
  is_two_by_two <- nrow(cont_table) == 2 && ncol(cont_table) == 2
  apply_yates <- switch(
    adjustment_mode,
    "yates" = is_two_by_two,
    "none" = FALSE,
    "auto" = is_two_by_two,
    is_two_by_two
  )
  correction_label <- if (adjustment_mode == "yates" && !is_two_by_two) {
    "Yates correction requested but not applied (only valid for 2x2 tables)."
  } else if (apply_yates) {
    "Yates continuity correction applied."
  } else if (adjustment_mode == "none") {
    "No continuity correction applied."
  } else {
    "Auto mode: no continuity correction applied."
  }

  chisq_res <- tryCatch(
    chisq.test(cont_table, correct = apply_yates),
    error = function(e) NULL
  )

  list(
    result = chisq_res,
    is_two_by_two = is_two_by_two,
    correction_applied = apply_yates,
    correction_label = correction_label,
    correction_option = adjustment_mode
  )
}

run_chisq_goodness_of_fit <- function(cat_values, variable_name, alpha = 0.05, expected_probs = NULL, null_hypothesis = "Equal category proportions") {
  counts <- table(cat_values)
  if (length(counts) < 2) {
    return(list(
      variable = variable_name,
      message = sprintf("Goodness-of-fit not computed for %s (need at least 2 categories).", variable_name)
    ))
  }

  probs <- if (!is.null(expected_probs)) expected_probs else rep(1 / length(counts), length(counts))
  gof_res <- tryCatch(
    suppressWarnings(chisq.test(x = counts, p = probs)),
    error = function(e) NULL
  )

  if (is.null(gof_res)) {
    return(list(
      variable = variable_name,
      message = sprintf("Goodness-of-fit test failed for %s.", variable_name)
    ))
  }

  is_sig <- as.numeric(gof_res$p.value) < alpha
  fmt_p <- if (gof_res$p.value < 0.001) "< .001" else sprintf("%.3f", gof_res$p.value)

  list(
    variable = variable_name,
    null_hypothesis = null_hypothesis,
    statistic = as.numeric(gof_res$statistic),
    df = as.numeric(gof_res$parameter),
    p_value = as.numeric(gof_res$p.value),
    formatted_p = fmt_p,
    is_significant = is_sig,
    categories = as.character(names(counts)),
    observed = as.numeric(counts),
    expected = as.numeric(gof_res$expected),
    message = if (is_sig) {
      sprintf("Goodness-of-fit for %s is significant (p = %s): observed distribution differs from equal proportions.", variable_name, fmt_p)
    } else {
      sprintf("Goodness-of-fit for %s is not significant (p = %s): observed distribution is compatible with equal proportions.", variable_name, fmt_p)
    }
  )
}

fmt_p_value <- function(pv) {
  if (is.na(pv)) return("N/A")
  if (pv < 0.0001) return(format(pv, scientific = TRUE, digits = 4))
  format(round(pv, 4), nsmall = 4)
}

cohens_d_label <- function(dv) {
  if (is.na(dv)) return("unknown")
  d_abs <- abs(dv)
  if (d_abs < 0.2) return("negligible")
  if (d_abs < 0.5) return("small")
  if (d_abs < 0.8) return("medium")
  "large"
}

create_one_value_publication_plot <- function(raw_values, variable_name, one_value_summary, result_list, base_output_image, alpha_level = 0.05) {
  if (!requireNamespace("ggplot2", quietly = TRUE)) {
    return(list(generated = FALSE, path = NULL, error = "One-value publication plot requires ggplot2."))
  }
  if (is.null(one_value_summary) || !is.list(one_value_summary)) {
    return(list(generated = FALSE, path = NULL, error = "Missing one-value summary payload for publication plot."))
  }

  output_path <- gsub("\\.png$", "_one_value_publication.png", base_output_image)
  if (identical(output_path, base_output_image)) {
    output_path <- paste0(base_output_image, "_one_value_publication.png")
  }
  ci_level <- resolve_conf_level_from_alpha(alpha_level)
  ci_percent <- as.integer(round(ci_level * 100))

  fmt_num <- function(v, digits = 3) {
    num <- suppressWarnings(as.numeric(v[1]))
    if (!is.finite(num)) return("N/A")
    format(round(num, digits), nsmall = digits)
  }

  safe_text <- function(v, fallback = "N/A") {
    if (is.null(v) || length(v) == 0) return(fallback)
    txt <- trimws(as.character(v[1]))
    if (nzchar(txt)) txt else fallback
  }

  data_type <- tolower(safe_text(one_value_summary$data_type, fallback = "unknown"))
  palette_name <- get_plot_color(variable_name, default_color_scheme)
  var_palette <- get_palette(palette_name)

  resolve_one_value_color <- function(color_key, fallback_value) {
    override_value <- plot_colors_list[[color_key]]
    if (!is.null(override_value)) {
      candidate <- trimws(as.character(override_value[1]))
      if (is_valid_color_value(candidate)) {
        return(candidate)
      }
    }
    fallback_value
  }

  one_value_primary_fill_color <- resolve_one_value_color("one_value_primary_fill_color", var_palette$main)
  one_value_secondary_fill_color <- resolve_one_value_color("one_value_secondary_fill_color", "#94a3b8")
  one_value_density_color <- resolve_one_value_color("one_value_density_color", var_palette$accent)
  one_value_rug_color <- resolve_one_value_color("one_value_rug_color", "#334155")
  one_value_reference_line_color <- resolve_one_value_color("one_value_reference_line_color", "#dc2626")
  one_value_mean_line_color <- resolve_one_value_color("one_value_mean_line_color", "#0f766e")
  one_value_median_line_color <- resolve_one_value_color("one_value_median_line_color", "#7c3aed")
  one_value_bar_border_color <- resolve_one_value_color("one_value_bar_border_color", "#0f172a")
  one_value_label_text_color <- resolve_one_value_color("one_value_label_text_color", "#0f172a")
  one_value_reference_label_color <- resolve_one_value_color("one_value_reference_label_color", "#dc2626")
  one_value_ci_errorbar_color <- resolve_one_value_color("one_value_ci_errorbar_color", "#0f172a")
  one_value_ci_band_color <- resolve_one_value_color("one_value_ci_band_color", "#2563eb")
  one_value_annotation_text_color <- resolve_one_value_color("one_value_annotation_text_color", "#0f172a")
  one_value_annotation_fill_color <- resolve_one_value_color("one_value_annotation_fill_color", "#ffffff")
  one_value_subtitle_color <- resolve_one_value_color("one_value_subtitle_color", "#334155")
  one_value_caption_color <- resolve_one_value_color("one_value_caption_color", "#475569")
  plot_labels_cfg <- to_plain_list(resolve_labels_for_plot("one_value_plot"))
  show_caption <- resolve_plot_element_flag(plot_labels_cfg, "show_caption", TRUE)
  show_annotation_panel <- resolve_plot_element_flag(plot_labels_cfg, "show_annotation_panel", TRUE)
  show_reference_line <- resolve_plot_element_flag(plot_labels_cfg, "show_reference_line", TRUE)
  show_reference_label <- resolve_plot_element_flag(plot_labels_cfg, "show_reference_label", TRUE)
  show_effect_line <- resolve_plot_element_flag(plot_labels_cfg, "show_effect_line", TRUE)
  show_ci_line <- resolve_plot_element_flag(plot_labels_cfg, "show_ci_line", TRUE)
  show_ci_band <- resolve_plot_element_flag(plot_labels_cfg, "show_ci_band", TRUE)
  show_normality_line <- resolve_plot_element_flag(plot_labels_cfg, "show_normality_line", TRUE)
  show_histogram <- resolve_plot_element_flag(plot_labels_cfg, "show_histogram", TRUE)
  show_density <- resolve_plot_element_flag(plot_labels_cfg, "show_density", TRUE)
  show_rug <- resolve_plot_element_flag(plot_labels_cfg, "show_rug", TRUE)
  show_mean_line <- resolve_plot_element_flag(plot_labels_cfg, "show_mean_line", TRUE)
  show_median_line <- resolve_plot_element_flag(plot_labels_cfg, "show_median_line", TRUE)
  show_bars <- resolve_plot_element_flag(plot_labels_cfg, "show_bars", TRUE)
  show_bar_labels <- resolve_plot_element_flag(plot_labels_cfg, "show_bar_labels", TRUE)
  show_ci_errorbar <- resolve_plot_element_flag(plot_labels_cfg, "show_ci_errorbar", TRUE)
  show_observed_series <- resolve_plot_element_flag(plot_labels_cfg, "show_observed_series", TRUE)
  show_expected_series <- resolve_plot_element_flag(plot_labels_cfg, "show_expected_series", TRUE)
  show_legend <- resolve_plot_element_flag(plot_labels_cfg, "show_legend", TRUE)

  plot_error <- NULL
  ok <- tryCatch({
    if (data_type == "continuous") {
      vals <- suppressWarnings(as.numeric(as.character(raw_values)))
      vals <- vals[is.finite(vals)]
      if (length(vals) < 2) {
        stop("Continuous one-value publication plot needs at least 2 finite observations.")
      }

      n <- length(vals)
      m <- mean(vals, na.rm = TRUE)
      med <- median(vals, na.rm = TRUE)
      s <- if (n > 1) sd(vals, na.rm = TRUE) else NA_real_
      q1 <- as.numeric(quantile(vals, probs = 0.25, na.rm = TRUE, names = FALSE, type = 7))
      q3 <- as.numeric(quantile(vals, probs = 0.75, na.rm = TRUE, names = FALSE, type = 7))

      ref_val <- suppressWarnings(as.numeric(one_value_summary$reference_value))
      if (!is.finite(ref_val) && !is.null(result_list$ttest$reference_mean)) {
        ref_val <- suppressWarnings(as.numeric(result_list$ttest$reference_mean))
      }
      if (!is.finite(ref_val) && !is.null(result_list$wilcoxon$reference_mu)) {
        ref_val <- suppressWarnings(as.numeric(result_list$wilcoxon$reference_mu))
      }
      if (!is.finite(ref_val)) ref_val <- m

      test_name <- "One-value test"
      stat_label <- "Statistic"
      stat_value <- NA_real_
      stat_df <- NA_real_
      p_value_fmt <- "N/A"
      effect_line <- ""
      ci_line <- ""
      ci_abs_l <- NA_real_
      ci_abs_u <- NA_real_
      if (!is.null(result_list$ttest)) {
        test_name <- safe_text(result_list$ttest$test_name, "One-sample t-test")
        stat_label <- "t"
        stat_value <- suppressWarnings(as.numeric(result_list$ttest$statistic))
        stat_df <- suppressWarnings(as.numeric(result_list$ttest$df))
        p_value_fmt <- safe_text(result_list$ttest$formatted_p, fmt_p_value(suppressWarnings(as.numeric(result_list$ttest$p_value))))
        d_val <- suppressWarnings(as.numeric(result_list$ttest$cohens_d))
        if (is.finite(d_val)) {
          effect_line <- sprintf("Cohen's d = %s (%s)", fmt_num(d_val, 3), safe_text(result_list$ttest$effect_size, "effect size"))
        }
        ci_l <- suppressWarnings(as.numeric(result_list$ttest$ci_lower))
        ci_u <- suppressWarnings(as.numeric(result_list$ttest$ci_upper))
        if (is.finite(ci_l) && is.finite(ci_u)) {
          ci_line <- sprintf("95%% CI (mean difference): [%s, %s]", fmt_num(ci_l, 3), fmt_num(ci_u, 3))
        }
        # ci_lower/ci_upper are already absolute CI bounds for the mean (from t.test$conf.int)
        ci_abs_l <- if (is.finite(ci_l)) ci_l else NA_real_
        ci_abs_u <- if (is.finite(ci_u)) ci_u else NA_real_
      } else if (!is.null(result_list$wilcoxon)) {
        test_name <- safe_text(result_list$wilcoxon$test_name, "Wilcoxon Signed-Rank Test (One-Sample)")
        stat_label <- "V"
        stat_value <- suppressWarnings(as.numeric(result_list$wilcoxon$statistic))
        p_value_fmt <- safe_text(result_list$wilcoxon$formatted_p, fmt_p_value(suppressWarnings(as.numeric(result_list$wilcoxon$p_value))))
        pseudo_med <- suppressWarnings(as.numeric(result_list$wilcoxon$pseudo_median))
        if (is.finite(pseudo_med)) {
          effect_line <- sprintf("Pseudo-median estimate = %s", fmt_num(pseudo_med, 3))
        }
        ci_abs_l <- NA_real_
        ci_abs_u <- NA_real_
      }

      normality_line <- ""
      if (!is.null(result_list$shapiro) && !is.null(result_list$shapiro[[variable_name]])) {
        sh <- result_list$shapiro[[variable_name]]
        sh_p <- safe_text(sh$formatted_p, fmt_p_value(suppressWarnings(as.numeric(sh$p_value))))
        sh_flag <- if (isTRUE(sh$is_normal)) "normal" else "non-normal"
        normality_line <- sprintf("Shapiro-Wilk p = %s (%s)", sh_p, sh_flag)
      }

      stat_df_text <- if (is.finite(stat_df)) sprintf(", df = %s", fmt_num(stat_df, 3)) else ""
      show_effect_line_cont <- isTRUE(show_effect_line) && nzchar(effect_line)
      show_ci_line_cont <- isTRUE(show_ci_line) && nzchar(ci_line)
      show_normality_line_cont <- isTRUE(show_normality_line) && nzchar(normality_line)
      show_median_line_cont <- isTRUE(show_median_line) && !is.null(result_list$wilcoxon)
      annotation_lines <- c(
        sprintf("n = %d", n),
        sprintf("Reference = %s", fmt_num(ref_val, 3)),
        sprintf("Mean = %s", fmt_num(m, 3)),
        sprintf("Median = %s", fmt_num(med, 3)),
        sprintf("%s = %s%s", stat_label, fmt_num(stat_value, 3), stat_df_text),
        sprintf("p = %s (alpha = %s)", p_value_fmt, fmt_num(alpha_level, 3))
      )
      if (isTRUE(show_effect_line_cont)) annotation_lines <- c(annotation_lines, effect_line)

      caption_parts <- c(
        sprintf("Summary: mean +- SD = %s +- %s; median [Q1, Q3] = %s [%s, %s].", fmt_num(m, 3), fmt_num(s, 3), fmt_num(med, 3), fmt_num(q1, 3), fmt_num(q3, 3)),
        sprintf("Test: %s (%s = %s%s, p = %s).", test_name, stat_label, fmt_num(stat_value, 3), stat_df_text, p_value_fmt)
      )
      if (isTRUE(show_ci_line_cont)) caption_parts <- c(caption_parts, ci_line)
      if (isTRUE(show_effect_line_cont)) caption_parts <- c(caption_parts, paste0("Effect: ", effect_line, "."))
      if (isTRUE(show_normality_line_cont)) caption_parts <- c(caption_parts, paste0("Normality: ", normality_line, "."))
      caption_text <- paste(caption_parts, collapse = "  ")

      plot_df <- data.frame(value = vals, stringsAsFactors = FALSE)
      bins_n <- max(10, min(45, ceiling(sqrt(n))))
      p <- ggplot2::ggplot(plot_df, ggplot2::aes(x = value))

      if (isTRUE(show_histogram)) {
        p <- p + ggplot2::geom_histogram(
          ggplot2::aes(y = after_stat(density)),
          bins = bins_n,
          fill = one_value_primary_fill_color,
          color = one_value_bar_border_color,
          alpha = 0.78
        )
      }
      if (isTRUE(show_density)) {
        p <- p + ggplot2::geom_density(color = one_value_density_color, linewidth = 1.15, adjust = 1)
      }
      if (isTRUE(show_rug)) {
        p <- p + ggplot2::geom_rug(sides = "b", alpha = 0.26, color = one_value_rug_color)
      }
      if (isTRUE(show_reference_line)) {
        p <- p + ggplot2::geom_vline(xintercept = ref_val, color = one_value_reference_line_color, linetype = "dashed", linewidth = 1.05)
      }
      if (isTRUE(show_mean_line)) {
        p <- p + ggplot2::geom_vline(xintercept = m, color = one_value_mean_line_color, linewidth = 1.0)
      }
      if (isTRUE(show_median_line_cont)) {
        p <- p + ggplot2::geom_vline(xintercept = med, color = one_value_median_line_color, linetype = "dotdash", linewidth = 0.95)
      }
      if (isTRUE(show_ci_band) && is.finite(ci_abs_l) && is.finite(ci_abs_u)) {
        p <- p + ggplot2::annotate(
          "rect",
          xmin = ci_abs_l,
          xmax = ci_abs_u,
          ymin = -Inf,
          ymax = Inf,
          fill = one_value_ci_band_color,
          alpha = 0.13
        ) +
        ggplot2::geom_vline(
          xintercept = c(ci_abs_l, ci_abs_u),
          color = one_value_ci_band_color,
          linetype = "dashed",
          linewidth = 0.7,
          alpha = 0.85
        )
      }

      # ── Individual value labels on the plot ──────────────────────────
      show_mean_label           <- resolve_plot_element_flag(plot_labels_cfg, "show_mean_label",           FALSE)
      show_median_label         <- resolve_plot_element_flag(plot_labels_cfg, "show_median_label",         FALSE)
      show_reference_val_label  <- resolve_plot_element_flag(plot_labels_cfg, "show_reference_val_label",  FALSE)
      show_ci_lower_label       <- resolve_plot_element_flag(plot_labels_cfg, "show_ci_lower_label",       FALSE)
      show_ci_upper_label       <- resolve_plot_element_flag(plot_labels_cfg, "show_ci_upper_label",       FALSE)
      show_q1_label             <- resolve_plot_element_flag(plot_labels_cfg, "show_q1_label",             FALSE)
      show_q3_label             <- resolve_plot_element_flag(plot_labels_cfg, "show_q3_label",             FALSE)

      any_label <- isTRUE(show_mean_label) || isTRUE(show_median_label) || isTRUE(show_reference_val_label) ||
                   isTRUE(show_ci_lower_label) || isTRUE(show_ci_upper_label) ||
                   isTRUE(show_q1_label) || isTRUE(show_q3_label)

      if (any_label) {
        # Common y reference — top of kernel density, used to position labels cleanly
        y_top <- tryCatch({
          dens <- stats::density(vals, adjust = 1)
          max(dens$y) * 0.94
        }, error = function(e) Inf)

        lbl_size <- 3.0
        lbl_fill <- grDevices::adjustcolor(one_value_annotation_fill_color, alpha.f = 0.84)

        # ── Mean ──
        if (isTRUE(show_mean_label)) {
          p <- p + ggplot2::annotate(
            "label", x = m, y = y_top,
            label = paste0("Mean\n", fmt_num(m, 3)),
            size = lbl_size, hjust = 0.5, vjust = 1,
            fill = lbl_fill, color = one_value_mean_line_color,
            label.padding = grid::unit(0.15, "lines"), label.size = 0.22
          )
        }

        # ── Median ──
        if (isTRUE(show_median_label)) {
          p <- p + ggplot2::annotate(
            "label", x = med, y = y_top * 0.82,
            label = paste0("Median\n", fmt_num(med, 3)),
            size = lbl_size, hjust = 0.5, vjust = 1,
            fill = lbl_fill, color = one_value_median_line_color,
            label.padding = grid::unit(0.15, "lines"), label.size = 0.22
          )
        }

        # ── Reference ──
        if (isTRUE(show_reference_val_label) && is.finite(ref_val)) {
          p <- p + ggplot2::annotate(
            "label", x = ref_val, y = y_top * 0.72,
            label = paste0("Reference\n", fmt_num(ref_val, 3)),
            size = lbl_size, hjust = 0.5, vjust = 1,
            fill = lbl_fill, color = one_value_reference_line_color,
            label.padding = grid::unit(0.15, "lines"), label.size = 0.22
          )
        }

        # ── CI Low ──
        if (isTRUE(show_ci_lower_label) && is.finite(ci_abs_l)) {
          p <- p + ggplot2::annotate(
            "label", x = ci_abs_l, y = y_top * 0.62,
            label = paste0(ci_percent, "% CI Low\n", fmt_num(ci_abs_l, 3)),
            size = lbl_size - 0.2, hjust = 0.5, vjust = 1,
            fill = lbl_fill, color = one_value_ci_band_color,
            label.padding = grid::unit(0.13, "lines"), label.size = 0.18
          )
        }

        # ── CI High ──
        if (isTRUE(show_ci_upper_label) && is.finite(ci_abs_u)) {
          p <- p + ggplot2::annotate(
            "label", x = ci_abs_u, y = y_top * 0.62,
            label = paste0(ci_percent, "% CI High\n", fmt_num(ci_abs_u, 3)),
            size = lbl_size - 0.2, hjust = 0.5, vjust = 1,
            fill = lbl_fill, color = one_value_ci_band_color,
            label.padding = grid::unit(0.13, "lines"), label.size = 0.18
          )
        }

        # ── Q1 ── (adds dotted Q1 guide line + label)
        if (isTRUE(show_q1_label) && is.finite(q1)) {
          p <- p +
            ggplot2::geom_vline(xintercept = q1, color = one_value_median_line_color,
                                linetype = "dotted", linewidth = 0.7, alpha = 0.7) +
            ggplot2::annotate(
              "label", x = q1, y = y_top * 0.44,
              label = paste0("Q1\n", fmt_num(q1, 3)),
              size = lbl_size - 0.2, hjust = 0.5, vjust = 1,
              fill = lbl_fill, color = one_value_median_line_color,
              label.padding = grid::unit(0.13, "lines"), label.size = 0.18
            )
        }

        # ── Q3 ── (adds dotted Q3 guide line + label)
        if (isTRUE(show_q3_label) && is.finite(q3)) {
          p <- p +
            ggplot2::geom_vline(xintercept = q3, color = one_value_median_line_color,
                                linetype = "dotted", linewidth = 0.7, alpha = 0.7) +
            ggplot2::annotate(
              "label", x = q3, y = y_top * 0.44,
              label = paste0("Q3\n", fmt_num(q3, 3)),
              size = lbl_size - 0.2, hjust = 0.5, vjust = 1,
              fill = lbl_fill, color = one_value_median_line_color,
              label.padding = grid::unit(0.13, "lines"), label.size = 0.18
            )
        }
      }

      p <- p +
        ggplot2::scale_y_continuous(expand = ggplot2::expansion(mult = c(0, 0.18))) +
        ggplot2::labs(
          title = paste("One-Value Continuous Comparison:", variable_name),
          subtitle = sprintf("%s | reference = %s | n = %d", test_name, fmt_num(ref_val, 3), n),
          x = variable_name,
          y = "Density",
          caption = if (isTRUE(show_caption)) caption_text else NULL
        ) +
        ggplot2::theme_minimal(base_size = 13) +
        ggplot2::theme(
          plot.title = ggplot2::element_text(face = "bold", size = 15),
          plot.subtitle = ggplot2::element_text(size = 11.5, color = one_value_subtitle_color),
          plot.caption = ggplot2::element_text(size = 9.3, hjust = 0, color = one_value_caption_color),
          axis.title = ggplot2::element_text(face = "bold"),
          panel.grid.minor = ggplot2::element_blank(),
          legend.position = "none"
        )

      if (isTRUE(show_annotation_panel)) {
        p <- p + ggplot2::annotate(
          "label",
          x = Inf,
          y = Inf,
          label = paste(annotation_lines, collapse = "\n"),
          hjust = 1.03,
          vjust = 1.03,
          size = 3.35,
          linewidth = 0.18,
          label.padding = grid::unit(0.20, "lines"),
          fill = grDevices::adjustcolor(one_value_annotation_fill_color, alpha.f = 0.88),
          color = one_value_annotation_text_color
        )
      }

      custom_ggsave(output_path, plot = p, plot_key = "one_value_plot", width = 11.8, height = 8.2, dpi = 320, device = "png")
    } else if (data_type == "categorical_binary") {
      cat_vals <- as.character(raw_values)
      cat_vals <- cat_vals[!is.na(cat_vals) & trimws(cat_vals) != ""]
      if (length(cat_vals) == 0) {
        stop("Binary one-value publication plot needs non-empty categorical values.")
      }

      counts <- table(cat_vals)
      categories <- names(counts)
      ordered_categories <- as.character(one_value_summary$categories)
      if (length(ordered_categories) > 0) {
        ordered_categories <- ordered_categories[ordered_categories %in% categories]
        categories <- c(ordered_categories, setdiff(categories, ordered_categories))
      }
      counts_vec <- as.numeric(counts[categories])
      counts_vec[is.na(counts_vec)] <- 0
      n_total <- sum(counts_vec)
      if (n_total <= 0) stop("Binary one-value publication plot has zero total count.")
      props <- counts_vec / n_total

      success_level <- safe_text(one_value_summary$success_level, categories[1])
      if (!(success_level %in% categories)) success_level <- categories[1]
      success_count <- as.numeric(counts[success_level])
      if (!is.finite(success_count)) success_count <- 0
      obs_prop <- success_count / n_total
      ref_prop <- suppressWarnings(as.numeric(one_value_summary$reference_proportion))
      if (!is.finite(ref_prop)) ref_prop <- suppressWarnings(as.numeric(one_value_summary$reference_value))
      if (!is.finite(ref_prop)) ref_prop <- 0.5

      test_info <- one_value_summary$proportion_test
      method_name <- safe_text(test_info$method, "Proportion test")
      stat_label <- safe_text(test_info$statistic_label, "Statistic")
      stat_val <- suppressWarnings(as.numeric(test_info$statistic))
      p_value_fmt <- safe_text(test_info$formatted_p, fmt_p_value(suppressWarnings(as.numeric(test_info$p_value))))

      ci_l <- suppressWarnings(as.numeric(test_info$conf_int_lower[1]))
      ci_u <- suppressWarnings(as.numeric(test_info$conf_int_upper[1]))
      if (length(ci_l) == 0 || !is.finite(ci_l)) ci_l <- NA_real_
      if (length(ci_u) == 0 || !is.finite(ci_u)) ci_u <- NA_real_
      if (!(is.finite(ci_l) && is.finite(ci_u))) {
        ci_try <- tryCatch(suppressWarnings(prop.test(success_count, n_total, correct = FALSE)$conf.int), error = function(e) NULL)
        if (is.null(ci_try)) {
          ci_try <- tryCatch(suppressWarnings(binom.test(success_count, n_total)$conf.int), error = function(e) NULL)
        }
        if (!is.null(ci_try)) {
          ci_l <- as.numeric(ci_try[1])
          ci_u <- as.numeric(ci_try[2])
        }
      }

      plot_df <- data.frame(
        category = factor(categories, levels = categories),
        count = counts_vec,
        proportion = props,
        stringsAsFactors = FALSE
      )
      fill_values <- get_level_color_map(variable_name, categories, pick_cols(length(categories)))
      y_top <- max(c(plot_df$proportion, ref_prop, ci_u), na.rm = TRUE)
      if (!is.finite(y_top)) y_top <- 1
      y_upper <- max(0.25, min(1, y_top + 0.22))

      ci_df <- data.frame(
        category = factor(success_level, levels = categories),
        ymin = if (is.finite(ci_l)) ci_l else NA_real_,
        ymax = if (is.finite(ci_u)) ci_u else NA_real_,
        stringsAsFactors = FALSE
      )
      show_binary_ci <- isTRUE(show_ci_errorbar) && is.finite(ci_l) && is.finite(ci_u)

      caption_parts <- c(
        sprintf("Test: %s (%s = %s, p = %s, alpha = %s).", method_name, stat_label, fmt_num(stat_val, 3), p_value_fmt, fmt_num(alpha_level, 3)),
        sprintf("Observed success proportion for '%s': %d/%d = %s; reference p0 = %s.", success_level, as.integer(success_count), as.integer(n_total), fmt_num(obs_prop, 4), fmt_num(ref_prop, 4))
      )
      if (isTRUE(show_binary_ci)) {
        caption_parts <- c(caption_parts, sprintf("95%% CI for observed success proportion: [%s, %s].", fmt_num(ci_l, 4), fmt_num(ci_u, 4)))
      }
      caption_text <- paste(caption_parts, collapse = "  ")

      p <- ggplot2::ggplot(plot_df, ggplot2::aes(x = category, y = proportion, fill = category))
      if (isTRUE(show_bars)) {
        p <- p + ggplot2::geom_col(width = 0.64, color = one_value_bar_border_color, alpha = 0.86)
      }
      if (isTRUE(show_bar_labels)) {
        p <- p + ggplot2::geom_text(
          ggplot2::aes(label = sprintf("%.1f%% (n=%d)", proportion * 100, count)),
          vjust = -0.48,
          size = 3.45,
          fontface = "bold",
          color = one_value_label_text_color
        )
      }
      if (isTRUE(show_reference_line)) {
        p <- p + ggplot2::geom_hline(yintercept = ref_prop, color = one_value_reference_line_color, linetype = "dashed", linewidth = 1.05)
      }
      if (isTRUE(show_reference_line) && isTRUE(show_reference_label)) {
        p <- p + ggplot2::annotate(
          "text",
          x = Inf,
          y = ref_prop,
          label = paste0("Reference p0 = ", fmt_num(ref_prop, 3)),
          vjust = -0.45,
          hjust = 1.05,
          size = 3.3,
          color = one_value_reference_label_color,
          fontface = "bold"
        )
      }
      p <- p +
        ggplot2::scale_fill_manual(values = fill_values, drop = FALSE) +
        ggplot2::scale_y_continuous(
          limits = c(0, y_upper),
          labels = function(y) paste0(round(y * 100), "%"),
          expand = ggplot2::expansion(mult = c(0, 0))
        ) +
        ggplot2::labs(
          title = paste("One-Value Binary Proportion Comparison:", variable_name),
          subtitle = sprintf("%s | success = %s | n = %d", method_name, success_level, n_total),
          x = variable_name,
          y = "Proportion",
          caption = if (isTRUE(show_caption)) caption_text else NULL
        ) +
        ggplot2::theme_minimal(base_size = 13) +
        ggplot2::theme(
          plot.title = ggplot2::element_text(face = "bold", size = 15),
          plot.subtitle = ggplot2::element_text(size = 11.5, color = one_value_subtitle_color),
          plot.caption = ggplot2::element_text(size = 9.3, hjust = 0, color = one_value_caption_color),
          axis.title = ggplot2::element_text(face = "bold"),
          panel.grid.minor = ggplot2::element_blank(),
          panel.background = ggplot2::element_rect(fill = "#ffffff", color = NA),
          plot.background = ggplot2::element_rect(fill = "#ffffff", color = NA),
          legend.position = "none"
        )

      if (isTRUE(show_binary_ci)) {
        p <- p + ggplot2::geom_errorbar(
          data = ci_df,
          ggplot2::aes(x = category, ymin = ymin, ymax = ymax),
          inherit.aes = FALSE,
          width = 0.12,
          linewidth = 0.95,
          color = one_value_ci_errorbar_color
        )
      }

      custom_ggsave(output_path, plot = p, plot_key = "one_value_plot", width = 11.4, height = 7.8, dpi = 320, device = "png")
    } else if (data_type == "categorical_multiclass") {
      cat_vals <- as.character(raw_values)
      cat_vals <- cat_vals[!is.na(cat_vals) & trimws(cat_vals) != ""]
      if (length(cat_vals) == 0) {
        stop("Multiclass one-value publication plot needs non-empty categorical values.")
      }

      counts <- table(cat_vals)
      categories <- names(counts)
      ordered_categories <- as.character(one_value_summary$categories)
      if (length(ordered_categories) > 0) {
        ordered_categories <- ordered_categories[ordered_categories %in% categories]
        categories <- c(ordered_categories, setdiff(categories, ordered_categories))
      }

      observed_counts <- as.numeric(counts[categories])
      observed_counts[is.na(observed_counts)] <- 0
      n_total <- sum(observed_counts)
      if (n_total <= 0) stop("Multiclass one-value publication plot has zero total count.")
      observed_prop <- observed_counts / n_total

      expected_prop <- suppressWarnings(as.numeric(one_value_summary$expected_proportions))
      if (length(expected_prop) != length(categories) || any(!is.finite(expected_prop)) || sum(expected_prop) <= 0) {
        expected_prop <- rep(1 / length(categories), length(categories))
      } else {
        expected_prop <- expected_prop / sum(expected_prop)
      }
      expected_counts <- expected_prop * n_total

      plot_long <- rbind(
        data.frame(
          category = factor(categories, levels = categories),
          series = "Observed",
          proportion = observed_prop,
          count = observed_counts,
          stringsAsFactors = FALSE
        ),
        data.frame(
          category = factor(categories, levels = categories),
          series = "Expected",
          proportion = expected_prop,
          count = expected_counts,
          stringsAsFactors = FALSE
        )
      )

      gof <- one_value_summary$chisq_gof
      if (is.null(gof) && !is.null(result_list$chisq_gof)) gof <- result_list$chisq_gof
      chi_sq <- suppressWarnings(as.numeric(gof$statistic))
      gof_df <- suppressWarnings(as.numeric(gof$df))
      p_value_fmt <- safe_text(gof$formatted_p, fmt_p_value(suppressWarnings(as.numeric(gof$p_value))))
      proportions_note <- safe_text(one_value_summary$proportions_note, "")
      if (identical(proportions_note, "N/A")) proportions_note <- ""

      delta_prop <- observed_prop - expected_prop
      ord <- order(abs(delta_prop), decreasing = TRUE)
      top_k <- min(3, length(ord))
      deviation_text <- ""
      if (top_k > 0) {
        top_idx <- ord[seq_len(top_k)]
        deviation_text <- paste(
          sprintf(
            "%s (%+0.1f pp)",
            categories[top_idx],
            delta_prop[top_idx] * 100
          ),
          collapse = ", "
        )
      }

      caption_parts <- c(
        sprintf(
          "Chi-square goodness-of-fit: X2 = %s, df = %s, p = %s (alpha = %s), n = %d.",
          fmt_num(chi_sq, 3),
          fmt_num(gof_df, 3),
          p_value_fmt,
          fmt_num(alpha_level, 3),
          as.integer(n_total)
        )
      )
      if (nzchar(deviation_text)) {
        caption_parts <- c(caption_parts, paste0("Largest observed-expected deviations: ", deviation_text, "."))
      }
      if (nzchar(proportions_note)) {
        caption_parts <- c(caption_parts, proportions_note)
      }
      caption_text <- paste(caption_parts, collapse = "  ")

      dodge_w <- 0.72
      active_series <- c()
      if (isTRUE(show_observed_series)) active_series <- c(active_series, "Observed")
      if (isTRUE(show_expected_series)) active_series <- c(active_series, "Expected")
      if (length(active_series) == 0) active_series <- "Observed"

      plot_long_active <- plot_long[plot_long$series %in% active_series, , drop = FALSE]
      fill_map <- c()
      if ("Observed" %in% active_series) fill_map["Observed"] <- one_value_primary_fill_color
      if ("Expected" %in% active_series) fill_map["Expected"] <- one_value_secondary_fill_color

      p <- ggplot2::ggplot(plot_long_active, ggplot2::aes(x = category, y = proportion, fill = series))
      if (isTRUE(show_bars)) {
        p <- p + ggplot2::geom_col(
          position = ggplot2::position_dodge(width = dodge_w),
          width = 0.62,
          color = one_value_bar_border_color,
          alpha = 0.9
        )
      }
      if (isTRUE(show_bar_labels) && ("Observed" %in% active_series)) {
        p <- p + ggplot2::geom_text(
          data = plot_long_active[plot_long_active$series == "Observed", , drop = FALSE],
          ggplot2::aes(label = sprintf("%.1f%%", proportion * 100), group = series),
          position = ggplot2::position_dodge(width = dodge_w),
          vjust = -0.48,
          size = 3.35,
          color = one_value_label_text_color,
          fontface = "bold"
        )
      }
      p <- p +
        ggplot2::scale_fill_manual(values = fill_map, drop = FALSE) +
        ggplot2::scale_y_continuous(
          labels = function(y) paste0(round(y * 100), "%"),
          expand = ggplot2::expansion(mult = c(0, 0.16))
        ) +
        ggplot2::labs(
          title = paste("Chi-square Goodness-of-Fit:", variable_name),
          subtitle = sprintf("Observed vs expected category proportions | n = %d", n_total),
          x = variable_name,
          y = "Proportion",
          fill = if (isTRUE(show_legend) && length(active_series) > 1) "" else NULL,
          caption = if (isTRUE(show_caption)) caption_text else NULL
        ) +
        ggplot2::theme_minimal(base_size = 13) +
        ggplot2::theme(
          plot.title = ggplot2::element_text(face = "bold", size = 15),
          plot.subtitle = ggplot2::element_text(size = 11.5, color = one_value_subtitle_color),
          plot.caption = ggplot2::element_text(size = 9.3, hjust = 0, color = one_value_caption_color),
          axis.title = ggplot2::element_text(face = "bold"),
          axis.text.x = ggplot2::element_text(angle = if (max(nchar(categories)) > 10) 22 else 0, hjust = 1),
          panel.grid.minor = ggplot2::element_blank(),
          panel.background = ggplot2::element_rect(fill = "#ffffff", color = NA),
          plot.background = ggplot2::element_rect(fill = "#ffffff", color = NA),
          legend.position = if (isTRUE(show_legend) && length(active_series) > 1) "top" else "none"
        )

      custom_ggsave(output_path, plot = p, plot_key = "one_value_plot", width = 12.0, height = 8.1, dpi = 320, device = "png")
    } else {
      stop(sprintf("Unsupported one-value data type for publication plot: %s", data_type))
    }

    TRUE
  }, error = function(e) {
    call_text <- tryCatch(paste(deparse(conditionCall(e)), collapse = " "), error = function(err) "")
    plot_error <<- paste0(e$message, if (nzchar(call_text)) paste0(" [", call_text, "]") else "")
    FALSE
  })

  if (!isTRUE(ok) || !file.exists(output_path)) {
    if (!is.null(plot_error) && nzchar(plot_error)) {
      return(list(generated = FALSE, path = NULL, error = paste0("Failed to generate one-value publication plot image: ", plot_error)))
    }
    return(list(generated = FALSE, path = NULL, error = "Failed to generate one-value publication plot image."))
  }

  list(generated = TRUE, path = output_path, error = NULL)
}

create_three_group_publication_plot <- function(data, group_var, response_var, result_list, base_output_image, alpha_level = 0.05) {
  if (!(group_var %in% colnames(data)) || !(response_var %in% colnames(data))) {
    return(list(generated = FALSE, path = NULL, error = "Three-group publication plot could not be generated: missing group/response columns."))
  }
  if (!requireNamespace("ggplot2", quietly = TRUE)) {
    return(list(generated = FALSE, path = NULL, error = "Three-group publication plot requires ggplot2."))
  }

  plot_df <- data[, c(group_var, response_var), drop = FALSE]
  colnames(plot_df) <- c("group", "value")
  plot_df$value <- suppressWarnings(as.numeric(as.character(plot_df$value)))
  plot_df <- plot_df[!is.na(plot_df$group) & is.finite(plot_df$value), , drop = FALSE]
  if (nrow(plot_df) < 6) {
    return(list(generated = FALSE, path = NULL, error = "Three-group publication plot needs at least 6 finite observations."))
  }

  plot_df$group <- as.factor(as.character(plot_df$group))
  group_levels <- levels(plot_df$group)
  if (length(group_levels) < 3) {
    return(list(generated = FALSE, path = NULL, error = "Three-group publication plot requires at least 3 groups."))
  }
  ci_level <- resolve_conf_level_from_alpha(alpha_level)
  ci_prob <- (1 + ci_level) / 2

  output_path <- gsub("\\.png$", "_three_group_publication.png", base_output_image)
  if (identical(output_path, base_output_image)) {
    output_path <- paste0(base_output_image, "_three_group_publication.png")
  }

  fmt_num <- function(v, digits = 3) {
    num <- suppressWarnings(as.numeric(v[1]))
    if (!is.finite(num)) return("N/A")
    format(round(num, digits), nsmall = digits)
  }

  safe_text <- function(v, fallback = "N/A") {
    if (is.null(v) || length(v) == 0) return(fallback)
    txt <- trimws(as.character(v[1]))
    if (nzchar(txt)) txt else fallback
  }

  summary_rows <- lapply(group_levels, function(g) {
    vals <- plot_df$value[plot_df$group == g]
    vals <- vals[is.finite(vals)]
    n <- length(vals)
    if (n == 0) return(NULL)
    m <- mean(vals, na.rm = TRUE)
    s <- if (n > 1) sd(vals, na.rm = TRUE) else NA_real_
    med <- median(vals, na.rm = TRUE)
    q1 <- as.numeric(stats::quantile(vals, probs = 0.25, na.rm = TRUE, names = FALSE, type = 7))
    q3 <- as.numeric(stats::quantile(vals, probs = 0.75, na.rm = TRUE, names = FALSE, type = 7))
    se <- if (is.finite(s) && n > 0) s / sqrt(n) else NA_real_
    t_crit <- if (n > 1) stats::qt(ci_prob, df = n - 1) else NA_real_
    ci_half <- if (is.finite(se) && is.finite(t_crit)) se * t_crit else NA_real_
    ci_low <- if (is.finite(ci_half)) m - ci_half else m
    ci_up <- if (is.finite(ci_half)) m + ci_half else m
    list(
      group = as.character(g),
      n = as.numeric(n),
      mean = as.numeric(m),
      sd = as.numeric(s),
      median = as.numeric(med),
      q1 = as.numeric(q1),
      q3 = as.numeric(q3),
      ci_low = as.numeric(ci_low),
      ci_up = as.numeric(ci_up)
    )
  })
  summary_rows <- Filter(Negate(is.null), summary_rows)
  if (length(summary_rows) < 3) {
    return(list(generated = FALSE, path = NULL, error = "Three-group publication plot could not compute group summaries."))
  }

  summary_df <- data.frame(
    group = factor(sapply(summary_rows, function(r) r$group), levels = group_levels),
    n = as.numeric(sapply(summary_rows, function(r) r$n)),
    mean = as.numeric(sapply(summary_rows, function(r) r$mean)),
    sd = as.numeric(sapply(summary_rows, function(r) r$sd)),
    median = as.numeric(sapply(summary_rows, function(r) r$median)),
    q1 = as.numeric(sapply(summary_rows, function(r) r$q1)),
    q3 = as.numeric(sapply(summary_rows, function(r) r$q3)),
    ci_low = as.numeric(sapply(summary_rows, function(r) r$ci_low)),
    ci_up = as.numeric(sapply(summary_rows, function(r) r$ci_up)),
    stringsAsFactors = FALSE
  )

  test_name <- "One-way group comparison"
  stat_label <- "Statistic"
  stat_value <- NA_real_
  p_fmt <- "N/A"
  df_text <- ""
  effect_line <- ""

  if (!is.null(result_list$anova)) {
    an <- result_list$anova
    test_type <- tolower(safe_text(an$test_type, "standard"))
    test_name <- if (grepl("welch", test_type, ignore.case = TRUE)) "Welch One-Way ANOVA" else "One-Way ANOVA"
    stat_label <- "F"
    stat_value <- suppressWarnings(as.numeric(an$statistic))
    p_fmt <- safe_text(an$formatted_p, fmt_p_value(suppressWarnings(as.numeric(an$p_value))))
    df1 <- suppressWarnings(as.numeric(if (!is.null(an$df_between)) an$df_between else an$df1))
    df2 <- suppressWarnings(as.numeric(if (!is.null(an$df_within)) an$df_within else an$df2))
    if (is.finite(df1) || is.finite(df2)) {
      df_text <- paste0(
        " | df = ",
        if (is.finite(df1)) fmt_num(df1, 3) else "N/A",
        ", ",
        if (is.finite(df2)) fmt_num(df2, 3) else "N/A"
      )
    }
    eta_val <- suppressWarnings(as.numeric(if (!is.null(an$eta_squared)) an$eta_squared else an$effect_size))
    if (is.finite(eta_val)) {
      effect_line <- sprintf("Eta-squared = %s (%s)", fmt_num(eta_val, 3), safe_text(an$effect_size_label, "effect size"))
    }
  } else if (!is.null(result_list$kruskal)) {
    kw <- result_list$kruskal
    test_name <- "Kruskal-Wallis"
    stat_label <- "Chi-squared"
    stat_value <- suppressWarnings(as.numeric(kw$statistic))
    p_fmt <- safe_text(kw$formatted_p, fmt_p_value(suppressWarnings(as.numeric(kw$p_value))))
    df_kw <- suppressWarnings(as.numeric(kw$df))
    if (is.finite(df_kw)) {
      df_text <- paste0(" | df = ", fmt_num(df_kw, 3))
    }
    eps_val <- suppressWarnings(as.numeric(kw$epsilon_squared))
    if (is.finite(eps_val)) {
      effect_line <- sprintf("Epsilon-squared = %s (%s)", fmt_num(eps_val, 3), safe_text(kw$effect_size_label, "effect size"))
    }
  }

  subtitle_text <- sprintf("%s | %s = %s%s | p = %s", test_name, stat_label, fmt_num(stat_value, 3), df_text, p_fmt)

  caption_group_lines <- apply(summary_df, 1, function(row) {
    sprintf(
      "%s: n=%d | mean +- SD=%s +- %s | median [Q1,Q3]=%s [%s,%s]",
      as.character(row[["group"]]),
      as.integer(as.numeric(row[["n"]])),
      fmt_num(as.numeric(row[["mean"]]), 3),
      fmt_num(as.numeric(row[["sd"]]), 3),
      fmt_num(as.numeric(row[["median"]]), 3),
      fmt_num(as.numeric(row[["q1"]]), 3),
      fmt_num(as.numeric(row[["q3"]]), 3)
    )
  })

  caption_parts <- c(
    caption_group_lines,
    sprintf("Inference: %s (%s = %s%s, p = %s, alpha = %s).", test_name, stat_label, fmt_num(stat_value, 3), df_text, p_fmt, fmt_num(alpha_level, 3))
  )

  annotation_lines <- c(
    sprintf("groups = %d", length(group_levels)),
    sprintf("n = %d", nrow(plot_df)),
    sprintf("%s = %s%s", stat_label, fmt_num(stat_value, 3), df_text),
    sprintf("p = %s", p_fmt)
  )

  group_fill_values <- get_level_color_map(group_var, group_levels, pick_cols(length(group_levels)))
  group_color_intensity <- get_custom_plot_intensity("three_group_group_color_intensity", 1)
  group_fill_values <- apply_intensity_to_color_map(group_fill_values, group_color_intensity)
  box_border_color <- get_custom_plot_color("three_group_box_border_color", "#1f2937")
  outlier_color <- get_custom_plot_color("three_group_outlier_color", "#f59e0b")
  mean_overlay_color <- get_custom_plot_color("three_group_mean_overlay_color", "#dc2626")
  label_color <- get_custom_plot_color("three_group_label_color", "#0f172a")
  jitter_color <- NA_character_
  jitter_size <- get_custom_plot_point_size("three_group_jitter_size", 2.4)
  jitter_use_box_mode <- get_custom_plot_flag("three_group_jitter_use_box", FALSE)
  ci_point_color <- get_custom_plot_color("three_group_ci_point_color", mean_overlay_color)
  ci_errorbar_color <- get_custom_plot_color("three_group_ci_errorbar_color", "#334155")
  plot_labels_cfg <- to_plain_list(resolve_labels_for_plot("three_group_publication_plot"))
  show_box <- resolve_plot_element_flag(plot_labels_cfg, "show_box", TRUE)
  show_raw_points <- resolve_plot_element_flag(plot_labels_cfg, "show_raw_points", TRUE)
  show_mean_ci <- resolve_plot_element_flag(plot_labels_cfg, "show_mean_ci", TRUE)
  show_mean_point <- resolve_plot_element_flag(plot_labels_cfg, "show_mean_point", TRUE)
  show_median <- resolve_plot_element_flag(plot_labels_cfg, "show_median", TRUE)
  show_annotation_panel <- resolve_plot_element_flag(plot_labels_cfg, "show_annotation_panel", TRUE)
  show_caption <- resolve_plot_element_flag(plot_labels_cfg, "show_caption", TRUE)
  show_effect_line <- resolve_plot_element_flag(plot_labels_cfg, "show_effect_line", TRUE)
  show_posthoc_letters <- resolve_plot_element_flag(plot_labels_cfg, "show_posthoc_letters", TRUE)
  show_points_left <- resolve_plot_element_flag(plot_labels_cfg, "show_points_left", TRUE)

  use_jitter_override <- FALSE
  if (!isTRUE(jitter_use_box_mode)) {
    jitter_color_override <- plot_colors_list[["three_group_jitter_color"]]
    if (!is.null(jitter_color_override)) {
      jitter_color_candidate <- trimws(as.character(jitter_color_override[1]))
      if (is_valid_color_value(jitter_color_candidate)) {
        jitter_color <- jitter_color_candidate
        use_jitter_override <- TRUE
      }
    }
  }
  if (!is_valid_color_value(ci_point_color)) ci_point_color <- mean_overlay_color
  if (!is_valid_color_value(ci_errorbar_color)) ci_errorbar_color <- "#334155"
  show_effect_line <- isTRUE(show_effect_line) && nzchar(effect_line)

  y_vals <- plot_df$value
  y_range <- range(y_vals, na.rm = TRUE)
  y_span <- diff(y_range)
  if (!is.finite(y_span) || y_span <= 0) y_span <- max(abs(y_range), na.rm = TRUE)
  if (!is.finite(y_span) || y_span <= 0) y_span <- 1
  max_ci <- max(summary_df$ci_up, na.rm = TRUE)
  if (!is.finite(max_ci)) max_ci <- max(y_vals, na.rm = TRUE)
  if (!is.finite(max_ci)) max_ci <- 1

  parse_pair_from_comparison <- function(comparison_text, known_groups) {
    if (is.null(comparison_text) || length(comparison_text) == 0) {
      return(c(NA_character_, NA_character_))
    }
    txt <- trimws(as.character(comparison_text[1]))
    if (!nzchar(txt)) return(c(NA_character_, NA_character_))

    try_split <- function(pattern) {
      parts <- strsplit(txt, pattern, perl = TRUE)[[1]]
      if (length(parts) != 2) return(c(NA_character_, NA_character_))
      g1 <- trimws(parts[1])
      g2 <- trimws(parts[2])
      if (g1 %in% known_groups && g2 %in% known_groups && g1 != g2) return(c(g1, g2))
      c(NA_character_, NA_character_)
    }

    split_dash <- try_split("\\s+-\\s+")
    if (all(!is.na(split_dash))) return(split_dash)
    split_vs <- try_split("\\s+vs\\.?\\s+")
    if (all(!is.na(split_vs))) return(split_vs)

    matched <- known_groups[vapply(known_groups, function(g) grepl(g, txt, fixed = TRUE), logical(1))]
    matched <- unique(as.character(matched))
    if (length(matched) >= 2) return(matched[1:2])
    c(NA_character_, NA_character_)
  }

  extract_rows <- function(x) {
    if (is.null(x)) return(list())
    if (is.data.frame(x)) return(split(x, seq_len(nrow(x))))
    if (is.list(x)) return(x)
    list()
  }

  p_matrix <- matrix(1, nrow = length(group_levels), ncol = length(group_levels), dimnames = list(group_levels, group_levels))
  diag(p_matrix) <- 0
  has_posthoc_pairs <- FALSE

  register_pair <- function(g1, g2, p_value = NA_real_, is_sig = NA) {
    if (!(g1 %in% group_levels) || !(g2 %in% group_levels) || identical(g1, g2)) return(invisible(NULL))
    effective_p <- p_value
    if (!is.finite(effective_p)) {
      if (is.logical(is_sig) && length(is_sig) > 0 && !is.na(is_sig[1])) {
        effective_p <- if (isTRUE(is_sig[1])) 0 else 1
      } else {
        effective_p <- 1
      }
    }
    effective_p <- max(0, min(1, as.numeric(effective_p)))
    p_matrix[g1, g2] <<- effective_p
    p_matrix[g2, g1] <<- effective_p
    has_posthoc_pairs <<- TRUE
    invisible(NULL)
  }

  collect_posthoc_rows <- function(rows) {
    for (row_item in rows) {
      row_cfg <- to_plain_list(row_item)
      if (length(row_cfg) == 0) next
      g1 <- if (!is.null(row_cfg$group1)) trimws(as.character(row_cfg$group1[1])) else NA_character_
      g2 <- if (!is.null(row_cfg$group2)) trimws(as.character(row_cfg$group2[1])) else NA_character_
      if (!is.finite(match(g1, group_levels)) || !is.finite(match(g2, group_levels)) || identical(g1, g2)) {
        parsed <- parse_pair_from_comparison(row_cfg$comparison, group_levels)
        g1 <- parsed[1]
        g2 <- parsed[2]
      }
      p_adj <- suppressWarnings(as.numeric(if (!is.null(row_cfg$p_adj)) row_cfg$p_adj else if (!is.null(row_cfg$p_value)) row_cfg$p_value else NA_real_))
      is_sig <- NA
      if (!is.null(row_cfg$is_significant) && length(row_cfg$is_significant) > 0) {
        sig_txt <- tolower(trimws(as.character(row_cfg$is_significant[1])))
        if (sig_txt %in% c("true", "t", "1", "yes", "y")) is_sig <- TRUE
        if (sig_txt %in% c("false", "f", "0", "no", "n")) is_sig <- FALSE
      }
      register_pair(g1, g2, p_value = p_adj, is_sig = is_sig)
    }
    invisible(NULL)
  }

  tukey_rows_source <- if (!is.null(result_list$tukey_all)) result_list$tukey_all else result_list$tukey
  collect_posthoc_rows(extract_rows(tukey_rows_source))
  collect_posthoc_rows(extract_rows(result_list$games_howell))
  collect_posthoc_rows(extract_rows(result_list$dunn))

  posthoc_letters_df <- NULL
  if (isTRUE(show_posthoc_letters) && isTRUE(has_posthoc_pairs) && requireNamespace("multcompView", quietly = TRUE)) {
    letters_map <- tryCatch(multcompView::multcompLetters(p_matrix < alpha_level)$Letters, error = function(e) NULL)
    if (!is.null(letters_map)) {
      whiskers_df <- aggregate(
        value ~ group,
        data = plot_df,
        FUN = function(x) as.numeric(grDevices::boxplot.stats(x)$stats[5])
      )
      posthoc_letters_df <- data.frame(
        group = factor(names(letters_map), levels = group_levels),
        letter = as.character(letters_map),
        stringsAsFactors = FALSE
      )
      posthoc_letters_df <- merge(
        posthoc_letters_df,
        whiskers_df,
        by = "group",
        all.x = TRUE
      )
      posthoc_letters_df$y <- as.numeric(posthoc_letters_df$value) + max(y_span * 0.05, 0.05)
      posthoc_letters_df <- posthoc_letters_df[is.finite(posthoc_letters_df$y), , drop = FALSE]
    }
  }
  show_posthoc_letters <- isTRUE(show_posthoc_letters) && !is.null(posthoc_letters_df) && nrow(posthoc_letters_df) > 0

  if (isTRUE(show_effect_line) && nzchar(effect_line)) {
    caption_parts <- c(caption_parts, effect_line)
    annotation_lines <- c(annotation_lines, effect_line)
  }
  if (isTRUE(show_posthoc_letters)) {
    caption_parts <- c(caption_parts, "Compact letters: groups sharing a letter are not significantly different (adjusted post-hoc comparisons).")
    annotation_lines <- c(annotation_lines, "post-hoc letters = shown")
  }
  caption_text <- paste(caption_parts, collapse = "  ")

  y_annotation <- max_ci + y_span * 0.10
  point_left_nudge_value <- -0.22
  if (isTRUE(show_posthoc_letters) && !is.null(posthoc_letters_df)) {
    top_letter <- suppressWarnings(max(posthoc_letters_df$y, na.rm = TRUE))
    if (is.finite(top_letter)) {
      y_annotation <- max(y_annotation, top_letter + y_span * 0.08)
    }
  }

  plot_error <- NULL
  ok <- tryCatch({
    p <- ggplot2::ggplot(plot_df, ggplot2::aes(x = group, y = value, fill = group))

    if (isTRUE(show_box)) {
      p <- p + ggplot2::geom_boxplot(
        width = 0.56,
        alpha = 0.78,
        outlier.shape = if (isTRUE(show_raw_points)) NA else 19,
        outlier.alpha = 0.28,
        color = box_border_color,
        outlier.colour = outlier_color
      )
    }

    if (isTRUE(show_raw_points)) {
      if (use_jitter_override) {
        p <- p +
          ggplot2::geom_jitter(
            color = jitter_color,
            position = stable_jitter_position(width = 0.14, height = 0, seed = 202603021L),
            shape = 16,
            alpha = 1.0,
            size = jitter_size,
            show.legend = FALSE
          )
      } else {
        p <- p +
          ggplot2::geom_jitter(
            ggplot2::aes(color = group),
            position = stable_jitter_position(width = 0.14, height = 0, seed = 202603021L),
            shape = 16,
            alpha = 1.0,
            size = jitter_size,
            show.legend = FALSE
          )
      }
    }

    if (isTRUE(show_mean_ci)) {
      p <- p + ggplot2::geom_errorbar(
        data = summary_df,
        ggplot2::aes(x = group, ymin = ci_low, ymax = ci_up),
        inherit.aes = FALSE,
        width = 0.09,
        linewidth = 0.9,
        color = ci_errorbar_color
      )
    }

    if (isTRUE(show_mean_point)) {
      mean_legend_style <- resolve_plot_legend_item_style(plot_labels_cfg, "element::mean_point")
      if (!is.null(mean_legend_style) && identical(mean_legend_style$mark_type, "line")) {
        p <- p + ggplot2::geom_line(
          data = summary_df,
          ggplot2::aes(x = group, y = mean, group = 1),
          inherit.aes = FALSE,
          color = if (is.na(mean_legend_style$color)) ci_point_color else mean_legend_style$color,
          linetype = mean_legend_style$line_type,
          linewidth = mean_legend_style$line_width
        )
      } else {
        p <- p + ggplot2::geom_point(
          data = summary_df,
          ggplot2::aes(x = group, y = mean),
          inherit.aes = FALSE,
          shape = if (is.null(mean_legend_style)) 23 else mean_legend_style$shape,
          fill = if (!is.null(mean_legend_style) && !is.na(mean_legend_style$color)) mean_legend_style$color else ci_point_color,
          color = if (is.null(mean_legend_style)) "white" else if (!is.na(mean_legend_style$color)) mean_legend_style$color else ci_point_color,
          stroke = 0.28,
          size = 3.2
        )
      }
    }

    if (isTRUE(show_median)) {
      p <- p + ggplot2::geom_point(
        data = summary_df,
        ggplot2::aes(x = group, y = median),
        inherit.aes = FALSE,
        shape = 95,
        size = 9,
        color = "#0f766e"
      )
    }

    if (isTRUE(show_posthoc_letters)) {
      p <- p + ggplot2::geom_text(
        data = posthoc_letters_df,
        ggplot2::aes(x = group, y = y, label = letter),
        inherit.aes = FALSE,
        vjust = -0.15,
        size = 4.3,
        fontface = "bold",
        color = label_color
      )
    }

    p <- p +
      ggplot2::scale_fill_manual(values = group_fill_values, drop = FALSE) +
      ggplot2::scale_color_manual(values = group_fill_values, drop = FALSE) +
      ggplot2::expand_limits(y = y_annotation + y_span * 0.12) +
      ggplot2::labs(
        title = paste("Publication Plot (One-Way):", response_var),
        subtitle = subtitle_text,
        x = group_var,
        y = response_var,
        caption = if (isTRUE(show_caption)) caption_text else NULL
      ) +
      ggplot2::theme_minimal(base_size = 13) +
      ggplot2::theme(
        plot.title = ggplot2::element_text(face = "bold", size = 15),
        plot.subtitle = ggplot2::element_text(size = 11.5, color = "#334155"),
        plot.caption = ggplot2::element_text(size = 9.2, hjust = 0, color = "#475569"),
        axis.title = ggplot2::element_text(face = "bold"),
        panel.grid.minor = ggplot2::element_blank(),
        legend.position = "none"
      )

    if (isTRUE(show_annotation_panel)) {
      p <- p +
        ggplot2::annotate(
          "label",
          x = Inf,
          y = Inf,
          label = paste(annotation_lines, collapse = "\n"),
          hjust = 1.03,
          vjust = 1.03,
          size = 3.25,
          linewidth = 0.18,
          label.padding = grid::unit(0.20, "lines"),
          fill = grDevices::adjustcolor("#ffffff", alpha.f = 0.90),
          color = label_color
        )
    }

    custom_ggsave(output_path, plot = p, plot_key = "three_group_publication_plot", width = 12.0, height = 8.4, dpi = 320, device = "png")
    TRUE
  }, error = function(e) {
    call_text <- tryCatch(paste(deparse(conditionCall(e)), collapse = " "), error = function(err) "")
    plot_error <<- paste0(e$message, if (nzchar(call_text)) paste0(" [", call_text, "]") else "")
    FALSE
  })

  if (!isTRUE(ok) || !file.exists(output_path)) {
    if (!is.null(plot_error) && nzchar(plot_error)) {
      return(list(generated = FALSE, path = NULL, error = paste0("Failed to generate three-group publication plot image: ", plot_error)))
    }
    return(list(generated = FALSE, path = NULL, error = "Failed to generate three-group publication plot image."))
  }

  list(generated = TRUE, path = output_path, error = NULL)
}

create_two_group_publication_plot <- function(data, group_var, response_var, result_list, base_output_image, alpha_level = 0.05, is_paired = FALSE, subject_var = NULL) {
  if (!(group_var %in% colnames(data)) || !(response_var %in% colnames(data))) {
    return(list(generated = FALSE, path = NULL, error = "Two-group publication plot could not be generated: missing group/response columns."))
  }
  if (!requireNamespace("ggplot2", quietly = TRUE)) {
    return(list(generated = FALSE, path = NULL, error = "Two-group publication plot requires ggplot2."))
  }

  plot_df <- data[, c(group_var, response_var), drop = FALSE]
  colnames(plot_df) <- c("group", "value")
  plot_df$value <- suppressWarnings(as.numeric(as.character(plot_df$value)))
  plot_df <- plot_df[!is.na(plot_df$group) & is.finite(plot_df$value), , drop = FALSE]
  if (nrow(plot_df) < 4) {
    return(list(generated = FALSE, path = NULL, error = "Two-group publication plot needs at least 4 finite observations."))
  }

  plot_df$group <- as.factor(as.character(plot_df$group))
  group_levels <- levels(plot_df$group)
  if (length(group_levels) != 2) {
    return(list(generated = FALSE, path = NULL, error = "Two-group publication plot requires exactly 2 groups."))
  }
  ci_level <- resolve_conf_level_from_alpha(alpha_level)
  ci_prob <- (1 + ci_level) / 2
  ci_percent <- as.integer(round(ci_level * 100))

  output_path <- gsub("\\.png$", "_two_group_publication.png", base_output_image)
  if (identical(output_path, base_output_image)) {
    output_path <- paste0(base_output_image, "_two_group_publication.png")
  }

  fmt_num <- function(v, digits = 3) {
    num <- suppressWarnings(as.numeric(v[1]))
    if (!is.finite(num)) return("N/A")
    format(round(num, digits), nsmall = digits)
  }

  safe_text <- function(v, fallback = "N/A") {
    if (is.null(v) || length(v) == 0) return(fallback)
    txt <- trimws(as.character(v[1]))
    if (nzchar(txt)) txt else fallback
  }

  build_paired_dataset <- function() {
    subject_name <- if (!is.null(subject_var) && length(subject_var) > 0) trimws(as.character(subject_var[1])) else ""

    # Preferred: pair using explicit subject IDs when available.
    if (nzchar(subject_name) && subject_name %in% colnames(data)) {
      pair_df <- data[, c(subject_name, group_var, response_var), drop = FALSE]
      colnames(pair_df) <- c("pair_id", "group", "value")
      pair_df$pair_id <- as.character(pair_df$pair_id)
      pair_df$group <- as.character(pair_df$group)
      pair_df$value <- suppressWarnings(as.numeric(as.character(pair_df$value)))
      pair_df <- pair_df[
        !is.na(pair_df$pair_id) & pair_df$pair_id != "" &
          pair_df$group %in% group_levels &
          is.finite(pair_df$value),
        ,
        drop = FALSE
      ]

      if (nrow(pair_df) > 0) {
        pair_agg <- stats::aggregate(value ~ pair_id + group, data = pair_df, FUN = mean)
        pair_wide <- reshape(pair_agg, idvar = "pair_id", timevar = "group", direction = "wide")
        col_a <- paste0("value.", group_levels[1])
        col_b <- paste0("value.", group_levels[2])
        if (col_a %in% colnames(pair_wide) && col_b %in% colnames(pair_wide)) {
          pair_wide <- pair_wide[
            stats::complete.cases(pair_wide[, c(col_a, col_b), drop = FALSE]),
            c("pair_id", col_a, col_b),
            drop = FALSE
          ]
          if (nrow(pair_wide) >= 2) {
            pair_long <- rbind(
              data.frame(
                pair_id = pair_wide$pair_id,
                group = factor(rep(group_levels[1], nrow(pair_wide)), levels = group_levels),
                value = as.numeric(pair_wide[[col_a]]),
                stringsAsFactors = FALSE
              ),
              data.frame(
                pair_id = pair_wide$pair_id,
                group = factor(rep(group_levels[2], nrow(pair_wide)), levels = group_levels),
                value = as.numeric(pair_wide[[col_b]]),
                stringsAsFactors = FALSE
              )
            )
            return(list(
              ok = TRUE,
              method = "subject",
              pair_n = nrow(pair_wide),
              long = pair_long,
              diff = as.numeric(pair_wide[[col_a]] - pair_wide[[col_b]]),
              note = ""
            ))
          }
        }
      }
    }

    # Fallback: pair by row order within each group (matches current paired test fallback).
    x_a <- plot_df$value[plot_df$group == group_levels[1]]
    x_b <- plot_df$value[plot_df$group == group_levels[2]]
    n_pairs <- min(length(x_a), length(x_b))
    if (n_pairs >= 2) {
      pair_wide <- data.frame(
        pair_id = paste0("pair_", seq_len(n_pairs)),
        value_a = x_a[seq_len(n_pairs)],
        value_b = x_b[seq_len(n_pairs)],
        stringsAsFactors = FALSE
      )
      pair_long <- rbind(
        data.frame(
          pair_id = pair_wide$pair_id,
          group = factor(rep(group_levels[1], n_pairs), levels = group_levels),
          value = pair_wide$value_a,
          stringsAsFactors = FALSE
        ),
        data.frame(
          pair_id = pair_wide$pair_id,
          group = factor(rep(group_levels[2], n_pairs), levels = group_levels),
          value = pair_wide$value_b,
          stringsAsFactors = FALSE
        )
      )
      return(list(
        ok = TRUE,
        method = "row_order",
        pair_n = n_pairs,
        long = pair_long,
        diff = as.numeric(pair_wide$value_a - pair_wide$value_b),
        note = "Pairs were matched by within-group row order (subject ID unavailable or incomplete)."
      ))
    }

    list(
      ok = FALSE,
      method = NULL,
      pair_n = 0,
      long = NULL,
      diff = numeric(0),
      note = "Paired overlay unavailable: fewer than 2 matched pairs."
    )
  }

  summary_rows <- lapply(group_levels, function(g) {
    vals <- plot_df$value[plot_df$group == g]
    vals <- vals[is.finite(vals)]
    n <- length(vals)
    if (n == 0) return(NULL)
    m <- mean(vals, na.rm = TRUE)
    s <- if (n > 1) sd(vals, na.rm = TRUE) else NA_real_
    med <- median(vals, na.rm = TRUE)
    q1 <- as.numeric(stats::quantile(vals, probs = 0.25, na.rm = TRUE, names = FALSE, type = 7))
    q3 <- as.numeric(stats::quantile(vals, probs = 0.75, na.rm = TRUE, names = FALSE, type = 7))
    se <- if (is.finite(s) && n > 0) s / sqrt(n) else NA_real_
    t_crit <- if (n > 1) stats::qt(ci_prob, df = n - 1) else NA_real_
    ci_half <- if (is.finite(se) && is.finite(t_crit)) se * t_crit else NA_real_
    ci_low <- if (is.finite(ci_half)) m - ci_half else m
    ci_up <- if (is.finite(ci_half)) m + ci_half else m
    list(
      group = as.character(g),
      n = as.numeric(n),
      mean = as.numeric(m),
      sd = as.numeric(s),
      median = as.numeric(med),
      q1 = as.numeric(q1),
      q3 = as.numeric(q3),
      ci_low = as.numeric(ci_low),
      ci_up = as.numeric(ci_up)
    )
  })
  summary_rows <- Filter(Negate(is.null), summary_rows)
  if (length(summary_rows) != 2) {
    return(list(generated = FALSE, path = NULL, error = "Two-group publication plot could not compute group summaries."))
  }

  summary_df <- data.frame(
    group = factor(sapply(summary_rows, function(r) r$group), levels = group_levels),
    n = as.numeric(sapply(summary_rows, function(r) r$n)),
    mean = as.numeric(sapply(summary_rows, function(r) r$mean)),
    sd = as.numeric(sapply(summary_rows, function(r) r$sd)),
    median = as.numeric(sapply(summary_rows, function(r) r$median)),
    q1 = as.numeric(sapply(summary_rows, function(r) r$q1)),
    q3 = as.numeric(sapply(summary_rows, function(r) r$q3)),
    ci_low = as.numeric(sapply(summary_rows, function(r) r$ci_low)),
    ci_up = as.numeric(sapply(summary_rows, function(r) r$ci_up)),
    stringsAsFactors = FALSE
  )

  test_kind <- "unknown"
  test_name <- "Two-group comparison"
  stat_label <- "Statistic"
  stat_value <- NA_real_
  df_value <- NA_real_
  p_fmt <- "N/A"
  effect_line <- ""
  diff_line <- ""
  subtitle_text <- sprintf("%s vs %s", group_levels[1], group_levels[2])
  paired_overlay <- FALSE
  paired_method <- NULL
  paired_n <- NA_integer_
  paired_summary_line <- ""
  paired_note <- ""
  paired_mean_diff <- NA_real_
  paired_long_df <- NULL

  if (!is.null(result_list$ttest)) {
    test_kind <- "ttest"
    tt <- result_list$ttest
    test_name <- safe_text(tt$test_name, "t-test")
    stat_label <- "t"
    stat_value <- suppressWarnings(as.numeric(tt$statistic))
    df_value <- suppressWarnings(as.numeric(tt$df))
    p_fmt <- safe_text(tt$formatted_p, fmt_p_value(suppressWarnings(as.numeric(tt$p_value))))
    d_val <- suppressWarnings(as.numeric(tt$cohens_d))
    if (is.finite(d_val)) {
      effect_line <- sprintf("Cohen's d = %s (%s)", fmt_num(d_val, 3), safe_text(tt$effect_size, "effect size"))
    }
    md <- suppressWarnings(as.numeric(tt$mean_diff))
    cil <- suppressWarnings(as.numeric(tt$ci_lower))
    ciu <- suppressWarnings(as.numeric(tt$ci_upper))
    if (is.finite(md)) {
      diff_line <- sprintf("Mean difference = %s", fmt_num(md, 3))
      if (is.finite(cil) && is.finite(ciu)) {
        diff_line <- paste0(diff_line, sprintf(" [%d%% CI: %s, %s]", ci_percent, fmt_num(cil, 3), fmt_num(ciu, 3)))
      }
    }
    subtitle_text <- sprintf("%s | %s = %s, df = %s, p = %s", test_name, stat_label, fmt_num(stat_value, 3), fmt_num(df_value, 3), p_fmt)
  } else if (!is.null(result_list$mann_whitney)) {
    test_kind <- "mann_whitney"
    mw <- result_list$mann_whitney
    test_name <- safe_text(mw$test_name, "Mann-Whitney U Test")
    stat_label <- "U"
    stat_value <- suppressWarnings(as.numeric(mw$statistic))
    p_fmt <- safe_text(mw$formatted_p, fmt_p_value(suppressWarnings(as.numeric(mw$p_value))))
    rb <- suppressWarnings(as.numeric(mw$rank_biserial))
    if (is.finite(rb)) {
      effect_line <- sprintf("Rank-biserial r = %s (%s)", fmt_num(rb, 3), safe_text(mw$rank_biserial_effect, "effect size"))
    }
    subtitle_text <- sprintf("%s | %s = %s, p = %s", test_name, stat_label, fmt_num(stat_value, 3), p_fmt)
  } else if (!is.null(result_list$wilcoxon)) {
    test_kind <- "wilcoxon"
    wx <- result_list$wilcoxon
    test_name <- safe_text(wx$test_name, "Wilcoxon Signed-Rank Test")
    stat_label <- "V"
    stat_value <- suppressWarnings(as.numeric(wx$statistic))
    p_fmt <- safe_text(wx$formatted_p, fmt_p_value(suppressWarnings(as.numeric(wx$p_value))))
    rb <- suppressWarnings(as.numeric(wx$rank_biserial))
    if (is.finite(rb)) {
      effect_line <- sprintf("Rank-biserial r = %s (%s)", fmt_num(rb, 3), safe_text(wx$rank_biserial_effect, "effect size"))
    }
    subtitle_text <- sprintf("%s | %s = %s, p = %s", test_name, stat_label, fmt_num(stat_value, 3), p_fmt)
  } else {
    return(list(generated = FALSE, path = NULL, error = "Two-group publication plot requires t-test, Mann-Whitney, or Wilcoxon results."))
  }

  is_fallback_test <- grepl("fallback", test_name, ignore.case = TRUE)
  is_true_paired_test <- FALSE
  if (test_kind == "ttest") {
    is_true_paired_test <- grepl("paired", test_name, ignore.case = TRUE) && !is_fallback_test
  } else if (test_kind == "wilcoxon") {
    is_true_paired_test <- grepl("signed-rank", test_name, ignore.case = TRUE) && !is_fallback_test
  }
  if (isTRUE(is_paired) && !is_fallback_test && (test_kind %in% c("ttest", "wilcoxon"))) {
    is_true_paired_test <- TRUE
  }

  if (is_true_paired_test) {
    pair_info <- build_paired_dataset()
    if (isTRUE(pair_info$ok)) {
      paired_overlay <- TRUE
      paired_method <- pair_info$method
      paired_n <- as.integer(pair_info$pair_n)
      paired_long_df <- pair_info$long
      diffs <- as.numeric(pair_info$diff)
      diffs <- diffs[is.finite(diffs)]

      if (length(diffs) > 0) {
        paired_mean <- mean(diffs, na.rm = TRUE)
        paired_median <- median(diffs, na.rm = TRUE)
        paired_mean_diff <- as.numeric(paired_mean)
        ci_txt <- ""
        if (length(diffs) > 1) {
          sd_diff <- stats::sd(diffs, na.rm = TRUE)
          se_diff <- if (is.finite(sd_diff) && length(diffs) > 0) sd_diff / sqrt(length(diffs)) else NA_real_
          t_crit <- stats::qt(ci_prob, df = length(diffs) - 1)
          if (is.finite(se_diff) && is.finite(t_crit)) {
            ci_low <- paired_mean - t_crit * se_diff
            ci_up <- paired_mean + t_crit * se_diff
            ci_txt <- sprintf(" [%d%% CI: %s, %s]", ci_percent, fmt_num(ci_low, 3), fmt_num(ci_up, 3))
          }
        }
        paired_summary_line <- sprintf(
          "Paired difference (%s - %s): n_pairs=%d | mean=%s%s | median=%s",
          group_levels[1],
          group_levels[2],
          as.integer(length(diffs)),
          fmt_num(paired_mean, 3),
          ci_txt,
          fmt_num(paired_median, 3)
        )
      }
      if (!is.null(pair_info$note) && nzchar(pair_info$note)) {
        paired_note <- pair_info$note
      }
    } else if (!is.null(pair_info$note) && nzchar(pair_info$note)) {
      paired_note <- pair_info$note
    }
  }

  plot_labels_cfg <- to_plain_list(resolve_labels_for_plot("two_group_publication_plot"))
  show_box <- resolve_plot_element_flag(plot_labels_cfg, "show_box", TRUE)
  show_raw_points <- resolve_plot_element_flag(plot_labels_cfg, "show_raw_points", TRUE)
  show_mean_ci <- resolve_plot_element_flag(plot_labels_cfg, "show_mean_ci", TRUE)
  show_mean_point <- resolve_plot_element_flag(plot_labels_cfg, "show_mean_point", TRUE)
  show_median <- resolve_plot_element_flag(plot_labels_cfg, "show_median", TRUE)
  show_violin_right <- resolve_plot_element_flag(plot_labels_cfg, "show_violin_right", FALSE)
  show_points_left <- resolve_plot_element_flag(plot_labels_cfg, "show_points_left", TRUE)
  show_violin_replace_box <- resolve_plot_element_flag(plot_labels_cfg, "show_violin_replace_box", FALSE)
  show_annotation_panel <- resolve_plot_element_flag(plot_labels_cfg, "show_annotation_panel", TRUE)
  show_caption <- resolve_plot_element_flag(plot_labels_cfg, "show_caption", TRUE)
  show_effect_line <- resolve_plot_element_flag(plot_labels_cfg, "show_effect_line", TRUE)
  show_difference_line <- resolve_plot_element_flag(plot_labels_cfg, "show_difference_line", TRUE)
  show_paired_overlay <- resolve_plot_element_flag(plot_labels_cfg, "show_paired_overlay", TRUE)
  show_pairing_details <- resolve_plot_element_flag(plot_labels_cfg, "show_pairing_details", TRUE)
  show_stat_guides_mean <- resolve_plot_element_flag(plot_labels_cfg, "show_stat_guides_mean", FALSE)
  show_stat_guides_median <- resolve_plot_element_flag(plot_labels_cfg, "show_stat_guides_median", FALSE)
  show_stat_guides_q1 <- resolve_plot_element_flag(plot_labels_cfg, "show_stat_guides_q1", FALSE)
  show_stat_guides_q3 <- resolve_plot_element_flag(plot_labels_cfg, "show_stat_guides_q3", FALSE)
  show_stat_guides_ci_low <- resolve_plot_element_flag(plot_labels_cfg, "show_stat_guides_ci_low", FALSE)
  show_stat_guides_ci_high <- resolve_plot_element_flag(plot_labels_cfg, "show_stat_guides_ci_high", FALSE)
  show_stat_guides_values <- resolve_plot_element_flag(plot_labels_cfg, "show_stat_guides_values", FALSE)

  show_effect_line <- isTRUE(show_effect_line) && nzchar(effect_line)
  show_difference_line <- isTRUE(show_difference_line) && nzchar(diff_line)
  show_paired_overlay <- isTRUE(show_paired_overlay) && isTRUE(paired_overlay) && !is.null(paired_long_df) && nrow(paired_long_df) > 0
  show_pairing_details <- isTRUE(show_pairing_details) && (nzchar(paired_summary_line) || nzchar(paired_note))
  use_violin_replace <- isTRUE(show_violin_replace_box)
  use_violin_side <- isTRUE(show_violin_right) && !isTRUE(use_violin_replace)

  g1 <- summary_df[1, ]
  g2 <- summary_df[2, ]
  group_1_line <- sprintf(
    "%s: n=%d | mean +- SD=%s +- %s | median [Q1,Q3]=%s [%s,%s]",
    as.character(g1$group),
    as.integer(g1$n),
    fmt_num(g1$mean, 3),
    fmt_num(g1$sd, 3),
    fmt_num(g1$median, 3),
    fmt_num(g1$q1, 3),
    fmt_num(g1$q3, 3)
  )
  group_2_line <- sprintf(
    "%s: n=%d | mean +- SD=%s +- %s | median [Q1,Q3]=%s [%s,%s]",
    as.character(g2$group),
    as.integer(g2$n),
    fmt_num(g2$mean, 3),
    fmt_num(g2$sd, 3),
    fmt_num(g2$median, 3),
    fmt_num(g2$q1, 3),
    fmt_num(g2$q3, 3)
  )
  caption_parts <- c(
    group_1_line,
    group_2_line,
    sprintf("Inference: %s (%s = %s%s, p = %s, alpha = %s).",
      test_name,
      stat_label,
      fmt_num(stat_value, 3),
      if (is.finite(df_value)) paste0(", df = ", fmt_num(df_value, 3)) else "",
      p_fmt,
      fmt_num(alpha_level, 3)
    )
  )
  if (isTRUE(show_difference_line)) caption_parts <- c(caption_parts, diff_line)
  if (isTRUE(show_effect_line)) caption_parts <- c(caption_parts, effect_line)
  if (isTRUE(show_pairing_details) && nzchar(paired_summary_line)) caption_parts <- c(caption_parts, paired_summary_line)
  if (isTRUE(show_pairing_details) && nzchar(paired_note)) caption_parts <- c(caption_parts, paired_note)
  caption_text <- paste(caption_parts, collapse = "  ")

  annotation_lines <- c(
    sprintf("%s = %s%s", stat_label, fmt_num(stat_value, 3), if (is.finite(df_value)) paste0(" | df=", fmt_num(df_value, 3)) else ""),
    sprintf("p = %s", p_fmt)
  )
  if (isTRUE(show_effect_line)) annotation_lines <- c(annotation_lines, effect_line)
  if (isTRUE(show_difference_line)) annotation_lines <- c(annotation_lines, diff_line)
  if (isTRUE(show_pairing_details) && paired_overlay && is.finite(paired_n)) {
    annotation_lines <- c(annotation_lines,
      sprintf(
        "paired n = %d (%s)",
        as.integer(paired_n),
        if (identical(paired_method, "subject")) "subject ID matching" else "row-order matching"
      )
    )
  }
  if (isTRUE(show_pairing_details) && is.finite(paired_mean_diff)) {
    annotation_lines <- c(annotation_lines, sprintf("paired mean diff = %s", fmt_num(paired_mean_diff, 3)))
  }
  if (isTRUE(show_pairing_details) && is_true_paired_test && !paired_overlay && nzchar(paired_note)) {
    annotation_lines <- c(annotation_lines, "paired overlay unavailable")
  }

  group_fill_values <- get_level_color_map(group_var, group_levels, pick_cols(length(group_levels)))
  group_color_intensity <- get_custom_plot_intensity("two_group_group_color_intensity", 1)
  group_fill_values <- apply_intensity_to_color_map(group_fill_values, group_color_intensity)
  point_color_value <- NA_character_
  use_point_color_override <- FALSE
  whisker_color_value <- "#334155"
  outlier_color_value <- "#f59e0b"
  mean_point_color_value <- "#dc2626"
  mean_ci_color_value <- "#dc2626"
  guide_mean_color_value <- "#2563eb"
  guide_median_color_value <- "#0f766e"
  guide_q1_color_value <- "#7c3aed"
  guide_q3_color_value <- "#ea580c"
  guide_ci_low_color_value <- "#0284c7"
  guide_ci_high_color_value <- "#0369a1"
  guide_line_type_value <- "dashed"
  guide_line_width_value <- 0.62
  point_size_value <- get_custom_plot_point_size("two_group_publication_point_size", 2.4)
  point_use_box_mode <- get_custom_plot_flag("two_group_publication_point_use_box", FALSE)
  if (!isTRUE(point_use_box_mode)) {
    point_color_override <- plot_colors_list[["two_group_publication_point_color"]]
    if (!is.null(point_color_override)) {
      point_color_candidate <- trimws(as.character(point_color_override[1]))
      if (is_valid_color_value(point_color_candidate)) {
        point_color_value <- point_color_candidate
        use_point_color_override <- TRUE
      }
    }
  }
  whisker_color_override <- plot_colors_list[["two_group_publication_whisker_color"]]
  if (!is.null(whisker_color_override)) {
    whisker_color_candidate <- trimws(as.character(whisker_color_override[1]))
    if (is_valid_color_value(whisker_color_candidate)) {
      whisker_color_value <- whisker_color_candidate
    }
  }
  outlier_color_override <- plot_colors_list[["two_group_publication_outlier_color"]]
  if (!is.null(outlier_color_override)) {
    outlier_color_candidate <- trimws(as.character(outlier_color_override[1]))
    if (is_valid_color_value(outlier_color_candidate)) {
      outlier_color_value <- outlier_color_candidate
    }
  }
  mean_point_color_override <- plot_colors_list[["two_group_publication_mean_point_color"]]
  if (!is.null(mean_point_color_override)) {
    mean_point_color_candidate <- trimws(as.character(mean_point_color_override[1]))
    if (is_valid_color_value(mean_point_color_candidate)) {
      mean_point_color_value <- mean_point_color_candidate
    }
  }
  mean_ci_color_override <- plot_colors_list[["two_group_publication_mean_ci_color"]]
  if (!is.null(mean_ci_color_override)) {
    mean_ci_color_candidate <- trimws(as.character(mean_ci_color_override[1]))
    if (is_valid_color_value(mean_ci_color_candidate)) {
      mean_ci_color_value <- mean_ci_color_candidate
    }
  }
  guide_mean_color_value <- get_custom_plot_color("two_group_publication_guide_mean_color", guide_mean_color_value)
  guide_median_color_value <- get_custom_plot_color("two_group_publication_guide_median_color", guide_median_color_value)
  guide_q1_color_value <- get_custom_plot_color("two_group_publication_guide_q1_color", guide_q1_color_value)
  guide_q3_color_value <- get_custom_plot_color("two_group_publication_guide_q3_color", guide_q3_color_value)
  guide_ci_low_color_value <- get_custom_plot_color("two_group_publication_guide_ci_low_color", guide_ci_low_color_value)
  guide_ci_high_color_value <- get_custom_plot_color("two_group_publication_guide_ci_high_color", guide_ci_high_color_value)
  guide_line_type_value <- get_custom_plot_line_type("two_group_publication_guide_line_type", guide_line_type_value)
  guide_line_width_value <- get_custom_plot_line_width("two_group_publication_guide_line_width", guide_line_width_value)
  y_vals <- plot_df$value
  y_range <- range(y_vals, na.rm = TRUE)
  y_span <- diff(y_range)
  if (!is.finite(y_span) || y_span <= 0) y_span <- max(abs(y_range), na.rm = TRUE)
  if (!is.finite(y_span) || y_span <= 0) y_span <- 1
  max_ci <- max(summary_df$ci_up, na.rm = TRUE)
  if (!is.finite(max_ci)) max_ci <- max(y_vals, na.rm = TRUE)
  if (!is.finite(max_ci)) max_ci <- 1
  y_annotation <- max_ci + y_span * 0.10
  box_width_value <- 0.56
  violin_width_value <- 0.48
  violin_nudge_value <- 0.22
  point_left_nudge_value <- -0.22
  if (isTRUE(use_violin_replace)) {
    box_width_value <- if (isTRUE(show_points_left)) 0.46 else 0.56
    violin_width_value <- if (isTRUE(show_points_left)) 0.52 else 0.62
    violin_nudge_value <- 0
    if (isTRUE(show_points_left)) point_left_nudge_value <- -0.24
  } else if (isTRUE(use_violin_side) && isTRUE(show_points_left)) {
    box_width_value <- 0.38
    violin_width_value <- 0.40
    violin_nudge_value <- 0.29
    point_left_nudge_value <- -0.29
  } else if (isTRUE(use_violin_side)) {
    box_width_value <- 0.46
    violin_width_value <- 0.44
    violin_nudge_value <- 0.24
  } else if (isTRUE(show_points_left)) {
    box_width_value <- 0.46
    point_left_nudge_value <- -0.24
  }

  plot_error <- NULL
  ok <- tryCatch({
    p <- ggplot2::ggplot(plot_df, ggplot2::aes(x = group, y = value, fill = group))

    if (isTRUE(use_violin_replace) || isTRUE(use_violin_side)) {
      p <- p + ggplot2::geom_violin(
        data = plot_df,
        ggplot2::aes(x = group, y = value, fill = group),
        inherit.aes = FALSE,
        position = ggplot2::position_nudge(x = violin_nudge_value),
        width = violin_width_value,
        alpha = 0.24,
        trim = FALSE,
        color = whisker_color_value,
        linewidth = 0.34,
        show.legend = FALSE
      )
    }

    if (isTRUE(show_box) && !isTRUE(use_violin_replace)) {
      p <- p + ggplot2::geom_boxplot(
        width = box_width_value,
        alpha = 0.78,
        outlier.shape = if (isTRUE(show_raw_points)) NA else 19,
        outlier.alpha = if (show_paired_overlay) 0.0 else 0.25,
        color = whisker_color_value,
        outlier.colour = outlier_color_value
      )
    }

    if (isTRUE(show_paired_overlay)) {
      point_nudge <- if (isTRUE(show_points_left)) point_left_nudge_value else 0
      p <- p +
        ggplot2::geom_line(
          data = paired_long_df,
          ggplot2::aes(x = group, y = value, group = pair_id),
          inherit.aes = FALSE,
          position = ggplot2::position_nudge(x = point_nudge),
          linewidth = 0.55,
          color = "#94a3b8",
          alpha = 0.68
        )
      if (isTRUE(show_raw_points)) {
        if (isTRUE(use_point_color_override)) {
          p <- p +
            ggplot2::geom_point(
              data = paired_long_df,
              ggplot2::aes(x = group, y = value),
              inherit.aes = FALSE,
              position = ggplot2::position_nudge(x = point_nudge),
              alpha = 1.0,
              size = point_size_value,
              stroke = 0,
              color = point_color_value,
              show.legend = FALSE
            )
        } else {
          p <- p +
            ggplot2::geom_point(
              data = paired_long_df,
              ggplot2::aes(x = group, y = value, color = group),
              inherit.aes = FALSE,
              position = ggplot2::position_nudge(x = point_nudge),
              shape = 16,
              alpha = 1.0,
              size = point_size_value,
              show.legend = FALSE
            )
        }
      }
    } else if (isTRUE(show_raw_points)) {
      if (isTRUE(use_point_color_override)) {
        p <- p +
          ggplot2::geom_jitter(
            color = point_color_value,
            position = stable_jitter_position(width = 0.14, height = 0, seed = 202603022L),
            alpha = 1.0,
            size = point_size_value,
            show.legend = FALSE
          )
      } else {
        p <- p +
          ggplot2::geom_jitter(
            ggplot2::aes(color = group),
            position = stable_jitter_position(width = 0.14, height = 0, seed = 202603022L),
            shape = 16,
            alpha = 1.0,
            size = point_size_value,
            show.legend = FALSE
          )
      }
    }

    if (isTRUE(show_mean_ci)) {
      p <- p + ggplot2::geom_errorbar(
        data = summary_df,
        ggplot2::aes(x = group, ymin = ci_low, ymax = ci_up),
        inherit.aes = FALSE,
        width = 0.08,
        linewidth = 0.9,
        color = mean_ci_color_value
      )
    }

    if (isTRUE(show_mean_point)) {
      mean_legend_style <- resolve_plot_legend_item_style(plot_labels_cfg, "element::mean_point")
      if (!is.null(mean_legend_style) && identical(mean_legend_style$mark_type, "line")) {
        p <- p + ggplot2::geom_line(
          data = summary_df,
          ggplot2::aes(x = group, y = mean, group = 1),
          inherit.aes = FALSE,
          color = if (is.na(mean_legend_style$color)) mean_point_color_value else mean_legend_style$color,
          linetype = mean_legend_style$line_type,
          linewidth = mean_legend_style$line_width
        )
      } else {
        p <- p + ggplot2::geom_point(
          data = summary_df,
          ggplot2::aes(x = group, y = mean),
          inherit.aes = FALSE,
          shape = if (is.null(mean_legend_style)) 23 else mean_legend_style$shape,
          fill = if (!is.null(mean_legend_style) && !is.na(mean_legend_style$color)) mean_legend_style$color else mean_point_color_value,
          color = if (is.null(mean_legend_style)) "white" else if (!is.na(mean_legend_style$color)) mean_legend_style$color else mean_point_color_value,
          stroke = 0.3,
          size = 3.1
        )
      }
    }

    if (isTRUE(show_median)) {
      p <- p + ggplot2::geom_point(
        data = summary_df,
        ggplot2::aes(x = group, y = median),
        inherit.aes = FALSE,
        shape = 95,
        size = 10,
        color = "#0f766e"
      )
    }

    p <- add_box_to_axis_guides(
      p,
      summary_df = summary_df,
      group_levels = group_levels,
      y_span = y_span,
      box_width = box_width_value,
      show_mean = show_stat_guides_mean,
      show_median = show_stat_guides_median,
      show_q1 = show_stat_guides_q1,
      show_q3 = show_stat_guides_q3,
      show_ci_low = show_stat_guides_ci_low,
      show_ci_high = show_stat_guides_ci_high,
      show_values = show_stat_guides_values,
      mean_color = guide_mean_color_value,
      median_color = guide_median_color_value,
      q1_color = guide_q1_color_value,
      q3_color = guide_q3_color_value,
      ci_low_color = guide_ci_low_color_value,
      ci_high_color = guide_ci_high_color_value,
      line_type = guide_line_type_value,
      line_width = guide_line_width_value,
      value_digits = 3
    )

    p <- p +
      ggplot2::scale_fill_manual(values = group_fill_values, drop = FALSE) +
      ggplot2::scale_color_manual(values = group_fill_values, drop = FALSE) +
      ggplot2::expand_limits(y = y_annotation + y_span * 0.12) +
      ggplot2::labs(
        title = paste(if (is_true_paired_test) "Paired Two-Group Comparison:" else "Two-Group Comparison:", response_var),
        subtitle = subtitle_text,
        x = group_var,
        y = response_var,
        caption = if (isTRUE(show_caption)) caption_text else NULL
      ) +
      ggplot2::theme_minimal(base_size = 13) +
      ggplot2::theme(
        plot.title = ggplot2::element_text(face = "bold", size = 15),
        plot.subtitle = ggplot2::element_text(size = 11.5, color = "#334155"),
        plot.caption = ggplot2::element_text(size = 9.2, hjust = 0, color = "#475569"),
        axis.title = ggplot2::element_text(face = "bold"),
        panel.grid.minor = ggplot2::element_blank(),
        legend.position = "none"
      )

    if (isTRUE(show_annotation_panel)) {
      p <- p +
        ggplot2::annotate(
          "label",
          x = Inf,
          y = Inf,
          label = paste(annotation_lines, collapse = "\n"),
          hjust = 1.03,
          vjust = 1.03,
          size = 3.32,
          linewidth = 0.18,
          label.padding = grid::unit(0.20, "lines"),
          fill = grDevices::adjustcolor("#ffffff", alpha.f = 0.90),
          color = "#0f172a"
        )
    }

    custom_ggsave(output_path, plot = p, plot_key = "two_group_publication_plot", width = 12.0, height = 8.4, dpi = 320, device = "png")
    TRUE
  }, error = function(e) {
    call_text <- tryCatch(paste(deparse(conditionCall(e)), collapse = " "), error = function(err) "")
    plot_error <<- paste0(e$message, if (nzchar(call_text)) paste0(" [", call_text, "]") else "")
    FALSE
  })

  if (!isTRUE(ok) || !file.exists(output_path)) {
    if (!is.null(plot_error) && nzchar(plot_error)) {
      return(list(generated = FALSE, path = NULL, error = paste0("Failed to generate two-group publication plot image: ", plot_error)))
    }
    return(list(generated = FALSE, path = NULL, error = "Failed to generate two-group publication plot image."))
  }

  list(
    generated = TRUE,
    path = output_path,
    error = NULL,
    test_kind = test_kind,
    paired_overlay = isTRUE(paired_overlay),
    paired_n = if (is.finite(paired_n)) as.integer(paired_n) else NULL,
    pairing_method = paired_method
  )
}

parse_expected_proportions <- function(raw_text, n_categories) {
  default_probs <- rep(1 / n_categories, n_categories)
  if (is.null(raw_text) || trimws(raw_text) == "") {
    return(list(
      probs = default_probs,
      note = "No expected proportions provided; equal proportions were used."
    ))
  }

  tokens <- unlist(strsplit(raw_text, "[,;[:space:]]+"))
  tokens <- tokens[tokens != ""]
  vals <- suppressWarnings(as.numeric(tokens))
  vals <- vals[!is.na(vals)]

  if (length(vals) != n_categories) {
    return(list(
      probs = default_probs,
      note = sprintf("Expected proportions length mismatch (got %d, need %d); equal proportions were used.", length(vals), n_categories)
    ))
  }

  if (any(vals < 0)) {
    return(list(
      probs = default_probs,
      note = "Expected proportions contained negative values; equal proportions were used."
    ))
  }

  vals_sum <- sum(vals)
  if (!is.finite(vals_sum) || vals_sum <= 0) {
    return(list(
      probs = default_probs,
      note = "Expected proportions sum must be > 0; equal proportions were used."
    ))
  }

  # Accept percentages (e.g. 30, 40, 30) or proportions (0.3, 0.4, 0.3)
  if (vals_sum > 1.5) {
    vals <- vals / 100
  }

  vals <- vals / sum(vals)
  list(
    probs = vals,
    note = "Custom expected proportions were used."
  )
}

calc_pairwise_paired_t <- function(df, subject_col, factor_col, value_col, term_label, alpha = 0.05, adjust_method = "holm") {
  out <- list()
  if (is.null(subject_col) || !(subject_col %in% colnames(df))) return(out)
  if (!(factor_col %in% colnames(df)) || !(value_col %in% colnames(df))) return(out)

  tmp <- df[, c(subject_col, factor_col, value_col), drop = FALSE]
  names(tmp) <- c("SubjectID", "Factor", "Value")
  tmp <- tmp[!is.na(tmp$SubjectID) & !is.na(tmp$Factor) & !is.na(tmp$Value), , drop = FALSE]
  if (nrow(tmp) == 0) return(out)

  # In crossed repeated designs (e.g., within x within), a Subject x Factor
  # cell can appear multiple times because of the second within factor.
  # Aggregate to one value per cell before reshaping to wide format.
  dup_key <- paste(tmp$SubjectID, tmp$Factor, sep = "\r")
  if (any(duplicated(dup_key))) {
    tmp <- aggregate(Value ~ SubjectID + Factor, data = tmp, FUN = function(x) mean(x, na.rm = TRUE))
  }

  tmp$SubjectID <- as.factor(tmp$SubjectID)
  tmp$Factor <- as.factor(tmp$Factor)
  levels_factor <- levels(tmp$Factor)
  if (length(levels_factor) < 2) return(out)
  pair_ci_level <- resolve_conf_level_from_alpha(alpha)

  wide <- reshape(tmp, idvar = "SubjectID", timevar = "Factor", direction = "wide")
  value_cols <- grep("^Value[.]", names(wide), value = TRUE)
  if (length(value_cols) < 2) return(out)

  cmp <- list()
  cmp_idx <- 1
  for (i in 1:(length(value_cols) - 1)) {
    for (j in (i + 1):length(value_cols)) {
      col_i <- value_cols[i]
      col_j <- value_cols[j]
      lvl_i <- sub("^Value[.]", "", col_i)
      lvl_j <- sub("^Value[.]", "", col_j)
      x1 <- wide[[col_i]]
      x2 <- wide[[col_j]]
      keep <- complete.cases(x1, x2)
      x1 <- x1[keep]
      x2 <- x2[keep]
      if (length(x1) < 2 || length(x2) < 2) next

      tt <- tryCatch(t.test(x1, x2, paired = TRUE, conf.level = pair_ci_level), error = function(e) NULL)
      if (is.null(tt)) next

      p_raw <- as.numeric(tt$p.value)
      cmp[[cmp_idx]] <- list(
        term = term_label,
        comparison = paste(lvl_i, "-", lvl_j),
        diff = as.numeric(mean(x1 - x2, na.rm = TRUE)),
        lwr = if (!is.null(tt$conf.int)) as.numeric(tt$conf.int[1]) else NA,
        upr = if (!is.null(tt$conf.int)) as.numeric(tt$conf.int[2]) else NA,
        t_stat = as.numeric(tt$statistic),
        df = as.numeric(tt$parameter),
        p_raw = p_raw
      )
      cmp_idx <- cmp_idx + 1
    }
  }

  if (length(cmp) == 0) return(out)
  raw_ps <- sapply(cmp, function(x) x$p_raw)
  adj_ps <- p.adjust(raw_ps, method = adjust_method)
  for (k in seq_along(cmp)) {
    cmp[[k]]$p_adj <- as.numeric(adj_ps[k])
    cmp[[k]]$formatted_p <- fmt_p_value(cmp[[k]]$p_adj)
    cmp[[k]]$is_significant <- !is.na(cmp[[k]]$p_adj) && cmp[[k]]$p_adj < alpha
    cmp[[k]]$method <- paste("paired t-test", toupper(adjust_method))
  }
  if (inferential_significant_only) {
    cmp <- Filter(function(x) isTRUE(x$is_significant), cmp)
  }
  cmp
}

calc_pairwise_independent_tukey <- function(df, factor_col, value_col, term_label, alpha = 0.05, adjust_method = "holm") {
  out <- list()
  if (!(factor_col %in% colnames(df)) || !(value_col %in% colnames(df))) return(out)

  tmp <- df[, c(factor_col, value_col), drop = FALSE]
  names(tmp) <- c("Factor", "Value")
  tmp <- tmp[!is.na(tmp$Factor) & !is.na(tmp$Value), , drop = FALSE]
  if (nrow(tmp) == 0) return(out)
  tmp$Factor <- as.factor(tmp$Factor)
  lvls <- levels(tmp$Factor)
  if (length(lvls) < 2) return(out)
  conf_level <- resolve_conf_level_from_alpha(alpha)

  if (length(lvls) >= 3) {
    aov_mod <- tryCatch(aov(Value ~ Factor, data = tmp), error = function(e) NULL)
    tk <- if (!is.null(aov_mod)) {
      tryCatch(TukeyHSD(aov_mod, which = "Factor", conf.level = conf_level), error = function(e) NULL)
    } else NULL
    if (!is.null(tk) && !is.null(tk$Factor)) {
      tk_df <- as.data.frame(tk$Factor)
      tk_df$comparison <- rownames(tk_df)
      for (i in 1:nrow(tk_df)) {
        p_adj_val <- as.numeric(tk_df$`p adj`[i])
        out[[length(out) + 1]] <- list(
          term = term_label,
          comparison = as.character(tk_df$comparison[i]),
          diff = as.numeric(tk_df$diff[i]),
          lwr = as.numeric(tk_df$lwr[i]),
          upr = as.numeric(tk_df$upr[i]),
          p_adj = p_adj_val,
          formatted_p = fmt_p_value(p_adj_val),
          is_significant = !is.na(p_adj_val) && p_adj_val < alpha,
          method = "Tukey HSD"
        )
      }
      if (inferential_significant_only) {
        out <- Filter(function(x) isTRUE(x$is_significant), out)
      }
      return(out)
    }
  }

  cmp <- list()
  cmp_idx <- 1
  for (i in 1:(length(lvls) - 1)) {
    for (j in (i + 1):length(lvls)) {
      g1 <- lvls[i]
      g2 <- lvls[j]
      x1 <- tmp$Value[tmp$Factor == g1]
      x2 <- tmp$Value[tmp$Factor == g2]
      if (length(x1) < 2 || length(x2) < 2) next
      tt <- tryCatch(t.test(x1, x2, paired = FALSE, conf.level = conf_level), error = function(e) NULL)
      if (is.null(tt)) next
      cmp[[cmp_idx]] <- list(
        term = term_label,
        comparison = paste(g1, "-", g2),
        diff = as.numeric(mean(x1, na.rm = TRUE) - mean(x2, na.rm = TRUE)),
        lwr = if (!is.null(tt$conf.int)) as.numeric(tt$conf.int[1]) else NA,
        upr = if (!is.null(tt$conf.int)) as.numeric(tt$conf.int[2]) else NA,
        t_stat = as.numeric(tt$statistic),
        df = as.numeric(tt$parameter),
        p_raw = as.numeric(tt$p.value)
      )
      cmp_idx <- cmp_idx + 1
    }
  }
  if (length(cmp) == 0) return(out)
  raw_ps <- sapply(cmp, function(x) x$p_raw)
  adj_ps <- if (length(cmp) == 1) raw_ps else p.adjust(raw_ps, method = adjust_method)
  for (k in seq_along(cmp)) {
    cmp[[k]]$p_adj <- as.numeric(adj_ps[k])
    cmp[[k]]$formatted_p <- fmt_p_value(cmp[[k]]$p_adj)
    cmp[[k]]$is_significant <- !is.na(cmp[[k]]$p_adj) && cmp[[k]]$p_adj < alpha
    cmp[[k]]$method <- if (length(cmp) == 1) "independent t-test" else paste("independent t-test", toupper(adjust_method))
  }
  if (inferential_significant_only) {
    cmp <- Filter(function(x) isTRUE(x$is_significant), cmp)
  }
  cmp
}

calc_pairwise_independent_t <- function(df, factor_col, value_col, term_label, alpha = 0.05, adjust_method = "holm") {
  out <- list()
  if (!(factor_col %in% colnames(df)) || !(value_col %in% colnames(df))) return(out)

  tmp <- df[, c(factor_col, value_col), drop = FALSE]
  names(tmp) <- c("Factor", "Value")
  tmp <- tmp[!is.na(tmp$Factor) & !is.na(tmp$Value), , drop = FALSE]
  if (nrow(tmp) == 0) return(out)
  tmp$Factor <- as.factor(tmp$Factor)
  lvls <- levels(tmp$Factor)
  if (length(lvls) < 2) return(out)
  pair_ci_level <- resolve_conf_level_from_alpha(alpha)

  cmp <- list()
  cmp_idx <- 1
  for (i in 1:(length(lvls) - 1)) {
    for (j in (i + 1):length(lvls)) {
      g1 <- lvls[i]
      g2 <- lvls[j]
      x1 <- tmp$Value[tmp$Factor == g1]
      x2 <- tmp$Value[tmp$Factor == g2]
      if (length(x1) < 2 || length(x2) < 2) next
      tt <- tryCatch(t.test(x1, x2, paired = FALSE, conf.level = pair_ci_level), error = function(e) NULL)
      if (is.null(tt)) next
      cmp[[cmp_idx]] <- list(
        term = term_label,
        comparison = paste(g1, "-", g2),
        diff = as.numeric(mean(x1, na.rm = TRUE) - mean(x2, na.rm = TRUE)),
        lwr = if (!is.null(tt$conf.int)) as.numeric(tt$conf.int[1]) else NA,
        upr = if (!is.null(tt$conf.int)) as.numeric(tt$conf.int[2]) else NA,
        t_stat = as.numeric(tt$statistic),
        df = as.numeric(tt$parameter),
        p_raw = as.numeric(tt$p.value)
      )
      cmp_idx <- cmp_idx + 1
    }
  }
  if (length(cmp) == 0) return(out)
  raw_ps <- sapply(cmp, function(x) x$p_raw)
  adj_ps <- if (length(cmp) == 1) raw_ps else p.adjust(raw_ps, method = adjust_method)
  for (k in seq_along(cmp)) {
    cmp[[k]]$p_adj <- as.numeric(adj_ps[k])
    cmp[[k]]$formatted_p <- fmt_p_value(cmp[[k]]$p_adj)
    cmp[[k]]$is_significant <- !is.na(cmp[[k]]$p_adj) && cmp[[k]]$p_adj < alpha
    cmp[[k]]$method <- if (length(cmp) == 1) "independent t-test" else paste("independent t-test", toupper(adjust_method))
  }
  if (inferential_significant_only) {
    cmp <- Filter(function(x) isTRUE(x$is_significant), cmp)
  }
  cmp
}

calc_pairwise_dunn <- function(values, groups, term_label, alpha = 0.05, adjust_method = "bonferroni") {
  out <- list()
  if (is.null(values) || is.null(groups)) return(out)
  if (!isTRUE(ensure_optional_pkg("dunn.test", "Dunn post-hoc comparisons"))) return(out)
  g <- as.factor(groups)
  keep <- !is.na(values) & !is.na(g)
  x <- values[keep]
  g <- g[keep]
  if (length(unique(g)) < 2) return(out)
  d_res <- tryCatch({
    res <- NULL
    suppressWarnings(suppressMessages(capture.output({
      res <- dunn.test::dunn.test(x, g, method = adjust_method, list = TRUE, table = FALSE)
    })))
    res
  }, error = function(e) NULL)
  if (is.null(d_res) || length(d_res$comparisons) == 0) return(out)
  for (i in seq_along(d_res$comparisons)) {
    p_adj <- as.numeric(d_res$P.adjusted[i])
    out[[i]] <- list(
      term = term_label,
      comparison = as.character(d_res$comparisons[i]),
      statistic = as.numeric(d_res$Z[i]),
      z_value = as.numeric(d_res$Z[i]),
      p_adj = p_adj,
      formatted_p = fmt_p_value(p_adj),
      is_significant = !is.na(p_adj) && p_adj < alpha,
      method = paste("Dunn", toupper(adjust_method))
    )
  }
  if (inferential_significant_only) {
    out <- Filter(function(x) isTRUE(x$is_significant), out)
  }
  out
}

compute_sphericity_profile <- function(df, subject_col, within_col, value_col, alpha = 0.05) {
  if (is.null(subject_col) || !(subject_col %in% colnames(df))) {
    return(list(applicable = FALSE, message = "Sphericity check skipped: Subject ID is missing."))
  }
  if (!(within_col %in% colnames(df)) || !(value_col %in% colnames(df))) {
    return(list(applicable = FALSE, message = "Sphericity check skipped: required columns are missing."))
  }

  rm_data <- df[, c(subject_col, within_col, value_col), drop = FALSE]
  names(rm_data) <- c("SubjectID", "Condition", "Value")
  rm_data <- rm_data[!is.na(rm_data$SubjectID) & !is.na(rm_data$Condition) & !is.na(rm_data$Value), , drop = FALSE]
  if (nrow(rm_data) == 0) {
    return(list(applicable = FALSE, message = "Sphericity check skipped: no complete rows."))
  }

  rm_data$SubjectID <- as.factor(rm_data$SubjectID)
  rm_data$Condition <- as.factor(rm_data$Condition)
  lvl_count <- length(levels(rm_data$Condition))
  if (lvl_count <= 2) {
    return(list(
      applicable = FALSE,
      levels = lvl_count,
      message = sprintf("Sphericity is not required for %d level(s).", lvl_count)
    ))
  }

  wide <- reshape(rm_data, idvar = "SubjectID", timevar = "Condition", direction = "wide")
  value_cols <- grep("^Value[.]", names(wide), value = TRUE)
  if (length(value_cols) <= 2) {
    return(list(applicable = FALSE, message = "Sphericity check skipped: not enough repeated levels after reshaping."))
  }
  wide <- wide[complete.cases(wide[, value_cols, drop = FALSE]), c("SubjectID", value_cols), drop = FALSE]
  if (nrow(wide) < 3) {
    return(list(applicable = FALSE, message = "Sphericity check skipped: fewer than 3 complete subjects."))
  }

  y <- as.matrix(wide[, value_cols, drop = FALSE])
  fit <- tryCatch(lm(y ~ 1), error = function(e) NULL)
  if (is.null(fit)) {
    return(list(applicable = FALSE, message = "Sphericity check skipped: failed to fit repeated model."))
  }
  cond_labels <- sub("^Value[.]", "", value_cols)
  idata <- data.frame(Condition = factor(cond_labels, levels = cond_labels))

  rm_tbl <- tryCatch(anova(fit, M = ~Condition, X = ~1, idata = idata, test = "Spherical"), error = function(e) NULL)
  mau <- tryCatch(mauchly.test(fit, M = ~Condition, X = ~1, idata = idata), error = function(e) NULL)
  if (is.null(rm_tbl)) {
    return(list(applicable = FALSE, message = "Sphericity check skipped: ANOVA table could not be computed."))
  }

  row <- rm_tbl[1, , drop = FALSE]
  p_unc <- as.numeric(row[["Pr(>F)"]][1])
  gg_p <- if ("G-G Pr" %in% names(row)) as.numeric(row[["G-G Pr"]][1]) else NA
  hf_p <- if ("H-F Pr" %in% names(row)) as.numeric(row[["H-F Pr"]][1]) else NA

  heading <- attr(rm_tbl, "heading")
  gg_eps <- NA
  hf_eps <- NA
  if (!is.null(heading)) {
    gg_line <- heading[grep("Greenhouse-Geisser epsilon", heading)]
    hf_line <- heading[grep("Huynh-Feldt epsilon", heading)]
    if (length(gg_line) > 0) gg_eps <- suppressWarnings(as.numeric(sub(".*epsilon:\\s*", "", gg_line[1])))
    if (length(hf_line) > 0) hf_eps <- suppressWarnings(as.numeric(sub(".*epsilon:\\s*", "", hf_line[1])))
  }

  mauchly_w <- if (!is.null(mau)) as.numeric(mau$statistic[["W"]]) else NA
  mauchly_p <- if (!is.null(mau)) as.numeric(mau$p.value) else NA
  violated <- !is.na(mauchly_p) && mauchly_p < alpha

  correction_used <- "none"
  p_final <- p_unc
  if (violated) {
    use_hf <- !is.na(hf_p) && !is.na(hf_eps) && hf_eps > 0.75
    use_gg <- !is.na(gg_p)
    if (use_hf) {
      correction_used <- "HF"
      p_final <- hf_p
    } else if (use_gg) {
      correction_used <- "GG"
      p_final <- gg_p
    }
  }

  list(
    applicable = TRUE,
    levels = lvl_count,
    mauchly_w = mauchly_w,
    mauchly_p = mauchly_p,
    mauchly_formatted_p = fmt_p_value(mauchly_p),
    sphericity_violated = violated,
    correction_used = correction_used,
    p_uncorrected = p_unc,
    p_gg = gg_p,
    p_hf = hf_p,
    p_final = p_final,
    formatted_p_final = fmt_p_value(p_final),
    gg_epsilon = gg_eps,
    hf_epsilon = hf_eps,
    message = if (violated && correction_used != "none") {
      sprintf("Mauchly p = %s; %s correction applied (corrected p = %s).", fmt_p_value(mauchly_p), correction_used, fmt_p_value(p_final))
    } else if (violated) {
      sprintf("Mauchly p = %s; sphericity violated but no corrected p was available.", fmt_p_value(mauchly_p))
    } else {
      sprintf("Mauchly p = %s; sphericity assumption is not violated.", fmt_p_value(mauchly_p))
    }
  )
}

profile_msg("Top level ~line 1000")
compute_factorial_sphericity_checks <- function(df, factorial_design, subject_col, factor_a, factor_b, value_col, alpha = 0.05) {
  profile_msg("Parsed to line ~1000")
  checks <- list()
  if (is.null(df) || nrow(df) == 0) return(checks)
  if (is.null(subject_col) || !(subject_col %in% colnames(df))) return(checks)
  if (is.null(factor_b) || !(factor_b %in% colnames(df))) return(checks)
  if (!(value_col %in% colnames(df))) return(checks)

  if (factorial_design == "mixed") {
    # Mixed design: sphericity is relevant for the within factor only.
    checks[[factor_b]] <- compute_sphericity_profile(df, subject_col, factor_b, value_col, alpha)
    return(checks)
  }

  if (factorial_design == "within") {
    # Within x within: evaluate each within main effect and their interaction.
    if (is.null(factor_a) || !(factor_a %in% colnames(df))) return(checks)

    data_a <- aggregate(as.formula(paste(value_col, "~", subject_col, "+", factor_a)), data = df, FUN = mean)
    data_b <- aggregate(as.formula(paste(value_col, "~", subject_col, "+", factor_b)), data = df, FUN = mean)
    data_ab <- df[, c(subject_col, factor_a, factor_b, value_col), drop = FALSE]
    data_ab$..AB <- interaction(data_ab[[factor_a]], data_ab[[factor_b]], drop = TRUE, sep = ":")
    data_ab <- data_ab[, c(subject_col, "..AB", value_col), drop = FALSE]

    checks[[factor_a]] <- compute_sphericity_profile(data_a, subject_col, factor_a, value_col, alpha)
    checks[[factor_b]] <- compute_sphericity_profile(data_b, subject_col, factor_b, value_col, alpha)
    checks[[paste(factor_a, factor_b, sep = ":")]] <- compute_sphericity_profile(data_ab, subject_col, "..AB", value_col, alpha)
  }

  checks
}

create_sphericity_overview_plot <- function(sphericity_checks, base_output_image, alpha = 0.05) {
  if (is.null(sphericity_checks) || length(sphericity_checks) == 0) {
    return(list(generated = FALSE, path = NULL, error = "No sphericity checks available."))
  }

  effects <- names(sphericity_checks)
  if (is.null(effects) || length(effects) == 0) {
    return(list(generated = FALSE, path = NULL, error = "No named sphericity effects available."))
  }

  mauchly_vals <- rep(NA_real_, length(effects))
  final_vals <- rep(NA_real_, length(effects))
  for (i in seq_along(effects)) {
    sph <- sphericity_checks[[effects[i]]]
    if (is.null(sph) || !isTRUE(sph$applicable)) next
    mauchly_vals[i] <- suppressWarnings(as.numeric(sph$mauchly_p))
    final_vals[i] <- suppressWarnings(as.numeric(sph$p_final))
  }

  has_any <- any(is.finite(mauchly_vals)) || any(is.finite(final_vals))
  if (!has_any) {
    return(list(generated = FALSE, path = NULL, error = "No finite p-values available for sphericity plot."))
  }

  finite_pos <- c(
    as.numeric(mauchly_vals)[is.finite(as.numeric(mauchly_vals)) & as.numeric(mauchly_vals) > 0],
    as.numeric(final_vals)[is.finite(as.numeric(final_vals)) & as.numeric(final_vals) > 0],
    alpha
  )
  min_pos <- if (length(finite_pos) > 0) min(finite_pos, na.rm = TRUE) else 1e-6
  if (!is.finite(min_pos) || min_pos <= 0) min_pos <- 1e-6
  floor_pos <- min(1e-6, min_pos)

  mauchly_plot <- ifelse(
    is.finite(mauchly_vals),
    pmax(as.numeric(mauchly_vals), floor_pos),
    NA_real_
  )
  final_plot <- ifelse(
    is.finite(final_vals),
    pmax(as.numeric(final_vals), floor_pos),
    NA_real_
  )

  sphericity_plot_path <- gsub("\\.png$", "_sphericity.png", base_output_image)
  label_cfg <- resolve_base_label_config(
    "sphericity_plot",
    default_title = "Mauchly and Final Corrected p-values by Effect",
    default_x = "",
    default_y = "p-value (log scale)"
  )
  ok <- tryCatch({
    ngr_open_png_with_svg(sphericity_plot_path, width = 1100, height = 700)
    old_par <- par(no.readonly = TRUE)
    on.exit({
      par(old_par)
      ngr_close_png_with_svg()
    }, add = TRUE)
    par(mar = c(8, 5, 4, 2) + 0.1)

    x <- seq_along(effects)
    y_base <- if (any(is.finite(mauchly_plot))) mauchly_plot else final_plot
    plot(
      x, y_base,
      type = "n",
      xaxt = "n",
      log = "y",
      xlab = "",
      ylab = "",
      main = ""
    )
    axis(1, at = x, labels = effects, las = 2, cex.axis = 0.9)
    abline(h = alpha, col = "#d97706", lty = 2, lwd = 2)

    if (any(is.finite(mauchly_plot))) {
      lines(x, mauchly_plot, type = "b", pch = 19, col = "#7c3aed", lwd = 2)
    }
    if (any(is.finite(final_plot))) {
      lines(x, final_plot, type = "b", pch = 17, col = "#0f766e", lwd = 2)
    }

    legend(
      "topright",
      legend = c("Mauchly p", "Final corrected p", paste0("alpha = ", alpha)),
      col = c("#7c3aed", "#0f766e", "#d97706"),
      pch = c(19, 17, NA),
      lty = c(1, 1, 2),
      lwd = c(2, 2, 2),
      bty = "n"
    )
    render_base_label_config(label_cfg, title_line = 1.3, x_line = 3.8, y_line = 3.2, caption_line = 5.3)
    TRUE
  }, error = function(e) {
    FALSE
  })

  if (!isTRUE(ok) || !file.exists(sphericity_plot_path)) {
    return(list(generated = FALSE, path = NULL, error = "Failed to generate sphericity plot image."))
  }

  list(generated = TRUE, path = sphericity_plot_path, error = NULL)
}

create_residual_qq_plot <- function(residual_values, base_output_image, title_text = "Q-Q Plot of ANOVA Residuals") {
  vals <- suppressWarnings(as.numeric(residual_values))
  vals <- vals[is.finite(vals)]
  if (length(vals) < 3) {
    return(list(generated = FALSE, path = NULL, error = "Not enough residuals to draw a Q-Q plot (need at least 3)."))
  }

  qq_path <- gsub("\\.png$", "_residual_qq.png", base_output_image)
  label_cfg <- resolve_base_label_config(
    "residual_qq_plot",
    default_title = title_text,
    default_x = "Theoretical Quantiles",
    default_y = "Sample Quantiles"
  )
  ok <- tryCatch({
    ngr_open_png_with_svg(qq_path, width = 900, height = 700)
    old_par <- par(no.readonly = TRUE)
    on.exit({
      par(old_par)
      ngr_close_png_with_svg()
    }, add = TRUE)
    par(mar = c(5, 5, 4, 2) + 0.1)
    qqnorm(
      vals,
      pch = 19,
      col = "#2563eb",
      main = "",
      xlab = "",
      ylab = ""
    )
    qqline(vals, col = "#dc2626", lty = 2, lwd = 2)
    mtext(sprintf("n = %d residuals", length(vals)), side = 3, adj = 1, cex = 0.9, col = "#475569")
    render_base_label_config(label_cfg, title_line = 1.2, x_line = 2.8, y_line = 3.1, caption_line = 4.5)
    TRUE
  }, error = function(e) {
    FALSE
  })

  if (!isTRUE(ok) || !file.exists(qq_path)) {
    return(list(generated = FALSE, path = NULL, error = "Failed to generate residual Q-Q plot image."))
  }

  list(generated = TRUE, path = qq_path, error = NULL)
}

create_group_qq_plot <- function(group_values, base_output_image, title_text = "Shapiro-Wilk Q-Q Plots by Group") {
  if (is.null(group_values) || length(group_values) == 0) {
    return(list(generated = FALSE, path = NULL, error = "No groups available to generate Shapiro Q-Q plots."))
  }

  valid_groups <- list()
  for (grp_name in names(group_values)) {
    vals <- suppressWarnings(as.numeric(group_values[[grp_name]]))
    vals <- vals[is.finite(vals)]
    if (length(vals) >= 3) {
      valid_groups[[grp_name]] <- vals
    }
  }

  if (length(valid_groups) == 0) {
    return(list(generated = FALSE, path = NULL, error = "Not enough observations (n >= 3) in any group to draw Shapiro Q-Q plots."))
  }

  qq_path <- gsub("\\.png$", "_shapiro_group_qq.png", base_output_image)
  label_cfg <- resolve_base_label_config(
    "shapiro_group_qq_plot",
    default_title = title_text,
    default_x = "Theoretical Quantiles",
    default_y = "Sample Quantiles"
  )
  omitted_count <- length(group_values) - length(valid_groups)
  ok <- tryCatch({
    ngr_open_png_with_svg(qq_path, width = 1200, height = 850)
    old_par <- par(no.readonly = TRUE)
    on.exit({
      par(old_par)
      ngr_close_png_with_svg()
    }, add = TRUE)

    plot_count <- length(valid_groups)
    n_cols <- ceiling(sqrt(plot_count))
    n_rows <- ceiling(plot_count / n_cols)
    par(
      mfrow = c(n_rows, n_cols),
      mar = c(4.2, 4.2, 3.2, 1.2),
      oma = c(0, 0, if (omitted_count > 0) 4.2 else 3.4, 0)
    )

    for (grp_name in names(valid_groups)) {
      vals <- valid_groups[[grp_name]]
      qqnorm(
        vals,
        pch = 19,
        col = "#2563eb",
        main = sprintf("%s (n=%d)", grp_name, length(vals)),
        xlab = label_cfg$x,
        ylab = label_cfg$y,
        cex.lab = max(label_cfg$x_cex, label_cfg$y_cex)
      )
      qqline(vals, col = "#dc2626", lty = 2, lwd = 2)
    }

    mtext(label_cfg$title, side = 3, outer = TRUE, line = 1.2, cex = label_cfg$title_cex, font = 2, adj = label_cfg$title_adj)
    if (omitted_count > 0) {
      mtext(
        sprintf("%d group(s) omitted (n < 3).", omitted_count),
        side = 3,
        outer = TRUE,
        line = -0.2,
        cex = 0.8,
        col = "#64748b"
      )
    }
    if (nzchar(label_cfg$caption)) {
      mtext(label_cfg$caption, side = 1, outer = TRUE, line = 0.5, cex = 0.85, col = "#475569", adj = 1)
    }
    TRUE
  }, error = function(e) {
    FALSE
  })

  if (!isTRUE(ok) || !file.exists(qq_path)) {
    return(list(generated = FALSE, path = NULL, error = "Failed to generate Shapiro Q-Q plot image."))
  }

  list(generated = TRUE, path = qq_path, error = NULL)
}

create_residual_fitted_plot <- function(fitted_values, residual_values, base_output_image, title_text = "Residuals vs Fitted (ANOVA)") {
  fit_vals <- suppressWarnings(as.numeric(fitted_values))
  res_vals <- suppressWarnings(as.numeric(residual_values))
  keep <- is.finite(fit_vals) & is.finite(res_vals)
  fit_vals <- fit_vals[keep]
  res_vals <- res_vals[keep]

  if (length(res_vals) < 3 || length(fit_vals) < 3) {
    return(list(generated = FALSE, path = NULL, error = "Not enough finite fitted/residual values to draw residual diagnostics (need at least 3)."))
  }

  diag_path <- gsub("\\.png$", "_anova_residuals.png", base_output_image)
  label_cfg <- resolve_base_label_config(
    "anova_residual_plot",
    default_title = title_text,
    default_x = "Fitted Values",
    default_y = "Residuals"
  )
  ok <- tryCatch({
    ngr_open_png_with_svg(diag_path, width = 950, height = 700)
    old_par <- par(no.readonly = TRUE)
    on.exit({
      par(old_par)
      ngr_close_png_with_svg()
    }, add = TRUE)
    par(mar = c(5, 5, 4, 2) + 0.1)
    plot(
      fit_vals,
      res_vals,
      pch = 19,
      col = "#2563eb",
      xlab = "",
      ylab = "",
      main = ""
    )
    abline(h = 0, col = "#dc2626", lty = 2, lwd = 2)
    lines(lowess(fit_vals, res_vals), col = "#0f766e", lwd = 2)
    mtext(sprintf("n = %d observations", length(res_vals)), side = 3, adj = 1, cex = 0.9, col = "#475569")
    render_base_label_config(label_cfg, title_line = 1.2, x_line = 2.8, y_line = 3.1, caption_line = 4.5)
    TRUE
  }, error = function(e) {
    FALSE
  })

  if (!isTRUE(ok) || !file.exists(diag_path)) {
    return(list(generated = FALSE, path = NULL, error = "Failed to generate residual-vs-fitted diagnostic image."))
  }

  list(generated = TRUE, path = diag_path, error = NULL)
}

create_regression_publication_plot <- function(model, coefficients_df, response_var, predictors, base_output_image, alpha_level = 0.05, options = list()) {
  if (!requireNamespace("ggplot2", quietly = TRUE)) {
    return(list(generated = FALSE, path = NULL, error = "Regression publication plot requires ggplot2."))
  }
  if (is.null(model) || is.null(coefficients_df) || !is.data.frame(coefficients_df)) {
    return(list(generated = FALSE, path = NULL, error = "Regression publication plot requires a fitted model and coefficient table."))
  }

  plot_df <- coefficients_df
  required_cols <- c("Estimate", "StdError", "Term", "pValue")
  if (!all(required_cols %in% colnames(plot_df))) {
    return(list(generated = FALSE, path = NULL, error = "Regression publication plot could not find estimate, standard error, term, and p-value columns."))
  }

  coefficient_type_col <- if ("CoefficientType" %in% colnames(plot_df)) {
    "CoefficientType"
  } else if ("coefficient_type" %in% colnames(plot_df)) {
    "coefficient_type"
  } else {
    NULL
  }
  include_threshold_terms <- isTRUE(options$include_threshold_terms)
  if (!is.null(coefficient_type_col) && !include_threshold_terms) {
    plot_df <- plot_df[tolower(as.character(plot_df[[coefficient_type_col]])) != "threshold", , drop = FALSE]
  }

  plot_df <- plot_df[plot_df$Term != "(Intercept)", , drop = FALSE]
  plot_df <- plot_df[is.finite(plot_df$Estimate) & is.finite(plot_df$StdError), , drop = FALSE]
  if (nrow(plot_df) == 0) {
    return(list(generated = FALSE, path = NULL, error = "Regression publication plot needs at least one non-intercept coefficient."))
  }

  df_resid <- suppressWarnings(as.numeric(model$df.residual))
  ci_alpha <- suppressWarnings(as.numeric(alpha_level))
  if (!is.finite(ci_alpha) || ci_alpha <= 0 || ci_alpha >= 1) ci_alpha <- 0.05
  ci_percent <- as.integer(round((1 - ci_alpha) * 100))
  crit_value <- if (is.finite(df_resid) && df_resid > 0) qt(1 - (ci_alpha / 2), df = df_resid) else qnorm(1 - (ci_alpha / 2))

  wrap_term_label <- function(value, width = 24) {
    paste(strwrap(as.character(value), width = width), collapse = "\n")
  }

  plot_df$ci_low <- plot_df$Estimate - (crit_value * plot_df$StdError)
  plot_df$ci_high <- plot_df$Estimate + (crit_value * plot_df$StdError)
  plot_df$significance_band <- ifelse(is.finite(plot_df$pValue) & plot_df$pValue < ci_alpha, "Significant", "Not significant")
  plot_df$term_label <- vapply(plot_df$Term, wrap_term_label, character(1))
  plot_df <- plot_df[order(plot_df$Estimate, decreasing = FALSE), , drop = FALSE]
  plot_df$term_label <- factor(plot_df$term_label, levels = plot_df$term_label)

  regression_title <- if (!is.null(options$title) && nzchar(as.character(options$title))) {
    as.character(options$title)
  } else if (length(predictors) > 1) {
    "Multiple Linear Regression Coefficients"
  } else {
    "Simple Linear Regression Coefficients"
  }
  regression_subtitle <- if (!is.null(options$subtitle) && nzchar(as.character(options$subtitle))) {
    as.character(options$subtitle)
  } else {
    paste0("Outcome: ", response_var)
  }
  x_axis_label <- if (!is.null(options$x_label) && nzchar(as.character(options$x_label))) {
    as.character(options$x_label)
  } else {
    sprintf("Coefficient estimate (%d%% CI)", ci_percent)
  }
  caption_text <- if (!is.null(options$caption) && nzchar(as.character(options$caption))) {
    as.character(options$caption)
  } else {
    sprintf("Unstandardized coefficients with %d%% confidence intervals; intercept omitted.", ci_percent)
  }

  output_path <- gsub("\\.png$", "_regression_publication.png", base_output_image)
  if (identical(output_path, base_output_image)) {
    output_path <- paste0(base_output_image, "_regression_publication.png")
  }

  plot_error <- NULL
  ok <- tryCatch({
    p <- ggplot2::ggplot(
      plot_df,
      ggplot2::aes(x = Estimate, y = term_label, color = significance_band)
    ) +
      ggplot2::geom_vline(xintercept = 0, linetype = "dashed", linewidth = 0.7, color = "#94a3b8") +
      ggplot2::geom_segment(
        ggplot2::aes(x = ci_low, xend = ci_high, y = term_label, yend = term_label),
        linewidth = 0.9,
        lineend = "round"
      ) +
      ggplot2::geom_point(size = 3.2) +
      ggplot2::scale_color_manual(
        values = c("Significant" = "#0f766e", "Not significant" = "#64748b"),
        drop = FALSE
      ) +
      ggplot2::labs(
        title = regression_title,
        subtitle = regression_subtitle,
        x = x_axis_label,
        y = "",
        color = "Result",
        caption = caption_text
      ) +
      ggplot2::theme_bw() +
      ggplot2::theme(
        panel.grid.major.y = ggplot2::element_blank(),
        panel.grid.minor = ggplot2::element_blank(),
        legend.position = "top",
        plot.title = ggplot2::element_text(face = "bold", size = 14),
        plot.subtitle = ggplot2::element_text(size = 10),
        axis.title.x = ggplot2::element_text(face = "bold"),
        axis.text.y = ggplot2::element_text(face = "bold")
      )

    custom_ggsave(
      output_path,
      plot = p,
      plot_key = "regression_publication_plot",
      width = 10.2,
      height = max(4.8, 2.8 + (0.62 * nrow(plot_df))),
      dpi = 320,
      device = "png"
    )
    TRUE
  }, error = function(e) {
    call_text <- tryCatch(paste(deparse(conditionCall(e)), collapse = " "), error = function(err) "")
    plot_error <<- paste0(e$message, if (nzchar(call_text)) paste0(" [", call_text, "]") else "")
    FALSE
  })

  if (!isTRUE(ok) || !file.exists(output_path)) {
    if (!is.null(plot_error) && nzchar(plot_error)) {
      return(list(generated = FALSE, path = NULL, error = paste0("Failed to generate regression publication plot image: ", plot_error)))
    }
    return(list(generated = FALSE, path = NULL, error = "Failed to generate regression publication plot image."))
  }

  list(generated = TRUE, path = output_path, error = NULL)
}

create_simple_linear_scatter_plot <- function(model, response_var, predictor_var, base_output_image, alpha_level = 0.05) {
  if (!requireNamespace("ggplot2", quietly = TRUE)) {
    return(list(generated = FALSE, path = NULL, error = "Simple linear scatterplot requires ggplot2."))
  }
  if (is.null(model) || !inherits(model, "lm")) {
    return(list(generated = FALSE, path = NULL, error = "Simple linear scatterplot requires a fitted linear model."))
  }

  model_frame <- tryCatch(stats::model.frame(model), error = function(e) NULL)
  if (is.null(model_frame) || ncol(model_frame) < 2) {
    return(list(generated = FALSE, path = NULL, error = "Simple linear scatterplot could not recover the model frame."))
  }

  response_vals <- suppressWarnings(as.numeric(model_frame[[1]]))
  predictor_vals <- model_frame[[2]]
  if (!(is.numeric(predictor_vals) || is.integer(predictor_vals))) {
    return(list(
      generated = FALSE,
      path = NULL,
      error = sprintf("Simple linear scatterplot requires a numeric predictor (%s).", as.character(predictor_var))
    ))
  }

  predictor_vals <- suppressWarnings(as.numeric(predictor_vals))
  keep <- is.finite(response_vals) & is.finite(predictor_vals)
  plot_df <- data.frame(
    predictor = predictor_vals[keep],
    response = response_vals[keep]
  )

  if (nrow(plot_df) < 3) {
    return(list(generated = FALSE, path = NULL, error = "Simple linear scatterplot needs at least 3 finite observations."))
  }
  if (length(unique(plot_df$predictor)) < 2) {
    return(list(generated = FALSE, path = NULL, error = "Simple linear scatterplot needs at least 2 distinct predictor values."))
  }

  safe_alpha <- suppressWarnings(as.numeric(alpha_level))
  if (!is.finite(safe_alpha) || safe_alpha <= 0 || safe_alpha >= 1) safe_alpha <- 0.05
  ci_level <- 1 - safe_alpha
  ci_percent <- round(ci_level * 100)
  plot_labels_cfg <- to_plain_list(resolve_labels_for_plot("regression_scatter_plot"))
  show_points <- resolve_plot_element_flag(plot_labels_cfg, "show_points", TRUE)
  show_trend_line <- resolve_plot_element_flag(plot_labels_cfg, "show_trend_line", TRUE)
  show_ci_band <- resolve_plot_element_flag(plot_labels_cfg, "show_ci_band", TRUE)
  show_grid <- resolve_plot_element_flag(plot_labels_cfg, "show_grid", TRUE)
  show_paper_grid <- resolve_plot_element_flag(plot_labels_cfg, "show_paper_grid", FALSE)
  show_dashed_grid <- resolve_plot_element_flag(plot_labels_cfg, "show_dashed_grid", FALSE)
  show_dotted_grid <- resolve_plot_element_flag(plot_labels_cfg, "show_dotted_grid", FALSE)
  show_x_grid_only <- resolve_plot_element_flag(plot_labels_cfg, "show_x_grid_only", FALSE)
  show_y_grid_only <- resolve_plot_element_flag(plot_labels_cfg, "show_y_grid_only", FALSE)
  grid_linetype <- if (isTRUE(show_dotted_grid)) {
    "dotted"
  } else if (isTRUE(show_dashed_grid)) {
    "dashed"
  } else {
    "solid"
  }
  grid_color <- get_custom_plot_color("exploratory_grid_color", "#dbe4ef")
  point_color <- get_custom_plot_color("regression_scatter_point_color", "#1d4ed8")
  point_fill_color <- get_custom_plot_color("regression_scatter_point_fill_color", "#bfdbfe")
  trend_line_color <- get_custom_plot_color("regression_scatter_line_color", "#b91c1c")
  ci_fill_color <- get_custom_plot_color("regression_scatter_ci_fill_color", "#fecaca")
  caption_text <- if (isTRUE(show_trend_line) && isTRUE(show_ci_band)) {
    paste0("Observed values with OLS fit and ", ci_percent, "% confidence band.")
  } else if (isTRUE(show_trend_line)) {
    "Observed values with OLS fit (confidence band hidden)."
  } else {
    "Observed values only (OLS fit and confidence band hidden)."
  }

  predictor_label <- gsub("`", "", as.character(predictor_var), fixed = TRUE)
  response_label <- gsub("`", "", as.character(response_var), fixed = TRUE)
  model_summary <- tryCatch(summary(model), error = function(e) NULL)
  r_squared <- suppressWarnings(as.numeric(model_summary$r.squared)[1])
  if (length(r_squared) == 0 || !is.finite(r_squared)) r_squared <- NA_real_
  model_p <- tryCatch({
    fstat <- model_summary$fstatistic
    if (length(fstat) < 3) return(NA_real_)
    pf(
      as.numeric(fstat[1]),
      as.numeric(fstat[2]),
      as.numeric(fstat[3]),
      lower.tail = FALSE
    )
  }, error = function(e) NA_real_)

  subtitle_parts <- c(
    paste0("n = ", nrow(plot_df)),
    if (is.finite(r_squared)) paste0("R^2 = ", format(round(r_squared, 3), nsmall = 3)) else NULL,
    if (is.finite(model_p)) {
      if (model_p < 0.001) {
        "Model p < .001"
      } else {
        paste0("Model p = ", format(round(model_p, 4), nsmall = 4))
      }
    } else NULL
  )

  output_path <- gsub("\\.png$", "_regression_scatter.png", base_output_image)
  if (identical(output_path, base_output_image)) {
    output_path <- paste0(base_output_image, "_regression_scatter.png")
  }

  plot_error <- NULL
  ok <- tryCatch({
    p <- ggplot2::ggplot(plot_df, ggplot2::aes(x = predictor, y = response))

    if (isTRUE(show_points)) {
      p <- p + ggplot2::geom_point(
        shape = 21,
        size = 3,
        stroke = 0.7,
        alpha = 0.9,
        color = point_color,
        fill = point_fill_color
      )
    }

    if (isTRUE(show_trend_line)) {
      p <- p + ggplot2::geom_smooth(
        method = "lm",
        formula = y ~ x,
        se = isTRUE(show_ci_band),
        level = ci_level,
        color = trend_line_color,
        fill = ci_fill_color,
        linewidth = 1
      )
    }

    p <- p + ggplot2::labs(
        title = "Simple Linear Regression Scatterplot",
        subtitle = paste(subtitle_parts, collapse = " | "),
        x = predictor_label,
        y = response_label,
        caption = caption_text
      ) +
      ggplot2::theme_bw() +
      ggplot2::theme(
        plot.title = ggplot2::element_text(face = "bold", size = 14),
        plot.subtitle = ggplot2::element_text(size = 10),
        axis.title = ggplot2::element_text(face = "bold")
      )

    if (!isTRUE(show_grid)) {
      p <- p + ggplot2::theme(
        panel.grid.major = ggplot2::element_blank(),
        panel.grid.minor = ggplot2::element_blank()
      )
    } else {
      major_line <- ggplot2::element_line(
        color = grid_color,
        linewidth = if (isTRUE(show_paper_grid)) 0.45 else 0.30,
        linetype = grid_linetype
      )
      minor_line <- ggplot2::element_line(
        color = grid_color,
        linewidth = if (isTRUE(show_paper_grid)) 0.22 else 0.16,
        linetype = grid_linetype
      )
      p <- p + ggplot2::theme(
        panel.grid.major.x = if (isTRUE(show_y_grid_only)) ggplot2::element_blank() else major_line,
        panel.grid.major.y = if (isTRUE(show_x_grid_only)) ggplot2::element_blank() else major_line,
        panel.grid.minor.x = if (isTRUE(show_y_grid_only)) ggplot2::element_blank() else minor_line,
        panel.grid.minor.y = if (isTRUE(show_x_grid_only)) ggplot2::element_blank() else minor_line
      )
    }

    custom_ggsave(
      output_path,
      plot = p,
      plot_key = "regression_scatter_plot",
      width = 9.8,
      height = 6.8,
      dpi = 320,
      device = "png"
    )
    TRUE
  }, error = function(e) {
    call_text <- tryCatch(paste(deparse(conditionCall(e)), collapse = " "), error = function(err) "")
    plot_error <<- paste0(e$message, if (nzchar(call_text)) paste0(" [", call_text, "]") else "")
    FALSE
  })

  if (!isTRUE(ok) || !file.exists(output_path)) {
    if (!is.null(plot_error) && nzchar(plot_error)) {
      return(list(generated = FALSE, path = NULL, error = paste0("Failed to generate simple linear scatterplot image: ", plot_error)))
    }
    return(list(generated = FALSE, path = NULL, error = "Failed to generate simple linear scatterplot image."))
  }

  list(generated = TRUE, path = output_path, error = NULL)
}

create_mean_ci_plot <- function(data, group_var, response_var, base_output_image, title_text = NULL, subtitle_text = NULL, alpha_level = 0.05) {
  ci_level <- resolve_conf_level_from_alpha(alpha_level)
  ci_prob <- (1 + ci_level) / 2
  ci_percent <- as.integer(round(ci_level * 100))
  effective_title <- if (!is.null(title_text) && nzchar(trimws(as.character(title_text)))) {
    as.character(title_text)
  } else {
    sprintf("Mean ± %d%% CI by Group", ci_percent)
  }
  if (!(group_var %in% colnames(data)) || !(response_var %in% colnames(data))) {
    return(list(generated = FALSE, path = NULL, error = sprintf("Mean ± %d%% CI plot could not be generated: missing group/response columns.", ci_percent)))
  }
  if (!requireNamespace("ggplot2", quietly = TRUE)) {
    return(list(generated = FALSE, path = NULL, error = sprintf("Mean ± %d%% CI plot requires ggplot2.", ci_percent)))
  }

  plot_df <- data[, c(group_var, response_var), drop = FALSE]
  colnames(plot_df) <- c("group", "value")
  plot_df <- plot_df[!is.na(plot_df$group) & !is.na(plot_df$value), , drop = FALSE]

  if (nrow(plot_df) < 2) {
    return(list(generated = FALSE, path = NULL, error = sprintf("Not enough observations to generate Mean ± %d%% CI plot.", ci_percent)))
  }

  plot_df$group <- as.factor(plot_df$group)
  group_levels_plot <- levels(plot_df$group)
  group_fill_values <- get_level_color_map(
    group_var,
    group_levels_plot,
    pick_cols(length(group_levels_plot))
  )
  group_color_intensity <- get_custom_plot_intensity("three_group_group_color_intensity", 1)
  group_fill_values <- apply_intensity_to_color_map(group_fill_values, group_color_intensity)
  ci_point_color <- get_custom_plot_color("three_group_ci_point_color", NA_character_)
  ci_errorbar_color <- get_custom_plot_color("three_group_ci_errorbar_color", NA_character_)
  use_ci_point_override <- is_valid_color_value(ci_point_color)
  use_ci_errorbar_override <- is_valid_color_value(ci_errorbar_color)

  summary_raw <- aggregate(
    value ~ group,
    data = plot_df,
    FUN = function(x) {
      n <- length(x)
      m <- mean(x, na.rm = TRUE)
      s <- sd(x, na.rm = TRUE)
      se <- if (is.finite(s) && n > 0) s / sqrt(n) else NA_real_
      t_crit <- if (n > 1) qt(ci_prob, df = n - 1) else NA_real_
      ci_half <- if (is.finite(se) && is.finite(t_crit)) t_crit * se else NA_real_
      c(
        n = n,
        mean = m,
        lower = if (is.finite(ci_half)) m - ci_half else NA_real_,
        upper = if (is.finite(ci_half)) m + ci_half else NA_real_
      )
    }
  )

  summary_matrix <- summary_raw$value
  if (is.null(dim(summary_matrix))) {
    summary_matrix <- matrix(summary_matrix, ncol = 4, byrow = TRUE)
    colnames(summary_matrix) <- c("n", "mean", "lower", "upper")
  }

  summary_df <- data.frame(
    group = summary_raw$group,
    n = as.numeric(summary_matrix[, "n"]),
    mean = as.numeric(summary_matrix[, "mean"]),
    lower = as.numeric(summary_matrix[, "lower"]),
    upper = as.numeric(summary_matrix[, "upper"]),
    stringsAsFactors = FALSE
  )
  summary_df$group <- factor(summary_df$group, levels = group_levels_plot)

  missing_ci <- !is.finite(summary_df$lower) | !is.finite(summary_df$upper)
  summary_df$lower[missing_ci] <- summary_df$mean[missing_ci]
  summary_df$upper[missing_ci] <- summary_df$mean[missing_ci]

  output_path <- gsub("\\.png$", "_mean_ci.png", base_output_image)
  if (identical(output_path, base_output_image)) {
    output_path <- paste0(base_output_image, "_mean_ci.png")
  }

  plot_error <- NULL
  ok <- tryCatch({
    p <- ggplot2::ggplot(summary_df, ggplot2::aes(x = group, y = mean))
    if (use_ci_point_override) {
      p <- p + ggplot2::geom_point(size = 3.2, color = ci_point_color)
    } else {
      p <- p + ggplot2::geom_point(ggplot2::aes(color = group), size = 3.2)
    }
    if (use_ci_errorbar_override) {
      p <- p + ggplot2::geom_errorbar(
        ggplot2::aes(ymin = lower, ymax = upper),
        width = 0.18,
        linewidth = 0.8,
        color = ci_errorbar_color
      )
    } else {
      p <- p + ggplot2::geom_errorbar(
        ggplot2::aes(ymin = lower, ymax = upper, color = group),
        width = 0.18,
        linewidth = 0.8
      )
    }
    if (!(use_ci_point_override && use_ci_errorbar_override)) {
      p <- p + ggplot2::scale_color_manual(values = group_fill_values, drop = FALSE)
    }
    p <- p +
      ggplot2::labs(
        title = effective_title,
        subtitle = if (!is.null(subtitle_text)) subtitle_text else "",
        x = group_var,
        y = sprintf("%s (Mean ± %d%% CI)", response_var, ci_percent)
      ) +
      ggplot2::theme_bw() +
      ggplot2::theme(
        panel.grid.major = ggplot2::element_blank(),
        panel.grid.minor = ggplot2::element_blank(),
        legend.position = "none",
        plot.title = ggplot2::element_text(face = "bold", size = 14),
        axis.title = ggplot2::element_text(face = "bold")
      )

    custom_ggsave(output_path, plot = p, width = 10, height = 8, dpi = 300, device = "png")
    TRUE
  }, error = function(e) {
    call_text <- tryCatch(paste(deparse(conditionCall(e)), collapse = " "), error = function(err) "")
    plot_error <<- paste0(e$message, if (nzchar(call_text)) paste0(" [", call_text, "]") else "")
    FALSE
  })

  if (!isTRUE(ok) || !file.exists(output_path)) {
    if (!is.null(plot_error) && nzchar(plot_error)) {
      return(list(generated = FALSE, path = NULL, error = paste0(sprintf("Failed to generate Mean ± %d%% CI plot image: ", ci_percent), plot_error)))
    }
    return(list(generated = FALSE, path = NULL, error = sprintf("Failed to generate Mean ± %d%% CI plot image.", ci_percent)))
  }

  list(generated = TRUE, path = output_path, error = NULL)
}

create_publication_descriptive_table <- function(data, group_var, response_var, ci_level = 0.95) {
  if (!(group_var %in% colnames(data)) || !(response_var %in% colnames(data))) {
    return(list())
  }

  tbl_df <- data[, c(group_var, response_var), drop = FALSE]
  colnames(tbl_df) <- c("group", "value")
  tbl_df <- tbl_df[!is.na(tbl_df$group) & !is.na(tbl_df$value), , drop = FALSE]

  if (nrow(tbl_df) == 0) {
    return(list())
  }

  tbl_df$group <- as.factor(tbl_df$group)
  group_levels <- levels(tbl_df$group)
  ci_level <- suppressWarnings(as.numeric(ci_level))
  if (!is.finite(ci_level) || ci_level <= 0 || ci_level >= 1) ci_level <- 0.95
  ci_percent <- as.integer(round(ci_level * 100))
  ci_prob <- (1 + ci_level) / 2

  fmt_fixed <- function(v, digits = 3) {
    if (!is.finite(v)) return("N/A")
    format(round(v, digits), nsmall = digits)
  }

  rows <- lapply(group_levels, function(g) {
    x <- suppressWarnings(as.numeric(tbl_df$value[tbl_df$group == g]))
    x <- x[is.finite(x)]
    n <- length(x)
    if (n == 0) return(NULL)

    m <- mean(x)
    s <- if (n > 1) sd(x) else NA_real_
    se <- if (is.finite(s) && n > 0) s / sqrt(n) else NA_real_
    t_crit <- if (n > 1) qt(ci_prob, df = n - 1) else NA_real_
    ci_half <- if (is.finite(se) && is.finite(t_crit)) t_crit * se else NA_real_
    ci_lower <- if (is.finite(ci_half)) m - ci_half else NA_real_
    ci_upper <- if (is.finite(ci_half)) m + ci_half else NA_real_
    med <- median(x)
    q1 <- as.numeric(quantile(x, probs = 0.25, na.rm = TRUE, names = FALSE, type = 7))
    q3 <- as.numeric(quantile(x, probs = 0.75, na.rm = TRUE, names = FALSE, type = 7))
    iqr_val <- IQR(x, na.rm = TRUE, type = 7)
    min_val <- min(x)
    max_val <- max(x)

    list(
      group = as.character(g),
      n = as.numeric(n),
      mean = as.numeric(m),
      sd = as.numeric(s),
      se = as.numeric(se),
      ci_level = as.numeric(ci_level),
      ci_lower = as.numeric(ci_lower),
      ci_upper = as.numeric(ci_upper),
      ci_half_width = as.numeric(ci_half),
      median = as.numeric(med),
      q1 = as.numeric(q1),
      q3 = as.numeric(q3),
      iqr = as.numeric(iqr_val),
      min = as.numeric(min_val),
      max = as.numeric(max_val),
      mean_sd = if (is.finite(m) && is.finite(s)) {
        sprintf("%s ± %s", fmt_fixed(m), fmt_fixed(s))
      } else {
        "N/A"
      },
      mean_ci = if (is.finite(m) && is.finite(ci_lower) && is.finite(ci_upper)) {
        sprintf("%s [%s, %s]", fmt_fixed(m), fmt_fixed(ci_lower), fmt_fixed(ci_upper))
      } else {
        "N/A"
      },
      mean_ci95 = if (is.finite(m) && is.finite(ci_lower) && is.finite(ci_upper)) {
        sprintf("%s [%s, %s]", fmt_fixed(m), fmt_fixed(ci_lower), fmt_fixed(ci_upper))
      } else {
        "N/A"
      },
      median_iqr = if (is.finite(med) && is.finite(q1) && is.finite(q3)) {
        sprintf("%s [%s, %s]", fmt_fixed(med), fmt_fixed(q1), fmt_fixed(q3))
      } else {
        "N/A"
      }
    )
  })

  rows <- Filter(Negate(is.null), rows)
  if (length(rows) == 0) {
    return(list())
  }

  list(
    group_var = as.character(group_var),
    response_var = as.character(response_var),
    ci_level = as.numeric(ci_level),
    ci_percent = ci_percent,
    rows = rows
  )
}

create_mann_whitney_box_raw_plot <- function(data, group_var, response_var, base_output_image, title_text = "Mann-Whitney U: Boxplot + Raw Points", subtitle_text = NULL) {
  if (!(group_var %in% colnames(data)) || !(response_var %in% colnames(data))) {
    return(list(generated = FALSE, path = NULL, error = "Mann-Whitney boxplot could not be generated: missing group/response columns."))
  }
  if (!requireNamespace("ggplot2", quietly = TRUE)) {
    return(list(generated = FALSE, path = NULL, error = "Mann-Whitney boxplot requires ggplot2."))
  }

  plot_df <- data[, c(group_var, response_var), drop = FALSE]
  colnames(plot_df) <- c("group", "value")
  plot_df <- plot_df[!is.na(plot_df$group) & !is.na(plot_df$value), , drop = FALSE]
  if (nrow(plot_df) < 4) {
    return(list(generated = FALSE, path = NULL, error = "Not enough observations to generate Mann-Whitney boxplot."))
  }

  plot_df$group <- as.factor(plot_df$group)
  if (length(unique(plot_df$group)) < 2) {
    return(list(generated = FALSE, path = NULL, error = "Mann-Whitney boxplot requires at least 2 groups."))
  }

  group_levels_plot <- levels(plot_df$group)
  group_fill_values <- get_level_color_map(
    group_var,
    group_levels_plot,
    pick_cols(length(group_levels_plot))
  )
  plot_labels_cfg <- to_plain_list(resolve_labels_for_plot("mann_whitney_boxplot"))
  show_raw_points <- resolve_plot_element_flag(plot_labels_cfg, "show_raw_points", TRUE)

  output_path <- gsub("\\.png$", "_mann_whitney_box_raw.png", base_output_image)
  if (identical(output_path, base_output_image)) {
    output_path <- paste0(base_output_image, "_mann_whitney_box_raw.png")
  }

  plot_error <- NULL
  profile_msg("Parsed to line ~1500")
  ok <- tryCatch({
    p <- ggplot2::ggplot(plot_df, ggplot2::aes(x = group, y = value)) +
      ggplot2::geom_boxplot(
        ggplot2::aes(fill = group),
        alpha = 0.72,
        width = 0.56,
        outlier.shape = if (isTRUE(show_raw_points)) NA else 19,
        outlier.alpha = 0.3,
        color = "#1f2937"
      )

    if (isTRUE(show_raw_points)) {
      p <- p +
        ggplot2::geom_jitter(
          ggplot2::aes(color = group),
          position = stable_jitter_position(width = 0.11, height = 0, seed = 202603023L),
          alpha = 0.72,
          size = 2.0,
          show.legend = FALSE
        )
    }

    p <- p +
      ggplot2::scale_fill_manual(values = group_fill_values, drop = FALSE) +
      ggplot2::scale_color_manual(values = group_fill_values, drop = FALSE) +
      ggplot2::labs(
        title = title_text,
        subtitle = if (!is.null(subtitle_text)) subtitle_text else "",
        x = group_var,
        y = response_var
      ) +
      ggplot2::theme_minimal(base_size = 12) +
      ggplot2::theme(
        legend.position = "none",
        plot.title = ggplot2::element_text(face = "bold", size = 13),
        axis.title = ggplot2::element_text(face = "bold"),
        panel.grid.minor = ggplot2::element_blank()
      )

    custom_ggsave(output_path, plot = p, width = 9.2, height = 7.0, dpi = 300, device = "png")
    TRUE
  }, error = function(e) {
    call_text <- tryCatch(paste(deparse(conditionCall(e)), collapse = " "), error = function(err) "")
    plot_error <<- paste0(e$message, if (nzchar(call_text)) paste0(" [", call_text, "]") else "")
    FALSE
  })

  if (!isTRUE(ok) || !file.exists(output_path)) {
    if (!is.null(plot_error) && nzchar(plot_error)) {
      return(list(generated = FALSE, path = NULL, error = paste0("Failed to generate Mann-Whitney boxplot image: ", plot_error)))
    }
    return(list(generated = FALSE, path = NULL, error = "Failed to generate Mann-Whitney boxplot image."))
  }

  list(generated = TRUE, path = output_path, error = NULL)
}

create_rm_spaghetti_mean_ci_plot <- function(df, subject_col, condition_col, value_col, base_output_image, title_text = NULL, subtitle_text = NULL, alpha_level = 0.05) {
  ci_level <- resolve_conf_level_from_alpha(alpha_level)
  ci_prob <- (1 + ci_level) / 2
  ci_percent <- as.integer(round(ci_level * 100))
  effective_title <- if (!is.null(title_text) && nzchar(trimws(as.character(title_text)))) {
    as.character(title_text)
  } else {
    sprintf("Spaghetti Plot + Mean ± %d%% CI", ci_percent)
  }
  if (!(subject_col %in% colnames(df)) || !(condition_col %in% colnames(df)) || !(value_col %in% colnames(df))) {
    return(list(generated = FALSE, path = NULL, error = "RM spaghetti mean CI plot: missing required columns."))
  }
  if (!requireNamespace("ggplot2", quietly = TRUE)) {
    return(list(generated = FALSE, path = NULL, error = "RM spaghetti mean CI plot requires ggplot2."))
  }

  plot_df <- data.frame(
    SubjectID = as.factor(df[[subject_col]]),
    Condition = df[[condition_col]],
    Value = suppressWarnings(as.numeric(df[[value_col]])),
    stringsAsFactors = FALSE
  )
  plot_df <- plot_df[!is.na(plot_df$SubjectID) & !is.na(plot_df$Condition) & is.finite(plot_df$Value), , drop = FALSE]
  if (nrow(plot_df) < 4) {
    return(list(generated = FALSE, path = NULL, error = "RM spaghetti mean CI plot requires at least 4 finite observations."))
  }

  if (is.factor(df[[condition_col]])) {
    cond_levels <- levels(df[[condition_col]])
  } else {
    cond_levels <- unique(as.character(plot_df$Condition))
  }
  plot_df$Condition <- factor(as.character(plot_df$Condition), levels = cond_levels)
  plot_df <- plot_df[!is.na(plot_df$Condition), , drop = FALSE]
  if (length(unique(plot_df$Condition)) < 2 || length(unique(plot_df$SubjectID)) < 2) {
    return(list(generated = FALSE, path = NULL, error = "RM spaghetti mean CI plot requires at least 2 conditions and 2 subjects."))
  }

  group_colors <- get_level_color_map(
    condition_col,
    levels(plot_df$Condition),
    pick_cols(length(levels(plot_df$Condition)))
  )

  summary_raw <- aggregate(
    Value ~ Condition,
    data = plot_df,
    FUN = function(x) {
      n <- length(x)
      m <- mean(x, na.rm = TRUE)
      s <- sd(x, na.rm = TRUE)
      se <- if (is.finite(s) && n > 0) s / sqrt(n) else NA_real_
      t_crit <- if (n > 1) qt(ci_prob, df = n - 1) else NA_real_
      ci_half <- if (is.finite(se) && is.finite(t_crit)) t_crit * se else NA_real_
      c(
        n = n,
        mean = m,
        lower = if (is.finite(ci_half)) m - ci_half else NA_real_,
        upper = if (is.finite(ci_half)) m + ci_half else NA_real_
      )
    }
  )
  summary_matrix <- summary_raw$Value
  if (is.null(dim(summary_matrix))) {
    summary_matrix <- matrix(summary_matrix, ncol = 4, byrow = TRUE)
    colnames(summary_matrix) <- c("n", "mean", "lower", "upper")
  }
  summary_df <- data.frame(
    Condition = factor(summary_raw$Condition, levels = levels(plot_df$Condition)),
    n = as.numeric(summary_matrix[, "n"]),
    mean = as.numeric(summary_matrix[, "mean"]),
    lower = as.numeric(summary_matrix[, "lower"]),
    upper = as.numeric(summary_matrix[, "upper"]),
    stringsAsFactors = FALSE
  )
  missing_ci <- !is.finite(summary_df$lower) | !is.finite(summary_df$upper)
  summary_df$lower[missing_ci] <- summary_df$mean[missing_ci]
  summary_df$upper[missing_ci] <- summary_df$mean[missing_ci]

  output_path <- gsub("\\.png$", "_rm_spaghetti_ci.png", base_output_image)
  if (identical(output_path, base_output_image)) {
    output_path <- paste0(base_output_image, "_rm_spaghetti_ci.png")
  }

  ok <- tryCatch({
    p <- ggplot2::ggplot(plot_df, ggplot2::aes(x = Condition, y = Value, group = SubjectID)) +
      ggplot2::geom_line(color = "#94a3b8", alpha = 0.45, linewidth = 0.6) +
      ggplot2::geom_point(color = "#64748b", alpha = 0.55, size = 1.5) +
      ggplot2::geom_errorbar(
        data = summary_df,
        ggplot2::aes(x = Condition, ymin = lower, ymax = upper, color = Condition),
        inherit.aes = FALSE,
        width = 0.12,
        linewidth = 0.9
      ) +
      ggplot2::geom_line(
        data = summary_df,
        ggplot2::aes(x = Condition, y = mean, group = 1),
        inherit.aes = FALSE,
        color = "#dc2626",
        linewidth = 1.1
      ) +
      ggplot2::geom_point(
        data = summary_df,
        ggplot2::aes(x = Condition, y = mean, color = Condition),
        inherit.aes = FALSE,
        size = 3
      ) +
      ggplot2::scale_color_manual(values = group_colors, drop = FALSE) +
      ggplot2::labs(
        title = effective_title,
        subtitle = if (!is.null(subtitle_text)) subtitle_text else "",
        x = condition_col,
        y = sprintf("%s (Mean ± %d%% CI)", value_col, ci_percent)
      ) +
      ggplot2::theme_bw() +
      ggplot2::theme(
        panel.grid.major = ggplot2::element_blank(),
        panel.grid.minor = ggplot2::element_blank(),
        legend.position = "none",
        plot.title = ggplot2::element_text(face = "bold", size = 14),
        axis.title = ggplot2::element_text(face = "bold")
      )

    custom_ggsave(output_path, plot = p, width = 10, height = 8, dpi = 300, device = "png")
    TRUE
  }, error = function(e) {
    FALSE
  })

  if (!isTRUE(ok) || !file.exists(output_path)) {
    return(list(generated = FALSE, path = NULL, error = "Failed to generate RM spaghetti mean CI plot image."))
  }

  list(generated = TRUE, path = output_path, error = NULL)
}

create_friedman_spaghetti_iqr_plot <- function(df, subject_col, condition_col, value_col, base_output_image, title_text = "Spaghetti Plot + Median ± IQR", subtitle_text = NULL) {
  if (!(subject_col %in% colnames(df)) || !(condition_col %in% colnames(df)) || !(value_col %in% colnames(df))) {
    return(list(generated = FALSE, path = NULL, error = "Friedman spaghetti IQR plot: missing required columns."))
  }
  if (!requireNamespace("ggplot2", quietly = TRUE)) {
    return(list(generated = FALSE, path = NULL, error = "Friedman spaghetti IQR plot requires ggplot2."))
  }

  plot_df <- data.frame(
    SubjectID = as.factor(df[[subject_col]]),
    Condition = df[[condition_col]],
    Value = suppressWarnings(as.numeric(df[[value_col]])),
    stringsAsFactors = FALSE
  )
  plot_df <- plot_df[!is.na(plot_df$SubjectID) & !is.na(plot_df$Condition) & is.finite(plot_df$Value), , drop = FALSE]
  if (nrow(plot_df) < 4) {
    return(list(generated = FALSE, path = NULL, error = "Friedman spaghetti IQR plot requires at least 4 finite observations."))
  }

  if (is.factor(df[[condition_col]])) {
    cond_levels <- levels(df[[condition_col]])
  } else {
    cond_levels <- unique(as.character(plot_df$Condition))
  }
  plot_df$Condition <- factor(as.character(plot_df$Condition), levels = cond_levels)
  plot_df <- plot_df[!is.na(plot_df$Condition), , drop = FALSE]
  if (length(unique(plot_df$Condition)) < 2 || length(unique(plot_df$SubjectID)) < 2) {
    return(list(generated = FALSE, path = NULL, error = "Friedman spaghetti IQR plot requires at least 2 conditions and 2 subjects."))
  }

  group_colors <- get_level_color_map(
    condition_col,
    levels(plot_df$Condition),
    pick_cols(length(levels(plot_df$Condition)))
  )

  summary_raw <- aggregate(
    Value ~ Condition,
    data = plot_df,
    FUN = function(x) {
      q1 <- as.numeric(quantile(x, 0.25, na.rm = TRUE, names = FALSE))
      med <- as.numeric(median(x, na.rm = TRUE))
      q3 <- as.numeric(quantile(x, 0.75, na.rm = TRUE, names = FALSE))
      c(q1 = q1, median = med, q3 = q3)
    }
  )
  summary_matrix <- summary_raw$Value
  if (is.null(dim(summary_matrix))) {
    summary_matrix <- matrix(summary_matrix, ncol = 3, byrow = TRUE)
    colnames(summary_matrix) <- c("q1", "median", "q3")
  }
  summary_df <- data.frame(
    Condition = factor(summary_raw$Condition, levels = levels(plot_df$Condition)),
    q1 = as.numeric(summary_matrix[, "q1"]),
    median = as.numeric(summary_matrix[, "median"]),
    q3 = as.numeric(summary_matrix[, "q3"]),
    stringsAsFactors = FALSE
  )

  output_path <- gsub("\\.png$", "_friedman_spaghetti_iqr.png", base_output_image)
  if (identical(output_path, base_output_image)) {
    output_path <- paste0(base_output_image, "_friedman_spaghetti_iqr.png")
  }

  ok <- tryCatch({
    p <- ggplot2::ggplot(plot_df, ggplot2::aes(x = Condition, y = Value, group = SubjectID)) +
      ggplot2::geom_line(color = "#94a3b8", alpha = 0.45, linewidth = 0.6) +
      ggplot2::geom_point(color = "#64748b", alpha = 0.55, size = 1.5) +
      ggplot2::geom_errorbar(
        data = summary_df,
        ggplot2::aes(x = Condition, ymin = q1, ymax = q3, color = Condition),
        inherit.aes = FALSE,
        width = 0.12,
        linewidth = 0.9
      ) +
      ggplot2::geom_line(
        data = summary_df,
        ggplot2::aes(x = Condition, y = median, group = 1),
        inherit.aes = FALSE,
        color = "#d97706",
        linewidth = 1.1
      ) +
      ggplot2::geom_point(
        data = summary_df,
        ggplot2::aes(x = Condition, y = median, color = Condition),
        inherit.aes = FALSE,
        size = 3
      ) +
      ggplot2::scale_color_manual(values = group_colors, drop = FALSE) +
      ggplot2::labs(
        title = title_text,
        subtitle = if (!is.null(subtitle_text)) subtitle_text else "",
        x = condition_col,
        y = paste0(value_col, " (Median ± IQR)")
      ) +
      ggplot2::theme_bw() +
      ggplot2::theme(
        panel.grid.major = ggplot2::element_blank(),
        panel.grid.minor = ggplot2::element_blank(),
        legend.position = "none",
        plot.title = ggplot2::element_text(face = "bold", size = 14),
        axis.title = ggplot2::element_text(face = "bold")
      )

    custom_ggsave(output_path, plot = p, width = 10, height = 8, dpi = 300, device = "png")
    TRUE
  }, error = function(e) {
    FALSE
  })

  if (!isTRUE(ok) || !file.exists(output_path)) {
    return(list(generated = FALSE, path = NULL, error = "Failed to generate Friedman spaghetti IQR plot image."))
  }

  list(generated = TRUE, path = output_path, error = NULL)
}

safe_brewer <- function(name, n) {
  if (requireNamespace("RColorBrewer", quietly = TRUE)) {
    info <- RColorBrewer::brewer.pal.info
    palette_names <- rownames(info)
    matched_idx <- match(tolower(name), tolower(palette_names))
    if (!is.na(matched_idx)) {
      palette_name <- palette_names[matched_idx]
      maxn <- info[palette_name, "maxcolors"]
      target_n <- max(1, n)
      k <- max(3, min(target_n, maxn))
      cols <- RColorBrewer::brewer.pal(k, palette_name)
      if (target_n <= length(cols)) {
        return(cols[1:target_n])
      }
      return(rep(cols, length.out = target_n))
    }
  }
  rep("#4f46e5", n)
}

safe_viridis <- function(option, n) {
  if (requireNamespace("viridisLite", quietly = TRUE)) {
    return(viridisLite::viridis(n, option = option))
  }
  rep("#4f46e5", n)
}

safe_matplotlib <- function(name, n) {
  nm <- tolower(trimws(as.character(name)[1]))
  palettes <- list(
    tab10 = c("#1f77b4", "#ff7f0e", "#2ca02c", "#d62728", "#9467bd", "#8c564b", "#e377c2", "#7f7f7f", "#bcbd22", "#17becf"),
    tab20 = c("#1f77b4", "#aec7e8", "#ff7f0e", "#ffbb78", "#2ca02c", "#98df8a", "#d62728", "#ff9896", "#9467bd", "#c5b0d5", "#8c564b", "#c49c94", "#e377c2", "#f7b6d2", "#7f7f7f", "#c7c7c7", "#bcbd22", "#dbdb8d", "#17becf", "#9edae5"),
    tab20b = c("#393b79", "#5254a3", "#6b6ecf", "#9c9ede", "#637939", "#8ca252", "#b5cf6b", "#cedb9c", "#8c6d31", "#bd9e39", "#e7ba52", "#e7cb94", "#8c564b", "#ad494a", "#d6616b", "#e7969c", "#7b4173", "#a55194", "#ce6dbd", "#de9ed6"),
    tab20c = c("#3182bd", "#6baed6", "#9ecae1", "#c6dbef", "#e6550d", "#fd8d3c", "#fdae6b", "#fdd0a2", "#31a354", "#74c476", "#a1d99b", "#c7e9c0", "#756bb1", "#9e9ac8", "#bcbddc", "#dadaeb", "#636363", "#969696", "#bdbdbd", "#d9d9d9"),
    coolwarm = c("#3b4cc0", "#688aef", "#9abbff", "#c9d7f0", "#edd1c2", "#f5a081", "#dd5f4b", "#b40426"),
    bwr = c("#0000ff", "#8080ff", "#ffffff", "#ff8080", "#ff0000"),
    seismic = c("#00004c", "#0000ff", "#ffffff", "#ff0000", "#4c0000")
  )
  fills <- palettes[[nm]]
  if (is.null(fills)) return(NULL)
  target_n <- max(1, as.integer(n))
  if (nm %in% c("tab10", "tab20", "tab20b", "tab20c")) {
    return(rep(fills, length.out = target_n))
  }
  grDevices::colorRampPalette(fills)(target_n)
}

safe_python_library <- function(name, n) {
  nm <- tolower(trimws(as.character(name)[1]))
  palettes <- list(
    seaborn_deep = c("#4c72b0", "#dd8452", "#55a868", "#c44e52", "#8172b3", "#937860", "#da8bc3", "#8c8c8c", "#ccb974", "#64b5cd"),
    seaborn_muted = c("#4878d0", "#ee854a", "#6acc64", "#d65f5f", "#956cb4", "#8c613c", "#dc7ec0", "#797979", "#d5bb67", "#82c6e2"),
    seaborn_pastel = c("#a1c9f4", "#ffb482", "#8de5a1", "#ff9f9b", "#d0bbff", "#debb9b", "#fab0e4", "#cfcfcf", "#fffea3", "#b9f2f0"),
    seaborn_bright = c("#023eff", "#ff7c00", "#1ac938", "#e8000b", "#8b2be2", "#9f4800", "#f14cc1", "#a3a3a3", "#ffc400", "#00d7ff"),
    seaborn_dark = c("#001c7f", "#b1400d", "#12711c", "#8c0800", "#591e71", "#592f0d", "#a23582", "#3c3c3c", "#b8850a", "#006374"),
    seaborn_colorblind = c("#0173b2", "#de8f05", "#029e73", "#d55e00", "#cc78bc", "#ca9161", "#fbafe4", "#949494", "#ece133", "#56b4e9"),
    plotly_default = c("#636EFA", "#EF553B", "#00CC96", "#AB63FA", "#FFA15A", "#19D3F3", "#FF6692", "#B6E880", "#FF97FF", "#FECB52"),
    plotly_d3 = c("#1F77B4", "#FF7F0E", "#2CA02C", "#D62728", "#9467BD", "#8C564B", "#E377C2", "#7F7F7F", "#BCBD22", "#17BECF"),
    plotly_g10 = c("#3366CC", "#DC3912", "#FF9900", "#109618", "#990099", "#0099C6", "#DD4477", "#66AA00", "#B82E2E", "#316395"),
    plotly_t10 = c("#4C78A8", "#F58518", "#E45756", "#72B7B2", "#54A24B", "#EECA3B", "#B279A2", "#FF9DA6", "#9D755D", "#BAB0AC"),
    plotly_alphabet = c("#AA0DFE", "#3283FE", "#85660D", "#782AB6", "#565656", "#1C8356", "#16FF32", "#F7E1A0", "#E2E2E2", "#C4451C"),
    plotly_dark24 = c("#2E91E5", "#E15F99", "#1CA71C", "#FB0D0D", "#DA16FF", "#222A2A", "#B68100", "#750D86", "#EB663B", "#511CFB"),
    plotly_light24 = c("#FD3216", "#00FE35", "#6A76FC", "#FED4C4", "#FE00CE", "#0DF9FF", "#F6F926", "#FF9616", "#479B55", "#EEA6FB")
  )
  fills <- palettes[[nm]]
  if (is.null(fills)) return(NULL)
  rep(fills, length.out = max(1, as.integer(n)))
}

build_palette_bundle <- function(fills, palette_type = "qualitative") {
  cols <- as.character(fills)
  cols <- cols[!is.na(cols) & nzchar(trimws(cols))]
  if (length(cols) == 0) cols <- rep("#4f46e5", 12)
  if (length(cols) == 1) cols <- rep(cols, 2)
  n <- length(cols)
  type_norm <- tolower(trimws(as.character(palette_type)[1]))
  if (!(type_norm %in% c("qualitative", "diverging", "sequential"))) {
    type_norm <- "qualitative"
  }

  idx_mid <- as.integer(max(1L, min(n, round((n + 1) / 2))))
  if (type_norm == "diverging") {
    idx_main <- n
    idx_accent <- 1L
  } else if (type_norm == "sequential") {
    idx_main <- n
    idx_accent <- as.integer(max(1L, min(n, round(n * 0.72))))
  } else {
    idx_main <- 1L
    idx_accent <- min(2L, n)
  }

  list(
    type = type_norm,
    main = cols[idx_main],
    accent = cols[idx_accent],
    low = cols[1L],
    mid = cols[idx_mid],
    high = cols[n],
    fill = cols
  )
}

get_palette <- function(name) {
  raw_name <- if (is.null(name) || length(name) == 0) "" else as.character(name)[1]
  if (is.na(raw_name)) raw_name <- ""
  raw_name <- trimws(raw_name)
  nm <- tolower(raw_name)
  if (nm == "" || is.na(nm)) nm <- "set3"

  # Alias used in UI: SetN auto-expands with Set3 colors.
  if (nm == "setn") {
    fills <- safe_brewer("Set3", 12)
    return(build_palette_bundle(fills, "qualitative"))
  }

  # Support the complete RColorBrewer catalog by name (case-insensitive).
  if (requireNamespace("RColorBrewer", quietly = TRUE)) {
    brewer_names <- rownames(RColorBrewer::brewer.pal.info)
    brewer_idx <- match(nm, tolower(brewer_names))
    if (!is.na(brewer_idx)) {
      brewer_name <- brewer_names[brewer_idx]
      fills <- safe_brewer(brewer_name, 12)
      brewer_category <- tolower(as.character(RColorBrewer::brewer.pal.info[brewer_name, "category"]))
      palette_type <- switch(
        brewer_category,
        "seq" = "sequential",
        "div" = "diverging",
        "qual" = "qualitative",
        "qualitative"
      )
      return(build_palette_bundle(fills, palette_type))
    }
  }

  # Viridis family
  if (nm %in% c("viridis","magma","plasma","cividis","inferno","turbo","rocket","mako")) {
    opt <- switch(nm,
      "viridis" = "D",
      "magma" = "A",
      "plasma" = "C",
      "cividis" = "E",
      "inferno" = "B",
      "turbo" = "H",
      "rocket" = "F",
      "mako" = "G",
      "D")
    fills <- safe_viridis(opt, 12)
    return(build_palette_bundle(fills, "sequential"))
  }

  # Python / Matplotlib-compatible categorical and diverging palettes.
  if (nm %in% c("tab10", "tab20", "tab20b", "tab20c", "coolwarm", "bwr", "seismic")) {
    fills <- safe_matplotlib(nm, 12)
    palette_type <- if (nm %in% c("tab10", "tab20", "tab20b", "tab20c")) "qualitative" else "diverging"
    return(build_palette_bundle(fills, palette_type))
  }

  # Python / Seaborn and Plotly categorical palettes.
  if (nm %in% c("seaborn_deep", "seaborn_muted", "seaborn_pastel", "seaborn_bright", "seaborn_dark", "seaborn_colorblind", "plotly_default", "plotly_d3", "plotly_g10", "plotly_t10", "plotly_alphabet", "plotly_dark24", "plotly_light24")) {
    fills <- safe_python_library(nm, 12)
    return(build_palette_bundle(fills, "qualitative"))
  }

  # Base R palettes
  if (nm %in% c("rainbow","heat","terrain","topo")) {
    n <- 12
    fills <- switch(nm,
      "rainbow" = grDevices::rainbow(n),
      "heat"    = grDevices::heat.colors(n),
      "terrain" = grDevices::terrain.colors(n),
      "topo"    = grDevices::topo.colors(n))
    return(build_palette_bundle(fills, "sequential"))
  }

  # Manual color support: accept hex or standard R color names.
  color_ok <- tryCatch({
    grDevices::col2rgb(raw_name)
    TRUE
  }, error = function(e) FALSE)
  if (color_ok) {
    rgb_vals <- as.numeric(grDevices::col2rgb(raw_name)[, 1])
    main_hex <- grDevices::rgb(rgb_vals[1], rgb_vals[2], rgb_vals[3], maxColorValue = 255)
    light_vals <- pmin(255, round(rgb_vals + (255 - rgb_vals) * 0.65))
    dark_vals <- pmax(0, round(rgb_vals * 0.55))
    light_hex <- grDevices::rgb(light_vals[1], light_vals[2], light_vals[3], maxColorValue = 255)
    dark_hex <- grDevices::rgb(dark_vals[1], dark_vals[2], dark_vals[3], maxColorValue = 255)
    fills <- grDevices::colorRampPalette(c(light_hex, main_hex, dark_hex))(12)
    palette_bundle <- build_palette_bundle(fills, "sequential")
    palette_bundle$main <- main_hex
    palette_bundle$accent <- dark_hex
    return(palette_bundle)
  }

  # Legacy custom palettes retained for backward compatibility.
  if (nm %in% c("sunset","ocean","forest","mono","indigo")) {
    fills <- switch(nm,
      "sunset" = c("#fb7185","#f97316","#fbbf24","#22c55e","#38bdf8","#a855f7","#f43f5e","#10b981","#e11d48","#0ea5e9"),
      "ocean"  = c("#0ea5e9","#06b6d4","#22c55e","#84cc16","#a3e635","#14b8a6","#0d9488","#0891b2","#38bdf8","#8b5cf6"),
      "forest" = c("#166534","#16a34a","#22c55e","#65a30d","#a16207","#ea580c","#0f766e","#1d4ed8","#7c3aed","#dc2626"),
      "mono"   = rep(c("#111827","#4b5563","#9ca3af","#6b7280","#374151"), 3),
      c("#4f46e5","#7c3aed","#2563eb","#db2777","#22c55e","#f59e0b","#0ea5e9","#d946ef","#84cc16","#f97316")
    )
    legacy_bundle <- build_palette_bundle(fills, "qualitative")
    if (nm == "sunset") {
      legacy_bundle$main <- "#f97316"
      legacy_bundle$accent <- "#fb7185"
    } else if (nm == "ocean") {
      legacy_bundle$main <- "#0ea5e9"
      legacy_bundle$accent <- "#10b981"
    } else if (nm == "forest") {
      legacy_bundle$main <- "#16a34a"
      legacy_bundle$accent <- "#15803d"
    } else if (nm == "mono") {
      legacy_bundle$main <- "#111827"
      legacy_bundle$accent <- "#4b5563"
    }
    return(legacy_bundle)
  }

  # Fallback to a Brewer qualitative palette.
  fills <- safe_brewer("Set3", 12)
  build_palette_bundle(fills, "qualitative")
}

# Helper function to get color for specific plot type
get_plot_color <- function(plot_type, default_scheme = "set3") {
  # Check if specific color is defined for this plot type
  if (!is.null(plot_colors_list[[plot_type]]) && plot_colors_list[[plot_type]] != "") {
    return(plot_colors_list[[plot_type]])
  }
  # Check for default color
  if (!is.null(plot_colors_list[["default"]]) && plot_colors_list[["default"]] != "") {
    return(plot_colors_list[["default"]])
  }
  # Fallback to provided default
  return(default_scheme)
}

is_valid_color_value <- function(value) {
  text <- trimws(as.character(value)[1])
  if (!nzchar(text)) return(FALSE)
  tryCatch({
    grDevices::col2rgb(text)
    TRUE
  }, error = function(e) FALSE)
}

get_custom_plot_color <- function(color_key, fallback_value) {
  candidate <- plot_colors_list[[color_key]]
  if (is.null(candidate)) return(fallback_value)
  color_text <- trimws(as.character(candidate[1]))
  if (!is_valid_color_value(color_text)) return(fallback_value)
  color_text
}

get_custom_plot_line_type <- function(line_key, fallback_value = "dashed") {
  allowed_types <- c("solid", "dashed", "dotted", "dotdash", "longdash", "twodash")
  candidate <- plot_colors_list[[line_key]]
  if (is.null(candidate)) return(fallback_value)
  line_type <- tolower(trimws(as.character(candidate[1])))
  if (!(line_type %in% allowed_types)) return(fallback_value)
  line_type
}

get_custom_plot_line_width <- function(width_key, fallback_value = 0.62) {
  candidate <- plot_colors_list[[width_key]]
  if (is.null(candidate)) return(as.numeric(fallback_value))
  width_val <- suppressWarnings(as.numeric(candidate[1]))
  if (!is.finite(width_val) || width_val <= 0) return(as.numeric(fallback_value))
  pmin(4, pmax(0.2, width_val))
}

get_custom_plot_point_size <- function(size_key, fallback_value = 2.4) {
  candidate <- plot_colors_list[[size_key]]
  if (is.null(candidate)) return(as.numeric(fallback_value))
  size_val <- suppressWarnings(as.numeric(candidate[1]))
  if (!is.finite(size_val) || size_val <= 0) return(as.numeric(fallback_value))
  pmin(8, pmax(0.6, size_val))
}

get_custom_plot_flag <- function(flag_key, fallback_value = FALSE) {
  candidate <- plot_colors_list[[flag_key]]
  if (is.null(candidate)) return(isTRUE(fallback_value))
  parse_logical_flag(candidate, default = fallback_value)
}

get_custom_plot_intensity <- function(intensity_key, fallback_value = 1) {
  candidate <- plot_colors_list[[intensity_key]]
  if (is.null(candidate)) return(as.numeric(fallback_value))
  intensity_val <- suppressWarnings(as.numeric(candidate[1]))
  if (!is.finite(intensity_val)) return(as.numeric(fallback_value))
  pmin(2, pmax(0.2, intensity_val))
}

adjust_color_intensity <- function(color_value, intensity = 1) {
  color_text <- trimws(as.character(color_value[1]))
  if (!is_valid_color_value(color_text)) return(color_text)
  intensity_val <- suppressWarnings(as.numeric(intensity[1]))
  if (!is.finite(intensity_val)) intensity_val <- 1
  intensity_val <- pmin(2, pmax(0.2, intensity_val))
  rgb_vals <- as.numeric(grDevices::col2rgb(color_text))
  if (intensity_val <= 1) {
    # Intensity below 1 moves colors toward white (softer tones).
    adj_vals <- round(255 - (255 - rgb_vals) * intensity_val)
  } else {
    # Intensity above 1 increases saturation and slightly darkens for stronger tones.
    hsv_vals <- grDevices::rgb2hsv(rgb_vals[1], rgb_vals[2], rgb_vals[3], maxColorValue = 255)
    boost <- intensity_val - 1
    new_s <- pmin(1, hsv_vals["s", 1] + (1 - hsv_vals["s", 1]) * boost)
    new_v <- pmax(0, pmin(1, hsv_vals["v", 1] * (1 - 0.18 * boost)))
    stronger_col <- grDevices::hsv(h = hsv_vals["h", 1], s = new_s, v = new_v)
    adj_vals <- as.numeric(grDevices::col2rgb(stronger_col))
  }
  grDevices::rgb(adj_vals[1], adj_vals[2], adj_vals[3], maxColorValue = 255)
}

apply_intensity_to_color_map <- function(color_map, intensity = 1) {
  if (is.null(color_map) || length(color_map) == 0) return(color_map)
  adjusted <- vapply(color_map, function(clr) adjust_color_intensity(clr, intensity), character(1))
  names(adjusted) <- names(color_map)
  adjusted
}

resolve_heatmap_scale_colors <- function(palette_cfg, centered = FALSE) {
  cfg <- if (is.list(palette_cfg)) palette_cfg else get_palette("set3")
  palette_type <- tolower(trimws(as.character(if (!is.null(cfg$type)) cfg$type[1] else "qualitative")))
  if (!(palette_type %in% c("qualitative", "sequential", "diverging"))) palette_type <- "qualitative"

  pick_color <- function(value, fallback) {
    candidate <- if (is.null(value) || length(value) == 0) "" else trimws(as.character(value[1]))
    if (!is_valid_color_value(candidate)) return(fallback)
    candidate
  }

  low_color <- pick_color(
    cfg$low,
    pick_color(cfg$accent, "#dbeafe")
  )
  mid_color <- pick_color(cfg$mid, "#f8fafc")
  high_color <- pick_color(
    cfg$high,
    pick_color(cfg$main, "#1d4ed8")
  )

  if (!isTRUE(centered)) {
    return(list(type = palette_type, low = low_color, mid = mid_color, high = high_color))
  }
  if (identical(palette_type, "diverging")) {
    return(list(type = palette_type, low = low_color, mid = mid_color, high = high_color))
  }
  list(
    type = palette_type,
    low = adjust_color_intensity(low_color, 0.72),
    mid = "#ffffff",
    high = high_color
  )
}

build_heatmap_publication_features <- function(
  values,
  row_labels = NULL,
  col_labels = NULL,
  metric_name = "Value",
  context = "heatmap",
  top_n = 10L,
  rank_mode = "desc",
  exclude_diagonal = FALSE
) {
  mat_raw <- tryCatch(as.matrix(values), error = function(e) NULL)
  if (is.null(mat_raw) || length(dim(mat_raw)) != 2) return(NULL)

  n_rows <- nrow(mat_raw)
  n_cols <- ncol(mat_raw)
  if (!is.finite(n_rows) || !is.finite(n_cols) || n_rows <= 0 || n_cols <= 0) return(NULL)

  mat_num <- suppressWarnings(matrix(as.numeric(mat_raw), nrow = n_rows, ncol = n_cols))
  if (!is.matrix(mat_num)) return(NULL)

  row_names <- if (!is.null(row_labels) && length(row_labels) == n_rows) {
    as.character(row_labels)
  } else if (!is.null(rownames(mat_raw)) && length(rownames(mat_raw)) == n_rows) {
    as.character(rownames(mat_raw))
  } else {
    paste0("Row ", seq_len(n_rows))
  }
  col_names <- if (!is.null(col_labels) && length(col_labels) == n_cols) {
    as.character(col_labels)
  } else if (!is.null(colnames(mat_raw)) && length(colnames(mat_raw)) == n_cols) {
    as.character(colnames(mat_raw))
  } else {
    paste0("Column ", seq_len(n_cols))
  }
  row_names[is.na(row_names) | trimws(row_names) == ""] <- paste0("Row ", which(is.na(row_names) | trimws(row_names) == ""))
  col_names[is.na(col_names) | trimws(col_names) == ""] <- paste0("Column ", which(is.na(col_names) | trimws(col_names) == ""))

  grid_df <- data.frame(
    row_idx = rep(seq_len(n_rows), times = n_cols),
    col_idx = rep(seq_len(n_cols), each = n_rows),
    value = as.numeric(mat_num),
    stringsAsFactors = FALSE
  )
  valid_mask <- is.finite(grid_df$value)
  if (isTRUE(exclude_diagonal) && n_rows == n_cols) {
    valid_mask <- valid_mask & (grid_df$row_idx != grid_df$col_idx)
  }
  grid_df <- grid_df[valid_mask, , drop = FALSE]
  if (nrow(grid_df) == 0) {
    return(list(
      context = context,
      metric = metric_name,
      dimensions = list(rows = as.integer(n_rows), columns = as.integer(n_cols), cells = as.integer(n_rows * n_cols)),
      valid_cells = 0L,
      summary = list(min = NA_real_, q1 = NA_real_, median = NA_real_, mean = NA_real_, q3 = NA_real_, max = NA_real_),
      rank_mode = rank_mode,
      top_cells = list()
    ))
  }

  grid_df$row <- row_names[grid_df$row_idx]
  grid_df$column <- col_names[grid_df$col_idx]
  finite_vals <- grid_df$value
  q_vals <- suppressWarnings(stats::quantile(finite_vals, probs = c(0.25, 0.5, 0.75), na.rm = TRUE, names = FALSE))
  if (length(q_vals) != 3) q_vals <- c(NA_real_, NA_real_, NA_real_)

  rank_mode_norm <- tolower(trimws(as.character(rank_mode[1])))
  if (!(rank_mode_norm %in% c("desc", "asc", "abs_desc"))) rank_mode_norm <- "desc"
  ord <- if (rank_mode_norm == "asc") {
    order(grid_df$value, decreasing = FALSE, na.last = NA)
  } else if (rank_mode_norm == "abs_desc") {
    order(abs(grid_df$value), decreasing = TRUE, na.last = NA)
  } else {
    order(grid_df$value, decreasing = TRUE, na.last = NA)
  }
  top_n_int <- suppressWarnings(as.integer(top_n[1]))
  if (!is.finite(top_n_int) || top_n_int <= 0) top_n_int <- 10L
  top_n_int <- as.integer(max(1L, min(40L, top_n_int)))
  top_df <- grid_df[ord, , drop = FALSE]
  if (nrow(top_df) > top_n_int) top_df <- top_df[seq_len(top_n_int), , drop = FALSE]

  top_cells <- lapply(seq_len(nrow(top_df)), function(i) {
    list(
      row = as.character(top_df$row[i]),
      column = as.character(top_df$column[i]),
      value = as.numeric(top_df$value[i])
    )
  })

  list(
    context = context,
    metric = metric_name,
    dimensions = list(
      rows = as.integer(n_rows),
      columns = as.integer(n_cols),
      cells = as.integer(n_rows * n_cols)
    ),
    valid_cells = as.integer(length(finite_vals)),
    summary = list(
      min = as.numeric(min(finite_vals, na.rm = TRUE)),
      q1 = as.numeric(q_vals[1]),
      median = as.numeric(q_vals[2]),
      mean = as.numeric(mean(finite_vals, na.rm = TRUE)),
      q3 = as.numeric(q_vals[3]),
      max = as.numeric(max(finite_vals, na.rm = TRUE))
    ),
    rank_mode = rank_mode_norm,
    top_cells = top_cells
  )
}

add_box_to_axis_guides <- function(
  p,
  summary_df,
  group_levels,
  y_span = 1,
  box_width = 0.56,
  show_mean = FALSE,
  show_median = FALSE,
  show_q1 = FALSE,
  show_q3 = FALSE,
  show_min = FALSE,
  show_max = FALSE,
  show_ci_low = FALSE,
  show_ci_high = FALSE,
  show_values = FALSE,
  mean_color = "#2563eb",
  median_color = "#0f766e",
  q1_color = "#7c3aed",
  q3_color = "#ea580c",
  min_color = "#b45309",
  max_color = "#92400e",
  ci_low_color = "#0284c7",
  ci_high_color = "#0369a1",
  line_type = "dashed",
  line_width = 0.62,
  value_digits = 3
) {
  if (is.null(p) || !inherits(p, "ggplot")) return(p)
  if (is.null(summary_df) || !is.data.frame(summary_df) || nrow(summary_df) == 0) return(p)

  safe_group_levels <- as.character(group_levels)
  safe_group_levels <- safe_group_levels[!is.na(safe_group_levels)]
  safe_group_levels <- safe_group_levels[nzchar(trimws(safe_group_levels))]
  if (length(safe_group_levels) == 0) {
    safe_group_levels <- unique(as.character(summary_df$group))
  }
  if (length(safe_group_levels) == 0) return(p)

  safe_span <- suppressWarnings(as.numeric(y_span[1]))
  if (!is.finite(safe_span) || safe_span <= 0) safe_span <- 1
  label_nudge <- max(safe_span * 0.018, 0.015)

  group_index <- match(as.character(summary_df$group), safe_group_levels)
  if (all(!is.finite(group_index))) return(p)

  safe_box_width <- suppressWarnings(as.numeric(box_width[1]))
  if (!is.finite(safe_box_width) || safe_box_width <= 0) safe_box_width <- 0.56
  safe_box_width <- min(1.0, max(0.22, safe_box_width))
  box_half_width <- min(0.45, max(0.09, safe_box_width * 0.38))
  safe_line_type <- if (line_type %in% c("solid", "dashed", "dotted", "dotdash", "longdash", "twodash")) line_type else "dashed"
  safe_line_width <- suppressWarnings(as.numeric(line_width[1]))
  if (!is.finite(safe_line_width) || safe_line_width <= 0) safe_line_width <- 0.62
  safe_line_width <- min(4, max(0.2, safe_line_width))
  safe_digits <- suppressWarnings(as.integer(value_digits[1]))
  if (!is.finite(safe_digits) || safe_digits < 1) safe_digits <- 3L
  safe_digits <- min(safe_digits, 6L)

  add_single_stat <- function(stat_col, is_enabled, stat_color, label_x_shift = 0) {
    if (!isTRUE(is_enabled)) return(invisible(NULL))
    if (!(stat_col %in% colnames(summary_df))) return(invisible(NULL))
    if (!is_valid_color_value(stat_color)) return(invisible(NULL))

    stat_values <- suppressWarnings(as.numeric(summary_df[[stat_col]]))
    keep <- is.finite(stat_values) & is.finite(group_index)
    if (!any(keep)) return(invisible(NULL))

    stat_values <- stat_values[keep]
    stat_x_idx <- as.numeric(group_index[keep])
    x_start <- stat_x_idx - box_half_width
    x_end <- stat_x_idx + box_half_width

    p <<- p + ggplot2::annotate(
      "segment",
      x = x_start,
      xend = x_end,
      y = stat_values,
      yend = stat_values,
      color = stat_color,
      linetype = safe_line_type,
      linewidth = safe_line_width,
      alpha = 0.95
    )
    legend_stat_key <- if (identical(stat_col, "ci_up")) "ci_high" else stat_col
    p$layers[[length(p$layers)]]$ngr_legend_keys <<- c(
      paste0("element::", legend_stat_key),
      paste0("element::stat_guides_", legend_stat_key)
    )

    if (isTRUE(show_values)) {
      stat_labels <- format(round(stat_values, safe_digits), nsmall = safe_digits)
      p <<- p + ggplot2::annotate(
        "text",
        x = stat_x_idx + label_x_shift,
        y = stat_values + label_nudge,
        label = stat_labels,
        color = stat_color,
        size = 3.0,
        hjust = 0.5,
        vjust = 0,
        fontface = "bold"
      )
    }

    invisible(NULL)
  }

  add_single_stat("mean", show_mean, mean_color, label_x_shift = -0.09)
  add_single_stat("median", show_median, median_color, label_x_shift = -0.03)
  add_single_stat("q1", show_q1, q1_color, label_x_shift = 0.03)
  add_single_stat("q3", show_q3, q3_color, label_x_shift = 0.09)
  add_single_stat("min", show_min, min_color, label_x_shift = -0.15)
  add_single_stat("max", show_max, max_color, label_x_shift = 0.15)
  add_single_stat("ci_low", show_ci_low, ci_low_color, label_x_shift = -0.15)
  add_single_stat("ci_up", show_ci_high, ci_high_color, label_x_shift = 0.15)

  p
}

get_level_color <- function(var_name, level_value) {
  factor_name <- trimws(as.character(var_name)[1])
  level_name <- trimws(as.character(level_value)[1])
  if (!nzchar(factor_name) || !nzchar(level_name)) return(NULL)

  level_key <- paste0("level::", factor_name, "::", level_name)
  candidate <- plot_colors_list[[level_key]]
  if (is.null(candidate)) return(NULL)

  color_text <- trimws(as.character(candidate)[1])
  if (!is_valid_color_value(color_text)) return(NULL)
  color_text
}

get_level_color_map <- function(var_name, levels, fallback_cols = NULL) {
  safe_levels <- as.character(levels)
  safe_levels <- safe_levels[!is.na(safe_levels)]
  safe_levels <- trimws(safe_levels)
  safe_levels <- safe_levels[nzchar(safe_levels)]
  safe_levels <- safe_levels[!duplicated(safe_levels)]
  if (length(safe_levels) == 0) {
    return(setNames(character(0), character(0)))
  }

  base_cols <- fallback_cols
  if (is.null(base_cols) || length(base_cols) == 0) {
    base_cols <- pick_cols(length(safe_levels))
  }
  base_cols <- rep(base_cols, length.out = length(safe_levels))
  names(base_cols) <- safe_levels

  for (i in seq_along(safe_levels)) {
    level_override <- get_level_color(var_name, safe_levels[i])
    if (!is.null(level_override)) {
      base_cols[i] <- level_override
    }
  }
  base_cols
}

# Set up default palette (for backward compatibility)
default_color_scheme <- get_plot_color("default", "set3")
palette_cfg <- get_palette(default_color_scheme)
palette_main <- palette_cfg$main
palette_accent <- palette_cfg$accent
palette_fill <- palette_cfg$fill

pick_cols <- function(n) {
  if (length(palette_fill) >= n) palette_fill[1:n] else rep(palette_fill, length.out = n)
}

# Helper for logging to mimic console echo
log_entry <- function(msg) {
  cat(paste0("> ", msg, "\n"), file = stderr())
}

sanitize_progress_field <- function(value) {
  text <- if (is.null(value) || length(value) == 0) "" else as.character(value[1])
  text <- gsub("[\r\n]+", " ", text, perl = TRUE)
  text <- gsub("\\|+", " ", text, perl = TRUE)
  trimws(text)
}

emit_progress <- function(percent, pass_label, test_label, path_label = "") {
  pct_num <- suppressWarnings(as.numeric(percent))
  if (length(pct_num) == 0 || !is.finite(pct_num[1])) pct_num <- 0
  pct <- max(0, min(100, round(pct_num[1])))
  pass <- sanitize_progress_field(pass_label)
  test <- sanitize_progress_field(test_label)
  path <- sanitize_progress_field(path_label)
  if (!nzchar(pass)) pass <- "Pass"
  if (!nzchar(test)) test <- "Step"
  cat(sprintf("PROGRESS|%d|%s|%s|%s\n", pct, pass, test, path), file = stderr())
}

# Helper function for univariate analysis
analyze_variable <- function(data_vector, var_name, output_dir = "/tmp") {
  clean_data <- data_vector[!is.na(data_vector)]
  n <- length(clean_data)
  
  if (n == 0) return(NULL)
  
  stats <- list(n = n)
  # Generate safe filename without external dependencies
  safe_var_name <- gsub("[^a-zA-Z0-9]", "", var_name)
  plot_path <- file.path(output_dir, paste0("plot_", safe_var_name, "_", as.numeric(Sys.time()), "_", sample(10000, 1), ".png"))
  
  tryCatch({
    ngr_open_png_with_svg(plot_path, width = 600, height = 400)
    
    # Get plot-specific palette for this variable
    var_palette_name <- get_plot_color(var_name, default_color_scheme)
    var_palette <- get_palette(var_palette_name)
    distribution_plot_key <- paste0("distribution_", tolower(trimws(as.character(var_name))))
    
    if (is.numeric(clean_data)) {
      # Numeric variable
      stats$type <- "numeric"
      stats$mean <- mean(clean_data)
      stats$median <- median(clean_data)
      stats$sd <- sd(clean_data)
      stats$iqr <- IQR(clean_data)
      stats$min <- min(clean_data)
      stats$max <- max(clean_data)

      label_cfg <- resolve_base_label_config(
        distribution_plot_key,
        default_title = paste("Distribution of", var_name),
        default_x = var_name,
        default_y = "Density"
      )
      
      # Histogram with density
      hist(
        clean_data,
        probability = TRUE,
        main = "",
        xlab = "",
        ylab = "",
        col = var_palette$main,
        border = "white"
      )
      lines(density(clean_data), col = var_palette$accent, lwd = 2)
      render_base_label_config(label_cfg, title_line = 1.2, x_line = 2.8, y_line = 3.0, caption_line = 4.4)
      
    } else {
      # Categorical variable
      stats$type <- "categorical"
      counts <- table(clean_data)
      props <- prop.table(counts)
      
      stats$counts <- as.list(counts)
      stats$percentages <- as.list(round(props * 100, 1))
      
      # Bar plot
      # Local pick_cols helper
      local_pick_cols <- function(n) {
        if (length(var_palette$fill) >= n) var_palette$fill[1:n] else rep(var_palette$fill, length.out = n)
      }
      
      fill_cols <- local_pick_cols(length(counts))
      label_cfg <- resolve_base_label_config(
        distribution_plot_key,
        default_title = paste("Distribution of", var_name),
        default_x = var_name,
        default_y = "Count"
      )
      barplot(
        counts,
        main = "",
        xlab = "",
        ylab = "",
        col = fill_cols,
        border = "white",
        las = 2
      )
      render_base_label_config(label_cfg, title_line = 1.2, x_line = 3.2, y_line = 3.4, caption_line = 4.8)
    }
    
    ngr_close_png_with_svg()
    stats$plot_path <- plot_path
    
  }, error = function(e) {
    stats$error <- e$message
    if (file.exists(plot_path)) file.remove(plot_path)
    stats$plot_path <- NULL
  })
  
  return(stats)
}

is_effectively_numeric <- function(vec, threshold = 0.85) {
  if (is.numeric(vec)) return(TRUE)
  vec_chr <- as.character(vec)
  vec_chr <- trimws(vec_chr)
  vec_chr <- vec_chr[!is.na(vec_chr) & vec_chr != ""]
  if (length(vec_chr) == 0) return(FALSE)
  converted <- suppressWarnings(as.numeric(vec_chr))
  ratio <- mean(is.finite(converted))
  is.finite(ratio) && ratio >= threshold
}

summarize_numeric_vector <- function(vec) {
  total_n <- length(vec)
  vec_num <- suppressWarnings(as.numeric(vec))
  valid <- vec_num[is.finite(vec_num)]
  n <- length(valid)
  missing_n <- total_n - n
  if (n == 0) {
    return(list(
      type = "numeric",
      n = 0,
      total_n = as.numeric(total_n),
      missing_n = as.numeric(missing_n)
    ))
  }
  q <- stats::quantile(valid, probs = c(0.25, 0.5, 0.75), na.rm = TRUE, names = FALSE, type = 7)
  list(
    type = "numeric",
    n = as.numeric(n),
    total_n = as.numeric(total_n),
    missing_n = as.numeric(missing_n),
    mean = as.numeric(mean(valid)),
    median = as.numeric(q[2]),
    sd = as.numeric(stats::sd(valid)),
    variance = as.numeric(stats::var(valid)),
    min = as.numeric(min(valid)),
    q1 = as.numeric(q[1]),
    q3 = as.numeric(q[3]),
    iqr = as.numeric(stats::IQR(valid, type = 7)),
    max = as.numeric(max(valid))
  )
}

summarize_categorical_vector <- function(vec, top_n = 8) {
  vec_chr <- as.character(vec)
  total_n <- length(vec_chr)
  vec_chr <- trimws(vec_chr)
  valid <- vec_chr[!is.na(vec_chr) & vec_chr != ""]
  n <- length(valid)
  missing_n <- total_n - n
  if (n == 0) {
    return(list(
      type = "categorical",
      n = 0,
      total_n = as.numeric(total_n),
      missing_n = as.numeric(missing_n),
      levels = 0,
      top_levels = list()
    ))
  }
  counts <- sort(table(valid), decreasing = TRUE)
  level_names <- names(counts)
  n_keep <- min(top_n, length(level_names))
  keep_levels <- level_names[seq_len(n_keep)]
  top_levels <- lapply(keep_levels, function(lvl) {
    cnt <- as.numeric(counts[[lvl]])
    list(
      level = lvl,
      count = cnt,
      percent = as.numeric((cnt / n) * 100)
    )
  })
  list(
    type = "categorical",
    n = as.numeric(n),
    total_n = as.numeric(total_n),
    missing_n = as.numeric(missing_n),
    levels = as.numeric(length(level_names)),
    mode = if (length(level_names) > 0) level_names[1] else NA_character_,
    mode_count = if (length(level_names) > 0) as.numeric(counts[[level_names[1]]]) else NA_real_,
    top_levels = top_levels
  )
}

summarize_numeric_pair <- function(x_vec, y_vec) {
  x_num <- suppressWarnings(as.numeric(x_vec))
  y_num <- suppressWarnings(as.numeric(y_vec))
  keep <- is.finite(x_num) & is.finite(y_num)
  x <- x_num[keep]
  y <- y_num[keep]
  n <- length(x)
  if (n < 2) {
    return(list(
      type = "numeric_numeric",
      n = as.numeric(n)
    ))
  }
  pearson <- suppressWarnings(stats::cor(x, y, method = "pearson"))
  spearman <- suppressWarnings(stats::cor(x, y, method = "spearman"))
  covariance <- suppressWarnings(stats::cov(x, y))
  slope <- NA_real_
  intercept <- NA_real_
  r_squared <- NA_real_
  if (is.finite(stats::sd(x)) && stats::sd(x) > 0) {
    lm_fit <- tryCatch(stats::lm(y ~ x), error = function(e) NULL)
    if (!is.null(lm_fit)) {
      coef_vals <- tryCatch(stats::coef(lm_fit), error = function(e) NULL)
      if (!is.null(coef_vals) && length(coef_vals) >= 2) {
        intercept <- as.numeric(coef_vals[[1]])
        slope <- as.numeric(coef_vals[[2]])
      }
      r_squared <- tryCatch(as.numeric(summary(lm_fit)$r.squared), error = function(e) NA_real_)
    }
  }
  list(
    type = "numeric_numeric",
    n = as.numeric(n),
    pearson = as.numeric(pearson),
    spearman = as.numeric(spearman),
    covariance = as.numeric(covariance),
    slope = as.numeric(slope),
    intercept = as.numeric(intercept),
    r_squared = as.numeric(r_squared)
  )
}

summarize_grouped_numeric_pair <- function(group_vec, value_vec, top_n_groups = 10) {
  groups <- as.character(group_vec)
  values <- suppressWarnings(as.numeric(value_vec))
  groups <- trimws(groups)
  keep <- !is.na(groups) & groups != "" & is.finite(values)
  groups <- groups[keep]
  values <- values[keep]
  n <- length(values)
  if (n == 0) {
    return(list(
      type = "categorical_numeric",
      n = 0,
      group_count = 0,
      groups = list()
    ))
  }
  counts <- sort(table(groups), decreasing = TRUE)
  all_levels <- names(counts)
  n_keep <- min(top_n_groups, length(all_levels))
  keep_levels <- all_levels[seq_len(n_keep)]
  groups_summary <- lapply(keep_levels, function(lvl) {
    vals <- values[groups == lvl]
    q <- stats::quantile(vals, probs = c(0.25, 0.5, 0.75), na.rm = TRUE, names = FALSE, type = 7)
    list(
      group = lvl,
      n = as.numeric(length(vals)),
      mean = as.numeric(mean(vals, na.rm = TRUE)),
      median = as.numeric(q[2]),
      sd = as.numeric(stats::sd(vals, na.rm = TRUE)),
      variance = as.numeric(stats::var(vals, na.rm = TRUE)),
      q1 = as.numeric(q[1]),
      q3 = as.numeric(q[3]),
      iqr = as.numeric(stats::IQR(vals, na.rm = TRUE, type = 7)),
      min = as.numeric(min(vals, na.rm = TRUE)),
      max = as.numeric(max(vals, na.rm = TRUE))
    )
  })
  list(
    type = "categorical_numeric",
    n = as.numeric(n),
    group_count = as.numeric(length(all_levels)),
    truncated = length(all_levels) > length(keep_levels),
    groups = groups_summary,
    overall = summarize_numeric_vector(values)
  )
}

summarize_contingency_pair <- function(x_vec, y_vec, max_levels = 10, max_pairs = 12) {
  x <- as.character(x_vec)
  y <- as.character(y_vec)
  x <- trimws(x)
  y <- trimws(y)
  keep <- !is.na(x) & !is.na(y) & x != "" & y != ""
  x <- x[keep]
  y <- y[keep]
  n <- length(x)
  if (n == 0) {
    return(list(
      type = "categorical_categorical",
      n = 0,
      row_levels = 0,
      col_levels = 0,
      contingency_table = list(
        table = list(),
        row_names = list(),
        col_names = list(),
        displayed_n = 0,
        total_n = 0,
        truncated = FALSE,
        other_count = 0
      ),
      top_x_levels = list(),
      top_y_levels = list(),
      top_pairs = list()
    ))
  }

  tbl <- table(x, y)
  row_totals <- sort(rowSums(tbl), decreasing = TRUE)
  col_totals <- sort(colSums(tbl), decreasing = TRUE)

  top_rows <- names(row_totals)[seq_len(min(max_levels, length(row_totals)))]
  top_cols <- names(col_totals)[seq_len(min(max_levels, length(col_totals)))]
  top_x_levels <- lapply(top_rows, function(lvl) {
    cnt <- as.numeric(row_totals[[lvl]])
    list(level = lvl, count = cnt, percent = as.numeric((cnt / n) * 100))
  })
  top_y_levels <- lapply(top_cols, function(lvl) {
    cnt <- as.numeric(col_totals[[lvl]])
    list(level = lvl, count = cnt, percent = as.numeric((cnt / n) * 100))
  })

  pair_df <- as.data.frame(tbl, stringsAsFactors = FALSE)
  colnames(pair_df) <- c("x_level", "y_level", "count")
  pair_df <- pair_df[pair_df$count > 0, , drop = FALSE]
  if (nrow(pair_df) > 0) {
    pair_df <- pair_df[order(pair_df$count, decreasing = TRUE), , drop = FALSE]
    pair_df <- utils::head(pair_df, max_pairs)
  }
  top_pairs <- lapply(seq_len(nrow(pair_df)), function(i) {
    row_i <- pair_df[i, ]
    list(
      x_level = as.character(row_i$x_level),
      y_level = as.character(row_i$y_level),
      count = as.numeric(row_i$count),
      percent = as.numeric((as.numeric(row_i$count) / n) * 100)
    )
  })

  displayed_tbl <- tbl[top_rows, top_cols, drop = FALSE]
  displayed_n <- as.numeric(sum(displayed_tbl))
  is_truncated <- nrow(tbl) > length(top_rows) || ncol(tbl) > length(top_cols)
  other_count <- if (isTRUE(is_truncated)) as.numeric(max(0, n - displayed_n)) else 0

  list(
    type = "categorical_categorical",
    n = as.numeric(n),
    row_levels = as.numeric(nrow(tbl)),
    col_levels = as.numeric(ncol(tbl)),
    contingency_table = list(
      table = unclass(as.matrix(displayed_tbl)),
      row_names = as.character(top_rows),
      col_names = as.character(top_cols),
      displayed_n = displayed_n,
      total_n = as.numeric(n),
      truncated = isTRUE(is_truncated),
      other_count = other_count
    ),
    top_x_levels = top_x_levels,
    top_y_levels = top_y_levels,
    top_pairs = top_pairs
  )
}

# Generate a single exploratory chart based on chart_type
plot_exploratory_chart <- function(data, chart_type, x_var, y_var = NULL, output_path) {
  chart_type <- tolower(chart_type)
  if (is.null(output_path) || output_path == "") stop("Output path is required.")

  var_palette <- get_palette(default_color_scheme)
  plot_labels_cfg <- to_plain_list(resolve_labels_for_plot("exploratory_chart_plot"))
  element_flag <- function(key, default = TRUE) {
    resolve_plot_element_flag(plot_labels_cfg, key, default)
  }
  exploratory_main_color <- get_custom_plot_color("exploratory_main_color", var_palette$main)
  exploratory_accent_color <- get_custom_plot_color("exploratory_accent_color", var_palette$accent)
  exploratory_border_color <- get_custom_plot_color("exploratory_border_color", "#ffffff")
  exploratory_label_color <- get_custom_plot_color("exploratory_label_color", "#0f172a")
  exploratory_line_color <- get_custom_plot_color("exploratory_line_color", exploratory_accent_color)
  exploratory_point_color <- get_custom_plot_color("exploratory_point_color", exploratory_main_color)
  exploratory_area_fill_color <- get_custom_plot_color("exploratory_area_fill_color", exploratory_main_color)
  exploratory_grid_color <- get_custom_plot_color("exploratory_grid_color", "#cbd5e1")
  exploratory_heatmap_low_color <- get_custom_plot_color("exploratory_heatmap_low_color", "#eef2ff")
  exploratory_heatmap_high_color <- get_custom_plot_color("exploratory_heatmap_high_color", exploratory_main_color)
  local_pick_cols <- function(n) {
    base_cols <- if (length(var_palette$fill) >= n) var_palette$fill[1:n] else rep(var_palette$fill, length.out = n)
    if (n >= 1) base_cols[1] <- exploratory_main_color
    if (n >= 2) base_cols[2] <- exploratory_accent_color
    base_cols
  }
  add_grid_toggle <- function(
    plot_obj,
    show_grid = TRUE,
    grid_color = "#cbd5e1",
    show_paper_grid = FALSE,
    show_dashed_grid = FALSE,
    show_dotted_grid = FALSE,
    show_x_grid_only = FALSE,
    show_y_grid_only = FALSE,
    force_white_background = FALSE
  ) {
    white_bg_theme <- if (isTRUE(force_white_background)) {
      ggplot2::theme(
        panel.background = ggplot2::element_rect(fill = "#ffffff", color = NA),
        plot.background = ggplot2::element_rect(fill = "#ffffff", color = NA)
      )
    } else {
      NULL
    }

    if (!isTRUE(show_grid)) {
      return(
        plot_obj +
          ggplot2::theme(
            panel.grid.major = ggplot2::element_blank(),
            panel.grid.minor = ggplot2::element_blank()
          ) +
          white_bg_theme
      )
    }
    safe_grid_color <- if (is_valid_color_value(grid_color)) grid_color else "#cbd5e1"
    safe_minor_color <- tryCatch(grDevices::adjustcolor(safe_grid_color, alpha.f = 0.58), error = function(e) safe_grid_color)
    grid_linetype <- if (isTRUE(show_dotted_grid)) "dotted" else if (isTRUE(show_dashed_grid)) "dashed" else "solid"
    minor_linetype <- if (isTRUE(show_dotted_grid) || isTRUE(show_dashed_grid)) "dotted" else "solid"

    if (!isTRUE(show_paper_grid)) {
      out <- plot_obj + ggplot2::theme(
        panel.grid.major = ggplot2::element_line(color = safe_grid_color, linewidth = 0.45, linetype = grid_linetype),
        panel.grid.minor = ggplot2::element_line(color = safe_minor_color, linewidth = 0.3, linetype = minor_linetype)
      ) + white_bg_theme
      if (isTRUE(show_x_grid_only) && !isTRUE(show_y_grid_only)) {
        out <- out + ggplot2::theme(
          panel.grid.major.y = ggplot2::element_blank(),
          panel.grid.minor.y = ggplot2::element_blank()
        )
      } else if (isTRUE(show_y_grid_only) && !isTRUE(show_x_grid_only)) {
        out <- out + ggplot2::theme(
          panel.grid.major.x = ggplot2::element_blank(),
          panel.grid.minor.x = ggplot2::element_blank()
        )
      }
      return(out)
    }
    paper_major_color <- tryCatch(grDevices::adjustcolor(safe_grid_color, alpha.f = 0.92), error = function(e) safe_grid_color)
    paper_minor_color <- tryCatch(grDevices::adjustcolor(safe_grid_color, alpha.f = 0.46), error = function(e) safe_minor_color)
    panel_fill <- if (isTRUE(force_white_background)) "#ffffff" else "#fffdf2"
    plot_fill <- if (isTRUE(force_white_background)) "#ffffff" else "#fffef8"
    panel_border <- if (isTRUE(force_white_background)) "#e2e8f0" else "#d8d2b6"
    out <- plot_obj + ggplot2::theme(
      panel.background = ggplot2::element_rect(fill = panel_fill, color = panel_border, linewidth = 0.45),
      plot.background = ggplot2::element_rect(fill = plot_fill, color = NA),
      panel.grid.major = ggplot2::element_line(color = safe_grid_color, linewidth = 0.45, linetype = grid_linetype),
      panel.grid.minor = ggplot2::element_line(color = safe_minor_color, linewidth = 0.3, linetype = minor_linetype),
      panel.grid.major.x = ggplot2::element_line(color = paper_major_color, linewidth = 0.45, linetype = grid_linetype),
      panel.grid.major.y = ggplot2::element_line(color = paper_major_color, linewidth = 0.45, linetype = grid_linetype),
      panel.grid.minor.x = ggplot2::element_line(color = paper_minor_color, linewidth = 0.27, linetype = minor_linetype),
      panel.grid.minor.y = ggplot2::element_line(color = paper_minor_color, linewidth = 0.27, linetype = minor_linetype),
      panel.border = ggplot2::element_rect(color = panel_border, fill = NA, linewidth = 0.45)
    )
    if (isTRUE(show_x_grid_only) && !isTRUE(show_y_grid_only)) {
      out <- out + ggplot2::theme(
        panel.grid.major.y = ggplot2::element_blank(),
        panel.grid.minor.y = ggplot2::element_blank()
      )
    } else if (isTRUE(show_y_grid_only) && !isTRUE(show_x_grid_only)) {
      out <- out + ggplot2::theme(
        panel.grid.major.x = ggplot2::element_blank(),
        panel.grid.minor.x = ggplot2::element_blank()
      )
    }
    out
  }
  add_legend_toggle <- function(plot_obj, show_legend = TRUE) {
    if (isTRUE(show_legend)) return(plot_obj)
    plot_obj + ggplot2::theme(
      legend.position = "none"
    )
  }
  is_interval_like_axis_label <- function(label_value) {
    label_text <- trimws(as.character(label_value))
    if (!nzchar(label_text)) return(FALSE)
    grepl(
      "^\\s*[\\[(]\\s*[-+]?\\d*\\.?\\d+(?:[eE][-+]?\\d+)?\\s*,\\s*[-+]?\\d*\\.?\\d+(?:[eE][-+]?\\d+)?\\s*[\\])]\\s*$",
      label_text,
      perl = TRUE
    )
  }
  format_interval_axis_labels <- function(label_values, show_short_names = FALSE, hide_values = FALSE, prefix = "Int") {
    labels_chr <- as.character(label_values)
    if (length(labels_chr) == 0) return(character(0))
    interval_mask <- vapply(labels_chr, is_interval_like_axis_label, logical(1))
    if (!any(interval_mask)) return(labels_chr)
    if (!isTRUE(show_short_names) && !isTRUE(hide_values)) return(labels_chr)

    formatted <- labels_chr
    interval_alias <- paste0(prefix, seq_len(sum(interval_mask)))
    if (isTRUE(hide_values)) {
      formatted[interval_mask] <- interval_alias
    } else {
      formatted[interval_mask] <- paste0(labels_chr[interval_mask], "\n", interval_alias)
    }
    formatted
  }

  # Helpers
  to_numeric <- function(v) {
    if (is.numeric(v)) return(v)
    suppressWarnings(as.numeric(as.character(v)))
  }
  prep_cat_counts <- function(vec, max_cats = 15) {
    cats <- as.character(vec)
    tab <- sort(table(cats), decreasing = TRUE)
    if (length(tab) > max_cats) {
      top <- tab[1:max_cats]
      other <- sum(tab[(max_cats + 1):length(tab)])
      tab <- c(top, Other = other)
    }
    data.frame(category = names(tab), count = as.numeric(tab))
  }
  limit_categories <- function(vec, max_cats = 10) {
    cats <- as.character(vec)
    tab <- sort(table(cats), decreasing = TRUE)
    if (length(tab) > max_cats) {
      keep <- names(tab)[1:max_cats]
      cats[!(cats %in% keep)] <- "Other"
    }
    cats
  }
  summarize_numeric_for_overlay <- function(vec) {
    vals <- suppressWarnings(as.numeric(vec))
    vals <- vals[is.finite(vals)]
    if (length(vals) == 0) return(NULL)
    q <- stats::quantile(vals, probs = c(0.25, 0.5, 0.75), na.rm = TRUE, names = FALSE, type = 7)
    list(
      n = as.numeric(length(vals)),
      mean = as.numeric(mean(vals, na.rm = TRUE)),
      median = as.numeric(q[2]),
      sd = as.numeric(stats::sd(vals, na.rm = TRUE)),
      variance = as.numeric(stats::var(vals, na.rm = TRUE)),
      q1 = as.numeric(q[1]),
      q3 = as.numeric(q[3]),
      iqr = as.numeric(stats::IQR(vals, na.rm = TRUE, type = 7)),
      min = as.numeric(min(vals, na.rm = TRUE)),
      max = as.numeric(max(vals, na.rm = TRUE))
    )
  }
  fmt_overlay_num <- function(v, digits = 3) {
    if (is.null(v) || length(v) == 0) return("N/A")
    num <- suppressWarnings(as.numeric(v[1]))
    if (length(num) == 0 || !is.finite(num)) return("N/A")
    format(round(num, digits), nsmall = digits)
  }
  fmt_overlay_p <- function(v, digits = 4) {
    if (is.null(v) || length(v) == 0) return("N/A")
    num <- suppressWarnings(as.numeric(v[1]))
    if (length(num) == 0 || !is.finite(num)) return("N/A")
    if (num < 0.001) return("< 0.001")
    format(round(num, digits), nsmall = digits)
  }
  safe_overlay_text <- function(v, fallback = "N/A") {
    txt <- trimws(as.character(v[1]))
    if (length(txt) == 0 || is.na(txt) || txt == "") return(fallback)
    txt
  }
  add_numeric_reference_layers <- function(
    plot_obj,
    stats_payload,
    orientation = "x",
    show_mean_label = FALSE,
    show_median_label = FALSE,
    show_q1_label = FALSE,
    show_q3_label = FALSE,
    show_min_label = FALSE,
    show_max_label = FALSE,
    show_stats_panel = FALSE,
    show_values = TRUE
  ) {
    if (is.null(stats_payload) || !is.list(stats_payload)) return(plot_obj)

    stat_specs <- list(
      list(key = "mean", show = isTRUE(show_mean_label), value = stats_payload$mean, color = "#2563eb", label = "Mean"),
      list(key = "median", show = isTRUE(show_median_label), value = stats_payload$median, color = "#0f766e", label = "Median"),
      list(key = "q1", show = isTRUE(show_q1_label), value = stats_payload$q1, color = "#7c3aed", label = "Q1"),
      list(key = "q3", show = isTRUE(show_q3_label), value = stats_payload$q3, color = "#7c3aed", label = "Q3"),
      list(key = "min", show = isTRUE(show_min_label), value = stats_payload$min, color = "#b45309", label = "Min"),
      list(key = "max", show = isTRUE(show_max_label), value = stats_payload$max, color = "#b45309", label = "Max")
    )

    label_idx <- 0
    for (spec in stat_specs) {
      if (!isTRUE(spec$show) || !is.finite(spec$value)) next
      label_idx <- label_idx + 1
      value_label <- paste0(spec$label, ": ", fmt_overlay_num(spec$value, 3))
      if (orientation == "y") {
        plot_obj <- plot_obj + ggplot2::geom_hline(
          yintercept = spec$value,
          color = spec$color,
          linetype = "longdash",
          linewidth = 0.58,
          alpha = 0.95
        )
        if (isTRUE(show_values)) {
          plot_obj <- plot_obj + ggplot2::annotate(
            "label",
            x = Inf,
            y = spec$value,
            label = value_label,
            hjust = 1.02 + (label_idx - 1) * 0.11,
            vjust = 0.5,
            size = 3.0,
            label.size = 0.12,
            fill = "#ffffffee",
            color = spec$color
          )
        }
      } else {
        plot_obj <- plot_obj + ggplot2::geom_vline(
          xintercept = spec$value,
          color = spec$color,
          linetype = "longdash",
          linewidth = 0.58,
          alpha = 0.95
        )
        if (isTRUE(show_values)) {
          plot_obj <- plot_obj + ggplot2::annotate(
            "label",
            x = spec$value,
            y = Inf,
            label = value_label,
            vjust = 1.2 + (label_idx - 1) * 0.82,
            size = 3.0,
            label.size = 0.12,
            fill = "#ffffffee",
            color = spec$color
          )
        }
      }
    }

    if (isTRUE(show_stats_panel)) {
      stat_lines <- c(
        paste0("N: ", fmt_overlay_num(stats_payload$n, 0)),
        paste0("Mean: ", fmt_overlay_num(stats_payload$mean, 3)),
        paste0("Median: ", fmt_overlay_num(stats_payload$median, 3)),
        paste0("SD: ", fmt_overlay_num(stats_payload$sd, 3)),
        paste0("Variance: ", fmt_overlay_num(stats_payload$variance, 3)),
        paste0("Q1: ", fmt_overlay_num(stats_payload$q1, 3)),
        paste0("Q3: ", fmt_overlay_num(stats_payload$q3, 3)),
        paste0("IQR: ", fmt_overlay_num(stats_payload$iqr, 3)),
        paste0("Min: ", fmt_overlay_num(stats_payload$min, 3)),
        paste0("Max: ", fmt_overlay_num(stats_payload$max, 3))
      )
      plot_obj <- plot_obj + ggplot2::annotate(
        "label",
        x = -Inf,
        y = Inf,
        label = paste(stat_lines, collapse = "\n"),
        hjust = 0.02,
        vjust = 1.04,
        size = 2.9,
        label.size = 0.16,
        fill = "#fffef4",
        color = "#334155"
      )
    }

    plot_obj
  }
  add_result_values_panel <- function(
    plot_obj,
    lines,
    anchor = "top_left"
  ) {
    if (is.null(plot_obj)) return(plot_obj)
    panel_lines <- trimws(as.character(lines))
    panel_lines <- panel_lines[!is.na(panel_lines) & panel_lines != ""]
    if (length(panel_lines) == 0) return(plot_obj)

    use_top_right <- identical(anchor, "top_right")
    x_pos <- if (use_top_right) Inf else -Inf
    y_pos <- Inf
    hjust <- if (use_top_right) 1.02 else 0.02
    vjust <- 1.04

    plot_obj + ggplot2::annotate(
      "label",
      x = x_pos,
      y = y_pos,
      label = paste(panel_lines, collapse = "\n"),
      hjust = hjust,
      vjust = vjust,
      size = 2.9,
      label.size = 0.16,
      lineheight = 1.03,
      fill = "#fffef4",
      color = "#334155"
    )
  }
  build_numeric_vector_panel_lines <- function(summary_payload) {
    payload <- to_plain_list(summary_payload)
    if (length(payload) == 0) return(character(0))
    c(
      paste0("N: ", fmt_overlay_num(payload$n, 0)),
      paste0("Missing: ", fmt_overlay_num(payload$missing_n, 0)),
      paste0("Mean: ", fmt_overlay_num(payload$mean, 3)),
      paste0("Median: ", fmt_overlay_num(payload$median, 3)),
      paste0("SD: ", fmt_overlay_num(payload$sd, 3)),
      paste0("IQR: ", fmt_overlay_num(payload$iqr, 3)),
      paste0("Min: ", fmt_overlay_num(payload$min, 3)),
      paste0("Max: ", fmt_overlay_num(payload$max, 3))
    )
  }
  build_categorical_panel_lines <- function(summary_payload) {
    payload <- to_plain_list(summary_payload)
    if (length(payload) == 0) return(character(0))
    n <- suppressWarnings(as.numeric(payload$n[1]))
    mode_count <- suppressWarnings(as.numeric(payload$mode_count[1]))
    mode_pct <- if (is.finite(mode_count) && is.finite(n) && n > 0) (mode_count / n) * 100 else NA_real_
    lines <- c(
      paste0("N: ", fmt_overlay_num(payload$n, 0)),
      paste0("Missing: ", fmt_overlay_num(payload$missing_n, 0)),
      paste0("Levels: ", fmt_overlay_num(payload$levels, 0)),
      paste0("Mode: ", safe_overlay_text(payload$mode), " (", fmt_overlay_num(mode_count, 0), ", ", fmt_overlay_num(mode_pct, 1), "%)")
    )
    top_levels <- if (is.list(payload$top_levels)) payload$top_levels else list()
    if (length(top_levels) > 0) {
      top1 <- to_plain_list(top_levels[[1]])
      lines <- c(
        lines,
        paste0(
          "Top 1: ",
          safe_overlay_text(top1$level),
          " (",
          fmt_overlay_num(top1$count, 0),
          ", ",
          fmt_overlay_num(top1$percent, 1),
          "%)"
        )
      )
    }
    lines
  }
  build_numeric_pair_panel_lines <- function(summary_payload, include_model = TRUE) {
    payload <- to_plain_list(summary_payload)
    if (length(payload) == 0) return(character(0))
    lines <- c(
      paste0("Pairs: ", fmt_overlay_num(payload$n, 0)),
      paste0("Pearson r: ", fmt_overlay_num(payload$pearson, 3)),
      paste0("Spearman rho: ", fmt_overlay_num(payload$spearman, 3))
    )
    if (isTRUE(include_model)) {
      lines <- c(
        lines,
        paste0("Slope: ", fmt_overlay_num(payload$slope, 3)),
        paste0("R^2: ", fmt_overlay_num(payload$r_squared, 3))
      )
    }
    lines
  }
  build_grouped_numeric_panel_lines <- function(summary_payload) {
    payload <- to_plain_list(summary_payload)
    if (length(payload) == 0) return(character(0))
    overall <- to_plain_list(payload$overall)
    lines <- c(
      paste0("N: ", fmt_overlay_num(payload$n, 0)),
      paste0("Groups: ", fmt_overlay_num(payload$group_count, 0)),
      paste0("Overall mean: ", fmt_overlay_num(overall$mean, 3)),
      paste0("Overall SD: ", fmt_overlay_num(overall$sd, 3))
    )
    groups <- if (is.list(payload$groups)) payload$groups else list()
    if (length(groups) > 0) {
      max_groups <- min(length(groups), 8)
      group_lines <- vapply(seq_len(max_groups), function(i) {
        grp <- to_plain_list(groups[[i]])
        paste0(
          safe_overlay_text(grp$group),
          ": n=",
          fmt_overlay_num(grp$n, 0),
          ", mean=",
          fmt_overlay_num(grp$mean, 3),
          ", median=",
          fmt_overlay_num(grp$median, 3)
        )
      }, character(1))
      lines <- c(lines, group_lines)
      if (isTRUE(payload$truncated) || length(groups) > max_groups) {
        lines <- c(lines, paste0("... +", max(0, length(groups) - max_groups), " more groups"))
      }
    }
    lines
  }
  build_contingency_panel_lines <- function(summary_payload) {
    payload <- to_plain_list(summary_payload)
    if (length(payload) == 0) return(character(0))
    contingency_payload <- to_plain_list(payload$contingency_table)
    lines <- c(
      paste0("Pairs: ", fmt_overlay_num(payload$n, 0)),
      paste0("Levels: ", fmt_overlay_num(payload$row_levels, 0), " x ", fmt_overlay_num(payload$col_levels, 0))
    )
    if (isTRUE(contingency_payload$truncated)) {
      lines <- c(
        lines,
        paste0(
          "Displayed N: ",
          fmt_overlay_num(contingency_payload$displayed_n, 0),
          "/",
          fmt_overlay_num(contingency_payload$total_n, 0)
        )
      )
    }
    top_pairs <- if (is.list(payload$top_pairs)) payload$top_pairs else list()
    if (length(top_pairs) > 0) {
      top1 <- to_plain_list(top_pairs[[1]])
      lines <- c(
        lines,
        paste0(
          "Top cell: ",
          safe_overlay_text(top1$x_level),
          " x ",
          safe_overlay_text(top1$y_level),
          " (",
          fmt_overlay_num(top1$count, 0),
          ", ",
          fmt_overlay_num(top1$percent, 1),
          "%)"
        )
      )
    }
    lines
  }

  # Stem-and-leaf is text-based; render to image directly
  if (chart_type == "stem") {
    show_stem_text <- element_flag("show_stem_text", TRUE)
    show_result_values_panel <- element_flag("show_result_values_panel", FALSE)
    x_raw <- data[[x_var]]
    x_num <- to_numeric(x_raw)
    if (all(is.na(x_num))) stop("Stem-and-leaf requires numeric data.")
    x_num <- x_num[!is.na(x_num)]
    stem_summary <- summarize_numeric_vector(x_num)
    if (length(x_num) > 200) x_num <- x_num[1:200]
    stem_lines <- capture.output(stem(x_num))
    label_cfg <- resolve_base_label_config(
      "exploratory_chart_plot",
      default_title = paste("Stem-and-Leaf Plot:", x_var),
      default_x = "",
      default_y = ""
    )
    ngr_open_png_with_svg(output_path, width = 800, height = 500)
    par(mar = c(2.2, 2.2, 3.5, 2.2))
    plot.new()
    if (isTRUE(show_stem_text)) {
      text(x = 0, y = 1, labels = stem_lines[1], adj = c(0, 1), family = "mono", cex = 0.9, col = exploratory_label_color)
      if (length(stem_lines) > 1) {
        for (i in 2:length(stem_lines)) {
          text(x = 0, y = 1 - (i - 1) * 0.05, labels = stem_lines[i], adj = c(0, 1), family = "mono", cex = 0.9, col = exploratory_label_color)
        }
      }
    } else {
      text(
        x = 0.5,
        y = 0.52,
        labels = "Stem text layer hidden.\nEnable 'Show Stem Text' in Plot Elements.",
        cex = 0.95,
        col = "#475569"
      )
    }
    if (isTRUE(show_result_values_panel)) {
      panel_lines <- build_numeric_vector_panel_lines(stem_summary)
      panel_lines <- panel_lines[seq_len(min(length(panel_lines), 6))]
      if (length(panel_lines) > 0) {
        text(
          x = 1,
          y = 1,
          labels = paste(panel_lines, collapse = "\n"),
          adj = c(1, 1),
          cex = 0.72,
          col = "#334155"
        )
      }
    }
    render_base_label_config(label_cfg, title_line = 1.2, x_line = 2.8, y_line = 2.8, caption_line = 4.2)
    ngr_close_png_with_svg()
    return(invisible(TRUE))
  }

  if (!isTRUE(load_or_install_system_package("ggplot2"))) {
    stop("ggplot2 package required for exploratory charts.")
  }
  library(ggplot2)

  if (chart_type %in% c("bar", "pie", "pareto")) {
    show_bars <- element_flag("show_bars", TRUE)
    show_slices <- element_flag("show_slices", TRUE)
    show_value_labels <- element_flag("show_value_labels", chart_type == "pie")
    show_percentage_labels <- element_flag("show_percentage_labels", chart_type == "pie")
    show_legend <- element_flag("show_legend", TRUE)
    show_result_values_panel <- element_flag("show_result_values_panel", FALSE)
    show_grid <- element_flag("show_grid", TRUE)
    show_paper_grid <- element_flag("show_paper_grid", FALSE)
    show_dashed_grid <- element_flag("show_dashed_grid", FALSE)
    show_dotted_grid <- element_flag("show_dotted_grid", FALSE)
    show_x_grid_only <- element_flag("show_x_grid_only", FALSE)
    show_y_grid_only <- element_flag("show_y_grid_only", FALSE)
    show_cumulative_line <- element_flag("show_cumulative_line", TRUE)
    show_cumulative_points <- element_flag("show_cumulative_points", TRUE)

    df <- prep_cat_counts(data[[x_var]])
    if (nrow(df) == 0) stop("No categorical data available.")
    df$category <- as.character(df$category)
    total_count <- sum(df$count)
    if (!is.finite(total_count) || total_count <= 0) total_count <- 1
    df$percent <- (df$count / total_count) * 100
    df$percent_text <- paste0(format(round(df$percent, 1), trim = TRUE), "%")
    df$count_text <- as.character(df$count)
    df$label_text <- if (isTRUE(show_percentage_labels)) {
      paste0(df$count_text, " (", df$percent_text, ")")
    } else {
      df$count_text
    }
    df$pie_label_text <- if (isTRUE(show_percentage_labels)) {
      paste0(df$percent_text, " (", df$count_text, ")")
    } else {
      df$count_text
    }
    categorical_panel_lines <- if (isTRUE(show_result_values_panel)) {
      build_categorical_panel_lines(summarize_categorical_vector(data[[x_var]]))
    } else {
      character(0)
    }
    category_fill_values <- get_level_color_map(
      x_var,
      df$category,
      local_pick_cols(nrow(df))
    )

    if (chart_type == "bar") {
      p <- ggplot(df, aes(x = reorder(category, count), y = count, fill = category)) +
        labs(title = paste("Bar Chart of", x_var), x = x_var, y = "Count") +
        scale_fill_manual(values = category_fill_values, drop = FALSE) +
        theme_minimal()
      if (isTRUE(show_bars)) {
        p <- p + geom_col(color = exploratory_border_color, linewidth = 0.28, show.legend = FALSE)
      }
      if (isTRUE(show_value_labels)) {
        p <- p + geom_text(aes(label = label_text), hjust = -0.05, color = exploratory_label_color, size = 3.1)
      }
      p <- p +
        coord_flip() +
        labs(title = paste("Bar Chart of", x_var), x = x_var, y = "Count") +
        scale_y_continuous(expand = expansion(mult = c(0, 0.08)))
      p <- add_grid_toggle(
        p,
        show_grid = show_grid,
        grid_color = exploratory_grid_color,
        show_paper_grid = show_paper_grid,
        show_dashed_grid = show_dashed_grid,
        show_dotted_grid = show_dotted_grid,
        show_x_grid_only = show_x_grid_only,
        show_y_grid_only = show_y_grid_only,
        force_white_background = TRUE
      )
    } else if (chart_type == "pie") {
      p <- ggplot(df, aes(x = "", y = count, fill = category)) +
        labs(title = paste("Pie Chart of", x_var), x = NULL, y = NULL) +
        theme_void() +
        theme(legend.position = "right")
      if (isTRUE(show_slices)) {
        p <- p + geom_col(width = 1, color = exploratory_border_color, linewidth = 0.24)
      }
      if (isTRUE(show_value_labels)) {
        p <- p + geom_text(aes(label = pie_label_text), position = position_stack(vjust = 0.5), size = 3.1, color = exploratory_label_color)
      }
      p <- p +
        coord_polar("y", start = 0) +
        scale_fill_manual(values = local_pick_cols(nrow(df))) +
        labs(title = paste("Pie Chart of", x_var), x = NULL, y = NULL) +
        theme(
          panel.background = element_rect(fill = "#ffffff", color = NA),
          plot.background = element_rect(fill = "#ffffff", color = NA)
        )
      p <- add_legend_toggle(p, show_legend = show_legend)
    } else {
      df <- df[order(-df$count), ]
      df$cum_pct <- cumsum(df$count) / sum(df$count) * 100
      max_count <- max(df$count)
      p <- ggplot(df, aes(x = factor(category, levels = category), fill = category)) +
        labs(title = paste("Pareto Chart of", x_var), x = x_var, y = "Count") +
        scale_fill_manual(values = category_fill_values, drop = FALSE) +
        theme_minimal()
      if (isTRUE(show_bars)) {
        p <- p + geom_col(color = exploratory_border_color, linewidth = 0.28, show.legend = FALSE)
      }
      if (isTRUE(show_cumulative_line)) {
        p <- p + geom_line(aes(y = cum_pct * max_count / 100, group = 1), color = exploratory_line_color, linewidth = 1)
      }
      if (isTRUE(show_cumulative_points)) {
        p <- p + geom_point(aes(y = cum_pct * max_count / 100), color = exploratory_point_color, size = 2)
      }
      if (isTRUE(show_value_labels)) {
        p <- p + geom_text(aes(y = count, label = label_text), hjust = -0.05, color = exploratory_label_color, size = 3.0)
      }
      p <- p +
        scale_y_continuous(sec.axis = sec_axis(~ . / max_count * 100, name = "Cumulative %")) +
        coord_flip() +
        labs(title = paste("Pareto Chart of", x_var), x = x_var, y = "Count")
      p <- add_grid_toggle(
        p,
        show_grid = show_grid,
        grid_color = exploratory_grid_color,
        show_paper_grid = show_paper_grid,
        show_dashed_grid = show_dashed_grid,
        show_dotted_grid = show_dotted_grid,
        show_x_grid_only = show_x_grid_only,
        show_y_grid_only = show_y_grid_only,
        force_white_background = TRUE
      )
    }

    if (isTRUE(show_result_values_panel) && length(categorical_panel_lines) > 0) {
      if (chart_type == "pie") {
        compact_lines <- categorical_panel_lines[seq_len(min(length(categorical_panel_lines), 3))]
        p <- p + labs(subtitle = paste(compact_lines, collapse = " | ")) +
          theme(plot.subtitle = element_text(size = 9.1, color = "#475569", hjust = 0.5))
      } else {
        p <- add_result_values_panel(p, categorical_panel_lines, anchor = "top_left")
      }
    }

    custom_ggsave(output_path, plot = p, plot_key = "exploratory_chart_plot", width = 7, height = 4.5, dpi = 200)
    return(invisible(TRUE))
  }

  # Numeric single-variable charts
  if (chart_type %in% c("histogram", "box", "density", "frequency_polygon")) {
    show_grid <- element_flag("show_grid", TRUE)
    show_paper_grid <- element_flag("show_paper_grid", FALSE)
    show_dashed_grid <- element_flag("show_dashed_grid", FALSE)
    show_dotted_grid <- element_flag("show_dotted_grid", FALSE)
    show_x_grid_only <- element_flag("show_x_grid_only", FALSE)
    show_y_grid_only <- element_flag("show_y_grid_only", FALSE)
    show_histogram <- element_flag("show_histogram", TRUE)
    show_density <- element_flag("show_density", FALSE)
    show_rug <- element_flag("show_rug", FALSE)
    show_box <- element_flag("show_box", TRUE)
    show_jitter_points <- element_flag("show_jitter_points", FALSE)
    show_density_fill <- element_flag("show_density_fill", TRUE)
    show_density_line <- element_flag("show_density_line", TRUE)
    show_frequency_line <- element_flag("show_frequency_line", TRUE)
    show_frequency_points <- element_flag("show_frequency_points", FALSE)
    show_mean_label <- element_flag("show_mean_label", FALSE)
    show_median_label <- element_flag("show_median_label", FALSE)
    show_q1_label <- element_flag("show_q1_label", FALSE)
    show_q3_label <- element_flag("show_q3_label", FALSE)
    show_min_label <- element_flag("show_min_label", FALSE)
    show_max_label <- element_flag("show_max_label", FALSE)
    show_result_values_panel <- element_flag("show_result_values_panel", FALSE)
    show_stats_panel <- element_flag("show_stats_panel", FALSE) || isTRUE(show_result_values_panel)

    x_raw <- data[[x_var]]
    x_num <- to_numeric(x_raw)
    if (all(is.na(x_num))) stop("Selected variable must be numeric for this chart.")
    df <- data.frame(value = x_num)
    df <- df[!is.na(df$value), , drop = FALSE]
    numeric_overlay_stats <- summarize_numeric_for_overlay(df$value)

    if (chart_type == "histogram") {
      p <- ggplot(df, aes(x = value)) +
        labs(title = paste("Histogram of", x_var), x = x_var, y = "Count") +
        theme_minimal()
      if (isTRUE(show_histogram)) {
        p <- p + geom_histogram(bins = 30, fill = exploratory_main_color, color = exploratory_border_color, alpha = 0.88)
      }
      if (isTRUE(show_density)) {
        p <- p + geom_density(aes(y = after_stat(count)), color = exploratory_line_color, linewidth = 1.1, alpha = 0.95)
      }
      if (isTRUE(show_rug)) {
        p <- p + geom_rug(sides = "b", alpha = 0.22, color = exploratory_point_color)
      }
      p <- add_grid_toggle(
        p,
        show_grid = show_grid,
        grid_color = exploratory_grid_color,
        show_paper_grid = show_paper_grid,
        show_dashed_grid = show_dashed_grid,
        show_dotted_grid = show_dotted_grid,
        show_x_grid_only = show_x_grid_only,
        show_y_grid_only = show_y_grid_only
      )
      p <- add_numeric_reference_layers(
        p,
        stats_payload = numeric_overlay_stats,
        orientation = "x",
        show_mean_label = show_mean_label,
        show_median_label = show_median_label,
        show_q1_label = show_q1_label,
        show_q3_label = show_q3_label,
        show_min_label = show_min_label,
        show_max_label = show_max_label,
        show_stats_panel = show_stats_panel,
        show_values = show_result_values_panel
      )
    } else if (chart_type == "box") {
      p <- ggplot(df, aes(x = "", y = value)) +
        labs(title = paste("Box Plot of", x_var), x = NULL, y = x_var) +
        theme_minimal() +
        theme(axis.text.x = element_blank(), axis.ticks.x = element_blank())
      if (isTRUE(show_box)) {
        p <- p + geom_boxplot(fill = exploratory_main_color, color = exploratory_border_color, outlier.alpha = 0.28)
      }
      if (isTRUE(show_jitter_points)) {
        p <- p + geom_jitter(
          position = stable_jitter_position(width = 0.12, height = 0, seed = 202603024L),
          alpha = 0.45,
          color = exploratory_point_color,
          size = 1.3
        )
      }
      p <- add_grid_toggle(
        p,
        show_grid = show_grid,
        grid_color = exploratory_grid_color,
        show_paper_grid = show_paper_grid,
        show_dashed_grid = show_dashed_grid,
        show_dotted_grid = show_dotted_grid,
        show_x_grid_only = show_x_grid_only,
        show_y_grid_only = show_y_grid_only
      )
      p <- add_numeric_reference_layers(
        p,
        stats_payload = numeric_overlay_stats,
        orientation = "y",
        show_mean_label = show_mean_label,
        show_median_label = show_median_label,
        show_q1_label = show_q1_label,
        show_q3_label = show_q3_label,
        show_min_label = show_min_label,
        show_max_label = show_max_label,
        show_stats_panel = show_stats_panel,
        show_values = show_result_values_panel
      )
    } else if (chart_type == "density") {
      p <- ggplot(df, aes(x = value)) +
        labs(title = paste("Density Plot of", x_var), x = x_var, y = "Density") +
        theme_minimal()
      if (isTRUE(show_density_fill) || isTRUE(show_density_line)) {
        p <- p + geom_density(
          fill = if (isTRUE(show_density_fill)) exploratory_area_fill_color else NA,
          alpha = if (isTRUE(show_density_fill)) 0.35 else 0,
          color = if (isTRUE(show_density_line)) exploratory_line_color else NA,
          linewidth = if (isTRUE(show_density_line)) 1.0 else 0
        )
      }
      if (isTRUE(show_rug)) {
        p <- p + geom_rug(sides = "b", alpha = 0.24, color = exploratory_point_color)
      }
      p <- add_grid_toggle(
        p,
        show_grid = show_grid,
        grid_color = exploratory_grid_color,
        show_paper_grid = show_paper_grid,
        show_dashed_grid = show_dashed_grid,
        show_dotted_grid = show_dotted_grid,
        show_x_grid_only = show_x_grid_only,
        show_y_grid_only = show_y_grid_only
      )
      p <- add_numeric_reference_layers(
        p,
        stats_payload = numeric_overlay_stats,
        orientation = "x",
        show_mean_label = show_mean_label,
        show_median_label = show_median_label,
        show_q1_label = show_q1_label,
        show_q3_label = show_q3_label,
        show_min_label = show_min_label,
        show_max_label = show_max_label,
        show_stats_panel = show_stats_panel,
        show_values = show_result_values_panel
      )
    } else if (chart_type == "frequency_polygon") {
      p <- ggplot(df, aes(x = value)) +
        labs(title = paste("Frequency Polygon of", x_var), x = x_var, y = "Count") +
        theme_minimal()
      if (isTRUE(show_frequency_line)) {
        p <- p + geom_freqpoly(bins = 30, color = exploratory_line_color, linewidth = 1.1)
      }
      if (isTRUE(show_frequency_points)) {
        p <- p + stat_bin(
          aes(y = after_stat(count)),
          bins = 30,
          geom = "point",
          color = exploratory_point_color,
          size = 1.8
        )
      }
      p <- add_grid_toggle(
        p,
        show_grid = show_grid,
        grid_color = exploratory_grid_color,
        show_paper_grid = show_paper_grid,
        show_dashed_grid = show_dashed_grid,
        show_dotted_grid = show_dotted_grid,
        show_x_grid_only = show_x_grid_only,
        show_y_grid_only = show_y_grid_only
      )
      p <- add_numeric_reference_layers(
        p,
        stats_payload = numeric_overlay_stats,
        orientation = "x",
        show_mean_label = show_mean_label,
        show_median_label = show_median_label,
        show_q1_label = show_q1_label,
        show_q3_label = show_q3_label,
        show_min_label = show_min_label,
        show_max_label = show_max_label,
        show_stats_panel = show_stats_panel,
        show_values = show_result_values_panel
      )
    }

    custom_ggsave(output_path, plot = p, plot_key = "exploratory_chart_plot", width = 6, height = 4, dpi = 200)
    return(invisible(TRUE))
  }

  # Dot plot (numeric or categorical)
  if (chart_type == "dot") {
    show_dots <- element_flag("show_dots", TRUE)
    show_value_labels <- element_flag("show_value_labels", FALSE)
    show_percentage_labels <- element_flag("show_percentage_labels", FALSE)
    show_result_values_panel <- element_flag("show_result_values_panel", FALSE)
    show_grid <- element_flag("show_grid", TRUE)
    show_paper_grid <- element_flag("show_paper_grid", FALSE)
    show_dashed_grid <- element_flag("show_dashed_grid", FALSE)
    show_dotted_grid <- element_flag("show_dotted_grid", FALSE)
    show_x_grid_only <- element_flag("show_x_grid_only", FALSE)
    show_y_grid_only <- element_flag("show_y_grid_only", FALSE)
    show_mean_label <- element_flag("show_mean_label", FALSE)
    show_median_label <- element_flag("show_median_label", FALSE)
    show_q1_label <- element_flag("show_q1_label", FALSE)
    show_q3_label <- element_flag("show_q3_label", FALSE)
    show_min_label <- element_flag("show_min_label", FALSE)
    show_max_label <- element_flag("show_max_label", FALSE)
    show_stats_panel <- element_flag("show_stats_panel", FALSE) || isTRUE(show_result_values_panel)

    x_raw <- data[[x_var]]
    x_num <- to_numeric(x_raw)
    if (!all(is.na(x_num))) {
      df <- data.frame(value = x_num)
      df <- df[!is.na(df$value), , drop = FALSE]
      bw <- diff(range(df$value, na.rm = TRUE)) / 30
      if (!is.finite(bw) || bw <= 0) bw <- 1
      p <- ggplot(df, aes(x = value)) +
        labs(title = paste("Dot Plot of", x_var), x = x_var, y = "Count") +
        theme_minimal()
      if (isTRUE(show_dots)) {
        p <- p + geom_dotplot(
          binaxis = "x",
          stackdir = "center",
          binwidth = bw,
          fill = exploratory_main_color,
          color = exploratory_border_color,
          dotsize = 0.6
        )
      }
      p <- add_grid_toggle(
        p,
        show_grid = show_grid,
        grid_color = exploratory_grid_color,
        show_paper_grid = show_paper_grid,
        show_dashed_grid = show_dashed_grid,
        show_dotted_grid = show_dotted_grid,
        show_x_grid_only = show_x_grid_only,
        show_y_grid_only = show_y_grid_only
      )
      numeric_overlay_stats <- summarize_numeric_for_overlay(df$value)
      p <- add_numeric_reference_layers(
        p,
        stats_payload = numeric_overlay_stats,
        orientation = "x",
        show_mean_label = show_mean_label,
        show_median_label = show_median_label,
        show_q1_label = show_q1_label,
        show_q3_label = show_q3_label,
        show_min_label = show_min_label,
        show_max_label = show_max_label,
        show_stats_panel = show_stats_panel,
        show_values = show_result_values_panel
      )
      custom_ggsave(output_path, plot = p, plot_key = "exploratory_chart_plot", width = 6, height = 4, dpi = 200)
      return(invisible(TRUE))
    }

    df <- prep_cat_counts(x_raw)
    if (nrow(df) == 0) stop("No data available.")
    dot_total <- sum(df$count, na.rm = TRUE)
    if (!is.finite(dot_total) || dot_total <= 0) dot_total <- 1
    df$percent <- (df$count / dot_total) * 100
    df$label_text <- if (isTRUE(show_percentage_labels)) {
      paste0(df$count, " (", format(round(df$percent, 1), trim = TRUE), "%)")
    } else {
      as.character(df$count)
    }
    p <- ggplot(df, aes(x = count, y = reorder(category, count))) +
      labs(title = paste("Dot Plot of", x_var), x = "Count", y = x_var) +
      theme_minimal()
    if (isTRUE(show_dots)) {
      p <- p + geom_point(size = 3, color = exploratory_point_color)
    }
    if (isTRUE(show_value_labels)) {
      p <- p + geom_text(aes(label = label_text), hjust = -0.12, size = 3.0, color = exploratory_label_color)
    }
    p <- p +
      scale_x_continuous(expand = expansion(mult = c(0, 0.1)))
    p <- add_grid_toggle(
      p,
      show_grid = show_grid,
      grid_color = exploratory_grid_color,
      show_paper_grid = show_paper_grid,
      show_dashed_grid = show_dashed_grid,
      show_dotted_grid = show_dotted_grid,
      show_x_grid_only = show_x_grid_only,
      show_y_grid_only = show_y_grid_only,
      force_white_background = TRUE
    )
    if (isTRUE(show_result_values_panel)) {
      p <- add_result_values_panel(
        p,
        build_categorical_panel_lines(summarize_categorical_vector(x_raw)),
        anchor = "top_left"
      )
    }
    custom_ggsave(output_path, plot = p, plot_key = "exploratory_chart_plot", width = 6, height = 4, dpi = 200)
    return(invisible(TRUE))
  }

  # Categorical vs Categorical charts
  if (chart_type %in% c("stacked_bar", "grouped_bar", "cat_heatmap", "mosaic")) {
    show_bars <- element_flag("show_bars", TRUE)
    show_tiles <- element_flag("show_tiles", TRUE)
    show_mosaic <- element_flag("show_mosaic", TRUE)
    show_value_labels <- element_flag("show_value_labels", FALSE)
    show_percentage_labels <- element_flag("show_percentage_labels", FALSE)
    show_interval_short_names <- element_flag("show_interval_short_names", FALSE)
    hide_interval_values <- element_flag("hide_interval_values", FALSE)
    show_legend <- element_flag("show_legend", TRUE)
    show_result_values_panel <- element_flag("show_result_values_panel", FALSE)
    show_grid <- element_flag("show_grid", TRUE)
    show_paper_grid <- element_flag("show_paper_grid", FALSE)
    show_dashed_grid <- element_flag("show_dashed_grid", FALSE)
    show_dotted_grid <- element_flag("show_dotted_grid", FALSE)
    show_x_grid_only <- element_flag("show_x_grid_only", FALSE)
    show_y_grid_only <- element_flag("show_y_grid_only", FALSE)

    if (is.null(y_var) || y_var == "") stop("Selected chart requires both X and Y categorical variables.")
    x_vals <- limit_categories(data[[x_var]])
    y_vals <- limit_categories(data[[y_var]])
    df <- data.frame(x = as.factor(x_vals), y = as.factor(y_vals))
    df <- df[!is.na(df$x) & !is.na(df$y), , drop = FALSE]
    if (nrow(df) == 0) stop("No data available for selected categorical variables.")
    contingency_summary <- if (isTRUE(show_result_values_panel)) summarize_contingency_pair(x_vals, y_vals) else NULL

    if (chart_type == "mosaic") {
      label_cfg <- resolve_base_label_config(
        "exploratory_chart_plot",
        default_title = paste("Mosaic Plot:", x_var, "vs", y_var),
        default_x = x_var,
        default_y = y_var
      )
      tab <- table(df$x, df$y)
      ngr_open_png_with_svg(output_path, width = 800, height = 500)
      par(mar = c(3.1, 3.0, 3.6, 2.2))
      if (isTRUE(show_mosaic)) {
        mosaicplot(
          tab,
          main = "",
          xlab = "",
          ylab = "",
          color = local_pick_cols(max(2, ncol(tab))),
          border = exploratory_border_color
        )
      } else {
        plot.new()
        text(
          x = 0.5,
          y = 0.5,
          labels = "Mosaic layer hidden.\nEnable 'Show Mosaic Tiles' in Plot Elements.",
          cex = 0.95,
          col = exploratory_label_color
        )
      }
      if (isTRUE(show_result_values_panel)) {
        mosaic_lines <- build_contingency_panel_lines(contingency_summary)
        mosaic_lines <- mosaic_lines[seq_len(min(length(mosaic_lines), 5))]
        if (length(mosaic_lines) > 0) {
          usr <- par("usr")
          text(
            x = usr[1] + 0.02 * (usr[2] - usr[1]),
            y = usr[4] - 0.02 * (usr[4] - usr[3]),
            labels = paste(mosaic_lines, collapse = "\n"),
            adj = c(0, 1),
            cex = 0.72,
            col = "#334155"
          )
        }
      }
      render_base_label_config(label_cfg, title_line = 1.2, x_line = 2.8, y_line = 2.9, caption_line = 4.2)
      ngr_close_png_with_svg()
      return(invisible(TRUE))
    }

    if (!requireNamespace("ggplot2", quietly = TRUE)) {
      stop("ggplot2 package required for categorical charts.")
    }
    library(ggplot2)

    if (chart_type == "cat_heatmap") {
      tab_df <- as.data.frame(table(df$x, df$y))
      colnames(tab_df) <- c("x", "y", "count")
      show_short_names_effective <- isTRUE(show_interval_short_names) || isTRUE(hide_interval_values)
      x_levels_raw <- levels(df$x)
      y_levels_raw <- levels(df$y)
      x_levels_display <- format_interval_axis_labels(
        x_levels_raw,
        show_short_names = show_short_names_effective,
        hide_values = isTRUE(hide_interval_values),
        prefix = "Int"
      )
      y_levels_display <- format_interval_axis_labels(
        y_levels_raw,
        show_short_names = show_short_names_effective,
        hide_values = isTRUE(hide_interval_values),
        prefix = "Int"
      )
      x_map <- setNames(x_levels_display, x_levels_raw)
      y_map <- setNames(y_levels_display, y_levels_raw)
      tab_df$x_display <- unname(x_map[as.character(tab_df$x)])
      tab_df$y_display <- unname(y_map[as.character(tab_df$y)])
      tab_df$x_display[is.na(tab_df$x_display) | tab_df$x_display == ""] <- as.character(tab_df$x)[is.na(tab_df$x_display) | tab_df$x_display == ""]
      tab_df$y_display[is.na(tab_df$y_display) | tab_df$y_display == ""] <- as.character(tab_df$y)[is.na(tab_df$y_display) | tab_df$y_display == ""]
      tab_df$x_display <- factor(tab_df$x_display, levels = unique(x_levels_display))
      tab_df$y_display <- factor(tab_df$y_display, levels = unique(y_levels_display))
      tab_total <- sum(tab_df$count, na.rm = TRUE)
      if (!is.finite(tab_total) || tab_total <= 0) tab_total <- 1
      tab_df$percent <- (tab_df$count / tab_total) * 100
      tab_df$label_text <- if (isTRUE(show_percentage_labels)) {
        paste0(tab_df$count, " (", format(round(tab_df$percent, 1), trim = TRUE), "%)")
      } else {
        as.character(tab_df$count)
      }
      p <- ggplot(tab_df, aes(x = x_display, y = y_display, fill = count)) +
        labs(title = paste("Category Heatmap:", x_var, "vs", y_var), x = x_var, y = y_var) +
        theme_minimal()
      if (isTRUE(show_tiles)) {
        p <- p + geom_tile(color = exploratory_border_color)
      }
      if (isTRUE(show_value_labels)) {
        p <- p + geom_text(aes(label = label_text), size = 3.0, color = exploratory_label_color)
      }
      p <- p +
        scale_fill_gradient(low = exploratory_heatmap_low_color, high = exploratory_heatmap_high_color)
      p <- add_legend_toggle(p, show_legend = show_legend)
      p <- add_grid_toggle(
        p,
        show_grid = show_grid,
        grid_color = exploratory_grid_color,
        show_paper_grid = show_paper_grid,
        show_dashed_grid = show_dashed_grid,
        show_dotted_grid = show_dotted_grid,
        show_x_grid_only = show_x_grid_only,
        show_y_grid_only = show_y_grid_only,
        force_white_background = TRUE
      )
      if (isTRUE(show_result_values_panel)) {
        p <- add_result_values_panel(p, build_contingency_panel_lines(contingency_summary), anchor = "top_left")
      }
      custom_ggsave(output_path, plot = p, plot_key = "exploratory_chart_plot", width = 6.5, height = 4.5, dpi = 200)
      return(invisible(TRUE))
    }

    tab_df <- as.data.frame(table(df$x, df$y))
    colnames(tab_df) <- c("x", "y", "count")
    tab_total <- sum(tab_df$count, na.rm = TRUE)
    if (!is.finite(tab_total) || tab_total <= 0) tab_total <- 1
    tab_df$percent <- (tab_df$count / tab_total) * 100
    tab_df$label_text <- if (isTRUE(show_percentage_labels)) {
      paste0(tab_df$count, " (", format(round(tab_df$percent, 1), trim = TRUE), "%)")
    } else {
      as.character(tab_df$count)
    }
    if (chart_type == "grouped_bar") {
      grouped_dodge_width <- 0.78
      grouped_bar_width <- 0.66
      p <- ggplot(tab_df, aes(x = x, y = count, fill = y)) +
        scale_fill_manual(values = local_pick_cols(length(unique(tab_df$y)))) +
        labs(title = paste("Grouped Bar:", x_var, "by", y_var), x = x_var, y = "Count") +
        theme_minimal()
      if (isTRUE(show_bars)) {
        p <- p + geom_col(
          position = position_dodge(width = grouped_dodge_width),
          width = grouped_bar_width,
          color = exploratory_border_color,
          linewidth = 0.24
        )
      }
      if (isTRUE(show_value_labels)) {
        p <- p + geom_text(
          aes(label = label_text, group = y),
          position = position_dodge(width = grouped_dodge_width),
          vjust = -0.2,
          size = 2.9,
          color = exploratory_label_color
        )
      }
      p <- p + scale_y_continuous(expand = expansion(mult = c(0, 0.12)))
    } else {
      p <- ggplot(tab_df, aes(x = x, y = count, fill = y)) +
        scale_fill_manual(values = local_pick_cols(length(unique(tab_df$y)))) +
        labs(title = paste("Stacked Bar:", x_var, "by", y_var), x = x_var, y = "Count") +
        theme_minimal()
      if (isTRUE(show_bars)) {
        p <- p + geom_col(color = exploratory_border_color, linewidth = 0.24)
      }
      if (isTRUE(show_value_labels)) {
        p <- p + geom_text(
          aes(label = label_text),
          position = position_stack(vjust = 0.5),
          size = 2.8,
          color = exploratory_label_color
        )
      }
    }
    p <- add_legend_toggle(p, show_legend = show_legend)
    p <- add_grid_toggle(
      p,
      show_grid = show_grid,
      grid_color = exploratory_grid_color,
      show_paper_grid = show_paper_grid,
      show_dashed_grid = show_dashed_grid,
      show_dotted_grid = show_dotted_grid,
      show_x_grid_only = show_x_grid_only,
      show_y_grid_only = show_y_grid_only,
      force_white_background = TRUE
    )
    if (isTRUE(show_result_values_panel)) {
      p <- add_result_values_panel(p, build_contingency_panel_lines(contingency_summary), anchor = "top_left")
    }
    custom_ggsave(output_path, plot = p, plot_key = "exploratory_chart_plot", width = 7, height = 4.5, dpi = 200)
    return(invisible(TRUE))
  }

  # Grouped box plot for categorical-numeric pairs.
  if (chart_type == "grouped_box") {
    if (is.null(y_var) || y_var == "") stop("Grouped box plot requires X and Y variables.")
    df <- data.frame(
      group = as.factor(data[[x_var]]),
      value = to_numeric(data[[y_var]])
    )
    df <- df[!is.na(df$group) & !is.na(df$value), , drop = FALSE]
    if (nrow(df) == 0) stop("No numeric data available for the selected variables.")

    group_levels <- levels(df$group)
    group_fill_map <- get_level_color_map(x_var, group_levels, local_pick_cols(length(group_levels)))
    show_box <- element_flag("show_box", TRUE)
    show_jitter_points <- element_flag("show_jitter_points", FALSE)
    show_stats_panel <- element_flag("show_stats_panel", FALSE)
    show_result_values_panel <- element_flag("show_result_values_panel", FALSE)
    show_grid <- element_flag("show_grid", TRUE)
    show_legend <- element_flag("show_legend", FALSE)
    show_mean_label <- element_flag("show_mean_label", FALSE)
    show_median_label <- element_flag("show_median_label", FALSE)
    show_q1_label <- element_flag("show_q1_label", FALSE)
    show_q3_label <- element_flag("show_q3_label", FALSE)
    show_min_label <- element_flag("show_min_label", FALSE)
    show_max_label <- element_flag("show_max_label", FALSE)
    box_line_width <- resolve_plot_element_numeric(
      plot_labels_cfg,
      "box_line_width",
      default = 0.35,
      min_val = 0.2,
      max_val = 1.2
    )
    show_paper_grid <- element_flag("show_paper_grid", FALSE)
    show_dashed_grid <- element_flag("show_dashed_grid", FALSE)
    show_dotted_grid <- element_flag("show_dotted_grid", TRUE)
    show_x_grid_only <- element_flag("show_x_grid_only", FALSE)
    show_y_grid_only <- element_flag("show_y_grid_only", TRUE)

    p <- ggplot(df, aes(x = group, y = value, fill = group)) +
      labs(title = paste("Box Plot of", y_var, "by", x_var), x = x_var, y = y_var, fill = x_var) +
      theme_minimal()
    if (isTRUE(show_box)) {
      p <- p + geom_boxplot(
        color = "#334155",
        linewidth = box_line_width,
        outlier.color = "#334155"
      )
    }
    if (isTRUE(show_jitter_points)) {
      p <- p + geom_jitter(aes(color = group), width = 0.16, alpha = 0.55, show.legend = FALSE)
    }
    p <- p + scale_fill_manual(values = group_fill_map) +
      scale_color_manual(values = group_fill_map)
    p <- add_grid_toggle(
      p,
      show_grid = show_grid,
      grid_color = exploratory_grid_color,
      show_paper_grid = show_paper_grid,
      show_dashed_grid = show_dashed_grid,
      show_dotted_grid = show_dotted_grid,
      show_x_grid_only = show_x_grid_only,
      show_y_grid_only = show_y_grid_only
    )
    p <- add_legend_toggle(p, show_legend = show_legend)
    grouped_overlay <- summarize_grouped_numeric_pair(
      df$group,
      df$value,
      top_n_groups = length(unique(as.character(df$group)))
    )
    grouped_overlay$group_var <- x_var
    grouped_overlay$value_var <- y_var

    show_group_stat_guides <- isTRUE(show_mean_label) || isTRUE(show_median_label) ||
      isTRUE(show_q1_label) || isTRUE(show_q3_label) ||
      isTRUE(show_min_label) || isTRUE(show_max_label)
    if (isTRUE(show_group_stat_guides)) {
      group_rows <- if (is.list(grouped_overlay$groups)) grouped_overlay$groups else list()
      if (length(group_rows) > 0) {
        grouped_summary_df <- data.frame(
          group = factor(vapply(group_rows, function(r) safe_overlay_text(to_plain_list(r)$group, ""), character(1)), levels = group_levels),
          mean = as.numeric(vapply(group_rows, function(r) suppressWarnings(as.numeric(to_plain_list(r)$mean[1])), numeric(1))),
          median = as.numeric(vapply(group_rows, function(r) suppressWarnings(as.numeric(to_plain_list(r)$median[1])), numeric(1))),
          q1 = as.numeric(vapply(group_rows, function(r) suppressWarnings(as.numeric(to_plain_list(r)$q1[1])), numeric(1))),
          q3 = as.numeric(vapply(group_rows, function(r) suppressWarnings(as.numeric(to_plain_list(r)$q3[1])), numeric(1))),
          min = as.numeric(vapply(group_rows, function(r) suppressWarnings(as.numeric(to_plain_list(r)$min[1])), numeric(1))),
          max = as.numeric(vapply(group_rows, function(r) suppressWarnings(as.numeric(to_plain_list(r)$max[1])), numeric(1))),
          stringsAsFactors = FALSE
        )
        grouped_summary_df <- grouped_summary_df[!is.na(grouped_summary_df$group), , drop = FALSE]
        y_span <- suppressWarnings(diff(range(df$value[is.finite(df$value)], na.rm = TRUE)))
        if (!is.finite(y_span) || y_span <= 0) y_span <- 1

        p <- add_box_to_axis_guides(
          p,
          summary_df = grouped_summary_df,
          group_levels = group_levels,
          y_span = y_span,
          box_width = 0.22,
          show_mean = show_mean_label,
          show_median = show_median_label,
          show_q1 = show_q1_label,
          show_q3 = show_q3_label,
          show_min = show_min_label,
          show_max = show_max_label,
          show_values = show_result_values_panel,
          mean_color = "#2563eb",
          median_color = "#0f766e",
          q1_color = "#7c3aed",
          q3_color = "#ea580c",
          min_color = "#b45309",
          max_color = "#92400e",
          line_type = "longdash",
          line_width = 0.58,
          value_digits = 3
        )
      }
    }
    if (isTRUE(show_stats_panel) || isTRUE(show_result_values_panel)) {
      p <- add_result_values_panel(p, build_grouped_numeric_panel_lines(grouped_overlay), anchor = "top_left")
    }
    custom_ggsave(output_path, plot = p, plot_key = "exploratory_chart_plot", width = 7, height = 4.5, dpi = 200)
    return(invisible(TRUE))
  }

  # Violin: univariate numeric ("violin") or grouped categorical-numeric ("grouped_violin")
  if (chart_type %in% c("violin", "grouped_violin")) {
    show_violin <- element_flag("show_violin", TRUE)
    show_inner_box <- element_flag("show_inner_box", TRUE)
    show_legend <- element_flag("show_legend", TRUE)
    show_result_values_panel <- element_flag("show_result_values_panel", FALSE)
    show_grid <- element_flag("show_grid", TRUE)
    show_paper_grid <- element_flag("show_paper_grid", FALSE)
    show_dashed_grid <- element_flag("show_dashed_grid", FALSE)
    show_dotted_grid <- element_flag("show_dotted_grid", FALSE)
    show_x_grid_only <- element_flag("show_x_grid_only", FALSE)
    show_y_grid_only <- element_flag("show_y_grid_only", FALSE)
    show_mean_label <- element_flag("show_mean_label", FALSE)
    show_median_label <- element_flag("show_median_label", FALSE)
    show_q1_label <- element_flag("show_q1_label", FALSE)
    show_q3_label <- element_flag("show_q3_label", FALSE)
    show_min_label <- element_flag("show_min_label", FALSE)
    show_max_label <- element_flag("show_max_label", FALSE)
    show_stats_panel <- element_flag("show_stats_panel", FALSE) || isTRUE(show_result_values_panel)

    if (chart_type == "grouped_violin" && (is.null(y_var) || y_var == "")) {
      stop("Grouped violin plot requires X and Y variables.")
    }

    if (!is.null(y_var) && y_var != "") {
      x_vals <- as.factor(data[[x_var]])
      y_vals <- to_numeric(data[[y_var]])
      if (all(is.na(y_vals))) stop("Y variable must be numeric for violin plot.")
      df <- data.frame(group = x_vals, value = y_vals)
      df <- df[!is.na(df$value) & !is.na(df$group), , drop = FALSE]
      group_levels <- levels(df$group)
      if (length(group_levels) == 0) {
        group_levels <- unique(as.character(df$group))
      }
      group_fill_map <- get_level_color_map(
        x_var,
        group_levels,
        local_pick_cols(length(group_levels))
      )
      p <- ggplot(df, aes(x = group, y = value, fill = group)) +
        labs(title = paste("Violin Plot of", y_var, "by", x_var), x = x_var, y = y_var, fill = x_var) +
        theme_minimal()
      if (isTRUE(show_violin)) {
        p <- p + geom_violin(color = exploratory_border_color, alpha = 0.8)
      }
      if (isTRUE(show_inner_box)) {
        p <- p + geom_boxplot(
          width = 0.15,
          fill = exploratory_accent_color,
          color = exploratory_border_color,
          outlier.alpha = 0.2,
          show.legend = FALSE
        )
      }
      p <- p + scale_fill_manual(values = group_fill_map)
      p <- add_grid_toggle(
        p,
        show_grid = show_grid,
        grid_color = exploratory_grid_color,
        show_paper_grid = show_paper_grid,
        show_dashed_grid = show_dashed_grid,
        show_dotted_grid = show_dotted_grid,
        show_x_grid_only = show_x_grid_only,
        show_y_grid_only = show_y_grid_only
      )
      p <- add_legend_toggle(p, show_legend = show_legend)
      grouped_overlay <- summarize_grouped_numeric_pair(
        df$group,
        df$value,
        top_n_groups = length(unique(as.character(df$group)))
      )
      grouped_overlay$group_var <- x_var
      grouped_overlay$value_var <- y_var

      show_group_stat_guides <- isTRUE(show_mean_label) || isTRUE(show_median_label) ||
        isTRUE(show_q1_label) || isTRUE(show_q3_label) ||
        isTRUE(show_min_label) || isTRUE(show_max_label)
      if (isTRUE(show_group_stat_guides)) {
        group_rows <- if (is.list(grouped_overlay$groups)) grouped_overlay$groups else list()
        if (length(group_rows) > 0) {
          group_levels_plot <- levels(df$group)
          if (length(group_levels_plot) == 0) {
            group_levels_plot <- unique(as.character(df$group))
          }
          grouped_summary_df <- data.frame(
            group = factor(vapply(group_rows, function(r) safe_overlay_text(to_plain_list(r)$group, ""), character(1)), levels = group_levels_plot),
            mean = as.numeric(vapply(group_rows, function(r) suppressWarnings(as.numeric(to_plain_list(r)$mean[1])), numeric(1))),
            median = as.numeric(vapply(group_rows, function(r) suppressWarnings(as.numeric(to_plain_list(r)$median[1])), numeric(1))),
            q1 = as.numeric(vapply(group_rows, function(r) suppressWarnings(as.numeric(to_plain_list(r)$q1[1])), numeric(1))),
            q3 = as.numeric(vapply(group_rows, function(r) suppressWarnings(as.numeric(to_plain_list(r)$q3[1])), numeric(1))),
            min = as.numeric(vapply(group_rows, function(r) suppressWarnings(as.numeric(to_plain_list(r)$min[1])), numeric(1))),
            max = as.numeric(vapply(group_rows, function(r) suppressWarnings(as.numeric(to_plain_list(r)$max[1])), numeric(1))),
            stringsAsFactors = FALSE
          )
          grouped_summary_df <- grouped_summary_df[!is.na(grouped_summary_df$group), , drop = FALSE]
          y_vals_plot <- df$value[is.finite(df$value)]
          y_span_plot <- suppressWarnings(diff(range(y_vals_plot, na.rm = TRUE)))
          if (!is.finite(y_span_plot) || y_span_plot <= 0) {
            y_span_plot <- suppressWarnings(stats::sd(y_vals_plot, na.rm = TRUE))
          }
          if (!is.finite(y_span_plot) || y_span_plot <= 0) y_span_plot <- 1

          p <- add_box_to_axis_guides(
            p,
            summary_df = grouped_summary_df,
            group_levels = group_levels_plot,
            y_span = y_span_plot,
            box_width = 0.22,
            show_mean = show_mean_label,
            show_median = show_median_label,
            show_q1 = show_q1_label,
            show_q3 = show_q3_label,
            show_min = show_min_label,
            show_max = show_max_label,
            show_ci_low = FALSE,
            show_ci_high = FALSE,
            show_values = show_result_values_panel,
            mean_color = "#2563eb",
            median_color = "#0f766e",
            q1_color = "#7c3aed",
            q3_color = "#ea580c",
            min_color = "#b45309",
            max_color = "#92400e",
            line_type = "longdash",
            line_width = 0.58,
            value_digits = 3
          )
        }
      }

      if (isTRUE(show_stats_panel) || isTRUE(show_result_values_panel)) {
        p <- add_result_values_panel(p, build_grouped_numeric_panel_lines(grouped_overlay), anchor = "top_left")
      }
      custom_ggsave(output_path, plot = p, plot_key = "exploratory_chart_plot", width = 7, height = 4.5, dpi = 200)
      return(invisible(TRUE))
    }

    y_vals <- to_numeric(data[[x_var]])
    if (all(is.na(y_vals))) stop("Selected variable must be numeric for violin plot.")
    df <- data.frame(value = y_vals)
    df <- df[!is.na(df$value), , drop = FALSE]
    p <- ggplot(df, aes(x = "", y = value)) +
      labs(title = paste("Violin Plot of", x_var), x = NULL, y = x_var) +
      theme_minimal() +
      theme(axis.text.x = element_blank(), axis.ticks.x = element_blank())
    if (isTRUE(show_violin)) {
      p <- p + geom_violin(fill = exploratory_main_color, color = exploratory_border_color, alpha = 0.8)
    }
    if (isTRUE(show_inner_box)) {
      p <- p + geom_boxplot(width = 0.15, fill = exploratory_accent_color, color = exploratory_border_color, outlier.alpha = 0.2)
    }
    p <- add_grid_toggle(
      p,
      show_grid = show_grid,
      grid_color = exploratory_grid_color,
      show_paper_grid = show_paper_grid,
      show_dashed_grid = show_dashed_grid,
      show_dotted_grid = show_dotted_grid,
      show_x_grid_only = show_x_grid_only,
      show_y_grid_only = show_y_grid_only
    )
    numeric_overlay_stats <- summarize_numeric_for_overlay(df$value)
    p <- add_numeric_reference_layers(
      p,
      stats_payload = numeric_overlay_stats,
      orientation = "y",
      show_mean_label = show_mean_label,
      show_median_label = show_median_label,
      show_q1_label = show_q1_label,
      show_q3_label = show_q3_label,
      show_min_label = show_min_label,
      show_max_label = show_max_label,
      show_stats_panel = show_stats_panel,
      show_values = show_result_values_panel
    )
    custom_ggsave(output_path, plot = p, plot_key = "exploratory_chart_plot", width = 5, height = 4, dpi = 200)
    return(invisible(TRUE))
  }

  # Scatter plot
  if (chart_type == "scatter") {
    show_points <- element_flag("show_points", TRUE)
    show_trend_line <- element_flag("show_trend_line", FALSE)
    show_ci_band <- element_flag("show_ci_band", FALSE)
    show_result_values_panel <- element_flag("show_result_values_panel", FALSE)
    show_grid <- element_flag("show_grid", TRUE)
    show_paper_grid <- element_flag("show_paper_grid", FALSE)
    show_dashed_grid <- element_flag("show_dashed_grid", FALSE)
    show_dotted_grid <- element_flag("show_dotted_grid", FALSE)
    show_x_grid_only <- element_flag("show_x_grid_only", FALSE)
    show_y_grid_only <- element_flag("show_y_grid_only", FALSE)
    scatter_ci_level <- resolve_conf_level_from_alpha(alpha_val)

    if (is.null(y_var) || y_var == "") stop("Scatter plot requires X and Y variables.")
    x_num <- to_numeric(data[[x_var]])
    y_num <- to_numeric(data[[y_var]])
    if (all(is.na(x_num)) || all(is.na(y_num))) stop("Scatter plot requires numeric variables.")
    df <- data.frame(x = x_num, y = y_num)
    df <- df[!is.na(df$x) & !is.na(df$y), , drop = FALSE]
    p <- ggplot(df, aes(x = x, y = y)) +
      labs(title = paste("Scatter Plot:", x_var, "vs", y_var), x = x_var, y = y_var) +
      theme_minimal()
    if (isTRUE(show_points)) {
      p <- p + geom_point(color = exploratory_point_color, alpha = 0.7)
    }
    if (isTRUE(show_trend_line) && nrow(df) >= 3) {
      p <- p + geom_smooth(
        method = "lm",
        formula = y ~ x,
        se = isTRUE(show_ci_band),
        level = scatter_ci_level,
        color = exploratory_line_color,
        linewidth = 1.0
      )
    }
    p <- add_grid_toggle(
      p,
      show_grid = show_grid,
      grid_color = exploratory_grid_color,
      show_paper_grid = show_paper_grid,
      show_dashed_grid = show_dashed_grid,
      show_dotted_grid = show_dotted_grid,
      show_x_grid_only = show_x_grid_only,
      show_y_grid_only = show_y_grid_only
    )
    if (isTRUE(show_result_values_panel)) {
      pair_overlay <- summarize_numeric_pair(df$x, df$y)
      p <- add_result_values_panel(p, build_numeric_pair_panel_lines(pair_overlay, include_model = TRUE), anchor = "top_left")
    }
    custom_ggsave(output_path, plot = p, plot_key = "exploratory_chart_plot", width = 6.5, height = 4.5, dpi = 200)
    return(invisible(TRUE))
  }

  # Line / Area charts
  if (chart_type %in% c("line", "area")) {
    show_line <- element_flag("show_line", TRUE)
    show_points <- element_flag("show_points", chart_type == "line")
    show_area <- element_flag("show_area", TRUE)
    show_result_values_panel <- element_flag("show_result_values_panel", FALSE)
    show_grid <- element_flag("show_grid", TRUE)
    show_paper_grid <- element_flag("show_paper_grid", FALSE)
    show_dashed_grid <- element_flag("show_dashed_grid", FALSE)
    show_dotted_grid <- element_flag("show_dotted_grid", FALSE)
    show_x_grid_only <- element_flag("show_x_grid_only", FALSE)
    show_y_grid_only <- element_flag("show_y_grid_only", FALSE)

    if (is.null(y_var) || y_var == "") stop("Line/Area chart requires X and Y variables.")
    x_raw <- data[[x_var]]
    y_num <- to_numeric(data[[y_var]])
    if (all(is.na(y_num))) stop("Y variable must be numeric for line/area charts.")

    x_date <- rep(as.Date(NA), length(x_raw))
    if (is.character(x_raw) || is.factor(x_raw)) {
      x_char <- as.character(x_raw)
      x_date <- tryCatch(
        suppressWarnings(as.Date(
          x_char,
          tryFormats = c("%Y-%m-%d", "%m/%d/%Y", "%d/%m/%Y", "%Y/%m/%d")
        )),
        error = function(e) rep(as.Date(NA), length(x_char))
      )
    }
    x_num <- to_numeric(x_raw)
    if (!all(is.na(x_date))) {
      x_vals <- x_date
    } else if (!all(is.na(x_num))) {
      x_vals <- x_num
    } else {
      x_vals <- factor(as.character(x_raw), levels = unique(as.character(x_raw)))
    }

    df <- data.frame(x = x_vals, y = y_num)
    df <- df[!is.na(df$y) & !is.na(df$x), , drop = FALSE]
    if (is.numeric(df$x) || inherits(df$x, "Date")) {
      df <- df[order(df$x), , drop = FALSE]
    }

    if (chart_type == "line") {
      p <- ggplot(df, aes(x = x, y = y, group = 1)) +
        labs(title = paste("Line Chart:", y_var, "over", x_var), x = x_var, y = y_var) +
        theme_minimal()
      if (isTRUE(show_line)) {
        p <- p + geom_line(color = exploratory_line_color, linewidth = 1.1)
      }
      if (isTRUE(show_points)) {
        p <- p + geom_point(color = exploratory_point_color, size = 1.6)
      }
    } else {
      p <- ggplot(df, aes(x = x, y = y, group = 1)) +
        labs(title = paste("Area Chart:", y_var, "over", x_var), x = x_var, y = y_var) +
        theme_minimal()
      if (isTRUE(show_area)) {
        p <- p + geom_area(fill = exploratory_area_fill_color, alpha = 0.4)
      }
      if (isTRUE(show_line)) {
        p <- p + geom_line(color = exploratory_line_color, linewidth = 1.1)
      }
      if (isTRUE(show_points)) {
        p <- p + geom_point(color = exploratory_point_color, size = 1.4)
      }
    }
    p <- add_grid_toggle(
      p,
      show_grid = show_grid,
      grid_color = exploratory_grid_color,
      show_paper_grid = show_paper_grid,
      show_dashed_grid = show_dashed_grid,
      show_dotted_grid = show_dotted_grid,
      show_x_grid_only = show_x_grid_only,
      show_y_grid_only = show_y_grid_only
    )
    if (isTRUE(show_result_values_panel)) {
      if (is.numeric(df$x) || inherits(df$x, "Date")) {
        pair_overlay <- summarize_numeric_pair(as.numeric(df$x), df$y)
        p <- add_result_values_panel(p, build_numeric_pair_panel_lines(pair_overlay, include_model = TRUE), anchor = "top_left")
      } else {
        grouped_overlay <- summarize_grouped_numeric_pair(as.character(df$x), df$y)
        p <- add_result_values_panel(p, build_grouped_numeric_panel_lines(grouped_overlay), anchor = "top_left")
      }
    }
    custom_ggsave(output_path, plot = p, plot_key = "exploratory_chart_plot", width = 6.5, height = 4.5, dpi = 200)
    return(invisible(TRUE))
  }

  stop(paste("Unknown chart type:", chart_type))
}

tryCatch({
  profile_msg("Starting data read (read_any_file)")
  # log_entry(paste0('data <- read_any_file("', input_file, '")'))
      data <- normalize_input_missing_values(read_any_file(input_file))
  emit_progress(6, "Pass 0", "Dataset loaded", "")
  profile_msg("Data read complete")

  if (base_analysis_mode == "inferential" && inferential_workflow == "anova_factorial" && is.null(group_var2)) {
    cat(toJSON(list(error = "ANOVA Factorial workflow requires a second factor (Factor 2)."), auto_unbox = TRUE))
    quit(save = "no")
  }
  
  # Check if this is color-only mode (regenerate plots with new colors, no re-computation)
  is_color_only <- grepl("_color_only$", analysis_mode)
  
  is_inferential_correlation_mode <- startsWith(base_analysis_mode, "inferential_correlation_matrix")

  # Set the global mode label so the quit() override can emit the correct TIMING line.
  t_mode_label <<- analysis_mode

  profile_msg(paste("Mode determined:", base_analysis_mode))

  # Load only the packages this specific sub-workflow needs.
  # This avoids loading dunn.test/multcompView for one_value, or cluster for group_comparison, etc.
  if (!startsWith(base_analysis_mode, "descriptive") &&
      !is_inferential_correlation_mode &&
      !startsWith(base_analysis_mode, "regression") &&
      !startsWith(base_analysis_mode, "multivariate")) {
    wf_pkgs <- if (base_analysis_mode == "predict_logistic") {
      wf_predict_log_pkgs
    } else {
      # analysis_mode is "inferential" — branch on inferential_workflow
      switch(inferential_workflow,
        "group_comparison"    = wf_group_cmp_pkgs,
        "anova_factorial"     = wf_anova_pkgs,
        "one_value_comparison"= wf_one_value_pkgs,
        "correlation_matrix"  = wf_corr_pkgs,
        wf_group_cmp_pkgs   # safe fallback
      )
    }
    profile_msg(paste("Loading workflow pkgs:", paste(wf_pkgs, collapse=",")))
    invisible(load_pkgs(wf_pkgs))
    profile_msg("Workflow pkgs loaded")
  }


  # Load only the selected process module in this R process; shared input and file setup above runs once.
  wrapper_module <- if (startsWith(base_analysis_mode, "descriptive") || startsWith(base_analysis_mode, "inferential_correlation_matrix")) {
    "descriptive"
  } else if (startsWith(base_analysis_mode, "regression")) {
    "regression"
  } else if (startsWith(base_analysis_mode, "multivariate")) {
    "multivariate"
  } else if (base_analysis_mode == "predict_logistic") {
    "predict_logistic"
  } else if (base_analysis_mode == "inferential_one_value" || (base_analysis_mode == "inferential" && inferential_workflow == "one_value_comparison")) {
    "inferential_one_value"
  } else if (base_analysis_mode == "inferential") {
    "inferential"
  } else {
    stop(paste("Unsupported analysis mode:", base_analysis_mode))
  }
  mode_wrapper_file <- file.path("analysis_wrappers", "biostat", paste0(wrapper_module, ".R"))
  if (!file.exists(mode_wrapper_file)) stop(paste("Missing Biostat process wrapper:", mode_wrapper_file))
  source(mode_wrapper_file, local = environment(), chdir = FALSE)

}, error = function(e) {
  cat(toJSON(list(error = e$message), auto_unbox = TRUE))
})
