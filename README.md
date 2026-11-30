# Store Sales — Time Series Forecasting

AMS 586 Time Series · Stony Brook University · `Kaggle` branch

[Kaggle competition and datasets](https://www.kaggle.com/competitions/store-sales-time-series-forecasting/data)

This project forecasts daily sales across 54 stores and 33 product families using regression and seasonal ARIMA (SARIMA). The final implementation is [`model_demo/selection.Rmd`](model_demo/selection.Rmd), an updated version of the original model-selection framework. It combines sampling-based statistical inference, pooled regression, series-specific SARIMA identification, chronological cross-validation and automated covariate selection.

## Project Files and Results

- `storesales.rmd`: original data preparation, exploratory analysis, time series modeling and prediction generation. Predictions are saved in `submission.csv`.
- `holdout.Rmd`: comparison of series-specific, family-specific and global regression structures with individual SARIMA residual models on a historical holdout.
- `selection.Rmd`: original framework for comparing regression structures, covariates and training start dates using historical forecasting windows.
- [`model_demo/`](model_demo/): updated statistical inference and forecasting implementation, saved model-selection results, intermediate caches and the final Kaggle submission.

### Kaggle Forecasting Results

| Model | Kaggle RMSLE |
|---|---:|
| Original model (`storesales.rmd`) | 0.46833 |
| Original model using history starting in 2015 | 0.44214 |
| Series-specific regression–SARIMA | 0.44094 |
| Family-specific regression–SARIMA | 0.42357 |
| Adaptive regression pooling by product family | 0.42693 |
| Original global regression–SARIMA | 0.41059 |
| **Updated global regression–SARIMA (`model_demo/selection.Rmd`)** | **0.40954** |

Lower root mean squared logarithmic error (RMSLE) indicates better forecasting accuracy. These are recorded Kaggle scores. The updated global model has the lowest observed score among the models listed above; the differences do not establish statistically significant superiority on independent future data.

---

## Model Demo: Statistical Time Series Analysis and Forecasting

### 1. Experimental Results

#### 1.1. Selected Model Configuration

| Parameter | Selected setting |
|---|---|
| Regression approach | Global pooled slopes; series-specific intercepts |
| Time series model | Individual SARIMA residual models |
| Annual Fourier harmonics (K) | 3 (three sine–cosine pairs) |
| Oil price | Excluded |
| Payday indicators | Included |
| Holiday effects | Retained |
| Christmas and New Year effects | Retained |
| Mother's Day effects | Retained |
| Earthquake effects | Retained |
| Promotion-recording regime effects | Retained |
| VAR extension | Disabled |
| Validation method | Two-fold expanding-window cross-validation |
| Initial training history | 730 calendar days |
| Validation training start | July 16, 2015 |
| Final estimation history | January 1, 2013–August 15, 2017 |
| Forecast horizon | 16 days |
| Seasonal period | 7 days |
| Information criterion | AICc |
| Maximum ordinary and seasonal differencing | d ≤ 1, D ≤ 1 |
| SARIMA identification | Stepwise search, 60-model budget, approximate search |
| Drift | Disabled |
| Number of stores | 54 |
| Number of product families | 33 |
| Number of time series | 1,782 |
| Unique pilot series sampled | 453 |
| Successful pilot identifications | 446 |
| Pilot identification failures | 7 |
| Statistical significance level | 0.05 |
| Order aggregation quantile | 0.90 |
| Bootstrap replications | 1,000 |

#### 1.2. Statistical Inference Results

The sampling-based statistical analysis identified the following maximum SARIMA search orders:

| Parameter | Inferred maximum |
|---|---:|
| Ordinary autoregressive order (p) | 3 |
| Ordinary moving-average order (q) | 2 |
| Seasonal autoregressive order (P) | 5 |
| Seasonal moving-average order (Q) | 1 |

With weekly seasonality, the maximum seasonal AR order permits seasonal autoregressive terms at lags 7, 14, 21, 28 and 35. These are upper search bounds, not the orders assigned to every series. Individual SARIMA orders are subsequently identified separately, subject to feasible bounds for the available history.

The joint empirical coverage of the identified pilot orders by these bounds was approximately 83.0%. This describes the successful pilot identifications, not simultaneous coverage of the true orders across all series.

#### 1.3. Forecasting Results

| Evaluation | Forecast dates | RMSLE |
|---|---|---:|
| Model-selection fold 1 | July 15–30, 2017 | 0.407202 |
| Model-selection fold 2 | July 31–August 15, 2017 | 0.480625 |
| Pooled model-selection RMSLE | July 15–August 15, 2017 | 0.445429 |
| **Kaggle submission (`finaldat.csv`)** | **August 16–31, 2017** | **0.40954** |

Each historical fold contains 28,512 forecast observations; the pooled score uses all 57,024 observations. The two folds are used to select the forecasting configuration, so their scores are not independent estimates of the selected model's generalization performance. The Kaggle score is a separate, recorded competition result for the final submission.

After model selection, the chosen specification was refitted using all eligible historical observations through August 15, 2017. The final estimation statuses across the 1,782 series were:

| Status | Number of series |
|---|---:|
| Successful SARIMA estimation | 1,718 |
| Inactive | 59 |
| Short-history fallback | 1 |
| Estimation-failure fallback | 4 |
| Total | 1,782 |

The final submission contains 28,512 finite, nonnegative sales forecasts.

### 2. Data Preparation and Exploratory Data Analysis

#### 2.1. Data Structure

Each daily time series is identified by its store and product family. The response variable is transformed as:

```text
z[s,t] = log(1 + sales[s,t])
```

The logarithmic transformation reduces the influence of large sales observations and aligns the modeling scale with the RMSLE criterion.

For each forecast origin, regression estimation uses only observed sales at or before that origin and within the permitted training window. Observations before a series' first positive sale observed by the origin are excluded. Missing calendar dates in the regression residuals are interpolated using `forecast::na.interp()` with weekly seasonal frequency, within the historical fitting interval.

#### 2.2. Explanatory Variables

The framework supports the following variables:

| Variable | Description | Final model |
|---|---|---|
| Trend | Linear temporal trend | Included |
| Weekday | Six weekday dummy variables | Included |
| Promotions | `log(1 + onpromotion)` | Included |
| Fourier terms | Annual sine and cosine functions with period 365.25 days | K = 3 |
| Oil price | Trailing mean of the last 30 available oil-price observations, carried forward on missing dates | Excluded |
| Payday | Indicators for the 15th and last day of each month | Included |
| Holidays | Selected national holiday indicators and regional/local holiday effects | Included |
| Bridge days | Holiday-related bridge days | Included |
| Workdays | Compensating workdays | Included |
| Christmas | Christmas and New Year shopping effects | Included |
| Mother's Day | Special shopping-event effects | Included |
| Earthquake | National and regional effects of the 2016 earthquake | Included |
| Promotion gap | Indicator for the historical period when promotions were not recorded | Included |

Store metadata are used to construct geographical calendar effects. Transaction data are imported but are not included as explanatory variables.

The forecasting exercise is conditional on the competition-supplied covariates. Promotion counts on forecast dates are treated as known. Oil prices are considered during model selection using the supplied date-specific observations, but oil is excluded from the final model. See Section 13 for the implications for real-world forecasting.

### 3. A0: Sampling-Based Statistical Inference

A0 determines statistically informed SARIMA search bounds before the main forecasting configuration search. The analysis uses regression residuals after accounting for deterministic trends, seasonality, promotions and calendar covariates.

#### 3.1. Stratified Sampling

The pilot sample is constructed by stratified sampling within product family:

- Sample up to five eligible stores from each product family.
- Repeat sampling three times using a fixed random seed (123).
- Require at least 180 historical observations after the first positive sale within the pilot window.
- Remove duplicate series across the sampling repetitions.

The completed experiment sampled 453 unique series, with 446 successful pilot identifications and seven unsuccessful identifications. A further 92 series were ineligible for pilot sampling.

A reference regression uses the largest configured Fourier count, oil prices, payday indicators and all default explanatory-variable blocks. The pilot regression is fitted using the permitted historical panel, and the selected residual series are used for statistical inference. Only historical sales from July 16, 2015 through the earliest validation origin, July 14, 2017, are used in this stage.

#### 3.2. Stationarity and Differencing Analysis

| Statistical test | Null hypothesis or purpose |
|---|---|
| Augmented Dickey–Fuller (ADF) | Unit-root null hypothesis |
| KPSS | Level-stationarity null hypothesis |
| OCSB | Screening for seasonal differencing |

Seasonal differencing is investigated first using the OCSB statistic and its tabulated critical value. Ordinary differencing is then investigated using ADF and KPSS. The ordinary differencing order increases when KPSS rejects stationarity and ADF fails to reject the unit-root null; otherwise the lower order is retained.

The default significance level is 0.05, and ordinary and seasonal differencing orders are each bounded by one. These are screening rules for the pilot residuals, not definitive tests of the true data-generating process. In the operational SARIMA fits, differencing orders are selected separately by `auto.arima()` within the configured limits rather than inherited directly from the pilot models.

#### 3.3. ACF and PACF Analysis

The autocorrelation function (ACF) and partial autocorrelation function (PACF) are calculated for the differenced pilot regression residuals. The default maximum examined lag is 84, subject to sample-length restrictions.

The ACF screens possible moving-average orders, while the PACF screens possible autoregressive orders. Lags divisible by the seasonal period provide information about seasonal orders; the remaining lags inform ordinary-order screening.

The significance screening uses:

- Bartlett standard errors for the ACF.
- Asymptotic standard errors for the PACF.
- Two-sided significance tests.
- Holm adjustment across the examined ACF and PACF lags within each pilot series.

Significant lags, together with a small allowance for neighboring orders and mixed models, define candidate-specific pilot SARIMA search spaces. These tests serve as screening heuristics rather than formal identification guarantees.

#### 3.4. Pilot Model Identification

Pilot models are identified using `forecast::auto.arima()` with the configured preliminary caps:

| Parameter | Default cap |
|---|---:|
| Ordinary AR order | 14 |
| Ordinary MA order | 14 |
| Seasonal AR order | 6 |
| Seasonal MA order | 6 |

These caps are further restricted by sample length and ACF/PACF screening. The pilot uses stepwise search without the approximation option (`approximation = FALSE`) and AICc as the default information criterion. AIC and BIC are also supported.

| Diagnostic | Purpose |
|---|---|
| Coefficient significance | Examine estimates relative to asymptotic standard errors |
| Likelihood-ratio diagnostic | Compare the identified model with a corresponding differencing-only model |
| Ljung–Box test | Examine remaining residual autocorrelation |
| AR polynomial roots | Check stationarity of the autoregressive component |
| MA polynomial roots | Check invertibility of the moving-average component |
| Convergence check | Reject unsuccessful numerical estimation |

Convergence, stationarity and invertibility are fitting safeguards. Coefficient significance, likelihood-ratio and Ljung–Box results are exploratory diagnostics, not mandatory model-rejection criteria or confirmatory post-selection tests.

#### 3.5. Aggregation and Bootstrap Analysis

The successfully identified pilot orders are aggregated to determine the operational SARIMA search bounds. Available aggregation methods are mean, median, quantile, maximum and bootstrap upper confidence bound.

The completed experiment uses the ceiling of the marginal empirical 90th percentile of each of p, q, P and Q:

```text
bound_j = ceiling(quantile(identified_order_j, 0.90))
```

A store-cluster bootstrap with 1,000 replications estimates uncertainty in the order quantiles at a nominal 95% confidence level. Resampling stores preserves the sampled product families associated with each resampled store.

The bootstrap reports two-sided percentile intervals and one-sided upper bounds. With `aggregation = "quantile"`, these bootstrap results are diagnostic; they do not determine the default operational bounds. The bootstrap upper bound affects the search bounds only when that aggregation option is selected.

Saved inference results include identified-order distributions, empirical marginal and joint coverage, feasible-cap hit frequencies, sampling-repetition summaries, unsuccessful identifications and bootstrap uncertainty estimates.

### 4. Model Structure and Parameter Estimation

The forecasting framework consists of a regression component and a stochastic residual time series component:

```text
z[s,t] = log(1 + sales[s,t])
z[s,t] = alpha[s] + beta[g(s)]' X[s,t] + N[s,t]
N[s,t] ~ SARIMA(p,d,q)(P,D,Q)[7]
```

Here, `alpha[s]` is the series-specific intercept, `beta[g(s)]` contains slopes for the selected pooling group, `X[s,t]` is the covariate vector, and `N[s,t]` is the residual process.

#### 4.1. Regression Estimation

Regression slopes are estimated by ordinary least squares after within-series demeaning. The series-specific intercept is recovered from the historical mean log sales and mean covariates:

```text
alpha_hat[s] = mean(z[s]) - beta_hat[g(s)]' mean(X[s])
```

Three pooling structures are implemented:

| Approach | Estimation structure |
|---|---|
| `series` | Separate regression slopes for each store–family series |
| `family` | Shared slopes across stores within each product family |
| `global` | Shared slopes across all stores and product families |

All structures retain series-specific intercepts. When multiple approaches are enabled, adaptive family-level selection is also considered. The completed experiment uses `global` only.

#### 4.2. SARIMA Estimation

Individual SARIMA models are fitted to the regression residuals using the inferred upper search bounds. The operational fitting procedure uses:

- Weekly seasonal frequency (7).
- Stepwise identification with a 60-model search budget.
- Approximate information-criterion search (`search_approximation = TRUE`); `auto.arima()` refits the selected model according to its fitting procedure.
- AICc minimization, explicit starting orders and sample-length-dependent feasible bounds.
- Automatic ordinary and seasonal differencing bounded by one; drift disabled.
- Convergence, AR stationarity and MA invertibility checks.

Regression and SARIMA parameters are estimated sequentially, rather than by joint maximum likelihood. The global regression pools slopes, but the stochastic residual models remain series-specific.

#### 4.3. Inactive Series and Fallback Forecasts

Series with no available or positive historical sales receive zero forecasts. A series is also treated as inactive when it has at least 365 historical observations, at least 90% zero sales, 91 final historical zeros and no upcoming promotions over the forecast horizon.

Series with fewer than 60 historical observations or unsuccessful SARIMA estimation use a weekday-naive forecast: the most recent available observed sales for each target weekday, with the last observed sales as a fallback when that weekday is unavailable.

#### 4.4. Forecast Construction

The regression prediction and SARIMA residual forecast are combined on the transformed scale:

```text
z_hat[s,T+h] = alpha_hat[s] + beta_hat[g(s)]' X[s,T+h] + N_hat[s,T+h]
predicted_sales = max(0, exp(z_hat[s,T+h]) - 1)
```

The inverse transformation targets accuracy on the logarithmic scale rather than a bias-corrected estimate of the conditional mean on the original sales scale. Forecasts are constrained to be nonnegative.

### 5. Optional SARIMA–VAR Extension

The optional vector autoregression (VAR) extension models cross-series temporal dependence remaining in SARIMA innovations. It is disabled in the completed experiment and is not part of the final submitted model.

```r
try.var <- TRUE
```

#### 5.1. Multivariate Innovation Construction

The extension extracts innovations from successfully fitted SARIMA models, removes initialization observations and aligns the innovations over common consecutive historical dates. Series can be grouped by product family or store. Default settings use product-family groups, a maximum of 24 eligible series per group and at least 180 historical innovations.

#### 5.2. Screening and Estimation

Nested-regression F tests screen pairwise cross-series lagged predictive relationships, with multiple-testing adjustment. Candidate VAR lag orders are derived from the A0 bounds and constrained by sample size and the maximum VAR lag.

Ridge regularization is used for multivariate estimation, with default penalty candidates:

```r
var_penalties <- c(0.01, 0.1, 1)
```

The 80/20 chronological split of historical innovations is used to compare candidate lag orders and penalties against a zero-innovation baseline. The preceding lag screen uses the historical innovations available at the outer forecast origin; thus the inner split is not fully independent of lag screening. VAR stability is checked using the spectral radius of the companion matrix, which must be below one.

#### 5.3. Forecast Correction

Future innovations are forecast recursively by the fitted VAR and propagated through the SARIMA impulse-response functions, including the ordinary and seasonal differencing operators. Corrections are applied to baseline log-sales forecasts. If a stable model with improved inner predictive performance is not identified, the original SARIMA forecasts are retained.

### 6. Chronological Validation

#### 6.1. Expanding-Window Cross-Validation (Completed Experiment)

```r
validation <- "cv"
nfold <- 2L
```

The beginning of the training period remains fixed while the forecast origin advances. At each origin, regression coefficients and individual SARIMA orders and parameters are re-estimated using the historical observations available at that origin. Predictions for the following 16 days are scored using RMSLE.

| Fold | Training start | Forecast origin (training end) | Calendar days | Forecast period |
|---|---|---|---:|---|
| 1 | July 16, 2015 | July 14, 2017 | 730 | July 15–30, 2017 |
| 2 | July 16, 2015 | July 30, 2017 | 746 | July 31–August 15, 2017 |

The second fold may use actual sales from the first forecast period because these observations are historical at the second forecast origin. No actual sales after the current origin enter model fitting at that origin.

The number of folds is configurable. The completed experiment uses both folds for configuration selection and does not reserve a separate internal test set.

#### 6.2. Optional Rolling-Window Validation

```r
validation <- "rolling"
nrolling <- 8L
rolling_window <- 730L
```

Both ends of the training period advance under rolling validation. The first successfully identified SARIMA specification for each series is retained, and coefficients are subsequently re-estimated by maximum likelihood in each new window. Failed fixed-order fits use the weekday fallback. Rolling validation was not used for the final submission.

### 7. Sample-Based Model Selection

A0 supplies the SARIMA search bounds. A1–A3 compare candidate configurations on the same chronological validation observations before final full-history estimation. The initial training sample uses 730 calendar days and retains the full store–family panel.

#### 7.1. A1: Fourier, Oil and Payday Selection

A1 evaluates 12 combinations per regression approach:

- Annual Fourier harmonic count: 1, 2 or 3.
- Oil price: included or excluded.
- Payday indicators: included or excluded.

All five default covariate blocks are initially included. The lowest pooled validation RMSLE determines the winning A1 specification, with simpler covariate specifications preferred in numerical ties.

**Result:** K = 3, oil excluded, payday indicators included. All five covariate blocks remain included at this stage.

#### 7.2. A2: Backward Covariate Elimination

A2 tests removal of detailed holidays, Christmas and New Year effects, Mother's Day, earthquake effects and the promotion-recording regime indicator.

A removal is accepted only when pooled RMSLE improves by more than 0.5% and both validation folds improve. With more than two folds, the default required improving proportion is 75%. Elimination continues until no further removal qualifies. Removing the detailed holiday block retains the coarse holiday and workday indicators.

The completed experiment produced the following relative pooled RMSLE improvements from individual block removals (positive values indicate improvement):

| Candidate removal | Relative improvement | Decision |
|---|---:|---|
| Holidays | -0.090% | Retain |
| Christmas and New Year | -0.840% | Retain |
| Mother's Day | -0.012% | Retain |
| Earthquake | -0.042% | Retain |
| Promotion gap | 0.000% | Retain |

No removal satisfied the selection rules. Retention is a forecasting-selection decision, not evidence that every covariate is individually statistically significant.

#### 7.3. A3: Training-History Selection

A3 compares the initial 730-day history with a shorter 365-day history, using the same validation observations. The shorter window is accepted only when the pooled RMSLE improves by more than 2% and the fold-consistency requirement is met.

| Initial training history | Pooled RMSLE | Decision |
|---|---:|---|
| 730 calendar days | 0.445429 | Retained |
| 365 calendar days | 0.448369 | Rejected |

The longer sample was retained. Under the default full-history deployment setting, the final model is estimated using history from 2013 regardless of this sample-window comparison. A3 therefore provides a historical sensitivity analysis and does not directly alter final fitting dates in the completed global, expanding-window configuration.

#### 7.4. Model-Selection Criterion

For N forecast observations, the pooled RMSLE is:

```text
RMSLE = sqrt((1/N) * sum_i [log(1 + predicted_sales_i) - log(1 + actual_sales_i)]^2)
```

Pooled RMSLE is calculated from all observation-level squared log errors, not as the arithmetic mean of fold RMSLE values. It is the primary forecasting-configuration selection criterion.

Additional reported summaries include individual fold RMSLE, mean and standard deviation of fold RMSLE, worst-fold RMSLE, product-family RMSLE, forecast-horizon RMSLE, fitting failures, fallback statuses and execution times.

If multiple pooling structures are enabled, the adaptive model may also be compared. If VAR is enabled, its forecasts and the corresponding baseline SARIMA forecasts are scored on identical observations. Neither alternative is enabled in the completed experiment.

### 8. Final Full-Dataset Estimation

```r
final_use_full_history <- TRUE
```

The selected specification is refitted using all eligible historical observations from January 1, 2013 through August 15, 2017. Global regression coefficients and individual SARIMA orders and parameters are estimated again under the selected configuration and A0 bounds. The final forecasts cover August 16–31, 2017.

The submission [`model_demo/finaldat.csv`](model_demo/finaldat.csv) contains exactly 28,512 rows with columns `id` and `sales` in the original test-data ordering. All predictions are finite and nonnegative. Its recorded Kaggle RMSLE is **0.40954**.

Setting `final_use_full_history = FALSE` retains the selected historical-window policy instead of the default full-history refit. The completed experiment uses the default full history.

### 9. Configurable Parameters

#### Modeling and Validation

| Parameter | Default |
|---|---|
| `approaches` | `"global"` |
| `try.var` | `FALSE` |
| `validation` | `"cv"` |
| `nfold` | 2 |
| `nrolling` | 8 |
| `h` | 16 |
| `seasonal_period` | 7 |
| `sample_train_days` | 730 |
| `rolling_window` | 730 |
| `short_history` | 365 |
| `min_history` | 60 |
| `inactive_history` | 365 |
| `inactive_tail` | 91 |
| `inactive_fraction` | 0.9 |
| `final_use_full_history` | `TRUE` |

#### Statistical Inference

| Parameter | Default |
|---|---|
| `seed` | 123 |
| `pilot_stores_per_family` | 5 |
| `pilot_repetitions` | 3 |
| `pilot_min_history` | 180 |
| `alpha` | 0.05 |
| `p_adjust_method` | `"holm"` |
| `acf_max_lag` | 84 |
| `lag_quantile` | 0.90 |
| `bootstrap_B` | 1000 |
| `confidence_level` | 0.95 |
| `aggregation` | `"quantile"` |
| `common_bounds` | `TRUE` |
| `pilot_caps` | `c(p=14, q=14, P=6, Q=6)` |
| `max_d` | 1 |
| `max_D` | 1 |
| `ic` | `"aicc"` |
| `search_models` | 60 |
| `search_approximation` | `TRUE` |
| `allowdrift` | `FALSE` |

#### VAR and Model Selection

| Parameter | Default |
|---|---|
| `var_group` | `"family"` |
| `var_penalties` | `c(0.01, 0.1, 1)` |
| `var_min_history` | 180 |
| `var_max_lag` | 14 |
| `var_max_series` | 24 |
| `drop_rule` | 0.005 |
| `start_rule` | 0.02 |
| `improving_fraction` | 0.75 |
| `tie_tolerance` | 1e-8 |
| `workers` | 4 (configurable via `STORE_SALES_WORKERS`) |

The framework also provides a reusable `fit_model()` function for evaluating individual configurations. To enable all three pooling structures, set:

```r
approaches <- c("global", "family", "series")
```

To enable rolling validation and the VAR extension, set:

```r
validation <- "rolling"
nrolling <- 8L
try.var <- TRUE
```

These optional settings do not reproduce the completed experiment. The original default settings should be retained when reproducing the final submitted model.

### 10. Parallel Computing and Caching

The implementation uses PSOCK clusters and load-balanced task distribution to parallelize pilot SARIMA identification and individual residual-model estimation. The completed experiment used four workers.

Intermediate cache files contain sample definitions, pilot diagnostics, identified orders, bootstrap results, validation predictions, series-specific orders, optional VAR results and final forecasts. Cache keys incorporate the implementation version, source fingerprint, dataset fingerprints, R version, `forecast` package version and stage-specific inputs/settings. Other package versions are not fully captured by these keys.

The workflow records stage elapsed times and, where available, the original elapsed times of cached computations and summed worker times. Cache-access time, summed worker time and total elapsed wall time measure different quantities and should not be interpreted interchangeably.

### 11. Model Demo Files

| File | Description |
|---|---|
| [`selection.Rmd`](model_demo/selection.Rmd) | Updated statistical analysis and forecasting implementation |
| [`finaldat.csv`](model_demo/finaldat.csv) | Final submission with recorded Kaggle RMSLE of 0.40954 |
| [`selection_v2_results_36e815452fb2.rds`](model_demo/selection_v2_results_36e815452fb2.rds) | Saved model configurations, forecasts, diagnostics, validation results and execution times |
| [`selection_cache_selection-v2.0.0/`](model_demo/selection_cache_selection-v2.0.0/) | Intermediate cached statistical inference and estimation results |

The dataset archive is located in the root of the Kaggle branch and is not duplicated in `model_demo`.

The archived final submission has Git blob ID:

```text
a8faaffb51283bf2e41dd8633ec40d3910192996
```

The saved RDS submission and archived CSV have matching predictions. The Git blob ID identifies the archived file; the recorded Kaggle score is reported separately and is not independently derivable from the submission without the competition's held-out outcomes.

### 12. Reproducing the Analysis

#### 12.1. Setup and Execution

Install the required R packages:

```r
install.packages(c("forecast", "tseries", "digest", "knitr", "rmarkdown"))
```

From the root of the Kaggle branch, extract the competition datasets into `model_demo`:

```bash
cd model_demo
unzip ../store-sales-time-series-forecasting.zip -d store-sales-time-series-forecasting
```

Ensure the seven required CSV files are directly inside the extracted directory: `train.csv`, `test.csv`, `stores.csv`, `oil.csv`, `holidays_events.csv`, `transactions.csv` and `sample_submission.csv`. Alternatively, set `STORE_SALES_DATA` to their directory.

The saved submission is protected against accidental overwrite. Before executing a new experiment, use a separate working copy or archive the existing `finaldat.csv` while preserving the original artifact.

```bash
STORE_SALES_WORKERS=4 Rscript -e 'rmarkdown::render("selection.Rmd")'
```

A complete run can be computationally expensive. The completed experiment reused compatible cached estimations after correcting a forecast-date assertion (normalizing the date vectors to the same integer representation). This correction did not change the fitting procedure. A new run using the current source fingerprint may recompute cached estimations; the saved RDS records the compatibility adjustment.

The exact R and package versions from the original run are not fully recorded in the saved result. A fresh execution in another environment is therefore not guaranteed to reproduce identical numerical predictions. For subsequent runs, record `sessionInfo()` and preserve the source and input fingerprints alongside the results.

#### 12.2. Inspecting the Saved Results Without Refitting

Run the following R commands from `model_demo`. No forecasting models need to be refitted to inspect the completed experiment.

```r
result <- readRDS("selection_v2_results_36e815452fb2.rds")
sel <- result$selection
model <- sel$fits[[sel$winner]]

# Selected model and configuration
sel$winner
model$spec
model$limits
model$windows

# Sampling-based statistical inference
sel$common_limits
sel$inference$global$summaries
sel$inference$global$uncertainty
sel$inference$global$coverage
sel$inference$global$sampled_orders
length(sel$inference$global$failures)

# A1–A3 results
vapply(sel$a1$global, function(m) m$scores$pooled, numeric(1))
lapply(sel$a2$global, function(step) step$decision)
sel$a3$global$adopted

# Historical model-selection results
model$scores
p <- model$predictions
sqrt(mean((log1p(p$pred) - log1p(p$actual))^2))

# Final estimation and submission
lapply(result$final_runs, function(f) table(f$status))
result$final_elapsed
result$cache_compatibility

# Check archived submission against saved predictions
submission <- read.csv("finaldat.csv")
stopifnot(
    identical(names(submission), c("id", "sales")),
    nrow(submission) == 28512L,
    !anyDuplicated(submission$id),
    all(is.finite(submission$sales)),
    all(submission$sales >= 0),
    identical(submission$id, result$submission$id),
    isTRUE(all.equal(submission$sales, result$submission$sales))
)
```

To reproduce the archived predictions, the selected feature specification, SARIMA search bounds, estimation rules, training dates and computational environment must be preserved. The saved results document the selection procedure; inspecting them does not require repeating A0–A3.

### 13. Statistical Limitations

**Model selection and internal evaluation.** The same two expanding-window folds are used for A1–A3 and for reporting the selected model's internal RMSLE. There is no separate internal test set. Repeated tuning on these observations may make the pooled model-selection RMSLE optimistic; it should not be interpreted as an unbiased estimate of generalization performance. The limited number of forecast dates and temporal dependence also limit the strength of statistical comparisons.

**Competition evaluation.** The reported Kaggle RMSLE is based on the competition's held-out outcomes, which are not available for observation-level error analysis here. Comparing multiple Kaggle submissions and retaining a model partly on the basis of leaderboard performance may introduce leaderboard-based selection bias. The observed improvement over the original global model is descriptive and does not establish statistically significant superiority or absence of overfitting.

**SARIMA order inference.** The inferred bounds depend on the pilot sample, reference regression, screening rules, feasible search caps and successfully identified models. Marginal empirical quantiles do not guarantee simultaneous coverage of the true orders for every store–family series. Failed pilot identifications are excluded from order aggregation. Stepwise and approximate searches need not find the global optimum over all possible SARIMA specifications.

**Bootstrap assumptions.** The store-cluster bootstrap treats stores as exchangeable clusters and resamples previously identified orders. It does not fully account for uncertainty from model identification or common shocks and dependencies across stores. Its nominal confidence levels should be interpreted cautiously. Under the default quantile aggregation, the bootstrap uncertainty estimates are diagnostic rather than the basis for the final search bounds.

**Post-selection diagnostics.** ADF, KPSS, OCSB, ACF and PACF are used as screening procedures on estimated regression residuals. Coefficient significance tests, likelihood-ratio diagnostics and Ljung–Box tests are applied after data-dependent SARIMA identification. Their nominal statistical interpretations do not fully account for selection or estimation uncertainty; they provide exploratory evidence rather than confirmatory inference. In particular, a conventional likelihood-ratio chi-squared approximation is not guaranteed to be reliable for every selected ARMA specification.

**Regression and residual modeling.** The pooled OLS and SARIMA models are estimated sequentially rather than by joint maximum likelihood. Global pooling constrains the slopes to be shared across heterogeneous series. Solving the global normal equations can amplify numerical conditioning problems, and residual interpolation may smooth historical dependence. These are modeling and numerical limitations, not established errors in the saved forecasts. The back-transformation is chosen for the logarithmic loss criterion and is not a bias-corrected conditional mean forecast on the sales scale.

**Future covariate availability.** The forecasts are conditional on the supplied promotion schedules and calendar covariates. Oil-enabled candidate models use supplied realized oil prices on forecast dates. Although the final model excludes oil, such information can affect the configuration search. In a real-time application, unknown future covariates would need to be forecast separately or replaced by information available at the forecast origin.

**Training-history consistency.** Model selection starts with a 730-day historical window, while the final model is refitted using all eligible observations from January 2013. The validation score therefore does not directly evaluate the exact full-history deployment policy. Under the default global expanding-window configuration, the A3 history comparison is informative about historical-window sensitivity but does not determine the final training start date.

**Optional configurations.** VAR screening identifies lagged predictive associations, not causal relationships. Its inner chronological ridge-validation split is not fully independent of the preceding lag screen. Other pooling structures, rolling validation and the optional VAR extension are implemented and have passed lightweight checks, but were not included in the completed full-panel experiment with the updated framework. Their forecasting performance would require separate evaluation.

**Reproducibility.** The saved configuration, historical predictions, final submission and cache records document the completed experiment. Exact numerical reproduction may depend on R, package versions, numerical libraries and cached-fit provenance. Static inspection and saved-result verification do not substitute for an independent fresh execution.
