"""Export the tables behind the dashboard as CSVs for Metabase (see metabase/README.md)."""
from pathlib import Path

from sql_runner import connect, run_query

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "metabase" / "csv"

TABLES = {
    # one row per installed user, all filter columns + funnel flags
    "tw_user_funnel": """
        SELECT user_id, channel, city_tier, age_band, device_os, install_month, signup_month,
               signed_up, kyc_started_logged, kyc_started_reached, kyc_approved, bank_linked,
               funded, traded, first_deposit_usd,
               sip_created_ts IS NOT NULL AND sip_created_ts <= signup_ts + INTERVAL 30 DAY AS sip_30d
        FROM user_funnel
    """,
    "tw_trade_months": "SELECT user_id, trade_month, month_offset FROM user_trade_months",
    "tw_spend_monthly": """
        SELECT DATE_TRUNC('month', date)::DATE AS month, channel, campaign,
               SUM(spend_inr) AS spend_inr, SUM(impressions) AS impressions, SUM(clicks) AS clicks
        FROM marketing_spend GROUP BY ALL ORDER BY 1, 2, 3
    """,
}
NAMED = {
    "tw_channel_economics": ("05_channel_economics.sql", "channel_economics"),
    "tw_cohort_matrix": ("04_cohorts.sql", "cohort_matrix"),
    "tw_daily_kyc_events": ("01_data_quality.sql", "daily_kyc_events_by_platform"),
    "tw_tracking_gap": ("01_data_quality.sql", "tracking_gap"),
}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    con = connect()
    for name, sql in TABLES.items():
        df = con.execute(sql).df()
        df.to_csv(OUT / f"{name}.csv", index=False)
        print(f"{name:22s} {len(df):>7,d} rows")
    for name, (file, query) in NAMED.items():
        df = run_query(con, file, query)
        df.to_csv(OUT / f"{name}.csv", index=False)
        print(f"{name:22s} {len(df):>7,d} rows")


if __name__ == "__main__":
    main()
