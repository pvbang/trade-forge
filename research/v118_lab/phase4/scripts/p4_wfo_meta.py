"""Pillar 5: True Rolling Walk-Forward Recalibration (parameter refit on trailing 12m, 6m blind OOS)
and Online Meta-Portfolio Allocator (equal-weight vs trailing-performance risk throttling)."""
import os, sys, pickle, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import (L, DAY, HOUR, M5, COST, sim_p4, metrics_p4, fmt_p4, stitched_summary, drop_top5)
import p4_candidates as C
from p3_events import mk_ev

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
PDATA = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase4")


def ms(s):
    return int(dt.datetime.fromisoformat(s).replace(tzinfo=dt.timezone.utc).timestamp() * 1000)


# ---------------------------------------------------------------- Part A: WFO refit (IB ORB family)
def ib_configs():
    out = []
    for trend in ("with", "none"):
        out.append(("mid", 1.0, 1.5, trend))
        out.append(("mid", 1.0, 2.0, trend))
        out.append(("mid", 1.0, 3.0, trend))
        for fr in (0.75, 1.0):
            for tp in (1.5, 2.0, 3.0):
                out.append(("frac", fr, tp, trend))
    return out


def neighbors(cfg, cfgs):
    mode, fr, tp, trend = cfg
    out = []
    for c in cfgs:
        if c[3] != trend: continue
        if c[0] != mode: continue
        if abs(c[1] - fr) > 0.26 or abs(c[2] - tp) > 0.76: continue
        # distance-1 neighborhood excluding params where mid has no frac meaning
        out.append(c)
    return out


def wfo_refit(sym):
    cfgs = ib_configs()
    tr_by = {}
    for cfg in cfgs:
        mode, fr, tp, trend = cfg
        ev = C.ib_ev(sym, mode, fr, 0.0, tp, trend)
        tr = sim_p4(ev, sym) if ev is not None else []
        tr_by[cfg] = tr
        R = np.array([t["R"] for t in tr]) if tr else np.zeros(0)
        print(f"[grid] {sym} {cfg} n={len(R)} net={R.sum():+.1f}", flush=True)
    periods = []
    for k in range(8):
        y = 2023 + k // 2; half = 1 if k % 2 == 0 else 2
        tr_lo = ms(f"{y}-01-01") if half == 1 else ms(f"{y}-07-01")
        tr_hi = ms(f"{y}-07-01") if half == 1 else ms(f"{y+1}-01-01")
        te_lo, te_hi = tr_lo, tr_hi
        test_hi = te_hi
        # training = trailing 12 months [tr_lo-12m, tr_lo)
        t_lo = tr_lo - 365 * DAY
        periods.append((t_lo, tr_lo, te_lo, te_hi, f"{y}H{half}"))
    lines = []
    oos_all = []
    picks = []
    for t_lo, tr_lo, te_lo, te_hi, lab in periods:
        train_stats = {}
        for cfg in cfgs:
            tr = [t for t in tr_by[cfg] if t_lo <= t["entry_ts"] < tr_lo]
            R = np.array([t["R"] for t in tr]) if tr else np.zeros(0)
            train_stats[cfg] = (len(R), float(R.mean()) if len(R) else 0.0, float(R.sum()))
        # robust score: neighborhood average expectancy (neighbors with >= 8 trades), shrink toward 0 with n
        best = None; best_score = -1e9
        for cfg in cfgs:
            nb = neighbors(cfg, cfgs)
            vals = []
            for c2 in nb:
                n2, e2, s2 = train_stats[c2]
                if n2 >= 8:
                    vals.append(e2 * min(1.0, n2 / 25.0))
            if not vals:
                continue
            score = float(np.mean(vals))
            n_tr = train_stats[cfg][0]
            if n_tr < 8:
                score -= 0.05
            if score > best_score:
                best_score = score; best = cfg
        if best is None:
            best = cfgs[0]
        picks.append((lab, best, best_score))
        sub = [t for t in tr_by[best] if te_lo <= t["entry_ts"] < te_hi]
        oos_all += sub
        R = np.array([t["R"] for t in sub]) if sub else np.zeros(0)
        lines.append(f"  {lab} pick={best} score={best_score:+.3f} OOS n={len(R)} netR={R.sum():+.1f}")
    m = metrics_p4(oos_all)
    R = np.array([t["R"] for t in oos_all]) if oos_all else np.zeros(0)
    pf = R[R > 0].sum() / max(-R[R <= 0].sum(), 1e-9) if len(R) else 0
    lines.append(f"{sym} WFO-REFIT stitched 2023-26: n={len(oos_all)} PF={pf:.2f} netR={R.sum():+.1f} "
                 f"AnnualNetR={m['annual_netr']:+.1f} MaxDD={m['maxdd_r']:.1f}R Calmar={m['calmar']:.2f} "
                 f"tpd={m['tpd']:.2f} PosM={m['pos_months_pct']:.0f}% WorstM={m['worst_month_r']:+.1f}R CL={m['max_cl']}")
    # static references: best full-sample config and configs chosen by 2021-22 IS only
    is_lo = ms("2021-01-01"); is_hi = ms("2023-01-01")
    best_is = max(cfgs, key=lambda c: sum(t["R"] for t in tr_by[c] if is_lo <= t["entry_ts"] < is_hi))
    st = [t for t in tr_by[best_is] if t["entry_ts"] >= ms("2023-01-01")]
    Rs = np.array([t["R"] for t in st]) if st else np.zeros(0)
    m2 = metrics_p4(st)
    lines.append(f"{sym} STATIC(2021-22 best={best_is}) 2023-26: n={len(st)} netR={Rs.sum():+.1f} AnnualNetR={m2['annual_netr']:+.1f} MaxDD={m2['maxdd_r']:.1f}R Calmar={m2['calmar']:.2f}")
    # also best full-sample static on 2023-26
    best_full = max(cfgs, key=lambda c: sum(t["R"] for t in tr_by[c] if t["entry_ts"] >= ms("2023-01-01")))
    st2 = [t for t in tr_by[best_full] if t["entry_ts"] >= ms("2023-01-01")]
    R2 = np.array([t["R"] for t in st2]) if st2 else np.zeros(0)
    m3 = metrics_p4(st2)
    lines.append(f"{sym} STATIC(best full={best_full}, in-sample look) 2023-26: n={len(st2)} netR={R2.sum():+.1f} AnnualNetR={m3['annual_netr']:+.1f} MaxDD={m3['maxdd_r']:.1f}R Calmar={m3['calmar']:.2f}")
    return lines, tr_by


# ---------------------------------------------------------------- Part B: meta portfolio allocator
def load_trades_all():
    sets = {}
    p = os.path.join(PDATA, "candidate_trades.pkl")
    if os.path.exists(p):
        with open(p, "rb") as f:
            d = pickle.load(f)
        for k, (sym, tr) in d.items():
            sets[k] = (sym, tr)
    p2 = os.path.join(PDATA, "trend_faithful_trades.pkl")
    if os.path.exists(p2):
        with open(p2, "rb") as f:
            tr = pickle.load(f)
        sets["QN_Trend_faithful"] = ("XAUUSD", tr)
    return sets


def daily_series(tr, lo, hi):
    days = int((hi - lo) // DAY) + 1
    s = np.zeros(days)
    for t in tr:
        d = int((t["exit_ts"] - lo) // DAY)
        if 0 <= d < days:
            s[d] += t["R"]
    return s


def series_metrics(s, lo, label=""):
    R = s[s != 0]
    cum = np.cumsum(s)
    peak = np.maximum.accumulate(np.concatenate(([0.0], cum)))[1:]
    mdd = float(np.max(peak - cum)) if len(s) else 0.0
    years = max(len(s) / 365.0, 1e-9)
    ann = float(s.sum()) / years
    pf = R[R > 0].sum() / max(-R[R <= 0].sum(), 1e-9) if len(R) else 0
    # monthly
    months = {}
    idxmap = {}
    for i, v in enumerate(s):
        if v == 0: continue
        d = dt.datetime.fromtimestamp((lo + i * DAY) / 1000, dt.timezone.utc)
        k = f"{d.year}-{d.month:02d}"
        months[k] = months.get(k, 0.0) + v
    posm = sum(1 for v in months.values() if v > 0) / max(len(months), 1) * 100
    return dict(n_trades=int((s != 0).sum()), net=float(s.sum()), ann=ann, mdd=mdd, calmar=ann / mdd if mdd > 0 else 0.0,
                pf=float(pf), posm=posm, worstm=min(months.values()) if months else 0.0)


def meta():
    sets = load_trades_all()
    names = list(sets.keys())
    lo = ms("2021-01-01"); hi = ms("2026-12-28")
    D = {n: daily_series(sets[n][1], lo, hi) for n in names}
    nd = len(next(iter(D.values())))
    arr = np.vstack([D[n] for n in names])
    # daily correlation (include zero days)
    corr = np.corrcoef(arr) if len(names) > 1 else np.eye(1)
    lines = ["== daily R correlation matrix =="]
    lines.append("             " + " ".join(f"{n[:12]:>12s}" for n in names))
    for i, n in enumerate(names):
        lines.append(f"{n[:12]:>12s} " + " ".join(f"{corr[i, j]:+12.2f}" for j in range(len(names))))
    # candidate portfolio: pick subset of low-correlation nontrivial strategies (manual list intersect)
    want = ["XAU_IB_mid_tp3", "USTEC_IB_frac75_tp2", "BTC_ShockCont", "XAU_UBS_vol08",
            "XAU_FlowFixed", "XAU_NR4_D1", "QN_Trend_faithful", "XAU_IB_frac75_tp2"]
    sel = [n for n in want if n in sets]
    sel = sel[:6] if len(sel) > 6 else sel
    lines.append("\n== single strategies (daily series, 2021-2026) ==")
    for n in sel:
        m = series_metrics(D[n], lo)
        lines.append(f"{n:22s} net={m['net']:+7.1f}R Ann={m['ann']:+6.1f}R MaxDD={m['mdd']:5.1f} Calmar={m['calmar']:4.2f} PF={m['pf']:.2f} PosM={m['posm']:.0f}% WorstM={m['worstm']:+.1f}R")
    # equal weight portfolio
    eq = np.sum([D[n] for n in sel], axis=0)
    me = series_metrics(eq, lo)
    lines.append(f"\n== EQUAL-WEIGHT portfolio ({len(sel)} strategies) ==")
    lines.append(f"EW: net={me['net']:+7.1f}R Ann={me['ann']:+6.1f}R MaxDD={me['mdd']:5.1f} Calmar={me['calmar']:4.2f} PF={me['pf']:.2f} PosM={me['posm']:.0f}% WorstM={me['worstm']:+.1f}R")
    # allocator: trailing-performance weights per strategy (causal)
    def allocator(alpha=0.5, look=180, lo_w=0.25, hi_w=1.25, vol_target=False):
        port = np.zeros(nd)
        for n in sel:
            s = D[n]
            w = np.ones(nd)
            # trailing realized R over last `look` days (only nonzero days matter)
            cs = np.cumsum(s)
            for i in range(nd):
                j0 = max(0, i - look)
                past = cs[i - 1] - (cs[j0 - 1] if j0 > 0 else 0.0) if i > 0 else 0.0
                # scale to R per year for interpretability: look window sum
                ww = 1.0 + alpha * np.tanh(past / 4.0)
                w[i] = min(hi_w, max(lo_w, ww))
            if vol_target:
                rv = np.zeros(nd)
                # trailing 60d std of strategy daily R using only past returns
                for i in range(nd):
                    j0 = max(0, i - 60)
                    past = s[j0:i]
                    sd = np.std(past) if len(past) > 5 else 0.0
                    rv[i] = sd
                med = np.median(rv[rv > 0]) if np.any(rv > 0) else 1.0
                vt = np.where(rv > 0, np.clip(med / np.maximum(rv, 1e-9), 0.5, 1.5), 1.0)
                w = w * vt
            port += s * w
        return port
    for label, kw in [("ALLOC perf(alpha.5,look180)", dict(alpha=0.5, look=180)),
                      ("ALLOC perf(alpha1,look120)", dict(alpha=1.0, look=120)),
                      ("ALLOC perf+VolTarget", dict(alpha=0.5, look=180, vol_target=True))]:
        port = allocator(**kw)
        m = series_metrics(port, lo)
        # stitched 2023-26 subset
        i23 = int((ms("2023-01-01") - lo) // DAY)
        m23 = series_metrics(port[i23:], ms("2023-01-01"))
        lines.append(f"{label}: FULL net={m['net']:+7.1f}R Ann={m['ann']:+6.1f}R MaxDD={m['mdd']:5.1f} Calmar={m['calmar']:4.2f} PF={m['pf']:.2f} PosM={m['posm']:.0f}% | 2023-26 Ann={m23['ann']:+5.1f}R MaxDD={m23['mdd']:5.1f} Calmar={m23['calmar']:4.2f}")
    # EW 2023-26
    i23 = int((ms("2023-01-01") - lo) // DAY)
    m23e = series_metrics(eq[i23:], ms("2023-01-01"))
    lines.append(f"EW 2023-26: Ann={m23e['ann']:+5.1f}R MaxDD={m23e['mdd']:5.1f} Calmar={m23e['calmar']:4.2f}")
    # mixed portfolio with individual strategy cap: downweight gold correlated pieces by 0.5
    return lines, names, corr, {n: D[n] for n in sel}, eq, lo


def main():
    what = sys.argv[1] if len(sys.argv) > 1 else "all"
    out = []
    if what in ("wfo", "all"):
        for sym in ("XAUUSD", "USTEC"):
            try:
                lines, tr_by = wfo_refit(sym)
                out += lines
                print("\n".join(lines), flush=True)
            except Exception as e:
                out.append(f"WFO {sym} failed: {e}")
    if what in ("meta", "all"):
        lines, names, corr, D, eq, lo = meta()
        out += lines
        print("\n".join(lines), flush=True)
    open(os.path.join(RES, f"wfo_meta_{what}.txt"), "w", encoding="utf-8").write("\n".join(out) + "\n")


if __name__ == "__main__":
    main()
