import type {
  BacktestMetrics,
  CandleBar,
  SignalEvent,
  Timeframe,
  TradeRecord,
} from '../types/trading';

export interface BacktestConfig {
  slTpMode?: 'structural' | 'fixed_rr';
  atrPeriod?: number;
  atrStopMult?: number;
  riskReward?: number;
  maxHoldBars?: number;
  commissionR?: number;
}

function computeAtrSeries(bars: CandleBar[], period: number): number[] {
  const n = bars.length;
  const atr = new Array<number>(n).fill(0);
  if (n === 0) return atr;

  let prevAtr = bars[0].high - bars[0].low;
  atr[0] = prevAtr;

  for (let i = 1; i < n; i++) {
    const tr = Math.max(
      bars[i].high - bars[i].low,
      Math.abs(bars[i].high - bars[i - 1].close),
      Math.abs(bars[i].low - bars[i - 1].close)
    );
    if (i < period) {
      prevAtr = (prevAtr * i + tr) / (i + 1);
    } else {
      prevAtr = (prevAtr * (period - 1) + tr) / period;
    }
    atr[i] = prevAtr;
  }

  return atr;
}

/**
 * Non-repainting next-bar-open quantitative execution simulator.
 * Signals fired on bar `i` close enter at bar `i + 1` open (or bar `i` close if last bar),
 * using volatility-scaled ATR Stop Loss & R-Multiple Take Profit with realistic slippage/commission.
 */
export function runBacktest(
  bars: CandleBar[],
  signals: SignalEvent[],
  meta: { indicatorId: string; indicatorName: string; symbol: string; interval: Timeframe },
  config: BacktestConfig = {}
): BacktestMetrics {
  const slTpMode = config.slTpMode ?? 'structural';
  const atrPeriod = config.atrPeriod ?? 14;
  const atrStopMult = config.atrStopMult ?? 1.5;
  const riskReward = config.riskReward ?? 2.2;
  const maxHoldBars = config.maxHoldBars ?? 240;
  const commissionR = config.commissionR ?? 0.04; // Spread + slippage drag in R units

  const atr = computeAtrSeries(bars, atrPeriod);
  const signalMap = new Map<number, SignalEvent>();
  for (const s of signals) {
    // Keep latest signal on a bar if duplicate
    signalMap.set(s.barIndex, s);
  }

  const trades: TradeRecord[] = [];
  const equityCurve: Array<{ time: number; equityR: number; drawdownR: number }> = [];

  type ActivePos = {
    side: 'LONG' | 'SHORT';
    entryBar: number;
    entryTime: number;
    entryPrice: number;
    stopLoss: number;
    takeProfit: number;
    riskDist: number;
    label: string;
    rrRatio?: number;
    slReason?: string;
    tpReason?: string;
    mtfRegime?: SignalEvent['mtfRegime'];
  };

  let active: ActivePos | null = null;

  let equityR = 0;
  let peakR = 0;
  let maxDrawdownR = 0;
  let tradeId = 1;

  const closeActive = (
    pos: ActivePos,
    bar: CandleBar,
    barIdx: number,
    exitPrice: number,
    outcome: TradeRecord['outcome']
  ) => {
    const rawDelta =
      pos.side === 'LONG' ? exitPrice - pos.entryPrice : pos.entryPrice - exitPrice;
    const rMultiple =
      pos.riskDist > 0 ? rawDelta / pos.riskDist - commissionR : -commissionR;
    const pnlPct = (rawDelta / pos.entryPrice) * 100;

    equityR += rMultiple;
    if (equityR > peakR) peakR = equityR;
    const dd = peakR - equityR;
    if (dd > maxDrawdownR) maxDrawdownR = dd;

    trades.push({
      id: tradeId++,
      side: pos.side,
      entryTime: pos.entryTime,
      exitTime: bar.time,
      entryPrice: pos.entryPrice,
      exitPrice,
      stopLoss: pos.stopLoss,
      takeProfit: pos.takeProfit,
      outcome,
      rMultiple: Math.round(rMultiple * 100) / 100,
      pnlPct: Math.round(pnlPct * 1000) / 1000,
      barsHeld: barIdx - pos.entryBar,
      label: pos.label,
      rrRatio: pos.rrRatio,
      slReason: pos.slReason,
      tpReason: pos.tpReason,
      mtfRegime: pos.mtfRegime,
    });

    equityCurve.push({
      time: bar.time,
      equityR: Math.round(equityR * 100) / 100,
      drawdownR: -Math.round(dd * 100) / 100,
    });
  };

  for (let i = 1; i < bars.length; i++) {
    const bar = bars[i];
    const prevSig = signalMap.get(i - 1);

    // 1. Check active position exit
    if (active) {
      let exitPrice: number | null = null;
      let outcome: TradeRecord['outcome'] = 'OPEN';

      // 1a. Opposite signal from bar i-1 executes at bar[i].open (before intrabar movement)
      if (prevSig && prevSig.side !== active.side) {
        exitPrice = bar.open;
        outcome = 'SIGNAL_EXIT';
      } else if (active.side === 'LONG') {
        // 1b. Conservative intrabar check: stop-loss checked before take-profit
        if (bar.low <= active.stopLoss) {
          exitPrice = active.stopLoss;
          outcome = 'SL';
        } else if (bar.high >= active.takeProfit) {
          exitPrice = active.takeProfit;
          outcome = 'TP';
        }
      } else {
        if (bar.high >= active.stopLoss) {
          exitPrice = active.stopLoss;
          outcome = 'SL';
        } else if (bar.low <= active.takeProfit) {
          exitPrice = active.takeProfit;
          outcome = 'TP';
        }
      }

      if (exitPrice === null && i - active.entryBar >= maxHoldBars) {
        exitPrice = bar.close;
        outcome = 'SIGNAL_EXIT';
      }

      if (exitPrice !== null) {
        closeActive(active, bar, i, exitPrice, outcome);
        active = null;
      }
    }

    // 2. Check new entry triggered on previous bar close (strictly non-repainting at bar[i].open)
    if (!active && prevSig) {
      const barAtr = Math.max(atr[i - 1], bar.open * 0.0005);
      const entryPrice = bar.open;
      const useStructural =
        slTpMode === 'structural' &&
        typeof prevSig.stopLoss === 'number' &&
        typeof prevSig.takeProfit === 'number' &&
        ((prevSig.side === 'LONG' &&
          prevSig.stopLoss < entryPrice &&
          prevSig.takeProfit > entryPrice) ||
          (prevSig.side === 'SHORT' &&
            prevSig.stopLoss > entryPrice &&
            prevSig.takeProfit < entryPrice));

      let stopLoss: number;
      let takeProfit: number;
      let riskDist: number;

      if (useStructural) {
        stopLoss = prevSig.stopLoss!;
        takeProfit = prevSig.takeProfit!;
        riskDist = Math.max(Math.abs(entryPrice - stopLoss), bar.open * 0.0004);
      } else {
        riskDist = barAtr * atrStopMult;
        stopLoss =
          prevSig.side === 'LONG' ? entryPrice - riskDist : entryPrice + riskDist;
        takeProfit =
          prevSig.side === 'LONG'
            ? entryPrice + riskDist * riskReward
            : entryPrice - riskDist * riskReward;
      }

      const naturalRr =
        riskDist > 0 ? Math.round((Math.abs(takeProfit - entryPrice) / riskDist) * 100) / 100 : riskReward;

      const newPos: ActivePos = {
        side: prevSig.side,
        entryBar: i,
        entryTime: bar.time,
        entryPrice,
        stopLoss,
        takeProfit,
        riskDist,
        label: prevSig.label,
        rrRatio: naturalRr,
        slReason: useStructural ? prevSig.slReason : `Fixed ${atrStopMult.toFixed(1)}× ATR`,
        tpReason: useStructural ? prevSig.tpReason : `Fixed 1:${riskReward.toFixed(1)} R:R`,
        mtfRegime: useStructural ? prevSig.mtfRegime : undefined,
      };

      // 2b. Check entry-bar intrabar SL/TP immediately (conservative: SL before TP)
      let entryBarExit: number | null = null;
      let entryBarOutcome: TradeRecord['outcome'] = 'OPEN';
      if (newPos.side === 'LONG') {
        if (bar.low <= newPos.stopLoss) {
          entryBarExit = newPos.stopLoss;
          entryBarOutcome = 'SL';
        } else if (bar.high >= newPos.takeProfit) {
          entryBarExit = newPos.takeProfit;
          entryBarOutcome = 'TP';
        }
      } else {
        if (bar.high >= newPos.stopLoss) {
          entryBarExit = newPos.stopLoss;
          entryBarOutcome = 'SL';
        } else if (bar.low <= newPos.takeProfit) {
          entryBarExit = newPos.takeProfit;
          entryBarOutcome = 'TP';
        }
      }

      if (entryBarExit !== null) {
        closeActive(newPos, bar, i, entryBarExit, entryBarOutcome);
      } else {
        active = newPos;
      }
    }
  }

  // Mark-to-market open position at the end if still active
  if (active && bars.length > 0) {
    const lastBar = bars[bars.length - 1];
    const rawDelta =
      active.side === 'LONG'
        ? lastBar.close - active.entryPrice
        : active.entryPrice - lastBar.close;
    const rMultiple =
      active.riskDist > 0 ? rawDelta / active.riskDist - commissionR : 0;
    const pnlPct = (rawDelta / active.entryPrice) * 100;
    equityR += rMultiple;
    if (equityR > peakR) peakR = equityR;
    const dd = peakR - equityR;
    if (dd > maxDrawdownR) maxDrawdownR = dd;

    trades.push({
      id: tradeId++,
      side: active.side,
      entryTime: active.entryTime,
      exitTime: lastBar.time,
      entryPrice: active.entryPrice,
      exitPrice: lastBar.close,
      stopLoss: active.stopLoss,
      takeProfit: active.takeProfit,
      outcome: 'OPEN',
      rMultiple: Math.round(rMultiple * 100) / 100,
      pnlPct: Math.round(pnlPct * 1000) / 1000,
      barsHeld: bars.length - 1 - active.entryBar,
      label: active.label,
      rrRatio: active.rrRatio,
      slReason: active.slReason,
      tpReason: active.tpReason,
      mtfRegime: active.mtfRegime,
    });
    equityCurve.push({
      time: lastBar.time,
      equityR: Math.round(equityR * 100) / 100,
      drawdownR: -Math.round(dd * 100) / 100,
    });
  }

  const totalTrades = trades.length;
  const winTrades = trades.filter((t) => t.rMultiple > 0);
  const lossTrades = trades.filter((t) => t.rMultiple <= 0);
  const wins = winTrades.length;
  const losses = lossTrades.length;
  const grossWin = winTrades.reduce((s, t) => s + t.rMultiple, 0);
  const grossLoss = Math.abs(lossTrades.reduce((s, t) => s + t.rMultiple, 0));

  const avgWinR = wins > 0 ? grossWin / wins : 0;
  const avgLossR = losses > 0 ? grossLoss / losses : 0;

  let maxConsecWins = 0;
  let maxConsecLosses = 0;
  let curW = 0;
  let curL = 0;
  for (const t of trades) {
    if (t.rMultiple > 0) {
      curW++;
      curL = 0;
      if (curW > maxConsecWins) maxConsecWins = curW;
    } else {
      curL++;
      curW = 0;
      if (curL > maxConsecLosses) maxConsecLosses = curL;
    }
  }

  const winRate = totalTrades > 0 ? (wins / totalTrades) * 100 : 0;
  const profitFactor =
    grossLoss > 0 ? grossWin / grossLoss : grossWin > 0 ? 9.99 : 0;
  const expectancyR = totalTrades > 0 ? equityR / totalTrades : 0;
  const netReturnPct = trades.reduce((s, t) => s + t.pnlPct, 0);
  const avgBarsHeld =
    totalTrades > 0
      ? trades.reduce((s, t) => s + t.barsHeld, 0) / totalTrades
      : 0;

  let sharpeProxy = 0;
  if (totalTrades >= 3) {
    const mean = expectancyR;
    const variance =
      trades.reduce((acc, t) => acc + Math.pow(t.rMultiple - mean, 2), 0) /
      totalTrades;
    const std = Math.sqrt(variance);
    sharpeProxy = std > 0 ? (mean / std) * Math.sqrt(totalTrades) : 0;
  }

  return {
    indicatorId: meta.indicatorId,
    indicatorName: meta.indicatorName,
    symbol: meta.symbol,
    interval: meta.interval,
    totalTrades,
    wins,
    losses,
    winRate: Math.round(winRate * 10) / 10,
    profitFactor: Math.round(profitFactor * 100) / 100,
    expectancyR: Math.round(expectancyR * 100) / 100,
    netR: Math.round(equityR * 100) / 100,
    netReturnPct: Math.round(netReturnPct * 100) / 100,
    maxDrawdownR: Math.round(maxDrawdownR * 100) / 100,
    avgBarsHeld: Math.round(avgBarsHeld * 10) / 10,
    avgWinR: Math.round(avgWinR * 100) / 100,
    avgLossR: Math.round(avgLossR * 100) / 100,
    maxConsecWins,
    maxConsecLosses,
    sharpeProxy: Math.round(sharpeProxy * 100) / 100,
    equityCurve,
    trades: trades.reverse(),
  };
}
