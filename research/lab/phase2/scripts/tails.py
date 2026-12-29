"""Tail analysis: conditional forward returns for extreme values of microstructure & cross-asset features,
tách theo năm 2021-2026 (chỉ giữ event ổn định nhiều năm). Horizon 30m/60m/120m."""
import os, sys
import numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
P2 = os.path.join(ROOT, "data", "phase2")

def main():
    z = np.load(os.path.join(P2, "features_XAU_M5.npz"), allow_pickle=True)
    X = z["X"].astype(np.float64); names = [str(s) for s in z["names"]]
    ts = z["ts"].astype(np.int64); fwd = z["fwd"]; atr = z["atr15"].astype(np.float64)
    import datetime as dt
    yrs = np.array([dt.datetime.fromtimestamp(t / 1000, dt.timezone.utc).year for t in ts])
    idx = {n: i for i, n in enumerate(names)}
    def F(n): return X[:, idx[n]]
    lines = []
    events = {}
    # microstructure composite absorption: strong imbalance w/ low efficiency (price barely moves)
    eff = F("m_eff"); imb = F("m_tick_imb"); wimb = F("m_w_imb")
    ret1 = F("ret_1")  # in ATR15
    events["absorb_short(tickimb>q95 & eff<q20)"] = (-1, (imb > np.quantile(imb, 0.95)) & (eff < np.quantile(eff, 0.20)))
    events["absorb_long(tickimb<q05 & eff<q20)"] = (1, (imb < np.quantile(imb, 0.05)) & (eff < np.quantile(eff, 0.20)))
    events["imb_hi(>q98)"] = (-1, imb > np.quantile(imb, 0.98))
    events["imb_lo(<q02)"] = (1, imb < np.quantile(imb, 0.02))
    events["wimb_hi(>q98)"] = (-1, wimb > np.quantile(wimb, 0.98))
    events["wimb_lo(<q02)"] = (1, wimb < np.quantile(wimb, 0.02))
    spz = F("m_spread_z")
    events["spread_z_hi(>q97)"] = (1, spz > np.quantile(spz, 0.97))
    events["spread_z_lo(<q03)"] = (-1, spz < np.quantile(spz, 0.03))
    spr = F("m_spread_rel")
    events["spread_rel_hi(>q95)"] = (1, spr > np.quantile(spr, 0.95))
    events["spread_rel_lo(<q05)"] = (1, spr < np.quantile(spr, 0.05))
    tv = F("tickvol_z")
    events["tickvol_low(<q05)"] = (1, tv < np.quantile(tv, 0.05))
    events["tickvol_high(>q95)"] = (-1, tv > np.quantile(tv, 0.95))
    xl = F("xag_lead_6")
    events["xag_lead_hi(>q97)"] = (1, xl > np.quantile(xl, 0.97))
    events["xag_lead_lo(<q03)"] = (-1, xl < np.quantile(xl, 0.03))
    xd = F("xau_xag_zdiv")
    events["xau_xag_zdiv_hi(>q97)"] = (1, xd > np.quantile(xd, 0.97))
    events["xau_xag_zdiv_lo(<q03)"] = (-1, xd < np.quantile(xd, 0.03))
    rz = F("xau_xag_ratio_z")
    events["ratio_z_hi(>2)"] = (-1, rz > 2.0)
    events["ratio_z_lo(<-2)"] = (1, rz < -2.0)
    usd = F("usd_shock")
    events["usd_shock_hi(>q97)"] = (-1, usd > np.quantile(usd, 0.97))
    events["usd_shock_lo(<q03)"] = (1, usd < np.quantile(usd, 0.03))
    r12 = F("ret_12"); rsi = F("rsi15")
    events["ret12_hi(>q97)"] = (-1, r12 > np.quantile(r12, 0.97))
    events["ret12_lo(<q03)"] = (1, r12 < np.quantile(r12, 0.03))
    events["ret12_hi & rsi>q90"] = (-1, (r12 > np.quantile(r12, 0.95)) & (rsi > np.quantile(rsi, 0.90)))
    events["ret12_lo & rsi<q10"] = (1, (r12 < np.quantile(r12, 0.05)) & (rsi < np.quantile(rsi, 0.10)))
    # absorption w/ direction conditioned on sign of bar return
    events["upbar & imb>q90 & eff<q30 -> short"] = (-1, (ret1 > 0) & (imb > np.quantile(imb, 0.90)) & (eff < np.quantile(eff, 0.30)))
    events["dnbar & imb<q10 & eff<q30 -> long"] = (1, (ret1 < 0) & (imb < np.quantile(imb, 0.10)) & (eff < np.quantile(eff, 0.30)))
    events["upbar & wimb>q90 & eff<q30 -> short"] = (-1, (ret1 > 0) & (wimb > np.quantile(wimb, 0.90)) & (eff < np.quantile(eff, 0.30)))
    events["dnbar & wimb<q10 & eff<q30 -> long"] = (1, (ret1 < 0) & (wimb < np.quantile(wimb, 0.10)) & (eff < np.quantile(eff, 0.30)))
    # absorption at high vol / low vol
    events["upbar & imb>q90 & eff<q30 & highspread"] = (-1, (ret1 > 0) & (imb > np.quantile(imb, 0.90)) & (eff < np.quantile(eff, 0.30)) & (spr > np.quantile(spr, 0.8)))
    events["dnbar & imb<q10 & eff<q30 & highspread"] = (1, (ret1 < 0) & (imb < np.quantile(imb, 0.10)) & (eff < np.quantile(eff, 0.30)) & (spr > np.quantile(spr, 0.8)))
    for nm, (sgn, m) in events.items():
        lines.append(f"\n### {nm} side={'L' if sgn>0 else 'S'} n={int(m.sum())}")
        for hi, hl in ((1, "30m"), (2, "60m"), (4, "120m")):
            if hi >= 4: continue
            f = fwd[:, hi] * sgn
            ok = m & np.isfinite(f) & (atr > 0)
            if ok.sum() < 20: continue
            fs = f[ok]; at = atr[ok]
            per = []
            for y in range(2021, 2027):
                ym = ok & (yrs == y)
                if ym.sum() >= 10:
                    per.append(f"{y}:{fwd[ym, hi].mean()*sgn:+.2f}")
            lines.append(f"  {hl}: n={ok.sum():5d} mean=${fs.mean():+.3f} med=${np.median(fs):+.3f} mean/ATR={np.mean(fs/at):+.4f} hit={100*(fs>0).mean():.1f}% | " + " ".join(per))
    txt = "\n".join(lines)
    open(os.path.join(P2, "tails.txt"), "w", encoding="utf-8").write(txt)
    print(txt)

if __name__ == "__main__":
    main()
