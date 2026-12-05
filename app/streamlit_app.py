"""Tideway growth dashboard (SIMULATED data). Run: streamlit run app/streamlit_app.py"""
import sys
from pathlib import Path

import numpy as np
import pandas as pd
import plotly.graph_objects as go
import streamlit as st

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "pipeline"))
import chart_style as cs  # noqa: E402
from sql_runner import connect, run_query  # noqa: E402

LTV_RATE = 0.01  # 0.5% FX markup + 1%/yr fee for 6 months, see sql/05_channel_economics.sql
STEPS = ["Installs", "Signups", "KYC started", "KYC approved", "Bank linked", "First deposit", "First trade"]

st.set_page_config(page_title="Tideway Growth Dashboard", layout="wide")


@st.cache_data
def load():
    con = connect(ROOT / "data" / "tideway.duckdb")
    uf = con.execute("""
        SELECT uf.*, COALESCE(d6.dep6_inr, 0) AS dep6_inr
        FROM user_funnel uf
        LEFT JOIN (
            SELECT d.user_id, SUM(d.amount_inr) AS dep6_inr
            FROM deposits d JOIN user_funnel u USING (user_id)
            WHERE d.deposit_ts < u.signup_ts + INTERVAL 6 MONTH
            GROUP BY d.user_id
        ) d6 USING (user_id)
    """).df()
    spend = con.execute("""
        SELECT DATE_TRUNC('month', date)::DATE AS month, channel, SUM(spend_inr) AS spend_inr
        FROM marketing_spend GROUP BY ALL
    """).df()
    trade_months = con.execute("SELECT user_id, month_offset FROM user_trade_months").df()
    econ = run_query(con, "05_channel_economics.sql", "channel_economics")
    daily = run_query(con, "01_data_quality.sql", "daily_kyc_events_by_platform")
    gap = run_query(con, "01_data_quality.sql", "tracking_gap")
    dupes = run_query(con, "01_data_quality.sql", "duplicate_events")
    order = run_query(con, "01_data_quality.sql", "out_of_order_events")
    con.close()
    for df, col in [(uf, "install_month"), (uf, "signup_month"), (spend, "month")]:
        df[col] = pd.to_datetime(df[col])
    daily["event_date"] = pd.to_datetime(daily["event_date"])
    return uf, spend, trade_months, econ, daily, gap, dupes, order


uf, spend, trade_months, econ, daily, gap, dupes, order = load()

# ---------------- filters
st.title("Tideway growth dashboard")
st.caption("SIMULATED data for a fictional app, Jan-Dec 2025. Month = install month.")

months = sorted(uf.install_month.dt.strftime("%Y-%m").unique())
f1, f2, f3, f4 = st.columns([2, 3, 2, 2])
month_range = f1.select_slider("Install month", options=months, value=(months[0], months[-1]))
channels = f2.multiselect("Channel", cs.CHANNEL_ORDER, placeholder="All channels")
tiers = f3.multiselect("City tier", ["Tier 1", "Tier 2", "Tier 3"], placeholder="All tiers")
oses = f4.multiselect("Device OS", ["android", "ios"], placeholder="All")

m0, m1 = pd.Timestamp(month_range[0] + "-01"), pd.Timestamp(month_range[1] + "-01")
mask = uf.install_month.between(m0, m1)
if channels:
    mask &= uf.channel.isin(channels)
if tiers:
    mask &= uf.city_tier.isin(tiers)
if oses:
    mask &= uf.device_os.isin(oses)
f = uf[mask]
sel_channels = channels or cs.CHANNEL_ORDER

# ---------------- KPI tiles
signups = int(f.signed_up.sum())
kyc_started = int(f.kyc_started_reached.sum())
approved = int(f.kyc_approved.sum())
funded = int(f.funded.sum())

sp = spend[spend.month.between(m0, m1) & spend.channel.isin(sel_channels)].spend_inr.sum()
funded_paid = int(f[f.channel.isin(spend.channel.unique())].funded.sum())
cac = sp / funded_paid if funded_paid and sp else np.nan

# LTV:CAC on Jan-Jun installs only (the ones with 6 months of data), paid channels
h1 = uf[(uf.install_month < "2025-07-01") & uf.channel.isin(sel_channels) & uf.channel.isin(spend.channel.unique())]
if tiers:
    h1 = h1[h1.city_tier.isin(tiers)]
if oses:
    h1 = h1[h1.device_os.isin(oses)]
h1_funded = h1[h1.funded]
h1_spend = spend[(spend.month < "2025-07-01") & spend.channel.isin(h1.channel.unique())].spend_inr.sum()
ltv = h1_funded.dep6_inr.mean() * LTV_RATE if len(h1_funded) else np.nan
cac_h1 = h1_spend / len(h1_funded) if len(h1_funded) else np.nan
ltv_cac = ltv / cac_h1 if cac_h1 else np.nan

k = st.columns(5)
k[0].metric("Signups", f"{signups:,}")
k[1].metric("KYC approval rate", f"{approved / kyc_started:.1%}" if kyc_started else "-",
            help="Users approved / users who started KYC")
k[2].metric("Funded users", f"{funded:,}", help=f"{funded / signups:.1%} of signups" if signups else None)
k[3].metric("CAC (INR)", "-" if np.isnan(cac) else f"{cac:,.0f}",
            help="Paid spend in the selected months and channels / funded users from paid channels. "
                 "Spend is not split by city tier or OS.")
k[4].metric("6-month LTV : CAC", "-" if np.isnan(ltv_cac) else f"{ltv_cac:.2f}",
            help="Jan-Jun installs from paid channels; LTV = 1% of deposits in the first 6 months. "
                 "Ignores the month filter.")
if tiers or oses:
    st.caption("CAC and LTV:CAC use total channel spend, which is not broken down by city tier or OS.")

# ---------------- funnel
st.subheader("Funnel")
c1, c2 = st.columns([3, 2])
raw = c2.toggle("Count KYC started from raw events only",
                help="Shows what the funnel looks like if you trust kyc_started events, "
                     "including the Android tracking gap in August.")
counts = [len(f), signups, int(f.kyc_started_logged.sum()) if raw else kyc_started, approved,
          int(f.bank_linked.sum()), funded, int(f.traded.sum())]
fig = go.Figure(go.Funnel(y=STEPS, x=counts, texttemplate="%{value:,}<br>%{percentPrevious:.0%} of previous",
                          marker={"color": cs.SLOTS[0]}, connector={"line": {"color": cs.GRID}}))
fig.update_layout(height=380, margin=dict(l=10, r=10, t=10, b=10), plot_bgcolor="white")
c1.plotly_chart(fig, use_container_width=True)

dim = c2.selectbox("Break down by", ["channel", "city_tier", "device_os"])
g = f.groupby(dim)
bd = pd.DataFrame({
    "signups": g.signed_up.sum(),
    "signup -> KYC start %": 100 * g.kyc_started_reached.sum() / g.signed_up.sum(),
    "KYC start -> approved %": 100 * g.kyc_approved.sum() / g.kyc_started_reached.sum(),
    "approved -> funded %": 100 * g.funded.sum() / g.kyc_approved.sum(),
    "signup -> funded %": 100 * g.funded.sum() / g.signed_up.sum(),
}).sort_values("signup -> funded %", ascending=False)
c2.dataframe(bd.style.format({"signups": "{:,.0f}"} | {c: "{:.1f}" for c in bd.columns[1:]}),
             use_container_width=True)

# ---------------- cohort heatmap
st.subheader("Cohort retention")
st.caption("% of funded users in each signup cohort who traded in month k after signup. "
           "Uses the channel, tier and OS filters.")
cf = f[f.signed_up & f.funded]
cohort_sizes = cf.groupby("signup_month").size()
act = trade_months[trade_months.user_id.isin(cf.user_id)].merge(cf[["user_id", "signup_month"]], on="user_id")
act = act[act.month_offset.between(1, 6)].groupby(["signup_month", "month_offset"]).user_id.nunique().unstack()
mat = act.reindex(index=cohort_sizes.index, columns=range(1, 7)).fillna(0).div(cohort_sizes, axis=0) * 100
for cm_ in mat.index:  # months not observed yet
    for kk in mat.columns:
        if cm_ + pd.DateOffset(months=kk) > pd.Timestamp("2025-12-01"):
            mat.loc[cm_, kk] = np.nan
labels = [f"{m:%b %Y} (n={n:,})" for m, n in cohort_sizes.items()]
heat = go.Figure(go.Heatmap(
    z=mat.values, x=[f"Month {kk}" for kk in mat.columns], y=labels,
    colorscale=[[i / (len(cs.BLUES) - 1), c] for i, c in enumerate(cs.BLUES)], zmin=0, zmax=100,
    texttemplate="%{text}", hovertemplate="%{y}<br>%{x}: %{z:.1f}%<extra></extra>",
    colorbar=dict(title="%", ticksuffix="%")))
heat.update_traces(text=[[("" if np.isnan(v) else f"{v:.0f}") for v in row] for row in mat.values])
heat.update_yaxes(autorange="reversed")
heat.update_layout(height=430, margin=dict(l=10, r=10, t=10, b=10), plot_bgcolor="white")
st.plotly_chart(heat, use_container_width=True)

# ---------------- channel economics
st.subheader("Channel economics")
st.caption("Full year, not affected by filters. LTV is a 6-month proxy (1% of deposits) for Jan-Jun installs; "
           "LTV:CAC uses Jan-Jun CAC. Organic channels have no spend.")
cols = {"spend_inr": "{:,.0f}", "signups": "{:,.0f}", "funded": "{:,.0f}", "cost_per_signup_inr": "{:,.0f}",
        "funding_rate_pct": "{:.1f}", "cac_inr": "{:,.0f}", "avg_first_deposit_usd": "{:,.0f}", "roas": "{:.2f}",
        "ltv_6m_inr": "{:,.0f}", "ltv_to_cac": "{:.2f}"}
show = econ.set_index("channel")[list(cols)].astype(float)
show = show.apply(lambda col: col.map(lambda v: "n/a" if pd.isna(v) else cols[col.name].format(v)))
st.table(show)

# ---------------- data quality
st.subheader("Data quality")
d1, d2 = st.columns([2, 1])
dq = go.Figure()
for plat in ["android", "ios"]:
    s = daily[daily.platform == plat].set_index("event_date").kyc_started_per_pan.rolling(3, min_periods=1).mean()
    dq.add_trace(go.Scatter(x=s.index, y=s.values, name=plat, mode="lines",
                            line=dict(color=cs.OS_COLORS[plat], width=2),
                            hovertemplate="%{x|%d %b}: %{y:.2f}<extra>" + plat + "</extra>"))
for _, gr in gap.iterrows():
    dq.add_vrect(x0=gr.gap_start, x1=pd.Timestamp(gr.gap_end) + pd.Timedelta(days=1),
                 fillcolor=cs.HIGHLIGHT, opacity=0.12, line_width=0,
                 annotation_text=f"{gr.platform}: no kyc_started", annotation_position="top right")
dq.update_layout(height=320, margin=dict(l=10, r=10, t=30, b=10), plot_bgcolor="white",
                 title=dict(text="kyc_started events per pan_submitted (3-day avg)", font=dict(size=14)),
                 yaxis=dict(range=[0, 1.5], gridcolor=cs.GRID), xaxis=dict(gridcolor=cs.GRID),
                 legend=dict(orientation="h", y=-0.15), hovermode="x unified")
d1.plotly_chart(dq, use_container_width=True)
with d2:
    for _, gr in gap.iterrows():
        st.error(f"Tracking gap: {gr.platform} sent no kyc_started from {gr.gap_start:%d %b} to "
                 f"{gr.gap_end:%d %b %Y} ({gr.days} days, about {gr.est_missing_kyc_started:,.0f} events missing).")
    checks = pd.concat([dupes.rename(columns={"issue": "check", "extra_rows": "rows"}),
                        order.rename(columns={"check_name": "check", "n_users": "rows"})])
    checks["rows"] = checks["rows"].map(lambda v: f"{int(v):,}")
    st.table(checks.set_index("check"))
