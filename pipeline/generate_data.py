"""Generate the SIMULATED Tideway dataset and write CSVs to data/raw/.

Usage: python pipeline/generate_data.py [--installs 60000]
Everything is driven by one seed, so the output is identical on every run.
"""
import argparse
import json
import string
from pathlib import Path

import numpy as np
import pandas as pd

SEED = 42
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data" / "raw"

START = pd.Timestamp("2025-01-01")
END = pd.Timestamp("2026-01-01")  # exclusive
DAY = 86400.0
START_S = START.timestamp()
END_S = END.timestamp()
N_DAYS = (END - START).days

# Android client stops sending kyc_started in this window (start inclusive, end exclusive)
ANDROID_GAP = (pd.Timestamp("2025-08-11").timestamp(), pd.Timestamp("2025-09-01").timestamp())

# signup, kyc_start, fund (given bank linked), median first deposit INR, sip prob,
# monthly survival, cost per install INR (0 = no spend)
CHANNELS = {
    "google_ads":         dict(share=0.21, signup=0.82, kyc=0.74, fund=0.58, dep=35000, sip=0.20, surv=0.80, cpi=300),
    "meta_ads":           dict(share=0.21, signup=0.80, kyc=0.70, fund=0.52, dep=28000, sip=0.18, surv=0.78, cpi=240),
    "youtube_influencer": dict(share=0.14, signup=0.88, kyc=0.62, fund=0.27, dep=12000, sip=0.10, surv=0.70, cpi=140),
    "referral":           dict(share=0.10, signup=0.86, kyc=0.85, fund=0.78, dep=45000, sip=0.32, surv=0.86, cpi=120),
    "organic_search":     dict(share=0.12, signup=0.84, kyc=0.76, fund=0.62, dep=40000, sip=0.22, surv=0.82, cpi=0),
    "partner_broker":     dict(share=0.07, signup=0.90, kyc=0.88, fund=0.70, dep=110000, sip=0.20, surv=0.84, cpi=450),
    "app_store_organic":  dict(share=0.15, signup=0.80, kyc=0.72, fund=0.55, dep=30000, sip=0.18, surv=0.78, cpi=0),
}

CAMPAIGNS = {
    "google_ads": [("gads_brand_search", 0.35), ("gads_generic_us_stocks", 0.40), ("gads_uac_android", 0.25)],
    "meta_ads": [("meta_lookalike_investors", 0.45), ("meta_retarget_installs", 0.20), ("meta_reels_creatives", 0.35)],
    "youtube_influencer": [("yt_finfluencer_hindi", 0.45), ("yt_finfluencer_english", 0.35), ("yt_shorts_collab", 0.20)],
    "partner_broker": [("partner_zenith", 0.6), ("partner_tradeup", 0.4)],
    "referral": [("referral_program", 1.0)],
}
CAMPAIGN_START = {"yt_shorts_collab": pd.Timestamp("2025-04-01").timestamp()}

UTM = {
    "google_ads": ("google", "cpc"),
    "meta_ads": (None, "paid_social"),  # source is facebook or instagram
    "youtube_influencer": ("youtube", "influencer"),
    "referral": ("referral", "app_invite"),
    "organic_search": ("google", "organic"),
    "partner_broker": (None, "partner"),  # source = partner name
    "app_store_organic": (None, "organic"),  # play_store / app_store by OS
}

CPM = {"google_ads": 180, "meta_ads": 120, "youtube_influencer": 90, "partner_broker": 60, "referral": 10}
CTR = {"google_ads": 0.035, "meta_ads": 0.012, "youtube_influencer": 0.008, "partner_broker": 0.02, "referral": 0.25}

CITIES = {
    "Tier 1": ["Mumbai", "Delhi", "Bengaluru", "Hyderabad", "Chennai", "Pune", "Kolkata", "Ahmedabad"],
    "Tier 2": ["Jaipur", "Lucknow", "Indore", "Surat", "Kochi", "Chandigarh", "Nagpur", "Coimbatore", "Bhopal", "Vadodara"],
    "Tier 3": ["Rajkot", "Ranchi", "Guwahati", "Dehradun", "Mysuru", "Jodhpur", "Raipur", "Varanasi", "Siliguri", "Udaipur"],
}
TIER_P = {"Tier 1": 0.50, "Tier 2": 0.31, "Tier 3": 0.19}
AGE_BANDS = ["18-24", "25-34", "35-44", "45+"]
AGE_P = [0.28, 0.45, 0.19, 0.08]

ADDRESS_P = {"Tier 1": 0.70, "Tier 2": 0.62, "Tier 3": 0.48}
APPROVE_P = {"Tier 1": 0.91, "Tier 2": 0.86, "Tier 3": 0.68}
BANK_P = {"Tier 1": 0.84, "Tier 2": 0.82, "Tier 3": 0.76}
TIER_FUND = {"Tier 1": 1.05, "Tier 2": 1.0, "Tier 3": 0.85}
TIER_DEP = {"Tier 1": 1.3, "Tier 2": 1.0, "Tier 3": 0.7}
AGE_FUND = {"18-24": 0.85, "25-34": 1.0, "35-44": 1.08, "45+": 1.05}
AGE_DEP = {"18-24": 0.55, "25-34": 1.0, "35-44": 1.5, "45+": 1.8}

REJECT_REASONS = ["address_mismatch", "blurry_document", "pan_name_mismatch", "expired_document", "aadhaar_not_linked"]
REJECT_P = {
    "Tier 1": [0.30, 0.22, 0.25, 0.13, 0.10],
    "Tier 2": [0.36, 0.24, 0.19, 0.11, 0.10],
    "Tier 3": [0.44, 0.27, 0.12, 0.08, 0.09],
}

ETFS = ["VOO", "QQQ", "SPY", "VTI", "SCHD", "VGT", "IVV"]
STYLES = {
    "etf": {"VOO": .28, "QQQ": .22, "VTI": .14, "SCHD": .12, "SPY": .08, "VGT": .05, "IVV": .03,
            "AAPL": .04, "MSFT": .04},
    "momentum": {"TSLA": .22, "NVDA": .22, "PLTR": .14, "AMD": .10, "COIN": .09, "META": .07,
                 "AAPL": .05, "QQQ": .06, "NFLX": .05},
    "bluechip": {"AAPL": .18, "MSFT": .18, "GOOGL": .12, "AMZN": .12, "NVDA": .10, "META": .08,
                 "JPM": .07, "BRK.B": .05, "VOO": .10},
}

FIRST_TOUCH_W = {"youtube_influencer": .34, "meta_ads": .26, "organic_search": .14, "google_ads": .08,
                 "referral": .08, "partner_broker": .04, "app_store_organic": .06}
MULTI_TOUCH_P = {"google_ads": .55, "app_store_organic": .50, "organic_search": .35, "meta_ads": .30,
                 "youtube_influencer": .20, "referral": .25, "partner_broker": .10}


def make_fx(rng):
    """Daily USD/INR: slow upward drift, small random walk, two short spikes."""
    days = pd.date_range(START - pd.Timedelta(days=45), END - pd.Timedelta(days=1), freq="D")
    n = len(days)
    trend = np.linspace(83.0, 85.3, n)
    walk = np.cumsum(rng.normal(0, 0.06, n))
    walk -= np.linspace(0, walk[-1], n)
    spikes = np.zeros(n)
    for center, height, width in [("2025-02-24", 1.6, 5), ("2025-09-17", 1.3, 4)]:
        c = (pd.Timestamp(center) - days[0]).days
        spikes += height * np.exp(-0.5 * ((np.arange(n) - c) / width) ** 2)
    rate = pd.Series(np.round(trend + walk + spikes, 4), index=days)
    trailing = rate.shift(1).rolling(30, min_periods=10).mean()
    dev_pct = ((rate / trailing - 1) * 100).fillna(0)
    return rate[rate.index >= START], dev_pct[dev_pct.index >= START]


def deposit_day_weights(dev_pct):
    """Relative chance a deposit lands on each day: FX moves and salary timing."""
    dev = dev_pct.values
    w_fx = np.where(dev > 0, np.exp(-0.9 * dev), np.minimum(np.exp(-0.25 * dev), 1.3))
    dom = dev_pct.index.day
    w_salary = np.where(dom <= 7, 1.45, np.where(dom >= 22, 0.9, 1.0))
    return w_fx * w_salary


def install_day_weights():
    days = pd.date_range(START, END - pd.Timedelta(days=1), freq="D")
    growth = np.linspace(1.0, 1.7, len(days))
    weekend = np.where(days.day_of_week >= 5, 1.15, 1.0)
    festive = np.where((days >= "2025-10-10") & (days <= "2025-10-31"), 1.3, 1.0)
    w = growth * weekend * festive
    return w / w.sum()


def channel_weights(month):
    """Influencer budget grows through the year, taken from google/meta."""
    w = {c: p["share"] for c, p in CHANNELS.items()}
    shift = 0.009 * month
    w["youtube_influencer"] += 2 * shift
    w["google_ads"] -= shift
    w["meta_ads"] -= shift
    names = list(w)
    p = np.array([w[c] for c in names])
    return names, p / p.sum()


class Sim:
    def __init__(self, n_installs, seed=SEED):
        self.rng = np.random.default_rng(seed)
        self.n = n_installs
        self.fx, self.fx_dev = make_fx(self.rng)
        self.dep_w = deposit_day_weights(self.fx_dev)
        self.dep_wmax = self.dep_w.max()
        self.users, self.events, self.deposits, self.trades, self.touches = [], [], [], [], []
        self.spend_installs = {}  # (campaign_channel, campaign, day) -> installs

    # helpers
    def after(self, t, median_hours, sigma=1.0):
        return t + self.rng.lognormal(np.log(median_hours), sigma) * 3600

    def day_idx(self, t):
        return int((t - START_S) // DAY)

    def rate_at(self, t):
        return float(self.fx.iloc[min(self.day_idx(t), N_DAYS - 1)])

    def deposit_time(self, t0, median_hours, sigma):
        """Delay sampled, then thinned by the day weight so deposits avoid FX spikes."""
        t = t0
        for _ in range(30):
            t = self.after(t0, median_hours, sigma)
            d = self.day_idx(t)
            if d >= N_DAYS or self.rng.random() < self.dep_w[d] / self.dep_wmax:
                return t
        return t

    def time_in_month(self, month, first_week=False):
        start = pd.Timestamp(2025, month + 1, 1)
        days_in = start.days_in_month
        for _ in range(30):
            dom = self.rng.integers(0, 7 if first_week else days_in)
            t = start.timestamp() + dom * DAY + self.rng.uniform(6, 23) * 3600
            if first_week or self.rng.random() < self.dep_w[self.day_idx(t)] / self.dep_wmax:
                return t
        return t

    def ev(self, uid, name, t, platform, props=None):
        if t < END_S:
            self.events.append((uid, name, t, platform, json.dumps(props) if props else "{}"))
            return True
        return False

    def pick_ticker(self, style):
        tick = STYLES[style]
        names = list(tick)
        p = np.array(list(tick.values()))
        return names[self.rng.choice(len(names), p=p / p.sum())]

    def deposit(self, uid, t, amount_inr):
        rate = self.rate_at(t)
        amount_inr = float(max(1000, round(amount_inr / 500) * 500))
        self.deposits.append((uid, t, amount_inr, round(amount_inr / rate, 2), rate))
        return amount_inr / rate

    def trade(self, uid, t, ticker, side, amount_usd):
        self.trades.append((uid, t, ticker, "etf" if ticker in ETFS else "stock", side, round(amount_usd, 2)))

    def run(self):
        rng = self.rng
        day_p = install_day_weights()
        install_days = np.sort(rng.choice(N_DAYS, size=self.n, p=day_p))
        tiers = list(TIER_P)
        letters = np.array(list(string.ascii_uppercase + string.digits))

        for i, d in enumerate(install_days):
            uid = f"U{i + 1:06d}"
            t_install = START_S + d * DAY + rng.uniform(0, DAY)
            month = pd.Timestamp(t_install, unit="s").month - 1
            names, p = channel_weights(month)
            ch = names[rng.choice(len(names), p=p)]
            cp = CHANNELS[ch]

            tier_p = np.array([TIER_P[t] for t in tiers])
            if ch == "youtube_influencer":
                tier_p = tier_p * np.array([0.7, 1.2, 1.6])
            elif ch == "partner_broker":
                tier_p = tier_p * np.array([1.5, 0.8, 0.5])
            tier = tiers[rng.choice(3, p=tier_p / tier_p.sum())]
            city = rng.choice(CITIES[tier])
            age_p = np.array(AGE_P)
            if ch == "youtube_influencer":
                age_p = age_p * np.array([1.8, 1.0, 0.5, 0.3])
            age = AGE_BANDS[rng.choice(4, p=age_p / age_p.sum())]
            ios_p = {"Tier 1": 0.36, "Tier 2": 0.24, "Tier 3": 0.14}[tier]
            os_ = "ios" if rng.random() < ios_p else "android"

            # acquisition fields
            campaign = None
            if ch in CAMPAIGNS:
                opts = [(c, w) for c, w in CAMPAIGNS[ch] if CAMPAIGN_START.get(c, 0) <= t_install]
                cw = np.array([w for _, w in opts])
                campaign = opts[rng.choice(len(opts), p=cw / cw.sum())][0]
                key = (ch, campaign, d)
                self.spend_installs[key] = self.spend_installs.get(key, 0) + 1
            src, med = UTM[ch]
            if ch == "meta_ads":
                src = "instagram" if rng.random() < 0.55 else "facebook"
            elif ch == "partner_broker":
                src = campaign.replace("partner_", "")
            elif ch == "app_store_organic":
                src = "app_store" if os_ == "ios" else "play_store"
            u_src, u_med, u_camp = src, med, campaign
            r = rng.random()
            if r < 0.04:  # attribution SDK dropped the UTM payload
                u_src = u_med = u_camp = None
            elif r < 0.055:
                u_camp = None
            ref_code = None
            if ch == "referral" and rng.random() > 0.03:
                ref_code = "TW" + "".join(rng.choice(letters, 6))

            # touchpoints (last touch = acquisition channel)
            t_last = t_install - rng.uniform(0.05, 6) * 3600
            if rng.random() < MULTI_TOUCH_P[ch]:
                k = rng.integers(1, 4)
                prior = sorted(t_last - rng.uniform(1, 30, size=k) * DAY)
                ft_names = list(FIRST_TOUCH_W)
                ft_p = np.array(list(FIRST_TOUCH_W.values()))
                for tt in prior:
                    self.touches.append((uid, tt, ft_names[rng.choice(len(ft_names), p=ft_p / ft_p.sum())]))
            self.touches.append((uid, t_last, ch))

            self.ev(uid, "app_install", t_install, os_, {"app_version": f"3.{month // 3}.{rng.integers(0, 5)}"})

            signup_ts = None
            if rng.random() < cp["signup"]:
                t = self.after(t_install, 0.3, 1.2)
                if self.ev(uid, "signup_complete", t, os_):
                    signup_ts = t
            self.users.append((uid, signup_ts, city, tier, age, os_, ch, u_src, u_med, u_camp, ref_code))
            if signup_ts is None:
                continue
            self.journey(uid, signup_ts, ch, cp, tier, age, os_)

        self.add_noise()

    def journey(self, uid, t, ch, cp, tier, age, os_):
        rng = self.rng
        if rng.random() >= cp["kyc"]:
            return
        t = self.after(t, 4, 1.5)
        in_gap = ANDROID_GAP[0] <= t < ANDROID_GAP[1]
        if not (os_ == "android" and in_gap):  # tracking bug: event never sent
            self.ev(uid, "kyc_started", t, os_)
        if rng.random() >= (0.86 if tier == "Tier 3" else 0.90):
            return
        t = self.after(t, 0.2, 1.0)
        if not self.ev(uid, "pan_submitted", t, os_):
            return
        addr_p = ADDRESS_P[tier] * (0.96 if os_ == "android" else 1.04)
        if rng.random() >= addr_p:
            return
        t = self.after(t, 1.5, 1.6)
        if not self.ev(uid, "address_proof_submitted", t, os_):
            return

        approved = False
        for attempt in range(2):
            t = self.after(t, 30, 0.6)  # manual review
            p_ok = APPROVE_P[tier] if attempt == 0 else 0.72
            if rng.random() < p_ok:
                approved = self.ev(uid, "kyc_approved", t, os_)
                break
            reason = REJECT_REASONS[rng.choice(5, p=REJECT_P[tier])]
            if not self.ev(uid, "kyc_rejected", t, os_, {"rejection_reason": reason, "attempt": attempt + 1}):
                return
            if attempt == 0 and rng.random() < 0.35:
                t = self.after(t, 48, 1.0)
                if not self.ev(uid, "address_proof_submitted", t, os_, {"resubmission": True}):
                    return
            else:
                return
        if not approved:
            return

        if rng.random() >= BANK_P[tier]:
            return
        t = self.after(t, 20, 1.3)
        if not self.ev(uid, "bank_linked", t, os_):
            return

        fund_p = cp["fund"] * TIER_FUND[tier] * AGE_FUND[age]
        if self.dep_w[min(self.day_idx(t), N_DAYS - 1)] < 0.5:  # rupee just weakened sharply
            fund_p *= 0.85
        if rng.random() >= min(fund_p, 0.95):
            return
        t = self.deposit_time(t, 60, 1.2)
        if t >= END_S:
            return
        median_dep = cp["dep"] * TIER_DEP[tier] * AGE_DEP[age]
        dep_usd = self.deposit(uid, t, rng.lognormal(np.log(median_dep), 0.8))
        self.ev(uid, "first_deposit", t, os_, {"amount_usd": round(dep_usd, 2)})
        t_dep = t

        style_p = np.array([0.30, 0.30, 0.40])  # etf, momentum, bluechip
        if ch == "youtube_influencer" or age == "18-24":
            style_p = np.array([0.15, 0.55, 0.30])
        elif ch == "partner_broker" or age == "45+":
            style_p = np.array([0.50, 0.10, 0.40])
        style = ["etf", "momentum", "bluechip"][rng.choice(3, p=style_p)]
        buy_med = max(30.0, dep_usd * 0.3)

        if rng.random() >= 0.90:
            return
        t = self.after(t_dep, 20, 1.2)
        ticker = self.pick_ticker(style)
        amt = rng.lognormal(np.log(buy_med), 0.6)
        if t >= END_S:
            return
        self.trade(uid, t, ticker, "buy", amt)
        self.ev(uid, "first_trade", t, os_, {"ticker": ticker, "amount_usd": round(amt, 2)})
        first_trade_month = pd.Timestamp(t, unit="s").month - 1

        # SIP: most are set up in the first weeks after funding, a few much later
        sip_ts, sip_ticker, sip_usd = None, None, None
        r = rng.random()
        if r < cp["sip"]:
            sip_ts = self.after(t_dep, 96, 1.0)
        elif r < cp["sip"] + 0.05:
            sip_ts = t_dep + rng.uniform(40, 150) * DAY
        if sip_ts is not None and sip_ts < END_S:
            sip_ticker = rng.choice(["VOO", "QQQ", "VTI", "SCHD", "SPY"], p=[.35, .3, .15, .1, .1])
            sip_usd = float(np.round(rng.choice([25, 50, 100, 200, 500], p=[.2, .35, .3, .1, .05]), 2))
            self.ev(uid, "sip_created", sip_ts, os_, {"ticker": sip_ticker, "monthly_amount_usd": sip_usd})
        else:
            sip_ts = None

        # a few more trades in the first month
        for _ in range(rng.poisson(0.8)):
            tt = t + rng.uniform(0.5, 20) * DAY
            self.trade_event(uid, tt, style, buy_med, os_)

        alive = True
        for m in range(first_trade_month + 1, 12):
            m_start = pd.Timestamp(2025, m + 1, 1).timestamp()
            sip_on = sip_ts is not None and sip_ts < m_start
            surv = min(cp["surv"] + (0.10 if sip_on else 0.0), 0.97)
            if rng.random() >= surv:
                alive = False
            if not alive:
                break
            if sip_on:  # auto-debit in the first week, then the SIP buy order
                td = self.time_in_month(m, first_week=True)
                self.deposit(uid, td, sip_usd * self.rate_at(td))
                tb = td + rng.uniform(20, 40) * 3600
                if tb < END_S:
                    self.trade(uid, tb, sip_ticker, "buy", sip_usd)
                    self.ev(uid, "repeat_trade", tb, os_, {"ticker": sip_ticker, "amount_usd": sip_usd, "sip": True})
            if rng.random() < (0.85 if sip_on else 0.62):
                if rng.random() < (0.25 if sip_on else 0.40):
                    td = self.time_in_month(m)
                    self.deposit(uid, td, rng.lognormal(np.log(median_dep * 0.5), 0.8))
                for _ in range(1 + rng.poisson(1.3)):
                    self.trade_event(uid, self.time_in_month(m), style, buy_med, os_)

    def trade_event(self, uid, t, style, buy_med, os_):
        if t >= END_S:
            return
        ticker = self.pick_ticker(style)
        side = "sell" if self.rng.random() < 0.18 else "buy"
        amt = self.rng.lognormal(np.log(buy_med * (0.8 if side == "sell" else 1.0)), 0.7)
        self.trade(uid, t, ticker, side, amt)
        self.ev(uid, "repeat_trade", t, os_, {"ticker": ticker, "amount_usd": round(amt, 2), "side": side})

    def add_noise(self):
        rng = self.rng
        ev = self.events
        # clock skew on some devices: an event logged hours earlier than it happened
        n_skew = int(len(ev) * 0.002)
        for j in rng.choice(len(ev), n_skew, replace=False):
            uid, name, t, plat, props = ev[j]
            if name in ("bank_linked", "first_trade", "kyc_approved"):
                ev[j] = (uid, name, t - rng.uniform(2, 72) * 3600, plat, props)
        # orphan events from QA devices that were never registered as users
        for k in range(160):
            t = START_S + rng.uniform(0, N_DAYS) * DAY
            ev.append((f"U9{k:05d}", rng.choice(["app_install", "signup_complete", "kyc_started"]), t,
                       rng.choice(["android", "ios"]), '{"qa_device": true}'))
        # client retries: same event sent twice
        self.retry_dupes = [ev[j] for j in rng.choice(len(ev), int(len(ev) * 0.012), replace=False)]

    def frames(self):
        to_ts = lambda s: pd.to_datetime(pd.Series(s, dtype="float64"), unit="s").dt.floor("s")

        users = pd.DataFrame(self.users, columns=[
            "user_id", "signup_ts", "city", "city_tier", "age_band", "device_os", "acquisition_channel",
            "utm_source", "utm_medium", "utm_campaign", "referral_code_used"])
        users["signup_ts"] = to_ts(users["signup_ts"])

        ev = pd.DataFrame(self.events + self.retry_dupes,
                          columns=["user_id", "event_name", "event_ts", "platform", "properties"])
        ev["event_ts"] = to_ts(ev["event_ts"])
        ev = ev.sort_values(["event_ts", "user_id"], kind="stable").reset_index(drop=True)
        ev.insert(0, "event_id", np.arange(1, len(ev) + 1))
        # a small number of rows loaded twice by the ingestion job (identical event_id)
        reload = ev.sample(frac=0.002, random_state=SEED)
        ev = pd.concat([ev, reload]).sort_values(["event_ts", "event_id"], kind="stable").reset_index(drop=True)

        dep = pd.DataFrame(self.deposits, columns=["user_id", "deposit_ts", "amount_inr", "amount_usd", "usd_inr_rate"])
        dep = dep[dep["deposit_ts"] < END_S].copy()
        dep["deposit_ts"] = to_ts(dep["deposit_ts"])
        dep = dep.sort_values("deposit_ts", kind="stable").reset_index(drop=True)
        dep.insert(0, "deposit_id", np.arange(1, len(dep) + 1))

        tr = pd.DataFrame(self.trades, columns=["user_id", "trade_ts", "ticker", "asset_type", "side", "amount_usd"])
        tr = tr[tr["trade_ts"] < END_S].copy()
        tr["trade_ts"] = to_ts(tr["trade_ts"])
        tr = tr.sort_values("trade_ts", kind="stable").reset_index(drop=True)
        tr.insert(0, "trade_id", np.arange(1, len(tr) + 1))

        touches = pd.DataFrame(self.touches, columns=["user_id", "touch_ts", "channel"])
        touches["touch_ts"] = to_ts(touches["touch_ts"])

        fx = pd.DataFrame({"date": self.fx.index.date, "rate": self.fx.values})
        return users, ev, dep, tr, self.spend(), fx, touches

    def spend(self):
        rng = self.rng
        rows = []
        days = pd.date_range(START, END - pd.Timedelta(days=1), freq="D")
        for ch, camps in CAMPAIGNS.items():
            cpi = CHANNELS[ch]["cpi"]
            for camp, _ in camps:
                for d, day in enumerate(days):
                    if CAMPAIGN_START.get(camp, 0) > day.timestamp():
                        continue
                    installs = self.spend_installs.get((ch, camp, d), 0)
                    spend = max(installs, 0.5) * cpi * rng.lognormal(0, 0.2)
                    impressions = int(spend / CPM[ch] * 1000 * rng.lognormal(0, 0.1))
                    clicks = int(impressions * CTR[ch] * rng.lognormal(0, 0.1))
                    rows.append((day.date(), ch, camp, round(spend, 2), impressions, clicks))
        return pd.DataFrame(rows, columns=["date", "channel", "campaign", "spend_inr", "impressions", "clicks"])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--installs", type=int, default=60_000)
    args = ap.parse_args()
    sim = Sim(args.installs)
    sim.run()
    OUT.mkdir(parents=True, exist_ok=True)
    names = ["users", "events", "deposits", "trades", "marketing_spend", "usd_inr_daily", "touchpoints"]
    for name, df in zip(names, sim.frames()):
        df.to_csv(OUT / f"{name}.csv", index=False)
        print(f"{name:16s} {len(df):>9,d} rows")


if __name__ == "__main__":
    main()
