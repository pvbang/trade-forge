"""Ingest Exness XAUUSD yearly tick archives (ticks.ex2archive.com, monthly/yearly ZIP of CSV)
into monthly Parquet under data/ticks/XAUUSD/.

CSV columns: Exness,Symbol,Timestamp (ISO UTC 'YYYY-MM-DD HH:MM:SS.mmmZ'),Bid,Ask (USD, 3 digits).
Output parquet: ts int64 epoch ms UTC, bid int32 (USD*1000), ask int32 (USD*1000), sorted unique ts.
Also writes data/integrity_XAUUSD.json (per-month tick counts, spread stats, filtered ticks).

Usage: python ingest_exness.py --years 2021 2022 ...
"""
import argparse
import datetime as dt
import json
import os
import shutil
import time
import zipfile
import duckdb

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ZIP_DIR = os.path.join(ROOT, "data", "exness_zip")
TMP = os.path.join(ROOT, "data", "exness_tmp")
OUT = os.path.join(ROOT, "data", "ticks", "XAUUSD")


def process_year(con, y):
    zp = os.path.join(ZIP_DIR, f"Exness_XAUUSD_{y}.zip")
    if not os.path.exists(zp):
        print(f"[ex] missing {zp}")
        return {}
    z = zipfile.ZipFile(zp)
    member = [m for m in z.namelist() if m.lower().endswith(".csv")][0]
    info = z.getinfo(member)
    csvp = os.path.join(TMP, f"Exness_XAUUSD_{y}.csv")
    if not os.path.exists(csvp) or os.path.getsize(csvp) != info.file_size:
        t0 = time.time()
        with z.open(member) as src, open(csvp, "wb") as dst:
            shutil.copyfileobj(src, dst, 16 * 1024 * 1024)
        print(f"[ex] {y} extracted {info.file_size/1e9:.2f}GB in {time.time()-t0:.0f}s", flush=True)
    t0 = time.time()
    con.execute("DROP TABLE IF EXISTS raw")
    con.execute("DROP TABLE IF EXISTS clean")
    con.execute(f"""
        CREATE TABLE raw AS
        SELECT epoch_ms(strptime(replace("Timestamp", 'Z', ''), '%Y-%m-%d %H:%M:%S.%f')) AS ts,
               CAST(round("Bid" * 1000) AS INTEGER) AS bid,
               CAST(round("Ask" * 1000) AS INTEGER) AS ask
        FROM read_csv('{csvp.replace(os.sep, "/")}', header=true,
            columns={{'Exness':'VARCHAR','Symbol':'VARCHAR','Timestamp':'VARCHAR','Bid':'DOUBLE','Ask':'DOUBLE'}},
            ignore_errors=true)
    """)
    nraw = con.execute("SELECT count(*) FROM raw").fetchone()[0]
    nbad = con.execute("""SELECT count(*) FROM raw WHERE ts IS NULL OR bid<=0 OR ask<=0 OR ask<bid
                          OR (ask-bid) >= 0.1*bid""").fetchone()[0]
    # filter valid + dedupe/sort
    con.execute("""
        CREATE TABLE clean AS
        SELECT ts, any_value(bid) AS bid, any_value(ask) AS ask
        FROM raw
        WHERE ts IS NOT NULL AND bid>0 AND ask>0 AND ask>=bid AND (ask-bid) < 0.1*bid
        GROUP BY ts ORDER BY ts
    """)
    nclean = con.execute("SELECT count(*) FROM clean").fetchone()[0]
    print(f"[ex] {y} parsed raw={nraw:,} bad={nbad:,} clean={nclean:,} ({time.time()-t0:.0f}s)", flush=True)
    stats = {}
    for m in range(1, 13):
        lo = int(dt.datetime(y, m, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
        hi = int(dt.datetime(y + (m == 12), (m % 12) + 1, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
        cnt = con.execute(f"SELECT count(*) FROM clean WHERE ts >= {lo} AND ts < {hi}").fetchone()[0]
        if cnt == 0:
            continue
        out = os.path.join(OUT, f"{y}-{m:02d}.parquet")
        con.execute(f"""COPY (SELECT ts, bid, ask FROM clean WHERE ts >= {lo} AND ts < {hi} ORDER BY ts)
                        TO '{out.replace(os.sep, "/")}' (FORMAT PARQUET, COMPRESSION ZSTD)""")
        row = con.execute(f"""SELECT min(ts), max(ts), avg(ask-bid)/1000.0, median(ask-bid)/1000.0,
                              quantile_cont(ask-bid,0.95)/1000.0, median(bid)/1000.0
                              FROM clean WHERE ts >= {lo} AND ts < {hi}""").fetchone()
        stats[f"{y}-{m:02d}"] = {
            "ticks": int(cnt),
            "first_utc": dt.datetime.fromtimestamp(row[0] / 1000, dt.timezone.utc).isoformat(),
            "last_utc": dt.datetime.fromtimestamp(row[1] / 1000, dt.timezone.utc).isoformat(),
            "avg_spread_usd": round(float(row[2]), 4), "median_spread_usd": round(float(row[3]), 4),
            "p95_spread_usd": round(float(row[4]), 4), "median_price": round(float(row[5]), 3),
        }
        print(f"[ex]   {y}-{m:02d} ticks={cnt:,} medPx={row[5]:.2f} sp50={row[3]:.3f} sp95={row[4]:.3f}", flush=True)
    con.execute("DROP TABLE raw")
    con.execute("DROP TABLE clean")
    os.remove(csvp)
    return stats


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--years", nargs="+", type=int, default=[2021, 2022, 2023, 2024, 2025, 2026])
    a = ap.parse_args()
    os.makedirs(TMP, exist_ok=True)
    os.makedirs(OUT, exist_ok=True)
    con = duckdb.connect()
    con.execute("SET threads=8")
    con.execute(f"SET temp_directory='{os.path.join(TMP, 'duckdb_tmp').replace(os.sep, '/')}'")
    integ_path = os.path.join(ROOT, "data", "integrity_XAUUSD.json")
    integ = {"symbol": "XAUUSD", "source": "exness ticks.ex2archive.com XAUUSD (Standard, real bid/ask ticks)", "months": {}}
    if os.path.exists(integ_path):
        try:
            old = json.load(open(integ_path))
            if old.get("source", "").startswith("exness"):
                integ = old
        except Exception:
            pass
    for y in a.years:
        st = process_year(con, y)
        integ["months"].update(st)
        integ["total_ticks"] = sum(v["ticks"] for v in integ["months"].values())
        with open(integ_path, "w") as f:
            json.dump(integ, f, indent=1)


if __name__ == "__main__":
    main()
