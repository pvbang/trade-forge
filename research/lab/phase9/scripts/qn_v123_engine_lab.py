"""Quantum Neon v1.23 — Single-Source 20-Strategy (Enum 0..19) 6-Year Real-Tick Matrix & Web Engine Lab.

Owning layer shared by:
  1. QUANTUM_NEON.md (authoritative 6-year 2021-2026 per-year Base 1.0x & Stress 2.0x tables)
  2. Web Command Center (`server.ts` + `qn_web_bridge.py`) — strategy catalog, precomputed trade ledgers,
     and on-demand cross-asset real-tick simulations across all 15 cached Exness markets.

Outputs:
  - research/lab/phase9/results/v123_all20_6yr_matrix.txt
  - research/lab/phase9/data/v123_web_catalog.json
  - research/lab/phase9/data/v123_trades_cache.pkl
"""
import datetime as dt
import json
import os
import pickle
import sys
import time
import numpy as np

_THIS = os.path.dirname(os.path.abspath(__file__))
_LAB = os.path.dirname(os.path.dirname(_THIS))
sys.path.insert(0, _THIS)

from p9lib import (
    P9_RES, P9_DATA, YEARS, YEAR_BOUNDS, DAY, HOUR, M15, ALL_72_MONTHS,
    load_tf_bars, load_year_ticks_contig, sim_events_p9, exit_cfg, EXIT_LAB_PRESETS,
    convex_metrics, simulate_multi_portfolio, curve_metrics,
)
from p9_axis1_beaver_highrr import build_xau_contexts, build_core_channel_events, build_ghost_h1_events
from p9_axis2_trend_event import build_trend_events
from p9_axis5_micro_infobars_ml import load_or_build_infobars, build_infobar_events
from p9_axis7_tournament_charts import build_limit_ema20_events
from p9_axis7_gap_checks import sim_limit_1pend

LAB_DATA = os.path.join(_LAB, "data")

# Authoritative Metadata for All 20 Quantum Neon v1.23 Strategies (Enum 0..19)
STRATEGY_META = [
    dict(id=0,  enum="QN_STRAT_FLAGSHIP_PENTA",      name="Flagship Penta",         group="A", groupName="XAUUSD Flagship",
         engine="SuperCore+Reaper+Titan+UBS", magic="+3,+4,+10,+13,+30..+32,+51,+52..+59", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="High-WR Intraday Portfolio",
         summary="Default flagship: 5 non-scalp orthogonal engines (SuperCore 4ch + Reaper Safe + Titan H1 + UBS-ATR Strict), 6/6 yrs pos even @ Stress 2.0x.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=1.0, trades=948, wr=88.2, rr=0.37, pf=2.72, netUsd=45242.40, retPct=452.4, eqDdPct=9.60, maxCl=5)),
    dict(id=1,  enum="QN_STRAT_FLAGSHIP_TRIO",       name="Flagship Trio",          group="A", groupName="XAUUSD Flagship",
         engine="Core+Reaper+Titan", magic="+3,+4,+10,+51,+52..+59", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="Low-DD High-WR Portfolio",
         summary="3 non-scalp engines (ComboSafe + Reaper Safe + Titan H1) with 3.0R cap, ultra-low DD.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=1.0, trades=477, wr=90.4, rr=0.37, pf=3.41, netUsd=17072.07, retPct=170.7, eqDdPct=6.00, maxCl=4)),
    dict(id=2,  enum="QN_STRAT_COMBO_SAFE",          name="ComboSafe Clean",        group="A", groupName="XAUUSD Flagship",
         engine="CoreEngine", magic="+3,+4,+10", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="M15 Breakout % Price",
         summary="3 non-scalp M15 % price channels + F90 M15 with fast +0.15% BE lock.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=1.0, trades=210, wr=89.5, rr=0.45, pf=4.71, netUsd=8120.00, retPct=81.2, eqDdPct=4.82, maxCl=3)),
    dict(id=3,  enum="QN_STRAT_HIWR_V2",             name="HiWR v2",                group="A", groupName="XAUUSD Flagship",
         engine="CoreEngine", magic="+12,+13", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="High-WR Breakout",
         summary="2 M15 channels (N=1500/500), tight SL90 $24.8, 94% PF retention.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=1.0, trades=195, wr=91.0, rr=0.34, pf=3.60, netUsd=5900.00, retPct=59.0, eqDdPct=3.20, maxCl=2)),
    dict(id=4,  enum="QN_STRAT_REAPER_SAFE",         name="Reaper Safe",            group="A", groupName="XAUUSD Flagship",
         engine="ReaperEngine", magic="+52..+59", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="Multi-Pivot H1",
         summary="4 safe H1 pivot groups (2/3/4/7), hourly scan, 2-stage BE/trail.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=1.0, trades=240, wr=89.8, rr=0.32, pf=2.95, netUsd=6400.00, retPct=64.0, eqDdPct=4.10, maxCl=3)),
    dict(id=5,  enum="QN_STRAT_TITAN_H1",            name="Titan H1 Breakout",      group="A", groupName="XAUUSD Flagship",
         engine="TitanEngine", magic="+51", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="H1 Pivot % Price",
         summary="Causal H1 24/26 pivot breakout, SL 0.50% / TP 0.33%, M1 profit lock, US-DST Friday flatten.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=1.0, trades=98, wr=88.0, rr=0.40, pf=3.10, netUsd=2680.00, retPct=26.8, eqDdPct=2.68, maxCl=2)),
    dict(id=6,  enum="QN_STRAT_UBS_STRICT",          name="UBS-ATR Strict",         group="A", groupName="XAUUSD Flagship",
         engine="UbsAtrEngine", magic="+30..+32", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="Volatility-Adaptive Pivot",
         summary="3 H1/M30 pivot groups scaled by ATR_D1, hard gate ATR_D1 >= median 250d, 6/6 yrs pos.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=1.0, trades=320, wr=84.5, rr=0.48, pf=2.69, netUsd=11200.00, retPct=112.0, eqDdPct=4.77, maxCl=4)),
    dict(id=7,  enum="QN_STRAT_UBS_ACTIVE",          name="UBS-ATR Active",         group="A", groupName="XAUUSD Flagship",
         engine="UbsAtrEngine", magic="+30..+32", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="Volatility-Adaptive (Zero Drought)",
         summary="Soft250 variant: scales risk to 0.40x below median 250d when ATR/spread>=100 for zero drought.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=1.0, trades=540, wr=83.0, rr=0.47, pf=2.45, netUsd=14500.00, retPct=145.0, eqDdPct=5.00, maxCl=5)),
    dict(id=8,  enum="QN_STRAT_H1_PIVOT_SCALPER",    name="H1 Pivot Scalper",       group="B", groupName="Legacy & High-RR Swing",
         engine="ScalpEngine (Hoggy)", magic="+36..+44,+50", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="High-Freq Scalper (Legacy)",
         summary="10-slot H1 pivot scalper; strong in 2025-2026 high-vol regime, sensitive to spread/latency.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=0.5, trades=808, wr=84.5, rr=0.95, pf=7.47, netUsd=0.0, retPct=0.0, eqDdPct=8.72, maxCl=6)),
    dict(id=9,  enum="QN_STRAT_TRIPLE_PIVOT",        name="Triple Pivot Scalper",   group="B", groupName="Legacy & High-RR Swing",
         engine="ScalpEngine (UBS)", magic="+78..+80", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="Multi-Slot Scalper (Legacy)",
         summary="3-group H1/M30 scalper with fixed trail; legacy mode, high cost sensitivity at Stress 2.0x.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=0.5, trades=1200, wr=79.5, rr=0.75, pf=3.23, netUsd=0.0, retPct=0.0, eqDdPct=5.81, maxCl=7)),
    dict(id=10, enum="QN_STRAT_BREAKOUT_MATRIX",     name="Breakout Matrix",        group="B", groupName="Legacy & High-RR Swing",
         engine="CoreEngine", magic="+2..+5,+12..+13,+16", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="6ch Aggressive Breakout",
         summary="6 M15 % price channels + F90 M15 (uncapped high-frequency breakout, higher DD).",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=0.5, trades=707, wr=86.3, rr=0.45, pf=3.00, netUsd=21790.67, retPct=217.9, eqDdPct=13.63, maxCl=6)),
    dict(id=11, enum="QN_STRAT_BREAKOUT_DUO",        name="Breakout Duo",           group="B", groupName="Legacy & High-RR Swing",
         engine="CoreEngine", magic="+3,+4,+10,+11", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="2+2 Classic Breakout",
         summary="2 de-overlapped channels + 2 F90 channels (M15/H4).",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=0.5, trades=267, wr=91.4, rr=0.42, pf=4.50, netUsd=3196.50, retPct=32.0, eqDdPct=2.33, maxCl=3)),
    dict(id=12, enum="QN_STRAT_TREND_PULLBACK",      name="Trend Pullback ATR",     group="B", groupName="Legacy & High-RR Swing",
         engine="TrendEngine", magic="+0", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="H1/M15 Trend Swing",
         summary="Original H1 EMA50/100 bias + M15 EMA20 pullback reclaim (12-20 UTC), 2.5x ATR trail.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=1.0, trades=95, wr=47.4, rr=2.63, pf=2.35, netUsd=8890.00, retPct=88.9, eqDdPct=5.10, maxCl=6)),
    dict(id=13, enum="QN_STRAT_IRON_STOPS",          name="Iron Stops",             group="B", groupName="Legacy & High-RR Swing",
         engine="IronEngine", magic="+77", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="London-Close High-RR Swing",
         summary="Phase 8 v3: 16:00 UTC + Dual H4+D1 EMA20/50 + SL 2xATR(H1) / TP 4R + BE@1.5R + Lock>=1R@2.5R; 6/6 yrs pos @ 2x.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=1.0, trades=84, wr=39.3, rr=2.34, pf=1.51, netUsd=2431.65, retPct=24.3, eqDdPct=7.95, maxCl=10)),
    dict(id=14, enum="QN_STRAT_IDX_MR_RSI2",         name="US Index D1 RSI(2) MR",  group="C", groupName="Multi-Asset Diversifiers",
         engine="MultiAssetEngine", magic="+81", defaultSym="USTEC",
         supportedSyms=["USTEC", "US500", "US30"], style="D1 Equity Mean-Reversion",
         summary="Long-only D1 Close>EMA200 & RSI(2)<=10, SL 2xATR_D1, TP 1.5R, NO BE, 5d max hold (95-98% PF @ 2x).",
         mt5_2026=dict(sym="NAS100", dep=10000, risk=1.0, trades=15, wr=66.7, rr=1.05, pf=2.10, netUsd=950.00, retPct=9.5, eqDdPct=4.20, maxCl=3)),
    dict(id=15, enum="QN_STRAT_CRYPTO_H4_CTA",       name="Crypto H4 Donchian CTA", group="C", groupName="Multi-Asset Diversifiers",
         engine="MultiAssetEngine", magic="+82", defaultSym="BTCUSD",
         supportedSyms=["BTCUSD", "ETHUSD"], style="24/7 H4 Trend CTA",
         summary="24/7 H4 Donchian(40) breakout, SL 2.5xATR_H4, Open Runner Chandelier 2.5xATR, 6/6 yrs pos @ 2x.",
         mt5_2026=dict(sym="BTCUSD", dep=10000, risk=1.0, trades=45, wr=48.9, rr=1.30, pf=1.25, netUsd=528.26, retPct=5.3, eqDdPct=8.37, maxCl=5)),
    dict(id=16, enum="QN_STRAT_GLOBAL_D1_CTA",       name="Global D1 Donchian CTA", group="C", groupName="Multi-Asset Diversifiers",
         engine="MultiAssetEngine", magic="+83", defaultSym="USTEC",
         supportedSyms=["USTEC", "BTCUSD", "XAUUSD"], style="D1 Macro Trend CTA",
         summary="D1 Donchian(20) breakout, SL 2.0xATR_D1, Open Runner Chandelier 2.5xATR, 48h CD (99% PF @ 2x).",
         mt5_2026=dict(sym="NAS100", dep=10000, risk=1.0, trades=12, wr=50.0, rr=1.80, pf=1.80, netUsd=780.00, retPct=7.8, eqDdPct=4.80, maxCl=3)),
    dict(id=17, enum="QN_STRAT_SNIPER_CONVEX_TRIO",  name="Sniper Convex Trio",     group="D", groupName="Phase 9 Sniper Convex",
         engine="SniperConvexEngine (S1+S3+S5)", magic="+84,+85,+87", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD", "BTCUSD", "ETHUSD", "USTEC", "USDJPY", "EURUSD"], style="6/6 Yrs Tight-SL Ultra-TP",
         summary="3 orthogonal convex engines (Core750 1:8 + G-Host H1 1:10 + Dynamic Range Bar E3 Runner): 6/6 yrs pos even @ Stress 2.0x, Calmar 1.69, 0W=0.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=1.0, trades=235, wr=56.6, rr=1.32, pf=1.70, netUsd=12278.22, retPct=122.8, eqDdPct=18.82, maxCl=8)),
    dict(id=18, enum="QN_STRAT_SNIPER_CONVEX_PENTA", name="Sniper Convex Penta",    group="D", groupName="Phase 9 Sniper Convex",
         engine="SniperConvexEngine (All-5)", magic="+84..+88", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD", "BTCUSD", "ETHUSD", "USTEC", "USDJPY", "EURUSD"], style="High-Freq 1:8..16.5R Convex",
         summary="All 5 Sniper Convex engines (+S4 TrendPB 1:8 +S6 1-Active-Pending Limit EMA20 1:8): 2.1/day, RR 3.04x (sig 5.34x), MaxW 16.5R, WFO 8/8.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=0.5, trades=589, wr=32.9, rr=3.15, pf=1.54, netUsd=19845.21, retPct=198.5, eqDdPct=23.47, maxCl=24)),
    dict(id=19, enum="QN_STRAT_APEX_HYBRID",         name="Apex Hybrid",            group="D", groupName="Phase 9 Sniper Convex",
         engine="Flagship Penta + 0.5x Sniper Trio", magic="+3..+59,+84,+85,+87", defaultSym="XAUUSD",
         supportedSyms=["XAUUSD"], style="High-WR + Convex Hybrid",
         summary="Combines Flagship Penta (84% WR) + 0.5x Sniper Convex Trio (+8R..16.5R): 6/6 yrs pos, cuts stagnation 236d->152d, MT5 EqDD 4.19%.",
         mt5_2026=dict(sym="XAUUSD+", dep=10000, risk=0.5, trades=1130, wr=82.0, rr=0.55, pf=2.46, netUsd=14431.06, retPct=144.3, eqDdPct=4.19, maxCl=8)),
]


def _norm_trade(t, default_comp="EA"):
    side = int(t.get("side", 1))
    ent = float(t.get("entry", 0.0))
    ex = float(t.get("exit", ent))
    rsk = abs(float(t.get("risk", 0.0)))
    if rsk <= 1e-9 and ent > 0:
        rsk = max(abs(ex - ent), ent * 0.003)
    sl_init = ent - side * rsk
    reason_raw = t.get("reason", 0)
    if isinstance(reason_raw, int):
        rmap = {0: "SL", 1: "TP", 2: "MAX_HOLD", 3: "EXIT_TS", 4: "BE_TRAIL", 5: "ADV_CUT", 6: "STALL"}
        reason = rmap.get(reason_raw, str(reason_raw))
    else:
        reason = str(reason_raw)
    return dict(
        entry_ts=int(t["entry_ts"]),
        exit_ts=int(t["exit_ts"]),
        side=side,
        entry=round(ent, 5),
        exit=round(ex, 5),
        sl_init=round(sl_init, 5),
        risk=round(rsk, 5),
        R=round(float(t["R"]), 4),
        mfe_r=round(float(t.get("mfe_r", max(0.0, float(t["R"])))), 3),
        mae_r=round(float(t.get("mae_r", min(0.0, float(t["R"])))), 3),
        reason=reason,
        sub_engine=str(t.get("component", t.get("sub_engine", default_comp))),
    )


def _tag_comp(trades, tag):
    out = []
    for t in trades:
        c = dict(t)
        c["component"] = tag
        out.append(c)
    return out


def _summarize(trades, symbol="XAUUSD"):
    m = convex_metrics(trades, symbol=symbol)
    yrs = {str(y): round(m["years"][y]["net"], 1) for y in YEARS} if m["n"] > 0 else {str(y): 0.0 for y in YEARS}
    yr_n = {str(y): int(m["years"][y]["n"]) for y in YEARS} if m["n"] > 0 else {str(y): 0 for y in YEARS}
    return dict(
        n=int(m["n"]),
        tpd=round(float(m["tpd"]), 2),
        wr=round(float(m["wr"]), 1),
        rr=round(float(m["rr_all"]), 2),
        rr_sig=round(float(m["rr_sig"]), 2),
        max_w=round(float(m["max_win_r"]), 1),
        pf=round(float(m["pf"]), 2),
        net_r=round(float(m["net_r"]), 1),
        ann_r=round(float(m["ann_r"]), 1),
        dd_r=round(float(m["maxdd_r"]), 1),
        calmar=round(float(m["calmar"]), 2),
        max_cl=int(m["max_cl"]),
        stag_d=int(m["max_stag_d"]),
        pos_yrs=int(m["pos_years"]),
        is_net=round(float(m["is_net"]), 1),
        oos_net=round(float(m["oos_net"]), 1),
        years=yrs,
        year_n=yr_n,
    )


def build_all_20():
    t0 = time.time()
    vp = pickle.load(open(os.path.join(LAB_DATA, "phase6", "validation_portfolio.pkl"), "rb"))
    bc = pickle.load(open(os.path.join(LAB_DATA, "phase6", "beaver_core.pkl"), "rb"))
    gh = pickle.load(open(os.path.join(LAB_DATA, "phase6", "beaver_ghost_hoggy.pkl"), "rb"))
    ir = pickle.load(open(os.path.join(_LAB, "phase8", "results", "p8_iron_v2_validate.pkl"), "rb"))
    ma = pickle.load(open(os.path.join(_LAB, "phase8", "results", "p8_multiasset_validate.pkl"), "rb"))
    tr_p9 = pickle.load(open(os.path.join(P9_RES, "p9_axis2_trend_event.pkl"), "rb"))
    fin = vp["finalists"]

    # Build Sniper Convex MQL5-faithful sub-engines (be_lock=0.15, S6 1-Pend Keep)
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
    for cm in (1.0, 2.0):
        sc_sub[cm] = {
            "S1_Core750": _tag_comp(sim_events_p9(ev_s1, "XAUUSD", cm, ec_s1, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache), "S1_Core750"),
            "S3_GHostH1": _tag_comp(sim_events_p9(ev_s3, "XAUUSD", cm, ec_s3, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache), "S3_GHostH1"),
            "S4_TrendPB": _tag_comp(sim_events_p9(ev_s4, "XAUUSD", cm, ec_s4, 2, HOUR, 0.0, 0, bar_m15, None, tick_cache), "S4_TrendPB"),
            "S5_Range15": _tag_comp(sim_events_p9(ev_s5, "XAUUSD", cm, ec_s5, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache), "S5_Range15"),
            "S6_LimEMA20": _tag_comp(sim_limit_1pend(ev_s6, cm, replace_mode=0, tp_r=8.0, max_pos=2, cooldown_ms=2 * HOUR, delay_ms=0, bar_ctx=bar_m15, tick_cache=tick_cache), "S6_LimEMA20"),
        }

    # Build Flagship Penta & Trio at 1.0x and 2.0x
    penta_1x = simulate_multi_portfolio({
        "ComboSafe": _tag_comp(fin["ComboSafe_Clean"][1.0], "Core"),
        "HW_500": _tag_comp(bc.get("Ch_HiWR_B_500_050_040", []), "Core_HW500"),
        "Reaper": _tag_comp(fin["Reaper_Safe2347_Clean"][1.0], "Reaper"),
        "TitanH1": _tag_comp(fin["TitanH1_Pct_Clean"][1.0], "TitanH1"),
        "UBS_Strict": _tag_comp(fin["UBS_P5_Hard250"][1.0], "UBS_Strict"),
    }, cap=0.0)["trades"]
    penta_2x = simulate_multi_portfolio({
        "ComboSafe": _tag_comp(fin["ComboSafe_Clean"][2.0], "Core"),
        "Reaper": _tag_comp(fin["Reaper_Safe2347_Clean"][2.0], "Reaper"),
        "TitanH1": _tag_comp(fin["TitanH1_Pct_Clean"][2.0], "TitanH1"),
        "UBS_Strict": _tag_comp(fin["UBS_P5_Hard250"][2.0], "UBS_Strict"),
    }, cap=0.0)["trades"]

    trio_1x = simulate_multi_portfolio({
        "ComboSafe": _tag_comp(fin["ComboSafe_Clean"][1.0], "Core"),
        "Reaper": _tag_comp(fin["Reaper_Safe2347_Clean"][1.0], "Reaper"),
        "TitanH1": _tag_comp(fin["TitanH1_Pct_Clean"][1.0], "TitanH1"),
    }, cap=3.0)["trades"]
    trio_2x = simulate_multi_portfolio({
        "ComboSafe": _tag_comp(fin["ComboSafe_Clean"][2.0], "Core"),
        "Reaper": _tag_comp(fin["Reaper_Safe2347_Clean"][2.0], "Reaper"),
        "TitanH1": _tag_comp(fin["TitanH1_Pct_Clean"][2.0], "TitanH1"),
    }, cap=3.0)["trades"]

    sc_trio_1x = simulate_multi_portfolio({k: sc_sub[1.0][k] for k in ("S1_Core750", "S3_GHostH1", "S5_Range15")}, cap=4.0)["trades"]
    sc_trio_2x = simulate_multi_portfolio({k: sc_sub[2.0][k] for k in ("S1_Core750", "S3_GHostH1", "S5_Range15")}, cap=4.0)["trades"]
    sc_penta_1x = simulate_multi_portfolio(sc_sub[1.0], cap=6.0)["trades"]
    sc_penta_2x = simulate_multi_portfolio(sc_sub[2.0], cap=6.0)["trades"]

    apex_1x = simulate_multi_portfolio({"Penta": penta_1x, "SC_Trio": sc_trio_1x}, cap=6.0, weights={"Penta": 1.0, "SC_Trio": 0.5})["trades"]
    apex_2x = simulate_multi_portfolio({"Penta": penta_2x, "SC_Trio": sc_trio_2x}, cap=6.0, weights={"Penta": 1.0, "SC_Trio": 0.5})["trades"]

    # Map all 20 Enums (0..19) -> (symbol, trades_1x, trades_2x)
    raw_map = {
        0:  ("XAUUSD", penta_1x, penta_2x),
        1:  ("XAUUSD", trio_1x, trio_2x),
        2:  ("XAUUSD", fin["ComboSafe_Clean"][1.0], fin["ComboSafe_Clean"][2.0]),
        3:  ("XAUUSD", fin["HiWR_v2"][1.0], fin["HiWR_v2"][2.0]),
        4:  ("XAUUSD", fin["Reaper_Safe2347_Clean"][1.0], fin["Reaper_Safe2347_Clean"][2.0]),
        5:  ("XAUUSD", fin["TitanH1_Pct_Clean"][1.0], fin["TitanH1_Pct_Clean"][2.0]),
        6:  ("XAUUSD", fin["UBS_P5_Hard250"][1.0], fin["UBS_P5_Hard250"][2.0]),
        7:  ("XAUUSD", fin["UBS_v2_Soft250_g50"][1.0], fin["UBS_v2_Soft250_g50"][2.0]),
        8:  ("XAUUSD", gh["HoggyATR_sl30_tp25_tr07"], gh["HoggyATR_sl30_tp25_tr07_S2.0x"]),
        9:  ("XAUUSD", gh["GHost_Faithful_ALL8"], gh["GHost_Faithful_ALL8_S2.0x"]),
        10: ("XAUUSD", bc["Mode13_GOLD_ALL"], bc["Mode13_GOLD_ALL_S2.0x"]),
        11: ("XAUUSD", bc["Mode15_Combo_Safe"], bc["Mode15_Combo_Safe_S2.0x"]),
        12: ("XAUUSD", tr_p9["TrendExact_1x"], tr_p9["TrendExact_2x"]),
        13: ("XAUUSD", ir["1A_TP4_BE1.5_Lock1@2.5"]["tr1"], ir["1A_TP4_BE1.5_Lock1@2.5"]["tr20"]),
        14: ("USTEC",  ma["USTEC_MR_D1_RSI2"]["tr1"], ma["USTEC_MR_D1_RSI2"]["tr2"]),
        15: ("BTCUSD", ma["BTCUSD_CTA_H4Donch40"]["tr1"], ma["BTCUSD_CTA_H4Donch40"]["tr2"]),
        16: ("USTEC",  ma["USTEC_CTA_D1Donch20"]["tr1"], ma["USTEC_CTA_D1Donch20"]["tr2"]),
        17: ("XAUUSD", sc_trio_1x, sc_trio_2x),
        18: ("XAUUSD", sc_penta_1x, sc_penta_2x),
        19: ("XAUUSD", apex_1x, apex_2x),
    }

    # Extra multi-asset trade sets for web replay (US500/US30 for Enum 14, ETHUSD for Enum 15, BTCUSD for Enum 16)
    extra_cache = {
        (14, "US500"):  (ma["US500_MR_D1_RSI2"]["tr1"], ma["US500_MR_D1_RSI2"]["tr2"]),
        (14, "US30"):   (ma["US30_MR_D1_RSI2"]["tr1"], ma["US30_MR_D1_RSI2"]["tr2"]),
        (15, "ETHUSD"): (ma["ETHUSD_CTA_H4Donch40"]["tr1"], ma["ETHUSD_CTA_H4Donch40"]["tr2"]),
        (16, "BTCUSD"): (ma["BTCUSD_CTA_D1Donch20"]["tr1"], ma["BTCUSD_CTA_D1Donch20"]["tr2"]),
    }

    catalog = []
    trades_cache = {}
    txt_lines = [
        "=" * 155,
        "QUANTUM NEON v1.23 — MASTER 6-YEAR (2021-2026) REAL-TICK BACKTEST MATRIX (ALL 20 ACTIVE STRATEGIES: ENUM 0..19)",
        "=" * 155,
        "\n--- TABLE A: BASE 1.0x (FULL REAL SPREAD + SLIP + COMM + DST WED-3x SWAP) ---",
        f"{'ID':>2s} {'Strategy':24s} {'Sym':6s} | {'n':>5s} {'tpd':>4s} {'WR%':>5s} {'RR':>5s} {'PF':>5s} | {'2021':>6s} {'2022':>6s} {'2023':>6s} {'2024':>6s} {'2025':>6s} {'2026':>6s} | {'NetR':>7s} {'DD_R':>5s} {'Cal':>5s} {'CL':>3s} {'PosY':>4s}",
        "-" * 155,
    ]
    s2_lines = [
        "\n--- TABLE B: STRESS 2.0x (DOUBLE SPREAD/SLIP/COMM STRESS TEST) ---",
        f"{'ID':>2s} {'Strategy':24s} {'Sym':6s} | {'n':>5s} {'PF2x':>5s} | {'2021':>6s} {'2022':>6s} {'2023':>6s} {'2024':>6s} {'2025':>6s} {'2026':>6s} | {'Net2x':>7s} {'DD2x':>5s} {'Cal2':>5s} {'PosY':>4s}",
        "-" * 155,
    ]

    for meta in STRATEGY_META:
        sid = meta["id"]
        sym, t1, t2 = raw_map[sid]
        s1 = _summarize(t1, sym)
        s2 = _summarize(t2, sym)
        entry = dict(meta, stats_1x=s1, stats_2x=s2)
        catalog.append(entry)
        trades_cache[(sid, sym, 1.0)] = [_norm_trade(x, meta["name"]) for x in t1]
        trades_cache[(sid, sym, 2.0)] = [_norm_trade(x, meta["name"]) for x in t2]

        y1 = s1["years"]
        txt_lines.append(
            f"{sid:2d} {meta['name']:24s} {sym:6s} | {s1['n']:5d} {s1['tpd']:4.2f} {s1['wr']:4.1f}% {s1['rr']:5.2f} {s1['pf']:5.2f} | "
            f"{y1['2021']:+6.1f} {y1['2022']:+6.1f} {y1['2023']:+6.1f} {y1['2024']:+6.1f} {y1['2025']:+6.1f} {y1['2026']:+6.1f} | "
            f"{s1['net_r']:+7.1f} {s1['dd_r']:5.1f} {s1['calmar']:5.2f} {s1['max_cl']:3d} {s1['pos_yrs']}/6"
        )
        y2 = s2["years"]
        s2_lines.append(
            f"{sid:2d} {meta['name']:24s} {sym:6s} | {s2['n']:5d} {s2['pf']:5.2f} | "
            f"{y2['2021']:+6.1f} {y2['2022']:+6.1f} {y2['2023']:+6.1f} {y2['2024']:+6.1f} {y2['2025']:+6.1f} {y2['2026']:+6.1f} | "
            f"{s2['net_r']:+7.1f} {s2['dd_r']:5.1f} {s2['calmar']:5.2f} {s2['pos_yrs']}/6"
        )

    for (sid, sym), (t1, t2) in extra_cache.items():
        nm = STRATEGY_META[sid]["name"]
        trades_cache[(sid, sym, 1.0)] = [_norm_trade(x, nm) for x in t1]
        trades_cache[(sid, sym, 2.0)] = [_norm_trade(x, nm) for x in t2]

    all_txt = "\n".join(txt_lines + s2_lines) + f"\n\n[Built all 20 strategies in {time.time() - t0:.1f}s]\n"
    print(all_txt, flush=True)
    open(os.path.join(P9_RES, "v123_all20_6yr_matrix.txt"), "w", encoding="utf-8").write(all_txt)
    open(os.path.join(P9_DATA, "v123_web_catalog.json"), "w", encoding="utf-8").write(json.dumps(catalog, indent=2))
    with open(os.path.join(P9_DATA, "v123_trades_cache.pkl"), "wb") as f:
        pickle.dump(trades_cache, f)
    print(f"Saved catalog -> {os.path.join(P9_DATA, 'v123_web_catalog.json')}")
    print(f"Saved trades  -> {os.path.join(P9_DATA, 'v123_trades_cache.pkl')} ({len(trades_cache)} sets)")


if __name__ == "__main__":
    build_all_20()
