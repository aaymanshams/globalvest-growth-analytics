"""Load data/raw/*.csv into data/tideway.duckdb and build the cleaned views (sql/00_views.sql)."""
from pathlib import Path

import duckdb

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "raw"
DB = ROOT / "data" / "tideway.duckdb"

SCHEMAS = {
    "users": {"user_id": "VARCHAR", "signup_ts": "TIMESTAMP", "city": "VARCHAR", "city_tier": "VARCHAR",
              "age_band": "VARCHAR", "device_os": "VARCHAR", "acquisition_channel": "VARCHAR",
              "utm_source": "VARCHAR", "utm_medium": "VARCHAR", "utm_campaign": "VARCHAR",
              "referral_code_used": "VARCHAR"},
    "events": {"event_id": "BIGINT", "user_id": "VARCHAR", "event_name": "VARCHAR", "event_ts": "TIMESTAMP",
               "platform": "VARCHAR", "properties": "JSON"},
    "deposits": {"deposit_id": "BIGINT", "user_id": "VARCHAR", "deposit_ts": "TIMESTAMP",
                 "amount_inr": "DOUBLE", "amount_usd": "DOUBLE", "usd_inr_rate": "DOUBLE"},
    "trades": {"trade_id": "BIGINT", "user_id": "VARCHAR", "trade_ts": "TIMESTAMP", "ticker": "VARCHAR",
               "asset_type": "VARCHAR", "side": "VARCHAR", "amount_usd": "DOUBLE"},
    "marketing_spend": {"date": "DATE", "channel": "VARCHAR", "campaign": "VARCHAR", "spend_inr": "DOUBLE",
                        "impressions": "BIGINT", "clicks": "BIGINT"},
    "usd_inr_daily": {"date": "DATE", "rate": "DOUBLE"},
    "touchpoints": {"user_id": "VARCHAR", "touch_ts": "TIMESTAMP", "channel": "VARCHAR"},
}


def build(db_path=DB):
    db_path.unlink(missing_ok=True)
    con = duckdb.connect(str(db_path))
    for table, cols in SCHEMAS.items():
        col_sql = ", ".join(f"'{c}': '{t}'" for c, t in cols.items())
        con.execute(f"""
            CREATE TABLE {table} AS
            SELECT * FROM read_csv('{RAW / (table + '.csv')}', header = true, columns = {{{col_sql}}},
                                   nullstr = '', quote = '"', escape = '"')
        """)
        n = con.execute(f"SELECT count(*) FROM {table}").fetchone()[0]
        print(f"loaded {table:16s} {n:>9,d}")
    con.execute((ROOT / "sql" / "00_views.sql").read_text())
    con.close()
    print(f"wrote {db_path}")


if __name__ == "__main__":
    build()
