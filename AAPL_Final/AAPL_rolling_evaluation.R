# Incremental V2 walk-forward refits and separate close/open information sets.
version <- "v2-fixed-756-v1"
prior_close <- "prior_close"
at_open <- "opening"
final_model <- "Final selected"
baseline_name <- "Previous close"
interval_name <- "Zero-mean GARCH"
core_names <- c(baseline_name, "ARIMA", "ARIMAX", "ARMA-GARCH", "ARMA-GARCH-X", interval_name,
  "Return VAR", "Return VARX", "VAR(1)", "VARX(1)", "Price regression", "Ridge", "XGBoost")
extras <- c("AAPL_price_volatility", "AAPL_price_volatility_volume", "AAPL_price_QQQ")
opening_name <- "Opening-gap regression"
bench_open <- "Opening price"

forecast_rows <- function(refit) {
  x <- refit$fit_summary[, c("model", "specification", "status", "note")]
  fields <- c("point_forecast", "lower_95", "upper_95", "log_return_volatility",
    "fitted_return", "return_scale", "point_type", "gaussian_price_mean_sensitivity")
  if (is.null(refit$all_forecasts)) {
    f <- data.frame(row.names = seq_len(nrow(x)))
    for (field in fields) f[[field]] <- if (field %in% c("return_scale", "point_type"))
      NA_character_ else NA_real_
  } else {
    f <- refit$all_forecasts[match(x$model, refit$all_forecasts$model), fields]
    rownames(f) <- NULL
  }
  dplyr::bind_cols(x, f)
}
decorate <- function(x, origin, target, info, base, executed, issued = NA_character_, historical = TRUE) {
  x$origin <- as.Date(origin); x$target <- as.Date(target)
  x$information_set <- info
  x$benchmark_price <- base
  x$execution_timestamp <- executed
  x$issue_utc <- issued
  x$evaluation_period <- if (historical) "Extended retrospective" else "Prospective"
  x$specification_version <- version
  x$record_id <- paste(x$origin, x$target, x$model, info, version, sep = "|")
  x
}
selected_row <- function(x, zero = interval_name) {
  point <- x[x$model == baseline_name, , drop = FALSE]
  stopifnot(nrow(point) == 1L, point$status == "valid")
  z <- x[x$model == zero, , drop = FALSE]
  use <- nrow(z) == 1L && z$status == "valid" &&
    all(is.finite(c(z$lower_95, z$upper_95)))
  interval <- if (use) z else point
  point$model <- final_model
  point$specification <- "Previous close point; valid zero-mean Student-t GARCH(1,1) interval; Gaussian benchmark fallback"
  fields <- c("lower_95", "upper_95", "log_return_volatility")
  point[fields] <- interval[fields]
  point$gaussian_price_mean_sensitivity <- NA_real_
  point$interval_model <- interval$model
  point$interval_fallback <- !use
  point
}
opening_rows <- function(f, origin_close, target_open) {
  point <- NA_real_
  if (f$status == "opening price pending") {
    b <- setNames(f$parameters$estimate, f$parameters$parameter)
    point <- target_open * (1 + b["(Intercept)"] + b["overnight_return"] *
      (target_open / origin_close - 1))
  }
  valid <- is.finite(point) && point > 0
  data.frame(model = c(bench_open, opening_name),
    specification = c("Observed target-session opening price", "V2 OLS arithmetic intraday return on overnight gap"),
    status = c("valid", if (valid) "valid" else "withheld"),
    note = c("", if (valid) "" else if (f$status == "withheld") f$reason else "Invalid opening forecast"),
    point_forecast = c(target_open, if (valid) unname(point) else NA_real_),
    lower_95 = NA_real_, upper_95 = NA_real_, log_return_volatility = NA_real_,
    fitted_return = c(0, if (valid) unname(point / target_open - 1) else NA_real_),
    return_scale = "arithmetic", point_type = c("Opening-price benchmark", "Conditional arithmetic mean"),
    gaussian_price_mean_sensitivity = NA_real_)
}
legacy_forecast <- function(first, origin) {
  f <- file.path("predictions", paste0("AAPL_final_forecast_", first, ".csv"))
  a <- file.path("predictions", paste0("AAPL_all_model_forecasts_", first, ".csv"))
  if (!all(file.exists(c(f, a)))) return(NULL)
  final <- read.csv(f)
  rows <- read.csv(a)
  stopifnot(nrow(final) == 1L, final$origin == format(origin), final$target == format(first),
    final$forecast_status == "Historical reconstruction", setequal(rows$model, core_names))
  x <- rows[, setdiff(names(rows), c("origin", "target", "arithmetic_price_change_pct"))]
  x$status <- "valid"; x$note <- "Imported unchanged from the original V2 forecast"
  saved <- selected_row(x)
  stopifnot(saved$point_forecast == final$predicted_close, saved$lower_95 == final$lower_95,
    saved$upper_95 == final$upper_95, saved$interval_model == final$interval_model)
  validity <- read.csv(file.path("diagnostics", "final_refit", "AAPL_refit_models.csv"))
  validity <- validity[validity$model %in% core_names, ]
  for (field in c("training_start", "training_end", "first_input_session", "last_input_session"))
    validity[[field]] <- as.Date(validity[[field]])
  stopifnot(all(validity$training_end == origin), setequal(validity$model, core_names))
  list(rows = dplyr::bind_rows(x, saved), validity = validity, final = final)
}
qualify_validity <- function(v, origin, target) {
  v$origin <- as.Date(origin); v$target <- as.Date(target)
  for (field in c("min_ar_root", "min_ma_root", "var_max_eigenvalue"))
    if (!field %in% names(v)) v[[field]] <- NA_real_
  v$training_end <- as.Date(v$training_end)
  v$training_start <- as.Date(v$training_start)
  v$first_input_session <- as.Date(v$first_input_session)
  v$last_input_session <- as.Date(v$last_input_session)
  v$near_unit_boundary <- with(v, (!is.na(min_ar_root) & abs(min_ar_root - 1) < .01) |
    (!is.na(min_ma_root) & abs(min_ma_root - 1) < .01) |
    (!is.na(var_max_eigenvalue) & abs(var_max_eigenvalue - 1) < .01))
  v
}
record_path <- function(target) file.path(forecast_dir, "records", version, paste0(target, ".rds"))
fit_at_origin <- function(pair, origin, target, opening_price = NA_real_, old = NULL,
                          detailed = FALSE, legacy = NULL) {
  # Restrict the actual input frames before any transformation or model fit.
  past <- lapply(pair, function(x) x[x$date <= origin, , drop = FALSE])
  stopifnot(all(vapply(past, function(x) max(x$date) == origin, logical(1))))
  detail_path <- file.path(evaluation_dir, "latest_refit")
  if (!is.null(old)) {
    current <- old
    if (!is.finite(opening_price) || any(old$forecast$information_set == at_open)) return(old)
    opening_fit <- old$opening_fit
    if (is.null(opening_fit)) stop("Pending record lacks its frozen opening fit: ", target)
    close_now <- past$aapl$close[nrow(past$aapl)]
    x <- decorate(opening_rows(opening_fit, close_now, opening_price),
      origin, target, at_open, opening_price, stamp())
    current$forecast <- dplyr::bind_rows(old$forecast, x)
    return(current)
  }
  refit <- refit_v2(past, detailed = detailed, additional = TRUE,
    only = if (!is.null(legacy)) c(opening_name, extras), refit_dir = detail_path)
  stopifnot(refit$origin == origin, refit$target == target)
  if (detailed) {
    for (field in c("parameters", "tests", "robust", "correlations"))
      save_csv(dplyr::bind_rows(lapply(refit$fits, "[[", field)),
        file.path(detail_path, paste0("AAPL_latest_", field, ".csv")))
    save_csv(refit$fit_summary, file.path(detail_path, "AAPL_latest_models.csv"))
  }
  issued_time <- Sys.time()
  retrospective <- issued_time >= session_time(target, "09:30:00")
  x <- subset(forecast_rows(refit), model != opening_name)
  executed <- stamp(issued_time)
  issued <- if (retrospective) NA_character_ else executed
  if (!is.null(legacy)) {
    a <- decorate(legacy$rows, origin, target, prior_close, refit$close_now, legacy$final$execution_et)
    a$record_source <- "Original saved November forecast"
    b <- decorate(x, origin, target, prior_close, refit$close_now, executed)
    rows <- dplyr::bind_rows(a, b)
    v <- dplyr::bind_rows(legacy$validity, refit$fit_summary)
  } else {
    x <- dplyr::bind_rows(x, selected_row(x))
    rows <- decorate(x, origin, target, prior_close, refit$close_now, executed, issued, retrospective)
    v <- refit$fit_summary
  }
  opening_fit <- refit$fits[[opening_name]][c("status", "reason", "parameters")]
  if (is.finite(opening_price))
    rows <- dplyr::bind_rows(rows, decorate(opening_rows(opening_fit, refit$close_now, opening_price),
      origin, target, at_open, opening_price, executed))
  if (!"record_source" %in% names(rows)) rows$record_source <- NA_character_
  rows$record_source[is.na(rows$record_source)] <- "Incremental V2 refit"
  list(forecast = rows, validity = qualify_validity(v, origin, target), opening_fit = opening_fit)
}

score_daily <- function(forecasts, aapl) {
  # This function is called only after the complete forecast record is on disk.
  keep <- forecasts$target %in% aapl$date
  d <- forecasts[keep, , drop = FALSE]
  d$actual_close <- aapl$close[match(d$target, aapl$date)]
  d$error <- d$point_forecast - d$actual_close
  d$abs_error <- abs(d$error)
  d$squared_error <- d$error^2
  d$absolute_percentage_error <- 100 * d$abs_error / d$actual_close
  d$normalized_error <- d$error / d$benchmark_price
  d$actual_direction <- sign(d$actual_close - d$benchmark_price)
  d$predicted_direction <- sign(d$point_forecast - d$benchmark_price)
  d$direction_correct <- d$actual_direction == d$predicted_direction
  benchmark_error <- d$benchmark_price - d$actual_close
  d$absolute_loss_difference <- d$abs_error - abs(benchmark_error)
  d$squared_loss_difference <- d$squared_error - benchmark_error^2
  d$interval_included <- d$actual_close >= d$lower_95 & d$actual_close <= d$upper_95
  d$interval_width <- d$upper_95 - d$lower_95
  d$interval_score <- d$interval_width + 40 * (pmax(d$lower_95 - d$actual_close, 0) +
    pmax(d$actual_close - d$upper_95, 0))
  d
}
score_groups <- function(d) split(d, list(d$information_set, d$evaluation_period), drop = TRUE)
common_dates <- function(x) {
  universe <- sort(unique(x$target))
  models <- unique(x$model)
  good <- table(factor(x$target[is.finite(x$point_forecast)], levels = universe))
  universe[as.integer(good) == length(models)]
}
mean_na <- function(x) if (any(is.finite(x))) mean(x[is.finite(x)]) else NA_real_
cumulative_scores <- function(d) {
  if (!nrow(d)) {
    counts <- c("attempted", "valid", "failed", "common_n", "interval_n")
    metrics <- c("bias", "MAE", "RMSE", "MAPE", "normalized_MAE", "normalized_RMSE", "R2",
      "directional_accuracy", "within_5_pct", "coverage_95", "mean_width", "mean_interval_score")
    return(as.data.frame(c(list(evaluation_period = character(), information_set = character(),
      model = character(), excluded_dates = character()), setNames(rep(list(integer()), length(counts)), counts),
      setNames(rep(list(numeric()), length(metrics)), metrics))))
  }
  dplyr::bind_rows(lapply(score_groups(d), function(x) {
  dates <- common_dates(x)
  dplyr::bind_rows(lapply(split(x, x$model), function(a) {
    z <- a[a$target %in% dates, ]
    benchmark_sse <- sum((z$benchmark_price - z$actual_close)^2)
    data.frame(evaluation_period = a$evaluation_period[1], information_set = a$information_set[1],
      model = a$model[1], attempted = nrow(a), valid = sum(is.finite(a$point_forecast)),
      failed = sum(!is.finite(a$point_forecast)), common_n = nrow(z),
      excluded_dates = paste(setdiff(as.character(a$target), as.character(dates)), collapse = ","),
      bias = mean_na(z$error), MAE = mean_na(z$abs_error), RMSE = sqrt(mean_na(z$squared_error)),
      MAPE = mean_na(z$absolute_percentage_error), normalized_MAE = mean_na(abs(z$normalized_error)),
      normalized_RMSE = sqrt(mean_na(z$normalized_error^2)),
      R2 = if (benchmark_sse > 0) 1 - sum(z$squared_error) / benchmark_sse else NA_real_,
      directional_accuracy = mean_na(z$direction_correct),
      within_5_pct = 100 * mean_na(z$abs_error <= 5), interval_n = sum(is.finite(z$interval_width)),
      coverage_95 = mean_na(z$interval_included), mean_width = mean_na(z$interval_width),
      mean_interval_score = mean_na(z$interval_score))
  }))
  }))
}

write_next_forecast <- function(record) {
  x <- subset(record$forecast, information_set == prior_close)
  target <- x$target[1]
  path <- function(kind, ext) file.path("predictions", paste0("AAPL_", kind, "_", target, ".", ext))
  files <- c(path("all_model_forecasts", "csv"), path("final_forecast", "csv"), path("final_forecast", "md"))
  # Existing dated files are immutable, including the original November 9 forecast.
  if (all(file.exists(files))) return(invisible(NULL))
  z <- subset(x, model == final_model)
  stopifnot(nrow(z) == 1L)
  if (!file.exists(files[1])) save_csv(x[x$model != final_model & x$status == "valid", ], files[1])
  final <- data.frame(origin = z$origin, target = z$target, observed_close = z$benchmark_price,
    forecast_status = z$evaluation_period, execution_timestamp = z$execution_timestamp,
    issue_utc = z$issue_utc, point_model = baseline_name, interval_model = z$interval_model,
    interval_fallback = z$interval_fallback, predicted_close = z$point_forecast,
    predicted_change = z$point_forecast - z$benchmark_price,
    predicted_change_pct = 100 * (z$point_forecast / z$benchmark_price - 1),
    daily_log_return_volatility = z$log_return_volatility, lower_95 = z$lower_95, upper_95 = z$upper_95)
  if (!file.exists(files[2])) save_csv(final, files[2])
  if (!file.exists(files[3])) atomic_write(files[3], function(p) writeLines(c(
    paste("# V2 next-session forecast for", target), "",
    paste("Data through", z$origin, "and prepared at", z$execution_timestamp, "UTC."),
    if (is.na(z$issue_utc)) "Closing-price outcome pending at data cutoff. The forecast was generated after the target open and is classified as retrospective." else
      paste("Issued before the target open at", z$issue_utc, "UTC."),
    "", sprintf("Previous-close forecast: **$%.2f**. %s 95%% interval: **$%.2f–$%.2f**.",
      z$point_forecast, z$interval_model, z$lower_95, z$upper_95),
    if (isTRUE(z$interval_fallback)) "The conditional interval failed the frozen numerical validity checks; the Gaussian benchmark interval was used." else
      "The zero-mean Student-t forecast supplies the interval."), p))
}

run_rolling_evaluation <- function(pair = load_updated_markets(), combined = FALSE) {
  historical <- read.csv(file.path("predictions", "AAPL_time_series_predictions.csv"))
  cutoff <- max(as.Date(historical$target_date))
  latest <- max(pair$aapl$date)
  first <- next_nasdaq_session(cutoff)
  upcoming <- next_nasdaq_session(latest)
  targets <- c(nasdaq_sessions(first, latest), upcoming)
  if (latest < cutoff) stop("Updated prices end before the original historical cutoff.")
  for (i in seq_along(targets)) {
    target <- targets[i]
    origin <- max(pair$aapl$date[pair$aapl$date < target])
    stopifnot(next_nasdaq_session(origin) == target)
    file <- record_path(target)
    old <- if (file.exists(file)) readRDS(file) else NULL
    op <- pair$aapl$open[match(target, pair$aapl$date)]
    if (!is.null(old) && (!is.finite(op) || any(old$forecast$information_set == at_open))) next
    legacy <- if (is.null(old) && target == first) legacy_forecast(first, origin) else NULL
    message("Recording ", target, " from ", origin)
    r <- fit_at_origin(pair, origin, target, op, old, detailed = target == upcoming && is.null(legacy),
      legacy = legacy)
    stopifnot(!anyDuplicated(r$forecast$record_id), all(r$validity$training_end == origin))
    save_record(r, file)
  }
  records <- lapply(vapply(seq_along(targets), function(i) record_path(targets[i]), character(1)), readRDS)
  forecasts <- dplyr::bind_rows(lapply(records, "[[", "forecast"))
  validity <- dplyr::bind_rows(lapply(records, "[[", "validity"))
  stopifnot(!anyDuplicated(forecasts$record_id))
  # Realized closes first become visible to the scoring function here.
  daily <- score_daily(forecasts, pair$aapl)
  if (latest >= first) stopifnot(identical(sort(unique(format(daily$target))), format(nasdaq_sessions(first, latest))))
  opening <- subset(forecasts, information_set == at_open)
  pending <- records[[length(records)]]
  write_next_forecast(pending)
  save_csv(subset(forecasts, information_set == prior_close),
    file.path(forecast_dir, "AAPL_extended_daily_forecasts.csv"))
  save_csv(opening, file.path(forecast_dir, "AAPL_extended_opening_forecasts.csv"))
  save_csv(daily, file.path(forecast_dir, "AAPL_extended_daily_evaluation.csv"))
  save_csv(subset(daily, model == final_model), file.path(forecast_dir, "AAPL_extended_final_model_evaluation.csv"))
  save_csv(validity, file.path(evaluation_dir, "AAPL_extended_model_validity.csv"))
  save_csv(subset(forecasts, status == "withheld"), file.path(evaluation_dir, "AAPL_extended_forecast_failures.csv"))
  scores <- cumulative_scores(daily)
  final_comparison <- cumulative_scores(subset(daily, information_set == prior_close &
    model %in% c(final_model, baseline_name)))
  save_csv(final_comparison, file.path(evaluation_dir, "AAPL_extended_selected_pair_scores.csv"))
  save_csv(scores, file.path(evaluation_dir, "AAPL_extended_model_scores.csv"))
  save_csv(data.frame(original_cutoff = cutoff, extended_start = first, latest_completed = latest,
    evaluated_sessions = length(unique(daily$target)), pending_target = upcoming),
    file.path(evaluation_dir, "AAPL_extended_run_summary.csv"))
  if (exists("write_evaluation_summaries", mode = "function"))
    write_evaluation_summaries(daily, scores, historical, combined)
  message(length(unique(daily$target)), " evaluated sessions; next outcome pending: ", upcoming)
  invisible(list(daily = daily, scores = scores, pending = pending$forecast))
}

if (sys.nframe() == 0L) {
  path <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  if (!file.exists(path)) path <- gsub("~+~", " ", path, fixed = TRUE)
  setwd(dirname(normalizePath(path, mustWork = TRUE)))
  source("AAPL_pipeline_helpers.R")
  source("AAPL_model_helpers.R")
  source("AAPL_forward_prediction.R")
  source("forecast_evaluation.R")
  if (file.exists("AAPL_rolling_reporting.R")) source("AAPL_rolling_reporting.R")
  with_pipeline_lock(run_rolling_evaluation(combined = "--combined" %in% commandArgs(TRUE)))
}
