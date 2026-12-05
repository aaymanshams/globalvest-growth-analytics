-- 05_channel_economics.sql
-- CAC, cost per signup, funding rate, first deposit, ROAS and a 6-month LTV proxy.
--
-- Revenue assumptions (no real revenue data in this project):
--   FX markup of 0.5% on every deposit, plus 1% a year on deposited money.
--   Over 6 months that is 0.5% + 0.5% = 1.0% of deposits made in those 6 months
--   (assumes money stays invested for the window).
-- CAC = spend / users who made a first deposit, by install period.
-- LTV:CAC uses users installed Jan-Jun 2025 only, because they are the only
-- ones with a full 6 months of data. Organic channels have no spend.

-- name: channel_economics
WITH params AS (
    SELECT 0.005 AS fx_markup, 0.01 AS annual_fee, 6 AS ltv_months
),
spend AS (
    SELECT
        channel,
        SUM(spend_inr)                                            AS spend_2025,
        SUM(spend_inr) FILTER (WHERE date < DATE '2025-07-01')    AS spend_h1,
        SUM(impressions) AS impressions,
        SUM(clicks)      AS clicks
    FROM marketing_spend
    GROUP BY channel
),
users_agg AS (
    SELECT
        channel,
        COUNT(*)                                     AS installs,
        COUNT(*) FILTER (WHERE signed_up)            AS signups,
        COUNT(*) FILTER (WHERE funded)               AS funded,
        COUNT(*) FILTER (WHERE funded AND install_month < DATE '2025-07-01') AS funded_h1,
        AVG(first_deposit_usd)                       AS avg_first_deposit_usd,
        MEDIAN(first_deposit_usd)                    AS median_first_deposit_usd
    FROM user_funnel
    GROUP BY channel
),
deposits_2025 AS (
    SELECT uf.channel, SUM(d.amount_inr) AS deposits_inr
    FROM deposits d JOIN user_funnel uf USING (user_id)
    GROUP BY uf.channel
),
ltv AS (
    -- deposits within 6 months of signup, H1 cohorts
    SELECT
        uf.channel,
        SUM(d.amount_inr) / COUNT(DISTINCT uf.user_id) AS deposits_6m_per_funded_inr
    FROM user_funnel uf
    JOIN deposits d
      ON d.user_id = uf.user_id
     AND d.deposit_ts < uf.signup_ts + TO_MONTHS((SELECT ltv_months FROM params))
    WHERE uf.install_month < DATE '2025-07-01'
    GROUP BY uf.channel
)
SELECT
    u.channel,
    ROUND(s.spend_2025)                                  AS spend_inr,
    u.installs,
    u.signups,
    u.funded,
    ROUND(s.spend_2025 / u.signups)                      AS cost_per_signup_inr,
    ROUND(100.0 * u.funded / u.signups, 1)               AS funding_rate_pct,
    ROUND(s.spend_2025 / u.funded)                       AS cac_inr,
    ROUND(u.avg_first_deposit_usd, 0)                    AS avg_first_deposit_usd,
    ROUND(u.median_first_deposit_usd, 0)                 AS median_first_deposit_usd,
    ROUND(d.deposits_inr * (p.fx_markup + p.annual_fee / 2) / s.spend_2025, 2) AS roas,
    ROUND(l.deposits_6m_per_funded_inr * (p.fx_markup + p.annual_fee * p.ltv_months / 12)) AS ltv_6m_inr,
    ROUND(s.spend_h1 / u.funded_h1)                      AS cac_h1_inr,
    ROUND(l.deposits_6m_per_funded_inr * (p.fx_markup + p.annual_fee * p.ltv_months / 12)
          / (s.spend_h1 / u.funded_h1), 2)               AS ltv_to_cac
FROM users_agg u
CROSS JOIN params p
LEFT JOIN spend s         USING (channel)
LEFT JOIN deposits_2025 d USING (channel)
LEFT JOIN ltv l           USING (channel)
ORDER BY ltv_to_cac DESC NULLS LAST, u.channel;

-- name: channel_monthly
-- Spend, signups and CAC by install month, to see whether a channel is
-- getting cheaper or more expensive as budget grows.
WITH spend AS (
    SELECT DATE_TRUNC('month', date)::DATE AS month, channel, SUM(spend_inr) AS spend_inr
    FROM marketing_spend
    GROUP BY ALL
),
users_m AS (
    SELECT install_month AS month, channel,
           COUNT(*) FILTER (WHERE signed_up) AS signups,
           COUNT(*) FILTER (WHERE funded)    AS funded
    FROM user_funnel
    GROUP BY ALL
)
SELECT
    u.month,
    u.channel,
    ROUND(s.spend_inr) AS spend_inr,
    u.signups,
    u.funded,
    ROUND(s.spend_inr / NULLIF(u.funded, 0)) AS cac_inr,
    ROUND(100.0 * u.funded / u.signups, 1)   AS funding_rate_pct
FROM users_m u
LEFT JOIN spend s USING (month, channel)
ORDER BY u.month, u.channel;

-- name: campaign_economics
-- Campaign-level CAC. Users with a null utm_campaign cannot be matched to a
-- campaign, so funded counts here are a few percent lower than by channel.
WITH spend AS (
    SELECT channel, campaign, SUM(spend_inr) AS spend_inr
    FROM marketing_spend GROUP BY ALL
),
funded AS (
    SELECT u.acquisition_channel AS channel, u.utm_campaign AS campaign,
           COUNT(*) FILTER (WHERE uf.signed_up) AS signups,
           COUNT(*) FILTER (WHERE uf.funded)    AS funded
    FROM users u JOIN user_funnel uf USING (user_id)
    WHERE u.utm_campaign IS NOT NULL
    GROUP BY ALL
)
SELECT
    s.channel, s.campaign,
    ROUND(s.spend_inr) AS spend_inr,
    f.signups, f.funded,
    ROUND(s.spend_inr / f.signups) AS cost_per_signup_inr,
    ROUND(s.spend_inr / NULLIF(f.funded, 0)) AS cac_inr
FROM spend s
LEFT JOIN funded f USING (channel, campaign)
ORDER BY s.channel, cac_inr;
