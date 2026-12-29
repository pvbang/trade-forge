"""Pillar 2: DST-aware opening-range breakout (NY open / COMEX / London overlap) builder with tick-exact events."""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import L, DAY, HOUR, M5, load_m5, ny_to_utc_ms, COST, sim_p4, metrics_p4, fmt_p4, drop_top5
from p3lib import resample_m5
from p3_events import mk_ev
from simlib import load_bars

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def ema(x, n):
    a = 2.0 / (n + 1.0)
    y = np.empty_like(x); y[0] = x[0]
    for i in range(1, len(x)):
        y[i] = a * x[i] + (1 - a) * y[i - 1]
    return y


def htf_arrays(m5, sym, tf_min, nema=(50, 200)):
    """Return (trend_sign per M5 bar as of last closed HTF bar, ema fast, ema slow per M5 bar)."""
    T = tf_min * 60000
    try:
        if tf_min == 240 and sym == "XAUUSD":
            hb = load_bars(sym, "H4")
            ts = hb["ts"].astype(np.int64); c = hb["c"].astype(float)
        else:
            raise FileNotFoundError
    except Exception:
        b = resample_m5(m5, tf_min)
        ts = b["ts"].astype(np.int64); c = b["c"].astype(float)
    e1 = ema(c, nema[0]); e2 = ema(c, nema[1])
    close_ts = ts + T
    j = np.searchsorted(close_ts, m5["ts"], side="right") - 1
    ok = j >= 0
    tr = np.zeros(len(m5["ts"]), dtype=np.int8)
    tr[ok] = np.sign(e1[j[ok]] - e2[j[ok]]).astype(np.int8)
    return tr, e1, e2, ts, T


def atr_map(m5, tf_min=15, n=14):
    b = resample_m5(m5, tf_min)
    h = b["h"].astype(float); l = b["l"].astype(float); c = b["c"].astype(float)
    pc = np.concatenate(([c[0]], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    atr = np.full(len(c), np.nan)
    cs = np.concatenate(([0.0], np.cumsum(tr)))
    for i in range(n, len(c)):
        atr[i] = (cs[i + 1] - cs[i + 1 - n]) / n
    close_ts = b["ts"].astype(np.int64) + tf_min * 60000
    j = np.searchsorted(close_ts, m5["ts"], side="right") - 1
    out = np.zeros(len(m5["ts"]))
    ok = (j >= 0)
    out[ok] = np.nan_to_num(atr[j[ok]], nan=0.0)
    return out


def orb_events(m5, sym, anchor=(9, 30), or_bars=12, offset_atr=0.0, sl_mode="opp", sl_atr=0.0, sl_frac=0.5,
               tp_r=3.0, expire_bars=24, exit_mode="ny_close", exit_utc_hour=21, exit_ny=(16, 0),
               trend_mode="none", direction="both", atr=None, h4trend=None,
               trail_on=0.0, trail_start_r=0.0, trail_dist_r=0.0, trail_lock=0.0, clear_tp_on_trail=0.0,
               be_on=0.0, be_r=0.0, max_hold_h=24):
    ts = m5["ts"].astype(np.int64); h = m5["h"].astype(float); l = m5["l"].astype(float); o = m5["o"].astype(float)
    if atr is None:
        atr = atr_map(m5, 15, 14)
    if h4trend is None and trend_mode != "none":
        h4trend = htf_arrays(m5, sym, 240)[0]
    days = np.unique(ts // DAY)
    rows = []
    n = len(ts)
    for d in days:
        day0 = int(d) * DAY
        try:
            import datetime as dt
            dd = dt.datetime.fromtimestamp(day0 / 1000, dt.timezone.utc).date()
            sess = ny_to_utc_ms(dd.year, dd.month, dd.day, anchor[0], anchor[1])
            xny = ny_to_utc_ms(dd.year, dd.month, dd.day, exit_ny[0], exit_ny[1])
        except Exception:
            continue
        a = np.searchsorted(ts, sess, side="left")
        if a >= n or ts[a] - sess > 10 * 60000:
            continue
        j0 = a + or_bars
        if j0 + 1 >= n: continue
        if ts[j0] - (sess + or_bars * M5) > 10 * 60000:
            continue
        if ts[a] // DAY != ts[j0 - 1] // DAY:
            continue
        oh = h[a:j0].max(); ol = l[a:j0].min()
        ai = atr[j0]
        if ai <= 0 or oh <= ol:
            continue
        if exit_mode == "ny_close":
            ex_ts = xny
        elif exit_mode == "utc_hour":
            ex_ts = day0 + exit_utc_hour * HOUR
        elif exit_mode == "hold":
            ex_ts = ts[j0] + int(max_hold_h) * HOUR
        else:
            ex_ts = xny
        if ex_ts <= ts[j0]:
            continue
        exp_ts = min(ts[j0] + expire_bars * M5, ex_ts)
        for s in (+1, -1):
            if direction == "long" and s < 0: continue
            if direction == "short" and s > 0: continue
            if trend_mode == "with" or trend_mode == "h4":
                trv = h4trend[j0]
                if s > 0 and trv < 0: continue
                if s < 0 and trv > 0: continue
            if s > 0:
                trig = oh + offset_atr * ai
                if sl_mode == "opp": slp = ol - sl_atr * ai
                elif sl_mode == "mid": slp = (oh + ol) / 2.0
                elif sl_mode == "frac": slp = trig - sl_frac * (oh - ol)
                else: slp = trig - sl_atr * ai
                risk = trig - slp
                if risk <= 0: continue
                tpp = trig + tp_r * risk if tp_r > 0 else 0.0
            else:
                trig = ol - offset_atr * ai
                if sl_mode == "opp": slp = oh + sl_atr * ai
                elif sl_mode == "mid": slp = (oh + ol) / 2.0
                elif sl_mode == "frac": slp = trig + sl_frac * (oh - ol)
                else: slp = trig + sl_atr * ai
                risk = slp - trig
                if risk <= 0: continue
                tpp = trig - tp_r * risk if tp_r > 0 else 0.0
            rows.append(dict(j0=j0, side=s, trig=trig, sl=slp, tp=tpp, exp_ts=exp_ts, ex_ts=ex_ts, oh=oh, ol=ol, atr=ai))
    if not rows:
        return None
    n_ev = len(rows)
    ev = mk_ev(np.array([ts[r["j0"]] for r in rows]), np.array([r["side"] for r in rows]),
               sl=np.array([r["sl"] for r in rows]), tp=np.array([r["tp"] for r in rows]),
               exit_ts=np.array([r["ex_ts"] for r in rows]), max_hold_ms=int(max_hold_h * HOUR),
               trig=np.array([r["trig"] for r in rows]), expire_ts=np.array([r["exp_ts"] for r in rows]),
               ord_kind=1, mgmt_tick=1 if (trail_on or be_on) else 0,
               trail_on=1.0 if trail_on else 0.0, trail_start_r=trail_start_r, trail_dist_r=trail_dist_r,
               trail_lock=trail_lock, clear_tp_on_trail=clear_tp_on_trail,
               be_on=1.0 if be_on else 0.0, be_r=be_r, be_lock=0.0,
               ref=np.array([r["trig"] for r in rows]))
    return ev


def eval_ev(ev, sym, cost=None):
    if ev is None: return []
    return sim_p4(ev, sym, cost=cost)


if __name__ == "__main__":
    # quick sanity run on existing symbols; full grid is in p4_index_orb.py
    for sym in ["US500", "XAUUSD"]:
        m5 = load_m5(sym)
        ev = orb_events(m5, sym, or_bars=12, offset_atr=0.1, sl_mode="opp", sl_atr=0.3, tp_r=3.0, expire_bars=24,
                        exit_mode="ny_close", trend_mode="with")
        tr = eval_ev(ev, sym)
        print(fmt_p4(f"{sym} NY-IB ORB base", tr))
