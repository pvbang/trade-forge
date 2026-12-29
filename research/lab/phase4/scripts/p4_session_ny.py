"""Pillar 2 event study: NYSE cash open / Initial Balance, COMEX 08:20 NY, London-NY overlap on M5 bars."""
import os, sys, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import L, DAY, HOUR, M5, load_m5, ny_to_utc_ms, utc_date, COST
from p3lib import resample_m5

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
SYMS = [s for s in ["XAUUSD", "XAGUSD", "US500", "BTCUSD", "USTEC", "US30"] if os.path.exists(os.path.join(L.DATA, "bars_ext" if s in ("US500", "USTEC", "US30", "BTCUSD", "GBPUSD") else "bars", s, "M5.parquet")) or True]


def has_data(sym):
    for base in ("bars", "bars_ext"):
        if os.path.exists(os.path.join(L.DATA, base, sym, "M5.parquet")):
            return True
    return False


def day_index(m5):
    """Map each bar to its UTC date integer and per-day start/end indices."""
    d = (m5["ts"] // DAY).astype(np.int64)
    uniq, starts = np.unique(d, return_index=True)
    ends = np.concatenate((starts[1:], [len(d)]))
    return d, uniq, starts, ends


def daily_atr(m5, n=14):
    d, uniq, starts, ends = day_index(m5)
    hi = np.maximum.reduceat(m5["h"], starts)
    lo = np.minimum.reduceat(m5["l"], starts)
    prev_c = np.concatenate(([m5["c"][0]], m5["c"][ends - 1][:-1]))
    tr = np.maximum(hi - lo, np.maximum(np.abs(hi - prev_c), np.abs(lo - prev_c)))
    atr = np.full(len(uniq), np.nan)
    for i in range(1, len(uniq)):
        a = tr[max(0, i - n):i]
        atr[i] = a.mean()
    return uniq, starts, ends, atr


def session_profile(sym, anchor="ny_open"):
    """Return dict: offsets (M5 steps), ret per step, cum profile, by-year monthly profiles; per-day event stats."""
    m5 = load_m5(sym)
    ts = m5["ts"]; o = m5["o"].astype(float); h = m5["h"].astype(float); l = m5["l"].astype(float); c = m5["c"].astype(float)
    d, uniq, starts, ends = day_index(m5)
    duniq, dstarts, dends, datr = daily_atr(m5)
    ymap = {u: int(u // 365) for u in uniq}
    prof = {}
    day_rows = []
    for di, u in enumerate(uniq):
        dd = utc_date(int(u) * DAY)
        if dd.weekday() >= 5 and sym not in ("BTCUSD",):
            pass  # crypto weekends still trade
        try:
            if anchor == "ny_open":
                t0 = ny_to_utc_ms(dd.year, dd.month, dd.day, 9, 30)
                t1 = ny_to_utc_ms(dd.year, dd.month, dd.day, 16, 0)
            elif anchor == "comex":
                t0 = ny_to_utc_ms(dd.year, dd.month, dd.day, 8, 20)
                t1 = ny_to_utc_ms(dd.year, dd.month, dd.day, 11, 30)
            elif anchor == "overlap":
                t0 = ny_to_utc_ms(dd.year, dd.month, dd.day, 8, 0)
                t1 = ny_to_utc_ms(dd.year, dd.month, dd.day, 11, 30)
        except Exception:
            continue
        a = starts[di]; e = ends[di]
        # indices for offset range -13..+54 M5 steps
        j0 = np.searchsorted(ts[a:e], t0) + a
        if j0 >= e or abs(ts[min(j0, e - 1)] - t0) > 10 * 60000:
            continue
        if j0 + 6 >= e:
            continue
        p0 = o[j0]
        if not np.isfinite(p0) or p0 <= 0:
            continue
        # profile closes at offsets k = -13..+54
        row = np.full(68, np.nan)
        for k in range(-13, 55):
            j = j0 + k
            if a <= j < e:
                row[k + 13] = c[j] / p0 - 1.0
        prof.setdefault(0, []).append((ts[j0], row, datr[di]))
        # IB stats: first 12 bars from open (09:30-10:30)
        if anchor == "ny_open" and j0 + 12 <= e:
            ib_h = h[j0:j0 + 12].max(); ib_l = l[j0:j0 + 12].min()
            ib_c = c[j0 + 11]
            after = slice(j0 + 12, e)
            day_h = h[j0:e].max(); day_l = l[j0:e].min(); day_c = c[e - 1]
            if e - (j0 + 12) >= 6:
                a_h = h[j0 + 12:e].max(); a_l = l[j0 + 12:e].min()
                up_break = a_h > ib_h
                dn_break = a_l < ib_l
                # first break side
                side_b = 0
                if up_break or dn_break:
                    iu = np.argmax(h[j0 + 12:e] > ib_h) if up_break else 10 ** 9
                    idn = np.argmax(l[j0 + 12:e] < ib_l) if dn_break else 10 ** 9
                    side_b = 1 if iu < idn else -1
                ib_rng = ib_h - ib_l
                atr = datr[di]
                ext_up = (day_h - ib_h) / max(ib_rng, 1e-9)
                ext_dn = (ib_l - day_l) / max(ib_rng, 1e-9)
                day_rows.append(dict(ts=int(ts[j0]), year=dd.year, dt=dd, ib_rng=ib_rng, atr=atr,
                                     ib_atr=ib_rng / atr if atr and np.isfinite(atr) and atr > 0 else np.nan,
                                     side_b=side_b, ext_up=ext_up, ext_dn=ext_dn,
                                     close_pos=(day_c - ib_l) / max(ib_rng, 1e-9),
                                     ib_part=((ib_c - ib_l) / max(ib_rng, 1e-9) - 0.5),
                                     ret_ib=(ib_c - p0) / p0))
    return prof, day_rows


def agg_profile(rows, label):
    """rows: list of (ts, row(67), atr). Print mean bps per offset bucket & yearly sum."""
    M = np.vstack([r[1] for r in rows])
    yrs = np.array([utc_date(int(r[0])).year for r in rows])
    lines = [f"== {label}: n_days={len(rows)}"]
    # print cumulative at selected offsets
    offs = [-12, -6, 0, 6, 12, 18, 24, 30, 36, 42, 48, 54]
    s = []
    for k in offs:
        col = M[:, 13 + k]
        s.append(f"{k*5:+d}m:{np.nanmean(col)*100:+.3f}%")
    lines.append("  mean ret vs open: " + " ".join(s))
    # step mean return (5-min bar return) by offset and by year
    step = np.diff(M, axis=1)  # len 66, index i => from offset -13+i to -12+i
    for blk, (ka, kb) in {"pre(-60..0)": (-12, 0), "ib(0..60)": (0, 12), "mid(60..120)": (12, 24),
                          "late(120..210)": (24, 42), "close(210..265)": (42, 53)}.items():
        ia = ka + 13; ib = kb + 13
        tot = np.nansum(step[:, ia:ib], axis=1)
        yr_s = " ".join(f"{y}:{tot[yrs == y].mean()*100:+.3f}%" for y in range(2021, 2027) if (yrs == y).sum() > 0)
        lines.append(f"  {blk:16s} mean={np.nanmean(tot)*100:+.3f}% hit_up={np.mean(tot > 0)*100:.1f}% | {yr_s}")
    return lines


def ib_summary(rows, label):
    if not rows:
        return [f"== {label}: no rows"]
    ib_atr = np.array([r["ib_atr"] for r in rows]); ok = np.isfinite(ib_atr)
    ext_up = np.array([r["ext_up"] for r in rows]); ext_dn = np.array([r["ext_dn"] for r in rows])
    sb = np.array([r["side_b"] for r in rows]); cp = np.array([r["close_pos"] for r in rows])
    lines = [f"== {label} IB (09:30-10:30 NY) n_days={len(rows)}"]
    lines.append(f"  IB_range/ATR_D14 median={np.nanmedian(ib_atr[ok]):.3f} p25={np.nanpercentile(ib_atr[ok],25):.3f} p75={np.nanpercentile(ib_atr[ok],75):.3f}")
    lines.append(f"  break up={np.mean((ext_up>0))*100:.1f}% down={np.mean((ext_dn>0))*100:.1f}% | first break side up={np.mean(sb==1)*100:.1f}% dn={np.mean(sb==-1)*100:.1f}% none={np.mean(sb==0)*100:.1f}%")
    # continuation: given first break side, extension in that direction >= 1 IB range within rest of day?
    for sgn, nm in ((1, "up-first"), (-1, "dn-first")):
        mk = sb == sgn
        if mk.sum() == 0: continue
        ext = np.where(sgn > 0, ext_up, ext_dn)[mk]
        opp = np.where(sgn > 0, ext_dn, ext_up)[mk]
        lines.append(f"  {nm}: n={mk.sum()} ext_same>=1xIB {np.mean(ext>=1)*100:.1f}% >=0.5x {np.mean(ext>=0.5)*100:.1f}% median={np.nanmedian(ext):.2f}IB | opp>=1xIB {np.mean(opp>=1)*100:.1f}% | close_on_side {np.mean((cp[mk]>0.5) if sgn>0 else (cp[mk]<0.5))*100:.1f}%")
    # by year
    for y in range(2021, 2027):
        mk = np.array([r["year"] == y for r in rows])
        if mk.sum() == 0: continue
        m1 = mk & (sb == 1)
        lines.append(f"  {y}: days={mk.sum()} upfirst={np.mean(sb[mk]==1)*100:.0f}% cont_up>=1IB={np.mean(ext_up[m1]>=1)*100 if m1.sum() else float('nan'):.0f}% med_close_pos={np.nanmedian(cp[mk]):.2f}")
    return lines


def main():
    out = []
    for sym in SYMS:
        if not has_data(sym):
            continue
        for anchor in ("ny_open", "comex", "overlap"):
            prof, drows = session_profile(sym, anchor)
            if not prof.get(0):
                continue
            rows = prof[0]
            out += agg_profile(rows, f"{sym} {anchor}")
            if anchor == "ny_open":
                out += ib_summary(drows, sym)
    txt = "\n".join(out)
    print(txt)
    os.makedirs(RES, exist_ok=True)
    open(os.path.join(RES, "session_ny.txt"), "w", encoding="utf-8").write(txt + "\n")


if __name__ == "__main__":
    main()
