options(show.error.messages = TRUE)
options(warn = 1)

active_r_minor <- paste(R.version$major, strsplit(R.version$minor, "\\.")[[1]][1], sep = ".")
r_library_minor <- function(path) {
  leaf <- basename(normalizePath(path.expand(path), winslash = "/", mustWork = FALSE))
  if (grepl("^[0-9]+\\.[0-9]+$", leaf)) leaf else ""
}
is_other_r_library <- function(path) {
  library_minor <- r_library_minor(path)
  nzchar(library_minor) && !identical(library_minor, active_r_minor)
}
compatible_libraries <- .libPaths()
compatible_libraries <- compatible_libraries[!vapply(compatible_libraries, is_other_r_library, logical(1))]
r_user_library <- strsplit(Sys.getenv("R_LIBS_USER", unset = ""), .Platform$path.sep, fixed = TRUE)[[1]]
r_user_library <- r_user_library[nzchar(trimws(r_user_library))]
r_user_library <- if (length(r_user_library) > 0 && !is_other_r_library(r_user_library[[1]])) {
  path.expand(r_user_library[[1]])
} else {
  file.path(path.expand("~"), "R", paste0(R.version$platform, "-library"), active_r_minor)
}
if (!dir.exists(r_user_library)) dir.create(r_user_library, recursive = TRUE, showWarnings = FALSE)
.libPaths(unique(c(r_user_library, compatible_libraries)))
if (!requireNamespace("jsonlite", quietly = TRUE)) {
  install.packages("jsonlite", lib = r_user_library, repos = "https://cloud.r-project.org", quiet = TRUE)
}

suppressPackageStartupMessages(library(jsonlite))

Sys.setenv(ANALYSIS_WRAPPER_EMBEDDED = "1")

first_text <- function(value, fallback = "") {
  if (is.null(value) || length(value) == 0) return(fallback)
  txt <- trimws(as.character(value[[1]]))
  if (nzchar(txt)) txt else fallback
}

send_message <- function(payload) {
  cat(jsonlite::toJSON(payload, auto_unbox = TRUE, null = "null"), "\n", sep = "")
  flush.console()
}

last_analysis_env <- NULL
last_analysis_cache_key <- ""
last_analysis_cache_token <- ""
last_plot_refresh_status <- ""

analysis_cache_key <- function(safe_args) {
  if (length(safe_args) < 21) return("")
  input_path <- trimws(as.character(safe_args[[1]]))
  input_fingerprint <- if (nzchar(input_path) && file.exists(input_path)) {
    unname(as.character(tools::md5sum(input_path)))
  } else {
    input_path
  }
  mode <- sub("_color_only$", "", as.character(safe_args[[7]]), ignore.case = TRUE)
  stable_indexes <- c(seq.int(3, 6), seq.int(8, 20), if (length(safe_args) > 21) seq.int(22, length(safe_args)) else integer(0))
  stable_args <- if (length(stable_indexes) > 0) as.character(safe_args[stable_indexes]) else character(0)
  paste(c(input_fingerprint, mode, stable_args), collapse = "\034")
}

render_cached_plot <- function(target_plot, labels_payload, output_path) {
  plot_cache <- last_analysis_env$analysis_plot_cache
  if (is.null(plot_cache) || is.null(plot_cache[[target_plot]])) return(NULL)
  tryCatch({
    last_analysis_env$analysis_plot_only_refresh <- TRUE
    last_analysis_env$custom_plot_labels <- if (is.list(labels_payload)) labels_payload else list()
    last_analysis_env$custom_plot_labels_by_plot <- last_analysis_env$extract_labels_by_plot(
      last_analysis_env$custom_plot_labels$labels_by_plot
    )
    last_analysis_env$has_labels_by_plot <- length(last_analysis_env$custom_plot_labels_by_plot) > 0
    last_analysis_env$custom_plot_target <- target_plot
    cached_plot <- plot_cache[[target_plot]]
    save_call <- c(
      list(filename = output_path, plot = cached_plot$plot, plot_key = target_plot),
      cached_plot$save_args
    )
    do.call(last_analysis_env$custom_ggsave, save_call)
    last_analysis_env$analysis_plot_only_refresh <- FALSE
    TRUE
  }, error = function(e) {
    last_analysis_env$analysis_plot_only_refresh <- FALSE
    last_plot_refresh_status <<- paste0("Cached plot render failed (", conditionMessage(e), ").")
    NULL
  })
}

try_plot_only_refresh <- function(safe_args) {
  if (length(safe_args) < 21 || is.null(last_analysis_env) || !grepl("_color_only$", safe_args[[7]], ignore.case = TRUE)) {
    last_plot_refresh_status <<- "No compatible previous analysis is cached."
    return(NULL)
  }
  cache_key <- analysis_cache_key(safe_args)
  if (!nzchar(cache_key) || !identical(cache_key, last_analysis_cache_key)) {
    last_plot_refresh_status <<- "Analysis inputs changed; using a full analysis refresh."
    return(NULL)
  }

  labels_payload <- tryCatch(jsonlite::fromJSON(safe_args[[21]], simplifyVector = FALSE), error = function(e) NULL)
  target_plot <- tolower(trimws(first_text(labels_payload$target_plot, "")))
  if (!nzchar(target_plot)) {
    last_plot_refresh_status <<- "No target plot key was supplied; using a full analysis refresh."
    return(NULL)
  }
  plot_cache <- last_analysis_env$analysis_plot_cache
  if (is.null(plot_cache) || is.null(plot_cache[[target_plot]])) {
    cached_keys <- if (is.null(plot_cache)) character(0) else names(plot_cache)
    last_plot_refresh_status <<- paste0(
      "Plot '", target_plot, "' is not cached as a ggplot",
      if (length(cached_keys) > 0) paste0(" (cached: ", paste(cached_keys, collapse = ", "), ")") else "",
      "; using a full analysis refresh."
    )
    return(NULL)
  }

  output_path <- trimws(as.character(safe_args[[2]]))
  if (!nzchar(output_path)) {
    last_plot_refresh_status <<- "No output path was supplied; using a full analysis refresh."
    return(NULL)
  }

  tryCatch({
    last_analysis_env$plot_colors_json <- as.character(safe_args[[8]])
    last_analysis_env$plot_colors_list <- tryCatch({
      parsed <- jsonlite::fromJSON(last_analysis_env$plot_colors_json, simplifyVector = FALSE)
      if (is.null(parsed)) list() else if (is.list(parsed)) parsed else as.list(parsed)
    }, error = function(e) list(default = last_analysis_env$plot_colors_json))

    if (!isTRUE(render_cached_plot(target_plot, labels_payload, output_path))) return(NULL)
    last_plot_refresh_status <<- paste0("Rendered '", target_plot, "' from the cached plot.")
    jsonlite::toJSON(list(
      mode = sub("_color_only$", "", as.character(safe_args[[7]]), ignore.case = TRUE),
      plot_path = output_path,
      plot_generated = TRUE,
      plot_only_refresh = TRUE
    ), auto_unbox = TRUE, na = "null", nan = "null", inf = "null")
  }, error = function(e) {
    last_plot_refresh_status <<- paste0("Cached plot render failed (", conditionMessage(e), "); using a full analysis refresh.")
    NULL
  })
}

run_plot_refresh_request <- function(cache_token, target_plot, labels_json, output_path) {
  if (is.null(last_analysis_env) || !nzchar(cache_token) || !identical(cache_token, last_analysis_cache_token)) {
    return(list(code = 1L, stdout = "", stderr = "No matching cached analysis is available."))
  }
  labels_payload <- tryCatch(jsonlite::fromJSON(labels_json, simplifyVector = FALSE), error = function(e) NULL)
  target_plot <- tolower(trimws(target_plot))
  if (!nzchar(target_plot)) return(list(code = 1L, stdout = "", stderr = "No target plot key was supplied."))
  if (is.null(last_analysis_env$analysis_plot_cache[[target_plot]])) {
    return(list(code = 1L, stdout = "", stderr = paste0("Plot '", target_plot, "' is not cached as a ggplot.")))
  }
  rendered <- render_cached_plot(target_plot, labels_payload, output_path)
  if (!isTRUE(rendered)) return(list(code = 1L, stdout = "", stderr = last_plot_refresh_status))
  list(
    code = 0L,
    stdout = jsonlite::toJSON(list(plot_path = output_path, plot_only_refresh = TRUE), auto_unbox = TRUE),
    stderr = paste0("[R plot refresh] Rendered '", target_plot, "' from the cached plot.")
  )
}

run_wrapper_once <- function(wrapper_path, trailing_args, cache_token = "") {
  safe_args <- if (is.null(trailing_args)) character(0) else as.character(unlist(trailing_args, use.names = FALSE))
  run_env <- new.env(parent = globalenv())
  run_env$commandArgs <- function(trailingOnly = FALSE) {
    if (isTRUE(trailingOnly)) {
      return(safe_args)
    }
    c("Rscript", wrapper_path, safe_args)
  }

  out_lines <- character(0)
  out_conn <- textConnection("out_lines", "w", local = TRUE)
  sink(out_conn, type = "output")

  exit_code <- 0L
  err_text <- ""
  was_plot_only_refresh <- FALSE

  tryCatch(
    {
      cached_plot_json <- try_plot_only_refresh(safe_args)
      if (!is.null(cached_plot_json)) {
        was_plot_only_refresh <- TRUE
        cat(cached_plot_json)
      } else {
        source(wrapper_path, local = run_env, chdir = TRUE, echo = FALSE, print.eval = FALSE)
      }
    },
    analysis_wrapper_quit = function(e) {
      status_raw <- if (!is.null(e$status)) e$status else 0L
      status_val <- suppressWarnings(as.integer(status_raw[[1]]))
      if (!is.finite(status_val)) status_val <- 0L
      exit_code <<- status_val
      invisible(NULL)
    },
    error = function(e) {
      exit_code <<- 1L
      err_text <<- conditionMessage(e)
      invisible(NULL)
    }
  )

  while (sink.number(type = "output") > 0) {
    sink(type = "output")
  }
  close(out_conn)

  if (!was_plot_only_refresh && exit_code == 0L) {
    last_analysis_env <<- run_env
    last_analysis_cache_key <<- analysis_cache_key(safe_args)
    last_analysis_cache_token <<- cache_token
  }

  list(
    code = as.integer(exit_code),
    stdout = paste(out_lines, collapse = "\n"),
    stderr = paste(c(err_text, if (length(safe_args) >= 7 && grepl("_color_only$", safe_args[[7]], ignore.case = TRUE)) paste0("[R plot refresh] ", last_plot_refresh_status) else ""), collapse = "\n")
  )
}

worker_args <- commandArgs(trailingOnly = TRUE)
wrapper_path <- first_text(worker_args, "analysis_wrapper.R")
wrapper_path <- normalizePath(wrapper_path, winslash = "/", mustWork = FALSE)

if (!file.exists(wrapper_path)) {
  send_message(list(type = "fatal", error = sprintf("Wrapper not found: %s", wrapper_path)))
  quit(save = "no", status = 1L)
}

send_message(list(type = "ready"))

stdin_conn <- file("stdin", open = "r")
on.exit(try(close(stdin_conn), silent = TRUE), add = TRUE)

repeat {
  line <- readLines(stdin_conn, n = 1, warn = FALSE)
  if (length(line) == 0) break
  line <- trimws(line)
  if (!nzchar(line)) next

  req <- tryCatch(jsonlite::fromJSON(line, simplifyVector = FALSE), error = function(e) NULL)
  if (is.null(req) || !is.list(req)) {
    send_message(list(type = "response", id = NA, code = 1L, stdout = "", stderr = "Invalid worker request JSON."))
    next
  }

  req_type <- tolower(first_text(req$type, "run"))
  req_id <- suppressWarnings(as.integer(first_text(req$id, "0")))
  if (!is.finite(req_id)) req_id <- 0L

  if (req_type == "shutdown") {
    send_message(list(type = "response", id = req_id, code = 0L, stdout = "", stderr = ""))
    break
  }

  if (req_type == "plot_refresh") {
    run_result <- run_plot_refresh_request(
      first_text(req$cacheToken, ""),
      first_text(req$targetPlotKey, ""),
      first_text(req$plotLabelsJson, "{}"),
      first_text(req$outputPath, "")
    )
  } else if (req_type == "run") {
    run_result <- run_wrapper_once(wrapper_path, req$args, first_text(req$cacheToken, ""))
  } else {
    send_message(list(type = "response", id = req_id, code = 1L, stdout = "", stderr = sprintf("Unsupported request type: %s", req_type)))
    next
  }
  send_message(list(
    type = "response",
    id = req_id,
    code = as.integer(run_result$code),
    stdout = as.character(run_result$stdout),
    stderr = as.character(run_result$stderr)
  ))

  invisible(gc(verbose = FALSE))
}
