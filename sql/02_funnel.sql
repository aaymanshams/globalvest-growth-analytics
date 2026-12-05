-- 02_funnel.sql
-- install -> signup -> KYC started -> KYC approved -> bank linked -> first deposit -> first trade
-- A user counts at a step if they reached it or any later step, so the
-- Android kyc_started gap (01_data_quality.sql) does not break the funnel.
-- Median time is between the user's first timestamp at each step; negative
-- gaps from device clock skew are excluded.

-- name: funnel_by_segment
WITH user_steps AS (
    SELECT
        user_id, channel, city_tier, device_os,
        install_ts       AS t1,
        signup_ts        AS t2,
        CASE WHEN kyc_started_reached
             THEN LEAST(COALESCE(kyc_started_ts, pan_submitted_ts),
                        COALESCE(pan_submitted_ts, kyc_started_ts)) END AS t3,
        kyc_approved_ts  AS t4,
        bank_linked_ts   AS t5,
        first_deposit_ts AS t6,
        first_trade_ts   AS t7
    FROM user_funnel
),
long AS (
    UNPIVOT user_steps ON t1, t2, t3, t4, t5, t6, t7 INTO NAME step_col VALUE step_ts
),
with_prev AS (
    SELECT
        *,
        CAST(SUBSTRING(step_col, 2) AS INTEGER) AS step_order,
        LAG(step_ts) OVER (PARTITION BY user_id ORDER BY step_col) AS prev_ts
    FROM long
),
segmented AS (
    SELECT 'all' AS dimension, 'all' AS segment, * FROM with_prev
    UNION ALL SELECT 'channel',   channel,   * FROM with_prev
    UNION ALL SELECT 'city_tier', city_tier, * FROM with_prev
    UNION ALL SELECT 'device_os', device_os, * FROM with_prev
),
agg AS (
    SELECT
        dimension, segment, step_order,
        COUNT(DISTINCT user_id) AS users,
        MEDIAN(DATE_DIFF('minute', prev_ts, step_ts) / 60.0)
            FILTER (WHERE step_ts >= prev_ts) AS median_hours_from_prev
    FROM segmented
    GROUP BY ALL
)
SELECT
    dimension,
    segment,
    step_order,
    CASE step_order
        WHEN 1 THEN 'app_install'   WHEN 2 THEN 'signup_complete'
        WHEN 3 THEN 'kyc_started'   WHEN 4 THEN 'kyc_approved'
        WHEN 5 THEN 'bank_linked'   WHEN 6 THEN 'first_deposit'
        WHEN 7 THEN 'first_trade'
    END AS step,
    users,
    ROUND(100.0 * users / LAG(users) OVER w, 1)         AS step_conversion_pct,
    ROUND(100.0 * users / FIRST_VALUE(users) OVER w, 1) AS overall_conversion_pct,
    ROUND(median_hours_from_prev, 1)                    AS median_hours_from_prev
FROM agg
WINDOW w AS (PARTITION BY dimension, segment ORDER BY step_order)
ORDER BY dimension, segment, step_order;

-- name: funnel_conversion_wide
-- One row per segment with the main step conversions side by side.
WITH seg AS (
    SELECT 'channel' AS dimension, channel AS segment, * FROM user_funnel
    UNION ALL SELECT 'city_tier', city_tier, * FROM user_funnel
    UNION ALL SELECT 'device_os', device_os, * FROM user_funnel
)
SELECT
    dimension,
    segment,
    COUNT(*) AS installs,
    COUNT(*) FILTER (WHERE signed_up) AS signups,
    ROUND(100.0 * COUNT(*) FILTER (WHERE signed_up) / COUNT(*), 1) AS install_to_signup,
    ROUND(100.0 * COUNT(*) FILTER (WHERE kyc_started_reached) / COUNT(*) FILTER (WHERE signed_up), 1) AS signup_to_kyc_start,
    ROUND(100.0 * COUNT(*) FILTER (WHERE kyc_approved) / COUNT(*) FILTER (WHERE kyc_started_reached), 1) AS kyc_start_to_approved,
    ROUND(100.0 * COUNT(*) FILTER (WHERE bank_linked) / COUNT(*) FILTER (WHERE kyc_approved), 1) AS approved_to_bank,
    ROUND(100.0 * COUNT(*) FILTER (WHERE funded) / COUNT(*) FILTER (WHERE bank_linked), 1) AS bank_to_deposit,
    ROUND(100.0 * COUNT(*) FILTER (WHERE traded) / COUNT(*) FILTER (WHERE funded), 1) AS deposit_to_trade,
    ROUND(100.0 * COUNT(*) FILTER (WHERE funded) / COUNT(*) FILTER (WHERE signed_up), 1) AS signup_to_funded
FROM seg
GROUP BY ALL
ORDER BY dimension, signup_to_funded DESC;
