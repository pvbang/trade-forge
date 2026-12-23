#!/usr/bin/env python3
"""Immutable self-contained version snapshots + promote/rollback (stdlib only).

Create:
  python tools/snapshot_version.py --create --slug m15_ema_pullback --mq5 ea/_dev/Forge/Forge.mq5 \
      --set presets/dev_v001.set --metrics backtests/reports/dev_x_metrics.json \
      --report backtests/reports/dev_x_report.htm --ini backtests/configs/dev_x.ini --notes "baseline"
Promote:
  python tools/snapshot_version.py --promote v001
Rollback dev tree to a snapshot:
  python tools/snapshot_version.py --rollback v001        (or --rollback best)
List:
  python tools/snapshot_version.py --list
"""
import argparse, glob, json, os, re, shutil, sys, datetime

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VERSIONS = os.path.join(REPO, "versions")
INDEX = os.path.join(VERSIONS, "INDEX.md")
sys.stdout.reconfigure(encoding="utf-8", errors="replace")


def existing_versions():
    out = []
    for d in sorted(os.listdir(VERSIONS)):
        m = re.match(r"v(\d{3})_", d)
        if m and os.path.isdir(os.path.join(VERSIONS, d)):
            out.append((int(m.group(1)), d))
    return out


def read_index_rows():
    rows = {}
    if os.path.exists(INDEX):
        for line in open(INDEX, encoding="utf-8"):
            if line.startswith("| v"):
                cols = [c.strip() for c in line.strip().strip("|").split("|")]
                rows[cols[0]] = cols
    return rows


def write_index(rows):
    header = ("# Versions Index\n\n"
              "| Version | Date | Slug | Trades | Net | PF | MaxEqDD% | WR% | FTMO pass | Status | Notes |\n"
              "|---|---|---|---|---|---|---|---|---|---|---|\n")
    body = ""
    for k in sorted(rows):
        body += "| " + " | ".join(rows[k]) + " |\n"
    with open(INDEX, "w", encoding="utf-8") as f:
        f.write(header + body)


def create(args):
    os.makedirs(VERSIONS, exist_ok=True)
    ev = existing_versions()
    num = (ev[-1][0] + 1) if ev else 1
    slug = re.sub(r"[^A-Za-z0-9_\-]", "_", args.slug)
    vdir = os.path.join(VERSIONS, "v%03d_%s" % (num, slug))
    os.makedirs(os.path.join(vdir, "src"), exist_ok=False)
    mq5 = os.path.abspath(args.mq5)
    srcroot = os.path.dirname(mq5)
    for p in glob.glob(os.path.join(srcroot, "**", "*"), recursive=True):
        if os.path.isfile(p) and p.lower().endswith((".mq5", ".mqh")):
            rel = os.path.relpath(p, srcroot)
            dst = os.path.join(vdir, "src", rel)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(p, dst)
    ex5 = os.path.splitext(mq5)[0] + ".ex5"
    if os.path.exists(ex5):
        shutil.copy2(ex5, os.path.join(vdir, os.path.basename(ex5)))
    else:
        print("[warn] ex5 not found: " + ex5)
    if args.set and os.path.exists(args.set):
        shutil.copy2(args.set, os.path.join(vdir, "params.set"))
    if args.ini and os.path.exists(args.ini):
        shutil.copy2(args.ini, os.path.join(vdir, "config.ini"))
    metrics = None
    if args.metrics and os.path.exists(args.metrics):
        shutil.copy2(args.metrics, os.path.join(vdir, "metrics.json"))
        metrics = json.load(open(args.metrics, encoding="utf-8"))
    if args.report and os.path.exists(args.report):
        shutil.copy2(args.report, os.path.join(vdir, "report.htm"))
    notes = args.notes or ""
    if args.notes_file and os.path.exists(args.notes_file):
        notes = open(args.notes_file, encoding="utf-8").read()
    with open(os.path.join(vdir, "notes.md"), "w", encoding="utf-8") as f:
        f.write("# %s\n\n- created: %s\n- source: %s\n- set: %s\n\n%s\n" % (
            os.path.basename(vdir), datetime.datetime.now().strftime("%Y-%m-%d %H:%M"),
            os.path.relpath(mq5, REPO).replace("\\", "/"), os.path.relpath(args.set, REPO).replace("\\", "/") if args.set else "-", notes))
    vname = "v%03d" % num
    r = (metrics or {}).get("results", {})
    d = (metrics or {}).get("derived", {})
    ft = ((metrics or {}).get("ftmo") or {}).get("rolling", {}).get("pass_rate", "-")
    row = [vname, datetime.date.today().isoformat(), slug,
           str(r.get("total_trades", "-")), "%.2f" % (r.get("net_profit") or 0),
           str(r.get("profit_factor", "-")), str(r.get("equity_dd_rel", "-")),
           str(d.get("win_rate_pct", "-")), str(ft), args.status or "candidate",
           (args.notes or "").replace("|", "/").replace("\n", " ")[:80]]
    rows = read_index_rows()
    rows[vname] = row
    write_index(rows)
    print("[snapshot] created %s" % os.path.relpath(vdir, REPO))
    return vdir


def promote(vname):
    src = os.path.join(VERSIONS, vname)
    if not os.path.isdir(src):
        cands = [d for _, d in existing_versions() if d.startswith(vname)]
        if not cands:
            print("[error] not found: " + vname); return None
        src = os.path.join(VERSIONS, cands[0])
    best = os.path.join(VERSIONS, "best")
    if os.path.exists(best):
        shutil.rmtree(best)
    shutil.copytree(src, best)
    rows = read_index_rows()
    key = os.path.basename(src)[:4]
    for k, row in rows.items():
        if k == key:
            row[9] = "BEST"
        elif row[10].lower() == "best" or row[9] == "BEST":
            row[9] = "promoted-before"
    write_index(rows)
    print("[promote] %s -> versions/best" % os.path.basename(src))
    return best


def rollback(vname):
    vname = "best" if vname == "best" else vname
    src = os.path.join(VERSIONS, vname)
    if vname != "best":
        if not os.path.isdir(src):
            cands = [d for _, d in existing_versions() if d.startswith(vname)]
            if not cands:
                print("[error] not found: " + vname); return False
            src = os.path.join(VERSIONS, cands[0])
    if not os.path.isdir(src):
        print("[error] no best snapshot"); return False
    # locate mq5 entry inside src to know dev path
    mq5s = glob.glob(os.path.join(src, "src", "*.mq5"))
    if not mq5s:
        print("[error] no .mq5 in snapshot"); return False
    codename = os.path.splitext(os.path.basename(mq5s[0]))[0]
    dev_dir = os.path.join(REPO, "ea", "_dev", codename)
    if os.path.isdir(dev_dir):
        shutil.rmtree(dev_dir)
    shutil.copytree(os.path.join(src, "src"), dev_dir)
    ex5s = glob.glob(os.path.join(src, "*.ex5"))
    for e in ex5s:
        shutil.copy2(e, os.path.join(dev_dir, os.path.basename(e)))
    if os.path.exists(os.path.join(src, "params.set")):
        os.makedirs(os.path.join(REPO, "presets"), exist_ok=True)
        shutil.copy2(os.path.join(src, "params.set"), os.path.join(REPO, "presets", "dev_current.set"))
    print("[rollback] %s -> %s" % (os.path.basename(src), os.path.relpath(dev_dir, REPO)))
    return True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--create", action="store_true")
    ap.add_argument("--slug")
    ap.add_argument("--mq5")
    ap.add_argument("--set")
    ap.add_argument("--ini")
    ap.add_argument("--metrics")
    ap.add_argument("--report")
    ap.add_argument("--notes")
    ap.add_argument("--notes-file")
    ap.add_argument("--status")
    ap.add_argument("--promote")
    ap.add_argument("--rollback")
    ap.add_argument("--list", action="store_true")
    a = ap.parse_args()
    if a.create:
        create(a)
    elif a.promote:
        promote(a.promote)
    elif a.rollback:
        rollback(a.rollback)
    elif a.list:
        for n, d in existing_versions():
            print(d)


if __name__ == "__main__":
    main()
