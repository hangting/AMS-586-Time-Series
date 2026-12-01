# Append Yahoo daily bars after checking venue sessions, overlap and actions.
update_market_data <- function(now = Sys.time()) {
  if (!requireNamespace("quantmod", quietly = TRUE)) stop("Install quantmod.")
  original <- original_markets()
  if (max(original$aapl$date) != max(original$qqq$date)) stop("Original cutoffs differ.")
  previous <- if (any(file.exists(c(aapl_path, qqq_path, update_journal))))
    load_updated_markets() else original
  cutoff <- max(previous$aapl$date)
  from <- max(as.Date("2026-01-01"), cutoff - 15L)
  scheduled <- completed_sessions(from, now)
  expected <- scheduled[scheduled > cutoff]
  audit <- list(execution_utc = stamp(now), source = "Yahoo Finance via quantmod",
    original_aapl_cutoff = max(original$aapl$date), original_qqq_cutoff = max(original$qqq$date),
    previous_cutoff = cutoff, latest_completed = max(scheduled), updated_cutoff = cutoff,
    new_aapl = 0L, new_qqq = 0L, overlap_sessions = 0L, max_aapl_ohlc_difference = NA_real_,
    max_qqq_close_difference = NA_real_, max_aapl_volume_relative_difference = NA_real_,
    max_aapl_close_vs_adjusted = NA_real_, max_qqq_close_vs_adjusted = NA_real_,
    aapl_dividends = "", qqq_dividends = "", splits = "", missing_dates = "",
    adjustment = "Yahoo split-adjusted OHLC and Close, excluding dividend adjustments; stored rows frozen",
    status = "blocked", note = "")
  audit_dir <- file.path(evaluation_dir, "market_update_runs")
  on.exit({
    row <- as.data.frame(audit)
    date_key <- gsub("[^0-9]", "", audit$execution_utc)
    save_csv(row, file.path(audit_dir, paste0(date_key, ".csv")))
    runs <- lapply(sort(list.files(audit_dir, full.names = TRUE)), read.csv, colClasses = "character")
    save_csv(do.call(rbind, runs), file.path(evaluation_dir, "AAPL_data_update_audit.csv"))
  })
  fetch <- function(symbol) {
    x <- quantmod::getSymbols(symbol, src = "yahoo", from = from, to = max(scheduled) + 1L,
      auto.assign = FALSE)
    dates <- as.Date(zoo::index(x))
    frame <- data.frame(date = dates, open = as.numeric(quantmod::Op(x)), high = as.numeric(quantmod::Hi(x)),
      low = as.numeric(quantmod::Lo(x)), close = as.numeric(quantmod::Cl(x)),
      volume = as.numeric(quantmod::Vo(x)), adjusted = as.numeric(quantmod::Ad(x)))
    frame <- frame[frame$date <= max(scheduled), ]
    frame <- frame[order(frame$date), ]
    check_bars(frame, "AAPL")
    if (any(!frame$date %in% scheduled) || any(!is.finite(frame$adjusted) | frame$adjusted <= 0))
      stop(symbol, ": non-session bar or invalid adjusted price")
    actions <- function(fun) fun(symbol, src = "yahoo", from = from, to = max(scheduled) + 1L,
      auto.assign = FALSE)
    list(bars = frame, splits = actions(quantmod::getSplits), dividends = actions(quantmod::getDividends))
  }
  format_actions <- function(x) if (NROW(x))
    paste(paste(as.Date(zoo::index(x)), as.numeric(x), sep = "="), collapse = " | ") else ""
  tryCatch({
    a <- fetch("AAPL"); q <- fetch("QQQ")
    audit$aapl_dividends <- format_actions(a$dividends)
    audit$qqq_dividends <- format_actions(q$dividends)
    audit$splits <- paste(c(format_actions(a$splits), format_actions(q$splits))[c(NROW(a$splits), NROW(q$splits)) > 0],
      collapse = " | ")
    if (NROW(a$splits) || NROW(q$splits))
      stop("Yahoo reports a split within the requested span. Reconcile split bases before appending.")
    audit$max_aapl_close_vs_adjusted <- max(abs(a$bars$close - a$bars$adjusted))
    audit$max_qqq_close_vs_adjusted <- max(abs(q$bars$close - q$bars$adjusted))
    overlap <- scheduled[scheduled <= cutoff]
    if (length(overlap) < 5L) stop("Fewer than five scheduled overlap sessions.")
    missing_a <- scheduled[!scheduled %in% a$bars$date]
    missing_q <- scheduled[!scheduled %in% q$bars$date]
    show_dates <- function(x) paste(format(x), collapse = ",")
    if (length(missing_a) || length(missing_q))
      audit$missing_dates <- sprintf("AAPL: %s | QQQ: %s", show_dates(missing_a), show_dates(missing_q))
    if (!all(overlap %in% a$bars$date) || !all(overlap %in% q$bars$date)) stop("Yahoo overlap has missing bars.")
    audit$overlap_sessions <- length(overlap)
    a0 <- previous$aapl[match(overlap, previous$aapl$date), ]
    q0 <- previous$qqq[match(overlap, previous$qqq$date), ]
    a1 <- a$bars[match(overlap, a$bars$date), ]
    q1 <- q$bars[match(overlap, q$bars$date), ]
    px <- c("open", "high", "low", "close")
    ad <- abs(a0[px] - a1[px])
    qd <- abs(q0$qqq_close - q1$close)
    vd <- abs(a1$volume / a0$volume - 1)
    audit$max_aapl_ohlc_difference <- max(ad)
    audit$max_qqq_close_difference <- max(qd)
    audit$max_aapl_volume_relative_difference <- max(vd)
    if (any(!is.finite(c(as.matrix(ad), qd, vd))) || any(ad > .011) || any(qd > .011) || any(vd > .10))
      stop("Material overlap discrepancy. Limits are $0.011 per price and 10% for volume.")
    paired <- expected %in% a$bars$date & expected %in% q$bars$date
    first_gap <- match(FALSE, paired, nomatch = length(expected) + 1L)
    if (any(paired[seq_along(paired) >= first_gap])) stop("Yahoo bars have an interior missing trading date.")
    append <- expected[seq_len(first_gap - 1L)]
    pair <- list(aapl = rbind(previous$aapl, a$bars[match(append, a$bars$date), names(previous$aapl)]),
      qqq = rbind(previous$qqq, data.frame(date = append, qqq_close = q$bars$close[match(append, q$bars$date)])))
    rownames(pair$aapl) <- NULL; rownames(pair$qqq) <- NULL
    check_market_pair(pair, original)
    if (length(append) || !all(file.exists(c(aapl_path, qqq_path)))) {
      save_record(pair, update_journal)
      publish_market_pair(pair)
      unlink(update_journal)
    }
    audit$updated_cutoff <- max(pair$aapl$date)
    audit$new_aapl <- audit$new_qqq <- length(append)
    audit$status <- if (first_gap <= length(expected)) "provider delay" else "verified"
    audit$note <- "Existing rows preserved. Adjusted Close was inspected but never used in the splice."
    message("Updated market cutoff: ", audit$updated_cutoff, " (", length(append), " appended sessions)")
    invisible(pair)
  }, error = function(e) {
    audit$note <<- conditionMessage(e)
    stop(conditionMessage(e), call. = FALSE)
  })
}

if (sys.nframe() == 0L) {
  # Resolve the script directory before sourcing its sibling.
  path <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  if (!file.exists(path)) path <- gsub("~+~", " ", path, fixed = TRUE)
  setwd(dirname(normalizePath(path, mustWork = TRUE)))
  source("AAPL_pipeline_helpers.R")
  with_pipeline_lock(update_market_data())
}
