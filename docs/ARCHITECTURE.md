# System Architecture

AurumQuant is a full-stack TypeScript web application powered by **React 19**, **Lightweight Charts v5**, **Express**, and two embedded open-source **Pine Script v5/v6** execution engines (`@nullarch/resin` and `pinets`).

---

## 1. High-Level Topology

```text
+-----------------------------------------------------------------------------+
|                        Browser Client (React 19 SPA)                        |
|                                                                             |
|  +-----------------------+  +--------------------+  +--------------------+  |
|  | Lightweight Charts v5 |  | Pine Script Engine |  | Backtester &       |  |
|  | - Overlay & Osc Panes |  | - Resin v5/v6      |  | Bar Replay Engine  |  |
|  | - Signal Trade Zones  |  | - PineTS (LuxAlgo) |  | - Next-bar-open    |  |
|  | - SNR Horizontal Line |  | - Compile Cache    |  | - Zero lookahead   |  |
|  +-----------+-----------+  +---------+----------+  +---------+----------+  |
|              |                        |                       |             |
|              +------------------------+-----------------------+             |
|                                       | HTTP / JSON (/api/*)                |
+---------------------------------------+-------------------------------------+
                                        |
+---------------------------------------v-------------------------------------+
|                    Express Backend Server (server.ts)                       |
|                                                                             |
|  +-----------------------------+  +--------------------------------------+  |
|  | Market Data & Calibration   |  | Deep TP/SL 1,000-Signal Audit Engine |  |
|  | - Swissquote Live BBO       |  | - Fetches up to 68,000 OHLCV bars    |  |
|  | - Binance 24/7 Klines       |  | - Runs Resin + Structural TP/SL      |  |
|  | - Yahoo Finance Deep FX     |  | - Evaluates Pure TP/SL & Flip Exit   |  |
|  | - Smoothed Spot Calibration |  +--------------------------------------+  |
|  | - Volatility Spike Guard    |                                            |
|  +--------------+--------------+  +--------------------------------------+  |
|                 |                 | Knowledge Codex File Indexer         |  |
|                 |                 | - 55 Markdown docs in knowledge_base/|  |
|                 |                 | - Path-traversal-safe REST reader    |  |
|                 |                 +--------------------------------------+  |
+-----------------+-----------------------------------------------------------+
                  |
        +---------+-------------------+-------------------+
        v                             v                   v
  Swissquote BBO                Binance v3 API      Yahoo Finance v8
  (FX & Metals BBO)          (PAXG/BTC/ETH 24/7)    (FX & Metals History)
```

---

## 2. Market Data & Spot Calibration Pipeline

Real-world retail feeds often suffer from two issues: weekend/futures gaps and cross-exchange basis jumps. `server.ts` solves both via a multi-tier calibration architecture:

### 2.1 Feed Routing by Asset Class
| Category | Instruments | Historical OHLCV Source | Live BBO Source |
| :--- | :--- | :--- | :--- |
| **Spot Gold** | `XAUUSD` | Binance `PAXGUSDT` (24/7 deep paginated klines, up to 68,000 bars) | **Swissquote Live BBO** (`XAU/USD`) |
| **Crypto** | `BTCUSD`, `ETHUSD` | Binance `BTCUSDT` / `ETHUSDT` | **Binance Spot 24hr Ticker** |
| **Silver & Forex** | `XAGUSD`, `EURUSD`, `GBPUSD`, `USDJPY`, `AUDUSD`, `USDCAD`, `USDCHF`, `GBPJPY`, `EURJPY` | Yahoo Finance v8 deep history (aligned & merged to strict timeframe buckets) | **Swissquote Live BBO** |

### 2.2 Smoothed Spot Calibration Ratio
For `XAUUSD` (where 24/7 deep history comes from `PAXGUSDT`) and `XAGUSD` (where history comes from `SI=F`), the server computes a smoothed spot calibration ratio whenever fresh Swissquote BBO quotes arrive:

- Per-poll drift is clamped to `<= 0.15%` (`updateSmoothedSpotRatio`) using exponential smoothing (`0.72 * prev + 0.28 * target`) so cross-exchange basis noise never distorts historical candles.
- Both server and client scale historical bar prefixes uniformly (`scaleBarsUniformly`) when polling silent tail updates, preserving exact candle geometry and zero visual jumps.

### 2.3 Volatility-Aware Live Tick Spike Guard
Before applying a 5-second live quote tick to the rightmost candle (`applyLiveQuoteToBars`), the engine enforces three safety checks:
1. **Closed-Market Guard:** Never mutates stale historical candles older than `2 × intervalSeconds`.
2. **Spike Rejection:** Rejects abnormal cross-feed price jumps exceeding `max(4 × medianRange24, close × maxPctJump, 15 × pipSize)`.
3. **Clean Bucket Rollover:** When `floor(nowSec / intervalSec)` advances to a new candle bucket, a fresh candle is appended instead of distorting the closed candle.

---

## 3. Dual Pine Script v5/v6 Execution Runtime (`src/engine/pineRuntime.ts`)

AurumQuant executes authentic Pine Script source code directly in JavaScript/TypeScript with **zero proprietary cloud dependency**:

1. **Resin (`@nullarch/resin`) — Primary Engine**
   - Transpiles Pine Script v5/v6 into an executable program and caches the compiled artifact (`resinCompileCache`, LRU cap 64) so live ticks and Bar Replay steps complete in **~1–3 ms**.
   - **TradingView Compatibility Shim (`normalizeTradingViewPine`):** If strict transpilation fails on a pasted TradingView script, AurumQuant automatically normalizes `//@version=6`, `study(...)`, and `strategy(...)` / `strategy.entry(...)` declarations into visual `plotshape` buy/sell markers.
2. **PineTS (`pinets`) — Secondary Engine**
   - Provides an alternative LuxAlgo-compatible Pine Script runtime switchable in one click from the top toolbar or Pine Studio.
3. **Live Parameter Injection (`src/engine/pineParams.ts`)**
   - Parses `input.int(...)`, `input.float(...)`, and `input.bool(...)` lines from any indicator's Pine code to dynamically build the **Settings → Inputs** UI and patch user overrides before compilation.

---

## 4. Causal Adaptive MTF Structural TP/SL & 6-Lens Certainty Engine (`src/engine/structuralLevels.ts`)

Every signal emitted by any Pine Script indicator (built-in or custom) is enriched through `enrichSignalsWithStructuralPlan`, which operates under **strict causality (100% zero lookahead — using only bar indices `<= signal.barIndex`)**:

### 4.1 Three TP/SL Calculation Modes
- **`adaptive_mtf` (Default):** Classifies the live market into one of 4 causal MTF regimes (Macro Alignment, Counter-Trend Mean Reversion, Volatility Squeeze Expansion, or Balanced Range) using 4×, 16×, and 48× higher-timeframe structures, anchors Stop-Loss behind structural swings/MSNR zones + sweep ATR buffer, and front-runs nearest opposing liquidity pools (PDH/PDL, EQH/EQL, HTF MSNR, Swing High/Low) for Take-Profit.
- **`structural_swing`:** Pure swing-extreme SL with ATR buffer and opposing structural swing TP.
- **`fixed_rr`:** Volatility-scaled `fixedAtrStopMult × ATR(14)` Stop-Loss paired with `fixedRiskReward` R-multiple Take-Profit.

### 4.2 Universal 6-Lens Certainty Score (`0% – 100%`)
Every signal is independently audited across six institutional dimensions:
1. **HTF Structure & Macro Alignment** (22 pts) — LTF/HTF1/HTF2/HTF3 + EMA200 alignment
2. **Institutional Valuation & Value POI** (18 pts) — EMA21 / BB(20,2) / MSNR / Discount-Premium context
3. **Liquidity Sweep & Trap Mechanics** (16 pts) — Swing / EQH-EQL raid & reclaim verification
4. **VSA & Order Flow Core** (18 pts) — Relative volume expansion, candle body displacement & absorption
5. **Wave Physics & Volatility Compression** (14 pts) — Kaufman Efficiency Ratio (KER), BB/KC Squeeze & NR7 coil
6. **Clean Path & Structural R:R** (12 pts) — Realistic target clearance & risk-to-reward asymmetry

---

## 5. Chart Rendering & Custom Primitives

- **`LightweightChartCanvas.tsx`** manages a synchronized multi-pane **Lightweight Charts v5** instance:
  - Main price pane supporting 5 series types (`Candles`, `Hollow`, `Heikin Ashi`, `Line`, `Area`), volume histogram, unlimited Pine overlay plots, signal markers, and user-drawn horizontal SNR lines.
  - Dynamic lower panes automatically spawned for non-overlay oscillators (`overlay=false`), synchronized along the shared time axis.
- **`SignalTradeZonesPrimitive.ts`** implements a Lightweight Charts v5 `ISeriesPrimitive` rendering translucent Entry → TP (emerald) and Entry → SL (rose) target boxes with crisp price tags directly onto the chart canvas.

---

## 6. Security & Serving Model

- **Dev Mode (`NODE_ENV !== 'production'`):** `server.ts` mounts Vite in `middlewareMode: true` directly inside Express so both the SPA and `/api/*` run on a single origin (`http://localhost:3000`) with zero CORS friction.
- **Production Mode (`NODE_ENV === 'production'`):** Express serves the pre-compiled static bundle from `dist/` with SPA fallback routing.
- **Safe Knowledge File Serving:** `/api/knowledge/file/:filename` validates filenames against `/^[a-zA-Z0-9_-]+\.md$/` and verifies resolved paths remain strictly inside `knowledge_base/` to prevent path traversal.
- **Zero-XSS Markdown Rendering:** `KnowledgeCodexView.tsx` parses Markdown into native React elements without `dangerouslySetInnerHTML`.
