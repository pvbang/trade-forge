"""Phase 4 candidate registry: builders returning (symbol, event dict) or (symbol, trades)."""
import os, sys, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import L, DAY, HOUR, M5, load_m5, COST, sim_p4
from p4_orb import orb_events, atr_map, htf_arrays
from p3_events import mk_ev, sim


def _has(sym):
    return any(os.path.exists(os.path.join(L.DATA, b, sym, "M5.parquet")) for b in ("bars", "bars_ext"))


def ib_ev(sym, sl_mode="frac", sl_frac=0.75, sl_atr=0.0, tp_r=2.0, trend="with", direction="both", anchor=(9, 30), exit_mode="ny_close"):
    m5 = load_m5(sym); atr = atr_map(m5, 15, 14)
    h4t = htf_arrays(m5, sym, 240)[0] if trend != "none" else None
    return orb_events(m5, sym, anchor=anchor, or_bars=12, offset_atr=0.05, sl_mode=sl_mode, sl_atr=sl_atr,
                      sl_frac=sl_frac, tp_r=tp_r, expire_bars=36, exit_mode=exit_mode, trend_mode=trend,
                      direction=direction, atr=atr, h4trend=h4t)


def shock_cont_ev(sym="BTCUSD", k=2.5, tickr=2.0, delay=15, off=0.1, window=180, hold=240, tp_r=2.0):
    from p4_shock_strat import build_events
    m5 = load_m5(sym)
    return build_events(m5, k=k, tickr_min=tickr, mode="cont", delay_min=delay, window_min=window, hold_min=hold,
                        off_atr=off, sl_mode="shock", tp_r=tp_r)


def flow_fixed_ev():
    from p3_flow_roll import ctx
    from p3_flow_ic import derived
    sym = "XAUUSD"
    micro, m5, F = ctx(sym)
    mm = micro[(micro["ts"] % L.DAY) == 4 * 3600000].sort_values("ts").reset_index(drop=True)
    Fd = derived(mm); tsm = mm["ts"].to_numpy().astype(np.int64)
    wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in tsm])
    m = np.isin(wd, [0, 1, 2, 3]) & (Fd["quote_n"] >= 0.013) & (Fd["w_imb"] >= 0.04) & np.isfinite(Fd["quote_n"]) & np.isfinite(Fd["w_imb"])
    idx = np.flatnonzero(m)
    et = tsm[idx] + L.M5; d1 = F["d1"]; atr1 = F["atr"]; d1c = d1["ts"] + L.DAY
    k = np.searchsorted(d1c, et, side="right") - 1
    atrd1 = atr1[np.clip(k, 0, len(atr1) - 1)]
    j = np.searchsorted(m5["ts"], et - L.M5, side="left")
    ok = (j < len(m5["ts"])) & np.isfinite(atrd1) & (atrd1 > 0)
    et, atrd1, j = et[ok], atrd1[ok], j[ok]
    ref = m5["c"][j]; sl = ref - atrd1
    return mk_ev(et, 1, sl, tp=0.0, exit_ts=et + 24 * L.HOUR, max_hold_ms=np.full(len(et), 26 * L.HOUR, dtype=np.int64), ref=ref)


def nr4_ev(sym="XAUUSD", sl_mult=1.5, hold_days=3, nr=4):
    from p3_nr4_deep import prep, events
    F = prep(sym)
    return events(F, nr=nr, trend_win=200, sl_mult=sl_mult, tp_r=0.0, hold_days=hold_days, direction="long")


def qn_trend_ev():
    import p4_qn_engines as Q
    return Q.trend_events(load_m5("XAUUSD"), "XAUUSD")


def qn_meanrev_ev():
    import p4_qn_engines as Q
    return Q.meanrev_events(load_m5("XAUUSD"), "XAUUSD")


def ubs_gated_trades(gate="vol>=0.8", cost=None):
    from p4_beaver_upgrade import run_gated
    import numpy as np
    def gate_fn(f):
        if gate == "vol>=0.8":
            return f["vol"] >= 0.8, f["vol"] >= 0.8
        if gate == "vol>=1.0":
            return f["vol"] >= 1.0, f["vol"] >= 1.0
        return np.ones(len(f["vol"]), bool), np.ones(len(f["vol"]), bool)
    tr, line = run_gated("XAUUSD", gate_fn, "UBS " + gate, cost=cost)
    return tr


def get_event_candidates():
    """name -> (symbol, event_dict) tick-simulatable candidates."""
    cands = {}
    if _has("XAUUSD"):
        cands["XAU_IB_mid_tp3"] = ("XAUUSD", ib_ev("XAUUSD", "mid", 1.0, 0.0, 3.0, "with"))
        cands["XAU_IB_frac75_tp2"] = ("XAUUSD", ib_ev("XAUUSD", "frac", 0.75, 0.0, 2.0, "with"))
        cands["XAU_FlowFixed"] = ("XAUUSD", flow_fixed_ev())
        cands["XAU_NR4_D1"] = ("XAUUSD", nr4_ev())
        cands["XAU_QN_Trend"] = ("XAUUSD", qn_trend_ev())
        cands["XAU_QN_MeanRev"] = ("XAUUSD", qn_meanrev_ev())
    if _has("USTEC"):
        cands["USTEC_IB_frac75_tp2"] = ("USTEC", ib_ev("USTEC", "frac", 0.75, 0.0, 2.0, "with"))
    if _has("US30"):
        cands["US30_IB_long_tp2"] = ("US30", ib_ev("US30", "frac", 1.0, 0.0, 2.0, "none", "long"))
    if _has("BTCUSD"):
        cands["BTC_ShockCont"] = ("BTCUSD", shock_cont_ev())
    return cands
