-- 04_cohorts.sql
-- Monthly signup cohorts: % funded, and month-1..6 trading retention.
-- Retention for month k = share of the cohort's funded users with at least
-- one trade in calendar month (signup_month + k). Data ends 2025-12-31, so
-- cells after that are NULL rather than 0.

-- name: cohort_matrix
WITH cohort AS (
    SELECT
        signup_month,
        COUNT(*)                          AS signups,
        COUNT(*) FILTER (WHERE funded)    AS funded
    FROM user_funnel
    WHERE signed_up
    GROUP BY signup_month
),
activity AS (
    SELECT uf.signup_month, tm.month_offset, COUNT(DISTINCT tm.user_id) AS active_users
    FROM user_trade_months tm
    JOIN user_funnel uf USING (user_id)
    WHERE uf.funded
    GROUP BY ALL
),
retention AS (
    SELECT
        c.signup_month,
        k.month_offset,
        CASE WHEN c.signup_month + TO_MONTHS(k.month_offset) <= DATE '2025-12-01'
             THEN ROUND(100.0 * COALESCE(a.active_users, 0) / c.funded, 1)
        END AS pct_active
    FROM cohort c
    CROSS JOIN (SELECT UNNEST(RANGE(1, 7)) AS month_offset) k
    LEFT JOIN activity a ON a.signup_month = c.signup_month AND a.month_offset = k.month_offset
)
SELECT
    c.signup_month,
    c.signups,
    c.funded,
    ROUND(100.0 * c.funded / c.signups, 1) AS pct_funded,
    MAX(r.pct_active) FILTER (WHERE r.month_offset = 1) AS m1,
    MAX(r.pct_active) FILTER (WHERE r.month_offset = 2) AS m2,
    MAX(r.pct_active) FILTER (WHERE r.month_offset = 3) AS m3,
    MAX(r.pct_active) FILTER (WHERE r.month_offset = 4) AS m4,
    MAX(r.pct_active) FILTER (WHERE r.month_offset = 5) AS m5,
    MAX(r.pct_active) FILTER (WHERE r.month_offset = 6) AS m6
FROM cohort c
JOIN retention r USING (signup_month)
GROUP BY ALL
ORDER BY c.signup_month;

-- name: retention_curve
-- Average retention by month offset, weighting each cohort by its funded
-- users and only using cohorts where that month has been observed.
WITH funded_users AS (
    SELECT user_id, signup_month FROM user_funnel WHERE funded
),
eligible AS (
    SELECT f.user_id, k.month_offset
    FROM funded_users f
    CROSS JOIN (SELECT UNNEST(RANGE(1, 7)) AS month_offset) k
    WHERE f.signup_month + TO_MONTHS(k.month_offset) <= DATE '2025-12-01'
)
SELECT
    e.month_offset,
    COUNT(*) AS eligible_users,
    COUNT(tm.user_id) AS active_users,
    ROUND(100.0 * COUNT(tm.user_id) / COUNT(*), 1) AS pct_active
FROM eligible e
LEFT JOIN user_trade_months tm
       ON tm.user_id = e.user_id AND tm.month_offset = e.month_offset
GROUP BY e.month_offset
ORDER BY e.month_offset;
