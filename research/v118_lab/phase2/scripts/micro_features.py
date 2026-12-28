"""Hướng 1: trích xuất đặc trưng vi cấu trúc real-tick theo từng nến M5 (XAUUSD).
Đọc data/ticks/XAUUSD/YYYY-MM.parquet (ts int64 ms, bid/ask int32 ×1e-3) → data/phase2/micro_XAUUSD_M5.parquet.
Mỗi dòng = 1 M5 bar (ts = mở nến UTC), 34 cột đặc trưng từ chuỗi tick bên trong nến."""
import os, sys, glob, time
import numpy as np
import pyarrow as pa, pyarrow.parquet as pq
from numba import njit

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TICKDIR = os.path.join(ROOT, "data", "ticks", "XAUUSD")
OUT = os.path.join(ROOT, "data", "phase2")
os.makedirs(OUT, exist_ok=True)
M5 = 300000

NAMES = ["n", "up", "dn", "tie", "up_frac", "tick_imb", "w_imb", "net_mid", "path", "eff_ratio",
         "ofi", "spread_mean", "spread_max", "spread_min", "rv", "skew", "kurt", "max_up_run",
         "max_dn_run", "ticks_h1", "ticks_h2", "disp_h1", "disp_h2", "burst_max1s", "high_mid",
         "low_mid", "open_mid", "close_mid", "quote_imb", "t_high_frac", "t_low_frac",
         "max_gap_ms", "first_off_ms", "last_off_ms"]


@njit(cache=True)
def micro_scan(ts, bid, ask, inv, nb):
    K = 34
    out = np.zeros((nb, K), dtype=np.float64)
    f = np.zeros(K, dtype=np.float64)
    sum_mid2 = 0.0; sum_mid3 = 0.0; sum_mid4 = 0.0; sum_abs = 0.0; sum_w = 0.0
    cur = -1
    prev_mid = 0.0; prev_bid = 0.0; prev_ask = 0.0; has_prev = False
    up_run = 0; dn_run = 0; up_run_max = 0; dn_run_max = 0
    first_ts = 0; bucket_start = 0
    sec_count = 0; sec_idx = -1; sec_max = 0
    for i in range(len(ts)):
        b = inv[i]
        if b != cur:
            if cur >= 0:
                # finalize
                n = f[0]
                if n > 0:
                    # features
                    f[4] = (f[1]) / n
                    f[5] = (f[1] - f[2]) / n
                    f[6] = sum_w / sum_abs if sum_abs > 0 else 0.0
                    f[9] = abs(f[7]) / f[8] if f[8] > 0 else 0.0
                    mean_r = f[7] / n
                    f[11] = f[11] / n
                    var = max(sum_mid2 / n - mean_r * mean_r, 0.0)
                    f[14] = np.sqrt(sum_mid2)
                    if var > 1e-18:
                        m3 = sum_mid3 / n - 3 * mean_r * sum_mid2 / n + 2 * mean_r ** 3
                        m4 = sum_mid4 / n - 4 * mean_r * sum_mid3 / n + 6 * mean_r * mean_r * sum_mid2 / n - 3 * mean_r ** 4
                        f[15] = m3 / (var ** 1.5)
                        f[16] = m4 / (var * var) - 3.0
                    f[17] = up_run_max
                    f[18] = dn_run_max
                    f[24] = f[24]  # high
                    f[29] = (f[29] - bucket_start) / 300000.0
                    f[30] = (f[30] - bucket_start) / 300000.0
                    f[23] = sec_max
                    f[19] = f[19]  # ticks_h1
                    f[20] = n - f[19]
                for k in range(K):
                    out[cur, k] = f[k]
            # reset
            cur = b
            for k in range(K):
                f[k] = 0.0
            sum_mid2 = 0.0; sum_mid3 = 0.0; sum_mid4 = 0.0; sum_abs = 0.0; sum_w = 0.0
            up_run = 0; dn_run = 0; up_run_max = 0; dn_run_max = 0
            sec_count = 0; sec_idx = -1; sec_max = 0
            first_ts = ts[i]
            bucket_start = (ts[i] // M5) * M5
            f[25] = 1e18
            f[26] = (bid[i] + ask[i]) * 0.5
            f[27] = f[26]
            f[24] = f[26]
            f[25] = f[26]
            f[32] = ts[i] - bucket_start
            if not has_prev:
                prev_mid = f[26]; prev_bid = bid[i]; prev_ask = ask[i]; has_prev = True
        n = f[0]
        mid = (bid[i] + ask[i]) * 0.5
        d = mid - prev_mid
        ad = abs(d)
        f[0] = n + 1
        f[11] += (ask[i] - bid[i])
        f[12] = max(f[12], ask[i] - bid[i])
        if n == 0:
            f[13] = ask[i] - bid[i]
        else:
            f[13] = min(f[13], ask[i] - bid[i]) if f[13] > 0 else ask[i] - bid[i]
        f[8] += ad
        f[7] += d
        sum_mid2 += d * d; sum_mid3 += d * d * d; sum_mid4 += d * d * d * d
        if d > 0:
            f[1] += 1; sum_w += ad; sum_abs += ad
            up_run += 1; dn_run = 0
            if up_run > up_run_max: up_run_max = up_run
        elif d < 0:
            f[2] += 1; sum_w -= ad; sum_abs += ad
            dn_run += 1; up_run = 0
            if dn_run > dn_run_max: dn_run_max = dn_run
        else:
            f[3] += 1
        dbid = bid[i] - prev_bid; dask = ask[i] - prev_ask
        f[10] += dbid - dask
        f[28] += dask
        # MID extremes & time
        if mid > f[24]:
            f[24] = mid; f[29] = ts[i]
        if mid < f[25]:
            f[25] = mid; f[30] = ts[i]
        f[27] = mid
        # halves
        off = ts[i] - bucket_start
        if off < 150000:
            f[19] += 1
            f[21] += d
        else:
            f[22] += d
        # 1s burst
        sidx = int(off // 1000)
        if sidx != sec_idx:
            if sec_count > sec_max: sec_max = sec_count
            sec_count = 1; sec_idx = sidx
        else:
            sec_count += 1
        if i > 0:
            gap = ts[i] - ts[i - 1]
            if gap > f[31]: f[31] = gap
        prev_mid = mid; prev_bid = bid[i]; prev_ask = ask[i]
        f[33] = off
    # finalize last bucket
    if cur >= 0:
        n = f[0]
        if n > 0:
            f[4] = f[1] / n
            f[5] = (f[1] - f[2]) / n
            f[6] = sum_w / sum_abs if sum_abs > 0 else 0.0
            f[9] = abs(f[7]) / f[8] if f[8] > 0 else 0.0
            mean_r = f[7] / n
            f[11] = f[11] / n
            var = max(sum_mid2 / n - mean_r * mean_r, 0.0)
            f[14] = np.sqrt(sum_mid2)
            if var > 1e-18:
                m3 = sum_mid3 / n - 3 * mean_r * sum_mid2 / n + 2 * mean_r ** 3
                m4 = sum_mid4 / n - 4 * mean_r * sum_mid3 / n + 6 * mean_r * mean_r * sum_mid2 / n - 3 * mean_r ** 4
                f[15] = m3 / (var ** 1.5)
                f[16] = m4 / (var * var) - 3.0
            f[17] = up_run_max; f[18] = dn_run_max
            f[29] = (f[29] - bucket_start) / 300000.0
            f[30] = (f[30] - bucket_start) / 300000.0
            f[23] = sec_max
            f[20] = n - f[19]
        for k in range(K):
            out[cur, k] = f[k]
    return out


def main():
    files = sorted(glob.glob(os.path.join(TICKDIR, "*.parquet")))
    ts_all, rows_all = [], []
    t0 = time.time()
    for fn in files:
        t = pq.read_table(fn, columns=["ts", "bid", "ask"])
        ts = t["ts"].to_numpy().astype(np.int64)
        bid = t["bid"].to_numpy().astype(np.float32) * np.float32(0.001)
        ask = t["ask"].to_numpy().astype(np.float32) * np.float32(0.001)
        b = (ts // M5) * M5
        uniq, inv = np.unique(b, return_inverse=True)
        mat = micro_scan(ts, bid.astype(np.float64), ask.astype(np.float64), inv.astype(np.int64), len(uniq))
        ts_all.append(uniq.astype(np.int64))
        rows_all.append(mat)
        print(f"[micro] {os.path.basename(fn)} bars={len(uniq)} ticks={len(ts):,} {time.time()-t0:.0f}s", flush=True)
    ts = np.concatenate(ts_all); mat = np.vstack(rows_all)
    order = np.argsort(ts, kind="stable"); ts = ts[order]; mat = mat[order]
    keep = np.ones(len(ts), dtype=bool); keep[1:] = ts[1:] != ts[:-1]
    ts = ts[keep]; mat = mat[keep]
    cols = {"ts": pa.array(ts, type=pa.int64())}
    for k, nm in enumerate(NAMES):
        cols[nm] = pa.array(mat[:, k].astype(np.float32), type=pa.float32())
    pq.write_table(pa.table(cols), os.path.join(OUT, "micro_XAUUSD_M5.parquet"), compression="zstd")
    np.save(os.path.join(OUT, "micro_names.npy"), np.array(NAMES))
    print(f"[micro] saved {len(ts)} bars -> {OUT}")


if __name__ == "__main__":
    main()
