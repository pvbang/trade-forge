"""Finalist strategy definitions (tick-exact events) + validation helpers for v1.18.

Strategy 1: NY Opening Range Expansion (NY-ORE)
 - Range = first `or_bars` M5 bars starting at NY equities open (DST-aware: 13:30 UTC summer / 14:30 UTC winter).
 - Pending buy stop at OR_high + offset*ATR_M15, sell stop at OR_low - offset*ATR_M15, only on the side of
   H4 EMA50/200 trend; orders valid `expire_bars` M5 bars.
 - SL = opposite OR side -/+ sl_atr*ATR_M15; TP = tp_r * risk (removed once trailing active).
 - Tick-level trailing: activates when favourable move >= trail_start_r * risk; SL = max(MFE - trail_dist_r*risk,
   entry + trail_lock * (MFE - entry)) (50% excursion lock like the classic gold scalper geometry, but ATR-scaled).
 - Hard session exit at exit_hour UTC.
"""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scanlib import Bars, DAY, HOUR
import stop_hyp as S
from stop_events import to_tick_events
from simlib import simulate_events, metrics
import valid

DEFAULTS_NYORE = dict(
    sessions=("ny_dst",), or_bars=12, offset_atr=0.1, sl_atr=0.3, tp_r=3.0, expire_bars=24,
    exit_hour=21, trend_mode="with", trend_src="h4",
    trail_on=1.0, trail_start_r=0.4, trail_dist_r=0.4, trail_lock=0.5, clear_tp_on_trail=1.0, mgmt_tick=1,
)


def ny_ore_events(b, p=None):
    q = dict(DEFAULTS_NYORE)
    if p:
        q.update(p)
    sess = tuple((str(x[1]) if isinstance(x, (tuple, list)) else str(x)) for x in q["sessions"])
    mk = dict(offset_atr=q["offset_atr"], sl_mode=q.get("sl_mode", "opp"), sl_atr=q["sl_atr"],
              tp_r=q["tp_r"], expire_bars=q["expire_bars"], exit_hour=q["exit_hour"],
              trend_mode=q["trend_mode"], trend_src=q["trend_src"], direction=q.get("direction", "both"),
              or_bars=q["or_bars"], sessions=sess)
    ev = S.orb_stop_multi(b, **mk)
    te = to_tick_events(b, ev, ord_kind=1,
                        be_on=q.get("be_on", 0.0), be_r=q.get("be_r", 0.0), be_lock_r=q.get("be_lock_r", 0.0),
                        trail_on=q["trail_on"], trail_start_r=q["trail_start_r"], trail_dist_r=q["trail_dist_r"],
                        trail_lock=q["trail_lock"], clear_tp_on_trail=q["clear_tp_on_trail"],
                        mgmt_tick=q["mgmt_tick"], max_hold_ms=2 * 86400000)
    # store the bar timestamp used to start the order (bar open of OR completion) for MC/day grouping
    return te, ev


def fill_trades(te, cost=None, symbol="XAUUSD"):
    return simulate_events(te, symbol, cost)


def split_trades(trades):
    b = valid.split_bounds()
    return {k: valid.trades_in(trades, *b[k]) for k in ("IS", "VAL", "OOS")}


def seg_report(trades):
    lines = []
    b = valid.split_bounds()
    for k in ("IS", "VAL", "OOS", "ALL"):
        if k == "ALL":
            sub = trades
            days = (b["OOS"][1] - b["IS"][0]) / 86400000
        else:
            sub = valid.trades_in(trades, *b[k])
            days = (b[k][1] - b[k][0]) / 86400000
        m = metrics(sub)
        m["tpd"] = m.get("n", 0) / max(days, 1)
        lines.append((k, m))
    return lines
