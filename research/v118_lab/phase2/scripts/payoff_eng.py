"""Hướng 4b: Payoff engineering — adverse tick-flow invalidation + time-decay trên NY-ORE và
M15 RSI exhaustion fade (short). Exit flag per M5 bar: >0.5 = long exit, <-0.5 = short exit."""
import os, sys
import numpy as np, pyarrow.parquet as pq, datetime as dt
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
from simlib import simulate_events, metrics, get_m5
import candidates as C
P2 = os.path.join(ROOT, "data", "phase2")

def build_flags():
    z = np.load(os.path.join(P2, "features_XAU_M5.npz"), allow_pickle=True)
    ts = z["ts"].astype(np.int64); names = [str(s) for s in z["names"]]; X = z["X"].astype(float)
    ix = {n: i for i, n in enumerate(names)}
    m5o, _, _ = get_m5("XAUUSD")
    assert len(m5o) == len(ts) and (m5o == ts).all()
    return {"ts": ts, "tick_imb": X[:, ix["m_tick_imb"]], "w_imb": X[:, ix["m_w_imb"]], "eff": X[:, ix["m_eff"]],
            "rsi": X[:, ix["rsi15"]], "h4": X[:, ix["h4_trend"]], "atr": z["atr15"].astype(float),
            "c": z["c"].astype(float), "fwd": z["fwd"]}

def yr_stats(tr):
    if not tr: return "n=0"
    R = np.array([t["R"] for t in tr]); yy = np.array([dt.datetime.fromtimestamp(t["entry_ts"]/1000, dt.timezone.utc).year for t in tr])
    w = R[R > 0]; l = R[R <= 0]; pf = w.sum() / max(-l.sum(), 1e-9)
    per = " ".join(f"{y}:{int((yy==y).sum())}t/{R[yy==y].sum():+.1f}" for y in range(2021, 2027))
    m = metrics(tr)
    return f"n={len(R)} WR={100*len(w)/len(R):.1f}% PF={pf:.2f} expR={R.mean():+.3f} netR={R.sum():+.1f} CL={m['max_cl']} | {per}"

def main():
    F = build_flags()
    b = C.Bars("XAUUSD")
    te, ev = C.ny_ore_events(b, dict(C.DEFAULTS_NYORE))
    print("== NY-ORE payoff variants ==")
    tr0 = simulate_events(te, "XAUUSD"); print("base                 ", yr_stats(tr0))
    for th in (0.2, 0.3, 0.4, 0.5):
        for which in ("tick", "w"):
            imb = F["tick_imb"] if which == "tick" else F["w_imb"]
            flag = np.where(imb < -th, 1.0, np.where(imb > th, -1.0, 0.0))
            # only when eff/conditions? raw
            te2 = dict(te); te2["m5_exit_flag"] = flag
            tr = simulate_events(te2, "XAUUSD")
            print(f"flowexit {which} th={th}  ", yr_stats(tr))
    # time-decay variant: exit on strong same-direction momentum exhausted? skip; test adverse move trigger via w_imb & eff low
    for th in (0.25, 0.35):
        flag = np.where((F["tick_imb"] < -th) & (F["eff"] < 0.25), 1.0, np.where((F["tick_imb"] > th) & (F["eff"] < 0.25), -1.0, 0.0))
        te2 = dict(te); te2["m5_exit_flag"] = flag
        tr = simulate_events(te2, "XAUUSD")
        print(f"flowexit tick-lowEff {th}", yr_stats(tr))
    # ---- RSI fade short (rsi>0.5, h4>0) with time decay & adverse flow
    print("\n== M15 RSI>75 H4-up short fade payoff ==")
    ts = F["ts"]; c = F["c"]; atr = F["atr"]
    from signal_eval import events_from_mask
    mask = (F["rsi"] > 0.5) & (F["h4"] > 0) & np.isfinite(atr) & (atr > 0)
    for slm, tpm, hold in ((1.2, 0.6, 240), (1.2, 0.6, 60), (1.2, 0.6, 30), (1.6, 0.9, 60), (0.8, 0.4, 60)):
        idx, ev2 = events_from_mask(ts, c, atr, mask, -1, slm, tpm, hold, 60 if hold <= 60 else 240)
        if ev2 is None: continue
        tr = simulate_events(ev2, "XAUUSD"); print(f"RSI sl{slm} tp{tpm} hold{hold:3d}       ", yr_stats(tr))
    for th in (0.15, 0.25, 0.35):
        flag = np.where(F["tick_imb"] > th, -1.0, 0.0)  # adverse for short = buying flow
        idx, ev2 = events_from_mask(ts, c, atr, mask, -1, 1.2, 0.6, 240, 60)
        ev2["m5_exit_flag"] = flag
        tr = simulate_events(ev2, "XAUUSD"); print(f"RSI flowexit>|{th}| hold240", yr_stats(tr))

if __name__ == "__main__":
    main()
