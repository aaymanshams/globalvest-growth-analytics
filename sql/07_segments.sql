-- 07_segments.sql
-- RFM-style segments of funded users as of 2025-12-31.
--   recency   = days since last trade or deposit
--   frequency = number of trades
--   monetary  = total deposits in USD
-- Each is scored 1-4 with NTILE (4 = best); user_id breaks ties so runs match.

-- name: segment_summary
WITH activity AS (
    SELECT user_id, MAX(ts) AS last_active
    FROM (
        SELECT user_id, trade_ts AS ts FROM trades
        UNION ALL
        SELECT user_id, deposit_ts FROM deposits
    )
    GROUP BY user_id
),
rfm AS (
    SELECT
        uf.user_id,
        uf.channel,
        uf.first_deposit_ts,
        uf.sip_created_ts IS NOT NULL AS has_sip,
        DATE_DIFF('day', a.last_active, TIMESTAMP '2026-01-01') AS recency_days,
        (SELECT COUNT(*) FROM trades t WHERE t.user_id = uf.user_id) AS trades,
        (SELECT SUM(amount_usd) FROM deposits d WHERE d.user_id = uf.user_id) AS deposits_usd
    FROM user_funnel uf
    JOIN activity a USING (user_id)
    WHERE uf.funded
),
scored AS (
    SELECT
        *,
        NTILE(4) OVER (ORDER BY recency_days DESC, user_id) AS r_score,
        NTILE(4) OVER (ORDER BY trades, user_id)            AS f_score,
        NTILE(4) OVER (ORDER BY deposits_usd, user_id)      AS m_score
    FROM rfm
),
segmented AS (
    SELECT
        *,
        CASE
            WHEN first_deposit_ts >= TIMESTAMP '2025-11-01'         THEN 'New investors'
            WHEN r_score >= 3 AND f_score >= 3 AND m_score >= 3     THEN 'Champions'
            WHEN r_score >= 3 AND f_score >= 2                      THEN 'Active regulars'
            WHEN r_score <= 2 AND m_score >= 3                      THEN 'High-value at risk'
            WHEN r_score = 1                                        THEN 'Dormant'
            ELSE 'Occasional'
        END AS segment
    FROM scored
)
SELECT
    segment,
    COUNT(*) AS users,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)            AS pct_users,
    ROUND(AVG(recency_days))                                     AS avg_recency_days,
    ROUND(AVG(trades), 1)                                        AS avg_trades,
    ROUND(AVG(deposits_usd))                                     AS avg_deposits_usd,
    ROUND(100.0 * SUM(deposits_usd) / SUM(SUM(deposits_usd)) OVER (), 1) AS pct_of_deposits,
    ROUND(100.0 * AVG(has_sip::INT), 1)                          AS pct_with_sip,
    MODE(channel)                                                AS most_common_channel
FROM segmented
GROUP BY segment
ORDER BY avg_deposits_usd DESC;

-- name: top_tickers_by_segment
-- Same segment logic, then the top 5 tickers by buy volume in each segment.
WITH activity AS (
    SELECT user_id, MAX(ts) AS last_active
    FROM (SELECT user_id, trade_ts AS ts FROM trades UNION ALL SELECT user_id, deposit_ts FROM deposits)
    GROUP BY user_id
),
trade_counts AS (SELECT user_id, COUNT(*) AS trades FROM trades GROUP BY user_id),
dep_totals AS (SELECT user_id, SUM(amount_usd) AS deposits_usd FROM deposits GROUP BY user_id),
scored AS (
    SELECT
        uf.user_id, uf.first_deposit_ts,
        NTILE(4) OVER (ORDER BY DATE_DIFF('day', a.last_active, TIMESTAMP '2026-01-01') DESC, uf.user_id) AS r_score,
        NTILE(4) OVER (ORDER BY COALESCE(tc.trades, 0), uf.user_id) AS f_score,
        NTILE(4) OVER (ORDER BY dt.deposits_usd, uf.user_id)        AS m_score
    FROM user_funnel uf
    JOIN activity a USING (user_id)
    LEFT JOIN trade_counts tc USING (user_id)
    LEFT JOIN dep_totals dt USING (user_id)
    WHERE uf.funded
),
segmented AS (
    SELECT user_id,
        CASE
            WHEN first_deposit_ts >= TIMESTAMP '2025-11-01'     THEN 'New investors'
            WHEN r_score >= 3 AND f_score >= 3 AND m_score >= 3 THEN 'Champions'
            WHEN r_score >= 3 AND f_score >= 2                  THEN 'Active regulars'
            WHEN r_score <= 2 AND m_score >= 3                  THEN 'High-value at risk'
            WHEN r_score = 1                                    THEN 'Dormant'
            ELSE 'Occasional'
        END AS segment
    FROM scored
),
ticker_volume AS (
    SELECT s.segment, t.ticker, t.asset_type, SUM(t.amount_usd) AS buy_usd
    FROM trades t JOIN segmented s USING (user_id)
    WHERE t.side = 'buy'
    GROUP BY ALL
),
ranked AS (
    SELECT
        *,
        ROW_NUMBER() OVER (PARTITION BY segment ORDER BY buy_usd DESC) AS rank_in_segment,
        100.0 * buy_usd / SUM(buy_usd) OVER (PARTITION BY segment)     AS pct_of_segment_buys
    FROM ticker_volume
)
SELECT segment, rank_in_segment, ticker, asset_type, ROUND(buy_usd) AS buy_usd,
       ROUND(pct_of_segment_buys, 1) AS pct_of_segment_buys
FROM ranked
WHERE rank_in_segment <= 5
ORDER BY segment, rank_in_segment;

-- name: etf_share_by_channel
SELECT
    uf.channel,
    ROUND(100.0 * SUM(t.amount_usd) FILTER (WHERE t.asset_type = 'etf') / SUM(t.amount_usd), 1) AS pct_buys_in_etfs,
    ROUND(SUM(t.amount_usd) / COUNT(DISTINCT t.user_id)) AS buy_usd_per_trader
FROM trades t JOIN user_funnel uf USING (user_id)
WHERE t.side = 'buy'
GROUP BY uf.channel
ORDER BY pct_buys_in_etfs DESC;
