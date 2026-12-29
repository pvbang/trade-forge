"""Phase 5 shared tools: robust outlier tests (capped vs open-tail) and synchronous
path-dependent portfolio simulator with causal risk budgeting + concurrent risk cap."""
import os, sys, datetime as dt, heapq
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
_P4 = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "phase4", "scripts")
sys.path.insert(0, _P4)
from p4lib import DAY, HOUR, M5, COST, metrics_p4, drop_top5

YEARS = tuple(range(2021, 2027))
FULL_DAYS = 6 * 365.25
SPLIT_MS = {
    "IS": (int(dt.datetime(2021, 1, 1, tzinfo=dt.timezone.utc).timestamp() * 1000),
           int(dt.datetime(2024, 7, 31, 23, 59, 59, tzinfo=dt.timezone.utc).timestamp() * 1000)),
    "VAL": (int(dt.datetime(2024, 8, 1, tzinfo=dt.timezone.utc).timestamp() * 1000),
            int(dt.datetime(2025, 10, 7, 23, 59, 59, tzinfo=dt.timezone.utc).timestamp() * 1000)),
    "OOS": (int(dt.datetime(2025, 10, 8, tzinfo=dt.timezone.utc).timestamp() * 1000),
            int(dt.datetime(2026, 12, 27, 23, 59, 59, tzinfo=dt.timezone.utc).timestamp() * 1000)),
}


def _date_key(ts):
    return dt.datetime.fromtimestamp(ts / 1000, dt.timezone.utc).strftime("%Y-%m-%d")


def _quarter_key(ts):
    d = dt.datetime.fromtimestamp(ts / 1000, dt.timezone.utc)
    return f"{d.year}Q{(d.month - 1)//3 + 1}"


def fixed_metrics(trades, span_days=FULL_DAYS):
    """Phase 5 mandatory table: fixed 6y Annual NetR, MaxDD_R, Calmar, tpd, PosM, WorstM, CL, yearly."""
    if not trades:
        return dict(n=0, net=0.0, ann=0.0, dd=0.0, cal=0.0, tpd=0.0, posm=0.0, worstm=0.0,
                    cl=0, years={}, quarters_pos=0, quarters_n=0, halves_pos=0, halves_n=0)
    m = metrics_p4(trades)
    net = sum(t["R"] for t in trades)
    ann = net / (span_days / 365.25)
    dd = m["maxdd_r"]
    cal = ann / dd if dd > 0 else 0.0
    yrs = {}
    for y in YEARS:
        rr = np.array([t["R"] for t in trades if _date_key(t["exit_ts"]).startswith(str(y))], dtype=float)
        if len(rr):
            yrs[y] = dict(n=len(rr), net=float(rr.sum()), pf=float(rr[rr > 0].sum() / max(-rr[rr <= 0].sum(), 1e-9)))
    q = {}
    for t in trades:
        k = _quarter_key(t["exit_ts"]); q[k] = q.get(k, 0.0) + t["R"]
    qn = len(q); qp = sum(1 for v in q.values() if v > 0)
    h = {}
    for t in trades:
        d = dt.datetime.fromtimestamp(t["exit_ts"] / 1000, dt.timezone.utc)
        k = f"{d.year}H{1 if d.month <= 6 else 2}"; h[k] = h.get(k, 0.0) + t["R"]
    return dict(n=len(trades), net=float(net), ann=float(ann), dd=float(dd), cal=float(cal),
                tpd=len(trades) / span_days, posm=m["pos_months_pct"], worstm=m["worst_month_r"],
                cl=m["max_cl"], years=yrs, quarters_pos=qp, quarters_n=qn,
                halves_pos=sum(1 for v in h.values() if v > 0), halves_n=len(h))


def bootstrap_ci(R, n_boot=2000, seed=12345):
    R = np.asarray(R, dtype=float)
    if len(R) == 0:
        return 0.0, 0.0, 0.0
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, len(R), size=(n_boot, len(R)))
    means = R[idx].mean(axis=1)
    return float(np.percentile(means, 2.5)), float(np.percentile(means, 97.5)), float((means <= 0).mean())


def _pf(R):
    R = np.asarray(R, dtype=float)
    return float(R[R > 0].sum() / max(-R[R <= 0].sum(), 1e-9)) if len(R) else 0.0


def robust_stats(trades, capped=False):
    """Capped strategies: max-share, winsor 99%, drop top 1%, drop top 5 trades, subperiod, bootstrap.
    Also always reports drop top 5% largest for open-tail comparison."""
    R = np.array([t["R"] for t in trades], dtype=float)
    if len(R) == 0:
        return dict(n=0)
    net = float(R.sum())
    s = sorted(R, reverse=True)
    n = len(R)
    n1 = max(int(np.ceil(0.01 * n)), 1)
    # drop top 1% by rank
    order = np.argsort(-R)
    keep_mask = np.ones(n, dtype=bool); keep_mask[order[:n1]] = False
    R_t1 = R[keep_mask]
    keep5 = np.ones(n, dtype=bool); keep5[order[:min(5, n)]] = False
    R_t5 = R[keep5]
    q99 = float(np.percentile(R, 99))
    R_w = np.minimum(R, q99)
    k5, net5, pf5 = drop_top5(trades)
    ci_lo, ci_hi, p_le0 = bootstrap_ci(R)
    fm = fixed_metrics(trades)
    return dict(n=n, net=net, pf=_pf(R), max_trade=float(s[0]),
                max_single_share=float(s[0] / net) if net > 0 else float("inf"),
                winsor99_net=float(R_w.sum()), winsor99_pf=_pf(R_w),
                drop_top1pct_net=float(R_t1.sum()), drop_top1pct_pf=_pf(R_t1),
                drop_top5trades_net=float(R_t5.sum()), drop_top5trades_pf=_pf(R_t5),
                drop_top5pct_net=float(net5), drop_top5pct_pf=float(pf5),
                ci_lo=ci_lo, ci_hi=ci_hi, p_le0=p_le0,
                pos_years=sum(1 for v in fm["years"].values() if v["net"] > 0), n_years=len(fm["years"]),
                pos_quarters=fm["quarters_pos"], n_quarters=fm["quarters_n"],
                pos_halves=fm["halves_pos"], n_halves=fm["halves_n"], fm=fm)


def fmt_robust(name, trades, capped=False):
    s = robust_stats(trades, capped)
    if s["n"] == 0:
        return f"{name:26s} n=0"
    fm = s["fm"]
    yrs = " ".join(f"{y}:{fm['years'].get(y,{}).get('net',0.0):+.0f}" for y in YEARS)
    kind = "CAP" if capped else "OPEN"
    return (f"{name:26s}[{kind}] n={s['n']:4d} Net={s['net']:+7.1f} Ann6={fm['ann']:+6.1f} DD={fm['dd']:5.1f} Cal={fm['cal']:4.2f} "
            f"PF={s['pf']:.2f} tpd={fm['tpd']:.2f} PosM={fm['posm']:.0f}% WstM={fm['worstm']:+.1f} CL={fm['cl']:2d} "
            f"MaxShare={100*s['max_single_share']:5.1f}% W99={s['winsor99_net']:+.0f}/{s['winsor99_pf']:.2f} "
            f"drop1%={s['drop_top1pct_net']:+.0f}/{s['drop_top1pct_pf']:.2f} drop5t={s['drop_top5trades_net']:+.0f} "
            f"drop5%={s['drop_top5pct_net']:+.0f}/{s['drop_top5pct_pf']:.2f} CI[{s['ci_lo']:+.3f},{s['ci_hi']:+.3f}] "
            f"PosY={s['pos_years']}/{s['n_years']} PosQ={s['pos_quarters']}/{s['n_quarters']} | {yrs}")


def segment_stats(trades):
    out = {}
    for k, (lo, hi) in SPLIT_MS.items():
        sub = [t for t in trades if lo <= t["entry_ts"] <= hi]
        R = np.array([t["R"] for t in sub]) if sub else np.zeros(0)
        out[k] = dict(n=len(sub), net=float(R.sum()), pf=_pf(R))
    return out


def stress_trades_scale(trades, symbol, mult):
    """Fast approximate portfolio stress when full re-simulation isn't available: no; we use real reruns."""
    raise NotImplementedError


# ---------------------------------------------------------------- synchronous portfolio
def _to_day_idx(ts, lo):
    return int((ts - lo) // DAY)


def _daily_series(trades, lo, hi):
    nd = int((hi - lo) // DAY) + 1
    s = np.zeros(nd)
    for t in trades:
        d = (t["exit_ts"] - lo) // DAY
        if 0 <= d < nd:
            s[d] += t["R"]
    return s


def causal_weight_table(strats, lo, hi, method="equal", look=180, clip=(0.25, 1.5), min_trades=5):
    """Monthly causal weights per strategy. strats: name -> list trades. Returns dict[(name, ym)] = weight."""
    nd = int((hi - lo) // DAY) + 1
    daily = {n: _daily_series(tr, lo, hi) for n, tr in strats.items()}
    # month starts
    months = []
    d = dt.datetime(2021, 1, 1, tzinfo=dt.timezone.utc)
    while d.timestamp() * 1000 <= hi:
        months.append(int(d.timestamp() * 1000))
        d = dt.datetime(d.year + (d.month // 12), (d.month % 12) + 1, 1, tzinfo=dt.timezone.utc)
    weights = {}
    for ms in months:
        di = max(0, min(nd - 1, int((ms - lo) // DAY)))
        i0 = max(0, di - look)
        # known closed trades: those exiting before ms
        stats = {}
        for n, tr in strats.items():
            closed = [t for t in tr if t["exit_ts"] < ms]
            if len(closed) < min_trades:
                stats[n] = None; continue
            if method == "vol":
                sl = daily[n][i0:di]
                sd = float(np.std(sl)) if len(sl) > 5 else 0.0
                stats[n] = sd if sd > 0 else None
            elif method == "dd":
                sl = daily[n][i0:di]
                cum = np.cumsum(sl)
                peak = np.maximum.accumulate(np.concatenate(([0.0], cum)))[1:]
                dd = float(np.max(peak - cum)) if len(cum) else 0.0
                stats[n] = dd if dd > 0 else None
            elif method == "perf":
                sl = daily[n][i0:di]
                stats[n] = float(sl.sum())  # trailing net R
            else:
                stats[n] = 1.0
        if method == "equal":
            for n in strats: weights[(n, ms)] = 1.0
            continue
        valid = [v for v in stats.values() if v is not None and (v > 0 or method == "perf")]
        if not valid:
            for n in strats: weights[(n, ms)] = 1.0
            continue
        ref = float(np.median(valid))
        for n in strats:
            v = stats[n]
            if v is None:
                w = 1.0
            elif method == "perf":
                w = 1.0 + 0.35 * np.tanh(v / 4.0)
            else:
                if abs(v) < 1e-12: w = clip[1]
                else: w = ref / v
            w = float(np.clip(w, clip[0], clip[1]))
            weights[(n, ms)] = w
    return weights, months


def _month_start(ts):
    d = dt.datetime.fromtimestamp(ts / 1000, dt.timezone.utc)
    return int(dt.datetime(d.year, d.month, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)


def simulate_portfolio(strats, lo, hi, cap=3.0, method="equal", look=180, clip=(0.25, 1.5),
                       cap_mode="skip", min_ticket=0.25, overrides=None, weights_table=None):
    """Synchronous path-dependent portfolio: entry/exit overlap, concurrent open-risk cap,
    causal monthly risk weights. Returns dict with weighted trades, equity stats, concurrency."""
    if weights_table is None:
        weights_table, months = causal_weight_table(strats, lo, hi, method, look, clip)
    else:
        months = None
    overrides = overrides or {}
    # prepare trades with deterministic ordering
    items = []
    order_idx = {n: i for i, n in enumerate(strats)}
    for n, tr in strats.items():
        for k, t in enumerate(tr):
            items.append((t["entry_ts"], order_idx[n], k, n, t))
    items.sort(key=lambda x: (x[0], x[1], x[2]))
    open_heap = []  # (exit_ts, size, uid)
    active_risk = 0.0
    executed = []
    skipped_cap = 0; scaled = 0; skipped_other = 0
    max_open = 0; max_risk = 0.0
    uid = 0
    for (ets, oi, k, n, t) in items:
        if ets < lo or ets > hi: continue
        # close positions with exit_ts <= entry_ts
        while open_heap and open_heap[0][0] <= ets:
            ex, sz, _ = heapq.heappop(open_heap)
            active_risk -= sz
        if active_risk < 0 and active_risk > -1e-9: active_risk = 0.0
        ms = _month_start(ets)
        # find nearest month key <= ms (months are month starts; exact)
        w = weights_table.get((n, ms), 1.0)
        w *= overrides.get(n, 1.0)
        target = w
        take = target
        rem = cap - active_risk
        if target > rem + 1e-9:
            if cap_mode == "skip":
                skipped_cap += 1; continue
            else:  # scale down
                if rem + 1e-9 < min_ticket:
                    skipped_cap += 1; continue
                take = rem; scaled += 1
        if take <= 0:
            skipped_other += 1; continue
        executed.append(dict(entry_ts=t["entry_ts"], exit_ts=t["exit_ts"], R=t["R"] * take,
                             raw_R=t["R"], size=take, strategy=n, side=t.get("side", 0),
                             symbol=t.get("symbol", ""), component=t.get("component", n)))
        active_risk += take
        uid += 1
        heapq.heappush(open_heap, (t["exit_ts"], take, uid))
        if len(open_heap) > max_open: max_open = len(open_heap)
        if active_risk > max_risk: max_risk = active_risk
    fm = fixed_metrics(executed)
    rs = robust_stats(executed, capped=True)  # portfolio treated as diversified/capped check
    # daily & monthly for charts
    nd = int((hi - lo) // DAY) + 1
    daily = np.zeros(nd)
    for t in executed:
        d = (t["exit_ts"] - lo) // DAY
        if 0 <= d < nd: daily[d] += t["R"]
    return dict(executed=executed, fm=fm, rob=rs, daily=daily, lo=lo, hi=hi,
                max_open=max_open, max_risk=max_risk, n_items=len(items), skipped_cap=skipped_cap,
                scaled=scaled, skipped_other=skipped_other, weights_table=weights_table)


def fmt_portfolio(name, pf):
    fm = pf["fm"]
    if fm["n"] == 0:
        return f"{name:34s} n=0"
    yrs = " ".join(f"{y}:{fm['years'].get(y,{}).get('net',0.0):+.0f}" for y in YEARS)
    return (f"{name:34s} n={fm['n']:4d} Net={fm['net']:+7.1f} Ann6={fm['ann']:+6.1f} DD={fm['dd']:5.1f} Cal={fm['cal']:4.2f} "
            f"tpd={fm['tpd']:.2f} PosM={fm['posm']:.0f}% WstM={fm['worstm']:+.1f} CL={fm['cl']:2d} "
            f"maxOpen={pf['max_open']}/{pf['max_risk']:.1f}R skipCap={pf['skipped_cap']} scale={pf['scaled']} | {yrs}")
