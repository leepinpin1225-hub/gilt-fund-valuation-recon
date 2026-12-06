/* =====================================================================
   SSMS LAB: Gilt fund valuation check
   ---------------------------------------------------------------------
   THE PROJECT
   I rebuilt the market value of every gilt in the iShares Core UK Gilts ETF (IGLT, about GBP 4.2bn) from
   its published holdings: par x (clean price + accrued interest) / 100, with the Actual/Actual convention
   and the ex-dividend rule, and compared it with the published value. Result: 69 of 70 lines within half
   a penny per GBP 100; the one break is a new issue's long first coupon.
   WHY IT MATTERS FOR THE JOB
   A middle office estimates NAV every day and reconciles it to the fund administrator. This lab is that
   check at line level: accrued interest, ex-dividend dates, tolerances and explaining breaks.
   DATA
   iShares IGLT holdings as of 3 Dec 2026 (ishares.com). The raw file is for personal use and is not in this
   repository: download it yourself and run src/prepare_holdings.py, then use the BULK INSERT in PART A.
   HOW TO USE THIS LAB
   1. Open SSMS and connect to your SQL Server (e.g. localhost\SQLEXPRESS).
   2. Run PART A once (select it, press F5).
   3. Try each question in PART B yourself, then compare with PART C.
   4. Practise the three interview questions in PART D out loud.
   ===================================================================== */
IF DB_ID('PortfolioLab') IS NULL CREATE DATABASE PortfolioLab;
GO
USE PortfolioLab;
GO
/* =========================== PART A  Set up =========================== */
DROP TABLE IF EXISTS dbo.gilt_holdings;
CREATE TABLE dbo.gilt_holdings (
    line_id INT IDENTITY(1,1) PRIMARY KEY,
    asset_type CHAR(1) NOT NULL,            -- T = gilt, C = cash / money market
    market_value DECIMAL(18,2) NOT NULL,    -- GBP, includes accrued interest
    par_value DECIMAL(18,2) NOT NULL,       -- nominal
    clean_price DECIMAL(9,4) NOT NULL,      -- per 100 nominal (2 decimals in the file)
    duration_yrs DECIMAL(9,2) NULL,
    maturity_date DATE NULL,
    coupon_pct DECIMAL(9,4) NOT NULL,       -- rounded to 2 decimals in the file
    effective_date DATE NOT NULL
);
-- Load the file made by src/prepare_holdings.py (semicolon separated). Change the path to your folder.
CREATE TABLE #raw (asset_type CHAR(1), market_value DECIMAL(18,2), par_value DECIMAL(18,2), clean_price DECIMAL(9,4),
                   duration_yrs DECIMAL(9,2), maturity_txt VARCHAR(8), coupon_pct DECIMAL(9,4), effective_txt VARCHAR(8));
BULK INSERT #raw FROM 'C:\path\to\gilt-fund-valuation-recon\data\iglt_holdings.txt' WITH (FIELDTERMINATOR = ';', ROWTERMINATOR = '0x0a');
INSERT INTO dbo.gilt_holdings (asset_type, market_value, par_value, clean_price, duration_yrs, maturity_date, coupon_pct, effective_date)
SELECT asset_type, market_value, par_value, clean_price, duration_yrs,
       TRY_CONVERT(DATE, NULLIF(maturity_txt, '-'), 112), coupon_pct, TRY_CONVERT(DATE, effective_txt, 112)
FROM #raw;
DROP TABLE #raw;
GO

/* =========================== PART B  Questions =========================== */
-- Q1  List the 5 largest gilts by market value with maturity and coupon.
-- Q2  Count gilts; total par and market value; total cash.
-- Q3  For each gilt, compute clean value = par x price / 100 and the accrued interest the file implies:
--     implied_accrued = market_value / par_value * 100 - clean_price. Which are negative, and why?
-- Q4  Gilt coupons are multiples of 1/8. Find coupons in the file that are not, and show the true coupon.
-- Q5  Value-weighted average duration of the gilts.
-- Q6  Share of gilt market value in maturity buckets 0-5y, 5-10y, 10-20y, 20y+ from the valuation date.
-- Q7  (Advanced) Model accrued interest yourself (Actual/Actual, semi-annual, ex-dividend 7 business days
--     before a coupon) and list lines where model and file differ by more than 0.005 per 100.

/* =========================== PART C  Answers =========================== */
-- A1
SELECT TOP 5 line_id, maturity_date, coupon_pct, market_value
FROM dbo.gilt_holdings WHERE asset_type = 'T' ORDER BY market_value DESC;
-- A2
SELECT asset_type, COUNT(*) AS n, SUM(par_value) AS total_par, SUM(market_value) AS total_mv
FROM dbo.gilt_holdings GROUP BY asset_type;
-- A3  Negative ones pay a coupon on 7 Dec: they went ex-dividend 7 business days earlier (26 Nov),
--     so a buyer on 3 Dec does not receive that coupon and the accrued interest is negative.
SELECT line_id, maturity_date, coupon_pct, clean_price,
       CAST(par_value * clean_price / 100 AS DECIMAL(18,2))                 AS clean_value,
       CAST(market_value / par_value * 100 - clean_price AS DECIMAL(12,6)) AS implied_accrued
FROM dbo.gilt_holdings WHERE asset_type = 'T' ORDER BY implied_accrued;
-- A4
SELECT line_id, maturity_date, coupon_pct AS coupon_in_file, ROUND(coupon_pct * 8, 0) / 8 AS coupon_true
FROM dbo.gilt_holdings WHERE asset_type = 'T' AND coupon_pct * 8 <> ROUND(coupon_pct * 8, 0);
-- A5
SELECT CAST(SUM(market_value * duration_yrs) / SUM(market_value) AS DECIMAL(9,2)) AS weighted_duration
FROM dbo.gilt_holdings WHERE asset_type = 'T';
-- A6
WITH b AS (SELECT market_value, DATEDIFF(DAY, '2026-12-03', maturity_date) / 365.25 AS yrs
           FROM dbo.gilt_holdings WHERE asset_type = 'T')
SELECT CASE WHEN yrs < 5 THEN '0-5y' WHEN yrs < 10 THEN '5-10y' WHEN yrs < 20 THEN '10-20y' ELSE '20y+' END AS bucket,
       COUNT(*) AS n, CAST(100.0 * SUM(market_value) / SUM(SUM(market_value)) OVER () AS DECIMAL(6,2)) AS pct
FROM b GROUP BY CASE WHEN yrs < 5 THEN '0-5y' WHEN yrs < 10 THEN '5-10y' WHEN yrs < 20 THEN '10-20y' ELSE '20y+' END
ORDER BY MIN(yrs);
-- A7  Simplified: business days approximated by weekdays (no UK holidays); long first coupons not handled.
DECLARE @settle DATE = '2026-12-03';
WITH g AS (SELECT line_id, maturity_date, ROUND(coupon_pct*8,0)/8 AS cpn, clean_price, par_value, market_value
           FROM dbo.gilt_holdings WHERE asset_type = 'T'),
n AS (SELECT g.*, DATEADD(MONTH, -6 * FLOOR(DATEDIFF(MONTH, @settle, maturity_date) / 6.0), maturity_date) AS d0 FROM g),
c AS (SELECT *, CASE WHEN d0 > @settle THEN d0 ELSE DATEADD(MONTH, 6, d0) END AS next_cpn FROM n),
c2 AS (SELECT *, DATEADD(MONTH, -6, next_cpn) AS prev_cpn,
              DATEADD(DAY, -CASE DATEPART(WEEKDAY, next_cpn) WHEN 1 THEN 10 WHEN 2 THEN 11 WHEN 3 THEN 11 ELSE 9 END, next_cpn) AS xd_date
       FROM c)
SELECT line_id, maturity_date, cpn, prev_cpn, next_cpn, xd_date,
       CAST(CASE WHEN @settle > xd_date
                 THEN -cpn/2 * DATEDIFF(DAY, @settle, next_cpn) * 1.0 / DATEDIFF(DAY, prev_cpn, next_cpn)
                 ELSE  cpn/2 * DATEDIFF(DAY, prev_cpn, @settle) * 1.0 / DATEDIFF(DAY, prev_cpn, next_cpn) END AS DECIMAL(12,6)) AS model_accrued,
       CAST(market_value / par_value * 100 - clean_price AS DECIMAL(12,6)) AS implied_accrued
INTO #acc FROM c2;
SELECT *, CAST(implied_accrued - model_accrued AS DECIMAL(12,6)) AS diff FROM #acc
WHERE ABS(implied_accrued - model_accrued) > 0.005 ORDER BY ABS(implied_accrued - model_accrued) DESC;
DROP TABLE #acc;
-- DATEPART(WEEKDAY) assumes the default DATEFIRST 7 (Sunday = 1).
-- Python result (with UK holidays and long first coupons): 69 of 70 within 0.005; the only break is the
-- 4 5/8% 2032 issued Aug 2026, which matches (0.0026) once accrual starts at the issue date.

/* =========================== PART D  Interview practice ===========================
   Q1. Why can a bond's accrued interest be negative?
   Model answer: Gilts go ex-dividend 7 business days before a coupon. If you buy after that date, the seller still receives the coupon, so you are owed the interest for the days left until payment: accrued interest is negative. In this fund, 11 gilts paying on 7 December were in that window on 3 December.

   Q2. Your estimated NAV differs from the administrator's. How do you investigate?
   Model answer: Size it first in basis points and against tolerance. Then split it: positions (quantity), prices (source and time), accruals and income, cash and fees, and corporate actions or distributions. Check timing, such as the holdings date versus the NAV date. In this project the one line-level break was a new gilt's long first coupon, and a NAV drop on 19 November was a distribution, not a market move.

   Q3. Why use a tolerance of 0.005 per 100 nominal?
   Model answer: The price in the file has two decimals, so it can be up to half a penny away from the true price. Anything inside that band is rounding, not a break. Without a tolerance, rounding would flood the break log and hide the real issues.

   ================================================================================== */
