"""Compute Phase 2 micro_scan features for selected UTC 5-min bars across all symbols (from real ticks)."""
import os, sys, glob, time, argparse
import numpy as np
import pyarrow as pa, pyarrow.parquet as pq
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "phase2", "scripts"))
from micro_features import micro_scan, NAMES

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DATA = os.path.join(ROOT, "data")
OUT = os.path.join(DATA, "phase3")
os.makedirs(OUT, exist_ok=True)
M5 = 300000
DAY = 86400000
HOURS = [0, 4, 7, 13, 16, 20]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbols", nargs="+", default=["XAUUSD", "XAGUSD", "EURUSD", "USDJPY", "GBPUSD", "BTCUSD", "US500"])
    ap.add_argument("--hours", nargs="+", type=int, default=HOURS)
    a = ap.parse_args()
    hours = set(a.hours)
    for sym in a.symbols:
        out = os.path.join(OUT, f"micro_hours_{sym}.parquet")
        if os.path.exists(out):
            print("cached", sym, flush=True); continue
        src = os.path.join(DATA, "ticks", sym)
        is_ext = False
        if not os.path.isdir(src):
            src = os.path.join(DATA, "ticks_ext", sym); is_ext = True
        files = sorted(glob.glob(os.path.join(src, "*.parquet")))
        ts_all, mats = [], []
        t0 = time.time()
        for f in files:
            t = pq.read_table(f, columns=["ts", "bid", "ask"])
            ts = t["ts"].to_numpy().astype(np.int64)
            off = ts % DAY
            minut = off % 3600000
            hh = (off // 3600000).astype(np.int32)
            hset = np.array(sorted(hours))
            in_t = np.isin(hh, hset) & (minut < M5)
            # include the immediately preceding 5-min bucket so the first tick of each target bar sees the true prior tick
            hprev = ((hh - 1) % 24).astype(np.int32)
            hnext = ((hh + 1) % 24).astype(np.int32)
            in_prev = np.isin(hnext, hset) & (minut >= 3600000 - M5)
            keep = in_t | in_prev
            if keep.sum() == 0: continue
            ts = ts[keep]
            if is_ext:
                bid = t["bid"].to_numpy()[keep].astype(np.float64)
                ask = t["ask"].to_numpy()[keep].astype(np.float64)
            else:
                bid = t["bid"].to_numpy()[keep].astype(np.float64) * 0.001
                ask = t["ask"].to_numpy()[keep].astype(np.float64) * 0.001
            b = (ts // M5) * M5
            uniq, inv = np.unique(b, return_inverse=True)
            mat = micro_scan(ts, bid, ask, inv.astype(np.int64), len(uniq))
            offu = uniq % DAY
            target = np.isin((offu // 3600000).astype(np.int32), hset) & ((offu % 3600000) < M5)
            ts_all.append(uniq[target].astype(np.int64)); mats.append(mat[target])
        ts = np.concatenate(ts_all); mat = np.vstack(mats)
        o = np.argsort(ts, kind="stable"); ts = ts[o]; mat = mat[o]
        keep = np.ones(len(ts), bool); keep[1:] = ts[1:] != ts[:-1]
        ts = ts[keep]; mat = mat[keep]
        cols = {"ts": pa.array(ts, type=pa.int64())}
        for k, nm in enumerate(NAMES):
            cols[nm] = pa.array(mat[:, k].astype(np.float32), type=pa.float32())
        pq.write_table(pa.table(cols), out, compression="zstd")
        print(f"[micro3] {sym} bars={len(ts)} {time.time()-t0:.0f}s -> {out}", flush=True)


if __name__ == "__main__":
    main()
