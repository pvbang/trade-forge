#!/usr/bin/env python3
"""Batch robustness runner: Rolling WFA + parameter sensitivity + cost stress (stdlib only).

Compiles once, then reuses the same .ex5 for every .set variant (no recompilation).

Usage:
  python tools/run_robustness.py --wfa --mq5 ea/_dev/Forge/Forge.mq5 --set presets/final.set \
      --folds 2026.01.06:2026.03.15,2026.03.16:2026.05.31,2026.06.01:2026.08.15,2026.08.16:2026.10.31 --tag wfa1
  python tools/run_robustness.py --sens --mq5 ... --set ... --from 2026.01.06 --to 2026.08.31 \
      --params "InpTrendRR:2.1,2.4,3.0,3.6,3.9;InpTrendSlBufAtr:0.18,0.2,0.25,0.3,0.325" --tag sens1
  python tools/run_robustness.py --stress --trades-csv backtests/reports/x_trades.csv --extra-points 30 --lot-scale 0.1
"""
import argparse, csv, json, os, sys, copy
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import run_backtest as rb
import analyze_report as ar

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.stdout.reconfigure(encoding="utf-8", errors="replace")


def make_variant_set(base_set, out_path, overrides):
    txt = rb.decode_text(open(base_set, "rb").read())
    kv = {}
    order = []
    for line in txt.splitlines():
        s = line.strip()
        if not s or s.startswith(";") or "=" not in s:
            continue
        k, v = s.split("=", 1)
        k = k.strip(); v = v.split("||")[0].strip()
        if k not in kv:
            order.append(k)
        kv[k] = v
    for k, v in overrides.items():
        if k not in kv:
            order.append(k)
        kv[k] = str(v)
    with open(out_path, "w", encoding="utf-16") as f:
        f.write("\n".join("%s=%s" % (k, kv[k]) for k in order) + "\n")


def run_one(mq5, set_path, frm, to, name, period, model, deposit, timeout, skip_compile, extra=None):
    return rb.run(mq5, set_path, "XAUUSD+", period, frm, to, model, deposit, "1:100", 0,
                  name, timeout, False, skip_compile, False, extra, telemetry=True)


def cmd_wfa(a):
    folds = [tuple(x.split(":")) for x in a.folds.split(",")]
    # initial compile
    ex5, ok, msg = rb.compile_mq5(a.mq5, force=False)
    if not ok:
        print("[ERROR]", msg); return
    rows = []
    for i, (frm, to) in enumerate(folds):
        name = f"{a.tag}_f{i+1}"
        m = run_one(a.mq5, a.set, frm, to, name, a.period, a.model, a.deposit, a.timeout, True)
        if not m:
            rows.append((name, frm, to, None)); continue
        r = m["results"]; d = m.get("derived", {})
        rows.append(dict(name=name, frm=frm, to=to, trades=r.get("total_trades"), net=r.get("net_profit"),
                         pf=r.get("profit_factor"), dd=r.get("equity_dd_rel"), wr=d.get("win_rate_pct"),
                         exp=d.get("expectancy")))
    pos = sum(1 for x in rows if isinstance(x, dict) and (x["net"] or 0) > 0)
    valid = sum(1 for x in rows if isinstance(x, dict) and (x["trades"] or 0) > 0)
    print("\n=== WFA SUMMARY (%s) ===" % a.tag)
    for x in rows:
        if isinstance(x, dict):
            print(f"{x['name']:24s} {x['frm']}->{x['to']} n={x['trades']:3d} net={x['net']:9.2f} pf={x['pf']} dd={x['dd']} wr={x['wr']} exp={x['exp']}")
        else:
            print(x)
    print(f"positive folds: {pos}/{len(rows)} (valid {valid})")
    out = os.path.join(REPO, "backtests", "reports", a.tag + "_wfa_summary.json")
    json.dump(rows, open(out, "w", encoding="utf-8"), indent=1)


def cmd_sens(a):
    ex5, ok, msg = rb.compile_mq5(a.mq5, force=False)
    if not ok:
        print("[ERROR]", msg); return
    specs = [x for x in a.params.split(";") if x.strip()]
    os.makedirs(os.path.join(REPO, "presets", "variants"), exist_ok=True)
    results = []
    for spec in specs:
        key, vals = spec.split(":")
        for v in vals.split(","):
            v = v.strip()
            overrides = {key: v}
            if a.fixed:
                for f in a.fixed.split(";"):
                    if f.strip():
                        fk, fv = f.split(":", 1)
                        overrides[fk.strip()] = fv.strip()
            sp = os.path.join(REPO, "presets", "variants", f"{a.tag}_{key}_{v.replace('.','p')}.set")
            make_variant_set(a.set, sp, overrides)
            name = f"{a.tag}_{key}_{v.replace('.','p')}".replace("-", "m")
            m = run_one(a.mq5, sp, a.frm, a.to, name, a.period, a.model, a.deposit, a.timeout, True)
            if not m:
                results.append(dict(param=key, value=v, error=True)); continue
            r = m["results"]; d = m.get("derived", {})
            results.append(dict(param=key, value=v, trades=r.get("total_trades"), net=r.get("net_profit"),
                                pf=r.get("profit_factor"), dd=r.get("equity_dd_rel"), wr=d.get("win_rate_pct")))
            print(f"[sens] {key}={v}: n={r.get('total_trades')} net={r.get('net_profit')} pf={r.get('profit_factor')} dd={r.get('equity_dd_rel')} wr={d.get('win_rate_pct')}")
    out = os.path.join(REPO, "backtests", "reports", a.tag + "_sensitivity.json")
    json.dump(results, open(out, "w", encoding="utf-8"), indent=1)
    print("=== SENSITIVITY SUMMARY ===")
    for x in results:
        if "error" in x:
            print(x)
        else:
            print(f"{x['param']:24s} {x['value']:>8s} n={x['trades']:3d} net={x['net']:9.2f} pf={x['pf']} dd={x['dd']} wr={x['wr']}")


def cmd_stress(a):
    """Offline cost stress: reprice trades with extra spread/slippage and/or scale lot."""
    rows = list(csv.DictReader(open(a.trades_csv, encoding="utf-8-sig")))
    extra = a.extra_points * 0.01  # $ per oz per side -> per lot 100 oz
    out = []
    for scale in [float(x) for x in a.lot_scale.split(",")]:
        for ep in [float(x) for x in a.extra_points_list.split(",")]:
            nets = []
            for r in rows:
                lot = float(r["volume"])
                # extra cost = ep points spread/slippage per side both entry+exit => 2 sides * ep * $0.01 * lot*100
                net = float(r["net"]) - (ep * 0.01) * 2 * lot * 100
                nets.append(net * scale)
            wins = [x for x in nets if x > 0]; losses = [x for x in nets if x <= 0]
            pf = sum(wins)/abs(sum(losses)) if losses and sum(losses) != 0 else 99
            out.append(dict(lot_scale=scale, extra_points=ep, n=len(nets), net=round(sum(nets), 2),
                            pf=round(pf, 2), wr=round(100*len(wins)/len(nets), 1) if nets else 0))
            print(f"stress scale={scale} extraPts={ep}: n={len(nets)} net={sum(nets):.2f} pf={pf:.2f} wr={100*len(wins)/len(nets) if nets else 0:.1f}%")
    json.dump(out, open(os.path.join(REPO, "backtests", "reports", a.tag + "_cost_stress.json"), "w"), indent=1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--wfa", action="store_true")
    ap.add_argument("--sens", action="store_true")
    ap.add_argument("--stress", action="store_true")
    ap.add_argument("--mq5", default="ea/_dev/Forge/Forge.mq5")
    ap.add_argument("--set", default="presets/dev_current.set")
    ap.add_argument("--period", default="M15")
    ap.add_argument("--model", type=int, default=4)
    ap.add_argument("--deposit", type=float, default=10000)
    ap.add_argument("--timeout", type=int, default=3600)
    ap.add_argument("--folds")
    ap.add_argument("--from", dest="frm", default="2026.01.06")
    ap.add_argument("--to", default="2026.08.31")
    ap.add_argument("--tag", default="robust")
    ap.add_argument("--params")
    ap.add_argument("--fixed")
    ap.add_argument("--trades-csv")
    ap.add_argument("--extra-points", type=float, default=30)
    ap.add_argument("--extra-points-list", default="0,15,30,50,80")
    ap.add_argument("--lot-scale", default="1,0.5")
    a = ap.parse_args()
    if a.wfa: cmd_wfa(a)
    elif a.sens: cmd_sens(a)
    elif a.stress: cmd_stress(a)
    else: ap.print_help()


if __name__ == "__main__":
    main()
