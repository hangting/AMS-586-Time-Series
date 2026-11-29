Kaggle Competition Link: https://www.kaggle.com/competitions/store-sales-time-series-forecasting/data

`storesales.rmd` implies time series analysis processes, including importing datasets, EDA, fitting models, and prediction generation.

`submission.csv` will store the predictions. For evaluation purpose, submit the file to the competition.

`holdout.Rmd`: compares three model structures on a train/test split.
Model: regression on log(1 + sales), then auto.arima on each series' residuals.
Structures: regression coefficients estimated per series(store x product family), per product family, or globally.

`selection.Rmd` is an improved version of holdout.rmd which adds another testing/training window, tests starting from 2013 vs 2015, and does variable selection on the covariates.

`model_demo` saves an updated version of `selection.Rmd`, model caches, final model, and output csv. It allows user to do statistical inference on the dataset and choose desired models to fit. See details in the following sections.

Because of the time taken to perform all the permutations of model selection on both storesales_holdout.rmd and selection.rmd, the model results are stored in the _cache folders. If you change the model code, delete the affected cache files, or the old results will be reused.

Current Scores: 
- 0.46833. (from storesales.rmd)
- 0.44214 (from storesales.rmd on data starting from 2015)
- 0.41059 (global model from selection.rmd)
- 0.42693 ("per-family" model from selection.rmd, takes the best scoring structure (global vs family vs series) on the internal testing data for each family as the submission)
- 0.42357 (family model from selection.rmd)
- 0.44094 (series model from selection.rmd)
- 0.40954 ("best" model from selection.rmd under "model_demo")

---

## Model Demo: Statistical Time Series Analysis and Forecasting

The latest implementation, [`model_demo/selection.Rmd`](model_demo/selection.Rmd), provides a configurable time series forecasting framework integrating exploratory data analysis, statistical inference, pooled regression, seasonal ARIMA, optional vector autoregression, chronological validation, and automated model selection.

### 1. Experimental Results

#### Model Configuration

| Parameter | Setting |
|---|---|
| Regression approach | Global |
| Time series model | SARIMA |
| VAR extension | Disabled |
| Validation method | Expanding-window cross-validation |
| Number of validation folds | 2 |
| Initial training sample | 730 calendar days |
| Forecast horizon | 16 days |
| Seasonal period | 7 days |
| Number of stores | 54 |
| Number of product families | 33 |
| Number of individual time series | 1,782 |
| Number of unique pilot series | 453 |
| Statistical significance level | 0.05 |
| Order aggregation quantile | 0.90 |
| Bootstrap replications | 1,000 |

#### Statistical Inference Results

The sampling-based statistical analysis identified the following SARIMA search bounds:

| Parameter | Inferred maximum order |
|---|---:|
| Ordinary autoregressive order (p) | 3 |
| Ordinary moving-average order (q) | 2 |
| Seasonal autoregressive order (P) | 5 |
| Seasonal moving-average order (Q) | 1 |

With a weekly seasonal period, the inferred maximum seasonal AR order permits autoregressive dependence at seasonal lags 7, 14, 21, 28 and 35.

These are maximum search bounds. Individual SARIMA orders are subsequently identified separately for each time series.

#### Forecasting Results

| Evaluation | RMSLE |
|---|---:|
| Validation fold 1: July 15–30, 2017 | 0.40720 |
| Validation fold 2: July 31–August 15, 2017 | 0.48063 |
| Pooled validation RMSLE | 0.44543 |
| **Kaggle submission (`finaldat.csv`)** | **0.40954** |

The selected model was refitted using all eligible historical observations through August 15, 2017, and generated 28,512 sales predictions for August 16–31, 2017.

Four final SARIMA estimation failures were handled using weekday-naive forecasts.

### 2. Data Preparation and Exploratory Data Analysis

#### 2.1. Data Structure

The dataset contains daily sales observations across 54 stores and 33 product families, forming 1,782 individual time series.

Each series is identified by its store and product family.

The response variable is transformed as:

```text
z[s,t] = log(1 + sales[s,t])
```

The logarithmic transformation reduces the influence of large sales observations and aligns the modeling scale with the RMSLE evaluation metric.

Observations preceding the first positive sale within the permitted training history are excluded from estimation. Missing calendar observations in regression residuals are interpolated using `forecast::na.interp()` with weekly seasonal frequency.

#### 2.2. Explanatory Variables

The regression component incorporates the following explanatory variables:

| Variable | Description |
|---|---|
| Trend | Linear temporal trend |
| Weekday | Six weekday dummy variables |
| Promotions | Log-transformed promotion counts |
| Fourier terms | Annual seasonal sine and cosine functions |
| Oil price | Trailing mean of the last 30 available oil-price observations |
| Payday | Indicators for the 15th and last day of each month |
| Holidays | National, regional and local holiday effects |
| Bridge days | Holiday-related bridge days |
| Workdays | Compensating workdays |
| Christmas | Christmas and New Year shopping effects |
| Mother's Day | Special shopping-event effects |
| Earthquake | National and regional effects of the 2016 earthquake |
| Promotion gap | Indicator for the historical period when promotions were not recorded |

Store metadata are used to construct geographical calendar effects. Transaction data are imported but are not included as explanatory variables.

### 3. A0: Sampling-Based Statistical Inference

A0 conducts statistical time series analysis to determine reasonable SARIMA search bounds before the main model-selection procedure.

The analysis is performed on regression residuals after accounting for deterministic trends, seasonality, promotions, holidays and other explanatory variables.

#### 3.1. Stratified Sampling

The pilot sample is constructed through stratified sampling by product family.

The default procedure:

- Samples up to five eligible stores from each product family.
- Repeats sampling three times.
- Requires at least 180 historical observations after the first positive sale.
- Removes duplicate series across sampling repetitions.
- Uses a fixed random seed for reproducibility.

The completed experiment examined 453 unique time series.

A reference regression containing the largest configured Fourier count, oil prices, paydays and all default explanatory-variable blocks is fitted on the permitted historical panel.

Only observations available through the earliest validation origin are used for statistical inference.

#### 3.2. Stationarity and Differencing Analysis

The implementation uses three statistical procedures to investigate ordinary and seasonal stationarity.

| Statistical test | Null hypothesis or purpose |
|---|---|
| Augmented Dickey–Fuller (ADF) | The series contains a unit root |
| KPSS | The series is level-stationary |
| OCSB | Tests the need for seasonal differencing |

Seasonal differencing is investigated first using the OCSB test and its tabulated critical value.

Ordinary differencing is subsequently examined through the combined ADF and KPSS tests.

The ordinary differencing order increases when the KPSS test rejects stationarity and the ADF test fails to reject the unit-root hypothesis. Otherwise, the lower differencing order is retained.

The default significance level is 0.05. Both ordinary and seasonal differencing orders are bounded by one unless configured otherwise.

#### 3.3. ACF and PACF Analysis

The autocorrelation function (ACF) and partial autocorrelation function (PACF) are calculated for the appropriately differenced regression residuals.

The default maximum examined lag is 84.

The ACF is used to screen possible moving-average orders, while the PACF is used to screen possible autoregressive orders.

Correlations at multiples of the seasonal period provide information about seasonal autoregressive and moving-average orders.

Statistical significance screening incorporates:

- Bartlett standard errors for the ACF.
- Asymptotic standard errors for the PACF.
- Two-sided significance tests.
- Holm adjustment for multiple hypothesis testing.

The resulting significant lags are used to construct candidate-specific pilot SARIMA search spaces.

#### 3.4. Pilot Model Identification

Pilot SARIMA models are identified using `forecast::auto.arima()`.

The preliminary configurable search caps are:

| Parameter | Default cap |
|---|---:|
| Ordinary AR order | 14 |
| Ordinary MA order | 14 |
| Seasonal AR order | 6 |
| Seasonal MA order | 6 |

These caps are further restricted according to sample length and ACF/PACF screening results.

The pilot uses exact-likelihood model search, with AICc as the default model-selection criterion. AIC and BIC are also supported.

Additional statistical diagnostics include:

| Diagnostic | Purpose |
|---|---|
| Coefficient significance tests | Evaluate estimated parameter significance using asymptotic standard errors |
| Likelihood-ratio diagnostics | Compare fitted models with corresponding differencing-only models |
| Ljung–Box test | Examine remaining residual autocorrelation |
| AR polynomial roots | Check stationarity of the autoregressive component |
| MA polynomial roots | Check invertibility of the moving-average component |
| Convergence checks | Identify unsuccessful numerical estimation |

Coefficient significance, likelihood-ratio and Ljung–Box results are recorded as diagnostic evidence rather than mandatory model-rejection criteria.

#### 3.5. Aggregation and Bootstrap Analysis

The individually identified SARIMA orders are aggregated to determine the search bounds used in subsequent modeling.

Available aggregation methods include:

- Mean.
- Median.
- Quantile.
- Maximum.
- Bootstrap upper confidence bound.

By default, the ceiling of the marginal 90th percentile of each successfully identified order is used.

A store-cluster bootstrap with 1,000 replications and a nominal 95% confidence level is also performed to estimate uncertainty in the order quantiles.

Store-cluster resampling preserves the sampled product families associated with each resampled store.

The statistical inference results include:

- Distribution summaries of identified orders.
- Bootstrap confidence bounds.
- Marginal and joint empirical coverage.
- Search-cap hit frequencies.
- Sampling-repetition summaries.
- Unsuccessful pilot estimations.

The inferred search bounds are empirical modeling restrictions rather than guarantees of the true maximum orders.

### 4. Model Structure and Parameter Estimation

The forecasting framework consists of a regression component and a stochastic time series component.

```text
z[s,t] = log(1 + sales[s,t])

z[s,t] = alpha[s] + beta[g(s)]' X[s,t] + N[s,t]

N[s,t] ~ SARIMA(p,d,q)(P,D,Q)[7]
```

Here:

- `alpha[s]` represents the individual time series intercept.
- `beta[g(s)]` represents the regression slopes associated with the selected pooling structure.
- `X[s,t]` contains the explanatory variables.
- `N[s,t]` represents the stochastic time series component.

#### 4.1. Regression Estimation

Regression coefficients are estimated through ordinary least squares after within-series demeaning.

Three regression pooling structures are available:

| Approach | Estimation structure |
|---|---|
| `series` | Separate regression coefficients for each store–family series |
| `family` | Shared regression coefficients across stores within the same product family |
| `global` | Shared regression coefficients across all stores and product families |

All three approaches retain series-specific intercepts.

When multiple approaches are enabled, the implementation can also evaluate an adaptive model that selects the best-performing structure separately for each product family.

#### 4.2. SARIMA Estimation

An individual SARIMA model is fitted to each series' regression residuals using the search bounds obtained from A0.

The default estimation procedure uses:

- Weekly seasonal frequency.
- Stepwise SARIMA order identification.
- AICc minimization.
- A search budget of 60 models.
- Approximate model search for computational efficiency.
- Convergence, stationarity and invertibility checks.

Regression and SARIMA parameters are estimated sequentially rather than through joint maximum likelihood.

Inactive time series receive zero forecasts. Series with insufficient historical observations or unsuccessful model estimation receive weekday-naive forecasts.

The regression and SARIMA forecasts are combined on the logarithmic scale and transformed back to the original sales scale:

```text
predicted_sales = max(0, exp(predicted_log_sales) - 1)
```

### 5. Optional SARIMA–VAR Extension

The optional vector autoregressive extension can be enabled through:

```r
try.var <- TRUE
```

The VAR component captures cross-series temporal dependence remaining after individual SARIMA estimation.

Rather than replacing SARIMA models, the VAR model is fitted to their one-step innovations.

#### 5.1. Multivariate Innovation Construction

The procedure extracts innovations from successfully estimated SARIMA models, removes initialization observations and aligns the innovations over common consecutive historical dates.

Time series can be grouped by:

- Product family.
- Store.

The default grouping is by product family, with a maximum of 24 eligible series per group and at least 180 historical innovations.

#### 5.2. Statistical Screening and VAR Estimation

Cross-series lagged predictive relationships are examined using nested-regression F tests.

The tests assess whether historical innovations from another series provide additional predictive information beyond the target series' own history.

Multiple-testing correction is applied.

Candidate VAR lag orders are derived from the A0 results, subject to sample-size restrictions and the configured maximum VAR lag.

Ridge regularization is used to address high-dimensional parameter estimation.

The default penalty candidates are:

```r
var_penalties <- c(0.01, 0.1, 1)
```

Lag orders and regularization penalties are selected using an 80/20 chronological split of historical innovations.

The model must improve one-step innovation prediction relative to a zero-innovation baseline.

VAR stability is examined through the eigenvalues of the companion matrix, requiring its spectral radius to be below one.

#### 5.3. Forecast Correction

Future innovations are forecast recursively using the fitted VAR model.

The innovation forecasts are propagated through the fitted SARIMA impulse-response functions, including the ordinary and seasonal differencing operators.

The resulting corrections are applied to the baseline log-sales forecasts.

When statistically meaningful or stable predictive relationships cannot be identified, the original SARIMA forecasts are retained.

The optional VAR extension was disabled in the completed experiment.

### 6. Chronological Validation

Two validation methods are supported.

#### 6.1. Expanding-Window Cross-Validation

```r
validation <- "cv"
nfold <- 2L
```

Under expanding-window validation, the beginning of the training period remains fixed while its ending date moves forward.

At each validation origin:

1. Regression coefficients are re-estimated.
2. Individual SARIMA orders are identified within the A0 search bounds.
3. SARIMA parameters are estimated.
4. Predictions are generated for the subsequent 16 days.
5. Forecasting accuracy is evaluated using RMSLE.

The completed experiment uses:

| Fold | Forecast origin | Validation period |
|---|---|---|
| 1 | July 14, 2017 | July 15–30, 2017 |
| 2 | July 30, 2017 | July 31–August 15, 2017 |

The number of folds is configurable.

#### 6.2. Rolling-Window Validation

```r
validation <- "rolling"
nrolling <- 8L
rolling_window <- 730L
```

Under rolling-window validation, both the beginning and ending dates of the training period move forward.

The SARIMA specification is identified at the first successful fitting opportunity for each series.

The identified orders are subsequently held fixed, while coefficients are re-estimated through maximum likelihood using the observations in each new rolling window.

This separates time series model identification from parameter estimation and avoids repeatedly searching for SARIMA orders at every rolling origin.

### 7. Sample-Based Model Selection

Candidate models are evaluated using a consecutive historical sample before final estimation on the complete dataset.

The default initial training sample contains 730 calendar days and retains all 1,782 store–family series.

All candidate models are evaluated on identical validation observations.

#### 7.1. A1: Fourier, Oil and Payday Selection

A1 evaluates combinations of:

- Annual Fourier harmonic count: 1, 2 or 3.
- Inclusion or exclusion of oil prices.
- Inclusion or exclusion of payday indicators.

This produces 12 candidate specifications per regression approach.

The specification with the lowest pooled validation RMSLE is selected.

#### 7.2. A2: Backward Covariate Elimination

A2 performs backward elimination of the following explanatory-variable blocks:

- Detailed holiday effects.
- Christmas and New Year effects.
- Mother's Day effects.
- Earthquake effects.
- Promotion-recording regime effects.

A variable block is removed only when pooled RMSLE improves by more than 0.5% and the fold-consistency requirement is satisfied.

Both folds must improve when two folds are used. For more than two folds, at least 75% must improve under the default settings.

The procedure continues until no additional variable block satisfies the removal requirements.

Removing detailed holiday effects retains the coarse holiday and workday indicators.

#### 7.3. A3: Training-History Selection

A3 investigates the effect of historical training-window length on forecasting performance.

By default, it compares:

| Candidate | Initial training history |
|---|---:|
| Longer history | 730 days |
| Shorter history | 365 days |

The shorter training history is adopted only when pooled RMSLE improves by more than 2% and the fold-consistency requirement is satisfied.

#### 7.4. Final Model Comparison

The primary model-selection criterion is pooled RMSLE across all validation observations.

Additional evaluation metrics include:

- Individual fold RMSLE.
- Mean and standard deviation of fold RMSLE.
- Worst-fold RMSLE.
- Product-family RMSLE.
- Forecast-horizon RMSLE.
- Estimation failure counts.
- Fallback frequencies.
- Execution times.

The model with the lowest pooled RMSLE is selected, with simpler specifications preferred in the event of a numerical tie.

When multiple regression approaches are enabled, the adaptive family-level model is also considered.

When VAR is enabled, the baseline SARIMA and SARIMA–VAR forecasts are evaluated using identical validation observations.

### 8. Final Full-Dataset Estimation

After model selection, the winning specification is refitted using all eligible historical observations through August 15, 2017, under the default setting:

```r
final_use_full_history <- TRUE
```

The fitted model generates predictions for August 16–31, 2017.

The final submission, `finaldat.csv`, contains exactly 28,512 observations with columns `id` and `sales`, following the original test dataset ordering.

All predictions are finite and nonnegative.

Setting `final_use_full_history = FALSE` allows the selected historical-window policy to be retained during final estimation.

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
| `workers` | 4 |

The framework also provides a reusable `fit_model()` function for evaluating individual model configurations.

For example, all three regression structures can be evaluated using:

```r
approaches <- c("global", "family", "series")
```

Rolling validation with optional VAR can be configured using:

```r
validation <- "rolling"
nrolling <- 8L
try.var <- TRUE
```

### 10. Parallel Computing and Caching

The implementation supports parallel estimation using PSOCK clusters and load-balanced task distribution.

Computationally expensive pilot SARIMA identification and individual series estimation are distributed across configurable parallel workers.

Intermediate results are stored in versioned cache directories, including:

- Sample definitions.
- Pilot statistical diagnostics.
- Identified SARIMA orders.
- Bootstrap results.
- Validation predictions.
- Series-specific model orders.
- VAR results.
- Final forecasts.

Cache keys incorporate implementation versions, source-code fingerprints, dataset fingerprints, model configurations, R versions and forecast package versions.

The workflow records execution times for statistical inference, regression estimation, SARIMA identification, coefficient estimation, forecasting, model selection and final fitting.

### 11. Model Demo Files

| File | Description |
|---|---|
| [`selection.Rmd`](model_demo/selection.Rmd) | Complete statistical analysis and forecasting implementation |
| [`finaldat.csv`](model_demo/finaldat.csv) | Kaggle submission achieving RMSLE 0.40954 |
| [`selection_v2_results_36e815452fb2.rds`](model_demo/selection_v2_results_36e815452fb2.rds) | Saved statistical diagnostics, selected model specifications, validation results and execution times |
| [`selection_cache_selection-v2.0.0/`](model_demo/selection_cache_selection-v2.0.0/) | Cached statistical inference and intermediate estimation results |

The dataset archive is available in the root directory of the Kaggle branch and is not duplicated in `model_demo`.

### 12. Reproducing the Analysis

Install the required R packages:

```r
install.packages(c(
    "forecast",
    "tseries",
    "digest",
    "knitr",
    "rmarkdown"
))
```

Extract the dataset:

```bash
cd model_demo

unzip ../store-sales-time-series-forecasting.zip \
    -d store-sales-time-series-forecasting
```

Ensure that the required CSV files are directly inside the extracted data directory. Alternatively, specify the dataset location through the `STORE_SALES_DATA` environment variable.

Run the analysis:

```bash
STORE_SALES_WORKERS=4 Rscript \
    -e 'rmarkdown::render("selection.Rmd")'
```

The existing `finaldat.csv` must be preserved or renamed before running another experiment because the implementation prevents accidental overwriting.

#### Accessing Saved Results

The saved results can be inspected without repeating the estimation procedure.

```r
result <- readRDS(
    "selection_v2_results_36e815452fb2.rds"
)

sel <- result$selection

# Selected model
sel$winner

# Inferred SARIMA search bounds
sel$common_limits

# Statistical inference
sel$inference$global$summaries
sel$inference$global$uncertainty
sel$inference$global$coverage
sel$inference$global$sampled_orders

# Selected specification
model <- sel$fits[[sel$winner]]
model$spec

# Validation results
model$scores
model$windows

# Covariate elimination
sel$a2$global

# Training-history selection
sel$a3$global$adopted

# Final fitting time
result$final_elapsed
```

The completed experiment reused compatible cached results after correcting a forecast-date assertion. Consequently, a new execution using the current source fingerprint may recompute cached estimations. The saved RDS object records the completed experiment.

### 13. Statistical Limitations

The inferred SARIMA search bounds depend on the pilot sample, reference regression and statistical identification procedure. They do not guarantee simultaneous coverage of the true orders for all individual time series.

Store-cluster bootstrap inference does not fully account for model-identification uncertainty or common shocks across stores.

Repeated model selection on the same validation observations may produce optimistic internal validation scores.

VAR screening identifies lagged predictive associations rather than causal relationships.

The final full-history estimation may use a different historical-window length from the validation model.

The completed experiment evaluates the global regression–SARIMA model using two-fold expanding-window validation. Other regression pooling structures, rolling-window validation and the optional VAR extension are implemented and have passed lightweight checks, but require separate full-panel experiments to evaluate their forecasting performance.
