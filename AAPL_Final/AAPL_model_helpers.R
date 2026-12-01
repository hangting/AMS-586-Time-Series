# Shared V2 inputs, transformations and diagnostics.
create_aapl_directories <- function() {
  for (dir in c("market_data", "diagnostics", "predictions"))
    dir.create(dir, showWarnings = FALSE, recursive = TRUE)
}

lag_k <- function(x, k) c(rep(NA, k), head(x, -k))

prepare_market_data <- function(update_data = FALSE, supplied = NULL) {
  if (update_data) stop("Use AAPL_run_pipeline.R for audited market updates.")
  if (is.null(supplied)) {
    aapl <- read.csv(file.path("market_data", "MacroTrends_Data_Download_AAPL.csv"), skip = 14)
    aapl$date <- as.Date(aapl$date)
    aapl <- aapl[order(aapl$date), c("date", "open", "high", "low", "close", "volume")]
    qqq <- read.csv(file.path("market_data", "QQQ_daily.csv"))
    qqq$date <- as.Date(qqq$date)

  } else {
    aapl <- supplied$aapl
    qqq <- supplied$qqq
  }

  d <- aapl
  d$qqq_close <- qqq$qqq_close[match(d$date, qqq$date)]
  stopifnot(!anyDuplicated(d$date), !is.unsorted(d$date))

  d$lr      <- log(d$close / lag_k(d$close, 1))                 # daily log return
  d$oc      <- log(d$close / d$open)                            # open-to-close log return
  range_hl  <- d$high - d$low
  d$cpos    <- ifelse(range_hl > 0, (d$close - d$low) / range_hl - 0.5, 0)   # close position in day's range
  prior_vol <- as.numeric(stats::filter(lag_k(d$volume, 1), rep(1 / 20, 20), sides = 1))
  d$lrv     <- log(d$volume / prior_vol)                        # log volume relative to previous 20 days
  d$lp_aapl <- log(d$close)
  d$lp_qqq  <- log(d$qqq_close)
  list(aapl = aapl, qqq = qqq, d = d, range_hl = range_hl)
}

price_features <- function(d, range_hl) {
  p_feat <- data.frame(
    aapl_ret_1d     = d$close / lag_k(d$close, 1) - 1,
    aapl_ret_5d     = d$close / lag_k(d$close, 5) - 1,
    intraday_return = d$close / d$open - 1,
    close_position  = ifelse(range_hl > 0, (d$close - d$low) / range_hl - 0.5, NA))
  p_feat$next_return <- c(d$close[-1], NA) / d$close - 1
  p_feat
}

opening_features <- function(prices) {
  prices$previous_close <- c(NA_real_, head(prices$close, -1))
  prices$overnight_return <- prices$open / prices$previous_close - 1
  prices$intraday_return <- prices$close / prices$open - 1
  prices
}

ret_rows <- function(i) (i - window_size + 1L):i                     # 756 returns or prices ending at i
to_price <- function(i, x) d$close[i] * exp(x)

train_rows <- function(i) (i - window_size):(i - 1L)

xgb_params <- list(objective = "reg:squarederror", tree_method = "hist", max_depth = 2L,
  min_child_weight = 30, eta = 0.05, max_bin = 64L, base_score = 0, nthread = 1L, seed = 586L)

make_spec <- function(order, dist, arma, include_mean, mean_x = NULL, var_x = NULL) {
  sp <- ugarchspec(variance.model = list(model = "sGARCH", garchOrder = order, external.regressors = var_x),
             mean.model = list(armaOrder = arma, include.mean = include_mean, external.regressors = mean_x),
             distribution.model = dist)
  if (!is.null(var_x)) setbounds(sp) <- list(vxreg1 = c(0, 1))
  sp
}

previous_close <- function(i) {
  s <- sd(d$lr[ret_rows(i)])
  c(d$close[i], to_price(i, qnorm(c(0.025, 0.975)) * s), to_price(i, s^2 / 2))
}

garch_interval <- function(i, mu, sigma, dist, shape) {
  if (!is.finite(mu) || !is.finite(sigma) || sigma <= 0) return(rep(NA_real_, 4))
  q <- if (dist == "norm") qnorm(c(0.025, 0.975)) else
    sapply(c(0.025, 0.975), function(p) qdist("std", p, mu = 0, sigma = 1, shape = shape))
  to_price(i, c(mu, mu + q * sigma, if (dist == "norm") mu + sigma^2 / 2 else NA_real_))
}

next_nasdaq_session <- function(origin) {
  stopifnot(inherits(origin, "Date"), length(origin) == 1L, !is.na(origin))
  # Official Nasdaq full-day closures. Early closes remain trading sessions.
  # https://www.nasdaq.com/market-activity/stock-market-holiday-schedule
  closures <- as.Date(paste0("2026-", c("01-01", "01-19", "02-16", "04-03", "05-25",
    "06-19", "07-03", "09-07", "11-26", "12-25")))
  candidates <- seq(origin + 1, by = "day", length.out = 10)
  candidates <- candidates[!format(candidates, "%u") %in% c("6", "7") & !candidates %in% closures]
  target <- candidates[1]
  if (is.na(target) || format(target, "%Y") != "2026" || origin < as.Date("2025-12-31"))
    stop("No verified next session in the bundled 2026 Nasdaq calendar.")
  target
}

test_row <- function(label, test, lag, result) {
  statistic <- unname(result$statistic)
  df <- unname(result$parameter)
  # Several package tests subtract the chi-squared CDF from one.
  p <- if (result$p.value == 0) pchisq(statistic, df, lower.tail = FALSE) else result$p.value
  data.frame(model = label, test, lag, statistic, df, p, row.names = NULL)
}

arch_test <- function(x, lag) {
  z <- as.data.frame(embed(as.numeric(x)^2, lag + 1))
  statistic <- nrow(z) * summary(lm(V1 ~ ., z))$r.squared
  list(statistic = statistic, parameter = lag, p.value = pchisq(statistic, lag, lower.tail = FALSE))
}

parameter_table <- function(model, est, se, covariance) {
  z <- est / se
  data.frame(model, parameter = names(est), estimate = unname(est), se = unname(se),
    statistic = unname(z), lower = unname(est - qnorm(.975) * se), upper = unname(est + qnorm(.975) * se),
    p = unname(2 * pnorm(-abs(z))), covariance, row.names = NULL)
}

var_equation <- function(fit, series) {
  rhs <- names(coef(fit$varresult[[series]]))
  lm(reformulate(rhs, series, intercept = FALSE), data = as.data.frame(fit$datamat))
}

diagnose <- function(x, label, fitdf, dist = "norm", shape = NA_real_) {
  par(mfrow = c(2, 3))
  plot(x, type = "l", main = label, xlab = "Session", ylab = "Residual")
  acf(x, lag.max = 20, main = "Residual ACF")
  pacf(x, lag.max = 20, main = "Residual PACF")
  acf(x^2, lag.max = 20, main = "Squared residual ACF")
  if (dist == "norm") {
    qqnorm(x); qqline(x)
  } else {
    theoretical <- qdist("std", ppoints(length(x)), shape = shape)
    plot(theoretical, sort(x), xlab = "Fitted Student-t quantiles", ylab = "Residual quantiles")
    abline(0, 1)
  }
  do.call(rbind, lapply(c(10L, 20L), function(k) rbind(
    test_row(label, "Ljung-Box residuals", k, Box.test(x, lag = k, type = "Ljung-Box", fitdf = fitdf)),
    test_row(label, "Ljung-Box squared residuals", k, Box.test(x^2, lag = k, type = "Ljung-Box")),
    test_row(label, "ARCH LM", k, arch_test(x, k)))))
}

minimum_root <- function(coefs) if (length(coefs)) min(Mod(polyroot(c(1, coefs)))) else Inf

var_inputs <- function(fit) {
  e <- residuals(fit)
  x <- -as.matrix(fit$datamat[, -(seq_len(ncol(e))), drop = FALSE])
  list(e = e, jac = rep(list(x), ncol(e)))
}

serial_check <- function(inputs, model, lag, bandwidths = c(5L, 10L, 20L)) {
  e <- inputs$e
  jac <- inputs$jac
  k <- ncol(e)
  n <- nrow(e)
  use <- (lag + 1L):n
  product <- do.call(cbind, lapply(seq_len(lag), function(l)
    do.call(cbind, lapply(seq_len(k), function(b) e[use, , drop = FALSE] * e[use - l, b]))))
  score <- do.call(cbind, lapply(seq_len(k), function(a) jac[[a]][use, , drop = FALSE] * e[use, a]))
  adjusted <- product
  if (ncol(score)) {
    # Each VAR equation has its own parameter block, including lagged residual effects.
    ij <- expand.grid(current = seq_len(k), previous = seq_len(k), lag = seq_len(lag))
    sensitivity <- do.call(rbind, lapply(seq_len(nrow(ij)), function(j) {
      a <- ij$current[j]; b <- ij$previous[j]; l <- ij$lag[j]
      unlist(lapply(seq_len(k), function(eq) {
        first <- if (eq == a) colMeans(jac[[eq]][use, , drop = FALSE] * e[use - l, b]) else 0
        second <- if (eq == b) colMeans(jac[[eq]][use - l, , drop = FALSE] * e[use, a]) else 0
        rep(first + second, length.out = ncol(jac[[eq]]))
      }))
    }))
    bread <- as.matrix(Matrix::bdiag(lapply(jac, function(j) crossprod(j[use, , drop = FALSE]) / length(use))))
    adjusted <- product - score %*% solve(bread, t(sensitivity))
  }
  # Keep the original moment in the numerator; only the covariance is adjusted.
  centered <- scale(adjusted, center = TRUE, scale = FALSE)
  m <- length(use)
  do.call(rbind, lapply(bandwidths, function(bw) {
    covariance <- crossprod(centered) / m
    for (j in seq_len(bw)) {
      g <- crossprod(centered[(j + 1L):m, , drop = FALSE], centered[1:(m - j), , drop = FALSE]) / m
      covariance <- covariance + (1 - j / (bw + 1)) * (g + t(g))
    }
    eig <- eigen(covariance, symmetric = TRUE)
    active <- eig$values > max(eig$values) * 1e-9
    statistic <- m * sum(drop(crossprod(eig$vectors[, active, drop = FALSE], colMeans(product)))^2 / eig$values[active])
    data.frame(model, lag, bandwidth = bw, statistic, df = sum(active),
      p = pchisq(statistic, sum(active), lower.tail = FALSE))
  }))
}

residual_correlations <- function(e, model, max_lag = 20L) {
  e <- as.matrix(e)
  a <- acf(e, lag.max = max_lag, plot = FALSE)$acf
  out <- expand.grid(lag = seq_len(max_lag), current = colnames(e), previous = colnames(e))
  # R stores corr(e[t+lag,current], e[t,previous]) at positive lags.
  out$correlation <- as.vector(a[-1, , , drop = FALSE])
  cbind(model, out)
}

wild_var_lm <- function(fit, model, lags = c(5L, 10L, 20L), reps = 999L) {
  inp <- var_inputs(fit)
  u <- inp$e
  x <- -inp$jac[[1]]
  n <- nrow(u)
  k <- ncol(u)
  restricted <- qr(x)
  # As in the auxiliary LM regression, unavailable presample residuals are zero.
  lm_statistic <- function(e) {
    inv <- solve(crossprod(e))
    z <- embed(rbind(matrix(0, max(lags), k), e), max(lags) + 1L)[, -seq_len(k)]
    vapply(lags, function(h) {
      auxiliary <- qr(cbind(x, z[, seq_len(h * k), drop = FALSE]))
      fitted <- qr.fitted(auxiliary, e)
      n * sum(inv * crossprod(fitted))
    }, numeric(1))
  }
  observed <- lm_statistic(u)
  set.seed(586L)
  boot <- vapply(seq_len(reps), function(i)
    lm_statistic(qr.resid(restricted, u * sample(c(-1, 1), n, replace = TRUE))), numeric(length(lags)))
  p <- (1 + rowSums(boot >= observed)) / (reps + 1)
  data.frame(model, lag = lags, statistic = observed, restrictions = lags * k^2,
    reps, p, p_holm_horizons = p.adjust(p, "holm"))
}

ar_inputs <- function(fit, xr = NULL) {
  ord <- unname(forecast::arimaorder(fit)[1:3])
  b <- coef(fit)
  derivative <- matrix(numeric(), nrow(training), 0)
  if (length(b)) {
    innovation <- function(theta) as.numeric(residuals(stats::arima(training$lr,
      order = ord, xreg = xr, include.mean = "intercept" %in% names(b),
      fixed = theta, transform.pars = FALSE, method = "ML")))
    derivative <- vapply(seq_along(b), function(j) {
      h <- 1e-5 * max(1, abs(b[j]))
      delta <- replace(rep(0, length(b)), j, h)
      (innovation(b + delta) - innovation(b - delta)) / (2 * h)
    }, numeric(nrow(training)))
  }
  list(e = cbind(aapl = as.numeric(residuals(fit))), jac = list(derivative))
}
