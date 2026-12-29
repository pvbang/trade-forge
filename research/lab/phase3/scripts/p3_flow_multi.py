"""Tick-exact test of daily (00:05 UTC) order-flow-conditioned 24h trades across assets."""
import os, sys, datetime as dt, argparse
import numpy as np, pyarrow.parquet as pq
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p3lib as L
from p3_events import mk_ev, sim, fmt_stats, folds
from p3_nr4_deep import prep
from p3_flow_ic import derived
from simlib import simulate_events, metrics, simulate_pair
import valid
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
P3 = os.path.join(ROOT, "data", "phase3")
RES = os.path.join(ROOT, "phase3", "results")
_CACHE = {}


def ctx(sym):
    if sym not in _CACHE:
        micro = pq.read_table(os.path.join(P3, f"micro_hours_{sym}.parquet")).to_pandas()
        m5 = L.load_m5(sym); F = prep(sym)
        _CACHE[sym] = (micro, m5, F)
    return _CACHE[sym]


def build(sym, feat, side, q, hour=0, hold_h=24, sl_mult=1.0, wds=(0, 1, 2, 3), cooldown_h=None):
    micro, m5, F = ctx(sym)
    micro = micro[(micro["ts"] % L.DAY) == hour * 3600000].sort_values("ts").reset_index(drop=True)
    Fd = derived(micro)
    ts_micro = micro["ts"].to_numpy().astype(np.int64)
    v = Fd[feat]
    fin = np.isfinite(v)
    thr = np.quantile(v[fin], q)
    m = fin & ((v >= thr) if q >= 0.5 else (v <= thr))
    # weekday filter
    if wds is not None:
        wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in ts_micro])
        m &= np.isin(wd, list(wds))
    idx = np.flatnonzero(m)
    if cooldown_h:
        keep = []; last = -10**18
        for i in idx:
            if ts_micro[i] - last >= cooldown_h * 3600000:
                keep.append(i); last = ts_micro[i]
        idx = np.array(keep, dtype=np.int64)
    if len(idx) == 0: return None, None
    et = ts_micro[idx] + L.M5
    # ensure M5 bar exists at ts (signal bar)
    d1 = F["d1"]; atr1 = F["atr"]; d1_close_ts = d1["ts"] + L.DAY
    k = np.searchsorted(d1_close_ts, et, side="right") - 1
    atrd1 = np.where((k >= 0) & (k < len(atr1)), atr1[np.clip(k, 0, len(atr1) - 1)], np.nan)
    ok = np.isfinite(atrd1) & (atrd1 > 0)
    et, atrd1, idx = et[ok], atrd1[ok], idx[ok]
    # reference: M5 close at signal bar
    j = np.searchsorted(m5["ts"], et - L.M5, side="left")
    okj = (j < len(m5["ts"]))
    et, atrd1, idx, j = et[okj], atrd1[okj], idx[okj], j[okj]
    ref = m5["c"][j]
    sd = np.full(len(et), side, dtype=np.int8)
    sl = np.where(sd > 0, ref - sl_mult * atrd1, ref + sl_mult * atrd1)
    xt = et + hold_h * L.HOUR
    ev = mk_ev(et, sd, sl, tp=None, exit_ts=xt, max_hold_ms=np.full(len(et), int((hold_h + 1) * L.HOUR), dtype=np.int64), ref=ref)
    return ev, idx


def validate(sym, ev, name="", quick=False):
    tr = sim(ev, sym)
    out = [fmt_stats(name, tr, days=2189)]
    if not tr: return tr, out
    st = []
    for lo, hi, lab in folds(): st += [t for t in tr if lo <= t["entry_ts"] < hi]
    out.append("  STITCH23-26 " + fmt_stats("", st, days=1461, show_years=False))
    b = valid.split_bounds()
    for k in ("IS", "VAL", "OOS"):
        out.append(f"  {k} " + fmt_stats("", valid.trades_in(tr, *b[k]), show_years=False))
    mo = valid.outlier_test(tr, 0.05)
    out.append(f"  OUTLIER top5%wins: n={mo['n']} PF={mo['pf']:.2f} netR={mo['net_r']:+.1f}")
    cc = dict(L.COST[sym])
    for mult in (1.5, 2.0):
        c2 = dict(L.COST[sym])
        for key in ("slip_entry", "slip_exit", "comm_round_turn", "swap_night"): c2[key] *= mult
        c2["extra_spread"] = (mult - 1.0) * L.COST[sym]["stress_spread"]
        m = metrics(simulate_events(ev, sym, cost=c2))
        out.append(f"  STRESS {mult:.1f}x: PF={m['pf']:.2f} netR={m['net_r']:+.1f} expR={m['exp_r']:+.3f}")
    if not quick:
        R0, R1 = simulate_pair(ev, sym, cost=L.COST[sym])
        rng = np.random.default_rng(20261228); n = len(R0); obs = float(R0.sum())
        mc = np.array([np.where(rng.random(n) < 0.5, R1, R0).sum() for _ in range(1000)])
        p = (np.sum(mc >= obs) + 1) / 1001.0
        out.append(f"  MC random side: obs={obs:+.1f} mean={mc.mean():+.1f} p={p:.4f}")
    return tr, out


def main():
    ap = argparse.ArgumentParser()
    a = ap.parse_args()
    tests = [
        # sym, feature, side, q, hour, hold, sl, wds
        ("XAUUSD", "run_imb", 1, 0.80, 0, 24, 1.0, (0, 1, 2, 3)),
        ("XAUUSD", "t_high", 1, 0.80, 0, 24, 1.0, (0, 1, 2, 3)),
        ("XAUUSD", "quote_n", 1, 0.80, 0, 24, 1.0, (0, 1, 2, 3)),
        ("XAUUSD", "w_imb", 1, 0.80, 0, 24, 1.0, (0, 1, 2, 3)),
        ("US500", "burst", 1, 0.20, 0, 24, 1.0, (0, 1, 2, 3)),
        ("US500", "burst", -1, 0.80, 0, 24, 1.0, (0, 1, 2, 3)),
        ("US500", "tick_skew", 1, 0.80, 0, 24, 1.0, (0, 1, 2, 3)),
        ("US500", "n_ticks", 1, 0.80, 0, 24, 1.0, (0, 1, 2, 3)),
        ("BTCUSD", "tick_skew", 1, 0.80, 0, 24, 1.0, None),
        ("BTCUSD", "tick_skew", 1, 0.80, 0, 24, 1.0, (0, 1, 2, 3, 4, 5, 6)),
        ("BTCUSD", "tick_skew", -1, 0.20, 0, 24, 1.0, None),
        ("XAGUSD", "quote_n", 1, 0.80, 0, 24, 1.0, (0, 1, 2, 3)),
        ("XAGUSD", "disp_shift", 1, 0.20, 0, 24, 1.0, (0, 1, 2, 3)),
        ("XAGUSD", "run_imb", 1, 0.80, 0, 24, 1.0, (0, 1, 2, 3)),
    ]
    out = []
    for (sym, feat, side, q, hour, hold, slm, wds) in tests:
        ev, idx = build(sym, feat, side, q, hour, hold, slm, wds)
        name = f"{sym} {feat} {'L' if side>0 else 'S'} q{int(q*100)} h{hold} sl{slm} wd{len(wds) if wds else 'all'}"
        if ev is None:
            out.append(name + " n=0"); print(out[-1]); continue
        tr, ls = validate(sym, ev, name, quick=False)
        out += ls
        print("\n".join(ls), flush=True)
    open(os.path.join(RES, "flow_multi.txt"), "w", encoding="utf-8").write("\n".join(out))


if __name__ == "__main__":
    main()
