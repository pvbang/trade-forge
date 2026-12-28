"""Aggregate monthly tick parquet into bid OHLC bars M1/M5/M15/M30/H1/H4/D1 in UTC.

Prices are stored in USD (points/1000). Spreads are in USD (ask-bid).
Output: data/bars/<symbol>/<tf>.parquet with columns
  ts int64 (bar open, epoch ms UTC), o,h,l,c float32, avg_spread float32, max_spread float32, ticks int32
Usage: python build_bars.py --symbol XAUUSD
"""
import argparse
import glob
import os
import numpy as np
import pyarrow as pa
import pyarrow.parquet as pq

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TFS = {"M1": 60_000, "M5": 300_000, "M15": 900_000, "M30": 1_800_000,
       "H1": 3_600_000, "H4": 14_400_000, "D1": 86_400_000}


def agg(ts, bid, ask, tf_ms):
    bucket = (ts // tf_ms) * tf_ms
    # boundaries
    idx = np.flatnonzero(np.diff(bucket)) + 1
    starts = np.concatenate(([0], idx))
    ends = np.concatenate((idx, [len(ts)]))
    b = bucket[starts]
    o = bid[starts]
    h = np.maximum.reduceat(bid, starts)
    l = np.minimum.reduceat(bid, starts)
    c = bid[ends - 1]
    spread = ask - bid
    ssum = np.add.reduceat(spread, starts)
    cnt = (ends - starts).astype(np.int64)
    avg_sp = (ssum / cnt).astype(np.float32)
    max_sp = np.maximum.reduceat(spread, starts).astype(np.float32)
    return b, o, h, l, c, avg_sp, max_sp, cnt.astype(np.int32)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbol", default="XAUUSD")
    a = ap.parse_args()
    sym = a.symbol
    files = sorted(glob.glob(os.path.join(ROOT, "data", "ticks", sym, "*.parquet")))
    if not files:
        print("no tick parquet yet")
        return
    out_dir = os.path.join(ROOT, "data", "bars", sym)
    os.makedirs(out_dir, exist_ok=True)
    ts_all = []
    for f in files:
        t = pq.read_table(f, columns=["ts", "bid", "ask"])
        ts_all.append((os.path.basename(f), t["ts"].to_numpy(), t["bid"].to_numpy(), t["ask"].to_numpy()))
        print(f"[bars] loaded {os.path.basename(f)} ticks={t.num_rows:,}", flush=True)
    for name, tf_ms in TFS.items():
        parts = {k: [] for k in ("ts", "o", "h", "l", "c", "avg_spread", "max_spread", "ticks")}
        for fn, ts, bid, ask in ts_all:
            ts = ts.astype(np.int64)
            bid = bid.astype(np.float64) * 0.001
            ask = ask.astype(np.float64) * 0.001
            # guard against out-of-order across month boundary
            o_order = np.argsort(ts, kind="stable")
            ts, bid, ask = ts[o_order], bid[o_order], ask[o_order]
            b, o, h, l, c, avg_sp, max_sp, cnt = agg(ts, bid, ask, tf_ms)
            for k, v in zip(("ts", "o", "h", "l", "c", "avg_spread", "max_spread", "ticks"),
                            (b, o, h, l, c, avg_sp, max_sp, cnt)):
                parts[k].append(v)
        ts = np.concatenate(parts["ts"])
        # merge duplicate boundary buckets (month join): keep simple, drop duplicates by ts keeping last
        order = np.argsort(ts, kind="stable")
        keep = np.ones(len(ts), dtype=bool)
        ts_s = ts[order]
        keep[:-1] = ts_s[:-1] != ts_s[1:]
        sel = order[keep]
        table = pa.table({
            "ts": pa.array(ts[sel].astype(np.int64), type=pa.int64()),
            "o": pa.array(np.concatenate(parts["o"])[sel].astype(np.float32), type=pa.float32()),
            "h": pa.array(np.concatenate(parts["h"])[sel].astype(np.float32), type=pa.float32()),
            "l": pa.array(np.concatenate(parts["l"])[sel].astype(np.float32), type=pa.float32()),
            "c": pa.array(np.concatenate(parts["c"])[sel].astype(np.float32), type=pa.float32()),
            "avg_spread": pa.array(np.concatenate(parts["avg_spread"])[sel].astype(np.float32), type=pa.float32()),
            "max_spread": pa.array(np.concatenate(parts["max_spread"])[sel].astype(np.float32), type=pa.float32()),
            "ticks": pa.array(np.concatenate(parts["ticks"])[sel].astype(np.int32), type=pa.int32()),
        })
        out = os.path.join(out_dir, name + ".parquet")
        pq.write_table(table, out, compression="zstd")
        print(f"[bars] {name}: {len(sel):,} bars -> {out}", flush=True)


if __name__ == "__main__":
    main()
