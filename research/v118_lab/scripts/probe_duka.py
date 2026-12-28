import asyncio, aiohttp, time, lzma, struct, sys

async def fetch(session, url):
    try:
        async with session.get(url, timeout=aiohttp.ClientTimeout(total=30)) as r:
            if r.status == 200:
                b = await r.read()
                return url, r.status, len(b), b
            return url, r.status, 0, b''
    except Exception as e:
        return url, -1, 0, repr(e).encode()

async def main():
    # 2024-06-03 Monday 00h..23h XAUUSD + EURUSD
    urls = [f"http://datafeed.dukascopy.com/datafeed/XAUUSD/2024/05/03/{h:02d}h_ticks.bi5" for h in range(24)]
    urls += [f"http://datafeed.dukascopy.com/datafeed/EURUSD/2024/05/03/{h:02d}h_ticks.bi5" for h in range(4)]
    t0 = time.time()
    async with aiohttp.ClientSession(connector=aiohttp.TCPConnector(limit=16)) as s:
        res = await asyncio.gather(*[fetch(s, u) for u in urls])
    dt = time.time() - t0
    print(f"{len(urls)} req in {dt:.1f}s")
    for u, st, n, b in res[:24]:
        nticks = -1
        if st == 200 and n > 0:
            try:
                d = lzma.decompress(b); nticks = len(d)//20
            except Exception as e:
                nticks = str(e)
        print(u.split('/')[-1], st, n, nticks)

asyncio.run(main())
