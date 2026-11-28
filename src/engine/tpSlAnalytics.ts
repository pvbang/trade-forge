import type {
  CandleBar,
  SignalEvent,
  Timeframe,
  TpSlBucketStats,
  TpSlDashboardData,
  TpSlEvalMode,
  TpSlGroupStats,
  TpSlOrderRecord,
  TpSlOutcome,
  TpSlPipCurvePoint,
  TpSlProfile,
  TpSlScope,
  TpSlSideBreakdown,
} from '../types/trading';

export interface SignalEvalMeta {
  symbol: string;
  displayName: string;
  interval: Timeframe;
  decimals: number;
  pipSize: number;
}

function round1(v: number): number {
  return Math.round(v * 10) / 10;
}

function round2(v: number): number {
  return Math.round(v * 100) / 100;
}

/**
 * Evaluates every signal against subsequent OHLCV candles with ZERO artificial bar limit
 * and conservative intra-bar tie-breaking (if both SL and TP hit in the same candle, SL counts first).
 * Entry, SL, and TP are strictly the causal, non-repainting structural levels computed at signal bar close.
 */
export function evaluateSignalsForTpSlPips(
  bars: CandleBar[],
  signals: SignalEvent[],
  meta: SignalEvalMeta,
  evalMode: TpSlEvalMode = 'pure_tp_sl'
): TpSlOrderRecord[] {
  if (bars.length < 2 || signals.length === 0) return [];

  const sorted = [...signals].sort((a, b) => a.barIndex - b.barIndex);
  const lastIdx = bars.length - 1;
  const lastBar = bars[lastIdx];
  const pipSize = Math.max(meta.pipSize, 1e-9);

  const records: TpSlOrderRecord[] = [];

  for (let idx = 0; idx < sorted.length; idx++) {
    const s = sorted[idx];
    const entryIdx = Math.max(0, Math.min(lastIdx, s.barIndex));
    const entryPrice = typeof s.entryPrice === 'number' && Number.isFinite(s.entryPrice)
      ? s.entryPrice
      : bars[entryIdx].close;
    const stopLoss = s.stopLoss;
    const takeProfit = s.takeProfit;

    if (
      typeof stopLoss !== 'number' ||
      !Number.isFinite(stopLoss) ||
      typeof takeProfit !== 'number' ||
      !Number.isFinite(takeProfit)
    ) {
      continue;
    }

    const riskPrice = Math.max(Math.abs(entryPrice - stopLoss), 1e-9);
    const tpDistPips = round1(Math.abs(takeProfit - entryPrice) / pipSize);
    const slDistPips = round1(Math.abs(entryPrice - stopLoss) / pipSize);
    const rrRatio =
      typeof s.rrRatio === 'number' && Number.isFinite(s.rrRatio)
        ? round2(s.rrRatio)
        : round2(Math.abs(takeProfit - entryPrice) / riskPrice);

    // Next opposite-side signal bar (only used when evalMode === 'flip_exit')
    let nextOppositeBar = lastIdx + 1;
    if (evalMode === 'flip_exit') {
      for (let j = idx + 1; j < sorted.length; j++) {
        if (sorted[j].side !== s.side && sorted[j].barIndex > entryIdx) {
          nextOppositeBar = sorted[j].barIndex;
          break;
        }
      }
    }

    let outcome: TpSlOutcome = 'OPEN';
    let exitPrice = lastBar.close;
    let exitIdx = lastIdx;

    for (let k = entryIdx + 1; k <= lastIdx; k++) {
      const bk = bars[k];

      if (s.side === 'LONG') {
        // Conservative worst-case intra-bar order: SL checked before TP
        if (bk.low <= stopLoss) {
          outcome = 'SL';
          exitPrice = stopLoss;
          exitIdx = k;
          break;
        }
        if (bk.high >= takeProfit) {
          outcome = 'TP';
          exitPrice = takeProfit;
          exitIdx = k;
          break;
        }
      } else {
        if (bk.high >= stopLoss) {
          outcome = 'SL';
          exitPrice = stopLoss;
          exitIdx = k;
          break;
        }
        if (bk.low <= takeProfit) {
          outcome = 'TP';
          exitPrice = takeProfit;
          exitIdx = k;
          break;
        }
      }

      if (evalMode === 'flip_exit' && k === nextOppositeBar) {
        outcome = 'FLIP';
        exitPrice = bk.close;
        exitIdx = k;
        break;
      }
    }

    const signedDiff = s.side === 'LONG' ? exitPrice - entryPrice : entryPrice - exitPrice;
    const pnlPips = round1(signedDiff / pipSize);
    const rMultiple =
      outcome === 'TP'
        ? rrRatio
        : outcome === 'SL'
          ? -1
          : round2(signedDiff / riskPrice);

    records.push({
      seq: 0,
      symbol: meta.symbol,
      displayName: meta.displayName,
      interval: meta.interval,
      decimals: meta.decimals,
      pipSize: meta.pipSize,
      side: s.side,
      label: s.label,
      entryTime: bars[entryIdx].time,
      exitTime: bars[exitIdx].time,
      entryPrice,
      stopLoss,
      takeProfit,
      exitPrice,
      outcome,
      pnlPips,
      tpDistPips,
      slDistPips,
      rMultiple,
      rrRatio,
      barsHeld: Math.max(0, exitIdx - entryIdx),
      slReason: s.slReason || 'Cấu trúc bảo vệ',
      tpReason: s.tpReason || 'Thanh khoản đối ứng',
      mtfRegime: s.mtfRegime,
    });
  }

  return records;
}

function buildSideStats(list: TpSlOrderRecord[]): TpSlSideBreakdown {
  let tp = 0;
  let sl = 0;
  let flip = 0;
  let open = 0;
  let grossWinPips = 0;
  let grossLossPips = 0;
  let wins = 0;
  let closed = 0;

  for (const r of list) {
    if (r.outcome === 'OPEN') {
      open++;
      continue;
    }
    closed++;
    if (r.outcome === 'TP') tp++;
    else if (r.outcome === 'SL') sl++;
    else if (r.outcome === 'FLIP') flip++;

    if (r.pnlPips >= 0) {
      wins++;
      grossWinPips += r.pnlPips;
    } else {
      grossLossPips += Math.abs(r.pnlPips);
    }
  }

  return {
    total: list.length,
    tp,
    sl,
    flip,
    open,
    winRatePct: closed > 0 ? round1((wins / closed) * 100) : 0,
    netPips: round1(grossWinPips - grossLossPips),
    grossWinPips: round1(grossWinPips),
    grossLossPips: round1(grossLossPips),
  };
}

function buildGroupStats(
  orders: TpSlOrderRecord[],
  keyFn: (r: TpSlOrderRecord) => { key: string; label: string }
): TpSlGroupStats[] {
  const map = new Map<string, { label: string; rows: TpSlOrderRecord[] }>();
  for (const r of orders) {
    const { key, label } = keyFn(r);
    const existing = map.get(key);
    if (existing) existing.rows.push(r);
    else map.set(key, { label, rows: [r] });
  }

  const out: TpSlGroupStats[] = [];
  for (const [key, { label, rows }] of map.entries()) {
    let tp = 0;
    let sl = 0;
    let flip = 0;
    let open = 0;
    let wins = 0;
    let losses = 0;
    let grossWinPips = 0;
    let grossLossPips = 0;

    for (const r of rows) {
      if (r.outcome === 'OPEN') {
        open++;
        continue;
      }
      if (r.outcome === 'TP') tp++;
      else if (r.outcome === 'SL') sl++;
      else if (r.outcome === 'FLIP') flip++;

      if (r.pnlPips >= 0) {
        wins++;
        grossWinPips += r.pnlPips;
      } else {
        losses++;
        grossLossPips += Math.abs(r.pnlPips);
      }
    }

    const closed = wins + losses;
    out.push({
      key,
      label,
      total: rows.length,
      tp,
      sl,
      flip,
      open,
      winRatePct: closed > 0 ? round1((wins / closed) * 100) : 0,
      netPips: round1(grossWinPips - grossLossPips),
      grossWinPips: round1(grossWinPips),
      grossLossPips: round1(grossLossPips),
      avgWinPips: wins > 0 ? round1(grossWinPips / wins) : 0,
      avgLossPips: losses > 0 ? round1(grossLossPips / losses) : 0,
    });
  }

  return out.sort((a, b) => b.netPips - a.netPips);
}

/**
 * Slices up to the last `targetSignals` chronologically and computes full TP/SL counts,
 * Net/Gross Pips, Drawdown, Streaks, Per-100-Trade Consistency Buckets, and Pip Equity Curve.
 */
export function aggregateTpSlDashboard(
  rawOrders: TpSlOrderRecord[],
  meta: {
    symbol: string;
    displayName: string;
    interval: Timeframe;
    scope: TpSlScope;
    evalMode: TpSlEvalMode;
    tpSlProfile?: TpSlProfile;
    indicatorId: string;
    indicatorName: string;
    targetSignals: number;
    barsScanned: number;
    historyLimited: boolean;
    historyNote?: string;
    elapsedMs: number;
  }
): TpSlDashboardData {
  // Sort chronologically (oldest -> newest) and slice the most recent `targetSignals`
  const sortedAsc = [...rawOrders].sort((a, b) => a.entryTime - b.entryTime);
  const slicedAsc = sortedAsc.slice(-meta.targetSignals).map((row, idx) => ({
    ...row,
    seq: idx + 1,
  }));

  let tpCount = 0;
  let slCount = 0;
  let flipCount = 0;
  let openCount = 0;
  let winTrades = 0;
  let lossTrades = 0;

  let grossWinPips = 0;
  let grossLossPips = 0;
  let floatingPips = 0;
  let bestTradePips = 0;
  let worstTradePips = 0;
  let netR = 0;
  let rrSum = 0;
  let barsHeldSum = 0;

  let curWinStreak = 0;
  let curLossStreak = 0;
  let maxWinStreak = 0;
  let maxLossStreak = 0;

  let cumPips = 0;
  let peakPips = 0;
  let maxDrawdownPips = 0;

  const fullCurve: TpSlPipCurvePoint[] = [];

  for (const r of slicedAsc) {
    rrSum += r.rrRatio;

    if (r.outcome === 'OPEN') {
      openCount++;
      floatingPips += r.pnlPips;
      continue;
    }

    barsHeldSum += r.barsHeld;
    netR += r.rMultiple;

    if (r.outcome === 'TP') tpCount++;
    else if (r.outcome === 'SL') slCount++;
    else if (r.outcome === 'FLIP') flipCount++;

    if (r.pnlPips >= 0) {
      winTrades++;
      grossWinPips += r.pnlPips;
      if (r.pnlPips > bestTradePips) bestTradePips = r.pnlPips;
      curWinStreak++;
      curLossStreak = 0;
      if (curWinStreak > maxWinStreak) maxWinStreak = curWinStreak;
    } else {
      lossTrades++;
      grossLossPips += Math.abs(r.pnlPips);
      if (r.pnlPips < worstTradePips) worstTradePips = r.pnlPips;
      curLossStreak++;
      curWinStreak = 0;
      if (curLossStreak > maxLossStreak) maxLossStreak = curLossStreak;
    }

    cumPips = round1(cumPips + r.pnlPips);
    if (cumPips > peakPips) peakPips = cumPips;
    const dd = round1(Math.max(0, peakPips - cumPips));
    if (dd > maxDrawdownPips) maxDrawdownPips = dd;

    fullCurve.push({
      seq: r.seq,
      time: r.exitTime,
      cumPips,
      drawdownPips: dd,
      deltaPips: r.pnlPips,
      outcome: r.outcome,
      symbol: r.symbol,
    });
  }

  // Downsample curve gently only if > 260 points while always preserving final point
  let pipCurve = fullCurve;
  if (fullCurve.length > 260) {
    const step = fullCurve.length / 240;
    const sampled: TpSlPipCurvePoint[] = [];
    for (let i = 0; i < 240; i++) {
      const idx = Math.min(fullCurve.length - 1, Math.floor(i * step));
      sampled.push(fullCurve[idx]);
    }
    const lastPt = fullCurve[fullCurve.length - 1];
    if (sampled[sampled.length - 1] !== lastPt) sampled.push(lastPt);
    pipCurve = sampled;
  }

  // Per-bucket breakdown (100 orders per bucket for >= 200 orders, else adaptive 20/25/50)
  const total = slicedAsc.length;
  const bucketSize = total >= 400 ? 100 : total >= 160 ? 50 : total >= 60 ? 20 : Math.max(10, total);
  const byBucket: TpSlBucketStats[] = [];
  for (let start = 0; start < total; start += bucketSize) {
    const slice = slicedAsc.slice(start, Math.min(total, start + bucketSize));
    if (slice.length === 0) continue;
    let bTp = 0;
    let bSl = 0;
    let bFlip = 0;
    let bOpen = 0;
    let bWins = 0;
    let bClosed = 0;
    let bNet = 0;

    for (const r of slice) {
      if (r.outcome === 'OPEN') {
        bOpen++;
        continue;
      }
      bClosed++;
      if (r.outcome === 'TP') bTp++;
      else if (r.outcome === 'SL') bSl++;
      else if (r.outcome === 'FLIP') bFlip++;
      if (r.pnlPips >= 0) bWins++;
      bNet += r.pnlPips;
    }

    const fromSeq = slice[0].seq;
    const toSeq = slice[slice.length - 1].seq;
    byBucket.push({
      label: `#${fromSeq}–${toSeq}`,
      fromSeq,
      toSeq,
      total: slice.length,
      tp: bTp,
      sl: bSl,
      flip: bFlip,
      open: bOpen,
      winRatePct: bClosed > 0 ? round1((bWins / bClosed) * 100) : 0,
      netPips: round1(bNet),
    });
  }

  const closedCount = winTrades + lossTrades;
  const netPips = round1(grossWinPips - grossLossPips);
  const winRatePct = closedCount > 0 ? round1((winTrades / closedCount) * 100) : 0;
  const avgWinPips = winTrades > 0 ? round1(grossWinPips / winTrades) : 0;
  const avgLossPips = lossTrades > 0 ? round1(grossLossPips / lossTrades) : 0;
  const expectancyPips = closedCount > 0 ? round1(netPips / closedCount) : 0;
  const profitFactorPips =
    grossLossPips > 0 ? round2(grossWinPips / grossLossPips) : grossWinPips > 0 ? 99.9 : 0;

  return {
    symbol: meta.symbol,
    displayName: meta.displayName,
    interval: meta.interval,
    scope: meta.scope,
    evalMode: meta.evalMode,
    tpSlProfile: meta.tpSlProfile,
    indicatorId: meta.indicatorId,
    indicatorName: meta.indicatorName,
    targetSignals: meta.targetSignals,
    totalSignals: total,
    barsScanned: meta.barsScanned,
    historyLimited: meta.historyLimited,
    historyNote: meta.historyNote,
    dateFrom: total > 0 ? slicedAsc[0].entryTime : null,
    dateTo: total > 0 ? slicedAsc[total - 1].entryTime : null,
    elapsedMs: Math.round(meta.elapsedMs),
    tpCount,
    slCount,
    flipCount,
    openCount,
    closedCount,
    winRatePct,
    netPips,
    grossWinPips: round1(grossWinPips),
    grossLossPips: round1(grossLossPips),
    floatingPips: round1(floatingPips),
    avgWinPips,
    avgLossPips,
    expectancyPips,
    profitFactorPips,
    maxDrawdownPips: round1(maxDrawdownPips),
    bestTradePips: round1(bestTradePips),
    worstTradePips: round1(worstTradePips),
    netR: round2(netR),
    avgRR: total > 0 ? round2(rrSum / total) : 0,
    maxWinStreak,
    maxLossStreak,
    avgBarsHeld: closedCount > 0 ? round1(barsHeldSum / closedCount) : 0,
    longStats: buildSideStats(slicedAsc.filter((r) => r.side === 'LONG')),
    shortStats: buildSideStats(slicedAsc.filter((r) => r.side === 'SHORT')),
    byBucket,
    bySymbol: buildGroupStats(slicedAsc, (r) => ({ key: r.symbol, label: r.displayName })),
    byTimeframe: buildGroupStats(slicedAsc, (r) => ({
      key: r.interval,
      label: r.interval.toUpperCase(),
    })),
    pipCurve,
    orders: slicedAsc.slice().reverse(), // Newest first for ledger
  };
}
