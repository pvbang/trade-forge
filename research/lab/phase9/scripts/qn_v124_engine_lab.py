#!/usr/bin/env python3
"""Quantum Neon v1.26 — Single-Source 20-Strategy (6 Groups, Enum 0..19) 6-Year Real-Tick Lab & Catalog Builder.

Owning layer shared by:
  1. QUANTUM_NEON.md & v124_fair_benchmark.md (6-year 2021-2026 Base 1.0x & Stress 2.0x tables,
     including Cap OFF vs Cap 6.0R for all 5 multi-engine portfolios and Correlation vs Flagship Penta)
  2. Web Command Center (`server.ts` + `qn_web_bridge.py` + `src/`) — strategy catalog, precomputed
     real-tick trade ledgers, and merged MT5 Model=4 2026 Fair Benchmark matrix.

Usage:
  python research/lab/phase9/scripts/qn_v124_engine_lab.py
  python research/lab/phase9/scripts/qn_v124_engine_lab.py --merge-mt5 research/lab/phase9/results/v124_mt5_fair_results.jsonl
"""
import argparse
import json
import os
import pickle
import re
import sys
import time
import numpy as np

_THIS = os.path.dirname(os.path.abspath(__file__))
_LAB = os.path.dirname(os.path.dirname(_THIS))
_ROOT = os.path.dirname(os.path.dirname(_LAB))
sys.path.insert(0, _THIS)

from p9lib import (
    P9_RES, P9_DATA, YEARS, HOUR, ALL_72_MONTHS,
    load_year_ticks_contig, sim_events_p9, exit_cfg, EXIT_LAB_PRESETS,
    convex_metrics, simulate_multi_portfolio,
)
from p9_axis1_beaver_highrr import build_xau_contexts, build_core_channel_events, build_ghost_h1_events
from p9_axis2_trend_event import build_trend_events
from p9_axis5_micro_infobars_ml import load_or_build_infobars, build_infobar_events
from p9_axis7_tournament_charts import build_limit_ema20_events
from p9_axis7_gap_checks import sim_limit_1pend

LAB_DATA = os.path.join(_LAB, "data")
_EA_DIR = os.path.join(_ROOT, "ea", "QuantumNeon")
_MQ5_CANDS = sorted(f for f in os.listdir(_EA_DIR) if f.lower().endswith(".mq5")) if os.path.isdir(_EA_DIR) else []
MQ5_PATH = os.path.join(_EA_DIR, _MQ5_CANDS[-1] if _MQ5_CANDS else "Quantum Neon v1.26.mq5")
CATALOG_PATH = os.path.join(P9_DATA, "v125_web_catalog.json")
TRADES_CACHE_PATH = os.path.join(P9_DATA, "v125_trades_cache.pkl")
MATRIX_TXT_PATH = os.path.join(P9_RES, "v125_all20_6yr_matrix.txt")
V124_CATALOG_PATH = os.path.join(P9_DATA, "v124_web_catalog.json")
V124_TRADES_CACHE_PATH = os.path.join(P9_DATA, "v124_trades_cache.pkl")

PORTABLE_ENUMS = {
    "QN_STRAT_SNIPER_CONVEX_PENTA",
    "QN_STRAT_SNIPER_CONVEX_TRIO",
    "QN_STRAT_IRON_STOPS",
    "QN_STRAT_TREND_PULLBACK",
    "QN_STRAT_IDX_MR_RSI2",
    "QN_STRAT_CRYPTO_H4_CTA",
    "QN_STRAT_GLOBAL_D1_CTA",
}

MULTI_ENGINE_ENUMS = {
    "QN_STRAT_FLAGSHIP_PENTA",
    "QN_STRAT_FLAGSHIP_TRIO",
    "QN_STRAT_SNIPER_CONVEX_PENTA",
    "QN_STRAT_SNIPER_CONVEX_TRIO",
    "QN_STRAT_APEX_HYBRID",
}

# Authoritative Metadata for All 20 Quantum Neon v1.26 Strategies (6 Groups, Enum 0..19)
STRATEGY_META = [
    # --- Group 1: [HYBRID] High-WR + High-RR (0, default) ---
    dict(id=0, enum="QN_STRAT_APEX_HYBRID", name="Apex Hybrid",
         dropdownLabel="[HYBRID] Apex Hybrid (Penta + 0.5x Sniper Trio) (default)",
         group="HYBRID", groupBadge="[HYBRID]", groupOrder=1, groupName="High-WR + High-RR Hybrid",
         engine="Flagship Penta + 0.5x Sniper Trio", magic="+3..+59,+84,+85,+87",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=False, isMultiEngine=True,
         style="High-WR + Convex Hybrid (v1.26 Default)",
         summary="v1.26 Overall Champion (Enum 0 default): Flagship Penta + 0.5x Sniper Trio. Beats Penta on MT5 Fixed (+$61k), Risk 1% (+705%, Calmar 59.4, PF Ret 89%), and 6Y Stress 2x (Calmar 3.31, Stag 130d)."),

    # --- Group 2: [FLAGSHIP] Intraday High-WR (1..6) ---
    dict(id=1, enum="QN_STRAT_FLAGSHIP_PENTA", name="Flagship Penta",
         dropdownLabel="[FLAGSHIP] Penta - All-5 High-WR Core",
         group="FLAGSHIP", groupBadge="[FLAGSHIP]", groupOrder=2, groupName="Intraday High-WR Flagship",
         engine="SuperCore+Reaper+Titan+UBS", magic="+3,+4,+10,+13,+30..+32,+51,+52..+59",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=False, isMultiEngine=True,
         style="High-WR Intraday Portfolio",
         summary="Conservative High-WR Core: 5 non-scalp orthogonal engines, 6/6 yrs pos @ Stress 2.0x, lowest EqDD (9.60% @ 1% / 2.55% @ FTMO)."),
    dict(id=2, enum="QN_STRAT_FLAGSHIP_TRIO", name="Flagship Trio",
         dropdownLabel="[FLAGSHIP] Trio - Core 3-Engine Balanced",
         group="FLAGSHIP", groupBadge="[FLAGSHIP]", groupOrder=2, groupName="Intraday High-WR Flagship",
         engine="Core+Reaper+Titan", magic="+3,+4,+10,+51,+52..+59",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=False, isMultiEngine=True,
         style="Low-DD High-WR Portfolio",
         summary="3 non-scalp engines (ComboSafe Clean + Reaper Safe + Titan H1), ultra-low DD & balanced risk profile."),
    dict(id=3, enum="QN_STRAT_COMBO_SAFE", name="ComboSafe Clean",
         dropdownLabel="[FLAGSHIP] ComboSafe Clean (Core 3ch)",
         group="FLAGSHIP", groupBadge="[FLAGSHIP]", groupOrder=2, groupName="Intraday High-WR Flagship",
         engine="CoreEngine", magic="+3,+4,+10",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=False, isMultiEngine=False,
         style="M15 Breakout % Price",
         summary="3 non-scalp M15 % price channels + F90 M15 with fast +0.15% BE lock."),
    dict(id=4, enum="QN_STRAT_HIWR_V2", name="HiWR v2",
         dropdownLabel="[FLAGSHIP] HiWR v2 (Core 2ch, Low DD)",
         group="FLAGSHIP", groupBadge="[FLAGSHIP]", groupOrder=2, groupName="Intraday High-WR Flagship",
         engine="CoreEngine", magic="+12,+13",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=False, isMultiEngine=False,
         style="High-WR Breakout",
         summary="2 M15 channels (N=1500/500), tight SL90 $24.8, ultra-low consecutive losses."),
    dict(id=5, enum="QN_STRAT_REAPER_SAFE", name="Reaper Safe",
         dropdownLabel="[FLAGSHIP] Reaper Safe (Multi-Pivot H1)",
         group="FLAGSHIP", groupBadge="[FLAGSHIP]", groupOrder=2, groupName="Intraday High-WR Flagship",
         engine="ReaperEngine", magic="+52..+59",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=False, isMultiEngine=False,
         style="Multi-Pivot H1",
         summary="4 safe H1 pivot groups (2/3/4/7), hourly scan, 2-stage BE/trail."),
    dict(id=6, enum="QN_STRAT_TITAN_H1", name="Titan H1 Breakout",
         dropdownLabel="[FLAGSHIP] Titan H1 Breakout (% Price)",
         group="FLAGSHIP", groupBadge="[FLAGSHIP]", groupOrder=2, groupName="Intraday High-WR Flagship",
         engine="TitanEngine", magic="+51",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=False, isMultiEngine=False,
         style="H1 Pivot % Price",
         summary="Causal H1 24/26 pivot breakout, SL 0.50% / TP 0.33%, M1 profit lock, US-DST Friday flatten."),

    # --- Group 3: [SNIPER] High-R:R Convex (7..8) ---
    dict(id=7, enum="QN_STRAT_SNIPER_CONVEX_PENTA", name="Sniper Convex Penta",
         dropdownLabel="[SNIPER] Convex Penta (5-Engine High-RR)",
         group="SNIPER", groupBadge="[SNIPER]", groupOrder=3, groupName="High-R:R Convex Suite",
         engine="SniperConvexEngine (All-5)", magic="+84..+88",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD", "BTCUSD", "ETHUSD", "USTEC", "USDJPY", "EURUSD"],
         portable=True, isMultiEngine=True,
         style="High-Freq 1:8..16.5R Convex",
         summary="All 5 Sniper Convex engines (S1 Core750 + S3 G-Host + S4 TrendPB 1:8 + S5 RangeBar E3 Runner + S6 Limit EMA20 1:8): 2.1/day, latency-resilient."),
    dict(id=8, enum="QN_STRAT_SNIPER_CONVEX_TRIO", name="Sniper Convex Trio",
         dropdownLabel="[SNIPER] Convex Trio (3-Engine Balanced)",
         group="SNIPER", groupBadge="[SNIPER]", groupOrder=3, groupName="High-R:R Convex Suite",
         engine="SniperConvexEngine (S1+S3+S5)", magic="+84,+85,+87",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD", "BTCUSD", "ETHUSD", "USTEC", "USDJPY", "EURUSD"],
         portable=True, isMultiEngine=True,
         style="6/6 Yrs Tight-SL Ultra-TP",
         summary="3 orthogonal convex engines (S1 Core750 1:8 + S3 G-Host H1 1:10 + S5 Dynamic Range Bar E3 Runner): 6/6 yrs pos even @ Stress 2.0x."),

    # --- Group 4: [ATR-ADAPT] Volatility-Adaptive Semi-Scalp (9..10) ---
    dict(id=9, enum="QN_STRAT_UBS_STRICT", name="UBS-ATR Strict",
         dropdownLabel="[ATR-ADAPT] UBS-ATR Strict (6/6 Yrs, Low DD)",
         group="ATR_ADAPT", groupBadge="[ATR-ADAPT]", groupOrder=4, groupName="Volatility-Adaptive Semi-Scalp",
         engine="UbsAtrEngine", magic="+30..+32",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=False, isMultiEngine=False,
         style="Volatility-Adaptive Pivot",
         summary="3 H1/M30 pivot groups scaled by ATR_D1, hard gate ATR_D1 >= median 250d, 6/6 yrs pos @ Base 1.0x."),
    dict(id=10, enum="QN_STRAT_UBS_ACTIVE", name="UBS-ATR Active",
         dropdownLabel="[ATR-ADAPT] UBS-ATR Active (Soft250, Zero Drought)",
         group="ATR_ADAPT", groupBadge="[ATR-ADAPT]", groupOrder=4, groupName="Volatility-Adaptive Semi-Scalp",
         engine="UbsAtrEngine", magic="+30..+32",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=False, isMultiEngine=False,
         style="Volatility-Adaptive (Zero Drought)",
         summary="Soft250 variant: scales risk to 0.40x below median 250d when ATR/spread>=100 for zero drought."),

    # --- Group 5: [SWING / MULTI] Long-Hold & Multi-Asset (11..15) ---
    dict(id=11, enum="QN_STRAT_IRON_STOPS", name="Iron Stops",
         dropdownLabel="[SWING] Iron Stops (XAU London Close, High-RR)",
         group="SWING_MULTI", groupBadge="[SWING / MULTI]", groupOrder=5, groupName="Swing & Multi-Asset",
         engine="IronEngine", magic="+77",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=True, isMultiEngine=False,
         style="London-Close High-RR Swing",
         summary="Phase 8 v3: 16:00 UTC + Dual H4+D1 EMA20/50 + SL 2xATR(H1) / TP 4R + BE@1.5R + Lock>=1R@2.5R; 6/6 yrs pos @ 2.0x."),
    dict(id=12, enum="QN_STRAT_TREND_PULLBACK", name="Trend Pullback ATR",
         dropdownLabel="[SWING] Trend Pullback ATR (XAU H1/M15)",
         group="SWING_MULTI", groupBadge="[SWING / MULTI]", groupOrder=5, groupName="Swing & Multi-Asset",
         engine="TrendEngine", magic="+0",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=True, isMultiEngine=False,
         style="H1/M15 Trend Swing",
         summary="Original H1 EMA50/100 bias + M15 EMA20 pullback reclaim (12-20 UTC), 2.5x ATR trail."),
    dict(id=13, enum="QN_STRAT_IDX_MR_RSI2", name="US Index D1 RSI(2) MR",
         dropdownLabel="[MULTI] US Index D1 RSI(2) MR (USTEC/US500/US30)",
         group="SWING_MULTI", groupBadge="[SWING / MULTI]", groupOrder=5, groupName="Swing & Multi-Asset",
         engine="MultiAssetEngine", magic="+81",
         defaultSym="USTEC", mt5Sym="NAS100", supportedSyms=["USTEC", "US500", "US30"], portable=True, isMultiEngine=False,
         style="D1 Equity Mean-Reversion",
         summary="Long-only D1 Close>EMA200 & RSI(2)<=10, SL 2xATR_D1, TP 1.5R, NO BE, 5d max hold (slippage-immune)."),
    dict(id=14, enum="QN_STRAT_CRYPTO_H4_CTA", name="Crypto H4 Donchian CTA",
         dropdownLabel="[MULTI] Crypto H4 Donchian CTA (BTCUSD)",
         group="SWING_MULTI", groupBadge="[SWING / MULTI]", groupOrder=5, groupName="Swing & Multi-Asset",
         engine="MultiAssetEngine", magic="+82",
         defaultSym="BTCUSD", mt5Sym="BTCUSD", supportedSyms=["BTCUSD", "ETHUSD"], portable=True, isMultiEngine=False,
         style="24/7 H4 Trend CTA",
         summary="24/7 H4 Donchian(40) breakout, SL 2.5xATR_H4, Open Runner Chandelier 2.5xATR, 6/6 yrs pos @ 2.0x."),
    dict(id=15, enum="QN_STRAT_GLOBAL_D1_CTA", name="Global D1 Donchian CTA",
         dropdownLabel="[MULTI] Global D1 Donchian CTA (USTEC/BTCUSD)",
         group="SWING_MULTI", groupBadge="[SWING / MULTI]", groupOrder=5, groupName="Swing & Multi-Asset",
         engine="MultiAssetEngine", magic="+83",
         defaultSym="USTEC", mt5Sym="NAS100", supportedSyms=["USTEC", "BTCUSD", "XAUUSD"], portable=True, isMultiEngine=False,
         style="D1 Macro Trend CTA",
         summary="D1 Donchian(20) breakout, SL 2.0xATR_D1, Open Runner Chandelier 2.5xATR, 48h CD (99% PF @ 2.0x)."),

    # --- Group 6: [LEGACY / SCALP!] Legacy & Ultra-Short Scalping (16..19) ---
    dict(id=16, enum="QN_STRAT_BREAKOUT_DUO", name="Breakout Duo",
         dropdownLabel="[LEGACY] Breakout Duo (2+2 F90)",
         group="LEGACY_SCALP", groupBadge="[LEGACY / SCALP!]", groupOrder=6, groupName="Legacy & Ultra-Short Scalping",
         engine="CoreEngine", magic="+3,+4,+10,+11",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=False, isMultiEngine=False,
         style="2+2 Classic Breakout",
         summary="2 de-overlapped channels + 2 F90 channels (M15/H4); legacy breakout baseline."),
    dict(id=17, enum="QN_STRAT_BREAKOUT_MATRIX", name="Breakout Matrix",
         dropdownLabel="[LEGACY] Breakout Matrix (6ch+F90, High DD)",
         group="LEGACY_SCALP", groupBadge="[LEGACY / SCALP!]", groupOrder=6, groupName="Legacy & Ultra-Short Scalping",
         engine="CoreEngine", magic="+2..+5,+12..+13,+16",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=False, isMultiEngine=False,
         style="6ch Aggressive Breakout",
         summary="6 M15 % price channels + F90 M15 (uncapped high-frequency breakout, higher DD)."),
    dict(id=18, enum="QN_STRAT_H1_PIVOT_SCALPER", name="H1 Pivot Scalper",
         dropdownLabel="[SCALP!] H1 Pivot Scalper (Avg 1m, Ping <5ms)",
         group="LEGACY_SCALP", groupBadge="[LEGACY / SCALP!]", groupOrder=6, groupName="Legacy & Ultra-Short Scalping",
         engine="ScalpEngine (Hoggy)", magic="+36..+44,+50",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=False, isMultiEngine=False,
         style="Ultra-Short Scalper (Ping <5ms)",
         summary="WARNING: 10-slot H1 pivot ultra-short scalper; highly sensitive to spread/latency & Stress 2.0x."),
    dict(id=19, enum="QN_STRAT_TRIPLE_PIVOT", name="Triple Pivot Scalper",
         dropdownLabel="[SCALP!] Triple Pivot Scalper (Avg 47s, Ping <5ms)",
         group="LEGACY_SCALP", groupBadge="[LEGACY / SCALP!]", groupOrder=6, groupName="Legacy & Ultra-Short Scalping",
         engine="ScalpEngine (UBS)", magic="+78..+80",
         defaultSym="XAUUSD", mt5Sym="XAUUSD+", supportedSyms=["XAUUSD"], portable=False, isMultiEngine=False,
         style="Ultra-Short Scalper (Ping <5ms)",
         summary="WARNING: 3-group H1/M30 ultra-short scalper; negative across 2021-2025 & severe latency decay."),
]


def verify_mq5_contract():
    src = open(MQ5_PATH, "r", encoding="utf-8").read()
    m = re.search(r"enum\s+ENUM_QN_STRATEGY\s*\{(.*?)\};", src, re.S)
    assert m, f"ENUM_QN_STRATEGY not found in {MQ5_PATH}"
    parsed = {int(em.group(2)): em.group(1) for em in re.finditer(r"(QN_STRAT_\w+)\s*=\s*(\d+)", m.group(1))}
    assert len(parsed) == 20 and sorted(parsed.keys()) == list(range(20)), f"Bad enum map: {parsed}"
    for meta in STRATEGY_META:
        assert parsed[meta["id"]] == meta["enum"], f"Mismatch id={meta['id']}: meta={meta['enum']} vs mq5={parsed[meta['id']]}"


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


def _corr_pair(m_a, m_b):
    d_a, d_b = m_a["daily_r"], m_b["daily_r"]
    mo_a = np.array([m_a["monthly_r"][k] for k in ALL_72_MONTHS], dtype=np.float64)
    mo_b = np.array([m_b["monthly_r"][k] for k in ALL_72_MONTHS], dtype=np.float64)
    dc = float(np.corrcoef(d_a, d_b)[0, 1]) if (np.std(d_a) > 1e-12 and np.std(d_b) > 1e-12) else 0.0
    mc = float(np.corrcoef(mo_a, mo_b)[0, 1]) if (np.std(mo_a) > 1e-12 and np.std(mo_b) > 1e-12) else 0.0
    return round(dc, 3), round(mc, 3)


def _summarize(trades, symbol="XAUUSD", penta_ref_m=None):
    m = convex_metrics(trades, symbol=symbol)
    yrs = {str(y): round(m["years"][y]["net"], 1) for y in YEARS} if m["n"] > 0 else {str(y): 0.0 for y in YEARS}
    yr_n = {str(y): int(m["years"][y]["n"]) for y in YEARS} if m["n"] > 0 else {str(y): 0 for y in YEARS}
    if trades:
        avg_hold_min = float(np.mean([max(0.0, (t["exit_ts"] - t["entry_ts"]) / 60000.0) for t in trades]))
    else:
        avg_hold_min = 0.0
    dc, mc = _corr_pair(m, penta_ref_m) if (penta_ref_m is not None and m["n"] > 0) else (1.0, 1.0)
    return dict(
        n=int(m["n"]),
        tpd=round(float(m["tpd"]), 2),
        min_n_mo=int(m["min_n_mo"]),
        avg_hold_min=round(avg_hold_min, 1),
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
        pos_m_pct=round(float(m["pos_m_pct"]), 1),
        pos_yrs=int(m["pos_years"]),
        is_net=round(float(m["is_net"]), 1),
        oos_net=round(float(m["oos_net"]), 1),
        corr_daily_penta=dc,
        corr_monthly_penta=mc,
        years=yrs,
        year_n=yr_n,
    ), m


def fmt_hold(mins):
    if mins < 60:
        return f"{mins:.0f}m"
    h = mins / 60.0
    if h < 24:
        return f"{h:.1f}h"
    return f"{h / 24.0:.1f}d"


def build_all_20():
    verify_mq5_contract()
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

    # Build ALL 5 Multi-Engine Portfolios cleanly from RAW sub-engines at BOTH Cap=OFF (0.0) and Cap=6.0R
    def _port(cm, cap_r):
        fp_sub = {
            "ComboSafe": _tag_comp(fin["ComboSafe_Clean"][cm], "Core"),
            "Reaper": _tag_comp(fin["Reaper_Safe2347_Clean"][cm], "Reaper"),
            "TitanH1": _tag_comp(fin["TitanH1_Pct_Clean"][cm], "TitanH1"),
            "UBS_Strict": _tag_comp(fin["UBS_P5_Hard250"][cm], "UBS_Strict"),
        }
        ft_sub = {
            "ComboSafe": _tag_comp(fin["ComboSafe_Clean"][cm], "Core"),
            "Reaper": _tag_comp(fin["Reaper_Safe2347_Clean"][cm], "Reaper"),
            "TitanH1": _tag_comp(fin["TitanH1_Pct_Clean"][cm], "TitanH1"),
        }
        sc_trio_sub = {k: sc_sub[cm][k] for k in ("S1_Core750", "S3_GHostH1", "S5_Range15")}
        apex_sub = dict(fp_sub)
        apex_sub.update(sc_trio_sub)
        apex_w = {k: 1.0 for k in fp_sub}
        for k in sc_trio_sub:
            apex_w[k] = 0.50

        return dict(
            FLAGSHIP_PENTA=simulate_multi_portfolio(fp_sub, cap=cap_r)["trades"],
            FLAGSHIP_TRIO=simulate_multi_portfolio(ft_sub, cap=cap_r)["trades"],
            SNIPER_PENTA=simulate_multi_portfolio(sc_sub[cm], cap=cap_r)["trades"],
            SNIPER_TRIO=simulate_multi_portfolio(sc_trio_sub, cap=cap_r)["trades"],
            APEX_HYBRID=simulate_multi_portfolio(apex_sub, cap=cap_r, weights=apex_w)["trades"],
        )

    p1_c0 = _port(1.0, 0.0)
    p2_c0 = _port(2.0, 0.0)
    p1_c6 = _port(1.0, 6.0)
    p2_c6 = _port(2.0, 6.0)

    # Map all 20 v1.25+ Enums (0..19) -> (symbol, trades_1x_c0, trades_2x_c0, trades_1x_c6, trades_2x_c6)
    raw_map = {
        0:  ("XAUUSD", p1_c0["APEX_HYBRID"],    p2_c0["APEX_HYBRID"],    p1_c6["APEX_HYBRID"],    p2_c6["APEX_HYBRID"]),
        1:  ("XAUUSD", p1_c0["FLAGSHIP_PENTA"], p2_c0["FLAGSHIP_PENTA"], p1_c6["FLAGSHIP_PENTA"], p2_c6["FLAGSHIP_PENTA"]),
        2:  ("XAUUSD", p1_c0["FLAGSHIP_TRIO"],  p2_c0["FLAGSHIP_TRIO"],  p1_c6["FLAGSHIP_TRIO"],  p2_c6["FLAGSHIP_TRIO"]),
        3:  ("XAUUSD", fin["ComboSafe_Clean"][1.0], fin["ComboSafe_Clean"][2.0], None, None),
        4:  ("XAUUSD", fin["HiWR_v2"][1.0], fin["HiWR_v2"][2.0], None, None),
        5:  ("XAUUSD", fin["Reaper_Safe2347_Clean"][1.0], fin["Reaper_Safe2347_Clean"][2.0], None, None),
        6:  ("XAUUSD", fin["TitanH1_Pct_Clean"][1.0], fin["TitanH1_Pct_Clean"][2.0], None, None),
        7:  ("XAUUSD", p1_c0["SNIPER_PENTA"],   p2_c0["SNIPER_PENTA"],   p1_c6["SNIPER_PENTA"],   p2_c6["SNIPER_PENTA"]),
        8:  ("XAUUSD", p1_c0["SNIPER_TRIO"],    p2_c0["SNIPER_TRIO"],    p1_c6["SNIPER_TRIO"],    p2_c6["SNIPER_TRIO"]),
        9:  ("XAUUSD", fin["UBS_P5_Hard250"][1.0], fin["UBS_P5_Hard250"][2.0], None, None),
        10: ("XAUUSD", fin["UBS_v2_Soft250_g50"][1.0], fin["UBS_v2_Soft250_g50"][2.0], None, None),
        11: ("XAUUSD", ir["1A_TP4_BE1.5_Lock1@2.5"]["tr1"], ir["1A_TP4_BE1.5_Lock1@2.5"]["tr20"], None, None),
        12: ("XAUUSD", tr_p9["TrendExact_1x"], tr_p9["TrendExact_2x"], None, None),
        13: ("USTEC",  ma["USTEC_MR_D1_RSI2"]["tr1"], ma["USTEC_MR_D1_RSI2"]["tr2"], None, None),
        14: ("BTCUSD", ma["BTCUSD_CTA_H4Donch40"]["tr1"], ma["BTCUSD_CTA_H4Donch40"]["tr2"], None, None),
        15: ("USTEC",  ma["USTEC_CTA_D1Donch20"]["tr1"], ma["USTEC_CTA_D1Donch20"]["tr2"], None, None),
        16: ("XAUUSD", bc["Mode15_Combo_Safe"], bc["Mode15_Combo_Safe_S2.0x"], None, None),
        17: ("XAUUSD", bc["Mode13_GOLD_ALL"], bc["Mode13_GOLD_ALL_S2.0x"], None, None),
        18: ("XAUUSD", gh["HoggyATR_sl30_tp25_tr07"], gh["HoggyATR_sl30_tp25_tr07_S2.0x"], None, None),
        19: ("XAUUSD", gh["GHost_Faithful_ALL8"], gh["GHost_Faithful_ALL8_S2.0x"], None, None),
    }

    # Extra multi-asset cached trade sets (keyed by v1.25+ enum IDs: 13=Index MR, 14=Crypto H4, 15=Global D1)
    extra_cache = {
        (13, "US500"):  (ma["US500_MR_D1_RSI2"]["tr1"], ma["US500_MR_D1_RSI2"]["tr2"]),
        (13, "US30"):   (ma["US30_MR_D1_RSI2"]["tr1"], ma["US30_MR_D1_RSI2"]["tr2"]),
        (14, "ETHUSD"): (ma["ETHUSD_CTA_H4Donch40"]["tr1"], ma["ETHUSD_CTA_H4Donch40"]["tr2"]),
        (15, "BTCUSD"): (ma["BTCUSD_CTA_D1Donch20"]["tr1"], ma["BTCUSD_CTA_D1Donch20"]["tr2"]),
    }

    # Reference Flagship Penta (Enum 1, Cap OFF, Base 1.0x) curve_metrics for correlation
    _, penta_ref_m1 = _summarize(raw_map[1][1], "XAUUSD", None)
    _, penta_ref_m2 = _summarize(raw_map[1][2], "XAUUSD", None)

    # Preserve previously merged mt5_fair / mt5_2026 if catalog already exists
    prev_mt5 = {}
    if os.path.exists(CATALOG_PATH):
        try:
            for item in json.load(open(CATALOG_PATH, "r", encoding="utf-8")):
                prev_mt5[item["enum"]] = (item.get("mt5_2026"), item.get("mt5_fair"))
        except Exception:
            pass

    catalog = []
    trades_cache = {}

    txt_lines = [
        "=" * 175,
        "QUANTUM NEON v1.26 — MASTER 6-YEAR (2021-2026) REAL-TICK BACKTEST MATRIX (6 GROUPS, ALL 20 STRATEGIES: ENUM 0..19, CAP = OFF)",
        "=" * 175,
        "\n--- TABLE A: BASE 1.0x (CAP = OFF — FULL REAL BID/ASK + SLIP + COMM + DST WED-3x SWAP) ---",
        f"{'ID':>2s} {'Group':12s} {'Strategy':23s} {'Sym':6s} | {'n':>5s} {'m>=':>3s} {'Hold':>5s} {'WR%':>5s} {'RR':>5s} {'PF':>5s} | {'2021':>6s} {'2022':>6s} {'2023':>6s} {'2024':>6s} {'2025':>6s} {'2026':>6s} | {'NetR':>7s} {'AnnR':>6s} {'DD_R':>5s} {'Cal':>5s} {'Stag':>4s} {'PosM':>5s} {'rhoD':>5s} {'Y+':>3s}",
        "-" * 175,
    ]
    s2_lines = [
        "\n--- TABLE B: STRESS 2.0x (CAP = OFF — DOUBLE SPREAD/SLIP/COMM) ---",
        f"{'ID':>2s} {'Group':12s} {'Strategy':23s} {'Sym':6s} | {'n':>5s} {'PF2x':>5s} | {'2021':>6s} {'2022':>6s} {'2023':>6s} {'2024':>6s} {'2025':>6s} {'2026':>6s} | {'Net2x':>7s} {'Ann2x':>6s} {'DD2x':>5s} {'Cal2':>5s} {'Stag':>4s} {'PosM':>5s} {'Y+':>3s}",
        "-" * 175,
    ]
    c6_lines = [
        "\n--- TABLE C: MULTI-ENGINE PORTFOLIOS — CAP = OFF vs CAP = 6.0R (6 YEARS, BASE 1.0x & STRESS 2.0x) ---",
        f"{'ID':>2s} {'Strategy':23s} {'Cap':>5s} | {'n':>5s} {'m>=':>3s} {'Hold':>5s} {'WR%':>5s} {'RR':>5s} {'PF':>5s} {'NetR':>7s} {'DD_R':>5s} {'Cal':>5s} {'Stag':>4s} {'PosM':>5s} {'rhoD':>5s} | {'PF2x':>5s} {'Net2x':>7s} {'Cal2':>5s} {'Y+2x':>4s}",
        "-" * 175,
    ]

    for meta in STRATEGY_META:
        sid = meta["id"]
        sym, t1, t2, t1_c6, t2_c6 = raw_map[sid]
        s1, _ = _summarize(t1, sym, penta_ref_m1)
        s2, _ = _summarize(t2, sym, penta_ref_m2)
        s1_c6 = _summarize(t1_c6, sym, penta_ref_m1)[0] if t1_c6 is not None else None
        s2_c6 = _summarize(t2_c6, sym, penta_ref_m2)[0] if t2_c6 is not None else None

        mt5_old, mt5_fair = prev_mt5.get(meta["enum"], (None, None))
        entry = dict(
            meta,
            stats_1x=s1,
            stats_2x=s2,
            stats_cap6_1x=s1_c6,
            stats_cap6_2x=s2_c6,
            mt5_2026=mt5_old,
            mt5_fair=mt5_fair,
        )
        catalog.append(entry)
        trades_cache[(sid, sym, 1.0)] = [_norm_trade(x, meta["name"]) for x in t1]
        trades_cache[(sid, sym, 2.0)] = [_norm_trade(x, meta["name"]) for x in t2]

        y1 = s1["years"]
        txt_lines.append(
            f"{sid:2d} {meta['group']:12s} {meta['name']:23s} {sym:6s} | {s1['n']:5d} {s1['min_n_mo']:3d} {fmt_hold(s1['avg_hold_min']):>5s} "
            f"{s1['wr']:4.1f}% {s1['rr']:5.2f} {s1['pf']:5.2f} | "
            f"{y1['2021']:+6.1f} {y1['2022']:+6.1f} {y1['2023']:+6.1f} {y1['2024']:+6.1f} {y1['2025']:+6.1f} {y1['2026']:+6.1f} | "
            f"{s1['net_r']:+7.1f} {s1['ann_r']:+6.1f} {s1['dd_r']:5.1f} {s1['calmar']:5.2f} {s1['stag_d']:4d} {s1['pos_m_pct']:4.1f}% {s1['corr_daily_penta']:+5.2f} {s1['pos_yrs']}/6"
        )
        y2 = s2["years"]
        s2_lines.append(
            f"{sid:2d} {meta['group']:12s} {meta['name']:23s} {sym:6s} | {s2['n']:5d} {s2['pf']:5.2f} | "
            f"{y2['2021']:+6.1f} {y2['2022']:+6.1f} {y2['2023']:+6.1f} {y2['2024']:+6.1f} {y2['2025']:+6.1f} {y2['2026']:+6.1f} | "
            f"{s2['net_r']:+7.1f} {s2['ann_r']:+6.1f} {s2['dd_r']:5.1f} {s2['calmar']:5.2f} {s2['stag_d']:4d} {s2['pos_m_pct']:4.1f}% {s2['pos_yrs']}/6"
        )
        if s1_c6 is not None and s2_c6 is not None:
            for lbl, a1, a2 in (("OFF", s1, s2), ("6.0R", s1_c6, s2_c6)):
                c6_lines.append(
                    f"{sid:2d} {meta['name']:23s} {lbl:>5s} | {a1['n']:5d} {a1['min_n_mo']:3d} {fmt_hold(a1['avg_hold_min']):>5s} "
                    f"{a1['wr']:4.1f}% {a1['rr']:5.2f} {a1['pf']:5.2f} {a1['net_r']:+7.1f} {a1['dd_r']:5.1f} {a1['calmar']:5.2f} "
                    f"{a1['stag_d']:4d} {a1['pos_m_pct']:4.1f}% {a1['corr_daily_penta']:+5.2f} | "
                    f"{a2['pf']:5.2f} {a2['net_r']:+7.1f} {a2['calmar']:5.2f} {a2['pos_yrs']}/6"
                )

    for (sid, sym), (t1, t2) in extra_cache.items():
        nm = STRATEGY_META[sid]["name"]
        trades_cache[(sid, sym, 1.0)] = [_norm_trade(x, nm) for x in t1]
        trades_cache[(sid, sym, 2.0)] = [_norm_trade(x, nm) for x in t2]

    all_txt = "\n".join(txt_lines + s2_lines + c6_lines) + f"\n\n[Built all 20 v1.26 strategies in {time.time() - t0:.1f}s]\n"
    print(all_txt, flush=True)
    open(MATRIX_TXT_PATH, "w", encoding="utf-8").write(all_txt)
    open(CATALOG_PATH, "w", encoding="utf-8").write(json.dumps(catalog, indent=2))
    with open(TRADES_CACHE_PATH, "wb") as f:
        pickle.dump(trades_cache, f)
    print(f"Saved catalog -> {CATALOG_PATH}")
    print(f"Saved trades  -> {TRADES_CACHE_PATH} ({len(trades_cache)} sets)")


def merge_mt5_jsonl(jsonl_path):
    verify_mq5_contract()
    if not os.path.exists(CATALOG_PATH):
        raise FileNotFoundError(f"Catalog missing: {CATALOG_PATH}. Run without --merge-mt5 first.")
    catalog = json.load(open(CATALOG_PATH, "r", encoding="utf-8"))
    by_id = {c["id"]: c for c in catalog}
    enum_to_id = {c["enum"]: c["id"] for c in catalog}

    # Read latest valid record per run name
    records = {}
    with open(jsonl_path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            r = json.loads(line)
            if r.get("group") == "preflight":
                continue
            if r.get("rc") == 0:
                records[r["name"]] = r

    # Group by (strat_id, sizing, cap, delay_tag) — resolved by symbolic enum name
    dmap = {10: "d10", 100: "d100", -1: "drnd"}
    per_strat = {sid: {} for sid in range(20)}
    fixed_lot_used = 0.0
    for r in records.values():
        enum_nm = r.get("enum")
        sid = enum_to_id[enum_nm] if (enum_nm and enum_nm in enum_to_id) else int(r["strat_id"])
        sizing = r["sizing"]
        cap_tag = "c6" if r["cap"] >= 5.5 else "c0"
        d_tag = dmap.get(int(r["exec_mode"]))
        if not d_tag:
            continue
        if sizing == "fixed" and r.get("fixed_lot", 0.0) > 0:
            fixed_lot_used = float(r["fixed_lot"])
        bucket = f"{sizing}_{cap_tag}"
        per_strat[sid].setdefault(bucket, {})[d_tag] = dict(
            sym=r["sym"],
            fixedLot=r["fixed_lot"],
            riskPct=r["risk_pct"],
            cap=r["cap"],
            execMode=r["exec_mode"],
            trades=r["trades"],
            wr=r["wr"],
            rr=r["rr"],
            pf=r["pf"],
            netUsd=r["net"],
            retPct=r["ret_pct"],
            eqDdMaxUsd=r["eq_dd_max_usd"],
            eqDdMaxPct=r["eq_dd_max_pct"],
            eqDdRelPct=r["eq_dd_rel_pct"],
            calmar=r["calmar_2026"],
            maxCl=r["max_cl"],
            minlotPct=r["minlot_pct"],
            avgHoldMin=r["avg_hold_min"],
            minMo=r["min_mo"],
            critCnt=r["crit_cnt"],
            execWarns=r["exec_warns"],
            marginCaps=r["margin_caps"],
            delayLog=r.get("delay_log", ""),
        )

    merged_cnt = 0
    for sid, buckets in per_strat.items():
        if not buckets:
            continue
        # Compute PF retention 10ms -> Random for each bucket
        pf_ret = {}
        for bname, delays in buckets.items():
            p10 = delays.get("d10", {}).get("pf", 0.0)
            prnd = delays.get("drnd", {}).get("pf", 0.0)
            pf_ret[bname] = round((prnd / p10 * 100.0), 1) if p10 > 0 else 0.0

        by_id[sid]["mt5_fair"] = dict(
            fixedLotUsed=fixed_lot_used,
            buckets=buckets,
            pfRetentionPct=pf_ret,
        )
        # Set primary mt5_2026 summary to fair Risk 1.0% / Cap OFF / 100ms
        r_ref = buckets.get("risk1_c0", {}).get("d100")
        if r_ref:
            by_id[sid]["mt5_2026"] = dict(
                sym=r_ref["sym"],
                dep=10000,
                risk=1.0,
                cap=0.0,
                execMode=100,
                trades=r_ref["trades"],
                wr=r_ref["wr"],
                rr=r_ref["rr"],
                pf=r_ref["pf"],
                netUsd=r_ref["netUsd"],
                retPct=r_ref["retPct"],
                eqDdPct=r_ref["eqDdRelPct"],
                maxCl=r_ref["maxCl"],
            )
            merged_cnt += 1

    open(CATALOG_PATH, "w", encoding="utf-8").write(json.dumps(catalog, indent=2))
    print(f"[MERGE PASS] Merged MT5 Fair Benchmark ({len(records)} runs, fixedLot={fixed_lot_used:.2f}) into {merged_cnt}/20 strategies -> {CATALOG_PATH}")


def remap_from_v124():
    """Fast lossless remap of v124_web_catalog.json + v124_trades_cache.pkl -> v1.25 Enum 0..19 order.
    Falls back cleanly to build_all_20() on fresh clones where v124 artifacts are not present.
    """
    if not (os.path.exists(V124_CATALOG_PATH) and os.path.exists(V124_TRADES_CACHE_PATH)):
        print("[REMAP] v124 cache not found (fresh clone) -> falling back to full build_all_20()...", flush=True)
        build_all_20()
        return
    verify_mq5_contract()
    old_cat = json.load(open(V124_CATALOG_PATH, "r", encoding="utf-8"))
    old_tc = pickle.load(open(V124_TRADES_CACHE_PATH, "rb"))

    old_by_enum = {c["enum"]: c for c in old_cat}
    old_id_to_new_id = {}
    new_cat = []
    for meta in STRATEGY_META:
        en = meta["enum"]
        assert en in old_by_enum, f"Missing enum {en} in {V124_CATALOG_PATH}"
        old_item = old_by_enum[en]
        old_id_to_new_id[old_item["id"]] = meta["id"]
        merged = dict(old_item)
        merged.update(meta)
        new_cat.append(merged)

    new_tc = {}
    for (old_sid, sym, cm), trs in old_tc.items():
        new_sid = old_id_to_new_id[old_sid]
        new_tc[(new_sid, sym, cm)] = trs

    open(CATALOG_PATH, "w", encoding="utf-8").write(json.dumps(new_cat, indent=2))
    with open(TRADES_CACHE_PATH, "wb") as f:
        pickle.dump(new_tc, f)
    print(f"[REMAP PASS] Migrated {len(new_cat)} strategies & {len(new_tc)} trade sets -> {CATALOG_PATH} & {TRADES_CACHE_PATH}")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--merge-mt5", default="", help="Path to v124_mt5_fair_results.jsonl to merge into catalog")
    ap.add_argument("--remap-from-v124", action="store_true", help="Fast lossless remap from v124 catalog/cache to v1.25")
    args = ap.parse_args()
    if args.remap_from_v124:
        remap_from_v124()
    elif args.merge_mt5:
        merge_mt5_jsonl(args.merge_mt5)
    else:
        build_all_20()
