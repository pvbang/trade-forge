"""Tick-exact verification + plateau of screened order-flow daily candidates."""
import os, sys, datetime as dt
import numpy as np, pyarrow.parquet as pq
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p3lib as L
from p3_events import mk_ev, sim, fmt_stats, folds
from p3_flow_ic import derived
from p3_nr4_deep import prep
from simlib import simulate_events, metrics
from p3_events import simulate_pair_safe as simulate_pair
import valid
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
P3 = os.path.join(ROOT, "data", "phase3"); RES = os.path.join(ROOT, "phase3", "results")
_C = {}


def ctx(sym):
    if sym not in _C:
        micro = pq.read_table(os.path.join(P3, f"micro_hours_{sym}.parquet")).to_pandas()
        _C[sym] = (micro, L.load_m5(sym), prep(sym))
    return _C[sym]


def make(sym, hour, feat, side, q, sl_mult=1.0, hold_h=24, wds=None, extra_thr=None):
    micro, m5, F = ctx(sym)
    mm = micro[(micro["ts"] % L.DAY) == hour * 3600000].sort_values("ts").reset_index(drop=True)
    Fd = derived(mm); Fd["combo"] = sum(np.argsort(np.argsort(np.nan_to_num(Fd[f], nan=0.0))) for f in extra_thr) / len(extra_thr) if extra_thr else None
    tsm = mm["ts"].to_numpy().astype(np.int64)
    if wds is None:
        wds = (0, 1, 2, 3, 4, 5, 6) if sym == "BTCUSD" else (0, 1, 2, 3)
    wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in tsm])
    elig = np.isin(wd, list(wds))
    if extra_thr:
        # mean rank of several features: rank over eligible rows
        sc = np.zeros(len(tsm)); cnt = np.zeros(len(tsm))
        for f in extra_thr:
            v = Fd[f]; ok = np.isfinite(v) & elig
            r = np.full(len(v), 0.5); r[ok] = (np.argsort(np.argsort(v[ok])) + 0.5) / ok.sum()
            sc += np.where(ok, r, 0.5); cnt += ok
        v = sc / np.maximum(cnt, 1)
        fin = elig & (cnt == len(extra_thr))
    else:
        v = Fd[feat]; fin = elig & np.isfinite(v)
    thr = np.quantile(v[fin], q)
    m = fin & ((v >= thr) if q >= 0.5 else (v <= thr))
    idx = np.flatnonzero(m)
    et = tsm[idx] + L.M5
    d1 = F["d1"]; atr1 = F["atr"]; d1_close_ts = d1["ts"] + L.DAY
    k = np.searchsorted(d1_close_ts, et, side="right") - 1
    atrd1 = np.where((k >= 0) & (k < len(atr1)), atr1[np.clip(k, 0, len(atr1) - 1)], np.nan)
    j = np.searchsorted(m5["ts"], et - L.M5, side="left")
    ok = (j < len(m5["ts"])) & np.isfinite(atrd1) & (atrd1 > 0)
    # ensure exit timestamp next day bar exists (skip Friday weekend for non-BTC); for others already Mon-Thu so next day exists
    et, atrd1, j = et[ok], atrd1[ok], j[ok]
    ref = m5["c"][j]
    sd = np.full(len(et), side, dtype=np.int8)
    sl = np.where(sd > 0, ref - sl_mult * atrd1, ref + sl_mult * atrd1)
    ev = mk_ev(et, sd, sl, tp=None, exit_ts=et + hold_h * L.HOUR, max_hold_ms=np.full(len(et), int((hold_h + 1) * L.HOUR), dtype=np.int64), ref=ref)
    return ev


def validate(sym, ev, name):
    tr = sim(ev, sym)
    out = [fmt_stats(name, tr, days=2189)]
    if not tr: return tr, out
    st = []
    for lo, hi, lab in folds(): st += [t for t in tr if lo <= t["entry_ts"] < hi]
    out.append("  STITCH " + fmt_stats("", st, days=1461, show_years=False))
    b = valid.split_bounds()
    for kk in ("IS", "VAL", "OOS"):
        out.append(f"  {kk} " + fmt_stats("", valid.trades_in(tr, *b[kk]), show_years=False))
    mo = valid.outlier_test(tr, 0.05)
    out.append(f"  OUTLIER5%wins: n={mo['n']} PF={mo['pf']:.2f} netR={mo['net_r']:+.1f}")
    for mult in (1.5, 2.0):
        c2 = dict(L.COST[sym])
        for key in ("slip_entry", "slip_exit", "comm_round_turn", "swap_night"): c2[key] *= mult
        c2["extra_spread"] = (mult - 1.0) * L.COST[sym]["stress_spread"]
        m = metrics(simulate_events(ev, sym, cost=c2))
        out.append(f"  STRESS {mult:.1f}x: PF={m['pf']:.2f} netR={m['net_r']:+.1f} expR={m['exp_r']:+.3f}")
    R0, R1 = simulate_pair(ev, sym, cost=L.COST[sym])
    rng = np.random.default_rng(20261228); n = len(R0); obs = float(R0.sum())
    mc = np.array([np.where(rng.random(n) < 0.5, R1, R0).sum() for _ in range(1000)])
    p = (np.sum(mc >= obs) + 1) / 1001.0
    out.append(f"  MC random side: obs={obs:+.1f} mean={mc.mean():+.1f} p={p:.4f}")
    return tr, out


def main():
    cands = [
        ("XAUUSD", 4, "quote_n", 1, 0.80, {}),
        ("XAUUSD", 4, "eff_xtick", 1, 0.80, {}),
        ("XAUUSD", 4, "combo", 1, 0.80, {"extra_thr": ["quote_n", "eff_xtick", "w_imb", "run_imb"]}),
        ("XAUUSD", 4, "combo2", 1, 0.80, {"extra_thr": ["quote_n", "w_imb"]}),
        ("USDJPY", 16, "ofi_n", 1, 0.80, {}),
        ("USDJPY", 16, "disp_shift", 1, 0.80, {}),
        ("USDJPY", 16, "t_high", 1, 0.80, {}),
        ("EURUSD", 20, "run_imb", -1, 0.80, {}),
        ("EURUSD", 4, "n_ticks", 1, 0.80, {}),
        ("US500", 16, "disp_shift", 1, 0.80, {}),
        ("GBPUSD", 16, "eff", -1, 0.80, {}),
        ("XAUUSD", 0, "run_imb", 1, 0.80, {}),
    ]
    out = []
    for (sym, hour, feat, side, q, kw) in cands:
        ev = make(sym, hour, feat, side, q, **kw)
        name = f"{sym} {hour:02d}:05 {feat} {'L' if side>0 else 'S'} q{int(q*100)} sl1 h24"
        tr, ls = validate(sym, ev, name)
        out += ls
        print("\n".join(ls), flush=True)
        # plateau: q thresholds
        plates = []
        for qq in (0.60, 0.70, 0.75, 0.80, 0.85, 0.90):
            e2 = make(sym, hour, feat, side, qq, **kw)
            t2 = sim(e2, sym); m = metrics(t2)
            plates.append(f"q{int(qq*100)}:{m['pf']:.2f}/{m['net_r']:+.1f}")
        out.append("  PLATEAU " + " ".join(plates))
        print(out[-1], flush=True)
    open(os.path.join(RES, "flow_verify.txt"), "w", encoding="utf-8").write("\n".join(out))


if __name__ == "__main__":
    main()
