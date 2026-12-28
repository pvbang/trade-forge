import asyncio, aiohttp, time, sys, collections
async def fetch(session, url):
    try:
        async with session.get(url, timeout=aiohttp.ClientTimeout(total=40)) as r:
            b = await r.read()
            return r.status, len(b)
    except Exception as e:
        return type(e).__name__, 0
async def main(conc):
    urls = [f"http://datafeed.dukascopy.com/datafeed/XAUUSD/2024/05/{10+d:02d}/{h:02d}h_ticks.bi5" for d in range(4) for h in range(24)]
    sem = asyncio.Semaphore(conc)
    async def one(s, u):
        async with sem:
            return await fetch(s, u)
    t0 = time.time()
    async with aiohttp.ClientSession(connector=aiohttp.TCPConnector(limit=conc), timeout=aiohttp.ClientTimeout(total=60)) as s:
        res = await asyncio.gather(*[one(s, u) for u in urls])
    dt = time.time() - t0
    c = collections.Counter(st for st, n in res)
    print(f"conc={conc} {len(urls)} req {dt:.1f}s {len(urls)/dt:.1f}/s dist={dict(c)}")
asyncio.run(main(int(sys.argv[1])))
