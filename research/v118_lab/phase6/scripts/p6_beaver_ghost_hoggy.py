"""Phase 6 Task 1B-2: Full Tick-Exact Audit of Gold Beaver G-Host (8 slots) & ATR Upgrades for G-Host + Hoggy.

- Faithful G-Host Mode 33 (all 8 H1 strict swing pivot slots with history memory, Base + Stress 2x)
- G-Host ATR-Normalized Anti-Slippage Upgrade (SL 0.25-0.45*ATR_D1, TP 0.25-0.60*ATR_D1, trail >= 0.06*ATR_D1)
- Hoggy ATR-Normalized Anti-Slippage Upgrade (10 H1 pivot slots + 50% profit-lock trail widened by ATR_D1)
- Cross-Asset checks on USTEC, BTCUSD, XAGUSD.
"""
import os
import sys
import time
import pickle
import numpy as np
from numba import njit

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p6lib import (
    COST, TICK_SIZE, YEAR_BOUNDS, P6_RES, P6_DATA, DAY, HOUR, M5,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, stress_c,
    p6_metrics, fmt_p6, _dst_table, drop_top5,
)

# 8 G-Host slots: (isBuy, iA_older, iB_newer, iC_maxLook, scanSec, entryOff, slDist, tpDist, trStart, trDist, trStep, expHrs, tStart, tEnd)
GHOST_SLOTS = [
    (1, 10,  7, 100, 3600, 2.7, 3.00, 11.0, 0.70, 1.50, 0.70,    190.0,    0, 86400),
    (0, 10,  7, 100, 3600, 2.4, 8.25, 20.0, 0.70, 1.50, 0.40,    190.0,    0, 86400),
    (1, 14,  2,  50,  900, 4.5, 9.00, 25.0, 1.05, 1.50, 0.85,     12.0, 4500, 80100),
    (0, 10,  3,  50,  900, 2.3, 5.25, 13.0, 0.70, 1.10, 0.40,     12.0, 4500, 80100),
    (1,  7,  5, 200,  900, 3.9, 9.50, 25.0, 0.45, 1.35, 0.70, 100000.0,    0, 86400),
    (0,  7,  5, 200,  900, 2.5, 9.00, 13.0, 0.80, 1.20, 1.30, 100000.0,    0, 86400),
    (1, 24, 20, 200,  900, 2.7, 8.00, 11.0, 1.40, 1.30, 1.60, 100000.0,    0, 86400),
    (0, 20, 20, 200, 3600, 1.5, 9.00, 12.0, 1.90, 0.70, 0.70, 100000.0,    0, 86400),
]

HOGGY_SLOTS = [
    ( 1, 0.0006259, 20, 12, 136, 15, 900),
    ( 1, 0.0005007, 20, 18, 127, 20, 300),
    ( 1, 0.0005665, 25, 18, 221, 55, 900),
    ( 1, 0.0004576,  8, 18, 105, 30, 900),
    ( 1, 0.0005388, 20, 18, 135, 60, 900),
    (-1, 0.0006390, 20, 16, 169, 20, 300),
    (-1, 0.0005158, 25, 16, 111, 30, 900),
    (-1, 0.0005356, 10, 12, 260, 15, 900),
    (-1, 0.0006350, 20, 22, 169, 60, 900),
]


@njit(cache=True)
def precompute_h1_ghost_pivots(h1_ts, h1_h, h1_l, is_buy, iA, iB, iC):
    """For each H1 bar index `cur` (closed bars 0..cur), return newest unbroken strict pivot (val, piv_ts)."""
    n = len(h1_ts)
    is_piv = np.zeros(n, dtype=np.int8)
    for p in range(iA, n - iB):
        val = h1_h[p] if is_buy == 1 else h1_l[p]
        ok = True
        for k in range(1, iB + 1):
            w = h1_h[p + k] if is_buy == 1 else h1_l[p + k]
            if (is_buy == 1 and w >= val) or (is_buy == 0 and w <= val):
                ok = False; break
        if not ok: continue
        for k in range(1, iA + 1):
            w = h1_h[p - k] if is_buy == 1 else h1_l[p - k]
            if (is_buy == 1 and w >= val) or (is_buy == 0 and w <= val):
                ok = False; break
        if ok:
            is_piv[p] = 1
    out_val = np.full(n, -1.0, dtype=np.float64)
    out_bt = np.zeros(n, dtype=np.int64)
    for cur in range(iA + iB, n):
        # Scan b from iB+1 to iC (p = cur - b + 1 where cur is last closed bar)
        # Strict unbroken: all bars from p+1..cur must not break val
        run_ext = -1e18 if is_buy == 1 else 1e18
        for b in range(1, iC + 1):
            p = cur - b + 1
            if p < iA:
                break
            v = h1_h[p] if is_buy == 1 else h1_l[p]
            if b >= iB + 1 and is_piv[p] == 1:
                unbroken = (run_ext <= v + 1e-9) if is_buy == 1 else (run_ext >= v - 1e-9)
                if unbroken:
                    out_val[cur] = v
                    out_bt[cur] = h1_ts[p]
                    break
            if is_buy == 1:
                if v > run_ext: run_ext = v
            else:
                if v < run_ext: run_ext = v
    return out_val, out_bt


@njit(cache=True)
def _sim_ghost_slot_year(
    ts, bid, ask,
    scan_ts, piv_val, piv_bt, scan_atr,
    is_buy, mode_atr,
    entry_off, sl_d, tp_d, tr_start, tr_dist, tr_step,
    exp_ms, t_start, t_end,
    slip_e, slip_x, comm, swap, extra_spread, dst, triple,
    year_lo, year_hi, max_tr,
):
    out = np.zeros((max_tr, 10), dtype=np.float64)
    nt = 0
    sd = 1 if is_buy == 1 else -1

    pend_act = 0; pend_px = 0.0; pend_sl = 0.0; pend_tp = 0.0
    pend_exp = np.int64(0); pend_bt = np.int64(0); pend_atr = 0.0
    pos_act = 0; pos_ent = 0.0; pos_sl = 0.0; pos_tp = 0.0; pos_rsk = 0.0; pos_atr = 0.0
    pos_ets = np.int64(0); pos_ngt = np.int64(0); pos_swd = np.int64(0)
    last_used_bt = np.int64(0)

    n = len(ts); ns = len(scan_ts); si = 0
    for i in range(n):
        t = ts[i]; b = float(bid[i]); a = float(ask[i])
        while si < ns and scan_ts[si] <= t:
            st = scan_ts[si]
            tod = (st // 1000) % 86400
            in_win = (tod >= t_start) and (tod < t_end)
            if pend_act == 1 and ((not in_win) or st >= pend_exp):
                pend_act = 0
            if in_win and pos_act == 0:
                pv = piv_val[si]; bt = piv_bt[si]; at = scan_atr[si]
                if pv > 0.0 and bt != last_used_bt and (mode_atr == 0 or at > 0.0):
                    off = entry_off if mode_atr == 0 else (entry_off * at)
                    dist = (pv - b) if sd > 0 else (b - pv)
                    if dist >= off + 0.05:
                        epx = pv - sd * off
                        if (sd > 0 and epx > a) or (sd < 0 and epx < b):
                            if pend_act == 0 or abs(pend_px - epx) >= 0.01:
                                sld = sl_d if mode_atr == 0 else (sl_d * at)
                                tpd = tp_d if mode_atr == 0 else (tp_d * at)
                                pend_act = 1; pend_px = epx
                                pend_sl = epx - sd * sld; pend_tp = epx + sd * tpd
                                pend_exp = st + exp_ms; pend_bt = bt; pend_atr = at
            si += 1

        if pend_act == 1 and pos_act == 0:
            if t >= pend_exp:
                pend_act = 0
            else:
                trig = (a >= pend_px) if sd > 0 else (b <= pend_px)
                if trig:
                    px = ((pend_px if pend_px > a else a) + slip_e) if sd > 0 else ((pend_px if pend_px < b else b) - slip_e)
                    rk = (px - pend_sl) * sd
                    if rk > 0.0:
                        pos_act = 1; pos_ent = px; pos_sl = pend_sl; pos_tp = pend_tp
                        pos_rsk = rk; pos_atr = pend_atr; pos_ets = t
                        pos_ngt = 0; pos_swd = t // 86400000
                        last_used_bt = pend_bt
                    pend_act = 0

        if pos_act == 1:
            hsw = 21 if dst[pos_swd] > 0 else 22
            lastb = pos_swd * 86400000 + hsw * 3600000
            while t >= lastb:
                if triple > 0.5 and ((pos_swd + 3) % 7) == 2: pos_ngt += 3
                else: pos_ngt += 1
                pos_swd += 1
                hsw = 21 if dst[pos_swd] > 0 else 22
                lastb = pos_swd * 86400000 + hsw * 3600000

            exit_px = 0.0; reason = -1
            if sd > 0:
                if b <= pos_sl: exit_px = pos_sl - slip_x; reason = 0
                elif b >= pos_tp: exit_px = pos_tp; reason = 1
            else:
                if a >= pos_sl: exit_px = pos_sl + slip_x; reason = 0
                elif a <= pos_tp: exit_px = pos_tp; reason = 1

            if reason < 0:
                cur_px = b if sd > 0 else a
                prof = (cur_px - pos_ent) * sd
                ts_v = tr_start if mode_atr == 0 else (tr_start * pos_atr)
                td_v = tr_dist if mode_atr == 0 else (tr_dist * pos_atr)
                tp_s = tr_step if mode_atr == 0 else (tr_step * pos_atr)
                if prof >= ts_v - 1e-9:
                    cand = cur_px - sd * td_v
                    if (cand - pos_sl) * sd >= tp_s - 1e-9 and (cur_px - cand) * sd > 0.0:
                        pos_sl = cand

            if reason >= 0:
                if pos_ets >= year_lo and pos_ets < year_hi and nt < max_tr:
                    gross = (exit_px - pos_ent) * sd
                    net = gross - comm - swap * pos_ngt - extra_spread
                    out[nt, 0] = pos_ets; out[nt, 1] = t; out[nt, 2] = sd
                    out[nt, 3] = pos_ent; out[nt, 4] = exit_px; out[nt, 5] = reason
                    out[nt, 6] = net / pos_rsk; out[nt, 7] = pos_ngt
                    out[nt, 8] = pos_rsk; out[nt, 9] = pos_atr
                    nt += 1
                pos_act = 0
    return out[:nt]


def run_ghost_suite(symbol, mode_atr=0, atr_params=None, cost_mult=1.0, tick_cache=None):
    h1 = load_tf_bars(symbol, "H1")
    m5 = load_tf_bars(symbol, "M5")
    atr_ctx = d1_atr_causal(m5)
    h1_ts = h1["ts"].astype(np.int64)
    h1_h = h1["h"].astype(np.float64)
    h1_l = h1["l"].astype(np.float64)
    m5_ts = m5["ts"].astype(np.int64)
    c = stress_c(symbol, cost_mult) if cost_mult != 1.0 else dict(COST[symbol])
    dst = _dst_table()

    # Precompute pivot series per slot
    slot_data = []
    for s_idx, sl in enumerate(GHOST_SLOTS):
        is_buy, iA, iB, iC, scan_sec = sl[0], sl[1], sl[2], sl[3], sl[4]
        pv, pbt = precompute_h1_ghost_pivots(h1_ts, h1_h, h1_l, is_buy, iA, iB, iC)
        # Scan grid: H1 or M15
        if scan_sec == 3600:
            st = h1_ts
        else:
            m15 = load_tf_bars(symbol, "M15")
            st = m15["ts"].astype(np.int64)
        jh = np.searchsorted(h1_ts + HOUR, st, side="right") - 1
        ok = jh >= 0
        jj = np.maximum(jh, 0)
        s_pv = np.where(ok, pv[jj], -1.0)
        s_bt = np.where(ok, pbt[jj], 0)
        jm = np.clip(np.searchsorted(m5_ts, st, side="right") - 1, 0, len(m5_ts) - 1)
        s_atr = atr_ctx["atr"][jm]
        slot_data.append((s_idx, sl, st, s_pv, s_bt, s_atr))

    per_slot = [[] for _ in range(8)]
    for yr in range(2021, 2027):
        if tick_cache is not None and (symbol, yr) in tick_cache:
            ts, bid, ask = tick_cache[(symbol, yr)]
        else:
            tk = load_year_ticks_contig(symbol, yr)
            if tk is None: continue
            ts, bid, ask = tk
            if tick_cache is not None:
                tick_cache[(symbol, yr)] = (ts, bid, ask)
        ylo, yhi = YEAR_BOUNDS[yr]
        for (s_idx, sl, st, s_pv, s_bt, s_atr) in slot_data:
            is_buy = sl[0]
            if mode_atr == 0:
                eoff, sld, tpd, trs, trd, trst, exph, tst, tend = sl[5:]
            else:
                eoff, sld, tpd, trs, trd, trst = atr_params
                exph = min(sl[11], 190.0)
                tst, tend = 0, 86400
            exp_ms = int(min(exph, 500.0) * HOUR)
            keep = (st >= ylo - exp_ms - HOUR) & (st <= ts[-1])
            arr = _sim_ghost_slot_year(
                ts, bid, ask, st[keep], s_pv[keep], s_bt[keep], s_atr[keep],
                is_buy, mode_atr, eoff, sld, tpd, trs, trd, trst,
                exp_ms, tst, tend,
                c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
                c.get("extra_spread", 0.0), dst, float(c.get("triple_swap", 1)),
                float(ylo), float(yhi), 8000,
            )
            for k in range(len(arr)):
                r = arr[k]
                per_slot[s_idx].append(dict(
                    entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                    entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                    R=float(r[6]), nights=float(r[7]), risk=float(r[8]),
                    symbol=symbol, component=f"GHostS{s_idx}",
                ))
    return per_slot


def run_hoggy_atr(symbol, sl_f, tp_f, tr_start_f, tr_dist_f, cost_mult=1.0, tick_cache=None):
    """ATR-normalized Hoggy: H1 strict-newer/tie-older pivots across Hoggy's 9 non-duplicate slots,
    wide ATR SL/TP/trail + 50% profit lock."""
    h1 = load_tf_bars(symbol, "H1")
    m5 = load_tf_bars(symbol, "M5")
    atr_ctx = d1_atr_causal(m5)
    h1_ts = h1["ts"].astype(np.int64)
    h1_h = h1["h"].astype(np.float64)
    h1_l = h1["l"].astype(np.float64)
    m5_ts = m5["ts"].astype(np.int64)
    c = stress_c(symbol, cost_mult) if cost_mult != 1.0 else dict(COST[symbol])
    dst = _dst_table()

    slot_data = []
    for s_idx, (d, f0, i0, i1, i2, i3h, i4sec) in enumerate(HOGGY_SLOTS):
        is_buy = 1 if d > 0 else 0
        pv, pbt = precompute_h1_ghost_pivots(h1_ts, h1_h, h1_l, is_buy, i0, i1, i2)
        st = h1_ts
        jh = np.searchsorted(h1_ts + HOUR, st, side="right") - 1
        ok = jh >= 0; jj = np.maximum(jh, 0)
        s_pv = np.where(ok, pv[jj], -1.0); s_bt = np.where(ok, pbt[jj], 0)
        jm = np.clip(np.searchsorted(m5_ts, st, side="right") - 1, 0, len(m5_ts) - 1)
        s_atr = atr_ctx["atr"][jm]
        slot_data.append((s_idx, is_buy, i3h, st, s_pv, s_bt, s_atr))

    all_tr = []
    for yr in range(2021, 2027):
        if tick_cache is not None and (symbol, yr) in tick_cache:
            ts, bid, ask = tick_cache[(symbol, yr)]
        else:
            tk = load_year_ticks_contig(symbol, yr)
            if tk is None: continue
            ts, bid, ask = tk
            if tick_cache is not None:
                tick_cache[(symbol, yr)] = (ts, bid, ask)
        ylo, yhi = YEAR_BOUNDS[yr]
        for (s_idx, is_buy, i3h, st, s_pv, s_bt, s_atr) in slot_data:
            exp_ms = int(i3h * HOUR)
            keep = (st >= ylo - exp_ms - HOUR) & (st <= ts[-1])
            arr = _sim_ghost_slot_year(
                ts, bid, ask, st[keep], s_pv[keep], s_bt[keep], s_atr[keep],
                is_buy, 1, 0.015, sl_f, tp_f, tr_start_f, tr_dist_f, 0.01,
                exp_ms, 0, 86400,
                c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
                c.get("extra_spread", 0.0), dst, float(c.get("triple_swap", 1)),
                float(ylo), float(yhi), 8000,
            )
            for k in range(len(arr)):
                r = arr[k]
                all_tr.append(dict(
                    entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                    entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                    R=float(r[6]), nights=float(r[7]), risk=float(r[8]),
                    symbol=symbol, component=f"HoggyATR_S{s_idx}",
                ))
    return all_tr


def main():
    t0 = time.time()
    out = []
    saved = {}
    tick_cache = {}

    # 1. Faithful G-Host Mode 33 (all 8 slots + combined, Base + Stress 2x)
    out.append("=== 1. G-HOST FAITHFUL MODE 33 (XAUUSD BASE + STRESS 2x) ===")
    g_slots = run_ghost_suite("XAUUSD", mode_atr=0, cost_mult=1.0, tick_cache=tick_cache)
    g_all = [t for sub in g_slots for t in sub]
    for si, sub in enumerate(g_slots):
        line = fmt_p6(f"GHost_Faithful_S{si}", sub, "XAUUSD")
        out.append(line); print(line, flush=True)
    line = fmt_p6("GHost_Faithful_ALL8", g_all, "XAUUSD")
    _, n5, pf5 = drop_top5(g_all)
    line += f" drop5%={n5:+.1f}/{pf5:.2f}"
    out.append(line); print(line, flush=True)
    saved["GHost_Faithful_ALL8"] = g_all

    g_s2 = [t for sub in run_ghost_suite("XAUUSD", mode_atr=0, cost_mult=2.0, tick_cache=tick_cache) for t in sub]
    line = fmt_p6("GHost_Faithful_ALL8_S2.0x", g_s2, "XAUUSD")
    out.append(line); print(line, flush=True)
    saved["GHost_Faithful_ALL8_S2.0x"] = g_s2

    # 2. G-Host ATR-Normalized Upgrade (anti-slippage wide brackets)
    out.append("\n=== 2. G-HOST ATR-NORMALIZED UPGRADE (XAUUSD BASE + STRESS 2x) ===")
    best_g = None; best_g_cal = -1e9
    for nm, params in [
        ("GHostATR_sl25_tp20_tr06", (0.02, 0.25, 0.20, 0.06, 0.06, 0.01)),
        ("GHostATR_sl30_tp25_tr08", (0.02, 0.30, 0.25, 0.08, 0.08, 0.01)),
        ("GHostATR_sl35_tp35_tr08", (0.02, 0.35, 0.35, 0.08, 0.08, 0.01)),
        ("GHostATR_sl40_tp25_tr07", (0.02, 0.40, 0.25, 0.07, 0.07, 0.01)),
    ]:
        tr = [t for sub in run_ghost_suite("XAUUSD", mode_atr=1, atr_params=params, cost_mult=1.0, tick_cache=tick_cache) for t in sub]
        m = p6_metrics(tr, "XAUUSD")
        _, n5, pf5 = drop_top5(tr)
        line = fmt_p6(nm, tr, "XAUUSD") + f" drop5%={n5:+.1f}/{pf5:.2f}"
        out.append(line); print(line, flush=True)
        saved[nm] = tr
        if m["net_r"] > 0 and m["calmar"] > best_g_cal:
            best_g_cal = m["calmar"]; best_g = (nm, params)
        if m["net_r"] > 0:
            tr2 = [t for sub in run_ghost_suite("XAUUSD", mode_atr=1, atr_params=params, cost_mult=2.0, tick_cache=tick_cache) for t in sub]
            l2 = fmt_p6(f"{nm}_S2.0x", tr2, "XAUUSD")
            out.append(l2); print(l2, flush=True)
            saved[f"{nm}_S2.0x"] = tr2

    # 3. Hoggy ATR-Normalized Upgrade
    out.append("\n=== 3. HOGGY ATR-NORMALIZED UPGRADE (XAUUSD BASE + STRESS 2x) ===")
    best_h = None; best_h_cal = -1e9
    for nm, (slf, tpf, trs, trd) in [
        ("HoggyATR_sl25_tp20_tr06", (0.25, 0.20, 0.06, 0.06)),
        ("HoggyATR_sl30_tp25_tr07", (0.30, 0.25, 0.07, 0.07)),
        ("HoggyATR_sl35_tp35_tr08", (0.35, 0.35, 0.08, 0.08)),
    ]:
        tr = run_hoggy_atr("XAUUSD", slf, tpf, trs, trd, cost_mult=1.0, tick_cache=tick_cache)
        m = p6_metrics(tr, "XAUUSD")
        _, n5, pf5 = drop_top5(tr)
        line = fmt_p6(nm, tr, "XAUUSD") + f" drop5%={n5:+.1f}/{pf5:.2f}"
        out.append(line); print(line, flush=True)
        saved[nm] = tr
        if m["net_r"] > 0 and m["calmar"] > best_h_cal:
            best_h_cal = m["calmar"]; best_h = (nm, (slf, tpf, trs, trd))
        if m["net_r"] > 0:
            tr2 = run_hoggy_atr("XAUUSD", slf, tpf, trs, trd, cost_mult=2.0, tick_cache=tick_cache)
            l2 = fmt_p6(f"{nm}_S2.0x", tr2, "XAUUSD")
            out.append(l2); print(l2, flush=True)
            saved[f"{nm}_S2.0x"] = tr2

    # 4. Cross-Asset check on best GHost-ATR and Hoggy-ATR
    out.append("\n=== 4. CROSS-ASSET (USTEC, BTCUSD, XAGUSD) ===")
    for sym in ("USTEC", "BTCUSD", "XAGUSD"):
        if best_g is not None:
            tr = [t for sub in run_ghost_suite(sym, mode_atr=1, atr_params=best_g[1], cost_mult=1.0) for t in sub]
            line = fmt_p6(f"{sym}_{best_g[0]}", tr, sym)
            out.append(line); print(line, flush=True)
            saved[f"{sym}_{best_g[0]}"] = tr
        if best_h is not None:
            tr = run_hoggy_atr(sym, *best_h[1], cost_mult=1.0)
            line = fmt_p6(f"{sym}_{best_h[0]}", tr, sym)
            out.append(line); print(line, flush=True)
            saved[f"{sym}_{best_h[0]}"] = tr

    with open(os.path.join(P6_RES, "beaver_ghost_hoggy.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    with open(os.path.join(P6_DATA, "beaver_ghost_hoggy.pkl"), "wb") as f:
        pickle.dump(saved, f)
    print(f"[DONE beaver_ghost_hoggy in {time.time()-t0:.1f}s]", flush=True)


if __name__ == "__main__":
    main()
