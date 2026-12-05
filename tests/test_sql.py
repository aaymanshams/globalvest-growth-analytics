"""Sanity checks on the SQL outputs, run against data/tideway.duckdb."""
import pandas as pd

from sql_runner import SQL_DIR, run_file, run_query


def test_events_clean_has_no_duplicates(con):
    n_dupes = con.execute("""
        SELECT COUNT(*) FROM (
            SELECT user_id, event_name, event_ts FROM events_clean GROUP BY ALL HAVING COUNT(*) > 1)
    """).fetchone()[0]
    assert n_dupes == 0


def test_funnel_steps_never_increase(con):
    f = run_query(con, "02_funnel.sql", "funnel_by_segment")
    for (_, _), g in f.groupby(["dimension", "segment"]):
        users = g.sort_values("step_order").users.tolist()
        assert len(users) == 7
        assert all(a >= b for a, b in zip(users, users[1:])), users


def test_funnel_rates_are_percentages(con):
    f = run_query(con, "02_funnel.sql", "funnel_by_segment")
    assert f.step_conversion_pct.dropna().between(0, 100).all()
    assert f.overall_conversion_pct.between(0, 100).all()
    assert (f.median_hours_from_prev.dropna() >= 0).all()


def test_kyc_rates(con):
    k = run_query(con, "03_kyc_dropoff.sql", "kyc_steps_by_tier").set_index("city_tier")
    assert k.pct_approved_of_decided.between(0, 100).all()
    # tier-3 approval is the lowest (planted pattern)
    assert k.pct_approved_of_decided.idxmin() == "Tier 3"
    share = run_query(con, "03_kyc_dropoff.sql", "rejection_reasons_by_tier").groupby("city_tier").pct_of_tier_rejections.sum()
    assert ((share - 100).abs() < 0.5).all()


def test_cohort_matrix_shape(con):
    cm = run_query(con, "04_cohorts.sql", "cohort_matrix")
    assert len(cm) == 12
    assert cm.pct_funded.between(0, 100).all()
    m = cm[["m1", "m2", "m3", "m4", "m5", "m6"]]
    assert m.stack().dropna().between(0, 100).all()
    # Dec cohort has no observed months, Jan cohort has all six
    assert m.iloc[-1].isna().all() and m.iloc[0].notna().all()
    assert m.notna().sum().sum() == 11 + 10 + 9 + 8 + 7 + 6


def test_channel_economics(con):
    e = run_query(con, "05_channel_economics.sql", "channel_economics").set_index("channel")
    paid = e[e.spend_inr.notna()]
    assert len(paid) == 5
    assert (paid.cac_inr > 0).all() and (paid.ltv_to_cac > 0).all()
    assert (paid.cost_per_signup_inr < paid.cac_inr).all()
    assert e.loc[["organic_search", "app_store_organic"], "cac_inr"].isna().all()
    funded = con.execute("SELECT COUNT(*) FROM user_funnel WHERE funded").fetchone()[0]
    assert e.funded.sum() == funded


def test_attribution_conserves_users(con):
    a = run_query(con, "06_attribution.sql", "first_vs_last_touch")
    assert a.funded_first_touch.sum() == a.funded_last_touch.sum()


def test_tracking_gap_is_detected(con):
    gap = run_query(con, "01_data_quality.sql", "tracking_gap")
    assert len(gap) == 1
    g = gap.iloc[0]
    assert g.platform == "android"
    assert 18 <= g.days <= 24
    assert pd.Timestamp(g.gap_start).month == 8


def test_fx_relationship_is_negative(con):
    c = run_query(con, "08_fx_impact.sql", "fx_correlation")
    assert c.pearson_r.iloc[0] < 0


def test_sip_users_retain_better(con):
    s = run_query(con, "09_sip_effect.sql", "sip_retention_summary").set_index("user_group")
    assert s.loc["SIP in first 30 days", "pct_retained_m3"] > s.loc["No SIP in first 30 days", "pct_retained_m3"]


def test_every_sql_file_runs(con):
    files = sorted(p.name for p in SQL_DIR.glob("0[1-9]_*.sql"))
    assert len(files) == 9
    for name in files:
        results = run_file(con, name)
        assert results and all(len(df) > 0 for df in results.values()), name
