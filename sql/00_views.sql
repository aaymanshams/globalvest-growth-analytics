-- 00_views.sql
-- Cleaned views and one user-level table that the other queries build on.
-- Run once by pipeline/build_db.py after the raw tables are loaded.

-- events_clean: drop exact reloads (same event_id), client retries
-- (same user, event and timestamp) and events from unknown users (QA devices).
CREATE OR REPLACE VIEW events_clean AS
WITH ranked AS (
    SELECT
        e.*,
        ROW_NUMBER() OVER (PARTITION BY e.user_id, e.event_name, e.event_ts ORDER BY e.event_id) AS rn
    FROM events e
    WHERE e.user_id IN (SELECT user_id FROM users)
)
SELECT event_id, user_id, event_name, event_ts, platform, properties
FROM ranked
WHERE rn = 1;

-- user_funnel: one row per installed user with the first time each step happened.
-- *_reached columns treat a step as done if any later step happened, which
-- corrects for events that were never sent (see 01_data_quality.sql).
CREATE OR REPLACE TABLE user_funnel AS
WITH steps AS (
    SELECT
        user_id,
        MIN(event_ts) FILTER (WHERE event_name = 'app_install')             AS install_ts,
        MIN(event_ts) FILTER (WHERE event_name = 'signup_complete')         AS signup_event_ts,
        MIN(event_ts) FILTER (WHERE event_name = 'kyc_started')             AS kyc_started_ts,
        MIN(event_ts) FILTER (WHERE event_name = 'pan_submitted')           AS pan_submitted_ts,
        MIN(event_ts) FILTER (WHERE event_name = 'address_proof_submitted') AS address_proof_ts,
        MIN(event_ts) FILTER (WHERE event_name = 'kyc_rejected')            AS kyc_rejected_ts,
        MIN(event_ts) FILTER (WHERE event_name = 'kyc_approved')            AS kyc_approved_ts,
        MIN(event_ts) FILTER (WHERE event_name = 'bank_linked')             AS bank_linked_ts,
        MIN(event_ts) FILTER (WHERE event_name = 'first_trade')             AS first_trade_ts,
        MIN(event_ts) FILTER (WHERE event_name = 'sip_created')             AS sip_created_ts,
        COUNT(*) FILTER (WHERE event_name = 'kyc_rejected')                 AS kyc_rejections
    FROM events_clean
    GROUP BY user_id
),
first_dep AS (
    SELECT user_id, deposit_ts AS first_deposit_ts, amount_usd AS first_deposit_usd,
           amount_inr AS first_deposit_inr
    FROM (
        SELECT d.*, ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY deposit_ts, deposit_id) AS rn
        FROM deposits d
    )
    WHERE rn = 1
)
SELECT
    u.user_id,
    u.acquisition_channel AS channel,
    u.city,
    u.city_tier,
    u.age_band,
    u.device_os,
    s.install_ts,
    DATE_TRUNC('month', s.install_ts)::DATE AS install_month,
    u.signup_ts,
    DATE_TRUNC('month', u.signup_ts)::DATE  AS signup_month,
    s.kyc_started_ts,
    s.pan_submitted_ts,
    s.address_proof_ts,
    s.kyc_rejected_ts,
    s.kyc_approved_ts,
    s.kyc_rejections,
    s.bank_linked_ts,
    f.first_deposit_ts,
    f.first_deposit_usd,
    f.first_deposit_inr,
    s.first_trade_ts,
    s.sip_created_ts,
    u.signup_ts IS NOT NULL AS signed_up,
    s.kyc_started_ts IS NOT NULL AS kyc_started_logged,
    (s.kyc_started_ts IS NOT NULL OR s.pan_submitted_ts IS NOT NULL
        OR s.address_proof_ts IS NOT NULL OR s.kyc_approved_ts IS NOT NULL
        OR s.kyc_rejected_ts IS NOT NULL) AS kyc_started_reached,
    s.kyc_approved_ts IS NOT NULL   AS kyc_approved,
    s.bank_linked_ts IS NOT NULL    AS bank_linked,
    f.first_deposit_ts IS NOT NULL  AS funded,
    s.first_trade_ts IS NOT NULL    AS traded
FROM users u
LEFT JOIN steps s     ON s.user_id = u.user_id
LEFT JOIN first_dep f ON f.user_id = u.user_id;

-- Monthly trading activity per user, with the month offset from signup.
CREATE OR REPLACE VIEW user_trade_months AS
SELECT DISTINCT
    t.user_id,
    DATE_TRUNC('month', t.trade_ts)::DATE AS trade_month,
    DATE_DIFF('month', uf.signup_month, DATE_TRUNC('month', t.trade_ts)::DATE) AS month_offset
FROM trades t
JOIN user_funnel uf USING (user_id)
WHERE uf.signup_month IS NOT NULL;
