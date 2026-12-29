"""Hướng 2: Information-driven bars (tick bars, tick-imbalance bars, range bars, path/dollar bars)
so với time bars (M5) trên XAUUSD 2021-2026. So sánh phân phối lợi suất, autocorrelation,
variance ratio và edge momentum/reversion sau cost."""
import os, glob, time
import numpy as np
import pyarrow.parquet as pq
from numba import njit

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TICKDIR = os.path.join(ROOT, "data", "ticks", "XAUUSD")
OUT = os.path.join(ROOT, "data", "phase2")


@njit(cache=True)
def build_tick_bars(ts, mid, N):
    nb = len(ts) // N
    rets = np.zeros(nb); durs = np.zeros(nb)
    prev_close = mid[0]
    for k in range(nb):
        s = k * N; e = s + N - 1
        rets[k] = mid[e] - prev_close
        durs[k] = (ts[e] - ts[s])
        prev_close = mid[e]
    return rets, durs


@njit(cache=True)
def build_tib(ts, mid, thr, cap):
    buf_r = np.zeros(200000); buf_d = np.zeros(200000)
    nb = 0
    imb = 0.0; cnt = 0; start_ts = ts[0]; start_px = mid[0]; prev = mid[0]
    for i in range(1, len(ts)):
        d = mid[i] - prev
        if d > 0: imb += 1
        elif d < 0: imb -= 1
        cnt += 1
        prev = mid[i]
        if abs(imb) >= thr or cnt >= cap:
            if nb < len(buf_r):
                buf_r[nb] = mid[i] - start_px
                buf_d[nb] = ts[i] - start_ts
                nb += 1
            imb = 0.0; cnt = 0; start_ts = ts[i]; start_px = mid[i]
    return buf_r[:nb], buf_d[:nb]


@njit(cache=True)
def build_range_bars(ts, mid, thr_arr):
    buf_r = np.zeros(400000); buf_d = np.zeros(400000)
    nb = 0
    start_px = mid[0]; start_ts = ts[0]; hi = mid[0]; lo = mid[0]
    for i in range(1, len(ts)):
        p = mid[i]
        if p > hi: hi = p
        if p < lo: lo = p
        thr = thr_arr[i]
        if hi - lo >= thr:
            if nb < len(buf_r):
                buf_r[nb] = p - start_px
                buf_d[nb] = ts[i] - start_ts
                nb += 1
            start_px = p; start_ts = ts[i]; hi = p; lo = p
    return buf_r[:nb], buf_d[:nb]


def stats(name, R, D, spread_usd=0.14, slip=0.05, comm=0.07):
    R = np.asarray(R, dtype=np.float64)
    if len(R) < 50:
        return None
    m, s = R.mean(), R.std()
    z = (R - m) / (s + 1e-12)
    kurt = float(np.mean(z ** 4) - 3.0)
    skew = float(np.mean(z ** 3))
    ac1 = float(np.corrcoef(R[:-1], R[1:])[0, 1])
    ac2 = float(np.corrcoef(R[:-2], R[2:])[0, 1])
    # sign autocorr (momentum/reversion)
    sg = np.sign(R)
    sac1 = float(np.mean(sg[:-1] * sg[1:]))
    # variance ratio at 2 and 5 bars
    vr2 = float((R[:-1] + R[1:]).var() / (2 * R.var() + 1e-18))
    vr5 = float(np.convolve(R, np.ones(5), mode="valid").var() / (5 * R.var() + 1e-18))
    # simple momentum edge: sign(prev) * R ; per-bar USD gross, and net after round-trip cost
    sig = sg[:-1] * R[1:]
    hit = float(np.mean(sig > 0))
    rev = -sig
    cost = spread_usd + 2 * slip + comm
    by = np.array([int(t) // 86400000 for t in range(0)]) if False else None
    return dict(name=name, n=len(R), mean=float(m), std=float(s), kurt=kurt, skew=skew, ac1=ac1, ac2=ac2,
                sign_ac1=sac1, vr2=vr2, vr5=vr5, mo_mean=float(sig.mean()), mo_hit=hit,
                mo_net_cost=float(sig.mean() - cost), rev_net_cost=float(rev.mean() - cost),
                med_dur_s=float(np.median(D)) / 1000.0)


def main():
    import sys
    sys.path.insert(0, os.path.join(ROOT, "scripts"))
    from simlib import load_bars
    d1 = load_bars("XAUUSD", "D1")
    d_rng = (d1["h"] - d1["l"]).astype(np.float64)
    atr14 = np.convolve(d_rng, np.ones(14) / 14, mode="full")[:len(d_rng)]
    atr14 = np.concatenate(([atr14[0]] * 13, np.convolve(d_rng, np.ones(14) / 14, mode="valid")))
    atr_map = dict(zip((d1["ts"].astype(np.int64) // 86400000), atr14))
    rows = []
    t0 = time.time()
    series = {"tick500": ([], []), "tick2000": ([], []), "tib60": ([], []), "tib200": ([], []),
              "range0.3": ([], []), "range0.6": ([], [])}
    files = sorted(glob.glob(os.path.join(TICKDIR, "*.parquet")))
    for fn in files:
        t = pq.read_table(fn, columns=["ts", "bid", "ask"])
        ts = t["ts"].to_numpy().astype(np.int64)
        mid = (t["bid"].to_numpy().astype(np.float64) + t["ask"].to_numpy().astype(np.float64)) * 0.0005
        days = ts // 86400000
        day_atr = np.array([atr_map.get(int(d), np.nan) for d in days])
        # fallback nan -> previous valid
        last = np.nan
        for i in range(len(day_atr)):
            if np.isnan(day_atr[i]): day_atr[i] = last
            else: last = day_atr[i]
        day_atr = np.nan_to_num(day_atr, nan=20.0)
        r, dd = build_tick_bars(ts, mid, 500); series["tick500"][0].append(r); series["tick500"][1].append(dd)
        r, dd = build_tick_bars(ts, mid, 2000); series["tick2000"][0].append(r); series["tick2000"][1].append(dd)
        r, dd = build_tib(ts, mid, 60.0, 2000); series["tib60"][0].append(r); series["tib60"][1].append(dd)
        r, dd = build_tib(ts, mid, 200.0, 5000); series["tib200"][0].append(r); series["tib200"][1].append(dd)
        for nm, frac in (("range0.3", 0.3), ("range0.6", 0.6)):
            r, dd = build_range_bars(ts, mid, day_atr * frac)
            series[nm][0].append(r); series[nm][1].append(dd)
        print(f"[info] {os.path.basename(fn)} {time.time()-t0:.0f}s", flush=True)
    for nm, (rl, dl) in series.items():
        R = np.concatenate(rl); D = np.concatenate(dl)
        st = stats(nm, R, D)
        if st: rows.append(st); print(st)
    # time bar baseline M5
    m5 = load_bars("XAUUSD", "M5")
    R5 = np.diff(m5["c"].astype(np.float64))
    # approximate duration 300s
    st = stats("time_M5", R5, np.full(len(R5), 300000.0))
    print("BASELINE:", st)
    with open(os.path.join(OUT, "info_bars.txt"), "w", encoding="utf-8") as f:
        for r in rows: f.write(str(r) + "\n")
        f.write("BASELINE: " + str(st) + "\n")


if __name__ == "__main__":
    main()
