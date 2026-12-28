"""Download Exness XAUUSD monthly tick ZIPs (real bid/ask ticks) from ticks.ex2archive.com."""
import asyncio, os, sys, time, zipfile
import aiohttp
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "data", "exness_monthly")

async def dl(session, sem, y, m, stats):
    fn = os.path.join(OUT, str(y), f"{m:02d}.zip")
    if os.path.exists(fn):
        try:
            with zipfile.ZipFile(fn) as z:
                if z.testzip() is None and len(z.namelist()) > 0:
                    stats["cached"] += 1
                    return
        except Exception:
            pass
    url = f"https://ticks.ex2archive.com/ticks/XAUUSD/{y}/{m:02d}/Exness_XAUUSD_{y}_{m:02d}.zip"
    for attempt in range(4):
        try:
            async with sem:
                async with session.get(url, timeout=aiohttp.ClientTimeout(total=900)) as r:
                    if r.status != 200:
                        await asyncio.sleep(2 + attempt * 3)
                        continue
                    os.makedirs(os.path.dirname(fn), exist_ok=True)
                    tmp = fn + ".part"
                    n = 0
                    with open(tmp, "wb") as f:
                        async for chunk in r.content.iter_chunked(1 << 20):
                            f.write(chunk); n += len(chunk)
                    os.replace(tmp, fn)
                    stats["ok"] += 1; stats["bytes"] += n
                    print(f"[exm] {y}-{m:02d} {n/1e6:.1f}MB", flush=True)
                    return
        except Exception as e:
            stats["err"] = stats.get("err", 0) + 1
            await asyncio.sleep(3 + attempt * 4)
    print(f"[exm] FAIL {y}-{m:02d}", flush=True)

async def main():
    years = [int(x) for x in sys.argv[1:]] or [2021, 2022, 2023, 2024, 2025, 2026]
    stats = {"ok": 0, "cached": 0, "bytes": 0}
    sem = asyncio.Semaphore(8)
    t0 = time.time()
    async with aiohttp.ClientSession() as s:
        await asyncio.gather(*[dl(s, sem, y, m, stats) for y in years for m in range(1, 13)])
    print(f"[exm] done ok={stats['ok']} cached={stats['cached']} {stats['bytes']/1e9:.2f}GB {time.time()-t0:.0f}s", flush=True)

if __name__ == "__main__":
    asyncio.run(main())
