#!/usr/bin/env python3
"""Complete Drill 1 Full Convex Robustness Gate on the IS-Passing Families from the 124-Variant Audit."""
import os
import sys
import time
import pickle
import numpy as np

_THIS = os.path.dirname(os.path.abspath(__file__))
_P10 = os.path.dirname(_THIS)
_LAB = os.path.dirname(_P10)
sys.path.insert(0, os.path.join(_LAB, "phase9", "scripts"))
sys.path.insert(0, _THIS)

from p9lib import (
    YEARS, YEAR_BOUNDS, DAY, HOUR, M15, ALL_72_MONTHS,
    load_year_ticks_contig, sim_events_p9, exit_cfg, EXIT_LAB_PRESETS,
    convex_metrics, fmt_convex_row, simulate_multi_portfolio,
)
from p9_axis1_beaver_highrr import build_xau_contexts, build_core_channel_events, build_ghost_h1_events
from p9_axis2_trend_event import build_trend_events
from p9_axis5_micro_infobars_ml import load_or_build_infobars, build_infobar_events
from p9_axis7_tournament_charts import build_limit_ema20_events, _trunc_corrupt_bars
from p9_axis7_gap_checks import sim_limit_1pend
from p10_drill1_beaver_forensic import (
    build_core_m19_long_events, build_titan_h1_convex_events, _corr_daily_monthly,
)

P10_RES = os.path.join(_P10, "results")
LAB_DATA = os.path.join(_LAB, "data")
STEP_OUT = r"C:\Users\phanv\.gemini\antigravity\brain\cabba798-cf15-43cb-8e30-b8dfedf499dc\.system_generated\steps\1010\output.txt"


def main():
    t0 = time.time()
    lines = []
    # Preserve the full 124-variant log from the completed grid up to section 3
    if os.path.exists(STEP_OUT):
        raw = open(STEP_OUT, "r", encoding="utf-8", errors="ignore").read()
        idx = raw.find("=== 3. FULL CONVEX ROBUSTNESS GATE")
        if idx > 0:
            lines.append(raw[:idx].rstrip())

    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    ctx = build_xau_contexts()
    bar_m15 = ctx["bar_ctx_m15"]
    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}

    vp = pickle.load(open(os.path.join(LAB_DATA, "phase6", "validation_portfolio.pkl"), "rb"))
    fin = vp["finalists"]
    fp_sub = {
        "ComboSafe": fin["ComboSafe_Clean"][1.0],
        "Reaper": fin["Reaper_Safe2347_Clean"][1.0],
        "TitanH1": fin["TitanH1_Pct_Clean"][1.0],
        "UBS_Strict": fin["UBS_P5_Hard250"][1.0],
    }
    penta_m = convex_metrics(simulate_multi_portfolio(fp_sub, cap=0.0)["trades"], "XAUUSD")
    ib = load_or_build_infobars(tick_cache)
    s_refs = {
        "S1": convex_metrics(sim_events_p9(build_core_channel_events(ctx, 750, 0.30, 0.0, 0.05, 2500), "XAUUSD", 1.0, exit_cfg(be_arm_r=0.8, be_lock_r=0.15, tp_r_override=8.0), 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache)),
        "S3": convex_metrics(sim_events_p9(build_ghost_h1_events(ctx, 24, 12, 0.30, 10.0, 48), "XAUUSD", 1.0, exit_cfg(be_arm_r=1.2, be_lock_r=0.15, tp_r_override=10.0), 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)),
        "S4": convex_metrics(sim_events_p9(build_trend_events(ctx["m15"], ctx["h1"], ctx["h4"], ctx["d1"], "dual_h4_d1", 12, 20, 0.25, True, 0.45), "XAUUSD", 1.0, EXIT_LAB_PRESETS["E1_TP8"], 2, HOUR, 0.0, 0, bar_m15, None, tick_cache)),
        "S5": convex_metrics(sim_events_p9(build_infobar_events(ib["rb15_ts"], ib["rb15_o"], ib["rb15_h"], ib["rb15_l"], ib["rb15_c"], ctx["h4"], ctx["d1"], "donchian", 10, 2, True), "XAUUSD", 1.0, EXIT_LAB_PRESETS["E3_Lad_Ch35"], 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)),
        "S6": convex_metrics(sim_limit_1pend(build_limit_ema20_events(ctx["m15"], ctx["h4"], ctx["d1"], 0.25, 10, 12), 1.0, 0, 8.0, 2, 2 * HOUR, 0, bar_m15, tick_cache)),
    }

    cut_ts = YEAR_BOUNDS[2024][0] + 180 * DAY
    chk_ts = cut_ts - 30 * DAY

    log("\n=== 3. FULL CONVEX ROBUSTNESS GATE ON TOP IS-PASSING FAMILIES ===")
    gate_survivors = {}

    # 1. TitanH1_FR_sl0.25_E1_TP8 & TitanH1_FR_sl0.25_E2_BE12_TP10 (Symmetric Long+Short!)
    for enm, ec in [("E1_TP8", EXIT_LAB_PRESETS["E1_TP8"]), ("E2_BE12_TP10", exit_cfg(be_arm_r=1.2, be_lock_r=0.15, tp_r_override=10.0))]:
        nm = f"TitanH1_FR_sl0.25_{enm}"
        ev = build_titan_h1_convex_events(ctx, sl_pct=0.25)
        tr1 = sim_events_p9(ev, "XAUUSD", 1.0, ec, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        tr2 = sim_events_p9(ev, "XAUUSD", 2.0, ec, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        tr100 = sim_events_p9(ev, "XAUUSD", 1.0, ec, 2, 2 * HOUR, 0.0, 100, bar_m15, None, tick_cache)
        m1_, m2_, m100 = convex_metrics(tr1), convex_metrics(tr2), convex_metrics(tr100)
        pf_ret = m100["pf"] / m1_["pf"] * 100.0
        ctx_tr = dict(ctx); ctx_tr["h1"] = _trunc_corrupt_bars(ctx["h1"], HOUR, "truncate", cut_ts)
        ctx_co = dict(ctx); ctx_co["h1"] = _trunc_corrupt_bars(ctx["h1"], HOUR, "corrupt", cut_ts)
        tr_tr = sim_events_p9(build_titan_h1_convex_events(ctx_tr, 0.25), "XAUUSD", 1.0, ec, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        tr_co = sim_events_p9(build_titan_h1_convex_events(ctx_co, 0.25), "XAUUSD", 1.0, ec, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        ref_b = [(t["entry_ts"], t["side"], round(t["R"], 4)) for t in tr1 if t["entry_ts"] < chk_ts]
        la_tr = ([(t["entry_ts"], t["side"], round(t["R"], 4)) for t in tr_tr if t["entry_ts"] < chk_ts] == ref_b)
        la_co = ([(t["entry_ts"], t["side"], round(t["R"], 4)) for t in tr_co if t["entry_ts"] < chk_ts] == ref_b)
        p_pos = 0
        for slg in (0.20, 0.25, 0.30, 0.35):
            for nog in (18, 22, 26, 30):
                mg = convex_metrics(sim_events_p9(build_titan_h1_convex_events(ctx, slg, nog, 24), "XAUUSD", 2.0, ec, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache))
                if mg["net_r"] > 0:
                    p_pos += 1
        dc_p, mc_p = _corr_daily_monthly(m1_, penta_m)
        s_corrs = {sk: round(_corr_daily_monthly(m1_, sm)[0], 2) for sk, sm in s_refs.items()}
        yrs_s2 = " ".join(f"{str(y)[2:]}:{m2_['years'][y]['net']:+.0f}" for y in YEARS)
        log(f"\n  CANDIDATE: {nm} (1C_Titan — SYMMETRIC LONG+SHORT)")
        log(f"    Base 1x : {fmt_convex_row(nm, tr1)}")
        log(f"    Stress2x: Net={m2_['net_r']:+.1f} PF={m2_['pf']:.2f} DD={m2_['maxdd_r']:.1f} Cal={m2_['calmar']:.2f} PosY={m2_['pos_years']}/6 | {yrs_s2}")
        log(f"    100ms PF Ret={pf_ret:.1f}% | Lookahead TRUNC={la_tr} CORRUPT={la_co} | 4x4 2D Plateau S2x={p_pos}/16 ({p_pos/16*100:.0f}%)")
        log(f"    Corr    : vs Penta D={dc_p:+.2f} M={mc_p:+.2f} | vs S1..S6 D={s_corrs}")
        if pf_ret >= 90.0 and la_tr and la_co and p_pos >= 12 and m2_["pos_years"] >= 6:
            gate_survivors[nm] = (tr1, tr2, m1_, m2_)

    # 2. Core_M19Long_lb3000_sl0.30_E1_TP8 (LONG-ONLY — note directional bias!)
    for slp, enm, ec in [(0.30, "E1_TP8", EXIT_LAB_PRESETS["E1_TP8"]), (0.45, "E2_BE12_TP10", exit_cfg(be_arm_r=1.2, be_lock_r=0.15, tp_r_override=10.0))]:
        nm = f"Core_M19Long_lb3000_sl{slp:.2f}_{enm}"
        ev = build_core_m19_long_events(ctx, 3000, slp)
        tr1 = sim_events_p9(ev, "XAUUSD", 1.0, ec, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        tr2 = sim_events_p9(ev, "XAUUSD", 2.0, ec, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        tr100 = sim_events_p9(ev, "XAUUSD", 1.0, ec, 2, 4 * HOUR, 0.0, 100, bar_m15, None, tick_cache)
        m1_, m2_, m100 = convex_metrics(tr1), convex_metrics(tr2), convex_metrics(tr100)
        pf_ret = m100["pf"] / m1_["pf"] * 100.0
        ctx_tr = dict(ctx); ctx_tr["m15"] = _trunc_corrupt_bars(ctx["m15"], M15, "truncate", cut_ts); ctx_tr["h4"] = _trunc_corrupt_bars(ctx["h4"], 4 * HOUR, "truncate", cut_ts)
        ctx_co = dict(ctx); ctx_co["m15"] = _trunc_corrupt_bars(ctx["m15"], M15, "corrupt", cut_ts); ctx_co["h4"] = _trunc_corrupt_bars(ctx["h4"], 4 * HOUR, "corrupt", cut_ts)
        tr_tr = sim_events_p9(build_core_m19_long_events(ctx_tr, 3000, slp), "XAUUSD", 1.0, ec, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        tr_co = sim_events_p9(build_core_m19_long_events(ctx_co, 3000, slp), "XAUUSD", 1.0, ec, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        ref_b = [(t["entry_ts"], t["side"], round(t["R"], 4)) for t in tr1 if t["entry_ts"] < chk_ts]
        la_tr = ([(t["entry_ts"], t["side"], round(t["R"], 4)) for t in tr_tr if t["entry_ts"] < chk_ts] == ref_b)
        la_co = ([(t["entry_ts"], t["side"], round(t["R"], 4)) for t in tr_co if t["entry_ts"] < chk_ts] == ref_b)
        p_pos = 0
        for slg in (0.25, 0.30, 0.40, 0.50):
            for lbg in (2000, 2500, 3000, 3500):
                mg = convex_metrics(sim_events_p9(build_core_m19_long_events(ctx, lbg, slg), "XAUUSD", 2.0, ec, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache))
                if mg["net_r"] > 0:
                    p_pos += 1
        dc_p, mc_p = _corr_daily_monthly(m1_, penta_m)
        s_corrs = {sk: round(_corr_daily_monthly(m1_, sm)[0], 2) for sk, sm in s_refs.items()}
        yrs_s2 = " ".join(f"{str(y)[2:]}:{m2_['years'][y]['net']:+.0f}" for y in YEARS)
        log(f"\n  CANDIDATE: {nm} (1A_Core — WARNING: LONG-ONLY BULL-DRIFT BIAS)")
        log(f"    Base 1x : {fmt_convex_row(nm, tr1)}")
        log(f"    Stress2x: Net={m2_['net_r']:+.1f} PF={m2_['pf']:.2f} DD={m2_['maxdd_r']:.1f} Cal={m2_['calmar']:.2f} PosY={m2_['pos_years']}/6 | {yrs_s2}")
        log(f"    100ms PF Ret={pf_ret:.1f}% | Lookahead TRUNC={la_tr} CORRUPT={la_co} | 4x4 2D Plateau S2x={p_pos}/16 ({p_pos/16*100:.0f}%)")
        log(f"    Corr    : vs Penta D={dc_p:+.2f} M={mc_p:+.2f} | vs S1..S6 D={s_corrs}")
        # Keep symmetric TitanH1_FR as primary H3 candidate (M19Long logged separately due to long-only bias)

    log(f"\n=== DRILL 1 FULL-GATE SYMMETRIC SURVIVORS: {list(gate_survivors.keys())} (completed in {time.time() - t0:.1f}s) ===")
    with open(os.path.join(P10_RES, "p10_drill1_beaver_forensic.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(P10_RES, "p10_drill1_beaver_forensic.pkl"), "wb") as f:
        pickle.dump(dict(gate_survivors=gate_survivors), f)


if __name__ == "__main__":
    main()
