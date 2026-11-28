export type Timeframe = '1m' | '5m' | '15m' | '30m' | '1h' | '4h' | '1d';

export type ChartStyleMode = 'candles' | 'hollow' | 'heikin_ashi' | 'line' | 'area';

export interface HorizontalDrawing {
  id: string;
  price: number;
  label: string;
  color: string;
}

export type InstrumentCategory = 'metals' | 'forex' | 'crypto';

export interface InstrumentSpec {
  symbol: string;
  displayName: string;
  category: InstrumentCategory;
  decimals: number;
  pipSize: number;
  description: string;
}

export interface CandleBar {
  /** UNIX timestamp in seconds (Lightweight Charts native format) */
  time: number;
  open: number;
  high: number;
  low: number;
  close: number;
  volume: number;
}

export interface LiveQuote {
  symbol: string;
  bid: number;
  ask: number;
  price: number;
  spread: number;
  changePct: number;
  high24h: number;
  low24h: number;
  source: string;
  updatedAt: number;
}

export interface OhlcvResponse {
  symbol: string;
  interval: Timeframe;
  source: string;
  liveQuote: LiveQuote | null;
  bars: CandleBar[];
  hasMore: boolean;
  oldestTime: number | null;
  calibrationRatio?: number;
  updatedAt: number;
}

export type PineEngine = 'resin' | 'pinets';

export type IndicatorCategory =
  | 'Liquidity & SMC'
  | 'Order Flow'
  | 'ICT & FVG'
  | 'Session & Gold'
  | 'Volatility & SNR'
  | 'Quant Composite';

export interface IndicatorDef {
  id: string;
  name: string;
  shortName: string;
  category: IndicatorCategory;
  overlay: boolean;
  defaultEnabled: boolean;
  bestFor: string;
  timeframes: string;
  thesis: string;
  edgeSummary: string;
  knowledgeSources: string[];
  signalPlots: {
    longPlot?: string;
    shortPlot?: string;
    longShapeTitle?: string;
    shortShapeTitle?: string;
  };
  defaultRiskReward: number;
  defaultAtrStopMult: number;
  code: string;
}

export interface CompiledIndicatorRun {
  indicatorId: string;
  name: string;
  engine: PineEngine;
  overlay: boolean;
  ok: boolean;
  errors: string[];
  executionMs: number;
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  resinViz?: any;
  pineTsPlots?: Array<{
    title: string;
    color: string;
    style: string;
    linewidth: number;
    values: Array<number | null>;
  }>;
  signals: SignalEvent[];
  latestValues: Array<{ label: string; value: number | null; color: string }>;
}

export type TpSlMode = 'adaptive_mtf' | 'structural_swing' | 'fixed_rr';

export type TpSlProfile = 'classic_struct' | 'winrate_mtf' | 'balanced_mtf' | 'runner_mtf';

export type TpSlRegime =
  | 'trend_expansion'
  | 'standard_structural'
  | 'range_reversion'
  | 'counter_htf_defensive'
  | 'fixed_rr';

export interface TpSlConfig {
  /** Engine mode: adaptive multi-factor MTF, classic structural swing, or fixed ATR & R:R */
  mode: TpSlMode;
  /** Extra sweep/spread cushion added beyond structural invalidation point (in ATR) */
  slBufferAtr: number;
  /** Minimum Stop Loss distance (in ATR) to avoid noise stop-outs */
  minSlAtr: number;
  /** Maximum Stop Loss distance cap (in ATR) */
  maxSlAtr: number;
  /** Minimum Take Profit distance (in ATR) — prevents micro-scalping noise */
  minTpAtr: number;
  /** Maximum Take Profit distance cap (in ATR) */
  maxTpAtr: number;
  /** Front-run cushion placed ahead of opposing liquidity / HTF wall (in ATR) */
  tpFrontRunAtr: number;
  /** Maximum allowed SL / TP ratio (default 1.5 => min R:R 0.67). Never exceeds this cap. */
  maxSlToTpRatio: number;
  /** Allow flexible defensive R:R (< 1.0 down to 1/maxSlToTpRatio) in counter-HTF or range regimes */
  allowDefensiveRR: boolean;
  /** Used when mode === 'fixed_rr' */
  fixedAtrStopMult: number;
  /** Used when mode === 'fixed_rr' */
  fixedRiskReward: number;
}

export interface SignalPerspectiveScore {
  id: string;
  label: string;
  score: number;
  maxScore: number;
  verdict: 'ALIGNED' | 'MIXED' | 'CONFLICT';
  detail: string;
}

export interface SignalEvent {
  barIndex: number;
  time: number;
  side: 'LONG' | 'SHORT';
  price: number;
  label: string;
  indicatorId: string;
  indicatorName: string;
  // Causal Market-Structure Trade Plan (100% Non-Repainting)
  entryPrice?: number;
  stopLoss?: number;
  takeProfit?: number;
  rrRatio?: number;
  slReason?: string;
  tpReason?: string;
  regime?: TpSlRegime;
  regimeLabel?: string;
  mtfRegime?: TpSlRegime | string;
  mtfContext?: string;
  // Universal Multi-Perspective Causal Certainty % & Long-Term Outlook
  confidencePct?: number;
  confidenceTier?: 'HIGH' | 'MEDIUM' | 'LOW';
  horizonLabel?: string;
  forecastSummary?: string;
  perspectives?: SignalPerspectiveScore[];
  // Visual lifecycle tracking for chart position boxes & tape badges
  status?: 'ACTIVE' | 'TP' | 'SL' | 'FLIP';
  resolvedBarIndex?: number;
  resolvedTime?: number;
}

export interface TradeRecord {
  id: number;
  side: 'LONG' | 'SHORT';
  entryTime: number;
  exitTime: number;
  entryPrice: number;
  exitPrice: number;
  stopLoss: number;
  takeProfit: number;
  outcome: 'TP' | 'SL' | 'SIGNAL_EXIT' | 'OPEN';
  rMultiple: number;
  pnlPct: number;
  barsHeld: number;
  label: string;
  rrRatio?: number;
  slReason?: string;
  tpReason?: string;
  mtfRegime?: TpSlRegime | string;
}

export type BacktestTrade = TradeRecord;

export interface BacktestMetrics {
  indicatorId: string;
  indicatorName: string;
  symbol: string;
  interval: Timeframe;
  totalTrades: number;
  wins: number;
  losses: number;
  winRate: number;
  profitFactor: number;
  expectancyR: number;
  netR: number;
  netReturnPct: number;
  maxDrawdownR: number;
  avgBarsHeld: number;
  avgWinR: number;
  avgLossR: number;
  maxConsecWins: number;
  maxConsecLosses: number;
  sharpeProxy: number;
  equityCurve: Array<{ time: number; equityR: number; drawdownR: number }>;
  trades: TradeRecord[];
}

export interface KnowledgeDocSummary {
  filename: string;
  title: string;
  author: string;
  series: 'Yoshi SMC/ICT' | 'Trading Miền Trung' | 'Price Action & Exp' | 'NNH Foundation';
  tldr: string;
  sizeBytes: number;
}

export interface KnowledgeLesson {
  id: string;
  title: string;
  badge: string;
  summary: string;
  coreMechanics: string[];
  actionableRules: string[];
  commonTraps: string[];
  linkedFiles: string[];
  linkedIndicatorId?: string;
}

export interface KnowledgeModule {
  id: string;
  number: string;
  title: string;
  vietnameseTitle: string;
  subtitle: string;
  sourceCount: number;
  expertAdditionNote: string;
  lessons: KnowledgeLesson[];
}

export type TpSlScope = 'single' | 'mtf' | 'all_symbols';
export type TpSlEvalMode = 'pure_tp_sl' | 'flip_exit';
export type TpSlOutcome = 'TP' | 'SL' | 'FLIP' | 'OPEN';

export interface TpSlOrderRecord {
  seq: number;
  symbol: string;
  displayName: string;
  interval: Timeframe;
  decimals: number;
  pipSize: number;
  side: 'LONG' | 'SHORT';
  label: string;
  entryTime: number;
  exitTime: number;
  entryPrice: number;
  stopLoss: number;
  takeProfit: number;
  exitPrice: number;
  outcome: TpSlOutcome;
  pnlPips: number;
  tpDistPips: number;
  slDistPips: number;
  rMultiple: number;
  rrRatio: number;
  barsHeld: number;
  slReason: string;
  tpReason: string;
  mtfRegime?: TpSlRegime | string;
}

export interface TpSlSideBreakdown {
  total: number;
  tp: number;
  sl: number;
  flip: number;
  open: number;
  winRatePct: number;
  netPips: number;
  grossWinPips: number;
  grossLossPips: number;
}

export interface TpSlBucketStats {
  label: string;
  fromSeq: number;
  toSeq: number;
  total: number;
  tp: number;
  sl: number;
  flip: number;
  open: number;
  winRatePct: number;
  netPips: number;
}

export interface TpSlGroupStats {
  key: string;
  label: string;
  total: number;
  tp: number;
  sl: number;
  flip: number;
  open: number;
  winRatePct: number;
  netPips: number;
  grossWinPips: number;
  grossLossPips: number;
  avgWinPips: number;
  avgLossPips: number;
}

export interface TpSlPipCurvePoint {
  seq: number;
  time: number;
  cumPips: number;
  drawdownPips: number;
  deltaPips: number;
  outcome: TpSlOutcome;
  symbol: string;
}

export interface TpSlDashboardData {
  symbol: string;
  displayName: string;
  interval: Timeframe;
  scope: TpSlScope;
  evalMode: TpSlEvalMode;
  tpSlProfile?: TpSlProfile;
  indicatorId: string;
  indicatorName: string;
  targetSignals: number;
  totalSignals: number;
  barsScanned: number;
  historyLimited: boolean;
  historyNote?: string;
  dateFrom: number | null;
  dateTo: number | null;
  elapsedMs: number;
  // Hit counts
  tpCount: number;
  slCount: number;
  flipCount: number;
  openCount: number;
  closedCount: number;
  winRatePct: number;
  // Pip P&L metrics
  netPips: number;
  grossWinPips: number;
  grossLossPips: number;
  floatingPips: number;
  avgWinPips: number;
  avgLossPips: number;
  expectancyPips: number;
  profitFactorPips: number;
  maxDrawdownPips: number;
  bestTradePips: number;
  worstTradePips: number;
  // R & streak metrics
  netR: number;
  avgRR: number;
  maxWinStreak: number;
  maxLossStreak: number;
  avgBarsHeld: number;
  // Breakdowns
  longStats: TpSlSideBreakdown;
  shortStats: TpSlSideBreakdown;
  byBucket: TpSlBucketStats[];
  bySymbol: TpSlGroupStats[];
  byTimeframe: TpSlGroupStats[];
  pipCurve: TpSlPipCurvePoint[];
  orders: TpSlOrderRecord[];
}

