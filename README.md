# Trade-Forge — Quantum Neon v1.26 EA & Real-Tick Command Center

**Production MetaTrader 5 Multi-Strategy / Multi-Asset & Sniper Convex Expert Advisor (`Quantum Neon v1.26`), 16-Market Real-Tick Quant Lab (`2021–2026`), Algorithmic All-Year `HolidayGuard`, Hard `<1%` Trade-Idea Risk Guard (`InpMaxSameDirRiskPct`), Apples-to-Apples MT5 `Model=4` Benchmark Suite, and Interactive Web EA Command Center.**

[![MetaTrader 5](https://img.shields.io/badge/MetaTrader_5-Quantum_Neon_v1.26-D9A441?style=flat-square)](QUANTUM_NEON.md)
[![Strategies](https://img.shields.io/badge/Strategies-20_in_6_Groups_(Enum_0..19)-10B981?style=flat-square)](QUANTUM_NEON.md)
[![MT5 Benchmark](https://img.shields.io/badge/MT5_Model%3D4-FTMO_2--Stage_%24100K-38BDF8?style=flat-square)](research/lab/phase10/results/v126_ftmo_2stage_research.txt)
[![React + Vite](https://img.shields.io/badge/Web_Simulator-React_19_+_Lightweight_Charts_v5-2962FF?style=flat-square)](src/)

Trade-Forge unifies three tightly coupled layers into a single repository:

1. **Production MQL5 Expert Advisor (`ea/QuantumNeon/`):** `Quantum Neon v1.26` — 20 curated strategies organized into **6 transparent operating groups** (`[HYBRID]`, `[FLAGSHIP]`, `[SNIPER]`, `[ATR-ADAPT]`, `[SWING / MULTI]`, `[LEGACY / SCALP!]`, `ENUM_QN_STRATEGY 0..19`), default = **`[HYBRID] Apex Hybrid (Enum 0)`**, 23 commercial inputs, **Algorithmic All-Year `HolidayGuard.mqh` (`2020..2099`, zero year hardcoding, O(1) UTC-day cache, 24/7 Crypto exemption)**, **Hard Same-Direction Trade-Idea Risk Guard (`InpMaxSameDirRiskPct`)**, **3 streamlined audited UTF-16LE presets** (`Personal MaxProfit` + `FTMO Challenge FastPass` + `FTMO Funded Safe <1%`), Single-Pass `OnTick()` (`0.305–0.403 µs/tick`), FTMO CE(S)T Guard + Weekend Close (`WeekendsHeld=0`, `HolidayHeld=0`), Native MT5 Economic Calendar NewsFilter, and Global BE+-aware `PortfolioRiskCap`. (`Quantum Neon v1.25.ex5` & `v1.24.ex5` are preserved in `ea/QuantumNeon/versions/`.)
2. **16-Market Real-Tick Quantitative Lab (`research/lab/`):** Exness real-tick database (`2021–2026`) across Metals (`XAUUSD`, `XAGUSD`), Indices (`USTEC`, `US500`, `US30`, `DE30`), Forex (`EURUSD`, `GBPUSD`, `USDJPY`, `GBPJPY`, `EURJPY`, `AUDUSD`, `USDCAD`, `DXY`), and Crypto (`BTCUSD`, `ETHUSD`), driven by a Numba tick-exact simulator (`p9lib.py`, `qn_v124_engine_lab.py`, `qn_web_bridge.py`).
3. **Web EA Command Center & Visual Simulator (`server.ts` + `src/`):** Interactive Lightweight Charts v5 terminal to inspect how Quantum Neon v1.26 enters, places Initial SL, locks BE/Chandelier trails, and exits trade-by-trade across 16 real-tick markets — plus a 6-group **20-Strategy Fair Benchmark Matrix**, 3-preset UTF-16LE manager, and 60-document Knowledge Codex.

> **Important Scope Notice (Web Simulator vs MetaTrader 5):** The web Command Center runs on real 2021–2026 Exness tick data to visualize EA logic, trade flow, and cross-asset behavior cleanly in a browser. It does **not** replace MetaTrader 5. Always use **MT5 Strategy Tester (`Model=4` — Every tick based on real ticks)** as the authoritative production benchmark for broker fills, margin, and final lot sizing.

---

![Quantum Neon v1.26 EA Command Center & Trade Replay](docs/screenshots/01-ea-terminal-replay.png)

---

## Quantum Neon v1.26 Fair Benchmark Highlights (`QUANTUM_NEON.md`)

All 20 strategies were audited head-to-head on **MT5 Strategy Tester `Model=4` Real Ticks (`2026`, `$10,000` & FTMO `$100,000`, `0 CritErrors`)** and **6-Year Exness Real Ticks (`2021–2026`)**. Full audit reports: [`v124_fair_benchmark.md`](research/lab/phase9/results/v124_fair_benchmark.md) & [`v126_ftmo_2stage_research.txt`](research/lab/phase10/results/v126_ftmo_2stage_research.txt).

| Group | Curated Strategies (`v1.26` Enum) | 6-Year Base `1.0×` (`Cap OFF`) | Stress `2.0×` | MT5 `Model=4` 2026 (`Risk 1.0%, Cap OFF, 100ms`) | Fixed `0.10` (`100ms`) | PF Ret% (`10→Rnd`) |
|---|---|---|---|---|---|---:|
| **`[HYBRID]`** | **`0` Apex Hybrid *(default)*** | **`+930.5R`** · `Cal 4.88` · `Stag 130d` · **6/6** | **`+712.3R`** · **`Cal 3.31`** · **6/6** | **`+$70,540 (+705.4%)`** *(Hol=ON `+$61,617`, `EqDD 9.10%`)* | **`+$61,064`** | **89%** |
| **`[FLAGSHIP]`** | **`1` Flagship Penta** *(FTMO `$100K` King)* | `+619.4R` · `Cal 4.16` · `PosM 76.4%` · **6/6** | `+453.3R` · `Cal 2.26` · **6/6** | `+$45,242 (+452.4%)` *(FTMO `$100K`: `+$46,940`, `EqDD 2.63%`, `Wknd=0`)* | `+$54,224` | 82% |
| **`[FLAGSHIP]`** | `2` Flagship Trio | `+445.1R` · **`Cal 5.17`** · `DD 14.4R` · **6/6** | `+344.9R` · `Cal 2.61` · **6/6** | `+$24,530 (+245.3%)` · **`EqDD 8.31%`** · `PF 3.38` | `+$40,456` | 80% |
| **`[SNIPER]`** | `7` Sniper Convex Penta (`All-5`) | **`+1,397.4R`** · `R:R 2.94×` · `5/6` | `+1,186.2R` · `PF 1.35` | `+$69,042 (+690.4%)` · `EqDD 42.34%` · `PF 1.47` | `+$36,644` | **101%** |
| **`[SNIPER]`** | `8` Sniper Convex Trio (`S1+S3+S5`) | `+622.2R` · `PF 1.44` · `Cal 1.60` · **6/6** | `+518.0R` · `PF 1.35` · **6/6** | `+$12,270 (+122.7%)` · `NAS100 +104.5%` · `ETHUSD Q4 +14.8%` | `+$13,464` | **100%** |
| **`[SWING/MULTI]`** | `11` Iron Stops · `14` BTC H4 CTA | `11`: `+172.7R` (`3.39×`) · `14`: `+28.3R` (**6/6**) | **6/6** (`11` & `14`) | `11`: `+$2,523` (`PF 1.52`) · `14`: `+$528` (`BTCUSD`) | `+$6,967` / `+$1,907` | **95–101%** |

---

## Visual Tour

### 1. 20-Strategy Fair Benchmark & 6-Year Matrix (`Enum 0..19`)
Switch seamlessly between **MT5 Fair 2026 (`Fixed 0.10` / `Risk 1.0%` × `Cap OFF` / `Cap 6.0R` × `10ms` / `100ms` / `Random`)**, **Python Base `1.0×` (6Y)**, and **Python Stress `2.0×` (6Y)** across all 6 operating groups.

![20-Strategy Fair Matrix](docs/screenshots/03-20-strategy-matrix.png)

### 2. Production UTF-16LE Presets Manager & MT5 Checklist
Inspect all 23 inputs of the 3 streamlined audited `.set` files (`Personal MaxProfit` + `FTMO Challenge FastPass` + `FTMO Funded Safe <1%`) directly from `ea/QuantumNeon/presets/`, download exact UTF-16LE (BOM + CRLF) files for MT5, or simulate any preset directly in the terminal.

![Presets Manager & MT5 Checklist](docs/screenshots/04-presets-mt5.png)

### 3. Sniper Convex Trade Zones & Multi-Asset Real-Tick Replay

| Sniper Convex High-R:R Trade Zones | Multi-Asset Real-Tick Replay (`BTCUSD` · `H4 Donchian CTA`) |
| :---: | :---: |
| ![Sniper Convex Trade Zones](docs/screenshots/02-sniper-convex-zones.png) | ![Multi-Asset BTCUSD Replay](docs/screenshots/05-multi-asset-btc.png) |

---

## Quick Start

### Prerequisites
- **Node.js `v18+`** (LTS `v20` or `v22` recommended)
- **Python `3.10+`** with `numpy`, `pyarrow`, `numba`, `matplotlib`
- **MetaTrader 5** (Windows, required only for compiling `.mq5` and running authoritative `Model=4` backtests)

### Option A: Windows One-Click Launch (`run.bat`)
Double-click `run.bat` in the repository root. It checks Node.js, Python, `node_modules`, and the real-tick catalog, then launches the Command Center on `http://localhost:3000`.

### Option B: Manual CLI Launch
```bash
# 1. Install Node dependencies
npm install --legacy-peer-deps

# 2. (Optional) Rebuild the 20-strategy 6-year real-tick catalog & trade cache
python research/lab/phase9/scripts/qn_v124_engine_lab.py

# 3. Start the Quantum Neon Web Command Center (Express API + Persistent Python Worker + Vite)
npm run dev
```
Open **`http://localhost:3000`** in your browser.

### Option C: Build MT5 Expert Advisor (Windows + MT5)
```bash
python ea/QuantumNeon/build.py
```
Compiles `Quantum Neon v1.26.mq5` via MetaEditor64 CLI (`0 errors / 0 warnings`), deploys `Quantum Neon v1.26.ex5` to the repo, `ea/QuantumNeon/versions/`, and MT5 `MQL5/Experts/`, prunes stale presets, and syncs the 3 audited `.set` presets to MT5 `MQL5/Presets/` and `MQL5/Profiles/Tester/`.

---

## REST API Summary (`server.ts`)

| Endpoint | Description |
|---|---|
| `GET /api/health` | Worker readiness, engine version (`v1.26`), 16 markets & 20 strategies count |
| `GET /api/market/instruments` | All 16 local real-tick Exness markets (`metals`, `indices`, `forex`, `crypto`) |
| `GET /api/market/ohlcv` | Fast local real-tick OHLCV (`1m, 5m, 15m, 30m, 1h, 4h, 1d`) from cached Parquet |
| `GET /api/ea/strategies` | Complete 20-strategy 6-group catalog (`Enum 0..19`) with 6Y Base/Stress + full MT5 Fair 2026 matrix |
| `POST /api/ea/backtest` | Real-tick backtest & trade ledger (cached exact ledgers + on-demand cross-asset Numba sims for portable engines) |
| `GET /api/ea/presets` | Live-parsed UTF-16LE `.set` presets from `ea/QuantumNeon/presets/` |
| `GET /api/ea/presets/:filename/download` | Raw binary `.set` download preserving exact UTF-16LE BOM + CRLF bytes |
| `GET /api/knowledge/files` & `/file/:name` | 60-document Knowledge Codex archive |

---

## Risk Disclaimer

Trade-Forge and Quantum Neon v1.26 are provided for quantitative research, systematic evaluation, and educational purposes. Historical backtests (both Python real-tick simulations and MetaTrader 5 `Model=4` tests) do not guarantee future performance. Always apply strict risk management and validate on a demo account before live trading.
