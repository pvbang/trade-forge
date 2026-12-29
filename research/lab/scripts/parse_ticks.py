"""Decode Dukascopy .bi5 hourly tick files into monthly Parquet (UTC timestamps).

bi5 layout (big-endian), 20 bytes per tick:
  uint32 time_ms_offset_from_hour_start, uint32 ask, uint32 bid, float32 ask_vol, float32 bid_vol
XAUUSD prices are scaled by 1e-3 (3 digits).

Output: data/ticks/<symbol>/<YYYY-MM>.parquet with columns
  ts int64 (epoch ms UTC), bid int32 (points, 1e-3), ask int32, bid_vol float32, ask_vol float32
Also appends an integrity report to data/integrity_<symbol>.json.
Usage: python parse_ticks.py --symbol XAUUSD [--rebuild]
"""
import argparse
import datetime as dt
import glob
import json
import lzma
import os
import struct
import sys
import numpy as np
import pyarrow as pa
import pyarrow.parquet as pq

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TICK_STRUCT = struct.Struct(">IIIff")
EPOCH = dt.datetime(1970, 1, 1, tzinfo=dt.timezone.utc)


def hour_to_ms(d, h):
    return int((dt.datetime(d.year, d.month, d.day, h, tzinfo=dt.timezone.utc) - EPOCH).total_seconds() * 1000)


def parse_hour(path, hour_ms):
    try:
        raw = open(path, "rb").read()
        if not raw:
            return None
        dec = lzma.decompress(raw)
    except Exception:
        return "corrupt"
    n = len(dec) // 20
    if n == 0:
        return None
    arr = np.frombuffer(dec[: n * 20], dtype=np.dtype([("t", ">u4"), ("ask", ">u4"), ("bid", ">u4"), ("av", ">f4"), ("bv", ">f4")]))
    return arr


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbol", default="XAUUSD")
    ap.add_argument("--rebuild", action="store_true")
    a = ap.parse_args()
    sym = a.symbol
    raw_root = os.path.join(ROOT, "data", "raw_bi5", sym)
    out_dir = os.path.join(ROOT, "data", "ticks", sym)
    os.makedirs(out_dir, exist_ok=True)
    months = sorted({
        os.path.basename(os.path.dirname(os.path.dirname(p))) + "-" + os.path.basename(os.path.dirname(p))[:2]
        for p in glob.glob(os.path.join(raw_root, "*", "??-??", "??.bi5"))
    })
    report = {"symbol": sym, "months": {}, "corrupt_files": [], "bad_ticks": 0, "total_ticks": 0}
    for ym in months:
        out = os.path.join(out_dir, ym + ".parquet")
        if os.path.exists(out) and not a.rebuild:
            t = pq.read_table(out)
            report["total_ticks"] += t.num_rows
            report["months"][ym] = {"ticks": t.num_rows, "cached": True}
            continue
        y, m = int(ym[:4]), int(ym[5:7])
        ts_l, bid_l, ask_l, bv_l, av_l = [], [], [], [], []
        hours_found = 0
        year_dir = os.path.join(raw_root, "%04d" % y)
        day_names = sorted(os.listdir(year_dir)) if os.path.isdir(year_dir) else []
        for d in day_names:
            if not d.startswith("%02d-" % m):
                continue
            mm, dd = d.split("-")
            day_dir = os.path.join(year_dir, d)
            for hh in range(24):
                p = os.path.join(day_dir, "%02d.bi5" % hh)
                if not os.path.exists(p):
                    continue
                hms = hour_to_ms(dt.date(y, int(mm), int(dd)), hh)
                arr = parse_hour(p, hms)
                if isinstance(arr, str):
                    report["corrupt_files"].append(p)
                    continue
                if arr is None or len(arr) == 0:
                    continue
                hours_found += 1
                ts_l.append(hms + arr["t"].astype(np.int64))
                ask_l.append(arr["ask"].astype(np.int64))
                bid_l.append(arr["bid"].astype(np.int64))
                av_l.append(arr["av"].astype(np.float32))
                bv_l.append(arr["bv"].astype(np.float32))
        if not ts_l:
            continue
        ts = np.concatenate(ts_l)
        bid = np.concatenate(bid_l)
        ask = np.concatenate(ask_l)
        bv = np.concatenate(bv_l)
        av = np.concatenate(av_l)
        # validity filter: positive, ask >= bid, spread < 10% of price, scale check (XAUUSD stored x1000)
        ok = (bid > 0) & (ask > 0) & (ask >= bid) & ((ask - bid) < 0.1 * bid) & (bid < 100_000_000)
        bad = int((~ok).sum())
        report["bad_ticks"] += bad
        ts, bid, ask, bv, av = ts[ok], bid[ok], ask[ok], bv[ok], av[ok]
        order = np.argsort(ts, kind="stable")
        ts, bid, ask, bv, av = ts[order], bid[order], ask[order], bv[order], av[order]
        # drop exact duplicate timestamps keeping last
        keep = np.ones(len(ts), dtype=bool)
        keep[:-1] = ts[:-1] != ts[1:]
        ts, bid, ask, bv, av = ts[keep], bid[keep], ask[keep], bv[keep], av[keep]
        table = pa.table({
            "ts": pa.array(ts, type=pa.int64()),
            "bid": pa.array(bid.astype(np.int32), type=pa.int32()),
            "ask": pa.array(ask.astype(np.int32), type=pa.int32()),
            "bid_vol": pa.array(bv, type=pa.float32()),
            "ask_vol": pa.array(av, type=pa.float32()),
        })
        pq.write_table(table, out, compression="zstd", compression_level=6)
        med_price = float(np.median(bid)) / 1000.0
        spread = (ask - bid) / 1000.0
        report["months"][ym] = {
            "ticks": int(len(ts)), "hours": hours_found, "bad": bad,
            "med_price": round(med_price, 3),
            "avg_spread_usd": round(float(spread.mean()), 4),
            "p50_spread": round(float(np.median(spread)), 4),
            "p95_spread": round(float(np.percentile(spread, 95)), 4),
            "p99_spread": round(float(np.percentile(spread, 99)), 4),
            "first_utc": dt.datetime.fromtimestamp(int(ts[0]) / 1000, dt.timezone.utc).isoformat(),
            "last_utc": dt.datetime.fromtimestamp(int(ts[-1]) / 1000, dt.timezone.utc).isoformat(),
        }
        report["total_ticks"] += int(len(ts))
        print(f"[parse] {sym} {ym} ticks={len(ts):,} hours={hours_found} bad={bad} medPx={med_price:.2f} sp50={np.median(spread):.3f} sp95={np.percentile(spread,95):.3f}", flush=True)
    with open(os.path.join(ROOT, "data", f"integrity_{sym}.json"), "w") as f:
        json.dump(report, f, indent=1)
    print(f"[parse] done total_ticks={report['total_ticks']:,} months={len(report['months'])} corrupt={len(report['corrupt_files'])}")


if __name__ == "__main__":
    main()
