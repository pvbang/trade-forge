# Indicators & Pine Script v5/v6 Runtime

AurumQuant runs genuine **Pine Script v5/v6** indicators locally in the browser and on the Node.js analytics backend — allowing unlimited simultaneous indicator stacking, live `input.*` parameter tuning, custom `.pine` script import/export, and zero external TradingView subscription limits.

---

## 1. Built-In Indicator Suite (`src/data/indicators.ts`)

All 12 built-in indicators are strictly causal (zero repainting), synthesized from 60+ institutional price action, SMC/ICT, liquidity, and systematic quantitative research sources:

| ID | Name | Category | Pane | Default R:R | Default ATR SL | Core Methodology |
| :--- | :--- | :--- | :---: | :---: | :---: | :--- |
| `sovereign-macro-horizon-oracle` | **Sovereign Macro Horizon Oracle — 6-Lens Long-Term Predictor** | Quant Composite | Overlay | `3.0` | `1.6×` | Causal 4-horizon auto-ladder (`LTF + 4× + 16× + 48×`), 6-lens scoring (HTF Structure, Valuation/MSNR/FVG, Liquidity Sweep, VSA Order Flow, BB/KC Squeeze & KER, Clean Path), macro continuation & early reversal detection. |
| `apex-omni-synthesis-engine` | **Apex Omni-Synthesis MTF — 4-Timeframe Directional Engine** | Quant Composite | Overlay | `2.8` | `1.5×` | Synthesizes 4 concurrent timeframes with directional confluence scoring, dynamic institutional trend anchor, and anti-knife volatility filters. |
| `tmt-msnr-ote-confluence-pro` | **Trading Miền Trung — MSNR · OTE · Liquidity Pro** | Liquidity & SMC | Overlay | `2.5` | `1.4×` | Major Support/Resistance (MSNR) engulfed-open zones, Optimal Trade Entry (OTE 0.618–0.79), Bollinger Band (20,2) context, and Wave-2 liquidity sweeps. |
| `apex-liquidity-reclaim` | **Apex Liquidity Sweep & Reclaim** | Liquidity & SMC | Overlay | `2.4` | `1.4×` | Detects stop-hunts beyond swing highs/lows and equal highs/lows followed by high-displacement close back inside structure. |
| `kinetic-fvg-ote-sniper` | **Kinetic FVG + OTE Sniper** | ICT & FVG | Overlay | `2.5` | `1.4×` | Tracks unmitigated Fair Value Gaps (3-candle imbalances) combined with Fibonacci OTE discount/premium pullbacks. |
| `orderflow-absorption-delta` | **Order Flow Delta & Institutional Absorption** | Order Flow | Oscillator | `2.2` | `1.4×` | Approximates buy/sell candle delta pressure and flags stopping-volume absorption spikes at extremes. |
| `gold-po3-killzone-ribbon` | **Gold PO3 Killzone & Tyler EMA Ribbon** | Session & Gold | Overlay | `2.4` | `1.5×` | Tailored for Spot Gold (`XAUUSD`): Power of 3 (Accumulation–Manipulation–Distribution) session behavior paired with a multi-EMA trend ribbon. |
| `volatility-squeeze-rbs-matrix` | **Regime-Adaptive Squeeze & RBS/SBR Matrix** | Volatility & SNR | Overlay | `2.4` | `1.5×` | Bollinger-inside-Keltner volatility squeeze breakouts aligned with Resistance-Becomes-Support (RBS) and Support-Becomes-Resistance (SBR) flips. |
| `multi-factor-alpha-psychology` | **Multi-Factor Alpha & Crowd Psychology Index** | Quant Composite | Oscillator | `2.2` | `1.5×` | Composite momentum, efficiency, mean-reversion, and exhaustion oscillator capturing crowd sentiment inflection points. |
| `smc-mets-idm-ob-engine` | **SMC METS — Inducement · Validated OB · MTF** | Liquidity & SMC | Overlay | `2.6` | `1.4×` | Market structure Break of Structure (BOS) + Inducement (IDM) liquidity sweep preceding mitigation of validated institutional Order Blocks. |
| `ha-choch-momentum-sniper` | **Heikin Ashi · CHoCH Fib 0.31 · Engulfing** | Volatility & SNR | Overlay | `2.2` | `1.35×` | Smoothed Heikin Ashi trend filter combined with Change of Character (CHoCH), 0.31 Fibonacci pullback, and engulfing trigger confirmation. |
| `ict-ifvg-liquidity-raid` | **ICT Inverse FVG (IFVG) & Liquidity Raid** | ICT & FVG | Overlay | `2.5` | `1.4×` | Identifies failed Fair Value Gaps that invert polarity immediately following an institutional liquidity raid. |

---

## 2. Live Runtime Engines

You can switch engines anytime from the Terminal toolbar or **Pine Studio**:

- **Resin (`@nullarch/resin`) — Default**
  - Fast Pine Script v5/v6 transpiler and runtime with an in-memory compiled-program cache (up to 64 scripts).
  - Re-executing a cached script on live 5-second ticks or Bar Replay steps runs in **~1–3 ms**.
  - Includes an automatic **TradingView Compatibility Shim** that converts `//@version=6`, legacy `study(...)`, and `strategy(...)` / `strategy.entry(...)` scripts into executable `indicator(...)` plots and visual `plotshape` buy/sell markers.
- **PineTS (`pinets`)**
  - Alternative open-source Pine runtime for cross-checking script execution or testing LuxAlgo-style Pine syntax.

---

## 3. Writing Custom Pine Script Indicators in Pine Studio

Open **Pine Studio** (`Open Pine IDE` button) to edit built-in scripts, create new strategies (`+ New Script`), or import `.pine` files (`Import .pine`).

### Minimal Custom Indicator Template

```pinescript
//@version=5
indicator("Custom Institutional Breakout", overlay=true)

fastLen = input.int(10, "Fast EMA", minval=3, maxval=50)
slowLen = input.int(30, "Slow EMA", minval=10, maxval=120)
useAtr  = input.bool(true, "Require Displacement Candle")
atrMult = input.float(0.25, "Min Body ATR", minval=0.05, maxval=2.0)

atrVal  = ta.atr(14)
fastEma = ta.ema(close, fastLen)
slowEma = ta.ema(close, slowLen)

dispOk  = not useAtr or math.abs(close - open) >= atrVal * atrMult
buySig  = ta.crossover(fastEma, slowEma) and close > open and dispOk
sellSig = ta.crossunder(fastEma, slowEma) and close < open and dispOk

plot(fastEma, "Fast EMA", color=#38BDF8, linewidth=2)
plot(slowEma, "Slow EMA", color=#E5A93B, linewidth=2)

plotshape(buySig,  title="Long Signal",  style=shape.triangleup,   location=location.belowbar, color=#10B981, text="BUY",  textcolor=#10B981, size=size.small)
plotshape(sellSig, title="Short Signal", style=shape.triangledown, location=location.abovebar, color=#EF4444, text="SELL", textcolor=#EF4444, size=size.small)
```

### Best Practices for Full AurumQuant Integration

1. **Single-Line `input.*` Declarations:**
   Write `input.int(...)`, `input.float(...)`, and `input.bool(...)` on single lines so `pineParams.ts` automatically generates sliders, numeric inputs, and checkboxes in the **Indicator Settings** modal.
2. **Signal Recognition (`plotshape`):**
   AurumQuant automatically extracts **LONG** and **SHORT** trade signals from `plotshape(...)` calls (and enriches every signal with causal Entry/SL/TP zones, 6-Lens certainty %, Backtesting, and TP/SL 1000 analytics). Use descriptive titles/text containing keywords such as:
   - **Long:** `buy`, `long`, `bull`, `reclaim l`, `absorb l`, `ote l`, `rbs`
   - **Short:** `sell`, `short`, `bear`, `reclaim s`, `absorb s`, `ote s`, `sbr`
3. **Overlay vs. Lower Oscillator Pane:**
   - Set `overlay=true` to plot directly on the main candlestick pane.
   - Set `overlay=false` to spawn a synchronized lower oscillator pane automatically.
4. **Zero-Repainting Discipline:**
   Avoid future-peeking patterns or unconfirmed higher-timeframe lookahead. Use strictly causal state updates (`var` accumulators updated on bar transitions).

---

## 4. Per-Indicator Controls & Settings Modal

Every stacked indicator in the right panel (and chart legend) supports granular toggles:
- **Plot Lines (`~`)** — Show or hide `plot(...)` series without disabling signals.
- **Signal Arrows (`⚡`)** — Toggle on-chart buy/sell signal markers.
- **Signal Text Labels (`🏷`)** — Switch between labeled signals and clean minimal arrows.
- **Certainty % Badge (`%`)** — Toggle the 6-Lens causal certainty percentage overlay.
- **TP/SL Trade Zones (`◎`)** — Toggle translucent Entry/TP/SL canvas boxes.
- **Visibility (`👁`)** — Temporarily mute an indicator while keeping it in your stack.
- **Settings (`⚙`)** — Open the 3-tab modal:
  - **Inputs:** Tune every Pine `input.*` live.
  - **TP/SL & R:R:** Switch between `Adaptive MTF`, `Structural Swing`, and `Fixed ATR / R:R`, and customize SL buffer, min/max SL/TP ATR bounds, TP front-run buffer, and defensive R:R guard.
  - **Style:** Customize line colors, visibility, and signal rendering.
