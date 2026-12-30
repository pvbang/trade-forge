# QUANTUM NEON v1.24 — OFFICIAL RESEARCH CLOSURE CERTIFICATE (`2021–2026` → `Forward Test 2027`)

**Date:** 2026-12-30  
**Certified Production Build:** `Quantum Neon v1.24` (Git commit `290d672`, compiled `0 errors / 0 warnings`, deployed to MT5 `MQL5/Experts/` with 6 UTF-16LE audited presets)  
**Audit Basis:** 10 sequential quantitative phases across 286M+ Exness real ticks (`2021–2026`), 15-market cross-asset datasets, and 180+ VantageMarkets-Live 19 MT5 Strategy Tester CLI (`Model=4` Real Ticks) verification runs.

---

## 1. Official Closure Verdict

> **"Đã chạm biên tối ưu thực sự của bộ dữ liệu `2021–2026` & toàn bộ mã nguồn `Gold Beaver 5.58` — chính thức chốt `Quantum Neon v1.24` (`Apex Hybrid [Enum 8]` / `Flagship Penta [Enum 0]` / `Sniper Convex Trio [Enum 7]`) là bản chuẩn cuối cùng để bước sang Forward Test 2027, không tiếp tục tối ưu trên dữ liệu quá khứ để tránh overfitting."**

### Why Historical Research Stops Cleanly Here
1. **100% of `GoldBeaverStrategy.mqh` (5,245 lines / 6 engines / 39 modes) is now exhausted:** Phase 10 Drill 1 tested all remaining 124 untested Gold Beaver Convex branches. Only `TitanH1_FR` passed the symmetric full robustness gate (`6/6` S2x, `16/16` 2D plateau, Lookahead PASS), yet it shares **`98.2%` entry overlap** with Flagship Penta's existing Titan H1 engine and lowers `Apex Hybrid`'s 6-year Stress `2.0x` Calmar (`3.31 → 3.22`).
2. **`Apex Hybrid (Enum 8)` (`Flagship Penta + 0.50× Sniper Trio`) sits at the true Pareto frontier:** Phase 10 Drill 2 proved across 6 architectures (`H0, H1, H2, H2b, H2c, H3`) × 4 weights (`w ∈ {0.25..1.00}`) × 10,000-trial 5-day block-bootstrap Monte Carlo that adding pure `1:8` low-WR engines (`S4` & `S6`) either doubles drawdown (`w=0.50`: `35.9R → 62.9–73.1R`) or degrades 6Y Stress `2.0x` Calmar (`w=0.25`: `3.31 → 2.77`) and triples MT5 losing streaks (`CL 8 → CL 22`).
3. **Every production engine in `v1.24` is verified against real execution physics:** `100%` Mechanical Lookahead PASS (`TRUNCATION` & `CORRUPTION`), broad `≥75%`–`100%` 2D parameter plateaus, Stress `2.0x` survival, and apples-to-apples MT5 `Model=4` real-tick validation across `10 ms / 100 ms / Random delay`, `Fixed 0.10 lot`, `Risk 1.0%`, `$1,000 Standard`, and `FTMO $10,000`.

---

## 2. 10-Phase Research Evolution Map

| Phase | Milestone | Outcome |
|---|---|---|
| **Phases 1–5** | Data integrity (286M Exness ticks), EDA, event studies, UBS-ATR normalization | Eliminated fixed-`$` fragility (`UBS-ATR Strict` & `Active`), built tick-exact Numba engine |
| **Phase 6** | First 100% inventory of `Gold Beaver 5.58` (High-WR) | Unlocked `ComboSafe Clean`, `HiWR v2`, `Reaper Safe`, `Titan H1 %`, `Flagship Trio/Penta` (`6/6` S2x) |
| **Phase 7–8** | `Iron Stops v3` forensic redesign & 15-market Multi-Asset CTA/MR | Removed hardcoded history, shipped `Iron Stops` (11), `Index RSI(2) MR` (13), `Crypto H4 CTA` (14), `Global D1 CTA` (15) |
| **Phase 9** | High-R:R Convex excavation (`S1..S6`) & `v1.23`/`v1.24` 151-run Fair Benchmark | Resurrected `G-Host` → `S3`, built `Sniper Convex Trio/Penta` & `Apex Hybrid (Enum 8)` (`+705.4%`, Calmar `59.43` MT5 2026); reorganized 20 strategies into 6 transparent groups |
| **Phase 10** | **"No-Regrets" Final Closure Audit (4 Drills)** | Exhausted last 124 Gold Beaver Convex branches, proved `H0 (v1.24)` Pareto optimality via 10k MC & MT5 `H2` shootout, validated `NAS100 Sniper Trio (+104.5%)` & `ETHUSD S3_ATR`, diagnosed Black Friday `Wknd=1` |

---

## 3. Official Forward Test 2027 Deployment Playbook (`Quantum Neon v1.24.ex5`)

| Account Profile | Recommended Strategy (`v1.24`) | Preset / Key Settings | Symbol | Verified MT5 2026 Real-Tick Benchmark (`100 ms`) |
|---|---|---|---|---|
| **Personal `$10,000+` (Primary Champion)** | **`[HYBRID] Apex Hybrid (Enum 8)`** *(EA Default)* | `QuantumNeon_ApexHybrid_Personal.set` (`Risk 1.0%`, `Cap OFF`, `News=OFF/ON`, `Wknd=OFF`) | `XAUUSD+` | `+$70,540 (+705.4%)`, EqDD `11.87%`, PF `2.26`, CL `8`, PF Ret `89%` (`Fixed 0.10`: `+$61,064`, PF `3.13`) |
| **Personal `$1,000` Standard** | **`[HYBRID] Apex Hybrid (Enum 8)`** *(or `Flagship Penta [0]` for lower DD)* | `Risk 1.0%`, `Cap OFF` (`0.01` clamp `43.1%` on Apex / `63.1%` on Penta) | `XAUUSD+` | Apex: `+$10,224 (+1022%)`, PeakDD `25.14%`; Penta: `+$6,746 (+675%)`, PeakDD `16.45%` |
| **Prop Firm `FTMO $10,000` (Strict Weekend Rule)** | **`[FLAGSHIP] Penta (Enum 0)`** | `QuantumNeon_Prop_FTMO.set` (`Risk 0.30%`, `Cap 3.0R`, `DailyLoss 3.5%`, `MaxDD 7.5%`, `News=ON`, `Wknd=ON`) | `XAUUSD+` | `+$3,705 (+37.0%)`, EqDD **`2.55%`**, worstDailyDD **`1.04%`**, PF **`2.96`**, **`Wknd = 0`** |
| **Optional 2nd Chart Multi-Asset (Live in `v1.24`)** | **`[SNIPER] Convex Trio (Enum 7)`** | `Risk 0.50%–1.00%`, `Cap OFF`, `MaxSpread = 0` (`GlobalRiskCap=false`) | **`NAS100`** *(or `BTCUSD`)* | `NAS100`: **`+$10,448 (+104.5%)`**, EqDD `22.13%`, PF `1.55`, Random `+101.0%`, `Crit=0` |

> **FTMO Operational Note (US Early-Close Fridays):** If running `Apex Hybrid (8)` or `Sniper Convex Trio (7)` on a strict-no-weekend FTMO account in `v1.24`, manually close any open position before **18:15 UTC** on US early-close Fridays (**Black Friday**, **Juneteenth** if Friday, **Christmas Eve** if Friday), since broker `SymbolInfoSessionTrade` still reports regular Friday hours on holiday half-days. `Flagship Penta (0)` already achieved `Wknd=0` natively across all of 2026.

---

## 4. Forward Test 2027 Monitoring Guardrails (Live-vs-Backtest Kill-Switches)

Track these live KPIs monthly on Demo/Paper first (minimum 60–90 trading days or `≥150` trades on `Apex Hybrid`) before scaling real capital:
1. **Execution Slippage / Rejection Guard:** Pause and inspect VPS/broker if `ExecWarns` exceed `2%` of orders or realized average slippage exceeds `2.0×` base calibration (`> $0.60/oz` on `XAUUSD+`).
2. **Drawdown Circuit Breaker:** On Personal `Risk 1.0%` `Apex Hybrid (8)`, historical 6Y Stress `2.0x` MaxDD is `35.9R` and 10,000× 5-day block-bootstrap MC `p95` is `73.1R` (`~12%–25%` equity DD at `1%` risk depending on compounding). Pause for forensic review if live Equity DD exceeds **`35%`** (or **`40R`** rolling) without a matching market-wide liquidity shock.
3. **Rolling Expectancy Drift:** Re-audit if rolling `200`-trade `Apex Hybrid` Win Rate drops below **`68%`** (backtest `78–82%`) OR rolling `200`-trade PF stays below **`1.05`**.

---

## 5. Optional Non-Urgent Operational Backlog (For Future Maintenance Only If Requested)

Phase 10 uncovered two purely **operational / multi-asset** improvements (NOT XAUUSD alpha changes) that were deliberately left out of `v1.24` to keep the certified release untouched:
1. **Algorithmic US-Holiday Early-Close Guard (`Exec.mqh`):** Pulling `effCloseSec` earlier by `3h15m` on Black Friday (`mon==11 && day∈[23..29]`), Juneteenth (`mon==6 && day==19`), Jul 3, and Dec 24 was prototyped in Drill 4 and empirically proved `Wknd: 1 → 0` on both `Apex Hybrid` and `Sniper Trio` FTMO runs.
2. **Dedicated Crypto `ETHUSD S3_ATR` Support (`SniperConvexEngine.mqh`):** `ETHUSD_S3_ATR` (`0.25×ATR_D1`, `6/6` S2x `+311.2R`, `16/16` plateau, `ρ=+0.03` vs XAU) lifted the 2-chart portfolio Stress `2.0x` Calmar `3.31 → 3.71` and cut Stagnation `276d → 187d`. Enabling it on Vantage MT5 only requires relaxing the hardcoded `SC_SPREAD_MAX_PCT = 0.0006` check when `InpMaxSpreadPoints == 0` and adding an optional `ATR_D1` SL mode for Crypto symbols.

*(Both items can be shipped cleanly as a lightweight `v1.24.1` / `v1.25` maintenance patch later ONLY if explicitly requested — until then, `Quantum Neon v1.24` is certified ready for Forward Test 2027.)*

---

## 6. Operational Release Addendum — `Quantum Neon v1.25` (Executed Upon Explicit Request, Zero XAUUSD Alpha Change)

Following explicit user authorization to ship the operational maintenance patch cleanly for live production & FTMO `$100,000` readiness:
1. **Enum Reordering (`0..19`):** `QN_STRAT_APEX_HYBRID` promoted to **`Enum 0` (default)**; `[FLAGSHIP]` shifted to `1..6` (`1 = Flagship Penta`); `[SNIPER]` shifted to `7..8`; `9..19` unchanged. `Quantum Neon v1.24.ex5` archived in `ea/QuantumNeon/versions/`. Zero alpha or magic-number (`+0..+95`) changes (`HolidayGuard=OFF` reproduces `v1.24` `+$70,540.47` to the exact cent).
2. **Algorithmic All-Year `HolidayGuard.mqh` (`2020..2099`, O(1) UTC-day cache, 100% Python + MQL5 parity across `5,478/5,478` days `2021..2035`):** Combines dynamic broker `SymbolInfoSessionTrade()` with algorithmic US/CME early-close & dead-liquidity schedules + automatic 24/7 Crypto exemption (`QN_IsCrypto247()`).
3. **Crypto Spread Patch (`SniperConvexEngine.mqh`):** Keeps exact `0.0006` on XAUUSD/Metals/FX/Indices (`0%` change on Gold) while relaxing 24/7 Crypto to `0.0025` (`ETHUSD` Q4 2026 MT5 probe: `63` trades, `PF 2.05`, `+14.8%`, `Crit=0`, `holBlkDays=0`).
4. **FTMO `$100,000` Shootout & 2 Streamlined Presets (`ea/QuantumNeon/presets/`):**
   - **`QuantumNeon_Personal_MaxProfit.set`**: `Enum 0 (Apex Hybrid)`, `Risk 1.0%`, `Cap OFF`, `HolidayGuard=true`, `WeekendClose=false`.
   - **`QuantumNeon_Prop_FTMO.set`**: **`Enum 1 (Flagship Penta)` @ `Risk 0.30%`, `Cap 3.0R`, `DailyLoss 3.5%`, `MaxDD 7.5%`, `NewsFilter=true`, `HolidayGuard=true`, `WeekendClose=true`** — selected over `Apex Hybrid (0)` for FTMO `$100K` by 10,000-path MC (`RawD5=0.00%`, `RawT10=0.01%` Base / `0.14%` Stress `2x`, `DD99=6.89%` / `9.09%`, `P1+2=86.0%`) and MT5 `Model=4` `$100K` (`+$46,940 / +46.9%` `100ms`, `PF 2.83`, `EqDD 2.63%`, `WDay 1.55%`, `+$53,049 / +53.0%` `Random`, `0.0%` MinLot, **`Wknd=0`, `HolH=0`, `HolTr=0`, `Crit=0`**).
5. **`OnTick()` Latency Benchmark (`v125_bench_latency.txt`):** Q1 2026 `XAUUSD+` real ticks (`~46.85M` ticks, `HolidayGuard=true`, `WeekendClose=true`) — `Apex Hybrid [0]`: **`0.377 µs/tick`** (`p50=0, p95=1, p99=2 µs`); `Flagship Penta [1]`: **`0.286 µs/tick`** (`p50=0, p95=1, p99=1 µs`), well below `< 0.5 µs/tick`.

---

## 7. FTMO 2-Stage Operational Upgrade — `Quantum Neon v1.26` (Zero Alpha Change)

Separating FTMO `$100,000` into Stage 1 (FastPass Challenge/Verification) and Stage 2 (Funded Safe `<1%` Trade Idea) with 23 inputs and **3 streamlined UTF-16LE presets** (`ea/QuantumNeon/versions/Quantum Neon v1.25.ex5` archived):
1. **Hard Same-Direction Trade-Idea Risk Guard (`InpMaxSameDirRiskPct`, `Exec.mqh`):** Default `0.0` (100.00% cent-for-cent non-regression on `Personal_MaxProfit`: `+$61,616.71` @ `100ms`, `PF 2.23`, `1,150` trades). When `> 0.0` (e.g. `0.85%`), enforces `Open (non-BE+) + Pending + Async in-flight <= 0.85%` across all Market/Stop/Limit/Async entry paths + periodic/fill-triggered pending trim.
2. **Stage 1 — `QuantumNeon_FTMO_Challenge_FastPass.set` (`Apex Hybrid [0]`, `Risk 0.50%`, `Cap 5.0R`, `Daily 3.8%`, `MaxDD 8.0%`, `News=ON`, `Hol=ON`, `Wknd=OFF`):** 6Y 10k-path MC `RawD5=0.00%` (Base & Stress 2x), `P1 Med=45d` (`p75=75d`), `P2 Med=23d`, `P1+2=89.4%` Base / `74.8%` Stress 2x (`Att=1.12`). MT5 2026 `$100K`: passes **P1 in `10` trading days (`17` cal days)** and **P2 in `4` trading days (`5` cal days)**, `+$189,748 (+189.8%)` `100ms` / `+$177,409 (+177.4%)` `Random`, `PeakReq/Day = 261 << 2000`, `MaxSimulOrd = 34 << 200`, `Crit=0`.
3. **Stage 2 — `QuantumNeon_FTMO_Funded_Safe1Pct.set` (`Flagship Penta [1]`, `Risk 0.30%`, `Cap 3.0R`, `MaxSameDir=0.85%`, `Daily 3.5%`, `MaxDD 7.5%`, `News=ON`, `Hol=ON`, `Wknd=ON`):** 6Y 10k-path MC `RawD5=0.00%`, `RawT10=0.01%` Base / `0.13%` Stress 2x, `DD99=6.65%` / `8.85%`, `PosMo=75.0%`. MT5 2026 `$100K`: `+$18,005 (+18.0%)` `100ms` (`PF 3.85`, `EqDD 2.02%`, `WDay 0.78%`) / `+$16,285 (+16.3%)` `Random` (`PF 2.94`, `EqDD 2.69%`), **`OpenSD = 0.93% (< 1.0%)`**, **`CmtSD = 0.93% (< 1.0%)`**, **`PeakReq/Day = 85 << 2000`**, **`MaxSimulOrd = 8 << 200`**, **`Wknd=0`, `HolH=0`, `Crit=0`**.
4. **`OnTick()` Latency (`v126_bench_latency.txt`):** Q1 2026 `46.85M` ticks — `Apex Hybrid Personal`: **`0.403 µs/tick`**; `FTMO Funded Safe1Pct (SameDir=0.85%)`: **`0.305 µs/tick`** (`< 0.45 µs/tick`).
