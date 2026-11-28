# Backtesting, Bar Replay & TP/SL 1,000-Signal Analytics

AurumQuant enforces **strict non-repainting, causal quantitative evaluation** across its Strategy Tester, Bar Replay simulator, and TP/SL 1,000-Signal Audit Dashboard.

---

## 1. Quantitative Strategy Tester (`src/engine/backtester.ts`)

The Strategy Tester evaluates any active Pine Script indicator on the loaded historical candle series (up to 40,000 bars on the terminal chart).

### Execution Rules
1. **Next-Bar-Open Fill (Zero Lookahead):**
   Signals emitted on bar `i` close enter at bar `i + 1` open (`bars[i + 1].open`) — eliminating same-bar close-price lookahead bias.
2. **Realistic Cost Drag:**
   Every closed trade deducts a default **`0.04R`** commission + spread + slippage drag from its realized R-multiple.
3. **Conservative Intra-Bar Tie-Breaking:**
   If a single candle's `[low, high]` range touches **both** Stop-Loss and Take-Profit, the engine assumes worst-case execution and resolves the trade as **`SL`** first.
4. **Two Risk/Target Modes:**
   - **Market Structure SL/TP (`structural`):** Uses each signal's causal structural Stop-Loss and opposing-liquidity Take-Profit from `structuralLevels.ts`.
   - **Fixed ATR / R:R (`fixed_rr`):** Uses `atrStopMult × ATR(14)` Stop-Loss and `riskReward × Risk` Take-Profit.
5. **Opposite Signal & Max Hold Exits:**
   Open positions exit cleanly at the next bar's open when an opposite-side signal fires, or after `maxHoldBars` (default `64` bars).

### Reported Metrics
- **Net Performance (R & %)** — Cumulative R-multiples and cumulative price return percentage
- **Profit Factor** — Gross winning R divided by gross losing R
- **Win Rate & Win/Loss Count** — Percentage and absolute counts
- **Expectancy per Trade (R)** — Average realized R per trade (`AvgWin`, `AvgLoss`)
- **Max Drawdown (R) & Streaks** — Peak-to-trough R drawdown plus longest win/loss streaks
- **SQN / Sharpe Proxy & Avg Bars Held** — Risk-adjusted consistency score and average holding duration
- **Interactive Trade Ledger** — Clicking any row jumps the chart directly to that trade and overlays its exact Entry, SL, TP, and Exit markers.

---

## 2. Zero-Lookahead Bar Replay

Bar Replay lets you step through historical price action candle by candle to validate discretionary and algorithmic setups without hindsight bias:

1. Click **`Replay`** in the terminal toolbar.
2. Click any historical candle on the chart to set the cut point (`replayIndex`).
3. AurumQuant strictly slices the active data series via `displayBars = bars.slice(0, replayIndex + 1)` — **future candles do not exist** to either the chart or any Pine Script indicator.
4. Use **Step Forward**, **Play / Pause**, and adjustable playback speed (`250ms` – `1500ms` per bar).
5. Even if you load `+2,000 History` while Replay is active, the replay cursor automatically re-anchors to the exact same historical timestamp.

---

## 3. TP/SL 1,000-Signal Deep Pip Audit Dashboard (`src/engine/tpSlAnalytics.ts`)

While standard chart backtesters only inspect a few hundred visible bars, the **TP/SL 1000** tab runs a deep server-side statistical audit via `POST /api/analytics/tp-sl-dashboard`.

### Scanning Scopes
| Scope | API Value | Behavior |
| :--- | :--- | :--- |
| **Current Pair** | `single` | Fetches up to **68,000 historical candles** for Binance-backed instruments (`XAUUSD`, `BTCUSD`, `ETHUSD`) or maximum available Yahoo deep history for Forex/Silver, targeting up to 1,000 recent signals. |
| **Multi-Timeframe (MTF)** | `mtf` | Aggregates signals across **4 timeframes (`5M · 15M · 30M · 1H`)** on the selected instrument simultaneously. |
| **All Markets** | `all_symbols` | Scans **all 12 supported instruments** concurrently on the selected timeframe to test cross-market robustness. |

### Evaluation Modes
- **Pure TP/SL (`pure_tp_sl`):** Every signal is held with **zero artificial bar cap** until price hits its exact structural Take-Profit or Stop-Loss (or remains `OPEN` at the latest candle). Intra-bar ties conservatively resolve to **`SL`**.
- **Opposite Signal Exit (`flip_exit`):** Closes an open order early at bar close if an opposing signal fires before TP or SL is reached (`FLIP`).

### Dashboard Outputs
- **KPI Summary Cards:** Net Pips, Avg Pips/Trade, Total R, TP Hits, SL Hits, Win Rate, Profit Factor, Avg R:R, Max Win/Loss Streak, Max Pip Drawdown, Open Orders, Avg Bars Held.
- **Interactive Pip Equity & Drawdown SVG Chart:** Hover any order index to inspect exact cumulative pips and drawdown depth.
- **Long vs. Short Attribution:** Independent TP/SL count, Win Rate, and Net Pips for Buy vs. Sell directions.
- **100-Trade Stability Clusters (`#1–100` … `#901–1000`):** Visualizes whether edge is consistent across market regimes or concentrated in a single lucky streak.
- **Searchable 1,000-Order Audit Table + Chart Jump:** Filter by `TP`, `SL`, `OPEN`, `LONG`, `SHORT`, or search by structural SL/TP reason; click any row to jump directly to that historical candle on the live terminal (auto-paginating older history if needed).
- **One-Click CSV Export:** Export the full audited order ledger for external Python/Excel quantitative research.
