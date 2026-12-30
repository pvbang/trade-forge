# Trade-Forge — Quantum Neon v1.23 EA & Real-Tick Command Center

**Production MetaTrader 5 Multi-Strategy / Multi-Asset & Sniper Convex Expert Advisor (`Quantum Neon v1.23`), 16-Market Real-Tick Quant Lab (`2021–2026`), and Interactive Web EA Command Center & Visual Simulator.**

[![MetaTrader 5](https://img.shields.io/badge/MetaTrader_5-Quantum_Neon_v1.23-D9A441?style=flat-square)](QUANTUM_NEON.md)
[![Strategies](https://img.shields.io/badge/Strategies-20_Active_(Enum_0..19)-10B981?style=flat-square)](QUANTUM_NEON.md)
[![Real-Tick Data](https://img.shields.io/badge/Real--Tick_Lab-16_Markets_(2021--2026)-38BDF8?style=flat-square)](research/lab/)
[![React + Vite](https://img.shields.io/badge/Web_Simulator-React_19_+_Lightweight_Charts_v5-2962FF?style=flat-square)](src/)
[![Audit](https://img.shields.io/badge/Independent_Audit-0_CRIT_0_HIGH_0_MED_0_LOW-10B981?style=flat-square)](QUANTUM_NEON.md)

Trade-Forge unifies three tightly coupled layers into a single repository:

1. **Production MQL5 Expert Advisor (`ea/QuantumNeon/`):** `Quantum Neon v1.23` — 20 curated strategies (`ENUM_QN_STRATEGY 0..19`), 21 commercial inputs, 6 audited UTF-16LE presets (`ea/QuantumNeon/presets/`), Single-Pass `OnTick()` (`0.199–0.307 µs/tick`), FTMO CE(S)T Guard + Weekend Close, Native MT5 Economic Calendar NewsFilter, and Global BE+-aware `PortfolioRiskCap`.
2. **16-Market Real-Tick Quantitative Lab (`research/lab/`):** Exness real-tick database (`2021–2026`) across Metals (`XAUUSD`, `XAGUSD`), Indices (`USTEC`, `US500`, `US30`, `DE30`), Forex (`EURUSD`, `GBPUSD`, `USDJPY`, `GBPJPY`, `EURJPY`, `AUDUSD`, `USDCAD`, `DXY`), and Crypto (`BTCUSD`, `ETHUSD`), driven by a Numba tick-exact simulator (`p9lib.py`, `qn_v123_engine_lab.py`, `qn_web_bridge.py`).
3. **Web EA Command Center & Visual Simulator (`server.ts` + `src/`):** Interactive Lightweight Charts v5 terminal to inspect how Quantum Neon v1.23 enters, places Initial SL, locks BE/Chandelier trails, and exits trade-by-trade across 16 real-tick markets — plus a 20-strategy 6-year comparison matrix, UTF-16LE preset manager, and 60-document Knowledge Codex.

> **Important Scope Notice (Web Simulator vs MetaTrader 5):** The web Command Center runs on real 2021–2026 Exness tick data to visualize EA logic, trade flow, and cross-asset behavior cleanly in a browser. It does **not** replace MetaTrader 5. Always use **MT5 Strategy Tester (`Model=4` — Every tick based on real ticks)** as the authoritative production benchmark for broker fills, margin, and final lot sizing.

---

![Quantum Neon v1.23 EA Command Center & Trade Replay](docs/screenshots/01-ea-terminal-replay.png)

---

## Visual Tour

### 1. Sniper Convex High-R:R Trade Zones & Forensic Inspector
Inspect exact Entry spine, Initial Stop-Loss risk box, Realized Exit / Profit box, diagonal Entry→Exit path, MFE/MAE excursion meter, and side-by-side **MT5 `Model=4` 2026 Benchmark** reference.

![Sniper Convex Penta Trade Zones](docs/screenshots/02-sniper-convex-zones.png)

### 2. 20-Strategy × 6-Year Real-Tick Comparison Matrix (`Enum 0..19`)
Compare every active Quantum Neon v1.23 strategy year-by-year (`2021–2026`) across **Base `1.0×`**, **Stress `2.0×`**, and **MT5 `Model=4` 2026 Verified**, with sortable metrics, group filters (`A–D`), and one-click **Replay** on chart.

![20-Strategy 6-Year Matrix](docs/screenshots/03-20-strategy-matrix.png)

### 3. Production UTF-16LE Presets Manager & MT5 Checklist
Inspect all 21 inputs of the 6 audited `.set` files directly from `ea/QuantumNeon/presets/`, download exact UTF-16LE (BOM + CRLF) files for MT5, or simulate any preset directly in the terminal.

![Presets Manager & MT5 Checklist](docs/screenshots/04-presets-mt5.png)

### 4. Multi-Asset Real-Tick Simulation & Light Mode Parity
Switch seamlessly across all 16 local real-tick markets (Metals, Indices, Forex, Crypto) and toggle between Dark and Light terminal themes.

| Multi-Asset Real-Tick Replay (`BTCUSD` · `H4 Donchian CTA`) | Light Mode Terminal Parity |
| :---: | :---: |
| ![Multi-Asset BTCUSD Replay](docs/screenshots/05-multi-asset-btc.png) | ![Light Mode Terminal](docs/screenshots/06-light-mode-terminal.png) |

---

## Quantum Neon v1.23 Highlights (`QUANTUM_NEON.md`)

Full specification, all 20 strategies (`Enum 0..19`), 6-year Base `1.0×` & Stress `2.0×` tables, MT5 `Model=4` 2026 verification logs, and VPS hardening details live in **[`QUANTUM_NEON.md`](QUANTUM_NEON.md)**.

| Group | Flagship Strategies | 6-Year Base `1.0×` (2021–2026) | Stress `2.0×` | MT5 `Model=4` 2026 (`$10k`) |
|---|---|---|---|---|
| **A · Flagship** | `0` **Flagship Penta *(default)*** | `+619.4R` · `PF 1.96` · `WR 84.3%` · **6/6 yrs** | `+453.3R` · **6/6 yrs** | **`+$45,242 (+452.4%)`** · `EqDD 9.60%` (`FTMO 0.3%`: `+37.1% / EqDD 2.55%`) |
| **A · Flagship** | `1` **Flagship Trio** | `+227.4R` · `PF 1.78` · `DD 11.3R` · **6/6 yrs** | `+165.0R` · **6/6 yrs** | `+$17,072 (+170.7%)` · `PF 3.41` · `EqDD 6.00%` |
| **B · High-RR** | `13` **Iron Stops** | `+172.7R` · `R:R 3.39×` · `PF 1.65` · **6/6 yrs** | `+141.8R` · **6/6 yrs** | `+$2,432 (+24.3%)` · `PF 1.51` · `EqDD 7.95%` |
| **C · Multi-Asset** | `14` `USTEC RSI(2)` · `15` `BTC H4 CTA` · `16` `D1 CTA` | `|ρ| < 0.03` vs XAU Trio · `BTC H4 CTA` **6/6 yrs** | **6/6 yrs** (`BTC H4 CTA`) | Verified on `NAS100` & `BTCUSD` (`0 CritErrors`) |
| **D · Sniper Convex** | `17` **Sniper Convex Trio** (`S1+S3+S5`) | `+596.8R` · `PF 1.43` · `Calmar 1.69` · **6/6 yrs** | `+495.2R` · **6/6 yrs** | **`+$12,278 (+122.8%)`** · `PF 1.70` · `EqDD 18.8%` (`FTMO 0.25%`: `EqDD 4.86%`) |
| **D · Sniper Convex** | `18` **Sniper Convex Penta** (`All-5`) | **`+1,307.0R`** · `2.1/day` · `R:R 3.04×` · `MaxW 16.5R` | `+1,109.4R` · `PF 1.34` | **`+$19,845 (+198.5%)`** @ `0.5%` · **`+$68,125 (+681.3%)`** @ `1.0%` |
| **D · Sniper Convex** | `19` **Apex Hybrid** (`Penta + 0.5× SC Trio`) | `+640.8R` · `PF 1.54` · `Calmar 2.88` · **6/6 yrs** | `+459.1R` · **6/6 yrs** | **`+$14,431 (+144.3%)`** · `PF 2.46` · **`EqDD 4.19%`** |

> *Why Pine Script indicators were retired:* All 14 legacy built-in Pine Script indicators were empirically tested on 2021–2026 Exness real ticks (`H1` & `M15`, Base `1.0×` & Stress `2.0×`) before removal (`research/lab/phase9/results/p9_forensic_and_pine_audit.txt`). **`0 / 28`** passed the robustness gate (`IS>20R, OOS>10R, S2x PF>=1.25, >=5/6 yrs`), confirming that retiring the Pine runtime in favor of Quantum Neon's verified real-tick engines is the right architectural decision.

---

## Quick Start

### Prerequisites
- **Node.js `v18+`** (LTS `v20` or `v22` recommended)
- **Python `3.10+`** with `numpy`, `pyarrow`, `numba` (used by `qn_web_bridge.py` for 16-market real-tick data & simulations)
- **MetaTrader 5** (Windows, required only for compiling `.mq5` and running authoritative `Model=4` backtests)

### Option A: Windows One-Click Launch (`run.bat`)
Double-click `run.bat` in the repository root. It checks Node.js, Python, `node_modules`, and the real-tick catalog, then launches the Command Center on `http://localhost:3000`.

### Option B: Manual CLI Launch
```bash
# 1. Install Node dependencies
npm install --legacy-peer-deps

# 2. (Optional) Rebuild the 20-strategy 6-year real-tick catalog & trade cache
python research/lab/phase9/scripts/qn_v123_engine_lab.py

# 3. Start the Quantum Neon Web Command Center (Express API + Persistent Python Worker + Vite)
npm run dev
```
Open **`http://localhost:3000`** in your browser.

### Option C: Build MT5 Expert Advisor (Windows + MT5)
```bash
python ea/QuantumNeon/build.py
```
Compiles `Quantum Neon v1.23.mq5` via MetaEditor64 CLI (`0 errors / 0 warnings`) and syncs `Quantum Neon v1.23.ex5` to the repo, `ea/QuantumNeon/versions/`, and MT5 `MQL5/Experts/`.

---

## REST API Summary (`server.ts`)

| Endpoint | Description |
|---|---|
| `GET /api/health` | Worker readiness, engine version (`v1.23`), 16 markets & 20 strategies count |
| `GET /api/market/instruments` | All 16 local real-tick Exness markets (`metals`, `indices`, `forex`, `crypto`) with coverage metadata |
| `GET /api/market/ohlcv` | Fast local real-tick OHLCV (`1m, 5m, 15m, 30m, 1h, 4h, 1d`) from cached Parquet via persistent Python worker |
| `GET /api/ea/strategies` | Complete 20-strategy catalog (`Enum 0..19`) with 6-year Base `1.0×`, Stress `2.0×`, and MT5 `Model=4` 2026 benchmarks |
| `POST /api/ea/backtest` | Real-tick backtest & trade ledger (`strategyId`, `symbol`, `costMult`, `fromYear..toYear`, `deposit`, `riskPct`, `compounding`) — serves precomputed ledgers instantly or runs live cross-asset Numba real-tick simulation for portable engines (`Enum 12..18`) |
| `GET /api/ea/presets` | Live-parsed UTF-16LE `.set` presets from `ea/QuantumNeon/presets/` |
| `GET /api/ea/presets/:filename/download` | Raw binary `.set` download preserving exact UTF-16LE BOM + CRLF bytes |
| `GET /api/knowledge/files` & `/file/:name` | 60-document Knowledge Codex archive |

---

## Project Structure

```text
trade-forge/
├── QUANTUM_NEON.md                     # Clean v1.23 EA spec + 20-strategy × 6-year real-tick tables
├── README.md                           # Project overview & quick start
├── run.bat                             # Windows one-click launcher
├── server.ts                           # Express API + persistent Python real-tick bridge + Vite middleware
├── ea/QuantumNeon/                     # Production MQL5 EA source (v1.23), modular engines, presets/ & build.py
│   └── presets/                        # 6 audited UTF-16LE MT5 production presets
├── research/lab/                       # 16-market Exness real-tick data (2021–2026) & Phase 2–9 quant lab
│   └── phase9/scripts/
│       ├── qn_v123_engine_lab.py       # Single-source 20-strategy × 6-year matrix & catalog builder
│       └── qn_web_bridge.py            # Persistent JSON-lines real-tick worker for server.ts
├── src/                                # React 19 + Lightweight Charts v5 Web Command Center
│   ├── App.tsx                         # Top command bar & 4-workspace router
│   ├── types/trading.ts                # Shared domain TypeScript interfaces
│   ├── data/knowledgeCodex.ts          # Structured trading knowledge curriculum
│   └── components/
│       ├── EaTerminalView.tsx          # Main Terminal, controls, forensic inspector, equity & trade ledger
│       ├── EaChartCanvas.tsx           # Lightweight Charts v5 canvas, v5 markers & Trade Playback Ribbon
│       ├── EaTradeZonesPrimitive.ts    # 60fps canvas primitive for Entry / SL / Exit / Execution Path zones
│       ├── StrategyMatrixView.tsx      # 20-Strategy × 6-Year Base / Stress 2× / MT5 2026 matrix
│       ├── PresetsManagerView.tsx      # UTF-16LE preset inspector, downloader & MT5 Model=4 checklist
│       ├── SymbolSearchModal.tsx       # 16-market real-tick selector
│       └── KnowledgeCodexView.tsx      # 60-document trading research archive reader
├── knowledge_base/                     # 55 curated trading research Markdown files
└── docs/screenshots/                   # Verified Web Command Center screenshots
```

---

## Risk Disclaimer

Trade-Forge and Quantum Neon v1.23 are provided for quantitative research, systematic evaluation, and educational purposes. Historical backtests (both Python real-tick simulations and MetaTrader 5 `Model=4` tests) do not guarantee future performance. Always apply strict risk management and validate on a demo account before live trading.
