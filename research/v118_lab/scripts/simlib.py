"""Shared tick-level simulation library for v118 lab (parity with Quantum Neon EA execution).

Fill semantics (MT5, hedging XAUUSD 3-digit, 1 lot = 100 oz, $1 price move = $100):
 - Buy market fills at Ask + slip; Sell market fills at Bid - slip.
 - Long SL triggers on Bid <= SL -> exits at SL - slip_exit; Long TP triggers on Bid >= TP -> exits at TP.
 - Short SL triggers on Ask >= SL -> exits at Ask at trigger + slip_exit; Short TP on Ask <= TP -> exits at TP.
 - SL checked before TP on the same tick (conservative).
 - Time stop / forced session exit executes at market with adverse slip_exit.
 - Commission: comm_round_turn_usd_per_lot (round turn) converted to price units: /100 USD per oz.
 - Swap: swap_usd_per_lot_night charged per 22:00 UTC rollover boundary crossed (converted to price units /100).
 - Optional EA-parity M5-bar-close breakeven & chandelier trailing (QN_SuTrailTick semantics).
"""
import glob
import os
import numpy as np
import pyarrow.parquet as pq
from numba import njit

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, "data")


# ---------------------------------------------------------------- data loading
def load_bars(symbol, tf):
    p = os.path.join(DATA, "bars", symbol, tf + ".parquet")
    if not os.path.exists(p):
        p = os.path.join(DATA, "bars_ext", symbol, tf + ".parquet")
    t = pq.read_table(p)
    return {k: t[k].to_numpy() for k in t.column_names}


_MEM = {}


def load_ticks(symbol, year=None):
    """Return dict(ts int64 ms, bid float32 USD, ask float32 USD).
    Uses yearly memory-mapped .npy arrays when present (built by build_yearticks.py), else monthly parquet."""
    if year is not None:
        for base in ("ticks_npy_ext", "ticks_npy"):
            p = os.path.join(DATA, base, f"{symbol}_{year}_ts.npy")
            if os.path.exists(p):
                key = (base, symbol, year)
                if key not in _MEM:
                    _MEM[key] = {
                        "ts": np.load(p, mmap_mode="r"),
                        "bid": np.load(p.replace("_ts.npy", "_bid.npy"), mmap_mode="r"),
                        "ask": np.load(p.replace("_ts.npy", "_ask.npy"), mmap_mode="r"),
                    }
                return _MEM[key]
    files = sorted(glob.glob(os.path.join(DATA, "ticks", symbol, "*.parquet")))
    ext_scale = 1.0
    if not files and year is not None:
        files = sorted(glob.glob(os.path.join(DATA, "ticks_ext", symbol, f"{year}-*.parquet")))
        ext_scale = 1.0
    if year is not None:
        files = [f for f in files if os.path.basename(f).startswith(str(year))]
    ts_l, bid_l, ask_l = [], [], []
    for f in files:
        t = pq.read_table(f, columns=["ts", "bid", "ask"])
        ts_l.append(t["ts"].to_numpy().astype(np.int64))
        if "ticks_ext" in f or ext_scale != 1.0:
            bid_l.append(t["bid"].to_numpy().astype(np.float32))
            ask_l.append(t["ask"].to_numpy().astype(np.float32))
        else:
            bid_l.append(t["bid"].to_numpy().astype(np.float32) * 0.001)
            ask_l.append(t["ask"].to_numpy().astype(np.float32) * 0.001)
    if not ts_l:
        return None
    return {"ts": np.concatenate(ts_l), "bid": np.concatenate(bid_l), "ask": np.concatenate(ask_l)}


class YearTicks:
    """Lazy per-year tick cache (numba-friendly contiguous arrays)."""
    def __init__(self, symbol):
        self.symbol = symbol
        self.cache = {}

    def get(self, year):
        if year not in self.cache:
            d = load_ticks(self.symbol, year)
            self.cache[year] = d
            if len(self.cache) > 2:
                oldest = sorted(self.cache)[0]
                del self.cache[oldest]
        return self.cache[year]


_DST_CACHE = {}


def _dst_table():
    """US DST flag per UTC day (evening rollover basis): 21:00 UTC rollover in DST, 22:00 UTC otherwise."""
    if "t" not in _DST_CACHE:
        import datetime as _d
        n = 25000
        t = np.zeros(n, dtype=np.int8)
        for dd in range(18000, 22000):
            dt_ = _d.date(1970, 1, 1) + _d.timedelta(days=dd)
            m, d = dt_.month, dt_.day
            if 4 <= m <= 10:
                t[dd] = 1
            elif m == 3:
                # second Sunday of March
                first_wd = _d.date(dt_.year, 3, 1).weekday()
                second_sun = 1 + (6 - first_wd) % 7 + 7
                if d >= second_sun: t[dd] = 1
            elif m == 11:
                first_wd = _d.date(dt_.year, 11, 1).weekday()
                first_sun = 1 + (6 - first_wd) % 7
                if d < first_sun: t[dd] = 1
        _DST_CACHE["t"] = t
    return _DST_CACHE["t"]


# default cost model (conservative for XAUUSD retail/ECN; Dukascopy spread itself is already wide)
DEFAULT_COST = dict(
    slip_entry=0.05,       # USD per oz adverse on market entry
    slip_exit=0.05,        # USD per oz adverse on SL / market exits (TP is limit -> 0)
    comm_round_turn=0.07,  # USD per oz round turn (=$7 per lot)
    swap_night=0.15,       # USD per oz per night held past 22:00 UTC (=$15 per lot)
    extra_spread=0.0,      # additional round-turn spread stress (USD per oz), for 1.5x/2x cost tests
)


@njit(cache=True)
def _sim_one_full(i0, side, sl, tp, exit_ts, max_hold_ms, entry_ts,
                  be_on, be_r, be_lock, trail_on, trail_start_r, trail_dist_r, trail_lock, clear_tp_on_trail,
                  mgmt_tick,
                  ts, bid, ask,
                  m5_open, m5_hi, m5_lo,
                  slip_entry, slip_exit, comm_rt, swap_night, entry_px,
                  m5_exit_flag, triple_swap, dst):
    n = len(ts)
    if i0 >= n:
        return -1, 0.0, -1, 0.0, 0.0, 0
    if entry_px > 0.0:
        entry = entry_px
    elif side > 0:
        entry = ask[i0] + slip_entry
    else:
        entry = bid[i0] - slip_entry
    if side > 0:
        risk = entry - sl
    else:
        risk = sl - entry
    if risk <= 0.0:
        return -1, 0.0, -1, 0.0, 0.0, 0
    cur_sl = sl
    cur_tp = tp
    use_tp = tp > 0.0
    mfe = entry
    mae = entry
    nm5 = len(m5_open)
    j = np.searchsorted(m5_open, entry_ts, side='right')  # next M5 boundary index (m5_open[j-1] <= entry_ts)
    prev_bucket = (entry_ts // 300000) * 300000
    nights = 0
    sw_day = int(entry_ts // 86400000)
    ndst = len(dst)
    h_sw = 21 if (sw_day >= 0 and sw_day < ndst and dst[sw_day] > 0) else 22
    last_22 = sw_day * 86400000 + h_sw * 3600000
    if last_22 <= entry_ts:
        sw_day += 1
        h_sw = 21 if (sw_day >= 0 and sw_day < ndst and dst[sw_day] > 0) else 22
        last_22 = sw_day * 86400000 + h_sw * 3600000
    be_done = False
    trail_active = False
    tp_cleared = False
    use_flag = (len(m5_exit_flag) > 0)
    for i in range(i0, n):
        t = ts[i]
        b = bid[i]
        a = ask[i]
        if t >= last_22:
            if triple_swap > 0.5 and ((sw_day + 3) % 7) == 2:
                nights += 3
            else:
                nights += 1
            sw_day += 1
            h_sw = 21 if (sw_day >= 0 and sw_day < ndst and dst[sw_day] > 0) else 22
            last_22 = sw_day * 86400000 + h_sw * 3600000
        if t - entry_ts >= max_hold_ms:
            exitPx = (b - slip_exit) if side > 0 else (a + slip_exit)
            return i, exitPx, 2, mfe, mae, nights
        if exit_ts > 0 and t >= exit_ts:
            exitPx = (b - slip_exit) if side > 0 else (a + slip_exit)
            return i, exitPx, 3, mfe, mae, nights
        # M5 bar close management BEFORE checking SL/TP at the new bar's first tick (EA modifies at new bar open)
        if (be_on or trail_on or use_flag) and j < nm5 and t >= m5_open[j]:
            # just-closed bar = j-1 with open time m5_open[j-1]
            closed_open = m5_open[j - 1]
            hi1 = m5_hi[j - 1]
            lo1 = m5_lo[j - 1]
            j += 1
            if closed_open >= entry_ts - 1000:
                if use_flag and j >= 2 and ((side > 0 and m5_exit_flag[j - 2] > 0.5) or (side < 0 and m5_exit_flag[j - 2] < -0.5)):
                    exitPx = (b - slip_exit) if side > 0 else (a + slip_exit)
                    return i, exitPx, 5, mfe, mae, nights
                if side > 0:
                    if hi1 > mfe: mfe = hi1
                    fav = hi1
                else:
                    if lo1 < mfe: mfe = lo1
                    fav = lo1
                if be_on and not be_done:
                    reached = (fav >= entry + be_r * risk) if side > 0 else (fav <= entry - be_r * risk)
                    if reached:
                        cand = entry + (be_lock * risk if side > 0 else -be_lock * risk)
                        better = (cur_sl <= 0.0 or cand > cur_sl + 1e-9) if side > 0 else (cur_sl <= 0.0 or cand < cur_sl - 1e-9)
                        if better:
                            okd = (cand <= b - 1e-9) if side > 0 else (cand >= a + 1e-9)
                            if okd:
                                cur_sl = cand
                            be_done = True
                if trail_on:
                    if not trail_active:
                        reached = (fav >= entry + trail_start_r * risk) if side > 0 else (fav <= entry - trail_start_r * risk)
                        if reached:
                            trail_active = True
                    if trail_active:
                        dist = trail_dist_r * risk
                        cand = (mfe - dist) if side > 0 else (mfe + dist)
                        if trail_lock > 0.0:
                            lockc = entry + (trail_lock * (mfe - entry)) * side
                            if side > 0:
                                if lockc > cand: cand = lockc
                            else:
                                if lockc < cand: cand = lockc
                        eps = 0.01 * risk
                        better = (cur_sl <= 0.0 or cand > cur_sl + eps) if side > 0 else (cur_sl <= 0.0 or cand < cur_sl - eps)
                        if better:
                            okd = (cand <= b - 1e-9) if side > 0 else (cand >= a + 1e-9)
                            if okd:
                                cur_sl = cand
                            else:
                                exitPx = (b - slip_exit) if side > 0 else (a + slip_exit)
                                return i, exitPx, 4, mfe, mae, nights
                        if clear_tp_on_trail and not tp_cleared:
                            cur_tp = 0.0
                            use_tp = False
                            tp_cleared = True
        # tick-level extreme update + optional tick-level BE / chandelier trail
        if side > 0:
            if b > mfe: mfe = b
            if b < mae: mae = b
        else:
            if a < mfe: mfe = a
            if a > mae: mae = a
        if mgmt_tick > 0.5:
            if be_on and not be_done:
                reached = (mfe >= entry + be_r * risk) if side > 0 else (mfe <= entry - be_r * risk)
                if reached:
                    cand = entry + (be_lock * risk if side > 0 else -be_lock * risk)
                    if side > 0:
                        if cand > cur_sl: cur_sl = cand
                    else:
                        if cand < cur_sl: cur_sl = cand
                    be_done = True
            if trail_on:
                mfe_r = (mfe - entry) / risk * side
                if mfe_r >= trail_start_r:
                    trail_active = True
                    cand = (mfe - trail_dist_r * risk) if side > 0 else (mfe + trail_dist_r * risk)
                    if trail_lock > 0.0:
                        lockc = entry + (trail_lock * (mfe - entry)) * side
                        if side > 0:
                            if lockc > cand: cand = lockc
                        else:
                            if lockc < cand: cand = lockc
                    if side > 0:
                        if cand > cur_sl: cur_sl = cand
                    else:
                        if cand < cur_sl: cur_sl = cand
        # SL / TP
        if side > 0:
            if b <= cur_sl:
                return i, cur_sl - slip_exit, 0, mfe, mae, nights
            if use_tp and b >= cur_tp:
                return i, cur_tp, 1, mfe, mae, nights
        else:
            if a >= cur_sl:
                return i, cur_sl + slip_exit, 0, mfe, mae, nights
            if use_tp and a <= cur_tp:
                return i, cur_tp, 1, mfe, mae, nights
    return -1, 0.0, -1, mfe, mae, nights


@njit(cache=True)
def sim_batch(entry_ts, side, sl, tp, exit_ts, max_hold_ms,
              be_on, be_r, be_lock, trail_on, trail_start_r, trail_dist_r, trail_lock, clear_tp_on_trail,
              ts, bid, ask, m5_open, m5_hi, m5_lo,
              slip_entry, slip_exit, comm_rt, swap_night, extra_spread,
              trig, expire_ts, ord_kind, mgmt_tick, m5_exit_flag, limit_buf, triple_swap, dst):
    n = len(entry_ts)
    out = np.zeros((n, 10), dtype=np.float64)
    # cols: entry_idx, entry_px, exit_ts, exit_px, reason, risk, pnl, mfe_r, mae_r, nights
    nt = len(ts)
    for k in range(n):
        sd = side[k]
        i0 = np.searchsorted(ts, np.int64(entry_ts[k]), side='left')
        entry = 0.0
        if trig[k] > 0.0:
            # pending order (kind 1 stop, kind 2 limit), active within expire_ts and before exit_ts
            found = -1
            j = i0
            lim = nt
            if exit_ts[k] > 0 and exit_ts[k] < ts[nt - 1]:
                lim = np.searchsorted(ts, np.int64(exit_ts[k]), side='left')
            if expire_ts[k] > 0 and expire_ts[k] < ts[nt - 1]:
                e = np.searchsorted(ts, np.int64(expire_ts[k]), side='right')
                if e < lim:
                    lim = e
            if ord_kind[k] < 1.5:
                # stop order
                while j < lim:
                    if sd > 0:
                        if ask[j] >= trig[k]:
                            entry = (trig[k] if trig[k] > ask[j] else ask[j]) + slip_entry
                            found = j
                            break
                    else:
                        if bid[j] <= trig[k]:
                            entry = (trig[k] if trig[k] < bid[j] else bid[j]) - slip_entry
                            found = j
                            break
                    j += 1
            else:
                # conservative limit fill: price must trade strictly through the limit by limit_buf;
                # fill is booked at the limit price (no better-price improvement)
                while j < lim:
                    if sd > 0:
                        if ask[j] <= trig[k] - limit_buf[k]:
                            entry = trig[k]
                            found = j
                            break
                    else:
                        if bid[j] >= trig[k] + limit_buf[k]:
                            entry = trig[k]
                            found = j
                            break
                    j += 1
            if found < 0:
                out[k, 4] = -1
                continue
            i0 = found
        else:
            if i0 >= nt:
                out[k, 4] = -1
                continue
        if entry <= 0.0:
            # market entry at first tick at/after entry_ts
            if sd > 0:
                entry = ask[i0] + slip_entry
            else:
                entry = bid[i0] - slip_entry
        risk = (entry - sl[k]) if sd > 0 else (sl[k] - entry)
        if risk <= 0.0:
            out[k, 4] = -1
            continue
        ei, ex, rsn, mfe, mae, nights = _sim_one_full(
            i0, sd, sl[k], tp[k], exit_ts[k], max_hold_ms[k], ts[i0],
            be_on[k] > 0.5, be_r[k], be_lock[k], trail_on[k] > 0.5, trail_start_r[k], trail_dist_r[k], trail_lock[k], clear_tp_on_trail[k] > 0.5,
            mgmt_tick[k],
            ts, bid, ask, m5_open, m5_hi, m5_lo, slip_entry, slip_exit, comm_rt, swap_night, entry, m5_exit_flag, triple_swap, dst)
        if ei < 0:
            out[k, 4] = -1
            continue
        comm = comm_rt
        sw = swap_night * nights
        gross = (ex - entry) * sd
        pnl = gross - comm - sw - extra_spread
        out[k, 0] = i0
        out[k, 1] = entry
        out[k, 2] = ts[ei]
        out[k, 3] = ex
        out[k, 4] = rsn
        out[k, 5] = risk
        out[k, 6] = pnl
        out[k, 7] = (mfe - entry) * sd / risk
        out[k, 8] = (mae - entry) * sd / risk
        out[k, 9] = nights
    return out


# ---------------------------------------------------------------- M5 arrays / runner
_M5_CACHE = {}


def get_m5(symbol):
    if symbol not in _M5_CACHE:
        b = load_bars(symbol, "M5")
        _M5_CACHE[symbol] = (b["ts"].astype(np.int64), b["h"].astype(np.float32), b["l"].astype(np.float32))
    return _M5_CACHE[symbol]


_META_DTYPE = np.dtype([
    ("entry_ts", "i8"), ("side", "i1"), ("sl", "f8"), ("tp", "f8"),
    ("exit_ts", "i8"), ("max_hold_ms", "i8"),
    ("be_on", "f8"), ("be_r", "f8"), ("trail_on", "f8"), ("trail_start_r", "f8"),
    ("trail_dist_r", "f8"), ("clear_tp_on_trail", "f8"),
])


def make_events(single, multi=None):
    """Build event arrays from dict(single arrays) + optional list of multi-event dicts for combos."""
    if multi is not None and len(multi) > 0:
        arrs = [single] + list(multi)
    else:
        arrs = [single]
    out = {}
    for k in ["entry_ts", "side", "sl", "tp", "ref", "exit_ts", "max_hold_ms",
              "be_on", "be_r", "trail_on", "trail_start_r", "trail_dist_r", "clear_tp_on_trail"]:
        out[k] = np.concatenate([np.asarray(a[k]) for a in arrs]) if len(arrs) > 1 else np.asarray(single[k])
    return out


def simulate_events(ev, symbol="XAUUSD", cost=None, use_year_cache=False):
    """Simulate events chronologically across ticks. Returns list of trade dicts."""
    c = dict(DEFAULT_COST)
    if cost:
        c.update(cost)
    order = np.argsort(ev["entry_ts"], kind="stable")
    _raw_flag = ev.get("m5_exit_flag", None)
    E = {k: np.asarray(v)[order] for k, v in ev.items() if k != "m5_exit_flag"}
    n = len(E["entry_ts"])
    if n == 0:
        return []
    m5o, m5h, m5l = get_m5(symbol)
    m5_exit_flag = np.asarray(_raw_flag, dtype=np.float64) if _raw_flag is not None else np.zeros(0, dtype=np.float64)
    res = np.zeros((n, 10))
    years = np.array([t // 1000 for t in E["entry_ts"]])  # placeholder
    import datetime as _dt
    entry_years = np.array([_dt.datetime.fromtimestamp(t / 1000, _dt.timezone.utc).year for t in E["entry_ts"]])
    for yr in np.unique(entry_years):
        idx = np.flatnonzero(entry_years == yr)
        tk = load_ticks(symbol, int(yr))
        if tk is None:
            continue
        # include a cushion of next year ticks for trades that hold over new year
        if yr >= 2026:
            pass
        ts, bid, ask = tk["ts"], tk["bid"], tk["ask"]
        sub = {}
        for k in ["entry_ts", "side", "sl", "tp", "exit_ts", "max_hold_ms", "be_on", "be_r",
                  "trail_on", "trail_start_r", "trail_dist_r", "clear_tp_on_trail"]:
            sub[k] = E[k][idx].astype(np.float64)
        sub["side"] = E["side"][idx].astype(np.int8)
        trig_arr = np.asarray(E.get("trig", np.zeros(n)), dtype=np.float64)[idx]
        exp_arr = np.asarray(E.get("expire_ts", np.zeros(n)), dtype=np.int64)[idx]
        ok_arr = np.asarray(E.get("ord_kind", np.zeros(n)), dtype=np.int8)[idx]
        mt_arr = np.asarray(E.get("mgmt_tick", np.zeros(n)), dtype=np.int8)[idx]
        tl_arr = np.asarray(E.get("trail_lock", np.zeros(n)), dtype=np.float64)[idx]
        bl_arr = np.asarray(E.get("be_lock_r", np.zeros(n)), dtype=np.float64)[idx]
        lb_arr = np.asarray(E.get("limit_buf", np.full(n, c.get("limit_buf", 0.0))), dtype=np.float64)[idx]
        r = sim_batch(sub["entry_ts"].astype(np.int64), sub["side"], sub["sl"].astype(np.float64), sub["tp"].astype(np.float64),
                      sub["exit_ts"].astype(np.int64), sub["max_hold_ms"].astype(np.int64),
                      sub["be_on"], sub["be_r"], bl_arr, sub["trail_on"], sub["trail_start_r"], sub["trail_dist_r"], tl_arr, sub["clear_tp_on_trail"],
                      ts, bid, ask, m5o, m5h, m5l,
                      c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
                      c.get("extra_spread", 0.0), trig_arr, exp_arr, ok_arr, mt_arr, m5_exit_flag,
                      lb_arr, float(c.get("triple_swap", 0.0)), _dst_table())
        res[idx] = r
    trades = []
    for k in range(n):
        if res[k, 4] < 0:
            continue
        trades.append(dict(
            idx=int(order[k]), entry_ts=int(E["entry_ts"][k]), exit_ts=int(res[k, 2]),
            side=int(E["side"][k]), entry=float(res[k, 1]), exit=float(res[k, 3]),
            reason=int(res[k, 4]), risk=float(res[k, 5]), pnl=float(res[k, 6]),
            R=float(res[k, 6] / res[k, 5]) if res[k, 5] > 0 else 0.0,
            mfe_r=float(res[k, 7]), mae_r=float(res[k, 8]), nights=int(res[k, 9]),
            sl=float(E["sl"][k]), tp=float(E["tp"][k]),
        ))
    return trades


def simulate_pair(ev, symbol="XAUUSD", cost=None):
    """Return per-event outcome arrays for original and direction-flipped (mirrored around ref) events.
    R values are 0.0 for events that could not be entered (skip)."""
    n = len(ev["entry_ts"])
    R0 = np.zeros(n)
    R1 = np.zeros(n)
    t0 = simulate_events(ev, symbol, cost)
    for t in t0:
        R0[t["idx"]] = t["R"]
    ref = np.asarray(ev["ref"], dtype=np.float64)
    evm = {k: np.array(v, copy=True) for k, v in ev.items()}
    evm["side"] = -np.asarray(ev["side"])
    evm["sl"] = 2.0 * ref - np.asarray(ev["sl"])
    evm["tp"] = 2.0 * ref - np.asarray(ev["tp"])
    t1 = simulate_events(evm, symbol, cost)
    for t in t1:
        R1[t["idx"]] = t["R"]
    return R0, R1


# ---------------------------------------------------------------- metrics
REASON = {0: "SL", 1: "TP", 2: "TIME", 3: "SESSION", 4: "TRAIL", -1: "SKIP"}


def metrics(trades, risk_pct=1.0, days=None):
    """Portfolio stats. risk_pct: fixed fractional risk per trade for compounding DD."""
    if not trades:
        return dict(n=0, wr=0, pf=0, exp_r=0, net_r=0, max_dd_pct=0, max_cl=0, final_eq_mult=1.0, avg_win_r=0, avg_loss_r=0)
    R = np.array([t["R"] for t in trades])
    wins = R[R > 0]
    losses = R[R <= 0]
    wr = len(wins) / len(R)
    gp = wins.sum()
    gl = -losses.sum()
    pf = gp / gl if gl > 0 else float("inf")
    exp_r = R.mean()
    # consecutive losses
    cl = cur = 0
    for r in R:
        if r <= 0:
            cur += 1
            cl = max(cl, cur)
        else:
            cur = 0
    # compounding equity at risk_pct of equity per trade (R unit = risk_pct% of equity)
    eq = 1.0
    peak = 1.0
    dd = 0.0
    for r in R:
        eq *= (1.0 + (risk_pct / 100.0) * r)
        if eq > peak:
            peak = eq
        d = (peak - eq) / peak * 100.0
        if d > dd:
            dd = d
    # max drawdown in R units
    cum = np.cumsum(R)
    pk = np.maximum.accumulate(np.concatenate(([0.0], cum)))
    dd_r = float(np.max(pk[1:] - cum)) if len(cum) else 0.0
    out = dict(n=len(R), wr=wr, pf=float(pf), exp_r=float(exp_r), net_r=float(R.sum()),
               max_dd_pct=float(dd), max_dd_r=dd_r, max_cl=int(cl),
               final_eq_mult=float(eq), avg_win_r=float(wins.mean()) if len(wins) else 0.0,
               avg_loss_r=float(losses.mean()) if len(losses) else 0.0,
               avg_trade_dur_min=float(np.mean([(t["exit_ts"] - t["entry_ts"]) / 60000.0 for t in trades])),
               nights=float(np.mean([t["nights"] for t in trades])))
    if days and days > 0:
        out["trades_per_day"] = len(R) / days
    return out


def parse_dt(s):
    import datetime as dt
    return int(dt.datetime.fromisoformat(s).replace(tzinfo=dt.timezone.utc).timestamp() * 1000)
