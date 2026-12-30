#!/usr/bin/env python3
"""Quantum Neon v1.25 — Algorithmic HolidayGuard Unit Test & Real Compiled MQL5 Parity (2021..2035).

1. Verifies pure-integer calendar math (Howard Hinnant, Meeus/Jones/Butcher Easter Computus,
   Nth/Last weekday, Observed shift + cross-year Sat Jan 1 -> Fri Dec 31) against Python datetime
   and authoritative Gregorian Good Friday dates for 2021..2035.
2. Compiles a disposable MQL5 test EA that `#include`s the REAL `ea/QuantumNeon/HolidayGuard.mqh`,
   runs it once via MT5 Strategy Tester, dumps all 5,478 days (2021-01-01..2035-12-31) to Common\\Files,
   and asserts 100% byte-for-byte parity against Python!
3. Writes the formatted 2021..2028 holiday & early-close schedule table to:
   `research/lab/phase10/results/v125_holiday_calendar_2021_2028.txt`.
"""
import datetime as dt
import os
import re
import shutil
import subprocess
import sys

_THIS = os.path.dirname(os.path.abspath(__file__))
_P10 = os.path.dirname(_THIS)
_LAB = os.path.dirname(_P10)
_ROOT = os.path.dirname(os.path.dirname(_LAB))

TERM = r"C:\Program Files\MetaTrader 5\terminal64.exe"
METAEDITOR = r"C:\Program Files\MetaTrader 5\MetaEditor64.exe"
DATA = os.path.join(os.environ["APPDATA"], "MetaQuotes", "Terminal", "D0E8209F77C8CF37AD8BF550E51FF075")
COMMON_FILES = os.path.join(os.environ["APPDATA"], "MetaQuotes", "Terminal", "Common", "Files")
SRC_EA = os.path.join(_ROOT, "ea", "QuantumNeon")
RES_OUT = os.path.join(_P10, "results", "v125_holiday_calendar_2021_2028.txt")
os.makedirs(os.path.dirname(RES_OUT), exist_ok=True)


def days_from_civil(y, m, d):
    yr = y - (1 if m <= 2 else 0)
    era = (yr if yr >= 0 else yr - 399) // 400
    yoe = yr - era * 400
    doy = (153 * (m + (-3 if m > 2 else 9)) + 2) // 5 + d - 1
    doe = yoe * 365 + yoe // 4 - yoe // 100 + doy
    return era * 146097 + doe - 719468


def civil_from_days(z):
    zz = z + 719468
    era = (zz if zz >= 0 else zz - 146096) // 146097
    doe = zz - era * 146097
    yoe = (doe - doe // 1460 + doe // 36524 - doe // 146096) // 365
    yr = yoe + era * 400
    doy = doe - (365 * yoe + yoe // 4 - yoe // 100)
    mp = (5 * doy + 2) // 153
    d = doy - (153 * mp + 2) // 5 + 1
    m = mp + (3 if mp < 10 else -9)
    y = yr + (1 if m <= 2 else 0)
    return int(y), int(m), int(d)


def dow_from_days(z):
    return ((z + 4) % 7 + 7) % 7  # 0=Sun..6=Sat


def is_leap(y):
    return (y % 4 == 0) and ((y % 100 != 0) or (y % 400 == 0))


def days_in_month(y, m):
    if m == 2:
        return 29 if is_leap(y) else 28
    if m in (4, 6, 9, 11):
        return 30
    return 31


def nth_weekday(y, m, target_dow, n):
    first = days_from_civil(y, m, 1)
    dow1 = dow_from_days(first)
    off = (target_dow - dow1 + 7) % 7
    return first + off + (n - 1) * 7


def last_weekday(y, m, target_dow):
    dim = days_in_month(y, m)
    last = days_from_civil(y, m, dim)
    dow_last = dow_from_days(last)
    off = (dow_last - target_dow + 7) % 7
    return last - off


def observed(z):
    dw = dow_from_days(z)
    if dw == 6:
        return z - 1
    if dw == 0:
        return z + 1
    return z


def easter_sunday_day(y):
    a = y % 19
    b = y // 100
    c = y % 100
    d = b // 4
    e = b % 4
    f = (b + 8) // 25
    g = (b - f + 1) // 3
    h = (19 * a + b - d - g + 15) % 30
    i = c // 4
    k = c % 4
    l = (32 + 2 * e + 2 * i - h - k) % 7
    m = (a + 11 * h + 22 * l) // 451
    mon = (h + l - 7 * m + 114) // 31
    day = ((h + l - 7 * m + 114) % 31) + 1
    return days_from_civil(y, mon, day)


def compute_utc_day(utc_day):
    y, m, d = civil_from_days(utc_day)
    dow = dow_from_days(utc_day)
    pre_flat = (dow == 5)
    pause_start = -1
    pause_end = -1
    early_close = -1
    full_closed = False
    name = ""

    ny_day = days_from_civil(y, 1, 1)
    ny_obs = observed(ny_day)
    ny_next_obs = observed(days_from_civil(y + 1, 1, 1))
    mlk_day = nth_weekday(y, 1, 1, 3)
    pres_day = nth_weekday(y, 2, 1, 3)
    good_fri = easter_sunday_day(y) - 2
    maundy_thu = good_fri - 1
    mem_day = last_weekday(y, 5, 1)
    j19_obs = observed(days_from_civil(y, 6, 19))
    jul3_day = days_from_civil(y, 7, 3)
    jul4_obs = observed(days_from_civil(y, 7, 4))
    labor_day = nth_weekday(y, 9, 1, 1)
    thx_day = nth_weekday(y, 11, 4, 4)
    black_fri = thx_day + 1
    xmas_eve = days_from_civil(y, 12, 24)
    xmas_day = days_from_civil(y, 12, 25)
    xmas_obs = observed(xmas_day)
    boxing_day = days_from_civil(y, 12, 26)
    ny_eve = days_from_civil(y, 12, 31)

    is_wd = 1 <= dow <= 5

    if utc_day == ny_day or utc_day == ny_obs:
        return ("New Year's Day", 0, 86400, -1, pre_flat, True)
    if utc_day == good_fri:
        return ("Good Friday", 0, 86400, -1, pre_flat, True)
    if utc_day == xmas_day or utc_day == xmas_obs:
        return ("Christmas Day", 0, 86400, -1, pre_flat, True)
    if utc_day == boxing_day:
        return ("Boxing Day", 0, 86400, -1, dow == 5, False)
    if utc_day == black_fri:
        return ("Black Friday", 0, 86400, 18 * 3600 + 1800, True, False)
    if utc_day == thx_day:
        return ("Thanksgiving", 14 * 3600, 86400, 19 * 3600 + 1800, False, False)
    if utc_day == xmas_eve and is_wd:
        return ("Christmas Eve", 14 * 3600, 86400, 18 * 3600 + 1800, True, False)
    if utc_day == (xmas_obs - 1) and is_wd:
        return ("Pre-Christmas Observed", -1, -1, 21 * 3600 + 1800, True, False)
    if utc_day == ny_eve and is_wd:
        ec = (18 * 3600 + 1800) if (utc_day == ny_next_obs) else (21 * 3600 + 1800)
        return ("New Year's Eve", 14 * 3600, 86400, ec, True, False)
    if utc_day == maundy_thu:
        return ("Pre-Good Friday", -1, -1, 21 * 3600, True, False)
    if utc_day == jul4_obs:
        ec = (16 * 3600 + 2400) if (dow == 5) else (18 * 3600 + 1800)
        return ("Independence Day", 16 * 3600, 86400, ec, dow == 5, False)
    if utc_day == jul3_day and is_wd:
        return ("Independence Day Eve", 16 * 3600 + 1800, 86400, 17 * 3600, dow == 5, False)
    if utc_day == j19_obs:
        ec = (16 * 3600 + 2700) if (dow == 5) else (18 * 3600 + 1800)
        return ("Juneteenth", 16 * 3600, 86400, ec, dow == 5, False)
    if utc_day == mem_day:
        return ("Memorial Day", 16 * 3600, 86400, 18 * 3600 + 1800, False, False)
    if utc_day == labor_day:
        return ("Labor Day", 16 * 3600, 86400, 18 * 3600 + 1800, False, False)
    if utc_day == mlk_day:
        return ("MLK Day", 17 * 3600, 86400, 19 * 3600 + 1800, False, False)
    if utc_day == pres_day:
        return ("Presidents' Day", 17 * 3600, 86400, 19 * 3600 + 1800, False, False)
    return (name, pause_start, pause_end, early_close, pre_flat, full_closed)


def fmt_hm(sec):
    if sec < 0:
        return "-"
    h = sec // 3600
    m = (sec % 3600) // 60
    return f"{h:02d}:{m:02d}"


def run_mql5_parity(py_rows):
    unit_dir = os.path.join(DATA, "MQL5", "Experts", "_qn_hol_unit")
    out_common = os.path.join(COMMON_FILES, "_qn_hol_parity.txt")
    tmp_ini = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "_qn_hol_unit.ini")
    if os.path.isdir(unit_dir):
        shutil.rmtree(unit_dir)
    os.makedirs(unit_dir, exist_ok=True)
    if os.path.exists(out_common):
        os.remove(out_common)

    for fn in ("Exec.mqh", "NewsFilter.mqh", "StratUtil.mqh", "HolidayGuard.mqh"):
        shutil.copy2(os.path.join(SRC_EA, fn), os.path.join(unit_dir, fn))

    unit_mq5 = os.path.join(unit_dir, "_qn_hol_unit.mq5")
    mq5_code = r"""
#property strict
#include "Exec.mqh"
#include "StratUtil.mqh"

int OnInit()
{
   int fh = FileOpen("_qn_hol_parity.txt", FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(fh == INVALID_HANDLE) return INIT_FAILED;
   long d0 = QN_HolDaysFromCivil(2021, 1, 1);
   long d1 = QN_HolDaysFromCivil(2035, 12, 31);
   for(long z = d0; z <= d1; z++)
   {
      QN_HolComputeUtcDay(z);
      int y = 0, m = 0, d = 0;
      QN_HolCivilFromDays(z, y, m, d);
      string line = StringFormat("%04d-%02d-%02d|%s|%d|%d|%d|%d|%d",
                                 y, m, d, g_holDayName, g_holPauseStartSec, g_holPauseEndSec,
                                 g_holEarlyCloseSec, g_holPreCloseFlat ? 1 : 0, g_holFullClosedDay ? 1 : 0);
      FileWriteString(fh, line + "\n");
   }
   FileClose(fh);
   return INIT_FAILED;
}
void OnTick() {}
"""
    open(unit_mq5, "w", encoding="utf-8").write(mq5_code)
    log_p = os.path.join(unit_dir, "compile.log")
    try:
        subprocess.run([METAEDITOR, f"/compile:{unit_mq5}", f"/log:{log_p}"], timeout=120)
        clog = open(log_p, "rb").read().decode("utf-16-le", errors="ignore")
        m = re.search(r"Result:\s*(\d+)\s+errors?,\s*(\d+)\s+warnings?", clog, re.I)
        assert m and int(m.group(1)) == 0 and int(m.group(2)) == 0, f"Unit EA compile failed:\n{clog[-1200:]}"

        ini_txt = "\n".join([
            "[Tester]",
            "Expert=_qn_hol_unit\\_qn_hol_unit.ex5",
            "Symbol=XAUUSD+",
            "Period=H1",
            "Model=2",
            "FromDate=2026.01.02",
            "ToDate=2026.01.05",
            "Deposit=10000",
            "Optimization=0",
            "ReplaceReport=1",
            "ShutdownTerminal=1",
            "Visual=0",
        ]) + "\n"
        open(tmp_ini, "w", encoding="utf-8").write(ini_txt)
        subprocess.run([TERM, f"/config:{tmp_ini}"], timeout=120)
        assert os.path.exists(out_common), f"MQL5 parity file not generated at {out_common}"
        mql_lines = [l.strip() for l in open(out_common, "r", encoding="utf-8").read().splitlines() if l.strip()]
        assert len(mql_lines) == len(py_rows), f"Row count mismatch: MQL5={len(mql_lines)} vs Python={len(py_rows)}"
        mismatches = 0
        for idx, (ml, pl) in enumerate(zip(mql_lines, py_rows)):
            if ml != pl:
                print(f"  [MISMATCH line {idx}] MQL5={ml} != PY={pl}")
                mismatches += 1
                if mismatches >= 10:
                    break
        assert mismatches == 0, f"Found {mismatches} MQL5 vs Python mismatches!"
        return len(mql_lines)
    finally:
        if os.path.isdir(unit_dir):
            shutil.rmtree(unit_dir, ignore_errors=True)
        if os.path.exists(out_common):
            os.remove(out_common)
        if os.path.exists(tmp_ini):
            os.remove(tmp_ini)


def main():
    # 1. Authoritative Gregorian Good Friday verification for 2021..2035
    expected_gf = {
        2021: "2021-04-02", 2022: "2022-04-15", 2023: "2023-04-07",
        2024: "2024-03-29", 2025: "2025-04-18", 2026: "2026-04-03",
        2027: "2027-03-26", 2028: "2028-04-14", 2029: "2029-03-30",
        2030: "2030-04-19", 2031: "2031-04-11", 2032: "2032-03-26",
        2033: "2033-04-15", 2034: "2034-04-07", 2035: "2035-03-23",
    }
    for yr, exp_s in expected_gf.items():
        gf = easter_sunday_day(yr) - 2
        y, m, d = civil_from_days(gf)
        got_s = f"{y:04d}-{m:02d}-{d:02d}"
        assert got_s == exp_s, f"Good Friday {yr} mismatch: got {got_s}, expected {exp_s}"
        assert dow_from_days(gf) == 5, f"Good Friday {yr} not Friday!"
    print("[PASS] Astronomical Good Friday Computus verified 15/15 years (2021..2035)")

    # 2. Verify every single day 2021..2035 against Python stdlib dt.date + build parity rows
    d0 = days_from_civil(2021, 1, 1)
    d1 = days_from_civil(2035, 12, 31)
    py_rows = []
    cur = dt.date(2021, 1, 1)
    for z in range(d0, d1 + 1):
        y, m, d = civil_from_days(z)
        assert (y, m, d) == (cur.year, cur.month, cur.day), f"Date inverse mismatch at z={z}"
        std_dow = (cur.weekday() + 1) % 7  # Python Mon=0..Sun=6 -> Sun=0..Sat=6
        assert dow_from_days(z) == std_dow, f"DOW mismatch at {cur}"
        nm, ps, pe, ec, pf, fc = compute_utc_day(z)
        py_rows.append(f"{y:04d}-{m:02d}-{d:02d}|{nm}|{ps}|{pe}|{ec}|{1 if pf else 0}|{1 if fc else 0}")
        cur += dt.timedelta(days=1)

    # Assert key cross-year & edge cases
    row_map = {r.split("|")[0]: r.split("|") for r in py_rows}
    assert row_map["2021-12-23"][1] == "Pre-Christmas Observed" and row_map["2021-12-23"][5] == "1"
    assert row_map["2021-12-24"][1] == "Christmas Day" and row_map["2021-12-24"][6] == "1"
    assert row_map["2021-12-31"][1] == "New Year's Eve" and int(row_map["2021-12-31"][4]) == 18 * 3600 + 1800
    assert row_map["2026-04-02"][1] == "Pre-Good Friday" and row_map["2026-04-02"][5] == "1"
    assert row_map["2026-06-19"][1] == "Juneteenth" and int(row_map["2026-06-19"][4]) == 16 * 3600 + 2700 and row_map["2026-06-19"][5] == "1"
    assert row_map["2026-07-03"][1] == "Independence Day" and int(row_map["2026-07-03"][4]) == 16 * 3600 + 2400 and row_map["2026-07-03"][5] == "1"
    assert row_map["2026-11-27"][1] == "Black Friday" and int(row_map["2026-11-27"][4]) == 18 * 3600 + 1800 and row_map["2026-11-27"][5] == "1"
    assert row_map["2027-12-23"][1] == "Pre-Christmas Observed" and row_map["2027-12-24"][6] == "1"
    assert row_map["2027-12-31"][1] == "New Year's Eve" and int(row_map["2027-12-31"][4]) == 18 * 3600 + 1800
    print(f"[PASS] Python civil/dow/edge-case assertions passed across {len(py_rows)} days (2021..2035)")

    # 3. Real compiled MQL5 HolidayGuard.mqh parity test
    n_mql = run_mql5_parity(py_rows)
    print(f"[PASS] Real compiled MQL5 HolidayGuard.mqh 100% parity verified: {n_mql}/{len(py_rows)} days (2021..2035)!")

    # 4. Generate formatted 2021..2028 table
    lines = [
        "=" * 112,
        "QUANTUM NEON v1.25 — ALGORITHMIC HOLIDAYGUARD CALENDAR (2021..2028) [100% PYTHON + MQL5 PARITY VERIFIED 2021..2035]",
        "=" * 112,
    ]
    wd_names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    for yr in range(2021, 2029):
        lines.append(f"\n--- YEAR {yr} ---")
        lines.append(f"  {'Date':10s} {'Day':3s} | {'Holiday / Event':24s} | {'L2 Pause UTC':13s} | {'AlgoClose':9s} | {'L1 Flatten (-25m)':17s} | {'FullClosed'}")
        lines.append("  " + "-" * 96)
        z0 = days_from_civil(yr, 1, 1)
        z1 = days_from_civil(yr, 12, 31)
        for z in range(z0, z1 + 1):
            nm, ps, pe, ec, pf, fc = compute_utc_day(z)
            if not nm:
                continue
            y, m, d = civil_from_days(z)
            wd = wd_names[dow_from_days(z)]
            p_str = f"{fmt_hm(ps)}..{fmt_hm(pe)}" if ps >= 0 else "None (Normal)"
            ec_str = fmt_hm(ec)
            fl_str = "ALL DAY" if fc else (f"{fmt_hm(ec - 1500)} UTC" if (pf and ec > 0) else ("Fri -20m" if pf else "No"))
            lines.append(f"  {y:04d}-{m:02d}-{d:02d} {wd:3s} | {nm:24s} | {p_str:13s} | {ec_str:9s} | {fl_str:17s} | {'YES' if fc else 'no'}")

    txt = "\n".join(lines) + "\n"
    open(RES_OUT, "w", encoding="utf-8").write(txt)
    print(f"Saved -> {RES_OUT}")
    # Print 2026..2028 preview
    idx26 = txt.find("--- YEAR 2026 ---")
    print(txt[idx26:])


if __name__ == "__main__":
    main()
