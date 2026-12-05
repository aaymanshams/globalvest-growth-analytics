# Rebuilding the dashboard in Metabase

`make metabase` (or `python pipeline/export_metabase.py`) writes these CSVs to `metabase/csv/`:

| File | Grain | Used for |
|---|---|---|
| tw_user_funnel.csv | one row per installed user | KPI tiles, funnel, filters |
| tw_trade_months.csv | user x month with a trade | cohort heatmap |
| tw_spend_monthly.csv | month x channel x campaign | CAC |
| tw_channel_economics.csv | channel | economics table (pre-computed by `sql/05`) |
| tw_cohort_matrix.csv | signup month | static cohort table (pre-computed by `sql/04`) |
| tw_daily_kyc_events.csv | day x platform | data-quality chart |
| tw_tracking_gap.csv | detected gap | data-quality callout |

Metabase cannot read the DuckDB file without a community driver, so the simplest route is
**Admin > Settings > Uploads**, enable CSV uploads to a Postgres (or MySQL) database, then upload
each file from **+ New > Upload CSV**. Metabase names the tables after the files.

## Filters (dashboard level)

Create four dashboard filters and wire them to the cards that use `tw_user_funnel`:

| Filter | Type | Column |
|---|---|---|
| Install month | Date (month and year) | install_month |
| Channel | Text, dropdown | channel |
| City tier | Text, dropdown | city_tier |
| Device OS | Text, dropdown | device_os |

The SQL cards below use Metabase field filters (`{{...}}` with type "Field Filter"), so the
same dashboard filters work on them. Syntax below is Postgres.

## Cards

**1. Signups (Number)**
```sql
SELECT COUNT(*) FILTER (WHERE signed_up) AS signups
FROM tw_user_funnel
WHERE 1 = 1 [[AND {{install_month}}]] [[AND {{channel}}]] [[AND {{city_tier}}]] [[AND {{device_os}}]]
```

**2. KYC approval rate (Number, %)** - approved / started KYC
```sql
SELECT 1.0 * COUNT(*) FILTER (WHERE kyc_approved) / NULLIF(COUNT(*) FILTER (WHERE kyc_started_reached), 0)
FROM tw_user_funnel
WHERE 1 = 1 [[AND {{install_month}}]] [[AND {{channel}}]] [[AND {{city_tier}}]] [[AND {{device_os}}]]
```

**3. Funded users (Number)** - same as card 1 with `FILTER (WHERE funded)`.

**4. CAC (Number, INR)** - spend is only available by month and channel, so wire only those two filters.
```sql
WITH s AS (
  SELECT SUM(spend_inr) AS spend FROM tw_spend_monthly
  WHERE 1 = 1 [[AND {{spend_month}}]] [[AND {{spend_channel}}]]
), f AS (
  SELECT COUNT(*) AS funded FROM tw_user_funnel
  WHERE funded AND channel IN (SELECT DISTINCT channel FROM tw_spend_monthly)
  [[AND {{install_month}}]] [[AND {{channel}}]]
)
SELECT spend / NULLIF(funded, 0) AS cac_inr FROM s, f
```

**5. LTV:CAC by channel (Table or Bar)** - from the pre-computed table:
```sql
SELECT channel, cac_inr, ltv_6m_inr, ltv_to_cac FROM tw_channel_economics
WHERE ltv_to_cac IS NOT NULL ORDER BY ltv_to_cac DESC
```

**6. Funnel (Funnel chart)**
```sql
SELECT step, users FROM (
  SELECT 1 AS n, 'Installs' AS step, COUNT(*) AS users FROM tw_user_funnel WHERE 1 = 1 [[AND {{install_month}}]] [[AND {{channel}}]] [[AND {{city_tier}}]] [[AND {{device_os}}]]
  UNION ALL SELECT 2, 'Signups', COUNT(*) FILTER (WHERE signed_up) FROM tw_user_funnel WHERE 1 = 1 [[AND {{install_month}}]] [[AND {{channel}}]] [[AND {{city_tier}}]] [[AND {{device_os}}]]
  UNION ALL SELECT 3, 'KYC started', COUNT(*) FILTER (WHERE kyc_started_reached) FROM tw_user_funnel WHERE 1 = 1 [[AND {{install_month}}]] [[AND {{channel}}]] [[AND {{city_tier}}]] [[AND {{device_os}}]]
  UNION ALL SELECT 4, 'KYC approved', COUNT(*) FILTER (WHERE kyc_approved) FROM tw_user_funnel WHERE 1 = 1 [[AND {{install_month}}]] [[AND {{channel}}]] [[AND {{city_tier}}]] [[AND {{device_os}}]]
  UNION ALL SELECT 5, 'Bank linked', COUNT(*) FILTER (WHERE bank_linked) FROM tw_user_funnel WHERE 1 = 1 [[AND {{install_month}}]] [[AND {{channel}}]] [[AND {{city_tier}}]] [[AND {{device_os}}]]
  UNION ALL SELECT 6, 'First deposit', COUNT(*) FILTER (WHERE funded) FROM tw_user_funnel WHERE 1 = 1 [[AND {{install_month}}]] [[AND {{channel}}]] [[AND {{city_tier}}]] [[AND {{device_os}}]]
  UNION ALL SELECT 7, 'First trade', COUNT(*) FILTER (WHERE traded) FROM tw_user_funnel WHERE 1 = 1 [[AND {{install_month}}]] [[AND {{channel}}]] [[AND {{city_tier}}]] [[AND {{device_os}}]]
) x ORDER BY n
```

**7. Cohort heatmap (Pivot table, conditional formatting on the value)**
```sql
WITH c AS (
  SELECT signup_month, COUNT(*) AS funded FROM tw_user_funnel
  WHERE funded [[AND {{channel}}]] [[AND {{city_tier}}]] [[AND {{device_os}}]]
  GROUP BY 1
)
SELECT u.signup_month, t.month_offset,
       ROUND(100.0 * COUNT(DISTINCT t.user_id) / MAX(c.funded), 1) AS pct_active
FROM tw_trade_months t
JOIN tw_user_funnel u ON u.user_id = t.user_id
JOIN c ON c.signup_month = u.signup_month
WHERE u.funded AND t.month_offset BETWEEN 1 AND 6
  [[AND {{channel}}]] [[AND {{city_tier}}]] [[AND {{device_os}}]]
GROUP BY 1, 2
```
Pivot with signup_month as rows and month_offset as columns. Use a single-hue (blue) color range.

**8. Channel economics (Table)** - `SELECT * FROM tw_channel_economics`.

**9. Tracking gap (Line chart)**
```sql
SELECT event_date, platform, kyc_started_per_pan FROM tw_daily_kyc_events ORDER BY 1
```
Series = platform. Add a text card next to it with the row from `tw_tracking_gap`.

**10. Raw vs corrected KYC started (Bar, by install month)** - shows what the bug did to the funnel:
```sql
SELECT install_month, device_os,
       ROUND(100.0 * AVG(CASE WHEN kyc_started_logged THEN 1 ELSE 0 END), 1)  AS pct_logged,
       ROUND(100.0 * AVG(CASE WHEN kyc_started_reached THEN 1 ELSE 0 END), 1) AS pct_reached
FROM tw_user_funnel WHERE signed_up GROUP BY 1, 2 ORDER BY 1, 2
```
