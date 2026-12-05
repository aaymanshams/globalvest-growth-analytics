-- 01_data_quality.sql
-- Checks to run before trusting any funnel number:
-- duplicates, null UTMs, orphan records, out-of-order events, and event
-- volume by platform by day (which is where the Android gap shows up).

-- name: row_counts
SELECT 'users' AS table_name, COUNT(*) AS n_rows FROM users
UNION ALL SELECT 'events', COUNT(*) FROM events
UNION ALL SELECT 'events_clean', COUNT(*) FROM events_clean
UNION ALL SELECT 'deposits', COUNT(*) FROM deposits
UNION ALL SELECT 'trades', COUNT(*) FROM trades
UNION ALL SELECT 'marketing_spend', COUNT(*) FROM marketing_spend
UNION ALL SELECT 'usd_inr_daily', COUNT(*) FROM usd_inr_daily
UNION ALL SELECT 'touchpoints', COUNT(*) FROM touchpoints;

-- name: duplicate_events
-- Two kinds: the same event_id loaded twice, and client retries that
-- created a second event_id for the same user, event and timestamp.
WITH id_dupes AS (
    SELECT event_id, COUNT(*) - 1 AS extra
    FROM events
    GROUP BY event_id
    HAVING COUNT(*) > 1
),
retry_dupes AS (
    SELECT user_id, event_name, event_ts, COUNT(DISTINCT event_id) - 1 AS extra
    FROM events
    GROUP BY user_id, event_name, event_ts
    HAVING COUNT(DISTINCT event_id) > 1
)
SELECT 'same event_id loaded twice' AS issue, COALESCE(SUM(extra), 0) AS extra_rows FROM id_dupes
UNION ALL
SELECT 'retry: new event_id, same user/event/timestamp', COALESCE(SUM(extra), 0) FROM retry_dupes
UNION ALL
SELECT 'events from unknown user_id (orphans)', COUNT(*)
FROM events e WHERE NOT EXISTS (SELECT 1 FROM users u WHERE u.user_id = e.user_id);

-- name: null_utm_by_channel
-- utm_campaign is expected to be empty for organic channels; for paid
-- channels a null means the attribution payload was lost.
SELECT
    acquisition_channel,
    COUNT(*) AS users,
    ROUND(100.0 * COUNT(*) FILTER (WHERE utm_source IS NULL) / COUNT(*), 1)   AS pct_null_source,
    ROUND(100.0 * COUNT(*) FILTER (WHERE utm_medium IS NULL) / COUNT(*), 1)   AS pct_null_medium,
    ROUND(100.0 * COUNT(*) FILTER (WHERE utm_campaign IS NULL) / COUNT(*), 1) AS pct_null_campaign,
    CASE WHEN acquisition_channel = 'referral'
         THEN ROUND(100.0 * COUNT(*) FILTER (WHERE referral_code_used IS NULL) / COUNT(*), 1)
    END AS pct_null_referral_code
FROM users
GROUP BY acquisition_channel
ORDER BY acquisition_channel;

-- name: orphan_records
SELECT 'events with unknown user' AS check_name,
       COUNT(*) AS n_rows, COUNT(DISTINCT user_id) AS n_users
FROM events WHERE user_id NOT IN (SELECT user_id FROM users)
UNION ALL
SELECT 'deposits with unknown user', COUNT(*), COUNT(DISTINCT user_id)
FROM deposits WHERE user_id NOT IN (SELECT user_id FROM users)
UNION ALL
SELECT 'trades with unknown user', COUNT(*), COUNT(DISTINCT user_id)
FROM trades WHERE user_id NOT IN (SELECT user_id FROM users)
UNION ALL
SELECT 'deposits by users without kyc_approved', COUNT(*), COUNT(DISTINCT d.user_id)
FROM deposits d JOIN user_funnel uf USING (user_id) WHERE NOT uf.kyc_approved
UNION ALL
SELECT 'trades by users without a deposit', COUNT(*), COUNT(DISTINCT t.user_id)
FROM trades t JOIN user_funnel uf USING (user_id) WHERE NOT uf.funded;

-- name: out_of_order_events
-- Steps recorded before the step that must come first (device clock skew).
-- The funnel ignores negative gaps when computing median time between steps.
SELECT 'signup before install' AS check_name,
       COUNT(*) FILTER (WHERE signup_ts < install_ts) AS n_users
FROM user_funnel
UNION ALL
SELECT 'kyc_approved before address_proof_submitted',
       COUNT(*) FILTER (WHERE kyc_approved_ts < address_proof_ts) FROM user_funnel
UNION ALL
SELECT 'bank_linked before kyc_approved',
       COUNT(*) FILTER (WHERE bank_linked_ts < kyc_approved_ts) FROM user_funnel
UNION ALL
SELECT 'first_trade before first_deposit',
       COUNT(*) FILTER (WHERE first_trade_ts < first_deposit_ts) FROM user_funnel;

-- name: daily_kyc_events_by_platform
-- kyc_started is normally sent seconds before pan_submitted, so the ratio
-- of the two per day and platform should be stable (a little above 1).
SELECT
    CAST(event_ts AS DATE) AS event_date,
    platform,
    COUNT(*) FILTER (WHERE event_name = 'signup_complete') AS signups,
    COUNT(*) FILTER (WHERE event_name = 'kyc_started')     AS kyc_started,
    COUNT(*) FILTER (WHERE event_name = 'pan_submitted')   AS pan_submitted,
    ROUND(COUNT(*) FILTER (WHERE event_name = 'kyc_started')
          / NULLIF(COUNT(*) FILTER (WHERE event_name = 'pan_submitted'), 0), 2) AS kyc_started_per_pan
FROM events_clean
GROUP BY ALL
ORDER BY event_date, platform;

-- name: tracking_gap
-- Days where a platform sent zero kyc_started while pan_submitted kept
-- arriving, grouped into consecutive runs (gaps-and-islands).
WITH daily AS (
    SELECT
        CAST(event_ts AS DATE) AS event_date,
        platform,
        COUNT(*) FILTER (WHERE event_name = 'kyc_started')   AS kyc_started,
        COUNT(*) FILTER (WHERE event_name = 'pan_submitted') AS pan_submitted
    FROM events_clean
    GROUP BY ALL
),
normal_ratio AS (
    SELECT platform, SUM(kyc_started) / SUM(pan_submitted) AS ratio
    FROM daily
    WHERE kyc_started > 0
    GROUP BY platform
),
flagged AS (
    SELECT d.*,
           d.event_date - CAST(ROW_NUMBER() OVER (PARTITION BY d.platform ORDER BY d.event_date) AS INTEGER) AS grp
    FROM daily d
    WHERE d.kyc_started = 0 AND d.pan_submitted >= 5
)
SELECT
    f.platform,
    MIN(f.event_date) AS gap_start,
    MAX(f.event_date) AS gap_end,
    COUNT(*)          AS days,
    SUM(f.pan_submitted) AS pan_submitted_in_gap,
    ROUND(SUM(f.pan_submitted) * MAX(n.ratio)) AS est_missing_kyc_started
FROM flagged f
JOIN normal_ratio n USING (platform)
GROUP BY f.platform, f.grp
HAVING COUNT(*) >= 3
ORDER BY gap_start;

-- name: kyc_started_logged_vs_reached
-- What the funnel looks like if you count only logged kyc_started events
-- versus users who clearly started KYC (they submitted PAN or later).
SELECT
    signup_month,
    device_os,
    COUNT(*) AS signups,
    COUNT(*) FILTER (WHERE kyc_started_logged)  AS kyc_started_logged,
    COUNT(*) FILTER (WHERE kyc_started_reached) AS kyc_started_reached,
    ROUND(100.0 * COUNT(*) FILTER (WHERE kyc_started_logged) / COUNT(*), 1)  AS pct_logged,
    ROUND(100.0 * COUNT(*) FILTER (WHERE kyc_started_reached) / COUNT(*), 1) AS pct_reached
FROM user_funnel
WHERE signed_up
GROUP BY ALL
ORDER BY signup_month, device_os;
