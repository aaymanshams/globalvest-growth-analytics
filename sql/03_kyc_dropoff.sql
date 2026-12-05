-- 03_kyc_dropoff.sql
-- Where users fall out of KYC and why applications are rejected.

-- name: kyc_steps_by_tier
-- Sub-steps of KYC for users who started it, by city tier.
WITH base AS (
    SELECT
        city_tier,
        COUNT(*) FILTER (WHERE kyc_started_reached)                       AS kyc_started,
        COUNT(*) FILTER (WHERE pan_submitted_ts IS NOT NULL)              AS pan_submitted,
        COUNT(*) FILTER (WHERE address_proof_ts IS NOT NULL)              AS address_proof_submitted,
        COUNT(*) FILTER (WHERE kyc_approved OR kyc_rejected_ts IS NOT NULL) AS kyc_decided,
        COUNT(*) FILTER (WHERE kyc_approved)                              AS kyc_approved
    FROM user_funnel
    GROUP BY city_tier
)
SELECT
    city_tier,
    kyc_started,
    pan_submitted,
    address_proof_submitted,
    kyc_approved,
    ROUND(100.0 * pan_submitted / kyc_started, 1)                AS pct_start_to_pan,
    ROUND(100.0 * address_proof_submitted / pan_submitted, 1)    AS pct_pan_to_address,
    ROUND(100.0 * kyc_approved / kyc_decided, 1)                 AS pct_approved_of_decided,
    ROUND(100.0 * kyc_approved / kyc_started, 1)                 AS pct_start_to_approved
FROM base
ORDER BY city_tier;

-- name: kyc_step_losses
-- Users lost at each KYC sub-step, all tiers together.
WITH s AS (
    SELECT
        COUNT(*) FILTER (WHERE kyc_started_reached)          AS started,
        COUNT(*) FILTER (WHERE pan_submitted_ts IS NOT NULL) AS pan,
        COUNT(*) FILTER (WHERE address_proof_ts IS NOT NULL) AS address,
        COUNT(*) FILTER (WHERE kyc_approved)                 AS approved
    FROM user_funnel
)
SELECT 'kyc_started -> pan_submitted' AS transition, started - pan AS users_lost,
       ROUND(100.0 * (started - pan) / started, 1) AS pct_of_starters FROM s
UNION ALL
SELECT 'pan_submitted -> address_proof_submitted', pan - address,
       ROUND(100.0 * (pan - address) / started, 1) FROM s
UNION ALL
SELECT 'address_proof_submitted -> kyc_approved', address - approved,
       ROUND(100.0 * (address - approved) / started, 1) FROM s;

-- name: approval_rate_by_tier_os
-- First-decision approval rate and final approval rate (after resubmission).
WITH decisions AS (
    SELECT
        e.user_id,
        e.event_name,
        ROW_NUMBER() OVER (PARTITION BY e.user_id ORDER BY e.event_ts) AS decision_no
    FROM events_clean e
    WHERE e.event_name IN ('kyc_approved', 'kyc_rejected')
)
SELECT
    uf.city_tier,
    uf.device_os,
    COUNT(*) AS users_decided,
    ROUND(100.0 * COUNT(*) FILTER (WHERE d.event_name = 'kyc_approved') / COUNT(*), 1) AS first_decision_approval_pct,
    ROUND(100.0 * COUNT(*) FILTER (WHERE uf.kyc_approved) / COUNT(*), 1)              AS final_approval_pct
FROM decisions d
JOIN user_funnel uf USING (user_id)
WHERE d.decision_no = 1
GROUP BY ALL
ORDER BY uf.city_tier, uf.device_os;

-- name: rejection_reasons_by_tier
WITH rejections AS (
    SELECT
        uf.city_tier,
        JSON_EXTRACT_STRING(e.properties, '$.rejection_reason') AS rejection_reason
    FROM events_clean e
    JOIN user_funnel uf USING (user_id)
    WHERE e.event_name = 'kyc_rejected'
)
SELECT
    city_tier,
    rejection_reason,
    COUNT(*) AS rejections,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY city_tier), 1) AS pct_of_tier_rejections
FROM rejections
GROUP BY city_tier, rejection_reason
ORDER BY city_tier, rejections DESC;

-- name: resubmission_outcome
-- What happens after a first rejection.
WITH first_rejected AS (
    SELECT user_id, city_tier, kyc_approved,
           kyc_rejections,
           address_proof_ts
    FROM user_funnel
    WHERE kyc_rejected_ts IS NOT NULL
      AND (kyc_approved_ts IS NULL OR kyc_rejected_ts < kyc_approved_ts)
),
resubmits AS (
    SELECT user_id, COUNT(*) AS address_submissions
    FROM events_clean
    WHERE event_name = 'address_proof_submitted'
    GROUP BY user_id
)
SELECT
    f.city_tier,
    COUNT(*) AS rejected_first_time,
    ROUND(100.0 * COUNT(*) FILTER (WHERE r.address_submissions > 1) / COUNT(*), 1) AS pct_resubmitted,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.kyc_approved) / NULLIF(COUNT(*) FILTER (WHERE r.address_submissions > 1), 0), 1)
        AS pct_approved_after_resubmit
FROM first_rejected f
LEFT JOIN resubmits r USING (user_id)
GROUP BY f.city_tier
ORDER BY f.city_tier;
