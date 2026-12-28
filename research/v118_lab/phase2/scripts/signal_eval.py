"""Tick-exact evaluation of Phase 2 discovered signals:
 S1 Quiet-Bar Long (tickvol_z low)
 S2 Silver Lead Long (silver 15m z / lead divergence)
 S3 Combos, geometry & payoff variants.
Stats split by year (2021-2026); entries non-overlapping cooldown."""
import os, sys, itertools, time
import numpy as np
import pyarrow.parquet as pq
import pandas as pd

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
from simlib import simulate_events, metrics, load_bars
from scanlib import DAY, HOUR, M5

P2 = os.path.join(ROOT, "data", "phase2")


def build_extra():
    """Derive clean silver/gold 15m z-scores aligned to gold M5 close timestamps."""
    cache = os.path.join(P2, "cross_features.npz")
    z = np.load(os.path.join(P2, "features_XAU_M5.npz"), allow_pickle=True)
    ts = z["ts"].astype(np.int64); c = z["c"].astype(np.float64); atr = z["atr15"].astype(np.float64)
    out = {}
    def load_ext5(sym):
        t = pq.read_table(os.path.join(ROOT, "data", "bars_ext", sym, "M5.parquet"))
        return t["ts"].to_numpy().astype(np.int64), t["c"].to_numpy().astype(np.float64)
    for sym in ("XAGUSD", "EURUSD", "USDJPY", "DXY"):
        et, ec = load_ext5(sym)
        j = np.searchsorted(et, ts, side="right") - 1
        a = np.full(len(ts), np.nan); ok = j >= 0; a[ok] = ec[j[ok]]
        r = np.full(len(ts), np.nan); r[1:] = a[1:] / a[:-1] - 1.0
        r15 = np.full(len(ts), np.nan); r15[3:] = a[3:] / a[:-3] - 1.0
        r60 = np.full(len(ts), np.nan); r60[12:] = a[12:] / a[:-12] - 1.0
        s = pd.Series(r15)
        sd = s.rolling(288, min_periods=100).std().shift(1).to_numpy()
        z15 = r15 / np.where(sd > 0, sd, np.nan)
        out[f"{sym}_r15"] = r15; out[f"{sym}_z15"] = z15; out[f"{sym}_r60"] = r60
    # gold pct returns & z15
    rg = np.full(len(ts), np.nan); rg[3:] = c[3:] / c[:-3] - 1.0
    sdg = pd.Series(rg).rolling(288, min_periods=100).std().shift(1).to_numpy()
    zg = rg / np.where(sdg > 0, sdg, np.nan)
    out["XAU_r15"] = rg; out["XAU_z15"] = zg
    out["xag_z15_minus_xau"] = out["XAGUSD_z15"] - zg
    out["xag_r15_minus_beta_xau"] = out["XAGUSD_r15"] - 1.4 * rg
    np.savez_compressed(cache, **out)
    return out


def events_from_mask(ts, c, atr, mask, side, sl_mult=2.0, tp_mult=0.0, hold_min=60, cooldown_min=60):
    idx = np.flatnonzero(mask)
    if cooldown_min > 0:
        keep = []
        last_t = -10**18
        for i in idx:
            t = ts[i]
            if t - last_t >= cooldown_min * 60000:
                keep.append(i); last_t = t
        idx = np.array(keep, dtype=np.int64)
    ok = (atr[idx] > 0) & (idx + int(hold_min // 5) + 1 < len(ts))
    idx = idx[ok]
    n = len(idx)
    if n == 0:
        return idx, None
    a = atr[idx]; ref = c[idx]
    if sl_mult > 0:
        sl = ref - side * sl_mult * a
    else:
        sl = np.full(n, 0.0)
    tp = (ref + side * tp_mult * a) if tp_mult > 0 else np.zeros(n)
    ev = dict(
        entry_ts=(ts[idx] + M5).astype(np.int64), side=np.full(n, side, dtype=np.int8),
        sl=sl, tp=tp, ref=ref,
        exit_ts=np.zeros(n, dtype=np.int64), max_hold_ms=np.full(n, hold_min * 60000, dtype=np.int64),
        be_on=np.zeros(n), be_r=np.zeros(n), be_lock_r=np.zeros(n), trail_on=np.zeros(n),
        trail_start_r=np.zeros(n), trail_dist_r=np.zeros(n), trail_lock=np.zeros(n),
        clear_tp_on_trail=np.zeros(n), trig=np.zeros(n), expire_ts=np.zeros(n, dtype=np.int64),
        ord_kind=np.zeros(n, dtype=np.int8), mgmt_tick=np.zeros(n, dtype=np.int8),
    )
    return idx, ev


def report(name, ts, idx, ev, tr):
    if ev is None or not tr:
        print(f"{name:54s} n=0")
        return None
    import datetime as dt
    yrs = np.array([dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc).year for t in tr])
    R = np.array([t["R"] for t in tr]); pnl = np.array([t["pnl"] for t in tr])
    w = R[R > 0]; l = R[R <= 0]
    pf = float(w.sum() / max(-l.sum(), 1e-9))
    c_ = np.array([t["sl"] for t in tr]); tp_usd = np.array([t["tp"] - t["sl"] for t in tr])  # crude
    yr = []
    for y in range(2021, 2027):
        msk = yrs == y
        if msk.sum() == 0: continue
        rr = R[msk]
        ww = rr[rr > 0]; ll = rr[rr <= 0]
        pfy = ww.sum() / max(-ll.sum(), 1e-9)
        yr.append(f"{y}:{int(msk.sum())}t/{100*len(ww)/len(rr):.0f}%/{pfy:.2f}/{rr.sum():+.1f}R")
    print(f"{name:54s} n={len(R):4d} WR={100*len(w)/len(R):5.1f}% PF={pf:4.2f} expR={R.mean():+.3f} netR={R.sum():+7.1f} "
          f"maxCL={metrics(tr)['max_cl']} tpd={len(R)/1560:.2f} | " + " ".join(yr), flush=True)
    return dict(name=name, n=len(R), wr=100 * len(w) / len(R), pf=pf, exp_r=float(R.mean()), net_r=float(R.sum()), yr=yr)


def main():
    z = np.load(os.path.join(P2, "features_XAU_M5.npz"), allow_pickle=True)
    X = z["X"].astype(np.float64); names = [str(s) for s in z["names"]]
    ts = z["ts"].astype(np.int64); c = z["c"].astype(np.float64); atr = z["atr15"].astype(np.float64)
    sp = z["sp"].astype(np.float64); import datetime as dt
    hour = ((ts % DAY) // HOUR).astype(int)
    ix = {n: i for i, n in enumerate(names)}
    extra = build_extra()
    tv = X[:, ix["tickvol_z"]]
    spr_rel = X[:, ix["m_spread_rel"]]
    h4 = X[:, ix["h4_trend"]]; h1 = X[:, ix["h1_trend"]]
    xag_z = extra["XAGUSD_z15"]; lead_div = extra["xag_z15_minus_xau"]; xag_beta = extra["xag_r15_minus_beta_xau"]
    n_finite = np.isfinite(xag_z) & np.isfinite(lead_div)
    allm = np.ones(len(ts), bool)
    results = []
    t0 = time.time()
    # ---------- S1 Quiet-Bar Long (tickvol_z) ----------
    for th, hours in itertools.product((-0.6, -0.8, -1.0), ("all", "6-20")):
        hm = allm if hours == "all" else ((hour >= 6) & (hour < 20))
        mask = (tv < th) & hm & np.isfinite(atr) & (atr > 0)
        for (slm, tpm, hold_m, cool) in ((2.0, 0.0, 30, 30), (2.0, 0.0, 60, 60), (1.0, 0.5, 120, 60), (1.5, 0.8, 120, 60), (2.0, 1.2, 120, 60)):
            idx, ev = events_from_mask(ts, c, atr, mask, +1, slm, tpm, hold_m, cool)
            if ev is None: continue
            tr = simulate_events(ev, "XAUUSD")
            r = report(f"S1 tv<{th} {hours} sl{slm} tp{tpm} h{hold_m}", ts, idx, ev, tr)
            if r: results.append(r)
    # ---------- S2 Silver lead long (xag z15) ----------
    for th, hours in itertools.product((1.5, 2.0, 2.5), ("all", "6-20")):
        hm = allm if hours == "all" else ((hour >= 6) & (hour < 20))
        for feat_name, feat in (("xag_z15", xag_z), ("lead_div", lead_div)):
            mask = n_finite & (feat > th) & hm & np.isfinite(atr) & (atr > 0)
            for (slm, tpm, hold_m, cool) in ((2.0, 0.0, 30, 30), (2.0, 0.0, 60, 60), (1.0, 0.5, 120, 60), (1.5, 0.8, 120, 60)):
                idx, ev = events_from_mask(ts, c, atr, mask, +1, slm, tpm, hold_m, cool)
                if ev is None: continue
                tr = simulate_events(ev, "XAUUSD")
                r = report(f"S2 {feat_name}>{th} {hours} sl{slm} tp{tpm} h{hold_m}", ts, idx, ev, tr)
                if r: results.append(r)
    # ---------- S2 short side silver underperformance ----------
    for th in (1.5, 2.0):
        mask = n_finite & (xag_z < -th) & np.isfinite(atr) & (atr > 0)
        idx, ev = events_from_mask(ts, c, atr, mask, -1, 2.0, 0.0, 60, 60)
        tr = simulate_events(ev, "XAUUSD") if ev is not None else []
        report(f"S2S xag_z15<-{th} time60", ts, idx, ev, tr)
    print(f"[eval] done {time.time()-t0:.0f}s")


if __name__ == "__main__":
    main()
