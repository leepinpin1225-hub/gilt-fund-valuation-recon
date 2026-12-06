/* =====================================================================
   SSMS LAB: Position reconciliation and break log
   ---------------------------------------------------------------------
   THE PROJECT
   A daily reconciliation between the fund's gilt positions (real IGLT holdings) and a custodian file
   (SIMULATED copy with 4 planted breaks): match, classify, log, and report MI. All 4 breaks are caught.
   WHY IT MATTERS FOR THE JOB
   Matching internal records with custodians, prime brokers and administrators, then investigating breaks,
   is a core task in middle office and investment operations roles.
   DATA
   Uses dbo.gilt_holdings from lab_01. The custodian side is simulated for testing.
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
/* Requires dbo.gilt_holdings from lab_01. The custodian file is SIMULATED: a copy with 4 planted breaks. */
DROP TABLE IF EXISTS dbo.custodian_positions;
SELECT line_id, maturity_date, par_value AS custodian_par, clean_price AS custodian_price
INTO dbo.custodian_positions FROM dbo.gilt_holdings WHERE asset_type = 'T';
UPDATE dbo.custodian_positions SET custodian_par = custodian_par - 1000000 WHERE line_id = 5;    -- quantity break
UPDATE dbo.custodian_positions SET custodian_price = custodian_price + 1.50 WHERE line_id = 12;  -- price break
DELETE FROM dbo.custodian_positions WHERE line_id = 33;                                          -- missing at custodian
INSERT INTO dbo.custodian_positions VALUES (999, '2027-07-22', 5000000, 99.10);                 -- unexpected at custodian
DROP TABLE IF EXISTS dbo.break_log;
CREATE TABLE dbo.break_log (
    break_id INT IDENTITY(1,1) PRIMARY KEY, run_date DATE NOT NULL DEFAULT ('2026-12-03'), line_id INT NOT NULL,
    break_type NVARCHAR(30) NOT NULL, fund_value DECIMAL(18,4) NULL, cust_value DECIMAL(18,4) NULL,
    difference DECIMAL(18,4) NULL, status NVARCHAR(12) NOT NULL DEFAULT ('Open'), comment NVARCHAR(200) NULL);
GO

/* =========================== PART B  Questions =========================== */
-- Q1  FULL OUTER JOIN fund gilts to custodian positions; show both par values for every line.
-- Q2  Lines on one side only: label 'Missing at custodian' or 'Unexpected at custodian'.
-- Q3  Quantity breaks (par differs) with the difference.
-- Q4  Price breaks beyond 0.05 per 100. Why a tolerance?
-- Q5  Write all breaks into dbo.break_log with one INSERT ... SELECT and UNION ALL.
-- Q6  MI: breaks by type and number still open.
-- Q7  Mark the price break 'Resolved' with the comment 'Custodian used stale price'.

/* =========================== PART C  Answers =========================== */
-- A1
SELECT COALESCE(f.line_id, c.line_id) AS line_id, f.par_value AS fund_par, c.custodian_par
FROM (SELECT * FROM dbo.gilt_holdings WHERE asset_type = 'T') f
FULL OUTER JOIN dbo.custodian_positions c ON c.line_id = f.line_id ORDER BY line_id;
-- A2
SELECT COALESCE(f.line_id, c.line_id) AS line_id,
       CASE WHEN c.line_id IS NULL THEN 'Missing at custodian' ELSE 'Unexpected at custodian' END AS break_type
FROM (SELECT * FROM dbo.gilt_holdings WHERE asset_type = 'T') f
FULL OUTER JOIN dbo.custodian_positions c ON c.line_id = f.line_id
WHERE f.line_id IS NULL OR c.line_id IS NULL;
-- A3
SELECT f.line_id, f.par_value, c.custodian_par, f.par_value - c.custodian_par AS par_diff
FROM dbo.gilt_holdings f JOIN dbo.custodian_positions c ON c.line_id = f.line_id WHERE f.par_value <> c.custodian_par;
-- A4  Prices come from different sources and are rounded; small gaps are noise, not errors.
SELECT f.line_id, f.clean_price, c.custodian_price, c.custodian_price - f.clean_price AS px_diff
FROM dbo.gilt_holdings f JOIN dbo.custodian_positions c ON c.line_id = f.line_id
WHERE ABS(c.custodian_price - f.clean_price) > 0.05;
-- A5
INSERT INTO dbo.break_log (line_id, break_type, fund_value, cust_value, difference)
SELECT f.line_id, N'Quantity', f.par_value, c.custodian_par, f.par_value - c.custodian_par
FROM dbo.gilt_holdings f JOIN dbo.custodian_positions c ON c.line_id = f.line_id WHERE f.par_value <> c.custodian_par
UNION ALL
SELECT f.line_id, N'Price', f.clean_price, c.custodian_price, c.custodian_price - f.clean_price
FROM dbo.gilt_holdings f JOIN dbo.custodian_positions c ON c.line_id = f.line_id WHERE ABS(c.custodian_price - f.clean_price) > 0.05
UNION ALL
SELECT f.line_id, N'Missing at custodian', f.par_value, NULL, NULL
FROM dbo.gilt_holdings f LEFT JOIN dbo.custodian_positions c ON c.line_id = f.line_id WHERE f.asset_type = 'T' AND c.line_id IS NULL
UNION ALL
SELECT c.line_id, N'Unexpected at custodian', NULL, c.custodian_par, NULL
FROM dbo.custodian_positions c LEFT JOIN dbo.gilt_holdings f ON f.line_id = c.line_id WHERE f.line_id IS NULL;
SELECT * FROM dbo.break_log;   -- 4 rows: every planted break is caught
-- A6
SELECT break_type, COUNT(*) AS n, SUM(CASE WHEN status = N'Open' THEN 1 ELSE 0 END) AS n_open FROM dbo.break_log GROUP BY break_type;
-- A7
UPDATE dbo.break_log SET status = N'Resolved', comment = N'Custodian used stale price' WHERE break_type = N'Price';

/* =========================== PART D  Interview practice ===========================
   Q1. Walk me through a daily position reconciliation.
   Model answer: Load both sides, match on a stable key with a full outer join, then classify: quantity, price beyond tolerance, missing on one side, unexpected on the other. Log every break with owner, status and age, chase the material ones first, and report open breaks and ageing as MI.

   Q2. What did the real data teach you about reference data?
   Model answer: 26 of the 70 coupons in the vendor holdings file were rounded to two decimals, for example 4 3/8% shown as 4.38. Matching them to the Debt Management Office list would raise 26 false breaks. Reference data should come from the official security master, or be normalised before matching.

   Q3. Your reconciliation used simulated breaks. Why?
   Model answer: To test the logic, you need breaks you know are there. I planted four kinds in a copy of the real holdings and confirmed the tool caught all four. In a real job the custodian file would replace the simulated one; the logic stays the same.

   ================================================================================== */
