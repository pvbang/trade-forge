"""Hướng 1-4: Xây ma trận đặc trưng phi truyền thống trên M5 XAUUSD (2021-2026)
(price-action/fractal, tick microstructure, cross-asset lead-lag) + forward returns.
Output: data/phase2/features_XAU_M5.npz (X float32 [n,F], names, ts, atr15, fwd_usd [n,4], c)
"""
import os, sys, time
import numpy as np
import pyarrow.parquet as pq
import pandas as pd

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
from simlib import load_bars
from scanlib import ema, atr_sma, DAY, HOUR, M5

P2 = os.path.join(ROOT, "data", "phase2")


def map_htf(ts, hb, T, v, lag_close=0):
    close_ts = hb["ts"].astype(np.int64) + T
    j = np.searchsorted(close_ts, ts + lag_close, side="right") - 1
    out = np.full(len(ts), np.nan)
    ok = (j >= 0) & (j < len(v))
    out[ok] = v[j[ok]]
    return out


def load_ext_m5(sym):
    p = os.path.join(ROOT, "data", "bars_ext", sym, "M5.parquet")
    if not os.path.exists(p):
        return None
    t = pq.read_table(p)
    return {k: t[k].to_numpy() for k in ("ts", "o", "h", "l", "c", "ticks")}


def align_asof(ts, ets, eclose, eticks):
    # last ext bar with close time <= signal time -> index of last ext bar whose ts+M5 <= ts+M5 => ets <= ts
    j = np.searchsorted(ets, ts, side="right") - 1
    ok = j >= 0
    c = np.full(len(ts), np.nan); v = np.full(len(ts), np.nan)
    c[ok] = eclose[j[ok]]; v[ok] = eticks[j[ok]]
    return c, v, j


def main():
    t0 = time.time()
    m5 = load_bars("XAUUSD", "M5")
    ts = m5["ts"].astype(np.int64)
    o, h, l, c = [m5[k].astype(np.float64) for k in ("o", "h", "l", "c")]
    sp = m5["avg_spread"].astype(np.float64)
    ticks = m5["ticks"].astype(np.float64)
    n = len(ts)
    micro = pq.read_table(os.path.join(P2, "micro_XAUUSD_M5.parquet")).to_pandas()
    # align micro on ts (same grid expected); reindex
    if len(micro) != n or not (micro["ts"].to_numpy() == ts).all():
        micro = micro.set_index("ts").reindex(ts).reset_index()
    mcol = {k: micro[k].to_numpy(dtype=np.float64) for k in micro.columns if k != "ts"}

    # HTF series
    m15 = load_bars("XAUUSD", "M15"); h1 = load_bars("XAUUSD", "H1"); h4 = load_bars("XAUUSD", "H4")
    d1 = load_bars("XAUUSD", "D1")
    atr15_b = atr_sma(m15["h"].astype(np.float64), m15["l"].astype(np.float64), m15["c"].astype(np.float64), 14)
    atr_h1_b = atr_sma(h1["h"].astype(np.float64), h1["l"].astype(np.float64), h1["c"].astype(np.float64), 14)
    atr15 = map_htf(ts, m15, 15 * 60000, atr15_b, M5)
    atrh1 = map_htf(ts, h1, HOUR, atr_h1_b, M5)
    # M15 RSI14
    mc = m15["c"].astype(np.float64)
    dd = np.diff(mc, prepend=mc[0])
    up = np.maximum(dd, 0); dn = np.maximum(-dd, 0)
    au = np.empty_like(mc); ad = np.empty_like(mc); au[0] = up[:14].mean(); ad[0] = dn[:14].mean()
    for i in range(1, len(mc)):
        au[i] = au[i-1] + (up[i] - au[i-1]) / 14.0
        ad[i] = ad[i-1] + (dn[i] - ad[i-1]) / 14.0
    rsi15 = 100 * au / np.maximum(au + ad, 1e-12)
    rsi_m = map_htf(ts, m15, 15 * 60000, rsi15, M5)
    h1_trend_b = np.sign(ema(h1["c"].astype(np.float64), 50) - ema(h1["c"].astype(np.float64), 200))
    h4_trend_b = np.sign(ema(h4["c"].astype(np.float64), 50) - ema(h4["c"].astype(np.float64), 200))
    h1_tr = map_htf(ts, h1, HOUR, h1_trend_b, M5)
    h4_tr = map_htf(ts, h4, 4 * HOUR, h4_trend_b, M5)

    # per-bar & day context (daily open/high/low from bars via UTC day)
    day = ts // DAY
    d1_trend_b = np.sign(ema(d1["c"].astype(np.float64), 50) - ema(d1["c"].astype(np.float64), 200))
    d1_tr = map_htf(ts, d1, DAY, d1_trend_b, M5)
    # day open & running high/low using numpy per day
    day_open = np.empty(n); day_hi = np.empty(n); day_lo = np.empty(n)
    starts = np.concatenate(([0], np.flatnonzero(np.diff(day)) + 1))
    ends = np.concatenate((np.flatnonzero(np.diff(day)) + 1, [n]))
    for s, e in zip(starts, ends):
        day_open[s:e] = o[s]
        day_hi[s:e] = np.maximum.accumulate(h[s:e])
        day_lo[s:e] = np.minimum.accumulate(l[s:e])
    # prev day H/L
    uday = day[starts]
    dhigh_day = np.array([h[s:e].max() for s, e in zip(starts, ends)])
    dlow_day = np.array([l[s:e].min() for s, e in zip(starts, ends)])
    prev_h = np.full(n, np.nan); prev_l = np.full(n, np.nan)
    for k, (s, e) in enumerate(zip(starts, ends)):
        if k > 0:
            prev_h[s:e] = dhigh_day[k - 1]; prev_l[s:e] = dlow_day[k - 1]

    d = {}
    a15 = np.where(np.isfinite(atr15) & (atr15 > 0), atr15, np.nan)
    def rk(k):
        out = np.full(n, np.nan); out[k:] = c[k:] - c[:-k]; return out
    for k in (1, 3, 6, 12, 24, 48):
        d[f"ret_{k}"] = rk(k) / a15
    # vwap & sigma on M5 typical close cumulative per day
    vwap = np.empty(n); vstd = np.empty(n)
    tp = (h + l + c) / 3.0
    for s, e in zip(starts, ends):
        cs = np.cumsum(tp[s:e]); k = np.arange(1, e - s + 1)
        vw = cs / k; sq = np.cumsum((tp[s:e] - vw) ** 2)
        vwap[s:e] = vw; vstd[s:e] = np.sqrt(np.maximum(sq / k, 1e-12))
    d["z_vwap"] = (c - vwap) / np.maximum(vstd, 1e-9)
    d["vwap_dist_atr"] = (c - vwap) / a15
    d["day_pos"] = (c - day_open) / a15
    d["day_range_pos"] = (day_hi - day_lo) / a15
    d["range_atr"] = (h - l) / a15
    d["dist_ph_atr"] = (prev_h - c) / a15
    d["dist_pl_atr"] = (c - prev_l) / a15
    d["h1_trend"] = h1_tr; d["h4_trend"] = h4_tr; d["d1_trend"] = d1_tr
    d["rsi15"] = (rsi_m - 50.0) / 50.0
    e200 = ema(c, 200)
    d["ema200_dist"] = (c - e200) / a15
    d["atr_ratio_15_h1"] = a15 / np.maximum(atrh1, 1e-9)
    a5 = atr_sma(h, l, c, 14); a48 = atr_sma(h, l, c, 48)
    d["vol_ratio_m5"] = a5 / np.maximum(a48, 1e-9)
    # fractal efficiency & variance ratio & moments
    dc = np.diff(c, prepend=c[0])
    abs_cs = np.concatenate(([0.0], np.cumsum(np.abs(dc))))
    for k in (12, 48):
        net = np.concatenate((np.full(k, np.nan), np.abs(c[k:] - c[:-k])))
        path = np.concatenate((np.full(k, np.nan), abs_cs[k + 1:] - abs_cs[1:n - k + 1]))
        d[f"eff_{k}"] = np.where(path > 0, net / np.maximum(path, 1e-12), 0.0)
    ds = pd.Series(dc)
    rk_series = pd.Series(c)
    for k in (5, 12):
        rk = pd.Series(c - pd.Series(np.concatenate((np.full(k, np.nan), c[:-k]))))
        v_k = rk.rolling(24, min_periods=24).var()
        v_base = ds.rolling(24 * k, min_periods=24 * k).var()
        d[f"vr_{k}"] = (v_k / (k * v_base + 1e-18)).to_numpy()
    for k in (24, 96):
        d[f"skew_{k}"] = ds.rolling(k, min_periods=k).skew().to_numpy()
        d[f"kurt_{k}"] = ds.rolling(k, min_periods=k).kurt().to_numpy()
    upb = (dc > 0).astype(np.float64)
    p_up = pd.Series(upb).rolling(48, min_periods=48).mean().to_numpy()
    p_c = np.clip(p_up, 1e-6, 1 - 1e-6)
    d["entropy_48"] = -(p_c * np.log(p_c) + (1 - p_c) * np.log(1 - p_c)) / np.log(2)
    # tick volume z
    tk_cs = np.concatenate(([0.0], np.cumsum(ticks)))
    roll = np.full(n, np.nan); roll[96:] = (tk_cs[97:] - tk_cs[1:-96]) / 96.0
    d["tickvol_z"] = np.log1p(ticks) - np.log1p(np.maximum(roll, 1.0))
    d["hour_sin"] = np.sin(2 * np.pi * ((ts % DAY) / DAY)); d["hour_cos"] = np.cos(2 * np.pi * ((ts % DAY) / DAY))
    d["sess_london"] = (((ts % DAY) >= 7 * HOUR) & ((ts % DAY) < 12 * HOUR)).astype(float)
    d["sess_ny"] = (((ts % DAY) >= 12 * HOUR) & ((ts % DAY) < 21 * HOUR)).astype(float)

    # ---------------- microstructure
    m = mcol
    nn = np.maximum(m["n"], 1.0)
    d["m_tick_imb"] = m["tick_imb"]
    d["m_w_imb"] = m["w_imb"]
    d["m_eff"] = m["eff_ratio"]
    d["m_ofi"] = m["ofi"] / np.maximum(m["spread_mean"] * nn, 1e-9)
    d["m_quote_imb"] = m["quote_imb"] / np.maximum(m["spread_mean"] * nn, 1e-9)
    d["m_spread_rel"] = m["spread_mean"] / np.maximum(a15, 1e-9)
    sp_s = pd.Series(sp).rolling(96, min_periods=20).median().to_numpy()
    sp_s = np.where(np.isfinite(sp_s), sp_s, np.nanmedian(sp))
    d["m_spread_z"] = (m["spread_mean"] - sp_s) / (sp_s + 1e-9)
    d["m_rv_atr"] = m["rv"] / np.maximum(a15, 1e-9)
    d["m_tick_skew"] = np.clip(m["skew"], -10, 10)
    d["m_tick_kurt"] = np.clip(m["kurt"], -5, 50)
    d["m_run_imb"] = (m["max_up_run"] - m["max_dn_run"]) / (m["max_up_run"] + m["max_dn_run"] + 1.0)
    d["m_burst"] = m["burst_max1s"] / nn
    d["m_accel"] = (m["ticks_h2"] - m["ticks_h1"]) / nn
    d["m_disp_shift"] = (m["disp_h2"] - m["disp_h1"]) / np.maximum(m["rv"], 1e-9)
    d["m_t_high"] = m["t_high_frac"]; d["m_t_low"] = m["t_low_frac"]
    d["m_eff_x_tickimb"] = m["eff_ratio"] * m["tick_imb"]
    d["m_path_per_tick"] = m["path"] / np.maximum(nn * m["spread_mean"], 1e-9)

    # ---------------- cross-asset
    cross_syms = ["XAGUSD", "EURUSD", "USDJPY", "DXY"]
    aligned_close = {}
    for sym in cross_syms:
        eb = load_ext_m5(sym)
        if eb is None:
            print("skip missing ext", sym); continue
        ec, ev, j = align_asof(ts, eb["ts"].astype(np.int64), eb["c"].astype(np.float64), eb["ticks"].astype(np.float64))
        aligned_close[sym] = ec
        # returns in bps normalized by rolling 96 std of 1-bar pct return
        pct = np.full(n, np.nan)
        r1 = np.diff(np.log(np.maximum(ec, 1e-9)), prepend=np.nan)
        r1 = np.concatenate(([np.nan], r1[1:])) if len(r1) == n else r1
        r1 = np.concatenate(([np.nan], np.diff(np.log(np.maximum(ec, 1e-9)))))
        for k in (3, 12, 48):
            rr = np.full(n, np.nan)
            ok = np.arange(n) >= k
            rr[ok] = np.log(ec[ok] / ec[np.arange(n)[ok] - k])
            d[f"{sym}_ret_{k}"] = rr
        # standardized z of 1-bar return
        sd = pd.Series(r1).rolling(96, min_periods=30).std().to_numpy()
        sd = np.where(np.isfinite(sd) & (sd > 0), sd, np.nan)
        d[f"{sym}_z1"] = r1 / sd
    # gold normalized returns for cross diff
    def gold_ret(k):
        out = np.full(n, np.nan); out[k:] = c[k:] - c[:-k]; return out / a15
    if "XAGUSD" in aligned_close:
        xc = aligned_close["XAGUSD"]
        # ratio z-score of log(xau/xag) vs rolling 288
        lr = np.log(np.maximum(c, 1e-9) / np.maximum(xc, 1e-9))
        lr = np.where(np.isfinite(lr), lr, np.nan)
        ls = pd.Series(lr)
        rz = ((ls - ls.rolling(288, min_periods=200).mean()) / (ls.rolling(288, min_periods=200).std() + 1e-12)).to_numpy()
        d["xau_xag_ratio_z"] = rz
        d["xag_lead_6"] = np.nan_to_num(np.array(d.get("XAGUSD_ret_3", np.zeros(n)))) - np.nan_to_num(gold_ret(3)) * 0.01
        # silver recent move minus gold recent move (normalized to comparable units using own SD)
        if "XAGUSD_z1" in d:
            xz = np.nan_to_num(d["XAGUSD_z1"])
            gz = np.nan_to_num(np.nan_to_num(d["ret_1"]) / np.nan_to_num(np.nanstd(np.nan_to_num(d["ret_1"]))))
            d["xau_xag_zdiv"] = xz - gz
    if "DXY" in aligned_close and "EURUSD_z1" in d:
        d["usd_shock"] = np.nan_to_num(d.get("DXY_z1", np.zeros(n))) - np.nan_to_num(d.get("EURUSD_z1", np.zeros(n)))

    names = sorted(d.keys())
    X = np.column_stack([np.nan_to_num(d[k].astype(np.float64), nan=0.0, posinf=0.0, neginf=0.0) for k in names]).astype(np.float32)
    # forward returns in USD (over k M5 bars) using close prices; last k rows invalid
    fwd = np.full((n, 4), np.nan, dtype=np.float64)
    for j, k in enumerate((6, 12, 24, 48)):
        fwd[:n - k, j] = c[k:] - c[:n - k]
    np.savez_compressed(os.path.join(P2, "features_XAU_M5.npz"), X=X, names=np.array(names), ts=ts,
                        atr15=np.nan_to_num(atr15, nan=0.0), fwd=fwd, c=c, ticks=ticks, sp=sp)
    print(f"[feat] X={X.shape} feat={len(names)} {time.time()-t0:.0f}s -> features_XAU_M5.npz")
    print(names)


if __name__ == "__main__":
    main()
