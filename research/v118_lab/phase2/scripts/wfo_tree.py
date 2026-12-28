"""Hướng 4: Rolling Walk-Forward OOS (train 24m → test 6m cuốn chiếu 2023H1..2026H2)
với DecisionTree siêu nông (max_depth 2/3, min_samples_leaf lớn) trên ma trận đặc trưng Phase 2.
Xuất rules từng fold, IC OOS, PnL tín hiệu (top/bottom decile) và stitched OOS."""
import os, sys, json, datetime as dt
import numpy as np
from sklearn.tree import DecisionTreeRegressor, export_text

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
P2 = os.path.join(ROOT, "data", "phase2")
HORIZONS = {6: "30m", 12: "60m", 24: "120m", 48: "240m"}


def ms(y, m=1, d=1):
    return int(dt.datetime(y, m, d, tzinfo=dt.timezone.utc).timestamp() * 1000)


def add_months(y, mo):
    t = y * 12 + (mo - 1) + 0
    return t // 12, t % 12 + 1


def folds():
    out = []
    for k in range(8):
        sy, sm = add_months(2023, 1 + 6 * k)
        ey, em = add_months(sy, sm + 6)
        ts0 = ms(2023, 1, 1)
        test_lo = int(dt.datetime(sy, sm, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
        test_hi = int(dt.datetime(ey, em, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
        tty, ttm = add_months(sy, sm - 24)
        train_lo = int(dt.datetime(tty, ttm, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
        out.append((train_lo, test_lo, test_hi, f"{sy}H{1 if sm<=6 else 2}"))
    return out


def main():
    z = np.load(os.path.join(P2, "features_XAU_M5.npz"), allow_pickle=True)
    X = z["X"].astype(np.float64); names = [str(s) for s in z["names"]]
    ts = z["ts"].astype(np.int64); fwd = z["fwd"]; atr = z["atr15"].astype(np.float64)
    lines = [f"features={X.shape[1]} rows={len(ts)}"]
    cost_usd = 0.13 + 0.10 + 0.07  # spread+slip+comm approx market round trip
    for hi, hl in ((2, "120m"), (1, "60m"), (3, "240m")):
        for depth in (2, 3):
            lines.append(f"\n########## HORIZON {hl}  max_depth={depth}  min_samples_leaf=3000 ##########")
            all_pred = np.full(len(ts), np.nan)
            all_test_ok = np.zeros(len(ts), bool)
            for (tr_lo, te_lo, te_hi, lab) in folds():
                y = fwd[:, hi] / np.maximum(atr, 1e-9)
                tr_m = (ts >= tr_lo) & (ts < te_lo) & np.isfinite(y) & (atr > 0)
                te_m = (ts >= te_lo) & (ts < te_hi) & np.isfinite(y) & (atr > 0)
                if tr_m.sum() < 5000 or te_m.sum() < 2000:
                    continue
                model = DecisionTreeRegressor(max_depth=depth, min_samples_leaf=3000, random_state=0)
                model.fit(X[tr_m], y[tr_m])
                pred = model.predict(X[te_m])
                all_pred[te_m] = pred; all_test_ok |= te_m
                # OOS IC
                yt = y[te_m]
                ic = float(np.corrcoef(np.argsort(np.argsort(pred)), np.argsort(np.argsort(yt)))[0, 1])
                # signal on predicted top/bottom 10%
                qhi, qlo = np.quantile(pred, 0.9), np.quantile(pred, 0.1)
                f_usd = fwd[te_m, hi]
                lo = pred >= qhi; sh = pred <= qlo
                n_l = int(lo.sum()); n_s = int(sh.sum())
                g_l = float(f_usd[lo].mean()) if n_l else 0.0
                g_s = float(-f_usd[sh].mean()) if n_s else 0.0
                hit_l = float((f_usd[lo] > 0).mean()) if n_l else 0.0
                hit_s = float((-f_usd[sh] > 0).mean()) if n_s else 0.0
                gross = 0.5 * (g_l + g_s)
                lines.append(f"[{lab}] train={tr_m.sum()} test={te_m.sum()} IC={ic:+.3f} "
                             f"L n={n_l} mean=${g_l:+.2f} hit={100*hit_l:.1f}% | S n={n_s} mean=${g_s:+.2f} hit={100*hit_s:.1f}% | "
                             f"gross(per trade)={gross:+.2f} net~{gross-cost_usd:+.2f}")
                rules = export_text(model, feature_names=names, decimals=3, max_depth=depth)
                lines.append("   tree: " + " | ".join(l.strip() for l in rules.splitlines() if l.strip())[:600])
            # stitched OOS stats (predictions top/bottom decile per fold would need per-fold quantiles; approximate overall quantiles)
            if all_test_ok.sum() > 1000:
                yt = fwd[all_test_ok, hi] / np.maximum(atr[all_test_ok], 1e-9)
                pred = all_pred[all_test_ok]
                ic_all = float(np.corrcoef(np.argsort(np.argsort(pred)), np.argsort(np.argsort(yt)))[0, 1])
                f_usd = fwd[all_test_ok, hi]
                for th in (0.5, 0.7, 1.0):
                    lo = pred >= th; sh = pred <= -th
                    nl, ns = int(lo.sum()), int(sh.sum())
                    g_l = float(f_usd[lo].mean()) if nl else 0.0
                    g_s = float(-f_usd[sh].mean()) if ns else 0.0
                    hl = float((f_usd[lo] > 0).mean()) if nl else 0.0
                    hs = float((-f_usd[sh] > 0).mean()) if ns else 0.0
                    lines.append(f"STITCHED pred>={th}: L n={nl} mean=${g_l:+.2f} hit={100*hl:.1f}% | S n={ns} mean=${g_s:+.2f} hit={100*hs:.1f}%")
                lines.append(f"STITCHED OOS IC={ic_all:+.4f} rows={int(all_test_ok.sum())}")
    txt = "\n".join(lines)
    open(os.path.join(P2, "wfo_tree.txt"), "w", encoding="utf-8").write(txt)
    print(txt[:14000])


if __name__ == "__main__":
    main()
