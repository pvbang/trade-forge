"""Phase 3: build yearly memory-mapped tick arrays with 7-day next-year overlap (for multi-day holds).
Output data/ticks_npy_ext/<SYM>_<year>_{ts,bid,ask}.npy (ts int64 ms, bid/ask price float32; BTC float64)."""
import argparse, glob, os, sys
import numpy as np
import pyarrow.parquet as pq

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DATA = os.path.join(ROOT, "data")
OUT = os.path.join(DATA, "ticks_npy_ext")
F64 = {"BTCUSD"}


def read_month(f, is_ext):
    t = pq.read_table(f, columns=["ts", "bid", "ask"])
    ts = t["ts"].to_numpy().astype(np.int64)
    if is_ext:
        bid = t["bid"].to_numpy().astype(np.float64).astype(np.float32 if True else np.float64)
        ask = t["ask"].to_numpy().astype(np.float64).astype(np.float32 if True else np.float64)
    else:
        bid = (t["bid"].to_numpy().astype(np.float32) * np.float32(0.001))
        ask = (t["ask"].to_numpy().astype(np.float32) * np.float32(0.001))
    return ts, bid, ask


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbols", nargs="+", default=["XAUUSD"])
    a = ap.parse_args()
    os.makedirs(OUT, exist_ok=True)
    for sym in a.symbols:
        src = os.path.join(DATA, "ticks", sym)
        is_ext = False
        if not os.path.isdir(src):
            src = os.path.join(DATA, "ticks_ext", sym)
            is_ext = True
        files = sorted(glob.glob(os.path.join(src, "*.parquet")))
        if not files:
            print("missing ticks", sym); continue
        years = sorted({os.path.basename(f)[:4] for f in files})
        for y in years:
            outs = [os.path.join(OUT, f"{sym}_{y}_{k}.npy") for k in ("ts", "bid", "ask")]
            yf = [f for f in files if os.path.basename(f).startswith(y)]
            need = False
            if os.path.exists(outs[0]):
                mt = os.path.getmtime(outs[0])
                need = any(os.path.getmtime(f) > mt for f in yf)
            else:
                need = True
            if not need:
                print(f"[npy3] {sym} {y} cached", flush=True); continue
            ts_l, b_l, a_l = [], [], []
            for f in yf:
                ts, b, aa = read_month(f, is_ext)
                ts_l.append(ts); b_l.append(b); a_l.append(aa)
            # 7-day overlap into next calendar year
            ny = str(int(y) + 1)
            nf = [f for f in files if os.path.basename(f).startswith(ny)]
            if nf:
                t, b, aa = read_month(nf[0], is_ext)
                cut = int((np.datetime64(f"{ny}-01-08T00:00:00") - np.datetime64("1970-01-01T00:00:00")) / np.timedelta64(1, "ms"))
                k = t < cut
                ts_l.append(t[k]); b_l.append(b[k]); a_l.append(aa[k])
            ts = np.concatenate(ts_l)
            dt = np.float64 if sym in F64 else np.float32
            bid = np.concatenate(b_l).astype(dt); ask = np.concatenate(a_l).astype(dt)
            o = np.argsort(ts, kind="stable")
            ts, bid, ask = ts[o], bid[o], ask[o]
            keep = np.ones(len(ts), dtype=bool); keep[1:] = ts[1:] != ts[:-1]
            ts, bid, ask = ts[keep], bid[keep], ask[keep]
            for arr, p in zip((ts, bid, ask), outs):
                mm = np.lib.format.open_memmap(p, mode="w+", dtype=arr.dtype, shape=arr.shape)
                mm[:] = arr; mm.flush(); del mm
            print(f"[npy3] {sym} {y} rows={len(ts):,} -> {outs[0]}", flush=True)


if __name__ == "__main__":
    main()
