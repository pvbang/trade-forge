"""Ingest cross-asset Exness monthly tick ZIPs (XAGUSD, EURUSD, USDJPY, DXY) into
  data/ticks_ext/<SYM>/<YYYY-MM>.parquet  (ts int64 ms UTC, bid DOUBLE, ask DOUBLE)
  data/bars_ext/<SYM>/M1.parquet & M5.parquet (bid OHLC float64, avg/max spread, ticks)
Keeps full decimal precision (EURUSD 5 digits, JPY 3, etc.).
Usage: python phase2/scripts/ingest_ext.py [--symbols XAGUSD EURUSD ...]
"""
import argparse, datetime as dt, json, os, shutil, zipfile
import numpy as np
import pyarrow as pa, pyarrow.parquet as pq
import duckdb

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "data", "exness_monthly_ext")
TMP = os.path.join(ROOT, "data", "exness_tmp_ext")


def ingest_symbol(con, sym):
    out_dir = os.path.join(ROOT, "data", "ticks_ext", sym)
    os.makedirs(out_dir, exist_ok=True)
    done = 0
    for y in range(2021, 2027):
        for m in range(1, 13):
            out = os.path.join(out_dir, f"{y}-{m:02d}.parquet")
            if os.path.exists(out):
                continue
            zp = os.path.join(SRC, sym, str(y), f"{m:02d}.zip")
            if not os.path.exists(zp):
                continue
            z = zipfile.ZipFile(zp)
            csvn = [x for x in z.namelist() if x.lower().endswith(".csv")]
            if not csvn:
                continue
            csvp = os.path.join(TMP, f"{sym}_{y}_{m:02d}.csv")
            with z.open(csvn[0]) as src, open(csvp, "wb") as dst:
                shutil.copyfileobj(src, dst, 8 * 1024 * 1024)
            con.execute("DROP TABLE IF EXISTS raw"); con.execute("DROP TABLE IF EXISTS clean")
            con.execute(f"""
                CREATE TABLE raw AS
                SELECT epoch_ms(strptime(replace("Timestamp",'Z',''), '%Y-%m-%d %H:%M:%S.%f')) AS ts,
                       CAST("Bid" AS DOUBLE) AS bid, CAST("Ask" AS DOUBLE) AS ask
                FROM read_csv('{csvp.replace(os.sep,'/')}', header=true,
                    columns={{'Exness':'VARCHAR','Symbol':'VARCHAR','Timestamp':'VARCHAR','Bid':'DOUBLE','Ask':'DOUBLE'}},
                    ignore_errors=true)
            """)
            con.execute("""CREATE TABLE clean AS
                SELECT ts, any_value(bid) AS bid, any_value(ask) AS ask FROM raw
                WHERE ts IS NOT NULL AND bid>0 AND ask>0 AND ask>=bid AND (ask-bid) < 0.1*bid
                GROUP BY ts ORDER BY ts""")
            con.execute(f"""COPY (SELECT ts, bid, ask FROM clean ORDER BY ts)
                            TO '{out.replace(os.sep,'/')}' (FORMAT PARQUET, COMPRESSION ZSTD)""")
            con.execute("DROP TABLE raw"); con.execute("DROP TABLE clean")
            os.remove(csvp)
            done += 1
        print(f"[ext-in] {sym} {y} done={done}", flush=True)
    # Build M1/M5 bars from monthly parquet
    build_bars_ext(sym)


TFS = {"M1": 60_000, "M5": 300_000}


def build_bars_ext(sym):
    files = sorted(os.listdir(os.path.join(ROOT, "data", "ticks_ext", sym)))
    if not files:
        return
    out_dir = os.path.join(ROOT, "data", "bars_ext", sym)
    os.makedirs(out_dir, exist_ok=True)
    # accumulate per-tf lists of (ts,o,h,l,c,avgsp,maxsp,cnt) per month then merge unique ts (keep last)
    res = {tf: {k: [] for k in ("ts", "o", "h", "l", "c", "avg_spread", "max_spread", "ticks")} for tf in TFS}
    for fn in files:
        if not fn.endswith(".parquet"):
            continue
        t = pq.read_table(os.path.join(ROOT, "data", "ticks_ext", sym, fn), columns=["ts", "bid", "ask"])
        ts = t["ts"].to_numpy().astype(np.int64)
        bid = t["bid"].to_numpy().astype(np.float64)
        ask = t["ask"].to_numpy().astype(np.float64)
        sp = ask - bid
        for tf, T in TFS.items():
            bucket = (ts // T) * T
            idx = np.flatnonzero(np.diff(bucket)) + 1
            starts = np.concatenate(([0], idx)); ends = np.concatenate((idx, [len(ts)]))
            b = bucket[starts]
            res[tf]["ts"].append(b)
            res[tf]["o"].append(bid[starts])
            res[tf]["h"].append(np.maximum.reduceat(bid, starts))
            res[tf]["l"].append(np.minimum.reduceat(bid, starts))
            res[tf]["c"].append(bid[ends - 1])
            cnt = (ends - starts).astype(np.int64)
            res[tf]["avg_spread"].append(np.add.reduceat(sp, starts) / cnt)
            res[tf]["max_spread"].append(np.maximum.reduceat(sp, starts))
            res[tf]["ticks"].append(cnt.astype(np.int32))
    for tf in TFS:
        d = {k: np.concatenate(v) for k, v in res[tf].items()}
        order = np.argsort(d["ts"], kind="stable")
        d = {k: v[order] for k, v in d.items()}
        keep = np.ones(len(d["ts"]), dtype=bool); keep[1:] = d["ts"][1:] != d["ts"][:-1]
        d = {k: v[keep] for k, v in d.items()}
        table = pa.table({
            "ts": pa.array(d["ts"].astype(np.int64)), "o": pa.array(d["o"].astype(np.float32)),
            "h": pa.array(d["h"].astype(np.float32)), "l": pa.array(d["l"].astype(np.float32)),
            "c": pa.array(d["c"].astype(np.float32)), "avg_spread": pa.array(d["avg_spread"].astype(np.float32)),
            "max_spread": pa.array(d["max_spread"].astype(np.float32)), "ticks": pa.array(d["ticks"].astype(np.int32)),
        })
        pq.write_table(table, os.path.join(out_dir, tf + ".parquet"), compression="zstd")
        print(f"[ext-bars] {sym} {tf}: {len(d['ts'])} bars", flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbols", nargs="+", default=["XAGUSD", "EURUSD", "USDJPY", "DXY"])
    a = ap.parse_args()
    os.makedirs(TMP, exist_ok=True)
    con = duckdb.connect(); con.execute("SET threads=8")
    con.execute(f"SET temp_directory='{os.path.join(TMP,'duckdb_tmp').replace(os.sep,'/')}'")
    for s in a.symbols:
        if os.path.isdir(os.path.join(SRC, s)):
            ingest_symbol(con, s)


if __name__ == "__main__":
    main()
