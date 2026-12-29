"""Pillar 2: passive limit execution on mean-reversion / absorption signals (XAUUSD, tick-exact)."""
import os, sys, argparse
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p3lib as L
from p3_events import mk_ev, sim, fmt_stats, DAY, HOUR, M5

P2 = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase2")
RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def load_feats():
    z = np.load(os.path.join(P2, "features_XAU_M5.npz"), allow_pickle=True)
    names = [str(s) for s in z["names"]]
    return z["ts"].astype(np.int64), z["c"].astype(np.float64), z["atr15"].astype(np.float64), z["X"].astype(np.float64), {n: i for i, n in enumerate(names)}


def cooldown_idx(idx, ts, cd_min):
    if cd_min <= 0: return idx
    keep = []; last = -10**18
    for i in idx:
        if ts[i] - last >= cd_min * 60000:
            keep.append(i); last = ts[i]
    return np.array(keep, dtype=np.int64)


def run_limit(sig_mask, side_mode, trend_col, k_off, ttl_min, sl_mult, tp_r, hold_min, cd_min, buf, ts, c, atr, X, ix):
    """side_mode +1 = buy limits (long), -1 = sell limits (short), 2 = both (long when trend>=0?)."""
    out = {}
    for sd, smask in ((1, sig_mask[0]), (-1, sig_mask[1])):
        idx = np.flatnonzero(smask)
        idx = cooldown_idx(idx, ts, cd_min)
        ok = np.isfinite(atr[idx]) & (atr[idx] > 0)
        idx = idx[ok]
        if len(idx) == 0:
            out[sd] = (idx, None, 0); continue
        a = atr[idx]; ref = c[idx]; entry_ts = ts[idx] + M5
        trig = ref - sd * k_off * a
        sl = trig - sd * sl_mult * a
        tp = (trig + sd * tp_r * sl_mult * a) if tp_r > 0 else np.zeros(len(idx))
        ev = mk_ev(entry_ts, np.full(len(idx), sd, np.int8), sl, tp=tp, max_hold_ms=hold_min * 60000,
                   trig=trig, expire_ts=entry_ts + ttl_min * 60000, ord_kind=2, limit_buf=buf)
        out[sd] = (idx, ev, len(idx))
    return out


def combine_trades(parts):
    tr = []
    for p in parts:
        if p and p[1] is not None:
            tr.extend(p[2])
    return sorted(tr, key=lambda t: t["entry_ts"])


def main():
    ap = argparse.ArgumentParser()
    a = ap.parse_args()
    ts, c, atr, X, ix = load_feats()
    mw = X[:, ix["m_w_imb"]]; mt = X[:, ix["m_tick_imb"]]; mq = X[:, ix["m_quote_imb"]]
    r12 = X[:, ix["ret_12"]]; rsi = X[:, ix["rsi15"]]
    h4 = X[:, ix["h4_trend"]]; d1 = X[:, ix["d1_trend"]]
    up_h4 = h4 > 0; dn_h4 = h4 < 0
    up_d1 = d1 > 0; dn_d1 = d1 < 0
    lines = [f"== Pillar 2 passive limit execution XAUUSD (buf={L.COST['XAUUSD']['limit_buf']} cost={L.COST['XAUUSD']}) =="]
    # signal definitions: (name, long_condition, short_condition)
    sigs = [
        ("wimb<-0.20", mw < -0.20, mw > 0.20),
        ("wimb<-0.15", mw < -0.15, mw > 0.15),
        ("tickimb<-0.15", mt < -0.15, mt > 0.15),
        ("quoteimb<-0.03", mq < -0.03, mq > 0.03),
        ("ret12<-1.5", r12 < -1.5, r12 > 1.5),
        ("rsi<-0.3", rsi < -0.3, rsi > 0.3),
    ]
    for tname, up, dn in (("H4up_only_long", up_h4, np.zeros(len(c), bool)), ("D1up_only_long", up_d1, np.zeros(len(c), bool)),
                          ("H4both", up_h4, dn_h4)):
        for sname, lc, sc in sigs:
            lmask = lc & up
            smask = sc & dn
            for k_off, ttl, slm, tpr, hold in ((0.5, 30, 1.5, 2.0, 120),):
                parts = []
                ntot = 0
                for sd, mask in ((1, lmask), (-1, smask)):
                    idx = cooldown_idx(np.flatnonzero(mask), ts, 120)
                    ok = np.isfinite(atr[idx]) & (atr[idx] > 0)
                    idx = idx[ok]
                    if len(idx) == 0: continue
                    a = atr[idx]; ref = c[idx]; entry_ts = ts[idx] + M5
                    trig = ref - sd * k_off * a
                    sl = trig - sd * slm * a
                    tp = trig + sd * tpr * slm * a
                    ev = mk_ev(entry_ts, np.full(len(idx), sd, np.int8), sl, tp=tp, max_hold_ms=hold * 60000,
                               trig=trig, expire_ts=entry_ts + ttl * 60000, ord_kind=2, limit_buf=L.COST['XAUUSD']['limit_buf'])
                    tr = sim(ev, "XAUUSD")
                    parts.append(tr); ntot += len(idx)
                tr = sorted([t for p in parts for t in p], key=lambda t: t["entry_ts"])
                fill = 100 * len(tr) / max(ntot, 1)
                lines.append(fmt_stats(f"{tname:13s} {sname:15s} k{k_off} ttl{ttl} sl{slm} tp{tpr} h{hold} fill={fill:4.0f}%", tr, days=2189))
    txt = "\n".join(lines)
    open(os.path.join(RES, "limit_eval.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
