"""Checks on the generator output, using a small run so the tests are quick."""
import pandas as pd
import pytest

from generate_data import ANDROID_GAP, CHANNELS, Sim

N = 4000


@pytest.fixture(scope="module")
def frames():
    sim = Sim(N, seed=7)
    sim.run()
    return dict(zip(["users", "events", "deposits", "trades", "spend", "fx", "touches"], sim.frames()))


def test_same_seed_same_output():
    a, b = Sim(500, seed=1), Sim(500, seed=1)
    a.run()
    b.run()
    for x, y in zip(a.frames(), b.frames()):
        pd.testing.assert_frame_equal(x, y)


def test_user_table(frames):
    u = frames["users"]
    assert len(u) == N
    assert u.user_id.is_unique
    assert set(u.acquisition_channel) == set(CHANNELS)
    assert set(u.city_tier) == {"Tier 1", "Tier 2", "Tier 3"}
    assert set(u.device_os) == {"android", "ios"}
    s = u.signup_ts.dropna()
    assert s.min() >= pd.Timestamp("2025-01-01") and s.max() < pd.Timestamp("2026-01-01")
    assert 0.75 < u.signup_ts.notna().mean() < 0.92


def test_some_null_utms_and_referral_codes(frames):
    u = frames["users"]
    paid = u[u.acquisition_channel.isin(["google_ads", "meta_ads"])]
    assert 0.01 < paid.utm_source.isna().mean() < 0.10
    assert u.loc[u.acquisition_channel != "referral", "referral_code_used"].isna().all()


def test_events(frames):
    e = frames["events"]
    assert e.event_ts.min() >= pd.Timestamp("2025-01-01") and e.event_ts.max() < pd.Timestamp("2026-01-01")
    # planted noise: duplicates and orphans exist
    assert e.event_id.duplicated().any()
    assert e.duplicated(["user_id", "event_name", "event_ts"]).sum() > e.event_id.duplicated().sum()
    assert (~e.user_id.isin(frames["users"].user_id)).sum() > 0


def test_android_tracking_gap(frames):
    e = frames["events"]
    e = e[e.user_id.isin(frames["users"].user_id)]  # QA-device orphans send random events
    start, end = (pd.to_datetime(t, unit="s") for t in ANDROID_GAP)
    in_gap = e.event_ts.between(start, end, inclusive="left")
    ks = e.event_name == "kyc_started"
    assert (ks & in_gap & (e.platform == "android")).sum() == 0
    assert (ks & in_gap & (e.platform == "ios")).sum() > 0


def test_deposits_and_trades(frames):
    d, t, u = frames["deposits"], frames["trades"], frames["users"]
    assert d.deposit_id.is_unique and t.trade_id.is_unique
    assert (d.amount_inr >= 1000).all()
    assert ((d.amount_inr / d.usd_inr_rate - d.amount_usd).abs() < 0.02).all()
    assert d.user_id.isin(u.user_id).all() and t.user_id.isin(u.user_id).all()
    assert set(t.asset_type) <= {"stock", "etf"} and set(t.side) <= {"buy", "sell"}


def test_fx_and_spend(frames):
    fx, sp = frames["fx"], frames["spend"]
    assert len(fx) == 365
    assert fx.rate.between(80, 88).all()
    assert (sp.spend_inr > 0).all()
    assert set(sp.channel) == {c for c, p in CHANNELS.items() if p["cpi"] > 0}
