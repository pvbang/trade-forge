"""Causal rolling-percentile order-flow signals (trailing 252 trading days) + tick-exact evaluation."""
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


def roll_pct(v, win=252):
    """Percentile rank of v[i] among prior `win` valid observations (excluding i)."""
    out = np.full(len(v), np.nan)
    for i in range(len(v)):
        lo = max(0, i - win)
        w = v[lo:i]
        w = w[np.isfinite(w)]
        if len(w) >= 60 and np.isfinite(v[i]):
            out[i] = (np.sum(w <= v[i]) + 0.5) / (len(w) + 1.0)
    return out


def make(sym, hour, feats, side, q, sl_mult=1.0, hold_h=24, wds=None, win=252, lag_pct=False):
    micro, m5, F = ctx(sym)
    mm = micro[(micro["ts"] % L.DAY) == hour * 3600000].sort_values("ts").reset_index(drop=True)
    Fd = derived(mm); tsm = mm["ts"].to_numpy().astype(np.int64)
    if wds is None:
        wds = (0, 1, 2, 3, 4, 5, 6) if sym == "BTCUSD" else (0, 1, 2, 3)
    wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in tsm])
    elig = np.isin(wd, list(wds))
    if isinstance(feats, str): feats = [feats]
    pct = np.zeros(len(tsm)); cnt = np.zeros(len(tsm)); allok = np.ones(len(tsm), bool)
    for f in feats:
        r = roll_pct(Fd[f], win)
        allok &= np.isfinite(r)
        pct += np.nan_to_num(r, nan=0.0); cnt += 1
    pct = pct / cnt
    m = elig & allok & ((pct >= q) if side > 0 else (pct <= q))
    idx = np.flatnonzero(m)
    et = tsm[idx] + L.M5
    d1 = F["d1"]; atr1 = F["atr"]; d1_close_ts = d1["ts"] + L.DAY
    k = np.searchsorted(d1_close_ts, et, side="right") - 1
    atrd1 = np.where((k >= 0) & (k < len(atr1)), atr1[np.clip(k, 0, len(atr1) - 1)], np.nan)
    j = np.searchsorted(m5["ts"], et - L.M5, side="left")
    ok = (j < len(m5["ts"])) & np.isfinite(atrd1) & (atrd1 > 0)
    et, atrd1, j = et[ok], atrd1[ok], j[ok]
    ref = m5["c"][j]
    sd = np.full(len(et), side, dtype=np.int8)
    sl = np.where(sd > 0, ref - sl_mult * atrd1, ref + sl_mult * atrd1)
    ev = mk_ev(et, sd, sl, tp=None, exit_ts=et + hold_h * L.HOUR, max_hold_ms=np.full(len(et), int((hold_h + 1) * L.HOUR), dtype=np.int64), ref=ref)
    return ev


def validate(sym, ev, name, full=True):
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
    out.append(f"  OUTLIER5%wins: n={mo['n']} PF={mo['pf']:.2f} netR={mo['net_r']:+.1f} expR={mo['exp_r']:+.3f}")
    if full:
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
    out = []
    # XAUUSD hour scan with 2-feature combo rolling pct
    for hour in (0, 4, 7, 13, 16, 20):
        for feats in (["quote_n"], ["w_imb"], ["quote_n", "w_imb"], ["quote_n", "w_imb", "eff_xtick"], ["quote_n", "w_imb", "eff_xtick", "run_imb"]):
            ev = make("XAUUSD", hour, feats, 1, 0.80)
            tr = sim(ev, "XAUUSD")
            out.append(fmt_stats(f"XAU h{hour:02d} {'+'.join(feats)} pct>=80", tr, days=2189))
    # US500 16 disp_shift & combos
    for hour in (12, 16, 20):
        for feats in (["disp_shift"], ["disp_shift", "burst"], ["disp_shift", "tick_skew"]):
            ev = make("US500", hour, feats, 1, 0.80)
            tr = sim(ev, "US500")
            out.append(fmt_stats(f"US500 h{hour:02d} {'+'.join(feats)} pct>=80", tr, days=2189))
    # USDJPY 16
    for hour in (12, 16, 20):
        for feats in (["ofi_n"], ["ofi_n", "disp_shift"], ["disp_shift"]):
            ev = make("USDJPY", hour, feats, 1, 0.80)
            tr = sim(ev, "USDJPY")
            out.append(fmt_stats(f"JPY h{hour:02d} {'+'.join(feats)} pct>=80", tr, days=2189))
    txt = "\n".join(out)
    open(os.path.join(RES, "flow_roll_scan.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
