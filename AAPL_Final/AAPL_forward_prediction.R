# Existing V2 fitters, shared by standalone and rolling runs.
refit_v2 <- function(supplied = NULL, detailed = TRUE, additional = FALSE, only = NULL,
                    refit_dir = file.path("diagnostics", "final_refit")) {
  for (pkg in c("forecast", "rugarch", "vars", "xgboost", "sandwich", "lmtest", "Matrix", "dplyr")) {
    if (!requireNamespace(pkg, quietly = TRUE)) stop("Install package '", pkg, "'.")
  }
  library(rugarch)
  source("AAPL_model_helpers.R", local = TRUE)
  create_aapl_directories()
  if (detailed) dir.create(refit_dir, recursive = TRUE, showWarnings = FALSE)
  set.seed(586L)
  window_size <- 756L
  market <- prepare_market_data(update_data = FALSE, supplied = supplied)
  d <- market$d
  stopifnot(!anyNA(d$date), !anyNA(market$qqq$date), !anyDuplicated(market$qqq$date),
    all(diff(market$qqq$date) > 0), max(d$date) == max(market$qqq$date))
  last <- nrow(d)
  origin <- d$date[last]
  rw <- ret_rows(last)
  tr <- train_rows(last)
  d$qqq_lr <- log(d$qqq_close / lag_k(d$qqq_close, 1))
  d$volume_x <- plogis(d$lrv)
  training <- d[rw, ]
  mean_cov <- c("oc", "cpos")
  returns <- cbind(aapl = d$lr, qqq = d$qqq_lr)
  levels <- cbind(aapl = d$lp_aapl, qqq = d$lp_qqq)
  p_feat <- price_features(d, market$range_hl)
  p_x <- as.matrix(p_feat[, 1:4])
  p_y <- p_feat$next_return
  opening <- opening_features(d[c("date", "open", "close")])
  stopifnot(length(rw) == window_size, length(tr) == window_size, identical(tr + 1L, rw),
    all(d$date[rw - 1L] < d$date[rw]), max(d$date[tr + 1L]) == origin,
    all(is.finite(as.matrix(d[(min(rw) - 1L):last, c("lr", "qqq_lr", mean_cov, "volume_x")]))),
    all(is.finite(p_y[tr])),
    all(is.finite(opening$overnight_return[rw])), all(is.finite(opening$intraday_return[rw])))

  evidence <- function(name) read.csv(file.path("diagnostics", name))
  selection <- evidence("AAPL_model_selection.csv")
  selected <- function(name) {
    row <- subset(selection, model == name & selected)
    stopifnot(nrow(row) == 1L)
    row
  }
  ar_spec <- function(name) {
    r <- selected(name)
    ord <- as.integer(strsplit(r$specification, ",", fixed = TRUE)[[1]])
    stopifnot(length(ord) == 3L, ord[2] == 0)
    list(order = ord, mean = r$intercept, covariates = name == "ARIMAX")
  }
  spec_a <- ar_spec("ARIMA")
  spec_ax <- ar_spec("ARIMAX")
  g_spec <- function(name, ar) {
    r <- selected(name)
    list(order = c(r$p, r$q), dist = r$dist, arma = ar$order[c(1, 3)],
      mean = ar$mean, covariates = ar$covariates)
  }
  spec_g <- g_spec("ARMA-GARCH", spec_a)
  spec_gx <- g_spec("ARMA-GARCH-X", spec_ax)
  spec_zero <- list(order = c(1L, 1L), dist = "std", arma = c(0L, 0L),
    mean = FALSE, covariates = FALSE)
  var_orders <- c(VAR = selected("VAR")$lag, VARX = selected("VARX")$lag)

  result <- function(forecast = rep(NA_real_, 4), scale = NA_character_, volatility = NA_real_,
                     type = NA_character_, status = "valid", reason = "",
                     n = window_size, fields = list(), parameters = NULL, tests = NULL,
                     robust = NULL, correlations = NULL) {
    list(forecast = as.numeric(forecast), scale = scale, volatility = volatility, type = type,
      status = status, reason = reason, n = n, fields = fields, parameters = parameters,
      tests = tests, robust = robust, correlations = correlations)
  }
  plot_check <- function(e, model, fitdf, dist = "norm", shape = NA_real_) {
    if (!detailed) return(NULL)
    path <- file.path(refit_dir, paste0(gsub("[^[:alnum:]]+", "_", model), "_residuals.png"))
    grDevices::png(path, width = 1200, height = 800, res = 125)
    on.exit(grDevices::dev.off())
    diagnose(as.numeric(e), model, fitdf, dist, shape)
  }
  roots_of <- function(b) c(ar = minimum_root(-b[grepl("^ar[0-9]+$", names(b))]),
    ma = minimum_root(b[grepl("^ma[0-9]+$", names(b))]))
  linear_parameters <- function(model, fit) {
    v <- sandwich::NeweyWest(fit, lag = 5, prewhite = FALSE, adjust = TRUE)
    parameter_table(model, coef(fit), sqrt(diag(v)), "HAC")
  }

  refit_arima <- function(model, spec) {
    xr <- if (spec$covariates) as.matrix(d[rw - 1L, mean_cov]) else NULL
    nx <- if (spec$covariates) as.matrix(d[last, mean_cov]) else NULL
    estimate <- function(maxit) {
      if (spec$covariates)
        forecast::Arima(training$lr, order = spec$order, include.mean = spec$mean,
          xreg = xr, optim.control = list(maxit = maxit))
      else
        forecast::Arima(training$lr, order = spec$order, include.mean = spec$mean,
          optim.control = list(maxit = maxit))
    }
    fit <- estimate(1000)
    initial_code <- fit$code
    if (initial_code != 0) fit <- estimate(2000)
    roots <- roots_of(coef(fit))
    fields <- list(AIC = fit$aic, BIC = fit$bic, likelihood_scale = "Gaussian log return",
      optimizer_code = fit$code, initial_optimizer_code = initial_code, min_ar_root = roots[["ar"]], min_ma_root = roots[["ma"]])
    if (fit$code != 0 || any(roots <= 1))
      return(result(status = "withheld", reason = "Nonconverged or inadmissible AR/MA roots",
        n = nobs(fit), fields = fields))
    f <- if (spec$covariates) forecast::forecast(fit, h = 1, level = 95, xreg = nx) else
      forecast::forecast(fit, h = 1, level = 95)
    s <- (f$upper[1] - f$mean[1]) / qnorm(.975)
    tests <- plot_check(residuals(fit), model, sum(spec$order[c(1, 3)]))
    inp <- if (detailed) ar_inputs(fit, xr)
    robust <- if (detailed) do.call(rbind, lapply(c(10L, 20L), function(k) serial_check(inp, model, k)))
    result(to_price(last, c(f$mean[1], f$lower[1], f$upper[1], f$mean[1] + s^2 / 2)),
      "log", s, "Gaussian price median", n = nobs(fit), fields = fields,
      parameters = parameter_table(model, coef(fit), sqrt(diag(vcov(fit))), "likelihood"),
      tests = tests, robust = robust, correlations = if (detailed) residual_correlations(inp$e, model))
  }

  refit_garch <- function(model, spec) {
    mx <- if (spec$covariates) as.matrix(d[rw - 1L, mean_cov]) else NULL
    vx <- if (spec$covariates) as.matrix(d[rw - 1L, "volume_x", drop = FALSE]) else NULL
    sp <- make_spec(spec$order, spec$dist, spec$arma, spec$mean, mx, vx)
    admissible_fit <- function(fit) {
      if (convergence(fit) != 0) return(FALSE)
      b <- coef(fit)
      sig <- as.numeric(sigma(fit))
      dynamic <- b[grepl("^(alpha|beta)[0-9]+$", names(b))]
      isTRUE(all(is.finite(sig) & sig > 0) && persistence(fit) < 1 &&
        b[["omega"]] > 0 && all(dynamic >= 0) && all(roots_of(b) > 1) &&
        (!spec$covariates || b[["vxreg1"]] >= 0) && (spec$dist != "std" || b[["shape"]] > 2))
    }
    estimate <- function(solver) ugarchfit(sp, training$lr, solver = solver,
      solver.control = list(rseed = 586L))
    fit <- estimate("hybrid")
    initial_code <- convergence(fit)
    initial_ma <- if (initial_code == 0) roots_of(coef(fit))[["ma"]] else NA_real_
    solver <- "hybrid"
    if (!admissible_fit(fit)) {
      # Recover the same specification at an admissible optimum.
      solver <- "gosolnp"
      fit <- estimate(solver)
    }
    code <- convergence(fit)
    optimizer <- list(optimizer_code = code, optimizer = solver,
      initial_optimizer_code = initial_code, initial_min_ma_root = initial_ma)
    if (code != 0)
      return(result(status = "withheld", reason = "GARCH optimizer did not converge",
        fields = optimizer))
    b <- coef(fit)
    roots <- roots_of(b)
    persistence <- persistence(fit)
    variance <- as.numeric(sigma(fit))^2
    dynamic <- b[grepl("^(alpha|beta)[0-9]+$", names(b))]
    admissible <- admissible_fit(fit)
    ic <- as.numeric(infocriteria(fit)) * length(variance)
    fields <- c(optimizer, list(AIC = ic[1], BIC = ic[2], likelihood_scale = paste(spec$dist, "log return"),
      min_ar_root = roots[["ar"]], min_ma_root = roots[["ma"]],
      persistence = persistence, min_fitted_variance = min(variance),
      variance_admissible = admissible, omega = unname(b[["omega"]]),
      min_arch_garch = min(dynamic), variance_x = unname(b["vxreg1"]),
      shape = unname(b["shape"])))
    parameters <- parameter_table(model, b, fit@fit$robust.matcoef[names(b), 2], "robust sandwich")
    if (!admissible)
      return(result(status = "withheld", reason = "GARCH parameter or fitted variance constraint failed",
        n = length(variance), fields = fields, parameters = parameters))
    ext <- if (spec$covariates) list(mregfor = as.matrix(d[last, mean_cov]),
      vregfor = as.matrix(d[last, "volume_x", drop = FALSE])) else NULL
    f <- ugarchforecast(fit, n.ahead = 1, external.forecast = ext)
    s <- as.numeric(sigma(f)[1])
    fields$forecast_variance <- s^2
    if (!is.finite(s) || s <= 0)
      return(result(status = "withheld", reason = "Invalid one-step variance", fields = fields,
        parameters = parameters))
    e <- as.numeric(residuals(fit, standardize = TRUE))
    tests <- plot_check(e, model, sum(spec$arma), spec$dist, b["shape"])
    result(garch_interval(last, fitted(f)[1], s, spec$dist, b["shape"]), "log", s,
      if (spec$dist == "std") "Student-t price median" else "Gaussian price median",
      reason = if (solver != "hybrid") "Same specification refitted at an admissible optimum" else "",
      n = length(variance), fields = fields, parameters = parameters, tests = tests,
      correlations = residual_correlations(cbind(aapl = e), model))
  }

  refit_var <- function(model, covariates, stationed) {
    p <- if (stationed) var_orders[if (covariates) "VARX" else "VAR"] else 1L
    values <- if (stationed) returns else levels
    ex <- if (covariates) as.matrix(d[rw - 1L, mean_cov]) else NULL
    fit <- vars::VAR(values[rw, ], p = p, type = "const", exogen = ex)
    eigenvalues <- vars::roots(fit, modulus = FALSE)
    stable <- max(Mod(eigenvalues)) < 1
    fields <- list(AIC = AIC(fit), BIC = BIC(fit),
      likelihood_scale = if (stationed) "Gaussian bivariate log returns" else "Gaussian bivariate log levels",
      var_max_eigenvalue = max(Mod(eigenvalues)), var_eigenvalues = paste(eigenvalues, collapse = ", "))
    parameters <- do.call(rbind, lapply(names(fit$varresult), function(series) {
      eq <- var_equation(fit, series)
      label <- paste(model, series, sep = " / ")
      if (stationed) linear_parameters(label, eq) else
        parameter_table(label, coef(eq), rep(NA_real_, length(coef(eq))), "level reference")
    }))
    inp <- var_inputs(fit)
    tests <- rbind(
      test_row(model, "Adjusted multivariate portmanteau", 20,
        vars::serial.test(fit, lags.pt = 20, type = "PT.adjusted")$serial),
      test_row(model, "Multivariate ARCH LM", 5, vars::arch.test(fit, lags.multi = 5)$arch.mul))
    correlations <- residual_correlations(inp$e, model)
    # The V2 robust references assume a stationary system.
    robust <- if (detailed && stationed && stable) wild_var_lm(fit, model) else NULL
    result_base <- list(n = fit$obs, fields = fields, parameters = parameters, tests = tests,
      correlations = correlations, robust = robust)
    if (!stable)
      return(do.call(result, c(list(status = "withheld", reason = "Companion root at or outside the unit circle"), result_base)))
    eq <- fit$varresult$aapl
    lags <- setNames(as.vector(t(values[last - seq_len(p) + 1L, , drop = FALSE])),
      as.vector(outer(colnames(values), paste0("l", seq_len(p)), paste, sep = ".")))
    x <- c(lags, const = 1, if (covariates) unlist(d[last, mean_cov]))
    mu <- sum(coef(eq)[names(x)] * x)
    s <- summary(eq)$sigma
    center <- if (stationed) log(d$close[last]) else 0
    point <- exp(center + mu + c(0, qnorm(c(.025, .975)) * s, s^2 / 2))
    do.call(result, c(list(forecast = point, scale = "log", volatility = s,
      type = if (stationed) "Gaussian price median" else "Gaussian level-reference median",
      reason = if (stationed) "" else "Integrated-level reference; inferential p-values are descriptive"), result_base))
  }

  regression_diagnostics <- function(model, fit) {
    e <- residuals(fit)
    rbind(test_row(model, "Residual Ljung-Box", 10, Box.test(e, 10, type = "Ljung-Box")),
      test_row(model, "Residual ARCH LM", 10, arch_test(e, 10)),
      test_row(model, "Breusch-Pagan", NA_integer_, lmtest::bptest(fit)))
  }
  refit_ols <- function(model, opening_time = FALSE) {
    if (!opening_time) stopifnot(all(is.finite(p_x[c(tr, last), ])))
    fit <- if (opening_time) lm(intraday_return ~ overnight_return, data = opening[rw, ]) else
      lm(next_return ~ ., data = p_feat[tr, ])
    if (anyNA(coef(fit))) return(result(status = "withheld", reason = "Rank deficient regression", n = nobs(fit)))
    point <- if (opening_time) NA_real_ else
      d$close[last] * (1 + predict(fit, newdata = p_feat[last, ]))
    result(c(point, NA, NA, NA), "arithmetic", type = if (!opening_time) "Conditional arithmetic mean",
      status = if (opening_time) "opening price pending" else "valid",
      reason = if (opening_time) "Target-session open outside the prior-close information set" else "",
      n = nobs(fit), fields = list(AIC = AIC(fit), BIC = BIC(fit),
        likelihood_scale = if (opening_time) "Gaussian arithmetic intraday return" else "Gaussian arithmetic close-to-close return"),
      parameters = linear_parameters(model, fit), tests = regression_diagnostics(model, fit),
      correlations = residual_correlations(cbind(aapl = residuals(fit)), model))
  }
  refit_ridge <- function() {
    stopifnot(all(is.finite(p_x[c(tr, last), ])))
    lambda <- 1
    x <- p_x[tr, ]
    center <- colMeans(x)
    spread <- apply(x, 2, sd)
    stopifnot(all(spread > 0))
    z <- scale(x, center = center, scale = spread)
    slopes <- solve(crossprod(z) + window_size * lambda * diag(ncol(z)), crossprod(z, p_y[tr] - mean(p_y[tr])))
    point <- d$close[last] * (1 + mean(p_y[tr]) + sum((p_x[last, ] - center) / spread * slopes))
    original_slopes <- as.numeric(slopes) / spread
    beta <- c("(Intercept)" = mean(p_y[tr]) - sum(center * original_slopes), original_slopes)
    result(c(point, NA, NA, NA), "arithmetic", type = "Regularized arithmetic return estimate",
      parameters = parameter_table("Ridge", beta, rep(NA_real_, length(beta)), "penalized, original feature scale"))
  }
  refit_xgb <- function() {
    stopifnot(all(is.finite(p_x[c(tr, last), ])))
    fit <- xgboost::xgb.train(params = xgb_params, nrounds = 30L, verbose = 0L,
      data = xgboost::xgb.DMatrix(p_x[tr, , drop = FALSE], label = p_y[tr], nthread = 1L))
    point <- d$close[last] * (1 + predict(fit, xgboost::xgb.DMatrix(p_x[last, , drop = FALSE], nthread = 1L)))
    if (detailed) writeLines(xgboost::xgb.dump(fit), file.path(refit_dir, "AAPL_XGBoost_trees.txt"))
    if (detailed) write.csv(xgboost::xgb.importance(model = fit), file.path(refit_dir, "AAPL_XGBoost_importance.csv"), row.names = FALSE)
    result(c(point, NA, NA, NA), "arithmetic", type = "Boosted arithmetic return estimate")
  }

  ar_text <- function(s) sprintf("ARIMA(%s) %sintercept%s", paste(s$order, collapse = ","),
    if (s$mean) "with " else "without ", if (s$covariates) "; lagged oc and cpos" else "")
  g_text <- function(s) sprintf("ARMA(%s), %s; %s sGARCH(%s)%s",
    paste(s$arma, collapse = ","), if (s$mean) "intercept" else "no intercept", s$dist,
    paste(s$order, collapse = ","), if (s$covariates) "; lagged oc/cpos in mean and volume in variance" else "")
  specifications <- c("Previous close" = "Zero log move; Gaussian trailing log-return SD interval",
    ARIMA = ar_text(spec_a), ARIMAX = ar_text(spec_ax),
    "ARMA-GARCH" = g_text(spec_g), "ARMA-GARCH-X" = g_text(spec_gx), "Zero-mean GARCH" = g_text(spec_zero),
    "Return VAR" = sprintf("VAR(%d), bivariate log returns", var_orders[["VAR"]]),
    "Return VARX" = sprintf("VARX(%d), bivariate log returns with lagged oc and cpos", var_orders[["VARX"]]),
    "VAR(1)" = "VAR(1), bivariate log levels, historical reference",
    "VARX(1)" = "VARX(1), bivariate log levels with lagged oc and cpos, historical reference",
    "Price regression" = "OLS; 1-day and 5-day returns, intraday return, closing position",
    Ridge = "Original standardized ridge, lambda=1; four price features",
    XGBoost = "Original histogram booster, depth 2, 30 rounds; four price features",
    "Opening-gap regression" = "OLS intraday arithmetic return on overnight arithmetic gap")
  fitters <- list(
    "Previous close" = function() result(previous_close(last), "log", sd(training$lr),
      "Previous close", n = 0L),
    ARIMA = function() refit_arima("ARIMA", spec_a),
    ARIMAX = function() refit_arima("ARIMAX", spec_ax),
    "ARMA-GARCH" = function() refit_garch("ARMA-GARCH", spec_g),
    "ARMA-GARCH-X" = function() refit_garch("ARMA-GARCH-X", spec_gx),
    "Zero-mean GARCH" = function() refit_garch("Zero-mean GARCH", spec_zero),
    "Return VAR" = function() refit_var("Return VAR", FALSE, TRUE),
    "Return VARX" = function() refit_var("Return VARX", TRUE, TRUE),
    "VAR(1)" = function() refit_var("VAR(1)", FALSE, FALSE),
    "VARX(1)" = function() refit_var("VARX(1)", TRUE, FALSE),
    "Price regression" = function() refit_ols("Price regression"),
    Ridge = refit_ridge, XGBoost = refit_xgb,
    "Opening-gap regression" = function() refit_ols("Opening-gap regression", TRUE))
  if (additional) {
    daily <- p_feat
    daily$volatility_20d <- zoo::rollapplyr(daily$aapl_ret_1d, 20, sd, fill = NA)
    daily$relative_volume <- d$volume / zoo::rollmeanr(lag_k(d$volume, 1L), 20, fill = NA)
    q <- market$qqq
    for (k in c(1L, 5L))
      daily[[paste0("qqq_ret_", k, "d")]] <- (q$qqq_close / lag_k(q$qqq_close, k) - 1)[match(d$date, q$date)]
    fields <- names(p_feat)[1:4]
    variants <- list(AAPL_price_volatility = c(fields, "volatility_20d"),
      AAPL_price_volatility_volume = c(fields, "volatility_20d", "relative_volume"),
      AAPL_price_QQQ = c(fields, "qqq_ret_1d", "qqq_ret_5d"))
    for (nm in names(variants)) {
      specifications[[nm]] <- paste("OLS:", paste(variants[[nm]], collapse = ", "))
      fitters[[nm]] <- local({
        features <- variants[[nm]]
        function() {
          stopifnot(all(is.finite(as.matrix(daily[c(tr, last), features]))))
          f <- lm(reformulate(features, "next_return"), data = daily[tr, ])
          stopifnot(!anyNA(coef(f)), nobs(f) == window_size)
          result(c(d$close[last] * (1 + predict(f, newdata = daily[last, ])), NA, NA, NA),
            "arithmetic", type = "Conditional arithmetic mean", n = nobs(f))
        }
      })
    }
  }
  if (!is.null(only)) {
    stopifnot(all(only %in% names(fitters)))
    fitters <- fitters[only]
    specifications <- specifications[only]
  }
  stopifnot(identical(names(specifications), names(fitters)))
  fits <- lapply(fitters, function(fit) tryCatch(fit(), error = function(e)
    result(status = "withheld", reason = conditionMessage(e), n = NA_integer_)))
  close_now <- d$close[last]
  fit_summary <- dplyr::bind_rows(lapply(names(fits), function(nm) {
    f <- fits[[nm]]
    is_supervised <- nm %in% c("Price regression", "Ridge", "XGBoost") || startsWith(nm, "AAPL_price_")
    data.frame(model = nm, specification = specifications[[nm]],
      training_start = d$date[min(rw)], training_end = origin,
      first_input_session = d$date[if (is_supervised) min(tr) else min(rw)],
      last_input_session = d$date[if (is_supervised) max(tr) else last],
      input_observations = window_size, effective_estimation_n = f$n,
      status = f$status, note = f$reason, as.data.frame(f$fields, optional = TRUE)[1L, , drop = FALSE])
  }))
  target <- next_nasdaq_session(origin)
  all_forecasts <- do.call(rbind, lapply(names(fits), function(nm) {
    f <- fits[[nm]]
    if (f$status != "valid") return(NULL)
    x <- f$forecast
    stopifnot(is.finite(x[1]), x[1] > 0,
      all(is.na(x[2:3])) || (all(is.finite(x[2:3])) && x[2] < x[1] && x[1] < x[3]))
    arith <- x[1] / close_now - 1
    data.frame(origin, target, model = nm, specification = specifications[[nm]],
      fitted_return = if (f$scale == "log") log(x[1] / close_now) else arith,
      return_scale = f$scale, arithmetic_price_change_pct = 100 * arith,
      point_forecast = x[1], point_type = f$type, log_return_volatility = f$volatility,
      lower_95 = x[2], upper_95 = x[3], gaussian_price_mean_sensitivity = x[4])
  }))
  list(fits = fits, fit_summary = fit_summary, all_forecasts = all_forecasts,
    origin = origin, target = target, close_now = close_now, window_size = window_size,
    training_start = d$date[min(rw)], specifications = specifications)
}

run_forward_prediction <- function() {
  # The original dated record is immutable. Use the rolling pipeline for new origins.
  probe <- read.csv(file.path("market_data", "MacroTrends_Data_Download_AAPL.csv"), skip = 14)
  next_day <- local({
    source("AAPL_model_helpers.R", local = TRUE)
    next_nasdaq_session(max(as.Date(probe$date)))
  })
  existing <- file.path("predictions", paste0("AAPL_final_forecast_", next_day, ".csv"))
  if (file.exists(existing)) {
    print(read.csv(existing), row.names = FALSE)
    return(invisible(existing))
  }
  refit_dir <- file.path("diagnostics", "final_refit")
  refit <- refit_v2(refit_dir = refit_dir)
  fits <- refit$fits
  fit_summary <- refit$fit_summary
  all_forecasts <- refit$all_forecasts
  origin <- refit$origin
  target <- refit$target
  close_now <- refit$close_now
  window_size <- refit$window_size
  specifications <- refit$specifications
  executed <- Sys.time()
  status <- if (executed >= as.POSIXct(paste(target, "09:30:00"), tz = "America/New_York"))
    "Historical reconstruction" else "Prospective"
  timestamp <- format(executed, "%Y-%m-%d %H:%M:%S %Z", tz = "America/New_York")
  evidence <- function(name) read.csv(file.path("diagnostics", name))
  selection <- evidence("AAPL_model_selection.csv")
  selected <- function(name) {
    row <- subset(selection, model == name & selected)
    stopifnot(nrow(row) == 1L)
    row
  }
  ar_spec <- function(name) {
    r <- selected(name)
    ord <- as.integer(strsplit(r$specification, ",", fixed = TRUE)[[1]])
    stopifnot(length(ord) == 3L, ord[2] == 0)
    list(order = ord, mean = r$intercept, covariates = name == "ARIMAX")
  }
  spec_a <- ar_spec("ARIMA")
  spec_ax <- ar_spec("ARIMAX")
  g_spec <- function(name, ar) {
    r <- selected(name)
    list(order = c(r$p, r$q), dist = r$dist, arma = ar$order[c(1, 3)],
      mean = ar$mean, covariates = ar$covariates)
  }
  spec_g <- g_spec("ARMA-GARCH", spec_a)
  spec_gx <- g_spec("ARMA-GARCH-X", spec_ax)
  spec_zero <- list(order = c(1L, 1L), dist = "std", arma = c(0L, 0L),
    mean = FALSE, covariates = FALSE)
  var_orders <- c(VAR = selected("VAR")$lag, VARX = selected("VARX")$lag)

  historical_scores <- evidence("AAPL_time_series_scores.csv")
  interval_history <- evidence("AAPL_prediction_interval_evaluation.csv")
  dollar <- evidence("AAPL_forecast_comparisons.csv")
  normalized <- evidence("AAPL_normalized_forecast_comparisons.csv")
  hist_best <- with(subset(historical_scores, period == "2023-2025"),
    model[which.min(RMSE)])
  hist_score <- function(name, evaluation_period = "2023-2025") {
    subset(historical_scores, model == name & period == evaluation_period)
  }
  hist_interval <- function(name, evaluation_period) {
    subset(interval_history, model == name & period == evaluation_period)
  }
  gain <- function(x) with(x, unique(model[which(benchmark == "Previous close" &
    mean_model_minus_benchmark < 0 & bootstrap_holm < .05)]))
  point_gains <- intersect(gain(dollar), gain(normalized))
  garch_history <- evidence("AAPL_garch_mean_diagnostics.csv")
  hist_zero_bic <- garch_history$BIC[match("Zero mean", garch_history$model)]
  hist_ar_bic <- garch_history$BIC[match("AR(1)", garch_history$model)]

  for (field in c("parameters", "tests", "robust", "correlations")) {
    tab <- dplyr::bind_rows(lapply(fits, "[[", field))
    # ARIMA HAC portmanteau and VAR wild-bootstrap results have different reference columns.
    write.csv(tab, file.path(refit_dir, paste0("AAPL_refit_", field, ".csv")), row.names = FALSE)
  }
  write.csv(fit_summary, file.path(refit_dir, "AAPL_refit_models.csv"), row.names = FALSE)
  capture.output(sessionInfo(), file = file.path(refit_dir, "session_info.txt"))

  forecast_row <- function(name) subset(all_forecasts, model == name)
  baseline <- forecast_row("Previous close")
  zero <- forecast_row("Zero-mean GARCH")
  stopifnot(nrow(baseline) == 1L)
  if (nrow(zero)) stopifnot(isTRUE(all.equal(zero$point_forecast, baseline$point_forecast)))
  # The V2 evidence is exploratory. A point-model gain must appear in both scales
  # and a volatility model must be valid at the origin to be considered.
  point_model <- "Previous close"
  zero_result <- fits[["Zero-mean GARCH"]]
  zero_latest <- zero_result$tests
  recent_disagreement <- sum(zero_latest$p[zero_latest$test %in% c("Ljung-Box squared residuals", "ARCH LM")] < .05,
    na.rm = TRUE)
  zero_pooled <- hist_interval("Zero-mean GARCH", "2023-2025")
  base_pooled <- hist_interval("Previous close", "2023-2025")
  zero_2026 <- hist_interval("Zero-mean GARCH", "2026 check")
  base_2026 <- hist_interval("Previous close", "2026 check")
  use_zero <- nrow(zero) == 1L && recent_disagreement < 2L && hist_zero_bic < hist_ar_bic &&
    zero_pooled$interval_score < base_pooled$interval_score
  interval_model <- if (use_zero) "Zero-mean GARCH" else "Previous close"
  interval <- forecast_row(interval_model)
  final <- data.frame(origin, observed_close = close_now, target, training_start = refit$training_start,
    training_end = origin, training_observations = window_size, execution_et = timestamp,
    forecast_status = status, point_model, interval_model,
    interval_specification = specifications[[interval_model]], predicted_close = baseline$point_forecast,
    predicted_change = baseline$point_forecast - close_now,
    predicted_change_pct = baseline$arithmetic_price_change_pct,
    daily_log_return_volatility = interval$log_return_volatility, lower_95 = interval$lower_95,
    upper_95 = interval$upper_95)
  path <- function(kind, ext) file.path("predictions", paste0("AAPL_", kind, "_", target, ".", ext))
  write.csv(all_forecasts, path("all_model_forecasts", "csv"), row.names = FALSE)
  write.csv(final, path("final_forecast", "csv"), row.names = FALSE)

  best <- hist_score(hist_best)
  bp <- hist_score("Previous close")
  forecast_lines <- apply(all_forecasts[, c("model", "point_forecast", "lower_95", "upper_95")], 1, function(r) {
    amount <- function(x) if (is.na(x)) "—" else sprintf("%.2f", as.numeric(x))
    paste0("| ", r[1], " | ", paste(vapply(r[2:4], amount, character(1)), collapse = " | "), " |")
  })
  latest_garch <- if (nrow(zero)) sprintf(
    "The latest zero-mean fit converged with persistence %.3f and minimum fitted variance %.7f. Its standardized 10-lag Ljung–Box and ARCH-LM p-values were %.3f and %.3f.",
    zero_result$fields$persistence, zero_result$fields$min_fitted_variance,
    with(zero_latest, p[test == "Ljung-Box residuals" & lag == 10]),
    with(zero_latest, p[test == "ARCH LM" & lag == 10])) else
    paste("The latest zero-mean GARCH forecast was withheld.", zero_result$reason)
  withheld <- subset(fit_summary, status == "withheld")
  gx_fit <- fits[["ARMA-GARCH-X"]]
  gx_note <- if (identical(gx_fit$fields$optimizer, "gosolnp")) sprintf(
    "GARCH-X required a second optimizer under the same specification. Its initial MA root modulus was %.6f and the accepted root modulus was %.6f.",
    gx_fit$fields$initial_min_ma_root, gx_fit$fields$min_ma_root) else NULL
  diagnostics_note <- if (nrow(withheld)) paste(
    paste0(withheld$model, " (", withheld$note, ")"), collapse = "; ") else "No prior-close fit was withheld."
  point_evidence <- if (!length(gain(dollar)) && !length(gain(normalized))) {
    "Neither the dollar nor the normalized loss comparisons found a Holm-adjusted gain over the previous close. The previous close is the parsimonious point forecast."
  } else if (!length(point_gains)) {
    "Adjusted gains did not replicate across loss scales. The previous close is the parsimonious point forecast."
  } else {
    paste("Models with adjusted gains on both scales were", paste(point_gains, collapse = ", "),
      ". The previous close remains the fixed benchmark for this frozen V2 refit.")
  }
  writeLines(c(paste("# AAPL closing-price forecast for", target), "",
    paste0("**", status, "**. Executed ", timestamp, ". The supplied datasets end on ", origin,
      ", when AAPL closed at $", sprintf("%.2f", close_now), "."),
    paste0("The training outcomes span ", final$training_start, " through ", origin,
      " (", window_size, " sessions). The Nasdaq holiday calendar determines the target session."), "",
    paste0("**Selected close: $", sprintf("%.2f", final$predicted_close),
      "**, a change of $", sprintf("%.2f", final$predicted_change), " (",
      sprintf("%.2f%%", final$predicted_change_pct), ")."),
    sprintf("The %s 95%% interval is $%.2f to $%.2f, with daily log-return volatility %.2f%%.",
      interval_model, final$lower_95, final$upper_95, 100 * final$daily_log_return_volatility), "",
    "## Selection evidence", "",
    sprintf("%s had the lowest 2023–2025 rolling RMSE ($%.3f versus $%.3f for the previous close), and normalized RMSE %.5f versus %.5f. %s",
      hist_best, best$RMSE, bp$RMSE, best$return_RMSE, bp$return_RMSE, point_evidence),
    sprintf("The zero-mean Student-t specification had lower initial-window BIC than the AR(1) version (%.2f versus %.2f on the same return likelihood and sample). Its conditional price median equals the previous close.",
      hist_zero_bic, hist_ar_bic),
    sprintf("Its 2023–2025 proper interval score and coverage were %.2f and %.1f%%, versus %.2f and %.1f%% for the Gaussian previous-close interval. In 2026 the interval scores were %.2f and %.2f, respectively. Interval skill varied across periods.",
      zero_pooled$interval_score, 100 * zero_pooled$coverage, base_pooled$interval_score,
      100 * base_pooled$coverage, zero_2026$interval_score, base_2026$interval_score),
    latest_garch, gx_note, "",
    "The return-based specifications are supported by the pre-2023 ADF/KPSS and rank-zero Johansen sensitivity checks. Return VAR and VARX remain stable, but their residual ARCH and weak historical point-loss performance make them less persuasive for this forecast.",
    "", "## Competing prior-close forecasts", "",
    "| Model | Forecast ($) | Lower 95% ($) | Upper 95% ($) |",
    "|---|---:|---:|---:|", forecast_lines, "",
    "Student-t price forecasts use the conditional median and transformed quantiles. Gaussian price-mean sensitivities are separate CSV fields. The level VARs are historical reference specifications.",
    paste0("Fit validity: ", diagnostics_note),
    "The opening-gap regression was refitted. Its prediction requires the target session's observed opening price.", "",
    "See [latest fit diagnostic tables](../diagnostics/final_refit) and the [Nasdaq calendar](https://www.nasdaq.com/market-activity/stock-market-holiday-schedule)."),
    path("final_forecast", "md"))
  cat(sprintf("%s | %s -> %s | close $%.2f | 95%% [$%.2f, $%.2f] (%s)\n",
    status, origin, target, final$predicted_close, final$lower_95, final$upper_95, interval_model))
  print(fit_summary[, c("model", "effective_estimation_n", "status", "note")], row.names = FALSE)
}

if (sys.nframe() == 0L) {
  script <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  if (length(script) == 1L) {
    # Some Rscript builds escape spaces when forwarding --file to R.
    if (!file.exists(script)) script <- gsub("~+~", " ", script, fixed = TRUE)
    setwd(dirname(normalizePath(script, mustWork = TRUE)))
  }
  run_forward_prediction()
}
