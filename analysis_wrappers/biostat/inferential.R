# Biostat process wrapper: inferential.
# This module runs in the shared analysis_wrapper.R process and uses its input, DEM, and result helpers.

  # INFERENTIAL STATISTICS MODE (all existing code below)
  
  # Check for Categorical-Categorical (Chi-Square) - BEFORE numeric conversion
  is_cat_response_chk <- is.character(data[[response_var]]) || is.factor(data[[response_var]])
  is_cat_group_chk <- is.character(data[[group_var]]) || is.factor(data[[group_var]])
  
  if (is_cat_response_chk && is_cat_group_chk && !is_factorial) {
        # CHI-SQUARE TEST OF INDEPENDENCE
        emit_progress(18, "Pass 1", "Build contingency table", "pending")
        result_list <- list()
        result_list$test_type <- "chi_squared"
        result_list$n_groups <- length(unique(data[[group_var]]))
        result_list$is_factorial <- FALSE
        result_list$mode <- "inferential"
        result_list$chi_square_adjustment <- chi_square_adjustment
        
        # Create contingency table
        tbl <- table(data[[group_var]], data[[response_var]])
        
        # Run Test with configurable continuity correction
        chisq_ctx <- run_chisq_with_adjustment(tbl, chi_square_adjustment)
        chisq_res <- chisq_ctx$result
        if (!is.null(chisq_res)) {
          emit_progress(72, "Pass 2", "Chi-square test", "non-parametric")
          # Calculate Cramer's V for effect size
          n_total <- sum(tbl)
          min_dim <- min(nrow(tbl) - 1, ncol(tbl) - 1)
          cramers_v <- sqrt(chisq_res$statistic / (n_total * min_dim))
          
          # Effect size interpretation
          es_label <- if (is.na(cramers_v)) "N/A" else if (cramers_v < 0.1) "Negligible" else if (cramers_v < 0.3) "Small" else if (cramers_v < 0.5) "Medium" else "Large"
          
          result_list$chisq <- list(
            statistic = as.numeric(chisq_res$statistic),
            p_value = as.numeric(chisq_res$p.value),
            df = as.numeric(chisq_res$parameter),
            cramers_v = as.numeric(cramers_v),
            effect_size_label = es_label,
            is_significant = (chisq_res$p.value < alpha_val),
            correction_option = chisq_ctx$correction_option,
            correction_applied = chisq_ctx$correction_applied,
            correction_label = chisq_ctx$correction_label,
            formatted_p = if (chisq_res$p.value < 0.001) "< .001" else sprintf("%.3f", chisq_res$p.value),
            message = sprintf("Chi-Square test: X2(%d) = %.2f, p = %s, V = %.2f (%s). %s", 
                              chisq_res$parameter, chisq_res$statistic, 
                              if (chisq_res$p.value < 0.001) "< .001" else sprintf("%.3f", chisq_res$p.value),
                              cramers_v, es_label, chisq_ctx$correction_label)
          )
        } else {
             result_list$chisq <- list(
               message = "Chi-Square test failed (check for empty cells or ensure valid factors)."
             )
        }

        emit_progress(100, "Pass Final", "Result finalized", "non-parametric")
        cat(toJSON(result_list, auto_unbox = TRUE, na = "null", nan = "null", inf = "null"))
        quit(save = "no")
  }

  # Convert variables to appropriate types for inferential analysis
  data[[group_var]] <- as.factor(data[[group_var]])
  if (is_factorial) {
    data[[group_var2]] <- as.factor(data[[group_var2]])
  }
  data[[response_var]] <- as.numeric(as.character(data[[response_var]]))
  data <- data[!is.na(data[[response_var]]), ]
  emit_progress(20, "Pass 1", "Shapiro-Wilk normality", "pending")
  
  # 1. Shapiro-Wilk Normality Test
  # Two-way between x between path: assess normality on ANOVA residuals.
  # Other paths: keep per-group/per-cell Shapiro checks.
  shapiro_list <- list()
  all_normal <- TRUE
  n_groups <- 0
  normality_scope <- "group_or_cell"
  normality_model_formula <- NULL
  residual_qq_plot_generated <- FALSE
  residual_qq_plot_path <- NULL
  residual_qq_plot_error <- NULL
  shapiro_group_qq_plot_generated <- FALSE
  shapiro_group_qq_plot_path <- NULL
  shapiro_group_qq_plot_error <- NULL

  if (is_factorial && factorial_design == "between") {
    normality_scope <- "anova_residuals"
    normality_model_formula <- paste(response_var, "~", group_var, "*", group_var2)
    lm_for_normality <- tryCatch({
      lm(as.formula(normality_model_formula), data = data)
    }, error = function(e) { NULL })

    residual_vals <- numeric(0)
    if (!is.null(lm_for_normality)) {
      residual_vals <- residuals(lm_for_normality)
      residual_vals <- residual_vals[is.finite(residual_vals)]
    }
    residual_n <- length(residual_vals)
    n_groups <- 1

    if (is.null(lm_for_normality) || residual_n < 3) {
      shapiro_list[["ANOVA residuals"]] <- list(
        n = residual_n,
        p_value = NA,
        formatted_p = "N/A",
        statistic = NA,
        is_normal = FALSE,
        message = if (is.null(lm_for_normality)) {
          "Could not fit two-way ANOVA model for residual normality check; using non-parametric path."
        } else {
          sprintf("ANOVA residual normality requires at least 3 residuals (current n = %d). Using non-parametric path.", residual_n)
        }
      )
      all_normal <- FALSE
    } else {
      shapiro_input <- residual_vals
      sampled_for_shapiro <- FALSE
      if (length(shapiro_input) > 5000) {
        set.seed(42)
        shapiro_input <- sample(shapiro_input, 5000)
        sampled_for_shapiro <- TRUE
      }

      test_res <- tryCatch({ shapiro.test(shapiro_input) }, error = function(e) { NULL })
      if (is.null(test_res)) {
        shapiro_list[["ANOVA residuals"]] <- list(
          n = residual_n,
          p_value = NA,
          formatted_p = "Err",
          statistic = NA,
          is_normal = FALSE,
          message = "Shapiro-Wilk failed on ANOVA residuals; using non-parametric path."
        )
        all_normal <- FALSE
      } else {
        p_val <- as.numeric(test_res$p.value)
        is_normal <- !is.na(p_val) && p_val >= alpha_val
        formatted_p <- fmt_p_value(p_val)
        shapiro_note <- if (sampled_for_shapiro) {
          sprintf(" (computed on a random subset of 5000 residuals from n=%d)", residual_n)
        } else {
          sprintf(" (n=%d)", residual_n)
        }
        msg <- if (is_normal) {
          sprintf("Shapiro-Wilk on ANOVA residuals gives p = %s (>= %.3f); residuals are approximately normal%s.", formatted_p, alpha_val, shapiro_note)
        } else {
          sprintf("Shapiro-Wilk on ANOVA residuals gives p = %s (< %.3f); residuals are not normal%s.", formatted_p, alpha_val, shapiro_note)
        }
        shapiro_list[["ANOVA residuals"]] <- list(
          n = residual_n,
          p_value = p_val,
          formatted_p = formatted_p,
          statistic = as.numeric(test_res$statistic),
          message = msg,
          is_normal = is_normal,
          sampled_for_shapiro = sampled_for_shapiro
        )
        all_normal <- is_normal
      }
    }

    qq_plot <- create_residual_qq_plot(
      residual_vals,
      output_image,
      sprintf("Residual Q-Q Plot: %s × %s ANOVA", group_var, group_var2)
    )
    residual_qq_plot_generated <- isTRUE(qq_plot$generated)
    if (isTRUE(qq_plot$generated) && !is.null(qq_plot$path)) {
      residual_qq_plot_path <- qq_plot$path
    } else if (!is.null(qq_plot$error)) {
      residual_qq_plot_error <- qq_plot$error
    }
  } else if (is_factorial && factorial_design %in% c("within", "mixed")) {
    normality_scope <- "rm_anova_residuals"
    n_groups <- 1
    residual_label <- "RM-ANOVA residuals"
    residual_vals <- numeric(0)

    if (is.null(subject_var) || !(subject_var %in% colnames(data))) {
      shapiro_list[[residual_label]] <- list(
        n = 0,
        p_value = NA,
        formatted_p = "N/A",
        statistic = NA,
        is_normal = FALSE,
        message = sprintf("Two-way %s ANOVA residual normality requires a Subject ID variable.", factorial_design)
      )
      all_normal <- FALSE
    } else {
      normality_data <- data[, c(subject_var, group_var, group_var2, response_var), drop = FALSE]
      normality_data$..SubjectID <- if (factorial_design == "mixed") {
        interaction(normality_data[[group_var]], normality_data[[subject_var]], drop = TRUE)
      } else {
        as.factor(normality_data[[subject_var]])
      }
      normality_data <- normality_data[!is.na(normality_data[[response_var]]), , drop = FALSE]
      normality_model_formula <- paste(response_var, "~", group_var, "*", group_var2, "+ ..SubjectID")

      lm_for_normality <- tryCatch({
        lm(as.formula(normality_model_formula), data = normality_data)
      }, error = function(e) { NULL })

      if (!is.null(lm_for_normality)) {
        residual_vals <- residuals(lm_for_normality)
        residual_vals <- residual_vals[is.finite(residual_vals)]
      }
      residual_n <- length(residual_vals)

      if (is.null(lm_for_normality) || residual_n < 3) {
        shapiro_list[[residual_label]] <- list(
          n = residual_n,
          p_value = NA,
          formatted_p = "N/A",
          statistic = NA,
          is_normal = FALSE,
          message = if (is.null(lm_for_normality)) {
            sprintf("Could not fit two-way %s ANOVA residual model for normality; using non-parametric path.", factorial_design)
          } else {
            sprintf("Residual normality requires at least 3 residuals (current n = %d); using non-parametric path.", residual_n)
          }
        )
        all_normal <- FALSE
      } else {
        shapiro_input <- residual_vals
        sampled_for_shapiro <- FALSE
        if (length(shapiro_input) > 5000) {
          set.seed(42)
          shapiro_input <- sample(shapiro_input, 5000)
          sampled_for_shapiro <- TRUE
        }

        test_res <- tryCatch({ shapiro.test(shapiro_input) }, error = function(e) { NULL })
        if (is.null(test_res)) {
          shapiro_list[[residual_label]] <- list(
            n = residual_n,
            p_value = NA,
            formatted_p = "Err",
            statistic = NA,
            is_normal = FALSE,
            message = sprintf("Shapiro-Wilk failed on two-way %s ANOVA residuals; using non-parametric path.", factorial_design)
          )
          all_normal <- FALSE
        } else {
          p_val <- as.numeric(test_res$p.value)
          is_normal <- !is.na(p_val) && p_val >= alpha_val
          formatted_p <- fmt_p_value(p_val)
          shapiro_note <- if (sampled_for_shapiro) {
            sprintf(" (computed on a random subset of 5000 residuals from n=%d)", residual_n)
          } else {
            sprintf(" (n=%d)", residual_n)
          }
          msg <- if (is_normal) {
            sprintf("Shapiro-Wilk on two-way %s ANOVA residuals gives p = %s (>= %.3f); residuals are approximately normal%s.", factorial_design, formatted_p, alpha_val, shapiro_note)
          } else {
            sprintf("Shapiro-Wilk on two-way %s ANOVA residuals gives p = %s (< %.3f); residuals are not normal%s.", factorial_design, formatted_p, alpha_val, shapiro_note)
          }
          shapiro_list[[residual_label]] <- list(
            n = residual_n,
            p_value = p_val,
            formatted_p = formatted_p,
            statistic = as.numeric(test_res$statistic),
            message = msg,
            is_normal = is_normal,
            sampled_for_shapiro = sampled_for_shapiro
          )
          all_normal <- is_normal
        }
      }
    }

    qq_plot <- create_residual_qq_plot(
      residual_vals,
      output_image,
      sprintf("Residual Q-Q Plot: Two-way %s ANOVA", factorial_design)
    )
    residual_qq_plot_generated <- isTRUE(qq_plot$generated)
    if (isTRUE(qq_plot$generated) && !is.null(qq_plot$path)) {
      residual_qq_plot_path <- qq_plot$path
    } else if (!is.null(qq_plot$error)) {
      residual_qq_plot_error <- qq_plot$error
    }
  } else {
    if (is_factorial) {
      groups <- split(data[[response_var]], interaction(data[[group_var]], data[[group_var2]], drop = TRUE))
    } else {
      groups <- split(data[[response_var]], data[[group_var]])
    }

    n_groups <- length(groups)
    for (grp_name in names(groups)) {
      group_data <- groups[[grp_name]]
      n <- length(group_data)

      if (n < 3) {
        shapiro_list[[grp_name]] <- list(
          n = n,
          p_value = NA,
          formatted_p = "N/A",
          statistic = NA,
          is_normal = FALSE,
          message = sprintf("%s: Too few obs (n=%d)", grp_name, n)
        )
        all_normal <- FALSE
        next
      }

      test_res <- tryCatch({ shapiro.test(group_data) }, error = function(e) { NULL })
      if (is.null(test_res)) {
        shapiro_list[[grp_name]] <- list(
          n = n,
          p_value = NA,
          formatted_p = "Err",
          statistic = NA,
          is_normal = FALSE,
          message = sprintf("%s: Test error", grp_name)
        )
        all_normal <- FALSE
      } else {
        p_val <- test_res$p.value
        is_normal <- (p_val >= alpha_val)
        formatted_p <- if (p_val < 0.0001) format(p_val, scientific = TRUE, digits = 4) else format(round(p_val, 4), nsmall = 4)

        msg <- if (is_normal) sprintf("The Shapiro-Wilk test result shows a p-value of %s, which is greater than alpha (%f). Therefore, the data is normally distributed.", formatted_p, alpha_val)
        else sprintf("The Shapiro-Wilk test result shows a p-value of %s, which is less than alpha (%f). Therefore, the data is NOT normally distributed.", formatted_p, alpha_val)

        shapiro_list[[grp_name]] <- list(
          n = n,
          p_value = p_val,
          formatted_p = formatted_p,
          statistic = as.numeric(test_res$statistic),
          message = msg,
          is_normal = is_normal
        )
        if (!is_normal) all_normal <- FALSE
      }
    }

    shapiro_group_qq_plot <- create_group_qq_plot(
      groups,
      output_image,
      if (is_factorial) {
        sprintf("Shapiro Q-Q Plot by Cell: %s × %s", group_var, group_var2)
      } else {
        sprintf("Shapiro Q-Q Plot by Group: %s", group_var)
      }
    )
    shapiro_group_qq_plot_generated <- isTRUE(shapiro_group_qq_plot$generated)
    if (isTRUE(shapiro_group_qq_plot$generated) && !is.null(shapiro_group_qq_plot$path)) {
      shapiro_group_qq_plot_path <- shapiro_group_qq_plot$path
    } else if (!is.null(shapiro_group_qq_plot$error)) {
      shapiro_group_qq_plot_error <- shapiro_group_qq_plot$error
    }
  }
  
  result_list <- list(
    mode = "inferential",
    shapiro = shapiro_list,
    all_normal = all_normal,
    n_groups = n_groups,
    normality_scope = normality_scope
  )
  if (!is.null(normality_model_formula)) {
    result_list$normality_model_formula <- normality_model_formula
  }
  result_list$residual_qq_plot_generated <- residual_qq_plot_generated
  if (!is.null(residual_qq_plot_path)) {
    result_list$residual_qq_plot_path <- residual_qq_plot_path
  } else if (!is.null(residual_qq_plot_error)) {
    result_list$residual_qq_plot_error <- residual_qq_plot_error
  }
  result_list$shapiro_group_qq_plot_generated <- shapiro_group_qq_plot_generated
  if (!is.null(shapiro_group_qq_plot_path)) {
    result_list$shapiro_group_qq_plot_path <- shapiro_group_qq_plot_path
  } else if (!is.null(shapiro_group_qq_plot_error)) {
    result_list$shapiro_group_qq_plot_error <- shapiro_group_qq_plot_error
  }
  emit_progress(40, "Pass 2", "Variance / sphericity checks", "pending")
  
  # 2. Homogeneity checks.
  # - Pure between-subject paths: check group/cell variance equality.
  # - Mixed factorial path: check variance equality for the between factor
  #   on subject-level means (independent units).
  run_homogeneity_check <- (!is_paired) || (is_factorial && factorial_design == "mixed")
  if (run_homogeneity_check) {
    if (is_factorial && factorial_design == "mixed") {
      mixed_homo_data <- NULL
      if (!is.null(subject_var) && (subject_var %in% colnames(data))) {
        mixed_homo_data <- tryCatch({
          aggregate(
            as.formula(paste(response_var, "~", subject_var, "+", group_var)),
            data = data,
            FUN = mean
          )
        }, error = function(e) { NULL })
      }

      if (!is.null(mixed_homo_data) && nrow(mixed_homo_data) > 0) {
        n_between_groups <- length(unique(mixed_homo_data[[group_var]]))
        if (n_between_groups == 2) {
          lev_res <- tryCatch({
            grp <- as.factor(mixed_homo_data[[group_var]])
            y <- mixed_homo_data[[response_var]]
            centers <- tapply(y, grp, median, na.rm = TRUE)
            z <- abs(y - centers[grp])
            lev_df <- data.frame(z = z, group = grp)
            summary(aov(z ~ group, data = lev_df))[[1]]
          }, error = function(e) { NULL })
          if (!is.null(lev_res)) {
            f_val <- as.numeric(lev_res[["F value"]][1])
            df1_val <- as.numeric(lev_res[["Df"]][1])
            df2_val <- as.numeric(lev_res[["Df"]][2])
            p_val_lev <- as.numeric(lev_res[["Pr(>F)"]][1])
            is_homogeneous <- (p_val_lev >= alpha_val)
            fmt_p_lev <- if (p_val_lev < 0.0001) format(p_val_lev, scientific = TRUE, digits = 4) else format(round(p_val_lev, 4), nsmall = 4)
            msg_lev <- if (is_homogeneous) {
              sprintf("Levene's p-value is %s (>= %f). Variances are homogeneous for the between-subject factor (%s) in the mixed design.", fmt_p_lev, alpha_val, group_var)
            } else {
              sprintf("Levene's p-value is %s (< %f). Variances are NOT homogeneous for the between-subject factor (%s) in the mixed design.", fmt_p_lev, alpha_val, group_var)
            }
            result_list$levene <- list(
              test_name = "Levene's Test",
              statistic = f_val,
              df1 = df1_val,
              df2 = df2_val,
              p_value = p_val_lev,
              formatted_p = fmt_p_lev,
              message = msg_lev,
              is_homogeneous = is_homogeneous,
              scope = "mixed_between_factor_subject_means"
            )
          }
        } else if (n_between_groups > 2) {
          bt_res <- tryCatch({
            bartlett.test(as.formula(paste(response_var, "~", group_var)), data = mixed_homo_data)
          }, error = function(e) { NULL })
          if (!is.null(bt_res)) {
            p_val_bt <- bt_res$p.value
            is_homogeneous <- (p_val_bt >= alpha_val)
            fmt_p_bt <- if (p_val_bt < 0.0001) format(p_val_bt, scientific = TRUE, digits = 4) else format(round(p_val_bt, 4), nsmall = 4)
            msg_bt <- if (is_homogeneous) {
              sprintf("Bartlett's p-value is %s (>= %f). Variances are homogeneous for the between-subject factor (%s) in the mixed design.", fmt_p_bt, alpha_val, group_var)
            } else {
              sprintf("Bartlett's p-value is %s (< %f). Variances are NOT homogeneous for the between-subject factor (%s) in the mixed design.", fmt_p_bt, alpha_val, group_var)
            }
            result_list$bartlett <- list(
              statistic = as.numeric(bt_res$statistic),
              df = as.numeric(bt_res$parameter),
              p_value = p_val_bt,
              formatted_p = fmt_p_bt,
              message = msg_bt,
              is_homogeneous = is_homogeneous,
              scope = "mixed_between_factor_subject_means"
            )
          }
        }
      }
    } else if (!is_factorial && n_groups >= 2) {
      if (n_groups == 2) {
        lev_res <- tryCatch({
          grp <- as.factor(data[[group_var]])
          y <- data[[response_var]]
          centers <- tapply(y, grp, median, na.rm = TRUE)
          z <- abs(y - centers[grp])
          lev_df <- data.frame(z = z, group = grp)
          summary(aov(z ~ group, data = lev_df))[[1]]
        }, error = function(e) { NULL })
        if (!is.null(lev_res)) {
          f_val <- as.numeric(lev_res[["F value"]][1])
          df1_val <- as.numeric(lev_res[["Df"]][1])
          df2_val <- as.numeric(lev_res[["Df"]][2])
          p_val_lev <- as.numeric(lev_res[["Pr(>F)"]][1])
          is_homogeneous <- (p_val_lev >= alpha_val)
          fmt_p_lev <- if (p_val_lev < 0.0001) format(p_val_lev, scientific = TRUE, digits = 4) else format(round(p_val_lev, 4), nsmall = 4)
          msg_lev <- if (is_homogeneous) sprintf("Levene's p-value is %s (>= %f). Variances are homogeneous.", fmt_p_lev, alpha_val)
          else sprintf("Levene's p-value is %s (< %f). Variances are NOT homogeneous.", fmt_p_lev, alpha_val)
          result_list$levene <- list(
            test_name = "Levene's Test",
            statistic = f_val,
            df1 = df1_val,
            df2 = df2_val,
            p_value = p_val_lev,
            formatted_p = fmt_p_lev,
            message = msg_lev,
            is_homogeneous = is_homogeneous
          )
        }
      } else if (n_groups > 2) {
        bt_res <- tryCatch({ bartlett.test(as.formula(paste(response_var, "~", group_var)), data = data) }, error = function(e) { NULL })
        if (!is.null(bt_res)) {
          p_val_bt <- bt_res$p.value
          is_homogeneous <- (p_val_bt >= alpha_val)
          fmt_p_bt <- if (p_val_bt < 0.0001) format(p_val_bt, scientific = TRUE, digits = 4) else format(round(p_val_bt, 4), nsmall = 4)
          msg_bt <- if (is_homogeneous) sprintf("Bartlett's p-value is %s (>= %f). Variances are homogeneous.", fmt_p_bt, alpha_val)
          else sprintf("Bartlett's p-value is %s (< %f). Variances are NOT homogeneous.", fmt_p_bt, alpha_val)
          result_list$bartlett <- list(statistic = as.numeric(bt_res$statistic), df = as.numeric(bt_res$parameter), p_value = p_val_bt, formatted_p = fmt_p_bt, message = msg_bt, is_homogeneous = is_homogeneous)
        }
      }
    } else if (is_factorial) {
      bt_res <- tryCatch({
        combo <- interaction(data[[group_var]], data[[group_var2]], drop = TRUE)
        bartlett.test(data[[response_var]] ~ combo)
      }, error = function(e) { NULL })
      if (!is.null(bt_res)) {
        p_val_bt <- bt_res$p.value
        is_homogeneous <- (p_val_bt >= alpha_val)
        fmt_p_bt <- if (p_val_bt < 0.0001) format(p_val_bt, scientific = TRUE, digits = 4) else format(round(p_val_bt, 4), nsmall = 4)
        msg_bt <- if (is_homogeneous) sprintf("Bartlett's p-value is %s (>= %f). Variances are homogeneous across factor combinations.", fmt_p_bt, alpha_val)
        else sprintf("Bartlett's p-value is %s (< %f). Variances are NOT homogeneous across factor combinations.", fmt_p_bt, alpha_val)
        result_list$bartlett <- list(statistic = as.numeric(bt_res$statistic), df = as.numeric(bt_res$parameter), p_value = p_val_bt, formatted_p = fmt_p_bt, message = msg_bt, is_homogeneous = is_homogeneous)
      }
    }
  }

  use_parametric_path <- all_normal
  emit_progress(60, "Pass 3", "Path selection", if (use_parametric_path) "parametric" else "non-parametric")

  # 2b. Sphericity checks for factorial repeated/mixed designs (Mauchly family).
  # Mauchly is only reported for parametric repeated-measures paths.
  if (use_parametric_path && is_factorial && factorial_design %in% c("within", "mixed")) {
    sphericity_checks_pre <- compute_factorial_sphericity_checks(
      data,
      factorial_design,
      subject_var,
      group_var,
      group_var2,
      response_var,
      alpha_val
    )
    if (length(sphericity_checks_pre) > 0) {
      result_list$sphericity_checks <- sphericity_checks_pre
      result_list$sphericity_messages <- lapply(sphericity_checks_pre, function(x) x$message)
      sph_plot <- create_sphericity_overview_plot(sphericity_checks_pre, output_image, alpha_val)
      result_list$sphericity_plot_generated <- isTRUE(sph_plot$generated)
      if (isTRUE(sph_plot$generated) && !is.null(sph_plot$path)) {
        result_list$sphericity_plot_path <- sph_plot$path
      } else if (!is.null(sph_plot$error)) {
        result_list$sphericity_plot_error <- sph_plot$error
      }
    }
  }

  if (use_parametric_path) {
    result_list$path_taken <- "parametric"
    
    # Check if variances are homogeneous (independent-group paths only)
    is_homogeneous <- if (!is.null(result_list$levene) && !is.null(result_list$levene$is_homogeneous)) result_list$levene$is_homogeneous else if (!is.null(result_list$bartlett) && !is.null(result_list$bartlett$is_homogeneous)) result_list$bartlett$is_homogeneous else TRUE
    
    # FACTORIAL DESIGN: Two-Way ANOVA
    if (is_factorial) {
      result_list$test_type <- "two-way-anova"
      result_list$is_factorial <- TRUE
      result_list$factor1 <- group_var
      result_list$factor2 <- group_var2

      anova_plot_error <- NULL
      tryCatch({
        if (!requireNamespace("ggplot2", quietly = TRUE)) {
          stop("Missing plotting package: ggplot2")
        }
        plot_df <- data
        plot_df[[group_var]] <- as.factor(plot_df[[group_var]])
        plot_df[[group_var2]] <- as.factor(plot_df[[group_var2]])
        factor2_levels <- levels(plot_df[[group_var2]])
        factor2_fill_values <- get_level_color_map(
          group_var2,
          factor2_levels,
          pick_cols(length(factor2_levels))
        )
        factor2_color_intensity <- get_custom_plot_intensity("anova_factorial_fill_intensity", 1)
        factor2_fill_values <- apply_intensity_to_color_map(factor2_fill_values, factor2_color_intensity)
        factorial_box_border_color <- get_custom_plot_color("anova_factorial_box_border_color", "#1f2937")
        factorial_outlier_color <- get_custom_plot_color("anova_factorial_outlier_color", "#f59e0b")

        output_image_anova <- gsub("\\.png$", "_anova.png", output_image)
        p_anova <- ggplot(plot_df, aes(x = .data[[group_var]], y = .data[[response_var]], fill = .data[[group_var2]])) +
          geom_boxplot(
            alpha = 0.78,
            color = factorial_box_border_color,
            outlier.colour = factorial_outlier_color,
            position = position_dodge(width = 0.85)
          ) +
          scale_fill_manual(values = factor2_fill_values, drop = FALSE) +
          labs(
            title = "Two-Way ANOVA Boxplot",
            x = group_var,
            y = response_var,
            fill = group_var2
          ) +
          theme_bw() +
          theme(
            panel.grid.major = element_blank(),
            panel.grid.minor = element_blank(),
            plot.title = element_text(face = "bold", size = 14),
            axis.title = element_text(face = "bold")
          )

        custom_ggsave(output_image_anova, plot = p_anova, width = 10.5, height = 8, dpi = 300, device = "png")
        result_list$anova_plot_generated <- TRUE
        result_list$anova_plot_path <- output_image_anova
      }, error = function(e) {
        call_text <- tryCatch(paste(deparse(conditionCall(e)), collapse = " "), error = function(err) "")
        anova_plot_error <<- paste0(e$message, if (nzchar(call_text)) paste0(" [", call_text, "]") else "")
      })
      if (!is.null(anova_plot_error)) {
        result_list$anova_plot_error <- anova_plot_error
      }
      
      if (factorial_design %in% c("within", "mixed")) {
        if (is.null(subject_var) || !(subject_var %in% colnames(data))) {
          stop(sprintf("Two-way %s ANOVA requires a Subject ID variable. Please select one in the UI.", factorial_design))
        }

        data[[subject_var]] <- as.factor(data[[subject_var]])

        fmt_p <- function(pv) {
          if (is.na(pv)) return("N/A")
          if (pv < 0.0001) return(format(pv, scientific = TRUE, digits = 4))
          format(round(pv, 4), nsmall = 4)
        }

        eta_label <- function(val) {
          if (is.na(val)) return("unknown")
          if (val < 0.01) return("negligible")
          if (val < 0.06) return("small")
          if (val < 0.14) return("medium")
          "large"
        }

        if (factorial_design == "mixed") {
          # Mixed ANOVA: 1 Between (group_var), 1 Within (group_var2)
          # Formula: response ~ Between * Within + Error(Subject / Within)
          formula_str <- paste(response_var, "~", group_var, "*", group_var2, "+ Error(", subject_var, "/", group_var2, ")")
        } else {
          # Two-way repeated-measures ANOVA: 2 Within
          formula_str <- paste(response_var, "~", group_var, "*", group_var2, "+ Error(", subject_var, "/(", group_var, "*", group_var2, "))")
        }

        rm_model <- aov(as.formula(formula_str), data = data)
        rm_summary <- summary(rm_model)
        anova_table_rows <- list()
        anova_row_idx <- 1
        for (nm in names(rm_summary)) {
          tbl <- rm_summary[[nm]][[1]]
          if (is.null(tbl) || nrow(tbl) == 0) next
          row_names <- trimws(rownames(tbl))
          for (i in seq_len(nrow(tbl))) {
            p_val_i <- if ("Pr(>F)" %in% colnames(tbl)) suppressWarnings(as.numeric(tbl[i, "Pr(>F)"])) else NA
            anova_table_rows[[anova_row_idx]] <- list(
              source = row_names[i],
              stratum = nm,
              df = if ("Df" %in% colnames(tbl)) suppressWarnings(as.numeric(tbl[i, "Df"])) else NA,
              sum_sq = if ("Sum Sq" %in% colnames(tbl)) suppressWarnings(as.numeric(tbl[i, "Sum Sq"])) else NA,
              mean_sq = if ("Mean Sq" %in% colnames(tbl)) suppressWarnings(as.numeric(tbl[i, "Mean Sq"])) else NA,
              statistic = if ("F value" %in% colnames(tbl)) suppressWarnings(as.numeric(tbl[i, "F value"])) else NA,
              p_value = p_val_i,
              formatted_p = if (!is.na(p_val_i)) fmt_p(p_val_i) else "N/A",
              is_residual = identical(tolower(row_names[i]), "residuals")
            )
            anova_row_idx <- anova_row_idx + 1
          }
        }
        if (length(anova_table_rows) > 0) {
          result_list$anova_table_rows <- anova_table_rows
        }

        extract_rm_term <- function(term_label, factor_name = NULL, is_interaction = FALSE) {
          found_tbl <- NULL
          term_idx <- NA
          res_idx <- NA
          for (nm in names(rm_summary)) {
            tbl <- rm_summary[[nm]][[1]]
            if (!is.null(tbl)) {
              row_names <- trimws(rownames(tbl))
              if (term_label %in% row_names) {
                found_tbl <- tbl
                term_idx <- which(row_names == term_label)[1]
                res_idx <- if ("Residuals" %in% row_names) which(row_names == "Residuals")[1] else NA
                break
              }
            }
          }
          if (is.null(found_tbl)) return(NULL)

          df_num <- as.numeric(found_tbl[term_idx, "Df"])
          df_den <- if (!is.na(res_idx)) as.numeric(found_tbl[res_idx, "Df"]) else NA
          f_val <- as.numeric(found_tbl[term_idx, "F value"])
          p_val <- as.numeric(found_tbl[term_idx, "Pr(>F)"])
          ss_effect <- as.numeric(found_tbl[term_idx, "Sum Sq"])
          ss_error <- if (!is.na(res_idx)) as.numeric(found_tbl[res_idx, "Sum Sq"]) else NA

          eta_sq <- if (!is.na(ss_effect) && !is.na(ss_error) && (ss_effect + ss_error) > 0) ss_effect / (ss_effect + ss_error) else NA
          if (is.na(eta_sq)) eta_sq <- 0

          eta_lbl <- eta_label(eta_sq)
          is_sig <- !is.na(p_val) && (p_val < alpha_val)
          fmt_p_val <- fmt_p(p_val)
          df_num_label <- if (is.na(df_num)) "NA" else as.character(round(df_num))
          df_den_label <- if (is.na(df_den)) "NA" else as.character(round(df_den))

          msg <- if (is_interaction) {
            if (is_sig) {
              sprintf("Interaction effect (%s × %s) is significant (F(%s,%s) = %.3f, p = %s, η² = %.3f). The effect of one factor depends on the level of the other.",
                      group_var, group_var2, df_num_label, df_den_label, f_val, fmt_p_val, eta_sq)
            } else {
              sprintf("Interaction effect (%s × %s) is NOT significant (F(%s,%s) = %.3f, p = %s, η² = %.3f). The factors act independently.",
                      group_var, group_var2, df_num_label, df_den_label, f_val, fmt_p_val, eta_sq)
            }
          } else {
            if (is_sig) {
              sprintf("Main effect of %s is significant (F(%s,%s) = %.3f, p = %s, η² = %.3f).",
                      factor_name, df_num_label, df_den_label, f_val, fmt_p_val, eta_sq)
            } else {
              sprintf("Main effect of %s is NOT significant (F(%s,%s) = %.3f, p = %s, η² = %.3f).",
                      factor_name, df_num_label, df_den_label, f_val, fmt_p_val, eta_sq)
            }
          }

          list(
            factor_name = factor_name,
            f_statistic = as.numeric(f_val),
            df_num = df_num,
            df_den = df_den,
            p_value = p_val,
            formatted_p = fmt_p_val,
            eta_squared = eta_sq,
            effect_size_label = eta_lbl,
            is_significant = is_sig,
            message = msg
          )
        }

        main_A <- extract_rm_term(group_var, factor_name = group_var, is_interaction = FALSE)
        main_B <- extract_rm_term(group_var2, factor_name = group_var2, is_interaction = FALSE)
        inter_term <- paste(group_var, group_var2, sep = ":")
        inter <- extract_rm_term(inter_term, factor_name = "Interaction", is_interaction = TRUE)

        apply_sphericity_to_effect <- function(effect_obj, sph_obj, effect_label) {
          if (is.null(effect_obj) || is.null(sph_obj) || !isTRUE(sph_obj$applicable)) return(effect_obj)
          effect_obj$sphericity <- sph_obj
          if (!is.na(sph_obj$p_final)) {
            effect_obj$p_value <- sph_obj$p_final
            effect_obj$formatted_p <- fmt_p(sph_obj$p_final)
            effect_obj$is_significant <- sph_obj$p_final < alpha_val
          }
          if (isTRUE(sph_obj$sphericity_violated)) {
            effect_obj$message <- paste0(effect_obj$message, " ", effect_label, ": ", sph_obj$message)
          }
          effect_obj
        }

        sphericity_checks <- list()
        if (factorial_design == "mixed") {
          sph_b <- compute_sphericity_profile(data, subject_var, group_var2, response_var, alpha_val)
          sphericity_checks[[group_var2]] <- sph_b
          main_B <- apply_sphericity_to_effect(main_B, sph_b, group_var2)
          inter <- apply_sphericity_to_effect(inter, sph_b, "Interaction")
        } else {
          data_a <- aggregate(as.formula(paste(response_var, "~", subject_var, "+", group_var)), data = data, FUN = mean)
          data_b <- aggregate(as.formula(paste(response_var, "~", subject_var, "+", group_var2)), data = data, FUN = mean)
          data_ab <- data[, c(subject_var, group_var, group_var2, response_var), drop = FALSE]
          data_ab$..AB <- interaction(data_ab[[group_var]], data_ab[[group_var2]], drop = TRUE, sep = ":")
          data_ab <- data_ab[, c(subject_var, "..AB", response_var), drop = FALSE]

          sph_a <- compute_sphericity_profile(data_a, subject_var, group_var, response_var, alpha_val)
          sph_b <- compute_sphericity_profile(data_b, subject_var, group_var2, response_var, alpha_val)
          sph_ab <- compute_sphericity_profile(data_ab, subject_var, "..AB", response_var, alpha_val)
          sphericity_checks[[group_var]] <- sph_a
          sphericity_checks[[group_var2]] <- sph_b
          sphericity_checks[[paste(group_var, group_var2, sep = ":")]] <- sph_ab

          main_A <- apply_sphericity_to_effect(main_A, sph_a, group_var)
          main_B <- apply_sphericity_to_effect(main_B, sph_b, group_var2)
          inter <- apply_sphericity_to_effect(inter, sph_ab, "Interaction")
        }

        if (length(sphericity_checks) > 0) {
          result_list$sphericity_checks <- sphericity_checks
          result_list$sphericity_messages <- lapply(sphericity_checks, function(x) x$message)
        }

        if (!is.null(main_A)) result_list$main_effect_A <- main_A
        if (!is.null(main_B)) result_list$main_effect_B <- main_B
        if (!is.null(inter)) result_list$interaction <- inter

        posthoc_rows <- list()
        add_posthoc <- function(rows) {
          if (!is.null(rows) && length(rows) > 0) {
            posthoc_rows <<- c(posthoc_rows, rows)
          }
        }
        run_factorial_posthoc <- has_significant_factorial_effect(main_A, main_B, inter)

        if (run_factorial_posthoc) {
          if (factorial_design == "mixed") {
            # Main effects
            add_posthoc(calc_pairwise_independent_tukey(data, group_var, response_var, group_var, alpha_val, "holm"))
            add_posthoc(calc_pairwise_paired_t(data, subject_var, group_var2, response_var, group_var2, alpha_val, "holm"))

            # Simple effects
            lvls_a <- levels(as.factor(data[[group_var]]))
            for (lvl in lvls_a) {
              sub_df <- data[data[[group_var]] == lvl, , drop = FALSE]
              add_posthoc(calc_pairwise_paired_t(sub_df, subject_var, group_var2, response_var, paste(group_var2, "|", paste0(group_var, "=", lvl)), alpha_val, "holm"))
            }
            lvls_b <- levels(as.factor(data[[group_var2]]))
            for (lvl in lvls_b) {
              sub_df <- data[data[[group_var2]] == lvl, , drop = FALSE]
              add_posthoc(calc_pairwise_independent_tukey(sub_df, group_var, response_var, paste(group_var, "|", paste0(group_var2, "=", lvl)), alpha_val, "holm"))
            }
          } else {
            # Main effects
            add_posthoc(calc_pairwise_paired_t(data, subject_var, group_var, response_var, group_var, alpha_val, "holm"))
            add_posthoc(calc_pairwise_paired_t(data, subject_var, group_var2, response_var, group_var2, alpha_val, "holm"))

            # Simple effects
            lvls_b <- levels(as.factor(data[[group_var2]]))
            for (lvl in lvls_b) {
              sub_df <- data[data[[group_var2]] == lvl, , drop = FALSE]
              add_posthoc(calc_pairwise_paired_t(sub_df, subject_var, group_var, response_var, paste(group_var, "|", paste0(group_var2, "=", lvl)), alpha_val, "holm"))
            }
            lvls_a <- levels(as.factor(data[[group_var]]))
            for (lvl in lvls_a) {
              sub_df <- data[data[[group_var]] == lvl, , drop = FALSE]
              add_posthoc(calc_pairwise_paired_t(sub_df, subject_var, group_var2, response_var, paste(group_var2, "|", paste0(group_var, "=", lvl)), alpha_val, "holm"))
            }
          }
          result_list$posthoc_strategy <- "Effect-aware mode: post-hoc contrasts computed only after significant factorial effects."
          if (length(posthoc_rows) > 0) {
            result_list$holm_posthoc <- posthoc_rows
          }
        } else {
          result_list$posthoc_skipped_reason <- "No significant factorial effect detected; post-hoc contrasts were skipped."
        }

        result_list$is_paired_factorial <- TRUE
        result_list$factorial_design_type <- factorial_design
      } else if (!is_homogeneous) {
        # Robust two-way ANOVA for unequal variances (HC3)
        if (!isTRUE(load_or_install_system_package("sandwich"))) {
          stop("sandwich package is required for robust two-way ANOVA.")
        }

        formula_str <- paste(response_var, "~", group_var, "*", group_var2)
        lm_model <- lm(as.formula(formula_str), data = data)
        mm <- model.matrix(lm_model)
        assign_vec <- attr(mm, "assign")
        term_labels <- attr(terms(lm_model), "term.labels")
        beta <- coef(lm_model)
        df_resid <- df.residual(lm_model)
        V <- sandwich::vcovHC(lm_model, type = "HC3")

        fmt_p <- function(pv) {
          if (is.na(pv)) return("N/A")
          if (pv < 0.0001) return(format(pv, scientific = TRUE, digits = 4))
          format(round(pv, 4), nsmall = 4)
        }

        eta_label <- function(val) {
          if (is.na(val)) return("unknown")
          if (val < 0.01) return("negligible")
          if (val < 0.06) return("small")
          if (val < 0.14) return("medium")
          "large"
        }

        robust_term <- function(term_label, factor_name, is_interaction = FALSE) {
          term_idx <- match(term_label, term_labels)
          if (is.na(term_idx)) return(NULL)
          cols <- which(assign_vec == term_idx)
          if (length(cols) == 0) return(NULL)
          L <- diag(length(beta))[cols, , drop = FALSE]

          wald <- tryCatch({
            lb <- L %*% beta
            Vc <- L %*% V %*% t(L)
            as.numeric(t(lb) %*% solve(Vc, lb))
          }, error = function(e) NA)

          df1 <- length(cols)
          f_val <- if (!is.na(wald)) wald / df1 else NA
          p_val <- if (!is.na(f_val) && !is.na(df_resid) && df_resid > 0) pf(f_val, df1, df_resid, lower.tail = FALSE) else NA
          eta_sq <- if (!is.na(f_val) && !is.na(df_resid)) (f_val * df1) / (f_val * df1 + df_resid) else NA
          eta_lbl <- eta_label(eta_sq)
          is_sig <- !is.na(p_val) && (p_val < alpha_val)
          fmt_p_val <- fmt_p(p_val)

          msg <- if (is_interaction) {
            if (is_sig) {
              sprintf("Robust two-way ANOVA (HC3): Interaction effect (%s × %s) is significant (F(%d,%d) = %.3f, p = %s, η² = %.3f).",
                      group_var, group_var2, df1, df_resid, f_val, fmt_p_val, eta_sq)
            } else {
              sprintf("Robust two-way ANOVA (HC3): Interaction effect (%s × %s) is NOT significant (F(%d,%d) = %.3f, p = %s, η² = %.3f).",
                      group_var, group_var2, df1, df_resid, f_val, fmt_p_val, eta_sq)
            }
          } else {
            if (is_sig) {
              sprintf("Robust two-way ANOVA (HC3): Main effect of %s is significant (F(%d,%d) = %.3f, p = %s, η² = %.3f).",
                      factor_name, df1, df_resid, f_val, fmt_p_val, eta_sq)
            } else {
              sprintf("Robust two-way ANOVA (HC3): Main effect of %s is NOT significant (F(%d,%d) = %.3f, p = %s, η² = %.3f).",
                      factor_name, df1, df_resid, f_val, fmt_p_val, eta_sq)
            }
          }

          list(
            factor_name = factor_name,
            f_statistic = as.numeric(f_val),
            df_num = df1,
            df_den = df_resid,
            p_value = p_val,
            formatted_p = fmt_p_val,
            eta_squared = eta_sq,
            effect_size_label = eta_lbl,
            is_significant = is_sig,
            message = msg
          )
        }

        main_A <- robust_term(group_var, factor_name = group_var, is_interaction = FALSE)
        main_B <- robust_term(group_var2, factor_name = group_var2, is_interaction = FALSE)
        inter_term <- paste(group_var, group_var2, sep = ":")
        inter <- robust_term(inter_term, factor_name = "Interaction", is_interaction = TRUE)

        if (!is.null(main_A)) result_list$main_effect_A <- main_A
        if (!is.null(main_B)) result_list$main_effect_B <- main_B
        if (!is.null(inter)) result_list$interaction <- inter

        result_list$anova_robust <- TRUE
        result_list$robust_method <- "HC3"
        result_list$anova_table_rows <- Filter(Negate(is.null), list(
          if (!is.null(main_A)) list(
            source = as.character(group_var),
            df = as.numeric(main_A$df_num),
            sum_sq = NA,
            mean_sq = NA,
            statistic = as.numeric(main_A$f_statistic),
            p_value = as.numeric(main_A$p_value),
            formatted_p = main_A$formatted_p,
            is_residual = FALSE
          ) else NULL,
          if (!is.null(main_B)) list(
            source = as.character(group_var2),
            df = as.numeric(main_B$df_num),
            sum_sq = NA,
            mean_sq = NA,
            statistic = as.numeric(main_B$f_statistic),
            p_value = as.numeric(main_B$p_value),
            formatted_p = main_B$formatted_p,
            is_residual = FALSE
          ) else NULL,
          if (!is.null(inter)) list(
            source = paste(group_var, group_var2, sep = ":"),
            df = as.numeric(inter$df_num),
            sum_sq = NA,
            mean_sq = NA,
            statistic = as.numeric(inter$f_statistic),
            p_value = as.numeric(inter$p_value),
            formatted_p = inter$formatted_p,
            is_residual = FALSE
          ) else NULL,
          list(
            source = "Residuals",
            df = as.numeric(df_resid),
            sum_sq = NA,
            mean_sq = NA,
            statistic = NA,
            p_value = NA,
            formatted_p = "N/A",
            is_residual = TRUE
          )
        ))

        # Games-Howell post-hoc for two-way (main effects + simple effects)
        calc_games_howell <- function(values, groups, term_label) {
          groups <- as.factor(groups)
          group_levels <- levels(groups)
          n_groups <- length(group_levels)
          if (n_groups < 2) return(list())
          results <- list()
          idx <- 1
          for (i in 1:(n_groups - 1)) {
            for (j in (i + 1):n_groups) {
              g1 <- group_levels[i]
              g2 <- group_levels[j]
              x1 <- values[groups == g1]
              x2 <- values[groups == g2]
              n1 <- length(x1)
              n2 <- length(x2)
              if (n1 < 2 || n2 < 2) next
              m1 <- mean(x1, na.rm = TRUE)
              m2 <- mean(x2, na.rm = TRUE)
              v1 <- var(x1, na.rm = TRUE)
              v2 <- var(x2, na.rm = TRUE)
              diff <- m1 - m2
              se <- sqrt(v1/n1 + v2/n2)
              t_stat <- diff / se
              df <- (v1/n1 + v2/n2)^2 / ((v1/n1)^2/(n1-1) + (v2/n2)^2/(n2-1))
              p_val <- 2 * pt(-abs(t_stat), df)
              n_comparisons <- n_groups * (n_groups - 1) / 2
              p_adj <- pmin(1, p_val * n_comparisons)
              q_crit <- qtukey(1 - alpha_val, n_groups, df) / sqrt(2)
              ci_half <- q_crit * se
              results[[idx]] <- list(
                term = term_label,
                comparison = paste(g1, "-", g2),
                diff = diff,
                se = se,
                t_stat = t_stat,
                df = df,
                lwr = diff - ci_half,
                upr = diff + ci_half,
                p_adj = p_adj,
                formatted_p = fmt_p(p_adj),
                is_significant = (!is.na(p_adj) && p_adj < alpha_val)
              )
              idx <- idx + 1
            }
          }
          if (inferential_significant_only) {
            results <- Filter(function(x) isTRUE(x$is_significant), results)
          }
          results
        }

        run_factorial_posthoc <- has_significant_factorial_effect(main_A, main_B, inter)
        if (run_factorial_posthoc) {
          gh_results <- list()
          gh_results <- c(gh_results, calc_games_howell(data[[response_var]], data[[group_var]], group_var))
          gh_results <- c(gh_results, calc_games_howell(data[[response_var]], data[[group_var2]], group_var2))
          lvls_b <- levels(as.factor(data[[group_var2]]))
          for (lvl in lvls_b) {
            idx <- data[[group_var2]] == lvl
            gh_results <- c(gh_results, calc_games_howell(
              data[[response_var]][idx],
              data[[group_var]][idx],
              paste(group_var, "|", paste0(group_var2, "=", lvl))
            ))
          }
          lvls_a <- levels(as.factor(data[[group_var]]))
          for (lvl in lvls_a) {
            idx <- data[[group_var]] == lvl
            gh_results <- c(gh_results, calc_games_howell(
              data[[response_var]][idx],
              data[[group_var2]][idx],
              paste(group_var2, "|", paste0(group_var, "=", lvl))
            ))
          }
          result_list$posthoc_strategy <- "Effect-aware mode: Games-Howell contrasts computed only after significant factorial effects."
          if (length(gh_results) > 0) result_list$games_howell <- gh_results
        } else {
          result_list$posthoc_skipped_reason <- "No significant factorial effect detected; Games-Howell post-hoc contrasts were skipped."
        }
      } else {
        # Build formula: response ~ factor1 * factor2 (includes interaction)
        formula_str <- paste(response_var, "~", group_var, "*", group_var2)
        anova_model <- aov(as.formula(formula_str), data = data)
        anova_summary <- summary(anova_model)[[1]]
        
        # Calculate total sum of squares for effect sizes
        ss_total <- sum(anova_summary[["Sum Sq"]])
        
        # Extract main effect for Factor 1
        factor1_row <- 1
        ss_factor1 <- anova_summary[["Sum Sq"]][factor1_row]
        f_factor1 <- anova_summary[["F value"]][factor1_row]
        p_factor1 <- anova_summary[["Pr(>F)"]][factor1_row]
        df_factor1 <- anova_summary[["Df"]][factor1_row]
        eta_sq_factor1 <- ss_factor1 / ss_total
        is_sig_factor1 <- (p_factor1 < alpha_val)
        fmt_p_factor1 <- if (p_factor1 < 0.0001) format(p_factor1, scientific = TRUE, digits = 4) else format(round(p_factor1, 4), nsmall = 4)
        
        msg_factor1 <- if (is_sig_factor1) {
          sprintf("Main effect of %s is significant (F(%d,%d) = %.3f, p = %s, η² = %.3f)", 
                  group_var, df_factor1, anova_summary[["Df"]][4], f_factor1, fmt_p_factor1, eta_sq_factor1)
        } else {
          sprintf("Main effect of %s is NOT significant (F(%d,%d) = %.3f, p = %s, η² = %.3f)", 
                  group_var, df_factor1, anova_summary[["Df"]][4], f_factor1, fmt_p_factor1, eta_sq_factor1)
        }
        
        result_list$main_effect_A <- list(
          factor_name = group_var,
          f_statistic = as.numeric(f_factor1),
          df_num = df_factor1,
          df_den = anova_summary[["Df"]][4],
          p_value = p_factor1,
          formatted_p = fmt_p_factor1,
          eta_squared = eta_sq_factor1,
          is_significant = is_sig_factor1,
          message = msg_factor1
        )
        
        # Extract main effect for Factor 2
        factor2_row <- 2
        ss_factor2 <- anova_summary[["Sum Sq"]][factor2_row]
        f_factor2 <- anova_summary[["F value"]][factor2_row]
        p_factor2 <- anova_summary[["Pr(>F)"]][factor2_row]
        df_factor2 <- anova_summary[["Df"]][factor2_row]
        eta_sq_factor2 <- ss_factor2 / ss_total
        is_sig_factor2 <- (p_factor2 < alpha_val)
        fmt_p_factor2 <- if (p_factor2 < 0.0001) format(p_factor2, scientific = TRUE, digits = 4) else format(round(p_factor2, 4), nsmall = 4)
        
        msg_factor2 <- if (is_sig_factor2) {
          sprintf("Main effect of %s is significant (F(%d,%d) = %.3f, p = %s, η² = %.3f)", 
                  group_var2, df_factor2, anova_summary[["Df"]][4], f_factor2, fmt_p_factor2, eta_sq_factor2)
        } else {
          sprintf("Main effect of %s is NOT significant (F(%d,%d) = %.3f, p = %s, η² = %.3f)", 
                  group_var2, df_factor2, anova_summary[["Df"]][4], f_factor2, fmt_p_factor2, eta_sq_factor2)
        }
        
        result_list$main_effect_B <- list(
          factor_name = group_var2,
          f_statistic = as.numeric(f_factor2),
          df_num = df_factor2,
          df_den = anova_summary[["Df"]][4],
          p_value = p_factor2,
          formatted_p = fmt_p_factor2,
          eta_squared = eta_sq_factor2,
          is_significant = is_sig_factor2,
          message = msg_factor2
        )
        
        # Extract interaction effect
        interaction_row <- 3
        ss_interaction <- anova_summary[["Sum Sq"]][interaction_row]
        f_interaction <- anova_summary[["F value"]][interaction_row]
        p_interaction <- anova_summary[["Pr(>F)"]][interaction_row]
        df_interaction <- anova_summary[["Df"]][interaction_row]
        eta_sq_interaction <- ss_interaction / ss_total
        is_sig_interaction <- (p_interaction < alpha_val)
        fmt_p_interaction <- if (p_interaction < 0.0001) format(p_interaction, scientific = TRUE, digits = 4) else format(round(p_interaction, 4), nsmall = 4)
        
        msg_interaction <- if (is_sig_interaction) {
          sprintf("Interaction effect (%s × %s) is significant (F(%d,%d) = %.3f, p = %s, η² = %.3f). The effect of one factor depends on the level of the other.", 
                  group_var, group_var2, df_interaction, anova_summary[["Df"]][4], f_interaction, fmt_p_interaction, eta_sq_interaction)
        } else {
          sprintf("Interaction effect (%s × %s) is NOT significant (F(%d,%d) = %.3f, p = %s, η² = %.3f). The factors act independently.", 
                  group_var, group_var2, df_interaction, anova_summary[["Df"]][4], f_interaction, fmt_p_interaction, eta_sq_interaction)
        }
        
        result_list$interaction <- list(
          f_statistic = as.numeric(f_interaction),
          df_num = df_interaction,
          df_den = anova_summary[["Df"]][4],
          p_value = p_interaction,
          formatted_p = fmt_p_interaction,
          eta_squared = eta_sq_interaction,
          is_significant = is_sig_interaction,
          message = msg_interaction
        )
        table_row_names <- rownames(anova_summary)
        anova_table_rows <- lapply(seq_len(nrow(anova_summary)), function(i) {
          source_name <- trimws(table_row_names[i])
          p_raw <- suppressWarnings(as.numeric(anova_summary[["Pr(>F)"]][i]))
          list(
            source = source_name,
            df = suppressWarnings(as.numeric(anova_summary[["Df"]][i])),
            sum_sq = suppressWarnings(as.numeric(anova_summary[["Sum Sq"]][i])),
            mean_sq = suppressWarnings(as.numeric(anova_summary[["Mean Sq"]][i])),
            statistic = suppressWarnings(as.numeric(anova_summary[["F value"]][i])),
            p_value = p_raw,
            formatted_p = if (!is.na(p_raw)) fmt_p_value(p_raw) else "N/A",
            is_residual = identical(tolower(source_name), "residuals")
          )
        })
        if (length(anova_table_rows) > 0) {
          result_list$anova_table_rows <- anova_table_rows
        }

        # Tukey HSD post-hoc for two-way (main effects + simple effects)
        tukey_list <- list()
        idx <- 1
        add_tukey_rows <- function(term_df, term_label) {
          if (is.null(term_df) || nrow(term_df) == 0) return()
          term_df$comparison <- rownames(term_df)
          for (i in 1:nrow(term_df)) {
            p_adj_val <- term_df$`p adj`[i]
            tukey_list[[idx]] <<- list(
              term = term_label,
              comparison = term_df$comparison[i],
              diff = as.numeric(term_df$diff[i]),
              lwr = as.numeric(term_df$lwr[i]),
              upr = as.numeric(term_df$upr[i]),
              p_adj = p_adj_val,
              formatted_p = if (p_adj_val < 0.0001) format(p_adj_val, scientific = TRUE, digits = 4) else format(round(p_adj_val, 4), nsmall = 4),
              is_significant = (p_adj_val < alpha_val)
            )
            idx <<- idx + 1
          }
        }

        run_factorial_posthoc <- has_significant_factorial_effect(
          result_list$main_effect_A,
          result_list$main_effect_B,
          result_list$interaction
        )
        tukey_conf_level <- resolve_conf_level_from_alpha(alpha_val)
        if (run_factorial_posthoc) {
          tukey_res_a <- TukeyHSD(anova_model, which = group_var, conf.level = tukey_conf_level)
          add_tukey_rows(as.data.frame(tukey_res_a[[group_var]]), group_var)
          tukey_res_b <- TukeyHSD(anova_model, which = group_var2, conf.level = tukey_conf_level)
          add_tukey_rows(as.data.frame(tukey_res_b[[group_var2]]), group_var2)
          lvls_b <- levels(as.factor(data[[group_var2]]))
          for (lvl in lvls_b) {
            subset_data <- data[data[[group_var2]] == lvl, , drop = FALSE]
            if (length(unique(subset_data[[group_var]])) < 2) next
            sub_aov <- aov(as.formula(paste(response_var, "~", group_var)), data = subset_data)
            sub_tukey <- TukeyHSD(sub_aov, which = group_var, conf.level = tukey_conf_level)
            add_tukey_rows(as.data.frame(sub_tukey[[group_var]]), paste(group_var, "|", paste0(group_var2, "=", lvl)))
          }
          lvls_a <- levels(as.factor(data[[group_var]]))
          for (lvl in lvls_a) {
            subset_data <- data[data[[group_var]] == lvl, , drop = FALSE]
            if (length(unique(subset_data[[group_var2]])) < 2) next
            sub_aov <- aov(as.formula(paste(response_var, "~", group_var2)), data = subset_data)
            sub_tukey <- TukeyHSD(sub_aov, which = group_var2, conf.level = tukey_conf_level)
            add_tukey_rows(as.data.frame(sub_tukey[[group_var2]]), paste(group_var2, "|", paste0(group_var, "=", lvl)))
          }
          result_list$posthoc_strategy <- "Effect-aware mode: Tukey contrasts computed only after significant factorial effects."
          if (inferential_significant_only) {
            tukey_list <- Filter(function(x) isTRUE(x$is_significant), tukey_list)
          }
          if (length(tukey_list) > 0) result_list$tukey <- tukey_list
        } else {
          result_list$posthoc_skipped_reason <- "No significant factorial effect detected; Tukey post-hoc contrasts were skipped."
        }
      }

      # Generate interaction plot
      tryCatch({
        if (!requireNamespace("ggplot2", quietly = TRUE)) {
          stop("ggplot2 package required for interaction plot")
        }
        library(ggplot2)

        factor1_levels <- levels(as.factor(data[[group_var]]))
        factor2_levels <- levels(as.factor(data[[group_var2]]))

        # Calculate cell means and selected CI for each Factor A x Factor B combination.
        interaction_data <- aggregate(
          data[[response_var]],
          by = list(factor1 = data[[group_var]], factor2 = data[[group_var2]]),
          FUN = function(x) c(
            mean = mean(x, na.rm = TRUE),
            sd = stats::sd(x, na.rm = TRUE),
            n = sum(!is.na(x))
          )
        )

        means_df <- data.frame(
          factor1 = interaction_data$factor1,
          factor2 = interaction_data$factor2,
          mean = as.numeric(interaction_data$x[, "mean"]),
          sd = as.numeric(interaction_data$x[, "sd"]),
          n = as.numeric(interaction_data$x[, "n"]),
          stringsAsFactors = FALSE
        )
        means_df$factor1 <- factor(means_df$factor1, levels = factor1_levels)
        means_df$factor2 <- factor(means_df$factor2, levels = factor2_levels)
        means_df$factor1_index <- as.numeric(means_df$factor1)
        means_df$se <- ifelse(means_df$n > 0, means_df$sd / sqrt(means_df$n), NA_real_)
        means_df$ci_half <- ifelse(means_df$n > 1, stats::qt(selected_ci_prob, df = means_df$n - 1) * means_df$se, NA_real_)
        means_df$ci_half[!is.finite(means_df$ci_half)] <- 0
        means_df$ymin <- means_df$mean - means_df$ci_half
        means_df$ymax <- means_df$mean + means_df$ci_half

        col_values <- get_level_color_map(
          group_var2,
          factor2_levels,
          pick_cols(length(factor2_levels))
        )
        shape_palette <- c(16, 15, 17, 18, 8, 3, 4, 7)
        shape_values <- setNames(shape_palette[seq_along(factor2_levels)], factor2_levels)
        line_palette <- c("solid", "dashed", "dotdash", "twodash", "longdash")
        line_values <- setNames(rep(line_palette, length.out = length(factor2_levels)), factor2_levels)

        y_bounds <- range(c(means_df$ymin, means_df$ymax), na.rm = TRUE)
        if (!all(is.finite(y_bounds))) y_bounds <- range(means_df$mean, na.rm = TRUE)
        y_span <- y_bounds[2] - y_bounds[1]
        if (!is.finite(y_span) || y_span <= 0) y_span <- max(abs(y_bounds), na.rm = TRUE)
        if (!is.finite(y_span) || y_span <= 0) y_span <- 1
        bracket_step <- y_span * 0.08
        if (!is.finite(bracket_step) || bracket_step <= 0) bracket_step <- 0.3

        p_to_stars <- function(p) {
          if (!is.finite(p)) return("ns")
          if (p >= alpha_val) return("ns")
          if (p < 0.001) return("***")
          if (p < 0.01) return("**")
          "*"
        }

        sig_annotations <- data.frame(
          xstart = numeric(0),
          xend = numeric(0),
          y = numeric(0),
          label = character(0),
          stringsAsFactors = FALSE
        )

        # Reuse post-hoc simple-effect p-values when available so stars match the reported table.
        extract_simple_effect_p <- function(level_value) {
          term_key <- paste(group_var, "|", paste0(group_var2, "=", as.character(level_value)))
          candidate_sets <- list(
            result_list$tukey,
            result_list$games_howell,
            result_list$holm_posthoc,
            result_list$dunn,
            result_list$art_posthoc
          )
          for (set_rows in candidate_sets) {
            if (is.null(set_rows) || length(set_rows) == 0) next
            matched <- Filter(function(row) {
              !is.null(row$term) && as.character(row$term) == term_key
            }, set_rows)
            if (length(matched) == 0) next

            p_candidates <- suppressWarnings(as.numeric(sapply(matched, function(row) {
              if (!is.null(row$p_adj)) return(row$p_adj)
              if (!is.null(row$p_value)) return(row$p_value)
              NA_real_
            })))
            p_candidates <- p_candidates[is.finite(p_candidates)]
            if (length(p_candidates) > 0) return(min(p_candidates, na.rm = TRUE))
          }
          NA_real_
        }

        # Add simple-effects significance brackets for the common 2 x K case.
        if (length(factor1_levels) == 2 && length(factor2_levels) >= 1) {
          ann_idx <- 1
          for (lvl in factor2_levels) {
            sub <- data[
              data[[group_var2]] == lvl &
              !is.na(data[[group_var]]) &
              !is.na(data[[response_var]]),
              ,
              drop = FALSE
            ]
            sub_levels <- unique(as.character(sub[[group_var]]))
            if (!all(factor1_levels %in% sub_levels)) next

            x_a <- sub[[response_var]][sub[[group_var]] == factor1_levels[1]]
            x_b <- sub[[response_var]][sub[[group_var]] == factor1_levels[2]]
            if (length(x_a) < 2 || length(x_b) < 2) next

            p_simple <- extract_simple_effect_p(lvl)
            if (!is.finite(p_simple)) {
              p_simple <- tryCatch(
                stats::t.test(x_a, x_b, var.equal = FALSE)$p.value,
                error = function(e) NA_real_
              )
            }
            stars <- p_to_stars(p_simple)
            if (stars == "ns") next

            local_top <- max(means_df$ymax[means_df$factor2 == lvl], na.rm = TRUE)
            if (!is.finite(local_top)) local_top <- max(means_df$mean, na.rm = TRUE)
            y_loc <- local_top + bracket_step * ann_idx

            sig_annotations <- rbind(
              sig_annotations,
              data.frame(
                xstart = 1,
                xend = 2,
                y = y_loc,
                label = stars,
                stringsAsFactors = FALSE
              )
            )
            ann_idx <- ann_idx + 1
          }
        }

        annotation_top <- if (nrow(sig_annotations) > 0) {
          max(sig_annotations$y + bracket_step * 0.35, na.rm = TRUE)
        } else {
          max(means_df$ymax, na.rm = TRUE)
        }

        interaction_plot_path <- gsub("\\.png$", "_interaction.png", output_image)

        p <- ggplot(
          means_df,
          aes(
            x = factor1_index,
            y = mean,
            color = factor2,
            linetype = factor2,
            shape = factor2,
            group = factor2
          )
        ) +
          geom_line(linewidth = 1.2, alpha = 0.95) +
          geom_point(size = 3.8, stroke = 0.5) +
          geom_errorbar(aes(ymin = ymin, ymax = ymax), width = 0.08, linewidth = 0.85, alpha = 0.9) +
          scale_x_continuous(
            breaks = seq_along(factor1_levels),
            labels = factor1_levels,
            expand = expansion(mult = c(0.08, 0.08))
          ) +
          scale_color_manual(values = col_values, drop = FALSE) +
          scale_shape_manual(values = shape_values, drop = FALSE) +
          scale_linetype_manual(values = line_values, drop = FALSE) +
          expand_limits(y = annotation_top + bracket_step * 0.35) +
          labs(
            title = sprintf("Interaction Plot of %s and %s on %s", group_var, group_var2, response_var),
            subtitle = sprintf("Cell means with %d%% confidence intervals", selected_ci_percent),
            x = group_var,
            y = sprintf("Mean %s", response_var),
            color = paste(group_var2, "levels"),
            shape = paste(group_var2, "levels"),
            linetype = paste(group_var2, "levels"),
            caption = sprintf("Error bars represent %d%% confidence intervals.", selected_ci_percent)
          ) +
          theme_classic(base_size = 15) +
          theme(
            plot.title = element_text(face = "bold", size = 22, hjust = 0.5),
            plot.subtitle = element_text(size = 12, hjust = 0.5, margin = margin(b = 8)),
            axis.title = element_text(face = "bold", size = 16),
            axis.text = element_text(size = 13, color = "#1a1a1a"),
            axis.line = element_line(linewidth = 0.6, color = "#2a2a2a"),
            legend.position = "top",
            legend.direction = "vertical",
            legend.title = element_text(face = "bold", size = 12),
            legend.text = element_text(size = 12),
            legend.key.width = grid::unit(1.4, "cm"),
            panel.grid.major.y = element_line(color = "#d6d6d6", linewidth = 0.35),
            panel.grid.minor = element_blank(),
            plot.caption = element_text(size = 10, hjust = 1),
            plot.margin = margin(10, 14, 12, 12)
          ) +
          guides(
            color = guide_legend(
              override.aes = list(
                linetype = unname(line_values),
                shape = unname(shape_values),
                linewidth = 1.2,
                size = 4
              )
            ),
            linetype = "none",
            shape = "none"
          )

        if (nrow(sig_annotations) > 0) {
          p <- p +
            geom_segment(
              data = sig_annotations,
              aes(x = xstart, xend = xend, y = y, yend = y),
              inherit.aes = FALSE,
              linewidth = 0.8,
              color = "#333333"
            ) +
            geom_text(
              data = sig_annotations,
              aes(x = (xstart + xend) / 2, y = y + bracket_step * 0.15, label = label),
              inherit.aes = FALSE,
              size = 7,
              fontface = "bold",
              color = "#1f1f1f"
            )
        }

        custom_ggsave(interaction_plot_path, plot = p, width = 12, height = 8, dpi = 320, device = "png")
        result_list$interaction_plot_generated <- TRUE
        result_list$interaction_plot_path <- interaction_plot_path
      }, error = function(e) {
        result_list$interaction_plot_error <- e$message
      })
      
    } else {
      # SINGLE-FACTOR DESIGN
      # Count number of groups
      groups <- unique(data[[group_var]])
      n_groups <- length(groups)
      result_list$n_groups <- n_groups
      result_list$is_factorial <- FALSE
    
    if (n_groups == 2) {
      # TWO-GROUP COMPARISON: Use t-test
      result_list$test_type <- "t-test"
      
      # Extract data for each group
      g1 <- groups[1]
      g2 <- groups[2]
      x1 <- data[[response_var]][data[[group_var]] == g1]
      x2 <- data[[response_var]][data[[group_var]] == g2]
      
      if (is_paired) {
        # 3c. Paired t-test
        # Ensure lengths match (basic check, real paired requires sorted/matched data)
        if (length(x1) == length(x2)) {
          t_res <- t.test(x1, x2, paired = TRUE, conf.level = selected_ci_level)
          test_name <- "Paired t-test"
        } else {
             # Fallback if lengths differ
             t_res <- if(is_homogeneous) t.test(x1, x2, var.equal=TRUE, conf.level = selected_ci_level) else t.test(x1, x2, var.equal=FALSE, conf.level = selected_ci_level)
             test_name <- paste("Student's/Welch's t-test (Paired fallback due to uneven lengths n1=", length(x1), " n2=", length(x2), ")")
        }
      } else {
         if (is_homogeneous) {
            # 3a. Student's t-test (equal variances)
            t_res <- t.test(x1, x2, var.equal = TRUE, conf.level = selected_ci_level)
            test_name <- "Student's t-test"
         } else {
            # 3b. Welch's t-test (unequal variances)
            t_res <- t.test(x1, x2, var.equal = FALSE, conf.level = selected_ci_level)
            test_name <- "Welch's t-test"
         }
      }
      
      p_val_t <- t_res$p.value
      is_sig_t <- (p_val_t < alpha_val)
      fmt_p_t <- if (p_val_t < 0.0001) format(p_val_t, scientific = TRUE, digits = 4) else format(round(p_val_t, 4), nsmall = 4)
      
      # Calculate Cohen's d (effect size)
      m1 <- mean(x1, na.rm = TRUE)
      m2 <- mean(x2, na.rm = TRUE)
      s1 <- sd(x1, na.rm = TRUE)
      s2 <- sd(x2, na.rm = TRUE)
      n1 <- length(x1)
      n2 <- length(x2)
      
      # Pooled standard deviation
      pooled_sd <- sqrt(((n1 - 1) * s1^2 + (n2 - 1) * s2^2) / (n1 + n2 - 2))
      cohens_d <- (m1 - m2) / pooled_sd
      
      # Effect size interpretation
      d_abs <- abs(cohens_d)
      if (d_abs < 0.2) {
        effect_size_interp <- "negligible"
      } else if (d_abs < 0.5) {
        effect_size_interp <- "small"
      } else if (d_abs < 0.8) {
        effect_size_interp <- "medium"
      } else {
        effect_size_interp <- "large"
      }
      
      msg_t <- if (is_sig_t) {
        sprintf("%s shows a significant difference (p = %s < %f). Effect size: %s (d = %.3f).", 
                test_name, fmt_p_t, alpha_val, effect_size_interp, cohens_d)
      } else {
        sprintf("%s shows NO significant difference (p = %s >= %f). Effect size: %s (d = %.3f).", 
                test_name, fmt_p_t, alpha_val, effect_size_interp, cohens_d)
      }
      
      result_list$ttest <- list(
        test_type = if (is_homogeneous) "student" else "welch",
        test_name = test_name,
        statistic = as.numeric(t_res$statistic),
        df = as.numeric(t_res$parameter),
        p_value = p_val_t,
        formatted_p = fmt_p_t,
        message = msg_t,
        is_significant = is_sig_t,
        group1 = g1,
        group2 = g2,
        mean1 = m1,
        mean2 = m2,
        mean_diff = m1 - m2,
        ci_lower = t_res$conf.int[1],
        ci_upper = t_res$conf.int[2],
        cohens_d = cohens_d,
        effect_size = effect_size_interp
      )
      result_list$descriptive_table_publication <- create_publication_descriptive_table(
        data,
        group_var,
        response_var,
        ci_level = selected_ci_level
      )

      # Mean ± selected CI plot for two-group t-tests (Student/Welch/Paired)
      ttest_plot_title <- if (!is.null(result_list$ttest$test_type) && identical(result_list$ttest$test_type, "welch")) {
        sprintf("Mean ± %d%% CI Plot: Welch's t-test", selected_ci_percent)
      } else if (!is.null(result_list$ttest$test_name) && grepl("Paired", result_list$ttest$test_name, ignore.case = TRUE)) {
        sprintf("Mean ± %d%% CI Plot: Paired t-test", selected_ci_percent)
      } else {
        sprintf("Mean ± %d%% CI Plot: Student's t-test", selected_ci_percent)
      }
      ttest_plot_subtitle <- paste(
        "t =",
        round(as.numeric(t_res$statistic), 3),
        "| p =",
        fmt_p_t
      )
      ttest_mean_ci_plot <- create_mean_ci_plot(
        data,
        group_var,
        response_var,
        output_image,
        ttest_plot_title,
        ttest_plot_subtitle,
        alpha_level = alpha_val
      )
      result_list$ttest_mean_ci_plot_generated <- isTRUE(ttest_mean_ci_plot$generated)
      if (isTRUE(ttest_mean_ci_plot$generated) && !is.null(ttest_mean_ci_plot$path)) {
        result_list$ttest_mean_ci_plot_path <- ttest_mean_ci_plot$path
      } else if (!is.null(ttest_mean_ci_plot$error)) {
        result_list$ttest_mean_ci_plot_error <- ttest_mean_ci_plot$error
      }

      two_group_plot <- create_two_group_publication_plot(
        data = data,
        group_var = group_var,
        response_var = response_var,
        result_list = result_list,
        base_output_image = output_image,
        alpha_level = alpha_val,
        is_paired = is_paired,
        subject_var = subject_var
      )
      result_list$two_group_publication_plot_generated <- isTRUE(two_group_plot$generated)
      result_list$two_group_publication_plot_paired_overlay <- isTRUE(two_group_plot$paired_overlay)
      if (!is.null(two_group_plot$pairing_method) && nzchar(as.character(two_group_plot$pairing_method))) {
        result_list$two_group_publication_plot_pairing_method <- as.character(two_group_plot$pairing_method)
      }
      if (!is.null(two_group_plot$paired_n) && is.finite(as.numeric(two_group_plot$paired_n))) {
        result_list$two_group_publication_plot_paired_n <- as.integer(two_group_plot$paired_n)
      }
      if (isTRUE(two_group_plot$generated) && !is.null(two_group_plot$path)) {
        result_list$two_group_publication_plot_path <- two_group_plot$path
        result_list$plot_generated <- TRUE
        result_list$plot_path <- two_group_plot$path
        result_list$ttest_mean_ci_plot_generated <- TRUE
        result_list$ttest_mean_ci_plot_path <- two_group_plot$path
      } else if (!is.null(two_group_plot$error)) {
        result_list$two_group_publication_plot_error <- two_group_plot$error
      }
      
    } else {
      # MULTI-GROUP COMPARISON
      
      if (is_paired) {
          # REPEATED MEASURES ANOVA (Parametric >2 Groups Paired)
          if (is.null(subject_var)) {
                 msg_err <- "Repeated Measures ANOVA requires a Subject ID variable. Please select one in the UI. Falling back to Standard ANOVA."
                 # Fallback logic below (standard ANOVA)
                 is_fallback_needed <- TRUE
          } else {
                 if (!subject_var %in% colnames(data)) stop(paste("Subject variable not found:", subject_var))
                 
                 fmt_p <- function(pv) {
                    if (is.na(pv)) return("N/A")
                    if (pv < 0.0001) return(format(pv, scientific = TRUE, digits = 4))
                    format(round(pv, 4), nsmall = 4)
                 }

                 rm_base <- tryCatch({
                    rm_data <- data[, c(subject_var, group_var, response_var)]
                    colnames(rm_data) <- c("SubjectID", "Condition", "Value")
                    rm_data$SubjectID <- as.factor(rm_data$SubjectID)
                    rm_data$Condition <- as.factor(rm_data$Condition)
                    rm_data$Value <- as.numeric(as.character(rm_data$Value))
                    rm_data <- rm_data[!is.na(rm_data$Value), ]

                    cond_levels <- levels(rm_data$Condition)
                    wide <- reshape(rm_data, idvar = "SubjectID", timevar = "Condition", direction = "wide")
                    wide_cols <- paste0("Value.", cond_levels)
                    wide_cols <- wide_cols[wide_cols %in% colnames(wide)]
                    if (length(wide_cols) < 3) stop("RM-ANOVA requires at least 3 repeated conditions with complete wide mapping.")

                    wide_complete <- wide[complete.cases(wide[, wide_cols, drop = FALSE]), c("SubjectID", wide_cols), drop = FALSE]
                    if (nrow(wide_complete) < 2) stop("Not enough complete subjects after reshaping repeated-measures data.")

                    y <- as.matrix(wide_complete[, wide_cols, drop = FALSE])
                    fit <- lm(y ~ 1)
                    idata <- data.frame(Condition = factor(gsub("^Value\\.", "", wide_cols), levels = gsub("^Value\\.", "", wide_cols)))

                    rm_tbl <- anova(fit, M = ~Condition, X = ~1, idata = idata, test = "Spherical")
                    mauchly_res <- mauchly.test(fit, M = ~Condition, X = ~1, idata = idata)

                    list(
                      rm_table = rm_tbl,
                      mauchly = mauchly_res,
                      heading = attr(rm_tbl, "heading"),
                      wide_complete = wide_complete,
                      condition_labels = gsub("^Value\\.", "", wide_cols)
                    )
                 }, error = function(e) {
                    result_list$rm_anova_error <- e$message
                    NULL
                 })

                 if (is.null(rm_base) || is.null(rm_base$rm_table) || nrow(rm_base$rm_table) == 0) {
                    is_fallback_needed <- TRUE
                 } else {
                    rm_row <- rm_base$rm_table[1, , drop = FALSE]
                    f_val <- as.numeric(rm_row[["F"]][1])
                    p_unc <- as.numeric(rm_row[["Pr(>F)"]][1])
                    df1_raw <- as.numeric(rm_row[["num Df"]][1])
                    df2_raw <- as.numeric(rm_row[["den Df"]][1])
                    gg_p <- if ("G-G Pr" %in% names(rm_row)) as.numeric(rm_row[["G-G Pr"]][1]) else NA
                    hf_p <- if ("H-F Pr" %in% names(rm_row)) as.numeric(rm_row[["H-F Pr"]][1]) else NA

                    heading <- rm_base$heading
                    gg_epsilon <- NA
                    hf_epsilon <- NA
                    if (!is.null(heading)) {
                      gg_line <- heading[grep("Greenhouse-Geisser epsilon", heading)]
                      hf_line <- heading[grep("Huynh-Feldt epsilon", heading)]
                      if (length(gg_line) > 0) gg_epsilon <- suppressWarnings(as.numeric(sub(".*epsilon:\\s*", "", gg_line[1])))
                      if (length(hf_line) > 0) hf_epsilon <- suppressWarnings(as.numeric(sub(".*epsilon:\\s*", "", hf_line[1])))
                    }

                    mauchly_w <- as.numeric(rm_base$mauchly$statistic[["W"]])
                    mauchly_p <- as.numeric(rm_base$mauchly$p.value)
                    sphericity_alpha <- 0.05
                    sphericity_violated <- !is.na(mauchly_p) && mauchly_p < sphericity_alpha

                    correction_used <- "none"
                    p_final <- p_unc
                    df1_final <- df1_raw
                    df2_final <- df2_raw

                    if (sphericity_violated) {
                      use_hf <- !is.na(hf_p) && !is.na(hf_epsilon) && hf_epsilon > 0.75
                      use_gg <- !is.na(gg_p)
                      if (use_hf) {
                        correction_used <- "HF"
                        p_final <- hf_p
                        df1_final <- if (!is.na(hf_epsilon)) df1_raw * hf_epsilon else df1_raw
                        df2_final <- if (!is.na(hf_epsilon)) df2_raw * hf_epsilon else df2_raw
                      } else if (use_gg) {
                        correction_used <- "GG"
                        p_final <- gg_p
                        df1_final <- if (!is.na(gg_epsilon)) df1_raw * gg_epsilon else df1_raw
                        df2_final <- if (!is.na(gg_epsilon)) df2_raw * gg_epsilon else df2_raw
                      }
                    }

                    is_sig <- !is.na(p_final) && (p_final < alpha_val)
                    fmt_p_final <- fmt_p(p_final)
                    fmt_mauchly <- fmt_p(mauchly_p)

                    # Effect size for RM ANOVA: partial eta-squared from F and uncorrected df
                    partial_eta_sq <- NA
                    if (!is.na(f_val) && !is.na(df1_raw) && !is.na(df2_raw)) {
                      denom_eta <- (f_val * df1_raw) + df2_raw
                      if (!is.na(denom_eta) && denom_eta != 0) {
                        partial_eta_sq <- (f_val * df1_raw) / denom_eta
                      }
                    }
                    eta_label <- "unknown"
                    if (!is.na(partial_eta_sq)) {
                      if (partial_eta_sq < 0.01) {
                        eta_label <- "negligible"
                      } else if (partial_eta_sq < 0.06) {
                        eta_label <- "small"
                      } else if (partial_eta_sq < 0.14) {
                        eta_label <- "medium"
                      } else {
                        eta_label <- "large"
                      }
                    }

                    sig_effect_interp <- if (!is.na(partial_eta_sq)) {
                      if (is_sig) {
                        sprintf("Statistically significant repeated-condition effect with %s magnitude (partial eta-squared = %.3f).",
                                eta_label, partial_eta_sq)
                      } else {
                        sprintf("No statistically significant repeated-condition effect; magnitude is %s (partial eta-squared = %.3f).",
                                eta_label, partial_eta_sq)
                      }
                    } else {
                      if (is_sig) {
                        "Statistically significant repeated-condition effect; effect-size magnitude could not be estimated."
                      } else {
                        "No statistically significant repeated-condition effect; effect-size magnitude could not be estimated."
                      }
                    }

                    msg <- if (sphericity_violated && correction_used != "none") {
                      sprintf("RM-ANOVA detected sphericity violation (Mauchly p = %s). %s correction applied. Corrected p = %s.", fmt_mauchly, correction_used, fmt_p_final)
                    } else if (sphericity_violated) {
                      sprintf("RM-ANOVA detected sphericity violation (Mauchly p = %s). No correction p-value available, using uncorrected p = %s.", fmt_mauchly, fmt_p_final)
                    } else {
                      sprintf("RM-ANOVA assumptions are satisfied for sphericity (Mauchly p = %s). Uncorrected p = %s.", fmt_mauchly, fmt_p_final)
                    }

                    result_list$rm_anova <- list(
                      statistic = f_val,
                      p_value = p_final,
                      p_uncorrected = p_unc,
                      formatted_p = fmt_p_final,
                      formatted_p_uncorrected = fmt_p(p_unc),
                      df1 = df1_final,
                      df2 = df2_final,
                      df1_uncorrected = df1_raw,
                      df2_uncorrected = df2_raw,
                      correction_used = correction_used,
                      sphericity_violated = sphericity_violated,
                      mauchly_w = mauchly_w,
                      mauchly_p_value = mauchly_p,
                      mauchly_formatted_p = fmt_mauchly,
                      gg_epsilon = gg_epsilon,
                      gg_p_value = gg_p,
                      gg_formatted_p = fmt_p(gg_p),
                      hf_epsilon = hf_epsilon,
                      hf_p_value = hf_p,
                      hf_formatted_p = fmt_p(hf_p),
                      effect_size_metric = "partial_eta_squared",
                      effect_size = partial_eta_sq,
                      effect_size_label = eta_label,
                      significance_effect_interpretation = sig_effect_interp,
                      message = msg,
                      is_significant = is_sig
                    )
                    result_list$test_type <- "rm_anova"
                    is_fallback_needed <- FALSE

                    cond_labels <- rm_base$condition_labels
                    wide_complete <- rm_base$wide_complete
                    val_cols_ordered <- paste0("Value.", cond_labels)
                    val_cols_ordered <- val_cols_ordered[val_cols_ordered %in% colnames(wide_complete)]

                    # RM-ANOVA aov-style table (for R-style report presentation)
                    if (!is.null(wide_complete) && nrow(wide_complete) > 0 && length(val_cols_ordered) > 1) {
                      rm_long_complete <- data.frame(
                        SubjectID = rep(wide_complete$SubjectID, times = length(val_cols_ordered)),
                        Condition = factor(rep(gsub("^Value\\.", "", val_cols_ordered), each = nrow(wide_complete)), levels = gsub("^Value\\.", "", val_cols_ordered)),
                        Value = as.numeric(as.vector(as.matrix(wide_complete[, val_cols_ordered, drop = FALSE]))),
                        stringsAsFactors = FALSE
                      )

                      rm_aov_rows <- tryCatch({
                        aov_fit <- aov(Value ~ Condition + Error(SubjectID / Condition), data = rm_long_complete)
                        aov_sum <- summary(aov_fit)
                        rows_out <- list()
                        row_idx <- 1
                        for (nm in names(aov_sum)) {
                          tbl <- aov_sum[[nm]][[1]]
                          if (is.null(tbl) || nrow(tbl) == 0) next
                          row_names <- trimws(rownames(tbl))
                          for (ri in seq_len(nrow(tbl))) {
                            p_val_i <- if ("Pr(>F)" %in% colnames(tbl)) suppressWarnings(as.numeric(tbl[ri, "Pr(>F)"])) else NA
                            rows_out[[row_idx]] <- list(
                              stratum = nm,
                              source = row_names[ri],
                              df = if ("Df" %in% colnames(tbl)) suppressWarnings(as.numeric(tbl[ri, "Df"])) else NA,
                              sum_sq = if ("Sum Sq" %in% colnames(tbl)) suppressWarnings(as.numeric(tbl[ri, "Sum Sq"])) else NA,
                              mean_sq = if ("Mean Sq" %in% colnames(tbl)) suppressWarnings(as.numeric(tbl[ri, "Mean Sq"])) else NA,
                              statistic = if ("F value" %in% colnames(tbl)) suppressWarnings(as.numeric(tbl[ri, "F value"])) else NA,
                              p_value = p_val_i,
                              formatted_p = if (!is.na(p_val_i)) fmt_p(p_val_i) else "N/A",
                              is_residual = identical(tolower(row_names[ri]), "residuals")
                            )
                            row_idx <- row_idx + 1
                          }
                        }
                        rows_out
                      }, error = function(e) NULL)

                      if (!is.null(rm_aov_rows) && length(rm_aov_rows) > 0) {
                        result_list$rm_anova_table_rows <- rm_aov_rows
                      }
                    }

                    # RM-ANOVA visualization: spaghetti plot + mean ± selected CI
                    rm_spaghetti_plot <- NULL
                    if (!is.null(wide_complete) && nrow(wide_complete) > 0 && length(cond_labels) > 1) {
                      if (length(val_cols_ordered) > 1) {
                        rm_spaghetti_df <- data.frame(
                          SubjectID = rep(wide_complete$SubjectID, times = length(val_cols_ordered)),
                          Condition = factor(rep(gsub("^Value\\.", "", val_cols_ordered), each = nrow(wide_complete)), levels = gsub("^Value\\.", "", val_cols_ordered)),
                          Value = as.numeric(as.vector(as.matrix(wide_complete[, val_cols_ordered, drop = FALSE]))),
                          stringsAsFactors = FALSE
                        )
                        rm_spaghetti_plot <- create_rm_spaghetti_mean_ci_plot(
                          rm_spaghetti_df,
                          "SubjectID",
                          "Condition",
                          "Value",
                          output_image,
                          sprintf("Repeated Measures Spaghetti Plot + Mean ± %d%% CI", selected_ci_percent),
                          paste("RM-ANOVA F =", round(f_val, 3), "| p =", fmt_p_final),
                          alpha_level = alpha_val
                        )
                      }
                    }
                    if (!is.null(rm_spaghetti_plot)) {
                      result_list$rm_spaghetti_ci_plot_generated <- isTRUE(rm_spaghetti_plot$generated)
                      if (isTRUE(rm_spaghetti_plot$generated) && !is.null(rm_spaghetti_plot$path)) {
                        result_list$rm_spaghetti_ci_plot_path <- rm_spaghetti_plot$path
                      } else if (!is.null(rm_spaghetti_plot$error)) {
                        result_list$rm_spaghetti_ci_plot_error <- rm_spaghetti_plot$error
                      }
                    }

                    # Post-hoc: paired t-tests by condition pairs with Bonferroni correction
                    if (is_sig) {
                      raw_p <- c()
                      comp_names <- c()
                      for (i in 1:(length(cond_labels) - 1)) {
                        for (j in (i + 1):length(cond_labels)) {
                          c1 <- paste0("Value.", cond_labels[i])
                          c2 <- paste0("Value.", cond_labels[j])
                          t_res_pw <- tryCatch({
                            t.test(wide_complete[[c1]], wide_complete[[c2]], paired = TRUE, conf.level = selected_ci_level)
                          }, error = function(e) NULL)
                          raw_p <- c(raw_p, if (is.null(t_res_pw)) NA else t_res_pw$p.value)
                          comp_names <- c(comp_names, paste(cond_labels[i], "-", cond_labels[j]))
                        }
                      }

                      adj_p <- p.adjust(raw_p, method = "bonferroni")
                      pw_list <- list()
                      for (k in seq_along(comp_names)) {
                        p_adj <- adj_p[k]
                        pw_list[[k]] <- list(
                          comparison = comp_names[k],
                          p_adj = p_adj,
                          formatted_p = fmt_p(p_adj),
                          is_significant = (!is.na(p_adj) && p_adj < alpha_val)
                        )
                      }
                      if (inferential_significant_only) {
                        pw_list <- Filter(function(x) isTRUE(x$is_significant), pw_list)
                      }
                      result_list$rm_anova_posthoc <- pw_list
                    } else {
                      result_list$posthoc_skipped_reason <- "RM-ANOVA was not significant; pairwise post-hoc comparisons were skipped."
                    }
                 }
          }
      } else {
          is_fallback_needed <- TRUE # Independent Samples
      }
      
      if (!is_paired || is_fallback_needed) {
      # Use Standard ANOVA or Welch ANOVA (Independent)
      result_list$test_type <- "anova"
      signif_code_from_p <- function(pv) {
        if (is.na(pv)) return("")
        if (pv <= 0.001) return("***")
        if (pv <= 0.01) return("**")
        if (pv <= 0.05) return("*")
        if (pv <= 0.1) return(".")
        " "
      }
      result_list$anova_signif_codes_legend <- "0 '***' 0.001 '**' 0.01 '*' 0.05 '.' 0.1 ' ' 1"
      result_list$descriptive_table_publication <- create_publication_descriptive_table(
        data,
        group_var,
        response_var,
        ci_level = selected_ci_level
      )

      
      if (is_homogeneous) {
        # 3a. Standard One-Way ANOVA (homogeneous variances)
        anova_res <- aov(as.formula(paste(response_var, "~", group_var)), data = data)
        an_sum <- summary(anova_res)[[1]]
        p_val_an <- an_sum[["Pr(>F)"]][1]
        is_sig_an <- (p_val_an < alpha_val)
        fmt_p_an <- if (p_val_an < 0.0001) format(p_val_an, scientific = TRUE, digits = 4) else format(round(p_val_an, 4), nsmall = 4)

        # ANOVA effect size (eta-squared) and interpretation
        ss_between <- as.numeric(an_sum[["Sum Sq"]][1])
        ss_total <- suppressWarnings(sum(as.numeric(an_sum[["Sum Sq"]]), na.rm = TRUE))
        eta_sq <- if (!is.na(ss_between) && !is.na(ss_total) && ss_total > 0) ss_between / ss_total else NA
        eta_label <- "unknown"
        if (!is.na(eta_sq)) {
          if (eta_sq < 0.01) {
            eta_label <- "negligible"
          } else if (eta_sq < 0.06) {
            eta_label <- "small"
          } else if (eta_sq < 0.14) {
            eta_label <- "medium"
          } else {
            eta_label <- "large"
          }
        }

        sig_effect_interp <- if (!is.na(eta_sq)) {
          if (is_sig_an) {
            sprintf("ANOVA is significant with %s effect magnitude (eta-squared = %.3f).", eta_label, eta_sq)
          } else {
            sprintf("ANOVA is not significant; effect magnitude is %s (eta-squared = %.3f).", eta_label, eta_sq)
          }
        } else if (is_sig_an) {
          "ANOVA is significant; effect-size magnitude unavailable."
        } else {
          "ANOVA is not significant; effect-size magnitude unavailable."
        }

        msg_an <- if (is_sig_an) sprintf("The One-Way ANOVA test shows a significant difference (p = %s < %f).", fmt_p_an, alpha_val)
        else sprintf("The One-Way ANOVA test shows NO significant difference (p = %s >= %f).", fmt_p_an, alpha_val)
        result_list$anova <- list(
          test_type = "standard",
          statistic = as.numeric(an_sum[["F value"]][1]), 
          df_between = as.numeric(an_sum[["Df"]][1]),
          df_within = as.numeric(an_sum[["Df"]][2]),
          p_value = p_val_an, 
          formatted_p = fmt_p_an, 
          message = msg_an, 
          is_significant = is_sig_an,
          eta_squared = eta_sq,
          effect_size = eta_sq,
          effect_size_label = eta_label,
          significance_effect_interpretation = sig_effect_interp
        )
        result_list$anova_table_rows <- list(
          list(
            source = as.character(group_var),
            df = as.numeric(an_sum[["Df"]][1]),
            sum_sq = as.numeric(an_sum[["Sum Sq"]][1]),
            mean_sq = as.numeric(an_sum[["Mean Sq"]][1]),
            statistic = as.numeric(an_sum[["F value"]][1]),
            p_value = as.numeric(an_sum[["Pr(>F)"]][1]),
            formatted_p = fmt_p_value(as.numeric(an_sum[["Pr(>F)"]][1])),
            signif_code = signif_code_from_p(as.numeric(an_sum[["Pr(>F)"]][1])),
            is_residual = FALSE
          ),
          list(
            source = "Residuals",
            df = as.numeric(an_sum[["Df"]][2]),
            sum_sq = as.numeric(an_sum[["Sum Sq"]][2]),
            mean_sq = as.numeric(an_sum[["Mean Sq"]][2]),
            statistic = NA,
            p_value = NA,
            formatted_p = "N/A",
            signif_code = "",
            is_residual = TRUE
          )
        )
        
        # 4. Tukey HSD Post-hoc Test (run only when omnibus ANOVA is significant)
        if (is_sig_an) {
          tukey_conf_level <- resolve_conf_level_from_alpha(alpha_val)
          tukey_res <- TukeyHSD(anova_res, conf.level = tukey_conf_level)
          tukey_df <- as.data.frame(tukey_res[[group_var]])
          tukey_df$comparison <- rownames(tukey_df)

          tukey_list_all <- list()
          tukey_levels <- as.character(unique(as.character(data[[group_var]])))
          for (i in 1:nrow(tukey_df)) {
            p_adj_val <- tukey_df$`p adj`[i]
            comparison_txt <- as.character(tukey_df$comparison[i])
            comp_parts <- strsplit(comparison_txt, "-", fixed = TRUE)[[1]]
            comp_parts <- trimws(comp_parts)
            comp_g1 <- if (length(comp_parts) >= 1) comp_parts[1] else NA_character_
            comp_g2 <- if (length(comp_parts) >= 2) comp_parts[2] else NA_character_
            if (!(comp_g1 %in% tukey_levels)) comp_g1 <- NA_character_
            if (!(comp_g2 %in% tukey_levels)) comp_g2 <- NA_character_
            tukey_list_all[[i]] <- list(
              comparison = comparison_txt,
              group1 = comp_g1,
              group2 = comp_g2,
              diff = as.numeric(tukey_df$diff[i]),
              lwr = as.numeric(tukey_df$lwr[i]),
              upr = as.numeric(tukey_df$upr[i]),
              p_adj = p_adj_val,
              formatted_p = if (p_adj_val < 0.0001) format(p_adj_val, scientific = TRUE, digits = 4) else format(round(p_adj_val, 4), nsmall = 4),
              is_significant = (p_adj_val < alpha_val)
            )
          }
          result_list$tukey_all <- tukey_list_all
          tukey_list <- tukey_list_all
          if (inferential_significant_only) {
            tukey_list <- Filter(function(x) isTRUE(x$is_significant), tukey_list)
          }
          result_list$tukey <- tukey_list

          # 5a. Tukey boxplot with compact letters
          tukey_plot_error <- NULL
          tryCatch({
            ensure_optional_pkg("ggplot2", "Tukey post-hoc plot")
            ensure_optional_pkg("multcompView", "Tukey compact-letter display")

            # Publication-style summary statistics per group (mean, selected CI, median, whisker top)
            tukey_plot_df <- data[, c(group_var, response_var), drop = FALSE]
            colnames(tukey_plot_df) <- c("group", "value")
            tukey_plot_df$value <- suppressWarnings(as.numeric(as.character(tukey_plot_df$value)))
            tukey_plot_df <- tukey_plot_df[!is.na(tukey_plot_df$group) & is.finite(tukey_plot_df$value), , drop = FALSE]
            tukey_plot_df$group <- as.factor(as.character(tukey_plot_df$group))
            group_levels_plot <- levels(tukey_plot_df$group)
            cld_letters <- NULL
            gr2 <- tryCatch(
              multcompView::multcompLetters4(anova_res, tukey_res, threshold = alpha_val),
              error = function(e) NULL
            )
            if (!is.null(gr2) && !is.null(gr2[[group_var]]) && !is.null(gr2[[group_var]]$Letters)) {
              cld_letters <- gr2[[group_var]]$Letters
            }
            if (is.null(cld_letters) && length(tukey_list_all) > 0) {
              p_matrix <- matrix(1, nrow = length(group_levels_plot), ncol = length(group_levels_plot), dimnames = list(group_levels_plot, group_levels_plot))
              diag(p_matrix) <- 0
              for (entry in tukey_list_all) {
                g1 <- as.character(entry$group1)
                g2 <- as.character(entry$group2)
                if (!(g1 %in% group_levels_plot) || !(g2 %in% group_levels_plot) || identical(g1, g2)) next
                p_adj_val <- suppressWarnings(as.numeric(entry$p_adj))
                if (!is.finite(p_adj_val)) p_adj_val <- 1
                p_adj_val <- max(0, min(1, p_adj_val))
                p_matrix[g1, g2] <- p_adj_val
                p_matrix[g2, g1] <- p_adj_val
              }
              cld_obj <- tryCatch(multcompView::multcompLetters(p_matrix < alpha_val), error = function(e) NULL)
              if (!is.null(cld_obj) && !is.null(cld_obj$Letters)) {
                cld_letters <- cld_obj$Letters
              }
            }
            if (is.null(cld_letters)) {
              cld_letters <- stats::setNames(rep("", length(group_levels_plot)), group_levels_plot)
            }

            tukey_summary_rows <- lapply(group_levels_plot, function(g) {
              vals <- tukey_plot_df$value[tukey_plot_df$group == g]
              vals <- vals[is.finite(vals)]
              n <- length(vals)
              if (n == 0) return(NULL)
              m <- mean(vals, na.rm = TRUE)
              s <- if (n > 1) sd(vals, na.rm = TRUE) else NA_real_
              med <- median(vals, na.rm = TRUE)
              q1 <- as.numeric(stats::quantile(vals, probs = 0.25, na.rm = TRUE, names = FALSE, type = 7))
              q3 <- as.numeric(stats::quantile(vals, probs = 0.75, na.rm = TRUE, names = FALSE, type = 7))
              se <- if (is.finite(s) && n > 0) s / sqrt(n) else NA_real_
              t_crit <- if (n > 1) stats::qt(selected_ci_prob, df = n - 1) else NA_real_
              ci_half <- if (is.finite(se) && is.finite(t_crit)) se * t_crit else NA_real_
              ci_low <- if (is.finite(ci_half)) m - ci_half else m
              ci_up <- if (is.finite(ci_half)) m + ci_half else m
              whisker_top <- as.numeric(grDevices::boxplot.stats(vals)$stats[5])
              list(
                group = as.character(g),
                n = as.numeric(n),
                mean = as.numeric(m),
                median = as.numeric(med),
                q1 = as.numeric(q1),
                q3 = as.numeric(q3),
                ci_low = as.numeric(ci_low),
                ci_up = as.numeric(ci_up),
                whisker_top = as.numeric(whisker_top)
              )
            })
            tukey_summary_rows <- Filter(Negate(is.null), tukey_summary_rows)
            tukey_summary_df <- data.frame(
              group = factor(sapply(tukey_summary_rows, function(r) r$group), levels = group_levels_plot),
              n = as.numeric(sapply(tukey_summary_rows, function(r) r$n)),
              mean = as.numeric(sapply(tukey_summary_rows, function(r) r$mean)),
              median = as.numeric(sapply(tukey_summary_rows, function(r) r$median)),
              q1 = as.numeric(sapply(tukey_summary_rows, function(r) r$q1)),
              q3 = as.numeric(sapply(tukey_summary_rows, function(r) r$q3)),
              ci_low = as.numeric(sapply(tukey_summary_rows, function(r) r$ci_low)),
              ci_up = as.numeric(sapply(tukey_summary_rows, function(r) r$ci_up)),
              whisker_top = as.numeric(sapply(tukey_summary_rows, function(r) r$whisker_top)),
              stringsAsFactors = FALSE
            )
            tukey_summary_df$letters <- cld_letters[as.character(tukey_summary_df$group)]
            y_vals_tukey <- tukey_plot_df$value
            y_range <- range(y_vals_tukey, na.rm = TRUE)
            y_span <- diff(y_range)
            if (!is.finite(y_span) || y_span <= 0) y_span <- max(abs(y_range), na.rm = TRUE)
            if (!is.finite(y_span) || y_span <= 0) y_span <- 1
            y_offset <- max(y_span * 0.04, 0.04)
            tukey_summary_df$label_y <- as.numeric(tukey_summary_df$whisker_top) + y_offset

            tukey_plot_labels_cfg <- to_plain_list(resolve_labels_for_plot("tukey_plot"))
            tukey_show_box <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_box", TRUE)
            tukey_show_raw_points <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_raw_points", TRUE)
            tukey_show_mean_ci <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_mean_ci", TRUE)
            tukey_show_mean_point <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_mean_point", TRUE)
            tukey_show_median <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_median", TRUE)
            tukey_show_violin_right <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_violin_right", FALSE)
            tukey_show_points_left <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_points_left", TRUE)
            tukey_show_violin_replace_box <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_violin_replace_box", FALSE)
            tukey_show_posthoc_letters <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_posthoc_letters", TRUE)
            tukey_show_caption <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_caption", TRUE)
            tukey_show_annotation_panel <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_annotation_panel", TRUE)
            tukey_show_effect_line <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_effect_line", TRUE)
            tukey_show_stat_guides_mean <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_stat_guides_mean", FALSE)
            tukey_show_stat_guides_median <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_stat_guides_median", FALSE)
            tukey_show_stat_guides_q1 <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_stat_guides_q1", FALSE)
            tukey_show_stat_guides_q3 <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_stat_guides_q3", FALSE)
            tukey_show_stat_guides_ci_low <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_stat_guides_ci_low", FALSE)
            tukey_show_stat_guides_ci_high <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_stat_guides_ci_high", FALSE)
            tukey_show_stat_guides_values <- resolve_plot_element_flag(tukey_plot_labels_cfg, "show_stat_guides_values", FALSE)
            use_tukey_violin_replace <- isTRUE(tukey_show_violin_replace_box)
            use_tukey_violin_side <- isTRUE(tukey_show_violin_right) && !isTRUE(use_tukey_violin_replace)

            group_fill_values <- get_level_color_map(
              group_var,
              group_levels_plot,
              pick_cols(length(group_levels_plot))
            )
            group_color_intensity <- get_custom_plot_intensity("three_group_group_color_intensity", 1)
            group_fill_values <- apply_intensity_to_color_map(group_fill_values, group_color_intensity)
            three_group_box_border_color <- get_custom_plot_color("three_group_box_border_color", "#1f2937")
            three_group_outlier_color <- get_custom_plot_color("three_group_outlier_color", "#f59e0b")
            three_group_mean_overlay_color <- get_custom_plot_color("three_group_mean_overlay_color", "#dc2626")
            three_group_label_color <- get_custom_plot_color("three_group_label_color", "#0f172a")
            three_group_jitter_color <- NA_character_
            three_group_jitter_size <- get_custom_plot_point_size("three_group_jitter_size", 2.4)
            three_group_jitter_use_box <- get_custom_plot_flag("three_group_jitter_use_box", FALSE)
            three_group_ci_point_color <- get_custom_plot_color("three_group_ci_point_color", three_group_mean_overlay_color)
            three_group_ci_errorbar_color <- get_custom_plot_color("three_group_ci_errorbar_color", "#334155")
            three_group_guide_mean_color <- get_custom_plot_color("three_group_guide_mean_color", "#2563eb")
            three_group_guide_median_color <- get_custom_plot_color("three_group_guide_median_color", "#0f766e")
            three_group_guide_q1_color <- get_custom_plot_color("three_group_guide_q1_color", "#7c3aed")
            three_group_guide_q3_color <- get_custom_plot_color("three_group_guide_q3_color", "#ea580c")
            three_group_guide_ci_low_color <- get_custom_plot_color("three_group_guide_ci_low_color", "#0284c7")
            three_group_guide_ci_high_color <- get_custom_plot_color("three_group_guide_ci_high_color", "#0369a1")
            three_group_guide_line_type <- get_custom_plot_line_type("three_group_guide_line_type", "dashed")
            three_group_guide_line_width <- get_custom_plot_line_width("three_group_guide_line_width", 0.62)
            use_tukey_jitter_override <- FALSE
            if (!isTRUE(three_group_jitter_use_box)) {
              three_group_jitter_override <- plot_colors_list[["three_group_jitter_color"]]
              if (!is.null(three_group_jitter_override)) {
                three_group_jitter_candidate <- trimws(as.character(three_group_jitter_override[1]))
                if (is_valid_color_value(three_group_jitter_candidate)) {
                  three_group_jitter_color <- three_group_jitter_candidate
                  use_tukey_jitter_override <- TRUE
                }
              }
            }
            if (!is_valid_color_value(three_group_ci_point_color)) three_group_ci_point_color <- three_group_mean_overlay_color
            if (!is_valid_color_value(three_group_ci_errorbar_color)) three_group_ci_errorbar_color <- "#334155"

            output_image_tukey <- gsub("\\.png$", "_tukey.png", output_image)

            tukey_caption_parts <- c(
              "Post-hoc grouping is shown with compact letters.",
              "Groups sharing the same letter are not significantly different."
            )
            if (isTRUE(tukey_show_effect_line) && is.finite(as.numeric(eta_sq))) {
              tukey_caption_parts <- c(tukey_caption_parts, paste0("Eta-squared = ", format(round(as.numeric(eta_sq), 3), nsmall = 3), "."))
            }
            tukey_caption <- paste(tukey_caption_parts, collapse = "  ")
            tukey_annotation_lines <- c(
              paste0("F = ", format(round(as.numeric(an_sum[["F value"]][1]), 3), nsmall = 3)),
              paste0("p = ", fmt_p_an),
              paste0("groups = ", length(group_levels_plot)),
              paste0("n = ", nrow(tukey_plot_df))
            )
            if (isTRUE(tukey_show_effect_line) && is.finite(as.numeric(eta_sq))) {
              tukey_annotation_lines <- c(tukey_annotation_lines, paste0("eta-squared = ", format(round(as.numeric(eta_sq), 3), nsmall = 3)))
            }
            box_width_value <- 0.56
            violin_width_value <- 0.48
            violin_nudge_value <- 0.22
            point_left_nudge_value <- -0.22
            if (isTRUE(use_tukey_violin_replace)) {
              box_width_value <- if (isTRUE(tukey_show_points_left)) 0.46 else 0.56
              violin_width_value <- if (isTRUE(tukey_show_points_left)) 0.52 else 0.62
              violin_nudge_value <- 0
              if (isTRUE(tukey_show_points_left)) point_left_nudge_value <- -0.24
            } else if (isTRUE(use_tukey_violin_side) && isTRUE(tukey_show_points_left)) {
              box_width_value <- 0.38
              violin_width_value <- 0.40
              violin_nudge_value <- 0.29
              point_left_nudge_value <- -0.29
            } else if (isTRUE(use_tukey_violin_side)) {
              box_width_value <- 0.46
              violin_width_value <- 0.44
              violin_nudge_value <- 0.24
            } else if (isTRUE(tukey_show_points_left)) {
              box_width_value <- 0.46
              point_left_nudge_value <- -0.24
            }

            p_tukey <- ggplot(tukey_plot_df, aes(x = group, y = value, fill = group))
            if (isTRUE(use_tukey_violin_replace) || isTRUE(use_tukey_violin_side)) {
              p_tukey <- p_tukey + geom_violin(
                data = tukey_plot_df,
                aes(x = group, y = value, fill = group),
                inherit.aes = FALSE,
                position = position_nudge(x = violin_nudge_value),
                width = violin_width_value,
                alpha = 0.24,
                trim = FALSE,
                color = three_group_box_border_color,
                linewidth = 0.34,
                show.legend = FALSE
              )
            }
            if (isTRUE(tukey_show_box) && !isTRUE(use_tukey_violin_replace)) {
              p_tukey <- p_tukey + geom_boxplot(
                width = box_width_value,
                alpha = 0.8,
                outlier.shape = if (isTRUE(tukey_show_raw_points)) NA else 19,
                color = three_group_box_border_color,
                outlier.colour = three_group_outlier_color
              )
            }
            if (isTRUE(tukey_show_raw_points)) {
              if (use_tukey_jitter_override) {
                p_tukey <- p_tukey + geom_jitter(
                  color = three_group_jitter_color,
                  shape = 16,
                  position = stable_jitter_position(width = 0.14, height = 0, seed = 202603025L),
                  alpha = 1.0,
                  size = three_group_jitter_size,
                  show.legend = FALSE
                )
              } else {
                p_tukey <- p_tukey +
                  geom_jitter(
                    aes(color = group),
                    position = stable_jitter_position(width = 0.14, height = 0, seed = 202603025L),
                    shape = 16,
                    alpha = 1.0,
                    size = three_group_jitter_size,
                    show.legend = FALSE
                  )
              }
            }
            if (isTRUE(tukey_show_mean_ci)) {
              p_tukey <- p_tukey + geom_errorbar(
                data = tukey_summary_df,
                aes(x = group, ymin = ci_low, ymax = ci_up),
                inherit.aes = FALSE,
                width = 0.08,
                linewidth = 0.9,
                color = three_group_ci_errorbar_color
              )
            }
            if (isTRUE(tukey_show_mean_point)) {
              mean_legend_style <- resolve_plot_legend_item_style(tukey_plot_labels_cfg, "element::mean_point")
              if (!is.null(mean_legend_style) && identical(mean_legend_style$mark_type, "line")) {
                p_tukey <- p_tukey + geom_line(
                  data = tukey_summary_df,
                  aes(x = group, y = mean, group = 1),
                  inherit.aes = FALSE,
                  color = if (is.na(mean_legend_style$color)) three_group_ci_point_color else mean_legend_style$color,
                  linetype = mean_legend_style$line_type,
                  linewidth = mean_legend_style$line_width
                )
              } else {
                p_tukey <- p_tukey + geom_point(
                  data = tukey_summary_df,
                  aes(x = group, y = mean),
                  inherit.aes = FALSE,
                  shape = if (is.null(mean_legend_style)) 23 else mean_legend_style$shape,
                  fill = if (!is.null(mean_legend_style) && !is.na(mean_legend_style$color)) mean_legend_style$color else three_group_ci_point_color,
                  color = if (is.null(mean_legend_style)) "white" else if (!is.na(mean_legend_style$color)) mean_legend_style$color else three_group_ci_point_color,
                  stroke = 0.28,
                  size = 3.2
                )
              }
            }
            if (isTRUE(tukey_show_median)) {
              p_tukey <- p_tukey + geom_point(
                data = tukey_summary_df,
                aes(x = group, y = median),
                inherit.aes = FALSE,
                shape = 95,
                size = 9,
                color = three_group_mean_overlay_color
              )
            }
            p_tukey <- add_box_to_axis_guides(
              p_tukey,
              summary_df = tukey_summary_df,
              group_levels = group_levels_plot,
              y_span = y_span,
              box_width = box_width_value,
              show_mean = tukey_show_stat_guides_mean,
              show_median = tukey_show_stat_guides_median,
              show_q1 = tukey_show_stat_guides_q1,
              show_q3 = tukey_show_stat_guides_q3,
              show_ci_low = tukey_show_stat_guides_ci_low,
              show_ci_high = tukey_show_stat_guides_ci_high,
              show_values = tukey_show_stat_guides_values,
              mean_color = three_group_guide_mean_color,
              median_color = three_group_guide_median_color,
              q1_color = three_group_guide_q1_color,
              q3_color = three_group_guide_q3_color,
              ci_low_color = three_group_guide_ci_low_color,
              ci_high_color = three_group_guide_ci_high_color,
              line_type = three_group_guide_line_type,
              line_width = three_group_guide_line_width,
              value_digits = 3
            )
            if (isTRUE(tukey_show_posthoc_letters)) {
              p_tukey <- p_tukey + geom_text(
                data = tukey_summary_df,
                aes(x = group, y = label_y, label = letters),
                size = 4.1,
                vjust = -0.15,
                fontface = "bold",
                color = three_group_label_color
              )
            }
            p_tukey <- p_tukey +
              scale_fill_manual(values = group_fill_values, drop = FALSE) +
              scale_color_manual(values = group_fill_values, drop = FALSE) +
              labs(
                title = "Tukey HSD Publication Plot",
                subtitle = paste("ANOVA F =", round(an_sum[["F value"]][1], 3), "| p =", fmt_p_an),
                x = group_var,
                y = response_var,
                caption = if (isTRUE(tukey_show_caption)) tukey_caption else NULL
              ) +
              theme_minimal(base_size = 13) +
              theme(
                panel.grid.minor = element_blank(),
                legend.position = "none",
                plot.title = element_text(face = "bold", size = 15),
                plot.subtitle = element_text(size = 11.5, color = "#334155"),
                plot.caption = element_text(size = 9.2, hjust = 0, color = "#475569"),
                axis.title = element_text(face = "bold")
              )

            if (isTRUE(tukey_show_annotation_panel)) {
              p_tukey <- p_tukey + annotate(
                "label",
                x = Inf,
                y = Inf,
                label = paste(tukey_annotation_lines, collapse = "\n"),
                hjust = 1.03,
                vjust = 1.03,
                size = 3.2,
                linewidth = 0.18,
                label.padding = grid::unit(0.20, "lines"),
                fill = grDevices::adjustcolor("#ffffff", alpha.f = 0.90),
                color = three_group_label_color
              )
            }

            custom_ggsave(output_image_tukey, plot = p_tukey, width = 10, height = 8, dpi = 300, device = "png")
            result_list$plot_generated <- TRUE
            result_list$plot_path <- output_image_tukey
            result_list$tukey_plot_generated <- TRUE
            result_list$tukey_plot_path <- output_image_tukey
          }, error = function(e) {
            call_text <- tryCatch(paste(deparse(conditionCall(e)), collapse = " "), error = function(err) "")
            tukey_plot_error <<- paste0(e$message, if (nzchar(call_text)) paste0(" [", call_text, "]") else "")
          })
          if (!is.null(tukey_plot_error)) {
            result_list$plot_error <- tukey_plot_error
          }
        } else {
          result_list$posthoc_skipped_reason <- "Omnibus ANOVA was not significant; Tukey post-hoc comparisons were skipped."
        }

        # 5b. One-way ANOVA test plot
        anova_plot_error <- NULL
        tryCatch({
          if (!requireNamespace("ggplot2", quietly = TRUE)) {
            stop("Missing plotting package: ggplot2")
          }

          group_levels_plot <- levels(as.factor(data[[group_var]]))
          group_fill_values <- get_level_color_map(
            group_var,
            group_levels_plot,
            pick_cols(length(group_levels_plot))
          )
          group_color_intensity <- get_custom_plot_intensity("three_group_group_color_intensity", 1)
          group_fill_values <- apply_intensity_to_color_map(group_fill_values, group_color_intensity)
          three_group_box_border_color <- get_custom_plot_color("three_group_box_border_color", "#1f2937")
          three_group_outlier_color <- get_custom_plot_color("three_group_outlier_color", "#f59e0b")
          three_group_mean_overlay_color <- get_custom_plot_color("three_group_mean_overlay_color", "#dc2626")

          output_image_anova <- gsub("\\.png$", "_anova.png", output_image)
          p_anova <- ggplot(data, aes(x = .data[[group_var]], y = .data[[response_var]])) +
            geom_boxplot(
              aes(fill = .data[[group_var]]),
              alpha = 0.75,
              color = three_group_box_border_color,
              outlier.colour = three_group_outlier_color
            ) +
            scale_fill_manual(values = group_fill_values, drop = FALSE) +
            stat_summary(
              fun = mean,
              geom = "point",
              color = three_group_mean_overlay_color,
              size = 2.4
            ) +
            labs(
              title = "One-Way ANOVA Test Plot",
              subtitle = paste("F =", round(an_sum[["F value"]][1], 3), "| p =", fmt_p_an),
              x = group_var,
              y = response_var
            ) +
            theme_bw() +
            theme(
              panel.grid.major = element_blank(),
              panel.grid.minor = element_blank(),
              legend.position = "none",
              plot.title = element_text(face = "bold", size = 14),
              axis.title = element_text(face = "bold")
            )

          custom_ggsave(output_image_anova, plot = p_anova, width = 10, height = 8, dpi = 300, device = "png")
          result_list$anova_plot_generated <- TRUE
          result_list$anova_plot_path <- output_image_anova
        }, error = function(e) {
          call_text <- tryCatch(paste(deparse(conditionCall(e)), collapse = " "), error = function(err) "")
          anova_plot_error <<- paste0(e$message, if (nzchar(call_text)) paste0(" [", call_text, "]") else "")
        })
        if (!is.null(anova_plot_error)) {
          result_list$anova_plot_error <- anova_plot_error
        }

        # 5c. Mean ± selected CI plot (group means with confidence intervals)
        mean_ci_plot <- create_mean_ci_plot(
          data,
          group_var,
          response_var,
          output_image,
          sprintf("Mean ± %d%% CI Plot: One-Way ANOVA", selected_ci_percent),
          paste("F =", round(an_sum[["F value"]][1], 3), "| p =", fmt_p_an),
          alpha_level = alpha_val
        )
        result_list$mean_ci_plot_generated <- isTRUE(mean_ci_plot$generated)
        if (isTRUE(mean_ci_plot$generated) && !is.null(mean_ci_plot$path)) {
          result_list$mean_ci_plot_path <- mean_ci_plot$path
        } else if (!is.null(mean_ci_plot$error)) {
          result_list$mean_ci_plot_error <- mean_ci_plot$error
        }

        # 5d. ANOVA residual diagnostics (Q-Q + residuals vs fitted)
        residual_vals_anova <- tryCatch(residuals(anova_res), error = function(e) numeric(0))
        fitted_vals_anova <- tryCatch(fitted(anova_res), error = function(e) numeric(0))

        qq_plot <- create_residual_qq_plot(
          residual_vals_anova,
          output_image,
          "Residual Q-Q Plot: One-way ANOVA"
        )
        result_list$residual_qq_plot_generated <- isTRUE(qq_plot$generated)
        if (isTRUE(qq_plot$generated) && !is.null(qq_plot$path)) {
          result_list$residual_qq_plot_path <- qq_plot$path
        } else if (!is.null(qq_plot$error)) {
          result_list$residual_qq_plot_error <- qq_plot$error
        }

        residual_diag_plot <- create_residual_fitted_plot(
          fitted_vals_anova,
          residual_vals_anova,
          output_image,
          "Residuals vs Fitted: One-way ANOVA"
        )
        result_list$anova_residual_plot_generated <- isTRUE(residual_diag_plot$generated)
        if (isTRUE(residual_diag_plot$generated) && !is.null(residual_diag_plot$path)) {
          result_list$anova_residual_plot_path <- residual_diag_plot$path
        } else if (!is.null(residual_diag_plot$error)) {
          result_list$anova_residual_plot_error <- residual_diag_plot$error
        }
      } else {
        # 3b. Welch's ANOVA (heterogeneous variances)
        welch_res <- oneway.test(as.formula(paste(response_var, "~", group_var)), data = data, var.equal = FALSE)
        p_val_welch <- welch_res$p.value
        is_sig_welch <- (p_val_welch < alpha_val)
        fmt_p_welch <- if (p_val_welch < 0.0001) format(p_val_welch, scientific = TRUE, digits = 4) else format(round(p_val_welch, 4), nsmall = 4)
        msg_welch <- if (is_sig_welch) sprintf("Welch's ANOVA shows a significant difference (p = %s < %f). Variances are unequal.", fmt_p_welch, alpha_val)
        else sprintf("Welch's ANOVA shows NO significant difference (p = %s >= %f). Variances are unequal.", fmt_p_welch, alpha_val)
        result_list$anova <- list(
          test_type = "welch",
          statistic = as.numeric(welch_res$statistic), 
          p_value = p_val_welch, 
          formatted_p = fmt_p_welch, 
          message = msg_welch, 
          is_significant = is_sig_welch,
          df1 = welch_res$parameter[1],
          df2 = welch_res$parameter[2],
          eta_squared = NA,
          effect_size = NA,
          effect_size_label = "N/A",
          significance_effect_interpretation = if (is_sig_welch) {
            "Welch's ANOVA is significant; eta-squared is not reported for this branch."
          } else {
            "Welch's ANOVA is not significant; eta-squared is not reported for this branch."
          }
        )
        result_list$anova_table_rows <- list(
          list(
            source = as.character(group_var),
            df = as.numeric(welch_res$parameter[1]),
            statistic = as.numeric(welch_res$statistic),
            p_value = as.numeric(welch_res$p.value),
            formatted_p = fmt_p_value(as.numeric(welch_res$p.value)),
            signif_code = signif_code_from_p(as.numeric(welch_res$p.value)),
            is_residual = FALSE
          )
        )
        
        # 4. Games-Howell Post-hoc Test (run only when omnibus Welch ANOVA is significant)
        if (is_sig_welch) {
          # Implement Games-Howell test manually
          gh_results <- list()
          idx <- 1

          for (i in 1:(n_groups - 1)) {
            for (j in (i + 1):n_groups) {
              g1 <- groups[i]
              g2 <- groups[j]

              x1 <- data[[response_var]][data[[group_var]] == g1]
              x2 <- data[[response_var]][data[[group_var]] == g2]

              n1 <- length(x1)
              n2 <- length(x2)
              m1 <- mean(x1, na.rm = TRUE)
              m2 <- mean(x2, na.rm = TRUE)
              v1 <- var(x1, na.rm = TRUE)
              v2 <- var(x2, na.rm = TRUE)

              # Mean difference
              diff <- m1 - m2

              # Standard error
              se <- sqrt(v1 / n1 + v2 / n2)

              # t-statistic
              t_stat <- diff / se

              # Welch-Satterthwaite degrees of freedom
              df <- (v1 / n1 + v2 / n2)^2 / ((v1 / n1)^2 / (n1 - 1) + (v2 / n2)^2 / (n2 - 1))

              # Two-tailed p-value
              p_val <- 2 * pt(-abs(t_stat), df)

              # Tukey adjustment for multiple comparisons
              n_comparisons <- n_groups * (n_groups - 1) / 2
              p_adj <- pmin(1, p_val * n_comparisons)

              # Confidence interval
              q_crit <- qtukey(1 - alpha_val, n_groups, df) / sqrt(2)
              ci_half <- q_crit * se

              gh_results[[idx]] <- list(
                comparison = paste(g1, "-", g2),
                group1 = as.character(g1),
                group2 = as.character(g2),
                diff = diff,
                se = se,
                t_stat = t_stat,
                df = df,
                lwr = diff - ci_half,
                upr = diff + ci_half,
                p_adj = p_adj,
                formatted_p = if (p_adj < 0.0001) format(p_adj, scientific = TRUE, digits = 4) else format(round(p_adj, 4), nsmall = 4),
                is_significant = (p_adj < alpha_val)
              )
              idx <- idx + 1
            }
          }
          if (inferential_significant_only) {
            gh_results <- Filter(function(x) isTRUE(x$is_significant), gh_results)
          }
          if (length(gh_results) > 0) result_list$games_howell <- gh_results

          # 5. Generate Boxplot with significance letters for Games-Howell
          tryCatch({
            ensure_optional_pkg("ggplot2", "Games-Howell post-hoc plot")
            ensure_optional_pkg("multcompView", "Games-Howell compact-letter display")

            group_levels <- as.character(groups)
            p_matrix <- matrix(1, nrow = length(group_levels), ncol = length(group_levels), dimnames = list(group_levels, group_levels))
            diag(p_matrix) <- 0

            for (gh_item in gh_results) {
              g1_name <- as.character(gh_item$group1)
              g2_name <- as.character(gh_item$group2)
              p_adj_val <- suppressWarnings(as.numeric(gh_item$p_adj))
              if (is.na(p_adj_val) || !is.finite(p_adj_val)) p_adj_val <- 1
              if ((g1_name %in% rownames(p_matrix)) && (g2_name %in% colnames(p_matrix))) {
                p_matrix[g1_name, g2_name] <- p_adj_val
                p_matrix[g2_name, g1_name] <- p_adj_val
              }
            }

            cld_obj <- multcompView::multcompLetters(p_matrix < alpha_val)
            cld_letters <- cld_obj$Letters
            cld_df <- data.frame(
              group = names(cld_letters),
              letter = as.character(cld_letters),
              stringsAsFactors = FALSE
            )

            max_y_df <- aggregate(as.formula(paste(response_var, "~", group_var)), data = data, max, na.rm = TRUE)
            colnames(max_y_df) <- c("group", "y_pos")
            cld_df <- merge(cld_df, max_y_df, by = "group", all.x = TRUE)

            y_range <- range(data[[response_var]], na.rm = TRUE)
            y_offset <- if (all(is.finite(y_range))) max(diff(y_range) * 0.05, .Machine$double.eps) else 0.05
            cld_df$y_pos <- as.numeric(cld_df$y_pos) + y_offset

            group_levels_plot <- levels(as.factor(data[[group_var]]))
            group_fill_values <- get_level_color_map(
              group_var,
              group_levels_plot,
              pick_cols(length(group_levels_plot))
            )
            group_color_intensity <- get_custom_plot_intensity("three_group_group_color_intensity", 1)
            group_fill_values <- apply_intensity_to_color_map(group_fill_values, group_color_intensity)
            three_group_box_border_color <- get_custom_plot_color("three_group_box_border_color", "#1f2937")
            three_group_outlier_color <- get_custom_plot_color("three_group_outlier_color", "#f59e0b")
            three_group_mean_overlay_color <- get_custom_plot_color("three_group_mean_overlay_color", "#dc2626")
            three_group_label_color <- get_custom_plot_color("three_group_label_color", "#0f172a")

            output_image_param <- gsub("\\.png$", "_games_howell.png", output_image)

            p <- ggplot(data, aes(x = .data[[group_var]], y = .data[[response_var]])) +
              geom_boxplot(
                aes(fill = .data[[group_var]]),
                alpha = 0.8,
                color = three_group_box_border_color,
                outlier.colour = three_group_outlier_color
              ) +
              scale_fill_manual(values = group_fill_values, drop = FALSE) +
              stat_summary(
                fun = mean,
                geom = "crossbar",
                width = 0.78,
                color = three_group_mean_overlay_color,
                linetype = "dashed",
                linewidth = 0.3
              ) +
              geom_text(
                data = cld_df,
                aes(x = group, y = y_pos, label = letter),
                size = 4,
                vjust = -0.4,
                fontface = "bold",
                color = three_group_label_color
              ) +
              labs(
                title = "Games-Howell Post-hoc Test Results",
                subtitle = paste("Welch ANOVA F =", round(as.numeric(welch_res$statistic), 2), ", p =", format(as.numeric(welch_res$p.value), digits = 4)),
                x = group_var,
                y = response_var
              ) +
              theme_bw() +
              theme(
                panel.grid.major = element_blank(),
                panel.grid.minor = element_blank(),
                legend.position = "none",
                plot.title = element_text(face = "bold", size = 14),
                axis.title = element_text(face = "bold")
              )

            custom_ggsave(output_image_param, plot = p, width = 10, height = 8, dpi = 300, device = "png")
            result_list$plot_generated <- TRUE
            result_list$plot_path <- output_image_param
          }, error = function(e) {
            result_list$plot_error <- e$message
          })
        } else {
          result_list$posthoc_skipped_reason <- "Welch ANOVA was not significant; Games-Howell post-hoc comparisons were skipped."
        }

        # 6. Mean ± selected CI plot for Welch one-way ANOVA
        mean_ci_plot <- create_mean_ci_plot(
          data,
          group_var,
          response_var,
          output_image,
          sprintf("Mean ± %d%% CI Plot: Welch One-Way ANOVA", selected_ci_percent),
          paste("Welch F =", round(as.numeric(welch_res$statistic), 3), "| p =", fmt_p_welch),
          alpha_level = alpha_val
        )
        result_list$mean_ci_plot_generated <- isTRUE(mean_ci_plot$generated)
        if (isTRUE(mean_ci_plot$generated) && !is.null(mean_ci_plot$path)) {
          result_list$mean_ci_plot_path <- mean_ci_plot$path
        } else if (!is.null(mean_ci_plot$error)) {
          result_list$mean_ci_plot_error <- mean_ci_plot$error
        }

      }
    }
  }
  }
  }

  if (!use_parametric_path) {
    result_list$path_taken <- "non-parametric"

    if (is_factorial && factorial_design %in% c("within", "mixed")) {
      if (is.null(subject_var) || !(subject_var %in% colnames(data))) {
        stop(sprintf("ART non-parametric %s design requires a Subject ID variable.", factorial_design))
      }

      result_list$test_type <- "art_factorial"
      result_list$is_factorial <- TRUE
      result_list$factor1 <- group_var
      result_list$factor2 <- group_var2
      result_list$factorial_design_type <- factorial_design
      result_list$art <- TRUE

      data[[subject_var]] <- as.factor(data[[subject_var]])

      fmt_p <- function(pv) {
        if (is.na(pv)) return("N/A")
        if (pv < 0.0001) return(format(pv, scientific = TRUE, digits = 4))
        format(round(pv, 4), nsmall = 4)
      }

      eta_label <- function(val) {
        if (is.na(val)) return("unknown")
        if (val < 0.01) return("negligible")
        if (val < 0.06) return("small")
        if (val < 0.14) return("medium")
        "large"
      }

      # ART-like alignment by removing nuisance fixed effects, then ranking.
      align_effect <- function(which_effect) {
        if (which_effect == "A") {
          nuisance_formula <- as.formula(paste(response_var, "~", group_var2, "+", paste(group_var, group_var2, sep = ":")))
        } else if (which_effect == "B") {
          nuisance_formula <- as.formula(paste(response_var, "~", group_var, "+", paste(group_var, group_var2, sep = ":")))
        } else {
          nuisance_formula <- as.formula(paste(response_var, "~", group_var, "+", group_var2))
        }
        mod <- tryCatch(lm(nuisance_formula, data = data), error = function(e) NULL)
        if (is.null(mod)) return(rep(NA_real_, nrow(data)))
        resid(mod)
      }

      data$..art_A <- rank(align_effect("A"), ties.method = "average")
      data$..art_B <- rank(align_effect("B"), ties.method = "average")
      data$..art_AB <- rank(align_effect("AB"), ties.method = "average")

      if (factorial_design == "mixed") {
        formula_a <- paste("..art_A ~", group_var, "*", group_var2, "+ Error(", subject_var, "/", group_var2, ")")
        formula_b <- paste("..art_B ~", group_var, "*", group_var2, "+ Error(", subject_var, "/", group_var2, ")")
        formula_ab <- paste("..art_AB ~", group_var, "*", group_var2, "+ Error(", subject_var, "/", group_var2, ")")
      } else {
        formula_a <- paste("..art_A ~", group_var, "*", group_var2, "+ Error(", subject_var, "/(", group_var, "*", group_var2, "))")
        formula_b <- paste("..art_B ~", group_var, "*", group_var2, "+ Error(", subject_var, "/(", group_var, "*", group_var2, "))")
        formula_ab <- paste("..art_AB ~", group_var, "*", group_var2, "+ Error(", subject_var, "/(", group_var, "*", group_var2, "))")
      }

      art_a_summary <- summary(aov(as.formula(formula_a), data = data))
      art_b_summary <- summary(aov(as.formula(formula_b), data = data))
      art_ab_summary <- summary(aov(as.formula(formula_ab), data = data))

      extract_art_term <- function(art_summary, term_label, factor_name = NULL, is_interaction = FALSE) {
        found_tbl <- NULL
        term_idx <- NA
        res_idx <- NA
        for (nm in names(art_summary)) {
          tbl <- art_summary[[nm]][[1]]
          if (!is.null(tbl)) {
            row_names <- trimws(rownames(tbl))
            if (term_label %in% row_names) {
              found_tbl <- tbl
              term_idx <- which(row_names == term_label)[1]
              res_idx <- if ("Residuals" %in% row_names) which(row_names == "Residuals")[1] else NA
              break
            }
          }
        }
        if (is.null(found_tbl)) return(NULL)

        df_num <- as.numeric(found_tbl[term_idx, "Df"])
        df_den <- if (!is.na(res_idx)) as.numeric(found_tbl[res_idx, "Df"]) else NA
        f_val <- as.numeric(found_tbl[term_idx, "F value"])
        p_val <- as.numeric(found_tbl[term_idx, "Pr(>F)"])
        ss_effect <- as.numeric(found_tbl[term_idx, "Sum Sq"])
        ss_error <- if (!is.na(res_idx)) as.numeric(found_tbl[res_idx, "Sum Sq"]) else NA
        eta_sq <- if (!is.na(ss_effect) && !is.na(ss_error) && (ss_effect + ss_error) > 0) ss_effect / (ss_effect + ss_error) else NA
        if (is.na(eta_sq)) eta_sq <- 0
        eta_lbl <- eta_label(eta_sq)
        is_sig <- !is.na(p_val) && (p_val < alpha_val)
        fmt_p_val <- fmt_p(p_val)

        msg <- if (is_interaction) {
          if (is_sig) {
            sprintf("ART: Interaction effect (%s × %s) is significant (F = %.3f, p = %s).", group_var, group_var2, f_val, fmt_p_val)
          } else {
            sprintf("ART: Interaction effect (%s × %s) is NOT significant (F = %.3f, p = %s).", group_var, group_var2, f_val, fmt_p_val)
          }
        } else {
          if (is_sig) {
            sprintf("ART: Main effect of %s is significant (F = %.3f, p = %s).", factor_name, f_val, fmt_p_val)
          } else {
            sprintf("ART: Main effect of %s is NOT significant (F = %.3f, p = %s).", factor_name, f_val, fmt_p_val)
          }
        }

        list(
          factor_name = factor_name,
          f_statistic = as.numeric(f_val),
          df_num = df_num,
          df_den = df_den,
          p_value = p_val,
          formatted_p = fmt_p_val,
          eta_squared = eta_sq,
          effect_size_label = eta_lbl,
          is_significant = is_sig,
          message = msg
        )
      }

      inter_term <- paste(group_var, group_var2, sep = ":")
      main_A <- extract_art_term(art_a_summary, group_var, factor_name = group_var, is_interaction = FALSE)
      main_B <- extract_art_term(art_b_summary, group_var2, factor_name = group_var2, is_interaction = FALSE)
      inter <- extract_art_term(art_ab_summary, inter_term, factor_name = "Interaction", is_interaction = TRUE)
      if (!is.null(main_A)) result_list$main_effect_A <- main_A
      if (!is.null(main_B)) result_list$main_effect_B <- main_B
      if (!is.null(inter)) result_list$interaction <- inter

      art_posthoc <- list()
      add_art_posthoc <- function(rows) {
        if (!is.null(rows) && length(rows) > 0) art_posthoc <<- c(art_posthoc, rows)
      }
      run_factorial_posthoc <- has_significant_factorial_effect(main_A, main_B, inter)

      if (run_factorial_posthoc) {
        if (factorial_design == "mixed") {
          # Main effects on aligned ranks
          add_art_posthoc(calc_pairwise_independent_t(data, group_var, "..art_A", group_var, alpha_val, "holm"))
          add_art_posthoc(calc_pairwise_paired_t(data, subject_var, group_var2, "..art_B", group_var2, alpha_val, "holm"))

          # Simple effects from interaction-aligned ranks
          lvls_a <- levels(as.factor(data[[group_var]]))
          for (lvl in lvls_a) {
            sub_df <- data[data[[group_var]] == lvl, , drop = FALSE]
            add_art_posthoc(calc_pairwise_paired_t(sub_df, subject_var, group_var2, "..art_AB", paste(group_var2, "|", paste0(group_var, "=", lvl)), alpha_val, "holm"))
          }
          lvls_b <- levels(as.factor(data[[group_var2]]))
          for (lvl in lvls_b) {
            sub_df <- data[data[[group_var2]] == lvl, , drop = FALSE]
            add_art_posthoc(calc_pairwise_independent_t(sub_df, group_var, "..art_AB", paste(group_var, "|", paste0(group_var2, "=", lvl)), alpha_val, "holm"))
          }
        } else {
          # Main effects on aligned ranks
          add_art_posthoc(calc_pairwise_paired_t(data, subject_var, group_var, "..art_A", group_var, alpha_val, "holm"))
          add_art_posthoc(calc_pairwise_paired_t(data, subject_var, group_var2, "..art_B", group_var2, alpha_val, "holm"))

          # Simple effects from interaction-aligned ranks
          lvls_b <- levels(as.factor(data[[group_var2]]))
          for (lvl in lvls_b) {
            sub_df <- data[data[[group_var2]] == lvl, , drop = FALSE]
            add_art_posthoc(calc_pairwise_paired_t(sub_df, subject_var, group_var, "..art_AB", paste(group_var, "|", paste0(group_var2, "=", lvl)), alpha_val, "holm"))
          }
          lvls_a <- levels(as.factor(data[[group_var]]))
          for (lvl in lvls_a) {
            sub_df <- data[data[[group_var]] == lvl, , drop = FALSE]
            add_art_posthoc(calc_pairwise_paired_t(sub_df, subject_var, group_var2, "..art_AB", paste(group_var2, "|", paste0(group_var, "=", lvl)), alpha_val, "holm"))
          }
        }
        result_list$posthoc_strategy <- "Effect-aware mode: ART contrasts computed only after significant factorial effects."
        if (length(art_posthoc) > 0) {
          result_list$art_posthoc <- art_posthoc
        }
      } else {
        result_list$posthoc_skipped_reason <- "No significant factorial effect detected; ART post-hoc contrasts were skipped."
      }
    } else if (is_factorial) {
      result_list$test_type <- "scheirer_ray_hare"
      result_list$is_factorial <- TRUE
      result_list$factor1 <- group_var
      result_list$factor2 <- group_var2
      result_list$srh <- TRUE

      fmt_p <- function(pv) {
        if (is.na(pv)) return("N/A")
        if (pv < 0.0001) return(format(pv, scientific = TRUE, digits = 4))
        format(round(pv, 4), nsmall = 4)
      }

      eta_label <- function(val) {
        if (is.na(val)) return("unknown")
        if (val < 0.01) return("negligible")
        if (val < 0.06) return("small")
        if (val < 0.14) return("medium")
        "large"
      }

      rank_df <- data[, c(response_var, group_var, group_var2)]
      rank_df$ranked <- rank(rank_df[[response_var]], ties.method = "average")
      srh_model <- aov(as.formula(paste("ranked ~", group_var, "*", group_var2)), data = rank_df)
      srh_summary <- summary(srh_model)[[1]]
      ss_total <- sum(srh_summary[["Sum Sq"]])
      n_total <- nrow(rank_df)

      extract_srh <- function(term_label, factor_name = NULL, is_interaction = FALSE) {
        row_names <- trimws(rownames(srh_summary))
        term_idx <- which(row_names == term_label)[1]
        if (is.na(term_idx)) return(NULL)

        ss_effect <- as.numeric(srh_summary[term_idx, "Sum Sq"])
        df_val <- as.numeric(srh_summary[term_idx, "Df"])
        h_val <- if (!is.na(ss_effect) && !is.na(ss_total) && ss_total > 0) (ss_effect / ss_total) * (n_total - 1) else NA
        p_val <- if (!is.na(h_val) && !is.na(df_val)) pchisq(h_val, df_val, lower.tail = FALSE) else NA
        eta_sq <- if (!is.na(ss_effect) && !is.na(ss_total) && ss_total > 0) ss_effect / ss_total else NA
        if (is.na(eta_sq)) eta_sq <- 0
        eta_lbl <- eta_label(eta_sq)
        is_sig <- !is.na(p_val) && (p_val < alpha_val)
        fmt_p_val <- fmt_p(p_val)

        msg <- if (is_interaction) {
          if (is_sig) {
            sprintf("Scheirer-Ray-Hare: Interaction effect (%s × %s) is significant (H(%d) = %.3f, p = %s).",
                    group_var, group_var2, df_val, h_val, fmt_p_val)
          } else {
            sprintf("Scheirer-Ray-Hare: Interaction effect (%s × %s) is NOT significant (H(%d) = %.3f, p = %s).",
                    group_var, group_var2, df_val, h_val, fmt_p_val)
          }
        } else {
          if (is_sig) {
            sprintf("Scheirer-Ray-Hare: Main effect of %s is significant (H(%d) = %.3f, p = %s).",
                    factor_name, df_val, h_val, fmt_p_val)
          } else {
            sprintf("Scheirer-Ray-Hare: Main effect of %s is NOT significant (H(%d) = %.3f, p = %s).",
                    factor_name, df_val, h_val, fmt_p_val)
          }
        }

        list(
          factor_name = factor_name,
          f_statistic = as.numeric(h_val),
          df_num = df_val,
          df_den = NA,
          p_value = p_val,
          formatted_p = fmt_p_val,
          eta_squared = eta_sq,
          effect_size_label = eta_lbl,
          is_significant = is_sig,
          message = msg
        )
      }

      main_A <- extract_srh(group_var, factor_name = group_var, is_interaction = FALSE)
      main_B <- extract_srh(group_var2, factor_name = group_var2, is_interaction = FALSE)
      inter_term <- paste(group_var, group_var2, sep = ":")
      inter <- extract_srh(inter_term, factor_name = "Interaction", is_interaction = TRUE)

      if (!is.null(main_A)) result_list$main_effect_A <- main_A
      if (!is.null(main_B)) result_list$main_effect_B <- main_B
      if (!is.null(inter)) result_list$interaction <- inter

      dunn_rows <- list()
      add_dunn <- function(rows) {
        if (!is.null(rows) && length(rows) > 0) dunn_rows <<- c(dunn_rows, rows)
      }
      run_factorial_posthoc <- has_significant_factorial_effect(main_A, main_B, inter)

      if (run_factorial_posthoc) {
        add_dunn(calc_pairwise_dunn(data[[response_var]], data[[group_var]], group_var, alpha_val, "bonferroni"))
        add_dunn(calc_pairwise_dunn(data[[response_var]], data[[group_var2]], group_var2, alpha_val, "bonferroni"))

        lvls_b <- levels(as.factor(data[[group_var2]]))
        for (lvl in lvls_b) {
          sub_df <- data[data[[group_var2]] == lvl, , drop = FALSE]
          add_dunn(calc_pairwise_dunn(sub_df[[response_var]], sub_df[[group_var]], paste(group_var, "|", paste0(group_var2, "=", lvl)), alpha_val, "bonferroni"))
        }
        lvls_a <- levels(as.factor(data[[group_var]]))
        for (lvl in lvls_a) {
          sub_df <- data[data[[group_var]] == lvl, , drop = FALSE]
          add_dunn(calc_pairwise_dunn(sub_df[[response_var]], sub_df[[group_var2]], paste(group_var2, "|", paste0(group_var, "=", lvl)), alpha_val, "bonferroni"))
        }
        result_list$posthoc_strategy <- "Effect-aware mode: Dunn contrasts computed only after significant factorial effects."
        if (length(dunn_rows) > 0) {
          result_list$dunn <- dunn_rows
        }
      } else {
        result_list$posthoc_skipped_reason <- "No significant factorial effect detected; Dunn post-hoc contrasts were skipped."
      }
    } else {
      # Check number of groups
      groups <- unique(data[[group_var]])
      n_groups <- length(groups)
      result_list$n_groups <- n_groups

    # DEBUG LOGGING (REMOVE LATER)
    # cat(paste0("DEBUG: n_groups=", n_groups, ", is_paired=", is_paired, ", subject_var=", ifelse(is.null(subject_var), "NULL", subject_var), "\n"))
    
    if (n_groups == 2) {
       # 2 Groups: Mann-Whitney U or Wilcoxon Signed-Rank
       g1 <- groups[1]
       g2 <- groups[2]
       x1 <- data[[response_var]][data[[group_var]] == g1]
       x2 <- data[[response_var]][data[[group_var]] == g2]
       n1 <- length(x1)
       n2 <- length(x2)
       
       if (is_paired) {
           # Wilcoxon Signed-Rank (Paired Non-Parametric)
           if (length(x1) == length(x2)) {
                wt_res <- wilcox.test(x1, x2, paired = TRUE)
                test_name <- "Wilcoxon Signed-Rank Test"
           } else {
                wt_res <- wilcox.test(x1, x2, paired = FALSE)
                test_name <- paste("Mann-Whitney U Test (Paired fallback due to uneven lengths n1=", length(x1), " n2=", length(x2), ")")
           }
       } else {
           # Mann-Whitney U (Independent Non-Parametric)
           wt_res <- wilcox.test(x1, x2, paired = FALSE)
           test_name <- "Mann-Whitney U Test"
       }
       
       p_val_mw <- wt_res$p.value
       is_sig_mw <- (p_val_mw < alpha_val)
       fmt_p_mw <- if (p_val_mw < 0.0001) format(p_val_mw, scientific = TRUE, digits = 4) else format(round(p_val_mw, 4), nsmall = 4)
       stat_mw <- as.numeric(wt_res$statistic)

       # Effect size: rank-biserial correlation
       rank_biserial <- NA
       rank_biserial_fmt <- "N/A"
       rank_biserial_label <- "N/A"
       rank_biserial_interp <- "Rank-biserial correlation was not computed for this test."
       is_mann_whitney <- grepl("Mann-Whitney", test_name, ignore.case = TRUE)
       is_wilcoxon_signed <- grepl("Wilcoxon Signed-Rank", test_name, ignore.case = TRUE)

       classify_rb_effect <- function(rb_value) {
         rb_abs <- abs(rb_value)
         if (rb_abs < 0.10) {
           "negligible"
         } else if (rb_abs < 0.30) {
           "small"
         } else if (rb_abs < 0.50) {
           "medium"
         } else {
           "large"
         }
       }

       if (is_mann_whitney && !is.na(stat_mw) && (n1 * n2) > 0) {
         rank_biserial <- (2 * stat_mw) / (n1 * n2) - 1
         rank_biserial_fmt <- format(round(rank_biserial, 3), nsmall = 3)
         rank_biserial_label <- classify_rb_effect(rank_biserial)

         direction_text <- if (rank_biserial > 0) {
           sprintf("%s tends to have higher ranks than %s", g1, g2)
         } else if (rank_biserial < 0) {
           sprintf("%s tends to have higher ranks than %s", g2, g1)
         } else {
           sprintf("%s and %s show similar rank tendencies", g1, g2)
         }

         rank_biserial_interp <- sprintf(
           "Rank-biserial correlation = %s (%s effect); %s.",
           rank_biserial_fmt,
           rank_biserial_label,
           direction_text
         )
       }

       if (is_wilcoxon_signed && !is.na(stat_mw)) {
         paired_complete <- complete.cases(x1, x2)
         diffs <- x1[paired_complete] - x2[paired_complete]
         diffs <- diffs[!is.na(diffs)]
         diffs <- diffs[diffs != 0]
         n_eff <- length(diffs)

         if (n_eff > 0) {
           total_rank_sum <- n_eff * (n_eff + 1) / 2
           rank_biserial <- (2 * stat_mw - total_rank_sum) / total_rank_sum
           rank_biserial_fmt <- format(round(rank_biserial, 3), nsmall = 3)
           rank_biserial_label <- classify_rb_effect(rank_biserial)

           direction_text <- if (rank_biserial > 0) {
             sprintf("%s tends to be higher than %s across pairs", g1, g2)
           } else if (rank_biserial < 0) {
             sprintf("%s tends to be higher than %s across pairs", g2, g1)
           } else {
             sprintf("%s and %s show balanced paired differences", g1, g2)
           }

           rank_biserial_interp <- sprintf(
             "Rank-biserial correlation = %s (%s effect); %s.",
             rank_biserial_fmt,
             rank_biserial_label,
             direction_text
           )
         } else {
           rank_biserial_interp <- "Rank-biserial correlation was not computed because all paired differences were zero."
         }
       }
       
       msg_mw <- if (is_sig_mw) sprintf("%s shows a significant difference (p = %s < %f).", test_name, fmt_p_mw, alpha_val)
       else sprintf("%s shows NO significant difference (p = %s >= %f).", test_name, fmt_p_mw, alpha_val)
       
       res_obj <- list(
            test_name = test_name,
            statistic = stat_mw,
            p_value = p_val_mw,
            formatted_p = fmt_p_mw,
            message = msg_mw,
            is_significant = is_sig_mw,
            group1 = g1,
            group2 = g2,
            median1 = median(x1, na.rm=TRUE),
            median2 = median(x2, na.rm=TRUE),
            rank_biserial = rank_biserial,
            rank_biserial_formatted = rank_biserial_fmt,
            rank_biserial_effect = rank_biserial_label,
            rank_biserial_interpretation = rank_biserial_interp
       )
       
       if (is_paired) {
           result_list$wilcoxon <- res_obj
       } else {
           result_list$mann_whitney <- res_obj
           mw_subtitle <- paste(
             "U =",
             if (is.finite(stat_mw)) format(round(stat_mw, 3), nsmall = 3) else "NA",
             "| p =",
             fmt_p_mw
           )
           mw_plot <- create_mann_whitney_box_raw_plot(
             data,
             group_var,
             response_var,
             output_image,
             "Mann-Whitney U: Boxplot + Raw Points",
             mw_subtitle
           )
           result_list$mann_whitney_boxplot_generated <- isTRUE(mw_plot$generated)
           if (isTRUE(mw_plot$generated) && !is.null(mw_plot$path)) {
             result_list$mann_whitney_boxplot_path <- mw_plot$path
           } else if (!is.null(mw_plot$error)) {
             result_list$mann_whitney_boxplot_error <- mw_plot$error
           }
       }

       two_group_plot <- create_two_group_publication_plot(
         data = data,
         group_var = group_var,
         response_var = response_var,
         result_list = result_list,
         base_output_image = output_image,
         alpha_level = alpha_val,
         is_paired = is_paired,
         subject_var = subject_var
       )
       result_list$two_group_publication_plot_generated <- isTRUE(two_group_plot$generated)
       result_list$two_group_publication_plot_paired_overlay <- isTRUE(two_group_plot$paired_overlay)
       if (!is.null(two_group_plot$pairing_method) && nzchar(as.character(two_group_plot$pairing_method))) {
         result_list$two_group_publication_plot_pairing_method <- as.character(two_group_plot$pairing_method)
       }
       if (!is.null(two_group_plot$paired_n) && is.finite(as.numeric(two_group_plot$paired_n))) {
         result_list$two_group_publication_plot_paired_n <- as.integer(two_group_plot$paired_n)
       }
       if (isTRUE(two_group_plot$generated) && !is.null(two_group_plot$path)) {
         result_list$two_group_publication_plot_path <- two_group_plot$path
         result_list$plot_generated <- TRUE
         result_list$plot_path <- two_group_plot$path
         if (is_paired) {
           result_list$wilcoxon_plot_generated <- TRUE
           result_list$wilcoxon_plot_path <- two_group_plot$path
         } else {
           result_list$mann_whitney_boxplot_generated <- TRUE
           result_list$mann_whitney_boxplot_path <- two_group_plot$path
         }
       } else if (!is.null(two_group_plot$error)) {
         result_list$two_group_publication_plot_error <- two_group_plot$error
       }
       
    } else {
        # >2 Groups: Repeated Measures or Independent
        if (is_paired) {
             # FRIEDMAN TEST (Repeated Measures Non-Parametric)
             if (is.null(subject_var)) {
                 # Fallback if no subject ID provided
                 msg_err <- "Friedman Test requires a Subject ID variable. Please select one in the UI. Falling back to Kruskal-Wallis (Independent)."
                 # Fallback code same as K-W below
                 kw_res <- kruskal.test(as.formula(paste(response_var, "~", group_var)), data = data)
                 p_val_kw <- kw_res$p.value
                 is_sig_kw <- (p_val_kw < alpha_val)
                 fmt_p_kw <- if (p_val_kw < 0.0001) format(p_val_kw, scientific = TRUE, digits = 4) else format(round(p_val_kw, 4), nsmall = 4)
                 
                 result_list$friedman <- list(
                     error = TRUE,
                     message = msg_err,
                     fallback_kruskal = list(statistic = as.numeric(kw_res$statistic), p_value = p_val_kw, formatted_p = fmt_p_kw, is_significant = is_sig_kw)
                 )
             } else {
                 # Check if subject var exists
                 if (!subject_var %in% colnames(data)) {
                      stop(paste("Subject variable not found:", subject_var))
                 }
                 
                 # Friedman test formula: response ~ group | subject
                 # R's friedman.test uses formula: y ~ groups | blocks
                 f_res <- friedman.test(as.formula(paste(response_var, "~", group_var, "|", subject_var)), data = data)
                 
                 p_val_f <- f_res$p.value
                 is_sig_f <- (p_val_f < alpha_val)
                 fmt_p_f <- if (p_val_f < 0.0001) format(p_val_f, scientific = TRUE, digits = 4) else format(round(p_val_f, 4), nsmall = 4)
                 
                 msg_f <- if (is_sig_f) sprintf("Friedman test shows a significant difference (p = %s < %f).", fmt_p_f, alpha_val)
                 else sprintf("Friedman test shows NO significant difference (p = %s >= %f).", fmt_p_f, alpha_val)
                 
                 result_list$friedman <- list(
                     statistic = as.numeric(f_res$statistic),
                     p_value = p_val_f,
                     formatted_p = fmt_p_f,
                     df = as.numeric(f_res$parameter),
                     message = msg_f,
                     is_significant = is_sig_f
                 )
                 result_list$test_type <- "friedman"
                 
                 # Post-hoc: Nemenyi test (only when Friedman is significant)
                 wide <- reshape(data, idvar = subject_var, timevar = group_var, direction = "wide")
                 val_cols <- grep(paste0("^", response_var, "\\."), names(wide), value = TRUE)
                 if (length(val_cols) >= 2) {
                     groups <- sub(paste0("^", response_var, "\\."), "", val_cols)
                     mat <- as.matrix(wide[, val_cols])
                     complete_idx <- apply(mat, 1, function(x) all(!is.na(x)))
                     mat <- mat[complete_idx, , drop = FALSE]
                     n_blocks <- nrow(mat)
                     k_groups <- ncol(mat)
                     
                     if (n_blocks > 1 && k_groups > 1 && is_sig_f) {
                         rank_mat <- t(apply(mat, 1, function(x) rank(x, ties.method = "average")))
                         colnames(rank_mat) <- groups
                         avg_ranks <- colMeans(rank_mat)

                         denom <- sqrt(k_groups * (k_groups + 1) / (6 * n_blocks))
                         pw_list <- list()
                         idx <- 1

                         for (i in 1:(k_groups - 1)) {
                             for (j in (i + 1):k_groups) {
                                 diff_r <- abs(avg_ranks[i] - avg_ranks[j])
                                 q_stat <- diff_r / denom
                                 p_adj <- 1 - ptukey(q_stat * sqrt(2), k_groups, Inf)
                                 if (is.nan(p_adj) || is.na(p_adj)) p_adj <- 1
                                 if (p_adj < 0) p_adj <- 0
                                 if (p_adj > 1) p_adj <- 1
                                 pw_list[[idx]] <- list(
                                     comparison = paste(names(avg_ranks)[i], "-", names(avg_ranks)[j]),
                                     statistic = q_stat,
                                     p_adj = p_adj,
                                     formatted_p = if (p_adj < 0.0001) format(p_adj, scientific = TRUE, digits = 4) else format(round(p_adj, 4), nsmall = 4),
                                     is_significant = (p_adj < alpha_val)
                                 )
                                 idx <- idx + 1
                             }
                         }
                         if (inferential_significant_only) {
                           pw_list <- Filter(function(x) isTRUE(x$is_significant), pw_list)
                         }
                         result_list$friedman_posthoc <- pw_list
                     } else if (n_blocks > 1 && k_groups > 1 && !is_sig_f) {
                       result_list$posthoc_skipped_reason <- "Friedman test was not significant; Nemenyi post-hoc comparisons were skipped."
                     }

                     # Friedman visualization: spaghetti plot + median ± IQR
                     if (n_blocks > 1 && k_groups > 1) {
                         friedman_plot_df <- data.frame(
                             SubjectID = rep(wide[[subject_var]][complete_idx], times = k_groups),
                             Condition = factor(rep(groups, each = n_blocks), levels = groups),
                             Value = as.numeric(as.vector(mat)),
                             stringsAsFactors = FALSE
                         )
                         friedman_plot <- create_friedman_spaghetti_iqr_plot(
                             friedman_plot_df,
                             "SubjectID",
                             "Condition",
                             "Value",
                             output_image,
                             "Friedman Spaghetti Plot + Median ± IQR",
                             paste("Friedman chi-squared =", round(as.numeric(f_res$statistic), 3), "| p =", fmt_p_f)
                         )
                         result_list$friedman_spaghetti_iqr_plot_generated <- isTRUE(friedman_plot$generated)
                         if (isTRUE(friedman_plot$generated) && !is.null(friedman_plot$path)) {
                             result_list$friedman_spaghetti_iqr_plot_path <- friedman_plot$path
                         } else if (!is.null(friedman_plot$error)) {
                             result_list$friedman_spaghetti_iqr_plot_error <- friedman_plot$error
                         }
                     }
                 }
             }
         } else {
             # Kruskal-Wallis (Independent Non-Parametric) -> Existing Logic
             kw_res <- kruskal.test(as.formula(paste(response_var, "~", group_var)), data = data)
             p_val_kw <- kw_res$p.value
             is_sig_kw <- (p_val_kw < alpha_val)
             fmt_p_kw <- if (p_val_kw < 0.0001) format(p_val_kw, scientific = TRUE, digits = 4) else format(round(p_val_kw, 4), nsmall = 4)
             k <- as.numeric(kw_res$parameter) + 1
             n <- nrow(data)
             epsilon_squared <- (as.numeric(kw_res$statistic) - k + 1) / (n - k)
             
             # Interpretation
             epsilon_label <- "unknown"
             if (!is.na(epsilon_squared)) {
                 if (epsilon_squared < 0.01) {
                     epsilon_label <- "negligible"
                 } else if (epsilon_squared < 0.06) {
                     epsilon_label <- "small"
                 } else if (epsilon_squared < 0.14) {
                     epsilon_label <- "medium"
                 } else {
                     epsilon_label <- "large"
                 }
             }
             
             msg_kw <- if (is_sig_kw) sprintf("Kruskal-Wallis test shows a significant difference (p = %s < %f). Effect size: %s (epsilon-squared = %.3f).", fmt_p_kw, alpha_val, epsilon_label, epsilon_squared)
             else sprintf("Kruskal-Wallis test shows NO significant difference (p = %s >= %f). Effect size: %s (epsilon-squared = %.3f).", fmt_p_kw, alpha_val, epsilon_label, epsilon_squared)

             result_list$kruskal <- list(
                 statistic = as.numeric(kw_res$statistic), 
                 p_value = p_val_kw, 
                 formatted_p = fmt_p_kw, 
                 df = as.numeric(kw_res$parameter),
                 message = msg_kw,
                 is_significant = is_sig_kw,
                 epsilon_squared = epsilon_squared,
                 effect_size_label = epsilon_label
             )
             result_list$test_type <- "kruskal_wallis"
             result_list$descriptive_table_publication <- create_publication_descriptive_table(
               data,
               group_var,
               response_var,
               ci_level = selected_ci_level
             )
         }
    
         if (!is_paired) {
            run_dunn_posthoc <- !is.null(result_list$kruskal) && isTRUE(result_list$kruskal$is_significant)
            if (run_dunn_posthoc) {
              ensure_optional_pkg("dunn.test", "Kruskal Dunn post-hoc")
              d_res <- tryCatch({
                res <- NULL
                suppressWarnings(suppressMessages(capture.output({
                  res <- dunn.test::dunn.test(data[[response_var]], data[[group_var]], method = "bonferroni", list = TRUE, table = FALSE)
                })))
                res
              }, error = function(e) NULL)
              if (is.null(d_res)) {
                d_res <- list(comparisons = character(0), Z = numeric(0), P.adjusted = numeric(0))
              }

              dunn_list <- list()
              for (i in seq_along(d_res$comparisons)) {
                p_adj_val <- d_res$P.adjusted[i]
                comparison_txt <- as.character(d_res$comparisons[i])
                comp_parts <- strsplit(comparison_txt, "\\s*-\\s*")[[1]]
                comp_parts <- trimws(comp_parts)
                comp_g1 <- if (length(comp_parts) >= 1) comp_parts[1] else NA_character_
                comp_g2 <- if (length(comp_parts) >= 2) comp_parts[2] else NA_character_
                dunn_list[[i]] <- list(
                  comparison = comparison_txt,
                  group1 = comp_g1,
                  group2 = comp_g2,
                  statistic = as.numeric(d_res$Z[i]),
                  z_value = as.numeric(d_res$Z[i]),
                  p_adj = p_adj_val,
                  formatted_p = if (p_adj_val < 0.0001) format(p_adj_val, scientific = TRUE, digits = 4) else format(round(p_adj_val, 4), nsmall = 4),
                  is_significant = (p_adj_val < alpha_val)
                )
              }
              if (inferential_significant_only) {
                dunn_list <- Filter(function(x) isTRUE(x$is_significant), dunn_list)
              }
              if (length(dunn_list) > 0) result_list$dunn <- dunn_list

              # 6. Generate Dunn publication plot (CLD + mean CI + median)
              if (length(d_res$comparisons) > 0) {
                dunn_plot_error <- NULL
                tryCatch({
                  ensure_optional_pkg("ggplot2", "Dunn post-hoc plot")
                  ensure_optional_pkg("multcompView", "Dunn compact-letter display")

                  dunn_plot_df <- data[, c(group_var, response_var), drop = FALSE]
                  colnames(dunn_plot_df) <- c("group", "value")
                  dunn_plot_df$value <- suppressWarnings(as.numeric(as.character(dunn_plot_df$value)))
                  dunn_plot_df <- dunn_plot_df[!is.na(dunn_plot_df$group) & is.finite(dunn_plot_df$value), , drop = FALSE]
                  dunn_plot_df$group <- as.factor(as.character(dunn_plot_df$group))
                  group_levels_plot <- levels(dunn_plot_df$group)
                  if (length(group_levels_plot) < 2) {
                    stop("Dunn publication plot requires at least two groups with valid numeric data.")
                  }

                  p_matrix <- matrix(
                    1,
                    nrow = length(group_levels_plot),
                    ncol = length(group_levels_plot),
                    dimnames = list(group_levels_plot, group_levels_plot)
                  )
                  diag(p_matrix) <- 0
                  for (i in seq_along(d_res$comparisons)) {
                    comp_text <- as.character(d_res$comparisons[i])
                    comp_parts <- strsplit(comp_text, "\\s*-\\s*")[[1]]
                    comp_parts <- trimws(comp_parts)
                    if (length(comp_parts) < 2) next
                    g1_name <- comp_parts[1]
                    g2_name <- comp_parts[2]
                    p_adj_val <- suppressWarnings(as.numeric(d_res$P.adjusted[i]))
                    if (!is.finite(p_adj_val)) p_adj_val <- 1
                    if ((g1_name %in% rownames(p_matrix)) && (g2_name %in% colnames(p_matrix))) {
                      p_matrix[g1_name, g2_name] <- p_adj_val
                      p_matrix[g2_name, g1_name] <- p_adj_val
                    }
                  }
                  cld_obj <- multcompView::multcompLetters(p_matrix < alpha_val)
                  cld_letters <- cld_obj$Letters
                  if (is.null(cld_letters)) {
                    cld_letters <- setNames(rep("", length(group_levels_plot)), group_levels_plot)
                  }

                  dunn_summary_rows <- lapply(group_levels_plot, function(g) {
                    vals <- dunn_plot_df$value[dunn_plot_df$group == g]
                    vals <- vals[is.finite(vals)]
                    n <- length(vals)
                    if (n == 0) return(NULL)
                    m <- mean(vals, na.rm = TRUE)
                    s <- if (n > 1) sd(vals, na.rm = TRUE) else NA_real_
                    med <- median(vals, na.rm = TRUE)
                    q1 <- as.numeric(stats::quantile(vals, probs = 0.25, na.rm = TRUE, names = FALSE, type = 7))
                    q3 <- as.numeric(stats::quantile(vals, probs = 0.75, na.rm = TRUE, names = FALSE, type = 7))
                    se <- if (is.finite(s) && n > 0) s / sqrt(n) else NA_real_
                    t_crit <- if (n > 1) stats::qt(selected_ci_prob, df = n - 1) else NA_real_
                    ci_half <- if (is.finite(se) && is.finite(t_crit)) se * t_crit else NA_real_
                    ci_low <- if (is.finite(ci_half)) m - ci_half else m
                    ci_up <- if (is.finite(ci_half)) m + ci_half else m
                    whisker_top <- as.numeric(grDevices::boxplot.stats(vals)$stats[5])
                    list(
                      group = as.character(g),
                      n = as.numeric(n),
                      mean = as.numeric(m),
                      median = as.numeric(med),
                      q1 = as.numeric(q1),
                      q3 = as.numeric(q3),
                      ci_low = as.numeric(ci_low),
                      ci_up = as.numeric(ci_up),
                      whisker_top = as.numeric(whisker_top)
                    )
                  })
                  dunn_summary_rows <- Filter(Negate(is.null), dunn_summary_rows)
                  if (length(dunn_summary_rows) == 0) {
                    stop("No valid group summaries available for Dunn publication plot.")
                  }
                  dunn_summary_df <- data.frame(
                    group = factor(sapply(dunn_summary_rows, function(r) r$group), levels = group_levels_plot),
                    n = as.numeric(sapply(dunn_summary_rows, function(r) r$n)),
                    mean = as.numeric(sapply(dunn_summary_rows, function(r) r$mean)),
                    median = as.numeric(sapply(dunn_summary_rows, function(r) r$median)),
                    q1 = as.numeric(sapply(dunn_summary_rows, function(r) r$q1)),
                    q3 = as.numeric(sapply(dunn_summary_rows, function(r) r$q3)),
                    ci_low = as.numeric(sapply(dunn_summary_rows, function(r) r$ci_low)),
                    ci_up = as.numeric(sapply(dunn_summary_rows, function(r) r$ci_up)),
                    whisker_top = as.numeric(sapply(dunn_summary_rows, function(r) r$whisker_top)),
                    stringsAsFactors = FALSE
                  )
                  dunn_summary_df$letters <- cld_letters[as.character(dunn_summary_df$group)]
                  dunn_summary_df$letters[is.na(dunn_summary_df$letters)] <- ""
                  y_vals_dunn <- dunn_plot_df$value
                  y_range <- range(y_vals_dunn, na.rm = TRUE)
                  y_span <- diff(y_range)
                  if (!is.finite(y_span) || y_span <= 0) y_span <- max(abs(y_range), na.rm = TRUE)
                  if (!is.finite(y_span) || y_span <= 0) y_span <- 1
                  y_offset <- max(y_span * 0.04, 0.04)
                  dunn_summary_df$label_y <- as.numeric(dunn_summary_df$whisker_top) + y_offset

                  dunn_plot_labels_cfg <- to_plain_list(resolve_labels_for_plot("dunn_plot"))
                  dunn_show_box <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_box", TRUE)
                  dunn_show_raw_points <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_raw_points", TRUE)
                  dunn_show_mean_ci <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_mean_ci", TRUE)
                  dunn_show_mean_point <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_mean_point", TRUE)
                  dunn_show_median <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_median", TRUE)
                  dunn_show_violin_right <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_violin_right", FALSE)
                  dunn_show_points_left <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_points_left", TRUE)
                  dunn_show_violin_replace_box <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_violin_replace_box", FALSE)
                  dunn_show_posthoc_letters <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_posthoc_letters", TRUE)
                  dunn_show_caption <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_caption", TRUE)
                  dunn_show_annotation_panel <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_annotation_panel", TRUE)
                  dunn_show_effect_line <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_effect_line", TRUE)
                  dunn_show_stat_guides_mean <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_stat_guides_mean", FALSE)
                  dunn_show_stat_guides_median <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_stat_guides_median", FALSE)
                  dunn_show_stat_guides_q1 <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_stat_guides_q1", FALSE)
                  dunn_show_stat_guides_q3 <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_stat_guides_q3", FALSE)
                  dunn_show_stat_guides_ci_low <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_stat_guides_ci_low", FALSE)
                  dunn_show_stat_guides_ci_high <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_stat_guides_ci_high", FALSE)
                  dunn_show_stat_guides_values <- resolve_plot_element_flag(dunn_plot_labels_cfg, "show_stat_guides_values", FALSE)
                  use_dunn_violin_replace <- isTRUE(dunn_show_violin_replace_box)
                  use_dunn_violin_side <- isTRUE(dunn_show_violin_right) && !isTRUE(use_dunn_violin_replace)

                  group_fill_values <- get_level_color_map(
                    group_var,
                    group_levels_plot,
                    pick_cols(length(group_levels_plot))
                  )
                  group_color_intensity <- get_custom_plot_intensity("three_group_group_color_intensity", 1)
                  group_fill_values <- apply_intensity_to_color_map(group_fill_values, group_color_intensity)
                  three_group_box_border_color <- get_custom_plot_color("three_group_box_border_color", "#1f2937")
                  three_group_outlier_color <- get_custom_plot_color("three_group_outlier_color", "#f59e0b")
                  three_group_mean_overlay_color <- get_custom_plot_color("three_group_mean_overlay_color", "#dc2626")
                  three_group_label_color <- get_custom_plot_color("three_group_label_color", "#0f172a")
                  three_group_jitter_color <- NA_character_
                  three_group_jitter_size <- get_custom_plot_point_size("three_group_jitter_size", 2.4)
                  three_group_jitter_use_box <- get_custom_plot_flag("three_group_jitter_use_box", FALSE)
                  three_group_ci_point_color <- get_custom_plot_color("three_group_ci_point_color", three_group_mean_overlay_color)
                  three_group_ci_errorbar_color <- get_custom_plot_color("three_group_ci_errorbar_color", "#334155")
                  three_group_guide_mean_color <- get_custom_plot_color("three_group_guide_mean_color", "#2563eb")
                  three_group_guide_median_color <- get_custom_plot_color("three_group_guide_median_color", "#0f766e")
                  three_group_guide_q1_color <- get_custom_plot_color("three_group_guide_q1_color", "#7c3aed")
                  three_group_guide_q3_color <- get_custom_plot_color("three_group_guide_q3_color", "#ea580c")
                  three_group_guide_ci_low_color <- get_custom_plot_color("three_group_guide_ci_low_color", "#0284c7")
                  three_group_guide_ci_high_color <- get_custom_plot_color("three_group_guide_ci_high_color", "#0369a1")
                  three_group_guide_line_type <- get_custom_plot_line_type("three_group_guide_line_type", "dashed")
                  three_group_guide_line_width <- get_custom_plot_line_width("three_group_guide_line_width", 0.62)
                  use_dunn_jitter_override <- FALSE
                  if (!isTRUE(three_group_jitter_use_box)) {
                    three_group_jitter_override <- plot_colors_list[["three_group_jitter_color"]]
                    if (!is.null(three_group_jitter_override)) {
                      three_group_jitter_candidate <- trimws(as.character(three_group_jitter_override[1]))
                      if (is_valid_color_value(three_group_jitter_candidate)) {
                        three_group_jitter_color <- three_group_jitter_candidate
                        use_dunn_jitter_override <- TRUE
                      }
                    }
                  }
                  if (!is_valid_color_value(three_group_ci_point_color)) three_group_ci_point_color <- three_group_mean_overlay_color
                  if (!is_valid_color_value(three_group_ci_errorbar_color)) three_group_ci_errorbar_color <- "#334155"

                  output_image_dunn <- gsub("\\.png$", "_dunn.png", output_image)

                  kw_stat_val <- suppressWarnings(as.numeric(kw_res$statistic))
                  kw_p_val <- suppressWarnings(as.numeric(kw_res$p.value))
                  kw_p_fmt <- if (is.finite(kw_p_val) && kw_p_val < 0.0001) {
                    format(kw_p_val, scientific = TRUE, digits = 4)
                  } else if (is.finite(kw_p_val)) {
                    format(round(kw_p_val, 4), nsmall = 4)
                  } else {
                    "NA"
                  }
                  epsilon_val <- suppressWarnings(as.numeric(result_list$kruskal$epsilon_squared))

                  dunn_caption_parts <- c(
                    "Post-hoc grouping is shown with compact letters.",
                    "Groups sharing the same letter are not significantly different."
                  )
                  if (isTRUE(dunn_show_effect_line) && is.finite(epsilon_val)) {
                    dunn_caption_parts <- c(
                      dunn_caption_parts,
                      paste0("Epsilon-squared = ", format(round(epsilon_val, 3), nsmall = 3), ".")
                    )
                  }
                  dunn_caption <- paste(dunn_caption_parts, collapse = "  ")
                  dunn_annotation_lines <- c(
                    paste0("K-W chi-sq = ", if (is.finite(kw_stat_val)) format(round(kw_stat_val, 3), nsmall = 3) else "NA"),
                    paste0("p = ", kw_p_fmt),
                    paste0("groups = ", length(group_levels_plot)),
                    paste0("n = ", nrow(dunn_plot_df))
                  )
                  if (isTRUE(dunn_show_effect_line) && is.finite(epsilon_val)) {
                    dunn_annotation_lines <- c(
                      dunn_annotation_lines,
                      paste0("epsilon-squared = ", format(round(epsilon_val, 3), nsmall = 3))
                    )
                  }
                  box_width_value <- 0.56
                  violin_width_value <- 0.48
                  violin_nudge_value <- 0.22
                  point_left_nudge_value <- -0.22
                  if (isTRUE(use_dunn_violin_replace)) {
                    box_width_value <- if (isTRUE(dunn_show_points_left)) 0.46 else 0.56
                    violin_width_value <- if (isTRUE(dunn_show_points_left)) 0.52 else 0.62
                    violin_nudge_value <- 0
                    if (isTRUE(dunn_show_points_left)) point_left_nudge_value <- -0.24
                  } else if (isTRUE(use_dunn_violin_side) && isTRUE(dunn_show_points_left)) {
                    box_width_value <- 0.38
                    violin_width_value <- 0.40
                    violin_nudge_value <- 0.29
                    point_left_nudge_value <- -0.29
                  } else if (isTRUE(use_dunn_violin_side)) {
                    box_width_value <- 0.46
                    violin_width_value <- 0.44
                    violin_nudge_value <- 0.24
                  } else if (isTRUE(dunn_show_points_left)) {
                    box_width_value <- 0.46
                    point_left_nudge_value <- -0.24
                  }

                  p <- ggplot(dunn_plot_df, aes(x = group, y = value, fill = group))
                  if (isTRUE(use_dunn_violin_replace) || isTRUE(use_dunn_violin_side)) {
                    p <- p + geom_violin(
                      data = dunn_plot_df,
                      aes(x = group, y = value, fill = group),
                      inherit.aes = FALSE,
                      position = position_nudge(x = violin_nudge_value),
                      width = violin_width_value,
                      alpha = 0.24,
                      trim = FALSE,
                      color = three_group_box_border_color,
                      linewidth = 0.34,
                      show.legend = FALSE
                    )
                  }
                  if (isTRUE(dunn_show_box) && !isTRUE(use_dunn_violin_replace)) {
                    p <- p + geom_boxplot(
                      width = box_width_value,
                      alpha = 0.78,
                      outlier.shape = if (isTRUE(dunn_show_raw_points)) NA else 19,
                      outlier.alpha = 0.35,
                      color = three_group_box_border_color,
                      outlier.colour = three_group_outlier_color
                    )
                  }
                  if (isTRUE(dunn_show_raw_points)) {
                    if (use_dunn_jitter_override) {
                      p <- p + geom_jitter(
                        color = three_group_jitter_color,
                        shape = 16,
                        position = stable_jitter_position(width = 0.14, height = 0, seed = 202603026L),
                        alpha = 1.0,
                        size = three_group_jitter_size,
                        show.legend = FALSE
                      )
                    } else {
                      p <- p +
                        geom_jitter(
                          aes(color = group),
                          position = stable_jitter_position(width = 0.14, height = 0, seed = 202603026L),
                          shape = 16,
                          alpha = 1.0,
                          size = three_group_jitter_size,
                          show.legend = FALSE
                        )
                    }
                  }
                  if (isTRUE(dunn_show_mean_ci)) {
                    p <- p + geom_errorbar(
                      data = dunn_summary_df,
                      aes(x = group, ymin = ci_low, ymax = ci_up),
                      inherit.aes = FALSE,
                      width = 0.08,
                      linewidth = 0.9,
                      color = three_group_ci_errorbar_color
                    )
                  }
                  if (isTRUE(dunn_show_mean_point)) {
                    mean_legend_style <- resolve_plot_legend_item_style(dunn_plot_labels_cfg, "element::mean_point")
                    if (!is.null(mean_legend_style) && identical(mean_legend_style$mark_type, "line")) {
                      p <- p + geom_line(
                        data = dunn_summary_df,
                        aes(x = group, y = mean, group = 1),
                        inherit.aes = FALSE,
                        color = if (is.na(mean_legend_style$color)) three_group_ci_point_color else mean_legend_style$color,
                        linetype = mean_legend_style$line_type,
                        linewidth = mean_legend_style$line_width
                      )
                    } else {
                      p <- p + geom_point(
                        data = dunn_summary_df,
                        aes(x = group, y = mean),
                        inherit.aes = FALSE,
                        shape = if (is.null(mean_legend_style)) 23 else mean_legend_style$shape,
                        fill = if (!is.null(mean_legend_style) && !is.na(mean_legend_style$color)) mean_legend_style$color else three_group_ci_point_color,
                        color = if (is.null(mean_legend_style)) "white" else if (!is.na(mean_legend_style$color)) mean_legend_style$color else three_group_ci_point_color,
                        stroke = 0.28,
                        size = 3.2
                      )
                    }
                  }
                  if (isTRUE(dunn_show_median)) {
                    p <- p + geom_point(
                      data = dunn_summary_df,
                      aes(x = group, y = median),
                      inherit.aes = FALSE,
                      shape = 95,
                      size = 9,
                      color = three_group_mean_overlay_color
                    )
                  }
                  p <- add_box_to_axis_guides(
                    p,
                    summary_df = dunn_summary_df,
                    group_levels = group_levels_plot,
                    y_span = y_span,
                    box_width = box_width_value,
                    show_mean = dunn_show_stat_guides_mean,
                    show_median = dunn_show_stat_guides_median,
                    show_q1 = dunn_show_stat_guides_q1,
                    show_q3 = dunn_show_stat_guides_q3,
                    show_ci_low = dunn_show_stat_guides_ci_low,
                    show_ci_high = dunn_show_stat_guides_ci_high,
                    show_values = dunn_show_stat_guides_values,
                    mean_color = three_group_guide_mean_color,
                    median_color = three_group_guide_median_color,
                    q1_color = three_group_guide_q1_color,
                    q3_color = three_group_guide_q3_color,
                    ci_low_color = three_group_guide_ci_low_color,
                    ci_high_color = three_group_guide_ci_high_color,
                    line_type = three_group_guide_line_type,
                    line_width = three_group_guide_line_width,
                    value_digits = 3
                  )
                  if (isTRUE(dunn_show_posthoc_letters)) {
                    p <- p + geom_text(
                      data = dunn_summary_df,
                      aes(x = group, y = label_y, label = letters),
                      size = 4.1,
                      vjust = -0.15,
                      fontface = "bold",
                      color = three_group_label_color
                    )
                  }

                  p <- p +
                    scale_fill_manual(values = group_fill_values, drop = FALSE) +
                    scale_color_manual(values = group_fill_values, drop = FALSE) +
                    labs(
                      title = "Dunn's Publication Plot",
                      subtitle = paste(
                        "K-W chi-sq =",
                        if (is.finite(kw_stat_val)) round(kw_stat_val, 3) else "NA",
                        "| p =",
                        kw_p_fmt
                      ),
                      x = group_var,
                      y = response_var,
                      caption = if (isTRUE(dunn_show_caption)) dunn_caption else NULL
                    ) +
                    theme_minimal(base_size = 13) +
                    theme(
                      panel.grid.minor = element_blank(),
                      legend.position = "none",
                      plot.title = element_text(face = "bold", size = 15),
                      plot.subtitle = element_text(size = 11.5, color = "#334155"),
                      plot.caption = element_text(size = 9.2, hjust = 0, color = "#475569"),
                      axis.title = element_text(face = "bold")
                    )

                  if (isTRUE(dunn_show_annotation_panel)) {
                    p <- p + annotate(
                      "label",
                      x = Inf,
                      y = Inf,
                      label = paste(dunn_annotation_lines, collapse = "\n"),
                      hjust = 1.03,
                      vjust = 1.03,
                      size = 3.2,
                      linewidth = 0.18,
                      label.padding = grid::unit(0.20, "lines"),
                      fill = grDevices::adjustcolor("#ffffff", alpha.f = 0.90),
                      color = three_group_label_color
                    )
                  }

                  custom_ggsave(output_image_dunn, plot = p, plot_key = "dunn_plot", width = 10, height = 8, dpi = 300, device = "png")
                  result_list$plot_generated <- TRUE
                  result_list$plot_path <- output_image_dunn
                  result_list$dunn_plot_generated <- TRUE
                  result_list$dunn_plot_path <- output_image_dunn
                }, error = function(e) {
                  call_text <- tryCatch(paste(deparse(conditionCall(e)), collapse = " "), error = function(err) "")
                  dunn_plot_error <<- paste0(e$message, if (nzchar(call_text)) paste0(" [", call_text, "]") else "")
                })
                if (!is.null(dunn_plot_error)) {
                  result_list$plot_error <- dunn_plot_error
                }
              }
            } else {
              result_list$posthoc_skipped_reason <- "Kruskal-Wallis was not significant; Dunn post-hoc comparisons were skipped."
            }

         }
  }
  }
  }

  final_test_label <- if (!is.null(result_list$test_type) && nzchar(as.character(result_list$test_type))) {
    as.character(result_list$test_type)
  } else if (!is.null(result_list$ttest) && !is.null(result_list$ttest$test_name)) {
    as.character(result_list$ttest$test_name)
  } else if (!is.null(result_list$mann_whitney) && !is.null(result_list$mann_whitney$test_name)) {
    as.character(result_list$mann_whitney$test_name)
  } else if (!is.null(result_list$anova) && !is.null(result_list$anova$test_type)) {
    paste0("anova_", as.character(result_list$anova$test_type))
  } else {
    "inferential_test"
  }
  final_path_label <- if (!is.null(result_list$path_taken) && nzchar(as.character(result_list$path_taken))) {
    as.character(result_list$path_taken)
  } else {
    "pending"
  }
  emit_progress(82, "Pass 4", final_test_label, final_path_label)
  has_posthoc <- !is.null(result_list$tukey) ||
    !is.null(result_list$games_howell) ||
    !is.null(result_list$dunn) ||
    !is.null(result_list$rm_anova_posthoc) ||
    !is.null(result_list$holm_posthoc)
  if (isTRUE(has_posthoc)) {
    emit_progress(94, "Pass 5", "Post-hoc comparisons", final_path_label)
  }
  result_list$alpha <- as.numeric(alpha_val)
  result_list$ci_level <- as.numeric(selected_ci_level)
  result_list$ci_percent <- as.integer(selected_ci_percent)
  emit_progress(100, "Pass Final", "Result finalized", final_path_label)
  cat(toJSON(result_list, auto_unbox = TRUE, na = "null", nan = "null", inf = "null"))
