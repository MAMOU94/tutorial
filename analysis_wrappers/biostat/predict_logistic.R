# Biostat process wrapper: predict_logistic.
# This module runs in the shared analysis_wrapper.R process and uses its input, DEM, and result helpers.

  # PREDICTION MODE: Logistic Regression
  if (base_analysis_mode == "predict_logistic") {
     # group_var contains predictors (comma separated)
     # response_var is the target
     # group_var2 contains the PATH TO THE NEW DATA FILE
     
     new_data_path <- group_var2
     predictors <- trimws(unlist(strsplit(group_var, ",")))
     predictors <- predictors[predictors != ""]

     compute_predictor_standardization_spec_predict <- function(train_df, vars, enabled = FALSE) {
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
         spec$stats[[v]] <- list(mean = as.numeric(mean_val), sd = as.numeric(sd_val))
       }
       spec$numeric_predictors <- unique(spec$numeric_predictors)
       spec
     }

     apply_predictor_standardization_predict <- function(df, spec) {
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

     build_predictor_standardization_result_predict <- function(spec) {
       list(
         enabled = isTRUE(spec$enabled),
         method = if (isTRUE(spec$enabled)) "zscore_train" else "none",
         numeric_predictors = unique(as.character(spec$numeric_predictors)),
         stats = if (is.list(spec$stats)) spec$stats else list()
       )
     }
     
     if (!file.exists(new_data_path)) {
         cat(toJSON(list(error = "New data file not found."), auto_unbox = TRUE))
         quit(save = "no")
     }
     
     # Load New Data
     new_data <- tryCatch({ normalize_input_missing_values(read_any_file(new_data_path)) }, error = function(e) NULL)
     if (is.null(new_data)) {
         cat(toJSON(list(error = "Failed to load new data file."), auto_unbox = TRUE))
         quit(save = "no")
     }
     
     # specific validation: ensure predictors exist in new_data
     missing_cols <- setdiff(predictors, colnames(new_data))
     if (length(missing_cols) > 0) {
         cat(toJSON(list(error = paste("New data is missing variables:", paste(missing_cols, collapse=", "))), auto_unbox = TRUE))
         quit(save = "no")
     }
     
     # Prepare Training Data (fit the model again)
     # We need to ensure valid data for training
     # Check for valid columns in training data
     model_data <- data[, c(predictors, response_var)]
     model_data <- na.omit(model_data)
     
     # Ensure qualitative vars are factors in both train and new data
     # We need to unify factor levels. 
     # Strategy: specific logic to match levels? 
     # Or just trust R's predict if levels match?
     # Proper way: bind rows then split? No, expensive.
     # Let's simple convert char to factor.
     
     for (col in predictors) {
         if (is.character(model_data[[col]]) || is.factor(model_data[[col]])) {
             model_data[[col]] <- as.factor(model_data[[col]])
             if (col %in% colnames(new_data)) {
                 new_data[[col]] <- factor(new_data[[col]], levels = levels(model_data[[col]]))
             }
         }
     }
     model_data[[response_var]] <- as.factor(model_data[[response_var]])
     standardization_spec <- compute_predictor_standardization_spec_predict(
       model_data,
       predictors,
       enabled = regression_standardize_predictors
     )
     model_data <- apply_predictor_standardization_predict(model_data, standardization_spec)
     new_data <- apply_predictor_standardization_predict(new_data, standardization_spec)

     # Fit Model
     f <- as.formula(paste(response_var, "~ ."))
     model <- tryCatch({
         glm(f, data = model_data, family = binomial)
     }, error = function(e) {
         cat(toJSON(list(error = paste("Model fitting failed:", e$message)), auto_unbox = TRUE))
         quit(save = "no")
     })
     
     # Predict
     # handle NAs in new_data? predict will return NA or omit.
     predictions <- tryCatch({
         predict(model, newdata = new_data, type = "response")
     }, error = function(e) {
         # often caused by new levels in factors
         return(NULL)
     })
     
     if (is.null(predictions)) {
         cat(toJSON(list(error = "Prediction failed. Checks new data factor levels match training data."), auto_unbox = TRUE))
         quit(save = "no")
     }
     
     # Format results
     # We return row_id, predictors, and predicted probability/class
     res_df <- new_data[, predictors, drop = FALSE]
     res_df$Predicted_Prob <- round(predictions, 4)
     res_df$Predicted_Class <- ifelse(predictions > regression_classification_threshold, 1, 0)
     # Map back to original labels if target levels known? 
     # The model fits 0/1 usually based on factor level order. 
     # levels(model_data[[response_var]]) give ["Fail", "Pass"] -> 0, 1
     lbls <- levels(model_data[[response_var]])
     if (length(lbls) == 2) {
         res_df$Predicted_Label <- ifelse(predictions > regression_classification_threshold, lbls[2], lbls[1])
     }
     
     # Limit size if too big? Send top 100 + summary?
     # User wants to see them. Let's send all, but user UI might paginate.
     # Or send first 50 preview and creating a CSV for download?
     # Result list will contain full data (assuming it's reasonable size < 10k rows)
     
     # Add row IDs
     res_df$Row_ID <- 1:nrow(res_df)
     
     result_list <- list(
         mode = "predict_logistic",
         success = TRUE,
         classification_threshold = as.numeric(regression_classification_threshold),
         predictor_standardization = build_predictor_standardization_result_predict(standardization_spec),
         prediction_results = res_df,
         count = nrow(res_df)
     )
     
     cat(toJSON(result_list, auto_unbox = TRUE, na = "null", nan = "null", inf = "null"))
     quit(save = "no")
  }
