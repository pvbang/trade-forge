"""Pillar 1b: tick-exact D1/H4 structural rules (long/short asymmetric), multi-asset."""
import os, sys, argparse
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p3lib as L
from p3_events import mk_ev, sim, fmt_stats, DAY, HOUR


def atr_arr(bars, n=14):
    h, l, c = bars["h"], bars["l"], bars["c"]
    pc = np.concatenate(([np.nan], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    out = np.full(len(c), np.nan)
    for i in range(n, len(c)):
        out[i] = np.mean(tr[i - n + 1:i + 1])
    return out


def ema(x, n):
    a = 2.0 / (n + 1); out = np.empty(len(x)); out[0] = x[0]
    for i in range(1, len(x)): out[i] = a * x[i] + (1 - a) * out[i - 1]
    return out


def sma(x, n):
    out = np.full(len(x), np.nan)
    cs = np.cumsum(np.concatenate(([0.0], x)))
    out[n - 1:] = (cs[n:] - cs[:-n]) / n
    return out


def rsi(x, n=2):
    d = np.diff(x, prepend=x[0]); up = np.maximum(d, 0); dn = np.maximum(-d, 0)
    au = np.mean(up[:n]); ad = np.mean(dn[:n]); out = np.full(len(x), np.nan)
    for i in range(n, len(x)):
        au = (au * (n - 1) + up[i]) / n; ad = (ad * (n - 1) + dn[i]) / n
        out[i] = 100 * au / max(au + ad, 1e-12)
    return out


def build_features(sym):
    m5 = L.load_m5(sym)
    day = m5["ts"] // DAY
    u, cnt = np.unique(day, return_counts=True)
    d1 = L.resample_m5(m5, 1440)
    keep = np.isin(d1["ts"] // DAY, u[cnt >= 100])
    d1 = {k: v[keep] for k, v in d1.items()}
    h4 = L.resample_m5(m5, 240)
    h4 = {k: v for k, v in h4.items() if True}
    c, h, l = d1["c"], d1["h"], d1["l"]
    n = len(c)
    atr = atr_arr(d1, 14)
    sma200 = sma(c, 200); ema20 = ema(c, 20); ema50 = ema(c, 50); ema200 = ema(c, 200)
    rsi2 = rsi(c, 2)
    rng = h - l
    inside = np.zeros(n, bool); inside[1:] = (h[1:] <= h[:-1]) & (l[1:] >= l[:-1])
    nr4 = np.zeros(n, bool); nr7 = np.zeros(n, bool)
    for i in range(7, n):
        nr4[i] = rng[i] <= np.min(rng[i - 3:i + 1]) + 1e-12
        nr7[i] = rng[i] <= np.min(rng[i - 6:i + 1]) + 1e-12
    atr_pct = np.full(n, np.nan)
    for i in range(252, n):
        w = atr[i - 252:i]; w = w[np.isfinite(w)]
        if len(w) > 50: atr_pct[i] = np.mean(w <= atr[i])
    h4_atr = atr_arr(h4, 14)
    h4_close_ts = h4["ts"] + 4 * HOUR
    j = np.searchsorted(h4_close_ts, d1["ts"] + DAY, side="right") - 1
    h4_atr_d1 = np.where((j >= 0) & (j < len(h4_atr)), h4_atr[np.clip(j, 0, len(h4_atr) - 1)], np.nan)
    ratio = h4_atr_d1 / atr
    ratio_pct = np.full(n, np.nan)
    for i in range(252, n):
        w = ratio[i - 252:i]; w = w[np.isfinite(w)]
        if len(w) > 50: ratio_pct[i] = np.mean(w <= ratio[i])
    ret = np.full(n, np.nan); ret[1:] = c[1:] / c[:-1] - 1.0
    atr_prev = np.concatenate(([np.nan], atr[:-1]))
    ext = np.abs(c - np.concatenate(([np.nan], c[:-1]))) > 1.5 * atr_prev
    ext2 = np.abs(c - np.concatenate(([np.nan], c[:-1]))) > 2.0 * atr_prev
    hh20 = np.full(n, np.nan)
    for i in range(20, n): hh20[i] = np.max(h[i - 20:i])
    ll20 = np.full(n, np.nan)
    for i in range(20, n): ll20[i] = np.min(l[i - 20:i])
    return dict(m5=m5, d1=d1, n=n, c=c, atr=atr, sma200=sma200, ema20=ema20, ema50=ema50, ema200=ema200,
                rsi2=rsi2, inside=inside, nr4=nr4, nr7=nr7, atr_pct=atr_pct, ratio_pct=ratio_pct,
                ret=ret, ext=ext, ext2=ext2, hh20=hh20, ll20=ll20)


def make_rule_events(F, rule, side_mode, sl_mult=1.5, tp_r=0.0, hold_days=3, ref_mode="close"):
    d1 = F["d1"]; n = F["n"]; c = F["c"]; atr = F["atr"]
    signal = np.zeros(n, bool); side = np.ones(n, np.int8)
    up = c > F["sma200"]; dn = c < F["sma200"]
    if rule == "trend_up":
        signal = up & np.isfinite(atr)
    elif rule == "pullback":
        signal = up & (F["rsi2"] < 10) & np.isfinite(atr)
    elif rule == "pullback2":
        signal = up & (c < F["ema20"]) & np.isfinite(atr)
    elif rule == "inside_up":
        signal = up & F["inside"] & np.isfinite(atr)
    elif rule == "nr4_up":
        signal = up & F["nr4"] & np.isfinite(atr)
    elif rule == "nr7_up":
        signal = up & F["nr7"] & np.isfinite(atr)
    elif rule == "squeeze_up":
        signal = up & ((F["atr_pct"] < 0.20) | (F["ratio_pct"] < 0.20)) & np.isfinite(atr)
    elif rule == "extdown_buy":
        pc = np.concatenate(([np.nan], c[:-1]))
        signal = (pc - c > 1.5 * np.concatenate(([np.nan], atr[:-1]))) & np.isfinite(atr)
    elif rule == "extdown2_buy":
        pc = np.concatenate(([np.nan], c[:-1]))
        signal = (pc - c > 2.0 * np.concatenate(([np.nan], atr[:-1]))) & np.isfinite(atr)
    elif rule == "breakout_up":
        signal = up & (c >= F["hh20"]) & np.isfinite(atr)
    elif rule == "trend_down":
        signal = dn & np.isfinite(atr)
    elif rule == "breakout_dn":
        signal = dn & (c <= F["ll20"]) & np.isfinite(atr)
    elif rule == "inside_dn":
        signal = dn & F["inside"] & np.isfinite(atr)
    else:
        raise ValueError(rule)
    if side_mode == "down":
        signal = (dn & np.isfinite(atr)) if rule == "trend_up" else signal
        side = -np.ones(n, np.int8)
    elif side_mode == "long":
        side = np.ones(n, np.int8)
    elif side_mode == "short":
        side = -np.ones(n, np.int8)
    idx = np.flatnonzero(signal)
    if len(idx) == 0:
        return None
    entry_ts = d1["ts"][idx] + DAY
    sd = side[idx].astype(np.int8)
    ref = c[idx]
    sl = np.where(sd > 0, ref - sl_mult * atr[idx], ref + sl_mult * atr[idx])
    tp = np.where(sd > 0, ref + tp_r * sl_mult * atr[idx], ref - tp_r * sl_mult * atr[idx]) if tp_r > 0 else np.zeros(len(idx))
    ev = mk_ev(entry_ts, sd, sl, tp=tp, max_hold_ms=hold_days * DAY)
    return ev


def run(sym, F, name, rule, side_mode="long", sl_mult=1.5, tp_r=0.0, hold_days=3):
    ev = make_rule_events(F, rule, side_mode, sl_mult, tp_r, hold_days)
    if ev is None: return name + " n=0"
    tr = sim(ev, sym)
    return fmt_stats(f"{name}", tr, days=2189)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbol", default="XAUUSD")
    a = ap.parse_args()
    sym = a.symbol
    F = build_features(sym)
    out = [f"===== {sym} D1 structural rules (tick-exact, SL 1.5xATR_D1, TP none, hold 3d, cost {L.COST[sym]}) ====="]
    tests = [
        ("trend_up", "long"), ("pullback", "long"), ("pullback2", "long"),
        ("inside_up", "long"), ("nr4_up", "long"), ("nr7_up", "long"), ("squeeze_up", "long"),
        ("extdown_buy", "long"), ("extdown2_buy", "long"), ("breakout_up", "long"),
        ("trend_up", "short"), ("breakout_dn", "short"), ("inside_dn", "short"),
    ]
    for rule, sm in tests:
        out.append(run(sym, F, f"{rule:12s} {sm:5s} sl1.5 tp0 h3", rule, sm))
    # geometry sweep on best structural rules (will refine after seeing above)
    for rule in ("inside_up", "nr4_up", "pullback", "breakout_up", "trend_up"):
        for sl in (1.0, 2.0, 2.5):
            out.append(run(sym, F, f"{rule:12s} long  sl{sl} tp0 h3", rule, "long", sl, 0.0, 3))
        for hold in (1, 5):
            out.append(run(sym, F, f"{rule:12s} long  sl1.5 tp0 h{hold}", rule, "long", 1.5, 0.0, hold))
        for tpr in (1.5, 2.5):
            out.append(run(sym, F, f"{rule:12s} long  sl1.5 tp{tpr} h3", rule, "long", 1.5, tpr, 3))
    txt = "\n".join(out)
    RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
    open(os.path.join(RES, f"struct_{sym}.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
