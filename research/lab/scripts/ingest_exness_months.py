"""Ingest Exness XAUUSD monthly tick zips (data/exness_monthly/YYYY/MM.zip) into monthly Parquet.

Note: the yearly Exness zips were found to be truncated/incomplete (e.g. 2024 ends 2024-12-22,
2025 ends 2025-07-16), while the monthly zips contain the full month -> we use monthly zips.
Output: data/ticks/XAUUSD/YYYY-MM.parquet (ts int64 ms UTC, bid/ask int32 USD*1000)
        data/integrity_XAUUSD.json
Usage: python ingest_exness_months.py [--rebuild] [--from 2021]
"""
import argparse, datetime as dt, glob, json, os, shutil, time, zipfile
import duckdb

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "data", "exness_monthly")
TMP = os.path.join(ROOT, "data", "exness_tmp")
OUT = os.path.join(ROOT, "data", "ticks", "XAUUSD")


def process(con, y, m, rebuild):
    zp = os.path.join(SRC, str(y), f"{m:02d}.zip")
    out = os.path.join(OUT, f"{y}-{m:02d}.parquet")
    if not os.path.exists(zp):
        return None
    if os.path.exists(out) and not rebuild:
        return None
    z = zipfile.ZipFile(zp)
    member = [x for x in z.namelist() if x.lower().endswith(".csv")][0]
    csvp = os.path.join(TMP, f"m_{y}_{m:02d}.csv")
    with z.open(member) as src, open(csvp, "wb") as dst:
        shutil.copyfileobj(src, dst, 16 * 1024 * 1024)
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
    con.execute("""CREATE TABLE clean AS
        SELECT ts, any_value(bid) AS bid, any_value(ask) AS ask FROM raw
        WHERE ts IS NOT NULL AND bid>0 AND ask>0 AND ask>=bid AND (ask-bid) < 0.1*bid
        GROUP BY ts ORDER BY ts""")
    nclean = con.execute("SELECT count(*) FROM clean").fetchone()[0]
    # keep only ticks that belong to this calendar month (guards against boundary spill)
    lo = int(dt.datetime(y, m, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
    hi = int(dt.datetime(y + (m == 12), (m % 12) + 1, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
    con.execute(f"""COPY (SELECT ts, bid, ask FROM clean WHERE ts >= {lo} AND ts < {hi} ORDER BY ts)
                    TO '{out.replace(os.sep, "/")}' (FORMAT PARQUET, COMPRESSION ZSTD)""")
    row = con.execute(f"""SELECT min(ts), max(ts), count(*), avg(ask-bid)/1000.0, median(ask-bid)/1000.0,
                          quantile_cont(ask-bid,0.95)/1000.0, median(bid)/1000.0
                          FROM clean WHERE ts >= {lo} AND ts < {hi}""").fetchone()
    st = {"ticks_raw": int(nraw), "ticks": int(row[2]),
          "first_utc": dt.datetime.fromtimestamp(row[0] / 1000, dt.timezone.utc).isoformat(),
          "last_utc": dt.datetime.fromtimestamp(row[1] / 1000, dt.timezone.utc).isoformat(),
          "avg_spread_usd": round(float(row[3]), 4), "median_spread_usd": round(float(row[4]), 4),
          "p95_spread_usd": round(float(row[5]), 4), "median_price": round(float(row[6]), 3)}
    con.execute("DROP TABLE raw"); con.execute("DROP TABLE clean")
    os.remove(csvp)
    print(f"[exm-in] {y}-{m:02d} raw={nraw:,} ticks={row[2]:,} sp50={row[4]:.3f} px={row[6]:.1f}", flush=True)
    return st


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rebuild", action="store_true")
    a = ap.parse_args()
    os.makedirs(TMP, exist_ok=True); os.makedirs(OUT, exist_ok=True)
    con = duckdb.connect(); con.execute("SET threads=8")
    con.execute(f"SET temp_directory='{os.path.join(TMP, 'duckdb_tmp').replace(os.sep, '/')}'")
    integ = {"symbol": "XAUUSD", "source": "exness ticks.ex2archive.com XAUUSD (Standard, real bid/ask ticks, monthly zips)",
             "months": {}}
    ip = os.path.join(ROOT, "data", "integrity_XAUUSD.json")
    if os.path.exists(ip) and not a.rebuild:
        try:
            old = json.load(open(ip))
            if old.get("source") == integ["source"]:
                integ = old
        except Exception:
            pass
    for y in range(2021, 2027):
        for m in range(1, 13):
            if not os.path.exists(os.path.join(SRC, str(y), f"{m:02d}.zip")):
                continue
            try:
                st = process(con, y, m, a.rebuild)
            except Exception as e:
                print(f"[exm-in] ERR {y}-{m:02d}: {e}", flush=True)
                continue
            if st:
                integ["months"][f"{y}-{m:02d}"] = st
    integ["months"] = dict(sorted(integ["months"].items()))
    integ["total_ticks"] = sum(v["ticks"] for v in integ["months"].values())
    with open(ip, "w") as f:
        json.dump(integ, f, indent=1)
    print(f"[exm-in] total ticks={integ['total_ticks']:,} months={len(integ['months'])}")


if __name__ == "__main__":
    main()
