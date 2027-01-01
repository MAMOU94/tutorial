# Dedicated Omics analysis wrapper. This script runs bulk RNA-seq DESeq2 only.
# Keep R diagnostics visible and use the standard CRAN repository for package setup.
options(show.error.messages = TRUE)
options(repos = c(CRAN = "https://cloud.r-project.org"))

# Read the positional arguments supplied by the Omics analysis UI. Each index matches the analysis runner contract.
args <- commandArgs(trailingOnly = TRUE)
input_file <- if (length(args) >= 1) args[[1]] else ""
output_image <- if (length(args) >= 2) args[[2]] else tempfile(fileext = ".png")
alpha_val <- if (length(args) >= 5) suppressWarnings(as.numeric(args[[5]])) else 0.05
if (!is.finite(alpha_val) || alpha_val <= 0 || alpha_val >= 1) alpha_val <- 0.05
analysis_mode <- if (length(args) >= 7) args[[7]] else "omics_deseq2"
plot_colors <- if (length(args) >= 8) args[[8]] else "{}"
plot_labels_json <- if (length(args) >= 21) args[[21]] else "{}"
count_sheet <- if (length(args) >= 25) as.character(args[[25]]) else ""
metadata_sheet <- if (length(args) >= 26) as.character(args[[26]]) else ""
count_file <- if (length(args) >= 27 && nzchar(trimws(args[[27]]))) args[[27]] else input_file
metadata_file <- if (length(args) >= 28 && nzchar(trimws(args[[28]]))) args[[28]] else input_file
# Clamp the requested up/down gene counts to valid non-negative integers for plot selection.
parse_gene_count <- function(index, default = 15L) {
  value <- if (length(args) >= index) suppressWarnings(as.numeric(args[[index]])) else default
  if (!is.finite(value) || value < 0) return(as.integer(default))
  as.integer(min(floor(value), .Machine$integer.max))
}
heatmap_up_count <- parse_gene_count(29, 15L)
heatmap_down_count <- parse_gene_count(30, 15L)
volcano_plot_count <- max(1L, min(10L, parse_gene_count(31, 1L)))
heatmap_plot_count <- max(1L, min(10L, parse_gene_count(32, 1L)))

# Send structured progress to stderr so the UI can report each analysis stage without polluting JSON output.
emit_progress <- function(percent, pass, step, detail = "") {
  clean <- function(value) gsub("[[:cntrl:]|]+", " ", as.character(value %||% ""))
  cat(sprintf("PROGRESS|%d|%s|%s|%s\n", as.integer(percent), clean(pass), clean(step), clean(detail)), file = stderr())
}
`%||%` <- function(value, fallback) if (is.null(value) || !length(value)) fallback else value

# Use a package library compatible with the active R major/minor version.
active_r_minor <- paste(R.version$major, strsplit(R.version$minor, "\\.")[[1]][1], sep = ".")
r_user_library <- {
  configured <- strsplit(Sys.getenv("R_LIBS_USER", unset = ""), .Platform$path.sep, fixed = TRUE)[[1]]
  configured <- configured[nzchar(trimws(configured))]
  fallback <- file.path(path.expand("~"), "R", paste0(R.version$platform, "-library"), active_r_minor)
  candidate <- if (length(configured)) path.expand(configured[[1]]) else fallback
  if (!dir.exists(candidate)) dir.create(candidate, recursive = TRUE, showWarnings = FALSE)
  .libPaths(unique(c(candidate, .libPaths())))
  candidate
}

# Install a missing CRAN dependency into the active user library, then fail clearly if it is still unavailable.
install_cran_package <- function(package) {
  if (requireNamespace(package, quietly = TRUE)) return(invisible(TRUE))
  install.packages(package, lib = r_user_library, repos = getOption("repos"), quiet = TRUE)
  if (!requireNamespace(package, quietly = TRUE)) stop(sprintf("Could not load or install required R package '%s'.", package))
  invisible(TRUE)
}

# Normalize JSON-derived values to lists so optional plot settings can be read safely.
to_plain_list <- function(value) {
  if (is.null(value)) return(list())
  if (is.list(value)) return(value)
  if (!is.null(names(value))) return(as.list(value))
  list()
}
# Decode plot color and label JSON while treating malformed optional settings as empty configuration.
parse_json_list <- function(value) {
  if (!requireNamespace("jsonlite", quietly = TRUE)) install_cran_package("jsonlite")
  tryCatch(jsonlite::fromJSON(value, simplifyVector = FALSE), error = function(e) list())
}

# Read count or metadata input from a selected Excel sheet or a delimited text file.
read_omics_table <- function(file_path, sheet_name, table_label) {
  if (!file.exists(file_path)) stop(sprintf("The selected %s file could not be found: %s", table_label, file_path))
  extension <- tolower(tools::file_ext(file_path))
  if (extension %in% c("xlsx", "xls", "xlsm")) {
    available <- readxl::excel_sheets(file_path)
    if (!nzchar(sheet_name)) stop(sprintf("Select a worksheet for the %s workbook.", table_label))
    if (!sheet_name %in% available) {
      stop(sprintf("Worksheet '%s' was not found in the selected %s file. Available sheets: %s", sheet_name, table_label, paste(available, collapse = ", ")))
    }
    return(as.data.frame(readxl::read_excel(file_path, sheet = sheet_name), check.names = FALSE))
  }
  if (nzchar(sheet_name)) stop(sprintf("A worksheet was selected for the %s file, but it is not an Excel workbook. Clear the sheet selection or choose an Excel file.", table_label))
  if (extension == "csv") return(as.data.frame(utils::read.csv(file_path, check.names = FALSE, stringsAsFactors = FALSE), check.names = FALSE))
  if (extension %in% c("tsv", "txt")) return(as.data.frame(utils::read.delim(file_path, check.names = FALSE, stringsAsFactors = FALSE), check.names = FALSE))
  stop(sprintf("Unsupported %s file type '.%s'. Use Excel, CSV, TSV, or TXT.", table_label, extension))
}

# Load optional plot-editor settings and limit label overrides to the requested plot.
plot_colors <- parse_json_list(plot_colors)
plot_labels <- parse_json_list(plot_labels_json)
labels_by_plot <- to_plain_list(plot_labels$labels_by_plot)
target_plot <- tolower(trimws(as.character(plot_labels$target_plot %||% "")))
target_plot_index <- suppressWarnings(as.integer(plot_labels$target_plot_index %||% 1L))
if (is.na(target_plot_index) || target_plot_index < 1L) target_plot_index <- 1L
# Return editor settings only for the plot currently being rendered.
label_config <- function(key) {
  normalized <- tolower(trimws(key))
  if (nzchar(target_plot) && normalized != target_plot) return(list())
  to_plain_list(labels_by_plot[[normalized]])
}
# Interpret boolean visibility options from either the nested elements map or legacy fields.
element_enabled <- function(config, name, default = TRUE) {
  elements <- to_plain_list(config$elements)
  value <- elements[[name]] %||% config[[name]]
  if (is.null(value)) return(isTRUE(default))
  if (is.logical(value)) return(isTRUE(value[[1]]))
  tolower(trimws(as.character(value[[1]]))) %in% c("true", "t", "1", "yes", "y", "on")
}
# Validate user-provided plot colors before passing them to a graphics function.
valid_color <- function(value) {
  candidate <- trimws(as.character(value %||% "")[[1]])
  if (!nzchar(candidate)) return(FALSE)
  tryCatch({ grDevices::col2rgb(candidate); TRUE }, error = function(e) FALSE)
}

# Resolve a named palette with installed palette packages and fall back to built-in R colors.
resolve_palette <- function(name, n = 12L) {
  palette_name <- tolower(trimws(as.character(name %||% "set3")[[1]]))
  if (requireNamespace("RColorBrewer", quietly = TRUE)) {
    brewer_names <- rownames(RColorBrewer::brewer.pal.info)
    found <- match(palette_name, tolower(brewer_names))
    if (!is.na(found)) {
      brewer_name <- brewer_names[[found]]
      max_n <- RColorBrewer::brewer.pal.info[brewer_name, "maxcolors"]
      return(RColorBrewer::brewer.pal(max(3L, min(as.integer(max_n), as.integer(n))), brewer_name))
    }
  }
  if (palette_name %in% c("viridis", "magma", "plasma", "inferno", "cividis", "turbo") && requireNamespace("viridisLite", quietly = TRUE)) {
    return(viridisLite::viridis(n, option = switch(palette_name, magma = "A", inferno = "B", plasma = "C", viridis = "D", cividis = "E", turbo = "H")))
  }
  color_names <- grDevices::colors()
  if (palette_name %in% tolower(color_names)) return(grDevices::colorRampPalette(c(palette_name))(n))
  grDevices::hcl.colors(n, palette = "Set 2")
}

# Apply requested title, axis, legend, color, and text settings to a ggplot object.
apply_editor_state <- function(plot, key) {
  config <- label_config(key)
  label_value <- function(name, fallback) {
    value <- config[[name]]
    if (is.null(value) || !length(value) || !nzchar(trimws(as.character(value[[1]])))) fallback else as.character(value[[1]])
  }
  title <- label_value("title", NULL)
  x_label <- label_value("x", NULL)
  y_label <- label_value("y", NULL)
  labs <- list()
  if (!is.null(title)) labs$title <- title
  if (!is.null(x_label)) labs$x <- x_label
  if (!is.null(y_label)) labs$y <- y_label
  if (length(labs)) plot <- plot + do.call(ggplot2::labs, labs)

  position <- function(value, fallback) {
    number <- suppressWarnings(as.numeric(value %||% fallback))
    if (!is.finite(number)) fallback else max(0, min(100, number)) / 100
  }
  size <- function(value, fallback) {
    number <- suppressWarnings(as.numeric(value %||% fallback))
    if (!is.finite(number)) fallback else max(6, min(72, number))
  }
  title_text <- list(hjust = position(config$title_x_position, 50), vjust = 0.5 + (50 - position(config$title_y_position, 50) * 100) * 0.05, size = size(config$title_size, 14))
  x_text <- list(hjust = position(config$x_label_x_position, 50), vjust = 0.5 + (50 - position(config$x_label_y_position, 50) * 100) * 0.05, size = size(config$x_size, 12))
  y_text <- list(hjust = 1 - position(config$y_label_y_position, 50), vjust = 1 + (50 - position(config$y_label_x_position, 50) * 100) * 0.04, size = size(config$y_size, 12))
  if (valid_color(config$title_color)) title_text$color <- as.character(config$title_color[[1]])
  if (valid_color(config$x_color)) x_text$color <- as.character(config$x_color[[1]])
  if (valid_color(config$y_color)) y_text$color <- as.character(config$y_color[[1]])
  theme_args <- list(
    plot.title = do.call(ggplot2::element_text, title_text),
    axis.title.x = do.call(ggplot2::element_text, x_text),
    axis.title.y = do.call(ggplot2::element_text, y_text)
  )
  tick_size <- suppressWarnings(as.numeric(config$axis_tick_size %||% 11))
  if (is.finite(tick_size)) theme_args$axis.text <- ggplot2::element_text(size = max(6, min(72, tick_size)))
  legend <- to_plain_list(config$legend)
  legend_position <- tolower(trimws(as.character(legend$position %||% "auto")[[1]]))
  if (legend_position %in% c("right", "left", "top", "bottom", "none")) theme_args$legend.position <- legend_position
  if (nzchar(trimws(as.character(legend$title %||% "")))) plot <- plot + ggplot2::labs(color = legend$title, fill = legend$title)
  if (valid_color(legend$title_color)) theme_args$legend.title <- ggplot2::element_text(color = legend$title_color)
  if (valid_color(legend$text_color)) theme_args$legend.text <- ggplot2::element_text(color = legend$text_color)
  plot + do.call(ggplot2::theme, theme_args)
}

# Run the complete DESeq2 workflow inside one error boundary so the UI always receives a JSON result.
tryCatch({
  # Reject unsupported modes and require both the count matrix and sample metadata inputs.
  if (!analysis_mode %in% c("omics_deseq2", "omics_deseq2_color_only")) stop("Omics wrapper accepts only the DESeq2 analysis mode.")
  if (!nzchar(count_file) || !nzchar(metadata_file)) stop("Choose both a count matrix input and a sample metadata input in Omics mode.")
  if (analysis_mode == "omics_deseq2_color_only" && !target_plot %in% c("deseq2_volcano_plot", "deseq2_heatmap_plot")) {
    stop("Select a DESeq2 volcano plot or heatmap before applying an editor change.")
  }

  # Load plotting, table-reading, heatmap, and DESeq2 dependencies before analyzing the files.
  emit_progress(8, "DESeq2", "Check count and metadata inputs")
  install_cran_package("jsonlite")
  install_cran_package("readxl")
  install_cran_package("ggplot2")
  install_cran_package("pheatmap")
  if (!requireNamespace("DESeq2", quietly = TRUE)) {
    if (!requireNamespace("BiocManager", quietly = TRUE)) install_cran_package("BiocManager")
    BiocManager::install("DESeq2", lib = r_user_library, ask = FALSE, update = FALSE, quiet = TRUE)
  }
  if (!requireNamespace("DESeq2", quietly = TRUE)) stop("DESeq2 is not installed for the active R version.")
  if (!requireNamespace("RColorBrewer", quietly = TRUE)) try(install_cran_package("RColorBrewer"), silent = TRUE)
  if (!requireNamespace("viridisLite", quietly = TRUE)) try(install_cran_package("viridisLite"), silent = TRUE)
  output_directory <- dirname(normalizePath(count_file, winslash = "/", mustWork = TRUE))
  plot_cache_path <- file.path(output_directory, ".DESeq2_plot_cache.rds")
  input_signature <- list(
    count_file = normalizePath(count_file, winslash = "/", mustWork = TRUE),
    metadata_file = normalizePath(metadata_file, winslash = "/", mustWork = TRUE),
    count_sheet = count_sheet,
    metadata_sheet = metadata_sheet,
    count_md5 = unname(tools::md5sum(count_file)),
    metadata_md5 = unname(tools::md5sum(metadata_file))
  )
  if (analysis_mode == "omics_deseq2_color_only") {
    emit_progress(30, "DESeq2", "Reuse cached differential expression results")
    if (!file.exists(plot_cache_path)) stop("No completed DESeq2 result cache is available. Run DESeq2 once before editing its plots.")
    cached_analysis <- readRDS(plot_cache_path)
    if (!identical(cached_analysis$input_signature, input_signature)) {
      stop("The DESeq2 plot cache does not match the currently selected count and metadata inputs. Run DESeq2 again before editing plots.")
    }
    dds <- cached_analysis$dds
    metadata <- cached_analysis$metadata
    sample_id_column <- cached_analysis$sample_id_column
    condition_column <- cached_analysis$condition_column
    reference_group <- cached_analysis$reference_group
    group_of_interest <- cached_analysis$group_of_interest
    results_table <- cached_analysis$results_table
    upregulated <- cached_analysis$upregulated
    downregulated <- cached_analysis$downregulated
    summary_rows <- cached_analysis$summary_rows
    conclusion <- cached_analysis$conclusion
  } else {
  emit_progress(20, "DESeq2", "Read count matrix and metadata")
  # Read the selected count and metadata tables and validate their minimum dimensions.
  counts_data <- read_omics_table(count_file, count_sheet, "count matrix")
  metadata <- read_omics_table(metadata_file, metadata_sheet, "sample metadata")
  if (ncol(counts_data) < 2 || nrow(counts_data) < 1) stop("The count matrix needs a gene ID column and at least one sample column.")
  if (nrow(metadata) < 2 || ncol(metadata) < 2) stop("The metadata sheet needs sample IDs and a condition column for at least two samples.")

  # Build a genes-by-samples integer matrix; DESeq2 cannot use normalized or fractional counts as input.
  gene_ids <- trimws(as.character(counts_data[[1]]))
  sample_names <- trimws(names(counts_data)[-1])
  if (anyNA(gene_ids) || any(!nzchar(gene_ids)) || anyDuplicated(gene_ids)) stop("Gene identifiers in the first count matrix column must be present and unique.")
  if (anyNA(sample_names) || any(!nzchar(sample_names)) || anyDuplicated(sample_names)) stop("Count matrix sample column names must be present and unique.")
  count_matrix <- do.call(cbind, lapply(counts_data[-1], function(column) suppressWarnings(as.numeric(as.character(column)))))
  rownames(count_matrix) <- gene_ids
  colnames(count_matrix) <- sample_names
  if (any(!is.finite(count_matrix)) || any(count_matrix < 0) || any(count_matrix != floor(count_matrix))) stop("DESeq2 requires finite, non-negative integer raw counts in every sample column.")
  storage.mode(count_matrix) <- "integer"

  emit_progress(28, "DESeq2", "Validate counts and align sample metadata")
  # Identify sample-ID and condition columns by common names, then align metadata to count columns.
  normalize_key <- function(value) tolower(gsub("[^a-z0-9]", "", trimws(as.character(value))))
  metadata_keys <- vapply(names(metadata), normalize_key, character(1))
  sample_candidates <- which(metadata_keys %in% c("sampleid", "sample", "sampleidentifier", "samplename", "id"))
  exact_matches <- which(vapply(metadata, function(column) {
    ids <- trimws(as.character(column))
    !anyNA(ids) && !anyDuplicated(ids) && setequal(ids, sample_names)
  }, logical(1)))
  sample_id_index <- if (length(exact_matches)) exact_matches[[1]] else if (length(sample_candidates)) sample_candidates[[1]] else 1L
  condition_candidates <- setdiff(which(metadata_keys %in% c("condition", "group", "treatment", "status", "phenotype", "conditiongroup")), sample_id_index)
  remaining <- setdiff(seq_len(ncol(metadata)), sample_id_index)
  condition_index <- if (length(condition_candidates)) condition_candidates[[1]] else if (length(remaining)) remaining[[1]] else NA_integer_
  if (is.na(condition_index)) stop("The metadata sheet needs a condition column in addition to the sample ID column.")
  sample_id_column <- names(metadata)[sample_id_index]
  condition_column <- names(metadata)[condition_index]
  sample_ids <- trimws(as.character(metadata[[sample_id_index]]))
  conditions <- trimws(as.character(metadata[[condition_index]]))
  if (anyNA(sample_ids) || any(!nzchar(sample_ids)) || anyDuplicated(sample_ids)) stop("Metadata sample IDs must be present and unique.")
  if (!setequal(sample_ids, sample_names)) stop("Metadata sample IDs must match the count matrix sample columns exactly.")
  if (anyNA(conditions) || any(!nzchar(conditions))) stop("Condition values must be present for every sample.")
  groups <- unique(conditions)
  if (length(groups) != 2) stop(sprintf("The selected condition column '%s' must have exactly two groups.", condition_column))
  if (any(table(conditions) < 2)) stop("DESeq2 requires at least two biological replicate samples in each condition.")
  reference_group <- groups[[1]]
  group_of_interest <- groups[[2]]
  metadata <- metadata[match(sample_names, sample_ids), , drop = FALSE]
  conditions <- conditions[match(sample_names, sample_ids)]
  metadata[[condition_index]] <- factor(conditions, levels = c(reference_group, group_of_interest))
  rownames(metadata) <- sample_names

  emit_progress(36, "DESeq2", "Generate exploratory QC plots and summary")
  # Summarize input validation and exploratory QC before fitting the DESeq2 comparison.
  validation_status <- "Passed"
  library_sizes <- colSums(count_matrix)
  zero_counts <- colSums(count_matrix == 0)
  qc_dds <- DESeq2::DESeqDataSetFromMatrix(
    countData = count_matrix,
    colData = metadata,
    design = ~ 1
  )
  qc_vsd <- DESeq2::varianceStabilizingTransformation(qc_dds, blind = TRUE)
  qc_vst_matrix <- SummarizedExperiment::assay(qc_vsd)
  sample_correlations <- stats::cor(qc_vst_matrix, method = "pearson")
  correlation_values <- sample_correlations[upper.tri(sample_correlations)]
  qc_pca <- stats::prcomp(t(qc_vst_matrix), center = TRUE, scale. = FALSE)
  pca_variance <- 100 * qc_pca$sdev^2 / sum(qc_pca$sdev^2)
  batch_indices <- which(metadata_keys %in% c("batch", "batchid", "batchgroup", "sequencingbatch"))
  batch_column <- if (length(batch_indices)) names(metadata)[batch_indices[[1]]] else NULL

  # Save the same four exploratory plots as the standalone QC script.
  qc_library_path <- file.path(output_directory, "library_sizes.png")
  qc_distribution_path <- file.path(output_directory, "count_distributions.png")
  qc_correlation_path <- file.path(output_directory, "sample_correlation_heatmap.png")
  qc_pca_path <- file.path(output_directory, "PCA_plot.png")
  library_plot_data <- data.frame(
    SampleID = sample_names,
    LibrarySize = as.numeric(library_sizes),
    Condition = metadata[[condition_column]],
    stringsAsFactors = FALSE
  )
  library_plot <- ggplot2::ggplot(library_plot_data, ggplot2::aes(x = SampleID, y = LibrarySize, fill = Condition)) +
    ggplot2::geom_col() +
    ggplot2::labs(title = "Library sizes", x = "Sample", y = "Total raw counts", fill = "Condition") +
    ggplot2::theme_minimal() +
    ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 45, hjust = 1))
  ggplot2::ggsave(qc_library_path, library_plot, width = 8, height = 5, dpi = 220, bg = "white")
  svg_dev <- if (requireNamespace("svglite", quietly = TRUE)) svglite::svglite else "svg"
  try(ggplot2::ggsave(sub("\\.png$", ".svg", qc_library_path, ignore.case = TRUE), library_plot, width = 8, height = 5, device = svg_dev, bg = "white"), silent = TRUE)

  distribution_data <- data.frame(
    SampleID = rep(sample_names, each = nrow(count_matrix)),
    log10_count = as.vector(log10(count_matrix + 1)),
    Condition = rep(metadata[[condition_column]], each = nrow(count_matrix)),
    stringsAsFactors = FALSE
  )
  distribution_plot <- ggplot2::ggplot(distribution_data, ggplot2::aes(x = SampleID, y = log10_count, fill = Condition)) +
    ggplot2::geom_boxplot(outlier.size = 0.4) +
    ggplot2::labs(title = "Per-sample count distributions", x = "Sample", y = "log10(raw count + 1)", fill = "Condition") +
    ggplot2::theme_minimal() +
    ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 45, hjust = 1))
  ggplot2::ggsave(qc_distribution_path, distribution_plot, width = 8, height = 5, dpi = 220, bg = "white")
  try(ggplot2::ggsave(sub("\\.png$", ".svg", qc_distribution_path, ignore.case = TRUE), distribution_plot, width = 8, height = 5, device = svg_dev, bg = "white"), silent = TRUE)

  qc_annotations <- data.frame(Condition = metadata[[condition_column]], row.names = sample_names)
  if (!is.null(batch_column)) qc_annotations$Batch <- metadata[[batch_column]]
  pheatmap::pheatmap(
    sample_correlations,
    annotation_col = qc_annotations,
    annotation_row = qc_annotations,
    main = "Sample correlations (VST, Pearson)",
    filename = qc_correlation_path,
    width = 8,
    height = 7
  )
  try(pheatmap::pheatmap(
    sample_correlations,
    annotation_col = qc_annotations,
    annotation_row = qc_annotations,
    main = "Sample correlations (VST, Pearson)",
    filename = sub("\\.png$", ".svg", qc_correlation_path, ignore.case = TRUE),
    width = 8,
    height = 7
  ), silent = TRUE)

  pca_data <- data.frame(
    SampleID = rownames(qc_pca$x),
    PC1 = qc_pca$x[, 1],
    PC2 = qc_pca$x[, 2],
    Condition = metadata[rownames(qc_pca$x), condition_column],
    stringsAsFactors = FALSE
  )
  if (!is.null(batch_column)) pca_data$Batch <- metadata[rownames(qc_pca$x), batch_column]
  pca_mapping <- ggplot2::aes(x = PC1, y = PC2, color = Condition, label = SampleID)
  if (!is.null(batch_column)) pca_mapping <- ggplot2::aes(x = PC1, y = PC2, color = Condition, shape = Batch, label = SampleID)
  pca_plot <- ggplot2::ggplot(pca_data, pca_mapping) +
    ggplot2::geom_point(size = 3) +
    ggplot2::geom_text(vjust = -0.8, check_overlap = TRUE, show.legend = FALSE) +
    ggplot2::labs(
      title = "PCA of VST-transformed counts",
      x = sprintf("PC1 (%.1f%%)", pca_variance[1]),
      y = sprintf("PC2 (%.1f%%)", pca_variance[2]),
      color = "Condition",
      shape = if (!is.null(batch_column)) "Batch" else NULL
    ) +
    ggplot2::theme_minimal()
  ggplot2::ggsave(qc_pca_path, pca_plot, width = 8, height = 6, dpi = 220, bg = "white")
  try(ggplot2::ggsave(sub("\\.png$", ".svg", qc_pca_path, ignore.case = TRUE), pca_plot, width = 8, height = 6, device = svg_dev, bg = "white"), silent = TRUE)
  qc_plot_paths <- c(qc_library_path, qc_distribution_path, qc_correlation_path, qc_pca_path)
  qc_plot_titles <- c("Library sizes", "Count distributions", "Sample correlation heatmap", "PCA of VST-transformed counts")

  summary_rows <- data.frame(
    Metric = c(
      "Validation status", "Count matrix dimensions (genes x samples)",
      "Metadata rows", "Sample IDs match in both inputs",
      "Unique nonblank gene IDs", "Counts finite, non-negative, integer-valued",
      "Conditions present", "Per-sample library sizes",
      "Per-sample zero counts", "Per-sample median count (raw)",
      "Pairwise VST correlation range", "PCA variance explained (PC1, PC2)",
      "Warnings"
    ),
    Value = c(
      validation_status,
      paste(nrow(count_matrix), ncol(count_matrix), sep = " x "),
      nrow(metadata), "Yes", "Yes", "Yes",
      paste(levels(metadata[[condition_index]]), collapse = ", "),
      paste(paste(sample_names, format(library_sizes, scientific = FALSE), sep = "="), collapse = "; "),
      paste(paste(sample_names, zero_counts, sep = "="), collapse = "; "),
      paste(paste(sample_names, format(apply(count_matrix, 2, stats::median), trim = TRUE), sep = "="), collapse = "; "),
      sprintf("%.3f to %.3f", min(correlation_values), max(correlation_values)),
      sprintf("%.1f%%, %.1f%%", pca_variance[1], pca_variance[2]),
      "Inspect library sizes, count distributions, correlations, and PCA for samples or groups needing closer review."
    ),
    stringsAsFactors = FALSE
  )
  conclusion <- c(
    paste("Validation status:", validation_status),
    "Attention items: inspect library sizes, count distributions, correlations, and PCA for samples or groups needing closer review.",
    "PCA separation is not evidence of differential expression, and no sample is automatically excluded.",
    "Inputs appear structurally ready for the user to consider DESeq2, subject to review of raw-count provenance and experimental design."
  )
  utils::write.csv(summary_rows, file.path(output_directory, "QC_summary_table.csv"), row.names = FALSE)
  writeLines(conclusion, file.path(output_directory, "QC_conclusion.txt"))
  cat(paste(conclusion, collapse = "\n"), "\n", file = stderr())

  # Fit the two-group DESeq2 model, test the requested contrast, and classify genes by adjusted p-value and fold change.
  emit_progress(45, "DESeq2", "Fit differential expression model")
  dds <- DESeq2::DESeqDataSetFromMatrix(countData = count_matrix, colData = metadata, design = stats::reformulate(condition_column))
  dds <- dds[rowSums(DESeq2::counts(dds)) >= 10, , drop = FALSE]
  if (!nrow(dds)) stop("No genes remain after filtering counts below 10 total reads.")
  dds <- DESeq2::DESeq(dds, quiet = TRUE)
  de_results <- as.data.frame(DESeq2::results(dds, contrast = c(condition_column, group_of_interest, reference_group)))
  de_results$gene_id <- rownames(de_results)
  results_table <- de_results[, c("gene_id", "baseMean", "log2FoldChange", "lfcSE", "stat", "pvalue", "padj"), drop = FALSE]
  significant <- !is.na(results_table$padj) & results_table$padj < alpha_val & !is.na(results_table$log2FoldChange) & abs(results_table$log2FoldChange) >= 1
  results_table$classification <- "Not significant"
  results_table$classification[significant & results_table$log2FoldChange > 0] <- "Upregulated"
  results_table$classification[significant & results_table$log2FoldChange < 0] <- "Downregulated"
  results_table <- results_table[order(results_table$padj, na.last = TRUE), , drop = FALSE]
  upregulated <- results_table[results_table$classification == "Upregulated", , drop = FALSE]
  downregulated <- results_table[results_table$classification == "Downregulated", , drop = FALSE]
  emit_progress(65, "DESeq2", "Classify and export differential-expression results")
  # Save reusable model results for plot-editor refreshes, plus the complete CSV result tables.
  saveRDS(list(
    input_signature = input_signature,
    dds = dds,
    metadata = metadata,
    sample_id_column = sample_id_column,
    condition_column = condition_column,
    reference_group = reference_group,
    group_of_interest = group_of_interest,
    results_table = results_table,
    upregulated = upregulated,
    downregulated = downregulated,
    summary_rows = summary_rows,
    conclusion = conclusion,
    qc_plot_paths = qc_plot_paths,
    qc_plot_titles = qc_plot_titles
  ), plot_cache_path)
  utils::write.csv(results_table, file.path(output_directory, "DESeq2_all_results.csv"), row.names = FALSE, na = "")
  utils::write.csv(upregulated, file.path(output_directory, "DESeq2_upregulated_genes.csv"), row.names = FALSE, na = "")
  utils::write.csv(downregulated, file.path(output_directory, "DESeq2_downregulated_genes.csv"), row.names = FALSE, na = "")
  utils::write.csv(results_table, file.path(output_directory, "deseq2_treated_vs_control.csv"), row.names = FALSE, na = "")
  }

  upregulated_for_plots <- upregulated[order(upregulated$padj), , drop = FALSE]
  downregulated_for_plots <- downregulated[order(downregulated$padj), , drop = FALSE]
  # Take the next requested number of up/down genes for each plot, keeping each direction ranked by adjusted p-value.
  make_ranked_plot_groups <- function(up, down, plot_count, up_per_plot, down_per_plot) {
    take_slice <- function(table, index, per_plot) {
      if (per_plot <= 0L || !nrow(table)) return(table[0, , drop = FALSE])
      first <- (index - 1L) * per_plot + 1L
      if (first > nrow(table)) return(table[0, , drop = FALSE])
      table[first:min(nrow(table), first + per_plot - 1L), , drop = FALSE]
    }
    lapply(seq_len(plot_count), function(index) {
      selected <- rbind(take_slice(up, index, up_per_plot), take_slice(down, index, down_per_plot))
      selected[order(selected$padj, na.last = TRUE), , drop = FALSE]
    })
  }
  volcano_gene_groups <- make_ranked_plot_groups(upregulated_for_plots, downregulated_for_plots, volcano_plot_count, heatmap_up_count, heatmap_down_count)
  heatmap_gene_groups <- make_ranked_plot_groups(upregulated_for_plots, downregulated_for_plots, heatmap_plot_count, heatmap_up_count, heatmap_down_count)
  render_volcano_plots <- analysis_mode != "omics_deseq2_color_only" || target_plot == "deseq2_volcano_plot"
  render_heatmaps <- analysis_mode != "omics_deseq2_color_only" || target_plot == "deseq2_heatmap_plot"
  volcano_plot_indices <- if (render_volcano_plots) seq_along(volcano_gene_groups) else integer(0)
  heatmap_plot_indices <- if (render_heatmaps) seq_along(heatmap_gene_groups) else integer(0)
  if (analysis_mode == "omics_deseq2_color_only") {
    target_groups <- if (target_plot == "deseq2_volcano_plot") volcano_gene_groups else heatmap_gene_groups
    if (target_plot_index > length(target_groups)) stop("The selected DESeq2 plot group is no longer available. Run DESeq2 again to refresh its plot list.")
    if (target_plot == "deseq2_volcano_plot") volcano_plot_indices <- target_plot_index else heatmap_plot_indices <- target_plot_index
  }

  # Render a volcano plot from tested genes, with editor-controlled labels, thresholds, and legend settings.
  palette <- resolve_palette(plot_colors$default %||% "set3", 12)
  volcano_plot_paths <- character(0)
  volcano_cfg <- label_config("deseq2_volcano_plot")
  volcano_data <- results_table[!is.na(results_table$padj) & !is.na(results_table$log2FoldChange), , drop = FALSE]
  volcano_data$neg_log10_padj <- -log10(pmax(volcano_data$padj, .Machine$double.xmin))
  volcano_colors <- c(Upregulated = palette[[1]], Downregulated = palette[[2]], `Not significant` = palette[[3]])
  volcano_shapes <- c(Upregulated = 16, Downregulated = 16, `Not significant` = 16)
  legend_items <- to_plain_list(to_plain_list(volcano_cfg$legend)$items)
  for (item in legend_items) {
    key <- as.character(item$analysis_key %||% item$key %||% "")
    color <- as.character(item$color %||% "")
    if (key %in% names(volcano_colors) && valid_color(color)) volcano_colors[[key]] <- color
    symbol <- tolower(trimws(as.character(item$symbol %||% "circle")))
    symbol <- gsub("[[:space:]-]+", "_", symbol)
    if (symbol %in% c("arrow_down", "downarrow", "arrowdown", "down_triangle", "downward_arrow", "downwards_arrow")) symbol <- "down_arrow"
    mark_type <- tolower(trimws(as.character(item$mark_type %||% item$markType %||% "point")))
    if (key %in% names(volcano_shapes) && mark_type == "point") {
      volcano_shapes[[key]] <- switch(symbol, square = 15, diamond = 18, triangle = 17, down_arrow = 25, plus = 3, cross = 4, circle = 16, 16)
    }
  }
  show_volcano_labels <- element_enabled(volcano_cfg, "show_gene_labels", TRUE)
  show_volcano_thresholds <- element_enabled(volcano_cfg, "show_threshold_lines", TRUE)
  if (render_volcano_plots) emit_progress(72, "DESeq2", "Create volcano plots")
  for (plot_index in volcano_plot_indices) {
    plot_genes <- volcano_gene_groups[[plot_index]]
    plot_genes$neg_log10_padj <- -log10(pmax(plot_genes$padj, .Machine$double.xmin))
    volcano_plot_path <- sub("\\.png$", sprintf("_volcano_%02d.png", plot_index), output_image, ignore.case = TRUE)
    volcano <- ggplot2::ggplot(volcano_data, ggplot2::aes(log2FoldChange, neg_log10_padj, color = classification, shape = classification, fill = classification)) +
      ggplot2::geom_point(alpha = 0.72, size = 1.5) +
      ggplot2::geom_point(data = plot_genes, size = 2.3, alpha = 1) +
      ggplot2::scale_color_manual(values = volcano_colors) +
      ggplot2::scale_fill_manual(values = volcano_colors, guide = "none") +
      ggplot2::scale_shape_manual(values = volcano_shapes, guide = "none") +
      ggplot2::guides(color = ggplot2::guide_legend(override.aes = list(shape = unname(volcano_shapes), fill = unname(volcano_colors)))) +
      ggplot2::labs(title = paste(group_of_interest, "vs", reference_group, "— significance group", plot_index, "of", length(volcano_gene_groups)), x = "Log2 fold change", y = expression(-log[10]("adjusted p-value")), color = "Classification") +
      ggplot2::theme_minimal()
    if (show_volcano_thresholds) volcano <- volcano + ggplot2::geom_vline(xintercept = c(-1, 1), linetype = "dashed", color = "grey45") + ggplot2::geom_hline(yintercept = -log10(alpha_val), linetype = "dashed", color = "grey45")
    if (show_volcano_labels && nrow(plot_genes)) {
      labels <- plot_genes
      labels$neg_log10_padj <- -log10(pmax(labels$padj, .Machine$double.xmin))
      volcano <- volcano + ggplot2::geom_text(data = labels, ggplot2::aes(label = gene_id), size = 2.5, check_overlap = TRUE, vjust = -0.5, show.legend = FALSE)
    }
    if (!element_enabled(volcano_cfg, "show_legend", TRUE)) volcano <- volcano + ggplot2::theme(legend.position = "none")
    volcano <- apply_editor_state(volcano, "deseq2_volcano_plot")
    ggplot2::ggsave(volcano_plot_path, volcano, width = 8, height = 6, dpi = 220, bg = "white")
    try(ggplot2::ggsave(sub("\\.png$", ".svg", volcano_plot_path, ignore.case = TRUE), volcano, width = 8, height = 6, device = if (requireNamespace("svglite", quietly = TRUE)) svglite::svglite else "svg", bg = "white"), silent = TRUE)
    volcano_plot_paths <- c(volcano_plot_paths, volcano_plot_path)
  }

  # Build a heatmap from the requested top significant genes using normalized counts and sample conditions.
  if (render_heatmaps) emit_progress(84, "DESeq2", "Create significant gene heatmaps")
  heatmap_paths <- character(0)
  heatmap_legend_fallback <- FALSE
  heatmap_condition_values <- as.character(metadata[[condition_column]])
  heatmap_condition_levels <- unique(heatmap_condition_values)
  heatmap_condition_colors <- stats::setNames(
    grDevices::hcl.colors(max(3L, length(heatmap_condition_levels)), "Set 2")[seq_along(heatmap_condition_levels)],
    heatmap_condition_levels
  )
  if (length(heatmap_condition_levels) == 2L) {
    control_level <- heatmap_condition_levels[grepl("control|ctrl", heatmap_condition_levels, ignore.case = TRUE)][1]
    treated_level <- heatmap_condition_levels[grepl("treated|treatment|case", heatmap_condition_levels, ignore.case = TRUE)][1]
    if (!is.na(control_level)) heatmap_condition_colors[[control_level]] <- "#00C9CC"
    if (!is.na(treated_level)) heatmap_condition_colors[[treated_level]] <- "#FA8F88"
    remaining <- setdiff(heatmap_condition_levels, c(control_level, treated_level))
    if (length(remaining)) heatmap_condition_colors[[remaining[[1]]]] <- "#FA8F88"
  }
  heatmap_condition_colors_used <- heatmap_condition_colors
  heatmap_expression_colors_used <- c(low = "#313695", high = "#A50026")
  for (plot_index in heatmap_plot_indices) {
    heatmap_genes <- heatmap_gene_groups[[plot_index]]
    heatmap_path <- sub("\\.png$", sprintf("_heatmap_%02d.png", plot_index), output_image, ignore.case = TRUE)
    if (nrow(heatmap_genes)) {
    # The panel counts determine the exact top genes shown here and labeled on the volcano plot.
    selected_ids <- heatmap_genes$gene_id
    normalized_counts <- DESeq2::counts(dds, normalized = TRUE)
    heatmap_matrix <- log2(normalized_counts[selected_ids, , drop = FALSE] + 1)
    variable <- apply(heatmap_matrix, 1, stats::sd) > 0
    heatmap_matrix <- heatmap_matrix[variable, , drop = FALSE]
  } else heatmap_matrix <- base::matrix(numeric(0), nrow = 0, ncol = 0)
  if (nrow(heatmap_matrix)) {
      heatmap_cfg <- label_config("deseq2_heatmap_plot")
      show_heatmap_legend <- element_enabled(heatmap_cfg, "show_legend", TRUE)
      condition_values <- as.character(metadata[[condition_column]])
      names(condition_values) <- as.character(metadata[[sample_id_column]])
      annotation_col <- data.frame(Condition = condition_values[colnames(heatmap_matrix)])
      rownames(annotation_col) <- colnames(heatmap_matrix)
      condition_colors <- heatmap_condition_colors
      heatmap_title <- paste("Significance group", plot_index, "of", length(heatmap_gene_groups), ":", group_of_interest, "vs", reference_group)
      if (!is.null(heatmap_cfg$title) && nzchar(trimws(as.character(heatmap_cfg$title[[1]])))) {
        heatmap_title <- as.character(heatmap_cfg$title[[1]])
      }
      heatmap_palette <- if (tolower(as.character(plot_colors$default %||% "set3")) == "set3") {
        resolve_palette("rdylbu", 12)
      } else palette
      heatmap_colors <- if (tolower(as.character(plot_colors$default %||% "set3")) == "set3" && requireNamespace("RColorBrewer", quietly = TRUE)) {
        grDevices::colorRampPalette(rev(RColorBrewer::brewer.pal(7, "RdYlBu")))(100)
      } else {
        grDevices::colorRampPalette(c(heatmap_palette[[length(heatmap_palette)]], "white", heatmap_palette[[1]]))(101)
      }
      heatmap_expression_colors <- c(low = heatmap_colors[[1]], high = heatmap_colors[[length(heatmap_colors)]])
      heatmap_legend_items <- to_plain_list(to_plain_list(heatmap_cfg$legend)$items)
      for (item in heatmap_legend_items) {
        key <- as.character(item$key %||% "")
        color <- as.character(item$color %||% "")
        if (!valid_color(color)) next
        if (key %in% names(condition_colors)) condition_colors[[key]] <- color
        if (key %in% c("expression_low", "expression_high")) heatmap_expression_colors[[sub("expression_", "", key)]] <- color
      }
      heatmap_condition_colors_used <- condition_colors
      heatmap_expression_colors_used <- heatmap_expression_colors
      if (!identical(heatmap_expression_colors[["low"]], heatmap_colors[[1]]) || !identical(heatmap_expression_colors[["high"]], heatmap_colors[[length(heatmap_colors)]])) {
        heatmap_colors <- grDevices::colorRampPalette(c(heatmap_expression_colors[["low"]], "white", heatmap_expression_colors[["high"]]))(length(heatmap_colors))
      }
      heatmap_result <- pheatmap::pheatmap(
        heatmap_matrix,
        scale = "row",
        cluster_rows = nrow(heatmap_matrix) > 1,
        cluster_cols = ncol(heatmap_matrix) > 1,
        clustering_distance_rows = "euclidean",
        clustering_distance_cols = "euclidean",
        clustering_method = "complete",
        annotation_col = annotation_col,
        annotation_colors = list(Condition = condition_colors),
        color = heatmap_colors,
        border_color = if (element_enabled(heatmap_cfg, "show_heatmap_cell_borders", TRUE)) "#999999" else NA,
        show_rownames = element_enabled(heatmap_cfg, "show_heatmap_row_labels", TRUE),
        show_colnames = element_enabled(heatmap_cfg, "show_heatmap_column_labels", TRUE),
        angle_col = 270,
        legend = show_heatmap_legend,
        annotation_legend = show_heatmap_legend,
        main = heatmap_title,
        silent = TRUE
      )
      heatmap <- heatmap_result$gtable
      title_index <- which(heatmap$layout$name == "main")
      if (length(title_index)) {
        title_grob <- heatmap$grobs[[title_index[[1]]]]
        if (valid_color(heatmap_cfg$title_color)) title_grob$gp$col <- as.character(heatmap_cfg$title_color[[1]])
        title_size <- suppressWarnings(as.numeric(heatmap_cfg$title_size %||% NA))
        if (is.finite(title_size) && title_size != 14) title_grob$gp$fontsize <- max(6, min(72, title_size))
        title_x <- suppressWarnings(as.numeric(heatmap_cfg$title_x_position %||% NA))
        title_y <- suppressWarnings(as.numeric(heatmap_cfg$title_y_position %||% NA))
        if (is.finite(title_x) && title_x != 50) title_grob$x <- grid::unit(max(0, min(100, title_x)) / 100, "npc")
        if (is.finite(title_y) && title_y != 50) title_grob$y <- grid::unit(1 - max(0, min(100, title_y)) / 100, "npc")
        heatmap$grobs[[title_index[[1]]]] <- title_grob
      }
      heatmap_width <- max(1, sum(grid::convertWidth(heatmap$widths, "in", valueOnly = TRUE)))
      heatmap_height <- max(1, sum(grid::convertHeight(heatmap$heights, "in", valueOnly = TRUE)))
      heatmap_save_error <- tryCatch({
        ggplot2::ggsave(heatmap_path, heatmap, width = heatmap_width, height = heatmap_height, dpi = 220, bg = "white")
        NULL
      }, error = function(error) error)
      if (inherits(heatmap_save_error, "error")) {
        # Preserve the clustered matrix when the graphics device cannot draw legends.
        heatmap_legend_fallback <- TRUE
        emit_progress(88, "DESeq2", "Retry clustered heatmap without legends")
        heatmap_result <- pheatmap::pheatmap(
          heatmap_matrix, scale = "row", cluster_rows = nrow(heatmap_matrix) > 1, cluster_cols = ncol(heatmap_matrix) > 1,
          clustering_distance_rows = "euclidean", clustering_distance_cols = "euclidean", clustering_method = "complete",
          annotation_col = annotation_col, annotation_colors = list(Condition = condition_colors),
          color = heatmap_colors,
          border_color = if (element_enabled(heatmap_cfg, "show_heatmap_cell_borders", TRUE)) "#999999" else NA,
          show_rownames = element_enabled(heatmap_cfg, "show_heatmap_row_labels", TRUE),
          show_colnames = element_enabled(heatmap_cfg, "show_heatmap_column_labels", TRUE),
          angle_col = 270, legend = FALSE, annotation_legend = FALSE, main = heatmap_title, silent = TRUE
        )
        heatmap <- heatmap_result$gtable
        heatmap_width <- max(1, sum(grid::convertWidth(heatmap$widths, "in", valueOnly = TRUE)))
        heatmap_height <- max(1, sum(grid::convertHeight(heatmap$heights, "in", valueOnly = TRUE)))
        ggplot2::ggsave(heatmap_path, heatmap, width = heatmap_width, height = heatmap_height, dpi = 220, bg = "white")
      }
      try(ggplot2::ggsave(sub("\\.png$", ".svg", heatmap_path, ignore.case = TRUE), heatmap, width = heatmap_width, height = heatmap_height, device = if (requireNamespace("svglite", quietly = TRUE)) svglite::svglite else "svg", bg = "white"), silent = TRUE)
      heatmap_paths <- c(heatmap_paths, heatmap_path)
    }
  }

  # Convert data frames to the row/column JSON shape consumed by the results panel.
  serialize_table <- function(value) list(columns = names(value), rows = lapply(seq_len(nrow(value)), function(index) as.list(value[index, , drop = FALSE])))
  volcano_legend_items <- stats::setNames(
    lapply(names(volcano_colors), function(key) {
      symbol <- names(which(c(circle = 16, square = 15, diamond = 18, triangle = 17, down_arrow = 25, plus = 3, cross = 4) == volcano_shapes[[key]]))
      list(key = key, label = key, color = volcano_colors[[key]], markType = "point", symbol = if (length(symbol)) symbol[[1]] else "circle")
    }),
    names(volcano_colors)
  )
  # Return comparison metadata, all result tables, and generated plot paths to the UI.
  result <- list(
    mode = "omics_deseq2",
    test_type = "DESeq2 differential expression",
    comparison = paste(group_of_interest, "vs", reference_group),
    condition_column = condition_column,
    sample_id_column = sample_id_column,
    reference_group = reference_group,
    group_of_interest = group_of_interest,
    tested_gene_count = nrow(results_table),
    significant_gene_count = nrow(upregulated) + nrow(downregulated),
    upregulated_gene_count = nrow(upregulated),
    downregulated_gene_count = nrow(downregulated),
    alpha = alpha_val,
    lfc_cutoff = 1,
    summary_rows = lapply(seq_len(nrow(summary_rows)), function(index) as.list(summary_rows[index, , drop = FALSE])),
    conclusion = paste(conclusion, collapse = "\n"),
    qc_plot_paths = if (exists("qc_plot_paths")) as.list(qc_plot_paths) else list(),
    qc_plot_titles = if (exists("qc_plot_titles")) as.list(qc_plot_titles) else list(),
    deSeq2_tables = list(all = serialize_table(results_table), upregulated = serialize_table(upregulated), downregulated = serialize_table(downregulated), treatedControl = serialize_table(results_table)),
    plot_generated = TRUE,
    plot_path = if (length(volcano_plot_paths)) volcano_plot_paths[[1]] else NULL,
    volcano_plot_path = if (length(volcano_plot_paths)) volcano_plot_paths[[1]] else NULL,
    volcano_plot_paths = as.list(volcano_plot_paths),
    volcano_legend_items = volcano_legend_items,
    volcano_plot_total = length(volcano_gene_groups),
    heatmap_path = if (length(heatmap_paths)) heatmap_paths[[1]] else NULL,
    heatmap_paths = as.list(heatmap_paths),
    heatmap_condition_colors = as.list(heatmap_condition_colors_used),
    heatmap_expression_colors = as.list(heatmap_expression_colors_used),
    heatmap_plot_total = length(heatmap_gene_groups),
    plot_refresh_target = if (analysis_mode == "omics_deseq2_color_only") target_plot else "",
    plot_refresh_index = if (analysis_mode == "omics_deseq2_color_only") target_plot_index else NULL,
    heatmap_generated = length(heatmap_paths) > 0,
    heatmap_legend_fallback = heatmap_legend_fallback
  )
  cat(jsonlite::toJSON(result, auto_unbox = TRUE, na = "null", nan = "null", inf = "null"))
}, error = function(error) {
  # Report failures using the same JSON channel as successful results.

  if (!requireNamespace("jsonlite", quietly = TRUE)) cat(sprintf('{"error":"%s"}', gsub('"', '\\"', conditionMessage(error))))
  else cat(jsonlite::toJSON(list(error = conditionMessage(error)), auto_unbox = TRUE))
})
