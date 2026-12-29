"""Pillar 3: path-dependent 3-step state machines (A sweep->displacement->retest; B compression coil->break->retest;
C trend-day -> VWAP pullback). Tick-exact event builders + grids."""
import os, sys, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import L, DAY, HOUR, M5, load_m5, COST, sim_p4, metrics_p4, fmt_p4, drop_top5, ny_to_utc_ms
from p3lib import resample_m5
from p3_events import mk_ev
from p4_orb import atr_map, htf_arrays

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
M15 = 15 * 60000
M30 = 30 * 60000


def ema(x, n):
    a = 2.0 / (n + 1.0)
    y = np.empty_like(x); y[0] = x[0]
    for i in range(1, len(x)):
        y[i] = a * x[i] + (1 - a) * y[i - 1]
    return y


# ---------------------------------------------------------------- State Machine A
def sm_a_events(m5, levels="pdl_pdh", K=6, Lswing=6, body_k=0.8, buf_atr=0.1, entry_mode="market",
                retrace=0.5, tp_r=2.0, valid_bars=12, hold_h=8, atr=None, side_filter=0):
    ts = m5["ts"].astype(np.int64); o = m5["o"].astype(float); h = m5["h"].astype(float)
    l = m5["l"].astype(float); c = m5["c"].astype(float)
    if atr is None:
        atr = atr_map(m5, 15, 14)
    n = len(ts)
    day = ts // DAY
    uniq, starts, ends = np.unique(day, return_index=True, return_inverse=True)
    # previous day high/low per day
    dhigh = np.maximum.reduceat(h, starts); dlow = np.minimum.reduceat(l, starts)
    nd = len(starts)
    pdh = np.concatenate(([np.nan], dhigh[:-1])); pdl = np.concatenate(([np.nan], dlow[:-1]))
    rows = []
    for di in range(1, nd):
        a = starts[di]; e = ends.max() + 1 if False else (starts[di + 1] if di + 1 < nd else n)
        if e - a < 30: continue
        day0 = int(uniq[di]) * DAY
        levels_hi = []; levels_lo = []
        if levels in ("pdl_pdh", "both"):
            if np.isfinite(pdh[di]): levels_hi.append(("pdh", pdh[di])); levels_lo.append(("pdl", pdl[di]))
        if levels in ("asia", "both"):
            # Asia 00:00-07:00 UTC of this day
            ja = np.searchsorted(ts[a:e], day0) + a; jb = np.searchsorted(ts[a:e], day0 + 7 * HOUR) + a
            if jb - ja > 12:
                levels_hi.append(("asia_h", h[ja:jb].max())); levels_lo.append(("asia_l", l[ja:jb].min()))
        for nm, lvl in levels_lo:
            if not np.isfinite(lvl): continue
            i = a + Lswing
            while i < e - 2:
                if l[i] < lvl and c[i] > lvl and l[i] > l[i] - 0 and atr[i] > 0:
                    sw_low = l[i]
                    found = None
                    jmax = min(i + K, e - 1)
                    for j in range(i + 1, jmax + 1):
                        if l[j] <= sw_low: break
                        body = c[j] - o[j]
                        if body > body_k * atr[j] and c[j] > h[max(a, j - Lswing):j].max():
                            found = j; break
                    if found is not None:
                        j = found; ai = atr[j]
                        sl = sw_low - buf_atr * ai
                        if entry_mode == "market":
                            ent = c[j]
                            tp = ent + tp_r * (ent - sl)
                            rows.append(dict(entry_ts=int(ts[j] + M5), side=1, sl=sl, tp=tp, trig=0.0, exp_ts=0, ex_ts=int(ts[j] + M5 + hold_h * HOUR),
                                             ref=ent, lb=0.0))
                        else:
                            ent = c[j] - retrace * (c[j] - sw_low)
                            if ent <= sl: ent = sl + 0.1 * ai
                            tp = ent + tp_r * (ent - sl)
                            rows.append(dict(entry_ts=int(ts[j] + M5), side=1, sl=sl, tp=tp, trig=ent, exp_ts=int(ts[j] + M5 + valid_bars * M5),
                                             ex_ts=int(ts[j] + M5 + hold_h * HOUR), ref=ent, lb=0.05 * ai))
                        i = j + jmax - j + 1 if False else j + 6
                        continue
                i += 1
        for nm, lvl in levels_hi:
            if not np.isfinite(lvl): continue
            i = a + Lswing
            while i < e - 2:
                if h[i] > lvl and c[i] < lvl and atr[i] > 0:
                    sw_high = h[i]
                    found = None
                    jmax = min(i + K, e - 1)
                    for j in range(i + 1, jmax + 1):
                        if h[j] >= sw_high: break
                        body = o[j] - c[j]
                        if body > body_k * atr[j] and c[j] < l[max(a, j - Lswing):j].min():
                            found = j; break
                    if found is not None:
                        j = found; ai = atr[j]
                        sl = sw_high + buf_atr * ai
                        if entry_mode == "market":
                            ent = c[j]
                            tp = ent - tp_r * (sl - ent)
                            rows.append(dict(entry_ts=int(ts[j] + M5), side=-1, sl=sl, tp=tp, trig=0.0, exp_ts=0, ex_ts=int(ts[j] + M5 + hold_h * HOUR),
                                             ref=ent, lb=0.0))
                        else:
                            ent = c[j] + retrace * (sw_high - c[j])
                            if ent >= sl: ent = sl - 0.1 * ai
                            tp = ent - tp_r * (sl - ent)
                            rows.append(dict(entry_ts=int(ts[j] + M5), side=-1, sl=sl, tp=tp, trig=ent, exp_ts=int(ts[j] + M5 + valid_bars * M5),
                                             ex_ts=int(ts[j] + M5 + hold_h * HOUR), ref=ent, lb=0.05 * ai))
                        i = j + 6
                        continue
                i += 1
    return _mk(rows, entry_mode)


# ---------------------------------------------------------------- State Machine B
def sm_b_events(m5, W=8, c_ratio=2.0, break_buf_atr=0.1, entry_mode="retest", tp_r=2.0, valid_bars=8,
                hold_h=12, sl_mode="opp", slow_tf=30):
    b = resample_m5(m5, slow_tf)
    ts = b["ts"].astype(np.int64); o = b["o"].astype(float); h = b["h"].astype(float); l = b["l"].astype(float); c = b["c"].astype(float)
    n = len(ts); T = slow_tf * 60000
    pc = np.concatenate(([c[0]], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    atr = np.full(n, np.nan)
    cs = np.concatenate(([0.0], np.cumsum(tr)))
    for i in range(14, n):
        atr[i] = (cs[i + 1] - cs[i - 13]) / 14.0
    rows = []
    last_exit = 0
    for i in range(W + 15, n - 1):
        if not np.isfinite(atr[i]) or atr[i] <= 0: continue
        if ts[i] < last_exit: continue
        ch = h[i - W + 1:i + 1].max(); cl = l[i - W + 1:i + 1].min()
        if ch - cl > c_ratio * atr[i]: continue
        # break within next 3 bars starting i+1
        for j in range(i + 1, min(i + 4, n)):
            ai = atr[j]
            if c[j] > ch + break_buf_atr * ai:
                side = 1; brk = h[j]; coil_lo = cl; coil_hi = ch
            elif c[j] < cl - break_buf_atr * ai:
                side = -1; brk = l[j]; coil_lo = cl; coil_hi = ch
            else:
                continue
            if sl_mode == "opp":
                sl = (coil_lo - 0.1 * ai) if side > 0 else (coil_hi + 0.1 * ai)
            else:
                sl = (brk - 0.5 * (ch - cl)) if side > 0 else (brk + 0.5 * (ch - cl))
            if side > 0:
                ent = c[j] if entry_mode == "market" else coil_hi
                if ent <= sl: break
                tp = ent + tp_r * (ent - sl)
                e_ts = int(ts[j] + T)
                rows.append(dict(entry_ts=e_ts, side=side, sl=sl, tp=tp, trig=(0.0 if entry_mode == "market" else ent),
                                 exp_ts=(0 if entry_mode == "market" else e_ts + valid_bars * T),
                                 ex_ts=e_ts + int(hold_h * HOUR), ref=ent, lb=(0.0 if entry_mode == "market" else 0.05 * ai)))
            else:
                ent = c[j] if entry_mode == "market" else coil_lo
                if ent >= sl: break
                tp = ent - tp_r * (sl - ent)
                e_ts = int(ts[j] + T)
                rows.append(dict(entry_ts=e_ts, side=side, sl=sl, tp=tp, trig=(0.0 if entry_mode == "market" else ent),
                                 exp_ts=(0 if entry_mode == "market" else e_ts + valid_bars * T),
                                 ex_ts=e_ts + int(hold_h * HOUR), ref=ent, lb=(0.0 if entry_mode == "market" else 0.05 * ai)))
            last_exit = e_ts + int(min(hold_h, 4) * HOUR)
            break
    return _mk(rows, entry_mode, T)


# ---------------------------------------------------------------- State Machine C
def sm_c_events(m5, anchor=(9, 30), close_ny=(16, 0), ib_bars=12, regime_buf_atr=0.1, sl_atr=0.5, tp_r=2.0,
                valid_bars=3, atr=None, ema_fast=20, ema_slow=50, exit_mode="ny_close"):
    """Trend-day pullback: after NY IB breakout aligned with VWAP & EMA, buy dips that reclaim VWAP (market next bar)."""
    ts = m5["ts"].astype(np.int64); o = m5["o"].astype(float); h = m5["h"].astype(float)
    l = m5["l"].astype(float); c = m5["c"].astype(float); tk = m5["ticks"].astype(float)
    if atr is None:
        atr = atr_map(m5, 15, 14)
    e1 = ema(c, ema_fast); e2 = ema(c, ema_slow)
    tp_arr = (h + l + c) / 3.0
    n = len(ts)
    days = np.unique(ts // DAY)
    rows = []
    for d in days:
        day0 = int(d) * DAY
        dd = dt.datetime.fromtimestamp(day0 / 1000, dt.timezone.utc).date()
        if dd.weekday() >= 5: continue
        t0 = ny_to_utc_ms(dd.year, dd.month, dd.day, anchor[0], anchor[1])
        tclose = ny_to_utc_ms(dd.year, dd.month, dd.day, close_ny[0], close_ny[1])
        a = np.searchsorted(ts, t0)
        if a >= n or ts[a] - t0 > 10 * 60000: continue
        jib = a + ib_bars
        if jib + 2 >= n or ts[jib] > tclose: continue
        ibh = h[a:jib].max(); ibl = l[a:jib].min()
        regime = 0
        cum_pv = 0.0; cum_v = 0.0
        last_event_end = 0
        for k in range(a, n):
            if ts[k] > tclose: break
            cum_pv += tp_arr[k] * tk[k]; cum_v += tk[k]
            vw = cum_pv / max(cum_v, 1.0)
            if k < jib: continue
            ai = atr[k]
            if ai <= 0: continue
            if regime > 0 and c[k] < vw: regime = 0
            if regime < 0 and c[k] > vw: regime = 0
            if regime == 0:
                if c[k] > ibh + regime_buf_atr * ai and c[k] > vw and e1[k] > e2[k]:
                    regime = 1
                elif c[k] < ibl - regime_buf_atr * ai and c[k] < vw and e1[k] < e2[k]:
                    regime = -1
                if regime != 0:
                    last_event_end = 0
            if regime != 0 and k + 1 < n and ts[k] >= last_event_end:
                if regime > 0 and l[k] <= vw and c[k] > vw:
                    sl = min(l[max(a, k - 5):k + 1]) - 0.2 * ai
                    risk = c[k] - sl
                    if 0 < risk <= 3.0 * ai:
                        e_ts = int(ts[k] + M5)
                        tp_px = c[k] + tp_r * risk
                        rows.append(dict(entry_ts=e_ts, side=1, sl=sl, tp=tp_px, trig=0.0, exp_ts=0,
                                         ex_ts=int(tclose), ref=c[k], lb=0.0))
                        last_event_end = e_ts + 4 * M5
                elif regime < 0 and h[k] >= vw and c[k] < vw:
                    sl = max(h[max(a, k - 5):k + 1]) + 0.2 * ai
                    risk = sl - c[k]
                    if 0 < risk <= 3.0 * ai:
                        e_ts = int(ts[k] + M5)
                        tp_px = c[k] - tp_r * risk
                        rows.append(dict(entry_ts=e_ts, side=-1, sl=sl, tp=tp_px, trig=0.0, exp_ts=0,
                                         ex_ts=int(tclose), ref=c[k], lb=0.0))
                        last_event_end = e_ts + 4 * M5
    return _mk(rows, "market")


def _mk(rows, entry_mode, T=M5):
    if not rows:
        return None
    n = len(rows)
    kind = 1 if entry_mode == "market" else 2 if entry_mode in ("retest", "limit") else 0
    # allow per-row ord kind? pass array? simlib simulate_events uses ev["ord_kind"] array possible; mk_ev takes scalar; set manually
    ev = mk_ev(np.array([r["entry_ts"] for r in rows], dtype=np.int64),
               np.array([r["side"] for r in rows], dtype=np.int8),
               sl=np.array([r["sl"] for r in rows]), tp=np.array([r["tp"] for r in rows]),
               exit_ts=np.array([r["ex_ts"] for r in rows], dtype=np.int64),
               max_hold_ms=int(48 * HOUR), trig=np.array([r["trig"] for r in rows]),
               expire_ts=np.array([r["exp_ts"] for r in rows], dtype=np.int64),
               ord_kind=kind, ref=np.array([r["ref"] for r in rows]),
               limit_buf=np.array([r["lb"] for r in rows]))
    # ensure limit_buf in ev (mk_ev only adds if limit_buf not None)
    return ev


def main():
    syms = [s for s in ["XAUUSD", "USTEC", "US30", "US500", "BTCUSD"]
            if any(os.path.exists(os.path.join(L.DATA, b, s, "M5.parquet")) for b in ("bars", "bars_ext"))]
    out = []
    for sym in syms:
        m5 = load_m5(sym)
        atr = atr_map(m5, 15, 14)
        # SM-A grid
        for levels in ("pdl_pdh", "asia", "both"):
            for mode in ("market", "retest"):
                for body_k in (0.6, 1.0):
                    for tp_r in (1.5, 2.5):
                        ev = sm_a_events(m5, levels=levels, K=6, body_k=body_k, entry_mode=mode, tp_r=tp_r, atr=atr)
                        tr = sim_p4(ev, sym) if ev is not None else []
                        if not tr: continue
                        out.append(f"{sym} SM_A lvl={levels} mode={mode} body={body_k} tp={tp_r} " + fmt_p4("", tr))
        print(f"SM_A done {sym}", flush=True)
        # SM-B grid
        for mode in ("market", "retest"):
            for cr in (1.5, 2.0, 2.5):
                for tp_r in (1.5, 2.5):
                    ev = sm_b_events(m5, W=8, c_ratio=cr, entry_mode=mode, tp_r=tp_r)
                    tr = sim_p4(ev, sym) if ev is not None else []
                    if not tr: continue
                    out.append(f"{sym} SM_B mode={mode} cr={cr} tp={tp_r} " + fmt_p4("", tr))
        print(f"SM_B done {sym}", flush=True)
        # SM-C grid (NY session only; BTC also NY anchor)
        for anchor in (((9, 30),) if sym != "XAUUSD" else ((9, 30), (8, 20))):
            for tp_r in (1.5, 2.5):
                for sl_atr in (0.3, 0.6):
                    ev = sm_c_events(m5, anchor=anchor, sl_atr=sl_atr, tp_r=tp_r, atr=atr)
                    tr = sim_p4(ev, sym) if ev is not None else []
                    if not tr: continue
                    out.append(f"{sym} SM_C anchor={anchor} sl={sl_atr} tp={tp_r} " + fmt_p4("", tr))
        print(f"SM_C done {sym}", flush=True)
    open(os.path.join(RES, "statemachines.txt"), "w", encoding="utf-8").write("\n".join(out) + "\n")
    print("saved", len(out))


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "smc":
        syms = [s for s in ["XAUUSD", "USTEC", "US30", "US500", "BTCUSD"]
                if any(os.path.exists(os.path.join(L.DATA, b, s, "M5.parquet")) for b in ("bars", "bars_ext"))]
        out = []
        for sym in syms:
            m5 = load_m5(sym); atr = atr_map(m5, 15, 14)
            anchors = [(9, 30), (8, 20)] if sym == "XAUUSD" else [(9, 30)]
            for anchor in anchors:
                for tp_r in (1.5, 2.5, 3.0):
                    for sl_atr in (0.5, 1.0):
                        ev = sm_c_events(m5, anchor=anchor, sl_atr=sl_atr, tp_r=tp_r, atr=atr)
                        tr = sim_p4(ev, sym) if ev is not None else []
                        if not tr: continue
                        out.append(f"{sym} SM_C2 anchor={anchor} sl={sl_atr} tp={tp_r} " + fmt_p4("", tr))
            print(f"SM_C2 done {sym}", flush=True)
        open(os.path.join(RES, "statemachines_c2.txt"), "w", encoding="utf-8").write("\n".join(out) + "\n")
    else:
        main()
