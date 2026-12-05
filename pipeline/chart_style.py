"""Shared colors and matplotlib defaults for the notebook and dashboard."""
import matplotlib as mpl

# categorical slots in a fixed order; each channel keeps its color everywhere
SLOTS = ["#257de0", "#f47230", "#00b894", "#f2a600", "#ee7fac", "#008a17", "#6a4ce2", "#ec4647"]
CHANNEL_ORDER = ["google_ads", "meta_ads", "youtube_influencer", "referral",
                 "organic_search", "partner_broker", "app_store_organic"]
CHANNEL_COLORS = dict(zip(CHANNEL_ORDER, SLOTS))
OS_COLORS = {"android": SLOTS[0], "ios": SLOTS[1]}
TIER_COLORS = {"Tier 1": "#1b64be", "Tier 2": "#519ced", "Tier 3": "#9dc8f7"}  # ordinal blues
GROUP_COLORS = {"SIP in first 30 days": SLOTS[0], "No SIP in first 30 days": SLOTS[1]}
BLUES = ["#cce3fd", "#9dc8f7", "#6aabf1", "#338ced", "#2370cd", "#1757ac", "#0e3d7e"]
INK, INK_2, GRID, AXIS = "#191919", "#666666", "#e7e7e7", "#c2c2c2"
HIGHLIGHT = "#ec4647"


def apply():
    mpl.rcParams.update({
        "figure.dpi": 110,
        "savefig.dpi": 150,
        "savefig.bbox": "tight",
        "font.family": "sans-serif",
        "font.size": 10,
        "axes.edgecolor": AXIS,
        "axes.labelcolor": INK_2,
        "axes.titlecolor": INK,
        "axes.titlesize": 12,
        "axes.titleweight": "bold",
        "axes.titlelocation": "left",
        "axes.spines.top": False,
        "axes.spines.right": False,
        "axes.grid": True,
        "axes.axisbelow": True,
        "grid.color": GRID,
        "grid.linewidth": 0.8,
        "xtick.color": INK_2,
        "ytick.color": INK_2,
        "legend.frameon": False,
        "lines.linewidth": 2,
        "patch.edgecolor": "white",
        "patch.linewidth": 1,
    })
