"""Exploratory Data Analysis for XAUUSD In-Sample period (UTC, DST-aware).

Produces data/eda_report.txt with:
 1. Hour-of-day seasonality (USD mean return, %up, range expansion, ATR-normalized) split DST summer/winter.
 2. Day-of-week stats.
 3. Previous-Day High/Low sweep reversal/continuation probabilities by time bucket.
 4. Asia range and London range sweep stats.
 5. Volatility shock continuation/reversal (M5 jump > k*ATR).
 6. Compression (NR7 daily / M15 squeeze) breakout stats.
 7. MAE/MFE distributions for generic long/short entries at each UTC hour (ATR_D1 units).
 8. VWAP deviation reversion stats.
 9. Weekend/Monday gap stats.
Usage: python eda.py [--symbol XAUUSD] [--split is]
"""
import argparse
import datetime as dt
import os
import sys
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from simlib import load_bars, ROOT, DATA

SPLIT = {
    "is": ("2021-01-01", "2024-07-31"),
    "val": ("2024-08-01", "2025-10-07"),
    "oos": ("2025-10-08", "2026-12-27"),
    "all": ("2021-01-01", "2026-12-27"),
}
DAY = 86_400_000
HOUR = 3_600_000


def ms(s):
    return int(dt.datetime.fromisoformat(s).replace(tzinfo=dt.timezone.utc).timestamp() * 1000)


def is_us_dst_ms(ts_ms):
    """Vectorized US DST check (2nd Sunday Mar 02:00 local -> 1st Sunday Nov 02:00), input epoch ms UTC.
    Approximation matching StratUtil.QN_SuIsUSDST applied on UTC calendar (server clock is fixed offset)."""
    sec = ts_ms // 1000
    days = sec // 86400
    ord_d = np.array([dt.date(1970, 1, 1).toordinal() + int(d) for d in days])  # slow; replaced below
    return None


def us_dst_flags(ts_ms):
    """Boolean array: is US DST in effect at UTC timestamp ts_ms (rough local date used, matches EA logic)."""
    # convert to date components with numpy datetime64
    d = (ts_ms // DAY).astype("datetime64[D]")
    y = d.astype("datetime64[Y]").astype(int) + 1970
    m = (d.astype("datetime64[M]").astype(int) % 12) + 1
    # day of month
    dom = (d - d.astype("datetime64[M]")).astype(int) + 1
    # weekday: 0=Mon..6=Sun
    wd = ((d.astype(int) - 4) % 7)  # epoch 1970-01-01 Thursday: (0 - 4) % 7 = 3 -> Thu; check: Monday=0
    # compute nth Sunday of March / Nov
    mar1_wd = ((dt.date(0, 3, 1).toordinal() if False else 0))
    # For each unique year compute DST start/end ordinal
    flags = np.zeros(len(ts_ms), dtype=bool)
    out_d = d
    for yy in np.unique(y):
        mask_y = y == yy
        jan1 = np.datetime64(f"{yy}-01-01", "D")
        # 2nd Sunday of March
        mar1 = np.datetime64(f"{yy}-03-01", "D")
        mar1_wd = (mar1.astype("datetime64[D]").astype(int) - 4) % 7  # 0=Mon..6=Sun
        first_sun_mar = mar1 + (6 - mar1_wd) % 7
        dst_start = first_sun_mar + 7  # 2nd Sunday
        nov1 = np.datetime64(f"{yy}-11-01", "D")
        nov1_wd = (nov1.astype(int) - 4) % 7
        dst_end = nov1 + (6 - nov1_wd) % 7  # 1st Sunday
        dd = out_d[mask_y]
        # DST from 2nd Sunday Mar 02:00 UTC-ish to 1st Sunday Nov 02:00 UTC-ish (use day granularity + hour 2)
        hh = ((ts_ms[mask_y] % DAY) // HOUR)
        after_start = (dd > dst_start) | ((dd == dst_start) & (hh >= 2))
        before_end = (dd < dst_end) | ((dd == dst_end) & (hh < 2))
        flags[mask_y] = after_start & before_end
    return flags


def to_dt64(ts_ms):
    return (ts_ms.astype("datetime64[ms]"))


def hour_of(ts_ms):
    return ((ts_ms % DAY) // HOUR).astype(int)


def day_index(ts_ms):
    return (ts_ms // DAY).astype(int)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbol", default="XAUUSD")
    ap.add_argument("--split", default="is")
    ap.add_argument("--out", default=None)
    ap.add_argument("--start", default=None)
    ap.add_argument("--end", default=None)
    args = ap.parse_args()
    out_path = args.out
    s0, s1 = SPLIT[args.split]
    if args.start: s0 = args.start
    if args.end: s1 = args.end
    t0, t1 = ms(s0), ms(s1)
    m1 = load_bars(args.symbol, "M1")
    d1 = load_bars(args.symbol, "D1")
    h1 = load_bars(args.symbol, "H1")
    lines = []
    def P(*args):
        s = " ".join(str(x) for x in args)
        lines.append(s)
        print(s, flush=True)

    P(f"# EDA {args.symbol} split={args.split} [{s0} .. {s1}]  UTC (DST-aware)")
    # ---------------- 1. Hour of day ----------------
    mask = (h1["ts"] >= t0) & (h1["ts"] < t1)
    ts = h1["ts"][mask]
    o, h, l, c = h1["o"][mask], h1["h"][mask], h1["l"][mask], h1["c"][mask]
    # previous day ATR approx: rolling 14-day mean range from D1
    d1r = d1["h"] - d1["l"]
    atr_d1 = np.convolve(d1r, np.ones(14) / 14.0, mode="full")[: len(d1r)]
    atr_d1 = np.concatenate(([np.nan] * 13, np.convolve(d1r, np.ones(14) / 14.0, mode="valid")))
    day_ids = day_index(d1["ts"])
    atr_map = dict(zip(day_ids, atr_d1))
    prev_day_map = {}
    prev_day_idx = {}
    for i in range(1, len(day_ids)):
        prev_day_map[int(day_ids[i])] = int(day_ids[i - 1])
        prev_day_idx[int(day_ids[i])] = i - 1
    atr_prev_map = {}
    for i in range(1, len(day_ids)):
        atr_prev_map[int(day_ids[i])] = atr_d1[i - 1]
    hh = hour_of(ts)
    dst = us_dst_flags(ts)
    day_of_bar = day_index(ts)
    prev_atr = np.array([atr_prev_map.get(int(d), np.nan) for d in day_of_bar])
    # D1 bar ts is 00:00 of day; previous day key = d-1 (weekend gaps -> nan-ish fallback)
    # fallback: use last valid ATR
    last = np.nan
    filled = []
    for v in prev_atr:
        if not np.isnan(v):
            last = v
        filled.append(last)
    prev_atr = np.array(filled)
    rng = h - l
    ret = c - o
    P("\n## 1. Hour-of-day stats (H1 bars, volume = bid ticks)")
    for season, lab in ((True, "SUMMER(US DST)"), (False, "WINTER")):
        P(f"### {lab}")
        P("hr  n      meanRet$  medRet$  %up   meanRange$  expRange/ATRprev  |ret|/range")
        for hr in range(24):
            m = (hh == hr) & (dst == season)
            if m.sum() < 20:
                continue
            P(f"{hr:02d} {m.sum():5d} {ret[m].mean():9.3f} {np.median(ret[m]):8.3f} {100*(ret[m]>0).mean():5.1f} {rng[m].mean():10.3f} {np.nanmean(rng[m]/prev_atr[m]):14.3f} {np.nanmean(np.abs(ret[m])/np.maximum(rng[m],1e-9)):12.3f}")
    # ---------------- 2. Day of week ----------------
    P("\n## 2. Day-of-week (D1 bars)")
    dm = (d1["ts"] >= t0) & (d1["ts"] < t1)
    wd = ((d1["ts"][dm] // DAY + 3) % 7).astype(int)  # 0=Mon (1970-01-01 Thu -> +3)
    dret = d1["c"][dm] - d1["o"][dm]
    drng = d1["h"][dm] - d1["l"][dm]
    gap = d1["o"][dm] - np.concatenate(([np.nan], d1["c"][dm][:-1]))
    for w in range(7):
        m = wd == w
        if m.sum() < 5:
            continue
        P(f"wd={w} n={m.sum():4d} meanRet={dret[m].mean():8.3f} %up={100*(dret[m]>0).mean():5.1f} meanRange={drng[m].mean():8.3f} meanGap={np.nanmean(gap[m]):8.3f} gapFill%={100*np.nanmean(np.abs(gap[m]) < np.abs(gap[m])*0 + 1):.0f}")
    # ---------------- 3-8 on M1 ----------------
    mt = m1["ts"]
    mo, mh, ml, mc = m1["o"], m1["h"], m1["l"], m1["c"]
    mm = (mt >= t0) & (mt < t1)
    mt, mo, mh, ml, mc = mt[mm], mo[mm], mh[mm], ml[mm], mc[mm]
    mday = day_index(mt)
    mhh = hour_of(mt)
    mmin = ((mt % DAY) // 60000).astype(int)
    # day arrays from D1: previous day H/L
    dts = d1["ts"]
    dhi = d1["h"]
    dlo = d1["l"]
    dclose = d1["c"]
    dopen = d1["o"]
    day_key = day_index(dts)
    prev_of_day = prev_day_idx
    uniq_days = np.unique(mday)

    # helper: for each day, slice of M1 arrays
    day_slices = {}
    bounds = np.searchsorted(mday, uniq_days, side="left")
    endb = np.searchsorted(mday, uniq_days, side="right")
    for k, d in enumerate(uniq_days):
        day_slices[int(d)] = (bounds[k], endb[k])

    # ---- 3. PDH/PDL sweep ----
    P("\n## 3. Previous-Day High/Low sweep events (first touch then behaviour)")
    P("Dir  hour_bucket  n   close_back_30m%  close_back_60m%  fwdRet60m$  fwdRet120m$  reached +-0.5ATR %")
    bucket_edges = [0, 7, 12, 14, 16, 18, 21, 24]
    stats = {}
    for d in uniq_days:
        d = int(d)
        di = prev_of_day.get(d)
        if di is None:
            continue
        pdh, pdl = dhi[di], dlo[di]
        s, e = day_slices[d]
        if e - s < 60:
            continue
        highs = mh[s:e]
        lows = ml[s:e]
        closes = mc[s:e]
        hours = mhh[s:e]
        a = atr_prev_map.get(d, np.nan)
        if np.isnan(a):
            a = 50.0
        # first sweep above PDH
        for side, lvl, arr in ((+1, pdh, highs), (-1, pdl, lows)):
            hit = np.flatnonzero((arr > lvl) if side > 0 else (arr < lvl))
            if len(hit) == 0:
                continue
            i = hit[0]
            hr = int(hours[i])
            if hr >= 21:
                continue
            b = np.searchsorted(bucket_edges, hr, side="right") - 1
            px = closes[i]
            def fwd(nmin, side=side, i=i):
                j = i + nmin
                if j >= len(closes):
                    return np.nan
                return (closes[j] - px) * (-1) * side if False else (closes[j] - px) * (-side)
            # reversal: for upside sweep: close back below PDH within 30m -> close[j] < pdh
            cb30 = (closes[min(i + 30, len(closes) - 1)] < lvl) if side > 0 else (closes[min(i + 30, len(closes) - 1)] > lvl)
            cb60 = (closes[min(i + 60, len(closes) - 1)] < lvl) if side > 0 else (closes[min(i + 60, len(closes) - 1)] > lvl)
            r60 = fwd(60)
            r120 = fwd(120)
            # continuation: move another 0.5 ATR beyond level within 120m
            seg = (closes[i:i + 120] - lvl) * side
            cont = bool(np.any(seg >= 0.5 * a)) if len(seg) else False
            key = (side, b)
            stats.setdefault(key, []).append((cb30, cb60, r60, r120, cont))
    for side in (+1, -1):
        for b in range(len(bucket_edges) - 1):
            v = stats.get((side, b), [])
            if len(v) < 10:
                continue
            arr = np.array(v, dtype=float)
            P(f"{'UP' if side>0 else 'DN':3s} {bucket_edges[b]:02d}-{bucket_edges[b+1]:02d}h  n={len(v):4d}  cb30={100*np.nanmean(arr[:,0]):5.1f}  cb60={100*np.nanmean(arr[:,1]):5.1f}  ret60={np.nanmean(arr[:,2]):7.3f}  ret120={np.nanmean(arr[:,3]):7.3f}  cont0.5ATR={100*arr[:,4].mean():5.1f}")

    # ---- 4. Asia range & London range sweeps ----
    P("\n## 4. Asia range (00-07 UTC) & London range (07-16 UTC) sweep -> reversal stats")
    for rng_name, (rh0, rh1), sess_name, (sh0, sh1) in (
        ("Asia", (0, 7), "London07-16", (7, 16)),
        ("Asia", (0, 7), "NY13-20", (13, 20)),
        ("London", (7, 16), "NY/PM16-21", (16, 21)),
    ):
        rows = []
        for d in uniq_days:
            d = int(d)
            s, e = day_slices[d]
            hrs = mhh[s:e]
            a = atr_prev_map.get(d, np.nan)
            if np.isnan(a):
                continue
            rmask = (hrs >= rh0) & (hrs < rh1)
            if rmask.sum() < 60:
                continue
            rh, rl = mh[s:e][rmask].max(), ml[s:e][rmask].min()
            smask = (hrs >= sh0) & (hrs < sh1)
            if smask.sum() < 30:
                continue
            idxs = np.flatnonzero(smask) + s
            for side, lvl in ((+1, rh), (-1, rl)):
                vals = (mh[idxs] > lvl) if side > 0 else (ml[idxs] < lvl)
                hit = np.flatnonzero(vals)
                if len(hit) == 0:
                    continue
                i = idxs[hit[0]]
                # reversal = close back inside range within 30m (below rh / above rl)
                j30 = min(i + 30, s + len(hrs) - 1)
                rev30 = (mc[j30] < lvl) if side > 0 else (mc[j30] > lvl)
                # continuation: reach 0.5 ATR beyond range boundary within 60m
                seg = (mc[i:min(i + 60, s + len(hrs))] - lvl) * side
                cont = bool(np.any(seg >= 0.5 * a)) if len(seg) else False
                # reversal trade result: short at lvl after sweep if rev30, exit at range mid (rh+rl)/2 or opposite side
                mid = (rh + rl) / 2
                rows.append((side, rev30, cont, (mc[min(i + 60, s + len(hrs) - 1)] - lvl) * (-side)))
        arr = np.array(rows, dtype=float)
        if len(arr) == 0:
            continue
        for side in (+1, -1):
            q = arr[arr[:, 0] == side]
            P(f"{rng_name}->{sess_name} sweep {'UP' if side>0 else 'DN'} n={len(q):4d} rev30(back inside)={100*np.nanmean(q[:,1]):5.1f}% cont0.5ATR60m={100*q[:,2].mean():5.1f}% meanRevRet60m={np.nanmean(q[:,3]):7.3f}")

    # ---- 5. Volatility shock M5 ----
    P("\n## 5. M5 volatility shock (> k * ATR_M5_avg) continuation/reversal")
    m5t = (mt // 300000) * 300000
    ub, inv = np.unique(m5t, return_inverse=True)
    m5o = np.full(len(ub), np.nan); m5h = np.full(len(ub), -np.inf); m5l = np.full(len(ub), np.inf); m5c = np.full(len(ub), np.nan)
    m5o[inv[0]] = mo[0]
    np.minimum.at(m5l, inv, ml); np.maximum.at(m5h, inv, mh)
    # open/close: first/last in each bucket
    first = np.unique(inv, return_index=True)[1]
    lastidx = len(inv) - 1 - np.unique(inv[::-1], return_index=True)[1]
    m5o = mo[first]; m5c = mc[lastidx]
    tr5 = np.maximum(m5h - m5l, np.maximum(np.abs(m5h - np.concatenate(([m5o[0]], m5c[:-1]))), np.abs(m5l - np.concatenate(([m5o[0]], m5c[:-1])))))
    atr5 = np.convolve(tr5, np.ones(48) / 48.0, mode="full")[: len(tr5)]
    ret5 = m5c - m5o
    for k in (2.0, 2.5, 3.0):
        shock = np.abs(ret5) > k * atr5
        shock[:60] = False
        idx = np.flatnonzero(shock)
        if len(idx) == 0:
            continue
        for hrz in (3, 6, 12):  # x5min
            j = idx + hrz
            ok = j < len(m5c)
            ii = idx[ok]; jj = j[ok]
            fwd = (m5c[jj] - m5c[ii]) * np.sign(ret5[ii])  # signed in shock direction
            cont = (fwd > 0).mean()
            P(f"k={k} shock n={ok.sum():5d} horizon={hrz*5}m: signed fwd mean=${fwd.mean():7.3f} median=${np.median(fwd):7.3f} continuation%={100*cont:5.1f} P(>=0.3ATR5)={100*(fwd>=0.3*atr5[ii]).mean():5.1f} P(<=-0.3ATR5)={100*(fwd<=-0.3*atr5[ii]).mean():5.1f}")
        # by hour bucket (6x5min = 30m forward, signed continuation in shock direction)
        hh_sh = hour_of(m5t[idx])
        okh = idx + 6 < len(m5c)
        cont6 = ((m5c[np.minimum(idx + 6, len(m5c) - 1)] - m5c[idx]) * np.sign(ret5[idx]))
        parts = []
        for h in range(24):
            m = (hh_sh == h) & okh
            if m.sum() > 20:
                parts.append(f"{h:02d}h:{100*(cont6[m]>0).mean():4.0f}%({m.sum()})")
        P(f"  shock k={k} continuation>0 in 30m by hour: " + " ".join(parts))

    # ---- 6. Daily NR7 compression ----
    P("\n## 6. Daily compression NR7 (range smallest of last 7 days) next 1-2 day behaviour")
    n = len(d1r)
    nr7 = np.zeros(n, dtype=bool)
    for i in range(7, n):
        nr7[i] = d1r[i] == d1r[i - 6:i + 1].min()
    dmask = (d1["ts"] >= t0) & (d1["ts"] < t1)
    idx = np.flatnonzero(nr7 & dmask)
    if len(idx):
        nxt_open = d1["o"][idx]; nxt_close = d1["c"][idx]; nxt_hi = d1["h"][idx]; nxt_lo = d1["l"][idx]
        P(f"NR7 n={len(idx)} nextDay |ret| mean={np.mean(np.abs(nxt_close-nxt_open)):.3f} vs all={np.mean(np.abs(d1['c'][dmask]-d1['o'][dmask])):.3f}, nextDay range={np.mean(nxt_hi-nxt_lo):.3f} vs all={np.mean((d1['h']-d1['l'])[dmask]):.3f}")

    # ---- 7. MAE / MFE by entry hour ----
    P("\n## 7. Generic entry at HH:00 UTC: MFE / MAE over next 4h (in USD and in units of prev-day ATR)")
    P("hr  side  n    MFE_med  MFE_p75  MAE_med  MAE_p75  MFE/MAE_med  P(MFE>=0.5ATR)  P(MAE<=-0.5ATR) P(hit +0.5ATR before -0.3ATR)")
    # build index from M1 timestamps for quick lookup
    for hr in range(0, 24):
        # entries at each day HH:00
        sel = np.flatnonzero((mhh == hr) & (mmin % 60 == 0))
        if len(sel) < 30:
            continue
        for side in (+1, -1):
            mfes, maes, ratios, hitp, hita, first_hit = [], [], [], [], [], []
            for i in sel:
                j = i + 240
                if j >= len(mc):
                    continue
                dd = int(mday[i])
                a = atr_prev_map.get(dd, np.nan)
                if np.isnan(a):
                    continue
                seg_h = mh[i:j]; seg_l = ml[i:j]
                entry = mc[i]
                if side > 0:
                    mfe = seg_h.max() - entry; mae = entry - seg_l.min()
                else:
                    mfe = entry - seg_l.min(); mae = seg_h.max() - entry
                mfes.append(mfe); maes.append(mae); ratios.append(mfe / max(mae, 1e-9))
                hitp.append(mfe >= 0.5 * a); hita.append(mae >= 0.5 * a)
                # first hit of +0.5ATR vs -0.3ATR
                tp_hit = np.flatnonzero((seg_h >= entry + 0.5 * a) if side > 0 else (seg_l <= entry - 0.5 * a))
                sl_hit = np.flatnonzero((seg_l <= entry - 0.3 * a) if side > 0 else (seg_h >= entry + 0.3 * a))
                it = tp_hit[0] if len(tp_hit) else 10**9
                isl = sl_hit[0] if len(sl_hit) else 10**9
                first_hit.append(it < isl if (it < 10**9 or isl < 10**9) else np.nan)
            mfes = np.array(mfes); maes = np.array(maes)
            if len(mfes) < 20:
                continue
            P(f"{hr:02d} {'LONG ' if side>0 else 'SHORT'} {len(mfes):5d} {np.median(mfes):8.3f} {np.percentile(mfes,75):8.3f} {np.median(maes):8.3f} {np.percentile(maes,75):8.3f} {np.median(ratios):12.3f} {100*np.mean(hitp):14.1f} {100*np.mean(hita):15.1f} {100*np.nanmean(first_hit):10.1f}")

    # ---- 8. VWAP deviation ----
    P("\n## 8. Daily-session VWAP (from 00:00 UTC, volume=ticks proxy=1) deviation reversion (M1 closes)")
    # compute cumulative VWAP per day on M1 typical price
    tp = (mh + ml + mc) / 3.0
    vwap = np.empty(len(mt))
    # group boundaries
    starts = np.concatenate(([0], np.flatnonzero(np.diff(mday)) + 1))
    ends = np.concatenate((np.flatnonzero(np.diff(mday)) + 1, [len(mt)]))
    for st, en in zip(starts, ends):
        cs = np.cumsum(tp[st:en])
        idxs = np.arange(1, en - st + 1)
        vwap[st:en] = cs / idxs
    dev = mc - vwap
    # rolling sigma of dev within day (expanding std)
    sig = np.empty(len(mt))
    for st, en in zip(starts, ends):
        seg = dev[st:en]
        cs2 = np.cumsum(seg * seg)
        idxs = np.arange(1, en - st + 1)
        sd = np.sqrt(np.maximum(cs2 / idxs, 1e-12))
        sig[st:en] = sd
    z = dev / np.maximum(sig, 1e-9)
    for zth in (1.5, 2.0, 2.5):
        for side in (+1, -1):
            ev = np.flatnonzero((z * side > zth) & (mmin >= 60) & (mmin < 1200))
            # non-overlapping sample every 30 min
            if len(ev) == 0:
                continue
            keep = []
            lastt = -10**12
            for i in ev:
                if mt[i] - lastt >= 30 * 60000:
                    keep.append(i); lastt = mt[i]
            ev = np.array(keep)
            rows = []
            for i in ev:
                # forward 30/60/120 min: return towards vwap (signed by -side)
                j30 = min(i + 30, len(mc) - 1); j60 = min(i + 60, len(mc) - 1); j120 = min(i + 120, len(mc) - 1)
                rows.append(((mc[j30] - mc[i]) * -side, (mc[j60] - mc[i]) * -side, (mc[j120] - mc[i]) * -side))
            arr = np.array(rows)
            P(f"z{'>' if side>0 else '<'}{zth} n={len(ev):5d} meanRevRet(signed to vwap): 30m={arr[:,0].mean():7.3f} 60m={arr[:,1].mean():7.3f} 120m={arr[:,2].mean():7.3f} | P30m>0={100*(arr[:,0]>0).mean():5.1f}% P60m>0={100*(arr[:,1]>0).mean():5.1f}% P120m>0={100*(arr[:,2]>0).mean():5.1f}%")

    # ---- 9. Gaps ----
    P("\n## 9. Daily open gap vs previous close (USD), fill within same day")
    rows = []
    for i in range(1, len(dts)):
        d = int(day_key[i])
        if not (t0 <= dts[i] < t1):
            continue
        g = dopen[i] - dclose[i - 1]
        if abs(g) < 1e-6:
            continue
        filled = (dlo[i] <= dclose[i - 1] <= dhi[i])
        rows.append((g, filled))
    if rows:
        arr = np.array(rows)
        P(f"gaps n={len(arr)} meanAbsGap={np.abs(arr[:,0]).mean():.3f} filledSameDay={100*arr[:,1].mean():.1f}%")

    out = out_path or os.path.join(DATA, f"eda_report_{args.split}.txt")
    with open(out, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    print("[eda] ->", out)


if __name__ == "__main__":
    main()
