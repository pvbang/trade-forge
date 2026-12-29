"""Event study #3: tick-volume / microstructure conditioned events on IS M5 bars."""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scanlib import Bars, ema, DAY, HOUR
from simlib import load_bars
from event_study import evaluate, ms, rsi

def main():
    b = Bars("XAUUSD")
    m5 = load_bars("XAUUSD", "M5")
    assert len(m5["ticks"]) == b.n, (len(m5["ticks"]), b.n)
    tk = m5["ticks"].astype(np.float64)
    lo, hi = ms("2021-01-01"), ms("2024-07-31") + DAY - 1
    c, o, h, l = b.c, b.o, b.h, b.l
    rng = h - l; body = c - o
    a15 = b.atr15; a5 = b.atr14
    # volume ratio vs rolling median-ish (mean of 96 bars) and vs same-hour 5-day average
    # bucket by UTC hour: rolling mean of same hour over last 20 days
    vol_ratio = np.ones(b.n)
    t_roll = tk.copy()
    # causal rolling mean of previous 288 bars (1 day) excluding current
    cs = np.cumsum(np.concatenate(([0.0], tk)))
    for i in range(300, b.n):
        m = (cs[i] - cs[i - 288]) / 288.0
        vol_ratio[i] = tk[i] / max(m, 1.0)
    vol_ratio[:300] = 1.0
    # volume vs 20-day same-hour average
    vr_h = np.ones(b.n)
    hour_slot = (b.ts % DAY) // 300000  # 0..287
    # maintain rolling sums per slot using day index
    day_idx = b.day_id
    lut = {}
    for i in range(b.n):
        slot = int(hour_slot[i])
        d = int(day_idx[i])
        lst = lut.setdefault(slot, [])
        if len(lst) >= 5:
            avg = sum(v for _, v in lst[-5:]) / 5.0
            vr_h[i] = tk[i] / max(avg, 1.0)
        lst.append((d, tk[i]))

    evaluate(b, np.flatnonzero((vol_ratio > 3) & (body > 0.5 * a15)), np.ones(int(((vol_ratio > 3) & (body > 0.5 * a15)).sum())), lo, hi, "V1a vol burst>3 + big up bar -> long")
    m = (vol_ratio > 3) & (body < -0.5 * a15)
    evaluate(b, np.flatnonzero(m), -np.ones(int(m.sum())), lo, hi, "V1b vol burst>3 + big down bar -> short")
    m = (vol_ratio > 3) & (body < -0.5 * a15)
    evaluate(b, np.flatnonzero(m), np.ones(int(m.sum())), lo, hi, "V1c vol burst>3 + big down bar -> long (fade)")
    m = (vol_ratio > 3) & (rng < 0.8 * a15) & (np.abs(body) < 0.25 * rng)
    idx = np.flatnonzero(m)
    evaluate(b, idx, np.sign(-body[idx]).astype(np.int8), lo, hi, "V2 spike + tiny body (absorption) -> fade bar")
    m = (vol_ratio > 4) & (body > 0.8 * a15) & (c >= h - 0.25 * rng)
    evaluate(b, np.flatnonzero(m), np.ones(int(m.sum())), lo, hi, "V3 vol burst>4 + strong close up -> long")
    m = (vol_ratio > 4) & (body < -0.8 * a15) & (c <= l + 0.25 * rng)
    evaluate(b, np.flatnonzero(m), -np.ones(int(m.sum())), lo, hi, "V3b vol burst>4 + strong close down -> short")
    m = (vol_ratio > 2) & (rng > 1.5 * a15) & (c >= h - 0.2 * rng)
    evaluate(b, np.flatnonzero(m), np.ones(int(m.sum())), lo, hi, "V4 wide bar + close at high + vol>2 -> long")
    m = (vol_ratio > 2) & (rng > 1.5 * a15) & (c <= l + 0.2 * rng)
    evaluate(b, np.flatnonzero(m), -np.ones(int(m.sum())), lo, hi, "V4b wide bar + close at low + vol>2 -> short")
    # volume divergence: new 48-bar high with lower volume than previous 48-bar high bar
    hh = np.full(b.n, -np.inf); 
    for i in range(50, b.n):
        hh[i] = h[i - 48:i].max()
    # find previous bar achieving the 48-bar high within last 48
    prev_hi_vol = np.full(b.n, np.nan)
    for i in range(50, b.n):
        seg = h[i - 48:i]
        j = int(np.argmax(seg))
        prev_hi_vol[i] = tk[i - 48 + j]
    m = (h > hh) & (tk < 0.7 * prev_hi_vol) & (c < h - 0.4 * rng)
    evaluate(b, np.flatnonzero(m), -np.ones(int(m.sum())), lo, hi, "V5 new 48-bar high on lower vol + weak close -> short")
    m = (h > hh) & (tk > 1.5 * prev_hi_vol) & (c >= h - 0.25 * rng)
    evaluate(b, np.flatnonzero(m), np.ones(int(m.sum())), lo, hi, "V5b new 48-bar high on higher vol + strong close -> long")
    # low volume pullback inside trend: h4 up & small down bar with low volume
    m = (b.h4_trend > 0) & (body < 0) & (vol_ratio < 0.5) & (np.abs(body) < 0.5 * a15)
    evaluate(b, np.flatnonzero(m), np.ones(int(m.sum())), lo, hi, "V6 H4 up + low-volume small down bar -> long")
    # opening surge: first 6 bars of day/london/ny
    m = (b.vcum <= 6) & (vol_ratio > 3) & (body > 0.5 * a15)
    evaluate(b, np.flatnonzero(m), np.ones(int(m.sum())), lo, hi, "V7 day-open vol surge up -> long")
    m = (b.vcum <= 6) & (vol_ratio > 3) & (body < -0.5 * a15)
    evaluate(b, np.flatnonzero(m), -np.ones(int(m.sum())), lo, hi, "V7b day-open vol surge down -> short")

if __name__ == "__main__":
    main()
