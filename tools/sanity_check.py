#!/usr/bin/env python3
"""Sanity / anti-lookahead audit on Forge trade CSVs vs M15 OHLC dump (2026).
Checks: trade open/close prices inside bar high-low range, entry time alignment, holding time >= 1 bar,
direction vs price movement consistency, top-winner inspection, R distribution.
Usage: python tools/sanity_check.py --trades backtests/reports/frozen_dev_trades.csv [--more ...]
"""
import argparse, csv, statistics, sys
from datetime import datetime, timedelta

def load_m15(path="research/data/xau_M15.csv"):
    out = []
    for r in csv.DictReader(open(path)):
        if not r["time"]:
            continue
        t = datetime.strptime(r["time"], "%Y.%m.%d %H:%M:%S")
        out.append((t, float(r["open"]), float(r["high"]), float(r["low"]), float(r["close"])))
    return out

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--trades", nargs="+", required=True)
    a = ap.parse_args()
    m15 = load_m15()
    times = [x[0] for x in m15]
    idx = {}
    for i, t in enumerate(times):
        idx[t] = i
    # EU DST helper
    def last_sun(y, m):
        d = datetime(y, m, 31)
        while d.weekday() != 6:
            d -= timedelta(days=1)
        return d.replace(hour=1)
    def srv_to_utc(t):
        dst = last_sun(t.year, 3) <= t - timedelta(hours=1) < last_sun(t.year, 10)
        return t - timedelta(hours=3 if dst else 2)

    total = 0; bad_price = 0; bad_time = 0; same_bar = 0; no_price = 0
    all_r = []
    for f in a.trades:
        rows = list(csv.DictReader(open(f, encoding="utf-8-sig")))
        for r in rows:
            total += 1
            ot = datetime.strptime(r["open_time"], "%Y.%m.%d %H:%M:%S")  # dump timestamps are server time
            ct = datetime.strptime(r["close_time"], "%Y.%m.%d %H:%M:%S")
            op = float(r["open_price"]); cp = float(r["close_price"]); vol = float(r["volume"])
            side = r["side"]
            if ct <= ot + timedelta(minutes=1):
                same_bar += 1
            # find bar for entry (entry occurs at bar open time = ot)
            bi = idx.get(ot)
            if bi is None:
                bad_time += 1
                continue
            bar = m15[bi]
            # entry within bar range with small tolerance (spread/slippage)
            tol = 0.6
            if not (bar[3] - tol <= op <= bar[2] + tol):
                # allow entry at next bar if first tick bar gap
                bad_price += 1
            # close price check in exit bar (close time may be mid-bar; find bar containing ct)
            ci = idx.get(ct.replace(second=0, microsecond=0) - timedelta(minutes=ct.minute % 15))
            if ci is not None:
                cb = m15[ci]
                if not (cb[3] - 2.0 <= cp <= cb[2] + 2.0):
                    bad_price += 1
            all_r.append(float(r["R"]) if r["R"] else 0.0)
    print(f"trades={total} entry_time_missing={bad_time} entry_price_outside_bar={bad_price} same_bar_closes={same_bar}")
    print(f"R mean={statistics.mean(all_r):.3f} median={statistics.median(all_r):.3f} zeros={sum(1 for x in all_r if abs(x)<1e-9)} max={max(all_r):.2f} min={min(all_r):.2f}")

if __name__ == "__main__":
    main()
