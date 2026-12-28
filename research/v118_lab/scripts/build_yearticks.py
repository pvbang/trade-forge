"""Convert monthly tick parquet to yearly memory-mapped .npy arrays for fast repeated tick backtests.
Output: data/ticks_npy/<symbol>_<year>_{ts,bid,ask}.npy (ts int64 ms UTC, bid/ask float32 USD)."""
import argparse, glob, os
import numpy as np
import pyarrow.parquet as pq
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbol", default="XAUUSD")
    a = ap.parse_args()
    out_dir = os.path.join(ROOT, "data", "ticks_npy")
    os.makedirs(out_dir, exist_ok=True)
    files = sorted(glob.glob(os.path.join(ROOT, "data", "ticks", a.symbol, "*.parquet")))
    years = sorted({os.path.basename(f)[:4] for f in files})
    for y in years:
        out = [os.path.join(out_dir, f"{a.symbol}_{y}_{k}.npy") for k in ("ts", "bid", "ask")]
        yf = [f for f in files if os.path.basename(f).startswith(y)]
        newest = max(os.path.getmtime(f) for f in yf)
        if all(os.path.exists(o) and os.path.getmtime(o) >= newest for o in out):
            print(f"[npy] {y} cached")
            continue
        ts_l, bid_l, ask_l = [], [], []
        for f in yf:
            t = pq.read_table(f, columns=["ts", "bid", "ask"])
            ts_l.append(t["ts"].to_numpy().astype(np.int64))
            bid_l.append((t["bid"].to_numpy().astype(np.float32) * np.float32(0.001)).astype(np.float32))
            ask_l.append((t["ask"].to_numpy().astype(np.float32) * np.float32(0.001)).astype(np.float32))
        ts = np.concatenate(ts_l); bid = np.concatenate(bid_l); ask = np.concatenate(ask_l)
        o = np.argsort(ts, kind="stable")
        ts, bid, ask = ts[o], bid[o], ask[o]
        keep = np.ones(len(ts), dtype=bool); keep[1:] = ts[1:] != ts[:-1]
        ts, bid, ask = ts[keep], bid[keep], ask[keep]
        for arr, p in zip((ts, bid, ask), out):
            mm = np.lib.format.open_memmap(p, mode="w+", dtype=arr.dtype, shape=arr.shape)
            mm[:] = arr; mm.flush(); del mm
        print(f"[npy] {y} ticks={len(ts):,} -> {out[0]}", flush=True)

if __name__ == "__main__":
    main()
