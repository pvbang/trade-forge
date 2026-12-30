# AurumQuant

**Open-Source Institutional Trading Terminal, Native Pine Script v5/v6 Runtime, Quantitative Backtester & Structured Knowledge Codex.**

[![TypeScript](https://img.shields.io/badge/TypeScript-5.x%2F7.x-3178C6?style=flat-square&logo=typescript&logoColor=white)](https://www.typescriptlang.org/)
[![React](https://img.shields.io/badge/React-19-61DAFB?style=flat-square&logo=react&logoColor=black)](https://react.dev/)
[![Vite](https://img.shields.io/badge/Vite-8-646CFF?style=flat-square&logo=vite&logoColor=white)](https://vite.dev/)
[![Lightweight Charts](https://img.shields.io/badge/Lightweight_Charts-v5-2962FF?style=flat-square)](https://tradingview.github.io/lightweight-charts/)
[![Pine Script](https://img.shields.io/badge/Pine_Script-v5_%2F_v6-E5A93B?style=flat-square)](docs/INDICATORS_AND_PINE_RUNTIME.md)
[![Zero API Keys Required](https://img.shields.io/badge/Market_Feeds-Zero_Key_Live-10B981?style=flat-square)](docs/ARCHITECTURE.md)

AurumQuant combines a **TradingView-grade interactive charting workspace**, **dual open-source Pine Script v5/v6 execution engines** (`@nullarch/resin` and `pinets`), **unlimited simultaneous indicator stacking**, **non-repainting quantitative backtesting**, a **1,000-signal TP/SL Pip Audit Dashboard**, and an **11-module institutional Trading Knowledge Codex** distilled from 60 primary market research sources.

> **Zero-config live market feeds:** Spot Gold (`XAUUSD`), Silver (`XAGUSD`), 8 Forex Majors/Crosses, and Crypto (`BTCUSD`, `ETHUSD`) stream out of the box using live Swissquote BBO, Binance 24/7 Klines, and Yahoo Finance deep history — **no API keys required**.

---

![AurumQuant Live Trading Terminal](docs/screenshots/01-live-terminal.png)

---

## Table of Contents

- [Key Capabilities](#key-capabilities)
- [Visual Tour & Features](#visual-tour--features)
- [Quick Start](#quick-start)
  - [Option A: Windows One-Click Launch (`run.bat`)](#option-a-windows-one-click-launch-runbat)
  - [Option B: Manual CLI Launch (Windows / macOS / Linux)](#option-b-manual-cli-launch-windows--macos--linux)
  - [Option C: Production Build](#option-c-production-build)
- [Built-In Elite Pine Script v5 Indicators](#built-in-elite-pine-script-v5-indicators)
- [Supported Markets & Timeframes](#supported-markets--timeframes)
- [Project Structure](#project-structure)
- [Documentation](#documentation)
- [License & Disclaimer](#license--disclaimer)

---

## Key Capabilities

- **Interactive TradingView-Grade Terminal (`Lightweight Charts v5`)**
  - Candles, Hollow Candles, Heikin Ashi, Line, and Area chart modes with linear/log scales, resizable viewport height, horizontal SNR drawing tools, and light/dark theme parity.
  - Deep historical scroll-back up to **40,000 candles** (2,000 bars per paginated chunk) with spike-guarded live 5-second BBO tick updates.
  - Real-time **Multi-Timeframe (MTF) Confluence Matrix** (`M5 · M15 · H1 · H4 · D1`) synced directly above the chart canvas.
- **Dual Native Open-Source Pine Script v5/v6 Runtime**
  - Switch live between **Resin (`@nullarch/resin`)** and **PineTS (`pinets`)** with compiled-program caching (~1–3 ms replay steps) and an automatic TradingView `strategy(...)` / `//@version=6` compatibility shim.
  - **Unlimited indicator stacking** across main-chart overlays and lower oscillator panes — no artificial 2-indicator ceiling.
  - Automatic live extraction of `input.int`, `input.float`, and `input.bool` parameters into a TradingView-style Settings modal with instant hot re-execution.
- **Adaptive MTF Structural TP/SL & Universal 6-Lens Certainty (%)**
  - Strictly causal (100% non-repainting) Entry, Structural Stop-Loss, and Liquidity Take-Profit trade zones drawn directly on the chart with transparent reasoning for every level.
  - Every signal is scored across **6 independent institutional lenses** (HTF Structure, Valuation/POI, Liquidity Sweep, VSA Order Flow, Wave Physics/Compression, and Clean Path / R:R).
- **Non-Repainting Backtesting & Zero-Lookahead Bar Replay**
  - Next-bar-open execution simulator with spread/slippage modeling (`0.04R`), conservative intra-bar SL-before-TP tie-breaking, cumulative R-equity/drawdown curves, and clickable trade inspection directly on the chart.
  - **Bar Replay** cuts the time series strictly at the selected historical candle (`bars.slice(0, replayIndex + 1)`) so indicators cannot peek into future bars.
- **TP/SL 1,000-Signal Deep Pip Analytics Dashboard**
  - Server-side multi-thousand-candle scanner (up to **68,000 historical candles** per instrument) evaluating up to **1,000 recent signals** across Single Pair, Multi-Timeframe (`5M · 15M · 30M · 1H`), or All 12 Instruments.
  - Tracks Net Pips, Win Rate, Profit Factor, Max Pip Drawdown, Long vs. Short attribution, 100-trade stability clusters, searchable order audit table, one-click chart jump, and CSV export.
- **Pine Studio IDE**
  - Author, edit, compile, benchmark, import (`.pine`), export (`.pine`), and backtest custom Pine Script v5/v6 indicators side-by-side with a live Lightweight Charts preview.
- **Institutional Knowledge Codex**
  - 11 structured study modules and a full-text searchable archive of 55 curated trading research documents plus 5 institutional PDF references, deep-linked directly to executable Pine Script indicators.

---

## Visual Tour & Features

### 1. Signal Trade Zones, Plot Overlays & 6-Lens Certainty Breakdown
Inspect exact causal Entry, Structural Stop-Loss, and Liquidity Take-Profit zones alongside the 6-Lens certainty audit breakdown (`HTF Structure · Valuation · Liquidity Sweep · VSA Order Flow · Wave Physics · R:R Path`).

![Signal Trade Zones and 6-Lens Certainty](docs/screenshots/09-signal-zones-and-certainty.png)

### 2. Quantitative Strategy Tester & On-Chart Trade Overlays
Run non-repainting next-bar-open backtests in **Market Structure SL/TP** or **Fixed ATR / R:R** mode, visualize the R-multiple equity & drawdown curve, and click any trade in the ledger to inspect it on the chart.

![Quantitative Backtest Engine](docs/screenshots/02-backtest-overlay.png)

### 3. TP/SL 1,000-Signal Deep Pip Audit Dashboard
Audit up to **1,000 historical signals** across up to 68,000 candles with cumulative Pip equity curves, Long/Short breakdowns, 100-trade consistency heatmaps, and CSV export.

![TP/SL 1000 Deep Analytics Dashboard](docs/screenshots/03-tpsl-1000-dashboard.png)

### 4. Pine Studio IDE (Resin v5/v6 & PineTS)
Edit any built-in indicator or create/import custom `.pine` scripts with instant compilation timing, live plot telemetry, and integrated strategy testing.

![Pine Studio IDE](docs/screenshots/04-pine-studio-ide.png)

### 5. Live-Benchmarked Elite Indicators Hub
Compare all 12 built-in Pine Script v5 indicators evaluated live on the active market & timeframe (Win Rate, Profit Factor, Expectancy R, Net R, and execution latency in milliseconds).

![Elite Indicators Hub](docs/screenshots/05-indicators-hub.png)

### 6. Structured Trading Knowledge Codex
Study 11 progressive institutional modules and read all 55 bundled markdown archives with one-click **"Test Indicator on Chart"** deep links.

![Knowledge Codex](docs/screenshots/06-knowledge-codex.png)

### 7. Indicator Settings Modal & Light/Dark Theme Parity
Tune Pine `input.*` parameters, Adaptive MTF TP/SL buffers, and visual styles on the fly, with full crisp Light and Dark modes.

| Indicator Settings (`Inputs` · `TP/SL & R:R` · `Style`) | Light Theme Terminal |
| :---: | :---: |
| ![Indicator Settings Modal](docs/screenshots/07-indicator-settings-modal.png) | ![Light Mode Terminal](docs/screenshots/08-light-mode-terminal.png) |

---

## Quick Start

### Prerequisites

- **Node.js `v18+`** (Recommended: **Node.js `v20 LTS` or `v22 LTS`**) — [Download Node.js](https://nodejs.org/)
- **npm** (bundled with Node.js) or **Bun**

### Option A: Windows One-Click Launch (`run.bat`)

On Windows, simply **double-click `run.bat`** in the project root directory (or run `run.bat` from Command Prompt / PowerShell).

`run.bat` automatically:
1. Checks that Node.js `v18+` and `npm` are installed.
2. Verifies `node_modules` and core packages (`tsx`, `vite`, `express`, `lightweight-charts`, `@nullarch/resin`, `pinets`) — automatically running `npm install` if anything is missing.
3. Creates `.env` from `.env.example` if not yet present.
4. Verifies port `3000` availability, launches the AurumQuant server, and **opens `http://localhost:3000` automatically** in your default browser once ready.

### Option B: Manual CLI Launch (Windows / macOS / Linux)

```bash
# 1. Clone the repository
git clone https://github.com/<your-org>/aurumquant.git
cd aurumquant

# 2. Install dependencies
npm install

# 3. Start the full-stack terminal (Express API + Vite frontend on port 3000)
npm run dev
```

Open **`http://localhost:3000`** in your browser.

### Option C: Production Build

```bash
# 1. Build optimized static frontend bundle into dist/
npm run build

# 2. Start production server (serves dist/ + /api/* on port 3000)
NODE_ENV=production npx tsx server.ts
# Or on Node.js 22.6+ (native TypeScript execution):
NODE_ENV=production npm start
```

For custom ports, environment variables, and troubleshooting, see [`docs/GETTING_STARTED.md`](docs/GETTING_STARTED.md).

---

## Built-In Elite Pine Script v5 Indicators

All 12 indicators are written in pure Pine Script v5 inside `src/data/indicators.ts`, strictly non-repainting, and live-editable inside **Pine Studio**:

| # | Indicator | Short Name | Category | Pane | Ideal Timeframes |
| :-: | :--- | :--- | :--- | :---: | :--- |
| 1 | **Sovereign Macro Horizon Oracle — 6-Lens Long-Term Predictor** | `SMHO 6-Lens` | Quant Composite | Overlay | `M15 / M30 / H1 / H4 / D1` |
| 2 | **Apex Omni-Synthesis MTF — 4-Timeframe Directional Engine** | `OMNI MTF` | Quant Composite | Overlay | `M5 / M15 / M30 / H1 / H4 / D1` |
| 3 | **Trading Miền Trung — MSNR · OTE · Liquidity Pro** | `TMT MSNR PRO` | Liquidity & SMC | Overlay | `M5 / M15 / H1 / H4` |
| 4 | **Apex Liquidity Sweep & Reclaim** | `LIQ RECLAIM` | Liquidity & SMC | Overlay | `M5 / M15 / H1` |
| 5 | **Kinetic FVG + OTE Sniper** | `FVG + OTE` | ICT & FVG | Overlay | `M5 / M15 / M30` |
| 6 | **Order Flow Delta & Institutional Absorption** | `OF DELTA` | Order Flow | Oscillator | `M5 / M15 / H1` |
| 7 | **Gold PO3 Killzone & Tyler EMA Ribbon** | `GOLD PO3` | Session & Gold | Overlay | `M15 / M30 / H1` |
| 8 | **Regime-Adaptive Squeeze & RBS/SBR Matrix** | `SQUEEZE RBS` | Volatility & SNR | Overlay | `M15 / H1 / H4` |
| 9 | **Multi-Factor Alpha & Crowd Psychology Index** | `ALPHA INDEX` | Quant Composite | Oscillator | `M15 / H1 / H4 / D1` |
| 10 | **SMC METS — Inducement · Validated OB · MTF** | `SMC METS IDM` | Liquidity & SMC | Overlay | `M5 / M15 / H1` |
| 11 | **Heikin Ashi · CHoCH Fib 0.31 · Engulfing** | `HA FIB 0.31` | Volatility & SNR | Overlay | `M5 / M15 / H1` |
| 12 | **ICT Inverse FVG (IFVG) & Liquidity Raid** | `ICT IFVG RAID` | ICT & FVG | Overlay | `M5 / M15 / M30 / H1` |

See [`docs/INDICATORS_AND_PINE_RUNTIME.md`](docs/INDICATORS_AND_PINE_RUNTIME.md) for detailed strategy mechanics and custom Pine authoring rules.

---

## Supported Markets & Timeframes

- **Precious Metals:** `XAUUSD` (Spot Gold, 24/7 Swissquote-calibrated deep feed), `XAGUSD` (Spot Silver)
- **Forex Majors & Crosses:** `EURUSD`, `GBPUSD`, `USDJPY`, `AUDUSD`, `USDCAD`, `USDCHF`, `GBPJPY`, `EURJPY`
- **Crypto Spot:** `BTCUSD`, `ETHUSD`
- **Timeframes:** `1m`, `5m`, `15m`, `30m`, `1h`, `4h`, `1d`

---

## Project Structure

```text
aurumquant/
├── run.bat                           # Windows one-click dependency check & launcher
├── server.ts                         # Express API, market feed calibration, TP/SL 1000 scanner, Vite middleware
├── index.html                        # SPA entry point
├── package.json                      # Scripts & dependencies
├── vite.config.ts                    # Vite 8 + React 19 + Tailwind CSS v4 config
├── docs/                             # Technical documentation & UI screenshots
│   ├── GETTING_STARTED.md            # Installation, run.bat guide, deployment & troubleshooting
│   ├── ARCHITECTURE.md               # Data pipeline, Pine runtime, structural TP/SL & system design
│   ├── INDICATORS_AND_PINE_RUNTIME.md# Indicator catalog & Pine Script v5/v6 authoring guide
│   ├── BACKTESTING_AND_TPSL_ANALYTICS.md # Backtester, Bar Replay & 1,000-signal audit methodology
│   ├── API_REFERENCE.md              # REST API endpoints, schemas & curl examples
│   ├── CONTRIBUTING.md               # Contribution guide & coding standards
│   └── screenshots/                  # Verified UI screenshots
├── knowledge_base/                   # 55 curated institutional trading research Markdown files
└── src/
    ├── App.tsx                       # Main application layout, live polling, replay & terminal state
    ├── types/trading.ts              # Shared domain TypeScript interfaces
    ├── data/
    │   ├── indicators.ts             # 12 built-in Pine Script v5 strategies
    │   └── knowledgeCodex.ts         # 11 structured modules & 5 institutional PDF references
    ├── engine/
    │   ├── pineRuntime.ts            # Dual Resin v5/v6 + PineTS compiler, cache & signal extractor
    │   ├── pineParams.ts             # Live Pine input.* parser & code injector
    │   ├── structuralLevels.ts       # Causal Adaptive MTF TP/SL & 6-Lens certainty scorer
    │   ├── backtester.ts             # Non-repainting next-bar-open backtesting engine
    │   └── tpSlAnalytics.ts          # Pip-level 1,000-signal evaluator & statistical aggregator
    └── components/
        ├── LightweightChartCanvas.tsx# Multi-pane Lightweight Charts v5 canvas & drawing tools
        ├── SignalTradeZonesPrimitive.ts # Custom canvas primitive for Entry/TP/SL trade boxes
        ├── MtfConfluenceStrip.tsx    # Live M5–D1 directional confluence strip
        ├── BacktestPanel.tsx         # Strategy Tester metrics, equity chart & trade ledger
        ├── TpSlDashboardView.tsx     # TP/SL 1,000-signal audit dashboard & CSV exporter
        ├── PineStudioView.tsx        # Interactive Pine Script v5/v6 IDE & live preview
        ├── IndicatorsHubView.tsx     # Live-benchmarked indicator matrix
        ├── KnowledgeCodexView.tsx    # Curriculum reader & XSS-safe Markdown renderer
        ├── IndicatorSettingsModal.tsx# TradingView-style Inputs / TP-SL / Style modal
        ├── IndicatorsCatalogModal.tsx# Quick indicator search & stack manager
        └── SymbolSearchModal.tsx     # Instrument picker modal
```

---

## Documentation

| Guide | Description |
| :--- | :--- |
| [**Getting Started**](docs/GETTING_STARTED.md) | Step-by-step installation, `run.bat` walkthrough, environment setup, production deployment, and troubleshooting. |
| [**System Architecture**](docs/ARCHITECTURE.md) | Market data calibration pipeline (Swissquote + Binance + Yahoo), spike guards, dual Pine runtime, and structural TP/SL architecture. |
| [**Indicators & Pine Runtime**](docs/INDICATORS_AND_PINE_RUNTIME.md) | Complete indicator specifications, Pine Script v5/v6 authoring guide, `input.*` parsing, and custom script integration. |
| [**Backtesting & TP/SL Analytics**](docs/BACKTESTING_AND_TPSL_ANALYTICS.md) | Next-bar-open execution model, Bar Replay zero-lookahead guarantee, conservative intra-bar tie-breaking, and TP/SL 1000 scanning. |
| [**REST API Reference**](docs/API_REFERENCE.md) | Endpoint contracts, query parameters, JSON response structures, and `curl` examples. |
| [**Contributing Guide**](docs/CONTRIBUTING.md) | How to add new indicators, instruments, tests, and submit clean pull requests. |

---

## License & Disclaimer

AurumQuant is released as open-source software for **educational, quantitative research, and analytical purposes**.

> **Risk Disclaimer:** Historical backtest results, TP/SL pip audits, and indicator certainty scores do not guarantee future market performance. Nothing in AurumQuant constitutes financial or investment advice. Always apply strict risk management when trading leveraged instruments.

---

## Quantum Neon EA (Multi-Asset · MetaTrader 5)

This repository also hosts the **Quantum Neon** EA (**v1.23**) — a forensically audited (`0 CRITICAL / 0 HIGH / 0 MEDIUM / 0 LOW`), low-latency multi-strategy, multi-asset & **Sniper Convex** MT5 Expert Advisor featuring **20 curated strategies (`ENUM_QN_STRATEGY 0..19`)** across XAUUSD, US Equity Indices (`USTEC`/`US500`/`US30`), and Crypto (`BTCUSD`), with **Prague `00:00 CE(S)T` FTMO Daily Loss Guard + Weekend Close (`InpWeekendClose`)**, **Global BE+-aware `PortfolioRiskCap`**, **Single-Pass `OnTick()` (`0.199–0.307 µs` avg, `0 µs` UI overhead when disabled)**, and **6 audited production UTF-16LE presets** — all verified on MT5 `Model=4` real ticks (`175M` ticks, `0 ms / 100 ms / Random delay`, `0` critical errors):

- **1. Core Flagship All-Weather (XAUUSD High-WR Intraday, `AvgHold 28m–3h42`, 6/6 yrs+ Stress 2.0×):**
  - `0` — **Flagship Penta *(All-5 Max Profit, default)*** (`SuperCore + Reaper + Titan + UBS-ATR Strict`):
    - **Personal MaxProfit (`Risk 1.0%`, `Cap OFF`, `WeekendClose=false`):** MT5 2026 `$10k` **`+452.4%` (`+$45,242.40`) / `PF 2.72` / `WR 88.2%` / `EqDD 9.60%` / `0.0%` min-lot** (`$1k`: **`+674.6%` / `PF 2.91` / `EqDD 8.38%`**, `0` MarginCaps); 6-yr Exness Base `+639.0R`, Stress 2.0× `+463.9R`, `6/6` yrs pos (`MC p95 DD = 37.4%` @ `1%` risk).
    - **Prop FTMO (`Risk 0.30%`, `Cap 3.0R`, `DailyLoss 3.5%`, `MaxDD 7.5%`, `WeekendClose=true`, `News ±30m`):** MT5 2026 `$10k` **`100 ms`: `+37.05%` / `PF 2.96` / `Max Daily EqDD 1.04%` (<5%) / `Max Total EqDD 2.55%` (<10%) / `LR 0.99` / `0` weekends held / `0/0` errors** (`+40.87%` with `WeekendClose=false` for FTMO Swing) | **`Random`: `+43.15%` / `PF 2.56` / `EqDD 2.66%` / `0` weekends** | **`$25k`: `+39.09%` / `PF 2.74` / `LR 0.99` / `EqDD 2.48%` / `0/0` errors**.
  - `1` — **Flagship Trio** (`ComboSafe + Reaper + Titan`: `+170.7%` / `PF 3.41` / `WR 90.4%` / `EqDD 6.00%` / `RF 10.77` / `0/0` errors at `100 ms`).
  - `2` — **ComboSafe Clean** (`PF 4.71`, `EqDD 4.82%`) · `3` — **HiWR v2** (`MaxCL 2`, `94%` PF retention) · `4` — **Reaper Safe** (`MinMo 11`, `WR 89.8%`) · `5` — **Titan H1 Breakout** (`EqDD 2.68%`, `MaxCL 2`).
- **2. Volatility-Adaptive Breakout (`AvgHold 22–28m`, ~100% latency retention):**
  - `6` — **UBS-ATR Strict** (`PF 2.69 / 2.71`, `EqDD 4.77%`) · `7` — **UBS-ATR Active** (`MinMo 27`, `EqDD 5.00%`).
- **3. Classic Multi-Channel Breakout (`AvgHold 2h33–3h31`, uncapped):**
  - `11` — **Breakout Duo** (`PF 4.95`, `EqDD 5.03%`) · `10` — **Breakout Matrix** (`+939.6%`, `EqDD 25.37%` — high-risk personal accounts only).
- **4. High-R:R Swing & Trend (`AvgHold 10h46–59h`, Realized R:R `2.63×–4.63×`):**
  - `13` — **Iron Stops (Swing High-RR)** *(single consolidated Phase 8 v3 engine, magic `+77`: BE `+1.5R` + Lock `>=+1.0R` @ `+2.5R`, 6-yr Exness: `+172.7R`, `PF 1.65 / 1.50 @ 2×`, **6/6 pos yrs even at 2×**; MT5 2026: `+24.3%`, `EqDD 7.95%`, `LR 0.92`, `0/0` warns)* · `12` — **Trend Pullback ATR** (`+88.9%`).
- **5. Multi-Asset Uncorrelated Diversifiers (`|ρ| < 0.03` vs XAU Trio, Phase 8):**
  - `14` — **US Index D1 RSI(2) MR** (`USTEC`/`US500`/`US30`) · `15` — **Crypto H4 Donchian(40) CTA** (`BTCUSD`: `6/6` pos yrs at 2× stress) · `16` — **Global D1 Donchian(20) CTA** (`USTEC`/`BTCUSD`).
- **6. Ultra-Fast Scalping / High-Vol Regime (`AvgHold 47s–72s`, latency/regime-sensitive):**
  - `8` — **H1 Pivot Scalper** · `9` — **Triple Pivot Scalper**.
- **7. Phase 9 Sniper Convex Suite (High Frequency · Tight SL · Ultra-Long TP / Runner, `SniperConvexEngine.mqh`, magic `+84..+88`):**
  - `17` — **Sniper Convex Trio** (`S1 Core750 1:8 + S3 G-Host H1 1:10 + S5 Dynamic Range Bar E3 Runner`: **6/6 pos yrs even @ Stress 2.0×**, `1.20/day`, `Calmar 1.69`; MT5 2026 `$10k 1%`: **`+122.8% / PF 1.70 / EqDD 18.8%`**; FTMO `0.25%`: **`+14.5% / EqDD 4.86%`**; `BTCUSD`: **`+13.0% / PF 1.13`**).
  - `18` — **Sniper Convex Penta** (`All-5 High-RR` adding `S4 Dual TrendPB 1:8` & `S6 1-Active-Pending Limit EMA20 1:8`: **`2.10–2.23/day`**, `RR_all 3.0× / RR_sig 5.3×`, `MaxW 16.5R`, 6-yr `+1,307R..+1,397R`, `WFO 8/8`; MT5 2026 `$10k 0.5%`: **`+198.5% / RR 3.15× / PF 1.54 / EqDD 23.5%`**, `$10k 1.0%`: **`+681.3% / MaxW $6,186`**).
  - `19` — **Apex Hybrid** (`Flagship Penta + 0.5× Sniper Convex Trio`: MT5 2026 `$10k 0.5%`: **`1,130` trades, `+144.3% / PF 2.46 / EqDD 4.19%`**).
- **Source & build:** `ea/QuantumNeon/` (`Quantum Neon v1.23.mq5`, `SniperConvexEngine.mqh`, `Exec.mqh`, `StratUtil.mqh`, `DailyVol.mqh`, `NewsFilter.mqh`, `CoreEngine.mqh`, `ScalpEngine.mqh`, `TrendEngine.mqh`, `IronEngine.mqh`, `UbsAtrEngine.mqh`, `TitanEngine.mqh`, `ReaperEngine.mqh`, `MultiAssetEngine.mqh`, `Dash.mqh`, `SignalFx.mqh`, `build.py`; historical binaries in `versions/`).
- **Presets (`presets/` — 6 production UTF-16LE presets, `6/6 PASS`, 21 inputs):**
  - `QuantumNeon_Personal_MaxProfit.set` & `QuantumNeon_Prop_FTMO.set` (Enum `0` Flagship Penta — 100% v1.22 parity).
  - `QuantumNeon_SniperConvex_Trio_Personal.set` (Enum `17`, Risk `1.0%`, Cap `4.0R`) · `QuantumNeon_SniperConvex_Penta_Personal.set` (Enum `18`, Risk `0.50%`, Cap `6.0R`) · `QuantumNeon_SniperConvex_Prop_FTMO.set` (Enum `17`, Risk `0.25%`, Daily `3.5%`, MaxDD `7.5%`, Cap `3.0R`, `WeekendClose=true`) · `QuantumNeon_ApexHybrid_Personal.set` (Enum `19`, Risk `0.50%`, Cap `6.0R`).
- **Documentation & validation results:** [`QUANTUM_NEON.md`](QUANTUM_NEON.md) (**§19 v1.23 Phase 9 Sniper Convex Suite** · §18 v1.22 Audit) & [`research/lab/phase9/PHASE9_LOG.md`](research/lab/phase9/PHASE9_LOG.md).

Build (Windows + MT5 installed): `python ea/QuantumNeon/build.py`

Repository layout: `src/`, `server.ts`, `docs/` (AurumQuant web chart terminal) · `knowledge_base/` · `ea/QuantumNeon/` · `presets/` · `research/lab/` · `QUANTUM_NEON.md`.
