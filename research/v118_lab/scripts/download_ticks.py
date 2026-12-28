"""Download Dukascopy historical real ticks (bi5, bid/ask/vol) for one symbol.

Source priority in research log: Exness ticks.ex2archive.com was probed first but its
public root only serves an SPA shell (every path returns the same 115-byte HTML and no
documented bulk URL is exposed), so we use Dukascopy's public tick datafeed (priority 2),
which provides bid/ask real ticks back to 2003. Local Vantage 2026 real ticks are used
later as a broker-spread calibration / cross-check.

Usage:
  python download_ticks.py --symbol XAUUSD --start 2021-01-01 --end 2026-12-27 [--conc 16]
Outputs raw lzma files into data/raw_bi5/<symbol>/<YYYY>/<MM-DD>/<HH>.bi5
Resumable + self-healing: runs in bounded batches with a fresh keep-alive pool per batch,
retries failed/429 requests in later passes, and hangs are cut by short socket timeouts.
"""
import argparse
import asyncio
import datetime as dt
import os
import sys
import time
import aiohttp

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = "http://datafeed.dukascopy.com/datafeed"


def hour_path(symbol, d, h):
    return os.path.join(ROOT, "data", "raw_bi5", symbol, d.strftime("%Y"),
                        d.strftime("%m-%d"), "%02d.bi5" % h)


async def fetch_one(session, url):
    """Return ('ok', bytes) | ('empty', b'') | ('retry', None)."""
    try:
        async with session.get(url) as r:
            if r.status == 200:
                b = await r.read()
                return ("ok", b) if len(b) > 0 else ("empty", b"")
            if r.status == 404:
                return ("empty", b"")
            if r.status == 429 or r.status >= 500:
                return ("retry", None)
            return ("empty", b"")
    except Exception:
        return ("retry", None)


async def batch(session, items, symbol, conc, results):
    sem = asyncio.Semaphore(conc)
    async def one(d, h):
        async with sem:
            url = "%s/%s/%04d/%02d/%02d/%02dh_ticks.bi5" % (
                BASE, symbol, d.year, d.month - 1, d.day, h)
            st, b = await fetch_one(session, url)
            if st == "ok":
                p = hour_path(symbol, d, h)
                os.makedirs(os.path.dirname(p), exist_ok=True)
                tmp = p + ".tmp"
                with open(tmp, "wb") as f:
                    f.write(b)
                os.replace(tmp, p)
                results["ok"] += 1
            elif st == "empty":
                results["empty"] += 1
            else:
                results["retry"] += 1
                results["retry_list"].append((d, h))
    await asyncio.gather(*[one(d, h) for d, h in items])


async def run(symbol, start, end, conc):
    jobs = []
    d = start
    while d <= end:
        if d.weekday() != 5 and not (d.weekday() == 6 and False):
            for h in range(24):
                if d.weekday() == 6 and h < 22:
                    continue
                if d.weekday() == 4 and h >= 21:
                    continue
                jobs.append((d, h))
        d += dt.timedelta(days=1)
    todo = []
    for d, h in jobs:
        p = hour_path(symbol, d, h)
        if os.path.exists(p) and os.path.getsize(p) > 0:
            continue
        if os.path.exists(p):
            os.remove(p)
        todo.append((d, h))
    print(f"[dl] {symbol} {start}..{end} total={len(jobs)} todo={len(todo)} conc={conc}", flush=True)
    results = {"ok": 0, "empty": 0, "retry": 0, "retry_list": []}
    t0 = time.time()
    BATCH = 400
    MAX_BATCHES = 99999
    nb = 0
    while len(todo) > 0 and nb < MAX_BATCHES:
        cur, todo = todo[:BATCH], todo[BATCH:]
        nb += 1
        connector = aiohttp.TCPConnector(limit=conc, force_close=False, keepalive_timeout=20)
        timeout = aiohttp.ClientTimeout(total=25, connect=10, sock_read=15)
        async with aiohttp.ClientSession(connector=connector, timeout=timeout) as s:
            await batch(s, cur, symbol, conc, results)
        el = time.time() - t0
        done = results["ok"] + results["empty"]
        print(f"[dl] batch {nb} done={done}/{len(jobs)} ok={results['ok']} empty={results['empty']} retry={results['retry']} {el:.0f}s {done/max(el,1):.1f}/s", flush=True)
        # periodic retry pass interleaved for soft failures
        if results["retry_list"] and (nb % 4 == 0):
            rl = results["retry_list"]
            results["retry_list"] = []
            connector = aiohttp.TCPConnector(limit=conc, force_close=False, keepalive_timeout=20)
            async with aiohttp.ClientSession(connector=connector, timeout=timeout) as s:
                await batch(s, rl, symbol, conc, results)
            # anything still failing goes back to the end of todo
            if results["retry_list"]:
                todo.extend(results["retry_list"])
                results["retry_list"] = []
    if results["retry_list"]:
        todo.extend(results["retry_list"])
    print(f"[dl] DONE {time.time()-t0:.0f}s ok={results['ok']} empty={results['empty']} remaining={len(todo)}", flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbol", default="XAUUSD")
    ap.add_argument("--start", default="2021-01-01")
    ap.add_argument("--end", default="2026-12-27")
    ap.add_argument("--conc", type=int, default=16)
    a = ap.parse_args()
    asyncio.run(run(a.symbol, dt.date.fromisoformat(a.start), dt.date.fromisoformat(a.end), a.conc))


if __name__ == "__main__":
    if sys.platform == "win32":
        asyncio.set_event_loop_policy(asyncio.WindowsSelectorEventLoopPolicy())
    main()
