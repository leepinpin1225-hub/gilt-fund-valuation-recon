# UK Gilt Fund: Valuation Check and Reconciliation

**Interactive page:** https://leepinpin1225-hub.github.io/#p1

I rebuilt the market value of every gilt in a GBP 4.2bn UK gilt ETF from its published holdings and reconciled it, line by line, to the value the fund publishes. Then I built a daily position reconciliation with a break log.

## Findings (holdings as of 3 Dec 2026)

| Check | Result |
|---|---|
| Gilt lines revalued within ±0.005 per £100 | **69 of 70** |
| The one break | 4⅝% 2032, issued Aug 2026: a **long first coupon**. Accruing from the issue date brings it inside tolerance |
| Gilts ex-dividend on the valuation date | 11 (all pay on 7 Dec, so their accrued interest is negative) |
| Coupons rounded to 2 decimals in the vendor file | **26 of 70**, which would create false breaks against official reference data |
| Holdings market value | £4,223.0m, of which accrued interest £31.5m |
| Value-weighted duration | 7.11 years |
| Simulated custodian file | 4 planted breaks, 4 detected (quantity, price, missing, unexpected) |

Fund level: holdings total £4,223.0m on 3 Dec; fund net assets were £4,247.2m on 4 Dec after a +0.53% NAV day. With NAVs rounded to the penny, the implied 3 Dec net assets are about £4,220m to £4,229m, so the holdings sit inside that band (assuming no creations or redemptions). A NAV drop on 19 Nov was the £0.2209 distribution, not a market move.

## Method

- Market value = par × (clean price + accrued interest) / 100
- Accrued interest: Actual/Actual, semi-annual; ex-dividend 7 business days before each coupon (UK DMO conventions)
- Settlement date tested at 3 Dec and 4 Dec; 3 Dec fits the published values far better
- Tolerance 0.005 per £100, because prices in the file have two decimals

## Repository

```
src/prepare_holdings.py        turns your downloaded iShares CSV into data/iglt_holdings.txt
src/gilt_nav.py                accrued interest, line-level check, fund-level summary
results/                       summary and line-level results for 3 Dec 2026
sql/lab_01_valuation_check.sql SSMS lab: valuation, ex-dividend, duration buckets, model vs file
sql/lab_02_reconciliation.sql  SSMS lab: full outer join, break classification, break log, MI
```

## Run it

1. Download the IGLT holdings CSV from ishares.com and save it as `data/raw/IGLT_holdings.csv`. The raw file is for personal use, so it is not included here.
2. `python src/prepare_holdings.py` then `python src/gilt_nav.py`
3. In SSMS, run `sql/lab_01_valuation_check.sql` (edit the BULK INSERT path), then `sql/lab_02_reconciliation.sql`.

## Limitations

A single-day snapshot. The custodian file is simulated. Business days use a short UK holiday list around the valuation date.

## Sources

iShares Core UK Gilts UCITS ETF (IGLT) holdings, key facts, NAV history and distributions (ishares.com). UK Debt Management Office: gilt conventions and formulae.

Built with Python and T-SQL, with Claude as a coding assistant. Every figure was checked against its source file.

Pin-Hsuan (Jane) Lee, University of Warwick
