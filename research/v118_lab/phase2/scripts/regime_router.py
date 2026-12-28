"""Hướng 5: Regime detector & router — phân tích NY-ORE và Silver-Lead theo chế độ thị trường,
thử lọc/ghép theo regime, xuất bảng + Stitched WFO equity 2023-2026."""
import os, sys
import numpy as np, pandas as pd
import matplotlib; matplotlib.use("Agg")
import matplotlib.pyplot as plt
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts")); sys.path.insert(0, os.path.join(ROOT, "phase2", "scripts"))
from simlib import simulate_events, metrics
import candidates as C
from signal_eval import build_extra, events_from_mask, report
P2 = os.path.join(ROOT, "data", "phase2"); CH = os.path.join(ROOT, "phase2", "charts")

def main():
    b = C.Bars("XAUUSD")
    z = np.load(os.path.join(P2, "features_XAU_M5.npz"), allow_pickle=True)
    X = z["X"].astype(np.float64); names = [str(s) for s in z["names"]]; ts = z["ts"].astype(np.int64)
    c = z["c"].astype(np.float64); atr = z["atr15"].astype(np.float64)
    ix = {n: i for i, n in enumerate(names)}
    eff48 = X[:, ix["eff_48"]]; vr12 = X[:, ix["vr_12"]]; atrr = X[:, ix["atr_ratio_15_h1"]]
    h4 = X[:, ix["h4_trend"]]; h1 = X[:, ix["h1_trend"]]
    extra = build_extra(); xz = extra["XAGUSD_z15"]
    # --- NY-ORE trades
    te, ev = C.ny_ore_events(b, dict(C.DEFAULTS_NYORE))
    tr_ore = simulate_events(te, "XAUUSD")
    # --- S2 events (silver lead z>2.5, time 60m, SL 2 ATR, cooldown 60)
    mask_s2 = np.isfinite(xz) & (xz > 2.5) & np.isfinite(atr) & (atr > 0)
    idx2, ev2 = events_from_mask(ts, c, atr, mask_s2, +1, 2.0, 0.0, 60, 60)
    tr_s2 = simulate_events(ev2, "XAUUSD")
    lines = []
    def attach(trades):
        out = []
        for t in trades:
            k = int(np.searchsorted(ts, t["entry_ts"]))
            k = min(max(k, 1), len(ts) - 1) - 1
            out.append((t, k))
        return out
    def show_split(label, tr, feat, bins):
        rows = attach(tr)
        vals = np.array([feat[k] for _, k in rows])
        R = np.array([t["R"] for t, _ in rows])
        lines.append(f"\n## {label} by {bins[0]} terciles/quantiles")
        edges = np.quantile(vals, [0, 1/3, 2/3, 1.0])
        for i in range(3):
            m = (vals >= edges[i]) & (vals <= edges[i+1] + 1e-12)
            if m.sum() < 5: continue
            r = R[m]; w = r[r > 0]; l = r[r <= 0]
            lines.append(f"  bin{i} [{edges[i]:.3f},{edges[i+1]:.3f}] n={m.sum():4d} WR={100*len(w)/max(m.sum(),1):5.1f}% PF={w.sum()/max(-l.sum(),1e-9):.2f} netR={r.sum():+.1f}")
        return vals, R
    for nm, feat in (("eff48", eff48), ("vr12", vr12), ("atr_ratio", atrr)):
        show_split("NY-ORE", tr_ore, feat, (nm,))
        show_split("SilverLead", tr_s2, feat, (nm,))
    # Regime filter candidates on NY-ORE: evaluate simple thresholds, both halves
    import datetime as dt
    def halve(trades):
        h1_ = [t for t in trades if t["entry_ts"] < int(dt.datetime(2024,8,1,tzinfo=dt.timezone.utc).timestamp()*1000)]
        return h1_, [t for t in trades if t not in h1_]
    def stats(tr):
        m = metrics(tr)
        return f"n={m['n']} WR={100*m['wr']:.1f}% PF={m['pf']:.2f} netR={m['net_r']:+.1f} tpd={m['n']/max((dt.datetime(2026,12,27)-dt.datetime(2021,1,1)).days,1):.2f}"
    lines.append("\n## NY-ORE (base): " + stats(tr_ore))
    def filt_trades(tr, cond_fn):
        out = []
        for t in tr:
            k = int(np.searchsorted(ts, t["entry_ts"])); k = min(max(k, 1), len(ts) - 1) - 1
            if cond_fn(k): out.append(t)
        return out
    # test filters chosen conceptually: skip low efficiency (chop) / very low vr / very low atr ratio
    cands = {
        "eff48>=q30": lambda k: eff48[k] >= np.quantile(eff48, 0.3),
        "eff48<=q70": lambda k: eff48[k] <= np.quantile(eff48, 0.7),
        "vr12>=1.0": lambda k: vr12[k] >= 1.0,
        "vr12<1.0": lambda k: vr12[k] < 1.0,
        "atrr>=0.15": lambda k: atrr[k] >= 0.15,
        "atrr<0.15": lambda k: atrr[k] < 0.15,
    }
    for nm, fn in cands.items():
        tf = filt_trades(tr_ore, fn)
        a, bb = halve(tf)
        lines.append(f"NY-ORE filter {nm:14s}: ALL {stats(tf)} | pre-2024H2 {stats(a)} | post-2024H2 {stats(bb)}")
    # ensemble = NY-ORE + SilverLead (full and filtered by atrr>=median)
    for label, cond in (("nyore + s2(all)", lambda k: True),
                        ("nyore + s2(atrr>=0.15)", lambda k: atrr[k] >= 0.15),
                        ("nyore + s2(vr12>=1.0)", lambda k: vr12[k] >= 1.0)):
        s2f = filt_trades(tr_s2, cond)
        ens = sorted(tr_ore + s2f, key=lambda t: t["entry_ts"])
        r = np.array([t["R"] for t in ens]); w = r[r > 0]; l = r[r <= 0]
        lines.append(f"ENSEMBLE {label}: n={len(ens)} WR={100*len(w)/len(ens):.1f}% PF={w.sum()/max(-l.sum(),1e-9):.2f} netR={r.sum():+.1f} tpd={len(ens)/2189:.2f}")
    # stitched WFO equity chart (2023-2026) for NY-ORE and ensemble best
    trade_meta = {}
    def stitched(trades, label, ax):
        folds = []
        for k in range(8):
            y = 2023 + (k // 2); mo = 1 if k % 2 == 0 else 7
            sy, sm = y, mo
            ey, em = (y, 7) if mo == 1 else (y + 1, 1)
            lo = int(dt.datetime(sy, sm, 1, tzinfo=dt.timezone.utc).timestamp()*1000)
            hi = int(dt.datetime(ey, em, 1, tzinfo=dt.timezone.utc).timestamp()*1000)
            folds.append((lo, hi, f"{y}H{1 if mo==1 else 2}"))
        eq = 1.0; xs = []; ys = []; fold_marks = []
        test = [t for t in trades if folds[0][0] <= t["entry_ts"] < folds[-1][1]]
        test.sort(key=lambda t: t["exit_ts"])
        for t in test:
            eq *= (1.0 + 0.01 * t["R"])
            xs.append(dt.datetime.fromtimestamp(t["exit_ts"]/1000, dt.timezone.utc)); ys.append(eq)
        ax.plot(xs, ys, label=label)
        return np.array(ys)
    fig, ax = plt.subplots(figsize=(12, 5))
    stitched(tr_ore, "NY-ORE", ax)
    s2f = filt_trades(tr_s2, lambda k: atrr[k] >= 0.15)
    stitched(sorted(tr_ore + s2f, key=lambda t: t["entry_ts"]), "NY-ORE + SilverLead(atrr>=0.15)", ax)
    ax.set_yscale("log"); ax.set_title("Stitched WFO equity 2023-2026 (1% risk/trade, gross of rule retraining since rules fixed)")
    ax.grid(alpha=0.3); ax.legend(); fig.tight_layout(); fig.savefig(os.path.join(CH, "regime_stitched_equity.png")); plt.close(fig)
    txt = "\n".join(lines)
    open(os.path.join(P2, "regime_router.txt"), "w", encoding="utf-8").write(txt)
    print(txt)

if __name__ == "__main__":
    main()
