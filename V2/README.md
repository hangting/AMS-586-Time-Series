# Forecasting AAPL’s next trading-day closing price

AMS 586 Time Series · Stony Brook University · `Stock_AAPL` branch

We forecast one price per target session, AAPL’s regular-session closing price. We issue the first forecast after the previous trading day closes and update it once the target day’s official opening price becomes available. Both forecasts are scored against the same closing price. The first uses the previous close as its benchmark. The update uses the target day’s open. 

## Research design

We ask whether AAPL and QQQ log prices need differencing, whether returns
show linear dependence or conditional heteroskedasticity, whether the two
assets are cointegrated, and whether QQQ or model complexity improves point
forecasts or interval calibration.

Specification evidence and parameter inference use the initial 756
completed sessions (January 2, 2020 through December 30, 2022). Orders and settings are then fixed while
coefficients are refitted daily using the preceding 756 available outcomes.
The 752 targets in 2023–2025 are reported annually and pooled. The 214 targets
from January 2 through November 6, 2026 form a separate historical robustness
check. Both periods were inspected during the original project and the
revised results are historical backtests. Prospective evaluation requires
timestamped forecasts issued before each target close with the specified
forecast-origin information.

## Notebook walkthrough

The steps below follow one target trading day at a time. For example, Friday’s close is the benchmark for Monday’s close. Once Monday’s official open becomes available, the opening model updates the forecast for that same Monday close.

| Step | What the code does | Output to inspect |
|---|---|---|
| 1 · Daily baseline | Sort AAPL prices by trading date and pair each close with the next observed session. Use the current close as the forecast and score by target date so year-end forecasts fall in the correct year. | `predictions/AAPL_baseline_daily_2025.csv` |
| 2 · Diagnose large errors | Split each close-to-close move into the overnight gap and the open-to-close move. Rank the ten largest absolute baseline errors and measure their share of total squared error. | `diagnostics/AAPL_worst_10_days_2025.csv` |
| 3 · Test daily predictors | Align AAPL and QQQ by date. Build trailing returns, AAPL’s open-to-close return and its closing position within the daily range. Add volatility, volume or QQQ returns to the price model and compare forecasts on the same dates. | `diagnostics/AAPL_step3_model_scores.csv` |
| 4A–4C · Build closing-window data | Check one Alpaca session, then one month including an early close. Use the trading calendar to select the last 30 minutes of each session, cache the monthly downloads and check coverage for both symbols. | `market_data/AAPL_QQQ_closing_features_history.csv` |
| 4D–4E · Test closing-window predictors | Add AAPL’s final-30-minute return relative to QQQ, then separately test AAPL’s final-30-minute volume relative to its recent history. Compare each with the same daily price model. | `diagnostics/AAPL_step4d_scores.csv`, `diagnostics/AAPL_step4e_scores.csv` |
| 5A–5B · Compare model types | Hold the four AAPL price features, target dates and 756-session training window fixed. Fit ordinary least squares, ridge and shallow XGBoost. Standardize the ridge inputs within each training window. Examine XGBoost errors on the same ten dates identified in Step 2. | `diagnostics/AAPL_step5b_model_scores.csv`, `diagnostics/AAPL_step5b_tail_scores_2025.csv` |
| 6A–6B · Update at the open | Fit open-to-close return against the overnight gap using the previous 756 completed sessions. Multiply the observed open by one plus the predicted return. Compare with using the open directly, first in 2023–2025 and then through November 6, 2026. | `diagnostics/AAPL_step6a_open_scores.csv`, `diagnostics/AAPL_step6b_open_scores_2026.csv` |
| 7 · Record a forward forecast | Retain the dated session guard, frozen coefficients and actual issue-time recording procedure. | The November 23 ledger was mentioned in the original README and was absent from the supplied files. |

## Results

All dollar amounts are per share. MAE measures the average absolute error. RMSE gives more weight to large misses. The last column counts forecasts within $5 of the actual close.

| Evaluation period | Forecast | RMSE | MAE | Within $5 |
|---|---|---:|---:|---:|
| 2023–2025 | Previous close | $3.22905 | $2.19935 | 686/752 |
| 2023–2025 | Price regression | $3.23204 | $2.19395 | 688/752 |
| 2023–2025 | Ridge | $3.22903 | $2.18869 | 687/752 |
| 2023–2025 | Shallow XGBoost | $3.23750 | $2.19519 | 683/752 |
| 2023–2025 | Opening price | $2.72391 | $1.84521 | 707/752 |
| 2023–2025 | Opening-gap regression | $2.70025 | $1.82958 | 710/752 |
| Jan 2–Nov 6, 2026 | Previous close | $4.92249 | $3.56264 | 162/214 |
| Jan 2–Nov 6, 2026 | Opening price | $4.11899 | $3.11035 | 172/214 |
| Jan 2–Nov 6, 2026 | Opening-gap regression | $4.09626 | $3.05859 | 175/214 |

In the 2025 baseline, ten sessions accounted for 45.69% of total squared error. On seven of those sessions the absolute intraday move exceeded the overnight move.

For a forecast issued the night before, we retained the previous close as the primary benchmark. Ridge reduced three-year MAE by about one cent. XGBoost had the lowest 2025 RMSE among the four main prior-close models, but a higher RMSE than the benchmark in 2023 and 2024. The QQQ regression features produced no consistent annual RMSE gain. The optional closing-window experiments were skipped because the SIP feature data were unavailable.

For the opening update, the gap regression reduced RMSE relative to the opening price in each of 2023, 2024 and 2025 and in the 2026 review period. In 2026, observing the open reduced MAE by about $0.45. The regression reduced it by a further $0.052. Its error exceeded $5 on 39 of 214 days. The 2026 period had already been inspected during development and is reported as a historical check.

### Regression inference and paired losses

The price regressions and opening-gap regression report Newey–West
standard errors, confidence intervals, VIF, serial and variance diagnostics,
and influence measures. The initial opening-gap slope is 0.039 (95% HAC
interval −0.071 to 0.149), with remaining ARCH (10-lag p < 0.001). The two QQQ
terms have a joint HAC p-value of 0.079 in the price regression.

The opening-gap regression reduced pooled 2023–2025 MAE by $0.016 per share
(95% paired 10-session block interval for the gain −$0.004 to $0.037).
The 2026 reduction was $0.052 (interval −$0.013 to $0.119). These intervals
measure incremental gains given the observed open. The nested Clark–West
sensitivity test for 2023–2025 gives a Holm-adjusted p-value of 0.045 for
adjusted squared loss. The paired unadjusted losses provide weaker evidence
of a realized gain.

## Time series models (`aapl_time_series.Rmd`)

The classical notebook audits both input files and uses log returns.
The input audit found 10,544 AAPL rows and 6,960 QQQ rows, without invalid
values or unmatched dates in the common span. AAPL starts earlier. The
source identifies AAPL OHLC as split-adjusted. Neither dataset supplies
an independent unadjusted series to verify its adjustment factors.

The ADF and KPSS results are consistent with I(1) log prices and stationary
first differences for both symbols. This result is stable across the
reported KPSS bandwidths. Return Ljung–Box tests detect linear dependence
in the initial window. Conditional volatility is also evident from ARCH LM
after fitting BIC-selected mean models. The AAPL excess kurtosis of 4.09
motivates Student-t innovations. The Johansen rank-zero trace statistic
of 9.37 is below its 5% critical value of 17.95. The selected rank is zero,
so no VECM forecast enters the comparison.

| Model | Selected specification |
|---|---|
| ARIMA | ARIMA(1,0,0), zero mean, fitted to log returns |
| ARIMAX | ARIMA(2,0,3) errors with lagged AAPL open-to-close log return and closing position |
| ARMA-GARCH | AR(1) mean and Student-t GARCH(1,1) |
| ARMA-GARCH-X | ARMA(2,3) mean with the two mean covariates and Student-t GARCH(2,1), using bounded positive relative volume in variance |
| Zero-mean GARCH | Student-t GARCH(1,1) with a zero conditional mean |
| Return VAR and VARX | BIC-selected lag 1 for AAPL and QQQ log returns, with the lagged AAPL mean covariates in VARX |
| Level VAR(1) and VARX(1) | Original level specifications retained as historical forecast references |

ARIMA residuals retain linear dependence and ARCH. ARIMAX passes the
reported linear checks and retains ARCH. Both return VARs are stable and
retain multivariate serial correlation and ARCH. The HAC Granger
noncausality test for lagged QQQ in the AAPL return equation gives
p = 0.348. The selected GARCH fits converge and pass the reported
standardized-residual checks. Estimated volatility persistence is 0.966
for GARCH and 0.957 for GARCH-X. The volume coefficient is near its
nonnegative lower bound, which limits ordinary Wald inference.

### Rolling forecast results

Results for 2023–2025, in dollars per share:

| Forecast | RMSE | MAE | Within $5 | Out-of-sample R² | 95% coverage | Mean width |
|---|---:|---:|---:|---:|---:|---:|
| Previous close | $3.2290 | $2.1993 | 686/752 | 0.00% | 96.0% | $14.22 |
| ARIMA | $3.2345 | $2.2004 | 685/752 | -0.34% | 96.0% | $14.21 |
| ARIMAX | $3.2473 | $2.2159 | 682/752 | -1.13% | 96.4% | $14.12 |
| ARMA-GARCH | $3.2234 | $2.1940 | 684/752 | 0.35% | 94.4% | $12.75 |
| ARMA-GARCH-X | $3.2612 | $2.2271 | 687/752 | -2.00% | 94.9% | $12.68 |
| Zero-mean GARCH | $3.2290 | $2.1993 | 686/752 | 0.00% | 94.5% | $12.77 |
| VAR(1) | $3.2310 | $2.2235 | 685/752 | -0.12% | 96.0% | $14.17 |
| VARX(1) | $3.2432 | $2.2280 | 685/752 | -0.88% | 96.3% | $14.15 |
| Return VAR | $3.2386 | $2.2009 | 684/752 | -0.59% | 95.9% | $14.22 |
| Return VARX | $3.2363 | $2.2017 | 687/752 | -0.45% | 96.4% | $14.17 |
| Price regression | $3.2320 | $2.1940 | 688/752 | -0.19% | — | — |
| Ridge | $3.2290 | $2.1887 | 687/752 | 0.00% | — | — |
| XGBoost | $3.2375 | $2.1952 | 683/752 | -0.52% | — | — |

ARMA-GARCH had the lowest pooled RMSE ($3.223) against
$3.229 for the previous close.
No model lowered RMSE in every reported year.
No model improved paired loss at the 5% Holm-adjusted threshold.
The pooled ARMA-GARCH absolute-loss difference (model minus benchmark)
was -0.005 dollars (95% paired
interval -0.018 to +0.007).
The paired circular bootstrap uses 3,999 draws with 5-, 10- and 20-session
blocks. XGBoost also has a one-step HAC Diebold–Mariano comparison. Return
RMSE and MAE scale the price error by the previous close. The score tables
also report percentage price errors and directional benchmarks.

The previous-close and original OLS, ridge and XGBoost pooled scores
reproduce the archived regression results. The GARCH moving window now uses
exactly 756 training sessions on every date. GARCH-X also uses a bounded
positive volume regressor with a nonnegative variance contribution. Its
pooled RMSE changed from $3.273 to $3.261. The revised ARIMAX
optimizer limit changes pooled RMSE from $3.248 to $3.247.
All classical models produced point forecasts for the 966 target sessions.

### Interval calibration

Exponentiating the fitted log location gives a price median under
symmetric innovations. The Gaussian mean sensitivity applies the
lognormal correction. Student-t log innovations lack a finite positive
exponential moment, so their point forecasts use the median reference.

For 2023–2025, ARMA-GARCH intervals covered 94.4% of
closes at a mean width of $12.75, compared with
96.0% and $14.22 for the previous close.
Their mean proper interval scores were 18.06
and 19.08, respectively. In 2026, coverage
was 92.1% for ARMA-GARCH and 93.9%
for the previous close. The 2026 interval scores were 29.12 and 27.93,
respectively. The GARCH conditional-coverage test had p = 0.043
in 2026 (unadjusted). The interval table also reports annual coverage
and miss independence. The lower pooled 2023–2025 interval score
therefore did not carry over to the 2026 check.

The zero-mean Student-t GARCH(1,1) training sensitivity had a BIC about
five points lower than the retained AR(1) version. The latter preserves
the original staged comparison. Its robust AR(1) coefficient p-value of
0.171 also weakens the case for an autoregressive mean once conditional
variance is modeled.

### Targeted checks on the initial 756 sessions

The conventional tests remain in the notebook. For ARIMA and ARIMAX, the
robust test adjusts the residual autocovariance covariance matrix for
estimated parameters and uses Bartlett HAC. For the return VAR systems,
the primary robust reference is a 999-draw fixed-design wild-bootstrap
LM test with one sign per innovation vector. The asymptotic multivariate
HAC results also appear as a sensitivity check.

| Reference | Largest absolute residual ACF | Largest absolute residual cross-correlation | Conventional p at 20 lags | Robust p at 20 lags |
|---|---:|---:|---:|---:|
| ARIMA | 0.116 | — | 0.000172 | 0.071 |
| ARIMAX | 0.074 | — | 0.427 | 0.745 |
| VAR | 0.155 | 0.151 | 0.000584 | 0.409 |
| VARX | 0.162 | 0.162 | 0.0003 | 0.233 |

The ARIMA robust p-value at 10 lags is 0.201. At 20 lags the
conclusion depends on the HAC bandwidth, reaching p = 0.0019
with bandwidth 20. Nearby ARMA orders have higher BIC and nearly the same
maximum residual autocorrelation. The ARIMAX training fit was refitted
at the same order with a higher iteration limit, and its robust checks
pass across the tested bandwidths. ARCH remains relevant to the
conditional variance.

At 10 lags, the VARX bootstrap gives p = 0.044 and
Holm-adjusted p = 0.132 across tested horizons.
VAR(2–3) and VARX(2–3) have higher BIC, similar residual correlation
magnitudes and persistent ARCH. The reference ARIMA, ARIMAX, VAR and
VARX orders are retained. The final VAR still gives HAC Granger
noncausality p = 0.348 for lagged QQQ in the AAPL equation.

The sample size by itself provides little explanation for the rejections.
The conventional and robust references differ under conditional
heteroskedasticity. In the ARIMA residuals, clipping the largest magnitudes
at the absolute 99th percentile reduced the largest absolute correlation
from 0.116 to 0.107. Residual standard
deviation was 2.86% in 2020 and 1.59%
in 2021. These differences flag regime and observation sensitivity, while
the descriptive comparisons cannot establish a structural break.

All 24 ADF/KPSS sensitivity cases support nonstationary log prices.
The level VAR lag criteria select lag 2 by BIC and HQ, and lag 10 by AIC
and FPE. Johansen selects rank zero in all 9 lag-by-deterministic
cases. The evidence still supports the return transformation.

### Zero-mean GARCH and normalized forecast losses

The Student-t zero-mean GARCH(1,1) has training BIC -3693.49,
versus -3688.47 for the original AR(1) mean and
-3691.60 for the constant-mean sensitivity. The constant
has an unadjusted robust p-value of 0.030, and zero mean is BIC
preferred. The three fits have positive conditional variances and
persistence near 0.97. The zero-mean rolling price median equals the
previous-close forecast on every date, so its paired point-loss differences
are zero and significance tests are inapplicable.

| Period | Interval | Coverage | Mean width | Proper interval score |
|---|---|---:|---:|---:|
| 2023-2025 | Previous close | 96.0% | $14.22 | 19.08 |
| 2023-2025 | ARMA-GARCH | 94.4% | $12.75 | 18.06 |
| 2023-2025 | Zero-mean GARCH | 94.5% | $12.77 | 18.14 |
| 2026 check | Previous close | 93.9% | $19.03 | 27.93 |
| 2026 check | ARMA-GARCH | 92.1% | $18.75 | 29.12 |
| 2026 check | Zero-mean GARCH | 92.1% | $18.76 | 29.05 |

All 13 models issued forecasts on all 966 target sessions. The audited
ARIMA and ARIMAX roots were outside the unit circle, although the smallest
ARIMAX MA root modulus was 1.00000006. The return VAR and VARX eigenvalues
remained inside the unit circle. Zero-mean GARCH had 0
unresolved optimizer failures, 0 nonpositive
one-step variances and 0 windows with
persistence at or above one among 966 estimates.
The two original GARCH caches retain their verified forecasts and interval
bounds. Their historical coefficient paths were unavailable, so the
persistence audit for those two models is limited to the training fit.

After dividing errors by the previous close or observed open, no
model shows lower paired absolute or squared loss after Holm adjustment at
any tested block length. For the opening-gap regression in 2023–2025,
the normalized MAE difference (model minus opening benchmark) was
-0.77 basis points (95%
10-session block interval -1.81 to
0.17). Normalization reduces the influence of
nominal share prices, while volatility and regime shifts can still affect
the backtests. The dollar comparisons and Clark–West sensitivity remain
available.

## Standalone next-session refit

From the V2 project root, run

```sh
Rscript AAPL_forward_prediction.R
```

The script reads the two local market files and the frozen specification
and evaluation tables under `diagnostics/`. It does not download prices or
rerun the historical backtests. It prints an existing dated prediction
when one has already been published. For an unpublished original-data
target it estimates the V2 models, runs the diagnostics, and writes the
forecast and dated report. Use the incremental pipeline for updated data.
Refitting diagnostics, coefficient tables, residual plots, tree dumps and
package versions are under `diagnostics/final_refit/`.

The supplied data end on November 6, 2026. The programmatic Nasdaq lookup
selects November 9. This is a historical reconstruction. The latest
756-session outcome window is November 2, 2023 through November 6, 2026.
The VAR lag consumes one effective observation. OLS, ridge and XGBoost
use 756 fully labeled training outcomes with predictors dated one
session earlier. The opening-gap fit uses 756 completed sessions and
requires the target opening price for a numerical forecast.

The selected point is the previous close, **$342.37**. The selected
zero-mean Student-t GARCH(1,1) interval is **$329.71–$355.51**, with
forecast daily log-return volatility **1.96%**. ARMA-GARCH had the best
pooled historical RMSE, with a gain of less than one cent per share.
The dollar and normalized comparisons offered no Holm-adjusted evidence
of improvement. Zero-mean GARCH is more parsimonious than AR(1)-GARCH,
converged with positive variance and persistence 0.743, and had a better
pooled 2023–2025 interval score than the Gaussian previous-close
interval. The 2026 comparison favored the Gaussian benchmark, so the
latest interval should be interpreted in light of that period sensitivity.
Student-t price forecasts use the median and log-scale quantiles.

The latest ARIMA passes the 20-lag robust serial check (p = 0.446 at
bandwidth 10). ARIMAX passes the conventional 20-lag test but rejects
under the robust reference (p < 0.001). Return VAR and VARX are stable and
their 20-lag wild-bootstrap p-values are 0.720 and 0.311, with
multivariate ARCH still present. GARCH-X required a seeded alternative
optimizer under the existing specification. The accepted MA root modulus
is 1.054021, versus 0.999915 in the initial fit. The integrated-level
forecasts remain reference comparisons.

[Final refit report](predictions/AAPL_final_forecast_2026-11-09.md) ·
[All prior-close forecasts](predictions/AAPL_all_model_forecasts_2026-11-09.csv)

## Project layout

```text
V2/
├── market_data/          # Original daily inputs and optional local market data
├── diagnostics/          # Historical estimates, forecast scores and statistical tests
│   ├── original_scores/  # Four archived score tables
│   └── final_refit/      # Latest fit estimates and diagnostic outputs
├── predictions/          # Historical forecast ledgers and next-session outputs
├── aapl_cache/           # Existing model-specific rolling caches
├── AAPL_forward_prediction.R
├── AAPL_model_helpers.R
├── aapl_time_series.Rmd and .html
├── AAPL_next_day_forcast.Rmd and .html
├── forecast_evaluation.R
└── README.md
```

The standalone script uses packages already required by the V2 notebooks.
The local calendar covers verified 2026 target sessions. Add a verified
calendar before forecasting into an unsupported year.

## Reproducing the analysis in RStudio

- Open this project directory. Render both R Markdown files with the commands below. Both daily analyses run with the two local CSVs. Their session information records R and package versions.
- The AAPL input is `market_data/MacroTrends_Data_Download_AAPL.csv`. The header follows 14 metadata lines. Daily split-adjusted OHLC and volume data are from [Macrotrends](https://www.macrotrends.net/stocks/charts/AAPL/apple/stock-price-history).
- The QQQ daily input is `market_data/QQQ_daily.csv`, with columns `date` and `qqq_close`. The original QQQ download uses Yahoo Finance through `quantmod`.
- The optional closing-window experiment uses Alpaca SIP minute bars and the trading calendar, including early closes. Set `AAPL_DOWNLOAD_INTRADAY=true` with `APCA_API_KEY_ID` and `APCA_API_SECRET_KEY` set in the environment, or provide `market_data/AAPL_QQQ_closing_features_history.csv` to run the feature experiments from a local copy. [Alpaca historical stock bars](https://docs.alpaca.markets/reference/stockbars)
- The notebooks use `rmarkdown`, `knitr`, `dplyr`, `zoo`, `sandwich`, `lmtest`, `forecast`, `rugarch`, `vars`, `urca`, `xgboost`, `tseries`, `digest` and `Matrix`. The optional retrieval chunks use `quantmod` and `httr2`.
- The original four score tables are in `diagnostics/original_scores/`. The tables in `diagnostics/` include the pre-fit tests, training diagnostics, paired loss comparisons and interval calibration. Model-specific cache fingerprints include the loaded forecast inputs, specifications, forecast code, runtime and relevant package versions. Relocating byte-identical inputs leaves those fingerprints intact. Set `AAPL_WORKERS=1` for serial GARCH refits.

```r
rmarkdown::render("AAPL_next_day_forcast.Rmd")
rmarkdown::render("aapl_time_series.Rmd")
```

## Forward evaluation and limitations

The latest shared local close is November 6, 2026. The notebooks retain the original November 23 opening-record function.
The standalone pipeline handles audited Yahoo updates. The bundled Nasdaq dates cover 2026 and handle
full-day holidays. The November 9 output from the local files is a historical
reconstruction. [Nasdaq trading schedule](https://www.nasdaq.com/market-activity/stock-market-holiday-schedule)

Keep original issue times and forecasts when recording prospective results.
An earnings feature, if investigated later, must use the announcement schedule
as known at issuance. The short regime-specific selection window, historical
reuse, incomplete corporate-action metadata and approximate inference under
dependent financial returns limit generalization.

## Sequential market updates and evaluation

Run from the V2 project root.

```sh
Rscript AAPL_run_pipeline.R
Rscript AAPL_run_pipeline.R --offline
Rscript AAPL_run_pipeline.R --offline --combined
```

The first command runs the Yahoo updater, evaluates newly realized sessions,
publishes the next pending forecast, and renders
`AAPL_rolling_evaluation.html`. The second command uses the local updated
files. The optional combined output pools the same 13 prior-close models
over the original and extended retrospective ledgers. The updater and
rolling evaluator can also run separately with
`Rscript AAPL_update_market_data.R` and `Rscript AAPL_rolling_evaluation.R`.
The online step requires internet access to Yahoo Finance and the
`quantmod` package. The report requires R Markdown and Pandoc.

- **Updated bars.** `market_data/AAPL_daily_updated.csv` and
  `market_data/QQQ_daily_updated.csv` extend the original byte-preserved
  inputs. The updater checks a 15-calendar-day overlap, a price mismatch
  tolerance of $0.011 for cent rounding and a 10% volume discrepancy limit.
  It preserves any smaller original differences. It uses Yahoo
  split-adjusted OHLC and Close, audits cash dividends, checks Adjusted
  Close separately, and stops on a split or material overlap discrepancy.
  Both assets must cover the same consecutive Nasdaq sessions. The 30-minute
  post-close buffer applies to regular and early closes. Missing trailing
  bars can delay the cutoff. The bundled calendar currently covers 2026
  and requires an official update before an uncovered date can be processed.
- **Forecast records.** `predictions/rolling_evaluation/records/` holds
  versioned per-target records saved before scoring, with inputs truncated
  at each simulated origin. Records preserve actual execution timestamps.
  They use an issue timestamp only for a prior-close forecast generated
  before the target open. A repeat run skips saved prior-close refits.
  It uses the frozen opening coefficients once an observed open becomes
  available. Opening forecasts made from completed daily bars are
  retrospective. The original November 9 forecast is imported without
  recalculating its values or changing its timestamp. Changes to the
  frozen specifications require a new record version.
- **Evaluation.** The daily forecasts, errors and selected-model ledger
  are under `predictions/rolling_evaluation/`. Historical daily regression
  variants for volatility, volume and QQQ are included. Optional intraday
  experiments still require the separate minute-bar inputs. Model
  validity, provider audits, failure counts, scores, inference status and
  plots are under `diagnostics/rolling_evaluation/`. The 2023–2025 and prior
  2026 tables stay in their original files. The extension and genuinely
  prospective forecasts are reported separately. Common-date comparisons
  exclude a date where any competing forecast is missing. A separate
  paired summary compares the selected method with the previous close
  on their own common dates.
- **Frozen selection.** The selected point remains the previous close.
  Its interval uses the zero-mean Student-t GARCH fit when admissible
  and the Gaussian previous-close bounds otherwise. Inference is
  deferred until at least 80 contiguous common sessions are available.
  Each reported block length requires at least eight blocks. Asymptotic
  interval independence and conditional-coverage tests also require at
  least 120 intervals and adequately populated miss transitions.

For the current run, the latest completed bar is November 27, 2026.
The extension covers 14 sessions from November 9. Two GARCH-X forecasts
were withheld, leaving 12 common prior-close dates. The November 30
closing outcome is pending in the local datasets. The saved November 30
forecast was generated after the opening bell and is retrospective.
See [extended evaluation report](AAPL_rolling_evaluation.html).
