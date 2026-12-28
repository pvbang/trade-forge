"""Event study #2: HTF-conditioned dip/rally mean reversion & momentum, longer horizons (up to 24h).
Uses M5 Bars for execution timing and D1/H1/M15 bars for conditions."""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scanlib import Bars, ema, atr_sma, DAY, HOUR
from event_study import evaluate, ms, rsi

def map_htf(b, tf, T, series):
    """Map HTF series (computed on closed HTF bars) onto M5 bar timestamps."""
    ts = series["ts"].astype(np.int64) + T
    j = np.searchsorted(ts, b.ts, side="right") - 1
    out = np.full(b.n, np.nan)
    ok = (j >= 0) & (j < len(series["v"]))
    out[ok] = series["v"][j[ok]]
    return out

def main():
    b = Bars("XAUUSD")
    lo, hi = ms("2021-01-01"), ms("2024-07-31") + DAY - 1
    c, o = b.c, b.o
    # HTF features
    from simlib import load_bars
    h1 = load_bars("XAUUSD", "H1"); m15 = load_bars("XAUUSD", "M15"); d1 = load_bars("XAUUSD", "D1")
    h1c = h1["c"].astype(np.float64); m15c = m15["c"].astype(np.float64); d1c = d1["c"].astype(np.float64)
    d1o = d1["o"].astype(np.float64); d1h = d1["h"].astype(np.float64); d1l = d1["l"].astype(np.float64)
    d1_ema20 = ema(d1c, 20); d1_ema50 = ema(d1c, 50)
    d1_atr = atr_sma(d1h, d1l, d1c, 14)
    h1_rsi = rsi(h1c, 14)
    m15_rsi = rsi(m15c, 14)
    m15_e50 = ema(m15c, 50)
    m15_atr = atr_sma(m15["h"].astype(np.float64), m15["l"].astype(np.float64), m15c, 14)
    # map onto M5
    r15 = map_htf(b, "M15", 15 * 60000, {"ts": m15["ts"], "v": m15_rsi})
    rh1 = map_htf(b, "H1", HOUR, {"ts": h1["ts"], "v": h1_rsi})
    d1_trend = np.sign(ema(d1c, 20) - ema(d1c, 50))
    d1m = map_htf(b, "D1", DAY, {"ts": d1["ts"], "v": d1_trend})
    d1_above200 = map_htf(b, "D1", DAY, {"ts": d1["ts"], "v": np.sign(d1c - ema(d1c, 200))})
    pdt = map_htf(b, "D1", DAY, {"ts": d1["ts"], "v": np.concatenate(([0], d1_trend[:-1]))})
    # A) M15 RSI dips with H1/H4 trend filter
    h4_trend = b.h4_trend
    for rth in (25, 30, 35):
        for tname, tmask in (("notrend", np.ones(b.n, bool)), ("h4up", h4_trend > 0), ("h1up", b.h1_trend > 0), ("d1up", d1m > 0)):
            m = (r15 < rth) & tmask
            idx = np.flatnonzero(m)
            evaluate(b, idx, np.ones(len(idx)), lo, hi, f"A M15 RSI<{rth} {tname} -> long (H=60/120/240/480m)", horizons=(12, 24, 48, 96))
            m = (r15 > 100 - rth) & tmask
            idx = np.flatnonzero(m)
            evaluate(b, idx, -np.ones(len(idx)), lo, hi, f"A M15 RSI>{100-rth} {tname} -> short", horizons=(12, 24, 48, 96))
    # B) H1 RSI
    for rth in (25, 30):
        for tname, tmask in (("h4up", h4_trend > 0), ("h4dn", h4_trend < 0)):
            m = (rh1 < rth) & tmask
            idx = np.flatnonzero(m)
            evaluate(b, idx, np.ones(len(idx)), lo, hi, f"B H1 RSI<{rth} {tname} -> long", horizons=(12, 24, 48, 96))
            m = (rh1 > 100 - rth) & tmask
            idx = np.flatnonzero(m)
            evaluate(b, idx, -np.ones(len(idx)), lo, hi, f"B H1 RSI>{100-rth} {tname} -> short", horizons=(12, 24, 48, 96))
    # C) VWAP z with trend filter
    z = (c - b.vwap) / np.maximum(b.vstd, 1e-9)
    for zth in (2.0, 2.5):
        for tname, tmask in (("all", np.ones(b.n, bool)), ("h1up", b.h1_trend > 0), ("h1dn", b.h1_trend < 0), ("h4up", h4_trend > 0)):
            m = (z < -zth) & (b.vcum > 12) & tmask
            idx = np.flatnonzero(m)
            evaluate(b, idx, np.ones(len(idx)), lo, hi, f"C z<-{zth} {tname} -> long", horizons=(12, 24, 48, 96))
            m = (z > zth) & (b.vcum > 12) & tmask
            idx = np.flatnonzero(m)
            evaluate(b, idx, -np.ones(len(idx)), lo, hi, f"C z>+{zth} {tname} -> short", horizons=(12, 24, 48, 96))
    # D) daily streaks / big moves -> next day (entry at first M5 bar of next day, exit after 288 bars)
    day_first = b.day_first
    nd = b.ndays
    dret = d1c - d1o
    drng = d1h - d1l
    # D1 day d -> first M5 bar of day d+1
    for nstreak in (2, 3):
        up = np.ones(nd, bool); dn = np.ones(nd, bool)
        for k in range(1, nstreak + 1):
            up[k:] &= (d1c[k:] > d1c[:-k])
            dn[k:] &= (d1c[k:] < d1c[:-k])
        up[:nstreak + 1] = False; dn[:nstreak + 1] = False
        for label, mask, sgn in ((f"D {nstreak} up days -> long", up, 1), (f"D {nstreak} up days -> short", up, -1),
                                 (f"D {nstreak} down days -> long", dn, 1), (f"D {nstreak} down days -> short", dn, -1)):
            didx = np.flatnonzero(mask)
            nxt = didx + 1
            nxt = nxt[nxt < nd]
            idx = day_first[nxt]
            evaluate(b, idx, np.full(len(idx), sgn), lo, hi, label + " next day (60m/4h/8h/24h)", horizons=(12, 48, 96, 288))
    # E) big daily drop/rise vs ATR_D1
    for k in (1.0, 1.5):
        dn = dret < -k * d1_atr
        up = dret > k * d1_atr
        for label, mask, sgn in ((f"E big down day>{k}ATR -> next day long", dn, 1), (f"E big down day>{k}ATR -> next day short", dn, -1),
                                 (f"E big up day>{k}ATR -> next day short", up, -1), (f"E big up day>{k}ATR -> next day long", up, 1)):
            didx = np.flatnonzero(mask & ~np.isnan(d1_atr))
            didx = didx[didx + 1 < nd]
            idx = day_first[didx + 1]
            evaluate(b, idx, np.full(len(idx), sgn), lo, hi, label + " (4h/8h/24h)", horizons=(48, 96, 288))

if __name__ == "__main__":
    main()
