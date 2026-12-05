-- 08_fx_impact.sql
-- Do deposits react to USD/INR moves? And to salary timing?
--
-- Deposit counts grow through the year with the user base, so each day is
-- compared with its own centred 29-day average ("relative volume").
-- Deposits also bunch up in the first week of the month (salaries), which
-- adds a lot of day-to-day noise. For the FX question that pattern is
-- divided out first ("adjusted relative volume").
-- rate_dev = % the rate is above its trailing 30-day average (positive = rupee weaker).

-- name: daily_deposits_fx
WITH dep AS (
    SELECT CAST(deposit_ts AS DATE) AS date, COUNT(*) AS deposits, SUM(amount_usd) AS deposits_usd
    FROM deposits
    GROUP BY 1
),
days AS (
    SELECT
        f.date,
        f.rate,
        100.0 * (f.rate / AVG(f.rate) OVER (ORDER BY f.date ROWS BETWEEN 30 PRECEDING AND 1 PRECEDING) - 1) AS rate_dev,
        COALESCE(d.deposits, 0)     AS deposits,
        COALESCE(d.deposits_usd, 0) AS deposits_usd,
        CASE WHEN DAY(f.date) <= 7 THEN '1. days 1-7' WHEN DAY(f.date) <= 14 THEN '2. days 8-14'
             WHEN DAY(f.date) <= 21 THEN '3. days 15-21' ELSE '4. days 22-31' END AS dom_bucket
    FROM usd_inr_daily f
    LEFT JOIN dep d USING (date)
),
rel AS (
    SELECT *,
           deposits / AVG(deposits) OVER (ORDER BY date ROWS BETWEEN 14 PRECEDING AND 14 FOLLOWING) AS relative_volume
    FROM days
)
SELECT
    date, rate, ROUND(rate_dev, 3) AS rate_dev, deposits, ROUND(deposits_usd) AS deposits_usd, dom_bucket,
    ROUND(relative_volume, 3) AS relative_volume,
    ROUND(relative_volume / AVG(relative_volume) OVER (PARTITION BY dom_bucket), 3) AS adj_relative_volume
FROM rel
ORDER BY date;

-- name: fx_correlation
WITH dep AS (
    SELECT CAST(deposit_ts AS DATE) AS date, COUNT(*) AS deposits FROM deposits GROUP BY 1
),
days AS (
    SELECT
        f.date, f.rate,
        100.0 * (f.rate / AVG(f.rate) OVER (ORDER BY f.date ROWS BETWEEN 30 PRECEDING AND 1 PRECEDING) - 1) AS rate_dev,
        COALESCE(d.deposits, 0) AS deposits,
        LEAST((DAY(f.date) - 1) // 7, 3) AS dom_bucket
    FROM usd_inr_daily f LEFT JOIN dep d USING (date)
),
rel AS (
    SELECT *, deposits / AVG(deposits) OVER (ORDER BY date ROWS BETWEEN 14 PRECEDING AND 14 FOLLOWING) AS rel_vol
    FROM days
),
adj AS (
    SELECT *, rel_vol / AVG(rel_vol) OVER (PARTITION BY dom_bucket) AS adj_rel_vol
    FROM rel
    -- skip the edges: the 30-day rate average and the centred volume average need data on both sides
    WHERE date BETWEEN DATE '2025-02-01' AND DATE '2025-12-16'
)
SELECT 'adjusted relative volume vs rate_dev' AS pair, ROUND(CORR(adj_rel_vol, rate_dev), 3) AS pearson_r, COUNT(*) AS days FROM adj
UNION ALL
SELECT 'relative volume vs rate_dev (no salary adjustment)', ROUND(CORR(rel_vol, rate_dev), 3), COUNT(*) FROM adj
UNION ALL
SELECT 'raw deposit count vs rate level', ROUND(CORR(deposits, rate), 3), COUNT(*) FROM adj;

-- name: deposits_by_fx_bucket
WITH dep AS (
    SELECT CAST(deposit_ts AS DATE) AS date, COUNT(*) AS deposits FROM deposits GROUP BY 1
),
days AS (
    SELECT
        f.date,
        100.0 * (f.rate / AVG(f.rate) OVER (ORDER BY f.date ROWS BETWEEN 30 PRECEDING AND 1 PRECEDING) - 1) AS rate_dev,
        COALESCE(d.deposits, 0) AS deposits,
        LEAST((DAY(f.date) - 1) // 7, 3) AS dom_bucket
    FROM usd_inr_daily f LEFT JOIN dep d USING (date)
),
rel AS (
    SELECT *, deposits / AVG(deposits) OVER (ORDER BY date ROWS BETWEEN 14 PRECEDING AND 14 FOLLOWING) AS rel_vol
    FROM days
),
adj AS (
    SELECT *, rel_vol / AVG(rel_vol) OVER (PARTITION BY dom_bucket) AS adj_rel_vol
    FROM rel
    WHERE date BETWEEN DATE '2025-02-01' AND DATE '2025-12-16'
)
SELECT
    CASE
        WHEN rate_dev < -0.25 THEN '1. rupee stronger (< -0.25%)'
        WHEN rate_dev < 0.25  THEN '2. flat (-0.25% to 0.25%)'
        WHEN rate_dev < 1.0   THEN '3. rupee weaker (0.25% to 1%)'
        ELSE '4. rupee much weaker (> 1%)'
    END AS fx_bucket,
    COUNT(*) AS days,
    ROUND(AVG(adj_rel_vol), 3) AS avg_adj_relative_volume
FROM adj
GROUP BY 1
ORDER BY 1;

-- name: fx_spike_windows
-- Runs of days where the rupee was more than 1% weaker than its 30-day average.
WITH dep AS (
    SELECT CAST(deposit_ts AS DATE) AS date, COUNT(*) AS deposits FROM deposits GROUP BY 1
),
days AS (
    SELECT
        f.date, f.rate,
        100.0 * (f.rate / AVG(f.rate) OVER (ORDER BY f.date ROWS BETWEEN 30 PRECEDING AND 1 PRECEDING) - 1) AS rate_dev,
        COALESCE(d.deposits, 0) AS deposits
    FROM usd_inr_daily f LEFT JOIN dep d USING (date)
),
rel AS (
    SELECT *, deposits / AVG(deposits) OVER (ORDER BY date ROWS BETWEEN 14 PRECEDING AND 14 FOLLOWING) AS rel_vol
    FROM days
),
flagged AS (
    SELECT *, date - CAST(ROW_NUMBER() OVER (ORDER BY date) AS INTEGER) AS grp
    FROM rel WHERE rate_dev > 1.0
)
SELECT MIN(date) AS start_date, MAX(date) AS end_date, COUNT(*) AS days,
       ROUND(MAX(rate), 2) AS peak_rate, ROUND(AVG(rel_vol), 2) AS avg_relative_volume
FROM flagged
GROUP BY grp
ORDER BY start_date;

-- name: deposits_by_day_of_month
-- Salary effect: most salaries are paid on the last working day or the 1st.
WITH daily AS (
    SELECT f.date, COALESCE(d.deposits, 0) AS deposits
    FROM usd_inr_daily f
    LEFT JOIN (SELECT CAST(deposit_ts AS DATE) AS date, COUNT(*) AS deposits FROM deposits GROUP BY 1) d USING (date)
),
r AS (
    SELECT date,
           deposits / AVG(deposits) OVER (ORDER BY date ROWS BETWEEN 14 PRECEDING AND 14 FOLLOWING) AS rel_vol
    FROM daily
)
SELECT
    CASE
        WHEN DAY(date) <= 7  THEN '1. days 1-7'
        WHEN DAY(date) <= 14 THEN '2. days 8-14'
        WHEN DAY(date) <= 21 THEN '3. days 15-21'
        ELSE '4. days 22-31'
    END AS day_of_month,
    COUNT(*) AS days,
    ROUND(AVG(rel_vol), 3) AS avg_relative_volume
FROM r
GROUP BY 1
ORDER BY 1;
