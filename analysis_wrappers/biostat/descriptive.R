# Biostat process wrapper: descriptive.
# This module runs in the shared analysis_wrapper.R process and uses its input, DEM, and result helpers.

  # DESCRIPTIVE STATISTICS MODE (+ inferential correlation workflow reusing matrix engine)
  if (startsWith(base_analysis_mode, "descriptive") || is_inferential_correlation_mode) {
    profile_msg("Loading descriptive pkgs")
    invisible(load_pkgs(c(descriptive_pkgs)))
    profile_msg("Descriptive pkgs loaded")
    
    if (startsWith(base_analysis_mode, "descriptive_exploratory_multi_")) {
      relation_type <- tolower(sub("^descriptive_exploratory_multi_?", "", base_analysis_mode))
      if (!(relation_type %in% c("cat_num", "cat_cat", "num_num"))) {
        cat(toJSON(list(error = paste("Unsupported multi exploratory relation type:", relation_type)), auto_unbox = TRUE))
        quit(save = "no")
      }

      parse_var_list <- function(text) {
        if (is.null(text)) return(character(0))
        txt <- trimws(as.character(text))
        if (length(txt) == 0 || txt[1] == "") return(character(0))
        out <- trimws(unlist(strsplit(txt[1], ",")))
        out <- out[out != ""]
        unique(out)
      }

      requested_numeric <- parse_var_list(group_var)
      requested_categorical <- parse_var_list(response_var)

      missing_numeric <- setdiff(requested_numeric, colnames(data))
      if (length(missing_numeric) > 0) {
        cat(toJSON(list(error = paste("Numeric candidate variables not found:", paste(missing_numeric, collapse = ", "))), auto_unbox = TRUE))
        quit(save = "no")
      }
      missing_categorical <- setdiff(requested_categorical, colnames(data))
      if (length(missing_categorical) > 0) {
        cat(toJSON(list(error = paste("Categorical candidate variables not found:", paste(missing_categorical, collapse = ", "))), auto_unbox = TRUE))
        quit(save = "no")
      }

      auto_numeric <- colnames(data)[sapply(data, is_effectively_numeric)]
      auto_categorical <- setdiff(colnames(data), auto_numeric)

      numeric_candidates <- if (length(requested_numeric) > 0) requested_numeric else auto_numeric
      categorical_candidates <- if (length(requested_categorical) > 0) requested_categorical else auto_categorical

      numeric_candidates <- unique(numeric_candidates[numeric_candidates %in% colnames(data)])
      categorical_candidates <- unique(categorical_candidates[categorical_candidates %in% colnames(data)])

      if (relation_type == "num_num" && length(numeric_candidates) < 2) {
        cat(toJSON(list(error = "Multi-analyse Num × Num requires at least 2 numeric variables."), auto_unbox = TRUE))
        quit(save = "no")
      }
      if (relation_type == "cat_cat" && length(categorical_candidates) < 2) {
        cat(toJSON(list(error = "Multi-analyse Cat × Cat requires at least 2 categorical variables."), auto_unbox = TRUE))
        quit(save = "no")
      }
      if (relation_type == "cat_num") {
        distinct_pairs <- sum(outer(categorical_candidates, numeric_candidates, FUN = "!="))
        if (length(categorical_candidates) < 1 || length(numeric_candidates) < 1 || distinct_pairs <= 0) {
          cat(toJSON(list(error = "Multi-analyse Cat × Num requires at least one categorical variable and one different numeric variable."), auto_unbox = TRUE))
          quit(save = "no")
        }
      }

      build_pair_entry <- function(x_name, y_name, pair_type) {
        x_values <- data[[x_name]]
        y_values <- data[[y_name]]
        if (pair_type == "num_num") {
          relationship <- summarize_numeric_pair(x_values, y_values)
          return(list(
            pair_id = paste0(x_name, "__", y_name),
            pair_type = pair_type,
            x_var = x_name,
            y_var = y_name,
            x_type = "numeric",
            y_type = "numeric",
            summary = list(
              x_summary = summarize_numeric_vector(x_values),
              y_summary = summarize_numeric_vector(y_values),
              relationship = relationship
            )
          ))
        }
        if (pair_type == "cat_cat") {
          relationship <- summarize_contingency_pair(x_values, y_values)
          return(list(
            pair_id = paste0(x_name, "__", y_name),
            pair_type = pair_type,
            x_var = x_name,
            y_var = y_name,
            x_type = "categorical",
            y_type = "categorical",
            summary = list(
              x_summary = summarize_categorical_vector(x_values),
              y_summary = summarize_categorical_vector(y_values),
              relationship = relationship
            )
          ))
        }
        relationship <- summarize_grouped_numeric_pair(x_values, y_values)
        relationship$group_var <- x_name
        relationship$value_var <- y_name
        list(
          pair_id = paste0(x_name, "__", y_name),
          pair_type = pair_type,
          x_var = x_name,
          y_var = y_name,
          x_type = "categorical",
          y_type = "numeric",
          summary = list(
            x_summary = summarize_categorical_vector(x_values),
            y_summary = summarize_numeric_vector(y_values),
            relationship = relationship
          )
        )
      }

      pair_results <- list()

      if (relation_type == "num_num") {
        num_pairs <- utils::combn(numeric_candidates, 2, simplify = FALSE)
        for (pair_item in num_pairs) {
          entry <- build_pair_entry(pair_item[1], pair_item[2], "num_num")
          pair_results[[length(pair_results) + 1]] <- entry
        }
      } else if (relation_type == "cat_cat") {
        cat_pairs <- utils::combn(categorical_candidates, 2, simplify = FALSE)
        for (pair_item in cat_pairs) {
          entry <- build_pair_entry(pair_item[1], pair_item[2], "cat_cat")
          pair_results[[length(pair_results) + 1]] <- entry
        }
      } else {
        for (cat_name in categorical_candidates) {
          for (num_name in numeric_candidates) {
            if (cat_name == num_name) next
            entry <- build_pair_entry(cat_name, num_name, "cat_num")
            pair_results[[length(pair_results) + 1]] <- entry
          }
        }
      }

      message_text <- if (length(pair_results) > 0) {
        paste0("Computed ", length(pair_results), " pair summaries for ", relation_type, ".")
      } else {
        paste0("No valid pairs were generated for ", relation_type, ".")
      }

      result_list <- list(
        mode = "descriptive",
        exploratory_multi = list(
          relation_type = relation_type,
          alpha = as.numeric(alpha_val),
          requested_numeric = requested_numeric,
          requested_categorical = requested_categorical,
          numeric_columns = numeric_candidates,
          categorical_columns = categorical_candidates,
          pair_count = as.numeric(length(pair_results)),
          message = message_text,
          pairs = pair_results
        )
      )

      cat(toJSON(result_list, auto_unbox = TRUE, na = "null", nan = "null", inf = "null"))
      quit(save = "no")
    }

    # Exploratory charts mode
    if (startsWith(base_analysis_mode, "descriptive_exploratory")) {
      chart_type <- sub("^descriptive_exploratory_?", "", base_analysis_mode)
      if (chart_type == "") chart_type <- "histogram"

      x_var <- group_var
      y_var <- response_var

      if (is.null(x_var) || x_var == "" || !(x_var %in% colnames(data))) {
        cat(toJSON(list(error = "Exploratory charts require a valid X variable."), auto_unbox = TRUE))
        quit(save = "no")
      }

      needs_y <- chart_type %in% c("scatter", "line", "area", "grouped_violin", "grouped_box", "stacked_bar", "grouped_bar", "cat_heatmap", "mosaic")
      if (needs_y && (is.null(y_var) || y_var == "" || !(y_var %in% colnames(data)))) {
        cat(toJSON(list(error = "Selected chart type requires a valid Y variable."), auto_unbox = TRUE))
        quit(save = "no")
      }

      x_values <- data[[x_var]]
      y_values <- if (needs_y) data[[y_var]] else NULL

      force_numeric_x <- chart_type %in% c("histogram", "box", "violin", "density", "stem", "frequency_polygon", "scatter")
      force_categorical_x <- chart_type %in% c("bar", "pie", "pareto", "grouped_violin", "grouped_box", "stacked_bar", "grouped_bar", "mosaic", "cat_heatmap")
      force_numeric_y <- chart_type %in% c("scatter", "line", "area", "grouped_violin", "grouped_box")
      force_categorical_y <- chart_type %in% c("stacked_bar", "grouped_bar", "mosaic", "cat_heatmap")

      x_is_numeric <- if (force_numeric_x) TRUE else if (force_categorical_x) FALSE else is_effectively_numeric(x_values)
      y_is_numeric <- if (!needs_y) FALSE else if (force_numeric_y) TRUE else if (force_categorical_y) FALSE else is_effectively_numeric(y_values)

      x_summary <- if (x_is_numeric) summarize_numeric_vector(x_values) else summarize_categorical_vector(x_values)
      y_summary <- if (needs_y) {
        if (y_is_numeric) summarize_numeric_vector(y_values) else summarize_categorical_vector(y_values)
      } else NULL

      relationship_summary <- NULL
      if (needs_y) {
        if (x_is_numeric && y_is_numeric) {
          relationship_summary <- summarize_numeric_pair(x_values, y_values)
        } else if (!x_is_numeric && !y_is_numeric) {
          relationship_summary <- summarize_contingency_pair(x_values, y_values)
        } else {
          if (!x_is_numeric) {
            relationship_summary <- summarize_grouped_numeric_pair(x_values, y_values)
            relationship_summary$group_var <- x_var
            relationship_summary$value_var <- y_var
          } else {
            relationship_summary <- summarize_grouped_numeric_pair(y_values, x_values)
            relationship_summary$group_var <- y_var
            relationship_summary$value_var <- x_var
          }
        }
      }

      plot_ok <- TRUE
      plot_err <- NULL
      tryCatch({
        plot_exploratory_chart(data, chart_type, x_var, y_var, output_image)
      }, error = function(e) {
        plot_ok <<- FALSE
        plot_err <<- e$message
      })

      result_list <- list(
        mode = "descriptive",
        exploratory_chart = list(
          chart_type = chart_type,
          x_var = x_var,
          y_var = if (needs_y) y_var else "",
          x_type = if (x_is_numeric) "numeric" else "categorical",
          y_type = if (needs_y) if (y_is_numeric) "numeric" else "categorical" else "",
          summary = list(
            x_summary = x_summary,
            y_summary = y_summary,
            relationship = relationship_summary
          ),
          plot_generated = plot_ok,
          plot_error = plot_err
        )
      )

      cat(toJSON(result_list, auto_unbox = TRUE, na = "null", nan = "null", inf = "null"))
      quit(save = "no")
    }

    # Check if this is scatter-only mode (quick refresh of scatter plots only)
    is_scatter_only <- (base_analysis_mode == "descriptive_scatter_only" || base_analysis_mode == "inferential_correlation_matrix_scatter_only")
    
    # Initialize univariate results
    univariate_results <- list()
    
    corr_mode <- is_inferential_correlation_mode || (group_var == "" || group_var == "CORRELATION_MATRIX" || grepl(",", group_var))
    
    if (corr_mode) {
      # Correlation matrix: allow all numeric or user-selected vars (group_var comma-separated)
      corr_vars <- NULL
      if (group_var == "" || group_var == "CORRELATION_MATRIX") {
        corr_vars <- colnames(data)[sapply(data, is.numeric)]
      } else {
        corr_vars <- unique(trimws(unlist(strsplit(group_var, ","))))
        corr_vars <- corr_vars[corr_vars != ""]
        missing <- setdiff(corr_vars, colnames(data))
        if (length(missing) > 0) {
          cat(toJSON(list(error = paste("Variables not found:", paste(missing, collapse = ", "))), auto_unbox = TRUE))
          quit(save = "no")
        }
      }
      
      numeric_cols <- corr_vars[sapply(data[, corr_vars, drop = FALSE], is.numeric)]
      if (length(numeric_cols) < 2) {
        cat(toJSON(list(error = "Correlation matrix requires at least 2 numeric variables"), auto_unbox = TRUE))
        quit(save = "no")
      }
      
      numeric_data <- data[, numeric_cols, drop = FALSE]
      n_vars <- ncol(numeric_data)
      var_names <- colnames(numeric_data)
      
      # Shapiro-first decision rule for correlation method selection
      shapiro_results <- list()
      all_normal <- TRUE
      for (var_name in var_names) {
        vals <- numeric_data[[var_name]]
        vals <- vals[!is.na(vals)]
        n_obs <- length(vals)
        tested_n <- n_obs
        p_val <- NA
        stat_val <- NA
        is_normal_var <- FALSE
        msg <- ""

        if (n_obs < 3) {
          msg <- sprintf("%s: Shapiro-Wilk requires n >= 3 (n=%d). Marked as non-normal.", var_name, n_obs)
        } else {
          test_vals <- vals
          if (n_obs > 5000) {
            tested_n <- 5000
            set.seed(123)
            test_vals <- sample(vals, 5000)
          }
          sh_res <- tryCatch(shapiro.test(test_vals), error = function(e) NULL)
          if (is.null(sh_res)) {
            msg <- sprintf("%s: Shapiro-Wilk failed. Marked as non-normal.", var_name)
          } else {
            p_val <- as.numeric(sh_res$p.value)
            stat_val <- as.numeric(sh_res$statistic)
            is_normal_var <- !is.na(p_val) && (p_val >= alpha_val)
            msg <- if (is_normal_var) {
              sprintf("%s: Shapiro p = %s (>= %.3f).", var_name, fmt_p_value(p_val), alpha_val)
            } else {
              sprintf("%s: Shapiro p = %s (< %.3f).", var_name, fmt_p_value(p_val), alpha_val)
            }
          }
        }

        shapiro_results[[var_name]] <- list(
          n = n_obs,
          tested_n = tested_n,
          p_value = p_val,
          formatted_p = fmt_p_value(p_val),
          statistic = stat_val,
          is_normal = is_normal_var,
          message = msg
        )
        if (!is_normal_var) all_normal <- FALSE
      }

      selected_method <- if (all_normal) "pearson" else "spearman"
      available_methods <- if (correlation_force_both) c("pearson", "spearman") else c(selected_method)
      method_decision_message <- if (correlation_force_both) {
        sprintf("Bypass enabled: both Pearson and Spearman are returned. Shapiro suggested %s.", selected_method)
      } else if (all_normal) {
        "All selected variables passed Shapiro normality checks; Pearson selected."
      } else {
        "At least one selected variable failed Shapiro normality checks; Spearman selected."
      }

      # Calculate full matrices once, then expose only requested methods
      log_entry("cor(numeric_data, method = 'pearson')")
      cor_pearson_full <- cor(numeric_data, use = "pairwise.complete.obs", method = "pearson")
      cor_spearman_full <- cor(numeric_data, use = "pairwise.complete.obs", method = "spearman")
      cor_pearson <- if ("pearson" %in% available_methods) cor_pearson_full else NULL
      cor_spearman <- if ("spearman" %in% available_methods) cor_spearman_full else NULL
      
      # Perform univariate analysis for each numeric variable
      for (var_name in var_names) {
        univariate_results[[var_name]] <- analyze_variable(numeric_data[[var_name]], var_name)
      }

      
      
      # Generate correlation heatmaps and linearity plots using ggplot2
      heatmap_image <- NULL
      spearman_heatmap_image <- NULL
      pearson_heatmap_features <- NULL
      spearman_heatmap_features <- NULL
      linearity_plot_image <- NULL
      spearman_linearity_plot_image <- NULL
      
      plot_generated <- FALSE
      plot_error <- NULL
      tryCatch({
        if (!requireNamespace("ggplot2", quietly = TRUE) || !requireNamespace("reshape2", quietly = TRUE)) {
          stop("ggplot2 and reshape2 packages required for correlation heatmap")
        }
        library(ggplot2)
        library(reshape2)
        
        # Generate heatmaps only when not in scatter-only mode
        if (!is_scatter_only) {
          if (!is.null(cor_pearson)) {
            cor_melted <- melt(cor_pearson)
            colnames(cor_melted) <- c("Var1", "Var2", "value")
            pearson_heatmap_features <- build_heatmap_publication_features(
              cor_pearson,
              row_labels = rownames(cor_pearson),
              col_labels = colnames(cor_pearson),
              metric_name = "Pearson r",
              context = "correlation_pearson",
              top_n = 12L,
              rank_mode = "abs_desc",
              exclude_diagonal = TRUE
            )

            pearson_palette <- get_palette(get_plot_color("heatmap_pearson", default_color_scheme))
            pearson_scale <- resolve_heatmap_scale_colors(pearson_palette, centered = TRUE)
            pearson_heatmap_labels_cfg <- to_plain_list(resolve_labels_for_plot("heatmap_plot"))
            pearson_show_values <- resolve_plot_element_flag(pearson_heatmap_labels_cfg, "show_heatmap_values", n_vars <= 12)
            pearson_show_legend <- resolve_plot_element_flag(pearson_heatmap_labels_cfg, "show_legend", TRUE)
            pearson_show_row_labels <- resolve_plot_element_flag(pearson_heatmap_labels_cfg, "show_heatmap_row_labels", TRUE)
            pearson_show_column_labels <- resolve_plot_element_flag(pearson_heatmap_labels_cfg, "show_heatmap_column_labels", TRUE)
            pearson_show_cell_borders <- resolve_plot_element_flag(pearson_heatmap_labels_cfg, "show_heatmap_cell_borders", TRUE)
            cor_melted$label_color <- ifelse(abs(cor_melted$value) >= 0.55, "#f8fafc", "#0f172a")

            p_pearson <- ggplot(cor_melted, aes(x = Var1, y = Var2, fill = value)) +
              geom_tile(color = if (isTRUE(pearson_show_cell_borders)) "#ffffff" else NA) +
              scale_fill_gradient2(low = pearson_scale$low, high = pearson_scale$high, mid = pearson_scale$mid,
                                   midpoint = 0, limit = c(-1, 1), space = "Lab",
                                   name = "Pearson\nCorrelation") +
              theme_minimal() +
              theme(
                axis.text.x = if (isTRUE(pearson_show_column_labels)) element_text(angle = 45, vjust = 1, hjust = 1, size = 10) else element_blank(),
                axis.text.y = if (isTRUE(pearson_show_row_labels)) element_text(size = 10) else element_blank(),
                axis.ticks.x = if (isTRUE(pearson_show_column_labels)) element_line() else element_blank(),
                axis.ticks.y = if (isTRUE(pearson_show_row_labels)) element_line() else element_blank(),
                axis.title = element_blank(),
                panel.grid.major = element_blank(),
                panel.grid.minor = element_blank(),
                plot.title = element_text(face = "bold", size = 14, hjust = 0.5)
              ) +
              labs(title = "Pearson Correlation Matrix") +
              coord_fixed()
            if (isTRUE(pearson_show_values)) {
              p_pearson <- p_pearson +
                geom_text(
                  aes(label = sprintf("%.2f", value), color = label_color),
                  size = 3.1,
                  show.legend = FALSE
                ) +
                scale_color_identity()
            }
            if (!isTRUE(pearson_show_legend)) {
              p_pearson <- p_pearson + theme(legend.position = "none")
            }

            custom_ggsave(output_image, plot = p_pearson, plot_key = "heatmap_plot", width = 10, height = 10, dpi = 300, device = "png")
            heatmap_image <- output_image
          }

          if (!is.null(cor_spearman)) {
            spear_melted <- melt(cor_spearman)
            colnames(spear_melted) <- c("Var1", "Var2", "value")
            spearman_heatmap_features <- build_heatmap_publication_features(
              cor_spearman,
              row_labels = rownames(cor_spearman),
              col_labels = colnames(cor_spearman),
              metric_name = "Spearman rho",
              context = "correlation_spearman",
              top_n = 12L,
              rank_mode = "abs_desc",
              exclude_diagonal = TRUE
            )

            spearman_target <- if (!is.null(cor_pearson)) sub("\\.png$", "_spearman.png", output_image) else output_image
            spearman_palette <- get_palette(get_plot_color("heatmap_spearman", default_color_scheme))
            spearman_scale <- resolve_heatmap_scale_colors(spearman_palette, centered = TRUE)
            spearman_heatmap_labels_cfg <- to_plain_list(resolve_labels_for_plot("spearman_heatmap_plot"))
            spearman_show_values <- resolve_plot_element_flag(spearman_heatmap_labels_cfg, "show_heatmap_values", n_vars <= 12)
            spearman_show_legend <- resolve_plot_element_flag(spearman_heatmap_labels_cfg, "show_legend", TRUE)
            spearman_show_row_labels <- resolve_plot_element_flag(spearman_heatmap_labels_cfg, "show_heatmap_row_labels", TRUE)
            spearman_show_column_labels <- resolve_plot_element_flag(spearman_heatmap_labels_cfg, "show_heatmap_column_labels", TRUE)
            spearman_show_cell_borders <- resolve_plot_element_flag(spearman_heatmap_labels_cfg, "show_heatmap_cell_borders", TRUE)
            spear_melted$label_color <- ifelse(abs(spear_melted$value) >= 0.55, "#f8fafc", "#0f172a")

            p_spearman <- ggplot(spear_melted, aes(x = Var1, y = Var2, fill = value)) +
              geom_tile(color = if (isTRUE(spearman_show_cell_borders)) "#ffffff" else NA) +
              scale_fill_gradient2(low = spearman_scale$low, high = spearman_scale$high, mid = spearman_scale$mid,
                                   midpoint = 0, limit = c(-1, 1), space = "Lab",
                                   name = "Spearman\nCorrelation") +
              theme_minimal() +
              theme(
                axis.text.x = if (isTRUE(spearman_show_column_labels)) element_text(angle = 45, vjust = 1, hjust = 1, size = 10) else element_blank(),
                axis.text.y = if (isTRUE(spearman_show_row_labels)) element_text(size = 10) else element_blank(),
                axis.ticks.x = if (isTRUE(spearman_show_column_labels)) element_line() else element_blank(),
                axis.ticks.y = if (isTRUE(spearman_show_row_labels)) element_line() else element_blank(),
                axis.title = element_blank(),
                panel.grid.major = element_blank(),
                panel.grid.minor = element_blank(),
                plot.title = element_text(face = "bold", size = 14, hjust = 0.5)
              ) +
              labs(title = "Spearman Correlation Matrix (Rank-based)") +
              coord_fixed()
            if (isTRUE(spearman_show_values)) {
              p_spearman <- p_spearman +
                geom_text(
                  aes(label = sprintf("%.2f", value), color = label_color),
                  size = 3.1,
                  show.legend = FALSE
                ) +
                scale_color_identity()
            }
            if (!isTRUE(spearman_show_legend)) {
              p_spearman <- p_spearman + theme(legend.position = "none")
            }

            custom_ggsave(spearman_target, plot = p_spearman, plot_key = "spearman_heatmap_plot", width = 10, height = 10, dpi = 300, device = "png")
            spearman_heatmap_image <- spearman_target
            if (is.null(cor_pearson)) {
              heatmap_image <- spearman_target
            }
          }
        }
        
        
        # 3. Simple Scatter Plot for Linearity Check
        # Use user-selected variables if provided, otherwise first two
        linearity_plot_image <- NULL
        spearman_linearity_plot_image <- NULL
        correlation_ci_level <- resolve_conf_level_from_alpha(alpha_val)
        
        if (n_vars >= 2) {
          # Use custom variables if provided and valid, otherwise use first two
          var1 <- var_names[1]
          var2 <- var_names[2]
          
          if (!is.null(scatter_var_x) && scatter_var_x %in% var_names) {
            var1 <- scatter_var_x
          }
          if (!is.null(scatter_var_y) && scatter_var_y %in% var_names) {
            var2 <- scatter_var_y
          }
          
          if (!is.null(cor_pearson)) {
            linearity_file <- sub("\\.png$", "_linearity.png", output_image)
            pearson_scatter_palette <- get_palette(get_plot_color("scatter_pearson", default_color_scheme))
            pearson_subtitle <- if (!is.na(cor_pearson[var1, var2])) sprintf("Correlation: %.3f", cor_pearson[var1, var2]) else "Correlation: NA"
            pearson_linearity_labels_cfg <- to_plain_list(resolve_labels_for_plot("linearity_plot"))
            pearson_show_points <- resolve_plot_element_flag(pearson_linearity_labels_cfg, "show_points", TRUE)
            pearson_show_trend_line <- resolve_plot_element_flag(pearson_linearity_labels_cfg, "show_trend_line", TRUE)
            pearson_show_ci_band <- resolve_plot_element_flag(pearson_linearity_labels_cfg, "show_ci_band", TRUE)
            pearson_show_grid <- resolve_plot_element_flag(pearson_linearity_labels_cfg, "show_grid", TRUE)
            pearson_show_paper_grid <- resolve_plot_element_flag(pearson_linearity_labels_cfg, "show_paper_grid", FALSE)
            pearson_show_dashed_grid <- resolve_plot_element_flag(pearson_linearity_labels_cfg, "show_dashed_grid", FALSE)
            pearson_show_dotted_grid <- resolve_plot_element_flag(pearson_linearity_labels_cfg, "show_dotted_grid", FALSE)
            pearson_show_x_grid_only <- resolve_plot_element_flag(pearson_linearity_labels_cfg, "show_x_grid_only", FALSE)
            pearson_show_y_grid_only <- resolve_plot_element_flag(pearson_linearity_labels_cfg, "show_y_grid_only", FALSE)
            pearson_grid_linetype <- if (isTRUE(pearson_show_dotted_grid)) {
              "dotted"
            } else if (isTRUE(pearson_show_dashed_grid)) {
              "dashed"
            } else {
              "solid"
            }
            pearson_grid_color <- get_custom_plot_color("exploratory_grid_color", "#dbe4ef")

            p_linearity <- ggplot(numeric_data, aes(x = .data[[var1]], y = .data[[var2]])) +
              labs(
                title = sprintf("Linearity Check: %s vs %s (Pearson)", var1, var2),
                subtitle = pearson_subtitle,
                x = var1,
                y = var2
              ) +
              theme_minimal() +
              theme(
                plot.title = element_text(face = "bold", size = 14, hjust = 0.5),
                plot.subtitle = element_text(size = 11, hjust = 0.5, color = "gray40"),
                axis.title = element_text(size = 11, face = "bold")
              )

            if (isTRUE(pearson_show_points)) {
              p_linearity <- p_linearity +
                geom_point(alpha = 0.6, size = 2.5, color = pearson_scatter_palette$main)
            }

            if (isTRUE(pearson_show_trend_line)) {
              p_linearity <- p_linearity +
                geom_smooth(
                  method = "lm",
                  formula = y ~ x,
                  se = isTRUE(pearson_show_ci_band),
                  level = correlation_ci_level,
                  color = pearson_scatter_palette$accent,
                  fill = pearson_scatter_palette$accent,
                  alpha = 0.2,
                  linewidth = 1.2
                )
            }

            if (!isTRUE(pearson_show_grid)) {
              p_linearity <- p_linearity + theme(
                panel.grid.major = element_blank(),
                panel.grid.minor = element_blank()
              )
            } else {
              pearson_major_line <- element_line(
                color = pearson_grid_color,
                linewidth = if (isTRUE(pearson_show_paper_grid)) 0.45 else 0.30,
                linetype = pearson_grid_linetype
              )
              pearson_minor_line <- element_line(
                color = pearson_grid_color,
                linewidth = if (isTRUE(pearson_show_paper_grid)) 0.22 else 0.16,
                linetype = pearson_grid_linetype
              )
              p_linearity <- p_linearity + theme(
                panel.grid.major.x = if (isTRUE(pearson_show_y_grid_only)) element_blank() else pearson_major_line,
                panel.grid.major.y = if (isTRUE(pearson_show_x_grid_only)) element_blank() else pearson_major_line,
                panel.grid.minor.x = if (isTRUE(pearson_show_y_grid_only)) element_blank() else pearson_minor_line,
                panel.grid.minor.y = if (isTRUE(pearson_show_x_grid_only)) element_blank() else pearson_minor_line
              )
            }

            custom_ggsave(linearity_file, plot = p_linearity, plot_key = "linearity_plot", width = 8, height = 6, dpi = 200, device = "png")
            linearity_plot_image <- linearity_file
          }

          if (!is.null(cor_spearman)) {
            spearman_linearity_file <- sub("\\.png$", "_spearman_linearity.png", output_image)
            rank_data <- as.data.frame(lapply(numeric_data[c(var1, var2)], rank, na.last = "keep"))
            colnames(rank_data) <- c(paste0(var1, "_rank"), paste0(var2, "_rank"))

            spearman_scatter_palette <- get_palette(get_plot_color("scatter_spearman", default_color_scheme))
            spearman_subtitle <- if (!is.na(cor_spearman[var1, var2])) sprintf("Spearman Correlation: %.3f", cor_spearman[var1, var2]) else "Spearman Correlation: NA"
            spearman_linearity_labels_cfg <- to_plain_list(resolve_labels_for_plot("spearman_linearity_plot"))
            spearman_show_points <- resolve_plot_element_flag(spearman_linearity_labels_cfg, "show_points", TRUE)
            spearman_show_trend_line <- resolve_plot_element_flag(spearman_linearity_labels_cfg, "show_trend_line", TRUE)
            spearman_show_ci_band <- resolve_plot_element_flag(spearman_linearity_labels_cfg, "show_ci_band", TRUE)
            spearman_show_grid <- resolve_plot_element_flag(spearman_linearity_labels_cfg, "show_grid", TRUE)
            spearman_show_paper_grid <- resolve_plot_element_flag(spearman_linearity_labels_cfg, "show_paper_grid", FALSE)
            spearman_show_dashed_grid <- resolve_plot_element_flag(spearman_linearity_labels_cfg, "show_dashed_grid", FALSE)
            spearman_show_dotted_grid <- resolve_plot_element_flag(spearman_linearity_labels_cfg, "show_dotted_grid", FALSE)
            spearman_show_x_grid_only <- resolve_plot_element_flag(spearman_linearity_labels_cfg, "show_x_grid_only", FALSE)
            spearman_show_y_grid_only <- resolve_plot_element_flag(spearman_linearity_labels_cfg, "show_y_grid_only", FALSE)
            spearman_grid_linetype <- if (isTRUE(spearman_show_dotted_grid)) {
              "dotted"
            } else if (isTRUE(spearman_show_dashed_grid)) {
              "dashed"
            } else {
              "solid"
            }
            spearman_grid_color <- get_custom_plot_color("exploratory_grid_color", "#dbe4ef")

            rank_x <- paste0(var1, "_rank")
            rank_y <- paste0(var2, "_rank")
            p_spearman_linearity <- ggplot(rank_data, aes(x = .data[[rank_x]], y = .data[[rank_y]])) +
              labs(
                title = sprintf("Linearity Check: %s vs %s (Spearman - Ranks)", var1, var2),
                subtitle = spearman_subtitle,
                x = paste0(var1, " (rank)"),
                y = paste0(var2, " (rank)")
              ) +
              theme_minimal() +
              theme(
                plot.title = element_text(face = "bold", size = 14, hjust = 0.5),
                plot.subtitle = element_text(size = 11, hjust = 0.5, color = "gray40"),
                axis.title = element_text(size = 11, face = "bold")
              )

            if (isTRUE(spearman_show_points)) {
              p_spearman_linearity <- p_spearman_linearity +
                geom_point(alpha = 0.6, size = 2.5, color = spearman_scatter_palette$main)
            }

            if (isTRUE(spearman_show_trend_line)) {
              p_spearman_linearity <- p_spearman_linearity +
                geom_smooth(
                  method = "lm",
                  formula = y ~ x,
                  se = isTRUE(spearman_show_ci_band),
                  level = correlation_ci_level,
                  color = spearman_scatter_palette$accent,
                  fill = spearman_scatter_palette$accent,
                  alpha = 0.2,
                  linewidth = 1.2
                )
            }

            if (!isTRUE(spearman_show_grid)) {
              p_spearman_linearity <- p_spearman_linearity + theme(
                panel.grid.major = element_blank(),
                panel.grid.minor = element_blank()
              )
            } else {
              spearman_major_line <- element_line(
                color = spearman_grid_color,
                linewidth = if (isTRUE(spearman_show_paper_grid)) 0.45 else 0.30,
                linetype = spearman_grid_linetype
              )
              spearman_minor_line <- element_line(
                color = spearman_grid_color,
                linewidth = if (isTRUE(spearman_show_paper_grid)) 0.22 else 0.16,
                linetype = spearman_grid_linetype
              )
              p_spearman_linearity <- p_spearman_linearity + theme(
                panel.grid.major.x = if (isTRUE(spearman_show_y_grid_only)) element_blank() else spearman_major_line,
                panel.grid.major.y = if (isTRUE(spearman_show_x_grid_only)) element_blank() else spearman_major_line,
                panel.grid.minor.x = if (isTRUE(spearman_show_y_grid_only)) element_blank() else spearman_minor_line,
                panel.grid.minor.y = if (isTRUE(spearman_show_x_grid_only)) element_blank() else spearman_minor_line
              )
            }

            custom_ggsave(spearman_linearity_file, plot = p_spearman_linearity, plot_key = "spearman_linearity_plot", width = 8, height = 6, dpi = 200, device = "png")
            spearman_linearity_plot_image <- spearman_linearity_file
          }
        }
        
        plot_generated <- TRUE
      }, error = function(e) {
        plot_generated <- FALSE
        plot_error <- e$message
      })
      
      # Build result
      result_mode <- "descriptive"
      result_list <- list(
        mode = result_mode,
        workflow = if (is_inferential_correlation_mode) "correlation_matrix" else NULL,
        correlation_matrix = list(
          type = "correlation_matrix",
          variables = var_names,
          n_variables = n_vars,
          pearson = if (!is.null(cor_pearson)) unclass(cor_pearson) else NULL,
          spearman = if (!is.null(cor_spearman)) unclass(cor_spearman) else NULL,
          selected_method = selected_method,
          available_methods = available_methods,
          use_both_override = correlation_force_both,
          method_decision_message = method_decision_message,
          shapiro = shapiro_results,
          all_normal = all_normal,
          descriptive_stats = univariate_results,
          plot_generated = plot_generated,
          plot_error = plot_error,
          heatmap_image = heatmap_image,
          pearson_heatmap_features = pearson_heatmap_features,
          spearman_heatmap_image = spearman_heatmap_image,
          spearman_heatmap_features = spearman_heatmap_features,
          linearity_plot_image = linearity_plot_image,
          spearman_linearity_plot_image = spearman_linearity_plot_image
        ),
        univariate_analysis = univariate_results
      )
      
      cat(toJSON(result_list, auto_unbox = TRUE, na = "null", nan = "null", inf = "null"))
      quit(save = "no")
    }
    
    # BIVARIATE ANALYSIS MODE (existing code)
    # Read data without forcing types - let R detect them naturally
    # Detect variable types based on original data
    group_is_numeric <- is.numeric(data[[group_var]])
    response_is_numeric <- is.numeric(data[[response_var]])
    
    # Process Group Variable
    univariate_results[[group_var]] <- analyze_variable(data[[group_var]], group_var)
    
    # Process Response Variable
    univariate_results[[response_var]] <- analyze_variable(data[[response_var]], response_var)

    
    # Initialize result components
    summary_stats <- NULL
    overall_summary <- NULL
    bivariate <- NULL
    
    if (group_is_numeric && response_is_numeric) {
      # QUANTITATIVE vs QUANTITATIVE
      # ... (Logic remains similar, just removing redundant setup if any)
      
      # Calculate descriptive association metrics (no inferential test in descriptive mode)
      log_entry(paste0('cor(data[["', group_var, '"]], data[["', response_var, '"]])'))
      pearson <- tryCatch(cor(data[[group_var]], data[[response_var]], method = "pearson"), error = function(e) NA)
      spearman <- tryCatch(cor(data[[group_var]], data[[response_var]], method = "spearman"), error = function(e) NA)
      cov_val <- tryCatch(cov(data[[group_var]], data[[response_var]]), error = function(e) NA)
      
      bivariate <- list(
        type = "quantitative_quantitative",
        correlation = list(
          pearson = as.numeric(pearson),
          spearman = as.numeric(spearman),
          covariance = as.numeric(cov_val)
        )
      )
      
      # Generate Scatter Plot
      tryCatch({
        ngr_open_png_with_svg(output_image, width = 800, height = 600)
        plot(data[[group_var]], data[[response_var]], 
             xlab = group_var, ylab = response_var,
             main = paste("Scatter Plot:", group_var, "vs", response_var),
             pch = 19, col = rgb(0, 0, 1, 0.5))
        abline(lm(data[[response_var]] ~ data[[group_var]]), col = "red", lwd = 2)
        ngr_close_png_with_svg()
        bivariate$plot_generated <- TRUE
      }, error = function(e) {
        bivariate$plot_generated <- FALSE
      })
      
    } else if (!group_is_numeric && !response_is_numeric) {
       # QUALITATIVE vs QUALITATIVE
       # Ensure both are factors
       data[[group_var]] <- as.factor(data[[group_var]])
       data[[response_var]] <- as.factor(data[[response_var]])
       
       # Create contingency table
       log_entry(paste0('table(data[["', group_var, '"]], data[["', response_var, '"]])'))
       cont_table <- table(data[[group_var]], data[[response_var]])
       
       bivariate <- list(
         type = "qualitative_qualitative",
         contingency_table = list(
           table = unclass(as.matrix(cont_table)),  # Convert to plain matrix
           row_names = as.character(rownames(cont_table)),
           col_names = as.character(colnames(cont_table))
         )
       )
       
       # Generate mosaic plot
       tryCatch({
         ngr_open_png_with_svg(output_image, width = 800, height = 600)
         mosaicplot(cont_table, 
                    main = "Contingency Table",
                    xlab = group_var, ylab = response_var,
                    col = pick_cols(length(cont_table)))
         ngr_close_png_with_svg()
         bivariate$plot_generated <- TRUE
       }, error = function(e) {
         bivariate$plot_generated <- FALSE
       })
       
    } else {
      # MIXED (One numeric, one qualitative)
      # Identify which is which
      cat_var <- if (group_is_numeric) response_var else group_var
      quant_var <- if (group_is_numeric) group_var else response_var
      
      data[[cat_var]] <- as.factor(data[[cat_var]])
      quant_values_all <- suppressWarnings(as.numeric(data[[quant_var]]))
      cat_values_all <- as.character(data[[cat_var]])
      valid_mask <- !is.na(cat_values_all) & cat_values_all != "" & is.finite(quant_values_all)
      total_valid_n <- sum(valid_mask)
      total_n <- length(cat_values_all)
      missing_n <- total_n - total_valid_n
      
      # Calculate Summary Stats by Group
      log_entry(paste0('aggregate(data[["', quant_var, '"]] ~ data[["', cat_var, '"]], FUN = summary)'))
      summary_stats <- list()
      levels_list <- levels(data[[cat_var]])
      overall_summary <- NULL
      if (total_valid_n > 0) {
        overall_vals <- quant_values_all[valid_mask]
        overall_q <- stats::quantile(overall_vals, probs = c(0.25, 0.5, 0.75), na.rm = TRUE, names = FALSE, type = 7)
        overall_summary <- list(
          n = as.numeric(total_valid_n),
          total_n = as.numeric(total_n),
          missing_n = as.numeric(missing_n),
          mean = as.numeric(mean(overall_vals, na.rm = TRUE)),
          median = as.numeric(overall_q[2]),
          sd = as.numeric(stats::sd(overall_vals, na.rm = TRUE)),
          variance = as.numeric(stats::var(overall_vals, na.rm = TRUE)),
          q1 = as.numeric(overall_q[1]),
          q3 = as.numeric(overall_q[3]),
          iqr = as.numeric(stats::IQR(overall_vals, na.rm = TRUE, type = 7)),
          min = as.numeric(min(overall_vals, na.rm = TRUE)),
          max = as.numeric(max(overall_vals, na.rm = TRUE))
        )
      }
      
      for (lvl in levels_list) {
        subset_vals <- quant_values_all[(cat_values_all == lvl) & valid_mask]
        
        if (length(subset_vals) > 0) {
          q <- stats::quantile(subset_vals, probs = c(0.25, 0.5, 0.75), na.rm = TRUE, names = FALSE, type = 7)
          summary_stats[[lvl]] <- list(
            n = as.numeric(length(subset_vals)),
            percent = if (is.finite(total_valid_n) && total_valid_n > 0) as.numeric((length(subset_vals) / total_valid_n) * 100) else NA_real_,
            mean = as.numeric(mean(subset_vals, na.rm = TRUE)),
            median = as.numeric(median(subset_vals, na.rm = TRUE)),
            sd = as.numeric(stats::sd(subset_vals, na.rm = TRUE)),
            variance = as.numeric(stats::var(subset_vals, na.rm = TRUE)),
            q1 = as.numeric(q[1]),
            q3 = as.numeric(q[3]),
            iqr = as.numeric(stats::IQR(subset_vals, na.rm = TRUE, type = 7)),
            min = as.numeric(min(subset_vals, na.rm = TRUE)),
            max = as.numeric(max(subset_vals, na.rm = TRUE))
          )
        }
      }
      
      bivariate <- list(
        type = "mixed",
        categorical_var = cat_var,
        quantitative_var = quant_var,
        total_n = as.numeric(total_n),
        valid_n = as.numeric(total_valid_n),
        missing_n = as.numeric(missing_n),
        n_groups = as.numeric(length(summary_stats))
      )
      
      # Generate Boxplot
      tryCatch({
        ngr_open_png_with_svg(output_image, width = 800, height = 600)
        boxplot(data[[quant_var]] ~ data[[cat_var]], 
                main = paste("Boxplot of", quant_var, "by", cat_var),
                xlab = cat_var, ylab = quant_var,
                col = "lightblue")
        ngr_close_png_with_svg()
        bivariate$plot_generated <- TRUE
      }, error = function(e) {
        bivariate$plot_generated <- FALSE
      })
    }
    
    result_list <- list(
      mode = "descriptive",
      bivariate = bivariate,
      univariate_analysis = univariate_results
    )
    
    # Add summary stats if calculated (for mixed case)
    if (!is.null(summary_stats)) {
      result_list$summary_stats <- summary_stats
    }
    if (!is.null(overall_summary)) {
      result_list$summary_stats_overall <- overall_summary
    }
    
    cat(toJSON(result_list, auto_unbox = TRUE, na = "null", nan = "null", inf = "null"))
    quit(save = "no")
  }
