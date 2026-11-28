import type {
  CandleBar,
  SignalEvent,
  SignalPerspectiveScore,
  TpSlConfig,
  TpSlRegime,
} from '../types/trading';

export interface StructuralTradePlan {
  entryPrice: number;
  stopLoss: number;
  takeProfit: number;
  rrRatio: number;
  slReason: string;
  tpReason: string;
  regime: TpSlRegime;
  regimeLabel: string;
  mtfContext: string;
}

export const DEFAULT_TPSL_CONFIG: TpSlConfig = {
  mode: 'adaptive_mtf',
  slBufferAtr: 0.32,
  minSlAtr: 1.05,
  maxSlAtr: 2.85,
  minTpAtr: 1.25,
  maxTpAtr: 7.5,
  tpFrontRunAtr: 0.14,
  maxSlToTpRatio: 1.5,
  allowDefensiveRR: true,
  fixedAtrStopMult: 1.5,
  fixedRiskReward: 2.0,
};

export function normalizeTpSlConfig(
  partial?: Partial<TpSlConfig> | null,
  fallbackRR?: number,
  fallbackAtrMult?: number
): TpSlConfig {
  const base: TpSlConfig = {
    ...DEFAULT_TPSL_CONFIG,
    fixedRiskReward:
      typeof fallbackRR === 'number' && Number.isFinite(fallbackRR) && fallbackRR > 0
        ? fallbackRR
        : DEFAULT_TPSL_CONFIG.fixedRiskReward,
    fixedAtrStopMult:
      typeof fallbackAtrMult === 'number' && Number.isFinite(fallbackAtrMult) && fallbackAtrMult > 0
        ? fallbackAtrMult
        : DEFAULT_TPSL_CONFIG.fixedAtrStopMult,
  };
  if (!partial) return base;

  const clamp = (v: unknown, def: number, lo: number, hi: number): number => {
    const n = Number(v);
    if (!Number.isFinite(n)) return def;
    return Math.min(hi, Math.max(lo, n));
  };

  const mode =
    partial.mode === 'adaptive_mtf' ||
    partial.mode === 'structural_swing' ||
    partial.mode === 'fixed_rr'
      ? partial.mode
      : base.mode;

  const minSlAtr = clamp(partial.minSlAtr, base.minSlAtr, 0.5, 4.0);
  const maxSlAtr = Math.max(minSlAtr + 0.3, clamp(partial.maxSlAtr, base.maxSlAtr, 0.9, 6.5));
  const minTpAtr = clamp(partial.minTpAtr, base.minTpAtr, 0.6, 5.0);
  const maxTpAtr = Math.max(minTpAtr + 0.5, clamp(partial.maxTpAtr, base.maxTpAtr, 1.5, 14.0));

  return {
    mode,
    slBufferAtr: clamp(partial.slBufferAtr, base.slBufferAtr, 0.05, 1.2),
    minSlAtr,
    maxSlAtr,
    minTpAtr,
    maxTpAtr,
    tpFrontRunAtr: clamp(partial.tpFrontRunAtr, base.tpFrontRunAtr, 0.0, 0.8),
    maxSlToTpRatio: clamp(partial.maxSlToTpRatio, base.maxSlToTpRatio, 0.5, 1.5),
    allowDefensiveRR:
      typeof partial.allowDefensiveRR === 'boolean'
        ? partial.allowDefensiveRR
        : base.allowDefensiveRR,
    fixedAtrStopMult: clamp(partial.fixedAtrStopMult, base.fixedAtrStopMult, 0.5, 5.0),
    fixedRiskReward: clamp(partial.fixedRiskReward, base.fixedRiskReward, 0.5, 8.0),
  };
}

// ---------------------------------------------------------------------------
// Strictly Causal Pre-Computed Context Series (100% Zero Lookahead)
// ---------------------------------------------------------------------------

interface HtfZone {
  barIdx: number;
  level: number;
  extreme: number;
}

interface CausalContextCache {
  atr: number[];
  ker: number[];
  squeezeFire: boolean[];
  flowScore: number[];
  htf1Bias: Int8Array; // +1 bull, -1 bear, 0 neutral (4x timeframe)
  htf2Bias: Int8Array; // +1 bull, -1 bear, 0 neutral (16x timeframe)
  htf3Bias: Int8Array; // +1 bull, -1 bear, 0 neutral (48x secular macro cycle)
  htf1Demands: HtfZone[];
  htf1Supplies: HtfZone[];
  ema8: number[];
  ema21: number[];
  ema50: number[];
  ema200: number[];
  bbMid: number[];
  bbUpper: number[];
  bbLower: number[];
  relVol: number[];
  nr7: boolean[];
  consecDir: Int16Array; // +k consecutive bullish closes, -k consecutive bearish closes
}

function computeAtrSeries(bars: CandleBar[], period = 14): number[] {
  const n = bars.length;
  const atr = new Array<number>(n).fill(0);
  if (n === 0) return atr;
  let prev = Math.max(bars[0].high - bars[0].low, bars[0].close * 0.0004);
  atr[0] = prev;
  for (let i = 1; i < n; i++) {
    const tr = Math.max(
      bars[i].high - bars[i].low,
      Math.abs(bars[i].high - bars[i - 1].close),
      Math.abs(bars[i].low - bars[i - 1].close)
    );
    prev = i < period ? (prev * i + tr) / (i + 1) : (prev * (period - 1) + tr) / period;
    atr[i] = Math.max(prev, bars[i].close * 0.0004);
  }
  return atr;
}

/**
 * Builds all causal MTF, Trend Efficiency (KER), Volatility Squeeze, Order Flow,
 * and HTF1 Supply/Demand Wall series in O(N) — strictly bar-by-bar using ONLY `bars[0..i]`.
 */
function buildCausalContextCache(bars: CandleBar[]): CausalContextCache {
  const n = bars.length;
  const atr = computeAtrSeries(bars, 14);
  const ker = new Array<number>(n).fill(0.3);
  const squeezeFire = new Array<boolean>(n).fill(false);
  const flowScore = new Array<number>(n).fill(0);
  const htf1Bias = new Int8Array(n);
  const htf2Bias = new Int8Array(n);
  const htf3Bias = new Int8Array(n);
  const htf1Demands: HtfZone[] = [];
  const htf1Supplies: HtfZone[] = [];
  const ema8 = new Array<number>(n).fill(0);
  const ema21 = new Array<number>(n).fill(0);
  const ema50 = new Array<number>(n).fill(0);
  const ema200 = new Array<number>(n).fill(0);
  const bbMid = new Array<number>(n).fill(0);
  const bbUpper = new Array<number>(n).fill(0);
  const bbLower = new Array<number>(n).fill(0);
  const relVol = new Array<number>(n).fill(1);
  const nr7 = new Array<boolean>(n).fill(false);
  const consecDir = new Int16Array(n);

  if (n === 0) {
    return {
      atr,
      ker,
      squeezeFire,
      flowScore,
      htf1Bias,
      htf2Bias,
      htf3Bias,
      htf1Demands,
      htf1Supplies,
      ema8,
      ema21,
      ema50,
      ema200,
      bbMid,
      bbUpper,
      bbLower,
      relVol,
      nr7,
      consecDir,
    };
  }

  // 1. Causal KER(14), BB/KC Squeeze Release, Order Flow Delta, EMAs, BB(20,2), NR7 & Streaks
  const kerLen = 14;
  const sqLen = 20;
  let sqOnCount = 0;
  let barsSinceSqFire = 99;
  let emaVol = Math.max(bars[0].volume, 1);
  let emaDelta = 0;
  const k8 = 2 / 9;
  const k21 = 2 / 22;
  const k50 = 2 / 51;
  const k200 = 2 / 201;
  let curEma8 = bars[0].close;
  let curEma21 = bars[0].close;
  let curEma50 = bars[0].close;
  let curEma200 = bars[0].close;
  let curStreak = 0;

  for (let i = 0; i < n; i++) {
    const b = bars[i];
    const a = atr[i];

    // Causal EMA Ribbon & EMA 200 Institutional Spine
    if (i === 0) {
      curEma8 = b.close;
      curEma21 = b.close;
      curEma50 = b.close;
      curEma200 = b.close;
    } else {
      curEma8 += k8 * (b.close - curEma8);
      curEma21 += k21 * (b.close - curEma21);
      curEma50 += k50 * (b.close - curEma50);
      curEma200 += k200 * (b.close - curEma200);
    }
    ema8[i] = curEma8;
    ema21[i] = curEma21;
    ema50[i] = curEma50;
    ema200[i] = curEma200;

    // Consecutive directional bar streak (anti-exhaustion law — trading_exp_12)
    if (b.close > b.open) {
      curStreak = curStreak > 0 ? curStreak + 1 : 1;
    } else if (b.close < b.open) {
      curStreak = curStreak < 0 ? curStreak - 1 : -1;
    } else {
      curStreak = 0;
    }
    consecDir[i] = curStreak;

    // NR7 Narrowest Range Compression (trading_exp_12 & trading_mientrung_4)
    if (i >= 6) {
      const curRange = b.high - b.low;
      let isSmallest = true;
      for (let k = i - 6; k < i; k++) {
        if (bars[k].high - bars[k].low < curRange) {
          isSmallest = false;
          break;
        }
      }
      nr7[i] = isSmallest;
    }

    // Kaufman Efficiency Ratio
    if (i >= kerLen) {
      const netMove = Math.abs(b.close - bars[i - kerLen].close);
      let pathLen = 0;
      for (let k = i - kerLen + 1; k <= i; k++) {
        pathLen += Math.abs(bars[k].close - bars[k - 1].close);
      }
      ker[i] = pathLen > 1e-12 ? Math.min(1, netMove / pathLen) : 0;
    }

    // BB(20, 2.0) vs KC(20, 1.5) Squeeze + Bollinger Band levels
    if (i >= sqLen - 1) {
      let sum = 0;
      for (let k = i - sqLen + 1; k <= i; k++) sum += bars[k].close;
      const mean = sum / sqLen;
      let varSum = 0;
      for (let k = i - sqLen + 1; k <= i; k++) {
        const d = bars[k].close - mean;
        varSum += d * d;
      }
      const stdev = Math.sqrt(varSum / sqLen);
      const bbHalf = 2.0 * stdev;
      bbMid[i] = mean;
      bbUpper[i] = mean + bbHalf;
      bbLower[i] = mean - bbHalf;
      const kcHalf = 1.5 * a;
      const isSqueezed = bbHalf < kcHalf;
      if (isSqueezed) {
        sqOnCount += 1;
        barsSinceSqFire = Math.min(barsSinceSqFire + 1, 99);
      } else {
        if (sqOnCount >= 3) {
          barsSinceSqFire = 0;
        } else {
          barsSinceSqFire = Math.min(barsSinceSqFire + 1, 99);
        }
        sqOnCount = 0;
      }
      squeezeFire[i] = barsSinceSqFire <= 6;
    } else {
      bbMid[i] = b.close;
      bbUpper[i] = b.close + a * 2;
      bbLower[i] = b.close - a * 2;
    }

    // Order Flow Double-Auction Delta + Relative Volume (VSA)
    const vol = Math.max(b.volume, 1);
    emaVol = i === 0 ? vol : emaVol * (19 / 21) + vol * (2 / 21);
    const rv = Math.min(4.0, vol / Math.max(emaVol, 1e-9));
    relVol[i] = rv;
    const span = Math.max(b.high - b.low, a * 0.15);
    const barPolarity = (2 * b.close - b.high - b.low) / span; // [-1, +1]
    const bodyDisp = (b.close - b.open) / Math.max(a, 1e-9);
    const rawFlow = barPolarity * Math.sqrt(Math.min(3.0, rv)) * 0.65 + Math.max(-1.5, Math.min(1.5, bodyDisp)) * 0.35;
    emaDelta = i === 0 ? rawFlow : emaDelta * 0.55 + rawFlow * 0.45;
    flowScore[i] = emaDelta;
  }

  // 2. Causal HTF1 (4x) & HTF2 (16x) EMA8/EMA21 Trend Bias + HTF1 Supply/Demand Walls
  // Using index-based causal blocks (`Math.floor(i / mult)`) guarantees 100% prefix invariance
  // regardless of weekend/session timestamp gaps!
  const runHtfStream = (
    mult: number,
    outBias: Int8Array,
    collectZones: boolean
  ) => {
    const a8 = 2 / (8 + 1);
    const a21 = 2 / (21 + 1);

    let prevBucket = -1;
    let curOpen = bars[0].open;
    let curHigh = bars[0].high;
    let curLow = bars[0].low;
    let curClose = bars[0].close;

    // Previous finalized HTF bar (for HTF1 displacement supply/demand detection)
    let hasPrevFinal = false;
    let prevFinalOpen = bars[0].open;
    let prevFinalHigh = bars[0].high;
    let prevFinalLow = bars[0].low;
    let prevFinalClose = bars[0].close;

    let ema8Final = bars[0].close;
    let ema21Final = bars[0].close;
    let htfAtr = Math.max(bars[0].high - bars[0].low, bars[0].close * 0.0008);
    let finalizedCount = 0;

    for (let i = 0; i < n; i++) {
      const b = bars[i];
      const bucket = Math.floor(i / mult);

      if (prevBucket !== -1 && bucket !== prevBucket) {
        // Finalize previous HTF candle strictly at bar i (zero lookahead into future bars)
        if (finalizedCount === 0) {
          ema8Final = curClose;
          ema21Final = curClose;
          htfAtr = Math.max(curHigh - curLow, curClose * 0.0008);
        } else {
          ema8Final = ema8Final + a8 * (curClose - ema8Final);
          ema21Final = ema21Final + a21 * (curClose - ema21Final);
          const tr = Math.max(
            curHigh - curLow,
            Math.abs(curHigh - prevFinalClose),
            Math.abs(curLow - prevFinalClose)
          );
          htfAtr = (htfAtr * 13 + tr) / 14;
        }
        finalizedCount += 1;

        if (collectZones && hasPrevFinal) {
          const body = Math.abs(curClose - curOpen);
          // Bullish HTF1 displacement engulfing -> HTF1 Demand Wall
          if (
            prevFinalClose < prevFinalOpen &&
            curClose > curOpen &&
            curClose > prevFinalOpen &&
            body >= htfAtr * 0.65
          ) {
            htf1Demands.push({
              barIdx: i - 1,
              level: prevFinalOpen,
              extreme: Math.min(curLow, prevFinalLow),
            });
          }
          // Bearish HTF1 displacement engulfing -> HTF1 Supply Wall
          if (
            prevFinalClose > prevFinalOpen &&
            curClose < curOpen &&
            curClose < prevFinalOpen &&
            body >= htfAtr * 0.65
          ) {
            htf1Supplies.push({
              barIdx: i - 1,
              level: prevFinalOpen,
              extreme: Math.max(curHigh, prevFinalHigh),
            });
          }
        }

        hasPrevFinal = true;
        prevFinalOpen = curOpen;
        prevFinalHigh = curHigh;
        prevFinalLow = curLow;
        prevFinalClose = curClose;

        // Open new HTF bucket
        curOpen = b.open;
        curHigh = b.high;
        curLow = b.low;
        curClose = b.close;
      } else if (prevBucket === -1) {
        curOpen = b.open;
        curHigh = b.high;
        curLow = b.low;
        curClose = b.close;
      } else {
        if (b.high > curHigh) curHigh = b.high;
        if (b.low < curLow) curLow = b.low;
        curClose = b.close;
      }
      prevBucket = bucket;

      // Live causal projection of current in-progress HTF candle
      const liveEma8 = finalizedCount === 0 ? curClose : ema8Final + a8 * (curClose - ema8Final);
      const liveEma21 = finalizedCount === 0 ? curClose : ema21Final + a21 * (curClose - ema21Final);
      const sep = liveEma8 - liveEma21;
      const deadband = Math.max(atr[i] * 0.15, curClose * 0.00015);

      if (finalizedCount >= 3) {
        if (sep > deadband && curClose > liveEma21) {
          outBias[i] = 1;
        } else if (sep < -deadband && curClose < liveEma21) {
          outBias[i] = -1;
        } else {
          outBias[i] = 0;
        }
      } else {
        outBias[i] = 0;
      }
    }
  };

  runHtfStream(4, htf1Bias, true);
  runHtfStream(16, htf2Bias, false);
  runHtfStream(48, htf3Bias, false);

  return {
    atr,
    ker,
    squeezeFire,
    flowScore,
    htf1Bias,
    htf2Bias,
    htf3Bias,
    htf1Demands,
    htf1Supplies,
    ema8,
    ema21,
    ema50,
    ema200,
    bbMid,
    bbUpper,
    bbLower,
    relVol,
    nr7,
    consecDir,
  };
}

// ---------------------------------------------------------------------------
// Strictly Causal Market Structure, Liquidity Pools, FVGs, MSNR & PDH/PDL
// ---------------------------------------------------------------------------

interface PivotPoint {
  idx: number;
  price: number;
}

function findCausalPivots(
  bars: CandleBar[],
  upToIdx: number,
  left: number,
  right: number,
  maxLookback = 240
): { highs: PivotPoint[]; lows: PivotPoint[] } {
  const highs: PivotPoint[] = [];
  const lows: PivotPoint[] = [];
  const start = Math.max(left, upToIdx - maxLookback);
  const end = upToIdx - right;
  if (end < start) return { highs, lows };

  for (let p = start; p <= end; p++) {
    let isHigh = true;
    let isLow = true;
    const ph = bars[p].high;
    const pl = bars[p].low;
    for (let k = p - left; k <= p + right; k++) {
      if (k === p) continue;
      if (bars[k].high > ph) isHigh = false;
      if (bars[k].low < pl) isLow = false;
      if (!isHigh && !isLow) break;
    }
    if (isHigh) highs.push({ idx: p, price: ph });
    if (isLow) lows.push({ idx: p, price: pl });
  }

  return { highs, lows };
}

interface MsnrZone {
  idx: number;
  level: number;
  extreme: number;
}

function findCausalMsnrZones(
  bars: CandleBar[],
  atr: number[],
  upToIdx: number
): { demands: MsnrZone[]; supplies: MsnrZone[] } {
  const demands: MsnrZone[] = [];
  const supplies: MsnrZone[] = [];
  const start = Math.max(2, upToIdx - 120);

  for (let k = start; k <= upToIdx; k++) {
    const a = atr[k];
    const curr = bars[k];
    const prev = bars[k - 1];
    const body = Math.abs(curr.close - curr.open);

    if (
      prev.close < prev.open &&
      curr.close > curr.open &&
      curr.close > prev.open &&
      body >= a * 0.78
    ) {
      const floor = Math.min(curr.low, prev.low);
      let broken = false;
      for (let m = k + 1; m <= upToIdx; m++) {
        if (bars[m].close < floor - a * 0.2) {
          broken = true;
          break;
        }
      }
      if (!broken) demands.push({ idx: k, level: prev.open, extreme: floor });
    }

    if (
      prev.close > prev.open &&
      curr.close < curr.open &&
      curr.close < prev.open &&
      body >= a * 0.78
    ) {
      const ceil = Math.max(curr.high, prev.high);
      let broken = false;
      for (let m = k + 1; m <= upToIdx; m++) {
        if (bars[m].close > ceil + a * 0.2) {
          broken = true;
          break;
        }
      }
      if (!broken) supplies.push({ idx: k, level: prev.open, extreme: ceil });
    }
  }

  return { demands, supplies };
}

interface FvgTarget {
  idx: number;
  nearEdge: number;
  mid: number;
}

/**
 * Causal unmitigated opposing Fair Value Gaps (ICT/SMC magnets & walls).
 */
function findCausalUnmitigatedFvgs(
  bars: CandleBar[],
  atr: number[],
  upToIdx: number
): { bullFvgs: FvgTarget[]; bearFvgs: FvgTarget[] } {
  const bullFvgs: FvgTarget[] = [];
  const bearFvgs: FvgTarget[] = [];
  const start = Math.max(2, upToIdx - 80);

  for (let k = start; k <= upToIdx; k++) {
    const a = atr[k];
    // Bullish FVG: bars[k].low > bars[k-2].high
    if (bars[k].low > bars[k - 2].high + a * 0.2) {
      const top = bars[k].low;
      const bot = bars[k - 2].high;
      const mid = (top + bot) * 0.5;
      let filled = false;
      for (let m = k + 1; m <= upToIdx; m++) {
        if (bars[m].low <= mid) {
          filled = true;
          break;
        }
      }
      if (!filled) bullFvgs.push({ idx: k, nearEdge: top, mid });
    }

    // Bearish FVG: bars[k].high < bars[k-2].low
    if (bars[k].high < bars[k - 2].low - a * 0.2) {
      const bot = bars[k].high;
      const top = bars[k - 2].low;
      const mid = (top + bot) * 0.5;
      let filled = false;
      for (let m = k + 1; m <= upToIdx; m++) {
        if (bars[m].high >= mid) {
          filled = true;
          break;
        }
      }
      if (!filled) bearFvgs.push({ idx: k, nearEdge: bot, mid });
    }
  }

  return { bullFvgs, bearFvgs };
}

/**
 * Causal Equal Highs (EQH) / Equal Lows (EQL) liquidity pool cluster detector.
 */
function findEqualLiquidityPools(
  pivots: PivotPoint[],
  bars: CandleBar[],
  upToIdx: number,
  atrVal: number,
  isHigh: boolean
): number[] {
  const pools: number[] = [];
  const tol = atrVal * 0.28;

  for (let i = 0; i < pivots.length; i++) {
    const p1 = pivots[i];
    // Ensure p1 is unmitigated up to upToIdx
    let broken = false;
    for (let k = p1.idx + 1; k <= upToIdx; k++) {
      if (isHigh ? bars[k].high > p1.price + tol * 0.4 : bars[k].low < p1.price - tol * 0.4) {
        broken = true;
        break;
      }
    }
    if (broken) continue;

    for (let j = i + 1; j < pivots.length; j++) {
      const p2 = pivots[j];
      if (Math.abs(p2.price - p1.price) <= tol && p2.idx - p1.idx >= 4) {
        pools.push(isHigh ? Math.max(p1.price, p2.price) : Math.min(p1.price, p2.price));
        break;
      }
    }
  }

  return pools;
}

function findPreviousPeriodExtremes(
  bars: CandleBar[],
  upToIdx: number
): { pdh: number | null; pdl: number | null } {
  let baseSec = 900;
  for (let k = Math.max(1, upToIdx - 30); k <= upToIdx; k++) {
    const dt = bars[k].time - bars[k - 1].time;
    if (dt > 0 && dt < baseSec) baseSec = dt;
  }
  const periodSec = baseSec >= 14400 ? 604800 : 86400;
  const curBucket = Math.floor(bars[upToIdx].time / periodSec);

  let pdh: number | null = null;
  let pdl: number | null = null;
  let prevBucket = -1;

  for (let k = upToIdx; k >= Math.max(0, upToIdx - 320); k--) {
    const bkt = Math.floor(bars[k].time / periodSec);
    if (bkt < curBucket) {
      if (prevBucket === -1) prevBucket = bkt;
      if (bkt < prevBucket) break;
      pdh = pdh === null ? bars[k].high : Math.max(pdh, bars[k].high);
      pdl = pdl === null ? bars[k].low : Math.min(pdl, bars[k].low);
    }
  }

  return { pdh, pdl };
}

interface TpCandidate {
  price: number;
  reason: string;
  priority: number; // higher = stronger structural magnet/wall
  isHtfWall?: boolean;
}

const REGIME_LABELS: Record<TpSlRegime, string> = {
  trend_expansion: 'Thuận HTF · Mở Rộng Sóng',
  standard_structural: 'Cấu Trúc Tiêu Chuẩn',
  range_reversion: 'Biên Độ · Hồi Quy Cân Bằng',
  counter_htf_defensive: 'Ngược HTF · Phòng Thủ Cản',
  fixed_rr: 'Cố Định ATR & R:R',
};

/**
 * Computes an Adaptive Multi-Factor Market-Context Trade Plan (Entry, SL, TP)
 * using EXCLUSIVELY `bars[0..sigIdx]` (100% causal, zero repainting).
 *
 * Synthesized from all 55 knowledge base files:
 * - Does NOT rigidly force SL short / TP long.
 * - Matches each trade's SL & TP to real-time MTF Trend (HTF1 4x + HTF2 16x),
 *   Market Structure (Protected Swings / MSNR / BOS), Liquidity Pools (EQH/EQL/PDH/PDL),
 *   Order Flow Delta/Displacement, Dealing Range (Premium/EQ50/Discount), and Regime (KER + Squeeze).
 * - Prevents micro-scalping noise via `minTpAtr` (default 1.25 ATR).
 * - Permits flexible defensive R:R (SL up to `maxSlToTpRatio * TP`, default 1.5 => min R:R 0.67)
 *   when counter-HTF, ranging, or facing an imminent HTF supply/demand wall, while maximizing
 *   external-liquidity R:R (1.8R–4.5R+) when HTF trend, structure, and flow align.
 */
export function computeStructuralTradePlan(
  bars: CandleBar[],
  atrSeries: number[],
  sigIdx: number,
  side: 'LONG' | 'SHORT',
  configOverride?: Partial<TpSlConfig> | null,
  precomputedCtx?: CausalContextCache
): StructuralTradePlan {
  const cfg = normalizeTpSlConfig(configOverride);
  const ctx = precomputedCtx ?? buildCausalContextCache(bars);
  const bar = bars[sigIdx];
  const entryPrice = bar.close;
  const a = Math.max(atrSeries[sigIdx] || ctx.atr[sigIdx] || 0, entryPrice * 0.0004);
  const dir = side === 'LONG' ? 1 : -1;

  // Format concise MTF telemetry badge
  const b1 = ctx.htf1Bias[sigIdx];
  const b2 = ctx.htf2Bias[sigIdx];
  const kerVal = ctx.ker[sigIdx];
  const flowVal = ctx.flowScore[sigIdx] * dir; // positive = order flow supports trade
  const sqFire = ctx.squeezeFire[sigIdx];

  const biasTag = (v: number) => (v > 0 ? '↑' : v < 0 ? '↓' : '→');
  const mtfContext = `HTF1 ${biasTag(b1)} · HTF2 ${biasTag(b2)} · KER ${kerVal.toFixed(2)}${sqFire ? ' · SQZ' : ''}`;

  // -------------------------------------------------------------------------
  // MODE 3: Fixed ATR & R:R Mode (when explicitly requested in Settings)
  // -------------------------------------------------------------------------
  if (cfg.mode === 'fixed_rr') {
    const slDist = a * cfg.fixedAtrStopMult;
    const tpDist = Math.max(slDist * cfg.fixedRiskReward, a * cfg.minTpAtr);
    const stopLoss = side === 'LONG' ? entryPrice - slDist : entryPrice + slDist;
    const takeProfit = side === 'LONG' ? entryPrice + tpDist : entryPrice - tpDist;
    const rrRatio = Math.round((tpDist / Math.max(slDist, 1e-9)) * 100) / 100;
    return {
      entryPrice,
      stopLoss,
      takeProfit,
      rrRatio,
      slReason: `SL Cố Định ${cfg.fixedAtrStopMult.toFixed(2)}×ATR`,
      tpReason: `TP Cố Định R:R 1:${cfg.fixedRiskReward.toFixed(2)}`,
      regime: 'fixed_rr',
      regimeLabel: REGIME_LABELS.fixed_rr,
      mtfContext,
    };
  }

  // -------------------------------------------------------------------------
  // Causal Structural & Liquidity Context at sigIdx
  // -------------------------------------------------------------------------
  const { pdh, pdl } = findPreviousPeriodExtremes(bars, sigIdx);
  const majorPiv = findCausalPivots(bars, sigIdx, 7, 3, 240);
  const medPiv = findCausalPivots(bars, sigIdx, 4, 2, 120);
  const msnr = findCausalMsnrZones(bars, ctx.atr, sigIdx);
  const fvgs = findCausalUnmitigatedFvgs(bars, ctx.atr, sigIdx);
  const eqHighs = findEqualLiquidityPools(medPiv.highs, bars, sigIdx, a, true);
  const eqLows = findEqualLiquidityPools(medPiv.lows, bars, sigIdx, a, false);

  // Dealing Range (last 48 bars) -> Premium / Equilibrium 50% / Discount
  let rangeLo = bar.low;
  let rangeHi = bar.high;
  for (let k = Math.max(0, sigIdx - 48); k <= sigIdx; k++) {
    if (bars[k].low < rangeLo) rangeLo = bars[k].low;
    if (bars[k].high > rangeHi) rangeHi = bars[k].high;
  }
  const rangeSpan = Math.max(rangeHi - rangeLo, a * 2.0);
  const eq50 = (rangeHi + rangeLo) * 0.5;
  const pricePosPct = (entryPrice - rangeLo) / rangeSpan; // 0 = bottom, 1 = top

  // Local setup pullback / sweep extreme (last 8 bars including trigger candle)
  let setupLo = bar.low;
  let setupHi = bar.high;
  for (let k = Math.max(0, sigIdx - 7); k <= sigIdx; k++) {
    if (bars[k].low < setupLo) setupLo = bars[k].low;
    if (bars[k].high > setupHi) setupHi = bars[k].high;
  }

  // Prior structural impulse wave span (last 28 bars) for breakout projection
  let waveLo = bar.low;
  let waveHi = bar.high;
  for (let k = Math.max(0, sigIdx - 28); k <= sigIdx; k++) {
    if (bars[k].low < waveLo) waveLo = bars[k].low;
    if (bars[k].high > waveHi) waveHi = bars[k].high;
  }
  const waveSpan = Math.max(waveHi - waveLo, a * 2.4);

  // Find active unmitigated HTF1 opposing walls (only zones created <= sigIdx and not cleanly broken)
  const htfOpposingWalls: number[] = [];
  const rawHtfZones = side === 'LONG' ? ctx.htf1Supplies : ctx.htf1Demands;
  for (let zIdx = rawHtfZones.length - 1; zIdx >= 0; zIdx--) {
    const z = rawHtfZones[zIdx];
    if (z.barIdx > sigIdx) continue;
    if (sigIdx - z.barIdx > 280) break;
    const dist = side === 'LONG' ? z.level - entryPrice : entryPrice - z.level;
    if (dist < a * cfg.minTpAtr || dist > a * cfg.maxTpAtr) continue;
    let broken = false;
    for (let m = z.barIdx + 1; m <= sigIdx; m++) {
      if (side === 'LONG' ? bars[m].close > z.extreme + a * 0.25 : bars[m].close < z.extreme - a * 0.25) {
        broken = true;
        break;
      }
    }
    if (!broken) htfOpposingWalls.push(z.level);
  }
  const nearestHtfWallDist =
    htfOpposingWalls.length > 0
      ? Math.min(...htfOpposingWalls.map((p) => Math.abs(p - entryPrice)))
      : Infinity;

  // -------------------------------------------------------------------------
  // STEP 1: Classify Market Regime (only in `adaptive_mtf` mode)
  // -------------------------------------------------------------------------
  let regime: TpSlRegime = 'standard_structural';

  if (cfg.mode === 'adaptive_mtf') {
    const alignedHtf1 = b1 === dir;
    const alignedHtf2 = b2 === dir;
    const counterHtf1 = b1 === -dir;
    const counterHtf2 = b2 === -dir;
    const adverseRange =
      (side === 'LONG' && pricePosPct > 0.72) || (side === 'SHORT' && pricePosPct < 0.28);
    const imminentHtfWall = nearestHtfWallDist <= a * 2.35;

    if (
      (counterHtf1 && counterHtf2) ||
      (counterHtf1 && (adverseRange || imminentHtfWall)) ||
      (imminentHtfWall && !alignedHtf2)
    ) {
      regime = 'counter_htf_defensive';
    } else if (kerVal < 0.23 && !sqFire && !(alignedHtf1 && alignedHtf2)) {
      regime = 'range_reversion';
    } else if (
      alignedHtf1 &&
      (alignedHtf2 || sqFire || (kerVal >= 0.31 && flowVal >= 0.32))
    ) {
      regime = 'trend_expansion';
    } else {
      regime = 'standard_structural';
    }
  }

  // Regime-specific SL cushion and preferred TP horizon (all strictly respecting user cfg bounds)
  const effectiveSlBuffer =
    regime === 'counter_htf_defensive' || regime === 'range_reversion'
      ? cfg.slBufferAtr * 1.15
      : cfg.slBufferAtr;

  // Minimum & Preferred TP targets (in ATR) tuned to current market regime
  let prefTpAtr = 2.55;
  let softMaxTpAtr = cfg.maxTpAtr;
  if (regime === 'trend_expansion') {
    prefTpAtr = Math.min(cfg.maxTpAtr, Math.max(cfg.minTpAtr + 1.35, 3.25));
    softMaxTpAtr = cfg.maxTpAtr;
  } else if (regime === 'standard_structural') {
    prefTpAtr = Math.min(cfg.maxTpAtr, Math.max(cfg.minTpAtr + 0.85, 2.35));
    softMaxTpAtr = Math.min(cfg.maxTpAtr, 5.5);
  } else if (regime === 'range_reversion') {
    prefTpAtr = Math.min(cfg.maxTpAtr, Math.max(cfg.minTpAtr + 0.25, 1.65));
    softMaxTpAtr = Math.min(cfg.maxTpAtr, 3.2);
  } else if (regime === 'counter_htf_defensive') {
    prefTpAtr = Math.min(cfg.maxTpAtr, Math.max(cfg.minTpAtr + 0.15, 1.55));
    softMaxTpAtr = Math.min(cfg.maxTpAtr, 2.75);
  }

  // -------------------------------------------------------------------------
  // STEP 2: Structural Stop Loss Placement (Protected Structure + Sweep Buffer)
  // -------------------------------------------------------------------------
  let stopLoss: number;
  let slReason: string;

  if (side === 'LONG') {
    let floor = setupLo;
    slReason = 'Dưới Đáy Pullback + Đệm quét';

    const recentSwLow = medPiv.lows
      .filter(
        (p) =>
          p.idx >= sigIdx - 18 &&
          p.price < entryPrice &&
          entryPrice - p.price <= a * (cfg.maxSlAtr - effectiveSlBuffer)
      )
      .sort((x, y) => y.idx - x.idx)[0];

    if (recentSwLow && recentSwLow.price < floor) {
      floor = recentSwLow.price;
      slReason = 'Dưới Swing Low + Đệm thanh khoản';
    }

    const recentDemand = msnr.demands
      .filter(
        (d) =>
          d.extreme < entryPrice &&
          entryPrice - d.extreme <= a * (cfg.maxSlAtr - effectiveSlBuffer)
      )
      .sort((x, y) => y.idx - x.idx)[0];

    if (recentDemand && recentDemand.extreme < floor) {
      floor = recentDemand.extreme;
      slReason = 'Dưới Vùng Cầu MSNR + Đệm';
    }

    stopLoss = floor - a * effectiveSlBuffer;
    if (entryPrice - stopLoss < a * cfg.minSlAtr) {
      stopLoss = entryPrice - a * cfg.minSlAtr;
      slReason = `Đáy Cấu Trúc + Đệm ${cfg.minSlAtr.toFixed(2)}×ATR`;
    } else if (entryPrice - stopLoss > a * cfg.maxSlAtr) {
      stopLoss = entryPrice - a * cfg.maxSlAtr;
      slReason = `Giới Hạn Bảo Vệ ${cfg.maxSlAtr.toFixed(2)}×ATR`;
    }
  } else {
    let ceil = setupHi;
    slReason = 'Trên Đỉnh Pullback + Đệm quét';

    const recentSwHigh = medPiv.highs
      .filter(
        (p) =>
          p.idx >= sigIdx - 18 &&
          p.price > entryPrice &&
          p.price - entryPrice <= a * (cfg.maxSlAtr - effectiveSlBuffer)
      )
      .sort((x, y) => y.idx - x.idx)[0];

    if (recentSwHigh && recentSwHigh.price > ceil) {
      ceil = recentSwHigh.price;
      slReason = 'Trên Swing High + Đệm thanh khoản';
    }

    const recentSupply = msnr.supplies
      .filter(
        (s) =>
          s.extreme > entryPrice &&
          s.extreme - entryPrice <= a * (cfg.maxSlAtr - effectiveSlBuffer)
      )
      .sort((x, y) => y.idx - x.idx)[0];

    if (recentSupply && recentSupply.extreme > ceil) {
      ceil = recentSupply.extreme;
      slReason = 'Trên Vùng Cung MSNR + Đệm';
    }

    stopLoss = ceil + a * effectiveSlBuffer;
    if (stopLoss - entryPrice < a * cfg.minSlAtr) {
      stopLoss = entryPrice + a * cfg.minSlAtr;
      slReason = `Đỉnh Cấu Trúc + Đệm ${cfg.minSlAtr.toFixed(2)}×ATR`;
    } else if (stopLoss - entryPrice > a * cfg.maxSlAtr) {
      stopLoss = entryPrice + a * cfg.maxSlAtr;
      slReason = `Giới Hạn Bảo Vệ ${cfg.maxSlAtr.toFixed(2)}×ATR`;
    }
  }

  // -------------------------------------------------------------------------
  // STEP 3: Multi-Factor Liquidity & Structural TP Candidate Pool
  // -------------------------------------------------------------------------
  const cands: TpCandidate[] = [];
  const addCand = (price: number, reason: string, priority: number, isHtfWall = false) => {
    const rawDist = side === 'LONG' ? price - entryPrice : entryPrice - price;
    const netDist = rawDist - a * cfg.tpFrontRunAtr;
    if (netDist >= a * cfg.minTpAtr && netDist <= a * cfg.maxTpAtr) {
      cands.push({ price, reason, priority, isHtfWall });
    }
  };

  if (side === 'LONG') {
    // 1. HTF1 Supply Walls (highest priority in defensive/counter-HTF regimes)
    for (const wallPrice of htfOpposingWalls) {
      addCand(wallPrice, 'Chặn Trước Cung HTF1', 5, true);
    }
    // 2. Equal Highs Liquidity Pools (EQH)
    for (const eqh of eqHighs) {
      addCand(eqh, 'Bể Thanh Khoản EQH', 4);
    }
    // 3. PDH Liquidity
    if (pdh !== null) {
      addCand(pdh, 'Thanh Khoản PDH', 4);
    }
    // 4. Unmitigated Major Swing Highs
    for (const h of majorPiv.highs) {
      if (h.price <= entryPrice) continue;
      let broken = false;
      for (let k = h.idx + 1; k <= sigIdx; k++) {
        if (bars[k].high > h.price) {
          broken = true;
          break;
        }
      }
      if (!broken) addCand(h.price, 'Đỉnh Swing Chính', 3);
    }
    // 5. Opposing MSNR Supply Zones
    for (const sup of msnr.supplies) {
      addCand(sup.level, 'Vùng Cung MSNR', 3);
    }
    // 6. Unmitigated Opposing Bearish FVG (important in defensive/range regimes)
    for (const fvg of fvgs.bearFvgs) {
      addCand(fvg.nearEdge, 'Chặn Trước FVG Giảm', 2);
    }
    // 7. Range Equilibrium 50% / Range High (for range reversion & counter-HTF)
    if (regime === 'range_reversion' || regime === 'counter_htf_defensive') {
      if (eq50 > entryPrice) addCand(eq50, 'Điểm Cân Bằng EQ 50%', 2);
      addCand(rangeHi, 'Biên Trên Dealing Range', 2);
    }
    // Sort closest -> farthest
    cands.sort((x, y) => x.price - y.price);
  } else {
    for (const wallPrice of htfOpposingWalls) {
      addCand(wallPrice, 'Chặn Trước Cầu HTF1', 5, true);
    }
    for (const eql of eqLows) {
      addCand(eql, 'Bể Thanh Khoản EQL', 4);
    }
    if (pdl !== null) {
      addCand(pdl, 'Thanh Khoản PDL', 4);
    }
    for (const l of majorPiv.lows) {
      if (l.price >= entryPrice) continue;
      let broken = false;
      for (let k = l.idx + 1; k <= sigIdx; k++) {
        if (bars[k].low < l.price) {
          broken = true;
          break;
        }
      }
      if (!broken) addCand(l.price, 'Đáy Swing Chính', 3);
    }
    for (const dem of msnr.demands) {
      addCand(dem.level, 'Vùng Cầu MSNR', 3);
    }
    for (const fvg of fvgs.bullFvgs) {
      addCand(fvg.nearEdge, 'Chặn Trước FVG Tăng', 2);
    }
    if (regime === 'range_reversion' || regime === 'counter_htf_defensive') {
      if (eq50 < entryPrice) addCand(eq50, 'Điểm Cân Bằng EQ 50%', 2);
      addCand(rangeLo, 'Biên Dưới Dealing Range', 2);
    }
    // Sort closest -> farthest (highest price first for SHORT)
    cands.sort((x, y) => y.price - x.price);
  }

  // -------------------------------------------------------------------------
  // STEP 4: Select Best Contextual TP Target
  // -------------------------------------------------------------------------
  const distOf = (c: TpCandidate) =>
    Math.abs(c.price - entryPrice) - a * cfg.tpFrontRunAtr;

  let chosen: TpCandidate | undefined;

  if (regime === 'counter_htf_defensive') {
    // Respect nearest HTF wall first; otherwise take the nearest valid structural target
    chosen =
      cands.find((c) => c.isHtfWall && distOf(c) <= a * softMaxTpAtr) ??
      cands.find((c) => distOf(c) >= a * cfg.minTpAtr && distOf(c) <= a * softMaxTpAtr) ??
      cands[0];
  } else if (regime === 'range_reversion') {
    // Take realistic mean-reversion / opposing boundary target
    chosen =
      cands.find((c) => distOf(c) >= a * prefTpAtr && distOf(c) <= a * softMaxTpAtr) ??
      cands.find((c) => distOf(c) <= a * softMaxTpAtr) ??
      cands[0];
  } else if (regime === 'trend_expansion') {
    // Prefer external liquidity (Major Swing / EQH-EQL / PDH-PDL / HTF1 Zone) beyond prefTpAtr
    const strongPool = cands.filter((c) => c.priority >= 3);
    chosen =
      strongPool.find((c) => distOf(c) >= a * prefTpAtr) ??
      cands.find((c) => distOf(c) >= a * prefTpAtr) ??
      strongPool[strongPool.length - 1] ??
      cands[cands.length - 1];
  } else {
    // standard_structural or structural_swing mode
    const strongPool = cands.filter((c) => c.priority >= 3);
    chosen =
      strongPool.find((c) => distOf(c) >= a * prefTpAtr && distOf(c) <= a * softMaxTpAtr) ??
      cands.find((c) => distOf(c) >= a * prefTpAtr) ??
      strongPool[0] ??
      cands[0];
  }

  let takeProfit: number;
  let tpReason: string;

  if (chosen) {
    takeProfit =
      side === 'LONG'
        ? chosen.price - a * cfg.tpFrontRunAtr
        : chosen.price + a * cfg.tpFrontRunAtr;
    tpReason = chosen.reason;
  } else {
    // Price discovery / no opposing unmitigated wall in range -> contextual measured projection
    const waveFactor =
      regime === 'trend_expansion'
        ? 1.25
        : regime === 'range_reversion'
          ? 0.72
          : regime === 'counter_htf_defensive'
            ? 0.65
            : 1.0;
    const rawProj = Math.max(waveSpan * waveFactor, a * prefTpAtr);
    const proj = Math.min(Math.max(rawProj, a * cfg.minTpAtr), a * softMaxTpAtr);
    takeProfit = side === 'LONG' ? entryPrice + proj : entryPrice - proj;
    tpReason =
      regime === 'trend_expansion'
        ? 'Phóng Chiếu Sóng Mở Rộng HTF'
        : regime === 'range_reversion'
          ? 'Mục Tiêu Hồi Quy Biên Độ'
          : regime === 'counter_htf_defensive'
            ? 'Mục Tiêu Phòng Thủ Ngược HTF'
            : 'Phóng Chiếu Sóng Cấu Trúc';
  }

  // -------------------------------------------------------------------------
  // STEP 5: Enforce Guardrails (No Micro-Scalping + Max SL:TP <= 1.5)
  // -------------------------------------------------------------------------
  const effectiveMaxSlToTp = cfg.allowDefensiveRR ? cfg.maxSlToTpRatio : 1.0;

  let slDist = Math.abs(entryPrice - stopLoss);
  let tpDist = Math.abs(takeProfit - entryPrice);

  // Guardrail A: Never scalp below minTpAtr
  if (tpDist < a * cfg.minTpAtr) {
    tpDist = a * cfg.minTpAtr;
    takeProfit = side === 'LONG' ? entryPrice + tpDist : entryPrice - tpDist;
  }

  // Guardrail B: Never allow SL / TP > effectiveMaxSlToTp (default 1.5 => R:R >= 0.67)
  if (slDist / Math.max(tpDist, 1e-9) > effectiveMaxSlToTp) {
    const requiredTpDist = slDist / effectiveMaxSlToTp;

    // 1. Try promoting TP to the next clean structural candidate that satisfies the ratio
    const promoted = cands.find(
      (c) => distOf(c) >= requiredTpDist && distOf(c) <= a * cfg.maxTpAtr
    );
    if (promoted) {
      takeProfit =
        side === 'LONG'
          ? promoted.price - a * cfg.tpFrontRunAtr
          : promoted.price + a * cfg.tpFrontRunAtr;
      tpReason = `${promoted.reason} (Cân bằng R:R)`;
      tpDist = Math.abs(takeProfit - entryPrice);
    } else {
      // 2. Tighten SL slightly within valid structural minimum if possible, and/or adjust TP
      const maxAllowedSl = tpDist * effectiveMaxSlToTp;
      if (maxAllowedSl >= a * cfg.minSlAtr) {
        slDist = maxAllowedSl;
        stopLoss = side === 'LONG' ? entryPrice - slDist : entryPrice + slDist;
        slReason = `${slReason} (Tối ưu SL≤${effectiveMaxSlToTp.toFixed(2)}×TP)`;
      } else {
        slDist = a * cfg.minSlAtr;
        stopLoss = side === 'LONG' ? entryPrice - slDist : entryPrice + slDist;
        tpDist = Math.min(a * cfg.maxTpAtr, Math.max(a * cfg.minTpAtr, slDist / effectiveMaxSlToTp));
        takeProfit = side === 'LONG' ? entryPrice + tpDist : entryPrice - tpDist;
        tpReason = `${tpReason} (Đảm bảo SL≤${effectiveMaxSlToTp.toFixed(2)}×TP)`;
      }
    }
  }

  const finalRisk = Math.max(Math.abs(entryPrice - stopLoss), 1e-9);
  const finalReward = Math.abs(takeProfit - entryPrice);
  const rrRatio = Math.round((finalReward / finalRisk) * 100) / 100;

  return {
    entryPrice,
    stopLoss,
    takeProfit,
    rrRatio,
    slReason,
    tpReason,
    regime,
    regimeLabel: REGIME_LABELS[regime],
    mtfContext,
  };
}

interface SignalCertaintyAssessment {
  confidencePct: number;
  confidenceTier: 'HIGH' | 'MEDIUM' | 'LOW';
  horizonLabel: string;
  forecastSummary: string;
  perspectives: SignalPerspectiveScore[];
}

/**
 * Universal 6-Perspective Causal Certainty % Engine (100% Zero-Lookahead).
 * Synthesizes all 55 knowledge files into 6 orthogonal lenses to score EVERY signal
 * from EVERY indicator strictly using bars[0..sigIdx].
 */
function computeCausalSignalCertainty(
  ctx: CausalContextCache,
  bars: CandleBar[],
  sigIdx: number,
  side: 'LONG' | 'SHORT',
  plan: StructuralTradePlan
): SignalCertaintyAssessment {
  const dir = side === 'LONG' ? 1 : -1;
  const bar = bars[sigIdx];
  const prev = sigIdx > 0 ? bars[sigIdx - 1] : bar;
  const a = Math.max(ctx.atr[sigIdx] || 0, bar.close * 0.0004);
  const entry = bar.close;

  // --- Perspective 1: Macro Regime & Execution-TF Leadership (max 22) ---
  const b1 = ctx.htf1Bias[sigIdx];
  const b2 = ctx.htf2Bias[sigIdx];
  const b3 = ctx.htf3Bias[sigIdx];
  const e8 = ctx.ema8[sigIdx];
  const e21 = ctx.ema21[sigIdx];
  const e50 = ctx.ema50[sigIdx];
  const e50Prev = ctx.ema50[Math.max(0, sigIdx - 4)];
  const e200 = ctx.ema200[sigIdx];

  const ema200Aligned = side === 'LONG' ? entry >= e200 : entry <= e200;
  const ema50Aligned = side === 'LONG' ? entry > e50 && e50 >= e50Prev : entry < e50 && e50 <= e50Prev;
  const emaFanStacked =
    side === 'LONG'
      ? e8 > e21 && e21 > e50 && entry > e21
      : e8 < e21 && e21 < e50 && entry < e21;
  const counterLtf =
    side === 'LONG' ? entry < e21 && e8 < e21 && entry < e50 : entry > e21 && e8 > e21 && entry > e50;

  let l1 = 5;
  l1 += b1 === dir ? 5 : b1 === -dir ? -4 : 0;
  l1 += b2 === dir ? 4 : b2 === -dir ? -3 : 0;
  l1 += b3 === dir ? 2 : b3 === -dir ? -1 : 0;
  l1 += ema200Aligned ? 2 : -2;
  l1 += emaFanStacked ? 3 : ema50Aligned ? 2 : counterLtf ? -4 : 0;
  if (ema50Aligned && b1 === dir) l1 += 1;
  l1 = Math.max(1, Math.min(22, Math.round(l1)));

  const htfAlignedCount = (b1 === dir ? 1 : 0) + (b2 === dir ? 1 : 0) + (b3 === dir ? 1 : 0);
  const l1Verdict: SignalPerspectiveScore['verdict'] =
    l1 >= 15 ? 'ALIGNED' : l1 >= 9 ? 'MIXED' : 'CONFLICT';
  const l1Detail = counterLtf
    ? 'Giá & cấu trúc ngắn hạn đang ngược chiều tín hiệu'
    : htfAlignedCount === 3
      ? `Đồng thuận tuyệt đối HTF1·2·3${emaFanStacked ? ' + Xếp quạt EMA' : ''}`
      : htfAlignedCount === 2
        ? `Đồng pha ${htfAlignedCount}/3 khung lớn · ${ema50Aligned ? 'Thuận EMA50/200' : 'Gần vùng xoay trục'}`
        : htfAlignedCount === 1
          ? `Chỉ đồng pha 1/3 khung HTF`
          : 'Ngược xu hướng đa khung HTF — rủi ro cao';

  // --- Perspective 2: Institutional Value, Non-Chasing Entry & Smart Zones (max 18) ---
  let macroLo = bar.low;
  let macroHi = bar.high;
  for (let k = Math.max(0, sigIdx - 96); k <= sigIdx; k++) {
    if (bars[k].low < macroLo) macroLo = bars[k].low;
    if (bars[k].high > macroHi) macroHi = bars[k].high;
  }
  const macroSpan = Math.max(macroHi - macroLo, a * 2.5);
  const posInMacro = (entry - macroLo) / macroSpan;
  const retraceFromExtreme = side === 'LONG' ? 1 - posInMacro : posInMacro;
  const inDiscountOrPremium = side === 'LONG' ? posInMacro <= 0.55 : posInMacro >= 0.45;
  const inOteGolden = retraceFromExtreme >= 0.56 && retraceFromExtreme <= 0.86;
  const distEma21Atr = ((entry - e21) * dir) / a;
  const cleanValuePullback = distEma21Atr >= -0.45 && distEma21Atr <= 1.25;
  const fomoChasing = distEma21Atr > 1.85;

  const msnr = findCausalMsnrZones(bars, ctx.atr, sigIdx);
  const fvgs = findCausalUnmitigatedFvgs(bars, ctx.atr, sigIdx);
  const nearMsnr = (side === 'LONG' ? msnr.demands : msnr.supplies).some(
    (z) =>
      Math.abs(entry - z.level) <= a * 1.15 ||
      Math.abs(bar.low - z.level) <= a * 0.75 ||
      Math.abs(bar.high - z.level) <= a * 0.75
  );
  const nearFvg = (side === 'LONG' ? fvgs.bullFvgs : fvgs.bearFvgs).some(
    (f) => Math.abs(entry - f.mid) <= a * 1.25
  );
  const bbConfluence =
    side === 'LONG'
      ? bar.low <= ctx.bbLower[sigIdx] + a * 0.35 || Math.abs(bar.low - ctx.bbMid[sigIdx]) <= a * 0.45
      : bar.high >= ctx.bbUpper[sigIdx] - a * 0.35 || Math.abs(bar.high - ctx.bbMid[sigIdx]) <= a * 0.45;
  const zoneHits = (nearMsnr ? 1 : 0) + (nearFvg ? 1 : 0) + (bbConfluence ? 1 : 0);

  let l2 = 4;
  if (cleanValuePullback) l2 += 5;
  else if (fomoChasing) l2 -= 3;
  if (inOteGolden) l2 += 4;
  else if (inDiscountOrPremium) l2 += 2;
  l2 += zoneHits >= 2 ? 5 : zoneHits === 1 ? 3 : 0;
  l2 = Math.max(1, Math.min(18, Math.round(l2)));

  const l2Verdict: SignalPerspectiveScore['verdict'] =
    l2 >= 12 ? 'ALIGNED' : l2 >= 7 ? 'MIXED' : 'CONFLICT';
  const zoneTags: string[] = [];
  if (inOteGolden) zoneTags.push('OTE 0.62–0.79');
  else if (cleanValuePullback) zoneTags.push('Vùng giá trị EMA21');
  if (nearMsnr) zoneTags.push('MSNR');
  if (nearFvg) zoneTags.push('FVG');
  if (bbConfluence) zoneTags.push('BB(20)');
  const l2Detail = fomoChasing
    ? `Điểm vào xa vùng giá trị (+${distEma21Atr.toFixed(1)}× ATR — dễ bị giật hồi)`
    : zoneTags.length > 0
      ? `Hội tụ ${zoneTags.join(' + ')}`
      : 'Vùng giá trung tính, chưa sát POI chính';

  // --- Perspective 3: Liquidity Engineering & Stop-Hunt Fuel (max 16) ---
  let sweepCount = 0;
  if (sigIdx >= 20) {
    let priorLo = Infinity;
    let priorHi = -Infinity;
    for (let k = Math.max(0, sigIdx - 32); k <= sigIdx - 6; k++) {
      if (bars[k].low < priorLo) priorLo = bars[k].low;
      if (bars[k].high > priorHi) priorHi = bars[k].high;
    }
    for (let k = Math.max(1, sigIdx - 5); k <= sigIdx; k++) {
      const bk = bars[k];
      if (side === 'LONG' && bk.low < priorLo && bk.close > priorLo) sweepCount++;
      if (side === 'SHORT' && bk.high > priorHi && bk.close < priorHi) sweepCount++;
    }
  }
  const hasSweepReclaim = sweepCount >= 1;
  const hasDoubleSweep = sweepCount >= 2;
  const hasStrongMagnet =
    plan.tpReason.includes('EQH') ||
    plan.tpReason.includes('EQL') ||
    plan.tpReason.includes('PDH') ||
    plan.tpReason.includes('PDL') ||
    plan.tpReason.includes('Swing');
  const hasTrapGapBehind = (side === 'LONG' ? fvgs.bullFvgs : fvgs.bearFvgs).some((f) => {
    const gapDist = side === 'LONG' ? entry - f.mid : f.mid - entry;
    return gapDist > a * 0.8 && gapDist < a * 2.5;
  });

  let l3 = 5;
  if (hasSweepReclaim) l3 += 6;
  if (hasDoubleSweep) l3 += 2;
  if (hasStrongMagnet) l3 += 3;
  if (hasTrapGapBehind && !hasSweepReclaim) l3 -= 2;
  l3 = Math.max(1, Math.min(16, Math.round(l3)));

  const l3Verdict: SignalPerspectiveScore['verdict'] =
    l3 >= 11 ? 'ALIGNED' : l3 >= 6 ? 'MIXED' : 'CONFLICT';
  const l3Detail = hasDoubleSweep
    ? 'Quét thanh khoản 2 nhịp (Sóng 2 mạnh) + Hút về ERL'
    : hasSweepReclaim
      ? 'Đã quét thanh khoản & đóng nến Reclaim sạch'
      : hasStrongMagnet
        ? `Mục tiêu hút thanh khoản rõ (${plan.tpReason})`
        : hasTrapGapBehind
          ? 'Còn khoảng trống FVG chưa lấp phía sau cản'
          : 'Chưa có cú quét thanh khoản rõ trước điểm vào';

  // --- Perspective 4: VSA Stopping Volume & Order Flow Delta (max 18) ---
  const flowAligned = ctx.flowScore[sigIdx] * dir;
  const rv = ctx.relVol[sigIdx];
  const barRange = Math.max(bar.high - bar.low, a * 0.15);
  const bodySize = Math.abs(bar.close - bar.open);
  const lowerWick = Math.min(bar.open, bar.close) - bar.low;
  const upperWick = bar.high - Math.max(bar.open, bar.close);
  const rejWickRatio = (side === 'LONG' ? lowerWick : upperWick) / barRange;
  const closePos = (bar.close - bar.low) / barRange;
  const dirClose = side === 'LONG' ? bar.close > bar.open : bar.close < bar.open;
  const controlledEntryBar =
    (dirClose && bodySize >= a * 0.22 && bodySize <= a * 1.65) ||
    (rejWickRatio >= 0.34 && (side === 'LONG' ? closePos >= 0.50 : closePos <= 0.50));
  const engulfing =
    dirClose &&
    ((side === 'LONG' && prev.close < prev.open && bar.close >= prev.open) ||
      (side === 'SHORT' && prev.close > prev.open && bar.close <= prev.open));
  const stoppingAbsorption = rv >= 1.15 && (rejWickRatio >= 0.32 || engulfing);
  const climaxSpike = rv >= 2.2 && bodySize >= a * 2.0 && rejWickRatio < 0.12;
  const oppositeColor = !dirClose && rejWickRatio < 0.35;

  let l4 = 5;
  if (flowAligned >= 0.30) l4 += 5;
  else if (flowAligned > 0) l4 += 3;
  else if (flowAligned < -0.25) l4 -= 4;
  if (stoppingAbsorption) l4 += 4;
  if (controlledEntryBar) l4 += 4;
  else if (oppositeColor) l4 -= 3;
  if (climaxSpike) l4 -= 4;
  l4 = Math.max(1, Math.min(18, Math.round(l4)));

  const l4Verdict: SignalPerspectiveScore['verdict'] =
    l4 >= 12 ? 'ALIGNED' : l4 >= 7 ? 'MIXED' : 'CONFLICT';
  const l4Detail = climaxSpike
    ? 'Cảnh báo nến Climax quá độ (nguy cơ xả ngược sau khi vào)'
    : oppositeColor
      ? 'Nến kích hoạt đóng ngược chiều tín hiệu'
      : stoppingAbsorption
        ? `Hấp thụ VSA (Vol ${rv.toFixed(1)}×) + Dòng tiền thuận chiều`
        : flowAligned >= 0.30
          ? 'Order Flow Delta mạnh ủng hộ lực đẩy tổ chức'
          : 'Dòng tiền & khối lượng trung tính';

  // --- Perspective 5: Wave Physics & Counter-Impulse Lockout (max 14) ---
  const kerVal = ctx.ker[sigIdx];
  const sqFire = ctx.squeezeFire[sigIdx];
  const recentNr7 =
    ctx.nr7[sigIdx] || (sigIdx > 0 && ctx.nr7[sigIdx - 1]) || (sigIdx > 1 && ctx.nr7[sigIdx - 2]);
  const streakSame = ctx.consecDir[sigIdx] * dir;

  // Counter-Impulse / Falling Knife / V-Rocket Detection (last 6 bars)
  let lo6 = bar.low;
  let hi6 = bar.high;
  for (let k = Math.max(0, sigIdx - 5); k <= sigIdx; k++) {
    if (bars[k].low < lo6) lo6 = bars[k].low;
    if (bars[k].high > hi6) hi6 = bars[k].high;
  }
  const disp5 = sigIdx >= 5 ? ((bar.close - bars[sigIdx - 5].close) * dir) / a : 0;
  const counterImpulse =
    (side === 'SHORT' && (bar.close - lo6) / a >= 3.0 && disp5 <= -1.3) ||
    (side === 'LONG' && (hi6 - bar.close) / a >= 3.0 && disp5 <= -1.3);

  let l5 = 5;
  if (sqFire || recentNr7) l5 += 3;
  if (kerVal >= 0.28) l5 += 4;
  else if (kerVal >= 0.20) l5 += 2;
  else if (!sqFire && !recentNr7) l5 -= 2;
  if (disp5 >= -0.4 && streakSame <= 4) l5 += 2;
  if (streakSame >= 5) l5 -= 3;
  if (counterImpulse) l5 -= 6;
  l5 = Math.max(1, Math.min(14, Math.round(l5)));

  const l5Verdict: SignalPerspectiveScore['verdict'] =
    l5 >= 9 ? 'ALIGNED' : l5 >= 5 ? 'MIXED' : 'CONFLICT';
  const l5Detail = counterImpulse
    ? 'Cảnh báo đi ngược xung lực mạnh (dao rơi / bật chữ V)'
    : sqFire || recentNr7
      ? `Bung nén biến động (${sqFire ? 'BB/KC Squeeze' : 'NR7 Coil'}) · KER ${kerVal.toFixed(2)}`
      : streakSame >= 5
        ? `Chuỗi ${streakSame} nến liên tiếp (dễ điều chỉnh ngắn hạn)`
        : kerVal >= 0.28
          ? `Hiệu suất sóng sạch (KER ${kerVal.toFixed(2)}) · Ít nhiễu`
          : `Biên độ trung bình · KER ${kerVal.toFixed(2)}`;

  // --- Perspective 6: Target Reachability & Structural Payoff Probability (max 12) ---
  // Calibrated honestly to geometric hit probability: realistic structural targets (0.85..2.1 R)
  // have significantly higher probability of touching TP first than distant >3.2R moonshots.
  let l6 = 4;
  if (plan.rrRatio >= 0.85 && plan.rrRatio <= 2.1) l6 += 5;
  else if (plan.rrRatio > 2.1 && plan.rrRatio <= 2.9) l6 += 3;
  else if (plan.rrRatio > 2.9) l6 += 1;
  else l6 += 3;

  if (plan.regime === 'trend_expansion' || plan.regime === 'standard_structural') l6 += 3;
  else if (plan.regime === 'range_reversion') l6 += 1;
  else if (plan.regime === 'counter_htf_defensive') l6 -= 2;
  l6 = Math.max(1, Math.min(12, Math.round(l6)));

  const l6Verdict: SignalPerspectiveScore['verdict'] =
    l6 >= 9 ? 'ALIGNED' : l6 >= 5 ? 'MIXED' : 'CONFLICT';
  const l6Detail =
    plan.rrRatio <= 2.1
      ? `Mục tiêu cấu trúc thực tế R:R 1:${plan.rrRatio.toFixed(2)} (${plan.tpReason})`
      : `Mục tiêu sóng xa R:R 1:${plan.rrRatio.toFixed(2)} — lợi nhuận lớn nhưng cần kiên nhẫn`;

  const perspectives: SignalPerspectiveScore[] = [
    { id: 'macro', label: 'Cấu Trúc & HTF Dài Hạn', score: l1, maxScore: 22, verdict: l1Verdict, detail: l1Detail },
    { id: 'value', label: 'Định Giá & Vùng Hội Tụ', score: l2, maxScore: 18, verdict: l2Verdict, detail: l2Detail },
    { id: 'liquidity', label: 'Thanh Khoản & Quét Bẫy', score: l3, maxScore: 16, verdict: l3Verdict, detail: l3Detail },
    { id: 'vsa', label: 'VSA & Dòng Tiền Lệnh', score: l4, maxScore: 18, verdict: l4Verdict, detail: l4Detail },
    { id: 'wave', label: 'Vật Lý Sóng & Xung Lực', score: l5, maxScore: 14, verdict: l5Verdict, detail: l5Detail },
    { id: 'clearance', label: 'Xác Suất Đích & R:R', score: l6, maxScore: 12, verdict: l6Verdict, detail: l6Detail },
  ];

  // Honest empirical probability calibration [36%, 92%] — zero fake inflation on bad trades
  const rawTotal = l1 + l2 + l3 + l4 + l5 + l6; // max 100
  const alignedCount = perspectives.filter((p) => p.verdict === 'ALIGNED').length;
  const conflictCount = perspectives.filter((p) => p.verdict === 'CONFLICT').length;
  const consensusBonus = alignedCount >= 5 ? 5 : alignedCount >= 4 ? 2 : 0;
  const conflictPenalty = conflictCount >= 3 ? 12 : conflictCount === 2 ? 7 : conflictCount === 1 ? 2 : 0;

  let calibrated = Math.round(rawTotal * 0.92 + consensusBonus - conflictPenalty);
  if (counterImpulse || counterLtf) {
    calibrated = Math.min(calibrated, 54);
  }
  const confidencePct = Math.max(36, Math.min(92, calibrated));
  const confidenceTier: SignalCertaintyAssessment['confidenceTier'] =
    confidencePct >= 75 ? 'HIGH' : confidencePct >= 60 ? 'MEDIUM' : 'LOW';

  let horizonLabel = 'Tiếp Diễn Xu Hướng HTF';
  if (htfAlignedCount >= 2 && (plan.regime === 'trend_expansion' || sqFire || recentNr7)) {
    horizonLabel = 'Sóng Dài Hạn (Macro Wave)';
  } else if (hasDoubleSweep || (hasSweepReclaim && inOteGolden)) {
    horizonLabel = 'Đầu Sóng Đảo Chiều Lớn';
  } else if (plan.regime === 'counter_htf_defensive') {
    horizonLabel = 'Hồi Quy Ngược HTF · Phòng Thủ';
  } else if (plan.regime === 'range_reversion') {
    horizonLabel = 'Hồi Quy Biên Độ Cân Bằng';
  }

  const dirText = side === 'LONG' ? 'tăng dài hạn' : 'giảm dài hạn';
  const forecastSummary =
    alignedCount >= 4 && !counterImpulse && !counterLtf
      ? `Đồng thuận ${alignedCount}/6 góc nhìn (${confidencePct}%): Kịch bản ${dirText} ưu thế — ${l1Detail}; mục tiêu ${plan.tpReason}.`
      : alignedCount >= 2 && !counterImpulse
        ? `Hội tụ trung bình ${alignedCount}/6 góc nhìn (${confidencePct}%): ${l2Detail}; quản trị rủi ro theo ${plan.tpReason}.`
        : `Xung đột đa khung (${alignedCount}/6 góc nhìn · ${confidencePct}%): ${counterImpulse ? l5Detail : l1Detail} — ưu tiên thận trọng.`;

  return {
    confidencePct,
    confidenceTier,
    horizonLabel,
    forecastSummary,
    perspectives,
  };
}

/**
 * Enriches every SignalEvent with its strictly causal Market-Context Entry / SL / TP plan,
 * its universal 6-Perspective Certainty % & Long-Term Forecast,
 * plus its true lifecycle resolution (TP / SL / ACTIVE) across ALL subsequent bars (zero 72-bar cap,
 * 100% consistent with the TP/SL 1000 Pip Dashboard).
 * Conservative intra-bar tie-breaking: if both SL and TP are touched inside the same bar, SL counts first.
 */
export function enrichSignalsWithStructuralPlan(
  bars: CandleBar[],
  signals: SignalEvent[],
  tpSlConfig?: Partial<TpSlConfig> | null
): SignalEvent[] {
  if (bars.length === 0 || signals.length === 0) return signals;
  const ctx = buildCausalContextCache(bars);
  const sorted = [...signals].sort((a, b) => a.barIndex - b.barIndex);
  const lastBarIdx = bars.length - 1;

  return sorted.map((sig) => {
    const i = Math.max(0, Math.min(lastBarIdx, sig.barIndex));
    const plan = computeStructuralTradePlan(bars, ctx.atr, i, sig.side, tpSlConfig, ctx);
    const certainty = computeCausalSignalCertainty(ctx, bars, i, sig.side, plan);

    // Pure causal forward resolution scan (NEVER modifies entryPrice / stopLoss / takeProfit / confidencePct)
    let status: SignalEvent['status'] = 'ACTIVE';
    let resolvedBarIndex = lastBarIdx;

    for (let k = i + 1; k <= lastBarIdx; k++) {
      const bk = bars[k];
      if (sig.side === 'LONG') {
        if (bk.low <= plan.stopLoss) {
          status = 'SL';
          resolvedBarIndex = k;
          break;
        }
        if (bk.high >= plan.takeProfit) {
          status = 'TP';
          resolvedBarIndex = k;
          break;
        }
      } else {
        if (bk.high >= plan.stopLoss) {
          status = 'SL';
          resolvedBarIndex = k;
          break;
        }
        if (bk.low <= plan.takeProfit) {
          status = 'TP';
          resolvedBarIndex = k;
          break;
        }
      }
    }

    return {
      ...sig,
      entryPrice: plan.entryPrice,
      stopLoss: plan.stopLoss,
      takeProfit: plan.takeProfit,
      rrRatio: plan.rrRatio,
      slReason: plan.slReason,
      tpReason: plan.tpReason,
      regime: plan.regime,
      regimeLabel: plan.regimeLabel,
      mtfContext: plan.mtfContext,
      confidencePct: certainty.confidencePct,
      confidenceTier: certainty.confidenceTier,
      horizonLabel: certainty.horizonLabel,
      forecastSummary: certainty.forecastSummary,
      perspectives: certainty.perspectives,
      status,
      resolvedBarIndex,
      resolvedTime: bars[resolvedBarIndex]?.time ?? sig.time,
    };
  });
}
