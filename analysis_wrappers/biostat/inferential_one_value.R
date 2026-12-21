# Biostat process wrapper: inferential_one_value.
# This module runs in the shared analysis_wrapper.R process and uses its input, DEM, and result helpers.

  # INFERENTIAL MODE: ONE-VALUE COMPARISON
  if (base_analysis_mode == "inferential_one_value" || (base_analysis_mode == "inferential" && inferential_workflow == "one_value_comparison")) {
      result_list <- list(
        mode = "inferential",
        test_type = "one_value_comparison",
        workflow = "one_value_comparison",
        sample_type = "One-sample"
      )
      emit_progress(12, "Pass 1", "One-value setup", "pending")

      target_var <- if (!is.null(response_var) && response_var != "" && response_var %in% colnames(data)) {
        response_var
      } else if (!is.null(group_var) && group_var != "" && group_var %in% colnames(data)) {
        group_var
      } else {
        NULL
      }

      if (is.null(target_var)) {
        cat(toJSON(list(error = "One-value comparison requires selecting a valid variable."), auto_unbox = TRUE))
        quit(save = "no")
      }

      raw_values <- data[[target_var]]
      valid_mask <- !(is.na(raw_values) | (is.character(raw_values) & trimws(raw_values) == ""))
      raw_values <- raw_values[valid_mask]
      if (length(raw_values) == 0) {
        cat(toJSON(list(error = sprintf("No valid values found for variable '%s'.", target_var)), auto_unbox = TRUE))
        quit(save = "no")
      }

      numeric_values <- suppressWarnings(as.numeric(as.character(raw_values)))
      is_numeric_target <- all(!is.na(numeric_values))

      result_list$target_variable <- target_var
      result_list$target_type <- if (is_numeric_target) "continuous" else "categorical"

      if (is_numeric_target) {
        x <- numeric_values
        n <- length(x)
        reference_mean <- suppressWarnings(as.numeric(one_value_reference_raw))
        if (!is.finite(reference_mean)) {
          cat(toJSON(list(error = "For continuous one-value comparison, provide a valid known mean."), auto_unbox = TRUE))
          quit(save = "no")
        }
        if (n < 2) {
          cat(toJSON(list(error = "At least 2 observations are required for one-sample continuous tests."), auto_unbox = TRUE))
          quit(save = "no")
        }

        shapiro_p <- NA
        shapiro_stat <- NA
        is_normal <- FALSE
        shapiro_msg <- ""

        if (n >= 3) {
          shapiro_res <- tryCatch(shapiro.test(x), error = function(e) NULL)
          if (!is.null(shapiro_res)) {
            shapiro_p <- as.numeric(shapiro_res$p.value)
            shapiro_stat <- as.numeric(shapiro_res$statistic)
            is_normal <- !is.na(shapiro_p) && shapiro_p >= alpha_val
            shapiro_msg <- if (is_normal) {
              sprintf("Shapiro-Wilk p = %s (>= %.3f): approximately normal.", fmt_p_value(shapiro_p), alpha_val)
            } else {
              sprintf("Shapiro-Wilk p = %s (< %.3f): not normal; using non-parametric alternative.", fmt_p_value(shapiro_p), alpha_val)
            }
          } else {
            shapiro_msg <- "Shapiro-Wilk test could not be computed; using non-parametric alternative."
          }
        } else {
          shapiro_msg <- sprintf("Shapiro-Wilk requires n >= 3 (current n = %d); using non-parametric alternative.", n)
        }

        result_list$shapiro <- list()
        result_list$shapiro[[target_var]] <- list(
          n = n,
          p_value = shapiro_p,
          formatted_p = fmt_p_value(shapiro_p),
          statistic = shapiro_stat,
          is_normal = is_normal,
          message = shapiro_msg
        )
        result_list$all_normal <- is_normal
        result_list$n_groups <- 1

        assumptions <- list(
          data_type = "continuous",
          independent_observations = "required",
          normality_check = if (!is.na(shapiro_p)) fmt_p_value(shapiro_p) else "N/A",
          fallback_rule = "If normality is violated, use Wilcoxon signed-rank one-sample test."
        )
        emit_progress(
          45,
          "Pass 2",
          "Shapiro-Wilk normality",
          if (is_normal) "parametric" else "non-parametric"
        )

        if (is_normal) {
          emit_progress(72, "Pass 3", "One-sample t-test", "parametric")
          t_res <- tryCatch(t.test(x, mu = reference_mean, conf.level = selected_ci_level), error = function(e) NULL)
          if (is.null(t_res)) {
            cat(toJSON(list(error = "One-sample t-test failed for the selected variable."), auto_unbox = TRUE))
            quit(save = "no")
          }

          p_val <- as.numeric(t_res$p.value)
          is_sig <- !is.na(p_val) && (p_val < alpha_val)
          mean_x <- mean(x, na.rm = TRUE)
          sd_x <- sd(x, na.rm = TRUE)
          d_val <- if (!is.na(sd_x) && sd_x > 0) (mean_x - reference_mean) / sd_x else NA
          d_label <- cohens_d_label(d_val)
          msg <- if (is_sig) {
            sprintf("One-sample t-test is significant (p = %s). The sample mean differs from the reference mean %.3f.", fmt_p_value(p_val), reference_mean)
          } else {
            sprintf("One-sample t-test is not significant (p = %s). No evidence of difference from reference mean %.3f.", fmt_p_value(p_val), reference_mean)
          }

          result_list$path_taken <- "parametric"
          result_list$ttest <- list(
            test_type = "one_sample",
            test_name = "One-sample t-test",
            statistic = as.numeric(t_res$statistic),
            df = as.numeric(t_res$parameter),
            p_value = p_val,
            formatted_p = fmt_p_value(p_val),
            message = msg,
            is_significant = is_sig,
            group1 = target_var,
            group2 = sprintf("Reference mean (mu = %.3f)", reference_mean),
            mean1 = as.numeric(mean_x),
            mean2 = as.numeric(reference_mean),
            mean_diff = as.numeric(mean_x - reference_mean),
            ci_lower = as.numeric(t_res$conf.int[1]),
            ci_upper = as.numeric(t_res$conf.int[2]),
            cohens_d = as.numeric(d_val),
            effect_size = d_label,
            sample_n = n,
            reference_mean = as.numeric(reference_mean)
          )
          result_list$one_value <- list(
            data_type = "continuous",
            selected_test = "one_sample_t_test",
            variable = target_var,
            reference_value = as.numeric(reference_mean),
            n = as.integer(n),
            mean = as.numeric(mean_x),
            sd = as.numeric(sd_x),
            median = as.numeric(median(x, na.rm = TRUE)),
            q1 = as.numeric(quantile(x, 0.25, na.rm = TRUE, names = FALSE)),
            q3 = as.numeric(quantile(x, 0.75, na.rm = TRUE, names = FALSE)),
            assumptions = assumptions,
            message = msg
          )
          result_list$message <- msg
        } else {
          emit_progress(72, "Pass 3", "Wilcoxon signed-rank", "non-parametric")
          w_res <- tryCatch(
            suppressWarnings(wilcox.test(x, mu = reference_mean, exact = FALSE, conf.int = TRUE, conf.level = selected_ci_level)),
            error = function(e) NULL
          )
          if (is.null(w_res)) {
            w_res <- tryCatch(suppressWarnings(wilcox.test(x, mu = reference_mean, exact = FALSE)), error = function(e) NULL)
          }
          if (is.null(w_res)) {
            cat(toJSON(list(error = "Wilcoxon signed-rank one-sample test failed for the selected variable."), auto_unbox = TRUE))
            quit(save = "no")
          }

          p_val <- as.numeric(w_res$p.value)
          is_sig <- !is.na(p_val) && (p_val < alpha_val)
          med_x <- median(x, na.rm = TRUE)
          pseudo_med <- if (!is.null(w_res$estimate)) as.numeric(w_res$estimate[[1]]) else NA
          msg <- if (is_sig) {
            sprintf("Wilcoxon signed-rank one-sample test is significant (p = %s). The sample distribution differs from reference median %.3f.", fmt_p_value(p_val), reference_mean)
          } else {
            sprintf("Wilcoxon signed-rank one-sample test is not significant (p = %s). No evidence of difference from reference median %.3f.", fmt_p_value(p_val), reference_mean)
          }

          result_list$path_taken <- "non-parametric"
          result_list$wilcoxon <- list(
            test_name = "Wilcoxon Signed-Rank Test (One-Sample)",
            statistic = as.numeric(w_res$statistic),
            p_value = p_val,
            formatted_p = fmt_p_value(p_val),
            message = msg,
            is_significant = is_sig,
            group1 = target_var,
            group2 = sprintf("Reference median (mu = %.3f)", reference_mean),
            median1 = as.numeric(med_x),
            median2 = as.numeric(reference_mean),
            pseudo_median = as.numeric(pseudo_med),
            rank_biserial = NA,
            rank_biserial_formatted = "N/A",
            rank_biserial_effect = "N/A",
            rank_biserial_interpretation = "Rank-biserial correlation is not reported for one-sample Wilcoxon in this workflow.",
            sample_n = n,
            reference_mu = as.numeric(reference_mean)
          )
          result_list$one_value <- list(
            data_type = "continuous",
            selected_test = "wilcoxon_signed_rank_one_sample",
            variable = target_var,
            reference_value = as.numeric(reference_mean),
            n = as.integer(n),
            mean = as.numeric(mean(x, na.rm = TRUE)),
            sd = as.numeric(sd(x, na.rm = TRUE)),
            median = as.numeric(median(x, na.rm = TRUE)),
            q1 = as.numeric(quantile(x, 0.25, na.rm = TRUE, names = FALSE)),
            q3 = as.numeric(quantile(x, 0.75, na.rm = TRUE, names = FALSE)),
            assumptions = assumptions,
            message = msg
          )
          result_list$message <- msg
        }
      } else {
        x_factor <- as.factor(as.character(raw_values))
        categories <- levels(x_factor)
        counts <- table(x_factor)
        n_total <- as.numeric(sum(counts))
        k <- length(categories)
        if (k < 2) {
          cat(toJSON(list(error = "Categorical one-value comparison requires at least 2 categories."), auto_unbox = TRUE))
          quit(save = "no")
        }

        result_list$n_groups <- k
        emit_progress(45, "Pass 2", "Categorical proportion setup", "non-parametric")

        if (k == 2) {
          reference_prop <- suppressWarnings(as.numeric(one_value_reference_raw))
          if (!is.finite(reference_prop) || reference_prop <= 0 || reference_prop >= 1) {
            cat(toJSON(list(error = "Binary proportion testing requires a reference proportion between 0 and 1."), auto_unbox = TRUE))
            quit(save = "no")
          }

          success_level <- if (!is.null(one_value_success_level) && one_value_success_level != "" && one_value_success_level %in% categories) {
            one_value_success_level
          } else {
            categories[1]
          }
          success_count <- as.numeric(counts[success_level])
          if (is.na(success_count)) success_count <- 0
          p_hat <- success_count / n_total
          approx_ok <- (n_total * reference_prop >= 5) && (n_total * (1 - reference_prop) >= 5)

          if (approx_ok) {
            emit_progress(72, "Pass 3", "One-proportion Z test", "non-parametric")
            z_res <- tryCatch(prop.test(success_count, n_total, p = reference_prop, correct = FALSE), error = function(e) NULL)
            if (is.null(z_res)) {
              cat(toJSON(list(error = "One-proportion Z test failed for the selected variable."), auto_unbox = TRUE))
              quit(save = "no")
            }

            p_val <- as.numeric(z_res$p.value)
            chi_sq <- as.numeric(z_res$statistic)
            z_stat <- sign(p_hat - reference_prop) * sqrt(chi_sq)
            is_sig <- !is.na(p_val) && (p_val < alpha_val)
            msg <- if (is_sig) {
              sprintf("One-proportion Z test is significant (p = %s). Observed proportion differs from reference %.3f.", fmt_p_value(p_val), reference_prop)
            } else {
              sprintf("One-proportion Z test is not significant (p = %s). Observed proportion is compatible with reference %.3f.", fmt_p_value(p_val), reference_prop)
            }

            result_list$path_taken <- "non-parametric"
            result_list$one_value <- list(
              data_type = "categorical_binary",
              selected_test = "one_proportion_z_test",
              variable = target_var,
              categories = as.character(categories),
              success_level = success_level,
              observed_successes = success_count,
              n_total = n_total,
              observed_proportion = as.numeric(p_hat),
              reference_proportion = as.numeric(reference_prop),
              normal_approximation_valid = TRUE,
              rationale = "Counts/frequencies are non-continuous; normality and variance-homogeneity assumptions are not required.",
              proportion_test = list(
                method = "One-proportion Z test",
                statistic_label = "Z",
                statistic = as.numeric(z_stat),
                chi_squared = chi_sq,
                df = 1,
                p_value = p_val,
                formatted_p = fmt_p_value(p_val),
                is_significant = is_sig,
                message = msg
              ),
              message = msg
            )
            result_list$message <- msg
          } else {
            emit_progress(72, "Pass 3", "Exact binomial test", "non-parametric")
            b_res <- tryCatch(binom.test(success_count, n_total, p = reference_prop), error = function(e) NULL)
            if (is.null(b_res)) {
              cat(toJSON(list(error = "Exact binomial test failed for the selected variable."), auto_unbox = TRUE))
              quit(save = "no")
            }

            p_val <- as.numeric(b_res$p.value)
            is_sig <- !is.na(p_val) && (p_val < alpha_val)
            msg <- if (is_sig) {
              sprintf("Exact binomial test is significant (p = %s). Observed proportion differs from reference %.3f.", fmt_p_value(p_val), reference_prop)
            } else {
              sprintf("Exact binomial test is not significant (p = %s). Observed proportion is compatible with reference %.3f.", fmt_p_value(p_val), reference_prop)
            }

            result_list$path_taken <- "non-parametric"
            result_list$one_value <- list(
              data_type = "categorical_binary",
              selected_test = "binomial_exact_test",
              variable = target_var,
              categories = as.character(categories),
              success_level = success_level,
              observed_successes = success_count,
              n_total = n_total,
              observed_proportion = as.numeric(p_hat),
              reference_proportion = as.numeric(reference_prop),
              normal_approximation_valid = FALSE,
              rationale = "Counts/frequencies are non-continuous; normality and variance-homogeneity assumptions are not required.",
              proportion_test = list(
                method = "Exact binomial test",
                statistic_label = "x",
                statistic = as.numeric(success_count),
                p_value = p_val,
                formatted_p = fmt_p_value(p_val),
                conf_int_lower = as.numeric(b_res$conf.int[1]),
                conf_int_upper = as.numeric(b_res$conf.int[2]),
                is_significant = is_sig,
                message = msg
              ),
              message = msg
            )
            result_list$message <- msg
          }
      } else {
        emit_progress(72, "Pass 3", "Chi-square goodness-of-fit", "non-parametric")
        parsed_probs <- parse_expected_proportions(one_value_proportions_raw, k)
        gof <- run_chisq_goodness_of_fit(
            x_factor,
            target_var,
            alpha_val,
            expected_probs = parsed_probs$probs,
            null_hypothesis = "Observed category distribution matches expected proportions"
          )

          result_list$path_taken <- "non-parametric"
          result_list$one_value <- list(
            data_type = "categorical_multiclass",
            selected_test = "chi_square_goodness_of_fit",
            variable = target_var,
            categories = as.character(categories),
            expected_proportions = as.numeric(parsed_probs$probs),
            proportions_note = parsed_probs$note,
            rationale = "Counts/frequencies are non-continuous; normality and variance-homogeneity assumptions are not required.",
            chisq_gof = gof,
            message = gof$message
          )
          result_list$chisq_gof <- gof
          result_list$message <- gof$message
        }
      }

      one_value_plot <- create_one_value_publication_plot(
        raw_values = raw_values,
        variable_name = target_var,
        one_value_summary = result_list$one_value,
        result_list = result_list,
        base_output_image = output_image,
        alpha_level = alpha_val
      )
      result_list$plot_generated <- isTRUE(one_value_plot$generated)
      if (isTRUE(one_value_plot$generated) && !is.null(one_value_plot$path)) {
        result_list$plot_path <- one_value_plot$path
      } else if (!is.null(one_value_plot$error)) {
        result_list$plot_error <- one_value_plot$error
      }

      final_test <- if (!is.null(result_list$one_value) && !is.null(result_list$one_value$selected_test)) {
        result_list$one_value$selected_test
      } else {
        result_list$test_type
      }
      final_path <- if (!is.null(result_list$path_taken) && nzchar(as.character(result_list$path_taken))) {
        result_list$path_taken
      } else {
        "non-parametric"
      }
      emit_progress(90, "Pass 4", final_test, final_path)
      emit_progress(100, "Pass Final", "Result finalized", final_path)
      cat(toJSON(result_list, auto_unbox = TRUE, na = "null", nan = "null", inf = "null"))
      quit(save = "no")
  }
