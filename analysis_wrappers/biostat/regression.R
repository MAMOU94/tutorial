# Biostat process wrapper: regression.
# This module runs in the shared analysis_wrapper.R process and uses its input, DEM, and result helpers.

  # REGRESSION ANALYSIS MODE
  if (startsWith(base_analysis_mode, "regression")) {
    invisible(load_pkgs(regression_pkgs))
    
    auto_mode <- grepl("_auto$", base_analysis_mode)
    analysis_mode_base <- if (auto_mode) sub("_auto$", "", base_analysis_mode) else base_analysis_mode
    
    # Parse predictors from group_var (comma separated)
    predictors <- trimws(unlist(strsplit(group_var, ",")))
    predictors <- predictors[predictors != ""]
    predictors <- setdiff(predictors, response_var)
    
    if (auto_mode && length(predictors) == 0) {
      predictors <- setdiff(colnames(data), response_var)
    }
    
    if (length(predictors) == 0) {
      cat(toJSON(list(error = "No independent variables (predictors) selected."), auto_unbox = TRUE))
      quit(save = "no")
    }
    
    # Check if variables exist
    missing_vars <- setdiff(c(response_var, predictors), colnames(data))
    if (length(missing_vars) > 0) {
      cat(toJSON(list(error = paste("Variables not found in data:", paste(missing_vars, collapse = ", "))), auto_unbox = TRUE))
      quit(save = "no")
    }
    
    # Remove predictors with zero variance
    valid_predictors <- c()
    for (p in predictors) {
      uniq_vals <- unique(na.omit(data[[p]]))
      if (length(uniq_vals) > 1) valid_predictors <- c(valid_predictors, p)
    }
    predictors <- valid_predictors
    if (length(predictors) == 0) {
      cat(toJSON(list(error = "All selected predictors have zero variance."), auto_unbox = TRUE))
      quit(save = "no")
    }
    
    candidate_predictors <- predictors
    
    calc_auc <- function(actual, predicted_probs) {
      actual <- as.numeric(actual)
      if (length(unique(actual)) < 2) return(NA)
      n1 <- sum(actual == 1)
      n0 <- sum(actual == 0)
      if (n1 == 0 || n0 == 0) return(NA)
      r <- rank(predicted_probs, ties.method = "average")
      (sum(r[actual == 1]) - n1 * (n1 + 1) / 2) / (n1 * n0)
    }
    
    calc_log_loss <- function(actual, predicted_probs) {
      eps <- 1e-15
      p <- pmin(pmax(predicted_probs, eps), 1 - eps)
      -mean(actual * log(p) + (1 - actual) * log(1 - p))
    }
    
    calc_brier <- function(actual, predicted_probs) {
      mean((predicted_probs - actual)^2)
    }
    
    calc_rmse <- function(actual, predicted) {
      sqrt(mean((predicted - actual)^2))
    }
    
    calc_mae <- function(actual, predicted) {
      mean(abs(predicted - actual))
    }
    
    calc_r2 <- function(actual, predicted) {
      ss_res <- sum((actual - predicted)^2)
      ss_tot <- sum((actual - mean(actual))^2)
      if (ss_tot == 0) return(NA)
      1 - ss_res / ss_tot
    }

    calc_linear_accuracy <- function(actual, predicted) {
      actual_num <- suppressWarnings(as.numeric(actual))
      predicted_num <- suppressWarnings(as.numeric(predicted))
      keep <- is.finite(actual_num) & is.finite(predicted_num)
      if (!any(keep)) return(NA_real_)

      actual_num <- actual_num[keep]
      predicted_num <- predicted_num[keep]
      nonzero_mask <- abs(actual_num) > 1e-8

      if (sum(nonzero_mask) >= 1) {
        mape <- mean(abs((predicted_num[nonzero_mask] - actual_num[nonzero_mask]) / actual_num[nonzero_mask]))
        accuracy_pct <- (1 - mape) * 100
      } else {
        mae_val <- mean(abs(predicted_num - actual_num))
        scale_ref <- mean(abs(actual_num))
        if (!is.finite(scale_ref) || scale_ref <= 1e-8) {
          scale_ref <- max(abs(actual_num), na.rm = TRUE)
        }
        if (!is.finite(scale_ref) || scale_ref <= 1e-8) scale_ref <- 1
        accuracy_pct <- (1 - (mae_val / scale_ref)) * 100
      }

      if (!is.finite(accuracy_pct)) return(NA_real_)
      as.numeric(max(0, min(100, accuracy_pct)))
    }
    
    align_factor_levels <- function(train_df, test_df, vars) {
      for (v in vars) {
        if (is.character(train_df[[v]]) || is.factor(train_df[[v]])) {
          train_df[[v]] <- as.factor(train_df[[v]])
          test_df[[v]] <- factor(test_df[[v]], levels = levels(train_df[[v]]))
        }
      }
      list(train = train_df, test = test_df)
    }

    compute_predictor_standardization_spec <- function(train_df, vars, enabled = FALSE) {
      spec <- list(
        enabled = isTRUE(enabled),
        method = if (isTRUE(enabled)) "zscore_train" else "none",
        numeric_predictors = character(0),
        stats = list()
      )
      if (!isTRUE(enabled) || !is.data.frame(train_df) || nrow(train_df) == 0 || length(vars) == 0) {
        return(spec)
      }

      for (v in vars) {
        if (!v %in% colnames(train_df)) next
        col_values <- train_df[[v]]
        if (!(is.numeric(col_values) || is.integer(col_values))) next
        values_num <- suppressWarnings(as.numeric(col_values))
        finite_values <- values_num[is.finite(values_num)]
        if (length(finite_values) < 2) next
        mean_val <- mean(finite_values, na.rm = TRUE)
        sd_val <- stats::sd(finite_values, na.rm = TRUE)
        if (!is.finite(mean_val) || !is.finite(sd_val) || sd_val <= 0) next
        spec$numeric_predictors <- c(spec$numeric_predictors, v)
        spec$stats[[v]] <- list(
          mean = as.numeric(mean_val),
          sd = as.numeric(sd_val)
        )
      }

      spec$numeric_predictors <- unique(spec$numeric_predictors)
      spec
    }

    apply_predictor_standardization <- function(df, spec) {
      if (!is.data.frame(df) || !isTRUE(spec$enabled)) return(df)
      vars <- unique(as.character(spec$numeric_predictors))
      if (length(vars) == 0) return(df)

      out <- df
      for (v in vars) {
        if (!v %in% colnames(out)) next
        params <- spec$stats[[v]]
        mean_val <- suppressWarnings(as.numeric(params$mean))
        sd_val <- suppressWarnings(as.numeric(params$sd))
        if (!is.finite(mean_val) || !is.finite(sd_val) || sd_val <= 0) next
        values_num <- suppressWarnings(as.numeric(out[[v]]))
        out[[v]] <- (values_num - mean_val) / sd_val
      }
      out
    }

    build_predictor_standardization_result <- function(spec) {
      list(
        enabled = isTRUE(spec$enabled),
        method = if (isTRUE(spec$enabled)) "zscore_train" else "none",
        numeric_predictors = unique(as.character(spec$numeric_predictors)),
        stats = if (is.list(spec$stats)) spec$stats else list()
      )
    }

    make_random_validation_split <- function(df, validation_fraction = 0.2) {
      n <- nrow(df)
      if (!is.finite(n) || n < 4) return(NULL)
      val_size <- floor(validation_fraction * n)
      if (!is.finite(val_size)) val_size <- 1
      val_size <- max(1, val_size)
      if (val_size >= n) val_size <- n - 1
      if (val_size < 1) return(NULL)
      val_idx <- sample(seq_len(n), size = val_size)
      train_idx <- setdiff(seq_len(n), val_idx)
      if (length(train_idx) < 2 || length(val_idx) < 1) return(NULL)
      list(
        train = df[train_idx, , drop = FALSE],
        validation = df[val_idx, , drop = FALSE]
      )
    }

    make_stratified_validation_split <- function(df, response_name, validation_fraction = 0.2) {
      if (!response_name %in% colnames(df)) return(NULL)
      n <- nrow(df)
      if (!is.finite(n) || n < 6) return(NULL)
      y <- df[[response_name]]
      class0_idx <- which(y == 0)
      class1_idx <- which(y == 1)
      if (length(class0_idx) < 3 || length(class1_idx) < 3) return(NULL)

      val_size0 <- floor(validation_fraction * length(class0_idx))
      val_size1 <- floor(validation_fraction * length(class1_idx))
      val_size0 <- max(1, val_size0)
      val_size1 <- max(1, val_size1)
      if (val_size0 >= length(class0_idx)) val_size0 <- length(class0_idx) - 1
      if (val_size1 >= length(class1_idx)) val_size1 <- length(class1_idx) - 1
      if (val_size0 < 1 || val_size1 < 1) return(NULL)

      val_idx <- c(sample(class0_idx, size = val_size0), sample(class1_idx, size = val_size1))
      train_idx <- setdiff(seq_len(n), val_idx)
      if (length(train_idx) < 2 || length(val_idx) < 2) return(NULL)

      list(
        train = df[train_idx, , drop = FALSE],
        validation = df[val_idx, , drop = FALSE]
      )
    }
    
    better_logistic <- function(auc, log_loss, aic, best_auc, best_log_loss, best_aic) {
      if (!is.na(auc) && (is.na(best_auc) || auc > best_auc + 1e-6)) return(TRUE)
      if (!is.na(auc) && !is.na(best_auc) && abs(auc - best_auc) <= 1e-6) {
        if (log_loss < best_log_loss - 1e-6) return(TRUE)
        if (abs(log_loss - best_log_loss) <= 1e-6 && aic < best_aic) return(TRUE)
      }
      if (is.na(auc) && is.na(best_auc)) {
        if (log_loss < best_log_loss - 1e-6) return(TRUE)
        if (abs(log_loss - best_log_loss) <= 1e-6 && aic < best_aic) return(TRUE)
      }
      return(FALSE)
    }
    
    better_linear <- function(rmse, r2, aic, best_rmse, best_r2, best_aic) {
      if (rmse < best_rmse - 1e-6) return(TRUE)
      if (abs(rmse - best_rmse) <= 1e-6) {
        if (!is.na(r2) && (is.na(best_r2) || r2 > best_r2 + 1e-6)) return(TRUE)
        if ((is.na(r2) && is.na(best_r2)) || (!is.na(r2) && !is.na(best_r2) && abs(r2 - best_r2) <= 1e-6)) {
          if (aic < best_aic) return(TRUE)
        }
      }
      return(FALSE)
    }
    
    forward_select_logistic <- function(candidates, train_data, validation_data) {
      selected <- c()
      evaluated <- 0
      best_auc <- NA
      best_log_loss <- Inf
      best_aic <- Inf
      improved <- TRUE
      
      while (length(candidates) > 0 && improved) {
        improved <- FALSE
        best_candidate <- NULL
        best_candidate_metrics <- NULL
        
        for (cand in candidates) {
          vars <- c(selected, cand)
          aligned <- align_factor_levels(train_data, validation_data, vars)
          formula_str <- paste(response_var, "~", paste(vars, collapse = " + "))
          model <- tryCatch(glm(as.formula(formula_str), data = aligned$train, family = binomial), error = function(e) NULL)
          if (is.null(model)) next
          
          preds <- tryCatch(predict(model, newdata = aligned$test, type = "response"), error = function(e) NULL)
          if (is.null(preds) || all(is.na(preds))) next
          
          auc <- calc_auc(aligned$test[[response_var]], preds)
          log_loss <- calc_log_loss(aligned$test[[response_var]], preds)
          aic <- AIC(model)
          evaluated <- evaluated + 1
          
          if (is.null(best_candidate) || better_logistic(auc, log_loss, aic, best_candidate_metrics$auc, best_candidate_metrics$log_loss, best_candidate_metrics$aic)) {
            best_candidate <- cand
            best_candidate_metrics <- list(auc = auc, log_loss = log_loss, aic = aic)
          }
        }
        
        if (!is.null(best_candidate)) {
          if (is.na(best_auc)) {
            improved <- TRUE
          } else if (better_logistic(best_candidate_metrics$auc, best_candidate_metrics$log_loss, best_candidate_metrics$aic, best_auc, best_log_loss, best_aic)) {
            improved <- TRUE
          }
          
          if (improved) {
            selected <- c(selected, best_candidate)
            candidates <- setdiff(candidates, best_candidate)
            best_auc <- best_candidate_metrics$auc
            best_log_loss <- best_candidate_metrics$log_loss
            best_aic <- best_candidate_metrics$aic
          }
        }
      }
      
      list(selected = selected, evaluated = evaluated, best_metrics = list(auc = best_auc, log_loss = best_log_loss, aic = best_aic))
    }
    
    forward_select_linear <- function(candidates, train_data, validation_data) {
      selected <- c()
      evaluated <- 0
      best_rmse <- Inf
      best_r2 <- NA
      best_aic <- Inf
      improved <- TRUE
      
      while (length(candidates) > 0 && improved) {
        improved <- FALSE
        best_candidate <- NULL
        best_candidate_metrics <- NULL
        
        for (cand in candidates) {
          vars <- c(selected, cand)
          aligned <- align_factor_levels(train_data, validation_data, vars)
          formula_str <- paste(response_var, "~", paste(vars, collapse = " + "))
          model <- tryCatch(lm(as.formula(formula_str), data = aligned$train), error = function(e) NULL)
          if (is.null(model)) next
          
          preds <- tryCatch(predict(model, newdata = aligned$test), error = function(e) NULL)
          if (is.null(preds) || all(is.na(preds))) next
          
          rmse <- calc_rmse(aligned$test[[response_var]], preds)
          r2 <- calc_r2(aligned$test[[response_var]], preds)
          aic <- AIC(model)
          evaluated <- evaluated + 1
          
          if (is.null(best_candidate) || better_linear(rmse, r2, aic, best_candidate_metrics$rmse, best_candidate_metrics$r2, best_candidate_metrics$aic)) {
            best_candidate <- cand
            best_candidate_metrics <- list(rmse = rmse, r2 = r2, aic = aic)
          }
        }
        
        if (!is.null(best_candidate)) {
          if (better_linear(best_candidate_metrics$rmse, best_candidate_metrics$r2, best_candidate_metrics$aic, best_rmse, best_r2, best_aic)) {
            improved <- TRUE
          }
          
          if (improved) {
            selected <- c(selected, best_candidate)
            candidates <- setdiff(candidates, best_candidate)
            best_rmse <- best_candidate_metrics$rmse
            best_r2 <- best_candidate_metrics$r2
            best_aic <- best_candidate_metrics$aic
          }
        }
      }
      
      list(selected = selected, evaluated = evaluated, best_metrics = list(rmse = best_rmse, r2 = best_r2, aic = best_aic))
    }
    
    result_list <- list(
      mode = analysis_mode_base,
      response_variable = response_var,
      predictors = predictors
    )
    infer_ordinal_levels <- function(raw_values) {
      values_chr <- trimws(as.character(raw_values))
      values_chr <- values_chr[!is.na(values_chr) & values_chr != ""]
      values_unique <- unique(values_chr)
      if (length(values_unique) == 0) {
        return(list(levels = character(0), source = "unknown"))
      }

      numeric_values <- suppressWarnings(as.numeric(values_unique))
      if (length(values_unique) > 0 && all(is.finite(numeric_values))) {
        ord <- order(numeric_values, values_unique)
        return(list(levels = values_unique[ord], source = "numeric_ascending"))
      }

      normalized_unique <- tolower(values_unique)
      original_lookup <- list()
      for (idx in seq_along(values_unique)) {
        key <- normalized_unique[[idx]]
        if (!nzchar(key) || !is.null(original_lookup[[key]])) next
        original_lookup[[key]] <- values_unique[[idx]]
      }

      known_scales <- list(
        c("very low", "low", "medium", "high", "very high"),
        c("low", "medium", "high"),
        c("strongly disagree", "disagree", "neutral", "agree", "strongly agree"),
        c("very dissatisfied", "dissatisfied", "neutral", "satisfied", "very satisfied"),
        c("poor", "fair", "good", "very good", "excellent")
      )
      normalized_set <- unique(normalized_unique)
      for (scale_levels in known_scales) {
        if (!all(normalized_set %in% scale_levels)) next
        matched <- scale_levels[scale_levels %in% normalized_set]
        ordered <- vapply(matched, function(level_name) {
          original_lookup[[level_name]]
        }, character(1))
        return(list(levels = ordered, source = "recognized_labels"))
      }

      list(levels = values_unique, source = "first_appearance")
    }
    
    if (analysis_mode_base == "regression_linear") {
      # LINEAR REGRESSION (OLS)
      result_list$model_type <- if (length(predictors) > 1) "Multiple Linear Regression" else "Simple Linear Regression"
      
      model_data <- data[, unique(c(response_var, predictors)), drop = FALSE]
      model_data[[response_var]] <- suppressWarnings(as.numeric(model_data[[response_var]]))
      for (p in predictors) {
        if (is.character(model_data[[p]])) model_data[[p]] <- as.factor(model_data[[p]])
      }
      model_data <- na.omit(model_data)
      
      set.seed(42)
      n_samples <- nrow(model_data)
      if (n_samples < 5) {
        cat(toJSON(list(error = "Not enough complete observations for linear regression train/test split (need at least 5)."), auto_unbox = TRUE))
        quit(save = "no")
      }
      train_size <- floor(regression_train_fraction * n_samples)
      if (!is.finite(train_size)) train_size <- floor(0.8 * n_samples)
      train_size <- max(2, train_size)
      if (train_size >= n_samples) train_size <- n_samples - 1
      if (train_size < 2 || (n_samples - train_size) < 1) {
        cat(toJSON(list(error = "Unable to create a valid train/test split for linear regression."), auto_unbox = TRUE))
        quit(save = "no")
      }
      train_indices <- sample(seq_len(n_samples), size = train_size)
      test_indices <- setdiff(seq_len(n_samples), train_indices)
      train_data <- model_data[train_indices, , drop = FALSE]
      test_data <- model_data[test_indices, , drop = FALSE]
      if (nrow(test_data) < 1) {
        cat(toJSON(list(error = "Train/test split failed for linear regression (empty test set)."), auto_unbox = TRUE))
        quit(save = "no")
      }
      result_list$train_test_split <- list(
        train_percent = as.numeric(regression_train_percent),
        test_percent = as.numeric(regression_test_percent),
        train_fraction = as.numeric(regression_train_fraction),
        test_fraction = as.numeric(regression_test_fraction),
        split_seed = 42,
        split_method = "random",
        train_size = nrow(train_data),
        test_size = nrow(test_data)
      )

      if (auto_mode) {
        selection_train <- train_data
        selection_validation <- train_data
        selection_scope <- "train_resubstitution_fallback"

        set.seed(4242)
        validation_split <- make_random_validation_split(train_data, validation_fraction = 0.2)
        if (!is.null(validation_split)) {
          selection_train <- validation_split$train
          selection_validation <- validation_split$validation
          selection_scope <- "train_internal_holdout"
        }

        sel <- forward_select_linear(predictors, selection_train, selection_validation)
        if (length(sel$selected) == 0) {
          cat(toJSON(list(error = "Auto-selection could not find a valid predictor set."), auto_unbox = TRUE))
          quit(save = "no")
        }
        
        predictors <- sel$selected
        result_list$auto_selection <- list(
          enabled = TRUE,
          strategy = "forward_selection",
          metric = "validation_rmse",
          candidate_count = length(candidate_predictors),
          evaluated_models = sel$evaluated,
          selected_predictors = predictors,
          best_metric = "validation_rmse",
          best_metrics = list(value = sel$best_metrics$rmse, r2 = sel$best_metrics$r2, aic = sel$best_metrics$aic),
          selection_scope = selection_scope,
          selection_train_size = nrow(selection_train),
          selection_validation_size = nrow(selection_validation)
        )
      }
      
      formula_str <- paste(response_var, "~", paste(predictors, collapse = " + "))
      result_list$formula <- formula_str
      result_list$predictors <- predictors

      aligned_final <- align_factor_levels(train_data, test_data, predictors)
      train_data <- aligned_final$train
      test_data <- aligned_final$test
      standardization_spec <- compute_predictor_standardization_spec(
        train_data,
        predictors,
        enabled = regression_standardize_predictors
      )
      train_data <- apply_predictor_standardization(train_data, standardization_spec)
      test_data <- apply_predictor_standardization(test_data, standardization_spec)
      result_list$predictor_standardization <- build_predictor_standardization_result(standardization_spec)
      result_list$train_test_split$standardize_predictors <- isTRUE(standardization_spec$enabled)
      result_list$train_test_split$standardized_numeric_predictors <- unique(as.character(standardization_spec$numeric_predictors))
      
      log_entry(paste0("lm(", formula_str, ")"))
      model <- lm(as.formula(formula_str), data = train_data)
      model_summary <- summary(model)
      
      # Coefficients
      coefs <- as.data.frame(model_summary$coefficients)
      coefs$Term <- rownames(coefs)
      rownames(coefs) <- NULL
      colnames(coefs) <- c("Estimate", "StdError", "tValue", "pValue", "Term")
      
      # Format p-values
      coefs$formatted_p <- sapply(coefs$pValue, function(p) {
        if (p < 0.001) "< .001" else format(round(p, 4), nsmall = 4)
      })
      coefs$significance <- sapply(coefs$pValue, function(p) {
        if (p < 0.001) "***" else if (p < 0.01) "**" else if (p < 0.05) "*" else if (p < 0.1) "." else ""
      })
      
      # Model Stats
      model_stats <- list(
        r_squared = model_summary$r.squared,
        adj_r_squared = model_summary$adj.r.squared,
        sigma = model_summary$sigma,
        f_statistic = as.numeric(model_summary$fstatistic[1]),
        df_num = as.numeric(model_summary$fstatistic[2]),
        df_den = as.numeric(model_summary$fstatistic[3]),
        p_value_model = pf(model_summary$fstatistic[1], model_summary$fstatistic[2], model_summary$fstatistic[3], lower.tail = FALSE)
      )
      
      result_list$coefficients <- coefs
      result_list$model_stats <- model_stats
      
      model_train <- model
      if (!is.null(model_train)) {
        train_preds <- tryCatch(predict(model_train, newdata = train_data), error = function(e) NULL)
        test_preds <- tryCatch(predict(model_train, newdata = test_data), error = function(e) NULL)
        if (!is.null(train_preds) && !is.null(test_preds)) {
          result_list$linear_evaluation <- list(
            train = list(
              rmse = calc_rmse(train_data[[response_var]], train_preds),
              mae = calc_mae(train_data[[response_var]], train_preds),
              r2 = calc_r2(train_data[[response_var]], train_preds),
              accuracy = calc_linear_accuracy(train_data[[response_var]], train_preds)
            ),
            test = list(
              rmse = calc_rmse(test_data[[response_var]], test_preds),
              mae = calc_mae(test_data[[response_var]], test_preds),
              r2 = calc_r2(test_data[[response_var]], test_preds),
              accuracy = calc_linear_accuracy(test_data[[response_var]], test_preds)
            ),
            split_info = list(
              train_size = nrow(train_data),
              test_size = nrow(test_data),
              train_percent = as.numeric(regression_train_percent),
              test_percent = as.numeric(regression_test_percent),
              train_fraction = as.numeric(regression_train_fraction),
              test_fraction = as.numeric(regression_test_fraction),
              standardize_predictors = isTRUE(standardization_spec$enabled),
              standardized_numeric_predictors = unique(as.character(standardization_spec$numeric_predictors)),
              split_seed = 42,
              split_method = "random"
            )
          )
        }
      }
      
       # Diagnostic Plots
       tryCatch({
        label_cfg <- resolve_base_label_config(
          "diagnostic_plot",
          default_title = "Regression Diagnostic Plots",
          default_x = "",
          default_y = ""
        )
        ngr_open_png_with_svg(output_image, width = 1000, height = 800)
        par(mfrow = c(2, 2), oma = c(0, 0, 3.2, 0))
        plot(model, col = palette_main)
        if (nzchar(label_cfg$title)) {
          mtext(label_cfg$title, outer = TRUE, side = 3, line = 1.3, cex = label_cfg$title_cex, font = 2, adj = label_cfg$title_adj)
        }
        if (nzchar(label_cfg$caption)) {
          mtext(label_cfg$caption, outer = TRUE, side = 1, line = 0.8, cex = 0.85, adj = 1, col = "#475569")
        }
       ngr_close_png_with_svg()
        result_list$plot_generated <- TRUE
        result_list$plot_path <- output_image
      }, error = function(e) {
        result_list$plot_error <- e$message
      })

      publication_plot <- create_regression_publication_plot(
        model = model,
        coefficients_df = coefs,
        response_var = response_var,
        predictors = predictors,
        base_output_image = output_image,
        alpha_level = alpha_val
      )
      result_list$regression_publication_plot_generated <- isTRUE(publication_plot$generated)
      if (isTRUE(publication_plot$generated) && !is.null(publication_plot$path)) {
        result_list$regression_publication_plot_path <- publication_plot$path
      } else if (!is.null(publication_plot$error)) {
        result_list$regression_publication_plot_error <- publication_plot$error
      }

      if (length(predictors) == 1) {
        scatter_plot <- create_simple_linear_scatter_plot(
          model = model,
          response_var = response_var,
          predictor_var = predictors[[1]],
          base_output_image = output_image,
          alpha_level = alpha_val
        )
        result_list$regression_scatter_plot_generated <- isTRUE(scatter_plot$generated)
        if (isTRUE(scatter_plot$generated) && !is.null(scatter_plot$path)) {
          result_list$regression_scatter_plot_path <- scatter_plot$path
        } else if (!is.null(scatter_plot$error)) {
          result_list$regression_scatter_plot_error <- scatter_plot$error
        }
      }
      
    } else if (analysis_mode_base == "regression_logistic") {
      # LOGISTIC REGRESSION (GLM)
      result_list$model_type <- "Logistic Regression"
      
      # Normalize common yes/no style labels to 0/1 before validation
      to_binary <- function(v) {
        s <- trimws(tolower(as.character(v)))
        neg_tokens <- c("0","no","n","false","f","neg","negative","off")
        pos_tokens <- c("1","yes","y","true","t","pos","positive","on")
        s[s %in% neg_tokens] <- "0"
        s[s %in% pos_tokens] <- "1"
        s[s == ""] <- NA
        suppressWarnings(as.numeric(s))
      }
      
      model_data <- data[, unique(c(response_var, predictors)), drop = FALSE]
      raw_vals <- model_data[[response_var]]
      if (!is.numeric(raw_vals)) {
         bin <- to_binary(raw_vals)
         model_data[[response_var]] <- bin
         # Capture which raw tokens mapped where (for UI display)
         neg_hits <- unique(trimws(tolower(as.character(raw_vals)[bin == 0])))
         pos_hits <- unique(trimws(tolower(as.character(raw_vals)[bin == 1])))
         result_list$binary_mapping <- list(
            class0 = paste(neg_hits, collapse = ", "),
            class1 = paste(pos_hits, collapse = ", ")
         )
         raw_vals <- bin
      } else {
         raw_vals <- suppressWarnings(as.numeric(raw_vals))
         model_data[[response_var]] <- raw_vals
      }
      
      # Ensure response is suitable (0/1 numeric with exactly 2 levels)
      uniq <- sort(unique(na.omit(raw_vals)))
      if (length(uniq) != 2) {
         cat(toJSON(list(error = "Logistic regression requires a binary response (0/1) or a factor with 2 levels."), auto_unbox = TRUE))
         quit(save = "no")
      }
      if (!all(uniq %in% c(0, 1))) {
         model_data[[response_var]] <- ifelse(raw_vals == uniq[1], 0, ifelse(raw_vals == uniq[2], 1, NA_real_))
         result_list$binary_mapping <- list(class0 = as.character(uniq[1]), class1 = as.character(uniq[2]))
      } else if (is.null(result_list$binary_mapping)) {
         result_list$binary_mapping <- list(class0 = "0", class1 = "1")
      }
      for (p in predictors) {
        if (is.character(model_data[[p]])) model_data[[p]] <- as.factor(model_data[[p]])
      }
      model_data <- model_data[
        is.finite(model_data[[response_var]]) & model_data[[response_var]] %in% c(0, 1),
        ,
        drop = FALSE
      ]
      model_data <- na.omit(model_data)

      # Train/Test Split (stratified) to ensure both classes are present
       set.seed(42) # Reproducibility
       n_samples <- nrow(model_data)
       if (n_samples < 5) {
         cat(toJSON(list(error = "Not enough complete observations for logistic regression train/test split (need at least 5)."), auto_unbox = TRUE))
         quit(save = "no")
       }
       
       y_bin <- model_data[[response_var]]
       class0_idx <- which(y_bin == 0)
       class1_idx <- which(y_bin == 1)
       if (length(class0_idx) < 2 || length(class1_idx) < 2) {
         cat(toJSON(list(error = "Not enough samples in both classes to split (need at least 2 per class)."), auto_unbox = TRUE))
         quit(save = "no")
       }
       
       train_size0 <- max(1, floor(regression_train_fraction * length(class0_idx)))
       train_size1 <- max(1, floor(regression_train_fraction * length(class1_idx)))
       if (train_size0 >= length(class0_idx)) train_size0 <- length(class0_idx) - 1
       if (train_size1 >= length(class1_idx)) train_size1 <- length(class1_idx) - 1
       if (train_size0 < 1 || train_size1 < 1) {
         cat(toJSON(list(error = "Unable to create a valid train/test split with both classes present."), auto_unbox = TRUE))
         quit(save = "no")
       }
       
       train_indices <- c(sample(class0_idx, size = train_size0), sample(class1_idx, size = train_size1))
       test_indices <- setdiff(seq_len(n_samples), train_indices)
       if (length(test_indices) == 0) {
         cat(toJSON(list(error = "Train/test split failed (empty test set)."), auto_unbox = TRUE))
         quit(save = "no")
       }
       
       train_data <- model_data[train_indices, , drop = FALSE]
       test_data <- model_data[test_indices, , drop = FALSE]
       result_list$train_test_split <- list(
         train_percent = as.numeric(regression_train_percent),
         test_percent = as.numeric(regression_test_percent),
         train_fraction = as.numeric(regression_train_fraction),
         test_fraction = as.numeric(regression_test_fraction),
         split_seed = 42,
         split_method = "stratified",
         train_size = nrow(train_data),
         test_size = nrow(test_data),
         train_class0 = sum(train_data[[response_var]] == 0),
         train_class1 = sum(train_data[[response_var]] == 1),
         test_class0 = sum(test_data[[response_var]] == 0),
         test_class1 = sum(test_data[[response_var]] == 1)
       )
       if (auto_mode) {
         selection_train <- train_data
         selection_validation <- train_data
         selection_scope <- "train_resubstitution_fallback"

         set.seed(4242)
         validation_split <- make_stratified_validation_split(train_data, response_var, validation_fraction = 0.2)
         if (!is.null(validation_split)) {
           selection_train <- validation_split$train
           selection_validation <- validation_split$validation
           selection_scope <- "train_internal_holdout"
         }

         sel <- forward_select_logistic(predictors, selection_train, selection_validation)
         if (length(sel$selected) == 0) {
           cat(toJSON(list(error = "Auto-selection could not find a valid predictor set."), auto_unbox = TRUE))
           quit(save = "no")
         }
         predictors <- sel$selected
         result_list$auto_selection <- list(
           enabled = TRUE,
           strategy = "forward_selection",
           metric = "validation_auc",
           candidate_count = length(candidate_predictors),
           evaluated_models = sel$evaluated,
           selected_predictors = predictors,
           best_metric = "validation_auc",
           best_metrics = list(value = sel$best_metrics$auc, log_loss = sel$best_metrics$log_loss, aic = sel$best_metrics$aic),
           selection_scope = selection_scope,
           selection_train_size = nrow(selection_train),
           selection_validation_size = nrow(selection_validation)
         )
       }
       
       formula_str <- paste(response_var, "~", paste(predictors, collapse = " + "))
       result_list$formula <- formula_str
       result_list$predictors <- predictors
       
       aligned_final <- align_factor_levels(train_data, test_data, predictors)
       train_data <- aligned_final$train
       test_data <- aligned_final$test
       standardization_spec <- compute_predictor_standardization_spec(
         train_data,
         predictors,
         enabled = regression_standardize_predictors
       )
       train_data <- apply_predictor_standardization(train_data, standardization_spec)
       test_data <- apply_predictor_standardization(test_data, standardization_spec)
       result_list$predictor_standardization <- build_predictor_standardization_result(standardization_spec)
       result_list$train_test_split$standardize_predictors <- isTRUE(standardization_spec$enabled)
       result_list$train_test_split$standardized_numeric_predictors <- unique(as.character(standardization_spec$numeric_predictors))
       
       log_entry(paste0("glm(", formula_str, ", family = 'binomial', data = train_data)"))
       model <- glm(as.formula(formula_str), data = train_data, family = binomial)
       model_summary <- summary(model)
       
       # Coefficients
       coefs <- as.data.frame(model_summary$coefficients)
       coefs$Term <- rownames(coefs)
       rownames(coefs) <- NULL
       colnames(coefs) <- c("Estimate", "StdError", "zValue", "pValue", "Term")
       
       # Odds Ratios (Exp(Estimate))
       coefs$OddsRatio <- exp(coefs$Estimate)
       
       # Calculate CIs safely
       tryCatch({
         ci <- confint.default(model, level = selected_ci_level) # Wald CI for speed
         coefs$CI_2_5 <- exp(ci[,1])
         coefs$CI_97_5 <- exp(ci[,2])
       }, error = function(e) {
         coefs$CI_2_5 <- NA
         coefs$CI_97_5 <- NA
       })
       
       # Format p-values
       coefs$formatted_p <- sapply(coefs$pValue, function(p) {
         if (is.na(p)) return("NA")
         if (p < 0.001) "< .001" else format(round(p, 4), nsmall = 4)
       })
       coefs$significance <- sapply(coefs$pValue, function(p) {
         if (is.na(p)) return("")
         if (p < 0.001) return("***")
         if (p < 0.01) return("**")
         if (p < alpha_val) return("*")
         if (alpha_val < 0.1 && p < 0.1) return(".")
         ""
       })
       
       # --- Model Evaluation (Train vs Test) ---
       
       calc_auc <- function(actual, predicted_probs) {
         actual <- as.numeric(actual)
         if (length(unique(actual)) < 2) return(NA)
         n1 <- sum(actual == 1)
         n0 <- sum(actual == 0)
         if (n1 == 0 || n0 == 0) return(NA)
         r <- rank(predicted_probs, ties.method = "average")
         (sum(r[actual == 1]) - n1 * (n1 + 1) / 2) / (n1 * n0)
       }
       
       calc_log_loss <- function(actual, predicted_probs) {
         eps <- 1e-15
         p <- pmin(pmax(predicted_probs, eps), 1 - eps)
         -mean(actual * log(p) + (1 - actual) * log(1 - p))
       }
       
       calc_brier <- function(actual, predicted_probs) {
         mean((predicted_probs - actual)^2)
       }
       
       # Function to calculate metrics
       calc_metrics <- function(actual, predicted_probs, threshold = 0.5) {
         predicted_class <- ifelse(predicted_probs > threshold, 1, 0)
         
         # Confusion Matrix
         cm <- table(Factor_Actual = factor(actual, levels=c(0, 1)), 
                    Factor_Predicted = factor(predicted_class, levels=c(0, 1)))
         
         tn <- cm[1,1]
         fp <- cm[1,2]
         fn <- cm[2,1]
         tp <- cm[2,2]
         
         accuracy <- (tp + tn) / sum(cm)
         precision <- if((tp + fp) > 0) tp / (tp + fp) else 0
         recall <- if((tp + fn) > 0) tp / (tp + fn) else 0 # Sensitivity
         specificity <- if((tn + fp) > 0) tn / (tn + fp) else 0
         npv <- if((tn + fn) > 0) tn / (tn + fn) else 0
         f1 <- if((precision + recall) > 0) 2 * (precision * recall) / (precision + recall) else 0
         balanced_accuracy <- (recall + specificity) / 2
         mcc_den <- (tp + fp) * (tp + fn) * (tn + fp) * (tn + fn)
         mcc <- if (mcc_den > 0) (tp * tn - fp * fn) / sqrt(mcc_den) else 0
         
         list(
           confusion_matrix = list(tn=as.numeric(tn), fp=as.numeric(fp), fn=as.numeric(fn), tp=as.numeric(tp)),
           accuracy = accuracy,
           precision = precision,
           recall = recall,
           specificity = specificity,
           npv = npv,
           f1_score = f1,
           balanced_accuracy = balanced_accuracy,
           mcc = mcc,
           auc = calc_auc(actual, predicted_probs),
           log_loss = calc_log_loss(actual, predicted_probs),
           brier = calc_brier(actual, predicted_probs)
         )
       }

       hosmer_lemeshow <- function(actual, predicted_probs, g = 10) {
         df <- data.frame(actual = actual, probs = predicted_probs)
         df <- df[!is.na(df$actual) & !is.na(df$probs), ]
         n <- nrow(df)
         if (n < 5 || length(unique(df$actual)) < 2) {
           return(list(statistic = NA, df = NA, p_value = NA, groups = NA))
         }
         g <- min(g, max(2, floor(n / 5)))
         cuts <- quantile(df$probs, probs = seq(0, 1, length.out = g + 1), na.rm = TRUE, type = 7)
         cuts <- unique(cuts)
         if (length(cuts) <= 2) {
           return(list(statistic = NA, df = NA, p_value = NA, groups = NA))
         }
         df$group <- cut(df$probs, breaks = cuts, include.lowest = TRUE, labels = FALSE)
         o <- tapply(df$actual, df$group, sum)
         n_i <- tapply(df$actual, df$group, length)
         e <- tapply(df$probs, df$group, sum)
         valid <- !is.na(o) & !is.na(e) & e > 0 & e < n_i
         hl <- sum((o[valid] - e[valid])^2 / (e[valid] * (1 - e[valid] / n_i[valid])))
         df_hl <- sum(valid) - 2
         p_val <- if (df_hl > 0) 1 - pchisq(hl, df = df_hl) else NA
         list(statistic = as.numeric(hl), df = as.numeric(df_hl), p_value = p_val, groups = sum(valid))
       }
       
       # Predict on Train
       train_probs <- predict(model, newdata = train_data, type = "response")
       train_metrics <- calc_metrics(
         train_data[[response_var]],
         train_probs,
         threshold = regression_classification_threshold
       )
       
       # Predict on Test
       # Handle potential new levels in factors for test data by removing rows with new levels if necessary?
       # For now, standard predict. If robust handling needed, we can wrap in tryCatch.
       test_probs <- predict(model, newdata = test_data, type = "response")
       test_metrics <- calc_metrics(
         test_data[[response_var]],
         test_probs,
         threshold = regression_classification_threshold
       )
       
       # Model Stats
       # Pseudo R-squared (McFadden) on Training Data
       ll.null <- model$null.deviance / -2
       ll.proposed <- model$deviance / -2
       pseudo_r2 <- (ll.null - ll.proposed) / ll.null
       n_train <- nrow(train_data)
       cox_snell_r2 <- 1 - exp((2 / n_train) * (ll.null - ll.proposed))
       nagelkerke_r2 <- cox_snell_r2 / (1 - exp((2 / n_train) * ll.null))
       
       lr_stat <- model$null.deviance - model$deviance
       lr_df <- model$df.null - model$df.residual
       lr_p <- 1 - pchisq(lr_stat, df = lr_df)
       
       model_stats <- list(
         aic = model_summary$aic,
         bic = BIC(model),
         log_likelihood = ll.proposed,
         log_likelihood_null = ll.null,
         null_deviance = model_summary$null.deviance,
         resid_deviance = model_summary$deviance,
         residual_deviance = model_summary$deviance,
         df_null = model_summary$df.null,
         df_resid = model_summary$df.residual,
         pseudo_r2_mcfadden = pseudo_r2,
         pseudo_r2_cox_snell = cox_snell_r2,
         pseudo_r2_nagelkerke = nagelkerke_r2,
         lr_statistic = lr_stat,
         lr_df = lr_df,
         lr_p_value = lr_p
       )
       
       result_list$coefficients <- coefs
       result_list$model_stats <- model_stats
       hl_test <- hosmer_lemeshow(test_data[[response_var]], test_probs, g = 10)
       
       result_list$fit_tests <- list(
         hosmer_lemeshow = hl_test
       )
       
       result_list$evaluation <- list(
         classification_threshold = as.numeric(regression_classification_threshold),
         train = train_metrics,
         test = test_metrics,
           split_info = list(
             train_size = nrow(train_data),
             test_size = nrow(test_data),
             train_percent = as.numeric(regression_train_percent),
             test_percent = as.numeric(regression_test_percent),
             train_fraction = as.numeric(regression_train_fraction),
             test_fraction = as.numeric(regression_test_fraction),
             classification_threshold = as.numeric(regression_classification_threshold),
             standardize_predictors = isTRUE(standardization_spec$enabled),
             standardized_numeric_predictors = unique(as.character(standardization_spec$numeric_predictors)),
             split_seed = 42,
             split_method = "stratified",
             train_class0 = sum(train_data[[response_var]] == 0),
           train_class1 = sum(train_data[[response_var]] == 1),
           test_class0 = sum(test_data[[response_var]] == 0),
           test_class1 = sum(test_data[[response_var]] == 1)
         )
       )
      
      # Plot: ROC Curve using pROC
       tryCatch({
           # Install pROC in the system user library when ROC output is needed.
           if (isTRUE(load_or_install_system_package("pROC"))) {
               # Calculate ROC on TEST data
               roc_obj <- pROC::roc(test_data[[response_var]], test_probs, quiet = TRUE)
               auc_val <- as.numeric(pROC::auc(roc_obj))
               
               # Add AUC to evaluation metrics
               result_list$evaluation$test$auc <- auc_val
               
               # Include ROC points only if reasonably small to avoid huge payloads
               sens <- roc_obj$sensitivities
               spec <- roc_obj$specificities
               if (length(sens) <= 2000) {
                   result_list$evaluation$test$roc_data <- list(
                       sens = sens,
                       spec = spec
                   )
               } else {
                   result_list$evaluation$test$roc_data_truncated <- TRUE
                   result_list$evaluation$test$roc_points <- length(sens)
               }
               
               # Generate ROC Plot
               roc_title <- paste("ROC Curve (Test Data)\nAUC =", round(auc_val, 4))
               label_cfg <- resolve_base_label_config(
                 "diagnostic_plot",
                 default_title = roc_title,
                 default_x = "1 - Specificity",
                 default_y = "Sensitivity"
               )
               ngr_open_png_with_svg(output_image, width = 800, height = 600)
               pROC::plot.roc(roc_obj, 
                    main = "",
                    xlab = "",
                    ylab = "",
                    col = palette_main, lwd = 3, legacy.axes = TRUE,
                    print.auc = FALSE, grid = TRUE)
               render_base_label_config(label_cfg, title_line = 1.2, x_line = 2.8, y_line = 3.0, caption_line = 4.4)
               ngr_close_png_with_svg()
               
               result_list$plot_generated <- TRUE
               result_list$plot_path <- output_image
               
           } else {
               # Fallback if pROC fails
               result_list$plot_error <- "pROC package not available"
               result_list$plot_generated <- FALSE
           }
       }, error = function(e) {
          result_list$plot_error <- paste("ROC Plot Error:", e$message)
          result_list$plot_generated <- FALSE
       })

      publication_plot <- create_regression_publication_plot(
        model = model,
        coefficients_df = coefs,
        response_var = response_var,
        predictors = predictors,
        base_output_image = output_image,
        alpha_level = alpha_val,
        options = list(
          title = "Logistic Regression Coefficients",
          x_label = sprintf("Log-odds estimate (%d%% CI)", selected_ci_percent),
          caption = sprintf("Log-odds coefficients with %d%% confidence intervals; intercept omitted.", selected_ci_percent)
        )
      )
      result_list$regression_publication_plot_generated <- isTRUE(publication_plot$generated)
      if (isTRUE(publication_plot$generated) && !is.null(publication_plot$path)) {
        result_list$regression_publication_plot_path <- publication_plot$path
      } else if (!is.null(publication_plot$error)) {
        result_list$regression_publication_plot_error <- publication_plot$error
      }
    } else if (analysis_mode_base == "regression_ordinal_logistic") {
      # ORDINAL LOGISTIC REGRESSION (PROPORTIONAL ODDS)
      result_list$model_type <- "Ordinal Logistic Regression"
      if (auto_mode) {
        cat(toJSON(list(error = "Auto-selection is not available for ordinal logistic regression yet."), auto_unbox = TRUE))
        quit(save = "no")
      }
      if (!isTRUE(load_or_install_system_package("MASS"))) {
        cat(toJSON(list(error = "Ordinal logistic regression requires the MASS package."), auto_unbox = TRUE))
        quit(save = "no")
      }

      model_data <- data[, unique(c(response_var, predictors)), drop = FALSE]
      response_text <- trimws(as.character(model_data[[response_var]]))
      response_text[response_text == ""] <- NA
      model_data[[response_var]] <- response_text
      model_data <- model_data[!is.na(model_data[[response_var]]), , drop = FALSE]

      for (p in predictors) {
        if (is.character(model_data[[p]])) model_data[[p]] <- as.factor(model_data[[p]])
      }

      level_info <- infer_ordinal_levels(model_data[[response_var]])
      ordered_levels <- level_info$levels
      if (length(ordered_levels) < 3) {
        cat(toJSON(list(error = "Ordinal logistic regression requires an ordered response with at least 3 levels."), auto_unbox = TRUE))
        quit(save = "no")
      }

      model_data[[response_var]] <- factor(as.character(model_data[[response_var]]), levels = ordered_levels, ordered = TRUE)
      model_data <- droplevels(na.omit(model_data))
      ordered_levels <- levels(model_data[[response_var]])
      if (nrow(model_data) < 5 || length(ordered_levels) < 3) {
        cat(toJSON(list(error = "Not enough complete observations to fit ordinal logistic regression."), auto_unbox = TRUE))
        quit(save = "no")
      }

      result_list$response_levels <- ordered_levels
      result_list$response_level_order_source <- level_info$source

      formula_str <- paste(response_var, "~", paste(predictors, collapse = " + "))
      result_list$formula <- formula_str
      result_list$predictors <- predictors
      standardization_spec <- compute_predictor_standardization_spec(
        model_data,
        predictors,
        enabled = regression_standardize_predictors
      )
      model_data <- apply_predictor_standardization(model_data, standardization_spec)
      result_list$predictor_standardization <- build_predictor_standardization_result(standardization_spec)

      log_entry(paste0("MASS::polr(", formula_str, ", data = model_data, method = 'logistic', Hess = TRUE)"))
      model <- tryCatch(
        MASS::polr(as.formula(formula_str), data = model_data, method = "logistic", Hess = TRUE),
        error = function(e) e
      )
      if (inherits(model, "error")) {
        cat(toJSON(list(error = paste("Ordinal logistic regression failed:", model$message)), auto_unbox = TRUE))
        quit(save = "no")
      }
      model_summary <- summary(model)

      coefs <- as.data.frame(model_summary$coefficients)
      coefs$Term <- rownames(coefs)
      rownames(coefs) <- NULL
      colnames(coefs) <- c("Estimate", "StdError", "zValue", "Term")
      coefs$pValue <- 2 * pnorm(abs(coefs$zValue), lower.tail = FALSE)
      coefs$CoefficientType <- ifelse(grepl("\\|", coefs$Term), "threshold", "predictor")
      coefs$OddsRatio <- ifelse(coefs$CoefficientType == "predictor", exp(coefs$Estimate), NA_real_)

      tryCatch({
        ci <- confint.default(model, level = selected_ci_level)
        if (is.matrix(ci) && nrow(ci) == nrow(coefs)) {
          coefs$CI_2_5 <- ifelse(coefs$CoefficientType == "predictor", exp(ci[, 1]), NA_real_)
          coefs$CI_97_5 <- ifelse(coefs$CoefficientType == "predictor", exp(ci[, 2]), NA_real_)
        } else {
          coefs$CI_2_5 <- NA_real_
          coefs$CI_97_5 <- NA_real_
        }
      }, error = function(e) {
        coefs$CI_2_5 <- NA_real_
        coefs$CI_97_5 <- NA_real_
      })

      coefs$formatted_p <- vapply(coefs$pValue, function(p) {
        if (is.na(p)) return("NA")
        if (p < 0.001) "< .001" else format(round(p, 4), nsmall = 4)
      }, character(1))
      coefs$significance <- vapply(coefs$pValue, function(p) {
        if (is.na(p)) return("")
        if (p < 0.001) return("***")
        if (p < 0.01) return("**")
        if (p < alpha_val) return("*")
        if (alpha_val < 0.1 && p < 0.1) return(".")
        ""
      }, character(1))

      loglik_full <- tryCatch(as.numeric(logLik(model)), error = function(e) NA_real_)
      null_model <- tryCatch(
        MASS::polr(as.formula(paste(response_var, "~ 1")), data = model_data, method = "logistic", Hess = TRUE),
        error = function(e) NULL
      )
      loglik_null <- if (!is.null(null_model)) tryCatch(as.numeric(logLik(null_model)), error = function(e) NA_real_) else NA_real_
      model_df <- tryCatch(as.numeric(attr(logLik(model), "df")), error = function(e) NA_real_)
      null_df <- if (!is.null(null_model)) tryCatch(as.numeric(attr(logLik(null_model), "df")), error = function(e) NA_real_) else NA_real_
      n_obs <- nrow(model_data)
      lr_stat <- if (is.finite(loglik_full) && is.finite(loglik_null)) 2 * (loglik_full - loglik_null) else NA_real_
      lr_df <- if (is.finite(model_df) && is.finite(null_df)) model_df - null_df else NA_real_
      lr_p <- if (is.finite(lr_stat) && is.finite(lr_df) && lr_df > 0) 1 - pchisq(lr_stat, df = lr_df) else NA_real_
      pseudo_r2 <- if (is.finite(loglik_full) && is.finite(loglik_null) && loglik_null != 0) 1 - (loglik_full / loglik_null) else NA_real_
      cox_snell_r2 <- if (is.finite(loglik_full) && is.finite(loglik_null) && is.finite(n_obs) && n_obs > 0) {
        1 - exp((2 / n_obs) * (loglik_null - loglik_full))
      } else {
        NA_real_
      }
      nagelkerke_den <- if (is.finite(loglik_null) && is.finite(n_obs) && n_obs > 0) {
        1 - exp((2 / n_obs) * loglik_null)
      } else {
        NA_real_
      }
      nagelkerke_r2 <- if (is.finite(cox_snell_r2) && is.finite(nagelkerke_den) && nagelkerke_den != 0) {
        cox_snell_r2 / nagelkerke_den
      } else {
        NA_real_
      }
      null_dev <- if (is.finite(loglik_null)) -2 * loglik_null else NA_real_
      residual_dev <- if (is.finite(loglik_full)) -2 * loglik_full else NA_real_
      df_resid <- if (is.finite(model_df) && is.finite(n_obs)) n_obs - model_df else NA_real_

      result_list$coefficients <- coefs
      result_list$model_stats <- list(
        aic = AIC(model),
        bic = BIC(model),
        log_likelihood = loglik_full,
        log_likelihood_null = loglik_null,
        null_deviance = null_dev,
        residual_deviance = residual_dev,
        resid_deviance = residual_dev,
        df_resid = df_resid,
        pseudo_r2_mcfadden = pseudo_r2,
        pseudo_r2_cox_snell = cox_snell_r2,
        pseudo_r2_nagelkerke = nagelkerke_r2,
        lr_statistic = lr_stat,
        lr_df = lr_df,
        lr_p_value = lr_p,
        n_levels = length(ordered_levels),
        n_observations = n_obs
      )

      publication_plot <- create_regression_publication_plot(
        model = model,
        coefficients_df = coefs,
        response_var = response_var,
        predictors = predictors,
        base_output_image = output_image,
        alpha_level = alpha_val,
        options = list(
          title = "Ordinal Logistic Regression Coefficients",
          subtitle = paste0("Outcome: ", response_var),
          x_label = sprintf("Log-odds estimate (%d%% CI)", selected_ci_percent),
          caption = sprintf("Predictor log-odds with %d%% confidence intervals; threshold terms omitted.", selected_ci_percent)
        )
      )
      result_list$regression_publication_plot_generated <- isTRUE(publication_plot$generated)
      if (isTRUE(publication_plot$generated) && !is.null(publication_plot$path)) {
        result_list$regression_publication_plot_path <- publication_plot$path
      } else if (!is.null(publication_plot$error)) {
        result_list$regression_publication_plot_error <- publication_plot$error
      }
    }

    cat(toJSON(result_list, auto_unbox = TRUE, na = "null", nan = "null", inf = "null"))
    quit(save = "no")
  }
