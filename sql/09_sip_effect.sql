-- 09_sip_effect.sql
-- Retention of funded users who set up a SIP within 30 days of signup vs
-- those who did not. Only users who signed up by 2025-09-30 are included,
-- so month-3 activity can be observed for everyone.
-- A SIP buy counts as a trade, so a second version uses manual trades only.

-- name: sip_retention_summary
WITH base AS (
    SELECT
        user_id, signup_month, channel,
        sip_created_ts IS NOT NULL AND sip_created_ts <= signup_ts + INTERVAL 30 DAY AS sip_30d
    FROM user_funnel
    WHERE funded AND signup_month <= DATE '2025-09-01'
),
manual_months AS (
    SELECT DISTINCT
        e.user_id,
        DATE_DIFF('month', uf.signup_month, DATE_TRUNC('month', e.event_ts)::DATE) AS month_offset
    FROM events_clean e
    JOIN user_funnel uf USING (user_id)
    WHERE e.event_name IN ('first_trade', 'repeat_trade')
      AND COALESCE(JSON_EXTRACT(e.properties, '$.sip')::BOOLEAN, FALSE) = FALSE
)
SELECT
    CASE WHEN b.sip_30d THEN 'SIP in first 30 days' ELSE 'No SIP in first 30 days' END AS user_group,
    COUNT(*) AS users,
    COUNT(*) FILTER (WHERE EXISTS (
        SELECT 1 FROM user_trade_months t WHERE t.user_id = b.user_id AND t.month_offset = 3)) AS retained_m3,
    ROUND(100.0 * COUNT(*) FILTER (WHERE EXISTS (
        SELECT 1 FROM user_trade_months t WHERE t.user_id = b.user_id AND t.month_offset = 3)) / COUNT(*), 1) AS pct_retained_m3,
    COUNT(*) FILTER (WHERE EXISTS (
        SELECT 1 FROM manual_months m WHERE m.user_id = b.user_id AND m.month_offset = 3)) AS retained_m3_manual,
    ROUND(100.0 * COUNT(*) FILTER (WHERE EXISTS (
        SELECT 1 FROM manual_months m WHERE m.user_id = b.user_id AND m.month_offset = 3)) / COUNT(*), 1) AS pct_retained_m3_manual
FROM base b
GROUP BY ALL
ORDER BY user_group DESC;

-- name: sip_retention_curve
WITH base AS (
    SELECT
        user_id, signup_month,
        sip_created_ts IS NOT NULL AND sip_created_ts <= signup_ts + INTERVAL 30 DAY AS sip_30d
    FROM user_funnel
    WHERE funded
),
eligible AS (
    SELECT b.*, k.month_offset
    FROM base b
    CROSS JOIN (SELECT UNNEST(RANGE(1, 7)) AS month_offset) k
    WHERE b.signup_month + TO_MONTHS(k.month_offset) <= DATE '2025-12-01'
)
SELECT
    CASE WHEN e.sip_30d THEN 'SIP in first 30 days' ELSE 'No SIP in first 30 days' END AS user_group,
    e.month_offset,
    COUNT(*) AS eligible_users,
    ROUND(100.0 * COUNT(t.user_id) / COUNT(*), 1) AS pct_active
FROM eligible e
LEFT JOIN user_trade_months t ON t.user_id = e.user_id AND t.month_offset = e.month_offset
GROUP BY ALL
ORDER BY user_group, e.month_offset;

-- name: sip_retention_by_channel
-- SIP take-up differs by channel (referral users take it up more), so check
-- the gap holds inside each channel and isn't only a channel-mix effect.
WITH base AS (
    SELECT
        uf.user_id, uf.channel,
        uf.sip_created_ts IS NOT NULL AND uf.sip_created_ts <= uf.signup_ts + INTERVAL 30 DAY AS sip_30d,
        EXISTS (SELECT 1 FROM user_trade_months t WHERE t.user_id = uf.user_id AND t.month_offset = 3) AS retained_m3
    FROM user_funnel uf
    WHERE uf.funded AND uf.signup_month <= DATE '2025-09-01'
)
SELECT
    channel,
    COUNT(*) FILTER (WHERE sip_30d)     AS sip_users,
    COUNT(*) FILTER (WHERE NOT sip_30d) AS non_sip_users,
    ROUND(100.0 * AVG(retained_m3::INT) FILTER (WHERE sip_30d), 1)     AS pct_m3_sip,
    ROUND(100.0 * AVG(retained_m3::INT) FILTER (WHERE NOT sip_30d), 1) AS pct_m3_no_sip,
    ROUND(100.0 * AVG(retained_m3::INT) FILTER (WHERE sip_30d)
        - 100.0 * AVG(retained_m3::INT) FILTER (WHERE NOT sip_30d), 1) AS gap_pp
FROM base
GROUP BY channel
ORDER BY gap_pp DESC;

-- name: sip_takeup_by_channel
SELECT
    channel,
    COUNT(*) AS funded_users,
    ROUND(100.0 * AVG((sip_created_ts IS NOT NULL AND sip_created_ts <= signup_ts + INTERVAL 30 DAY)::INT), 1)
        AS pct_sip_30d
FROM user_funnel
WHERE funded
GROUP BY channel
ORDER BY pct_sip_30d DESC;
