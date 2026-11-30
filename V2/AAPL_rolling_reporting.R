# Descriptive plots and inference on sufficiently long, contiguous common samples.
evaluation_inference <- function(d) {
  compares <- list(); intervals <- list(); decisions <- list()
  for (x in score_groups(d)) {
    info <- x$information_set[1]
    period <- x$evaluation_period[1]
    group <- paste(period, info, sep = " / ")
    dates <- common_dates(x)
    universe <- sort(unique(x$target))
    contiguous <- length(dates) > 0 && all(diff(match(dates, universe)) == 1L)
    enough <- length(dates) >= 80L && contiguous
    decision <- if (enough) "Paired bootstrap and eligible interval tests" else
      "Inference deferred: requires at least 80 contiguous common dates"
    decisions[[group]] <- data.frame(period, information_set = info, common_n = length(dates),
      contiguous, decision)
    z <- x[x$target %in% dates, ]
    for (nm in unique(z$model)) {
      r <- z[z$model == nm, ]
      r <- r[order(r$target), ]
      n <- sum(is.finite(r$interval_width))
      if (!n) next
      descriptive <- data.frame(model = nm, period, information_set = info, n,
        misses = sum(!r$interval_included, na.rm = TRUE), coverage = mean_na(r$interval_included),
        mean_width = mean_na(r$interval_width), mean_interval_score = mean_na(r$interval_score),
        independence_p = NA_real_, conditional_coverage_p = NA_real_, binomial_reference_p = NA_real_)
      # Sparse miss transitions make the asymptotic reference unreliable.
      if (enough && n >= 120L) {
        cal <- interval_metrics(r$actual_close, r$lower_95, r$upper_95)
        descriptive$binomial_reference_p <- cal$coverage_binomial_p
        if (all(cal[c("n00", "n01", "n10", "n11")] >= 5)) {
          descriptive$independence_p <- cal$LR_independence_p
          descriptive$conditional_coverage_p <- cal$LR_conditional_p
        }
      }
      intervals[[paste(group, nm)]] <- descriptive
    }
    if (!enough) next
    wide <- reshape(z[, c("target", "actual_close", "benchmark_price", "model", "point_forecast")],
      idvar = c("target", "actual_close", "benchmark_price"), timevar = "model", direction = "wide")
    wide <- wide[order(wide$target), ]
    px <- wide[startsWith(names(wide), "point_forecast.")]
    names(px) <- sub("^point_forecast[.]", "", names(px))
    bench <- if (info == prior_close) baseline_name else bench_open
    n <- nrow(wide)
    blocks <- c(5L, 10L, 20L)[n / c(5L, 10L, 20L) >= 8]
    for (units in c("dollars", "normalized arithmetic return")) {
      r <- compare_losses(wide$target, wide$actual_close, px, bench,
        dm_models = if (info == prior_close && units == "dollars") "XGBoost" else character(),
        blocks = blocks, error_scale = if (units == "dollars") rep(1, n) else wide$benchmark_price,
        period_groups = setNames(list(seq_len(n)), period))
      compares[[paste(group, units)]] <- transform(r, information_set = info, loss_units = units)
    }
  }
  comparisons <- if (length(compares)) dplyr::bind_rows(compares) else
    data.frame(period = character(), information_set = character(), model = character(), bootstrap_p = numeric())
  interval_data <- if (length(intervals)) dplyr::bind_rows(intervals) else
    data.frame(model = character(), period = character(), information_set = character(), n = integer())
  inference_status <- if (length(decisions)) dplyr::bind_rows(decisions) else
    data.frame(period = character(), information_set = character(), common_n = integer(),
      contiguous = logical(), decision = character())
  list(comparisons = comparisons, intervals = interval_data, status = inference_status)
}

combined_historical <- function(d, historical) {
  old <- data.frame(model = historical$model, target = as.Date(historical$target_date),
    information_set = prior_close, evaluation_period = "Combined historical retrospective",
    benchmark_price = historical$origin_close, actual_close = historical$actual,
    point_forecast = historical$point, lower_95 = historical$lower, upper_95 = historical$upper)
  # Only compare the same 13 prior-close models on the same historical dates.
  extended <- subset(d, information_set == prior_close & evaluation_period == "Extended retrospective" &
      model %in% core_names)
  pool <- dplyr::bind_rows(old, extended[names(old)])
  pool$evaluation_period <- "Combined historical retrospective"
  observed <- unique(pool[c("target", "actual_close")])
  stopifnot(!anyDuplicated(observed$target))
  ev <- score_daily(pool, data.frame(date = observed$target, close = observed$actual_close))
  cumulative_scores(ev)
}

evaluation_plots <- function(daily, scores) {
  folder <- file.path(evaluation_dir, "plots")
  dir.create(folder, recursive = TRUE, showWarnings = FALSE)
  for (x in score_groups(daily)) {
    info <- x$information_set[1]
    period <- x$evaluation_period[1]
    tag <- paste(info, if (period == "Prospective") "prospective" else "retrospective", sep = "_")
    good <- common_dates(x)
    b <- if (info == prior_close) baseline_name else bench_open
    presentation <- if (info == prior_close) c(b, final_model, "ARMA-GARCH", "ARIMAX") else c(b, opening_name)
    chosen <- x[x$model %in% presentation, ]
    colors <- setNames(c("#48647C", "#087E6A", "#9A4919", "#7759A2")[seq_along(presentation)], presentation)
    draw <- function(name, panels, fun) {
      grDevices::png(file.path(folder, paste0(tag, "_", name, ".png")),
        width = 1400, height = if (panels == 1L) 740 else 1040, res = 125)
      on.exit(grDevices::dev.off())
      par(mfrow = if (panels == 1L) c(1, 1) else c(2, 2), mar = c(4.3, 4.5, 2.7, 1))
      fun()
    }
    line_panel <- function(column, title, ylab, common = FALSE, transform = identity) {
      z <- if (common) chosen[chosen$target %in% good, ] else chosen
      if (!nrow(z) || !any(is.finite(z[[column]]))) {
        plot.new(); title(main = title); text(.5, .5, "No comparable dates")
        return(invisible(NULL))
      }
      series <- lapply(split(z, z$model), function(m) {
        m <- m[order(m$target), ]
        list(date = m$target, value = transform(m[[column]]))
      })
      ylim <- range(unlist(lapply(series, "[[", "value")), finite = TRUE)
      plot(sort(unique(z$target)), rep(NA_real_, length(unique(z$target))), ylim = ylim,
        xlab = "Target session", ylab = ylab, main = title)
      for (nm in names(series)) with(series[[nm]], lines(date, value, type = "o", pch = 16,
        cex = .45, col = colors[nm]))
      legend("topleft", legend = names(series), col = colors[names(series)], lty = 1,
        bty = "n", cex = .68)
    }
    draw("errors", 4L, function() {
      line_panel("abs_error", "Daily absolute errors", "USD")
      line_panel("abs_error", "Cumulative MAE", "USD", TRUE, function(e) cumsum(e) / seq_along(e))
      line_panel("squared_error", "Cumulative RMSE", "USD", TRUE,
        function(e) sqrt(cumsum(e) / seq_along(e)))
      line_panel("absolute_loss_difference", "Cumulative absolute-loss difference", "USD vs benchmark",
        TRUE, cumsum)
      abline(h = 0, lty = 3, col = "grey45")
    })
    draw("squared_loss", 1L, function() {
      line_panel("squared_loss_difference", "Cumulative squared-loss difference", "USD squared vs benchmark",
        TRUE, cumsum)
      if (length(good)) abline(h = 0, lty = 3, col = "grey45")
    })
    draw("forecasts", 1L, function() {
      if (info == prior_close) {
        z <- x[x$model == final_model, ]
        z <- z[order(z$target), ]
        plot(z$target, z$actual_close, type = "n", ylim = range(z[c("lower_95", "upper_95", "actual_close")], na.rm = TRUE),
          xlab = "Target session", ylab = "Close (USD)", main = "Selected forecast, actual close, and 95% interval")
        polygon(c(z$target, rev(z$target)), c(z$lower_95, rev(z$upper_95)),
          col = "#C5E1D9", border = NA)
        segments(z$target, z$lower_95, z$target, z$upper_95, col = "#B5D8D0")
        lines(z$target, z$point_forecast, type = "o", col = "#087E6A", pch = 16, cex = .55)
        lines(z$target, z$actual_close, type = "o", col = "#24364E", pch = 16, cex = .55)
        miss <- which(!z$interval_included)
        points(z$target[miss], z$actual_close[miss], pch = 19, col = "#B92A2D", cex = 1.15)
        legend("topleft", c("Selected point / previous close", "Actual", "Interval miss"),
          col = c("#087E6A", "#24364E", "#B92A2D"), pch = 16, bty = "n")
      } else {
        observed <- unique(chosen[c("target", "actual_close")])
        observed <- observed[order(observed$target), ]
        plot(observed$target, observed$actual_close, type = "o", pch = 16, col = "#24364E",
          ylim = range(c(chosen$point_forecast, observed$actual_close), na.rm = TRUE),
          xlab = "Target session", ylab = "Close (USD)", main = "Opening-time forecasts and actual closes")
        for (nm in presentation) {
          z <- chosen[chosen$model == nm, ]; z <- z[order(z$target), ]
          lines(z$target, z$point_forecast, type = "o", pch = 16, col = colors[nm], cex = .6)
        }
        legend("topleft", c("Actual", presentation), col = c("#24364E", colors[presentation]), pch = 16, bty = "n")
      }
    })
    s <- scores[scores$information_set == info & scores$evaluation_period == period & is.finite(scores$MAE), ]
    if (nrow(s)) {
      grDevices::png(file.path(folder, paste0(tag, "_rankings.png")), width = 1600, height = 860, res = 130)
      tryCatch({
        par(mfrow = c(1, 2), mar = c(4, 13.5, 3, 1))
        for (metric in c("MAE", "RMSE")) {
          j <- order(s[[metric]], decreasing = TRUE)
          barplot(s[[metric]][j], names.arg = s$model[j], horiz = TRUE, las = 1, cex.names = .70,
            col = ifelse(s$model[j] == final_model, "#087E6A", ifelse(s$model[j] == b, "#48647C", "#AEBBC6")),
            xlab = "USD", main = paste(metric, "on common dates"))
        }
      }, finally = grDevices::dev.off())
    }
  }
}

write_evaluation_summaries <- function(daily, scores, historical, combined) {
  inference <- evaluation_inference(daily)
  files <- c(comparisons = "AAPL_extended_forecast_comparisons.csv",
    intervals = "AAPL_extended_interval_evaluation.csv", status = "AAPL_extended_inference_status.csv")
  for (field in names(files)) save_csv(inference[[field]], file.path(evaluation_dir, files[[field]]))
  if (combined) save_csv(combined_historical(daily, historical),
    file.path(evaluation_dir, "AAPL_combined_historical_scores.csv"))
  evaluation_plots(daily, scores)
}
