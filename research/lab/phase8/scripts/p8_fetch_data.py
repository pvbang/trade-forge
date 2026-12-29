"""Phase 8 Step 0: Download, ingest, and build yearly mmap ticks + M1/M5 bars for 6 new Exness symbols (2021-2026).

Reuses:
  - phase3/scripts/download_ext3.py  (async ZIP downloader from ticks.ex2archive.com)
  - phase2/scripts/ingest_ext.py     (DuckDB CSV->parquet + M1/M5 bars)
  - phase3/scripts/build_ticks_npy_p3.py (yearly mmap .npy with 7-day overlap)
"""
import os
import sys
import time
import subprocess

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
NEW_SYMS = sys.argv[1:] or ["GBPJPY", "EURJPY", "AUDUSD", "USDCAD", "DE30", "ETHUSD"]


def run_step(label, cmd):
    t0 = time.time()
    print(f"\n=== [{label}] {' '.join(cmd)} ===", flush=True)
    rc = subprocess.call(cmd, cwd=ROOT)
    print(f"=== [{label}] rc={rc} elapsed={time.time()-t0:.1f}s ===", flush=True)
    if rc != 0:
        sys.exit(rc)


def main():
    py = sys.executable
    run_step("DOWNLOAD", [py, os.path.join(ROOT, "phase3", "scripts", "download_ext3.py")] + NEW_SYMS)
    run_step("INGEST+BARS", [py, os.path.join(ROOT, "phase2", "scripts", "ingest_ext.py"), "--symbols"] + NEW_SYMS)
    run_step("BUILD_NPY", [py, os.path.join(ROOT, "phase3", "scripts", "build_ticks_npy_p3.py"), "--symbols"] + NEW_SYMS)
    print("\n[p8_fetch_data] ALL DONE for:", NEW_SYMS, flush=True)


if __name__ == "__main__":
    main()
