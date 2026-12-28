"""Phase 3 Pillar 1: H1/H4/D1 structural, session-handoff, overnight/intraday, seasonal & post-extreme study.
Pure statistics (no cost) to screen hypotheses before tick-exact simulation."""
import argparse, os, sys, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p3lib as L

DAY, HOUR = L.DAY, L.HOUR
RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
os.makedirs(RES, exist_ok=True)


def stat_block(name, vals, years, out, unit="bp", show_years=True):
    v = vals[np.isfinite(vals)]
    if len(v) < 5:
        out.append(f"  {name:38s} n={len(v)} (insufficient)")
        return None
    scale = 1e4 if unit == "bp" else 1.0
    m = v.mean() * scale
    sd = v.std(ddof=1) * scale
    t = v.mean() / (v.std(ddof=1) / np.sqrt(len(v)))
    hit = 100 * np.mean(v > 0)
    ys = []
    for y in range(2021, 2027):
        vv = vals[(years == y) & np.isfinite(vals)]
        if len(vv) >= 3:
            ys.append((y, len(vv), vv.mean() * scale, 100 * np.mean(vv > 0)))
    ytxt = " ".join(f"{y}:{mm:+.1f}({n},{h:.0f}%)" for y, n, mm, h in ys) if show_years else ""
    pos = sum(1 for _, _, mm, _ in ys if mm > 0)
    out.append(f"  {name:38s} n={len(v):4d} mean={m:+7.2f}{unit} t={t:+5.2f} hit={hit:4.1f}% posY={pos}/{len(ys)} | {ytxt}")
    return dict(n=len(v), mean=m, t=t, hit=hit, pos=pos, nyr=len(ys), ys=ys)


def session_table(sym, m5, out):
    ts = m5["ts"]
    d0 = int(ts[0] // DAY) - 1
    d1 = int(ts[-1] // DAY) + 1
    dates = np.arange(d0, d1)
    days = len(dates)
    def bnd(off_h):  # off in hours from date midnight
        return dates * DAY + int(off_h * HOUR)
    p0 = L.price_at_boundary_vec(m5, bnd(0))
    p7 = L.price_at_boundary_vec(m5, bnd(7))
    p13 = L.price_at_boundary_vec(m5, bnd(13))
    p21 = L.price_at_boundary_vec(m5, bnd(21))
    p0n = np.roll(p0, -1); p7n = np.roll(p7, -1); p13n = np.roll(p13, -1); p21n = np.roll(p21, -1)
    p0n[-1] = np.nan; p7n[-1] = np.nan; p13n[-1] = np.nan; p21n[-1] = np.nan
    asia = p7 / p0 - 1.0
    lon = p13 / p7 - 1.0
    ny = p21 / p13 - 1.0
    off = p13n / p21 - 1.0             # 21:00 -> next 13:00
    late = p0n / p21 - 1.0             # 21:00 -> next 00:00
    pre = p13 / p0n - 1.0              # 00:00 -> 13:00 (this day)
    day = p21 / p0 - 1.0               # 00:00 -> 21:00 (intraday day)
    d1ret = p21 / p21n_prev(p21)  # placeholder replaced below
    years = (dates * DAY)
    years = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).year for t in dates * DAY])
    out.append(f"\n== {sym} SESSION RETURNS (UTC boundaries 00/07/13/21; 2021-2026) ==")
    for nm, arr in (("Asia 00-07", asia), ("London 07-13", lon), ("NY 13-21 (US hours)", ny),
                    ("Off 21->next13 (overnight+Asia)", off), ("Late 21-00", late),
                    ("Pre 00-13", pre), ("Day 00-21", day)):
        stat_block(nm, arr, years, out)
    # long-only compounding: overnight+asia (off) vs US hours (ny)
    for nm, arr in (("LONG off 21->13", off), ("LONG US 13->21", ny)):
        v = np.where(np.isfinite(arr), arr, 0.0)
        tot = np.sum(np.log1p(v))
        out.append(f"  {nm:38s} total log-return={100*(np.exp(tot)-1):+7.1f}%  ann={(100*((np.exp(tot))**(1/6)-1)):+.1f}%/yr")
        ys = []
        for y in range(2021, 2027):
            vv = v[years == y]; ys.append(f"{y}:{100*(np.prod(1+vv)-1):+.1f}%")
        out.append("      per-year: " + " ".join(ys))
    # handoff conditionals
    out.append("  -- session handoff --")
    for a_nm, a, b_nm, b in (("Asia", asia, "London", lon), ("London", lon, "NY", ny), ("NY", ny, "Off(21->13)", off), ("Off", off, "Asia", asia)):
        ok = np.isfinite(a) & np.isfinite(b)
        aa, bb = a[ok], b[ok]
        if len(aa) < 50: continue
        c = np.corrcoef(aa, bb)[0, 1]
        for sgn, lab in ((1, f"{a_nm}>0"), (-1, f"{a_nm}<0")):
            msk = (aa * sgn) > 0
            cont = np.mean(bb[msk] > 0) if sgn > 0 else np.mean(bb[msk] < 0)
            out.append(f"    {b_nm:10s} after {lab:14s}: n={msk.sum():4d} mean={1e4*bb[msk].mean():+6.2f}bp cont%={100*cont:4.1f} | corr={c:+.3f}")
    # day of week on day return (00-21), Mon..Fri
    out.append("  -- day of week (00-21 UTC day return) / full day via 21->21 --")
    hh = p21
    r21 = np.full(len(dates), np.nan)
    r21[1:] = hh[1:] / hh[:-1] - 1.0  # 21:00 prev -> 21:00 this day (overnight + sessions)
    wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in dates * DAY])
    for w, nm in enumerate(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]):
        stat_block(f"21->21 {nm}", r21[wd == w], years[wd == w], out, show_years=False)
    # turn of month on 21->21 return
    dom = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).day for t in dates * DAY])
    mdays = np.array([np.sum((dom == dom[i]) & (years == years[i])) for i in range(len(dates))])
    tom = (dom <= 3) | (dom >= mdays - 1)
    out.append("  -- turn-of-month --")
    stat_block("TOM (last2+first3) 21->21", r21[tom], years[tom], out, show_years=False)
    stat_block("Mid-month 21->21", r21[~tom], years[~tom], out, show_years=False)
    return dict(dates=dates, asia=asia, lon=lon, ny=ny, off=off, day=day, r21=r21, wd=wd, dom=dom)


def p21n_prev(p21):
    # helper only for placeholder line above (never used in stats)
    return p21


def structural_table(sym, m5, out):
    """D1/H4 features from M5: post-extreme-day, vol contraction, squeeze, trend-conditioned forward returns."""
    d1 = L.resample_m5(m5, 1440)
    h4 = L.resample_m5(m5, 240)
    h1 = L.resample_m5(m5, 60)
    ts = d1["ts"]; c = d1["c"]; h = d1["h"]; l = d1["l"]; o = d1["o"]; n = len(ts)
    pc = np.concatenate(([np.nan], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    # ATR14 (Wilder-like SMA of TR)
    atr = np.full(n, np.nan)
    cs = np.cumsum(np.nan_to_num(tr))
    for i in range(14, n):
        atr[i] = np.mean(tr[i - 13:i + 1])
    atr_prev = np.concatenate(([np.nan], atr[:-1]))
    ret = np.full(n, np.nan); ret[1:] = c[1:] / c[:-1] - 1.0
    fwd1 = np.full(n, np.nan); fwd3 = np.full(n, np.nan)
    fwd1[:-1] = c[1:] / c[:-1] - 1.0
    fwd3[:-3] = c[3:] / c[:-3] - 1.0
    yrs = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).year for t in ts])
    out.append(f"\n== {sym} D1 STRUCTURE (UTC daily bars; forward returns from D1 close) ==")
    # 1) post-extreme-day
    for k in (1.5, 2.0):
        ext = np.abs(c - pc) > k * atr_prev
        for sgn, lab in ((1, "UP"), (-1, "DOWN")):
            m = ext & (ret * sgn > 0)
            stat_block(f"after {lab} day >{k}xATR: fwd1", fwd1[m], yrs[m], out)
            stat_block(f"after {lab} day >{k}xATR: fwd3", fwd3[m], yrs[m], out)
    # 2) volatility contraction metrics
    rng = h - l
    inside = np.zeros(n, bool); inside[1:] = (h[1:] <= h[:-1]) & (l[1:] >= l[:-1])
    nr4 = np.zeros(n, bool); nr7 = np.zeros(n, bool)
    for i in range(7, n):
        nr4[i] = rng[i] <= np.min(rng[i - 3:i + 1]) + 1e-12
        nr7[i] = rng[i] <= np.min(rng[i - 6:i + 1]) + 1e-12
    # ATR14 percentile (trailing 252, shift 1)
    atr_pct = np.full(n, np.nan)
    for i in range(252, n):
        w = atr[i - 252:i]
        w = w[np.isfinite(w)]
        if len(w) > 50:
            atr_pct[i] = np.mean(w <= atr[i])
    # close vs SMA200 and EMA50/200 D1
    sma200 = np.full(n, np.nan); sma200[200:] = np.array([c[i - 199:i + 1].mean() for i in range(200, n)])
    up_trend = c > sma200
    # H4 ATR / D1 ATR ratio
    h4_tr = np.maximum(h4["h"] - h4["l"], np.maximum(np.abs(h4["h"] - np.concatenate(([h4["c"][0]], h4["c"][:-1]))),
                                                      np.abs(h4["l"] - np.concatenate(([h4["c"][0]], h4["c"][:-1])))))
    h4_atr = np.full(len(h4["ts"]), np.nan)
    for i in range(14, len(h4["ts"])): h4_atr[i] = np.mean(h4_tr[i - 13:i + 1])
    # map h4 atr (last closed H4 bar at D1 close ts) to D1 rows
    h4_close_ts = h4["ts"] + 4 * HOUR
    j = np.searchsorted(h4_close_ts, ts + DAY, side="right") - 1  # last H4 bar closing at/before this D1 close
    h4_atr_d1 = np.where((j >= 0) & (j < len(h4_atr)), h4_atr[np.clip(j, 0, len(h4_atr) - 1)], np.nan)
    ratio = h4_atr_d1 / atr
    ratio_pct = np.full(n, np.nan)
    for i in range(252, n):
        w = ratio[i - 252:i]; w = w[np.isfinite(w)]
        if len(w) > 50: ratio_pct[i] = np.mean(w <= ratio[i])
    squ = (atr_pct < 0.20) | (ratio_pct < 0.20)
    out.append("  -- volatility contraction (flags at D1 close; fwd 1d/3d) --")
    for nm, m in (("ATR_D1 pct<20%", atr_pct < 0.20), ("ATR_H4/ATR_D1 pct<20%", ratio_pct < 0.20),
                  ("Inside day", inside), ("NR4", nr4), ("NR7", nr7),
                  ("Squeeze(ATR or ratio)", squ)):
        for tlab, tm in (("all", np.ones(n, bool)), ("D1 up (c>SMA200)", up_trend), ("D1 down", ~up_trend)):
            mm = m & tm & np.isfinite(fwd3)
            stat_block(f"{nm} {tlab}: fwd1", fwd1[mm], yrs[mm], out, show_years=True)
            stat_block(f"{nm} {tlab}: fwd3", fwd3[mm], yrs[mm], out, show_years=True)
            # expansion: abs move in ATR units vs baseline
            if mm.sum() > 20:
                ab = np.abs(fwd3[mm]) * c[mm] / atr[mm] * 100
                out.append(f"      -> |fwd3|/ATR avg={ab.mean():.2f}% (n={mm.sum()})")
    okb = np.isfinite(fwd3) & np.isfinite(atr)
    base_ab = np.nanmean(np.abs(fwd3[okb]) * c[okb] / atr[okb]) * 100
    out.append(f"  baseline |fwd3|/ATR avg={base_ab:.2f}%")
    # 3) trend-following D1 baseline: long if close>SMA200, hold 1/3d
    out.append("  -- trend baseline (D1 close>SMA200 long; <SM200 short) fwd1/fwd3 --")
    stat_block("long above SMA200 fwd1", fwd1[up_trend], yrs[up_trend], out)
    stat_block("long above SMA200 fwd3", fwd3[up_trend], yrs[up_trend], out)
    dn = ~up_trend & np.isfinite(sma200)
    stat_block("short below SMA200 fwd1", -fwd1[dn], yrs[dn], out)
    stat_block("short below SMA200 fwd3", -fwd3[dn], yrs[dn], out)
    return dict(d1=d1, atr=atr, atr_pct=atr_pct, ratio_pct=ratio_pct, squ=squ, inside=inside,
                nr4=nr4, nr7=nr7, sma200=sma200, h4=h4, h1=h1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbols", nargs="+", default=["XAUUSD"])
    a = ap.parse_args()
    for sym in a.symbols:
        m5 = L.load_m5(sym)
        out = [f"########## {sym} ##########"]
        session_table(sym, m5, out)
        structural_table(sym, m5, out)
        txt = "\n".join(out)
        open(os.path.join(RES, f"study_{sym}.txt"), "w", encoding="utf-8").write(txt)
        print(txt)


if __name__ == "__main__":
    main()
