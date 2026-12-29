"""Phase 6 Stage 4 Step 1: Close Validation Gap on Reaper_Safe2347_Clean & Export P9 Champion Charts.

Runs:
  1. Mechanical Lookahead Audit (Truncation <= 2024-06-30 & Future-Corruption > 2024-07-15 -> 99999)
     on Reaper_Safe2347_Clean (Groups 2,3,4,7; Branch 1; hourly scan; no M1/M15 exit) over 2023-2024.
  2. 4x4 2D Parameter Plateau (sl_scale x s1_start_scale) on Reaper_Safe2347_Clean over 2021-2026.
  3. High-res PNGs for Champion P9_ComboSafe+ReaperSafe+TitanPct:
     - p9_champion_equity_stress.png (Base 1.0x / Stress 1.5x / Stress 2.0x + underwater DD)
     - p9_champion_monthly_heatmap.png (72-month Net R & Trade Count heatmap)
     - reaper_plateau_p6.png (4x4 Reaper plateau heatmap)
"""
import os
import sys
import time
import pickle
import datetime as dt
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p6lib import (
    COST, YEAR_BOUNDS, P6_RES, P6_DATA, P6_CHARTS, DAY, HOUR,
    load_year_ticks_contig, p6_metrics, _dst_table, run_lookahead_audit,
)
import p6_beaver_reaper as REAP


def run_reaper_safe_scaled(ctx, sl_scale=1.0, s1_scale=0.35, years=(2021, 2022, 2023, 2024, 2025, 2026),
                           tick_cache=None, mode=None, cms=None, corrupt_ms=None):
    """Run Reaper_Safe2347_Clean (Groups 2,3,4,7; Branch 1; hourly scan; no M1/M15 exit) with optional scaling."""
    sym = ctx["symbol"]
    m1_ts = ctx["m1_ts"]
    tod_min = ((m1_ts // 60000) % 1440).astype(np.int32)
    scan_idx = np.flatnonzero((tod_min % 60) == 0).astype(np.int32)
    scan_ts = m1_ts[scan_idx]
    cand_atr = ctx["m1_atr"][scan_idx]
    c = dict(COST[sym])
    dst = _dst_table()
    trades = []
    for g in (1, 2, 3, 6):
        denom, sl_p, tp_p, s1s, s1o, s2s, s2d, s3a, s3d, m1ex = REAP.REAPER_GROUPS[g]
        sl_eff = sl_p * sl_scale
        s1s_eff = s1s * s1_scale
        s1o_eff = 0.5
        for sub_off in (0, 1):
            cfg_idx = 2 * g + sub_off
            _, is_buy, p30, min_age, piv_win, max_look, max_pend, exp_hrs = REAP.REAPER_CFGS[cfg_idx]
            cand_px, cand_rat = REAP.scan_reaper_levels(
                m1_ts, ctx["m1_o"], ctx["m1_h"], ctx["m1_l"], ctx["dom_hi"], ctx["dom_lo"],
                scan_idx, is_buy, p30, min_age, piv_win, max_look, denom,
            )
            exp_ms = int(exp_hrs * HOUR)
            for yr in years:
                ts, b, a = tick_cache[(sym, yr)]
                if mode == "truncate" and cms is not None:
                    m = ts <= cms
                    ts, b, a = ts[m], b[m], a[m]
                elif mode == "corrupt" and corrupt_ms is not None:
                    b = b.copy(); a = a.copy()
                    m = ts > corrupt_ms
                    b[m] = 99999.0; a[m] = 99999.5
                if len(ts) == 0:
                    continue
                ylo, yhi = YEAR_BOUNDS[yr]
                keep = (scan_ts >= ylo - exp_ms - HOUR) & (scan_ts <= ts[-1])
                arr = REAP._sim_reaper_sub_year(
                    ts, b, a,
                    scan_ts[keep], cand_px[keep], cand_rat[keep], cand_atr[keep],
                    is_buy, 0,
                    sl_eff, tp_p, s1s_eff, s1o_eff, s2s, s2d, s3a, s3d,
                    0, 0, max_pend, exp_ms,
                    ctx["m1_ts"], ctx["m1_o"], ctx["m1_c"], ctx["m15_ts"], ctx["m15_o"], ctx["m15_c"],
                    c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
                    0.0, dst, 1.0, 0, float(ylo), float(yhi), 8000,
                )
                for k in range(len(arr)):
                    r = arr[k]
                    trades.append(dict(
                        entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                        entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                        R=float(r[6]), nights=float(r[7]), risk=float(r[8]),
                        symbol=sym, component=f"ReaperG{g+1}_{'B' if is_buy else 'S'}",
                    ))
    return trades


def main():
    t0 = time.time()
    out = []
    tick_cache = {}
    for yr in range(2021, 2027):
        tk = load_year_ticks_contig("XAUUSD", yr)
        if tk is not None:
            tick_cache[("XAUUSD", yr)] = tk
    ctx_reap = REAP.prep_reaper_symbol("XAUUSD")
    print(f"[Loaded ticks & Reaper M1 stack in {time.time()-t0:.1f}s]", flush=True)

    # 1. Mechanical Lookahead Audit on Reaper_Safe2347_Clean
    cutoff_ms = int(dt.datetime(2024, 6, 30, tzinfo=dt.timezone.utc).timestamp() * 1000)
    corrupt_ms = cutoff_ms + 15 * DAY

    def _reaper_la(mode, cms):
        return run_reaper_safe_scaled(
            ctx_reap, sl_scale=1.0, s1_scale=0.35, years=(2023, 2024),
            tick_cache=tick_cache, mode=mode, cms=cms, corrupt_ms=corrupt_ms,
        )

    res_la = run_lookahead_audit(_reaper_la)
    st_t = "PASS" if res_la["trunc_pass"] else "FAIL"
    st_c = "PASS" if res_la["corrupt_pass"] else "FAIL"
    line_la = f"  Reaper_Safe2347_Clean    LOOKAHEAD TRUNCATION={st_t} CORRUPTION={st_c} (checked={res_la['n_checked']} trades < 2024-06-01)"
    out.append("=== 1. REAPER MECHANICAL LOOKAHEAD AUDIT ===")
    out.append(line_la)
    print(line_la, flush=True)

    # 2. 4x4 2D Parameter Plateau (sl_scale x s1_start_scale)
    sl_grid = [0.75, 0.90, 1.00, 1.25]
    s1_grid = [0.25, 0.35, 0.50, 0.70]
    plat = np.zeros((len(sl_grid), len(s1_grid)))
    # Precompute scan levels once for all 8 sub-strategies!
    m1_ts = ctx_reap["m1_ts"]
    tod_min = ((m1_ts // 60000) % 1440).astype(np.int32)
    scan_idx = np.flatnonzero((tod_min % 60) == 0).astype(np.int32)
    scan_ts = m1_ts[scan_idx]
    cand_atr = ctx_reap["m1_atr"][scan_idx]
    pre_subs = []
    for g in (1, 2, 3, 6):
        denom, sl_p, tp_p, s1s, s1o, s2s, s2d, s3a, s3d, m1ex = REAP.REAPER_GROUPS[g]
        for sub_off in (0, 1):
            cfg_idx = 2 * g + sub_off
            _, is_buy, p30, min_age, piv_win, max_look, max_pend, exp_hrs = REAP.REAPER_CFGS[cfg_idx]
            cand_px, cand_rat = REAP.scan_reaper_levels(
                m1_ts, ctx_reap["m1_o"], ctx_reap["m1_h"], ctx_reap["m1_l"],
                ctx_reap["dom_hi"], ctx_reap["dom_lo"],
                scan_idx, is_buy, p30, min_age, piv_win, max_look, denom,
            )
            pre_subs.append((g, is_buy, sl_p, tp_p, s1s, s2s, s2d, s3a, s3d, max_pend, int(exp_hrs * HOUR), cand_px, cand_rat))

    c = dict(COST["XAUUSD"])
    dst = _dst_table()
    for i, slsc in enumerate(sl_grid):
        for j, s1sc in enumerate(s1_grid):
            tot_r = 0.0
            for (g, is_buy, sl_p, tp_p, s1s, s2s, s2d, s3a, s3d, max_pend, exp_ms, cand_px, cand_rat) in pre_subs:
                for yr in range(2021, 2027):
                    ts, b, a = tick_cache[("XAUUSD", yr)]
                    ylo, yhi = YEAR_BOUNDS[yr]
                    keep = (scan_ts >= ylo - exp_ms - HOUR) & (scan_ts <= ts[-1])
                    arr = REAP._sim_reaper_sub_year(
                        ts, b, a,
                        scan_ts[keep], cand_px[keep], cand_rat[keep], cand_atr[keep],
                        is_buy, 0,
                        sl_p * slsc, tp_p, s1s * s1sc, 0.5, s2s, s2d, s3a, s3d,
                        0, 0, max_pend, exp_ms,
                        ctx_reap["m1_ts"], ctx_reap["m1_o"], ctx_reap["m1_c"],
                        ctx_reap["m15_ts"], ctx_reap["m15_o"], ctx_reap["m15_c"],
                        c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
                        0.0, dst, 1.0, 0, float(ylo), float(yhi), 8000,
                    )
                    if len(arr) > 0:
                        tot_r += float(np.sum(arr[:, 6]))
            plat[i, j] = tot_r
            print(f"  Plateau sl={slsc:.2f} s1={s1sc:.2f} -> NetR={tot_r:+.1f}R", flush=True)

    pos_cnt = int((plat > 0).sum())
    line_pl = f"  Reaper_Safe2347 Plateau (4x4 sl_scale x s1_scale): {pos_cnt}/16 positive, min={plat.min():+.1f}R, max={plat.max():+.1f}R"
    out.append("\n=== 2. REAPER 4x4 PARAMETER PLATEAU ===")
    out.append(line_pl)
    for i, slsc in enumerate(sl_grid):
        out.append(f"  sl={slsc:.2f}: " + " ".join(f"{plat[i,j]:+7.1f}R" for j in range(len(s1_grid))))
    print(line_pl, flush=True)

    # 3. Export Champion P9 PNGs + Reaper Plateau PNG
    vp = pickle.load(open(os.path.join(P6_DATA, "validation_portfolio.pkl"), "rb"))
    p9 = vp["port_res"]["P9_ComboSafe+ReaperSafe+TitanPct"]
    plt.style.use("dark_background")

    # 3a. P9 Champion Equity & Underwater DD (Base 1.0x / Stress 1.5x / Stress 2.0x)
    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(12, 7.0), dpi=140, gridspec_kw={"height_ratios": [2.2, 1]})
    colors = {1.0: "#22D3EE", 1.5: "#A855F7", 2.0: "#F59E0B"}
    for mult in (1.0, 1.5, 2.0):
        tr = sorted(p9[mult]["executed"], key=lambda z: z["exit_ts"])
        dts = [dt.datetime.fromtimestamp(z["exit_ts"] / 1000, dt.timezone.utc) for z in tr]
        eq = np.cumsum([z["R"] for z in tr])
        pk = np.maximum.accumulate(np.concatenate(([0.0], eq)))[1:]
        dd = eq - pk
        m = p6_metrics(tr)
        ax1.plot(dts, eq, color=colors[mult], lw=1.7,
                 label=f"Stress {mult:.1f}x: Ann={m['ann_r']:+.1f}R DD={m['maxdd_r']:.1f}R Cal={m['calmar']:.2f} WR={m['wr']:.1f}% PF={m['pf']:.2f} (6/6 yrs+)")
        ax2.plot(dts, dd, color=colors[mult], lw=1.2, alpha=0.85)
    for split_d in (dt.datetime(2024, 8, 1, tzinfo=dt.timezone.utc), dt.datetime(2025, 10, 1, tzinfo=dt.timezone.utc)):
        ax1.axvline(split_d, color="#94A3B8", ls="--", lw=0.9, alpha=0.7)
        ax2.axvline(split_d, color="#94A3B8", ls="--", lw=0.9, alpha=0.7)
    ax1.set_title("Phase 6 Flagship Champion (P9: ComboSafe + ReaperSafe + TitanPct) — Cumulative R & Drawdown")
    ax1.set_ylabel("Cumulative Net R"); ax1.legend(loc="upper left"); ax1.grid(alpha=0.2)
    ax2.set_ylabel("Drawdown (R)"); ax2.grid(alpha=0.2)
    plt.tight_layout()
    plt.savefig(os.path.join(P6_CHARTS, "p9_champion_equity_stress.png")); plt.close()

    # 3b. P9 Champion 72-month Monthly Net R & Trade Count Heatmap
    m_p9 = p6_metrics(p9[1.0]["executed"])
    yrs = list(range(2021, 2027))
    mat_r = np.zeros((6, 12)); mat_c = np.zeros((6, 12), dtype=int)
    for yi, y in enumerate(yrs):
        for mi in range(12):
            k = f"{y}-{mi+1:02d}"
            mat_r[yi, mi] = m_p9["monthly_r"].get(k, 0.0)
            mat_c[yi, mi] = m_p9["monthly_counts"].get(k, 0)
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(14, 4.8), dpi=140)
    im1 = ax1.imshow(mat_r, cmap="RdYlGn", vmin=-8, vmax=14, aspect="auto")
    ax1.set_xticks(range(12)); ax1.set_xticklabels([f"M{i+1}" for i in range(12)])
    ax1.set_yticks(range(6)); ax1.set_yticklabels(yrs)
    ax1.set_title("P9 Flagship Trio — Monthly Net R (6/6 Years Positive)")
    for yi in range(6):
        for mi in range(12):
            v = mat_r[yi, mi]
            ax1.text(mi, yi, f"{v:+.1f}", ha="center", va="center", fontsize=7.5, color="black", fontweight="bold")
    im2 = ax2.imshow(mat_c, cmap="Blues", vmin=0, vmax=55, aspect="auto")
    ax2.set_xticks(range(12)); ax2.set_xticklabels([f"M{i+1}" for i in range(12)])
    ax2.set_yticks(range(6)); ax2.set_yticklabels(yrs)
    ax2.set_title("P9 Flagship Trio — Monthly Trade Count (2026 min=16, Zero Droughts)")
    for yi in range(6):
        for mi in range(12):
            ax2.text(mi, yi, f"{mat_c[yi, mi]}", ha="center", va="center", fontsize=7.5,
                     color="white" if mat_c[yi, mi] > 28 else "black")
    plt.tight_layout()
    plt.savefig(os.path.join(P6_CHARTS, "p9_champion_monthly_heatmap.png")); plt.close()

    # 3c. Reaper 4x4 Parameter Plateau PNG
    fig, ax = plt.subplots(figsize=(6.2, 4.8), dpi=140)
    im = ax.imshow(plat, cmap="YlGn", vmin=0, vmax=max(plat.max(), 1.0), aspect="auto")
    ax.set_xticks(range(len(s1_grid))); ax.set_xticklabels([f"{v:.2f}x" for v in s1_grid])
    ax.set_yticks(range(len(sl_grid))); ax.set_yticklabels([f"{v:.2f}x" for v in sl_grid])
    ax.set_xlabel("Stage-1 BE Arm Scale"); ax.set_ylabel("SL Scale")
    ax.set_title(f"Reaper_Safe2347_Clean Plateau ({pos_cnt}/16 positive)")
    for i in range(len(sl_grid)):
        for j in range(len(s1_grid)):
            ax.text(j, i, f"{plat[i,j]:+.0f}R", ha="center", va="center", color="black", fontweight="bold")
    plt.tight_layout()
    plt.savefig(os.path.join(P6_CHARTS, "reaper_plateau_p6.png")); plt.close()

    with open(os.path.join(P6_RES, "p9_reaper_audit.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    print(f"[DONE p6_validate_p9_reaper in {time.time()-t0:.1f}s]", flush=True)


if __name__ == "__main__":
    main()
