#!/usr/bin/env python3
"""Analyze MT5 Strategy Tester report (+ optional EA telemetry CSV) with stdlib only.

Usage:
  python tools/analyze_report.py --report report.htm [--telemetry daily.csv] [--trades trades.csv] [--out metrics.json]
"""
import argparse, json, math, os, random, re, statistics, sys
from datetime import datetime, timedelta
from html.parser import HTMLParser


# ----------------------------------------------------------------------------- parsing
class _TableParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.rows = []          # list of list of (text, is_header)
        self._row = None
        self._cell = None
        self._in_header = False

    def handle_starttag(self, tag, attrs):
        if tag == "tr":
            self._row = []
        elif tag in ("td", "th") and self._row is not None:
            self._cell = []
        elif tag == "b":
            self._in_header = True

    def handle_endtag(self, tag):
        if tag in ("td", "th") and self._cell is not None:
            self._row.append("".join(self._cell).strip())
            self._cell = None
        elif tag == "tr" and self._row is not None:
            if any(c.strip() for c in self._row):
                self.rows.append(self._row)
            self._row = None
        elif tag == "b":
            self._in_header = False

    def handle_data(self, data):
        if self._cell is not None:
            self._cell.append(data)


def _decode(path):
    raw = open(path, "rb").read()
    if raw[:2] in (b"\xff\xfe", b"\xfe\xff"):
        return raw.decode("utf-16", errors="replace")
    try:
        return raw.decode("utf-8")
    except UnicodeDecodeError:
        return raw.decode("cp1252", errors="replace")


def _num(s):
    if s is None:
        return None
    s = s.replace("\u00a0", " ").replace(" ", "").replace(",", "")
    m = re.search(r"-?\d+(?:\.\d+)?", s)
    return float(m.group(0)) if m else None


def _pct(s):
    m = re.search(r"(-?\d+(?:\.\d+)?)\s*%", s or "")
    return float(m.group(1)) if m else None


def parse_htm(path):
    html = _decode(path)
    rows = []
    j = html.find(">Deals<")
    if j < 0:
        j = html.find("Deals")
    # split into pre-deals (summary) and deals table using raw regex for deal rows
    deals = []
    head_html = html
    dpos = html.find("<b>Deals</b>")
    if dpos > 0:
        head_html = html[:dpos]
        tail = html[dpos:]
        for m in re.finditer(r"<tr[^>]*>(.*?)</tr>", tail, re.S | re.I):
            cells = [re.sub(r"\s+", " ", re.sub(r"<[^>]+>", "", c)).strip()
                     for c in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", m.group(1), re.S | re.I)]
            if len(cells) >= 12 and re.match(r"^\d{4}\.\d{2}\.\d{2} \d{2}:\d{2}:\d{2}$", cells[0]):
                deals.append({
                    "time": cells[0], "deal": int(_num(cells[1]) or 0),
                    "symbol": cells[2], "type": cells[3], "direction": cells[4],
                    "volume": _num(cells[5]), "price": _num(cells[6]),
                    "order": int(_num(cells[7]) or 0), "commission": _num(cells[8]) or 0.0,
                    "swap": _num(cells[9]) or 0.0, "profit": _num(cells[10]) or 0.0,
                    "balance": _num(cells[11]), "comment": cells[12] if len(cells) > 12 else "",
                })
    p = _TableParser()
    p.feed(head_html)
    kv = {}
    for r in p.rows:
        for i, c in enumerate(r):
            if c.endswith(":") and i + 1 < len(r) and not r[i + 1].endswith(":"):
                kv[c[:-1].strip()] = r[i + 1]
    res = {}
    def g(name):
        return _num(kv.get(name))
    res["net_profit"] = g("Total Net Profit")
    res["gross_profit"] = g("Gross Profit")
    res["gross_loss"] = g("Gross Loss")
    res["profit_factor"] = g("Profit Factor")
    res["expected_payoff"] = g("Expected Payoff")
    res["recovery_factor"] = g("Recovery Factor")
    res["sharpe_ratio"] = g("Sharpe Ratio")
    res["balance_dd_abs"] = g("Balance Drawdown Absolute")
    res["balance_dd_max"] = g("Balance Drawdown Maximal")
    res["balance_dd_rel"] = _pct(kv.get("Balance Drawdown Relative"))
    res["equity_dd_abs"] = g("Equity Drawdown Absolute")
    res["equity_dd_max"] = g("Equity Drawdown Maximal")
    res["equity_dd_rel"] = _pct(kv.get("Equity Drawdown Relative"))
    res["total_trades"] = int(g("Total Trades") or 0)
    res["total_deals"] = int(g("Total Deals") or 0)
    res["profit_trades_pct"] = _pct(kv.get("Profit Trades (% of total)"))
    res["profit_trades"] = int(_num(kv.get("Profit Trades (% of total)")) or 0)
    res["loss_trades"] = int(_num(kv.get("Loss Trades (% of total)")) or 0)
    res["long_trades_pct"] = _pct(kv.get("Long Trades (won %)"))
    res["short_trades_pct"] = _pct(kv.get("Short Trades (won %)"))
    res["largest_profit"] = g("Largest profit trade")
    res["largest_loss"] = g("Largest loss trade")
    res["avg_profit"] = g("Average profit trade")
    res["avg_loss"] = g("Average loss trade")
    res["max_consec_losses"] = int(_num(kv.get("Maximum consecutive losses ($)")) or 0)
    res["max_consec_wins"] = int(_num(kv.get("Maximum consecutive wins ($)")) or 0)
    res["on_tester"] = g("OnTester result")
    res["bars"] = int(g("Bars") or 0)
    res["ticks"] = int(g("Ticks") or 0)
    res["history_quality"] = kv.get("History Quality", "")
    res["initial_deposit"] = g("Initial Deposit")
    res["leverage"] = kv.get("Leverage", "")
    res["period"] = kv.get("Period", "")
    res["symbol"] = kv.get("Symbol", "")
    res["expert"] = kv.get("Expert", "")
    res["currency"] = kv.get("Currency", "")
    res["inputs"] = kv.get("Inputs", "")
    res["min_holding"] = kv.get("Minimal position holding time", "")
    res["avg_holding"] = kv.get("Average position holding time", "")
    return {"results": res, "deals": deals}


# ----------------------------------------------------------------------------- derived stats
def _dt(s):
    return datetime.strptime(s, "%Y.%m.%d %H:%M:%S")


def reconstruct_trades(deals):
    """FIFO round-trip reconstruction per symbol from in/out deals (single symbol expected)."""
    open_lots = []  # list of dict
    trades = []
    for d in deals:
        if d["type"] == "balance":
            continue
        vol = d["volume"] or 0.0
        if d["direction"] == "in":
            open_lots.append(dict(time=d["time"], price=d["price"], vol=vol, side=d["type"],
                                  commission=d["commission"], swap=d["swap"], comment=d["comment"]))
        elif d["direction"] == "out":
            remaining = vol
            while remaining > 1e-9 and open_lots:
                o = open_lots[0]
                take = min(o["vol"], remaining)
                frac = take / o["vol"] if o["vol"] else 0
                pnl = (d["price"] - o["price"]) * take * 100.0 if o["side"] == "buy" else (o["price"] - d["price"]) * take * 100.0
                pnl = pnl if abs(pnl) > 0 else d["profit"]
                # For non-gold symbols fallback: use report deal profit prorated
                trades.append(dict(open_time=o["time"], close_time=d["time"], side=o["side"], vol=take,
                                   open_price=o["price"], close_price=d["price"],
                                   profit=d["profit"] * (take / vol if vol else 1.0),
                                   commission=o["commission"] * frac + d["commission"] * (take / vol if vol else 1.0),
                                   swap=o["swap"] * frac + d["swap"] * (take / vol if vol else 1.0),
                                   comment=d["comment"]))
                o["vol"] -= take
                remaining -= take
                o["commission"] -= o["commission"] * frac
                if o["vol"] <= 1e-9:
                    open_lots.pop(0)
                else:
                    o["commission"] *= 0  # already accounted
    for t in trades:
        t["net"] = round(t["profit"] + t["commission"] + t["swap"], 2)
        t["duration_min"] = (_dt(t["close_time"]) - _dt(t["open_time"])).total_seconds() / 60.0
    return trades


def bucket_stats(trades, key_fn, label):
    out = {}
    for t in trades:
        k = key_fn(t)
        b = out.setdefault(k, {"n": 0, "net": 0.0, "wins": 0})
        b["n"] += 1
        b["net"] += t["net"]
        if t["net"] > 0:
            b["wins"] += 1
    for k, b in out.items():
        b["net"] = round(b["net"], 2)
        b["wr"] = round(100.0 * b["wins"] / b["n"], 1) if b["n"] else 0
    return out


def derived_stats(trades):
    if not trades:
        return {}
    monthly = bucket_stats(trades, lambda t: t["close_time"][:7], "month")
    dow = bucket_stats(trades, lambda t: _dt(t["close_time"]).strftime("%a"), "dow")
    hour = bucket_stats(trades, lambda t: "%02d" % _server_to_utc(_dt(t["close_time"])).hour, "hour")
    sessions = bucket_stats(trades, lambda t: _session(_server_to_utc(_dt(t["close_time"])).hour), "session")
    # monthly positive ratio
    pos_months = sum(1 for v in monthly.values() if v["net"] > 0)
    total_net = sum(t["net"] for t in trades)
    top_month_share = max((v["net"] for v in monthly.values()), default=0) / total_net if total_net > 0 else None
    wins = [t["net"] for t in trades if t["net"] > 0]
    losses = [t["net"] for t in trades if t["net"] <= 0]
    return {
        "n_trades": len(trades),
        "net_from_deals": round(total_net, 2),
        "win_rate_pct": round(100.0 * len(wins) / len(trades), 2),
        "avg_win": round(sum(wins) / len(wins), 2) if wins else 0,
        "avg_loss": round(sum(losses) / len(losses), 2) if losses else 0,
        "expectancy": round(total_net / len(trades), 2),
        "months": len(monthly),
        "positive_months": pos_months,
        "positive_month_ratio_pct": round(100.0 * pos_months / len(monthly), 1) if monthly else 0,
        "top_month_profit_share": round(top_month_share, 3) if top_month_share is not None else None,
        "monthly": dict(sorted(monthly.items())),
        "dow": dow,
        "hour": hour,
        "sessions": sessions,
    }


def _server_to_utc(dt):
    # Vantage-style server: UTC+2 winter, UTC+3 EU DST (last Sunday Mar 01:00 UTC -> last Sunday Oct 01:00 UTC)
    def last_sun(y, m):
        import calendar
        d = datetime(y, m, 31)
        while d.weekday() != 6:
            d -= timedelta(days=1)
        return d.replace(hour=1)
    approx = dt - timedelta(hours=2)
    y = approx.year
    if datetime(y, 3, 1) <= approx < datetime(y, 10, 31):
        dst = last_sun(y, 3) <= approx < last_sun(y, 10)
    else:
        dst = False
    return dt - timedelta(hours=3 if dst else 2)


def _session(h):
    # UTC buckets
    if h < 7: return "Asian/rollover(00-07)"
    if h < 12: return "London(07-12)"
    if h < 16: return "Overlap(12-16)"
    if h < 21: return "NY(16-21)"
    return "Rollover(21-24)"


# ----------------------------------------------------------------------------- telemetry
def parse_telemetry(path):
    """EA daily telemetry CSV: date,start_equity,end_equity,min_equity,daily_dd_pct,trades (header optional)."""
    rows = []
    if not path or not os.path.exists(path):
        return rows
    for line in open(path, encoding="utf-8-sig", errors="replace"):
        line = line.strip()
        if not line or line.lower().startswith("date") or line.startswith("#"):
            continue
        p = line.split(",")
        if len(p) < 6:
            continue
        try:
            rows.append({
                "date": p[0], "start": float(p[1]), "end": float(p[2]), "min": float(p[3]),
                "dd_pct": float(p[4]), "trades": int(float(p[5])),
            })
        except ValueError:
            continue
    return rows


def telemetry_stats(rows):
    if not rows:
        return {}
    worst_dd = max(r["dd_pct"] for r in rows)
    # max equity DD across days: peak-to-trough of daily end equity
    peak = 0.0; max_dd = 0.0; max_dd_pct = 0.0
    for r in rows:
        peak = max(peak, r["end"])
        dd = peak - r["end"]
        if dd > max_dd:
            max_dd, max_dd_pct = dd, 100.0 * dd / peak if peak else 0
    peak2 = 0.0; max_dd_intra = 0.0; max_dd_intra_pct = 0.0
    for r in rows:
        peak2 = max(peak2, r["start"], r["end"])
        dd = peak2 - r["min"]
        if dd > max_dd_intra:
            max_dd_intra = dd
        if peak2 > 0:
            ddp = 100.0 * dd / peak2
            if ddp > max_dd_intra_pct:
                max_dd_intra_pct = ddp
    return {
        "days": len(rows), "date_from": rows[0]["date"], "date_to": rows[-1]["date"],
        "worst_daily_dd_pct": round(worst_dd, 3),
        "max_closed_equity_dd_pct": round(max_dd_pct, 3),
        "max_equity_dd_pct": round(max_dd_intra_pct, 3),
        "total_trades": sum(r["trades"] for r in rows),
    }


# ----------------------------------------------------------------------------- Monte Carlo
def monte_carlo(trades, n_sims=1000, deposit=10000.0, seed=42, horizon=None):
    if not trades:
        return {}
    rng = random.Random(seed)
    pnls = [t["net"] for t in trades]
    horizon = horizon or len(pnls)
    max_dds = []; streaks = []; finals = []; ruin = 0
    for _ in range(n_sims):
        eq = deposit; peak = deposit; mdd = 0.0; cur_loss = 0; max_loss = 0
        for _i in range(horizon):
            eq += rng.choice(pnls)
            peak = max(peak, eq)
            dd = peak - eq
            if dd > mdd: mdd = dd
            if eq <= 0:
                ruin += 1
                break
            if rng.random() < 0:  # placeholder no-op
                pass
        max_dds.append(100.0 * mdd / deposit)
        finals.append(eq - deposit)
    # longest losing streak empirical resample separately
    for _ in range(n_sims):
        cur = 0; best = 0
        for _i in range(horizon):
            if rng.choice(pnls) <= 0:
                cur += 1; best = max(best, cur)
            else:
                cur = 0
        streaks.append(best)
    max_dds.sort(); streaks.sort(); finals.sort()
    def pct(a, p): return a[min(len(a) - 1, int(p * len(a)))]
    return {
        "n_sims": n_sims, "horizon": horizon,
        "dd_pct_p50": round(pct(max_dds, .5), 2), "dd_pct_p95": round(pct(max_dds, .95), 2),
        "dd_pct_p99": round(pct(max_dds, .99), 2),
        "prob_dd_gt_10pct": round(sum(1 for x in max_dds if x > 10.0) / n_sims, 4),
        "longest_loss_streak_p95": streaks[int(.95 * n_sims)],
        "final_pnl_p05": round(finals[int(.05 * n_sims)], 1),
        "final_pnl_p50": round(finals[int(.5 * n_sims)], 1),
        "final_pnl_p95": round(finals[int(.95 * n_sims)], 1),
        "prob_negative": round(sum(1 for x in finals if x < 0) / n_sims, 4),
    }


# ----------------------------------------------------------------------------- FTMO simulator
def ftmo_sim(daily_rows=None, trades=None, deposit=10000.0, target_pct=10.0, daily_limit=5.0,
             overall_limit=10.0, n_sims=1000, seed=7, max_days=180):
    """Simulate FTMO Challenge/Verification.
    Uses daily telemetry floating equity if available, else daily PnL from trades.
    Rolling start windows over historical days + Monte Carlo bootstrap of daily % returns.
    Rules: pass when equity returns >= target_pct (closed or floating end-of-day), fail when
    daily floating DD >= daily_limit OR overall floating DD >= overall_limit.
    """
    days = []
    if daily_rows:
        for r in daily_rows:
            if r["start"] <= 0:
                continue
            days.append({"ret": r["end"] / r["start"] - 1.0, "dd": r["dd_pct"] / 100.0})
    elif trades:
        by_day = {}
        for t in trades:
            d = t["close_time"][:10]
            by_day[d] = by_day.get(d, 0.0) + t["net"]
        eq = deposit
        for d in sorted(by_day):
            pnl = by_day[d]
            days.append({"ret": pnl / eq, "dd": max(0.0, -pnl / eq)})
            eq += pnl
    if len(days) < 10:
        return {"error": "insufficient days", "days": len(days)}

    def run(seq):
        eq = 1.0; peak = 1.0; day = 0
        for d in seq:
            day += 1
            if d["dd"] >= daily_limit / 100.0:
                return False, day, "daily_dd"
            eq *= (1.0 + d["ret"])
            peak = max(peak, eq)
            if (eq - 1.0) * 100.0 >= target_pct:
                return True, day, "target"
            if (peak - eq) / peak * 100.0 >= overall_limit:
                return False, day, "overall_dd"
            if (eq - 1.0) * 100.0 <= -overall_limit:
                return False, day, "overall_dd"
            if day >= max_days:
                break
        return (eq - 1.0) * 100.0 >= target_pct, day, "timeout"

    # rolling windows starting at each day
    wins = 0; total = 0; pass_days = []; fail_reasons = {}
    for s in range(len(days)):
        ok, d, why = run(days[s:])
        total += 1
        if ok:
            wins += 1; pass_days.append(d)
        else:
            fail_reasons[why] = fail_reasons.get(why, 0) + 1
    rolling = {"pass_rate": round(wins / total, 4), "windows": total,
               "median_days": statistics.median(pass_days) if pass_days else None,
               "fail_reasons": fail_reasons}
    # Monte Carlo bootstrap
    rng = random.Random(seed)
    mc_wins = 0; mc_days = []; mc_fail = {}
    for _ in range(n_sims):
        seq = [rng.choice(days) for _ in range(min(max_days, max(len(days), 60)))]
        ok, d, why = run(seq)
        if ok:
            mc_wins += 1; mc_days.append(d)
        else:
            mc_fail[why] = mc_fail.get(why, 0) + 1
    mc = {"pass_rate": round(mc_wins / n_sims, 4), "n_sims": n_sims,
          "median_days": statistics.median(mc_days) if mc_days else None,
          "fail_reasons": mc_fail}
    return {"rolling": rolling, "monte_carlo": mc, "hist_days": len(days)}


def correlation_engine_trades(paths):
    """Each path: CSV with close_time,net (optionally engine). Returns per-day PnL correlation matrix."""
    series = {}
    for name, path in paths.items():
        d = {}
        if not os.path.exists(path):
            continue
        for line in open(path, encoding="utf-8-sig", errors="replace"):
            p = line.strip().split(",")
            if len(p) >= 2 and re.match(r"^\d{4}\.\d{2}\.\d{2}", p[0]):
                try:
                    d[p[0][:10]] = d.get(p[0][:10], 0.0) + float(p[1])
                except ValueError:
                    pass
        series[name] = d
    names = list(series)
    all_days = sorted(set().union(*[set(v) for v in series.values()])) if series else []
    out = {}
    def corr(a, b):
        n = len(a)
        if n < 3: return None
        ma = sum(a) / n; mb = sum(b) / n
        cov = sum((x - ma) * (y - mb) for x, y in zip(a, b))
        va = sum((x - ma) ** 2 for x in a) ** .5; vb = sum((y - mb) ** 2 for y in b) ** .5
        return round(cov / (va * vb), 3) if va and vb else None
    for i, a in enumerate(names):
        for b in names[i + 1:]:
            xs = [series[a].get(d, 0.0) for d in all_days]
            ys = [series[b].get(d, 0.0) for d in all_days]
            out[f"{a}__{b}"] = corr(xs, ys)
    return out


# ----------------------------------------------------------------------------- CLI
def analyze(report_path, telemetry_path=None, trades_csv=None, mc_sims=1000, deposit=None):
    parsed = parse_htm(report_path)
    res = parsed["results"]
    dep = deposit or res.get("initial_deposit") or 10000.0
    trades = reconstruct_trades(parsed["deals"])
    out = {"results": res, "derived": derived_stats(trades),
           "mc": monte_carlo(trades, mc_sims, dep), "deals": len(parsed["deals"])}
    tel = parse_telemetry(telemetry_path) if telemetry_path else []
    if tel:
        out["telemetry"] = telemetry_stats(tel)
        out["ftmo"] = ftmo_sim(daily_rows=tel, deposit=dep)
    else:
        out["ftmo"] = ftmo_sim(trades=trades, deposit=dep)
    out["trades"] = trades
    # risk multiples if trades CSV from EA has R
    if trades_csv and os.path.exists(trades_csv):
        rvals = []
        for line in open(trades_csv, encoding="utf-8-sig", errors="replace"):
            p = line.strip().split(",")
            try:
                rvals.append(float(p[-1]))
            except (ValueError, IndexError):
                pass
        if rvals:
            out["r_multiples"] = {"n": len(rvals), "mean_R": round(sum(rvals) / len(rvals), 3),
                                  "median_R": round(statistics.median(rvals), 3),
                                  "win_rate_pct": round(100.0 * sum(1 for r in rvals if r > 0) / len(rvals), 1)}
    return out


def summary_lines(m):
    r = m["results"]; d = m.get("derived", {})
    net = r.get("net_profit") or 0; dep = r.get("initial_deposit") or 10000.0
    lines = [
        f"trades={r.get('total_trades')} net={net:.2f} ({100*net/dep:+.2f}%) PF={r.get('profit_factor')} "
        f"WR={d.get('win_rate_pct')}% exp={d.get('expectancy')}",
        f"eqDD={r.get('equity_dd_rel')}% maxDD$={r.get('equity_dd_max')} RF={r.get('recovery_factor')} "
        f"sharpe={r.get('sharpe_ratio')} posMonths={d.get('positive_months')}/{d.get('months')} "
        f"topMonthShare={d.get('top_month_profit_share')}",
    ]
    if "telemetry" in m:
        t = m["telemetry"]
        lines.append(f"telemetry: days={t['days']} worstDailyDD={t['worst_daily_dd_pct']}% "
                     f"maxEqDD={t['max_equity_dd_pct']}% trades={t['total_trades']}")
    if "ftmo" in m and "error" not in m["ftmo"]:
        fr = m["ftmo"]["rolling"]; fm = m["ftmo"]["monte_carlo"]
        lines.append(f"FTMO: rolling pass={fr['pass_rate']} (n={fr['windows']}, medDays={fr['median_days']}) "
                     f"MC pass={fm['pass_rate']} medDays={fm['median_days']}")
    if "mc" in m and m["mc"]:
        mc = m["mc"]
        lines.append(f"MC: DD p95={mc['dd_pct_p95']}% p99={mc['dd_pct_p99']}% P(DD>10%)={mc['prob_dd_gt_10pct']} "
                     f"streak95={mc['longest_loss_streak_p95']} P(loss)={mc['prob_negative']}")
    if d.get("sessions"):
        lines.append("sessions: " + " ".join(f"{k}:{v['net']:.0f}({v['n']})" for k, v in d["sessions"].items()))
    return lines


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--report", required=True)
    ap.add_argument("--telemetry")
    ap.add_argument("--trades-csv")
    ap.add_argument("--out")
    ap.add_argument("--mc-sims", type=int, default=1000)
    ap.add_argument("--quiet", action="store_true")
    a = ap.parse_args()
    m = analyze(a.report, a.telemetry, a.trades_csv, a.mc_sims)
    if a.out:
        slim = dict(m)
        slim.pop("trades", None)
        with open(a.out, "w", encoding="utf-8") as f:
            json.dump(slim, f, indent=1, ensure_ascii=False)
    if not a.quiet:
        for l in summary_lines(m):
            print(l)


if __name__ == "__main__":
    main()
