#!/usr/bin/env python3
"""Phase 10 — Drill 2: Apex Hybrid Architectural Anatomy, Orthogonality, Weight Plateau & 10,000x MC DD.

Dissects why S4 (TrendPB Dual H4+D1) and S6 (Limit EMA20 1-Pend) were omitted from Apex Hybrid (Enum 8)
and conducts an unbiased IS (2021-2024) -> Blind OOS (2025-2026) shootout across 5+ architectures:
  - H0 (Benchmark v1.24): Flagship Penta + w * (S1 + S3 + S5)   [w=0.50 = v1.24 exact]
  - H1 (True Orthogonal): Flagship Penta + w * (S4 + S5 + S6)   [zero Gold Beaver breakout overlap]
  - H2 (Full Apex)      : Flagship Penta + w * (S1 + S3 + S4 + S5 + S6)
  - H2b (No-S1 Apex)    : Flagship Penta + w * (S3 + S4 + S5 + S6)
  - H2c (Pullback+Lim)  : Flagship Penta + w * (S4 + S6)
  - H3 (Apex + Drill 1) : Only if Drill 1 yields a full-gate Gold Beaver Convex survivor

Evaluates across:
  - Cap OFF (0.0) & Cap 6.0R
  - Base 1.0x & Stress 2.0x
  - Coarse Weight Plateau w in {0.25, 0.50, 0.75, 1.00} (selected STRICTLY on IS 2021-2024)
  - Pairwise Daily & Monthly Correlation Matrix (Flagship sub-engines x S1..S6)
  - Entry Overlap & Opposite-Direction Collision Diagnostics
  - 10,000-trial Trade-Shuffle MC & 10,000-trial 5-Day Block-Bootstrap MC Drawdown (p50/p95/p99)

Saves -> research/lab/phase10/results/p10_drill2_apex_anatomy.{txt,pkl}
"""
import os
import sys
import time
import pickle
import numpy as np
from numba import njit

_THIS = os.path.dirname(os.path.abspath(__file__))
_P10 = os.path.dirname(_THIS)
_LAB = os.path.dirname(_P10)
_P9_SCRIPTS = os.path.join(_LAB, "phase9", "scripts")
sys.path.insert(0, _P9_SCRIPTS)

from p9lib import (
    YEARS, DAY, HOUR, ALL_72_MONTHS, IS_LO, IS_HI, OOS_LO, OOS_HI,
    load_year_ticks_contig, sim_events_p9, exit_cfg, EXIT_LAB_PRESETS,
    convex_metrics, simulate_multi_portfolio,
)
from p9_axis1_beaver_highrr import build_xau_contexts, build_core_channel_events, build_ghost_h1_events
from p9_axis2_trend_event import build_trend_events
from p9_axis5_micro_infobars_ml import load_or_build_infobars, build_infobar_events
from p9_axis7_tournament_charts import build_limit_ema20_events
from p9_axis7_gap_checks import sim_limit_1pend

P10_RES = os.path.join(_P10, "results")
os.makedirs(P10_RES, exist_ok=True)
LAB_DATA = os.path.join(_LAB, "data")


def _tag(trades, comp):
    out = []
    for t in trades:
        c = dict(t)
        c["component"] = comp
        out.append(c)
    return out


def _corr_pair(m_a, m_b):
    da, db = m_a["daily_r"], m_b["daily_r"]
    ma = np.array([m_a["monthly_r"][k] for k in ALL_72_MONTHS], dtype=np.float64)
    mb = np.array([m_b["monthly_r"][k] for k in ALL_72_MONTHS], dtype=np.float64)
    dc = float(np.corrcoef(da, db)[0, 1]) if (np.std(da) > 1e-12 and np.std(db) > 1e-12) else 0.0
    mc = float(np.corrcoef(ma, mb)[0, 1]) if (np.std(ma) > 1e-12 and np.std(mb) > 1e-12) else 0.0
    return dc, mc


def _slice_metrics(trades, lo, hi, n_years):
    sub = [t for t in trades if lo <= t["entry_ts"] < hi]
    if not sub:
        return dict(n=0, net=0.0, pf=0.0, dd=0.0, cal=0.0, stag_d=0, pos_m=0.0, pos_y=0)
    r = np.array([t["R"] for t in sub], dtype=np.float64)
    gp = float(r[r > 0].sum())
    gl = float(-r[r < 0].sum())
    pf = gp / gl if gl > 1e-12 else (99.0 if gp > 0 else 0.0)
    net = float(r.sum())
    eq = np.cumsum(r)
    pk = np.maximum.accumulate(np.concatenate(([0.0], eq)))[1:]
    dd = float(np.max(pk - eq)) if len(eq) else 0.0
    cal = (net / n_years) / dd if dd > 1e-9 else 0.0
    # Stagnation in days
    ts_x = np.array([t["exit_ts"] for t in sub], dtype=np.int64)
    max_stag = 0
    best_eq = 0.0
    best_ts = sub[0]["entry_ts"]
    for i in range(len(eq)):
        if eq[i] > best_eq:
            best_eq = eq[i]
            best_ts = ts_x[i]
        else:
            d = int((ts_x[i] - best_ts) // DAY)
            if d > max_stag:
                max_stag = d
    # Positive years in slice
    m_full = convex_metrics(sub, "XAUUSD")
    yrs_in = [y for y in YEARS if (lo <= (y - 1970) * 365 * DAY + 180 * DAY < hi)]
    # Better: check exact year bounds
    from p9lib import YEAR_BOUNDS
    yrs_in = [y for y in YEARS if YEAR_BOUNDS[y][0] >= lo and YEAR_BOUNDS[y][0] < hi]
    pos_y = sum(1 for y in yrs_in if m_full["years"][y]["net"] > 0.0)
    # Positive months in slice
    mo_vals = [v for k, v in m_full["monthly_r"].items()
               if (int(k[:4]) in yrs_in)]
    pos_m = 100.0 * sum(1 for v in mo_vals if v > 0.0) / max(1, len(mo_vals))
    return dict(n=len(sub), net=net, pf=pf, dd=dd, cal=cal, stag_d=max_stag, pos_m=pos_m, pos_y=pos_y)


def _overlap_stats(fp_trades, sn_trades):
    """Measure entry-time proximity & open-position overlap/conflict between Flagship Penta and a Sniper engine."""
    if not fp_trades or not sn_trades:
        return dict(n=0, near15_same=0.0, near15_opp=0.0, near60_same=0.0, near60_opp=0.0,
                    open_same=0.0, open_opp=0.0)
    fp_et = np.array([t["entry_ts"] for t in fp_trades], dtype=np.int64)
    fp_xt = np.array([t["exit_ts"] for t in fp_trades], dtype=np.int64)
    fp_sd = np.array([t["side"] for t in fp_trades], dtype=np.int8)
    n = len(sn_trades)
    n15_s = n15_o = n60_s = n60_o = op_s = op_o = 0
    for t in sn_trades:
        et = t["entry_ts"]
        sd = t["side"]
        dt_abs = np.abs(fp_et - et)
        m15 = dt_abs <= 15 * 60000
        if np.any(m15 & (fp_sd == sd)):
            n15_s += 1
        if np.any(m15 & (fp_sd == -sd)):
            n15_o += 1
        m60 = dt_abs <= 60 * 60000
        if np.any(m60 & (fp_sd == sd)):
            n60_s += 1
        if np.any(m60 & (fp_sd == -sd)):
            n60_o += 1
        mop = (fp_et <= et) & (fp_xt >= et)
        if np.any(mop & (fp_sd == sd)):
            op_s += 1
        if np.any(mop & (fp_sd == -sd)):
            op_o += 1
    return dict(
        n=n,
        near15_same=100.0 * n15_s / n, near15_opp=100.0 * n15_o / n,
        near60_same=100.0 * n60_s / n, near60_opp=100.0 * n60_o / n,
        open_same=100.0 * op_s / n, open_opp=100.0 * op_o / n,
    )


@njit(cache=True)
def _mc_maxdd_array(vals, idx_mat):
    """Compute MaxDD and total Net for each MC trial row in idx_mat (n_trials x L)."""
    nt, L = idx_mat.shape
    dds = np.empty(nt, dtype=np.float64)
    nets = np.empty(nt, dtype=np.float64)
    for k in range(nt):
        eq = 0.0
        pk = 0.0
        mdd = 0.0
        for j in range(L):
            eq += vals[idx_mat[k, j]]
            if eq > pk:
                pk = eq
            d = pk - eq
            if d > mdd:
                mdd = d
        dds[k] = mdd
        nets[k] = eq
    return dds, nets


def run_mc_10k(trades, n_trials=10000, block_days=5, seed=42):
    """Run BOTH 10,000x Trade-Shuffle Permutation MC AND 10,000x 5-Day Daily-Return Block Bootstrap MC."""
    rng = np.random.default_rng(seed)
    r = np.array([t["R"] for t in trades], dtype=np.float64)
    n = len(r)
    # (a) Trade-order permutation (10,000x)
    idx_sh = np.empty((n_trials, n), dtype=np.int32)
    base = np.arange(n, dtype=np.int32)
    for k in range(n_trials):
        idx_sh[k] = rng.permutation(base)
    dd_sh, net_sh = _mc_maxdd_array(r, idx_sh)

    # (b) 5-day Daily-Return Block Bootstrap (preserves concurrent multi-engine loss clusters!)
    m = convex_metrics(trades, "XAUUSD")
    daily = m["daily_r"].astype(np.float64)
    nd = len(daily)
    n_blocks = (nd + block_days - 1) // block_days
    starts = rng.integers(0, max(1, nd - block_days + 1), size=(n_trials, n_blocks))
    idx_bl = np.empty((n_trials, n_blocks * block_days), dtype=np.int32)
    for b in range(block_days):
        idx_bl[:, b::block_days] = starts + b
    idx_bl = idx_bl[:, :nd]
    dd_bl, net_bl = _mc_maxdd_array(daily, idx_bl)
    cal_bl = (net_bl / 6.0) / np.maximum(dd_bl, 1e-6)

    return dict(
        sh_dd_p50=float(np.percentile(dd_sh, 50)),
        sh_dd_p95=float(np.percentile(dd_sh, 95)),
        sh_dd_p99=float(np.percentile(dd_sh, 99)),
        bl_dd_p50=float(np.percentile(dd_bl, 50)),
        bl_dd_p95=float(np.percentile(dd_bl, 95)),
        bl_dd_p99=float(np.percentile(dd_bl, 99)),
        bl_cal_p50=float(np.percentile(cal_bl, 50)),
        bl_cal_p05=float(np.percentile(cal_bl, 5)),
    )


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 165)
    log("PHASE 10 — DRILL 2: APEX HYBRID ARCHITECTURAL ANATOMY, ORTHOGONALITY, WEIGHT PLATEAU & 10,000x MC DD (XAUUSD 2021-2026)")
    log("=" * 165)

    vp = pickle.load(open(os.path.join(LAB_DATA, "phase6", "validation_portfolio.pkl"), "rb"))
    fin = vp["finalists"]

    ctx = build_xau_contexts()
    m15, h1, h4, d1 = ctx["m15"], ctx["h1"], ctx["h4"], ctx["d1"]
    bar_m15 = ctx["bar_ctx_m15"]
    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}
    ib = load_or_build_infobars(tick_cache)

    ev_s1 = build_core_channel_events(ctx, 750, 0.30, 0.0, 0.05, 2500, mode_atr=0, trend_mode=0)
    ev_s3 = build_ghost_h1_events(ctx, n_older=24, n_newer=12, sl_pct=0.30, tp_r=10.0, exp_hrs=48)
    ev_s4 = build_trend_events(m15, h1, h4, d1, htf_mode="dual_h4_d1", sess_lo=12, sess_hi=20,
                               sl_buf_atr=0.25, require_reclaim_hl=True, sl_cap_pct=0.45)
    ev_s5 = build_infobar_events(ib["rb15_ts"], ib["rb15_o"], ib["rb15_h"], ib["rb15_l"], ib["rb15_c"],
                                 h4, d1, mode="donchian", lb=10, sl_bars=2, use_trend=True)
    ev_s6 = build_limit_ema20_events(m15, h4, d1, sl_pct=0.25, brk_lb=10, ttl_bars=12)

    ec_s1 = exit_cfg(be_arm_r=0.8, be_lock_r=0.15, tp_r_override=8.0)
    ec_s3 = exit_cfg(be_arm_r=1.2, be_lock_r=0.15, tp_r_override=10.0)
    ec_s4 = EXIT_LAB_PRESETS["E1_TP8"]
    ec_s5 = EXIT_LAB_PRESETS["E3_Lad_Ch35"]

    sc_sub = {}
    fp_sub = {}
    for cm in (1.0, 2.0):
        sc_sub[cm] = {
            "S1_Core750": _tag(sim_events_p9(ev_s1, "XAUUSD", cm, ec_s1, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache), "S1_Core750"),
            "S3_GHostH1": _tag(sim_events_p9(ev_s3, "XAUUSD", cm, ec_s3, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache), "S3_GHostH1"),
            "S4_TrendPB": _tag(sim_events_p9(ev_s4, "XAUUSD", cm, ec_s4, 2, HOUR, 0.0, 0, bar_m15, None, tick_cache), "S4_TrendPB"),
            "S5_Range15": _tag(sim_events_p9(ev_s5, "XAUUSD", cm, ec_s5, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache), "S5_Range15"),
            "S6_LimEMA20": _tag(sim_limit_1pend(ev_s6, cm, 0, 8.0, 2, 2 * HOUR, 0, bar_m15, tick_cache), "S6_LimEMA20"),
        }
        fp_sub[cm] = {
            "ComboSafe":  _tag(fin["ComboSafe_Clean"][cm], "Core"),
            "Reaper":     _tag(fin["Reaper_Safe2347_Clean"][cm], "Reaper"),
            "TitanH1":    _tag(fin["TitanH1_Pct_Clean"][cm], "TitanH1"),
            "UBS_Strict": _tag(fin["UBS_P5_Hard250"][cm], "UBS_Strict"),
        }

    # Optional Drill 1 Survivor check
    d1_surv = {}
    d1_pkl = os.path.join(P10_RES, "p10_drill1_beaver_forensic.pkl")
    if os.path.exists(d1_pkl):
        d1_data = pickle.load(open(d1_pkl, "rb"))
        d1_surv = d1_data.get("gate_survivors", {})
        log(f"\n[Loaded Drill 1 Gate Survivors: {list(d1_surv.keys())}]")

    # 1. Verify exact v1.24 Benchmark H0 reproduction
    fp_tr1 = simulate_multi_portfolio(fp_sub[1.0], cap=0.0)["trades"]
    h0_sub1 = dict(fp_sub[1.0]); h0_sub1.update({k: sc_sub[1.0][k] for k in ("S1_Core750", "S3_GHostH1", "S5_Range15")})
    h0_sub2 = dict(fp_sub[2.0]); h0_sub2.update({k: sc_sub[2.0][k] for k in ("S1_Core750", "S3_GHostH1", "S5_Range15")})
    h0_w = {k: (1.0 if k in fp_sub[1.0] else 0.50) for k in h0_sub1}
    h0_m1 = convex_metrics(simulate_multi_portfolio(h0_sub1, cap=0.0, weights=h0_w)["trades"], "XAUUSD")
    h0_m2 = convex_metrics(simulate_multi_portfolio(h0_sub2, cap=0.0, weights=h0_w)["trades"], "XAUUSD")
    log(f"\n=== 1. BENCHMARK H0 (v1.24 APEX HYBRID) EXACT PARITY CHECK ===")
    log(f"  H0 Base 1.0x : Net={h0_m1['net_r']:+.1f}R  DD={h0_m1['maxdd_r']:.1f}R  Calmar={h0_m1['calmar']:.2f}  Stag={h0_m1['max_stag_d']}d  PosY={h0_m1['pos_years']}/6")
    log(f"  H0 Stress 2x : Net={h0_m2['net_r']:+.1f}R  DD={h0_m2['maxdd_r']:.1f}R  Calmar={h0_m2['calmar']:.2f}  Stag={h0_m2['max_stag_d']}d  PosY={h0_m2['pos_years']}/6")

    # 2. Pairwise Daily & Monthly Correlation Matrix
    log("\n=== 2. PAIRWISE CORRELATION MATRIX (DAILY / MONTHLY R, BASE 1.0x) ===")
    fp_items = [("FlagshipPenta", fp_tr1), ("ComboSafe", fp_sub[1.0]["ComboSafe"]),
                ("Reaper", fp_sub[1.0]["Reaper"]), ("TitanH1", fp_sub[1.0]["TitanH1"]),
                ("UBS_Strict", fp_sub[1.0]["UBS_Strict"])]
    sn_items = [(k, sc_sub[1.0][k]) for k in ("S1_Core750", "S3_GHostH1", "S4_TrendPB", "S5_Range15", "S6_LimEMA20")]
    for nm, (tr1, _tr2, _m1, _m2) in d1_surv.items():
        sn_items.append((f"D1_{nm[:10]}", tr1))

    fp_ms = {k: convex_metrics(v, "XAUUSD") for k, v in fp_items}
    sn_ms = {k: convex_metrics(v, "XAUUSD") for k, v in sn_items}

    hdr = f"  {'Flagship Engine':16s} | " + " | ".join(f"{k:15s}" for k, _ in sn_items)
    log(hdr)
    log("  " + "-" * (len(hdr) - 2))
    corr_matrix = {}
    for fk, _ in fp_items:
        row_s = []
        for sk, _ in sn_items:
            dc, mc = _corr_pair(fp_ms[fk], sn_ms[sk])
            corr_matrix[(fk, sk)] = (dc, mc)
            row_s.append(f"{dc:+.2f} / {mc:+.2f}  ")
        log(f"  {fk:16s} | " + " | ".join(row_s))

    log("\n  --- Intra-Sniper Daily / Monthly Correlation (S1..S6) ---")
    for i, (k1, _) in enumerate(sn_items):
        parts = []
        for j, (k2, _) in enumerate(sn_items):
            dc, mc = _corr_pair(sn_ms[k1], sn_ms[k2])
            parts.append(f"{dc:+.2f}/{mc:+.2f}")
        log(f"  {k1:14s} | " + " | ".join(f"{p:11s}" for p in parts))

    # 3. Entry Overlap & Opposite-Direction Collision Audit
    log("\n=== 3. TRADE-LEVEL OVERLAP & SIGNAL COLLISION AUDIT vs FLAGSHIP PENTA ===")
    log(f"  {'Sniper Sub':14s} | {'Trades':>6s} | {'±15m Same%':>10s} {'±15m Opp%':>10s} | {'±60m Same%':>10s} {'±60m Opp%':>10s} | {'Open Same%':>10s} {'Open Opp%':>10s}")
    overlap_res = {}
    for sk, tr in sn_items:
        ov = _overlap_stats(fp_tr1, tr)
        overlap_res[sk] = ov
        log(f"  {sk:14s} | {ov['n']:6d} | {ov['near15_same']:9.1f}% {ov['near15_opp']:9.1f}% | "
            f"{ov['near60_same']:9.1f}% {ov['near60_opp']:9.1f}% | {ov['open_same']:9.1f}% {ov['open_opp']:9.1f}%")

    # 4. Architecture x Coarse Weight Plateau Tournament (IS-First -> Blind OOS)
    archs = [
        ("H0_Bench_Trio",  ["S1_Core750", "S3_GHostH1", "S5_Range15"]),
        ("H1_Ortho_NonGB", ["S4_TrendPB", "S5_Range15", "S6_LimEMA20"]),
        ("H2_Full_Penta",  ["S1_Core750", "S3_GHostH1", "S4_TrendPB", "S5_Range15", "S6_LimEMA20"]),
        ("H2b_NoS1",       ["S3_GHostH1", "S4_TrendPB", "S5_Range15", "S6_LimEMA20"]),
        ("H2c_S4S6",       ["S4_TrendPB", "S6_LimEMA20"]),
    ]
    if d1_surv:
        best_d1_nm = next(iter(d1_surv.keys()))
        sc_sub[1.0]["D1_Top"] = _tag(d1_surv[best_d1_nm][0], "D1_Top")
        sc_sub[2.0]["D1_Top"] = _tag(d1_surv[best_d1_nm][1], "D1_Top")
        archs.append(("H3_Apex_D1", ["S1_Core750", "S3_GHostH1", "S5_Range15", "D1_Top"]))

    results = {}  # (arch, w, cap) -> dict(...)
    for anm, skeys in archs:
        for w in (0.25, 0.50, 0.75, 1.00):
            for cap in (0.0, 6.0):
                sub1 = dict(fp_sub[1.0]); sub2 = dict(fp_sub[2.0])
                for sk in skeys:
                    sub1[sk] = sc_sub[1.0][sk]
                    sub2[sk] = sc_sub[2.0][sk]
                wmap = {k: (1.0 if k in fp_sub[1.0] else w) for k in sub1}
                tr1 = simulate_multi_portfolio(sub1, cap=cap, weights=wmap)["trades"]
                tr2 = simulate_multi_portfolio(sub2, cap=cap, weights=wmap)["trades"]
                m1_f = convex_metrics(tr1, "XAUUSD")
                m2_f = convex_metrics(tr2, "XAUUSD")
                is1 = _slice_metrics(tr1, IS_LO, IS_HI, 4.0)
                is2 = _slice_metrics(tr2, IS_LO, IS_HI, 4.0)
                oo1 = _slice_metrics(tr1, OOS_LO, OOS_HI, 2.0)
                oo2 = _slice_metrics(tr2, OOS_LO, OOS_HI, 2.0)
                results[(anm, w, cap)] = dict(
                    tr1=tr1, tr2=tr2, m1=m1_f, m2=m2_f,
                    is1=is1, is2=is2, oo1=oo1, oo2=oo2,
                )

    for cap in (0.0, 6.0):
        cap_lbl = "CAP = OFF (0.0)" if cap == 0.0 else "CAP = 6.0R"
        log(f"\n=== 4A. STRICT IS (2021-2024) RANKING & WEIGHT PLATEAU — {cap_lbl} ===")
        log(f"  {'Arch':15s} {'w':>4s} | {'IS1x Net':>8s} {'PF':>5s} {'DD':>5s} {'Cal':>5s} {'Y':>3s} | "
            f"{'IS2x Net':>8s} {'PF':>5s} {'DD':>5s} {'Cal':>5s} {'Stag':>5s} {'PosM':>5s}")
        for anm, _ in archs:
            for w in (0.25, 0.50, 0.75, 1.00):
                d = results[(anm, w, cap)]
                i1, i2 = d["is1"], d["is2"]
                mark = " <-- v1.24" if (anm == "H0_Bench_Trio" and w == 0.50) else ""
                log(f"  {anm:15s} {w:4.2f} | {i1['net']:+8.1f} {i1['pf']:5.2f} {i1['dd']:5.1f} {i1['cal']:5.2f} {i1['pos_y']}/4 | "
                    f"{i2['net']:+8.1f} {i2['pf']:5.2f} {i2['dd']:5.1f} {i2['cal']:5.2f} {i2['stag_d']:4d}d {i2['pos_m']:4.1f}%{mark}")
            log("")

        log(f"=== 4B. BLIND OOS (2025-2026) & FULL 6-YEAR (2021-2026) — {cap_lbl} ===")
        log(f"  {'Arch':15s} {'w':>4s} | {'OOS1x Net':>9s} {'Cal':>5s} | {'OOS2x Net':>9s} {'Cal':>5s} | "
            f"{'6Y1x Net':>8s} {'DD':>5s} {'Cal':>5s} | {'6Y2x Net':>8s} {'PF':>4s} {'DD':>5s} {'Cal':>5s} {'Stag':>5s} {'PosM':>5s} {'Y':>3s} | 21..26 (Base)")
        for anm, _ in archs:
            for w in (0.25, 0.50, 0.75, 1.00):
                d = results[(anm, w, cap)]
                o1, o2, m1, m2 = d["oo1"], d["oo2"], d["m1"], d["m2"]
                ys = " ".join(f"{m1['years'][y]['net']:+.0f}" for y in YEARS)
                mark = " *" if (anm == "H0_Bench_Trio" and w == 0.50) else ""
                log(f"  {anm:15s} {w:4.2f} | {o1['net']:+9.1f} {o1['cal']:5.2f} | {o2['net']:+9.1f} {o2['cal']:5.2f} | "
                    f"{m1['net_r']:+8.1f} {m1['maxdd_r']:5.1f} {m1['calmar']:5.2f} | "
                    f"{m2['net_r']:+8.1f} {m2['pf']:4.2f} {m2['maxdd_r']:5.1f} {m2['calmar']:5.2f} "
                    f"{m2['max_stag_d']:4d}d {m2['pos_m_pct']:4.1f}% {m2['pos_years']}/6 | {ys}{mark}")
            log("")

    # 5. Select Best w per Architecture STRICTLY ON IS (Stress 2.0x Calmar at Cap OFF) & run 10,000x MC DD
    log("=== 5. 10,000-TRIAL MONTE CARLO DRAWDOWN (TRADE-SHUFFLE & 5-DAY BLOCK BOOTSTRAP, CAP = OFF) ===")
    mc_targets = [("H0_Bench_Trio", 0.50)]
    for anm, _ in archs:
        if anm == "H0_Bench_Trio":
            continue
        best_w = max((0.25, 0.50, 0.75, 1.00), key=lambda ww: results[(anm, ww, 0.0)]["is2"]["cal"])
        mc_targets.append((anm, best_w))
        if best_w != 0.50:
            mc_targets.append((anm, 0.50))

    mc_res = {}
    log(f"  {'Arch (IS-sel w)':22s} | {'Cost':4s} | {'Hist DD':>7s} {'Hist Cal':>8s} | {'Shuf p50':>8s} {'p95':>6s} {'p99':>6s} | {'Blk5 p50':>8s} {'p95':>6s} {'p99':>6s} | {'Cal p50':>7s} {'Cal p05':>7s}")
    for anm, ww in mc_targets:
        d = results[(anm, ww, 0.0)]
        for c_lbl, tr, mm in (("1.0x", d["tr1"], d["m1"]), ("2.0x", d["tr2"], d["m2"])):
            mc = run_mc_10k(tr, n_trials=10000, block_days=5, seed=42)
            mc_res[(anm, ww, c_lbl)] = mc
            lbl = f"{anm} w={ww:.2f}"
            log(f"  {lbl:22s} | {c_lbl:4s} | {mm['maxdd_r']:6.1f}R {mm['calmar']:8.2f} | "
                f"{mc['sh_dd_p50']:7.1f}R {mc['sh_dd_p95']:5.1f}R {mc['sh_dd_p99']:5.1f}R | "
                f"{mc['bl_dd_p50']:7.1f}R {mc['bl_dd_p95']:5.1f}R {mc['bl_dd_p99']:5.1f}R | "
                f"{mc['bl_cal_p50']:7.2f} {mc['bl_cal_p05']:7.2f}")

    log(f"\n[Drill 2 completed in {time.time() - t0:.1f}s]")
    with open(os.path.join(P10_RES, "p10_drill2_apex_anatomy.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    # Save compact pkl (metrics + top trade curves for Drill 3 & charting)
    save_obj = dict(
        corr_matrix=corr_matrix,
        overlap_res=overlap_res,
        mc_res=mc_res,
        summary={k: {sk: v[sk] for sk in ("m1", "m2", "is1", "is2", "oo1", "oo2")} for k, v in results.items()},
        h0_tr1=results[("H0_Bench_Trio", 0.50, 0.0)]["tr1"],
        h0_tr2=results[("H0_Bench_Trio", 0.50, 0.0)]["tr2"],
        h1_tr1=results[("H1_Ortho_NonGB", 0.50, 0.0)]["tr1"],
        h1_tr2=results[("H1_Ortho_NonGB", 0.50, 0.0)]["tr2"],
        h2_tr1=results[("H2_Full_Penta", 0.50, 0.0)]["tr1"],
        h2_tr2=results[("H2_Full_Penta", 0.50, 0.0)]["tr2"],
        h2_w25_tr1=results[("H2_Full_Penta", 0.25, 0.0)]["tr1"],
        h2_w25_tr2=results[("H2_Full_Penta", 0.25, 0.0)]["tr2"],
        fp_tr1=fp_tr1,
    )
    with open(os.path.join(P10_RES, "p10_drill2_apex_anatomy.pkl"), "wb") as f:
        pickle.dump(save_obj, f)


if __name__ == "__main__":
    main()
