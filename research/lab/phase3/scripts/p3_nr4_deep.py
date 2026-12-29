"""Deep evaluation: XAUUSD NR-n narrow-range day long in D1 uptrend (volatility contraction -> expansion)."""
import os, sys, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts"))
import p3lib as L
from p3_events import mk_ev, sim, fmt_stats, folds
from simlib import simulate_events, metrics
import valid
RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def prep(sym):
    m5 = L.load_m5(sym)
    day = m5["ts"] // L.DAY
    u, cnt = np.unique(day, return_counts=True)
    d1 = L.resample_m5(m5, 1440)
    keep = np.isin(d1["ts"] // L.DAY, u[cnt >= 100])
    d1 = {k: v[keep] for k, v in d1.items()}
    c, h, l = d1["c"], d1["h"], d1["l"]; n = len(c)
    pc = np.concatenate(([np.nan], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    atr = np.full(n, np.nan)
    for i in range(14, n): atr[i] = np.mean(tr[i - 13:i + 1])
    return dict(m5=m5, d1=d1, c=c, h=h, l=l, atr=atr, n=n)


def events(F, nr=4, trend_win=200, sl_mult=1.5, tp_r=0.0, hold_days=3, direction="long", max_hold_extra=0):
    c, h, l, atr, ts = F["c"], F["h"], F["l"], F["atr"], F["d1"]["ts"]
    n = F["n"]; rng = h - l
    nr_flag = np.zeros(n, bool)
    for i in range(nr, n):
        nr_flag[i] = rng[i] <= np.min(rng[i - nr + 1:i + 1]) + 1e-12
    sma = np.full(n, np.nan)
    cs = np.cumsum(np.concatenate(([0.0], c)))
    sma[trend_win - 1:] = (cs[trend_win:] - cs[:-trend_win]) / trend_win
    if direction == "long":
        sig = nr_flag & (c > sma) & np.isfinite(atr)
        sd = np.ones(n, np.int8)
    else:
        sig = nr_flag & (c < sma) & np.isfinite(atr)
        sd = -np.ones(n, np.int8)
    idx = np.flatnonzero(sig)
    et = ts[idx] + L.DAY
    sd = sd[idx]
    ref = c[idx]
    sl = np.where(sd > 0, ref - sl_mult * atr[idx], ref + sl_mult * atr[idx])
    tp = np.where(sd > 0, ref + tp_r * sl_mult * atr[idx], ref - tp_r * sl_mult * atr[idx]) if tp_r > 0 else np.zeros(len(idx))
    ev = mk_ev(et, sd, sl, tp=tp, max_hold_ms=np.full(len(idx), hold_days * L.DAY, dtype=np.int64), ref=ref)
    return ev


def full(sym, F, **kw):
    ev = events(F, **kw)
    tr = sim(ev, sym)
    lines = [fmt_stats(f"{sym} NRkw={kw}", tr, days=2189)]
    st = []
    for lo, hi, lab in folds(): st += [t for t in tr if lo <= t["entry_ts"] < hi]
    lines.append("STITCH 2023-26: " + fmt_stats("stitched", st, days=1461, show_years=False))
    b = valid.split_bounds()
    for k in ("IS", "VAL", "OOS"):
        lines.append(fmt_stats(f"SEG {k}", valid.trades_in(tr, *b[k]), show_years=False))
    mo = valid.outlier_test(tr, 0.05)
    lines.append(f"OUTLIER top5% wins: n={mo['n']} PF={mo['pf']:.2f} netR={mo['net_r']:+.1f} expR={mo['exp_r']:+.3f}")
    R = np.array([t["R"] for t in tr]); wins = np.sort(R[R > 0])[::-1]; k5 = max(1, int(np.ceil(len(R) * 0.05)))
    lines.append(f"wins n={len(wins)} avg={wins.mean():+.2f} top5%({k5}) sum={wins[:k5].sum():.1f}R gross={wins.sum():.1f}R share={100*wins[:k5].sum()/max(wins.sum(),1e-9):.1f}%")
    for mult in (1.5, 2.0):
        cc = dict(L.COST[sym]); 
        for key in ("slip_entry", "slip_exit", "comm_round_turn", "swap_night"): cc[key] *= mult
        cc["extra_spread"] = (mult - 1.0) * L.COST[sym]["stress_spread"]
        tm = simulate_events(ev, sym, cost=cc); m = metrics(tm)
        lines.append(f"STRESS {mult:.1f}x: PF={m['pf']:.2f} netR={m['net_r']:+.1f} expR={m['exp_r']:+.3f}")
    end = valid.ms("2026-12-27") + L.DAY
    for nm, dd in (("12M", 365), ("6M", 182)):
        lines.append(fmt_stats(f"RECENT {nm}", valid.trades_in(tr, end - dd * L.DAY, end), show_years=False))
    # MC random direction
    R0, R1 = simulate_pair_safe(ev, sym)
    rng = np.random.default_rng(20261228); nn = len(R0); obs = float(R0.sum())
    mc = np.array([np.where(rng.random(nn) < 0.5, R1, R0).sum() for _ in range(1000)])
    p = (np.sum(mc >= obs) + 1) / 1001.0
    lines.append(f"MC random side: obs={obs:+.1f} mc_mean={mc.mean():+.1f} sd={mc.std():.1f} p={p:.4f}")
    return tr, lines


def simulate_pair_safe(ev, sym):
    from simlib import simulate_pair
    try:
        R0, R1 = simulate_pair(ev, sym, cost=L.COST[sym])
    except Exception:
        R0 = np.zeros(len(ev["entry_ts"])); R1 = np.zeros(len(ev["entry_ts"]))
    return R0, R1


def main():
    sym = "XAUUSD"
    F = prep(sym)
    out = []
    tr, ls = full(sym, F, nr=4, trend_win=200, sl_mult=1.5, tp_r=0.0, hold_days=3)
    out += ls
    print("\n".join(ls))
    out.append("\n-- NRn x trend window plateau (sl1.5 tp0 h3): netR/PF/n --")
    for nr in (3, 4, 5, 6, 7):
        row = []
        for tw in (50, 100, 150, 200, 250):
            e = events(F, nr=nr, trend_win=tw)
            t = sim(e, sym); m = metrics(t)
            row.append(f"{m['net_r']:+5.1f}/{m['pf']:.2f}/{m['n']}")
        out.append(f" NR{nr}: " + " | ".join(row))
    out.append("\n-- NR4 trend200: SL x hold (netR/PF) --")
    for slm in (1.0, 1.25, 1.5, 2.0, 2.5):
        row = []
        for hd in (1, 2, 3, 5):
            e = events(F, nr=4, trend_win=200, sl_mult=slm, hold_days=hd)
            t = sim(e, sym); m = metrics(t)
            row.append(f"{m['net_r']:+5.1f}/{m['pf']:.2f}")
        out.append(f" sl{slm}: " + " | ".join(row))
    out.append("\n-- NR4 trend200: TP variants --")
    for tpr in (0.0, 1.0, 1.5, 2.0, 3.0):
        e = events(F, nr=4, trend_win=200, sl_mult=1.5, tp_r=tpr, hold_days=3)
        t = sim(e, sym); m = metrics(t)
        out.append(f" tp{tpr}: n={m['n']} netR={m['net_r']:+.1f} PF={m['pf']:.2f} WR={100*m['wr']:.1f}%")
    out.append("\n-- NR4 long vs short --")
    for dr in ("long", "short"):
        e = events(F, nr=4, trend_win=200, sl_mult=1.5, hold_days=3, direction=dr)
        t = sim(e, sym); m = metrics(t)
        out.append(f" {dr}: n={m['n']} netR={m['net_r']:+.1f} PF={m['pf']:.2f} WR={100*m['wr']:.1f}%")
    txt = "\n".join(out)
    open(os.path.join(RES, "nr4_deep_XAUUSD.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
