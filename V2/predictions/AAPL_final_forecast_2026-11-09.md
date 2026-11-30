# AAPL closing-price forecast for 2026-11-09

**Historical reconstruction**. Executed 2026-11-30 14:30:16 EST. The supplied datasets end on 2026-11-06, when AAPL closed at $342.37.
The training outcomes span 2023-11-02 through 2026-11-06 (756 sessions). The Nasdaq holiday calendar determines the target session.

**Selected close: $342.37**, a change of $0.00 (0.00%).
The Zero-mean GARCH 95% interval is $329.71 to $355.51, with daily log-return volatility 1.96%.

## Selection evidence

ARMA-GARCH had the lowest 2023–2025 rolling RMSE ($3.223 versus $3.229 for the previous close), and normalized RMSE 0.01620 versus 0.01621. Neither the dollar nor the normalized loss comparisons found a Holm-adjusted gain over the previous close. The previous close is the parsimonious point forecast.
The zero-mean Student-t specification had lower initial-window BIC than the AR(1) version (-3693.49 versus -3688.47 on the same return likelihood and sample). Its conditional price median equals the previous close.
Its 2023–2025 proper interval score and coverage were 18.14 and 94.5%, versus 19.08 and 96.0% for the Gaussian previous-close interval. In 2026 the interval scores were 29.05 and 27.93, respectively. Interval skill varied across periods.
The latest zero-mean fit converged with persistence 0.743 and minimum fitted variance 0.0001947. Its standardized 10-lag Ljung–Box and ARCH-LM p-values were 0.409 and 0.260.
GARCH-X required a second optimizer under the same specification. Its initial MA root modulus was 0.999915 and the accepted root modulus was 1.054021.

The return-based specifications are supported by the pre-2023 ADF/KPSS and rank-zero Johansen sensitivity checks. Return VAR and VARX remain stable, but their residual ARCH and weak historical point-loss performance make them less persuasive for this forecast.

## Competing prior-close forecasts

| Model | Forecast ($) | Lower 95% ($) | Upper 95% ($) |
|---|---:|---:|---:|
| Previous close | 342.37 | 331.22 | 353.90 |
| ARIMA | 342.31 | 331.15 | 353.84 |
| ARIMAX | 339.82 | 328.93 | 351.08 |
| ARMA-GARCH | 342.26 | 329.27 | 355.76 |
| ARMA-GARCH-X | 341.56 | 328.35 | 355.29 |
| Zero-mean GARCH | 342.37 | 329.71 | 355.51 |
| Return VAR | 342.29 | 331.14 | 353.81 |
| Return VARX | 341.08 | 330.06 | 352.46 |
| VAR(1) | 341.09 | 330.03 | 352.51 |
| VARX(1) | 340.55 | 329.55 | 351.91 |
| Price regression | 341.49 | — | — |
| Ridge | 342.57 | — | — |
| XGBoost | 342.10 | — | — |

Student-t price forecasts use the conditional median and transformed quantiles. Gaussian price-mean sensitivities are separate CSV fields. The level VARs are historical reference specifications.
Fit validity: No prior-close fit was withheld.
The opening-gap regression was refitted. Its prediction requires the target session's observed opening price.

See [latest fit diagnostic tables](../diagnostics/final_refit) and the [Nasdaq calendar](https://www.nasdaq.com/market-activity/stock-market-holiday-schedule).
