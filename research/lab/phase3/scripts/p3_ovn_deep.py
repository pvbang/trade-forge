"""Deep-dive & validation of XAUUSD overnight long (21:00 UTC -> next 13:00 UTC, hard SL, swap+triple Wed)."""
import os, sys, argparse, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts"))
import p3lib as L
from p3_events import mk_ev, sim, fmt_stats, folds
from simlib import simulate_events, simulate_pair, metrics
import valid

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def ctx(sym):
    m5 = L.load_m5(sym)
    day = m5["ts"] // L.DAY
    u, cnt = np.unique(day, return_counts=True)
    d1 = L.resample_m5(m5, 1440)
    keep = np.isin(d1["ts"] // L.DAY, u[cnt >= 100])
    d1 = {k: v[keep] for k, v in d1.items()}
    return m5, d1


def atr_arr(bars, n=14):
    h, l, c = bars["h"], bars["l"], bars["c"]
    pc = np.concatenate(([np.nan], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    out = np.full(len(c), np.nan)
    for i in range(n, len(c)): out[i] = np.mean(tr[i - n + 1:i + 1])
    return out


def has_bar(m5, t0, tol=45 * 60000):
    j = np.searchsorted(m5["ts"], t0, side="left")
    return (j < len(m5["ts"])) & (m5["ts"][np.minimum(j, len(m5["ts"]) - 1)] - t0 <= tol)


def build_events(sym, F, entry_h=21.0, exit_h=13.0, sl_mult=0.75, sl_src="d1", tp_r=0.0, direction=1,
                 sessions=None):
    m5, d1 = F["m5"], F["d1"]
    atr1 = F["atr1"]; atr4 = F.get("atr4")
    ts = m5["ts"]
    d0 = int(ts[0] // L.DAY) + 1; d1e = int(ts[-1] // L.DAY)
    dates = np.arange(d0, d1e)
    et = dates * L.DAY + int(round(entry_h * 3600000))
    if sessions is not None:
        wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in et])
        et = et[np.isin(wd, sessions)]
    keep = has_bar(m5, et)
    et = et[keep]
    # exit: next day at exit_h (if exit_h <= entry_h, add a day)
    day_base = (et // L.DAY) * L.DAY
    xt = day_base + (L.DAY if exit_h <= entry_h else 0) + int(round(exit_h * 3600000))
    # last closed bar features
    if sl_src == "d1":
        cts = d1["ts"] + L.DAY; av_all = atr1
    else:
        cts = F["h4_ts"] + 4 * L.HOUR; av_all = atr4
    j = np.searchsorted(cts, et, side="right") - 1
    av = np.where((j >= 0) & (j < len(av_all)), av_all[np.clip(j, 0, len(av_all) - 1)], np.nan)
    k = np.searchsorted(ts, et, side="left") - 1
    ref = m5["c"][np.clip(k, 0, len(ts) - 1)]
    ok = np.isfinite(av) & (av > 0)
    et, xt, av, ref = et[ok], xt[ok], av[ok], ref[ok]
    sd = np.full(len(et), direction, dtype=np.int8)
    sl = np.where(sd > 0, ref - sl_mult * av, ref + sl_mult * av)
    tp = np.where(sd > 0, ref + tp_r * sl_mult * av, ref - tp_r * sl_mult * av) if tp_r > 0 else np.zeros(len(et))
    ev = mk_ev(et, sd, sl, tp=tp, exit_ts=xt, max_hold_ms=np.full(len(et), 2 * L.DAY, dtype=np.int64), ref=ref)
    return ev


def base_F(sym):
    m5, d1 = ctx(sym)
    h4 = L.resample_m5(m5, 240)
    return dict(m5=m5, d1=d1, atr1=atr_arr(d1, 14), atr4=atr_arr(h4, 14), h4_ts=h4["ts"])


def report_all(sym, F, entry_h=21.0, exit_h=13.0, sl_mult=0.75, sl_src="d1", tp_r=0.0, direction=1, sessions=(0, 1, 2, 3), verbose=True):
    ev = build_events(sym, F, entry_h, exit_h, sl_mult, sl_src, tp_r, direction, sessions)
    tr = sim(ev, sym)
    lines = []
    lines.append(fmt_stats(f"base e{entry_h} x{exit_h} sl{sl_mult}{sl_src} tp{tp_r} dir{direction} sess{sessions}", tr, days=2189))
    if not tr: return tr, lines
    # folds 2023H1-2026H2
    st = []
    for lo, hi, lab in folds():
        sub = [t for t in tr if lo <= t["entry_ts"] < hi]
        st.extend(sub)
    lines.append("STITCHED 2023-26: " + fmt_stats("stitched", st, days=1461, show_years=False))
    # segments
    b = valid.split_bounds()
    for k in ("IS", "VAL", "OOS"):
        lines.append(fmt_stats(f"SEG {k}", valid.trades_in(tr, *b[k]), days=(b[k][1] - b[k][0]) / 86400000, show_years=False))
    # outlier drops
    R = np.array([t["R"] for t in tr])
    for frac in (0.05,):
        mo = valid.outlier_test(tr, frac)
        lines.append(f"OUTLIER drop top {frac:.0%} wins: n={mo['n']} PF={mo['pf']:.2f} netR={mo['net_r']:+.1f} expR={mo['exp_r']:+.3f}")
    # top-wins share
    wins = np.sort(R[R > 0])[::-1]
    k5 = max(1, int(np.ceil(len(R) * 0.05)))
    lines.append(f"wins: n={len(wins)} avg={wins.mean():+.2f}R top5%({k5}) avg={wins[:k5].mean():+.2f}R sum={wins[:k5].sum():.1f}R share_of_gross={100*wins[:k5].sum()/max(wins.sum(),1e-9):.1f}%")
    # recent
    end = valid.ms("2026-12-27") + L.DAY
    for nm, days in (("12M", 365), ("6M", 182)):
        sub = valid.trades_in(tr, end - days * L.DAY, end)
        lines.append(fmt_stats(f"RECENT {nm}", sub, show_years=False))
    # cost stress 1.5x, 2x
    for mult in (1.5, 2.0):
        c = dict(L.COST[sym])
        for key in ("slip_entry", "slip_exit", "comm_round_turn", "swap_night"):
            c[key] = c[key] * mult
        c["extra_spread"] = (mult - 1.0) * L.COST[sym]["stress_spread"]
        trs = simulate_events(ev, sym, cost=c)
        m = metrics(trs)
        lines.append(f"STRESS {mult:.1f}x: n={m['n']} PF={m['pf']:.2f} netR={m['net_r']:+.1f} expR={m['exp_r']:+.3f} WR={100*m['wr']:.1f}%")
    if verbose:
        print("\n".join(lines))
    return tr, lines


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbol", default="XAUUSD")
    a = ap.parse_args()
    sym = a.symbol
    F = base_F(sym)
    out = [f"===== {sym} overnight deep-dive cost={L.COST[sym]} ====="]
    tr, ls = report_all(sym, F, entry_h=21.0, exit_h=13.0, sl_mult=0.75, sl_src="d1")
    out += ls
    # plateau: entry hour x exit hour
    out.append("\n-- plateau entry_h x exit_h (sl 0.75 D1) netR / PF --")
    eh = [20.0, 20.5, 21.0, 21.5, 22.0]; xh = [12.0, 12.5, 13.0, 13.5, 14.0]
    for e in eh:
        row = []
        for x in xh:
            ev = build_events(sym, F, e, x, 0.75, "d1", 0, 1, (0, 1, 2, 3))
            t = sim(ev, sym); m = metrics(t)
            row.append(f"{m['net_r']:+6.1f}/{m['pf']:.2f}")
        out.append(f"  e{e:4.1f}: " + " ".join(row))
    out.append("\n-- plateau SL mult x hold (entry21 exit13) netR/PF --")
    for slm in (0.5, 0.625, 0.75, 0.875, 1.0, 1.25, 1.5):
        ev = build_events(sym, F, 21.0, 13.0, slm, "d1", 0, 1, (0, 1, 2, 3))
        t = sim(ev, sym); m = metrics(t)
        out.append(f"  slD1 {slm:4.3f}: n={m['n']} netR={m['net_r']:+6.1f} PF={m['pf']:.2f} WR={100*m['wr']:.1f}% CL={m['max_cl']}")
    out.append("\n-- tp_r variants (SL 0.75 D1) --")
    for tpr in (0.5, 1.0, 1.5, 2.0):
        ev = build_events(sym, F, 21.0, 13.0, 0.75, "d1", tpr, 1, (0, 1, 2, 3))
        t = sim(ev, sym); m = metrics(t)
        out.append(f"  tp {tpr}: n={m['n']} netR={m['net_r']:+6.1f} PF={m['pf']:.2f} WR={100*m['wr']:.1f}% CL={m['max_cl']}")
    # Monte Carlo random direction (Bernoulli 0.5) using simulate_pair
    ev = build_events(sym, F, 21.0, 13.0, 0.75, "d1", 0, 1, (0, 1, 2, 3))
    R0, R1 = simulate_pair(ev, sym, cost=L.COST[sym])
    n = len(R0); obs = float(R0.sum()); rng = np.random.default_rng(20261228)
    mc = np.empty(1000)
    for r in range(1000):
        mask = rng.random(n) < 0.5  # choose opposite side where mask True
        mc[r] = np.where(mask, R1, R0).sum()
    p = (np.sum(mc >= obs) + 1) / 1001.0
    out.append(f"\nMC random side Bernoulli(0.5) n=1000: observed={obs:+.1f}R MC mean={mc.mean():+.1f}R sd={mc.std():.1f} p={p:.4f}")
    # MC random entry-day subset placebo? bootstrap of trades
    boot = np.empty(1000)
    for r in range(1000):
        boot[r] = rng.choice(R0, size=n, replace=True).sum()
    out.append(f"bootstrap netR: mean={boot.mean():+.1f} 5%={np.percentile(boot,5):+.1f} 95%={np.percentile(boot,95):+.1f} P(netR<=0)={np.mean(boot<=0):.4f}")
    txt = "\n".join(out)
    open(os.path.join(RES, f"ovn_deep_{sym}.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
