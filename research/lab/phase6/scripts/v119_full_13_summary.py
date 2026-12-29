#!/usr/bin/env python3
"""Parse all 26+ MT5 HTML reports (13/13 strategies x {100ms, Random delay} + Trio 0ms/Prop)
to extract complete apples-to-apples metrics: Net, PF, WR, AvgWin, AvgLoss, Realized R:R,
EqDD, RF, Sharpe, LR, MaxCL, Trades, MinMo, MinLot0.01, Holding Time, Latency Retention, ExecWarns.
"""
import os
import re
import statistics

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")

STRATS = [
    (0,  "Flagship Trio",        "v119_trio"),
    (1,  "ComboSafe Clean",      "v119_combo"),
    (2,  "HiWR v2",              "v119_hiwr"),
    (3,  "Reaper Safe",          "v119_reaper"),
    (4,  "Titan H1 Breakout",    "v119_titan"),
    (5,  "UBS-ATR Strict",       "v119_ubs_str"),
    (6,  "UBS-ATR Active",       "v119_ubs_act"),
    (7,  "H1 Pivot Scalper",     "v119_hoggy"),
    (8,  "Triple Pivot Scalper", "v119_triple"),
    (9,  "Breakout Matrix",      "v119_matrix"),
    (10, "Breakout Duo",         "v119_duo"),
    (11, "Trend Pullback ATR",   "v119_trend"),
    (12, "Iron Stops",           "v119_iron"),
]


def decode_mt5(path):
    raw = open(path, "rb").read()
    try:
        return raw.decode("utf-16")
    except Exception:
        return raw.decode("utf-8", errors="ignore")


def fnum(s):
    if not s or s == "N/A":
        return 0.0
    m = re.search(r"-?\d[\d\s]*\.?\d*", s)
    if not m:
        return 0.0
    return float(m.group(0).replace(" ", ""))


def parse_htm(path):
    html = decode_mt5(path)

    def find_val(label):
        m = re.search(re.escape(label) + r":?</td>\s*<td[^>]*>\s*(?:<b>)?([^<]+)", html, re.I)
        return m.group(1).strip() if m else "N/A"

    net = fnum(find_val("Total Net Profit"))
    pf = fnum(find_val("Profit Factor"))
    rf = fnum(find_val("Recovery Factor"))
    sharpe = fnum(find_val("Sharpe Ratio"))
    lr = fnum(find_val("LR Correlation"))
    trades = int(fnum(find_val("Total Trades")))
    eqdd_s = find_val("Equity Drawdown Maximal")
    eqdd_m = re.search(r"\(([\d.]+)%\)", eqdd_s)
    eqdd_pct = float(eqdd_m.group(1)) if eqdd_m else 0.0
    wr_s = find_val("Profit Trades (% of total)")
    wr_m = re.search(r"\(([\d.]+)%\)", wr_s)
    wr_pct = float(wr_m.group(1)) if wr_m else 0.0
    avg_w = fnum(find_val("Average profit trade"))
    avg_l = abs(fnum(find_val("Average loss trade")))
    rr = (avg_w / avg_l) if avg_l > 0 else 0.0
    mcl_s = find_val("Maximum consecutive losses ($)")
    mcl = int(fnum(mcl_s))
    avg_hold = find_val("Average position holding time")
    med_hold = find_val("Minimal position holding time")

    monthly = {f"2026.{mo:02d}": 0 for mo in range(1, 13)}
    min_lot = 0
    tot_in = 0
    for m in re.finditer(
        r"<tr[^>]*>\s*<td[^>]*>(2026\.\d\d)\.\d\d\s+\d\d:\d\d:\d\d</td>\s*"
        r"<td[^>]*>\d+</td>\s*<td[^>]*>[^<]*</td>\s*<td[^>]*>(?:buy|sell)</td>\s*"
        r"<td[^>]*>(in|out|in/out)</td>\s*<td[^>]*>([0-9.]+)</td>",
        html, re.I
    ):
        ym, io, vol = m.group(1), m.group(2).lower(), m.group(3)
        if io in ("out", "in/out") and ym in monthly:
            monthly[ym] += 1
        if io == "in":
            tot_in += 1
            if float(vol) <= 0.01001:
                min_lot += 1
    min_mo = min(monthly.values())
    min_lot_pct = (min_lot / tot_in * 100.0) if tot_in else 0.0

    return dict(
        net=net, ret_pct=net / 100.0, pf=pf, wr=wr_pct, trades=trades,
        avg_w=avg_w, avg_l=avg_l, rr=rr, eqdd=eqdd_pct, rf=rf,
        sharpe=sharpe, lr=lr, mcl=mcl, min_mo=min_mo, min_lot_pct=min_lot_pct,
        avg_hold=avg_hold, monthly=[monthly[f"2026.{mo:02d}"] for mo in range(1, 13)]
    )


def parse_warns(txt_path):
    warns = {}
    cur = None
    for line in open(txt_path, "r", encoding="utf-8"):
        m = re.match(r"^===\s+(\S+)", line)
        if m:
            cur = m.group(1)
        mw = re.search(r"CritErrors=(\d+)\s+ExecWarns=(\d+)", line)
        if mw and cur:
            warns[cur] = (int(mw.group(1)), int(mw.group(2)))
    return warns


def main():
    warns = parse_warns(os.path.join(RES, "v119_mvp_tournament.txt"))
    out = []
    hdr = (
        f"{'Enum':>4} | {'Strategy':21s} | {'Tr':>4} | {'MinM':>4} | "
        f"{'100ms Net%':>10} | {'PF100':>5} | {'WR%':>5} | {'AvgW/L':>6} | {'EqDD%':>5} | {'RF100':>5} | {'MCL':>3} | "
        f"{'Rnd Net%':>10} | {'PFRnd':>5} | {'EqDDR':>5} | {'Ret%':>5} | {'W100/R':>6} | {'AvgHold':>10}"
    )
    out.append("=== QUANTUM NEON v1.19 — FULL 13/13 STRATEGY MASTER MATRIX ($10,000, Risk 1.0%, Model=4 Real Ticks 2026) ===")
    out.append(hdr)
    out.append("-" * len(hdr))

    for enum_id, name, pfx in STRATS:
        p100 = os.path.join(RES, f"{pfx}_d100_report.htm")
        prnd = os.path.join(RES, f"{pfx}_drnd_report.htm")
        if not os.path.exists(p100) or not os.path.exists(prnd):
            out.append(f"{enum_id:4d} | {name:21s} | MISSING REPORT")
            continue
        m1 = parse_htm(p100)
        mr = parse_htm(prnd)
        c1, w1 = warns.get(f"{pfx}_d100", (0, 0))
        cr, wr = warns.get(f"{pfx}_drnd", (0, 0))
        ret_pf = (mr["pf"] / m1["pf"] * 100.0) if m1["pf"] > 0 else 0.0
        row = (
            f"{enum_id:4d} | {name:21s} | {m1['trades']:4d} | {m1['min_mo']:4d} | "
            f"{m1['ret_pct']:+9.1f}% | {m1['pf']:5.2f} | {m1['wr']:5.1f} | {m1['rr']:5.2f}x | {m1['eqdd']:5.2f} | {m1['rf']:5.2f} | {m1['mcl']:3d} | "
            f"{mr['ret_pct']:+9.1f}% | {mr['pf']:5.2f} | {mr['eqdd']:5.2f} | {ret_pf:4.0f}% | {w1:2d}/{wr:<3d} | {m1['avg_hold']:>10s}"
        )
        out.append(row)

    # Extra reference rows (Flagship Trio 0ms & Prop 0.35%)
    out.append("")
    out.append("=== REFERENCE ROWS ===")
    for tag, label in [("v119_trio_d0_nf1", "Flagship Trio 0ms (1.0%)"), ("v119_trio_prop_d100", "Flagship Trio Prop 100ms (0.35%)")]:
        p = os.path.join(RES, f"{tag}_report.htm")
        if os.path.exists(p):
            m = parse_htm(p)
            c, w = warns.get(tag, (0, 0))
            out.append(
                f"  {label:34s} | Tr={m['trades']:4d} MinM={m['min_mo']:2d} | Net={m['ret_pct']:+7.2f}% PF={m['pf']:.2f} "
                f"WR={m['wr']:.2f}% R:R={m['rr']:.2f}x EqDD={m['eqdd']:.2f}% RF={m['rf']:.2f} LR={m['lr']:.2f} "
                f"MCL={m['mcl']} MinLot={m['min_lot_pct']:.1f}% Hold={m['avg_hold']} Crit={c} Warn={w}"
            )

    text = "\n".join(out) + "\n"
    out_file = os.path.join(RES, "v119_full_13_matrix.txt")
    open(out_file, "w", encoding="utf-8").write(text)
    print(text)


if __name__ == "__main__":
    main()
