"""Phase 3: download Exness monthly real-tick ZIPs for BTCUSD, US500, GBPUSD (2021-2026)."""
import asyncio, os, sys, time
import aiohttp
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "data", "exness_monthly_ext")
SYMS = [s for s in (sys.argv[1:] or ["BTCUSD", "US500", "GBPUSD"])]

async def dl(session, sem, sym, y, m, stats):
    fn = os.path.join(OUT, sym, str(y), f"{m:02d}.zip")
    if os.path.exists(fn) and os.path.getsize(fn) > 0:
        stats["cached"] += 1; return
    url = f"https://ticks.ex2archive.com/ticks/{sym}/{y}/{m:02d}/Exness_{sym}_{y}_{m:02d}.zip"
    for att in range(4):
        try:
            async with sem:
                async with session.get(url, timeout=aiohttp.ClientTimeout(total=900)) as r:
                    if r.status != 200:
                        if r.status == 404:
                            stats["404"] += 1; return
                        await asyncio.sleep(2 + att * 3); continue
                    os.makedirs(os.path.dirname(fn), exist_ok=True)
                    tmp = fn + ".part"; n = 0
                    with open(tmp, "wb") as f:
                        async for ch in r.content.iter_chunked(1 << 20):
                            f.write(ch); n += len(ch)
                    os.replace(tmp, fn); stats["ok"] += 1; stats["bytes"] += n
                    return
        except Exception:
            stats["err"] = stats.get("err", 0) + 1
            await asyncio.sleep(2 + att * 4)
    print("FAIL", sym, y, m, flush=True)

async def main():
    stats = {"ok": 0, "cached": 0, "bytes": 0, "404": 0, "err": 0}
    sem = asyncio.Semaphore(8)
    t0 = time.time()
    async with aiohttp.ClientSession() as s:
        await asyncio.gather(*[dl(s, sem, sym, y, m, stats) for sym in SYMS for y in range(2021, 2027) for m in range(1, 13)])
    print(f"[ext3] done {stats} {time.time()-t0:.0f}s", flush=True)

if __name__ == "__main__":
    asyncio.run(main())
