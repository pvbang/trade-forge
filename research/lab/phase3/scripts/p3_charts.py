"""Phase 3 charts: stitched equity, monthly heatmap, flow IC stability, cross-asset lead-lag, MC, plateau."""
import os, sys, datetime as dt, itertools
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from scipy.stats import rankdata, pearsonr
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts"))
import p3lib as L
from p3_events import sim, folds
from p3_flow_roll import ctx
from p3_flow_ic import derived
from p3_final_h04 import main as _unused
from p3_events import mk_ev
from simlib import simulate_events, metrics
from p3_events import simulate_pair_safe as simulate_pair
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CH = os.path.join(ROOT, "phase3", "charts"); os.makedirs(CH, exist_ok=True)


def h04_fixed_ev(thrq=0.013, thrw=0.04, tp_r=0.0, sl_mult=1.0):
    micro, m5, F = ctx("XAUUSD")
    mm = micro[(micro["ts"] % L.DAY) == 4 * 3600000].sort_values("ts").reset_index(drop=True)
    Fd = derived(mm); tsm = mm["ts"].to_numpy().astype(np.int64)
    wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in tsm])
    m = np.isin(wd, [0, 1, 2, 3]) & (Fd["quote_n"] >= thrq) & (Fd["w_imb"] >= thrw) & np.isfinite(Fd["quote_n"]) & np.isfinite(Fd["w_imb"])
    idx = np.flatnonzero(m); et = tsm[idx] + L.M5
    d1 = F["d1"]; atr1 = F["atr"]; d1c = d1["ts"] + L.DAY
    k = np.searchsorted(d1c, et, side="right") - 1
    atrd1 = atr1[np.clip(k, 0, len(atr1) - 1)]
    j = np.searchsorted(m5["ts"], et - L.M5, side="left")
    ok = (j < len(m5["ts"])) & np.isfinite(atrd1) & (atrd1 > 0)
    et, atrd1, j = et[ok], atrd1[ok], j[ok]
    ref = m5["c"][j]; sl = ref - sl_mult * atrd1
    tp = ref + tp_r * atrd1 if tp_r > 0 else np.zeros(len(ref))
    return mk_ev(et, 1, sl, tp=tp, exit_ts=et + 24 * L.HOUR, max_hold_ms=np.full(len(et), 26 * L.HOUR, dtype=np.int64), ref=ref)


def equity_curve(trades, risk_pct=1.0):
    tr = sorted(trades, key=lambda t: t["exit_ts"])
    eq = 1.0; xs = []; ys = []
    for t in tr:
        eq *= 1.0 + (risk_pct / 100.0) * t["R"]
        xs.append(dt.datetime.fromtimestamp(t["exit_ts"] / 1000, dt.timezone.utc)); ys.append(eq)
    return xs, ys


def chart_stitched(tr, fname, title):
    st = [t for t in tr if dt.datetime(2023, 1, 1, tzinfo=dt.timezone.utc).timestamp() * 1000 <= t["entry_ts"]]
    xs, ys = equity_curve(st)
    fig, ax = plt.subplots(figsize=(12, 5))
    ax.plot(xs, ys, lw=1.4, color="#2563eb")
    for lo, hi, lab in folds():
        ax.axvline(dt.datetime.fromtimestamp(lo / 1000, dt.timezone.utc), color="gray", lw=0.5, alpha=0.5)
    ax.set_yscale("log"); ax.set_ylabel("Equity x (1% risk/trade)"); ax.set_title(title)
    ax.grid(alpha=0.3); fig.tight_layout(); fig.savefig(os.path.join(CH, fname)); plt.close(fig)


def chart_monthly(tr, fname, title):
    import collections
    m = collections.defaultdict(float)
    for t in tr:
        d = dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc)
        m[(d.year, d.month)] += t["R"]
    years = sorted({k[0] for k in m})
    grid = np.full((len(years), 12), np.nan)
    for i, y in enumerate(years):
        for mo in range(1, 13):
            if (y, mo) in m: grid[i, mo - 1] = m[(y, mo)]
    fig, ax = plt.subplots(figsize=(11, 0.6 * len(years) + 2))
    v = np.nanmax(np.abs(grid)) if np.isfinite(grid).any() else 1
    im = ax.imshow(grid, cmap="RdYlGn", vmin=-v, vmax=v, aspect="auto")
    ax.set_xticks(range(12)); ax.set_xticklabels(["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"])
    ax.set_yticks(range(len(years))); ax.set_yticklabels(years)
    for i in range(len(years)):
        for j in range(12):
            if np.isfinite(grid[i, j]): ax.text(j, i, f"{grid[i, j]:+.1f}", ha="center", va="center", fontsize=7)
    ax.set_title(title); fig.colorbar(im, ax=ax, label="net R"); fig.tight_layout(); fig.savefig(os.path.join(CH, fname)); plt.close(fig)


def chart_ic_stability():
    sel = [("XAUUSD", 4, "quote_n"), ("XAUUSD", 4, "w_imb"), ("XAUUSD", 0, "tick_skew"), ("XAUUSD", 20, "tick_skew"),
           ("US500", 16, "disp_shift"), ("EURUSD", 20, "run_imb")]
    fig, ax = plt.subplots(figsize=(10, 5))
    for sym, hour, feat in sel:
        micro, m5, F = ctx(sym)
        mm = micro[(micro["ts"] % L.DAY) == hour * 3600000].sort_values("ts").reset_index(drop=True)
        Fd = derived(mm); tsm = mm["ts"].to_numpy().astype(np.int64)
        j = np.searchsorted(m5["ts"], tsm, side="left")
        ok = (j < len(m5["ts"]) - 289)
        jc = np.clip(j, 0, len(m5["ts"]) - 1)
        t1 = tsm + L.DAY
        k = np.searchsorted(m5["ts"], t1, side="left")
        ok &= (k < len(m5["ts"])) & (np.abs(m5["ts"][np.minimum(k, len(m5["ts"]) - 1)] - t1) <= 4 * 3600000)
        fwd = np.full(len(tsm), np.nan); fwd[ok] = m5["c"][k[ok]] / m5["c"][jc[ok]] - 1.0
        wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in tsm])
        elig = np.isin(wd, [0, 1, 2, 3]) & np.isfinite(fwd) & np.isfinite(Fd[feat])
        yrs = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).year for t in tsm])
        ics = []
        for y in range(2021, 2027):
            m = elig & (yrs == y)
            if m.sum() < 50: ics.append(np.nan); continue
            rx = rankdata(Fd[feat][m]); ry = rankdata(fwd[m]); rx -= rx.mean(); ry -= ry.mean()
            ics.append(float((rx * ry).sum() / np.sqrt((rx * rx).sum() * (ry * ry).sum())))
        ax.plot(range(2021, 2027), ics, marker="o", label=f"{sym} h{hour:02d} {feat}")
    ax.axhline(0, color="k", lw=0.8); ax.set_xticks(range(2021, 2027)); ax.set_ylabel("Rank IC (24h forward)")
    ax.set_title("Phase 3 order-flow feature Rank IC stability by year"); ax.legend(fontsize=8); ax.grid(alpha=0.3)
    fig.tight_layout(); fig.savefig(os.path.join(CH, "flow_ic_stability.png")); plt.close(fig)


def chart_leadlag():
    syms = ["XAGUSD", "EURUSD", "USDJPY", "DXY"]
    base = L.load_m5("XAUUSD"); ts = base["ts"]; r0 = np.diff(np.log(base["c"]), prepend=np.log(base["c"][0]))
    fig, ax = plt.subplots(figsize=(10, 5))
    lags = np.arange(-12, 13)
    for sym in syms:
        o = L.load_m5(sym)
        j = np.searchsorted(o["ts"], ts, side="left")
        ok = (j < len(o["ts"])) & (o["ts"][np.minimum(j, len(o["ts"]) - 1)] == ts)
        ro = np.full(len(ts), np.nan); ro[ok] = np.diff(np.log(o["c"]), prepend=np.log(o["c"][0]))[j[ok]]
        cs = []
        for lag in lags:
            if lag >= 0: a = r0[:len(r0) - lag]; b = ro[lag:]
            else: a = r0[-lag:]; b = ro[:len(ro) + lag]
            m = np.isfinite(a) & np.isfinite(b)
            cs.append(pearsonr(a[m], b[m])[0] if m.sum() > 100 else np.nan)
        ax.plot(lags * 5, cs, marker="o", ms=3, label=f"{sym} vs XAU")
    ax.axvline(0, color="k", lw=0.8); ax.set_xlabel("Lag (minutes; positive = other asset leads XAU)"); ax.set_ylabel("Correlation of 5-min returns")
    ax.set_title("Phase 3 cross-asset lead-lag (XAUUSD M5 vs XAG/EUR/JPY/DXY, 2021-2026)"); ax.legend(fontsize=8); ax.grid(alpha=0.3)
    fig.tight_layout(); fig.savefig(os.path.join(CH, "cross_asset_leadlag.png")); plt.close(fig)


def chart_mc(tr, fname):
    ev = h04_fixed_ev()
    R0, R1 = simulate_pair(ev, "XAUUSD", cost=L.COST["XAUUSD"])
    rng = np.random.default_rng(20261228); n = len(R0); obs = float(R0.sum())
    mc = np.array([np.where(rng.random(n) < 0.5, R1, R0).sum() for _ in range(1000)])
    fig, ax = plt.subplots(figsize=(9, 4.5))
    ax.hist(mc, bins=40, color="#94a3b8", alpha=0.8)
    ax.axvline(obs, color="#dc2626", lw=2, label=f"observed {obs:+.1f}R")
    p = (np.sum(mc >= obs) + 1) / 1001.0
    ax.set_title(f"Monte Carlo random-side placebo (n=1000) — p={p:.4f}")
    ax.set_xlabel("Portfolio net R"); ax.legend(); fig.tight_layout(); fig.savefig(os.path.join(CH, fname)); plt.close(fig)


def chart_plateau():
    qs = [0.010, 0.011, 0.012, 0.013, 0.014, 0.015, 0.016]
    ws = [0.02, 0.03, 0.04, 0.05, 0.06]
    G = np.zeros((len(ws), len(qs)))
    for i, w in enumerate(ws):
        for j, q in enumerate(qs):
            tr = sim(h04_fixed_ev(q, w), "XAUUSD")
            G[i, j] = metrics(tr)["net_r"]
    fig, ax = plt.subplots(figsize=(8, 4.5))
    v = np.max(np.abs(G))
    im = ax.imshow(G, cmap="RdYlGn", vmin=-v, vmax=v, aspect="auto")
    ax.set_xticks(range(len(qs))); ax.set_xticklabels([str(q) for q in qs])
    ax.set_yticks(range(len(ws))); ax.set_yticklabels([str(w) for w in ws])
    ax.set_xlabel("quote_n threshold"); ax.set_ylabel("w_imb threshold")
    for i in range(len(ws)):
        for j in range(len(qs)):
            ax.text(j, i, f"{G[i, j]:+.0f}", ha="center", va="center", fontsize=8)
    ax.set_title("XAUUSD H04 flow strategy parameter plateau — net R (SL 1xATR_D1, hold 24h)")
    fig.colorbar(im, ax=ax, label="net R"); fig.tight_layout(); fig.savefig(os.path.join(CH, "plateau_flow.png")); plt.close(fig)


def main():
    ev = h04_fixed_ev(0.013, 0.04, 0.0)
    tr = simulate_events(ev, "XAUUSD", cost=L.COST["XAUUSD"])
    chart_stitched(tr, "stitched_equity_flow.png", "XAUUSD Order-Flow Daily (04:05 UTC) — stitched WFO OOS 2023-2026 (fixed thresholds)")
    chart_monthly(tr, "monthly_heatmap_flow.png", "XAUUSD Order-Flow Daily — monthly net R 2021-2026")
    chart_ic_stability()
    chart_leadlag()
    chart_mc(tr, "mc_hist_flow.png")
    chart_plateau()
    print("charts done", len(tr))


if __name__ == "__main__":
    main()
