"""Phase 5 Task 1: ATR-normalized Gold Beaver UBS (H1/M30 unbroken pivot stop orders), tick-exact.

Hypothesis: original UBS hardcoded $ SL=3, TP=10, trail=0.8, gap=20, offset=2/1. Normalizing all
distances by previous-closed D1 ATR tests whether the edge is scale-invariant across 2021-2026 or
only exists when ATR >> spread.

Rules replicated from p4_forensic_beaver.py (validated against GoldBeaverStrategy.mqh):
 - H1 grp0 offset 2.0, H1 grp1 offset 1.0, M30 grp2 offset 1.0 (generalised to off_frac*ATR_D1).
 - unbroken pivot (pivot_series) -> pending stop at pivot-high-offset / pivot-low+offset,
   gap condition pivot vs live bid >= gap_frac*ATR_D1, pending expiry 738000s, one pos per group.
 - fill at stop or gap price + slip; SL/TP/trail distances = frac*ATR_D1 at pending creation;
   trailing after profit>=trail_start -> SL=price-trail_dist (ratchet); swap nights + triple swap.
All costs (spread embedded in bid/ask, extra_spread stress, commission, swap) included.
"""
import os, sys, time, pickle
import numpy as np
from numba import njit, prange
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
_P4 = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "phase4", "scripts")
sys.path.insert(0, _P4)
from p4lib import L, DAY, HOUR, M5, COST, load_m5, metrics_p4, fmt_p4, drop_top5
import p4_forensic_beaver as B
from p3lib import resample_m5
from simlib import load_bars, load_ticks, _dst_table

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
DATA5 = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase5")
os.makedirs(RES, exist_ok=True); os.makedirs(DATA5, exist_ok=True)

TICK = {"XAUUSD": 0.01, "XAGUSD": 0.001, "BTCUSD": 0.01, "USTEC": 0.01, "US500": 0.01,
        "US30": 0.1, "EURUSD": 0.00001, "USDJPY": 0.001, "GBPUSD": 0.00001}
# original offsets scaled to 2026 ATR ratios (XAU ATR_D1 ~90: 2/90=0.0222, 1/90=0.0111)
OFF_FRAC = (2.0 / 90.0, 1.0 / 90.0, 1.0 / 90.0)

Y2021 = 1609459200000
YEARS = {y: (int(__import__("datetime").datetime(y, 1, 1).timestamp() * 1000),
             int(__import__("datetime").datetime(y + 1, 1, 1).timestamp() * 1000)) for y in range(2021, 2027)}


def d1_atr(m5, n=14):
    """ATR14 of previous CLOSED UTC D1 bars at each M5 timestamp (no lookahead)."""
    d1 = resample_m5(m5, 1440)
    t = d1["ts"].astype(np.int64); h = d1["h"].astype(float); l = d1["l"].astype(float); c = d1["c"].astype(float)
    pc = np.concatenate(([c[0]], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    atr = np.full(len(t), np.nan)
    cs = np.concatenate(([0.0], np.cumsum(tr)))
    for i in range(n, len(t)):
        atr[i] = (cs[i + 1] - cs[i + 1 - n]) / n
    # causal trailing 250d median for ratio gate
    med = np.full(len(t), np.nan)
    for i in range(1, len(t)):
        w = atr[max(0, i - 250):i]
        w = w[np.isfinite(w)]
        if len(w) > 0:
            med[i] = np.median(w)
    ts = m5["ts"].astype(np.int64)
    j = np.searchsorted(t + DAY, ts, side="right") - 1
    out = np.zeros(len(ts)); out_med = np.ones(len(ts))
    ok = j >= 0
    out[ok] = np.nan_to_num(atr[j[ok]], nan=0.0)
    m = med[j[ok]]
    # causal fallback: unknown median history -> ratio 1 (no gate effect), never global future stat
    out_med[ok] = np.where(np.isfinite(m) & (m > 0), m, out[ok])
    return out, out_med


def atr15_map(m5, n=14):
    b = resample_m5(m5, 15)
    t = b["ts"].astype(np.int64); h = b["h"].astype(float); l = b["l"].astype(float); c = b["c"].astype(float)
    pc = np.concatenate(([c[0]], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    cs = np.concatenate(([0.0], np.cumsum(tr)))
    atr = np.full(len(t), np.nan)
    for i in range(n, len(t)):
        atr[i] = (cs[i + 1] - cs[i + 1 - n]) / n
    j = np.searchsorted(t + 15 * 60000, m5["ts"], side="right") - 1
    out = np.zeros(len(m5["ts"]))
    ok = j >= 0
    out[ok] = np.nan_to_num(atr[j[ok]], nan=0.0)
    return out


def scan_base(symbol, tf, maxBars):
    m5 = load_m5(symbol)
    ts5 = m5["ts"].astype(np.int64)
    if tf == "H1":
        try:
            hb = load_bars(symbol, "H1")
            if len(hb["ts"]) < 100: raise FileNotFoundError
            hts = hb["ts"].astype(np.int64); hh = hb["h"].astype(float); hl = hb["l"].astype(float)
        except Exception:
            b = resample_m5(m5, 60); hts = b["ts"].astype(np.int64); hh = b["h"].astype(float); hl = b["l"].astype(float)
        T = HOUR
    else:
        try:
            hb = load_bars(symbol, "M30")
            if len(hb["ts"]) < 100: raise FileNotFoundError
            hts = hb["ts"].astype(np.int64); hh = hb["h"].astype(float); hl = hb["l"].astype(float)
        except Exception:
            b = resample_m5(m5, 30); hts = b["ts"].astype(np.int64); hh = b["h"].astype(float); hl = b["l"].astype(float)
        T = 30 * 60000
    phi, plo = B.pivot_series(hts, hh, hl, maxBars)
    close_ts = hts + T
    j = np.searchsorted(close_ts, ts5, side="right") - 1
    ph = np.where(j >= 0, phi[np.maximum(j, 0)], -1.0)
    pl = np.where(j >= 0, plo[np.maximum(j, 0)], -1.0)
    # ATR arrays mapped to M5 bars, then indexed by scan timestamp (same m5 ts grid)
    a_d1, a_med = d1_atr(m5); a15 = atr15_map(m5)
    return dict(ts=ts5, phi=ph.astype(np.float64), plo=pl.astype(np.float64),
                atr=a_d1.astype(np.float64), atrmed=a_med.astype(np.float64), a15=a15.astype(np.float64),
                spread=m5["avg_spread"].astype(np.float64))


@njit(cache=True)
def _roundtick(x, tick):
    return np.floor(x / tick + 0.5) * tick


@njit(cache=True)
def _sim_cfg_year(ts, bid, ask,
                  s1_ts, s1_phi, s1_plo, s1_atr, s1_med, s1_a15,
                  s2_ts, s2_phi, s2_plo, s2_atr, s2_med, s2_a15,
                  sl_f, tp_f, trs_f, trd_f, gap_f, off0, off1, off2,
                  expire_ms, slip_e, slip_x, comm, swap, extra_spread, dst, triple,
                  spread_cap, max_sr, min_atr, min_ratio, min_asr, tick,
                  year_lo, year_hi, max_tr):
    out = np.zeros((max_tr, 11), dtype=np.float64)
    nt = 0
    # per-group state arrays: g0/g1 H1, g2 M30
    pb = np.full(3, -1.0); ps = np.full(3, -1.0)
    pb_ts = np.zeros(3, dtype=np.int64); ps_ts = np.zeros(3, dtype=np.int64)
    pb_atr = np.zeros(3); ps_atr = np.zeros(3)
    pos = np.zeros(3, dtype=np.int64)  # 0, +1, -1
    entry = np.zeros(3); sl = np.zeros(3); tp = np.zeros(3)
    tstart = np.zeros(3); tdist = np.zeros(3); risk = np.zeros(3)
    atr_fill = np.zeros(3); spread_fill = np.zeros(3)
    ets_g = np.zeros(3, dtype=np.int64)
    nights = np.zeros(3, dtype=np.int64)
    sw_day = np.zeros(3, dtype=np.int64)
    n = len(ts); n1 = len(s1_ts); n2 = len(s2_ts)
    s1 = 0; s2 = 0
    for i in range(n):
        t = ts[i]
        b = float(bid[i]); a = float(ask[i])
        # H1 scans -> groups 0,1
        while s1 < n1 and s1_ts[s1] <= t:
            st = s1_ts[s1]
            at = s1_atr[s1]
            for g in range(2):
                if pos[g] == 0:
                    ok = at > 0.0
                    if ok and min_atr > 0.0 and at < min_atr: ok = False
                    if ok and min_ratio > 0.0 and s1_med[s1] > 0.0 and at / s1_med[s1] < min_ratio: ok = False
                    if ok and min_asr > 0.0 and (a - b) > 1e-12 and at / (a - b) < min_asr: ok = False
                    if ok and spread_cap > 0.0 and (a - b) > spread_cap: ok = False
                    if ok and max_sr > 0.0 and (s1_a15[s1] <= 0.0 or (a - b) > max_sr * s1_a15[s1]): ok = False
                    if ok:
                        off = off0 if g == 0 else off1
                        ph = s1_phi[s1]
                        if ph > 0.0 and ph - b >= gap_f * at:
                            e = _roundtick(ph - off * at, tick)
                            if pb[g] < 0.0 or abs(pb[g] - e) >= 0.5 * tick:
                                if e > a:
                                    pb[g] = e; pb_ts[g] = st; pb_atr[g] = at
                                else:
                                    pb[g] = -1.0
                        pl = s1_plo[s1]
                        if pl > 0.0 and b - pl >= gap_f * at:
                            e = _roundtick(pl + off * at, tick)
                            if ps[g] < 0.0 or abs(ps[g] - e) >= 0.5 * tick:
                                if e < b:
                                    ps[g] = e; ps_ts[g] = st; ps_atr[g] = at
                                else:
                                    ps[g] = -1.0
                if pb[g] > 0.0 and st - pb_ts[g] >= expire_ms: pb[g] = -1.0
                if ps[g] > 0.0 and st - ps_ts[g] >= expire_ms: ps[g] = -1.0
            s1 += 1
        # M30 scans -> group 2
        while s2 < n2 and s2_ts[s2] <= t:
            st = s2_ts[s2]; at = s2_atr[s2]; g = 2
            if pos[g] == 0:
                ok = at > 0.0
                if ok and min_atr > 0.0 and at < min_atr: ok = False
                if ok and min_ratio > 0.0 and s2_med[s2] > 0.0 and at / s2_med[s2] < min_ratio: ok = False
                if ok and min_asr > 0.0 and (a - b) > 1e-12 and at / (a - b) < min_asr: ok = False
                if ok and spread_cap > 0.0 and (a - b) > spread_cap: ok = False
                if ok and max_sr > 0.0 and (s2_a15[s2] <= 0.0 or (a - b) > max_sr * s2_a15[s2]): ok = False
                if ok:
                    off = off2
                    ph = s2_phi[s2]
                    if ph > 0.0 and ph - b >= gap_f * at:
                        e = _roundtick(ph - off * at, tick)
                        if pb[g] < 0.0 or abs(pb[g] - e) >= 0.5 * tick:
                            if e > a:
                                pb[g] = e; pb_ts[g] = st; pb_atr[g] = at
                            else:
                                pb[g] = -1.0
                    pl = s2_plo[s2]
                    if pl > 0.0 and b - pl >= gap_f * at:
                        e = _roundtick(pl + off * at, tick)
                        if ps[g] < 0.0 or abs(ps[g] - e) >= 0.5 * tick:
                            if e < b:
                                ps[g] = e; ps_ts[g] = st; ps_atr[g] = at
                            else:
                                ps[g] = -1.0
            if pb[g] > 0.0 and st - pb_ts[g] >= expire_ms: pb[g] = -1.0
            if ps[g] > 0.0 and st - ps_ts[g] >= expire_ms: ps[g] = -1.0
            s2 += 1
        # fills and management per group
        for g in range(3):
            if pos[g] == 0:
                if pb[g] > 0.0 and a >= pb[g]:
                    if pb[g] > a: px = pb[g]
                    else: px = a
                    entry[g] = px + slip_e
                    pos[g] = 1
                    atf = pb_atr[g]
                    risk[g] = sl_f * atf
                    sl[g] = entry[g] - risk[g]
                    tp[g] = entry[g] + tp_f * atf
                    tstart[g] = trs_f * atf; tdist[g] = trd_f * atf
                    ets_g[g] = t; nights[g] = 0; sw_day[g] = t // 86400000
                    atr_fill[g] = atf; spread_fill[g] = a - b
                    pb[g] = -1.0; ps[g] = -1.0
                elif ps[g] > 0.0 and b <= ps[g]:
                    if ps[g] < b: px = ps[g]
                    else: px = b
                    entry[g] = px - slip_e
                    pos[g] = -1
                    atf = ps_atr[g]
                    risk[g] = sl_f * atf
                    sl[g] = entry[g] + risk[g]
                    tp[g] = entry[g] - tp_f * atf
                    tstart[g] = trs_f * atf; tdist[g] = trd_f * atf
                    ets_g[g] = t; nights[g] = 0; sw_day[g] = t // 86400000
                    atr_fill[g] = atf; spread_fill[g] = a - b
                    pb[g] = -1.0; ps[g] = -1.0
            if pos[g] != 0:
                sd = pos[g]
                # swap rollover nights
                hsw = 21 if dst[sw_day[g]] > 0 else 22
                lastb = sw_day[g] * 86400000 + hsw * 3600000
                while t >= lastb:
                    if triple > 0.5 and ((sw_day[g] + 3) % 7) == 2:
                        nights[g] += 3
                    else:
                        nights[g] += 1
                    sw_day[g] += 1
                    hsw = 21 if dst[sw_day[g]] > 0 else 22
                    lastb = sw_day[g] * 86400000 + hsw * 3600000
                exit_px = 0.0; reason = -1
                if sd > 0:
                    if b <= sl[g]:
                        exit_px = sl[g] - slip_x; reason = 0
                    elif b >= tp[g]:
                        exit_px = tp[g]; reason = 1
                    else:
                        profit = b - entry[g]
                        if profit >= tstart[g] - 1e-9:
                            cand = b - tdist[g]
                            if cand > sl[g] + 0.4 * tick: sl[g] = cand
                else:
                    if a >= sl[g]:
                        exit_px = sl[g] + slip_x; reason = 0
                    elif a <= tp[g]:
                        exit_px = tp[g]; reason = 1
                    else:
                        profit = entry[g] - a
                        if profit >= tstart[g] - 1e-9:
                            cand = a + tdist[g]
                            if cand < sl[g] - 0.4 * tick: sl[g] = cand
                if reason >= 0:
                    # only record trades entered inside this calendar year (dedupe cross-year)
                    if ets_g[g] >= year_lo and ets_g[g] < year_hi and nt < max_tr:
                        gross = (exit_px - entry[g]) * sd
                        net = gross - comm - swap * nights[g] - extra_spread
                        out[nt, 0] = ets_g[g]; out[nt, 1] = t; out[nt, 2] = sd
                        out[nt, 3] = entry[g]; out[nt, 4] = exit_px; out[nt, 5] = reason
                        out[nt, 6] = net / risk[g]; out[nt, 7] = nights[g]; out[nt, 8] = g
                        out[nt, 9] = atr_fill[g]; out[nt, 10] = spread_fill[g]
                        nt += 1
                    pos[g] = 0
    return out[:nt]


@njit(parallel=True, cache=True)
def _sim_all_cfg_year(ts, bid, ask,
                      s1_ts, s1_phi, s1_plo, s1_atr, s1_med, s1_a15,
                      s2_ts, s2_phi, s2_plo, s2_atr, s2_med, s2_a15,
                      cfg, off0, off1, off2,
                      expire_ms, slip_e, slip_x, comm, swap, extra_spread, dst, triple,
                      spread_cap, max_sr, min_atr, min_ratio, min_asr, tick,
                      year_lo, year_hi, max_tr):
    nc = cfg.shape[0]
    out = np.zeros((nc, max_tr, 11), dtype=np.float64)
    cnt = np.zeros(nc, dtype=np.int64)
    for c in prange(nc):
        r = _sim_cfg_year(ts, bid, ask,
                          s1_ts, s1_phi, s1_plo, s1_atr, s1_med, s1_a15,
                          s2_ts, s2_phi, s2_plo, s2_atr, s2_med, s2_a15,
                          cfg[c, 0], cfg[c, 1], cfg[c, 2], cfg[c, 3], cfg[c, 4], off0, off1, off2,
                          expire_ms, slip_e, slip_x, comm, swap, extra_spread, dst, triple,
                          spread_cap, max_sr, min_atr, min_ratio, min_asr, tick,
                          year_lo, year_hi, max_tr)
        m = len(r); cnt[c] = m
        for k in range(m):
            for j in range(11):
                out[c, k, j] = r[k, j]
    return out, cnt


def _year_ticks(symbol, yr):
    tk = load_ticks(symbol, yr)
    if tk is None: return None
    ts = np.ascontiguousarray(tk["ts"], dtype=np.int64)
    bid = np.ascontiguousarray(tk["bid"], dtype=np.float32)
    ask = np.ascontiguousarray(tk["ask"], dtype=np.float32)
    return ts, bid, ask


def run_configs(symbol, configs, cost=None, spread_cap=0.0, max_sr=0.0, min_atr=0.0, min_ratio=0.0, min_asr=0.0,
                slots=None, verbose=True, scans=None):
    """configs: list of (sl_f,tp_f,trail_start_f,trail_dist_f,gap_f).
    slots: optional (off0,off1,off2) override. Returns list (per config) of trade dicts."""
    if slots is None: slots = OFF_FRAC
    if scans is None:
        sc1 = scan_base(symbol, "H1", 50)
        sc2 = scan_base(symbol, "M30", 100)
    else:
        sc1, sc2 = scans
    cfg = np.array(configs, dtype=np.float64)
    nc = len(cfg)
    c0 = dict(COST[symbol]); c0.update(cost or {})
    tick = TICK[symbol]
    dst = _dst_table()
    trades = [[] for _ in range(nc)]
    t0 = time.time()
    for yr in range(2021, 2027):
        tk = _year_ticks(symbol, yr)
        if tk is None: continue
        ts, bid, ask = tk
        ylo, yhi = YEARS[yr]
        # scan lookback margin: enough for pending expiry
        keep1 = (sc1["ts"] >= ylo - 738000000 - 600000) & (sc1["ts"] <= ts[-1])
        keep2 = (sc2["ts"] >= ylo - 738000000 - 600000) & (sc2["ts"] <= ts[-1])
        out, cnt = _sim_all_cfg_year(
            ts, bid, ask,
            sc1["ts"][keep1], sc1["phi"][keep1], sc1["plo"][keep1], sc1["atr"][keep1], sc1["atrmed"][keep1], sc1["a15"][keep1],
            sc2["ts"][keep2], sc2["phi"][keep2], sc2["plo"][keep2], sc2["atr"][keep2], sc2["atrmed"][keep2], sc2["a15"][keep2],
            cfg, float(slots[0]), float(slots[1]), float(slots[2]),
            738000000.0, c0["slip_entry"], c0["slip_exit"], c0["comm_round_turn"], c0["swap_night"],
            c0.get("extra_spread", 0.0), dst, float(c0.get("triple_swap", 1)),
            float(spread_cap), float(max_sr), float(min_atr), float(min_ratio), float(min_asr), float(tick),
            float(ylo), float(yhi), 12000)
        for c in range(nc):
            for k in range(int(cnt[c])):
                r = out[c, k]
                trades[c].append(dict(entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]), entry=float(r[3]),
                                      exit=float(r[4]), reason=int(r[5]), R=float(r[6]), nights=float(r[7]),
                                      grp=int(r[8]), symbol=symbol, cfg=c, atr=float(r[9]), spread0=float(r[10])))
        if verbose:
            print(f"[{symbol} {yr}] ticks={len(ts)//1000000}M cfg={nc} elapsed={time.time()-t0:.1f}s", flush=True)
    return trades


def fixed_configs_xau():
    """Original UBS constants expressed at 2026-like ATR ratios for baseline cross-check."""
    # fixed constants run separately in p4; here not needed
    pass


GRID = []
for sl in (0.03, 0.05, 0.08):
    for tp in (0.10, 0.15, 0.25):
        for tr in (0.01, 0.02):
            for gap in (0.20, 0.30, 0.40):
                GRID.append((sl, tp, tr, tr, gap))

GRID_EXT = []
for sl in (0.03, 0.05, 0.08, 0.12, 0.18):
    for tp in (0.10, 0.20, 0.35, 0.55):
        for tr in (0.01, 0.02, 0.04):
            for gap in (0.20, 0.30, 0.50):
                GRID_EXT.append((sl, tp, tr, tr, gap))


def cfg_label(c):
    return f"sl{c[0]:.2f}_tp{c[1]:.2f}_tr{c[2]:.2f}_g{c[4]:.2f}"


def _ann_summary(name, tr):
    m = metrics_p4(tr)
    # fixed 6-year annual for comparability
    net = sum(t["R"] for t in tr)
    ann = net / 6.0
    cal = ann / m["maxdd_r"] if m["maxdd_r"] > 0 else 0.0
    ys = " ".join(f"{y}:{m['years'].get(y,{}).get('net_r',0.0):+.0f}" for y in range(2021, 2027))
    return (f"{name:34s} n={len(tr):4d} net={net:+7.1f} Ann6={ann:+6.1f} DD={m['maxdd_r']:5.1f} Cal={cal:4.2f} "
            f"tpd={len(tr)/2191.5:.2f} PosM={m['pos_months_pct']:3.0f}% WstM={m['worst_month_r']:+5.1f} CL={m['max_cl']:2d} | {ys}")


def screen_symbol(symbol, grid=None, cost=None, tag="grid", parallel_note=True):
    grid = grid or GRID
    out = []
    out.append(f"== {symbol} ATR-UBS screen ({len(grid)} configs; prev-D1 ATR14; no spread gate) ==")
    trades = run_configs(symbol, grid, cost=cost)
    rows = []
    for i, tr in enumerate(trades):
        m = metrics_p4(tr)
        net = sum(t["R"] for t in tr); ann = net / 6.0
        dd = m["maxdd_r"]; cal = ann / dd if dd > 0 else 0.0
        yrs = [m["years"].get(y, {}).get("net_r", 0.0) for y in range(2021, 2027)]
        pos_years = sum(1 for v in yrs if v > 0)
        rows.append((i, tr, net, ann, dd, cal, m, pos_years))
        out.append(_ann_summary(cfg_label(grid[i]), tr))
    # sort by netR
    out.append("-- top 10 by netR --")
    for r in sorted(rows, key=lambda x: -x[2])[:10]:
        out.append(_ann_summary(cfg_label(grid[r[0]]), r[1]))
    out.append("-- plateau (positive net, >=4 positive years, sorted by Calmar) --")
    plat = [r for r in rows if r[2] > 0 and r[7] >= 4]
    for r in sorted(plat, key=lambda x: -x[5])[:15]:
        out.append(_ann_summary(cfg_label(grid[r[0]]), r[1]))
    txt = "\n".join(out) + "\n"
    open(os.path.join(RES, f"ubs_atr_{tag}_{symbol}.txt"), "w", encoding="utf-8").write(txt)
    with open(os.path.join(DATA5, f"ubs_atr_{tag}_{symbol}.pkl"), "wb") as f:
        pickle.dump(dict(grid=grid, trades=trades), f)
    print(txt[-4000:])
    return rows, trades


def validate_fixed_baseline():
    """Same simulator with constant ATR=100 reproduces original fixed-dollar UBS rule set."""
    s = "XAUUSD"
    sc1 = scan_base(s, "H1", 50); sc2 = scan_base(s, "M30", 100)
    for sc in (sc1, sc2):
        sc["atr"] = np.full(len(sc["ts"]), 100.0)
        sc["atrmed"] = np.full(len(sc["ts"]), 100.0)
        sc["a15"] = np.full(len(sc["ts"]), 100.0)
    cfg = [(0.03, 0.10, 0.008, 0.008, 0.20)]
    tr = run_configs(s, cfg, spread_cap=0.30, slots=(0.02, 0.01, 0.01), scans=(sc1, sc2))[0]
    m = metrics_p4(tr)
    line = fmt_p4("VALIDATE fixed-UBS const-ATR", tr) + f" drop5={drop_top5(tr)[1]:+.1f}R"
    print(line)
    open(os.path.join(RES, "ubs_atr_validate_baseline.txt"), "w", encoding="utf-8").write(line + "\n")
    return tr


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "screen"
    if cmd == "validate":
        validate_fixed_baseline()
    elif cmd == "screen":
        syms = sys.argv[2:] or ["XAUUSD"]
        g = GRID
        for s in syms:
            screen_symbol(s, g)
    elif cmd == "ext":
        syms = sys.argv[2:] or ["XAUUSD"]
        for s in syms:
            screen_symbol(s, GRID_EXT, tag="ext")
    elif cmd == "quick":
        # small screen for runtime benchmark
        syms = sys.argv[2:] or ["XAUUSD"]
        gg = [(0.03, 0.10, 0.01, 0.01, 0.2), (0.05, 0.15, 0.02, 0.02, 0.3),
              (0.05, 0.25, 0.02, 0.02, 0.3), (0.08, 0.25, 0.01, 0.01, 0.4)]
        for s in syms:
            screen_symbol(s, gg, tag="quick")
