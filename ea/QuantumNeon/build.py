#!/usr/bin/env python3
"""Build Quantum Neon EA (Windows + MetaTrader 5).

Why the copy: the dashboard embeds the logo via `#resource "assets\\qn_logo.bmp"`,
which MetaEditor only resolves when the source tree lives inside the MQL5 data folder.
MetaEditor's CLI also fails on paths containing spaces, so the main .mq5 is compiled
through a temporary space-free name.

Usage:
    python ea/QuantumNeon/build.py
"""
import glob
import os
import re
import shutil
import subprocess
import sys

MT5_DIR = r"C:\Program Files\MetaTrader 5"
METAEDITOR = os.path.join(MT5_DIR, "MetaEditor64.exe")
DATA = os.path.join(os.environ["APPDATA"], "MetaQuotes", "Terminal",
                    "D0E8209F77C8CF37AD8BF550E51FF075")
SRC = os.path.dirname(os.path.abspath(__file__))
DST = os.path.join(DATA, "MQL5", "Experts", "QuantumNeon")
EXPERTS = os.path.join(DATA, "MQL5", "Experts")


def decode_log(path):
    raw = open(path, "rb").read()
    try:
        return raw.decode("utf-16")
    except UnicodeDecodeError:
        return raw.decode("utf-8", errors="replace")


def main():
    if os.path.isdir(DST):
        shutil.rmtree(DST)
    shutil.copytree(SRC, DST)
    mq5s = sorted(f for f in os.listdir(SRC) if f.lower().endswith(".mq5"))
    if not mq5s:
        print("ERROR: no .mq5 file in", SRC)
        return 1
    if len(mq5s) > 1:
        print("WARN: multiple .mq5 files found, compiling latest:", mq5s)
    mq5_name = mq5s[-1]                     # e.g. "Quantum Neon v1.21.mq5"
    base = os.path.splitext(mq5_name)[0]    # e.g. "Quantum Neon v1.21"
    tmp_name = "_qn_build.mq5"
    shutil.copy2(os.path.join(DST, mq5_name), os.path.join(DST, tmp_name))
    for e in glob.glob(os.path.join(DST, "*.ex5")):
        os.remove(e)
    log = os.path.join(DST, "_build.log")
    if os.path.exists(log):
        os.remove(log)
    subprocess.run([METAEDITOR, "/compile:%s" % os.path.join(DST, tmp_name), "/log:%s" % log],
                   timeout=180)
    if not os.path.exists(log):
        print("ERROR: compile log missing (MetaEditor failed to start?)")
        return 1
    txt = decode_log(log)
    m = re.search(r"Result:\s*(\d+)\s*errors?,\s*(\d+)\s*warnings?", txt)
    if not m:
        print(txt[-2000:])
        return 1
    errs, warns = int(m.group(1)), int(m.group(2))
    print("[compile] %s errors=%d warnings=%d" % (mq5_name, errs, warns))
    if warns > 0:
        print("\n".join(l for l in txt.splitlines() if "warning" in l.lower())[:2000])
    if errs > 0:
        print("\n".join(l for l in txt.splitlines() if "error" in l.lower())[:2000])
        return 1
    ex5 = os.path.join(DST, "_qn_build.ex5")
    out_repo = os.path.join(SRC, base + ".ex5")
    shutil.copy2(ex5, out_repo)
    ver_dir = os.path.join(SRC, "versions")
    os.makedirs(ver_dir, exist_ok=True)
    out_ver = os.path.join(ver_dir, base + ".ex5")
    shutil.copy2(ex5, out_ver)
    os.remove(os.path.join(DST, tmp_name))
    out_data = os.path.join(EXPERTS, base + ".ex5")
    shutil.copy2(ex5, out_data)
    print("ex5 ->", out_repo)
    print("ex5 ->", out_ver)
    print("ex5 ->", out_data)

    # Sync production UTF-16LE .set presets into MT5 Presets & Strategy Tester folders
    # Also prune stale QuantumNeon_*.set files no longer present in ea/QuantumNeon/presets/
    presets_src = os.path.join(SRC, "presets")
    if os.path.isdir(presets_src):
        mt5_presets = os.path.join(DATA, "MQL5", "Presets")
        mt5_tester = os.path.join(DATA, "MQL5", "Profiles", "Tester")
        os.makedirs(mt5_presets, exist_ok=True)
        os.makedirs(mt5_tester, exist_ok=True)
        active_sets = sorted(fn for fn in os.listdir(presets_src) if fn.lower().endswith(".set"))
        active_lower = {fn.lower() for fn in active_sets}
        pruned = 0
        for dst_dir in (mt5_presets, mt5_tester):
            for existing in os.listdir(dst_dir):
                if existing.startswith("QuantumNeon_") and existing.lower().endswith(".set"):
                    if existing.lower() not in active_lower:
                        os.remove(os.path.join(dst_dir, existing))
                        pruned += 1
        synced = 0
        for fn in active_sets:
            src_p = os.path.join(presets_src, fn)
            shutil.copy2(src_p, os.path.join(mt5_presets, fn))
            shutil.copy2(src_p, os.path.join(mt5_tester, fn))
            synced += 1
        print("presets (%d synced, %d stale pruned) -> %s & %s" % (synced, pruned, mt5_presets, mt5_tester))
    return 0


if __name__ == "__main__":
    sys.exit(main())
