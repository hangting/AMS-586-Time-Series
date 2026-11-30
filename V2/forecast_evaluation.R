# Shared paired evaluation for equally spaced trading-session forecasts.
compare_losses <- function(date, actual, predictions, benchmark, dm_models = character(),
                           extra = list(), blocks = c(5L, 10L, 20L), reps = 3999L,
                           error_scale = rep(1, length(actual)), period_groups = NULL) {
  stopifnot(!anyNA(date), !is.unsorted(date), !anyDuplicated(date),
    benchmark %in% names(predictions), length(error_scale) == length(actual),
    all(is.finite(error_scale) & error_scale > 0))
  models <- setdiff(names(predictions), benchmark)
  keep <- is.finite(actual) & apply(is.finite(as.matrix(predictions)), 1, all)
  annual <- split(which(keep), format(date[keep], "%Y"))
  groups <- c(annual, list("2023-2025" = which(keep & format(date, "%Y") %in% 2023:2025)), extra)
  groups <- Filter(length, if (is.null(period_groups)) groups else period_groups)
  set.seed(586L)
  output <- lapply(names(groups), function(period) {
    ix <- groups[[period]]
    n <- length(ix)
    e <- sweep(as.matrix(predictions[ix, , drop = FALSE]), 1, actual[ix], "-")
    e <- sweep(e, 1, error_scale[ix], "/")
    results <- lapply(c("absolute", "squared"), function(loss) {
      l <- if (loss == "absolute") abs(e) else e^2
      differences <- sweep(l[, models, drop = FALSE], 1, l[, benchmark], "-")
      identical_loss <- colSums(differences != 0) == 0
      do.call(rbind, lapply(blocks, function(b) {
        stopifnot(n > b)
        # Circular blocks retain pairing and use the same draws for all models.
        starts <- matrix(sample.int(n, ceiling(n / b) * reps, replace = TRUE), nrow = reps)
        boot <- matrix(vapply(seq_len(reps), function(i) {
          draw <- as.vector(outer(0:(b - 1), starts[i, ], "+"))
          colMeans(differences[(draw[seq_len(n)] - 1) %% n + 1, , drop = FALSE])
        }, numeric(length(models))), nrow = reps, byrow = TRUE)
        means <- colMeans(differences)
        ci <- t(vapply(seq_along(models), function(j) quantile(boot[, j], c(.025, .975)), numeric(2)))
        centered <- sweep(boot, 2, means, "-")
        p <- vapply(seq_along(models), function(j) {
          if (identical_loss[j]) return(NA_real_)
          (1 + sum(abs(centered[, j]) >= abs(means[j]))) / (reps + 1)
        }, numeric(1))
        dm <- vapply(seq_along(models), function(j) {
          if (identical_loss[j] || !models[j] %in% dm_models) return(NA_real_)
          fit <- lm(differences[, j] ~ 1)
          se <- sqrt(sandwich::NeweyWest(fit, lag = 5, prewhite = FALSE, adjust = TRUE)[1, 1])
          if (is.finite(se) && se > 0) 2 * pnorm(-abs(means[j] / se)) else NA_real_
        }, numeric(1))
        data.frame(period, benchmark, model = models, n, loss, block = b, reps,
          mean_model_minus_benchmark = means, baseline_loss = colMeans(l)[benchmark] |> unname(),
          loss_change_percent = 100 * means / mean(l[, benchmark]), lower = ci[, 1], upper = ci[, 2],
          bootstrap_p = p, dm_hac_p = dm, identical_loss, row.names = NULL)
      }))
    })
    do.call(rbind, results)
  })
  out <- do.call(rbind, output)
  # Family includes all periods, losses and models, within a block sensitivity setting.
  out$bootstrap_holm <- ave(out$bootstrap_p, out$block, FUN = function(p) p.adjust(p, "holm"))
  out$dm_holm <- ave(out$dm_hac_p, out$block, FUN = function(p) p.adjust(p, "holm"))
  out
}

forecast_metrics <- function(actual, point, base, naive_direction) {
  e <- point - actual
  move <- sign(point - base)
  realized <- sign(actual - base)
  c(return_RMSE = sqrt(mean((e / base)^2)), return_MAE = mean(abs(e / base)),
    MAPE = 100 * mean(abs(e / actual)), R2 = 1 - sum(e^2) / sum((base - actual)^2),
    direction_all = mean(move == realized), up_benchmark = mean(realized == 1),
    no_move_benchmark = mean(realized == 0), persistence_direction = mean(realized == naive_direction))
}

interval_metrics <- function(actual, lower, upper, adjacent = rep(TRUE, length(actual) - 1L), alpha = .05) {
  keep <- is.finite(lower) & is.finite(upper)
  n <- sum(keep)
  if (!n) return(NULL)
  stopifnot(all(upper[keep] >= lower[keep]), length(adjacent) == length(actual) - 1L)
  hit <- actual < lower | actual > upper
  m <- sum(hit[keep])
  ll <- function(success, total, p) dbinom(success, total, p, log = TRUE) -
    lchoose(total, success)
  uc <- 2 * (ll(m, n, m / n) - ll(m, n, alpha))
  prev <- head(hit, -1); next_hit <- tail(hit, -1)
  pairs <- adjacent & head(keep, -1) & tail(keep, -1)
  transitions <- table(factor(prev[pairs], c(FALSE, TRUE)), factor(next_hit[pairs], c(FALSE, TRUE)))
  from <- rowSums(transitions); to_one <- transitions[, 2]
  ind <- cond <- NA_real_
  if (all(from > 0) && all(colSums(transitions) > 0)) {
    m1 <- sum(to_one); n1 <- sum(from)
    ind <- max(0, 2 * (sum(ll(to_one, from, to_one / from)) - ll(m1, n1, m1 / n1)))
    cond <- uc + ind
  }
  data.frame(n, misses = m, coverage = 1 - m / n, mean_width = mean(upper[keep] - lower[keep]),
    interval_score = mean((upper - lower + 2 / alpha *
      (pmax(lower - actual, 0) + pmax(actual - upper, 0)))[keep]),
    coverage_binomial_p = binom.test(m, n, alpha)$p.value,
    LR_coverage = uc, LR_independence = ind, LR_conditional = cond,
    LR_coverage_p = pchisq(uc, 1, lower.tail = FALSE),
    LR_independence_p = pchisq(ind, 1, lower.tail = FALSE),
    LR_conditional_p = pchisq(cond, 2, lower.tail = FALSE),
    n00 = transitions[1, 1], n01 = transitions[1, 2],
    n10 = transitions[2, 1], n11 = transitions[2, 2])
}
