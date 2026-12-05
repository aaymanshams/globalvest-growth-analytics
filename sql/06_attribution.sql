-- 06_attribution.sql
-- First-touch vs last-touch credit for funded users and deposits.
-- touchpoints holds every marketing touch before install; the last one is
-- the channel the attribution tool reports (users.acquisition_channel).

-- name: first_vs_last_touch
WITH ordered AS (
    SELECT
        user_id, channel, touch_ts,
        ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY touch_ts)      AS rn_first,
        ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY touch_ts DESC) AS rn_last
    FROM touchpoints
),
user_touch AS (
    SELECT
        user_id,
        MAX(channel) FILTER (WHERE rn_first = 1) AS first_touch,
        MAX(channel) FILTER (WHERE rn_last = 1)  AS last_touch
    FROM ordered
    GROUP BY user_id
),
user_value AS (
    SELECT uf.user_id, uf.funded, COALESCE(SUM(d.amount_usd), 0) AS deposits_usd
    FROM user_funnel uf
    LEFT JOIN deposits d USING (user_id)
    GROUP BY ALL
),
credited AS (
    SELECT 'first_touch' AS model, t.first_touch AS channel, v.funded, v.deposits_usd
    FROM user_touch t JOIN user_value v USING (user_id)
    UNION ALL
    SELECT 'last_touch', t.last_touch, v.funded, v.deposits_usd
    FROM user_touch t JOIN user_value v USING (user_id)
),
by_model AS (
    SELECT
        channel,
        COUNT(*) FILTER (WHERE model = 'first_touch' AND funded)  AS funded_first_touch,
        COUNT(*) FILTER (WHERE model = 'last_touch' AND funded)   AS funded_last_touch,
        SUM(deposits_usd) FILTER (WHERE model = 'first_touch')    AS deposits_usd_first_touch,
        SUM(deposits_usd) FILTER (WHERE model = 'last_touch')     AS deposits_usd_last_touch
    FROM credited
    GROUP BY channel
),
spend AS (
    SELECT channel, SUM(spend_inr) AS spend_inr FROM marketing_spend GROUP BY channel
)
SELECT
    b.channel,
    b.funded_last_touch,
    b.funded_first_touch,
    b.funded_first_touch - b.funded_last_touch AS funded_diff,
    ROUND(100.0 * (b.funded_first_touch - b.funded_last_touch) / b.funded_last_touch, 1) AS funded_diff_pct,
    ROUND(b.deposits_usd_last_touch)  AS deposits_usd_last_touch,
    ROUND(b.deposits_usd_first_touch) AS deposits_usd_first_touch,
    ROUND(s.spend_inr / b.funded_last_touch)  AS cac_last_touch_inr,
    ROUND(s.spend_inr / b.funded_first_touch) AS cac_first_touch_inr
FROM by_model b
LEFT JOIN spend s USING (channel)
ORDER BY funded_diff DESC;

-- name: top_paths_funded
-- Most common first -> last channel paths among funded users with 2+ touches.
WITH paths AS (
    SELECT
        user_id,
        COUNT(*) AS touches,
        ARG_MIN(channel, touch_ts) AS first_touch,
        ARG_MAX(channel, touch_ts) AS last_touch
    FROM touchpoints
    GROUP BY user_id
)
SELECT
    p.first_touch || ' -> ' || p.last_touch AS path,
    COUNT(*) AS funded_users,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_multi_touch_funded
FROM paths p
JOIN user_funnel uf USING (user_id)
WHERE uf.funded AND p.touches >= 2
GROUP BY ALL
ORDER BY funded_users DESC
LIMIT 10;
