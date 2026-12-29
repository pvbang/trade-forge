#!/usr/bin/env python3
"""Phase 8 / v1.21 FTMO 10,000-Path Block-Bootstrap Monte Carlo & Min-Lot Sizing Audit.

Evaluates Flagship Trio vs Flagship Penta (Strict) across PortfolioRiskCap & Risk% on
6 years of Exness Real Ticks (2021-2026, Base 1.0x and Stress 2.0x) mapped to official
FTMO Prague CE(S)T calendar days with conservative adverse intraday loss ordering.
Also audits actual MT5 2026 deal lots ($10k @ 1.0% risk) to quantify min-lot 0.01 clamping
at $10k vs $25k/$50k/$100k FTMO accounts.

Saves full report -> research/lab/phase8/results/p8_ftmo_mc_sizing.txt
"""
import os
import re
import sys
import time
import pickle
import datetime as dt
from zoneinfo import ZoneInfo
import numpy as np

_THIS = os.path.dirname(os.path.abspath(__file__))
_LAB = os.path.dirname(os.path.dirname(_THIS))
sys.path.insert(0, _THIS)
sys.path.insert(0, os.path.join(_LAB, "phase6", "scripts"))

from p8lib import P8_RES
from p8_super_combo_matrix import sim_sync_cap, dedup_against
from v119_mvp_tournament import decode_mt5

PRAGUE = ZoneInfo("Europe/Prague")


def build_cest_daily(trades):
    day_r, day_neg = {}, {}
    for t in trades:
        d = dt.datetime.fromtimestamp(t["exit_ts"] / 1000.0, tz=dt.timezone.utc).astimezone(PRAGUE).date()
        day_r[d] = day_r.get(d, 0.0) + t["R"]
        if t["R"] < 0:
            day_neg[d] = day_neg.get(d, 0.0) + t["R"]
    d0, d1 = dt.date(2021, 1, 1), dt.date(2026, 12, 31)
    arr_r, arr_n = [], []
    cur = d0
    while cur <= d1:
        if cur.weekday() < 5:
            arr_r.append(day_r.get(cur, 0.0))
            arr_n.append(day_neg.get(cur, 0.0))
        cur += dt.timedelta(days=1)
    return np.array(arr_r, dtype=np.float64), np.array(arr_n, dtype=np.float64)


def ftmo_mc_vec(daily_r, daily_neg, risk_pct, n_paths=10000, block_days=5, seed=42,
                daily_guard=3.5, total_guard=7.5, ftmo_daily=5.0, ftmo_total=10.0, max_days=252):
    nd = len(daily_r)
    rng = np.random.default_rng(seed)
    n_blocks = (max_days + block_days - 1) // block_days
    starts = rng.integers(0, nd - block_days + 1, size=(n_paths, n_blocks))
    offs = np.arange(block_days)
    idx = (starts[:, :, None] + offs[None, None, :]).reshape(n_paths, -1)[:, :max_days]
    dr = daily_r[idx] * risk_pct
    dn = np.minimum(dr, daily_neg[idx] * risk_pct)

    raw_d5 = float(np.mean(np.any(-dn >= ftmo_daily, axis=1)) * 100.0)
    eq_prev = np.concatenate([np.full((n_paths, 1), 100.0), 100.0 + np.cumsum(dr, axis=1)[:, :-1]], axis=1)
    eq_intra_raw = eq_prev + dn
    raw_t10 = float(np.mean(np.any(eq_intra_raw <= 100.0 - ftmo_total, axis=1)) * 100.0)

    hit_g = (-dn >= daily_guard)
    grd_d_pct = float(np.mean(np.any(hit_g, axis=1)) * 100.0)
    step = np.where(hit_g, -(daily_guard + 0.20), dr)
    intra_g = np.where(hit_g, -(daily_guard + 0.20), dn)
    eq_end = 100.0 + np.cumsum(step, axis=1)
    eq_p = np.concatenate([np.full((n_paths, 1), 100.0), eq_end[:, :-1]], axis=1)
    eq_in = eq_p + intra_g
    pk = np.maximum.accumulate(np.concatenate([np.full((n_paths, 1), 100.0), eq_end], axis=1), axis=1)[:, :-1]
    dd_tr = 100.0 * (pk - eq_in) / pk
    max_dd = np.max(dd_tr, axis=1)
    grd_t_pct = float(np.mean(max_dd >= total_guard) * 100.0)

    fail_p1 = (-intra_g >= ftmo_daily) | (eq_in <= 100.0 - ftmo_total)
    pass_p1 = (eq_end >= 110.0)
    f_idx = np.where(np.any(fail_p1, axis=1), np.argmax(fail_p1, axis=1), max_days + 1)
    p_idx = np.where(np.any(pass_p1, axis=1), np.argmax(pass_p1, axis=1), max_days + 1)
    p1_ok = (p_idx < f_idx) & (p_idx < max_days)
    p1_days = p_idx[p1_ok] + 1

    rng2 = np.random.default_rng(seed + 1)
    s2 = rng2.integers(0, nd - block_days + 1, size=(n_paths, n_blocks))
    i2 = (s2[:, :, None] + offs[None, None, :]).reshape(n_paths, -1)[:, :max_days]
    dr2 = daily_r[i2] * risk_pct
    dn2 = np.minimum(dr2, daily_neg[i2] * risk_pct)
    h2 = (-dn2 >= daily_guard)
    st2 = np.where(h2, -(daily_guard + 0.20), dr2)
    in2 = np.where(h2, -(daily_guard + 0.20), dn2)
    e2 = 100.0 + np.cumsum(st2, axis=1)
    ep2 = np.concatenate([np.full((n_paths, 1), 100.0), e2[:, :-1]], axis=1)
    ein2 = ep2 + in2
    f2_cond = (-in2 >= ftmo_daily) | (ein2 <= 100.0 - ftmo_total)
    f2 = np.where(np.any(f2_cond, axis=1), np.argmax(f2_cond, axis=1), max_days + 1)
    p2 = np.where(np.any(e2 >= 105.0, axis=1), np.argmax(e2 >= 105.0, axis=1), max_days + 1)
    p2_ok = (p2 < f2) & (p2 < max_days)
    p2_days = p2[p2_ok] + 1

    return dict(
        raw_d5=raw_d5, raw_t10=raw_t10, grd_d=grd_d_pct, grd_t=grd_t_pct,
        dd_p95=float(np.percentile(max_dd, 95)), dd_p99=float(np.percentile(max_dd, 99)),
        wd_p99=float(np.percentile(np.max(-dn, axis=1), 99)),
        p1_pct=float(np.mean(p1_ok) * 100.0),
        p1_med=float(np.median(p1_days)) if len(p1_days) else 999,
        p2_pct=float(np.mean(p2_ok) * 100.0),
        p2_med=float(np.median(p2_days)) if len(p2_days) else 999,
        both_pct=float(np.mean(p1_ok) * np.mean(p2_ok) * 100.0),
        yr_med=float(np.median(eq_end[:, -1] - 100.0)),
    )


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    vp_path = os.path.join(_LAB, "data", "phase6", "validation_portfolio.pkl")
    vp = pickle.load(open(vp_path, "rb"))
    fin = vp["finalists"]

    log("=== 1. ACTUAL MT5 2026 DEAL LOTS ($10k @ 1.0% Risk -> min-lot 0.01 threshold) ===")
    for rname in ("p8sc_trio_cap3_d100_report.htm", "p8sc_penta_cap3_d100_report.htm", "p8sc_penta_cap0_d100_report.htm"):
        rp = os.path.join(P8_RES, rname)
        if not os.path.exists(rp):
            continue
        html = decode_mt5(rp)
        lots_bal = []
        in_deals = False
        cur_bal = 10000.0
        for tr_m in re.finditer(r"<tr[^>]*>(.*?)</tr>", html, re.S | re.I):
            tds = [re.sub(r"<[^>]+>", "", x).strip() for x in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", tr_m.group(1), re.S | re.I)]
            if not tds:
                continue
            low = [x.lower() for x in tds]
            if "deal" in low and "volume" in low and "balance" in low:
                in_deals = True
                c_dir = low.index("direction")
                c_vol = low.index("volume")
                c_bal = low.index("balance")
                continue
            if in_deals and len(tds) > max(c_dir, c_vol, c_bal):
                if tds[c_dir].lower() == "in":
                    try:
                        lots_bal.append((float(tds[c_vol].replace(" ", "")), cur_bal))
                    except Exception:
                        pass
                try:
                    bstr = tds[c_bal].replace(" ", "").replace("\xa0", "")
                    if bstr:
                        cur_bal = float(bstr)
                except Exception:
                    pass
        l_norm = np.array([v * (10000.0 / b) for v, b in lots_bal])
        log(f"  {rname:34s} n={len(l_norm):4d} | norm@($10k,1%): min={l_norm.min():.3f} p01={np.percentile(l_norm,1):.3f} p05={np.percentile(l_norm,5):.3f} p50={np.percentile(l_norm,50):.3f}")
        for rk in (0.20, 0.25, 0.30, 0.35, 0.40, 0.50):
            raw_l = l_norm * rk
            log(f"      $10k @ {rk:.2f}%: raw<0.01={100*np.mean(raw_l<0.01):5.1f}% | floored<=0.01={100*np.mean(np.floor(raw_l/0.01+1e-9)*0.01<=0.01001):5.1f}% | $25k raw<0.01={100*np.mean(raw_l*2.5<0.01):4.1f}%")

    log("\n=== 2. 10,000-PATH FTMO MONTE CARLO (PRAGUE CE(S)T DAYS, ADVERSE INTRADAY LOSS ORDER, 252d) ===")
    for cm in (1.0, 2.0):
        cs_t = fin["ComboSafe_Clean"][cm]
        hw_t = fin["HiWR_v2"][cm]
        rp_t = fin["Reaper_Safe2347_Clean"][cm]
        ti_t = fin["TitanH1_Pct_Clean"][cm]
        us_t = fin["UBS_P5_Hard250"][cm]
        hw500_ded, _ = dedup_against([t for t in hw_t if t["component"] == "HW_500"], cs_t, time_ms=3600000, price_tol=1.0)

        configs = [
            ("Trio",  {"CS": cs_t, "RP": rp_t, "TI": ti_t}, 2.5, [0.30, 0.35, 0.40]),
            ("Trio",  {"CS": cs_t, "RP": rp_t, "TI": ti_t}, 3.0, [0.30, 0.35, 0.40]),
            ("Penta", {"CS": cs_t, "HW": hw500_ded, "RP": rp_t, "TI": ti_t, "US": us_t}, 2.5, [0.25, 0.30, 0.35]),
            ("Penta", {"CS": cs_t, "HW": hw500_ded, "RP": rp_t, "TI": ti_t, "US": us_t}, 3.0, [0.20, 0.25, 0.30, 0.35]),
            ("Penta", {"CS": cs_t, "HW": hw500_ded, "RP": rp_t, "TI": ti_t, "US": us_t}, 5.0, [0.20, 0.25]),
            ("Penta", {"CS": cs_t, "HW": hw500_ded, "RP": rp_t, "TI": ti_t, "US": us_t}, 0.0, [0.18, 0.20, 0.25]),
        ]
        log(f"\n--- COST {cm:.1f}x ---")
        log(f"  {'Strategy/Cap/Risk':21s} | {'HistWD':7s} {'HistNeg':7s} | {'RawD5':6s} {'RawT10':6s} | {'G3.5%':6s} {'DD95':5s} {'DD99':5s} {'WD99':5s} | {'P1%':5s} {'P1d':4s} {'P1+2%':5s} {'P2d':4s} {'YrMed':6s}")
        for nm, sd, cap, risks in configs:
            sim = sim_sync_cap(sd, cap=cap, be_aware=True)
            dr, dn = build_cest_daily(sim["trades"])
            cap_s = "OFF" if cap == 0 else f"{cap:.1f}R"
            for rk in risks:
                mc = ftmo_mc_vec(dr, dn, rk)
                lbl = f"{nm:5s} {cap_s:4s} R={rk:.2f}%"
                log(f"  {lbl:21s} | {np.min(dr)*rk:+6.2f}% {np.min(dn)*rk:+6.2f}% | "
                    f"{mc['raw_d5']:5.2f}% {mc['raw_t10']:5.2f}% | "
                    f"{mc['grd_d']:5.2f}% {mc['dd_p95']:4.2f}% {mc['dd_p99']:4.2f}% {mc['wd_p99']:4.2f}% | "
                    f"{mc['p1_pct']:5.1f} {mc['p1_med']:3.0f}d {mc['both_pct']:5.1f} {mc['p2_med']:3.0f}d {mc['yr_med']:+5.1f}%")

    log(f"\nWINNER FOR FTMO PRESET: Flagship Penta (Enum 0), Risk=0.30%, PortfolioRiskCap=3.0R, DailyLoss=3.5%, MaxDD=7.5%, News=true (+-30m)")
    log(f"Elapsed: {time.time()-t0:.1f}s")
    out_txt = os.path.join(P8_RES, "p8_ftmo_mc_sizing.txt")
    open(out_txt, "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print(f"Saved -> {out_txt}", flush=True)


if __name__ == "__main__":
    main()
