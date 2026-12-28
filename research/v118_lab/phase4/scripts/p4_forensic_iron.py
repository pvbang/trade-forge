"""Pillar 1 forensic replica of Iron Stops LIVE fallback rules (IronEngine.mqh v1.09/v1.10) on XAUUSD real ticks.

Rules: once per UTC day at date-hashed minute (clock=UTC after server-offset subtraction), new M30 bar at that minute;
direction from last closed M15 MACD(12,26,9, SMA signal) + SAR(0.02,0.2) 3-pass rule; H4 EMA50/200 filter;
span = mean(H-L) of M30 shifts 2..9; SL = open -/+ 1.5*span; TP = 4R (=6*span);
BE at +2R; trail from +3.5R with 0.8*ATR14(M15) (kick in via tick mgmt); max 1 entry/day.
Note: the embedded 3991-row pattern table of the commercial .ex5 is NOT a live rule (history lookup up to 2026-07-27);
this script audits the actual live/fallback mechanism over 2021-2026.
"""
import os, sys, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import L, DAY, HOUR, M5, COST, metrics_p4, fmt_p4, drop_top5
from p3lib import load_m5, resample_m5
from p3_events import mk_ev, sim
from simlib import load_bars

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def ema(x, n):
    a = 2.0 / (n + 1.0)
    y = np.empty_like(x); y[0] = x[0]
    for i in range(1, len(x)):
        y[i] = a * x[i] + (1 - a) * y[i - 1]
    return y


def macd_mt5(close, fast=12, slow=26, sig=9):
    m = ema(close, fast) - ema(close, slow)
    # MT5 built-in MACD signal line = SMA of MACD
    s = np.empty_like(m)
    cs = np.concatenate(([0.0], np.cumsum(m)))
    for i in range(len(m)):
        j0 = max(0, i - sig + 1)
        s[i] = (cs[i + 1] - cs[j0]) / (i - j0 + 1)
    return m, s


def sar(high, low, step=0.02, maxaf=0.2):
    n = len(high)
    out = np.empty(n)
    if n == 0:
        return out
    up = True
    af = step
    ep = high[0]
    s = low[0]
    out[0] = s
    for i in range(1, n):
        s = s + af * (ep - s)
        if up:
            if low[i] < s:
                up = False; s = ep; ep = low[i]; af = step
            else:
                if high[i] > ep:
                    ep = high[i]; af = min(af + step, maxaf)
        else:
            if high[i] > s:
                up = True; s = ep; ep = high[i]; af = step
            else:
                if low[i] < ep:
                    ep = low[i]; af = min(af + step, maxaf)
        out[i] = s
    return out


def target_minute(y, mo, d):
    idx = (y % 100) * 365 + mo * 31 + 5377 + d
    return ((idx * 73) % 1440) // 30 * 30


def build_events(symbol="XAUUSD", h4_filter=True, spread_cap=None, use_be=True, use_trail=True):
    m5 = load_m5(symbol)
    m30 = resample_m5(m5, 30)
    m15 = resample_m5(m5, 15)
    t30 = m30["ts"].astype(np.int64); o30 = m30["o"].astype(float); h30 = m30["h"].astype(float); l30 = m30["l"].astype(float)
    c30 = m30["c"].astype(float); sp30 = m30["avg_spread"].astype(float)
    t15 = m15["ts"].astype(np.int64); c15 = m15["c"].astype(float)
    try:
        h4 = load_bars(symbol, "H4")
        h4t = h4["ts"].astype(np.int64); h4c = h4["c"].astype(float)
        if len(h4t) < 210:
            raise FileNotFoundError
    except Exception:
        b4 = resample_m5(m5, 240)
        h4t = b4["ts"].astype(np.int64); h4c = b4["c"].astype(float)
    e50 = ema(h4c, 50); e200 = ema(h4c, 200)
    mm, ms = macd_mt5(c15)
    sr = sar(m15["h"].astype(float), m15["l"].astype(float))
    # ATR14 on M15
    h15 = m15["h"].astype(float); l15 = m15["l"].astype(float)
    pc = np.concatenate(([c15[0]], c15[:-1]))
    tr = np.maximum(h15 - l15, np.maximum(np.abs(h15 - pc), np.abs(l15 - pc)))
    atr15 = np.full(len(c15), np.nan)
    cs = np.concatenate(([0.0], np.cumsum(tr)))
    for i in range(14, len(c15)):
        atr15[i] = (cs[i + 1] - cs[i - 13]) / 14.0
    # map each M30 bar open to clock minute-of-day
    dayms = t30 // DAY
    mod = (t30 % DAY) // 60000
    rows = []
    for j in range(12, len(t30)):
        t = int(t30[j])
        d = dt.datetime.fromtimestamp(t / 1000, dt.timezone.utc)
        if mod[j] != target_minute(d.year, d.month, d.day):
            continue
        if (spread_cap is not None) and (sp30[j] > spread_cap):
            continue
        # M15 last closed at bar open t
        i15 = np.searchsorted(t15 + 15 * 60000, t, side="right") - 1
        if i15 < 0 or np.isnan(atr15[i15]):
            continue
        main = mm[i15]; sig = ms[i15]; sarv = sr[i15]; cl = c15[i15]
        buy = (sig < main and main < 0.0); sell = (main < sig and main > 0.0)
        if buy and sarv < cl:
            side = 1
        elif sell and cl < sarv:
            side = -1
        elif buy:
            side = 1
        elif sell:
            side = -1
        elif sarv < cl:
            side = 1
        elif cl < sarv:
            side = -1
        else:
            side = 0
        if side == 0:
            continue
        # H4 trend at bar open: last closed H4
        if h4_filter:
            i4 = np.searchsorted(h4t + 4 * HOUR, t, side="right") - 1
            if i4 >= 0:
                if e50[i4] > e200[i4] and side < 0: continue
                if e50[i4] < e200[i4] and side > 0: continue
        span = float(np.mean(h30[j - 9:j - 1] - l30[j - 9:j - 1]))
        if span <= 0:
            continue
        base = float(o30[j])
        sl = base - side * 1.5 * span
        tp = base + side * 1.5 * 4.0 * span
        risk = abs((base) - sl)
        trail_dist = (0.8 * float(atr15[i15])) / max(risk, 1e-9)
        rows.append(dict(entry_ts=t, side=side, sl=sl, tp=tp, risk=risk, span=span,
                         be=(1.0 if use_be else 0.0), trail=(1.0 if use_trail else 0.0),
                         tdist=trail_dist, atr15=float(atr15[i15])))
    return rows


def run(symbol="XAUUSD", h4_filter=True, spread_cap=None, use_be=True, use_trail=True, cost=None, label=None):
    rows = build_events(symbol, h4_filter, spread_cap, use_be, use_trail)
    if not rows:
        return [], "no events"
    entry_ts = np.array([r["entry_ts"] for r in rows], dtype=np.int64)
    side = np.array([r["side"] for r in rows], dtype=np.int8)
    sl = np.array([r["sl"] for r in rows]); tp = np.array([r["tp"] for r in rows])
    risk = np.array([r["risk"] for r in rows])
    # simulate: BE at +2R (lock entry, locked SL at entry +/- 0; simlib be_lock=0 -> cand=entry), trail mgmt tick
    ev = mk_ev(entry_ts, side, sl=sl, tp=tp, exit_ts=np.zeros(len(rows)), max_hold_ms=3 * DAY,
               be_on=np.where(np.array([r["be"] for r in rows]) > 0, 1.0, 0.0), be_r=2.0, be_lock=0.0,
               trail_on=np.array([r["trail"] for r in rows]), trail_start_r=3.5,
               trail_dist_r=np.array([r["tdist"] for r in rows]), trail_lock=0.0,
               clear_tp_on_trail=1.0, mgmt_tick=1, ref=base_ref(rows))
    tr = sim(ev, symbol, cost=cost)
    return tr, fmt_p4(label or f"Iron live H4={h4_filter} sp={spread_cap}", tr)


def base_ref(rows):
    out = []
    for r in rows:
        # ref not used for outcomes except MC; approximate ref at signal entry price
        out.append((r["sl"] + r["tp"]) / 2.0)
    return np.array(out)


def main():
    out = []
    variants = [
        ("livenow H4=1 spread=none", dict(h4_filter=True, spread_cap=None)),
        ("H4=0 spread=none", dict(h4_filter=False, spread_cap=None)),
        ("H4=1 spread<=0.08", dict(h4_filter=True, spread_cap=0.08)),
        ("H4=1 spread<=0.30", dict(h4_filter=True, spread_cap=0.30)),
    ]
    for name, kw in variants:
        tr, line = run("XAUUSD", label="Iron " + name, **kw)
        k5, net5, pf5 = drop_top5(tr)
        out.append(line + f" | drop5={net5:+.1f}R PF={pf5:.2f}")
        print(out[-1], flush=True)
    # stress on base
    base = COST["XAUUSD"]
    c = dict(extra_spread=(1.5 - 1) * base["stress_spread"], slip_entry=base["slip_entry"] * 1.5,
             slip_exit=base["slip_exit"] * 1.5, comm_round_turn=base["comm_round_turn"] * 1.5)
    tr, line = run("XAUUSD", label="Iron livenow stress1.5x", h4_filter=True, spread_cap=None, cost=c)
    out.append(line); print(line, flush=True)
    open(os.path.join(RES, "forensic_iron.txt"), "w", encoding="utf-8").write("\n".join(out) + "\n")


if __name__ == "__main__":
    main()
