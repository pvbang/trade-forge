import type { CandleBar, SignalEvent } from '../types/trading';

export interface WealthSimConfig {
  startingCapital: number;
  baseRiskPct: number;
  targetCapital: number;
  trailAtrMult: number;
  trailActivateR: number;
  maxRiskCapPct: number;
  slippageR?: number;
}

export interface WealthCurvePoint {
  tradeNum: number;
  time: number;
  equity: number;
  drawdownPct: number;
  tradeR: number;
  riskPct: number;
  outcome: 'TP' | 'SL' | 'TRAIL' | 'FLIP' | 'OPEN';
}

export interface WealthTradeLog {
  id: number;
  side: 'LONG' | 'SHORT';
  entryTime: number;
  exitTime: number;
  entryPrice: number;
  exitPrice: number;
  initialStop: number;
  confidencePct: number;
  regime: string;
  riskPct: number;
  rMultiple: number;
  pnlUsd: number;
  equityAfter: number;
  outcome: 'TP' | 'SL' | 'TRAIL' | 'FLIP' | 'OPEN';
  barsHeld: number;
}

export interface StrategyCompoundingStats {
  id: 'flat' | 'convictionKelly' | 'macroRunner';
  name: string;
  subtitle: string;
  startingCapital: number;
  endingEquity: number;
  netProfitUsd: number;
  netReturnPct: number;
  multiplier: number;
  maxDrawdownPct: number;
  calmarRatio: number;
  totalTrades: number;
  closedTrades: number;
  wins: number;
  losses: number;
  winRatePct: number;
  profitFactor: number;
  expectancyR: number;
  avgWinR: number;
  avgLossR: number;
  bestTradeR: number;
  avgRiskPct: number;
  fullKellyPct: number;
  halfKellyPct: number;
  quarterKellyPct: number;
  geoGrowthPerTradePct: number;
  tradesToTarget: number | null;
  targetReachedAtTrade: number | null;
  curve: WealthCurvePoint[];
  trades: WealthTradeLog[];
}

export interface WealthSimResult {
  barsScanned: number;
  signalsEvaluated: number;
  strategies: {
    flat: StrategyCompoundingStats;
    convictionKelly: StrategyCompoundingStats;
    macroRunner: StrategyCompoundingStats;
  };
}

function computeCausalAtr14(bars: CandleBar[]): number[] {
  const n = bars.length;
  const atr = new Array<number>(n).fill(0);
  if (n === 0) return atr;

  let running = bars[0].high - bars[0].low;
  atr[0] = Math.max(running, bars[0].close * 0.0005, 1e-8);

  for (let i = 1; i < n; i++) {
    const prevC = bars[i - 1].close;
    const tr = Math.max(
      bars[i].high - bars[i].low,
      Math.abs(bars[i].high - prevC),
      Math.abs(bars[i].low - prevC)
    );
    running = (running * 13 + tr) / 14;
    atr[i] = Math.max(running, bars[i].close * 0.0002, 1e-8);
  }
  return atr;
}

function resolveConvictionMultiplier(sig: SignalEvent): number {
  const conf = typeof sig.confidencePct === 'number' ? sig.confidencePct : 60;
  const regime = sig.regime || sig.mtfRegime || 'standard_structural';

  // Scale aggressively into confirmed secular trend_expansion regimes; throttle defensive/range setups
  if (regime === 'trend_expansion') {
    if (conf >= 70) return 1.65;
    if (conf >= 55) return 1.4;
    return 1.2;
  }
  if (regime === 'counter_htf_defensive' || regime === 'range_reversion') {
    return conf >= 72 ? 0.8 : 0.55;
  }
  if (conf >= 72) return 1.3;
  if (conf >= 58) return 1.0;
  return 0.75;
}

function resolveDrawdownThrottle(currentDdPct: number): number {
  if (currentDdPct >= 18) return 0.4;
  if (currentDdPct >= 10) return 0.65;
  return 1.0;
}

function runSingleStrategy(
  mode: 'flat' | 'convictionKelly' | 'macroRunner',
  bars: CandleBar[],
  sortedSignals: SignalEvent[],
  atr: number[],
  config: WealthSimConfig
): StrategyCompoundingStats {
  const slippageR = config.slippageR ?? 0.04;
  const startingCapital = Math.max(100, config.startingCapital);
  const baseRiskPct = Math.max(0.1, Math.min(10, config.baseRiskPct));
  const maxRiskCapPct = Math.max(baseRiskPct, Math.min(12, config.maxRiskCapPct));
  const trailAtrMult = Math.max(1.2, Math.min(6.0, config.trailAtrMult));

  const nameMap = {
    flat: `Flat ${baseRiskPct.toFixed(1)}% Risk`,
    convictionKelly: 'Conviction-Kelly + Anti-Ruin',
    macroRunner: `Hybrid Runner (${trailAtrMult.toFixed(1)}× ATR Trail)`,
  };
  const subtitleMap = {
    flat: 'Fixed sizing with causal structural TP/SL',
    convictionKelly: 'Pre-trade certainty scaling + DD throttle',
    macroRunner: '50% banked at Structural TP + 50% Chandelier Runner',
  };

  // Map barIndex -> first signal on that bar for fast opposite-signal flip lookup
  const signalByBar = new Map<number, SignalEvent>();
  for (const s of sortedSignals) {
    if (!signalByBar.has(s.barIndex)) {
      signalByBar.set(s.barIndex, s);
    }
  }

  let equity = startingCapital;
  let peakEquity = startingCapital;
  let maxDrawdownPct = 0;
  let activeExitBar = -1;
  let targetReachedAtTrade: number | null = null;

  const curve: WealthCurvePoint[] = [];
  const trades: WealthTradeLog[] = [];

  for (const sig of sortedSignals) {
    const entryIdx = sig.barIndex + 1;
    if (entryIdx >= bars.length) continue;
    if (entryIdx <= activeExitBar) continue;

    const entryBar = bars[entryIdx];
    const entryPrice = entryBar.open;
    const sigAtr = atr[Math.max(0, Math.min(sig.barIndex, atr.length - 1))];

    // Strict causal initial stop distance
    let initialStop: number;
    if (
      typeof sig.stopLoss === 'number' &&
      Number.isFinite(sig.stopLoss) &&
      ((sig.side === 'LONG' && sig.stopLoss < entryPrice) ||
        (sig.side === 'SHORT' && sig.stopLoss > entryPrice))
    ) {
      initialStop = sig.stopLoss;
    } else {
      initialStop =
        sig.side === 'LONG' ? entryPrice - sigAtr * 1.8 : entryPrice + sigAtr * 1.8;
    }

    const riskDist = Math.abs(entryPrice - initialStop);
    if (!Number.isFinite(riskDist) || riskDist <= 1e-9) continue;

    // Causal structural take profit
    let takeProfit: number;
    if (
      typeof sig.takeProfit === 'number' &&
      Number.isFinite(sig.takeProfit) &&
      ((sig.side === 'LONG' && sig.takeProfit > entryPrice) ||
        (sig.side === 'SHORT' && sig.takeProfit < entryPrice))
    ) {
      takeProfit = sig.takeProfit;
    } else {
      takeProfit =
        sig.side === 'LONG' ? entryPrice + riskDist * 3.0 : entryPrice - riskDist * 3.0;
    }

    // Determine causal pre-trade position risk %
    const currentDdPct = peakEquity > 0 ? ((peakEquity - equity) / peakEquity) * 100 : 0;
    let tradeRiskPct = baseRiskPct;
    if (mode !== 'flat') {
      const convMult = resolveConvictionMultiplier(sig);
      const ddMult = resolveDrawdownThrottle(currentDdPct);
      tradeRiskPct = Math.min(maxRiskCapPct, Math.max(0.25, baseRiskPct * convMult * ddMult));
    }

    // Walk forward bar-by-bar conservatively (SL checked before TP / Trail uses only <= j-1 data)
    let exitIdx = bars.length - 1;
    let exitPrice = bars[bars.length - 1].close;
    let outcome: 'TP' | 'SL' | 'TRAIL' | 'FLIP' | 'OPEN' = 'OPEN';

    let activeStop = initialStop;
    let scaledOut = false;
    let bankedR = 0;
    let peakFavorablePrice = entryPrice;

    for (let j = entryIdx; j < bars.length; j++) {
      const b = bars[j];

      if (mode === 'macroRunner') {
        // 1. Check causal stop active at start of bar j (SL before TP — strictly conservative)
        if (sig.side === 'LONG') {
          if (b.low <= activeStop) {
            exitIdx = j;
            exitPrice = Math.min(b.open, activeStop);
            outcome = scaledOut ? 'TRAIL' : 'SL';
            break;
          }
          // 2. Bank 50% at causal Structural TP and lock remaining 50% floor at +50% of TP distance
          if (!scaledOut && b.high >= takeProfit) {
            scaledOut = true;
            const tpFill = Math.max(b.open, takeProfit);
            bankedR = 0.5 * ((tpFill - entryPrice) / riskDist);
            const profitFloor = entryPrice + 0.5 * (takeProfit - entryPrice);
            if (profitFloor > activeStop) activeStop = profitFloor;
          }
        } else {
          if (b.high >= activeStop) {
            exitIdx = j;
            exitPrice = Math.max(b.open, activeStop);
            outcome = scaledOut ? 'TRAIL' : 'SL';
            break;
          }
          if (!scaledOut && b.low <= takeProfit) {
            scaledOut = true;
            const tpFill = Math.min(b.open, takeProfit);
            bankedR = 0.5 * ((entryPrice - tpFill) / riskDist);
            const profitFloor = entryPrice - 0.5 * (entryPrice - takeProfit);
            if (profitFloor < activeStop) activeStop = profitFloor;
          }
        }

        // 3. Check opposite signal flip on bar close
        if (j > entryIdx) {
          const opp = signalByBar.get(j);
          if (opp && opp.side !== sig.side) {
            exitIdx = j;
            exitPrice = b.close;
            outcome = scaledOut ? 'TRAIL' : 'FLIP';
            break;
          }
        }

        // 4. Update causal Chandelier trailing stop AFTER bar j closes (active from bar j+1)
        const barAtr = atr[j];
        if (sig.side === 'LONG') {
          if (b.high > peakFavorablePrice) peakFavorablePrice = b.high;
          if (scaledOut) {
            const profitFloor = entryPrice + 0.5 * (takeProfit - entryPrice);
            const chandelier = peakFavorablePrice - barAtr * trailAtrMult;
            const candidate = Math.max(profitFloor, chandelier);
            if (candidate > activeStop) activeStop = candidate;
          }
        } else {
          if (b.low < peakFavorablePrice) peakFavorablePrice = b.low;
          if (scaledOut) {
            const profitFloor = entryPrice - 0.5 * (entryPrice - takeProfit);
            const chandelier = peakFavorablePrice + barAtr * trailAtrMult;
            const candidate = Math.min(profitFloor, chandelier);
            if (candidate < activeStop) activeStop = candidate;
          }
        }
      } else {
        // Fixed structural TP/SL with conservative SL-before-TP intrabar order
        if (sig.side === 'LONG') {
          if (b.low <= initialStop) {
            exitIdx = j;
            exitPrice = Math.min(b.open, initialStop);
            outcome = 'SL';
            break;
          }
          if (b.high >= takeProfit) {
            exitIdx = j;
            exitPrice = Math.max(b.open, takeProfit);
            outcome = 'TP';
            break;
          }
        } else {
          if (b.high >= initialStop) {
            exitIdx = j;
            exitPrice = Math.max(b.open, initialStop);
            outcome = 'SL';
            break;
          }
          if (b.low <= takeProfit) {
            exitIdx = j;
            exitPrice = Math.min(b.open, takeProfit);
            outcome = 'TP';
            break;
          }
        }

        // Opposite signal flip
        if (j > entryIdx) {
          const opp = signalByBar.get(j);
          if (opp && opp.side !== sig.side) {
            exitIdx = j;
            exitPrice = b.close;
            outcome = 'FLIP';
            break;
          }
        }
      }
    }

    activeExitBar = exitIdx;

    const legR =
      sig.side === 'LONG'
        ? (exitPrice - entryPrice) / riskDist
        : (entryPrice - exitPrice) / riskDist;
    const rawR = mode === 'macroRunner' && scaledOut ? bankedR + 0.5 * legR : legR;
    const netR =
      outcome === 'OPEN' ? (scaledOut ? rawR - 0.5 * slippageR : rawR) : rawR - slippageR;

    const prevEquity = equity;
    const riskDollars = prevEquity * (tradeRiskPct / 100);
    const pnlUsd = riskDollars * netR;
    equity = Math.max(1, prevEquity + pnlUsd);

    if (equity > peakEquity) peakEquity = equity;
    const ddPct = peakEquity > 0 ? ((peakEquity - equity) / peakEquity) * 100 : 0;
    if (ddPct > maxDrawdownPct) maxDrawdownPct = ddPct;

    const tradeNum = trades.length + 1;
    if (targetReachedAtTrade === null && equity >= config.targetCapital) {
      targetReachedAtTrade = tradeNum;
    }

    curve.push({
      tradeNum,
      time: bars[exitIdx].time,
      equity,
      drawdownPct: ddPct,
      tradeR: netR,
      riskPct: tradeRiskPct,
      outcome,
    });

    trades.push({
      id: tradeNum,
      side: sig.side,
      entryTime: entryBar.time,
      exitTime: bars[exitIdx].time,
      entryPrice,
      exitPrice,
      initialStop,
      confidencePct: typeof sig.confidencePct === 'number' ? sig.confidencePct : 65,
      regime: String(sig.regime || sig.mtfRegime || 'standard_structural'),
      riskPct: tradeRiskPct,
      rMultiple: netR,
      pnlUsd,
      equityAfter: equity,
      outcome,
      barsHeld: Math.max(1, exitIdx - entryIdx + 1),
    });
  }

  const closed = trades.filter((t) => t.outcome !== 'OPEN');
  const winsArr = closed.filter((t) => t.rMultiple > 0);
  const lossesArr = closed.filter((t) => t.rMultiple <= 0);

  const grossWinR = winsArr.reduce((acc, t) => acc + t.rMultiple, 0);
  const grossLossR = lossesArr.reduce((acc, t) => acc + Math.abs(t.rMultiple), 0);
  const totalNetR = closed.reduce((acc, t) => acc + t.rMultiple, 0);

  const winRate = closed.length > 0 ? winsArr.length / closed.length : 0;
  const avgWinR = winsArr.length > 0 ? grossWinR / winsArr.length : 0;
  const avgLossR = lossesArr.length > 0 ? grossLossR / lossesArr.length : 0;
  const expectancyR = closed.length > 0 ? totalNetR / closed.length : 0;
  const profitFactor =
    grossLossR > 0 ? grossWinR / grossLossR : grossWinR > 0 ? 9.99 : 0;
  const bestTradeR =
    trades.length > 0 ? Math.max(...trades.map((t) => t.rMultiple)) : 0;
  const avgRiskPct =
    trades.length > 0
      ? trades.reduce((acc, t) => acc + t.riskPct, 0) / trades.length
      : baseRiskPct;

  // Empirical Kelly Fraction: f* = p - q / b
  const payoffB = avgLossR > 0.01 ? avgWinR / avgLossR : 0;
  const rawKelly = payoffB > 0 ? winRate - (1 - winRate) / payoffB : 0;
  const fullKellyPct = Math.max(0, Math.min(35, rawKelly * 100));
  const halfKellyPct = fullKellyPct * 0.5;
  const quarterKellyPct = fullKellyPct * 0.25;

  // Geometric growth per trade across observed equity evolution
  const equityRatio = equity / startingCapital;
  const nTrades = Math.max(1, trades.length);
  const geoGrowthPerTrade =
    trades.length > 0 && equityRatio > 0 ? Math.pow(equityRatio, 1 / nTrades) - 1 : 0;

  let tradesToTarget: number | null = null;
  if (
    trades.length >= 3 &&
    geoGrowthPerTrade > 0.0002 &&
    config.targetCapital > startingCapital
  ) {
    tradesToTarget = Math.ceil(
      Math.log(config.targetCapital / startingCapital) / Math.log(1 + geoGrowthPerTrade)
    );
  } else if (config.targetCapital <= startingCapital) {
    tradesToTarget = 0;
  }

  const netProfitUsd = equity - startingCapital;
  const netReturnPct = (netProfitUsd / startingCapital) * 100;
  const calmarRatio =
    maxDrawdownPct > 0.25
      ? netReturnPct / maxDrawdownPct
      : netReturnPct > 0
        ? netReturnPct
        : 0;

  return {
    id: mode,
    name: nameMap[mode],
    subtitle: subtitleMap[mode],
    startingCapital,
    endingEquity: equity,
    netProfitUsd,
    netReturnPct,
    multiplier: equityRatio,
    maxDrawdownPct,
    calmarRatio,
    totalTrades: trades.length,
    closedTrades: closed.length,
    wins: winsArr.length,
    losses: lossesArr.length,
    winRatePct: winRate * 100,
    profitFactor,
    expectancyR,
    avgWinR,
    avgLossR,
    bestTradeR,
    avgRiskPct,
    fullKellyPct,
    halfKellyPct,
    quarterKellyPct,
    geoGrowthPerTradePct: geoGrowthPerTrade * 100,
    tradesToTarget,
    targetReachedAtTrade,
    curve,
    trades: trades.reverse(), // newest first for UI log
  };
}

export function simulateWealthAcceleration(
  bars: CandleBar[],
  signals: SignalEvent[],
  config: WealthSimConfig
): WealthSimResult {
  const atr = computeCausalAtr14(bars);
  const sortedSignals = [...signals].sort((a, b) => a.barIndex - b.barIndex);

  return {
    barsScanned: bars.length,
    signalsEvaluated: sortedSignals.length,
    strategies: {
      flat: runSingleStrategy('flat', bars, sortedSignals, atr, config),
      convictionKelly: runSingleStrategy('convictionKelly', bars, sortedSignals, atr, config),
      macroRunner: runSingleStrategy('macroRunner', bars, sortedSignals, atr, config),
    },
  };
}
