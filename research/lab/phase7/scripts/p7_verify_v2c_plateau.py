"""Phase 7 Step 5.1: Verify v2C (Fix1600 Dual H4+D1 NoReg TP4 BE2) Hour Plateau,
2D Parameter Plateau (sl_mult x tp_r), and Cross-Asset Generalization (USTEC/BTC/XAG/JPY)."""
import os
import sys
import time
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p7lib import (
    P7_RES, P7_CHARTS, YEARS, load_year_ticks_contig, prep_iron_context,
    sim_iron_events, fmt_p6, fmt_is_oos_row,
)
from p7_iron_v2_research import build_v2_events


def main():
    t0 = time.time()
    out = []
    def log(s=""):
        out.append(s)
        print(s, flush=True)

    log("=" * 110)
    log("PHASE 7 STEP 5.1: v2C HOUR PLATEAU, 2D PARAMETER PLATEAU & CROSS-ASSET VERIFICATION")
    log("=" * 110)

    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}
    ctx = prep_iron_context("XAUUSD")

    base_ekw = dict(schedule="fixed", dir_mode="v1_3pass", trend_mode="dual_h4_d1",
                    sl_mode="atr_h1", sl_mult=2.0, tp_r=4.0)
    base_skw = dict(use_be=True, be_r=2.0, be_lock_r=0.0, use_trail=False, part_frac=0.0, aged_mode=0)

    # 1. Hour Plateau (14:00..17:00 UTC in 30-min steps)
    log("\n=== 1. HOUR PLATEAU (14:00..17:00 UTC) ===")
    hour_slots = [(14, 0), (14, 30), (15, 0), (15, 30), (16, 0), (16, 30), (17, 0)]
    hour_nets = []
    hour_labels = []
    for hh, mm in hour_slots:
        lbl = f"{hh:02d}:{mm:02d}"
        hour_labels.append(lbl)
        ev = build_v2_events(ctx, fixed_mins={hh * 60 + mm}, **base_ekw)
        tr = sim_iron_events(ctx, ev, "XAUUSD", use_prob_mult=False, max_pos=3,
                             allow_overlap=False, spread_cap_usd=0.80, tick_cache=tick_cache, **base_skw)
        net = sum(t["R"] for t in tr)
        hour_nets.append(net)
        log("  " + fmt_is_oos_row(f"v2C_{lbl}_UTC", tr))
    pos_h = sum(1 for v in hour_nets if v > 0)
    log(f"  Hour Plateau summary: {pos_h}/{len(hour_slots)} positive (min={min(hour_nets):+.1f}R, max={max(hour_nets):+.1f}R)")

    # 2. 2D Parameter Plateau (sl_mult x tp_r, BE=2.0R)
    log("\n=== 2. 2D PARAMETER PLATEAU (sl_mult x tp_r, 16:00 UTC, BE=2.0R) ===")
    sl_g = [1.5, 1.8, 2.0, 2.4]
    tp_g = [2.5, 3.0, 3.5, 4.0]
    plat = np.zeros((4, 4))
    for i, slm in enumerate(sl_g):
        for j, tpr in enumerate(tp_g):
            kw = dict(base_ekw, fixed_mins={960}, sl_mult=slm, tp_r=tpr)
            ev = build_v2_events(ctx, **kw)
            tr = sim_iron_events(ctx, ev, "XAUUSD", use_prob_mult=False, max_pos=3,
                                 allow_overlap=False, spread_cap_usd=0.80, tick_cache=tick_cache, **base_skw)
            plat[i, j] = sum(t["R"] for t in tr)
    pos_2d = int((plat > 0).sum())
    log(f"  2D Plateau (BE=2.0R): {pos_2d}/16 positive ({100*pos_2d/16:.0f}%), min={plat.min():+.1f}R, max={plat.max():+.1f}R")
    for i, slm in enumerate(sl_g):
        log(f"    SL={slm:.1f}: " + "  ".join(f"TP{tp_g[j]:.1f}={plat[i,j]:+6.1f}R" for j in range(4)))

    # Quick BE=1.5R check at (2.0, 4.0)
    ev_16 = build_v2_events(ctx, fixed_mins={960}, **base_ekw)
    tr_be15 = sim_iron_events(ctx, ev_16, "XAUUSD", use_prob_mult=False, max_pos=3,
                              allow_overlap=False, spread_cap_usd=0.80, tick_cache=tick_cache,
                              use_be=True, be_r=1.5, be_lock_r=0.0, use_trail=False, part_frac=0.0, aged_mode=0)
    log("  BE=1.5R check: " + fmt_is_oos_row("v2C_1600_BE1.5", tr_be15))

    # 3. Cross-Asset Check (zero retuning)
    log("\n=== 3. CROSS-ASSET GENERALIZATION FOR v2C (ZERO RETUNING, 2021-2026) ===")
    assets = ["XAUUSD", "USTEC", "BTCUSD", "XAGUSD", "USDJPY"]
    ca_net1, ca_net2 = [], []
    for sym in assets:
        cs = ctx if sym == "XAUUSD" else prep_iron_context(sym)
        ev_s = build_v2_events(cs, fixed_mins={960}, **base_ekw)
        tr1 = sim_iron_events(cs, ev_s, sym, cost_mult=1.0, use_prob_mult=False, max_pos=3,
                              allow_overlap=False, spread_cap_usd=0.0,
                              tick_cache=tick_cache if sym == "XAUUSD" else None, **base_skw)
        tr2 = sim_iron_events(cs, ev_s, sym, cost_mult=2.0, use_prob_mult=False, max_pos=3,
                              allow_overlap=False, spread_cap_usd=0.0,
                              tick_cache=tick_cache if sym == "XAUUSD" else None, **base_skw)
        ca_net1.append(sum(t["R"] for t in tr1))
        ca_net2.append(sum(t["R"] for t in tr2))
        log("  " + fmt_p6(f"v2C_{sym}_S1.0x", tr1, sym))
        log("  " + fmt_p6(f"v2C_{sym}_S2.0x", tr2, sym))

    # Plot 3-panel PNG
    plt.style.use("dark_background")
    fig, axes = plt.subplots(1, 3, figsize=(15.0, 4.8), dpi=140)
    cols = ["#22C55E" if v > 0 else "#EF4444" for v in hour_nets]
    axes[0].bar(range(len(hour_labels)), hour_nets, color=cols, alpha=0.88)
    axes[0].axhline(0, color="#64748B", lw=0.8)
    axes[0].set_xticks(range(len(hour_labels))); axes[0].set_xticklabels(hour_labels, rotation=30, fontsize=8.5)
    axes[0].set_title(f"v2C Hour Plateau ({pos_h}/7 pos, 14:00-17:00 UTC)")
    axes[0].set_ylabel("6-Yr Net R"); axes[0].grid(axis="y", alpha=0.2)

    axes[1].imshow(plat, cmap="YlGn", aspect="auto")
    axes[1].set_title(f"v2C 2D Plateau ({pos_2d}/16 pos = {100*pos_2d/16:.0f}%)")
    axes[1].set_xlabel("TP (R)"); axes[1].set_ylabel("SL (x ATR_H1)")
    axes[1].set_xticks(range(4)); axes[1].set_xticklabels([f"{v:.1f}" for v in tp_g])
    axes[1].set_yticks(range(4)); axes[1].set_yticklabels([f"{v:.1f}" for v in sl_g])
    for i in range(4):
        for j in range(4):
            axes[1].text(j, i, f"{plat[i,j]:+.0f}", ha="center", va="center", color="black", fontsize=8.5, fontweight="bold")

    xc = np.arange(len(assets))
    axes[2].bar(xc - 0.18, ca_net1, 0.36, label="Base 1.0x", color="#22D3EE")
    axes[2].bar(xc + 0.18, ca_net2, 0.36, label="Stress 2.0x", color="#F59E0B")
    axes[2].axhline(0, color="#64748B", lw=0.8)
    axes[2].set_xticks(xc); axes[2].set_xticklabels(assets, fontsize=8.5)
    axes[2].set_title("v2C Cross-Asset (Zero Retuning, 2021-2026)")
    axes[2].set_ylabel("6-Yr Net R"); axes[2].legend(fontsize=8); axes[2].grid(axis="y", alpha=0.2)
    plt.tight_layout()
    plt.savefig(os.path.join(P7_CHARTS, "p7_v2c_plateau.png")); plt.close()

    txt_p = os.path.join(P7_RES, "p7_v2c_plateau.txt")
    with open(txt_p, "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    gate_ok = (pos_h >= 5) and (pos_2d >= 13)
    log(f"\n[GATE CHECK: Hour={pos_h}/7 (>=5), 2D={pos_2d}/16 (>=13) -> {'PASS' if gate_ok else 'FAIL'} | {time.time()-t0:.1f}s]")


if __name__ == "__main__":
    main()
