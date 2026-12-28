"""Faithful tick-exact replica of Quantum Neon Trend Pullback ATR (TrendEngine.mqh): M15 closed-bar ATR trail from +0.5R,
2.5*ATR14(M15) distance, 20-point tighten, 96-bar time exit, no TP. Corrects the tick-trail approximation of p4_qn_engines."""
import os, sys, pickle
import numpy as np
from numba import njit
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import L, DAY, HOUR, M5, COST, load_m5, metrics_p4, fmt_p4, stitched_summary, drop_top5
from p3lib import resample_m5
from p4_qn_engines import trend_events, atr_sma
from p4_pyramid import _nights_between
from simlib import load_ticks, _dst_table

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
M15 = 15 * 60000


@njit(cache=True)
def _sim_trend_year(ts, bid, ask, t15, c15, a15,
                    entry_ts, side, sl, max_hold_ms,
                    slip_entry, slip_exit, comm_rt, swap_night, dst, triple,
                    trail_start_r, trail_mult, tighten):
    n = len(ts); ne = len(entry_ts); n15 = len(t15)
    out = np.zeros((ne, 5))  # R, exit_idx_ts, reason, entry_px, exit_px
    for k in range(ne):
        i0 = np.searchsorted(ts, entry_ts[k], side='left')
        if i0 >= n:
            out[k, 2] = -1; continue
        sd = side[k]
        if sd > 0:
            entry = ask[i0] + slip_entry
        else:
            entry = bid[i0] - slip_entry
        risk = (entry - sl[k]) if sd > 0 else (sl[k] - entry)
        if risk <= 0.0:
            out[k, 2] = -1; continue
        cur_sl = sl[k]
        ets = ts[i0]
        # last M15 bar closed at entry time
        jb = np.searchsorted(t15 + 900000, ets, side='right') - 1
        done = False
        for i in range(i0, n):
            t = ts[i]; b = bid[i]; a = ask[i]
            # SL
            if sd > 0:
                if b <= cur_sl:
                    out[k, 0] = ((cur_sl - slip_exit - entry) - comm_rt - swap_night * _nights_between(int(ets), int(t), dst, triple)) / risk
                    out[k, 1] = t; out[k, 2] = 0; out[k, 3] = entry; out[k, 4] = cur_sl - slip_exit
                    done = True; break
            else:
                if a >= cur_sl:
                    out[k, 0] = ((entry - (cur_sl + slip_exit)) - comm_rt - swap_night * _nights_between(int(ets), int(t), dst, triple)) / risk
                    out[k, 1] = t; out[k, 2] = 0; out[k, 3] = entry; out[k, 4] = cur_sl + slip_exit
                    done = True; break
            # closed M15 bars -> trail
            while jb + 1 < n15 and t15[jb + 1] + 900000 <= t:
                jb += 1
                ref = c15[jb]; a14 = a15[jb]
                if a14 > 0.0:
                    rm = (ref - entry) / risk * sd
                    if rm >= trail_start_r:
                        if sd > 0:
                            nsl = ref - trail_mult * a14
                            if nsl > cur_sl + tighten:
                                cur_sl = nsl
                        else:
                            nsl = ref + trail_mult * a14
                            if nsl < cur_sl - tighten or cur_sl == 0.0:
                                cur_sl = nsl
            # time exit
            if t - ets >= max_hold_ms[k]:
                if sd > 0:
                    px = b - slip_exit
                    out[k, 0] = ((px - entry) - comm_rt - swap_night * _nights_between(int(ets), int(t), dst, triple)) / risk
                else:
                    px = a + slip_exit
                    out[k, 0] = ((entry - px) - comm_rt - swap_night * _nights_between(int(ets), int(t), dst, triple)) / risk
                out[k, 1] = t; out[k, 2] = 2; out[k, 3] = entry; out[k, 4] = px
                done = True; break
        if not done:
            out[k, 2] = 3
    return out


def run_trend(symbol="XAUUSD", cost=None, trail_mult=2.5, trail_start_r=0.5, tighten=0.02, max_hold_ms=None, ev=None):
    c = dict(COST[symbol]); c.update(cost or {})
    if ev is None:
        m5 = load_m5(symbol)
        ev = trend_events(m5, symbol)
    m5 = load_m5(symbol)
    b15 = resample_m5(m5, 15)
    t15 = b15["ts"].astype(np.int64); c15 = b15["c"].astype(float)
    h15 = b15["h"].astype(float); l15 = b15["l"].astype(float)
    a15 = atr_sma(h15, l15, c15, 14)
    a15 = np.nan_to_num(a15, nan=0.0)
    dst = _dst_table()
    n = len(ev["entry_ts"])
    order = np.argsort(ev["entry_ts"], kind="stable")
    E = {k: np.asarray(v)[order] for k, v in ev.items()}
    side_all = E["side"].astype(np.int8)
    et_all = E["entry_ts"].astype(np.int64)
    sl_all = E["sl"].astype(np.float64)
    mh_all = (E["max_hold_ms"].astype(np.int64) if max_hold_ms is None else np.full(n, max_hold_ms, dtype=np.int64))
    import datetime as dt
    yrs = np.array([dt.datetime.fromtimestamp(t / 1000, dt.timezone.utc).year for t in et_all])
    res = np.zeros((n, 5)); res[:, 2] = -1
    for yr in np.unique(yrs):
        idx = np.flatnonzero(yrs == yr)
        tk = load_ticks(symbol, int(yr))
        if tk is None: continue
        ts = tk["ts"].astype(np.int64); bid = tk["bid"].astype(np.float64); ask = tk["ask"].astype(np.float64)
        r = _sim_trend_year(ts, bid, ask, t15, c15, a15,
                            et_all[idx], side_all[idx], sl_all[idx], mh_all[idx],
                            c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"], dst,
                            float(c.get("triple_swap", 0)), float(trail_start_r), float(trail_mult), float(tighten))
        res[idx] = r
    trades = []
    for k in range(n):
        if res[k, 2] < 0: continue
        trades.append(dict(entry_ts=int(et_all[k]), exit_ts=int(res[k, 1]), side=int(side_all[k]),
                           R=float(res[k, 0]), reason=int(res[k, 2]), idx=int(order[k])))
    return trades, ev


def main():
    out = []
    tr, ev = run_trend("XAUUSD")
    out.append(fmt_p4("QN TrendPullback FAITHFUL M15 trail", tr))
    out.append("  " + stitched_summary("QN Trend", tr))
    k5, net5, pf5 = drop_top5(tr)
    out.append(f"  OUTLIER dropTop5%: netR={net5:+.1f} PF={pf5:.2f}")
    for mult in (1.5, 2.0):
        base = COST["XAUUSD"]
        c = dict(extra_spread=(mult - 1) * base["stress_spread"], slip_entry=base["slip_entry"] * mult,
                 slip_exit=base["slip_exit"] * mult, comm_round_turn=base["comm_round_turn"] * mult)
        trs, _ = run_trend("XAUUSD", cost=c, ev=ev)
        out.append(f"  STRESS {mult}x " + fmt_p4("", trs))
    # variants: no trail, different trail mult
    for tm in (0.0, 1.5, 3.5):
        trv, _ = run_trend("XAUUSD", trail_mult=(tm if tm > 0 else 2.5), trail_start_r=(0.5 if tm > 0 else 99.0), ev=ev)
        out.append(fmt_p4(f"QN Trend trail_mult={tm}", trv))
    # MC random side (use runs of no-trail? proper: flip events around ref=sl? Use simulate_pair_safe on ev with no mgmt approx)
    txt = "\n".join(out)
    print(txt, flush=True)
    open(os.path.join(RES, "trend_faithful.txt"), "w", encoding="utf-8").write(txt + "\n")
    outd = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase4")
    os.makedirs(outd, exist_ok=True)
    with open(os.path.join(outd, "trend_faithful_trades.pkl"), "wb") as f:
        pickle.dump(tr, f)


if __name__ == "__main__":
    main()
