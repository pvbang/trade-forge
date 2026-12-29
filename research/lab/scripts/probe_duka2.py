import asyncio, aiohttp, time, sys
async def fetch(session, url):
    try:
        async with session.get(url, timeout=aiohttp.ClientTimeout(total=40)) as r:
            b = await r.read()
            return r.status, len(b)
    except Exception as e:
        return -1, 0
async def main(conc, days=6):
    urls = []
    for d in range(days):
        for h in range(24):
            urls.append(f"http://datafeed.dukascopy.com/datafeed/XAUUSD/2024/05/{10+d:02d}/{h:02d}h_ticks.bi5")
    t0 = time.time()
    async with aiohttp.ClientSession(connector=aiohttp.TCPConnector(limit=conc, force_close=False), timeout=aiohttp.ClientTimeout(total=60)) as s:
        tasks = [asyncio.create_task(fetch(s, u)) for u in urls]
        res = await asyncio.gather(*tasks)
    dt = time.time() - t0
    ok = sum(1 for st, n in res if st == 200 and n > 0)
    print(f"conc={conc} {len(urls)} req in {dt:.1f}s -> {len(urls)/dt:.1f} req/s, ok={ok}, bytes={sum(n for _,n in res)/1e6:.1f}MB")
asyncio.run(main(int(sys.argv[1]), int(sys.argv[2]) if len(sys.argv)>2 else 6))
