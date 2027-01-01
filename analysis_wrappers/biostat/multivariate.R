# Biostat process wrapper: multivariate.
# This module runs in the shared analysis_wrapper.R process and uses its input, DEM, and result helpers.

  # MULTIVARIATE ANALYSIS MODE
  if (startsWith(base_analysis_mode, "multivariate")) {
    invisible(load_pkgs(multivariate_pkgs))
    
    # Parse predictors from group_var
    predictors <- trimws(unlist(strsplit(group_var, ",")))
    predictors <- predictors[predictors != ""]

    is_pca_mode <- base_analysis_mode %in% c("multivariate_pca", "multivariate_pca_biplot")
    is_ca_mode <- base_analysis_mode == "multivariate_ca"
    is_mca_mode <- base_analysis_mode == "multivariate_mca"
    is_bca_mode <- base_analysis_mode == "multivariate_bca"
    is_coinertia_mode <- base_analysis_mode == "multivariate_coinertia"
    is_hclust_mode <- base_analysis_mode == "multivariate_hclust"
    ca_mca_auto_bin_numeric <- parse_logical_flag(plot_colors_list[["ca_mca_auto_bin_numeric"]], default = FALSE)
    ca_mca_bin_count <- 5L
    if (!is.null(plot_colors_list[["ca_mca_bin_count"]])) {
      parsed_bin_count <- suppressWarnings(as.integer(plot_colors_list[["ca_mca_bin_count"]][1]))
      if (is.finite(parsed_bin_count)) {
        ca_mca_bin_count <- as.integer(max(3L, min(20L, parsed_bin_count)))
      }
    }
    ca_mca_bin_variables <- character(0)
    if (!is.null(plot_colors_list[["ca_mca_bin_variables"]])) {
      raw_bin_vars <- plot_colors_list[["ca_mca_bin_variables"]]
      raw_bin_vars <- unlist(raw_bin_vars, use.names = FALSE)
      raw_bin_vars <- trimws(as.character(raw_bin_vars))
      raw_bin_vars <- raw_bin_vars[!is.na(raw_bin_vars) & raw_bin_vars != ""]
      if (length(raw_bin_vars) == 1 && grepl(",", raw_bin_vars[[1]], fixed = TRUE)) {
        raw_bin_vars <- trimws(unlist(strsplit(raw_bin_vars[[1]], ",", fixed = TRUE)))
      }
      ca_mca_bin_variables <- unique(raw_bin_vars[raw_bin_vars != ""])
    }
    coinertia_block_y <- character(0)
    if (isTRUE(is_coinertia_mode)) {
      coinertia_block_y <- trimws(unlist(strsplit(group_var2, ",")))
      coinertia_block_y <- unique(coinertia_block_y[coinertia_block_y != ""])
    }
    
    if (isTRUE(is_coinertia_mode)) {
      if (length(predictors) < 1) {
        cat(toJSON(list(error = "Co-inertia requires at least 1 variable in Block X."), auto_unbox = TRUE))
        quit(save = "no")
      }
      if (length(coinertia_block_y) < 1) {
        cat(toJSON(list(error = "Co-inertia requires at least 1 variable in Block Y."), auto_unbox = TRUE))
        quit(save = "no")
      }
      overlap_xy <- intersect(predictors, coinertia_block_y)
      if (length(overlap_xy) > 0) {
        cat(toJSON(list(error = paste0(
          "Co-inertia blocks must be disjoint. Move these variable(s) to one block only: ",
          paste(overlap_xy, collapse = ", "),
          "."
        )), auto_unbox = TRUE))
        quit(save = "no")
      }
    } else if (length(predictors) < 2) {
      cat(toJSON(list(error = "Multivariate analysis requires at least 2 variables."), auto_unbox = TRUE))
      quit(save = "no")
    }
    
    # Validate columns
    vars_for_validation <- if (isTRUE(is_coinertia_mode)) unique(c(predictors, coinertia_block_y)) else predictors
    missing <- setdiff(vars_for_validation, colnames(data))
    if (length(missing) > 0) {
      cat(toJSON(list(error = paste("Variables not found:", paste(missing, collapse=", "))), auto_unbox = TRUE))
      quit(save = "no")
    }
    
    # Prepare data subset
    vars_to_use <- predictors
    grouping_var_name <- NULL
    if (isTRUE(is_coinertia_mode)) {
      vars_to_use <- unique(c(vars_to_use, coinertia_block_y))
    }
    
    # Optional grouping/class variable for PCA/BCA/MCA (when provided and valid).
    if ((is_pca_mode || is_bca_mode || is_mca_mode) && response_var != "" && response_var != "null" && response_var %in% names(data)) {
        if (!response_var %in% vars_to_use) {
             vars_to_use <- c(predictors, response_var)
        }
        grouping_var_name <- response_var
    }
    
    # Subset and handle missing values
    data_subset <- data[, vars_to_use, drop = FALSE]
    data_subset <- na.omit(data_subset)
    
    if (nrow(data_subset) < 3) {
      cat(toJSON(list(error = "Not enough data points (need at least 3 complete cases)."), auto_unbox = TRUE))
      quit(save = "no")
    }
    
    # Extract predictor data for analysis
    predictor_data <- data_subset[, predictors, drop = FALSE]
    categorical_predictor_data <- predictor_data
    ca_mca_binned_vars <- character(0)
    ca_mca_bin_level_map <- list()

    discretize_numeric_for_ca_mca <- function(raw_values, n_bins = 5L) {
      values_chr <- trimws(as.character(raw_values))
      values_chr[values_chr == ""] <- NA_character_
      numeric_values <- suppressWarnings(as.numeric(raw_values))
      valid_numeric <- is.finite(numeric_values)
      unique_count <- length(unique(numeric_values[valid_numeric]))
      if (sum(valid_numeric) < 2 || unique_count < 2) {
        return(list(values = values_chr, binned = FALSE, levels = character(0)))
      }

      binned <- tryCatch(
        cut(numeric_values, breaks = n_bins, include.lowest = TRUE, dig.lab = 7, ordered_result = TRUE),
        error = function(e) NULL
      )
      if (is.null(binned)) {
        quantile_breaks <- tryCatch(
          unique(stats::quantile(numeric_values[valid_numeric], probs = seq(0, 1, length.out = n_bins + 1), na.rm = TRUE, type = 7)),
          error = function(e) numeric(0)
        )
        if (length(quantile_breaks) >= 2) {
          binned <- tryCatch(
            cut(numeric_values, breaks = quantile_breaks, include.lowest = TRUE, dig.lab = 7, ordered_result = TRUE),
            error = function(e) NULL
          )
        }
      }
      if (is.null(binned)) {
        return(list(values = values_chr, binned = FALSE, levels = character(0)))
      }

      binned_chr <- as.character(binned)
      binned_chr[binned_chr == ""] <- NA_character_
      if (length(unique(na.omit(binned_chr))) < 2) {
        return(list(values = values_chr, binned = FALSE, levels = character(0)))
      }
      binned_levels <- levels(binned)
      binned_levels <- trimws(as.character(binned_levels))
      binned_levels <- binned_levels[!is.na(binned_levels) & binned_levels != ""]
      list(values = binned_chr, binned = TRUE, levels = unique(binned_levels))
    }

    build_interval_summary_for_values <- function(values, level_order = character(0)) {
      values_chr <- trimws(as.character(values))
      values_chr[values_chr == ""] <- NA_character_
      values_chr <- values_chr[!is.na(values_chr)]
      if (length(values_chr) == 0) {
        return(NULL)
      }

      ordered_levels <- trimws(as.character(level_order))
      ordered_levels <- ordered_levels[!is.na(ordered_levels) & ordered_levels != ""]
      ordered_levels <- unique(ordered_levels)

      if (length(ordered_levels) > 0) {
        present_levels <- unique(values_chr)
        extra_levels <- setdiff(sort(present_levels), ordered_levels)
        final_levels <- c(ordered_levels, extra_levels)
        counts <- table(factor(values_chr, levels = final_levels), useNA = "no")
      } else {
        counts <- sort(table(values_chr, useNA = "no"), decreasing = TRUE)
      }

      data.frame(
        Interval = names(counts),
        Count = as.numeric(counts),
        stringsAsFactors = FALSE,
        row.names = NULL
      )
    }

    is_interval_like_label <- function(label_value) {
      label_text <- trimws(as.character(label_value))
      if (!nzchar(label_text)) {
        return(FALSE)
      }
      grepl(
        "^\\s*[\\[(]\\s*[-+]?\\d*\\.?\\d+(?:[eE][-+]?\\d+)?\\s*,\\s*[-+]?\\d*\\.?\\d+(?:[eE][-+]?\\d+)?\\s*[\\])]\\s*$",
        label_text,
        perl = TRUE
      )
    }

    format_interval_labels <- function(label_values, prefix = "Int", show_alias = FALSE, hide_original = FALSE) {
      labels_chr <- as.character(label_values)
      if (length(labels_chr) == 0) {
        return(character(0))
      }
      interval_mask <- vapply(labels_chr, is_interval_like_label, logical(1))
      if (!any(interval_mask)) {
        return(labels_chr)
      }
      if (!isTRUE(show_alias) && !isTRUE(hide_original)) {
        return(labels_chr)
      }
      formatted <- labels_chr
      alias_values <- paste0(prefix, seq_len(sum(interval_mask)))
      if (isTRUE(hide_original)) {
        formatted[interval_mask] <- alias_values
      } else {
        formatted[interval_mask] <- paste0(labels_chr[interval_mask], "\n", alias_values)
      }
      formatted
    }

    build_ca_contingency_table_payload <- function(tab, row_var_name, col_var_name, binned_vars = character(0)) {
      if (is.null(tab) || length(dim(tab)) != 2) {
        return(NULL)
      }

      display_table <- tab
      display_row_var <- row_var_name
      display_col_var <- col_var_name
      binned_vars <- unique(trimws(as.character(binned_vars)))
      binned_vars <- binned_vars[!is.na(binned_vars) & binned_vars != ""]

      if (length(binned_vars) > 0) {
        binned_target <- binned_vars[[1]]
        if (!identical(display_row_var, binned_target) && identical(display_col_var, binned_target)) {
          display_table <- t(display_table)
          display_row_var <- binned_target
          other_var <- setdiff(c(row_var_name, col_var_name), binned_target)
          if (length(other_var) > 0) {
            display_col_var <- other_var[[1]]
          }
        }
      }

      table_df <- as.data.frame.matrix(display_table, stringsAsFactors = FALSE)
      table_df <- data.frame(Interval = rownames(table_df), table_df, stringsAsFactors = FALSE, check.names = FALSE)
      rownames(table_df) <- NULL

      row_label <- if (display_row_var %in% binned_vars) {
        paste0(display_row_var, " interval")
      } else {
        display_row_var
      }

      list(
        title = paste0("Contingency table (", display_row_var, " category × ", display_col_var, ")"),
        row_variable = display_row_var,
        row_label = row_label,
        column_variable = display_col_var,
        column_levels = colnames(display_table),
        rows = table_df
      )
    }
    
    # Extract grouping col if applicable
    grouping_col <- NULL
    if (!is.null(grouping_var_name)) {
        grouping_col <- as.factor(data_subset[[grouping_var_name]])
    }
    
    # Numeric matrix is required for PCA/BCA/kmeans branches; CA/MCA use categorical data.
    # Hclust supports mixed predictors via internal preprocessing.
    num_data <- NULL
    if (!(is_ca_mode || is_mca_mode || is_coinertia_mode || is_hclust_mode)) {
      num_data <- predictor_data
      non_num <- !sapply(num_data, is.numeric)
      if (any(non_num)) {
        cat(toJSON(list(error = "All selected predictor variables must be numeric for this multivariate method."), auto_unbox = TRUE))
        quit(save = "no")
      }
    } else if (isTRUE(is_hclust_mode)) {
      num_data <- predictor_data
    } else if (isTRUE(is_ca_mode || is_mca_mode)) {
      for (v in predictors) {
        current_values <- predictor_data[[v]]
        should_bin_numeric <- isTRUE(is_ca_mode) &&
          isTRUE(ca_mca_auto_bin_numeric) &&
          is.numeric(current_values) &&
          (length(ca_mca_bin_variables) == 0 || v %in% ca_mca_bin_variables)
        if (isTRUE(should_bin_numeric)) {
          binned_result <- discretize_numeric_for_ca_mca(current_values, ca_mca_bin_count)
          categorical_predictor_data[[v]] <- binned_result$values
          if (isTRUE(binned_result$binned)) {
            ca_mca_binned_vars <- c(ca_mca_binned_vars, v)
            ca_mca_bin_level_map[[v]] <- binned_result$levels
          }
        } else {
          char_values <- trimws(as.character(current_values))
          char_values[char_values == ""] <- NA_character_
          categorical_predictor_data[[v]] <- char_values
        }
      }
    }
    
    result_list <- list(
      mode = base_analysis_mode,
      predictors = predictors,
      n_samples = nrow(data_subset)
    )
    if (!is.null(grouping_var_name)) {
      result_list$grouping_variable <- grouping_var_name
    }
    if (isTRUE(is_coinertia_mode)) {
      result_list$coinertia_block_y_variables <- coinertia_block_y
    }
    if (isTRUE(is_ca_mode)) {
      result_list$ca_mca_numeric_binning <- list(
        enabled = isTRUE(ca_mca_auto_bin_numeric),
        bins_requested = as.numeric(ca_mca_bin_count),
        requested_variables = unique(intersect(ca_mca_bin_variables, predictors)),
        transformed_variables = unique(ca_mca_binned_vars)
      )
    }

    if (base_analysis_mode == "multivariate_ca") {
      # CA (Correspondence Analysis) on a 2-way contingency table built from exactly two selected variables.
      if (length(predictors) != 2) {
        cat(toJSON(list(error = "CA requires exactly 2 variables."), auto_unbox = TRUE))
        quit(save = "no")
      }

      ca_vars <- predictors
      ca_notes <- character(0)
      ca_plot_labels_cfg <- to_plain_list(resolve_labels_for_plot("analysis_plot"))
      include_ca_chi_square <- resolve_plot_element_flag(ca_plot_labels_cfg, "show_ca_chi_square", FALSE)
      show_ca_biplot_mode <- resolve_plot_element_flag(ca_plot_labels_cfg, "show_ca_biplot_mode", TRUE)
      show_ca_biplot_arrows <- resolve_plot_element_flag(ca_plot_labels_cfg, "show_ca_biplot_arrows", FALSE)
      show_ca_row_points <- resolve_plot_element_flag(ca_plot_labels_cfg, "show_ca_row_points", TRUE)
      show_ca_column_points <- resolve_plot_element_flag(ca_plot_labels_cfg, "show_ca_column_points", TRUE)
      if (isTRUE(show_ca_biplot_mode)) {
        show_ca_row_points <- TRUE
        show_ca_column_points <- TRUE
      }
      if (isTRUE(show_ca_biplot_arrows)) {
        show_ca_row_points <- TRUE
        show_ca_column_points <- TRUE
      }
      show_ca_labels <- resolve_plot_element_flag(ca_plot_labels_cfg, "show_ca_labels", TRUE)
      show_ca_legend <- resolve_plot_element_flag(ca_plot_labels_cfg, "show_legend", TRUE)
      show_ca_interval_short_names <- resolve_plot_element_flag(ca_plot_labels_cfg, "show_ca_interval_short_names", FALSE)
      hide_ca_interval_values <- resolve_plot_element_flag(ca_plot_labels_cfg, "hide_ca_interval_values", FALSE)
      legacy_show_ca_interval_alias <- resolve_plot_element_flag(ca_plot_labels_cfg, "show_ca_interval_alias", FALSE)
      show_ca_interval_short_names <- isTRUE(show_ca_interval_short_names) || isTRUE(legacy_show_ca_interval_alias) || isTRUE(hide_ca_interval_values)
      ca_label_nudge_x <- resolve_plot_element_numeric(ca_plot_labels_cfg, "point_label_nudge_x", 0, -2, 2)
      ca_label_nudge_y <- resolve_plot_element_numeric(ca_plot_labels_cfg, "point_label_nudge_y", 0, -2, 2)
      result_list$ca_chi_square_enabled <- isTRUE(include_ca_chi_square)
      ca_binned_vars <- intersect(ca_vars, ca_mca_binned_vars)
      if (length(ca_binned_vars) > 0) {
        ca_notes <- c(
          ca_notes,
          paste0(
            "Numeric variable(s) discretized into ",
            as.integer(ca_mca_bin_count),
            " intervals before CA: ",
            paste(ca_binned_vars, collapse = ", "),
            "."
          )
        )
      }

       x_vals <- trimws(as.character(categorical_predictor_data[[ca_vars[1]]]))
       y_vals <- trimws(as.character(categorical_predictor_data[[ca_vars[2]]]))
       valid_mask <- !is.na(x_vals) & !is.na(y_vals) & x_vals != "" & y_vals != ""
       x_vals <- x_vals[valid_mask]
       y_vals <- y_vals[valid_mask]

      build_present_level_order <- function(var_name, values_chr) {
        present_levels <- unique(values_chr[!is.na(values_chr) & values_chr != ""])
        if (length(present_levels) == 0) {
          return(character(0))
        }
        if (!(var_name %in% ca_binned_vars)) {
          return(sort(present_levels))
        }
        mapped_levels <- ca_mca_bin_level_map[[var_name]]
        mapped_levels <- trimws(as.character(mapped_levels))
        mapped_levels <- mapped_levels[!is.na(mapped_levels) & mapped_levels != ""]
        mapped_levels <- unique(mapped_levels)
        if (length(mapped_levels) == 0) {
          return(sort(present_levels))
        }
        ordered_present <- mapped_levels[mapped_levels %in% present_levels]
        extras <- present_levels[!present_levels %in% ordered_present]
        c(ordered_present, extras)
      }

      x_level_order <- build_present_level_order(ca_vars[1], x_vals)
      y_level_order <- build_present_level_order(ca_vars[2], y_vals)
      x_vals_for_table <- factor(x_vals, levels = x_level_order, ordered = TRUE)
      y_vals_for_table <- factor(y_vals, levels = y_level_order, ordered = TRUE)
       result_list$n_samples <- as.numeric(length(x_vals))

       if (length(x_vals) < 5) {
         cat(toJSON(list(error = "CA requires at least 5 non-missing paired observations."), auto_unbox = TRUE))
         quit(save = "no")
       }

      cont_table <- table(x_vals_for_table, y_vals_for_table, useNA = "no")
      if (nrow(cont_table) < 2 || ncol(cont_table) < 2) {
        cat(toJSON(list(error = "CA requires at least 2 row levels and 2 column levels."), auto_unbox = TRUE))
        quit(save = "no")
      }
      ca_contingency_payload <- build_ca_contingency_table_payload(
        cont_table,
        ca_vars[1],
        ca_vars[2],
        ca_binned_vars
      )
      if (!is.null(ca_contingency_payload)) {
        result_list$ca_interval_contingency_table <- ca_contingency_payload
      }
      max_dims_theoretical <- max(1, min(nrow(cont_table) - 1, ncol(cont_table) - 1))

      total_n <- as.numeric(sum(cont_table))
      if (isTRUE(include_ca_chi_square)) {
        chi_sq_res <- tryCatch(suppressWarnings(stats::chisq.test(cont_table, correct = FALSE)), error = function(e) NULL)
        if (!is.null(chi_sq_res)) {
          expected_mat <- chi_sq_res$expected
          expected_total <- as.numeric(length(expected_mat))
          expected_lt5 <- as.numeric(sum(expected_mat < 5, na.rm = TRUE))
          expected_lt1 <- as.numeric(sum(expected_mat < 1, na.rm = TRUE))
          expected_lt5_pct <- if (is.finite(expected_total) && expected_total > 0) {
            round((expected_lt5 / expected_total) * 100, 2)
          } else {
            NA_real_
          }
          min_dim_for_v <- min(nrow(cont_table) - 1, ncol(cont_table) - 1)
          chi_sq_stat <- as.numeric(chi_sq_res$statistic)
          cramers_v <- if (is.finite(chi_sq_stat) && is.finite(total_n) && total_n > 0 && min_dim_for_v > 0) {
            sqrt(chi_sq_stat / (total_n * min_dim_for_v))
          } else {
            NA_real_
          }
          result_list$ca_chi_square <- list(
            statistic = chi_sq_stat,
            df = as.numeric(chi_sq_res$parameter),
            p_value = as.numeric(chi_sq_res$p.value),
            method = as.character(chi_sq_res$method),
            cramers_v = as.numeric(cramers_v),
            expected_cells_lt_5 = expected_lt5,
            expected_cells_lt_1 = expected_lt1,
            expected_cells_total = expected_total,
            expected_cells_lt_5_pct = expected_lt5_pct,
            expected_min = as.numeric(min(expected_mat, na.rm = TRUE))
          )
          if ((is.finite(expected_lt1) && expected_lt1 > 0) || (is.finite(expected_lt5_pct) && expected_lt5_pct > 20)) {
            ca_notes <- c(ca_notes, "Chi-square approximation caution: expected counts are low in part of the table.")
          }
        } else {
          result_list$ca_chi_square <- list(error = "Chi-square test could not be computed.")
          ca_notes <- c(ca_notes, "Chi-square test could not be computed for this contingency table.")
        }
      }
      p_mat <- cont_table / total_n
      row_margins <- as.numeric(rowSums(p_mat))
      col_margins <- as.numeric(colSums(p_mat))

       if (any(row_margins <= 0) || any(col_margins <= 0)) {
         cat(toJSON(list(error = "CA failed: contingency table has empty margins."), auto_unbox = TRUE))
         quit(save = "no")
       }

       dr_inv_sqrt <- diag(1 / sqrt(row_margins), nrow = length(row_margins), ncol = length(row_margins))
       dc_inv_sqrt <- diag(1 / sqrt(col_margins), nrow = length(col_margins), ncol = length(col_margins))
       centered <- p_mat - row_margins %*% t(col_margins)
       s_mat <- dr_inv_sqrt %*% centered %*% dc_inv_sqrt
       sv <- svd(s_mat)

      singular_vals <- as.numeric(sv$d)
      eigen_vals_all <- singular_vals^2
      keep_idx <- which(is.finite(eigen_vals_all) & eigen_vals_all > .Machine$double.eps)
      if (length(keep_idx) == 0) {
        cat(toJSON(list(error = "CA failed: no positive dimensions were found."), auto_unbox = TRUE))
        quit(save = "no")
      }
      retained_dims <- length(keep_idx)
      if (retained_dims <= 1) {
        ca_notes <- c(
          ca_notes,
          paste0(
            "Only one informative CA dimension was retained (table size: ",
            nrow(cont_table), " x ", ncol(cont_table),
            ", theoretical maximum: ", max_dims_theoretical, ")."
          )
        )
      } else if (retained_dims < max_dims_theoretical) {
        ca_notes <- c(
          ca_notes,
          paste0(
            "CA retained ", retained_dims,
            " informative dimensions (theoretical maximum: ", max_dims_theoretical, ")."
          )
        )
      }

       singular_keep <- singular_vals[keep_idx]
       eigen_vals <- eigen_vals_all[keep_idx]
       variance_pct <- round((eigen_vals / sum(eigen_vals)) * 100, 2)
       cum_variance <- cumsum(variance_pct)
       dim_names <- paste0("Dim", seq_along(eigen_vals))

       d_keep <- diag(singular_keep, nrow = length(singular_keep), ncol = length(singular_keep))
       row_coords <- dr_inv_sqrt %*% sv$u[, keep_idx, drop = FALSE] %*% d_keep
       col_coords <- dc_inv_sqrt %*% sv$v[, keep_idx, drop = FALSE] %*% d_keep

       row_coord_df <- data.frame(Level = rownames(cont_table), row_coords, check.names = FALSE, stringsAsFactors = FALSE)
       col_coord_df <- data.frame(Level = colnames(cont_table), col_coords, check.names = FALSE, stringsAsFactors = FALSE)
       colnames(row_coord_df)[-1] <- dim_names
       colnames(col_coord_df)[-1] <- dim_names

      dim1_idx <- 1
      has_second_dim <- ncol(row_coords) >= 2 && ncol(col_coords) >= 2
      row_dim2_vals <- if (has_second_dim) row_coords[, 2] else rep(0.08, nrow(row_coords))
      col_dim2_vals <- if (has_second_dim) col_coords[, 2] else rep(-0.08, nrow(col_coords))
      row_plot_labels <- rownames(cont_table)
      col_plot_labels <- colnames(cont_table)
      if (isTRUE(show_ca_interval_short_names) || isTRUE(hide_ca_interval_values)) {
        row_plot_labels <- format_interval_labels(
          row_plot_labels,
          prefix = "Int",
          show_alias = isTRUE(show_ca_interval_short_names),
          hide_original = isTRUE(hide_ca_interval_values)
        )
        col_plot_labels <- format_interval_labels(
          col_plot_labels,
          prefix = "Int",
          show_alias = isTRUE(show_ca_interval_short_names),
          hide_original = isTRUE(hide_ca_interval_values)
        )
      }
      row_plot_df <- data.frame(
        label = row_plot_labels,
        Dim1 = as.numeric(row_coords[, dim1_idx]),
        Dim2 = as.numeric(row_dim2_vals),
        Type = "Row",
        stringsAsFactors = FALSE
      )
      col_plot_df <- data.frame(
        label = col_plot_labels,
        Dim1 = as.numeric(col_coords[, dim1_idx]),
        Dim2 = as.numeric(col_dim2_vals),
        Type = "Column",
        stringsAsFactors = FALSE
      )

       result_list$eigenvalues <- data.frame(
         PC = dim_names,
         Eigenvalue = round(eigen_vals, 4),
         Variance_Percent = variance_pct,
         Cumulative_Percent = cum_variance
       )
      result_list$ca_summary <- list(
        row_variable = ca_vars[1],
        column_variable = ca_vars[2],
        row_levels = as.numeric(nrow(cont_table)),
        col_levels = as.numeric(ncol(cont_table)),
        total_n = total_n,
        theoretical_max_dimensions = as.numeric(max_dims_theoretical),
        retained_dimensions = as.numeric(retained_dims)
      )
      result_list$ca_row_coordinates <- row_coord_df
      result_list$ca_col_coordinates <- col_coord_df
      if (length(ca_binned_vars) > 0) {
        interval_tables <- list()
        for (binned_var in ca_binned_vars) {
          var_values <- categorical_predictor_data[[binned_var]][valid_mask]
          interval_df <- build_interval_summary_for_values(var_values, ca_mca_bin_level_map[[binned_var]])
          if (!is.null(interval_df) && nrow(interval_df) > 0) {
            interval_tables[[length(interval_tables) + 1]] <- list(
              variable = binned_var,
              intervals = interval_df
            )
          }
        }
        if (length(interval_tables) > 0) {
          result_list$ca_mca_interval_tables <- interval_tables
        }
      }
      if (length(ca_notes) > 0) {
        result_list$ca_notes <- unique(ca_notes)
        result_list$ca_note <- result_list$ca_notes[[1]]
      }

      ca_plot_error <- NULL
      tryCatch({
        library(ggplot2)
        x_label <- paste0("Dim1 (", variance_pct[1], "%)")
        y_label <- if (length(variance_pct) >= 2) paste0("Dim2 (", variance_pct[2], "%)") else "Single CA dimension (offset display)"
        subtitle_parts <- character(0)
        if (length(variance_pct) < 2) {
          subtitle_parts <- c(subtitle_parts, "Only one CA dimension is available for this contingency table.")
        }
        ca_chi_square_result <- result_list[["ca_chi_square", exact = TRUE]]
        if (is.list(ca_chi_square_result) && is.null(ca_chi_square_result$error)) {
          chi_sq_stat <- suppressWarnings(as.numeric(ca_chi_square_result$statistic))
          chi_sq_df <- suppressWarnings(as.integer(ca_chi_square_result$df))
          chi_sq_p <- suppressWarnings(as.numeric(ca_chi_square_result$p_value))
          chi_sq_p_text <- if (is.finite(chi_sq_p) && chi_sq_p < 1e-04) {
            format(chi_sq_p, scientific = TRUE, digits = 3)
          } else if (is.finite(chi_sq_p)) {
            format(round(chi_sq_p, 4), nsmall = 4)
          } else {
            "NA"
          }
          chi_sq_text <- paste0(
            "Chi-square = ",
            if (is.finite(chi_sq_stat)) format(round(chi_sq_stat, 3), nsmall = 3) else "NA",
            " (df = ",
            if (is.finite(chi_sq_df)) chi_sq_df else "NA",
            "), p = ",
            chi_sq_p_text
          )
          subtitle_parts <- c(subtitle_parts, chi_sq_text)
        }
        subtitle_text <- if (length(subtitle_parts) > 0) paste(subtitle_parts, collapse = " | ") else NULL
        p_ca <- ggplot() +
          geom_hline(yintercept = 0, linetype = "dashed", color = "#94a3b8", linewidth = 0.4) +
          geom_vline(xintercept = 0, linetype = "dashed", color = "#94a3b8", linewidth = 0.4)

        if (isTRUE(show_ca_biplot_arrows)) {
          subtitle_parts <- c(subtitle_parts, "Biplot arrows enabled")
          p_ca <- p_ca +
            geom_segment(
              data = row_plot_df,
              aes(x = 0, y = 0, xend = Dim1, yend = Dim2, color = Type),
              linewidth = 0.42,
              alpha = 0.5,
              arrow = arrow(length = grid::unit(0.13, "cm")),
              show.legend = FALSE
            ) +
            geom_segment(
              data = col_plot_df,
              aes(x = 0, y = 0, xend = Dim1, yend = Dim2, color = Type),
              linewidth = 0.45,
              alpha = 0.55,
              linetype = "dashed",
              arrow = arrow(length = grid::unit(0.13, "cm")),
              show.legend = FALSE
            )
          subtitle_text <- if (length(subtitle_parts) > 0) paste(subtitle_parts, collapse = " | ") else NULL
        }

        if (isTRUE(show_ca_row_points)) {
          p_ca <- p_ca +
            geom_point(
              data = row_plot_df,
              aes(x = Dim1, y = Dim2, color = Type),
              size = 3.2,
              alpha = 0.85,
              shape = 16
            )
        }
        if (isTRUE(show_ca_column_points)) {
          p_ca <- p_ca +
            geom_point(
              data = col_plot_df,
              aes(x = Dim1, y = Dim2, color = Type),
              size = 3.2,
              alpha = 0.9,
              shape = 17
            )
        }
        if (isTRUE(show_ca_labels) && isTRUE(show_ca_row_points)) {
          p_ca <- p_ca +
            geom_text(
              data = row_plot_df,
              aes(x = Dim1 + ca_label_nudge_x, y = Dim2 + ca_label_nudge_y, label = label, color = Type),
              vjust = -0.8,
              size = 3.2,
              fontface = "bold",
              show.legend = FALSE
            )
        }
        if (isTRUE(show_ca_labels) && isTRUE(show_ca_column_points)) {
          p_ca <- p_ca +
            geom_text(
              data = col_plot_df,
              aes(x = Dim1 + ca_label_nudge_x, y = Dim2 + ca_label_nudge_y, label = label, color = Type),
              vjust = -0.8,
              size = 3.2,
              fontface = "bold",
              show.legend = FALSE
            )
        }

        if (isTRUE(show_ca_row_points) || isTRUE(show_ca_column_points)) {
          p_ca <- p_ca +
            scale_color_manual(
              values = c(Row = palette_main, Column = palette_accent),
              drop = FALSE
            )
        }

        p_ca <- p_ca +
          labs(
            title = paste0("Correspondence Analysis: ", ca_vars[1], " vs ", ca_vars[2]),
            subtitle = subtitle_text,
            x = x_label,
            y = y_label,
            color = "Type"
          ) +
          theme_minimal()

        if (!isTRUE(show_ca_legend)) {
          p_ca <- p_ca + theme(legend.position = "none")
        }

         custom_ggsave(output_image, plot = p_ca, plot_key = "analysis_plot", width = 10, height = 8, dpi = 300)
         result_list$plot_path <- output_image
         result_list$plot_generated <- TRUE
       }, error = function(e) {
         call_text <- tryCatch(paste(deparse(conditionCall(e)), collapse = " "), error = function(err) "")
         ca_plot_error <<- paste0(e$message, if (nzchar(call_text)) paste0(" [", call_text, "]") else "")
       })
      if (!is.null(ca_plot_error) && nzchar(ca_plot_error)) {
        result_list$plot_error <- ca_plot_error
      }

       tryCatch({
         library(ggplot2)
         heatmap_df <- as.data.frame(cont_table, stringsAsFactors = FALSE)
         colnames(heatmap_df) <- c("Row", "Column", "Count")
         if (isTRUE(show_ca_interval_short_names) || isTRUE(hide_ca_interval_values)) {
           row_levels_raw <- rownames(cont_table)
           col_levels_raw <- colnames(cont_table)
           row_levels_display <- format_interval_labels(
             row_levels_raw,
             prefix = "Int",
             show_alias = isTRUE(show_ca_interval_short_names),
             hide_original = isTRUE(hide_ca_interval_values)
           )
           col_levels_display <- format_interval_labels(
             col_levels_raw,
             prefix = "Int",
             show_alias = isTRUE(show_ca_interval_short_names),
             hide_original = isTRUE(hide_ca_interval_values)
           )
           row_map <- setNames(row_levels_display, row_levels_raw)
           col_map <- setNames(col_levels_display, col_levels_raw)
           heatmap_df$Row <- unname(row_map[as.character(heatmap_df$Row)])
           heatmap_df$Column <- unname(col_map[as.character(heatmap_df$Column)])
           heatmap_df$Row <- factor(heatmap_df$Row, levels = unique(row_levels_display))
           heatmap_df$Column <- factor(heatmap_df$Column, levels = unique(col_levels_display))
         }
         heatmap_path <- gsub("\\.png$", "_heatmap.png", output_image)
         heatmap_plot_labels_cfg <- to_plain_list(resolve_labels_for_plot("heatmap_plot"))
         ca_heatmap_show_values <- resolve_plot_element_flag(
           heatmap_plot_labels_cfg,
           "show_heatmap_values",
           (nrow(cont_table) * ncol(cont_table)) <= 225
         )
         ca_heatmap_show_legend <- resolve_plot_element_flag(heatmap_plot_labels_cfg, "show_legend", TRUE)
         ca_heatmap_show_row_labels <- resolve_plot_element_flag(heatmap_plot_labels_cfg, "show_heatmap_row_labels", TRUE)
         ca_heatmap_show_column_labels <- resolve_plot_element_flag(heatmap_plot_labels_cfg, "show_heatmap_column_labels", TRUE)
         ca_heatmap_show_cell_borders <- resolve_plot_element_flag(heatmap_plot_labels_cfg, "show_heatmap_cell_borders", TRUE)
         heatmap_scale_cfg <- resolve_heatmap_scale_colors(palette_cfg, centered = FALSE)
         max_count <- suppressWarnings(max(heatmap_df$Count, na.rm = TRUE))
         if (!is.finite(max_count) || max_count <= 0) max_count <- 1
         heatmap_df$label_color <- ifelse(heatmap_df$Count >= (0.62 * max_count), "#f8fafc", "#0f172a")
         p_heat <- ggplot(heatmap_df, aes(x = Column, y = Row, fill = Count)) +
           geom_tile(color = if (isTRUE(ca_heatmap_show_cell_borders)) "#ffffff" else NA) +
           scale_fill_gradient(low = heatmap_scale_cfg$low, high = heatmap_scale_cfg$high, name = "Count") +
           labs(title = "Contingency Heatmap", x = ca_vars[2], y = ca_vars[1]) +
           theme_minimal() +
           theme(
             axis.text.x = if (isTRUE(ca_heatmap_show_column_labels)) element_text(angle = 35, hjust = 1) else element_blank(),
             axis.text.y = if (isTRUE(ca_heatmap_show_row_labels)) element_text() else element_blank(),
             axis.ticks.x = if (isTRUE(ca_heatmap_show_column_labels)) element_line() else element_blank(),
             axis.ticks.y = if (isTRUE(ca_heatmap_show_row_labels)) element_line() else element_blank(),
             panel.grid = element_blank()
           )
         if (isTRUE(ca_heatmap_show_values)) {
           p_heat <- p_heat +
             geom_text(
               aes(label = Count, color = label_color),
               size = 3.0,
               show.legend = FALSE
             ) +
             scale_color_identity()
         }
         if (!isTRUE(ca_heatmap_show_legend)) {
           p_heat <- p_heat + theme(legend.position = "none")
         }
         custom_ggsave(heatmap_path, plot = p_heat, plot_key = "heatmap_plot", width = 8, height = 7, dpi = 300)
         result_list$heatmap_path <- heatmap_path
         result_list$heatmap_publication_features <- build_heatmap_publication_features(
           cont_table,
           row_labels = rownames(cont_table),
           col_labels = colnames(cont_table),
           metric_name = "Count",
           context = "ca_contingency",
           top_n = 12L,
           rank_mode = "desc",
           exclude_diagonal = FALSE
         )
       }, error = function(e) {
         result_list$heatmap_error <- e$message
       })

    } else if (base_analysis_mode == "multivariate_mca") {
      # MCA (Multiple Correspondence Analysis) on all selected categorical variables.
      if (length(predictors) < 2) {
        cat(toJSON(list(error = "MCA requires at least 2 categorical variables."), auto_unbox = TRUE))
        quit(save = "no")
      }

      mca_df <- categorical_predictor_data
      for (v in predictors) {
        mca_df[[v]] <- trimws(as.character(mca_df[[v]]))
      }
      valid_rows <- apply(mca_df, 1, function(row_vals) all(!is.na(row_vals) & row_vals != ""))
      mca_df <- mca_df[valid_rows, , drop = FALSE]
      mca_group_values <- NULL
      if (!is.null(grouping_var_name) && grouping_var_name %in% colnames(data_subset)) {
        raw_group_values <- trimws(as.character(data_subset[[grouping_var_name]]))
        raw_group_values <- raw_group_values[valid_rows]
        if (length(raw_group_values) == nrow(mca_df)) {
          raw_group_values[is.na(raw_group_values) | raw_group_values == ""] <- "Unknown"
          mca_group_values <- raw_group_values
        }
      }
      mca_observation_ids <- rownames(mca_df)
      mca_observation_ids <- as.character(mca_observation_ids)
      if (length(mca_observation_ids) != nrow(mca_df) || any(!nzchar(mca_observation_ids))) {
        mca_observation_ids <- as.character(seq_len(nrow(mca_df)))
      }
      result_list$n_samples <- as.numeric(nrow(mca_df))

      if (nrow(mca_df) < 5) {
        cat(toJSON(list(error = "MCA requires at least 5 complete rows across selected variables."), auto_unbox = TRUE))
        quit(save = "no")
      }

      mca_plot_labels_cfg <- to_plain_list(resolve_labels_for_plot("analysis_plot"))
      show_mca_biplot_mode <- resolve_plot_element_flag(mca_plot_labels_cfg, "show_mca_biplot_mode", TRUE)
      show_mca_biplot_arrows <- resolve_plot_element_flag(mca_plot_labels_cfg, "show_mca_biplot_arrows", FALSE)
      show_mca_auto_clustering <- resolve_plot_element_flag(
        mca_plot_labels_cfg,
        "show_mca_auto_clustering",
        is.null(grouping_var_name) || !nzchar(grouping_var_name)
      )
      mca_auto_cluster_method_selected <- normalize_mca_auto_cluster_method(
        mca_auto_cluster_method,
        default = "kmeans"
      )
      show_mca_individual_points <- resolve_plot_element_flag(mca_plot_labels_cfg, "show_mca_individual_points", TRUE)
      show_mca_category_points <- resolve_plot_element_flag(mca_plot_labels_cfg, "show_mca_category_points", TRUE)
      if (isTRUE(show_mca_biplot_mode)) {
        show_mca_individual_points <- TRUE
        show_mca_category_points <- TRUE
      }
      if (isTRUE(show_mca_biplot_arrows)) {
        show_mca_biplot_mode <- TRUE
        show_mca_individual_points <- TRUE
        show_mca_category_points <- TRUE
      }
      show_mca_category_labels <- resolve_plot_element_flag(mca_plot_labels_cfg, "show_mca_category_labels", TRUE)
      show_mca_category_ellipse <- resolve_plot_element_flag(mca_plot_labels_cfg, "show_mca_category_ellipse", FALSE)
      show_mca_cluster_ellipse <- resolve_plot_element_flag(mca_plot_labels_cfg, "show_mca_cluster_ellipse", FALSE)
      show_mca_individual_color_contrib <- resolve_plot_element_flag(mca_plot_labels_cfg, "show_mca_individual_color_contrib", FALSE)
      show_mca_individual_color_cos2 <- resolve_plot_element_flag(mca_plot_labels_cfg, "show_mca_individual_color_cos2", FALSE)
      show_mca_individual_group_colors <- resolve_plot_element_flag(
        mca_plot_labels_cfg,
        "show_mca_individual_group_colors",
        !is.null(grouping_var_name) && nzchar(grouping_var_name)
      )
      show_mca_legend <- resolve_plot_element_flag(mca_plot_labels_cfg, "show_legend", TRUE)
      mca_label_nudge_x <- resolve_plot_element_numeric(mca_plot_labels_cfg, "point_label_nudge_x", 0, -2, 2)
      mca_label_nudge_y <- resolve_plot_element_numeric(mca_plot_labels_cfg, "point_label_nudge_y", 0, -2, 2)

      modality_counts <- sapply(mca_df, function(col) length(unique(col)))
      low_modality_vars <- names(modality_counts)[modality_counts < 2]
      if (length(low_modality_vars) > 0) {
        cat(toJSON(list(error = paste0("MCA requires at least 2 levels per variable. Problem variable(s): ", paste(low_modality_vars, collapse = ", "), ".")), auto_unbox = TRUE))
        quit(save = "no")
      }

      indicator_blocks <- list()
      modality_var <- character(0)
      modality_level <- character(0)
      for (v in predictors) {
        f <- as.factor(mca_df[[v]])
        mm <- model.matrix(~ f - 1)
        lvls <- levels(f)
        colnames(mm) <- paste0(v, "=", lvls)
        indicator_blocks[[v]] <- mm
        modality_var <- c(modality_var, rep(v, length(lvls)))
        modality_level <- c(modality_level, lvls)
      }

      indicator_matrix <- do.call(cbind, indicator_blocks)
      storage.mode(indicator_matrix) <- "double"

      n_obs <- nrow(indicator_matrix)
      n_modalities <- ncol(indicator_matrix)
      n_variables <- length(predictors)
      mca_cell_count <- as.numeric(n_obs) * as.numeric(n_modalities)
      # MCA SVD path materializes several dense double matrices (indicator-derived probabilities + centered/scaled forms).
      # Guard early to avoid hard OS kills (SIGKILL) on very large categorical designs.
      mca_estimated_bytes <- mca_cell_count * 8 * 5.2
      mca_guard_limit_bytes <- 1.2 * 1024^3
      if (is.finite(mca_estimated_bytes) && mca_estimated_bytes > mca_guard_limit_bytes) {
        cat(toJSON(list(
          error = paste0(
            "MCA design is too large for stable in-memory processing (rows = ", n_obs,
            ", modalities = ", n_modalities,
            ", estimated working memory ≈ ", sprintf("%.2f", mca_estimated_bytes / (1024^3)), " GB). ",
            "Reduce row count or reduce categorical cardinality (merge rare levels) before running MCA."
          )
        ), auto_unbox = TRUE))
        quit(save = "no")
      }
      grand_total <- as.numeric(n_obs * n_variables)
      p_mat <- indicator_matrix / grand_total
      row_masses <- as.numeric(rowSums(p_mat))
      col_masses <- as.numeric(colSums(p_mat))

      if (any(row_masses <= 0) || any(col_masses <= 0)) {
        cat(toJSON(list(error = "MCA failed: indicator matrix has empty margins."), auto_unbox = TRUE))
        quit(save = "no")
      }

      sqrt_row <- sqrt(pmax(row_masses, .Machine$double.eps))
      sqrt_col <- sqrt(pmax(col_masses, .Machine$double.eps))
      centered <- p_mat - row_masses %*% t(col_masses)
      s_mat <- sweep(centered, 1, sqrt_row, "/")
      s_mat <- sweep(s_mat, 2, sqrt_col, "/")
      sv <- svd(s_mat)

      singular_vals <- as.numeric(sv$d)
      eigen_vals_all <- singular_vals^2
      keep_idx <- which(is.finite(eigen_vals_all) & eigen_vals_all > .Machine$double.eps)
      if (length(keep_idx) == 0) {
        cat(toJSON(list(error = "MCA failed: no positive dimensions were found."), auto_unbox = TRUE))
        quit(save = "no")
      }

      retained_dims <- length(keep_idx)
      theoretical_max_dims <- max(1, n_modalities - n_variables)
      mca_notes <- character(0)
      if (retained_dims <= 1) {
        mca_notes <- c(
          mca_notes,
          paste0(
            "Only one informative MCA dimension was retained (variables: ",
            n_variables, ", modalities: ", n_modalities, ")."
          )
        )
      } else if (retained_dims < theoretical_max_dims) {
        mca_notes <- c(
          mca_notes,
          paste0(
            "MCA retained ", retained_dims,
            " informative dimensions (theoretical maximum: ", theoretical_max_dims, ")."
          )
        )
      }
      singular_keep <- singular_vals[keep_idx]
      eigen_vals <- eigen_vals_all[keep_idx]
      variance_pct <- round((eigen_vals / sum(eigen_vals)) * 100, 2)
      cum_variance <- cumsum(variance_pct)
      dim_names <- paste0("Dim", seq_along(eigen_vals))

      row_coords <- sv$u[, keep_idx, drop = FALSE]
      row_coords <- sweep(row_coords, 2, singular_keep, "*")
      row_coords <- sweep(row_coords, 1, sqrt_row, "/")

      col_coords <- sv$v[, keep_idx, drop = FALSE]
      col_coords <- sweep(col_coords, 2, singular_keep, "*")
      col_coords <- sweep(col_coords, 1, sqrt_col, "/")
      # Canonical sign orientation for MCA axes:
      # SVD vectors are sign-indeterminate; anchor each dimension to the
      # strongest category loading so reruns (e.g., plot toggle changes)
      # keep identical visual orientation.
      if (ncol(col_coords) > 0) {
        for (dim_i in seq_len(ncol(col_coords))) {
          axis_vals <- col_coords[, dim_i]
          if (!is.numeric(axis_vals) || length(axis_vals) == 0) next
          finite_idx <- which(is.finite(axis_vals))
          if (length(finite_idx) == 0) next
          anchor_idx_local <- finite_idx[which.max(abs(axis_vals[finite_idx]))]
          anchor_val <- axis_vals[anchor_idx_local]
          if (is.finite(anchor_val) && anchor_val < 0) {
            row_coords[, dim_i] <- -row_coords[, dim_i]
            col_coords[, dim_i] <- -col_coords[, dim_i]
          }
        }
      }

      row_coord_df <- data.frame(Observation = seq_len(n_obs), row_coords, check.names = FALSE, stringsAsFactors = FALSE)
      col_coord_df <- data.frame(
        Category = colnames(indicator_matrix),
        Variable = modality_var,
        Level = modality_level,
        col_coords,
        check.names = FALSE,
        stringsAsFactors = FALSE
      )
      colnames(row_coord_df)[2:(length(dim_names) + 1)] <- dim_names
      colnames(col_coord_df)[-(1:3)] <- dim_names

      # When no class variable is provided, derive clusters from MCA coordinates
      # using the requested method (k-means or hierarchical Ward.D2).
      mca_auto_cluster_applied <- FALSE
      result_list$mca_auto_clustering <- FALSE
      result_list$mca_auto_clustering_requested <- isTRUE(show_mca_auto_clustering) &&
        (is.null(mca_group_values) || length(mca_group_values) == 0)
      result_list$mca_auto_clustering_method_requested <- mca_auto_cluster_method_selected
      mca_auto_cluster_stage_selected <- normalize_cluster_stage(
        mca_auto_cluster_stage,
        default = "after"
      )
      mca_auto_cluster_stage_label <- if (identical(mca_auto_cluster_stage_selected, "before")) {
        "before MCA (encoded categories)"
      } else {
        "after MCA (MCA coordinates)"
      }
      result_list$mca_auto_clustering_stage_requested <- mca_auto_cluster_stage_selected
      result_list$mca_auto_cluster_optimization_method <- if (isTRUE(manual_cluster_k_enabled)) {
        "manual_k"
      } else if (identical(mca_auto_cluster_method_selected, "kmeans")) {
        mca_cluster_optimization_method
      } else {
        "silhouette"
      }
      if ((is.null(mca_group_values) || length(mca_group_values) == 0) && isTRUE(show_mca_auto_clustering)) {
        if (identical(mca_auto_cluster_stage_selected, "before")) {
          cluster_dim_count <- max(1, min(ncol(indicator_matrix), 40))
          cluster_input <- zscore_matrix_safe(indicator_matrix[, seq_len(cluster_dim_count), drop = FALSE])
        } else {
          cluster_dim_count <- max(1, min(ncol(row_coords), 5))
          cluster_input <- as.matrix(row_coords[, seq_len(cluster_dim_count), drop = FALSE])
        }
        valid_cluster_rows <- complete.cases(cluster_input)
        if (sum(valid_cluster_rows) >= 3) {
          cluster_input <- cluster_input[valid_cluster_rows, , drop = FALSE]
          cluster_observation_ids_valid <- mca_observation_ids[valid_cluster_rows]
          n_cluster_obs <- nrow(cluster_input)
          auto_method_requested <- normalize_mca_auto_cluster_method(
            mca_auto_cluster_method_selected,
            default = "kmeans"
          )
          mca_kmeans_opt_method_selected <- normalize_cluster_optimization_method(
            mca_cluster_optimization_method,
            default = "both"
          )
          # Hierarchical clustering requires an O(n^2) distance object; guard
          # large datasets to avoid hard OS kills on memory pressure.
          dist_pair_count <- as.numeric(n_cluster_obs) * (as.numeric(n_cluster_obs) - 1) / 2
          dist_estimated_bytes <- dist_pair_count * 8 * 1.15
          dist_guard_limit_bytes <- 750 * 1024^2
          max_n_safe <- floor((1 + sqrt(1 + 8 * (dist_guard_limit_bytes / (8 * 1.15)))) / 2)
          can_run_mca_auto_clustering <- is.finite(dist_estimated_bytes) &&
            dist_estimated_bytes <= dist_guard_limit_bytes
          max_k_auto <- min(10, n_cluster_obs - 1)
          manual_k_override_mca <- resolve_manual_k_override(
            enabled = manual_cluster_k_enabled,
            requested_k = manual_cluster_k_requested,
            max_allowed_k = max_k_auto
          )
          if (isTRUE(manual_k_override_mca$enabled)) {
            result_list$manual_cluster_k_enabled <- TRUE
            result_list$manual_cluster_k_requested <- as.integer(manual_k_override_mca$requested_k)
            result_list$manual_cluster_k_used <- as.integer(manual_k_override_mca$used_k)
            if (!is.null(manual_k_override_mca$warning) && nzchar(manual_k_override_mca$warning)) {
              result_list$manual_cluster_k_warning <- manual_k_override_mca$warning
            }
          }
          if (is.finite(max_k_auto) && max_k_auto >= 2) {
            if (isTRUE(can_run_mca_auto_clustering) && identical(auto_method_requested, "hierarchical")) {
              dist_auto <- tryCatch(stats::dist(cluster_input, method = "euclidean"), error = function(e) NULL)
              hc_auto <- if (!is.null(dist_auto)) tryCatch(stats::hclust(dist_auto, method = "ward.D2"), error = function(e) NULL) else NULL
              if (!is.null(hc_auto)) {
                if (isTRUE(manual_k_override_mca$enabled)) {
                  k_choice_auto <- list(
                    k = as.integer(manual_k_override_mca$used_k),
                    rule = "manual_k_override",
                    elbow_k = NA_integer_,
                    silhouette_k = NA_integer_,
                    silhouette_best = NA_real_,
                    decision_score = NA_real_
                  )
                  chosen_k_auto <- as.integer(manual_k_override_mca$used_k)
                  result_list$mca_auto_cluster_optimization_method <- "manual_k"
                } else {
                  sil_auto <- rep(NA_real_, max_k_auto)

                  for (k_try in 2:max_k_auto) {
                    part_try <- tryCatch(stats::cutree(hc_auto, k = k_try), error = function(e) NULL)
                    if (is.null(part_try) || length(part_try) != n_cluster_obs) next

                    sil_val <- tryCatch({
                      sil_obj <- cluster::silhouette(part_try, dist_auto)
                      mean(sil_obj[, 3], na.rm = TRUE)
                    }, error = function(e) NA_real_)
                    if (is.finite(sil_val)) sil_auto[k_try] <- sil_val
                  }

                  k_choice_auto <- choose_k_from_elbow_silhouette(
                    elbow_k = NA_integer_,
                    silhouette_values = sil_auto,
                    k_values = seq_len(max_k_auto),
                    method = "silhouette"
                  )
                  chosen_k_auto <- suppressWarnings(as.integer(k_choice_auto$k))
                  if (!is.finite(chosen_k_auto) || chosen_k_auto < 2) {
                    chosen_k_auto <- 2L
                  }
                }

                hc_assign <- tryCatch(stats::cutree(hc_auto, k = chosen_k_auto), error = function(e) NULL)
                final_assign <- if (!is.null(hc_assign) && length(hc_assign) == n_cluster_obs) as.integer(hc_assign) else NULL
                if (!is.null(final_assign)) {
                  assign_levels <- sort(unique(final_assign))
                  cluster_level_map <- setNames(
                    paste0("Cluster ", seq_along(assign_levels)),
                    as.character(assign_levels)
                  )
                  cluster_labels_valid <- unname(cluster_level_map[as.character(final_assign)])
                  full_cluster_labels <- rep("Unknown", n_obs)
                  full_cluster_labels[which(valid_cluster_rows)] <- cluster_labels_valid

                  mca_group_values <- full_cluster_labels
                  grouping_var_name <- "MCA Auto Clusters"
                  result_list$grouping_variable <- grouping_var_name
                  result_list$mca_grouping_source <- "auto_clustering"
                  result_list$mca_auto_clustering <- TRUE
                  result_list$mca_auto_clustering_method_requested <- auto_method_requested
                  result_list$mca_auto_clustering_stage_used <- mca_auto_cluster_stage_selected
                  result_list$mca_auto_clustering_method <- "hierarchical"
                  result_list$mca_auto_cluster_optimization_method <- if (isTRUE(manual_k_override_mca$enabled)) "manual_k" else "silhouette"
                  result_list$mca_auto_clustering_kmeans_consolidation <- FALSE
                  result_list$mca_auto_clustering_distance <- "euclidean"
                  result_list$mca_auto_clustering_hclust_method <- "ward.D2"
                  result_list$mca_auto_clustering_strategy <- "hierarchical_ward"
                  result_list$mca_auto_clustering_dims_used <- as.numeric(cluster_dim_count)
                  result_list$mca_auto_cluster_k <- as.numeric(length(unique(cluster_labels_valid)))
                  result_list$mca_auto_cluster_elbow_k <- NA_real_
                  result_list$mca_auto_cluster_silhouette_k <- if (!isTRUE(manual_k_override_mca$enabled) && is.finite(k_choice_auto$silhouette_k)) as.numeric(k_choice_auto$silhouette_k) else NA_real_
                  result_list$mca_auto_cluster_decision_rule <- as.character(k_choice_auto$rule)
                  result_list$mca_auto_cluster_decision_score <- if (is.finite(k_choice_auto$decision_score)) as.numeric(k_choice_auto$decision_score) else NA_real_
                  sil_obj_final <- tryCatch(cluster::silhouette(as.integer(final_assign), dist_auto), error = function(e) NULL)
                  sil_final <- if (!is.null(sil_obj_final)) {
                    as.numeric(mean(sil_obj_final[, 3], na.rm = TRUE))
                  } else {
                    NA_real_
                  }
                  result_list$mca_auto_cluster_avg_silhouette <- if (is.finite(sil_final)) sil_final else NA_real_
                  cluster_sizes <- table(factor(cluster_labels_valid, levels = unique(cluster_level_map)))
                  result_list$mca_auto_cluster_sizes <- as.list(as.numeric(cluster_sizes))
                  names(result_list$mca_auto_cluster_sizes) <- names(cluster_sizes)

                  mca_dendro_path <- gsub("\\.png$", "_mca_dendrogram.png", output_image)
                  tryCatch({
                    label_cfg <- resolve_base_label_config(
                      "analysis_plot",
                      default_title = "MCA Hierarchical Clustering Dendrogram",
                      default_x = "",
                      default_y = ""
                    )
                    ngr_open_png_with_svg(mca_dendro_path, width = 900, height = 560)
                    plot(
                      hc_auto,
                      main = "",
                      xlab = "",
                      sub = "",
                      ylab = "Linkage Height (Ward.D2 on Euclidean distance)",
                      cex = 0.72,
                      hang = -1
                    )
                    rect.hclust(hc_auto, k = as.integer(chosen_k_auto), border = "#dc2626")
                    render_base_label_config(label_cfg, title_line = 1.2, x_line = 2.8, y_line = 3.0, caption_line = 4.4)
                    mtext(
                      paste0(if (isTRUE(manual_k_override_mca$enabled)) "Manual k = " else "Selected k = ", as.integer(chosen_k_auto), " | Hierarchical partition"),
                      side = 1, line = 3.5, cex = 0.82, col = "#475569"
                    )
                    ngr_close_png_with_svg()
                    result_list$dendrogram_path <- mca_dendro_path
                    result_list$mca_dendrogram_path <- mca_dendro_path
                  }, error = function(e) {
                    result_list$dendrogram_error <- e$message
                    result_list$mca_dendrogram_error <- e$message
                  })
                  if (!is.null(sil_obj_final)) {
                    tryCatch({
                      sil_path <- gsub("\\.png$", "_mca_silhouette.png", output_image)
                      label_cfg <- resolve_base_label_config(
                        "silhouette_plot",
                        default_title = paste("MCA Hierarchical Silhouette Plot (k =", chosen_k_auto, ")"),
                        default_x = "",
                        default_y = ""
                      )
                      ngr_open_png_with_svg(sil_path, width = 650, height = 430)
                      plot(sil_obj_final, main = "", col = palette_main, border = NA)
                      render_base_label_config(label_cfg, title_line = 1.1, x_line = 2.6, y_line = 2.8, caption_line = 4.1)
                      ngr_close_png_with_svg()
                      result_list$silhouette_plot_path <- sil_path
                      result_list$silhouette_table <- build_silhouette_table_payload(
                        sil_obj_final,
                        observation_ids = cluster_observation_ids_valid,
                        cluster_label_map = cluster_level_map,
                        scope = "full_rows"
                      )
                    }, error = function(e) {
                      result_list$silhouette_error <- e$message
                    })
                  }
                  if (isTRUE(manual_k_override_mca$enabled)) {
                    result_list$manual_cluster_validation <- run_manual_cluster_validation(
                      cluster_input = cluster_input,
                      selected_k = chosen_k_auto,
                      output_image = output_image,
                      plot_suffix = "_mca_manual_validation_silhouette_trend.png",
                      plot_title_prefix = "MCA Manual K Validation",
                      palette_main = palette_main,
                      palette_accent = palette_accent
                    )
                    if (!is.null(result_list$manual_cluster_validation$silhouette_trend_plot_path)) {
                      result_list$silhouette_trend_plot_path <- result_list$manual_cluster_validation$silhouette_trend_plot_path
                    }
                    if (!is.null(result_list$manual_cluster_validation$silhouette_trend_plot_error) && nzchar(result_list$manual_cluster_validation$silhouette_trend_plot_error)) {
                      result_list$silhouette_trend_plot_error <- result_list$manual_cluster_validation$silhouette_trend_plot_error
                    }
                  }

                  mca_notes <- c(
                    mca_notes,
                    paste0(
                      "Auto clustering (", mca_auto_cluster_stage_label, ") ",
                      if (isTRUE(manual_k_override_mca$enabled)) "used manual k = " else "selected k = ",
                      as.integer(chosen_k_auto),
                      "."
                    )
                  )
                  mca_auto_cluster_applied <- TRUE
                }
              } else {
                mca_notes <- c(
                  mca_notes,
                  "Hierarchical MCA auto-clustering failed while building the dendrogram."
                )
              }
            } else {
              # K-means path (directly on all rows for moderate n; sampled-k optimization for large n).
              use_large_n_mode <- !isTRUE(can_run_mca_auto_clustering)
              sample_idx <- if (isTRUE(use_large_n_mode)) {
                sample_n_k <- min(3000L, as.integer(n_cluster_obs))
                if (sample_n_k < n_cluster_obs) {
                  sort(sample(seq_len(n_cluster_obs), sample_n_k))
                } else {
                  seq_len(n_cluster_obs)
                }
              } else {
                seq_len(n_cluster_obs)
              }
              cluster_eval <- cluster_input[sample_idx, , drop = FALSE]
              max_k_eval <- min(max_k_auto, nrow(cluster_eval) - 1L)

              if (is.finite(max_k_eval) && max_k_eval >= 2) {
                dist_eval <- tryCatch(stats::dist(cluster_eval, method = "euclidean"), error = function(e) NULL)
                if (isTRUE(manual_k_override_mca$enabled)) {
                  wss_eval <- NULL
                  sil_eval <- NULL
                  elbow_k_auto <- NA_integer_
                  k_choice_auto <- list(
                    k = as.integer(manual_k_override_mca$used_k),
                    rule = "manual_k_override",
                    elbow_k = NA_integer_,
                    silhouette_k = NA_integer_,
                    silhouette_best = NA_real_,
                    decision_score = NA_real_
                  )
                  chosen_k_auto <- as.integer(manual_k_override_mca$used_k)
                  result_list$mca_auto_cluster_optimization_method <- "manual_k"
                } else {
                  wss_eval <- rep(NA_real_, max_k_eval)
                  sil_eval <- rep(NA_real_, max_k_eval)

                  eval_center <- colMeans(cluster_eval, na.rm = TRUE)
                  centered_eval <- sweep(cluster_eval, 2, eval_center, "-")
                  wss_eval[1] <- sum(rowSums(centered_eval^2), na.rm = TRUE)

                  for (k_try in 2:max_k_eval) {
                    km_try <- tryCatch(stats::kmeans(cluster_eval, centers = k_try, nstart = 10), error = function(e) NULL)
                    if (is.null(km_try) || length(km_try$cluster) != nrow(cluster_eval)) next
                    wss_eval[k_try] <- sum(km_try$withinss, na.rm = TRUE)
                    if (!is.null(dist_eval)) {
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
                  if (max_k_eval >= 2) {
                    for (k_fill in 2:max_k_eval) {
                      if (!is.finite(wss_eval[k_fill])) {
                        wss_eval[k_fill] <- wss_eval[k_fill - 1]
                      }
                    }
                  }

                  elbow_k_auto <- compute_elbow_k(seq_len(max_k_eval), wss_eval)
                  k_choice_auto <- choose_k_from_elbow_silhouette(
                    elbow_k = elbow_k_auto,
                    silhouette_values = sil_eval,
                    k_values = seq_len(max_k_eval),
                    method = mca_kmeans_opt_method_selected
                  )
                  chosen_k_auto <- suppressWarnings(as.integer(k_choice_auto$k))
                  if (!is.finite(chosen_k_auto) || chosen_k_auto < 2) {
                    chosen_k_auto <- 2L
                  }
                  chosen_k_auto <- as.integer(min(chosen_k_auto, max_k_eval))
                }

                km_auto <- tryCatch(stats::kmeans(cluster_input, centers = chosen_k_auto, nstart = 25), error = function(e) NULL)
                final_assign <- if (!is.null(km_auto) && length(km_auto$cluster) == n_cluster_obs) as.integer(km_auto$cluster) else NULL
                if (!is.null(final_assign)) {
                  assign_levels <- sort(unique(final_assign))
                  cluster_level_map <- setNames(
                    paste0("Cluster ", seq_along(assign_levels)),
                    as.character(assign_levels)
                  )
                  cluster_labels_valid <- unname(cluster_level_map[as.character(final_assign)])
                  full_cluster_labels <- rep("Unknown", n_obs)
                  full_cluster_labels[which(valid_cluster_rows)] <- cluster_labels_valid

                  mca_group_values <- full_cluster_labels
                  grouping_var_name <- "MCA Auto Clusters"
                  result_list$grouping_variable <- grouping_var_name
                  result_list$mca_grouping_source <- "auto_clustering"
                  result_list$mca_auto_clustering <- TRUE
                  result_list$mca_auto_clustering_method_requested <- auto_method_requested
                  result_list$mca_auto_clustering_stage_used <- mca_auto_cluster_stage_selected
                  result_list$mca_auto_clustering_method <- "kmeans"
                  result_list$mca_auto_cluster_optimization_method <- if (isTRUE(manual_k_override_mca$enabled)) "manual_k" else mca_kmeans_opt_method_selected
                  result_list$mca_auto_clustering_kmeans_consolidation <- FALSE
                  result_list$mca_auto_clustering_distance <- "euclidean"
                  result_list$mca_auto_clustering_hclust_method <- if (isTRUE(use_large_n_mode)) "not_run_large_n" else "not_run"
                  result_list$mca_auto_clustering_strategy <- if (isTRUE(use_large_n_mode)) "kmeans_large_n" else "kmeans"
                  result_list$mca_auto_clustering_dims_used <- as.numeric(cluster_dim_count)
                  result_list$mca_auto_cluster_k <- as.numeric(length(unique(cluster_labels_valid)))
                  result_list$mca_auto_cluster_elbow_k <- if (!isTRUE(manual_k_override_mca$enabled) && is.finite(elbow_k_auto)) as.numeric(elbow_k_auto) else NA_real_
                  result_list$mca_auto_cluster_silhouette_k <- if (!isTRUE(manual_k_override_mca$enabled) && is.finite(k_choice_auto$silhouette_k)) as.numeric(k_choice_auto$silhouette_k) else NA_real_
                  result_list$mca_auto_cluster_decision_rule <- as.character(k_choice_auto$rule)
                  result_list$mca_auto_cluster_decision_score <- if (is.finite(k_choice_auto$decision_score)) as.numeric(k_choice_auto$decision_score) else NA_real_
                  if (!isTRUE(manual_k_override_mca$enabled)) {
                    result_list$mca_auto_cluster_optimization <- list(
                      k_values = as.numeric(seq_len(max_k_eval)),
                      wss = as.numeric(wss_eval),
                      silhouette = as.numeric(sil_eval)
                    )
                  }
                  show_mca_elbow_plot <- !isTRUE(manual_k_override_mca$enabled) && mca_kmeans_opt_method_selected %in% c("both", "elbow")
                  show_mca_silhouette_trend_plot <- !isTRUE(manual_k_override_mca$enabled) && mca_kmeans_opt_method_selected %in% c("both", "silhouette")
                  if (isTRUE(show_mca_elbow_plot)) {
                    elbow_path <- gsub("\\.png$", "_mca_auto_elbow.png", output_image)
                    tryCatch({
                      label_cfg <- resolve_base_label_config(
                        "elbow_plot",
                        default_title = "MCA Auto-Clustering Elbow Method",
                        default_x = "Number of Clusters K",
                        default_y = "Total WSS"
                      )
                      ngr_open_png_with_svg(elbow_path, width = 700, height = 450)
                      plot(
                        seq_len(max_k_eval),
                        wss_eval,
                        type = "b",
                        pch = 19,
                        frame = FALSE,
                        xlab = "",
                        ylab = "",
                        main = "",
                        col = palette_main
                      )
                      render_base_label_config(label_cfg, title_line = 1.1, x_line = 2.6, y_line = 2.8, caption_line = 4.1)
                      ngr_close_png_with_svg()
                      result_list$elbow_plot_path <- elbow_path
                    }, error = function(e) {
                      result_list$elbow_plot_error <- e$message
                    })
                  }
                  if (isTRUE(show_mca_silhouette_trend_plot)) {
                    silhouette_trend_path <- gsub("\\.png$", "_mca_auto_silhouette_trend.png", output_image)
                    tryCatch({
                      valid_sil_idx <- which(is.finite(sil_eval) & seq_along(sil_eval) >= 2)
                      best_k_eval <- if (length(valid_sil_idx) > 0) valid_sil_idx[which.max(sil_eval[valid_sil_idx])] else NA_integer_
                      best_sil_eval <- if (is.finite(best_k_eval)) sil_eval[best_k_eval] else NA_real_
                      label_cfg <- resolve_base_label_config(
                        "silhouette_trend_plot",
                        default_title = "MCA Auto-Clustering Silhouette Method",
                        default_x = "Number of Clusters K",
                        default_y = "Avg Silhouette Width"
                      )
                      ngr_open_png_with_svg(silhouette_trend_path, width = 700, height = 450)
                      if (max_k_eval >= 2) {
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
                        if (is.finite(best_k_eval) && is.finite(best_sil_eval)) {
                          points(best_k_eval, best_sil_eval, col = palette_main, pch = 19, cex = 1.4)
                        }
                      } else {
                        plot.new()
                        text(0.5, 0.5, "Silhouette trend unavailable (need at least k=2).")
                      }
                      render_base_label_config(label_cfg, title_line = 1.1, x_line = 2.6, y_line = 2.8, caption_line = 4.1)
                      ngr_close_png_with_svg()
                      result_list$silhouette_trend_plot_path <- silhouette_trend_path
                    }, error = function(e) {
                      result_list$silhouette_trend_plot_error <- e$message
                    })
                  }

                  sil_obj_final <- if (!is.null(dist_eval)) {
                    tryCatch({
                      eval_assign <- as.integer(final_assign[sample_idx])
                      cluster::silhouette(eval_assign, dist_eval)
                    }, error = function(e) NULL)
                  } else {
                    NULL
                  }
                  sil_final <- if (!is.null(sil_obj_final)) {
                    as.numeric(mean(sil_obj_final[, 3], na.rm = TRUE))
                  } else {
                    NA_real_
                  }
                  result_list$mca_auto_cluster_avg_silhouette <- if (is.finite(sil_final)) sil_final else NA_real_
                  cluster_sizes <- table(factor(cluster_labels_valid, levels = unique(cluster_level_map)))
                  result_list$mca_auto_cluster_sizes <- as.list(as.numeric(cluster_sizes))
                  names(result_list$mca_auto_cluster_sizes) <- names(cluster_sizes)
                  if (!is.null(sil_obj_final)) {
                    tryCatch({
                      sil_path <- gsub("\\.png$", "_mca_auto_silhouette.png", output_image)
                      label_cfg <- resolve_base_label_config(
                        "silhouette_plot",
                        default_title = paste("MCA Auto-Clustering Silhouette Plot (k =", chosen_k_auto, ")"),
                        default_x = "",
                        default_y = ""
                      )
                      ngr_open_png_with_svg(sil_path, width = 650, height = 430)
                      plot(sil_obj_final, main = "", col = palette_main, border = NA)
                      render_base_label_config(label_cfg, title_line = 1.1, x_line = 2.6, y_line = 2.8, caption_line = 4.1)
                      ngr_close_png_with_svg()
                      result_list$silhouette_plot_path <- sil_path
                      result_list$silhouette_table <- build_silhouette_table_payload(
                        sil_obj_final,
                        observation_ids = cluster_observation_ids_valid[sample_idx],
                        cluster_label_map = cluster_level_map,
                        scope = if (isTRUE(use_large_n_mode)) "sampled_rows" else "full_rows"
                      )
                    }, error = function(e) {
                      result_list$silhouette_error <- e$message
                    })
                  }
                  if (isTRUE(manual_k_override_mca$enabled)) {
                    result_list$manual_cluster_validation <- run_manual_cluster_validation(
                      cluster_input = cluster_input,
                      selected_k = chosen_k_auto,
                      output_image = output_image,
                      plot_suffix = "_mca_manual_validation_silhouette_trend.png",
                      plot_title_prefix = "MCA Manual K Validation",
                      palette_main = palette_main,
                      palette_accent = palette_accent
                    )
                    if (!is.null(result_list$manual_cluster_validation$silhouette_trend_plot_path)) {
                      result_list$silhouette_trend_plot_path <- result_list$manual_cluster_validation$silhouette_trend_plot_path
                    }
                    if (!is.null(result_list$manual_cluster_validation$silhouette_trend_plot_error) && nzchar(result_list$manual_cluster_validation$silhouette_trend_plot_error)) {
                      result_list$silhouette_trend_plot_error <- result_list$manual_cluster_validation$silhouette_trend_plot_error
                    }
                  }

                  if (isTRUE(use_large_n_mode)) {
                    fallback_prefix <- if (identical(auto_method_requested, "hierarchical")) {
                      "Requested hierarchical MCA clustering switched to scalable k-means."
                    } else {
                      "Auto clustering from MCA coordinates selected scalable k-means."
                    }
                    mca_notes <- c(
                      mca_notes,
                      paste0(
                        fallback_prefix,
                        " Selected k = ", as.integer(chosen_k_auto),
                        " (n = ", n_cluster_obs,
                        ", sampled n = ", nrow(cluster_eval),
                        "). Hierarchical distance estimate ≈ ", sprintf("%.2f", dist_estimated_bytes / (1024^3)),
                        " GB (safe limit ≈ ", sprintf("%.2f", dist_guard_limit_bytes / (1024^3)), " GB; ~", max(50, max_n_safe), " rows)."
                      )
                    )
                  } else {
                    mca_notes <- c(
                      mca_notes,
                      paste0(
                        "Auto clustering (", mca_auto_cluster_stage_label, ") ",
                        if (isTRUE(manual_k_override_mca$enabled)) "used manual k = " else "selected k = ",
                        as.integer(chosen_k_auto),
                        "."
                      )
                    )
                  }
                  mca_auto_cluster_applied <- TRUE
                } else {
                  mca_notes <- c(
                    mca_notes,
                    paste0(
                      "MCA auto-clustering failed for k-means fitting (n = ", n_cluster_obs,
                      "). Try reducing rows or set an external grouping variable."
                    )
                  )
                }
              } else {
                mca_notes <- c(
                  mca_notes,
                  paste0(
                    "MCA auto-clustering could not evaluate cluster counts (evaluation n = ",
                    nrow(cluster_eval), ")."
                  )
                )
              }
            }
          }
        }
      }
      if (!isTRUE(mca_auto_cluster_applied) && (is.null(grouping_var_name) || !nzchar(grouping_var_name))) {
        result_list$mca_grouping_source <- "none"
      } else if (!isTRUE(mca_auto_cluster_applied) && !is.null(grouping_var_name) && nzchar(grouping_var_name)) {
        result_list$mca_grouping_source <- "user_group"
      }
      if (!is.null(mca_group_values) && length(mca_group_values) == n_obs) {
        row_coord_df$Group <- as.character(mca_group_values)
      }

      result_list$eigenvalues <- data.frame(
        PC = dim_names,
        Eigenvalue = round(eigen_vals, 4),
        Variance_Percent = variance_pct,
        Cumulative_Percent = cum_variance
      )
      result_list$mca_summary <- list(
        variables = predictors,
        n_variables = as.numeric(n_variables),
        total_modalities = as.numeric(n_modalities),
        total_n = as.numeric(n_obs),
        theoretical_max_dimensions = as.numeric(theoretical_max_dims),
        retained_dimensions = as.numeric(retained_dims)
      )
      result_list$mca_category_coordinates <- col_coord_df
      result_list$mca_individual_coordinates <- utils::head(row_coord_df, 300)
      result_list$mca_individual_count_total <- as.numeric(n_obs)
      if (length(mca_notes) > 0) {
        result_list$mca_notes <- unique(mca_notes)
        result_list$mca_note <- result_list$mca_notes[[1]]
      }

      dim1_idx <- 1
      has_second_dim <- ncol(row_coords) >= 2 && ncol(col_coords) >= 2
      row_dim2_vals <- if (has_second_dim) row_coords[, 2] else rep(0, nrow(row_coords))
      col_dim2_vals <- if (has_second_dim) col_coords[, 2] else rep(0, nrow(col_coords))
      row_plot_df <- data.frame(
        Dim1 = as.numeric(row_coords[, dim1_idx]),
        Dim2 = as.numeric(row_dim2_vals),
        stringsAsFactors = FALSE
      )
      row_sq_distance <- rowSums(row_coords^2, na.rm = TRUE)
      row_plane_sq <- as.numeric(row_coords[, dim1_idx])^2 + as.numeric(row_dim2_vals)^2
      row_cos2_plane <- ifelse(
        is.finite(row_sq_distance) & row_sq_distance > .Machine$double.eps,
        row_plane_sq / row_sq_distance,
        NA_real_
      )
      row_mass_vals <- if (!is.null(row_masses) && length(row_masses) == n_obs) {
        as.numeric(row_masses)
      } else {
        rep(1 / max(1, n_obs), n_obs)
      }
      contrib_dim1 <- if (length(eigen_vals) >= 1 && is.finite(eigen_vals[1]) && eigen_vals[1] > .Machine$double.eps) {
        row_mass_vals * (as.numeric(row_coords[, 1])^2) / as.numeric(eigen_vals[1])
      } else {
        rep(0, n_obs)
      }
      contrib_dim2 <- if (isTRUE(has_second_dim) && length(eigen_vals) >= 2 && is.finite(eigen_vals[2]) && eigen_vals[2] > .Machine$double.eps) {
        row_mass_vals * (as.numeric(row_coords[, 2])^2) / as.numeric(eigen_vals[2])
      } else {
        rep(0, n_obs)
      }
      row_contrib_plane_pct <- 100 * (contrib_dim1 + contrib_dim2)
      row_plot_df$Cos2 <- as.numeric(row_cos2_plane)
      row_plot_df$Contribution <- as.numeric(row_contrib_plane_pct)
      row_coord_df$Cos2_Dim12 <- as.numeric(row_cos2_plane)
      row_coord_df$Contribution_Dim12 <- as.numeric(row_contrib_plane_pct)
      if (!is.null(mca_group_values) && length(mca_group_values) == nrow(row_plot_df)) {
        row_plot_df$Group <- as.character(mca_group_values)
      }
      result_list$mca_individual_coordinates <- utils::head(row_coord_df, 300)
      col_plot_df <- data.frame(
        label = colnames(indicator_matrix),
        Variable = modality_var,
        Level = modality_level,
        Dim1 = as.numeric(col_coords[, dim1_idx]),
        Dim2 = as.numeric(col_dim2_vals),
        stringsAsFactors = FALSE
      )

      # MCA scree plot
      scree_path <- gsub("\\.png$", "_scree.png", output_image)
      tryCatch({
         label_cfg <- resolve_base_label_config(
           "scree_plot",
           default_title = "MCA Eigenvalues (Inertia Explained)",
           default_x = "MCA Dimension",
           default_y = "Percentage of Inertia"
         )
         ngr_open_png_with_svg(scree_path, width = 800, height = 600)
         barplot(variance_pct[1:min(10, length(variance_pct))],
                 main = "",
                 xlab = "", ylab = "",
                 col = "steelblue", border = "white", ylim = c(0, max(variance_pct) * 1.1))
         lines(x = 1:min(10, length(variance_pct)), y = variance_pct[1:min(10, length(variance_pct))], type = "b", pch = 19, col = "red")
         render_base_label_config(label_cfg, title_line = 1.2, x_line = 2.8, y_line = 3.0, caption_line = 4.4)
         ngr_close_png_with_svg()
         result_list$scree_plot_path <- scree_path
      }, error = function(e) {
         result_list$scree_plot_error <- e$message
      })

      # MCA projection plot
      mca_plot_error <- NULL
      tryCatch({
        library(ggplot2)
        x_label <- paste0("Dim1 (", variance_pct[1], "%)")
        y_label <- if (length(variance_pct) >= 2) paste0("Dim2 (", variance_pct[2], "%)") else "Dim2 (0%)"
        subtitle_parts <- c(
          paste0("Variables: ", n_variables),
          paste0("Modalities: ", n_modalities),
          paste0("Rows: ", n_obs)
        )
        if (length(mca_notes) > 0) subtitle_parts <- c(subtitle_parts, mca_notes[[1]])
        var_levels <- unique(col_plot_df$Variable)
        vivid_var_cols <- grDevices::hcl.colors(max(1, length(var_levels)), palette = "Dark 3")
        var_cols <- setNames(vivid_var_cols[seq_along(var_levels)], var_levels)
        can_draw_mca_category_ellipse <- FALSE
        ellipse_candidates <- character(0)
        mca_ellipse_df <- col_plot_df[0, , drop = FALSE]
        if (isTRUE(show_mca_category_ellipse) && isTRUE(show_mca_category_points)) {
          variable_counts <- table(col_plot_df$Variable)
          ellipse_candidates <- names(variable_counts)[as.numeric(variable_counts) >= 4]
          if (length(ellipse_candidates) > 0) {
            ellipse_candidates <- ellipse_candidates[vapply(ellipse_candidates, function(var_name) {
              var_df <- col_plot_df[col_plot_df$Variable == var_name, c("Dim1", "Dim2"), drop = FALSE]
              if (nrow(var_df) < 4) return(FALSE)
              is.finite(qr(as.matrix(var_df))$rank) && qr(as.matrix(var_df))$rank >= 2
            }, logical(1))]
          }
          if (length(ellipse_candidates) > 0) {
            can_draw_mca_category_ellipse <- TRUE
            mca_ellipse_df <- col_plot_df[col_plot_df$Variable %in% ellipse_candidates, , drop = FALSE]
          }
        }
        if (isTRUE(can_draw_mca_category_ellipse)) {
          subtitle_parts <- c(subtitle_parts, "95% category confidence ellipses enabled")
        }
        group_levels <- character(0)
        if ("Group" %in% names(row_plot_df)) {
          group_levels <- unique(trimws(as.character(row_plot_df$Group)))
          group_levels <- group_levels[nzchar(group_levels)]
        }
        has_mca_grouping_context <- isTRUE(show_mca_individual_points) &&
          "Group" %in% names(row_plot_df) &&
          !is.null(grouping_var_name) &&
          nzchar(grouping_var_name)
        requested_mca_group_colors <- isTRUE(show_mca_individual_group_colors)
        requested_mca_info_colors <- isTRUE(show_mca_individual_color_cos2) || isTRUE(show_mca_individual_color_contrib)
        use_mca_individual_group_colors <- isTRUE(has_mca_grouping_context) &&
          (isTRUE(requested_mca_group_colors) || !isTRUE(requested_mca_info_colors))
        if (isTRUE(use_mca_individual_group_colors) && length(group_levels) <= 1) {
          use_mca_individual_group_colors <- FALSE
          if (length(group_levels) == 1) {
            subtitle_parts <- c(
              subtitle_parts,
              paste0("Grouping variable ", grouping_var_name, " has one level after filtering")
            )
          }
        }
        use_mca_individual_cos2_colors <- isTRUE(show_mca_individual_color_cos2) &&
          isTRUE(show_mca_individual_points) &&
          !isTRUE(use_mca_individual_group_colors) &&
          "Cos2" %in% names(row_plot_df)
        use_mca_individual_contrib_colors <- isTRUE(show_mca_individual_color_contrib) &&
          isTRUE(show_mca_individual_points) &&
          !isTRUE(show_mca_individual_color_cos2) &&
          !isTRUE(use_mca_individual_group_colors) &&
          "Contribution" %in% names(row_plot_df)
        use_mca_individual_info_colors <- isTRUE(use_mca_individual_cos2_colors) || isTRUE(use_mca_individual_contrib_colors)
        mca_group_cols <- NULL
        if (isTRUE(use_mca_individual_group_colors)) {
          if (length(group_levels) > 0) {
            mca_group_cols <- get_level_color_map(
              grouping_var_name,
              group_levels,
              fallback_cols = grDevices::hcl.colors(max(1, length(group_levels)), palette = "Dark 3")
            )
            subtitle_parts <- c(subtitle_parts, paste0("Individuals colored by ", grouping_var_name))
          } else {
            use_mca_individual_group_colors <- FALSE
          }
        }
        if (isTRUE(use_mca_individual_cos2_colors)) {
          subtitle_parts <- c(subtitle_parts, "Individuals colored by cos2 (Dim1+Dim2)")
        } else if (isTRUE(use_mca_individual_contrib_colors)) {
          subtitle_parts <- c(subtitle_parts, "Individuals colored by contribution (Dim1+Dim2)")
        }
        can_draw_mca_cluster_ellipse <- FALSE
        mca_cluster_ellipse_df <- row_plot_df[0, , drop = FALSE]
        if (isTRUE(show_mca_cluster_ellipse) &&
            isTRUE(show_mca_individual_points) &&
            isTRUE(use_mca_individual_group_colors) &&
            "Group" %in% names(row_plot_df)) {
          cluster_counts <- table(row_plot_df$Group)
          cluster_candidates <- names(cluster_counts)[as.numeric(cluster_counts) >= 4]
          if (length(cluster_candidates) > 0) {
            cluster_candidates <- cluster_candidates[vapply(cluster_candidates, function(group_name) {
              cluster_df <- row_plot_df[row_plot_df$Group == group_name, c("Dim1", "Dim2"), drop = FALSE]
              if (nrow(cluster_df) < 4) return(FALSE)
              is.finite(qr(as.matrix(cluster_df))$rank) && qr(as.matrix(cluster_df))$rank >= 2
            }, logical(1))]
          }
          if (length(cluster_candidates) > 0) {
            can_draw_mca_cluster_ellipse <- TRUE
            mca_cluster_ellipse_df <- row_plot_df[row_plot_df$Group %in% cluster_candidates, , drop = FALSE]
            subtitle_parts <- c(subtitle_parts, "95% cluster confidence ellipses enabled")
          }
        }

        p_mca <- ggplot() +
          geom_hline(yintercept = 0, linetype = "dashed", color = "#94a3b8", linewidth = 0.4) +
          geom_vline(xintercept = 0, linetype = "dashed", color = "#94a3b8", linewidth = 0.4)

        if (isTRUE(show_mca_biplot_arrows) && isTRUE(show_mca_category_points)) {
          subtitle_parts <- c(subtitle_parts, "Biplot arrows enabled")
          p_mca <- p_mca +
            geom_segment(
              data = col_plot_df,
              aes(x = 0, y = 0, xend = Dim1, yend = Dim2, color = Variable),
              linewidth = 0.42,
              alpha = 0.48,
              arrow = arrow(length = grid::unit(0.12, "cm")),
              show.legend = FALSE
            )
        }
        if (isTRUE(can_draw_mca_cluster_ellipse)) {
          p_mca <- p_mca +
            stat_ellipse(
              data = mca_cluster_ellipse_df,
              aes(x = Dim1, y = Dim2, fill = Group),
              geom = "polygon",
              alpha = 0.08,
              linewidth = 0,
              type = "norm",
              level = 0.95,
              inherit.aes = FALSE,
              show.legend = FALSE
            ) +
            stat_ellipse(
              data = mca_cluster_ellipse_df,
              aes(x = Dim1, y = Dim2, group = Group),
              geom = "path",
              color = "#334155",
              linewidth = 0.45,
              linetype = "dashed",
              type = "norm",
              level = 0.95,
              inherit.aes = FALSE,
              show.legend = FALSE
            )
        }

        if (isTRUE(show_mca_individual_points)) {
          if (isTRUE(use_mca_individual_group_colors) && !is.null(mca_group_cols) && length(mca_group_cols) > 0) {
            p_mca <- p_mca +
              geom_point(
                data = row_plot_df,
                aes(x = Dim1, y = Dim2, fill = Group),
                shape = 21,
                color = "#334155",
                stroke = 0.18,
                size = 2.2,
                alpha = 0.95
              )
          } else if (isTRUE(use_mca_individual_cos2_colors)) {
            p_mca <- p_mca +
              geom_point(
                data = row_plot_df,
                aes(x = Dim1, y = Dim2, fill = Cos2),
                shape = 21,
                color = "#334155",
                stroke = 0.18,
                size = 2.2,
                alpha = 0.95
              )
          } else if (isTRUE(use_mca_individual_contrib_colors)) {
            p_mca <- p_mca +
              geom_point(
                data = row_plot_df,
                aes(x = Dim1, y = Dim2, fill = Contribution),
                shape = 21,
                color = "#334155",
                stroke = 0.18,
                size = 2.2,
                alpha = 0.95
              )
          } else {
            p_mca <- p_mca +
              geom_point(
                data = row_plot_df,
                aes(x = Dim1, y = Dim2),
                color = "#94a3b8",
                size = 1.3,
                alpha = 0.35
              )
          }
        }
        if (isTRUE(can_draw_mca_category_ellipse)) {
          if (isTRUE(use_mca_individual_info_colors) || isTRUE(use_mca_individual_group_colors)) {
            p_mca <- p_mca +
              stat_ellipse(
                data = mca_ellipse_df,
                aes(x = Dim1, y = Dim2, color = Variable),
                geom = "path",
                linewidth = 0.5,
                linetype = "dashed",
                type = "norm",
                level = 0.95,
                inherit.aes = FALSE,
                show.legend = FALSE
              )
          } else {
            p_mca <- p_mca +
              stat_ellipse(
                data = mca_ellipse_df,
                aes(x = Dim1, y = Dim2, color = Variable, fill = Variable),
                geom = "polygon",
                alpha = 0.10,
                linewidth = 0.4,
                type = "norm",
                level = 0.95,
                inherit.aes = FALSE,
                show.legend = FALSE
              )
          }
        }
        if (isTRUE(show_mca_category_points)) {
          p_mca <- p_mca +
            geom_point(
              data = col_plot_df,
              aes(x = Dim1, y = Dim2, color = Variable),
              shape = 17,
              size = 3.2,
              alpha = 0.9
            )
        }
        if (isTRUE(show_mca_category_labels) && isTRUE(show_mca_category_points)) {
          p_mca <- p_mca +
            geom_text(
              data = col_plot_df,
              aes(x = Dim1 + mca_label_nudge_x, y = Dim2 + mca_label_nudge_y, label = label, color = Variable),
              vjust = -0.75,
              size = 3.0,
              fontface = "bold",
              show.legend = FALSE
            )
        }

        if (isTRUE(show_mca_category_points)) {
          p_mca <- p_mca + scale_color_manual(values = var_cols, drop = FALSE)
          if (isTRUE(can_draw_mca_category_ellipse) && !isTRUE(use_mca_individual_info_colors) && !isTRUE(use_mca_individual_group_colors)) {
            p_mca <- p_mca + scale_fill_manual(values = var_cols, drop = FALSE)
          }
        }
        if (isTRUE(use_mca_individual_group_colors) && !is.null(mca_group_cols) && length(mca_group_cols) > 0) {
          p_mca <- p_mca + scale_fill_manual(
            values = mca_group_cols,
            drop = FALSE,
            name = if (!is.null(grouping_var_name) && nzchar(grouping_var_name)) grouping_var_name else "Group"
          )
        } else if (isTRUE(use_mca_individual_cos2_colors)) {
          p_mca <- p_mca + scale_fill_gradientn(
            colours = c("#e2e8f0", "#38bdf8", "#0f172a"),
            na.value = "#94a3b8",
            name = "Individual cos2"
          )
        } else if (isTRUE(use_mca_individual_contrib_colors)) {
          p_mca <- p_mca + scale_fill_gradientn(
            colours = c("#e2e8f0", "#f59e0b", "#7f1d1d"),
            na.value = "#94a3b8",
            name = "Individual contribution (%)"
          )
        }

        # Keep axis scaling stable when optional layers (e.g., ellipses) are toggled.
        mca_axis_limits <- function(values, pad_ratio = 0.08, pad_min = 0.15) {
          finite_vals <- values[is.finite(values)]
          if (length(finite_vals) == 0) return(c(-1, 1))
          vmin <- min(finite_vals)
          vmax <- max(finite_vals)
          span <- vmax - vmin
          if (!is.finite(span) || span <= .Machine$double.eps) {
            center <- if (is.finite(vmin)) vmin else 0
            return(c(center - 1, center + 1))
          }
          pad <- max(pad_min, span * pad_ratio)
          c(vmin - pad, vmax + pad)
        }
        mca_xlim <- mca_axis_limits(c(row_plot_df$Dim1, col_plot_df$Dim1))
        mca_ylim <- mca_axis_limits(c(row_plot_df$Dim2, col_plot_df$Dim2))
        p_mca <- p_mca + coord_cartesian(xlim = mca_xlim, ylim = mca_ylim)

        p_mca <- p_mca +
          labs(
            title = "Multiple Correspondence Analysis (MCA)",
            subtitle = paste(subtitle_parts, collapse = " | "),
            x = x_label,
            y = y_label,
            color = "Variable"
          ) +
          theme_minimal()

        if (!isTRUE(show_mca_legend)) {
          p_mca <- p_mca + theme(legend.position = "none")
        }

        custom_ggsave(output_image, plot = p_mca, plot_key = "analysis_plot", width = 10, height = 8, dpi = 300)
        result_list$plot_path <- output_image
        result_list$plot_generated <- TRUE
      }, error = function(e) {
        call_text <- tryCatch(paste(deparse(conditionCall(e)), collapse = " "), error = function(err) "")
        mca_plot_error <<- paste0(e$message, if (nzchar(call_text)) paste0(" [", call_text, "]") else "")
      })
      if (!is.null(mca_plot_error) && nzchar(mca_plot_error)) {
        result_list$plot_error <- mca_plot_error
      }

    } else if (is_pca_mode) {
       # PCA
       # grouping_col is already prepared above if response_var was valid
       include_scree <- identical(base_analysis_mode, "multivariate_pca")
       is_pca_biplot_mode <- identical(base_analysis_mode, "multivariate_pca_biplot")
       pca_plot_title <- if (is_pca_biplot_mode) "PCA Biplot (Individuals + Variables)" else "PCA Individuals Map"
       auto_cluster_pre_pca <- FALSE
       auto_cluster_post_pca <- FALSE
       pca_res_for_auto <- NULL
       result_list$auto_cluster_before_pca <- FALSE
       result_list$auto_cluster_after_pca <- FALSE
       if (is_pca_biplot_mode) {
         result_list$auto_cluster_before_pca_biplot <- FALSE
         result_list$auto_cluster_after_pca_biplot <- FALSE
       }
       result_list$auto_cluster_requested <- isTRUE(pca_auto_clustering_enabled)

       pca_plot_labels_cfg <- to_plain_list(resolve_labels_for_plot("analysis_plot"))
       show_biplot_vectors <- resolve_plot_element_flag(
         pca_plot_labels_cfg,
         "show_biplot_vectors",
         is_pca_biplot_mode
       )
       show_group_ellipse <- resolve_plot_element_flag(pca_plot_labels_cfg, "show_group_ellipse", TRUE)
       show_ellipse_significance <- resolve_plot_element_flag(pca_plot_labels_cfg, "show_ellipse_significance", FALSE)
       pca_label_nudge_x <- resolve_plot_element_numeric(pca_plot_labels_cfg, "point_label_nudge_x", 0, -2, 2)
       pca_label_nudge_y <- resolve_plot_element_numeric(pca_plot_labels_cfg, "point_label_nudge_y", 0, -2, 2)
       ellipse_conf_level <- 0.95
       ellipse_conf_raw <- suppressWarnings(as.numeric(pca_plot_labels_cfg$ellipse_conf_level))
       if (length(ellipse_conf_raw) > 0) {
         ellipse_conf_val <- ellipse_conf_raw[1]
         if (isTRUE(is.finite(ellipse_conf_val)) && ellipse_conf_val > 0.5 && ellipse_conf_val < 0.999) {
           ellipse_conf_level <- ellipse_conf_val
         }
       }

       # For PCA/PCA Biplot: if no grouping variable is provided, run clustering first
       # and use cluster labels as groups.
       if (is.null(grouping_col) && isTRUE(pca_auto_clustering_enabled)) {
        auto_cluster_method_selected <- normalize_pca_auto_cluster_method(
          pca_auto_cluster_method,
          default = "kmeans"
        )
        auto_cluster_stage_selected <- normalize_cluster_stage(
          pca_auto_cluster_stage,
          default = "before"
        )
        result_list$auto_cluster_method_requested <- auto_cluster_method_selected
        result_list$auto_cluster_stage_requested <- auto_cluster_stage_selected
        result_list$auto_cluster_optimization_method <- if (identical(auto_cluster_method_selected, "kmeans")) {
          cluster_optimization_method
        } else {
          "not_applicable"
        }

        cluster_data_auto <- NULL
        if (identical(auto_cluster_stage_selected, "after")) {
          pca_res_for_auto <- tryCatch(prcomp(num_data, center = TRUE, scale. = TRUE), error = function(e) NULL)
          if (!is.null(pca_res_for_auto) && !is.null(pca_res_for_auto$x)) {
            pca_cluster_space <- select_pca_clustering_scores(
              pca_res = pca_res_for_auto,
              max_dims = 2L
            )
            cluster_data_auto <- pca_cluster_space$scores
            result_list$auto_cluster_dims_used <- as.numeric(pca_cluster_space$dims_used)
            result_list$auto_cluster_dims_total <- as.numeric(pca_cluster_space$total_dims)
            result_list$auto_cluster_dim_selection_rule <- as.character(pca_cluster_space$rule)
            result_list$auto_cluster_retained_variance_pct <- if (is.finite(pca_cluster_space$retained_variance_percent)) {
              as.numeric(pca_cluster_space$retained_variance_percent)
            } else {
              NA_real_
            }
            result_list$auto_cluster_scale <- if (
              is.finite(pca_cluster_space$total_dims) &&
              is.finite(pca_cluster_space$dims_used) &&
              pca_cluster_space$dims_used < pca_cluster_space$total_dims
            ) {
              "pca_scores_first_two"
            } else {
              "pca_scores"
            }
          } else {
            result_list$auto_cluster_warning <- "Auto-clustering after PCA failed while computing PCA scores."
          }
        } else {
          cluster_data_auto <- zscore_matrix_safe(num_data)
          result_list$auto_cluster_scale <- "zscore"
          result_list$auto_cluster_dims_used <- as.numeric(ncol(cluster_data_auto))
        }
        if (is.null(cluster_data_auto)) {
          cluster_data_auto <- matrix(numeric(0), nrow = 0, ncol = 0)
        }
        validation_cluster_data_auto <- if (identical(auto_cluster_stage_selected, "after")) {
          cluster_data_auto
        } else {
          zscore_matrix_safe(num_data)
        }
        n_obs_auto <- nrow(cluster_data_auto)
        max_k_auto <- if (identical(auto_cluster_method_selected, "hierarchical")) {
          min(10, n_obs_auto - 1)
        } else {
          min(8, n_obs_auto - 1)
        }
        manual_k_override <- resolve_manual_k_override(
          enabled = manual_cluster_k_enabled,
          requested_k = manual_cluster_k_requested,
          max_allowed_k = max_k_auto
        )
        if (isTRUE(manual_k_override$enabled)) {
          result_list$manual_cluster_k_enabled <- TRUE
          result_list$manual_cluster_k_requested <- as.integer(manual_k_override$requested_k)
          result_list$manual_cluster_k_used <- as.integer(manual_k_override$used_k)
          if (!is.null(manual_k_override$warning) && nzchar(manual_k_override$warning)) {
            result_list$manual_cluster_k_warning <- manual_k_override$warning
          }
        }
        if (is.finite(max_k_auto) && max_k_auto >= 2) {
          dist_auto <- tryCatch(stats::dist(cluster_data_auto), error = function(e) NULL)
          if (!is.null(dist_auto)) {
            if (identical(auto_cluster_method_selected, "hierarchical")) {
              hc_auto <- tryCatch(stats::hclust(dist_auto, method = "ward.D2"), error = function(e) NULL)
              if (!is.null(hc_auto)) {
                if (isTRUE(manual_k_override$enabled)) {
                  k_choice_auto <- list(
                    k = as.integer(manual_k_override$used_k),
                    rule = "manual_k_override",
                    elbow_k = NA_integer_,
                    silhouette_k = NA_integer_,
                    silhouette_best = NA_real_,
                    decision_score = NA_real_
                  )
                  chosen_k_auto <- as.integer(manual_k_override$used_k)
                  result_list$auto_cluster_optimization_method <- "manual_k"
                } else {
                  sil_auto <- rep(NA_real_, max_k_auto)

                  for (k_try in 2:max_k_auto) {
                    part_try <- tryCatch(stats::cutree(hc_auto, k = k_try), error = function(e) NULL)
                    if (is.null(part_try) || length(part_try) != n_obs_auto) next

                    sil_avg <- tryCatch({
                      sil_obj <- cluster::silhouette(part_try, dist_auto)
                      mean(sil_obj[, 3], na.rm = TRUE)
                    }, error = function(e) NA_real_)
                    if (is.finite(sil_avg)) sil_auto[k_try] <- sil_avg
                  }

                  result_list$auto_cluster_optimization_data <- list(
                    k_values = seq_len(max_k_auto),
                    wss = rep(NA_real_, max_k_auto),
                    silhouette = sil_auto
                  )

                  k_choice_auto <- choose_k_from_elbow_silhouette(
                    elbow_k = NA_integer_,
                    silhouette_values = sil_auto,
                    k_values = seq_len(max_k_auto),
                    method = "silhouette"
                  )
                  chosen_k_auto <- suppressWarnings(as.integer(k_choice_auto$k))
                  if (!is.finite(chosen_k_auto) || chosen_k_auto < 2) {
                    chosen_k_auto <- 2L
                  }
                }

                best_cluster_assign <- tryCatch(stats::cutree(hc_auto, k = chosen_k_auto), error = function(e) NULL)
                if (!is.null(best_cluster_assign) && length(best_cluster_assign) == n_obs_auto) {
                  best_cluster_assign <- as.integer(best_cluster_assign)
                  cluster_levels <- sort(unique(best_cluster_assign))
                  grouping_col <- factor(
                    paste0("Cluster ", best_cluster_assign),
                    levels = paste0("Cluster ", cluster_levels)
                  )
                  grouping_var_name <- "Auto Clusters"
                  if (identical(auto_cluster_stage_selected, "after")) {
                    auto_cluster_post_pca <- TRUE
                    result_list$auto_cluster_after_pca <- TRUE
                    if (is_pca_biplot_mode) {
                      result_list$auto_cluster_after_pca_biplot <- TRUE
                    }
                  } else {
                    auto_cluster_pre_pca <- TRUE
                    result_list$auto_cluster_before_pca <- TRUE
                    if (is_pca_biplot_mode) {
                      result_list$auto_cluster_before_pca_biplot <- TRUE
                    }
                  }
                  result_list$auto_cluster_stage_used <- if (isTRUE(result_list$auto_cluster_after_pca)) "after" else "before"

                  result_list$auto_cluster_method <- "hierarchical"
                  result_list$auto_cluster_strategy <- "hierarchical_ward"
                  result_list$auto_cluster_hclust_method <- "ward.D2"
                  result_list$auto_cluster_decision_rule <- k_choice_auto$rule
                  result_list$auto_cluster_k <- as.integer(chosen_k_auto)
                  result_list$auto_cluster_elbow_k <- NA_integer_
                  result_list$auto_cluster_silhouette_k <- if (!isTRUE(manual_k_override$enabled) && is.finite(k_choice_auto$silhouette_k)) as.integer(k_choice_auto$silhouette_k) else NA_integer_
                  sil_obj_final <- tryCatch(cluster::silhouette(best_cluster_assign, dist_auto), error = function(e) NULL)
                  sil_final <- if (!is.null(sil_obj_final)) {
                    as.numeric(mean(sil_obj_final[, 3], na.rm = TRUE))
                  } else {
                    NA_real_
                  }
                  result_list$auto_cluster_avg_silhouette <- if (is.finite(sil_final)) sil_final else NA_real_
                  result_list$auto_cluster_decision_score <- if (is.finite(k_choice_auto$decision_score)) as.numeric(k_choice_auto$decision_score) else NA_real_
                  auto_sizes <- table(grouping_col)
                  result_list$auto_cluster_sizes <- as.list(as.numeric(auto_sizes))
                  names(result_list$auto_cluster_sizes) <- names(auto_sizes)
                  tryCatch({
                    dendro_path <- gsub("\\.png$", "_auto_dendrogram.png", output_image)
                    label_cfg <- resolve_base_label_config(
                      "analysis_plot",
                      default_title = "PCA Hierarchical Clustering Dendrogram",
                      default_x = "",
                      default_y = ""
                    )
                    ngr_open_png_with_svg(dendro_path, width = 920, height = 580)
                    plot(
                      hc_auto,
                      main = "",
                      xlab = "",
                      sub = "",
                      ylab = "Linkage Height (Ward.D2 on Euclidean distance)",
                      cex = 0.8,
                      hang = -1
                    )
                    rect.hclust(hc_auto, k = as.integer(chosen_k_auto), border = "#dc2626")
                    render_base_label_config(label_cfg, title_line = 1.2, x_line = 2.8, y_line = 3.0, caption_line = 4.4)
                    mtext(
                      paste0(
                        if (isTRUE(manual_k_override$enabled)) "Manual k = " else "Selected k = ",
                        as.integer(chosen_k_auto),
                        " | Stage = ", if (identical(auto_cluster_stage_selected, "after")) "after PCA" else "before PCA"
                      ),
                      side = 1,
                      line = 3.6,
                      cex = 0.82,
                      col = "#475569"
                    )
                    ngr_close_png_with_svg()
                    result_list$dendrogram_path <- dendro_path
                  }, error = function(e) {
                    result_list$dendrogram_error <- e$message
                  })
                  if (!is.null(sil_obj_final)) {
                    tryCatch({
                      sil_path <- gsub("\\.png$", "_auto_silhouette.png", output_image)
                      label_cfg <- resolve_base_label_config(
                        "silhouette_plot",
                        default_title = paste("PCA Auto-Clustering Silhouette Plot (k =", chosen_k_auto, ")"),
                        default_x = "",
                        default_y = ""
                      )
                      ngr_open_png_with_svg(sil_path, width = 650, height = 430)
                      plot(sil_obj_final, main = "", col = palette_main, border = NA)
                      render_base_label_config(label_cfg, title_line = 1.1, x_line = 2.6, y_line = 2.8, caption_line = 4.1)
                      ngr_close_png_with_svg()
                      result_list$silhouette_plot_path <- sil_path
                      result_list$silhouette_table <- build_silhouette_table_payload(
                        sil_obj_final,
                        observation_ids = rownames(cluster_data_auto),
                        cluster_label_map = setNames(paste0("Cluster ", cluster_levels), as.character(cluster_levels)),
                        scope = "full_rows"
                      )
                    }, error = function(e) {
                      result_list$silhouette_error <- e$message
                    })
                  }
                  if (isTRUE(manual_k_override$enabled)) {
                    result_list$manual_cluster_validation <- run_manual_cluster_validation(
                      cluster_input = validation_cluster_data_auto,
                      selected_k = chosen_k_auto,
                      output_image = output_image,
                      plot_suffix = "_auto_manual_validation_silhouette_trend.png",
                      plot_title_prefix = "PCA Manual K Validation",
                      palette_main = palette_main,
                      palette_accent = palette_accent
                    )
                    if (!is.null(result_list$manual_cluster_validation$silhouette_trend_plot_path)) {
                      result_list$silhouette_trend_plot_path <- result_list$manual_cluster_validation$silhouette_trend_plot_path
                    }
                    if (!is.null(result_list$manual_cluster_validation$silhouette_trend_plot_error) && nzchar(result_list$manual_cluster_validation$silhouette_trend_plot_error)) {
                      result_list$silhouette_trend_plot_error <- result_list$manual_cluster_validation$silhouette_trend_plot_error
                    }
                  }
                } else {
                  result_list$auto_cluster_warning <- "Hierarchical auto-clustering for PCA/PCA biplot could not find a valid cluster solution."
                }
              } else {
                result_list$auto_cluster_warning <- "Hierarchical auto-clustering for PCA/PCA biplot failed while building dendrogram."
              }
            } else {
              best_cluster_assign <- NULL
              chosen_k_auto <- NA_integer_
              k_choice_auto <- list(rule = "manual_k_override", silhouette_k = NA_integer_, decision_score = NA_real_)
              elbow_k_auto <- NA_integer_
              if (isTRUE(manual_k_override$enabled)) {
                chosen_k_auto <- as.integer(manual_k_override$used_k)
                km_manual <- tryCatch(stats::kmeans(cluster_data_auto, centers = chosen_k_auto, nstart = 25), error = function(e) NULL)
                best_cluster_assign <- if (!is.null(km_manual) && length(km_manual$cluster) == n_obs_auto) as.integer(km_manual$cluster) else NULL
                result_list$auto_cluster_optimization_method <- "manual_k"
              } else {
                wss_auto <- rep(NA_real_, max_k_auto)
                sil_auto <- rep(NA_real_, max_k_auto)
                km_assignments <- list()

                wss_auto[1] <- tryCatch({
                  km_one <- stats::kmeans(cluster_data_auto, centers = 1, nstart = 20)
                  sum(km_one$withinss)
                }, error = function(e) NA_real_)

                for (k_try in 2:max_k_auto) {
                  km_try <- tryCatch(stats::kmeans(cluster_data_auto, centers = k_try, nstart = 20), error = function(e) NULL)
                  if (is.null(km_try)) next
                  wss_auto[k_try] <- sum(km_try$withinss)
                  km_assignments[[as.character(k_try)]] <- as.integer(km_try$cluster)
                  sil_avg <- tryCatch({
                    sil_obj <- cluster::silhouette(km_try$cluster, dist_auto)
                    mean(sil_obj[, 3], na.rm = TRUE)
                  }, error = function(e) NA_real_)
                  if (is.finite(sil_avg)) sil_auto[k_try] <- sil_avg
                }
                result_list$auto_cluster_optimization_data <- list(
                  k_values = seq_len(max_k_auto),
                  wss = wss_auto,
                  silhouette = sil_auto
                )
                show_auto_elbow_plot <- cluster_optimization_method %in% c("both", "elbow")
                show_auto_silhouette_plot <- cluster_optimization_method %in% c("both", "silhouette")
                if (isTRUE(show_auto_elbow_plot)) {
                auto_elbow_path <- gsub("\\.png$", "_auto_elbow.png", output_image)
                tryCatch({
                  label_cfg <- resolve_base_label_config(
                    "elbow_plot",
                    default_title = "PCA Auto-Clustering Elbow Method",
                    default_x = "Number of Clusters K",
                    default_y = "Total WSS"
                  )
                  ngr_open_png_with_svg(auto_elbow_path, width = 700, height = 450)
                  plot(
                    seq_len(max_k_auto),
                    wss_auto,
                    type = "b",
                    pch = 19,
                    frame = FALSE,
                    xlab = "",
                    ylab = "",
                    main = "",
                    col = palette_main
                  )
                  render_base_label_config(label_cfg, title_line = 1.1, x_line = 2.6, y_line = 2.8, caption_line = 4.1)
                  ngr_close_png_with_svg()
                  result_list$elbow_plot_path <- auto_elbow_path
                }, error = function(e) {
                  result_list$elbow_plot_error <<- e$message
                })
              }
              if (isTRUE(show_auto_silhouette_plot)) {
                auto_silhouette_path <- gsub("\\.png$", "_auto_silhouette_trend.png", output_image)
                tryCatch({
                  valid_sil_idx <- which(is.finite(sil_auto) & seq_along(sil_auto) >= 2)
                  best_k_auto <- if (length(valid_sil_idx) > 0) valid_sil_idx[which.max(sil_auto[valid_sil_idx])] else NA_integer_
                  best_sil_auto <- if (is.finite(best_k_auto)) sil_auto[best_k_auto] else NA_real_
                  label_cfg <- resolve_base_label_config(
                    "silhouette_trend_plot",
                    default_title = "PCA Auto-Clustering Silhouette Method",
                    default_x = "Number of Clusters K",
                    default_y = "Avg Silhouette Width"
                  )
                  ngr_open_png_with_svg(auto_silhouette_path, width = 700, height = 450)
                  if (max_k_auto >= 2) {
                    plot(
                      2:max_k_auto,
                      sil_auto[2:max_k_auto],
                      type = "b",
                      pch = 19,
                      frame = FALSE,
                      xlab = "",
                      ylab = "",
                      main = "",
                      col = palette_accent
                    )
                    if (is.finite(best_k_auto) && is.finite(best_sil_auto)) {
                      points(best_k_auto, best_sil_auto, col = palette_main, pch = 19, cex = 1.4)
                    }
                  } else {
                    plot.new()
                    text(0.5, 0.5, "Silhouette trend unavailable (need at least k=2).")
                  }
                  render_base_label_config(label_cfg, title_line = 1.1, x_line = 2.6, y_line = 2.8, caption_line = 4.1)
                  ngr_close_png_with_svg()
                  result_list$silhouette_trend_plot_path <- auto_silhouette_path
                }, error = function(e) {
                  result_list$silhouette_trend_plot_error <<- e$message
                })
              }

                elbow_k_auto <- compute_elbow_k(seq_len(max_k_auto), wss_auto)
                k_choice_auto <- choose_k_from_elbow_silhouette(
                  elbow_k = elbow_k_auto,
                  silhouette_values = sil_auto,
                  k_values = seq_len(max_k_auto),
                  method = cluster_optimization_method
                )
                chosen_k_auto <- suppressWarnings(as.integer(k_choice_auto$k))
                chosen_key <- as.character(chosen_k_auto)
                best_cluster_assign <- if (nzchar(chosen_key) && !is.null(km_assignments[[chosen_key]])) {
                  as.integer(km_assignments[[chosen_key]])
                } else {
                  NULL
                }
              }

              if (!is.null(best_cluster_assign) && length(best_cluster_assign) == n_obs_auto) {
                cluster_levels <- sort(unique(best_cluster_assign))
                grouping_col <- factor(
                  paste0("Cluster ", best_cluster_assign),
                  levels = paste0("Cluster ", cluster_levels)
                )
                grouping_var_name <- "Auto Clusters"
                if (identical(auto_cluster_stage_selected, "after")) {
                  auto_cluster_post_pca <- TRUE
                  result_list$auto_cluster_after_pca <- TRUE
                  if (is_pca_biplot_mode) {
                    result_list$auto_cluster_after_pca_biplot <- TRUE
                  }
                } else {
                  auto_cluster_pre_pca <- TRUE
                  result_list$auto_cluster_before_pca <- TRUE
                  if (is_pca_biplot_mode) {
                    result_list$auto_cluster_before_pca_biplot <- TRUE
                  }
                }
                result_list$auto_cluster_stage_used <- if (isTRUE(result_list$auto_cluster_after_pca)) "after" else "before"
                result_list$auto_cluster_method <- "kmeans"
                result_list$auto_cluster_strategy <- "kmeans"
                result_list$auto_cluster_optimization_method <- if (isTRUE(manual_k_override$enabled)) "manual_k" else cluster_optimization_method
                result_list$auto_cluster_decision_rule <- k_choice_auto$rule
                result_list$auto_cluster_k <- as.integer(chosen_k_auto)
                result_list$auto_cluster_elbow_k <- if (!isTRUE(manual_k_override$enabled) && is.finite(elbow_k_auto)) as.integer(elbow_k_auto) else NA_integer_
                result_list$auto_cluster_silhouette_k <- if (!isTRUE(manual_k_override$enabled) && is.finite(k_choice_auto$silhouette_k)) as.integer(k_choice_auto$silhouette_k) else NA_integer_
                result_list$auto_cluster_avg_silhouette <- NA_real_
                result_list$auto_cluster_decision_score <- if (is.finite(k_choice_auto$decision_score)) as.numeric(k_choice_auto$decision_score) else NA_real_
                auto_sizes <- table(grouping_col)
                result_list$auto_cluster_sizes <- as.list(as.numeric(auto_sizes))
                names(result_list$auto_cluster_sizes) <- names(auto_sizes)
                if (chosen_k_auto >= 2) {
                  tryCatch({
                    sil_obj_final <- cluster::silhouette(best_cluster_assign, dist_auto)
                    sil_path <- gsub("\\.png$", "_auto_silhouette.png", output_image)
                    label_cfg <- resolve_base_label_config(
                      "silhouette_plot",
                      default_title = paste("PCA Auto-Clustering Silhouette Plot (k =", chosen_k_auto, ")"),
                      default_x = "",
                      default_y = ""
                    )
                    ngr_open_png_with_svg(sil_path, width = 650, height = 430)
                    plot(sil_obj_final, main = "", col = palette_main, border = NA)
                    render_base_label_config(label_cfg, title_line = 1.1, x_line = 2.6, y_line = 2.8, caption_line = 4.1)
                    ngr_close_png_with_svg()
                    result_list$silhouette_plot_path <- sil_path
                    result_list$auto_cluster_avg_silhouette <- as.numeric(mean(sil_obj_final[, 3], na.rm = TRUE))
                    result_list$silhouette_table <- build_silhouette_table_payload(
                      sil_obj_final,
                      observation_ids = rownames(cluster_data_auto),
                      cluster_label_map = setNames(paste0("Cluster ", cluster_levels), as.character(cluster_levels)),
                      scope = "full_rows"
                    )
                  }, error = function(e) {
                    result_list$silhouette_error <- e$message
                  })
                }
                if (isTRUE(manual_k_override$enabled)) {
                  result_list$manual_cluster_validation <- run_manual_cluster_validation(
                    cluster_input = validation_cluster_data_auto,
                    selected_k = chosen_k_auto,
                    output_image = output_image,
                    plot_suffix = "_auto_manual_validation_silhouette_trend.png",
                    plot_title_prefix = "PCA Manual K Validation",
                    palette_main = palette_main,
                    palette_accent = palette_accent
                  )
                  if (!is.null(result_list$manual_cluster_validation$silhouette_trend_plot_path)) {
                    result_list$silhouette_trend_plot_path <- result_list$manual_cluster_validation$silhouette_trend_plot_path
                  }
                  if (!is.null(result_list$manual_cluster_validation$silhouette_trend_plot_error) && nzchar(result_list$manual_cluster_validation$silhouette_trend_plot_error)) {
                    result_list$silhouette_trend_plot_error <- result_list$manual_cluster_validation$silhouette_trend_plot_error
                  }
                }
              } else {
                result_list$auto_cluster_warning <- "Auto-clustering for PCA/PCA biplot could not find a valid cluster solution."
              }
            }
          } else {
            result_list$auto_cluster_warning <- "Auto-clustering for PCA/PCA biplot failed while computing distances."
          }
        } else {
          result_list$auto_cluster_warning <- "Auto-clustering for PCA/PCA biplot needs at least 3 complete rows."
        }
       } else if (is.null(grouping_col) && !isTRUE(pca_auto_clustering_enabled)) {
         result_list$auto_cluster_note <- "Auto-clustering for PCA/PCA biplot is disabled."
       }

       if (!is.null(grouping_var_name)) {
         result_list$grouping_variable <- grouping_var_name
       }
       if (is_pca_biplot_mode && isTRUE(auto_cluster_pre_pca)) {
         pca_plot_title <- "PCA Biplot (Clustered Before PCA)"
       } else if (!is_pca_biplot_mode && isTRUE(auto_cluster_pre_pca)) {
         pca_plot_title <- "PCA Individuals Map (Clustered Before PCA)"
       } else if (is_pca_biplot_mode && isTRUE(auto_cluster_post_pca)) {
         pca_plot_title <- "PCA Biplot (Clustered After PCA)"
       } else if (!is_pca_biplot_mode && isTRUE(auto_cluster_post_pca)) {
         pca_plot_title <- "PCA Individuals Map (Clustered After PCA)"
       }
       result_list$pca_visualization <- if (is_pca_biplot_mode) "biplot" else "individuals"
       result_list$pca_show_biplot_vectors <- isTRUE(show_biplot_vectors)
       result_list$pca_show_group_ellipse <- isTRUE(show_group_ellipse)
       result_list$pca_show_ellipse_significance <- isTRUE(show_ellipse_significance)
       result_list$pca_ellipse_level <- as.numeric(ellipse_conf_level)
       result_list$pca_grouping_source <- if (isTRUE(auto_cluster_pre_pca)) "auto_clustering_before" else if (isTRUE(auto_cluster_post_pca)) "auto_clustering_after" else if (!is.null(grouping_var_name)) "user_group" else "none"
       
       pca_res <- if (!is.null(pca_res_for_auto)) pca_res_for_auto else prcomp(num_data, center = TRUE, scale. = TRUE)
       
       # Variance explained
       eig_vals <- pca_res$sdev^2
       variance_pct <- round(eig_vals / sum(eig_vals) * 100, 2)
       cum_variance <- cumsum(variance_pct)
       
       result_list$eigenvalues <- data.frame(
         PC = paste0("PC", 1:length(eig_vals)),
         Eigenvalue = round(eig_vals, 3),
         Variance_Percent = variance_pct,
         Cumulative_Percent = cum_variance
       )
       
       # Loadings (Rotation) - Top 5 PCs or all
       n_pc <- min(ncol(num_data), 5)
       loadings_df <- as.data.frame(pca_res$rotation[, 1:n_pc])
       loadings_df$Variable <- rownames(loadings_df)
       result_list$loadings <- loadings_df
       
       # Scores (Individuals) - Top 5 PCs
       scores_df <- as.data.frame(pca_res$x[, 1:n_pc])
       # result_list$scores <- scores_df # Too large to send all? Maybe send summary or subset?
       # We'll rely on the plot.
       
       # Generate PLOTS
       # 1. Scree Plot (Secondary) - PCA mode only
       if (isTRUE(include_scree)) {
         scree_path <- gsub("\\.png$", "_scree.png", output_image)
         tryCatch({
            label_cfg <- resolve_base_label_config(
              "scree_plot",
              default_title = "Scree Plot (Variance Explained)",
              default_x = "Principal Component",
              default_y = "Percentage of Variance"
            )
            ngr_open_png_with_svg(scree_path, width = 800, height = 600)
            barplot(variance_pct[1:min(10, length(variance_pct))], 
                    main = "",
                    xlab = "", ylab = "",
                    col = "steelblue", border = "white", ylim = c(0, max(variance_pct)*1.1))
            lines(x = 1:min(10, length(variance_pct)), y = variance_pct[1:min(10, length(variance_pct))], type="b", pch=19, col="red")
            render_base_label_config(label_cfg, title_line = 1.2, x_line = 2.8, y_line = 3.0, caption_line = 4.4)
            ngr_close_png_with_svg()
            result_list$scree_plot_path <- scree_path
            result_list$plot_generated <- TRUE
         }, error = function(e) {
            result_list$scree_plot_error <<- e$message
         })
       }
       
       # 2. Main PCA projection (Individuals or Biplot based on mode/element toggles)
       # output_image is the main path
       tryCatch({
          library(ggplot2)
          
          pc_data <- data.frame(pca_res$x[, 1:2], stringsAsFactors = FALSE)
          colnames(pc_data) <- c("PC1", "PC2")
          if (!is.null(grouping_col)) {
             pc_data$Group <- droplevels(grouping_col)
          }
          
          xlab <- paste0("PC1 (", variance_pct[1], "%)")
          ylab <- paste0("PC2 (", variance_pct[2], "%)")
          base_cols <- pick_cols(ifelse(is.null(grouping_col), 1, nlevels(pc_data$Group)))

          can_draw_ellipse <- FALSE
          if (!is.null(grouping_col) && isTRUE(show_group_ellipse)) {
             if (nlevels(pc_data$Group) <= 10) {
               obs_per_group <- table(pc_data$Group)
               if (all(obs_per_group >= 3)) {
                 can_draw_ellipse <- TRUE
               }
             }
          }
          result_list$pca_group_ellipse_supported <- isTRUE(can_draw_ellipse)

          fmt_p <- function(pv) {
            if (!is.finite(pv)) return("N/A")
            if (pv < 0.0001) return(format(pv, scientific = TRUE, digits = 4))
            format(round(pv, 4), nsmall = 4)
          }

          ellipse_sig_text <- NULL
          if (isTRUE(show_ellipse_significance) && !is.null(grouping_col) && nlevels(pc_data$Group) >= 2) {
            ellipse_p_val <- tryCatch({
              manova_fit <- stats::manova(cbind(PC1, PC2) ~ Group, data = pc_data)
              manova_stats <- summary(manova_fit, test = "Pillai")$stats
              as.numeric(manova_stats[1, "Pr(>F)"])
            }, error = function(e) NA_real_)
            if (is.finite(ellipse_p_val)) {
              ellipse_sig_text <- paste0("Group-separation p (Pillai MANOVA): ", fmt_p(ellipse_p_val))
              result_list$ellipse_significance_test <- "Pillai MANOVA on PC1-PC2"
              result_list$ellipse_significance_p <- as.numeric(ellipse_p_val)
              result_list$ellipse_significance_formatted_p <- fmt_p(ellipse_p_val)
              result_list$ellipse_significant <- ellipse_p_val < alpha_val
            }
          }

          subtitle_parts <- c(
            if (isTRUE(show_biplot_vectors)) "Individuals + variable vectors" else "Individuals projection"
          )
          if (isTRUE(auto_cluster_pre_pca) && isTRUE(is.finite(result_list$auto_cluster_avg_silhouette))) {
            subtitle_parts <- c(
              subtitle_parts,
              paste0(
                "Auto-clustered first (k = ",
                as.integer(result_list$auto_cluster_k),
                ", silhouette = ",
                format(round(as.numeric(result_list$auto_cluster_avg_silhouette), 4), nsmall = 4),
                ")"
              )
            )
          }
          if (isTRUE(can_draw_ellipse)) {
            subtitle_parts <- c(subtitle_parts, paste0(round(ellipse_conf_level * 100, 1), "% confidence ellipses"))
          }
          if (!is.null(ellipse_sig_text) && nzchar(ellipse_sig_text)) {
            subtitle_parts <- c(subtitle_parts, ellipse_sig_text)
          }

          p <- ggplot(pc_data, aes(x = PC1, y = PC2)) +
               geom_hline(yintercept = 0, linetype = "dashed", color = "gray") +
               geom_vline(xintercept = 0, linetype = "dashed", color = "gray") +
               labs(
                 title = pca_plot_title,
                 subtitle = paste(subtitle_parts, collapse = " | "),
                 x = xlab,
                 y = ylab
               ) +
               theme_minimal()
          
          if (!is.null(grouping_col)) {
             p <- p + geom_point(aes(color = Group), alpha = 0.7) +
                 scale_color_manual(values = base_cols)
          } else {
             p <- p + geom_point(color = palette_main, alpha = 0.7)
          }

          if (isTRUE(can_draw_ellipse)) {
            p <- p + stat_ellipse(
              aes(color = Group, fill = Group),
              geom = "polygon",
              alpha = 0.1,
              linewidth = 0.45,
              type = "norm",
              level = ellipse_conf_level
            )
          }

          if (isTRUE(show_biplot_vectors)) {
            pc1_scores_span <- max(abs(pc_data$PC1), na.rm = TRUE)
            pc2_scores_span <- max(abs(pc_data$PC2), na.rm = TRUE)
            pc1_load_span <- max(abs(pca_res$rotation[, 1]), na.rm = TRUE)
            pc2_load_span <- max(abs(pca_res$rotation[, 2]), na.rm = TRUE)
            loadings_mult <- min(
              if (is.finite(pc1_load_span) && pc1_load_span > 0) pc1_scores_span / pc1_load_span else Inf,
              if (is.finite(pc2_load_span) && pc2_load_span > 0) pc2_scores_span / pc2_load_span else Inf
            ) * 0.8
            if (!is.finite(loadings_mult) || loadings_mult <= 0) loadings_mult <- 1
            arrow_data <- data.frame(pca_res$rotation[, 1:2] * loadings_mult, stringsAsFactors = FALSE)
            colnames(arrow_data) <- c("x", "y")
            arrow_data$var <- rownames(arrow_data)

            p <- p +
              geom_segment(
                data = arrow_data,
                aes(x = 0, y = 0, xend = x, yend = y),
                arrow = arrow(length = grid::unit(0.2, "cm")),
                color = palette_accent
              ) +
              geom_text(
                data = arrow_data,
                aes(x = x + pca_label_nudge_x, y = y + pca_label_nudge_y, label = var),
                color = palette_main,
                vjust = -0.5,
                fontface = "bold"
              )
          }

          custom_ggsave(output_image, plot = p, plot_key = "analysis_plot", width = 10, height = 8, dpi = 300)
          result_list$biplot_path <- output_image
          result_list$plot_path <- output_image
          result_list$plot_generated <- TRUE
       }, error = function(e) {
          result_list$biplot_error <<- paste("PCA Plot Error:", e$message)
          result_list$plot_error <- result_list$biplot_error
       })

    } else if (base_analysis_mode == "multivariate_coinertia") {
       # Co-inertia analysis on two numeric variable blocks measured on the same observations.
       x_vars <- predictors
       y_vars <- coinertia_block_y

       if (length(x_vars) < 1 || length(y_vars) < 1) {
         cat(toJSON(list(error = "Co-inertia requires non-empty Block X and Block Y variable sets."), auto_unbox = TRUE))
         quit(save = "no")
       }

       x_data <- data_subset[, x_vars, drop = FALSE]
       y_data <- data_subset[, y_vars, drop = FALSE]

       non_num_x <- names(x_data)[!sapply(x_data, is.numeric)]
       non_num_y <- names(y_data)[!sapply(y_data, is.numeric)]
       if (length(non_num_x) > 0 || length(non_num_y) > 0) {
         non_num_all <- unique(c(non_num_x, non_num_y))
         cat(toJSON(list(error = paste0(
           "Co-inertia requires numeric variables in both blocks. Non-numeric variable(s): ",
           paste(non_num_all, collapse = ", "),
           "."
         )), auto_unbox = TRUE))
         quit(save = "no")
       }

       coinertia_notes <- character(0)
       x_sd <- sapply(x_data, function(v) stats::sd(v, na.rm = TRUE))
       y_sd <- sapply(y_data, function(v) stats::sd(v, na.rm = TRUE))
       keep_x <- is.finite(x_sd) & x_sd > .Machine$double.eps
       keep_y <- is.finite(y_sd) & y_sd > .Machine$double.eps

       removed_x <- names(x_sd)[!keep_x]
       removed_y <- names(y_sd)[!keep_y]
       if (length(removed_x) > 0) {
         coinertia_notes <- c(
           coinertia_notes,
           paste0("Dropped near-constant Block X variable(s): ", paste(removed_x, collapse = ", "), ".")
         )
       }
       if (length(removed_y) > 0) {
         coinertia_notes <- c(
           coinertia_notes,
           paste0("Dropped near-constant Block Y variable(s): ", paste(removed_y, collapse = ", "), ".")
         )
       }

       x_data <- x_data[, keep_x, drop = FALSE]
       y_data <- y_data[, keep_y, drop = FALSE]
       x_vars_used <- colnames(x_data)
       y_vars_used <- colnames(y_data)
       if (length(x_vars_used) < 1 || length(y_vars_used) < 1) {
         cat(toJSON(list(error = "Co-inertia failed: one block became empty after removing near-constant variables."), auto_unbox = TRUE))
         quit(save = "no")
       }

       x_scaled <- scale(as.matrix(x_data), center = TRUE, scale = TRUE)
       y_scaled <- scale(as.matrix(y_data), center = TRUE, scale = TRUE)
       x_scaled[!is.finite(x_scaled)] <- 0
       y_scaled[!is.finite(y_scaled)] <- 0
       n_obs <- nrow(x_scaled)
       if (!is.finite(n_obs) || n_obs < 3) {
         cat(toJSON(list(error = "Co-inertia requires at least 3 complete observations."), auto_unbox = TRUE))
         quit(save = "no")
       }

       cross_cov <- crossprod(x_scaled, y_scaled) / max(1, (n_obs - 1))
       sv <- svd(cross_cov)
       singular_vals <- as.numeric(sv$d)
       keep_idx <- which(is.finite(singular_vals) & singular_vals > .Machine$double.eps)
       if (length(keep_idx) == 0) {
         cat(toJSON(list(error = "Co-inertia failed: no shared structure dimensions were found."), auto_unbox = TRUE))
         quit(save = "no")
       }

       singular_keep <- singular_vals[keep_idx]
       eigen_vals <- singular_keep^2
       variance_pct <- round((eigen_vals / sum(eigen_vals)) * 100, 2)
       cum_variance <- cumsum(variance_pct)
       dim_names <- paste0("Axis", seq_along(eigen_vals))

       x_weights <- sv$u[, keep_idx, drop = FALSE]
       y_weights <- sv$v[, keep_idx, drop = FALSE]
       x_scores <- x_scaled %*% x_weights
       y_scores <- y_scaled %*% y_weights
       x_scores <- sweep(x_scores, 2, singular_keep, "*")
       y_scores <- sweep(y_scores, 2, singular_keep, "*")
       compromise_scores <- (x_scores + y_scores) / 2

       has_second_dim <- ncol(compromise_scores) >= 2
       x_dim2_vals <- if (has_second_dim) x_scores[, 2] else rep(0.08, n_obs)
       y_dim2_vals <- if (has_second_dim) y_scores[, 2] else rep(-0.08, n_obs)
       c_dim2_vals <- if (has_second_dim) compromise_scores[, 2] else rep(0, n_obs)
       co_plot_df <- data.frame(
         Observation = seq_len(n_obs),
         X1 = as.numeric(x_scores[, 1]),
         X2 = as.numeric(x_dim2_vals),
         Y1 = as.numeric(y_scores[, 1]),
         Y2 = as.numeric(y_dim2_vals),
         C1 = as.numeric(compromise_scores[, 1]),
         C2 = as.numeric(c_dim2_vals),
         stringsAsFactors = FALSE
       )

       x_loading_df <- data.frame(
         Variable = paste0("X:", x_vars_used),
         Block = "X",
         PC1 = as.numeric(x_weights[, 1]),
         PC2 = if (ncol(x_weights) >= 2) as.numeric(x_weights[, 2]) else rep(0, nrow(x_weights)),
         stringsAsFactors = FALSE
       )
       y_loading_df <- data.frame(
         Variable = paste0("Y:", y_vars_used),
         Block = "Y",
         PC1 = as.numeric(y_weights[, 1]),
         PC2 = if (ncol(y_weights) >= 2) as.numeric(y_weights[, 2]) else rep(0, nrow(y_weights)),
         stringsAsFactors = FALSE
       )

       result_list$coinertia_summary <- list(
         x_variables = x_vars_used,
         y_variables = y_vars_used,
         x_variable_count = as.numeric(length(x_vars_used)),
         y_variable_count = as.numeric(length(y_vars_used)),
         total_n = as.numeric(n_obs),
         retained_dimensions = as.numeric(length(keep_idx))
       )
       result_list$coinertia_total_covariance <- as.numeric(sum(eigen_vals))
       result_list$coinertia_x_loadings <- x_loading_df
       result_list$coinertia_y_loadings <- y_loading_df
       result_list$coinertia_individual_coordinates <- utils::head(data.frame(
         Observation = as.numeric(co_plot_df$Observation),
         Dim1 = as.numeric(co_plot_df$C1),
         Dim2 = as.numeric(co_plot_df$C2),
         X_Dim1 = as.numeric(co_plot_df$X1),
         X_Dim2 = as.numeric(co_plot_df$X2),
         Y_Dim1 = as.numeric(co_plot_df$Y1),
         Y_Dim2 = as.numeric(co_plot_df$Y2),
         check.names = FALSE
       ), 300)
       result_list$coinertia_individual_count_total <- as.numeric(n_obs)
       result_list$loadings <- rbind(x_loading_df, y_loading_df)
       result_list$eigenvalues <- data.frame(
         PC = dim_names,
         Eigenvalue = round(eigen_vals, 4),
         Variance_Percent = variance_pct,
         Cumulative_Percent = cum_variance
       )
       if (length(coinertia_notes) > 0) {
         result_list$coinertia_notes <- unique(coinertia_notes)
         result_list$coinertia_note <- result_list$coinertia_notes[[1]]
       }

       # Co-inertia scree plot
       scree_path <- gsub("\\.png$", "_scree.png", output_image)
       tryCatch({
          label_cfg <- resolve_base_label_config(
            "scree_plot",
            default_title = "Co-Inertia Eigenvalues (Shared Structure)",
            default_x = "Co-Inertia Axis",
            default_y = "Percentage of Shared Covariance"
          )
          ngr_open_png_with_svg(scree_path, width = 800, height = 600)
          barplot(variance_pct[1:min(10, length(variance_pct))],
                  main = "",
                  xlab = "", ylab = "",
                  col = "steelblue", border = "white", ylim = c(0, max(variance_pct) * 1.1))
          lines(x = 1:min(10, length(variance_pct)), y = variance_pct[1:min(10, length(variance_pct))], type = "b", pch = 19, col = "red")
          render_base_label_config(label_cfg, title_line = 1.2, x_line = 2.8, y_line = 3.0, caption_line = 4.4)
          ngr_close_png_with_svg()
          result_list$scree_plot_path <- scree_path
       }, error = function(e) {
          result_list$scree_plot_error <- e$message
       })

       # Co-inertia projection plot
       coinertia_plot_labels_cfg <- to_plain_list(resolve_labels_for_plot("analysis_plot"))
      show_coinertia_links <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_links", TRUE)
      show_coinertia_link_arrows <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_link_arrows", TRUE)
      show_coinertia_compromise <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_compromise_points", TRUE)
      show_coinertia_block_x <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_block_x_points", TRUE)
      show_coinertia_block_y <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_block_y_points", TRUE)
      show_coinertia_shapes <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_shapes", TRUE)
      show_coinertia_zero_lines <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_zero_lines", TRUE)
      show_coinertia_origin_point <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_origin_point", TRUE)
      show_coinertia_equal_scaling <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_equal_scaling", TRUE)
      show_coinertia_stats <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_stats", TRUE)
      show_coinertia_permutation <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_permutation", FALSE)
      show_coinertia_x_arrows <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_x_arrows", FALSE)
      show_coinertia_y_arrows <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_y_arrows", FALSE)
      show_coinertia_arrow_labels <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_arrow_labels", TRUE)
      show_coinertia_labels <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_labels", FALSE)
      show_coinertia_publication_legend <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_publication_legend", TRUE)
      show_coinertia_label_reduction <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_label_reduction", TRUE)
      show_coinertia_link_emphasis <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_link_emphasis", TRUE)
      show_coinertia_arrow_emphasis <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_arrow_emphasis", TRUE)
      show_coinertia_arrow_legend <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_arrow_legend", TRUE)
      show_coinertia_compromise_emphasis <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_compromise_emphasis", TRUE)
      show_coinertia_publication_theme <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_publication_theme", TRUE)
      show_coinertia_colorblind_palette <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_colorblind_palette", TRUE)
      show_coinertia_vector_export <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_vector_export", TRUE)
      show_coinertia_full_size <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_coinertia_full_size", TRUE)
      show_coinertia_legend <- resolve_plot_element_flag(coinertia_plot_labels_cfg, "show_legend", TRUE)
      coinertia_label_nudge_x <- resolve_plot_element_numeric(coinertia_plot_labels_cfg, "point_label_nudge_x", 0, -2, 2)
      coinertia_label_nudge_y <- resolve_plot_element_numeric(coinertia_plot_labels_cfg, "point_label_nudge_y", 0, -2, 2)
      coinertia_point_label_nudge_x <- resolve_plot_element_numeric(coinertia_plot_labels_cfg, "coinertia_point_label_nudge_x", 0, -2, 2) + coinertia_label_nudge_x
      coinertia_point_label_nudge_y <- resolve_plot_element_numeric(coinertia_plot_labels_cfg, "coinertia_point_label_nudge_y", 0, -2, 2) + coinertia_label_nudge_y
      coinertia_arrow_label_nudge_x <- resolve_plot_element_numeric(coinertia_plot_labels_cfg, "coinertia_arrow_label_nudge_x", 0, -2, 2) + coinertia_label_nudge_x
      coinertia_arrow_label_nudge_y <- resolve_plot_element_numeric(coinertia_plot_labels_cfg, "coinertia_arrow_label_nudge_y", 0, -2, 2) + coinertia_label_nudge_y

       tryCatch({
         library(ggplot2)
         x_axis_label <- paste0("Axis1 (", variance_pct[1], "%)")
         y_axis_label <- if (length(variance_pct) >= 2) paste0("Axis2 (", variance_pct[2], "%)") else "Axis2 (single-dimension offset view)"
         subtitle_parts <- c(
           paste0("Block X vars: ", length(x_vars_used)),
           paste0("Block Y vars: ", length(y_vars_used)),
           paste0("Rows: ", n_obs)
         )
         if (length(coinertia_notes) > 0) subtitle_parts <- c(subtitle_parts, coinertia_notes[[1]])
        if (!has_second_dim) subtitle_parts <- c(subtitle_parts, "Only one informative shared axis retained")

         palette_publication <- c(
           "Block X" = "#0072B2",
           "Block Y" = "#E69F00",
           "Compromise" = "#000000",
           "Pairing" = "#9CA3AF",
           "Loadings" = "#374151"
         )
         palette_default <- c(
           "Block X" = "#2563eb",
           "Block Y" = "#ea580c",
           "Compromise" = "#0f172a",
           "Pairing" = "#cbd5e1",
           "Loadings" = "#334155"
         )
         palette_active <- if (isTRUE(show_coinertia_colorblind_palette)) palette_publication else palette_default
         block_point_size <- if (isTRUE(show_coinertia_publication_theme)) 2.1 else 1.9
         block_point_alpha <- if (isTRUE(show_coinertia_publication_theme)) 0.68 else 0.72
         compromise_point_size <- if (isTRUE(show_coinertia_compromise_emphasis)) 2.8 else 2.3
         compromise_alpha <- 0.95
         link_linewidth <- if (isTRUE(show_coinertia_link_emphasis)) 0.5 else 0.35
         link_alpha <- if (isTRUE(show_coinertia_link_emphasis)) 0.5 else 0.4
         arrow_linewidth <- if (isTRUE(show_coinertia_arrow_emphasis)) 0.7 else 0.5
         arrow_head_size <- if (isTRUE(show_coinertia_arrow_emphasis)) 0.2 else 0.16
         arrow_label_size <- if (isTRUE(show_coinertia_arrow_emphasis)) 3.1 else 2.8
         arrow_label_factor <- if (isTRUE(show_coinertia_arrow_emphasis)) 1.12 else 1.04
         subtitle_size <- if (isTRUE(show_coinertia_publication_theme)) 8.5 else 9.5
         legend_text_size <- if (isTRUE(show_coinertia_publication_theme)) 8.5 else 9
         legend_title_size <- if (isTRUE(show_coinertia_publication_theme)) 9.5 else 10
         zero_line_color <- if (isTRUE(show_coinertia_publication_theme)) "#cbd5e1" else "#94a3b8"
         zero_line_width <- if (isTRUE(show_coinertia_publication_theme)) 0.35 else 0.4
         grid_major_color <- if (isTRUE(show_coinertia_publication_theme)) "#f1f5f9" else "#e5e7eb"

         p_coinertia <- ggplot()
        if (isTRUE(show_coinertia_zero_lines)) {
          p_coinertia <- p_coinertia +
             geom_hline(yintercept = 0, linetype = "dashed", color = zero_line_color, linewidth = zero_line_width) +
             geom_vline(xintercept = 0, linetype = "dashed", color = zero_line_color, linewidth = zero_line_width)
        }
         if (isTRUE(show_coinertia_origin_point)) {
           p_coinertia <- p_coinertia +
             geom_point(aes(x = 0, y = 0), color = "#64748b", size = 1.5, shape = 3, stroke = 0.7)
         }

         if (isTRUE(show_coinertia_links)) {
           link_arrow <- if (isTRUE(show_coinertia_link_arrows)) arrow(length = grid::unit(0.12, "cm")) else NULL
           if (isTRUE(show_coinertia_publication_legend)) {
             p_coinertia <- p_coinertia +
               geom_segment(
                 data = co_plot_df,
                 aes(x = X1, y = X2, xend = Y1, yend = Y2, color = "Pairing"),
                 linewidth = link_linewidth,
                 alpha = link_alpha,
                 arrow = link_arrow,
                 show.legend = isTRUE(show_coinertia_legend)
               )
           } else {
             p_coinertia <- p_coinertia +
               geom_segment(
                 data = co_plot_df,
                 aes(x = X1, y = X2, xend = Y1, yend = Y2, linetype = "Pairing"),
                 color = palette_active[["Pairing"]],
                 linewidth = link_linewidth,
                 alpha = link_alpha,
                 arrow = link_arrow,
                 show.legend = isTRUE(show_coinertia_legend)
               )
           }
         }

         arrow_df <- NULL
         if (isTRUE(show_coinertia_x_arrows) || isTRUE(show_coinertia_y_arrows)) {
           arrow_parts <- list()
           if (isTRUE(show_coinertia_x_arrows)) {
             arrow_parts <- c(arrow_parts, list(data.frame(
               x = as.numeric(x_weights[, 1]),
               y = if (ncol(x_weights) >= 2) as.numeric(x_weights[, 2]) else rep(0, nrow(x_weights)),
               Label = x_vars_used,
               Block = "Block X",
               stringsAsFactors = FALSE
             )))
           }
           if (isTRUE(show_coinertia_y_arrows)) {
             arrow_parts <- c(arrow_parts, list(data.frame(
               x = as.numeric(y_weights[, 1]),
               y = if (ncol(y_weights) >= 2) as.numeric(y_weights[, 2]) else rep(0, nrow(y_weights)),
               Label = y_vars_used,
               Block = "Block Y",
               stringsAsFactors = FALSE
             )))
           }
           if (length(arrow_parts) > 0) {
             arrow_df <- do.call(rbind, arrow_parts)
             point_span_x <- max(abs(c(co_plot_df$X1, co_plot_df$Y1, co_plot_df$C1)), na.rm = TRUE)
             point_span_y <- max(abs(c(co_plot_df$X2, co_plot_df$Y2, co_plot_df$C2)), na.rm = TRUE)
             arrow_span_x <- max(abs(arrow_df$x), na.rm = TRUE)
             arrow_span_y <- max(abs(arrow_df$y), na.rm = TRUE)
             scale_x <- if (is.finite(point_span_x) && is.finite(arrow_span_x) && arrow_span_x > 0) point_span_x / arrow_span_x else Inf
             scale_y <- if (is.finite(point_span_y) && is.finite(arrow_span_y) && arrow_span_y > 0) point_span_y / arrow_span_y else Inf
             arrow_scale <- min(scale_x, scale_y) * 0.55
             if (!is.finite(arrow_scale) || arrow_scale <= 0) arrow_scale <- 1
             arrow_df$x <- arrow_df$x * arrow_scale
             arrow_df$y <- arrow_df$y * arrow_scale

             if (isTRUE(show_coinertia_publication_legend)) {
               p_coinertia <- p_coinertia +
                 geom_segment(
                   data = arrow_df,
                   aes(x = 0, y = 0, xend = x, yend = y, color = "Loadings"),
                   arrow = arrow(length = grid::unit(arrow_head_size, "cm")),
                   linewidth = arrow_linewidth,
                   alpha = 0.85,
                   show.legend = isTRUE(show_coinertia_legend) && isTRUE(show_coinertia_arrow_legend)
                 )
             } else if (isTRUE(show_coinertia_arrow_legend)) {
               p_coinertia <- p_coinertia +
                 geom_segment(
                   data = arrow_df,
                   aes(x = 0, y = 0, xend = x, yend = y, linetype = "Loadings"),
                   color = palette_active[["Loadings"]],
                   arrow = arrow(length = grid::unit(arrow_head_size, "cm")),
                   linewidth = arrow_linewidth,
                   alpha = 0.85,
                   show.legend = isTRUE(show_coinertia_legend)
                 )
             } else {
               p_coinertia <- p_coinertia +
                 geom_segment(
                   data = arrow_df,
                   aes(x = 0, y = 0, xend = x, yend = y),
                   color = palette_active[["Loadings"]],
                   arrow = arrow(length = grid::unit(arrow_head_size, "cm")),
                   linewidth = arrow_linewidth,
                   alpha = 0.85,
                   show.legend = FALSE
                 )
             }
           }
         }

         xy_parts <- list()
         if (isTRUE(show_coinertia_block_x)) {
           xy_parts <- c(xy_parts, list(data.frame(Dim1 = co_plot_df$X1, Dim2 = co_plot_df$X2, Type = "Block X", stringsAsFactors = FALSE)))
         }
         if (isTRUE(show_coinertia_block_y)) {
           xy_parts <- c(xy_parts, list(data.frame(Dim1 = co_plot_df$Y1, Dim2 = co_plot_df$Y2, Type = "Block Y", stringsAsFactors = FALSE)))
         }
         if (length(xy_parts) > 0) {
           xy_points_df <- do.call(rbind, xy_parts)
           if (isTRUE(show_coinertia_shapes)) {
             p_coinertia <- p_coinertia +
               geom_point(
                 data = xy_points_df,
                 aes(x = Dim1, y = Dim2, color = Type, shape = Type),
                 alpha = block_point_alpha,
                 size = block_point_size,
                 stroke = 0.9,
                 show.legend = isTRUE(show_coinertia_legend)
               )
           } else {
             p_coinertia <- p_coinertia +
               geom_point(
                 data = xy_points_df,
                 aes(x = Dim1, y = Dim2, color = Type),
                 alpha = block_point_alpha,
                 size = block_point_size,
                 shape = 16,
                 show.legend = isTRUE(show_coinertia_legend)
               )
           }
         }

         if (isTRUE(show_coinertia_compromise)) {
            if (isTRUE(show_coinertia_shapes)) {
              p_coinertia <- p_coinertia +
                geom_point(
                  data = co_plot_df,
                  aes(x = C1, y = C2, color = "Compromise", shape = "Compromise"),
                  size = compromise_point_size,
                  alpha = compromise_alpha,
                  show.legend = isTRUE(show_coinertia_legend)
                )
            } else {
              p_coinertia <- p_coinertia +
                geom_point(
                  data = co_plot_df,
                  aes(x = C1, y = C2, color = "Compromise"),
                  size = compromise_point_size,
                  alpha = compromise_alpha,
                  shape = 16,
                  show.legend = isTRUE(show_coinertia_legend)
                )
            }
         }
         if (!is.null(arrow_df) && isTRUE(show_coinertia_arrow_labels)) {
           label_df <- arrow_df
           label_df$label_x <- label_df$x * arrow_label_factor + coinertia_arrow_label_nudge_x
           label_df$label_y <- label_df$y * arrow_label_factor + coinertia_arrow_label_nudge_y
           use_repel <- isTRUE(show_coinertia_publication_theme) && requireNamespace("ggrepel", quietly = TRUE)
           if (isTRUE(show_coinertia_publication_legend)) {
             if (isTRUE(use_repel)) {
               p_coinertia <- p_coinertia +
                 ggrepel::geom_text_repel(
                   data = label_df,
                   aes(x = label_x, y = label_y, label = Label, color = "Loadings"),
                   size = arrow_label_size,
                   alpha = 0.9,
                   fontface = "bold",
                   box.padding = 0.15,
                   point.padding = 0.15,
                   max.overlaps = Inf,
                   show.legend = FALSE
                 )
             } else {
               p_coinertia <- p_coinertia +
                 geom_text(
                   data = label_df,
                   aes(x = label_x, y = label_y, label = Label, color = "Loadings"),
                   size = arrow_label_size,
                   alpha = 0.9,
                   fontface = "bold",
                   show.legend = FALSE,
                   check_overlap = isTRUE(show_coinertia_arrow_emphasis) || isTRUE(show_coinertia_publication_theme)
                 )
             }
           } else {
             if (isTRUE(use_repel)) {
               p_coinertia <- p_coinertia +
                 ggrepel::geom_text_repel(
                   data = label_df,
                   aes(x = label_x, y = label_y, label = Label),
                   color = palette_active[["Loadings"]],
                   size = arrow_label_size,
                   alpha = 0.9,
                   fontface = "bold",
                   box.padding = 0.15,
                   point.padding = 0.15,
                   max.overlaps = Inf,
                   show.legend = FALSE
                 )
             } else {
               p_coinertia <- p_coinertia +
                 geom_text(
                   data = label_df,
                   aes(x = label_x, y = label_y, label = Label),
                   color = palette_active[["Loadings"]],
                   size = arrow_label_size,
                   alpha = 0.9,
                   fontface = "bold",
                   show.legend = FALSE,
                   check_overlap = isTRUE(show_coinertia_arrow_emphasis) || isTRUE(show_coinertia_publication_theme)
                 )
             }
           }
         }
         if (isTRUE(show_coinertia_labels) && isTRUE(show_coinertia_compromise)) {
           if (isTRUE(show_coinertia_label_reduction)) {
             max_labels <- min(12, nrow(co_plot_df))
             label_radius <- sqrt(co_plot_df$C1^2 + co_plot_df$C2^2)
             idx_pick <- order(label_radius, decreasing = TRUE)[seq_len(max_labels)]
             label_df <- co_plot_df[idx_pick, , drop = FALSE]
           } else {
             label_df <- co_plot_df
           }
           label_size <- if (isTRUE(show_coinertia_publication_theme)) 2.3 else 2.6
           use_repel <- isTRUE(show_coinertia_publication_theme) && requireNamespace("ggrepel", quietly = TRUE)
           if (isTRUE(use_repel)) {
             p_coinertia <- p_coinertia +
               ggrepel::geom_text_repel(
                 data = label_df,
                 aes(x = C1 + coinertia_point_label_nudge_x, y = C2 + coinertia_point_label_nudge_y, label = Observation, color = "Compromise"),
                 size = label_size,
                 alpha = 0.8,
                 box.padding = 0.2,
                 point.padding = 0.15,
                 max.overlaps = Inf,
                 show.legend = FALSE
               )
           } else {
             p_coinertia <- p_coinertia +
               geom_text(
                 data = label_df,
                 aes(x = C1 + coinertia_point_label_nudge_x, y = C2 + coinertia_point_label_nudge_y, label = Observation, color = "Compromise"),
                 vjust = -0.8,
                 size = label_size,
                 alpha = 0.8,
                 show.legend = FALSE,
                 check_overlap = isTRUE(show_coinertia_label_reduction)
               )
           }
         }

         rv_value <- NA_real_
         rv_p_value <- NA_real_
         rv_perm_n <- NA_integer_
         tryCatch({
           sxx <- crossprod(x_scaled) / max(1, (n_obs - 1))
           syy <- crossprod(y_scaled) / max(1, (n_obs - 1))
           rv_num <- sum(cross_cov^2)
           rv_den <- sqrt(sum(sxx^2) * sum(syy^2))
           if (is.finite(rv_den) && rv_den > 0) rv_value <- rv_num / rv_den
           if (isTRUE(show_coinertia_permutation)) {
             rv_perm_n <- 199L
             rv_perm_vals <- numeric(rv_perm_n)
             for (i in seq_len(rv_perm_n)) {
               perm_idx <- sample.int(n_obs)
               y_perm <- y_scaled[perm_idx, , drop = FALSE]
               cross_perm <- crossprod(x_scaled, y_perm) / max(1, (n_obs - 1))
               rv_perm_vals[i] <- sum(cross_perm^2) / rv_den
             }
             rv_p_value <- (1 + sum(rv_perm_vals >= rv_value, na.rm = TRUE)) / (1 + rv_perm_n)
           }
         }, error = function(e) {
           rv_value <<- NA_real_
           rv_p_value <<- NA_real_
           rv_perm_n <<- NA_integer_
         })
         result_list$coinertia_rv_coefficient <- if (is.finite(rv_value)) as.numeric(rv_value) else NA_real_
         result_list$coinertia_rv_p_value <- if (is.finite(rv_p_value)) as.numeric(rv_p_value) else NA_real_
         result_list$coinertia_rv_perm_n <- if (is.finite(rv_perm_n)) as.numeric(rv_perm_n) else NA_real_

         if (isTRUE(show_coinertia_stats)) {
           stat_bits <- character(0)
           if (is.finite(result_list$coinertia_total_covariance)) {
             stat_bits <- c(stat_bits, paste0("Total co-inertia: ", round(result_list$coinertia_total_covariance, 4)))
           }
           if (is.finite(rv_value)) {
             stat_bits <- c(stat_bits, paste0("RV = ", round(rv_value, 4)))
           }
           if (is.finite(rv_p_value)) {
             stat_bits <- c(stat_bits, paste0("p = ", format(rv_p_value, digits = 3)))
             if (is.finite(rv_perm_n)) {
               stat_bits <- c(stat_bits, paste0("perm = ", rv_perm_n))
             }
           }
           if (length(stat_bits) > 0) subtitle_parts <- c(subtitle_parts, paste(stat_bits, collapse = " | "))
         }

         has_loadings <- isTRUE(show_coinertia_x_arrows) || isTRUE(show_coinertia_y_arrows)
         pub_legend_labels <- c(
           "Block X" = "Block X (filled blue circles)",
           "Block Y" = "Block Y (open orange circles)",
           "Compromise" = "Compromise (black squares)",
           "Pairing" = "Links between paired observations",
           "Loadings" = "Variable loadings (arrows)"
         )
         std_legend_labels <- c(
           "Block X" = "Block X",
           "Block Y" = "Block Y",
           "Compromise" = "Compromise"
         )

         pub_breaks <- character(0)
         if (isTRUE(show_coinertia_block_x)) pub_breaks <- c(pub_breaks, "Block X")
         if (isTRUE(show_coinertia_block_y)) pub_breaks <- c(pub_breaks, "Block Y")
         if (isTRUE(show_coinertia_compromise)) pub_breaks <- c(pub_breaks, "Compromise")
         if (isTRUE(show_coinertia_links)) pub_breaks <- c(pub_breaks, "Pairing")
         if (isTRUE(has_loadings) && isTRUE(show_coinertia_arrow_legend)) pub_breaks <- c(pub_breaks, "Loadings")

        p_coinertia <- p_coinertia +
          labs(
            title = "Co-Inertia Analysis",
            subtitle = paste(subtitle_parts, collapse = " | "),
            x = x_axis_label,
            y = y_axis_label
          ) +
          theme_minimal(base_size = if (isTRUE(show_coinertia_publication_theme)) 11 else 12)

         export_width <- if (isTRUE(show_coinertia_full_size)) 12 else 10
         export_height <- 8

         if (isTRUE(show_coinertia_publication_legend)) {
           p_coinertia <- p_coinertia +
             scale_color_manual(
               values = palette_active,
               breaks = pub_breaks,
               labels = pub_legend_labels[pub_breaks],
               name = "Legend"
             )
           if (isTRUE(show_coinertia_shapes)) {
             p_coinertia <- p_coinertia +
               scale_shape_manual(
                 values = c("Block X" = 16, "Block Y" = 1, "Compromise" = 15),
                 breaks = c("Block X", "Block Y", "Compromise"),
                 guide = "none"
               )
           }
           if (isTRUE(show_coinertia_legend) && length(pub_breaks) > 0) {
             legend_override <- list(
               size = c("Block X" = block_point_size, "Block Y" = block_point_size, "Compromise" = compromise_point_size, "Pairing" = 0.7, "Loadings" = 0.8),
               alpha = c("Block X" = 0.9, "Block Y" = 0.9, "Compromise" = 0.95, "Pairing" = link_alpha, "Loadings" = 0.85),
               shape = c("Block X" = 16, "Block Y" = 1, "Compromise" = 15, "Pairing" = NA, "Loadings" = NA),
               linetype = c("Block X" = "blank", "Block Y" = "blank", "Compromise" = "blank", "Pairing" = "solid", "Loadings" = "solid")
             )
             p_coinertia <- p_coinertia +
               guides(color = guide_legend(override.aes = list(
                 size = unname(legend_override$size[pub_breaks]),
                 alpha = unname(legend_override$alpha[pub_breaks]),
                 shape = unname(legend_override$shape[pub_breaks]),
                 linetype = unname(legend_override$linetype[pub_breaks])
               )))
           }
         } else {
           dataset_breaks <- character(0)
           if (isTRUE(show_coinertia_block_x)) dataset_breaks <- c(dataset_breaks, "Block X")
           if (isTRUE(show_coinertia_block_y)) dataset_breaks <- c(dataset_breaks, "Block Y")
           if (isTRUE(show_coinertia_compromise)) dataset_breaks <- c(dataset_breaks, "Compromise")
           p_coinertia <- p_coinertia +
             scale_color_manual(
               values = palette_active,
               breaks = dataset_breaks,
               labels = std_legend_labels[dataset_breaks],
               name = "Dataset"
             )
           if (isTRUE(show_coinertia_shapes)) {
             p_coinertia <- p_coinertia +
               scale_shape_manual(
                 values = c("Block X" = 16, "Block Y" = 1, "Compromise" = 15),
                 breaks = dataset_breaks,
                 labels = std_legend_labels[dataset_breaks],
                 name = "Symbol"
               )
           }
           linetype_breaks <- character(0)
           if (isTRUE(show_coinertia_links)) linetype_breaks <- c(linetype_breaks, "Pairing")
           if (isTRUE(has_loadings) && isTRUE(show_coinertia_arrow_legend)) linetype_breaks <- c(linetype_breaks, "Loadings")
           if (length(linetype_breaks) > 0) {
             p_coinertia <- p_coinertia +
               scale_linetype_manual(
                 values = setNames(rep("solid", length(linetype_breaks)), linetype_breaks),
                 breaks = linetype_breaks,
                 name = "Links"
               )
           }
           if (isTRUE(show_coinertia_legend) && length(linetype_breaks) > 0) {
             linetype_colors <- palette_active[linetype_breaks]
             p_coinertia <- p_coinertia +
               guides(linetype = guide_legend(override.aes = list(color = unname(linetype_colors))))
           }
         }
         if (isTRUE(show_coinertia_equal_scaling)) {
           p_coinertia <- p_coinertia + coord_equal()
         }

         if (isTRUE(show_coinertia_publication_legend)) {
           p_coinertia <- p_coinertia +
             theme(
               legend.position = "right",
               legend.box = "vertical",
               legend.title = element_text(size = legend_title_size, face = "bold"),
               legend.text = element_text(size = legend_text_size),
               legend.key.height = grid::unit(0.5, "cm"),
               legend.key.width = grid::unit(0.9, "cm")
             )
         }
         if (isTRUE(show_coinertia_publication_theme)) {
           p_coinertia <- p_coinertia +
             theme(
               panel.grid.major = element_line(color = grid_major_color, linewidth = 0.35),
               panel.grid.minor = element_blank(),
               axis.line = element_line(color = "#1f2937", linewidth = 0.4),
               axis.ticks = element_line(color = "#1f2937", linewidth = 0.35),
               axis.text = element_text(color = "#111827", size = 9.5),
               axis.title = element_text(size = 10.5),
               plot.title = element_text(size = 12, face = "bold", hjust = 0.5),
               plot.subtitle = element_text(size = subtitle_size, color = "#374151"),
               plot.margin = margin(8, 14, 8, 8, unit = "pt")
             )
         }
         if (!isTRUE(show_coinertia_legend)) {
           p_coinertia <- p_coinertia + theme(legend.position = "none")
         }

         custom_ggsave(output_image, plot = p_coinertia, plot_key = "analysis_plot", width = export_width, height = export_height, dpi = 300)
         result_list$plot_path <- output_image
         result_list$plot_generated <- TRUE
         if (isTRUE(show_coinertia_vector_export) && grepl("\\.png$", output_image, ignore.case = TRUE)) {
           vector_path <- sub("\\.png$", ".pdf", output_image, ignore.case = TRUE)
           tryCatch({
             custom_ggsave(vector_path, plot = p_coinertia, plot_key = "analysis_plot", width = export_width, height = export_height, device = "pdf")
             result_list$plot_path_vector <- vector_path
           }, error = function(e) {
             result_list$plot_vector_error <- e$message
           })
         }
       }, error = function(e) {
         result_list$plot_error <- e$message
       })

    } else if (base_analysis_mode == "multivariate_bca") {
       # BCA (Between-Class Analysis): supervised projection maximizing between-class structure.
       if (is.null(grouping_var_name) || !(grouping_var_name %in% names(data_subset))) {
         cat(toJSON(list(error = "BCA requires a valid class variable (select it in the Variable field)."), auto_unbox = TRUE))
         quit(save = "no")
       }

       grouping_col <- droplevels(as.factor(data_subset[[grouping_var_name]]))
       if (nlevels(grouping_col) < 2) {
         cat(toJSON(list(error = "BCA requires at least 2 class levels."), auto_unbox = TRUE))
         quit(save = "no")
       }

       x_scaled <- scale(num_data, center = TRUE, scale = TRUE)
       x_scaled <- as.matrix(x_scaled)
       global_center <- colMeans(x_scaled)

       grp_levels <- levels(grouping_col)
       grp_sizes <- as.numeric(table(grouping_col)[grp_levels])
       grp_weights <- grp_sizes / sum(grp_sizes)

       grp_means <- do.call(rbind, lapply(grp_levels, function(g) {
         colMeans(x_scaled[grouping_col == g, , drop = FALSE])
       }))
       rownames(grp_means) <- grp_levels

       centered_means <- sweep(grp_means, 2, global_center, FUN = "-")
       weighted_means <- centered_means * sqrt(grp_weights)
       between_cov <- t(weighted_means) %*% weighted_means

       eig <- eigen(between_cov)
       eig_vals <- as.numeric(Re(eig$values))
       eig_vals[eig_vals < 0] <- 0
       keep_idx <- which(is.finite(eig_vals) & eig_vals > .Machine$double.eps)
       if (length(keep_idx) == 0) {
         cat(toJSON(list(error = "BCA failed: no positive between-class dimensions found."), auto_unbox = TRUE))
         quit(save = "no")
       }

       eig_vals <- eig_vals[keep_idx]
       axes <- Re(eig$vectors[, keep_idx, drop = FALSE])
       bca_scores <- sweep(x_scaled, 2, global_center, FUN = "-") %*% axes

       axis2_vals <- if (ncol(bca_scores) >= 2) bca_scores[, 2] else rep(0, nrow(bca_scores))
       score_df <- data.frame(
         BCA1 = as.numeric(bca_scores[, 1]),
         BCA2 = as.numeric(axis2_vals),
         Group = grouping_col,
         stringsAsFactors = FALSE
       )
       centroid_df <- stats::aggregate(cbind(BCA1, BCA2) ~ Group, data = score_df, FUN = mean)

       variance_pct <- round((eig_vals / sum(eig_vals)) * 100, 2)
       cum_variance <- cumsum(variance_pct)
       dim_labels <- paste0("BCA", seq_along(eig_vals))

       total_inertia <- suppressWarnings(sum(apply(x_scaled, 2, stats::var, na.rm = TRUE)))
       between_inertia <- sum(eig_vals)
       between_ratio <- if (is.finite(total_inertia) && total_inertia > 0) between_inertia / total_inertia else NA_real_

       result_list$grouping_variable <- grouping_var_name
       result_list$between_inertia_ratio <- as.numeric(between_ratio)
       result_list$eigenvalues <- data.frame(
         PC = dim_labels,
         Eigenvalue = round(eig_vals, 4),
         Variance_Percent = variance_pct,
         Cumulative_Percent = cum_variance
       )
       result_list$bca_group_summary <- data.frame(
         Group = grp_levels,
         N = as.numeric(grp_sizes),
         Proportion = as.numeric(grp_weights)
       )

       # BCA scree plot
       scree_path <- gsub("\\.png$", "_scree.png", output_image)
       tryCatch({
          label_cfg <- resolve_base_label_config(
            "scree_plot",
            default_title = "BCA Eigenvalues (Between-Class Axes)",
            default_x = "BCA Axis",
            default_y = "Percentage of Between-Class Inertia"
          )
          ngr_open_png_with_svg(scree_path, width = 800, height = 600)
          barplot(variance_pct[1:min(10, length(variance_pct))],
                  main = "",
                  xlab = "", ylab = "",
                  col = "steelblue", border = "white", ylim = c(0, max(variance_pct) * 1.1))
          lines(x = 1:min(10, length(variance_pct)), y = variance_pct[1:min(10, length(variance_pct))], type = "b", pch = 19, col = "red")
          render_base_label_config(label_cfg, title_line = 1.2, x_line = 2.8, y_line = 3.0, caption_line = 4.4)
          ngr_close_png_with_svg()
          result_list$scree_plot_path <- scree_path
       }, error = function(e) {
          result_list$scree_plot_error <- e$message
       })

       # BCA projection plot
       bca_plot_labels_cfg <- to_plain_list(resolve_labels_for_plot("analysis_plot"))
       bca_label_nudge_x <- resolve_plot_element_numeric(bca_plot_labels_cfg, "point_label_nudge_x", 0, -2, 2)
       bca_label_nudge_y <- resolve_plot_element_numeric(bca_plot_labels_cfg, "point_label_nudge_y", 0, -2, 2)
       tryCatch({
         library(ggplot2)
         group_cols <- pick_cols(nlevels(as.factor(score_df$Group)))
         x_axis_label <- paste0("BCA1 (", variance_pct[1], "%)")
         y_axis_label <- if (length(variance_pct) >= 2) paste0("BCA2 (", variance_pct[2], "%)") else "BCA2 (0%)"

         show_ellipse <- FALSE
         group_sizes_table <- table(score_df$Group)
         if (length(group_sizes_table) <= 12 && all(group_sizes_table >= 3)) {
           show_ellipse <- TRUE
         }

         p_bca <- ggplot(score_df, aes(x = BCA1, y = BCA2, color = Group, fill = Group)) +
           geom_hline(yintercept = 0, linetype = "dashed", color = "#94a3b8", linewidth = 0.4) +
           geom_vline(xintercept = 0, linetype = "dashed", color = "#94a3b8", linewidth = 0.4) +
           geom_point(alpha = 0.78, size = 2.2) +
           scale_color_manual(values = group_cols) +
           scale_fill_manual(values = group_cols) +
           labs(
             title = paste0("Between-Class Analysis (", grouping_var_name, ")"),
             subtitle = if (is.finite(between_ratio)) paste0("Between-class inertia ratio: ", round(between_ratio, 4)) else NULL,
             x = x_axis_label,
             y = y_axis_label
           ) +
           theme_minimal()

         if (isTRUE(show_ellipse)) {
           p_bca <- p_bca + stat_ellipse(geom = "polygon", alpha = 0.12, linewidth = 0.4)
         }

         p_bca <- p_bca +
           geom_point(data = centroid_df, aes(x = BCA1, y = BCA2, fill = Group), inherit.aes = FALSE, shape = 21, size = 4.0, stroke = 0.45, color = "#0f172a") +
           geom_text(data = centroid_df, aes(x = BCA1 + bca_label_nudge_x, y = BCA2 + bca_label_nudge_y, label = Group), inherit.aes = FALSE, vjust = -1.0, size = 3.1, fontface = "bold", color = "#0f172a")

         custom_ggsave(output_image, plot = p_bca, plot_key = "analysis_plot", width = 10, height = 8, dpi = 300)
         result_list$plot_path <- output_image
         result_list$plot_generated <- TRUE
       }, error = function(e) {
         result_list$plot_error <- e$message
       })

    } else if (base_analysis_mode == "multivariate_kmeans" || base_analysis_mode == "multivariate_clustering") {
       # K-Means
       # response_var holds "k=3" or just "3". Default to 3.
       k_centers <- 3
       num_val <- suppressWarnings(as.numeric(response_var))
       if (!is.na(num_val) && num_val > 1) {
          k_centers <- floor(num_val)
       }
       requested_k <- k_centers
       if (identical(base_analysis_mode, "multivariate_clustering")) {
         result_list$clustering_method <- "kmeans"
       }
       cluster_data <- zscore_matrix_safe(num_data)
       result_list$clustering_scaled <- TRUE
       
       # Optimal k (Elbow & Silhouette Methods)
       max_k <- min(10, nrow(cluster_data) - 1)
       if (!is.finite(max_k) || max_k < 2) {
         cat(toJSON(list(error = "Clustering requires at least 3 complete rows."), auto_unbox = TRUE))
         quit(save = "no")
       }
       k_seq <- seq_len(max_k)
       wss <- rep(NA_real_, max_k)
       avg_sil_width <- rep(NA_real_, max_k) # Index 1 is not used by silhouette
       result_list$max_k_considered <- as.numeric(max_k)
       
       # WSS for k=1
       wss[1] <- sum(kmeans(cluster_data, centers = 1, nstart = 10)$withinss)
       
       # Calculate WSS and Silhouette for k=2..max_k
       best_k <- 2
       max_sil <- -Inf
       
       for (i in 2:max_k) {
         km <- kmeans(cluster_data, centers = i, nstart = 10)
         wss[i] <- sum(km$withinss)
         
         # Silhouette
         tryCatch({
           ss <- silhouette(km$cluster, dist(cluster_data))
           avg_sil <- mean(ss[, 3])
           avg_sil_width[i] <- avg_sil
           
           if (avg_sil > max_sil) {
             max_sil <- avg_sil
             best_k <- i
           }
         }, error = function(e) {
           avg_sil_width[i] <<- 0 # Fallback
         })
       }
       
       # Derive elbow (knee) and combine both methods for final K decision
       elbow_k_raw <- compute_elbow_k(k_seq, wss)
       elbow_k <- if (is.finite(elbow_k_raw) && as.integer(elbow_k_raw) >= 2L) as.integer(elbow_k_raw) else NA_integer_
       k_choice <- choose_k_from_elbow_silhouette(
         elbow_k = elbow_k,
         silhouette_values = avg_sil_width,
         k_values = k_seq,
         method = cluster_optimization_method
       )

       k_centers <- as.integer(k_choice$k)
       if (!is.finite(k_centers) || k_centers < 2) {
         k_centers <- as.integer(best_k)
       }

       result_list$optimal_k <- as.integer(k_centers)
       result_list$cluster_optimization_method <- cluster_optimization_method
       result_list$requested_k <- requested_k
       result_list$elbow_k <- elbow_k
       result_list$k_decision_method <- k_choice$rule
       result_list$k_decision_score <- if (is.finite(k_choice$decision_score)) as.numeric(k_choice$decision_score) else NA_real_
       result_list$silhouette_k <- if (is.finite(k_choice$silhouette_k)) as.integer(k_choice$silhouette_k) else NA_integer_
       result_list$optimization_data <- list(
         k_values = k_seq,
         wss = wss,
         silhouette = avg_sil_width
       )
       
       elbow_path <- gsub("\\.png$", "_elbow.png", output_image)
       tryCatch({
          label_cfg <- resolve_base_label_config(
            "elbow_plot",
            default_title = "Elbow Method",
            default_x = "Number of Clusters K",
            default_y = "Total WSS"
          )
          ngr_open_png_with_svg(elbow_path, width = 600, height = 400)
          # Elbow Plot
          plot(k_seq, wss, type = "b", pch = 19, frame = FALSE, 
               xlab = "", ylab = "",
               main = "", col = palette_main)
          render_base_label_config(label_cfg, title_line = 1.1, x_line = 2.6, y_line = 2.8, caption_line = 4.1)
          ngr_close_png_with_svg()
          result_list$elbow_plot_path <- elbow_path
       }, error = function(e) {
          result_list$elbow_plot_error <<- e$message
       })

       silhouette_trend_path <- gsub("\\.png$", "_silhouette_trend.png", output_image)
       tryCatch({
          label_cfg <- resolve_base_label_config(
            "silhouette_trend_plot",
            default_title = "Silhouette Method",
            default_x = "Number of Clusters K",
            default_y = "Avg Silhouette Width"
          )
          ngr_open_png_with_svg(silhouette_trend_path, width = 600, height = 400)
          # Silhouette Trend Plot
          if (max_k >= 2) {
            plot(2:max_k, avg_sil_width[2:max_k], type = "b", pch = 19, frame = FALSE,
                 xlab = "", ylab = "",
                 main = "", col = palette_accent)
            if (is.finite(max_sil) && max_sil > -Inf) {
              points(best_k, max_sil, col = palette_main, pch = 19, cex = 1.5) # Highlight optimal
            }
          } else {
            plot.new()
            text(0.5, 0.5, "Silhouette trend unavailable (need at least k=2).")
          }
          render_base_label_config(label_cfg, title_line = 1.1, x_line = 2.6, y_line = 2.8, caption_line = 4.1)
          ngr_close_png_with_svg()
          result_list$silhouette_trend_plot_path <- silhouette_trend_path
       }, error = function(e) {
          result_list$silhouette_trend_plot_error <<- e$message
       })
       
       # Run Final K-Means with Optimal K
       set.seed(123)
       km_res <- kmeans(cluster_data, centers = k_centers, nstart = 25)
       
       result_list$k <- k_centers
       result_list$tot_withinss <- km_res$tot.withinss
       result_list$betweenss <- km_res$betweenss
       result_list$withinss <- as.list(km_res$withinss)
       result_list$cluster_centers <- as.data.frame(km_res$centers)
       result_list$cluster_sizes <- as.list(km_res$size)
       
       # Silhouette Analysis
       if (k_centers > 1) {
          tryCatch({
             sil <- silhouette(km_res$cluster, dist(cluster_data))
             
             sil_path <- gsub("\\.png$", "_silhouette.png", output_image)
             label_cfg <- resolve_base_label_config(
               "silhouette_plot",
               default_title = paste("Silhouette Plot (k =", k_centers, ")"),
               default_x = "",
               default_y = ""
             )
             ngr_open_png_with_svg(sil_path, width = 600, height = 400)
             plot(sil, main = "", col = palette_main, border = NA)
             render_base_label_config(label_cfg, title_line = 1.1, x_line = 2.6, y_line = 2.8, caption_line = 4.1)
             ngr_close_png_with_svg()
             
             result_list$silhouette_plot_path <- sil_path
             result_list$avg_silhouette_width <- mean(sil[, 3])
             result_list$silhouette_table <- build_silhouette_table_payload(
               sil,
               observation_ids = rownames(cluster_data),
               cluster_label_map = setNames(paste0("Cluster ", seq_len(k_centers)), as.character(seq_len(k_centers))),
               scope = "full_rows"
             )
          }, error = function(e) {
             result_list$silhouette_error <- e$message
          })
       }
       
       # Visualising Clusters using PCA
       cluster_plot_path <- output_image
       tryCatch({
         pca_vis <- prcomp(cluster_data, center = FALSE, scale. = FALSE)
         pc_data <- data.frame(pca_vis$x[, 1:2])
          pc_data$Cluster <- as.factor(km_res$cluster)
          
          library(ggplot2)
          cluster_cols <- pick_cols(nlevels(pc_data$Cluster))
          p <- ggplot(pc_data, aes(x = PC1, y = PC2, color = Cluster, fill = Cluster)) +
               geom_point(alpha = 0.7, size = 2) +
               stat_ellipse(geom = "polygon", alpha = 0.2) +
               labs(title = paste("K-Means Clustering (k =", k_centers, ")"), 
                    subtitle = "Projected on First 2 Principal Components") +
               scale_color_manual(values = cluster_cols) +
               scale_fill_manual(values = cluster_cols) +
               theme_minimal()
          
          custom_ggsave(cluster_plot_path, plot = p, plot_key = "analysis_plot", width = 10, height = 8, dpi = 300)
          result_list$plot_path <- cluster_plot_path
          result_list$plot_generated <- TRUE
       }, error = function(e) {
          result_list$plot_error <- e$message
       })

    } else if (base_analysis_mode == "multivariate_hclust") {
       # Hierarchical clustering:
       # - Fit clustering using numeric predictors only.
       # - Use categorical predictors as annotations in outputs (biplot/assignments/heatmap labels).
       predictor_names_hc <- colnames(predictor_data)
       numeric_mask_hc <- vapply(predictor_data, is.numeric, logical(1))
       numeric_predictors_hc <- predictor_names_hc[numeric_mask_hc]
       categorical_predictors_hc <- predictor_names_hc[!numeric_mask_hc]

       if (length(numeric_predictors_hc) < 2) {
         cat(toJSON(list(error = "Hierarchical clustering requires at least 2 numeric predictor variables."), auto_unbox = TRUE))
         quit(save = "no")
       }

       cluster_data_hc_raw <- predictor_data[, numeric_predictors_hc, drop = FALSE]
       complete_numeric_rows <- stats::complete.cases(cluster_data_hc_raw)
       if (!all(complete_numeric_rows)) {
         cluster_data_hc_raw <- cluster_data_hc_raw[complete_numeric_rows, , drop = FALSE]
         data_subset_hc <- data_subset[complete_numeric_rows, , drop = FALSE]
       } else {
         data_subset_hc <- data_subset
       }
       if (nrow(cluster_data_hc_raw) < 3) {
         cat(toJSON(list(error = "Hierarchical clustering needs at least 3 complete rows across selected numeric predictors."), auto_unbox = TRUE))
         quit(save = "no")
       }

       cluster_data_hc <- zscore_matrix_safe(cluster_data_hc_raw)
       result_list$hclust_scaled <- TRUE
       result_list$hclust_scale <- "zscore"
       result_list$hclust_feature_count <- as.numeric(ncol(cluster_data_hc))
       result_list$hclust_features_used <- colnames(cluster_data_hc)
       result_list$hclust_numeric_predictors <- numeric_predictors_hc
       if (length(categorical_predictors_hc) > 0) {
         result_list$hclust_categorical_predictors <- categorical_predictors_hc
       }
       result_list$hclust_linkage_method_requested <- hclust_linkage_method
       result_list$hclust_linkage_method_label <- hclust_linkage_method_label(hclust_linkage_method)
       result_list$distance <- "euclidean"
       result_list$method <- hclust_linkage_method

       d <- stats::dist(cluster_data_hc, method = result_list$distance)
       hc <- stats::hclust(d, method = result_list$method)
       n_obs_hc <- nrow(cluster_data_hc)
       max_k_hc <- as.integer(min(10L, n_obs_hc - 1L))
       manual_k_override_hc <- resolve_manual_k_override(
         enabled = manual_cluster_k_enabled,
         requested_k = manual_cluster_k_requested,
         max_allowed_k = max_k_hc
       )
       if (isTRUE(manual_k_override_hc$enabled)) {
         result_list$manual_cluster_k_enabled <- TRUE
         result_list$manual_cluster_k_requested <- as.integer(manual_k_override_hc$requested_k)
         result_list$manual_cluster_k_used <- as.integer(manual_k_override_hc$used_k)
         if (!is.null(manual_k_override_hc$warning) && nzchar(manual_k_override_hc$warning)) {
           result_list$manual_cluster_k_warning <- manual_k_override_hc$warning
         }
       }

       sil_values_hc <- if (isTRUE(manual_k_override_hc$enabled)) rep(NA_real_, max_k_hc) else rep(NA_real_, max_k_hc)
       if (!isTRUE(manual_k_override_hc$enabled) && max_k_hc >= 2) {
         for (k_try in 2:max_k_hc) {
           cl_try <- tryCatch(stats::cutree(hc, k = k_try), error = function(e) NULL)
           if (is.null(cl_try)) next
           sil_avg_try <- tryCatch({
             sil_obj_try <- cluster::silhouette(cl_try, d)
             mean(sil_obj_try[, 3], na.rm = TRUE)
           }, error = function(e) NA_real_)
           if (is.finite(sil_avg_try)) sil_values_hc[k_try] <- sil_avg_try
         }
       }

       valid_k_hc <- which(is.finite(sil_values_hc) & seq_along(sil_values_hc) >= 2)
       optimal_k_hc <- if (isTRUE(manual_k_override_hc$enabled)) {
         as.integer(manual_k_override_hc$used_k)
       } else if (length(valid_k_hc) > 0) {
         valid_k_hc[which.max(sil_values_hc[valid_k_hc])]
       } else {
         max(2L, min(3L, n_obs_hc - 1L))
       }
       optimal_k_hc <- as.integer(max(2L, min(optimal_k_hc, n_obs_hc - 1L)))
       cluster_assign_opt <- as.integer(stats::cutree(hc, k = optimal_k_hc))
       cluster_levels_opt <- sort(unique(cluster_assign_opt))
       cluster_factor_opt <- factor(
         paste0("Cluster ", cluster_assign_opt),
         levels = paste0("Cluster ", cluster_levels_opt)
       )

       cophenetic_corr_hc <- tryCatch({
         as.numeric(stats::cor(as.vector(d), as.vector(stats::cophenetic(hc))))
       }, error = function(e) NA_real_)

       avg_silhouette_hc <- if (optimal_k_hc >= 2 && optimal_k_hc <= length(sil_values_hc) && is.finite(sil_values_hc[optimal_k_hc])) {
         as.numeric(sil_values_hc[optimal_k_hc])
       } else {
         NA_real_
       }

       result_list$cluster_optimization_method <- if (isTRUE(manual_k_override_hc$enabled)) "manual_k" else "silhouette"
       if (!isTRUE(manual_k_override_hc$enabled)) {
         result_list$optimization_data <- list(
           k_values = seq_len(max_k_hc),
           wss = rep(NA_real_, max_k_hc),
           silhouette = sil_values_hc
         )
       }
       result_list$k <- as.integer(optimal_k_hc)
       result_list$optimal_k <- as.integer(optimal_k_hc)
       result_list$silhouette_k <- if (isTRUE(manual_k_override_hc$enabled)) NA_integer_ else as.integer(optimal_k_hc)
       result_list$elbow_k <- NA_integer_
       result_list$avg_silhouette_width <- avg_silhouette_hc
       result_list$hclust_cophenetic_correlation <- cophenetic_corr_hc
       result_list$hclust_preview_k <- as.integer(optimal_k_hc)
       result_list$hclust_visual_scale <- if (isTRUE(manual_k_override_hc$enabled)) {
         "Clustering is fit on standardized numeric variables; manual k is used for the final cut."
       } else {
         "Clustering is fit on standardized numeric variables; k is selected by highest average silhouette."
       }
       cluster_sizes_hc <- table(cluster_factor_opt)
       result_list$cluster_sizes <- as.list(as.numeric(cluster_sizes_hc))
       names(result_list$cluster_sizes) <- names(cluster_sizes_hc)
       result_list$cluster_labels <- as.list(as.integer(cluster_assign_opt))

       assignment_df <- data.frame(
         Observation = seq_len(nrow(cluster_data_hc)),
         Cluster = as.character(cluster_factor_opt),
         stringsAsFactors = FALSE
       )
       if (!is.null(rownames(data_subset_hc)) && length(rownames(data_subset_hc)) == nrow(assignment_df)) {
         assignment_df$RowName <- as.character(rownames(data_subset_hc))
       }
       if (length(categorical_predictors_hc) > 0) {
         for (cat_var in head(categorical_predictors_hc, 3)) {
           cat_vals <- as.character(data_subset_hc[[cat_var]])
           cat_vals[is.na(cat_vals) | trimws(cat_vals) == ""] <- "Missing"
           assignment_df[[cat_var]] <- cat_vals
         }
       }
       max_assignment_rows <- min(nrow(assignment_df), 1000L)
       result_list$cluster_assignments <- assignment_df[seq_len(max_assignment_rows), , drop = FALSE]
       result_list$cluster_assignments_truncated <- nrow(assignment_df) > max_assignment_rows

       # Silhouette profile for chosen k
       if (optimal_k_hc >= 2) {
         tryCatch({
           sil_obj_opt <- cluster::silhouette(cluster_assign_opt, d)
           avg_silhouette_hc <- as.numeric(mean(sil_obj_opt[, 3], na.rm = TRUE))
           result_list$avg_silhouette_width <- avg_silhouette_hc
           sil_path <- gsub("\\.png$", "_silhouette.png", output_image)
           label_cfg <- resolve_base_label_config(
             "silhouette_plot",
             default_title = paste("Hierarchical Silhouette Plot (k =", optimal_k_hc, ")"),
             default_x = "",
             default_y = ""
           )
           ngr_open_png_with_svg(sil_path, width = 650, height = 430)
           plot(sil_obj_opt, main = "", col = palette_main, border = NA)
           render_base_label_config(label_cfg, title_line = 1.1, x_line = 2.6, y_line = 2.8, caption_line = 4.1)
           ngr_close_png_with_svg()
           result_list$silhouette_plot_path <- sil_path
           result_list$silhouette_table <- build_silhouette_table_payload(
             sil_obj_opt,
             observation_ids = rownames(data_subset_hc),
             cluster_label_map = setNames(paste0("Cluster ", seq_along(cluster_levels_opt)), as.character(cluster_levels_opt)),
             scope = "full_rows"
           )
         }, error = function(e) {
           result_list$silhouette_error <- e$message
         })
       }
       if (isTRUE(manual_k_override_hc$enabled)) {
         validation_cluster_data_hc <- zscore_matrix_safe(cluster_data_hc_raw)
         result_list$manual_cluster_validation <- run_manual_cluster_validation(
           cluster_input = validation_cluster_data_hc,
           selected_k = optimal_k_hc,
           output_image = output_image,
           plot_suffix = "_hclust_manual_validation_silhouette_trend.png",
           plot_title_prefix = "Hierarchical Manual K Validation",
           palette_main = palette_main,
           palette_accent = palette_accent
         )
         if (!is.null(result_list$manual_cluster_validation$silhouette_trend_plot_path)) {
           result_list$silhouette_trend_plot_path <- result_list$manual_cluster_validation$silhouette_trend_plot_path
         }
         if (!is.null(result_list$manual_cluster_validation$silhouette_trend_plot_error) && nzchar(result_list$manual_cluster_validation$silhouette_trend_plot_error)) {
           result_list$silhouette_trend_plot_error <- result_list$manual_cluster_validation$silhouette_trend_plot_error
         }
       }
       # Dendrogram (main)
       tryCatch({
         dendro_labels <- resolve_base_label_config(
           "analysis_plot",
           default_title = "Hierarchical Clustering Dendrogram",
           default_x = "",
           default_y = ""
         )
         ngr_open_png_with_svg(output_image, width = 1020, height = 620)
         h_ticks <- pretty(hc$height, n = 6)
         plot(
           hc,
           main = "",
           xlab = "",
           sub = "",
           ylab = paste0("Linkage Height (", hclust_linkage_method_label(result_list$method), " on Euclidean distance)"),
           cex = 0.82,
           hang = -1
         )
         if (length(h_ticks) > 0) {
           graphics::abline(h = h_ticks, col = "#e2e8f0", lty = 3)
         }
         rect.hclust(hc, k = optimal_k_hc, border = "#dc2626")
         render_base_label_config(dendro_labels, title_line = 1.2, x_line = 2.8, y_line = 3.0, caption_line = 4.4)
         mtext(
           paste0(
             if (isTRUE(manual_k_override_hc$enabled)) "Manual k = " else "Optimal k = ",
             optimal_k_hc,
             " | Avg silhouette = ", if (is.finite(avg_silhouette_hc)) sprintf("%.4f", avg_silhouette_hc) else "NA",
             " | Cophenetic corr = ", if (is.finite(cophenetic_corr_hc)) sprintf("%.4f", cophenetic_corr_hc) else "NA"
           ),
           side = 1,
           line = 3.8,
           cex = 0.83,
           col = "#475569"
         )
         ngr_close_png_with_svg()
         result_list$plot_path <- output_image
         result_list$plot_generated <- TRUE
       }, error = function(e) {
         result_list$plot_error <- e$message
       })

       # PCA biplot of individuals + variable vectors, colored by cluster and shaped by first categorical var (if available).
       tryCatch({
         if (ncol(cluster_data_hc) >= 2) {
           biplot_path <- gsub("\\.png$", "_biplot.png", output_image)
           pca_vis_hc <- stats::prcomp(cluster_data_hc, center = FALSE, scale. = FALSE)
           pc_data_hc <- data.frame(
             PC1 = pca_vis_hc$x[, 1],
             PC2 = pca_vis_hc$x[, 2],
             Cluster = cluster_factor_opt,
             stringsAsFactors = FALSE
           )
           cat_shape_var <- NULL
           if (length(categorical_predictors_hc) > 0) {
             cat_shape_var <- categorical_predictors_hc[1]
             cat_vals <- as.character(data_subset_hc[[cat_shape_var]])
             cat_vals[is.na(cat_vals) | trimws(cat_vals) == ""] <- "Missing"
             pc_data_hc$Category <- as.factor(cat_vals)
             result_list$hclust_biplot_category <- cat_shape_var
           }

           loadings_hc <- data.frame(
             Variable = rownames(pca_vis_hc$rotation),
             PC1 = pca_vis_hc$rotation[, 1],
             PC2 = pca_vis_hc$rotation[, 2],
             stringsAsFactors = FALSE
           )
           score_range <- max(abs(c(pc_data_hc$PC1, pc_data_hc$PC2)), na.rm = TRUE)
           loading_range <- max(abs(c(loadings_hc$PC1, loadings_hc$PC2)), na.rm = TRUE)
           arrow_scale <- if (is.finite(score_range) && is.finite(loading_range) && loading_range > 0) {
             score_range * 0.35 / loading_range
           } else {
             1
           }
           loadings_hc$PC1 <- loadings_hc$PC1 * arrow_scale
           loadings_hc$PC2 <- loadings_hc$PC2 * arrow_scale

           cluster_cols_hc <- pick_cols(nlevels(cluster_factor_opt))
           p_biplot <- ggplot2::ggplot(pc_data_hc, ggplot2::aes(x = PC1, y = PC2, color = Cluster))
           if (!is.null(cat_shape_var) && "Category" %in% colnames(pc_data_hc)) {
             shape_levels <- levels(pc_data_hc$Category)
             shape_values <- setNames(rep(c(16, 15, 17, 18, 3, 4, 8, 7), length.out = length(shape_levels)), shape_levels)
             p_biplot <- p_biplot +
               ggplot2::geom_point(ggplot2::aes(shape = Category), size = 2.6, alpha = 0.88)
             p_biplot <- p_biplot + ggplot2::scale_shape_manual(values = shape_values, drop = FALSE)
           } else {
             p_biplot <- p_biplot + ggplot2::geom_point(size = 2.6, alpha = 0.88)
           }
           p_biplot <- p_biplot +
             ggplot2::geom_segment(
               data = loadings_hc,
               ggplot2::aes(x = 0, y = 0, xend = PC1, yend = PC2),
               inherit.aes = FALSE,
               arrow = grid::arrow(length = grid::unit(0.13, "cm")),
               color = "#334155",
               linewidth = 0.55
             ) +
             ggplot2::geom_text(
               data = loadings_hc,
               ggplot2::aes(x = PC1, y = PC2, label = Variable),
               inherit.aes = FALSE,
               size = 3.0,
               color = "#1e293b",
               fontface = "bold",
               vjust = -0.35
             ) +
             ggplot2::scale_color_manual(values = cluster_cols_hc, drop = FALSE) +
             ggplot2::scale_fill_manual(values = cluster_cols_hc, drop = FALSE) +
             ggplot2::labs(
              title = "Hierarchical Clustering PCA Biplot",
              subtitle = if (!is.null(cat_shape_var)) {
                paste0("Color = cluster (k=", optimal_k_hc, ", ", hclust_linkage_method_label(result_list$method), "), shape = ", cat_shape_var)
              } else {
                paste0("Color = cluster (k=", optimal_k_hc, ", ", hclust_linkage_method_label(result_list$method), ")")
              },
              x = "PC1",
              y = "PC2"
            ) +
             ggplot2::theme_minimal(base_size = 11)

           custom_ggsave(biplot_path, plot = p_biplot, plot_key = "analysis_plot", width = 10, height = 8, dpi = 300)
           result_list$biplot_path <- biplot_path
         }
       }, error = function(e) {
         result_list$biplot_error <- e$message
       })
    }
    
    cat(toJSON(result_list, auto_unbox = TRUE, na = "null", nan = "null", inf = "null"))
    quit(save = "no")
  }
