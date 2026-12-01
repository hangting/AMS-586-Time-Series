# Shared paths and durable records for incremental runs.
market_tz <- "America/New_York"
evaluation_dir <- file.path("diagnostics", "rolling_evaluation")
forecast_dir <- file.path("predictions", "rolling_evaluation")
aapl_path <- file.path("market_data", "AAPL_daily_updated.csv")
qqq_path <- file.path("market_data", "QQQ_daily_updated.csv")
update_journal <- file.path("market_data", ".aapl_update_pending.rds")
stamp <- function(time = Sys.time()) format(time, "%Y-%m-%dT%H:%M:%OS6Z", tz = "UTC")
project_home <- function() {
  path <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  if (length(path) == 1L) {
    if (!file.exists(path)) path <- gsub("~+~", " ", path, fixed = TRUE)
    setwd(dirname(normalizePath(path, mustWork = TRUE)))
  }
}
with_pipeline_lock <- function(expr) {
  lock <- ".aapl_pipeline_lock"
  if (!dir.create(lock, showWarnings = FALSE)) stop("Another V2 run holds ", lock,
    ". Clear a stale lock only after confirming that the prior process stopped.")
  on.exit(unlink(lock, recursive = TRUE), add = TRUE)
  force(expr)
}
atomic_write <- function(path, writer) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  tmp <- tempfile(tmpdir = dirname(path))
  on.exit(unlink(tmp))
  writer(tmp)
  if (!file.rename(tmp, path)) stop("Cannot publish ", path)
  invisible(path)
}
save_csv <- function(x, path) atomic_write(path, function(tmp) write.csv(x, tmp, row.names = FALSE))
save_record <- function(x, path) atomic_write(path, function(tmp) saveRDS(x, tmp))
read_market <- function(path, skip = 0L) {
  x <- read.csv(path, skip = skip)
  x$date <- as.Date(x$date)
  x[order(x$date), , drop = FALSE]
}
original_markets <- function() list(
  aapl = read_market(file.path("market_data", "MacroTrends_Data_Download_AAPL.csv"), 14L),
  qqq = read_market(file.path("market_data", "QQQ_daily.csv")))
nasdaq_sessions <- function(from, to) {
  if (from > to) return(as.Date(character()))
  if (from < as.Date("2026-01-01") || to > as.Date("2026-12-31"))
    stop("The bundled 2026 Nasdaq calendar does not cover the requested dates.")
  closed <- as.Date(paste0("2026-", c("01-01", "01-19", "02-16", "04-03", "05-25",
    "06-19", "07-03", "09-07", "11-26", "12-25")))
  days <- seq(from, to, by = "day")
  days[!format(days, "%u") %in% c("6", "7") & !days %in% closed]
}
session_time <- function(day, time) as.POSIXct(paste(day, time), tz = market_tz)
completed_sessions <- function(from, now = Sys.time(), delay_minutes = 30) {
  today <- as.Date(now, tz = market_tz)
  days <- nasdaq_sessions(from, today)
  if (!length(days)) return(days)
  early <- days %in% as.Date(c("2026-11-27", "2026-12-24"))
  close <- session_time(days, ifelse(early, "13:00:00", "16:00:00"))
  days[close + 60 * delay_minutes <= now]
}
check_bars <- function(x, symbol) {
  fields <- if (symbol == "AAPL") c("open", "high", "low", "close", "volume") else "qqq_close"
  if (!all(c("date", fields) %in% names(x)) || !nrow(x) || anyNA(x$date) ||
      anyDuplicated(x$date) || is.unsorted(x$date) ||
      any(!is.finite(as.matrix(x[fields])) | as.matrix(x[fields]) <= 0))
    stop(symbol, ": missing, duplicate, unordered or nonpositive observations")
  if (symbol == "AAPL" && any(with(x, high < pmax(low, open, close) | low > pmin(open, close))))
    stop("AAPL: inconsistent OHLC observations")
}
check_market_pair <- function(pair, original = original_markets()) {
  check_bars(pair$aapl, "AAPL")
  check_bars(pair$qqq, "QQQ")
  for (name in names(original)) {
    old <- original[[name]]
    cur <- pair[[name]]
    stopifnot(nrow(cur) >= nrow(old), isTRUE(all.equal(old, cur[seq_len(nrow(old)), ],
      tolerance = 0, check.attributes = FALSE)))
  }
  cutoff <- max(original$aapl$date)
  actual_a <- pair$aapl$date[pair$aapl$date > cutoff]
  actual_q <- pair$qqq$date[pair$qqq$date > cutoff]
  expected <- nasdaq_sessions(cutoff + 1L, max(pair$aapl$date))
  stopifnot(max(pair$aapl$date) == max(pair$qqq$date),
    identical(format(actual_a), format(actual_q)),
    identical(format(actual_a), format(expected)))
  invisible(pair)
}
publish_market_pair <- function(pair) {
  save_csv(pair$aapl, aapl_path)
  save_csv(pair$qqq, qqq_path)
}
load_updated_markets <- function() {
  if (file.exists(update_journal)) {
    pending <- readRDS(update_journal)
    check_market_pair(pending)
    publish_market_pair(pending)
    unlink(update_journal)
  }
  if (!all(file.exists(c(aapl_path, qqq_path)))) stop("Both updated market CSVs are required for offline mode.")
  pair <- list(aapl = read_market(aapl_path), qqq = read_market(qqq_path))
  check_market_pair(pair)
  if (!max(pair$aapl$date) %in% completed_sessions(max(pair$aapl$date)))
    stop("The updated cutoff is not a completed Nasdaq session with the publication buffer.")
  pair
}
