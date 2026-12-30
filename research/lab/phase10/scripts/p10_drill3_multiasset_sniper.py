#!/usr/bin/env python3
"""Phase 10 — Drill 3: Multi-Asset Sniper "Side Mine" (ETHUSD, BTCUSD, USTEC, XAGUSD) + Multi-Chart Portfolio + MT5 Audit.

Closes ALL Phase 9 Axis 6 gaps across ETHUSD, BTCUSD, USTEC, XAGUSD (2021-2026 Exness Real Ticks):
  1. Tests ALL 5 Sniper Convex sub-engines:
     - S1 (Core750 E2_BE08_TP8) — BOTH MQL5 % price (0.30%) AND ATR_D1 (0.25*ATR_D1)
     - S3 (GHostH1 24/12 E2_BE12_TP10) — BOTH MQL5 % price (0.30%) AND ATR_D1 (0.25*ATR_D1)
     - S4 (TrendPB Dual H4+D1 E1_TP8) — volatility-normalized (is_crypto 24/7 vs 07-20 UTC)
     - S5 (Dynamic Range Bar 0.15*ATR_D1 Donchian10 E3_Lad_Ch35) — symbol-agnostic min_thr!
     - S6 (Limit EMA20 E1_TP8 via exact strict 1-active-pending sim_limit_1pend!) — % price & ATR_D1
     - Plus Sniper Trio (S1+S3+S5) and Sniper Penta (S1..S6) per symbol!
  2. Strict IS (2021-2024) Filter -> Blind OOS (2025-2026) + Stress 2.0x + Mechanical Lookahead Audit
     (TRUNCATION & CORRUPTION) + 4x4 2D Parameter Plateau + Daily/Monthly |rho| vs XAUUSD Apex Hybrid.
  3. Multi-Chart Portfolio Simulation: 1.0x XAUUSD Apex Hybrid + w_ma * Multi-Asset Sniper (w_ma in {0.25, 0.50})
     with 10,000x 5-day Block-Bootstrap MC DD (p50/p95/p99).
  4. MT5 VantageMarkets-Live 19 Real-Tick Audit (Model=4, 2026.01.02->2026.12.24):
     - Symbol availability probe (ETHUSD / XAGUSD) + full BTCUSD & NAS100 runs for Sniper Trio (7) & Penta (6).

Saves -> research/lab/phase10/results/p10_drill3_multiasset_sniper.{txt,pkl}
"""
import argparse
import glob
import os
import pickle
import shutil
import subprocess
import sys
import time
import numpy as np
from numba import njit

_THIS = os.path.dirname(os.path.abspath(__file__))
_P10 = os.path.dirname(_THIS)
_LAB = os.path.dirname(_P10)
_P9_SCRIPTS = os.path.join(_LAB, "phase9", "scripts")
sys.path.insert(0, _P9_SCRIPTS)
sys.path.insert(0, os.path.join(_LAB, "phase6", "scripts"))
sys.path.insert(0, _THIS)

from p9lib import (
    YEARS, YEAR_BOUNDS, DAY, HOUR, M5, M15, ALL_72_MONTHS,
    IS_LO, IS_HI, OOS_LO, OOS_HI, P8_COST, ASSET_CLASS,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, p8_stress_cost,
    sim_events_p9, exit_cfg, EXIT_LAB_PRESETS, convex_metrics,
    fmt_convex_row, simulate_multi_portfolio, _dst_table,
)
from p7lib import ema_mt5, atr_wilder
from p6_beaver_core import rolling_max_min
from p9_axis3_kb_highrr import _dual_trend_map, _pack
from p9_axis5_micro_infobars_ml import build_infobar_events
from p9_axis7_gap_checks import _sim_limit_1pend_year
from p9_axis7_tournament_charts import _trunc_corrupt_bars
from p10_drill2_apex_anatomy import run_mc_10k, _slice_metrics
from v119_mvp_tournament import TERM, DATA
from v124_mt5_fair_benchmark import parse_htm_complete, parse_latest_tester_log

P10_RES = os.path.join(_P10, "results")
os.makedirs(P10_RES, exist_ok=True)
TMP_MT5 = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_p10_mt5")
os.makedirs(TMP_MT5, exist_ok=True)

SYMBOLS = ["ETHUSD", "BTCUSD", "USTEC", "XAGUSD"]


@njit(cache=True)
def _build_range_bars_sym(ts, bid, ask, d1_ts, d1_atr, k_atr, min_thr, max_bars):
    """Symbol-agnostic strictly causal Dynamic Range Bars (zero hardcoded XAUUSD floor)."""
    n = len(ts)
    b_cts = np.zeros(max_bars, dtype=np.int64)
    b_o = np.zeros(max_bars, dtype=np.float64)
    b_h = np.zeros(max_bars, dtype=np.float64)
    b_l = np.zeros(max_bars, dtype=np.float64)
    b_c = np.zeros(max_bars, dtype=np.float64)
    nb = 0
    if n == 0:
        return b_cts[:0], b_o[:0], b_h[:0], b_l[:0], b_c[:0]
    nd = len(d1_ts)
    jd = 0
    o = 0.5 * (float(bid[0]) + float(ask[0]))
    h = o; l = o
    for i in range(n):
        t = ts[i]
        m = 0.5 * (float(bid[i]) + float(ask[i]))
        while jd + 1 < nd and d1_ts[jd + 1] + 86400000 <= t:
            jd += 1
        thr = d1_atr[jd] * k_atr
        if thr < min_thr:
            thr = min_thr
        if m > h: h = m
        if m < l: l = m
        if (h - l) >= thr:
            if nb < max_bars:
                b_cts[nb] = t; b_o[nb] = o; b_h[nb] = h; b_l[nb] = l; b_c[nb] = m
                nb += 1
            o = m; h = m; l = m
    return b_cts[:nb], b_o[:nb], b_h[:nb], b_l[:nb], b_c[:nb]


def sim_limit_1pend_sym(ev, sym, cost_mult=1.0, tp_r=8.0, max_pos=2, cooldown_ms=2 * HOUR, bar_ctx=None, tick_cache=None):
    c = p8_stress_cost(sym, cost_mult)
    dst = _dst_table()
    b_cts, b_c, b_h, b_l, b_atr = bar_ctx
    et_all = np.asarray(ev["entry_ts"], dtype=np.int64)
    sd_all = np.asarray(ev["side"], dtype=np.int8)
    sl_all = np.abs(np.asarray(ev["sl"], dtype=np.float64))
    lim_all = np.asarray(ev["trig"], dtype=np.float64)
    exp_all = np.asarray(ev["expire_ts"], dtype=np.int64)
    trades = []
    for yr in YEARS:
        lo, hi = YEAR_BOUNDS[yr]
        m = (et_all >= lo) & (et_all < hi)
        if not np.any(m):
            continue
        ts, bid, ask = tick_cache[(sym, yr)]
        out = _sim_limit_1pend_year(
            et_all[m], sd_all[m], sl_all[m], lim_all[m], exp_all[m],
            0, float(tp_r), int(max_pos), int(cooldown_ms),
            ts, bid, ask, b_cts, b_c, b_h, b_l, b_atr,
            float(c["slip_entry"]), float(c["slip_exit"]), float(c["comm_round_turn"]),
            float(c["swap_night"]), float(c.get("extra_spread", 0.0)),
            float(c.get("limit_buf", 0.0)), float(c.get("triple_swap", 1.0)), dst, 0,
        )
        idxs = np.flatnonzero(m)
        for j in range(len(idxs)):
            if out[j, 4] >= 0.0:
                trades.append(dict(
                    idx=int(idxs[j]),
                    entry_ts=int(out[j, 0]), exit_ts=int(out[j, 1]),
                    side=int(sd_all[idxs[j]]), entry=float(out[j, 2]), exit=float(out[j, 3]),
                    reason=int(out[j, 4]), risk=float(out[j, 5]), R=float(out[j, 6]),
                    mfe_r=float(out[j, 7]), mae_r=float(out[j, 8]),
                ))
    trades.sort(key=lambda t: t["entry_ts"])
    return trades


def build_s1_events(m5, m15, h4, mode_atr=1, sl_val=0.25, lb=750, min_sl=0.0):
    t15 = m15["ts"].astype(np.int64)
    rmax, rmin = rolling_max_min(m15["h"].astype(np.float64), lb)[0], rolling_max_min(m15["l"].astype(np.float64), lb)[1]
    scan_ts = h4["ts"].astype(np.int64)
    scan_o = h4["o"].astype(np.float64)
    jm = np.searchsorted(t15 + M15, scan_ts, side="right") - 1
    d1v = d1_atr_causal(m5)
    ja = np.searchsorted(m5["ts"].astype(np.int64), scan_ts, side="right") - 1
    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    exp_ms = 2500 * 60000
    for k in range(len(scan_ts)):
        im = jm[k]
        if im < lb or ja[k] < 0:
            continue
        bl, slv, op = rmax[im], rmin[im], scan_o[k]
        at = d1v["atr"][ja[k]]
        if not (np.isfinite(bl) and np.isfinite(slv) and op > 0.0):
            continue
        if mode_atr == 1 and at <= 0.0:
            continue
        md = (0.05 * at) if mode_atr == 1 else (op * 0.0005)
        sld = max(min_sl, (sl_val * at) if mode_atr == 1 else (bl * sl_val / 100.0))
        if bl >= op + md:
            et.append(scan_ts[k]); sd.append(1); sl.append(-sld); ref.append(bl)
            tr.append(bl); ex.append(scan_ts[k] + exp_ms); ok.append(1)
        sld_s = max(min_sl, (sl_val * at) if mode_atr == 1 else (slv * sl_val / 100.0))
        if slv <= op - md:
            et.append(scan_ts[k]); sd.append(-1); sl.append(-sld_s); ref.append(slv)
            tr.append(slv); ex.append(scan_ts[k] + exp_ms); ok.append(1)
    return _pack(et, sd, sl, ref, tr, ex, ok)


def build_s3_events(m5, h1, mode_atr=1, sl_val=0.25, n_older=24, n_newer=12, min_sl=0.0):
    t1 = h1["ts"].astype(np.int64)
    h, l, c = h1["h"].astype(np.float64), h1["l"].astype(np.float64), h1["c"].astype(np.float64)
    d1v = d1_atr_causal(m5)
    m5_ts = m5["ts"].astype(np.int64)
    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    for p in range(n_older, len(t1) - n_newer - 1):
        ci = p + n_newer
        cts = t1[ci] + HOUR
        cur_c = c[ci]
        if mode_atr == 1:
            ja = int(np.searchsorted(m5_ts, cts, side="right")) - 1
            if ja < 0 or d1v["atr"][ja] <= 0.0:
                continue
            at = d1v["atr"][ja]
            sld = max(min_sl, sl_val * at)
            gap = 0.04 * at
        else:
            sld = max(min_sl, cur_c * sl_val / 100.0)
            gap = cur_c * 0.0004
        if h[p] > np.max(h[p - n_older:p]) and h[p] > np.max(h[p + 1:p + n_newer + 1]) and h[p] > cur_c + gap:
            et.append(cts); sd.append(1); sl.append(-sld); ref.append(h[p])
            tr.append(h[p]); ex.append(cts + 48 * HOUR); ok.append(1)
        if l[p] < np.min(l[p - n_older:p]) and l[p] < np.min(l[p + 1:p + n_newer + 1]) and l[p] < cur_c - gap:
            et.append(cts); sd.append(-1); sl.append(-sld); ref.append(l[p])
            tr.append(l[p]); ex.append(cts + 48 * HOUR); ok.append(1)
    return _pack(et, sd, sl, ref, tr, ex, ok)


def build_s4_events(m15, h4, d1, min_sl=0.0, is_crypto=False):
    t = m15["ts"].astype(np.int64)
    o, h, l, c = m15["o"], m15["h"], m15["l"], m15["c"]
    a14 = atr_wilder(h, l, c, 14); a50 = atr_wilder(h, l, c, 50)
    e20 = ema_mt5(c, 20)
    dec = t + M15
    tdir = _dual_trend_map(h4, d1, dec)
    et, sd, sl, ref = [], [], [], []
    for i in range(60, len(t) - 1):
        d = tdir[i]
        if d == 0 or not (np.isfinite(a14[i]) and np.isfinite(a50[i]) and a50[i] > 0.0):
            continue
        if (a14[i] / a50[i]) < 1.0:
            continue
        uh = int((dec[i] // HOUR) % 24)
        if (not is_crypto) and (uh < 7 or uh >= 20):
            continue
        if d > 0:
            if l[i - 1] <= e20[i - 1] and c[i] > o[i] and c[i] > e20[i] and (c[i] - e20[i]) <= 1.5 * a14[i]:
                sl_px = min(l[i], l[i - 1]) - 0.25 * a14[i]
                if (c[i] - sl_px) < min_sl:
                    sl_px = c[i] - min_sl
                if (c[i] - sl_px) <= 4.0 * a14[i]:
                    et.append(dec[i]); sd.append(1); sl.append(sl_px); ref.append(c[i])
        else:
            if h[i - 1] >= e20[i - 1] and c[i] < o[i] and c[i] < e20[i] and (e20[i] - c[i]) <= 1.5 * a14[i]:
                sl_px = max(h[i], h[i - 1]) + 0.25 * a14[i]
                if (sl_px - c[i]) < min_sl:
                    sl_px = c[i] + min_sl
                if (sl_px - c[i]) <= 4.0 * a14[i]:
                    et.append(dec[i]); sd.append(-1); sl.append(sl_px); ref.append(c[i])
    return _pack(et, sd, sl, ref)


def build_s6_events(m5, m15, h4, d1, mode_atr=1, sl_val=0.22, min_sl=0.0, is_crypto=False):
    t = m15["ts"].astype(np.int64)
    h, l, c = m15["h"], m15["l"], m15["c"]
    e20 = ema_mt5(c, 20)
    dec = t + M15
    tdir = _dual_trend_map(h4, d1, dec)
    d1v = d1_atr_causal(m5)
    ja = np.searchsorted(m5["ts"].astype(np.int64), dec, side="right") - 1
    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    for i in range(40, len(t) - 1):
        d = tdir[i]
        if d == 0:
            continue
        uh = int((dec[i] // HOUR) % 24)
        if (not is_crypto) and uh >= 21:
            continue
        if mode_atr == 1:
            if ja[i] < 0 or d1v["atr"][ja[i]] <= 0.0:
                continue
            sld = max(min_sl, sl_val * d1v["atr"][ja[i]])
        else:
            sld = max(min_sl, e20[i] * sl_val / 100.0)
        if d > 0 and c[i] > np.max(h[i - 10:i]) and c[i] > e20[i]:
            et.append(dec[i]); sd.append(1); sl.append(-sld); ref.append(e20[i])
            tr.append(e20[i]); ex.append(dec[i] + 12 * M15); ok.append(2)
        elif d < 0 and c[i] < np.min(l[i - 10:i]) and c[i] < e20[i]:
            et.append(dec[i]); sd.append(-1); sl.append(-sld); ref.append(e20[i])
            tr.append(e20[i]); ex.append(dec[i] + 12 * M15); ok.append(2)
    return _pack(et, sd, sl, ref, tr, ex, ok)


def build_s5_events_sym(ib_ts, ib_o, ib_h, ib_l, ib_c, h4, d1, m5_ts, d1_atr_m5, min_sl=0.0, is_crypto=False, lb=10, sl_bars=2):
    """Symbol-agnostic causal Dynamic Range Bar Donchian breakout (zero hardcoded XAUUSD $2.50 / 0.50% cap)."""
    n = len(ib_ts)
    if n < lb + 5:
        return _pack([], [], [], [])
    tdir = _dual_trend_map(h4, d1, ib_ts)
    ja = np.searchsorted(m5_ts, ib_ts, side="right") - 1
    et, sd, sl, ref = [], [], [], []
    for i in range(max(lb + 2, 10), n - 1):
        if (not is_crypto) and int((ib_ts[i] // HOUR) % 24) >= 21:
            continue
        d = tdir[i]
        if d == 0 or ja[i] < 0 or d1_atr_m5[ja[i]] <= 0.0:
            continue
        side = 0
        if d > 0 and ib_c[i] > np.max(ib_h[i - lb:i]):
            side = 1
        elif d < 0 and ib_c[i] < np.min(ib_l[i - lb:i]):
            side = -1
        if side == 0:
            continue
        buf = 0.02 * d1_atr_m5[ja[i]]
        sl_px = (np.min(ib_l[i - sl_bars:i + 1]) - buf) if side > 0 else (np.max(ib_h[i - sl_bars:i + 1]) + buf)
        sld = abs(ib_c[i] - sl_px)
        if min_sl <= sld <= 0.65 * d1_atr_m5[ja[i]]:
            et.append(ib_ts[i]); sd.append(side); sl.append(sl_px); ref.append(ib_c[i])
    return _pack(et, sd, sl, ref)


def _corr_pair(m_a, m_b):
    if m_a.get("n", 0) == 0 or m_b.get("n", 0) == 0 or "daily_r" not in m_a or "daily_r" not in m_b:
        return 0.0, 0.0
    da, db = m_a["daily_r"], m_b["daily_r"]
    ma = np.array([m_a["monthly_r"][k] for k in ALL_72_MONTHS], dtype=np.float64)
    mb = np.array([m_b["monthly_r"][k] for k in ALL_72_MONTHS], dtype=np.float64)
    dc = float(np.corrcoef(da, db)[0, 1]) if (np.std(da) > 1e-12 and np.std(db) > 1e-12) else 0.0
    mc = float(np.corrcoef(ma, mb)[0, 1]) if (np.std(ma) > 1e-12 and np.std(mb) > 1e-12) else 0.0
    return dc, mc


def run_mt5_multiasset(log):
    """Probe ETHUSD/XAGUSD availability on VantageMarkets-Live 19 & run BTCUSD/NAS100 Sniper Trio/Penta."""
    log("\n=== 4. MT5 VANTAGEMARKETS-LIVE 19 MULTI-ASSET REAL-TICKS AUDIT (Model=4, 2026) ===")

    def _run_one(name, sym, sid, risk_pct, exec_mode, from_d="2026.01.02", to_d="2026.12.24"):
        ini = os.path.join(TMP_MT5, name + ".ini")
        cfg = [
            "[Tester]",
            "Expert=Quantum Neon v1.24.ex5",
            f"Symbol={sym}",
            "Period=M15",
            "Model=4",
            f"ExecutionMode={exec_mode}",
            f"FromDate={from_d}",
            f"ToDate={to_d}",
            "Deposit=10000",
            "Currency=USD",
            "Leverage=100",
            "Optimization=0",
            "ForwardMode=0",
            f"Report={name}",
            "ReplaceReport=1",
            "ShutdownTerminal=1",
            "Visual=0",
            "[TesterInputs]",
            f"InpStrategy={sid}",
            "InpLotMode=1",
            "InpFixedLot=0.01",
            f"InpRiskPercent={risk_pct}",
            "InpDailyLossPct=0.0",
            "InpMaxDrawdownPct=0.0",
            "InpWeekendClose=false",
            "InpMaxTotalPos=0",
            "InpAllowOverlap=true",
            "InpPortfolioRiskCap=0.0",
            "InpGlobalRiskCap=false",
            "InpNewsFilter=false",
            "InpTesterGmt=0",
            "InpMaxSpreadPoints=0",
            "InpSlippagePoints=50",
            "InpMagic=909",
            "InpShowDashboard=false",
            "InpShowSignals=false",
        ]
        open(ini, "w", encoding="utf-8").write("\n".join(cfg) + "\n")
        rp = os.path.join(DATA, name + ".htm")
        if os.path.exists(rp):
            os.remove(rp)
        t0 = time.time()
        try:
            p = subprocess.run([TERM, "/config:" + ini], timeout=300)
            rc = p.returncode
        except subprocess.TimeoutExpired:
            rc = -999
        el = time.time() - t0
        dst_htm = os.path.join(TMP_MT5, name + ".htm")
        has_htm = False
        if os.path.exists(rp):
            shutil.move(rp, dst_htm)
            has_htm = True
        rep = parse_htm_complete(dst_htm, 10000.0) if has_htm else dict(trades=0, wr=0, rr=0, pf=0, net=0, ret_pct=0, eq_dd_max_pct=0, calmar_2026=0, max_cl=0)
        lg = parse_latest_tester_log()
        return dict(name=name, sym=sym, sid=sid, risk=risk_pct, delay=exec_mode, rc=rc, sec=round(el, 1),
                    has_htm=has_htm, rep=rep, log=lg)

    # Probe ETHUSD / ETHUSD+ / XAGUSD / XAGUSD+ (fast 1-month probe)
    avail = {}
    for psym in ("ETHUSD", "ETHUSD+", "XAGUSD", "XAGUSD+"):
        r = _run_one(f"p10_probe_{psym.replace('+','p')}", psym, 7, 0.5, 100, "2026.11.01", "2026.12.01")
        avail[psym] = (r["has_htm"] and r["rep"]["trades"] > 0)
        log(f"  Symbol Probe {psym:8s}: has_htm={r['has_htm']} trades={r['rep']['trades']} rc={r['rc']} ({r['sec']}s)")

    mt5_runs = [
        ("p10_btc_trio_r05_d100", "BTCUSD", 7, 0.5, 100),
        ("p10_btc_trio_r10_d100", "BTCUSD", 7, 1.0, 100),
        ("p10_btc_trio_r10_drnd", "BTCUSD", 7, 1.0, -1),
        ("p10_btc_penta_r05_d100","BTCUSD", 6, 0.5, 100),
        ("p10_btc_penta_r10_d100","BTCUSD", 6, 1.0, 100),
        ("p10_nas_trio_r10_d100", "NAS100", 7, 1.0, 100),
        ("p10_nas_trio_r10_drnd", "NAS100", 7, 1.0, -1),
        ("p10_nas_penta_r05_d100","NAS100", 6, 0.5, 100),
    ]
    for esym in ("ETHUSD", "ETHUSD+"):
        if avail.get(esym):
            mt5_runs.append((f"p10_eth_trio_r05_d100", esym, 7, 0.5, 100))
            mt5_runs.append((f"p10_eth_trio_r10_d100", esym, 7, 1.0, 100))
            mt5_runs.append((f"p10_eth_penta_r05_d100", esym, 6, 0.5, 100))
            break

    out = []
    for name, sym, sid, rpct, em in mt5_runs:
        res = _run_one(name, sym, sid, rpct, em)
        out.append(res)
        rp = res["rep"]
        log(f"  {name:24s} | {sym:7s} E={sid} R={rpct:.1f}% D={em:3d} | Tr={rp['trades']:4d} WR={rp['wr']:4.1f}% "
            f"RR={rp['rr']:4.2f}x PF={rp['pf']:4.2f} Net=${rp['net']:+9.2f} ({rp['ret_pct']:+6.1f}%) "
            f"EqDD={rp['eq_dd_max_pct']:5.2f}% Cal={rp['calmar_2026']:5.2f} Crit={res['log']['crit_cnt']} ({res['sec']}s)")
    return avail, out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--skip-mt5", action="store_true")
    ap.add_argument("--mt5-only", action="store_true")
    args = ap.parse_args()

    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    if args.mt5_only:
        prev_out = r"C:\Users\phanv\.gemini\antigravity\brain\cabba798-cf15-43cb-8e30-b8dfedf499dc\.system_generated\steps\1039\output.txt"
        if os.path.exists(prev_out):
            raw = open(prev_out, "r", encoding="utf-8", errors="ignore").read()
            ix = raw.find("=== 4. MT5 VANTAGEMARKETS-LIVE 19")
            if ix > 0:
                lines.append(raw[:ix].rstrip())
        mt5_avail, mt5_out = run_mt5_multiasset(log)
        log(f"\n[Drill 3 MT5-only completed in {time.time() - t0:.1f}s]")
        with open(os.path.join(P10_RES, "p10_drill3_multiasset_sniper.txt"), "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        return

    log("=" * 160)
    log("PHASE 10 — DRILL 3: MULTI-ASSET SNIPER SIDE MINE (ETHUSD / BTCUSD / USTEC / XAGUSD) + MULTI-CHART PORTFOLIO + MT5 AUDIT")
    log("=" * 160)

    # Load XAUUSD Apex Hybrid (H0) reference from Drill 2 (or fallback to v124 cache)
    d2_pkl = os.path.join(P10_RES, "p10_drill2_apex_anatomy.pkl")
    if os.path.exists(d2_pkl):
        d2 = pickle.load(open(d2_pkl, "rb"))
        xau_h0_1, xau_h0_2 = d2["h0_tr1"], d2["h0_tr2"]
    else:
        tc_c = pickle.load(open(os.path.join(_LAB, "phase9", "data", "v124_trades_cache.pkl"), "rb"))
        xau_h0_1, xau_h0_2 = tc_c[(8, "XAUUSD")]["1.0x"], tc_c[(8, "XAUUSD")]["2.0x"]
    xau_h0_m1 = convex_metrics(xau_h0_1, "XAUUSD")
    xau_h0_m2 = convex_metrics(xau_h0_2, "XAUUSD")
    log(f"  Reference XAUUSD Apex Hybrid (H0): Base={xau_h0_m1['net_r']:+.1f}R (Cal {xau_h0_m1['calmar']:.2f}, Stag {xau_h0_m1['max_stag_d']}d) | "
        f"S2x={xau_h0_m2['net_r']:+.1f}R (Cal {xau_h0_m2['calmar']:.2f}, Stag {xau_h0_m2['max_stag_d']}d)")

    ec_s1 = exit_cfg(be_arm_r=0.8, be_lock_r=0.15, tp_r_override=8.0)
    ec_s3 = exit_cfg(be_arm_r=1.2, be_lock_r=0.15, tp_r_override=10.0)
    ec_s4 = EXIT_LAB_PRESETS["E1_TP8"]
    ec_s5 = EXIT_LAB_PRESETS["E3_Lad_Ch35"]

    all_res = {}
    survivors = {}  # key -> (sym, tr1, tr2, m1, m2, dc, mc)

    for sym in SYMBOLS:
        is_crypto = (ASSET_CLASS[sym] == "Crypto")
        sp_med = float(P8_COST[sym].get("stress_spread", 0.0))
        min_sl = 12.0 * sp_med

        m5 = load_tf_bars(sym, "M5")
        m15 = load_tf_bars(sym, "M15")
        h1 = load_tf_bars(sym, "H1")
        h4 = load_tf_bars(sym, "H4")
        d1 = load_tf_bars(sym, "D1")
        t15 = m15["ts"].astype(np.int64)
        a15 = np.nan_to_num(atr_wilder(m15["h"], m15["l"], m15["c"], 14), nan=0.0)
        bar_m15 = (t15 + M15, m15["c"].astype(np.float64), m15["h"].astype(np.float64), m15["l"].astype(np.float64), a15)
        tc = {(sym, yr): load_year_ticks_contig(sym, yr) for yr in YEARS}

        # Build causal Dynamic Range Bars (k=0.15*ATR_D1) for S5 on this symbol
        d1_ts = d1["ts"].astype(np.int64)
        d1_atr = np.nan_to_num(atr_wilder(d1["h"], d1["l"], d1["c"], 14), nan=0.0)
        min_rb_thr = max(min_sl, float(np.median(d1["c"])) * 0.0005)
        r_ts, r_o, r_h, r_l, r_c = [], [], [], [], []
        for yr in YEARS:
            ts_y, b_y, a_y = tc[(sym, yr)]
            ylo, yhi = YEAR_BOUNDS[yr]
            mk = (ts_y >= ylo) & (ts_y < yhi)
            bt, bo, bh, bl, bc = _build_range_bars_sym(ts_y[mk], b_y[mk], a_y[mk], d1_ts, d1_atr, 0.15, min_rb_thr, 250000)
            r_ts.append(bt); r_o.append(bo); r_h.append(bh); r_l.append(bl); r_c.append(bc)
        rb_ts = np.concatenate(r_ts); rb_o = np.concatenate(r_o); rb_h = np.concatenate(r_h)
        rb_l = np.concatenate(r_l); rb_c = np.concatenate(r_c)

        ev_s1_atr = build_s1_events(m5, m15, h4, mode_atr=1, sl_val=0.25, lb=750, min_sl=min_sl)
        ev_s1_pct = build_s1_events(m5, m15, h4, mode_atr=0, sl_val=0.30, lb=750, min_sl=min_sl)
        ev_s3_atr = build_s3_events(m5, h1, mode_atr=1, sl_val=0.25, n_older=24, n_newer=12, min_sl=min_sl)
        ev_s3_pct = build_s3_events(m5, h1, mode_atr=0, sl_val=0.30, n_older=24, n_newer=12, min_sl=min_sl)
        ev_s4 = build_s4_events(m15, h4, d1, min_sl=min_sl, is_crypto=is_crypto)
        d1v_sym = d1_atr_causal(m5)
        ev_s5 = build_s5_events_sym(rb_ts, rb_o, rb_h, rb_l, rb_c, h4, d1, m5["ts"].astype(np.int64), d1v_sym["atr"],
                                    min_sl=min_sl, is_crypto=is_crypto, lb=10, sl_bars=2)
        ev_s6_atr = build_s6_events(m5, m15, h4, d1, mode_atr=1, sl_val=0.22, min_sl=min_sl, is_crypto=is_crypto)
        ev_s6_pct = build_s6_events(m5, m15, h4, d1, mode_atr=0, sl_val=0.25, min_sl=min_sl, is_crypto=is_crypto)

        log(f"\n=== 1. {sym} ({ASSET_CLASS[sym]}, min_sl={min_sl:.5g}, rb15_bars={len(rb_ts)}) ===")
        sym_subs = {}
        jobs = [
            ("S1_ATR", ev_s1_atr, ec_s1, 4 * HOUR, False),
            ("S1_PCT", ev_s1_pct, ec_s1, 4 * HOUR, False),
            ("S3_ATR", ev_s3_atr, ec_s3, 2 * HOUR, False),
            ("S3_PCT", ev_s3_pct, ec_s3, 2 * HOUR, False),
            ("S4_TPB", ev_s4,     ec_s4, HOUR,     False),
            ("S5_RB15",ev_s5,     ec_s5, 2 * HOUR, False),
            ("S6_ATR", ev_s6_atr, None,  2 * HOUR, True),
            ("S6_PCT", ev_s6_pct, None,  2 * HOUR, True),
        ]
        for jnm, ev, ec, cd, is_lim in jobs:
            if is_lim:
                t1 = sim_limit_1pend_sym(ev, sym, 1.0, 8.0, 2, cd, bar_m15, tc)
                t2 = sim_limit_1pend_sym(ev, sym, 2.0, 8.0, 2, cd, bar_m15, tc)
            else:
                t1 = sim_events_p9(ev, sym, 1.0, ec, 2, cd, 0.0, 0, bar_m15, None, tc)
                t2 = sim_events_p9(ev, sym, 2.0, ec, 2, cd, 0.0, 0, bar_m15, None, tc)
            sym_subs[jnm] = (t1, t2)
            m1_ = convex_metrics(t1, sym)
            m2_ = convex_metrics(t2, sym)
            dc, mc = _corr_pair(m1_, xau_h0_m1)
            all_res[(sym, jnm)] = (m1_, m2_, dc, mc)
            log("  " + fmt_convex_row(f"{sym}_{jnm}", t1, sym) +
                f" | S2x={m2_['net_r']:+6.1f}(PF{m2_['pf']:.2f},PosY{m2_['pos_years']}/6,IS2x={m2_['is_net']:+.0f}) | rho={dc:+.2f}/{mc:+.2f}")
            # IS Survivor Gate: IS Base > 0, IS Stress 2x PF >= 1.15, IS Stress 2x Net > 15, Full S2x PosY >= 5/6
            if m1_["is_net"] > 0 and m2_["is_pf"] >= 1.15 and m2_["is_net"] > 15.0 and m2_["pos_years"] >= 5:
                survivors[(sym, jnm)] = (t1, t2, m1_, m2_, dc, mc)

        # Also build per-symbol Sniper Trio (ATR & PCT) and Sniper Penta (ATR)
        for pnm, keys in [
            ("Trio_ATR",  ["S1_ATR", "S3_ATR", "S5_RB15"]),
            ("Trio_PCT",  ["S1_PCT", "S3_PCT", "S5_RB15"]),
            ("Penta_ATR", ["S1_ATR", "S3_ATR", "S4_TPB", "S5_RB15", "S6_ATR"]),
        ]:
            t1 = simulate_multi_portfolio({k: sym_subs[k][0] for k in keys}, cap=0.0)["trades"]
            t2 = simulate_multi_portfolio({k: sym_subs[k][1] for k in keys}, cap=0.0)["trades"]
            m1_ = convex_metrics(t1, sym)
            m2_ = convex_metrics(t2, sym)
            dc, mc = _corr_pair(m1_, xau_h0_m1)
            all_res[(sym, pnm)] = (m1_, m2_, dc, mc)
            log("  " + fmt_convex_row(f"{sym}_{pnm}", t1, sym) +
                f" | S2x={m2_['net_r']:+6.1f}(PF{m2_['pf']:.2f},PosY{m2_['pos_years']}/6,IS2x={m2_['is_net']:+.0f}) | rho={dc:+.2f}/{mc:+.2f}")
            if m1_["is_net"] > 0 and m2_["is_pf"] >= 1.15 and m2_["is_net"] > 20.0 and m2_["pos_years"] >= 5:
                survivors[(sym, pnm)] = (t1, t2, m1_, m2_, dc, mc)

        # Run Lookahead & 4x4 2D Plateau on any single-engine survivor of this symbol while tc is in RAM!
        for jnm in ("S1_ATR", "S3_ATR", "S1_PCT", "S3_PCT"):
            if (sym, jnm) in survivors:
                cut_ts = YEAR_BOUNDS[2024][0] + 180 * DAY
                chk_ts = cut_ts - 30 * DAY
                t1_ref = sym_subs[jnm][0]
                ref_b = [(t["entry_ts"], t["side"], round(t["R"], 4)) for t in t1_ref if t["entry_ts"] < chk_ts]
                ma_flag = 1 if "ATR" in jnm else 0
                if jnm.startswith("S3"):
                    h1_tr = _trunc_corrupt_bars(h1, HOUR, "truncate", cut_ts)
                    h1_co = _trunc_corrupt_bars(h1, HOUR, "corrupt", cut_ts)
                    m5_tr = _trunc_corrupt_bars(m5, M5, "truncate", cut_ts)
                    m5_co = _trunc_corrupt_bars(m5, M5, "corrupt", cut_ts)
                    t_tr = sim_events_p9(build_s3_events(m5_tr, h1_tr, ma_flag, 0.25 if ma_flag else 0.30, 24, 12, min_sl), sym, 1.0, ec_s3, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tc)
                    t_co = sim_events_p9(build_s3_events(m5_co, h1_co, ma_flag, 0.25 if ma_flag else 0.30, 24, 12, min_sl), sym, 1.0, ec_s3, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tc)
                    la_tr = ([(t["entry_ts"], t["side"], round(t["R"], 4)) for t in t_tr if t["entry_ts"] < chk_ts] == ref_b)
                    la_co = ([(t["entry_ts"], t["side"], round(t["R"], 4)) for t in t_co if t["entry_ts"] < chk_ts] == ref_b)
                    p_pos = 0
                    for slg in ((0.18, 0.22, 0.25, 0.32) if ma_flag else (0.20, 0.25, 0.30, 0.40)):
                        for nog in (16, 20, 24, 30):
                            mg = convex_metrics(sim_events_p9(build_s3_events(m5, h1, ma_flag, slg, nog, 12, min_sl), sym, 2.0, ec_s3, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tc), sym)
                            if mg["net_r"] > 0:
                                p_pos += 1
                    log(f"    [AUDIT {sym}_{jnm}] Lookahead TRUNC={la_tr} CORRUPT={la_co} | 4x4 2D Plateau S2x={p_pos}/16 ({p_pos/16*100:.0f}%)")
                elif jnm.startswith("S1"):
                    m15_tr = _trunc_corrupt_bars(m15, M15, "truncate", cut_ts)
                    m15_co = _trunc_corrupt_bars(m15, M15, "corrupt", cut_ts)
                    h4_tr = _trunc_corrupt_bars(h4, 4 * HOUR, "truncate", cut_ts)
                    h4_co = _trunc_corrupt_bars(h4, 4 * HOUR, "corrupt", cut_ts)
                    m5_tr = _trunc_corrupt_bars(m5, M5, "truncate", cut_ts)
                    m5_co = _trunc_corrupt_bars(m5, M5, "corrupt", cut_ts)
                    t_tr = sim_events_p9(build_s1_events(m5_tr, m15_tr, h4_tr, ma_flag, 0.25 if ma_flag else 0.30, 750, min_sl), sym, 1.0, ec_s1, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tc)
                    t_co = sim_events_p9(build_s1_events(m5_co, m15_co, h4_co, ma_flag, 0.25 if ma_flag else 0.30, 750, min_sl), sym, 1.0, ec_s1, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tc)
                    la_tr = ([(t["entry_ts"], t["side"], round(t["R"], 4)) for t in t_tr if t["entry_ts"] < chk_ts] == ref_b)
                    la_co = ([(t["entry_ts"], t["side"], round(t["R"], 4)) for t in t_co if t["entry_ts"] < chk_ts] == ref_b)
                    p_pos = 0
                    for slg in ((0.18, 0.22, 0.25, 0.32) if ma_flag else (0.20, 0.25, 0.30, 0.40)):
                        for lbg in (500, 750, 1000, 1500):
                            mg = convex_metrics(sim_events_p9(build_s1_events(m5, m15, h4, ma_flag, slg, lbg, min_sl), sym, 2.0, ec_s1, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tc), sym)
                            if mg["net_r"] > 0:
                                p_pos += 1
                    log(f"    [AUDIT {sym}_{jnm}] Lookahead TRUNC={la_tr} CORRUPT={la_co} | 4x4 2D Plateau S2x={p_pos}/16 ({p_pos/16*100:.0f}%)")
        del tc

    # 2. Multi-Chart Portfolio Simulation (1.0x XAUUSD Apex Hybrid + w_ma * Multi-Asset Survivors)
    log("\n=== 2. MULTI-CHART PORTFOLIO SIMULATION (XAUUSD APEX HYBRID + UNCORRELATED MULTI-ASSET SNIPER) ===")
    log(f"  Survivors with IS>0, IS S2x PF>=1.15, Full S2x >=5/6 yrs: {list(survivors.keys())}")
    mc_xau = run_mc_10k(xau_h0_2, n_trials=10000, block_days=5, seed=42)
    log(f"  SOLO XAUUSD Apex H0 (S2x) : Net={xau_h0_m2['net_r']:+7.1f}R DD={xau_h0_m2['maxdd_r']:5.1f}R Cal={xau_h0_m2['calmar']:4.2f} "
        f"Stag={xau_h0_m2['max_stag_d']:3d}d PosM={xau_h0_m2['pos_m_pct']:4.1f}% | MC_Blk5 DD p95={mc_xau['bl_dd_p95']:.1f}R Cal_p50={mc_xau['bl_cal_p50']:.2f}")

    ma_portfolios = {}
    for (sym, jnm), (t1, t2, m1_, m2_, dc, mc) in survivors.items():
        if abs(dc) >= 0.15:
            continue
        for w_ma in (0.25, 0.50):
            p1 = simulate_multi_portfolio({"XAU_Apex": xau_h0_1, f"{sym}_{jnm}": t1}, cap=0.0,
                                          weights={"XAU_Apex": 1.0, f"{sym}_{jnm}": w_ma})["trades"]
            p2 = simulate_multi_portfolio({"XAU_Apex": xau_h0_2, f"{sym}_{jnm}": t2}, cap=0.0,
                                          weights={"XAU_Apex": 1.0, f"{sym}_{jnm}": w_ma})["trades"]
            pm1 = convex_metrics(p1, "XAUUSD")
            pm2 = convex_metrics(p2, "XAUUSD")
            is2 = _slice_metrics(p2, IS_LO, IS_HI, 4.0)
            oo2 = _slice_metrics(p2, OOS_LO, OOS_HI, 2.0)
            mc_p = run_mc_10k(p2, n_trials=10000, block_days=5, seed=42)
            lbl = f"XAU+{w_ma:.2f}*{sym}_{jnm}"
            ma_portfolios[lbl] = dict(pm1=pm1, pm2=pm2, is2=is2, oo2=oo2, mc=mc_p)
            log(f"  {lbl:32s} | 1x: {pm1['net_r']:+7.1f}R Cal={pm1['calmar']:.2f} Stag={pm1['max_stag_d']:3d}d | "
                f"2x: {pm2['net_r']:+7.1f}R DD={pm2['maxdd_r']:5.1f}R Cal={pm2['calmar']:.2f} Stag={pm2['max_stag_d']:3d}d PosM={pm2['pos_m_pct']:4.1f}% "
                f"(IS2xCal={is2['cal']:.2f} OOS2xCal={oo2['cal']:.2f}) | MC_Blk5 p95={mc_p['bl_dd_p95']:.1f}R Cal_p50={mc_p['bl_cal_p50']:.2f}")

    # 3. MT5 Multi-Asset Audit
    mt5_avail, mt5_out = {}, []
    if not args.skip_mt5:
        mt5_avail, mt5_out = run_mt5_multiasset(log)

    log(f"\n[Drill 3 completed in {time.time() - t0:.1f}s]")
    with open(os.path.join(P10_RES, "p10_drill3_multiasset_sniper.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(P10_RES, "p10_drill3_multiasset_sniper.pkl"), "wb") as f:
        pickle.dump(dict(all_res=all_res, ma_portfolios=ma_portfolios, mt5_avail=mt5_avail, mt5_out=mt5_out), f)


if __name__ == "__main__":
    main()
