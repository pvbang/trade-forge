export type Timeframe = '1m' | '5m' | '15m' | '30m' | '1h' | '4h' | '1d';

export type ChartStyleMode = 'candles' | 'hollow' | 'heikin_ashi';

export type InstrumentCategory = 'metals' | 'indices' | 'forex' | 'crypto';

export type WorkspaceTab = 'terminal' | 'matrix' | 'presets' | 'codex';

export interface InstrumentSummary {
  symbol: string;
  lastClose: number;
  changePct: number;
  high2026: number;
  low2026: number;
  minTime: number;
  maxTime: number;
  d1Bars: number;
  hasTicks: boolean;
  avgSpread: number;
}

export interface InstrumentSpec {
  symbol: string;
  displayName: string;
  category: InstrumentCategory;
  decimals: number;
  pipSize: number;
  description: string;
  summary: InstrumentSummary | null;
}

export interface CandleBar {
  /** UNIX timestamp in seconds (Lightweight Charts native format) */
  time: number;
  open: number;
  high: number;
  low: number;
  close: number;
  volume: number;
  spread?: number;
}

export interface OhlcvResponse {
  symbol: string;
  interval: Timeframe;
  source: string;
  bars: CandleBar[];
  totalBars: number;
  minTime: number | null;
  maxTime: number | null;
  hasMore: boolean;
  oldestTime: number | null;
  latestBar: CandleBar | null;
}

export type StrategyGroupCode =
  | 'FLAGSHIP'
  | 'SNIPER'
  | 'HYBRID'
  | 'ATR_ADAPT'
  | 'SWING_MULTI'
  | 'LEGACY_SCALP';

export interface Mt5Benchmark {
  sym: string;
  dep: number;
  risk: number;
  cap?: number;
  execMode?: number;
  trades: number;
  wr: number;
  rr: number;
  pf: number;
  netUsd: number;
  retPct: number;
  eqDdPct: number;
  maxCl: number;
}

export interface Mt5FairCell {
  sym: string;
  fixedLot: number;
  riskPct: number;
  cap: number;
  execMode: number;
  trades: number;
  wr: number;
  rr: number;
  pf: number;
  netUsd: number;
  retPct: number;
  eqDdMaxUsd: number;
  eqDdMaxPct: number;
  eqDdRelPct: number;
  calmar: number;
  maxCl: number;
  minlotPct: number;
  avgHoldMin: number;
  minMo: number;
  critCnt: number;
  execWarns: number;
  marginCaps: number;
  delayLog: string;
}

export interface Mt5FairBenchmark {
  fixedLotUsed: number;
  buckets: Record<string, Record<'d10' | 'd100' | 'drnd', Mt5FairCell>>;
  pfRetentionPct: Record<string, number>;
}

export interface StrategyPeriodStats {
  n: number;
  tpd: number;
  min_n_mo: number;
  avg_hold_min: number;
  wr: number;
  rr: number;
  rr_sig: number;
  max_w: number;
  pf: number;
  net_r: number;
  ann_r: number;
  dd_r: number;
  calmar: number;
  max_cl: number;
  stag_d: number;
  pos_m_pct: number;
  pos_yrs: number;
  is_net: number;
  oos_net: number;
  corr_daily_penta: number;
  corr_monthly_penta: number;
  years: Record<string, number>;
  year_n: Record<string, number>;
}

export interface EaStrategyMeta {
  id: number;
  enum: string;
  name: string;
  dropdownLabel: string;
  group: StrategyGroupCode;
  groupBadge: string;
  groupOrder: number;
  groupName: string;
  engine: string;
  magic: string;
  defaultSym: string;
  mt5Sym: string;
  supportedSyms: string[];
  portable: boolean;
  isMultiEngine: boolean;
  style: string;
  summary: string;
  mt5_2026: Mt5Benchmark | null;
  mt5_fair: Mt5FairBenchmark | null;
  stats_1x: StrategyPeriodStats;
  stats_2x: StrategyPeriodStats;
  stats_cap6_1x: StrategyPeriodStats | null;
  stats_cap6_2x: StrategyPeriodStats | null;
}

export interface EaTrade {
  id: number;
  entryTime: number;
  exitTime: number;
  side: 'LONG' | 'SHORT';
  entryPrice: number;
  exitPrice: number;
  stopLoss: number;
  takeProfitEst: number | null;
  riskDist: number;
  rMultiple: number;
  pnlUsd: number;
  equityAfterUsd: number;
  mfeR: number;
  maeR: number;
  holdMins: number;
  reason: string;
  subEngine: string;
}

export interface EaEquityPoint {
  time: number;
  equityUsd: number;
  equityR: number;
  ddPct: number;
  ddR: number;
}

export interface EaYearlyStat {
  year: number;
  trades: number;
  netR: number;
  netUsd: number;
  winRate: number;
  pf: number;
  maxDdR: number;
}

export interface EaMonthlyStat {
  year: number;
  month: number;
  netR: number;
  trades: number;
}

export interface EaSubEngineStat {
  name: string;
  trades: number;
  winRate: number;
  netR: number;
  pf: number;
  avgR: number;
  maxWinR: number;
}

export interface EaBacktestMetrics {
  trades: number;
  tradesPerDay: number;
  winRate: number;
  rrAll: number;
  rrSig: number;
  profitFactor: number;
  netR: number;
  netUsd: number;
  returnPct: number;
  maxDdR: number;
  maxDdPct: number;
  maxDdUsd: number;
  calmar: number;
  maxConsecLosses: number;
  maxWinR: number;
  avgHoldHours: number;
  positiveYears: number;
  totalYears: number;
}

export interface EaBacktestRequest {
  strategyId: number;
  symbol: string;
  costMult: 1.0 | 1.5 | 2.0;
  fromYear: number;
  toYear: number;
  deposit: number;
  riskPct: number;
  compounding: boolean;
}

export interface EaBacktestResponse {
  unsupportedOnSymbol: boolean;
  strategyId: number;
  strategyName: string;
  symbol: string;
  recommendedSymbol?: string;
  portableSuggestions?: number[];
  message?: string;
  costMult?: number;
  fromYear?: number;
  toYear?: number;
  deposit?: number;
  riskPct?: number;
  compounding?: boolean;
  simMode?: string;
  costModelNote?: string;
  dataSource?: string;
  mt5Reference?: Mt5Benchmark | null;
  metrics?: EaBacktestMetrics;
  equityCurve?: EaEquityPoint[];
  yearly?: EaYearlyStat[];
  monthly?: EaMonthlyStat[];
  subEngines?: EaSubEngineStat[];
  trades?: EaTrade[];
}

export interface EaPresetParam {
  key: string;
  value: string;
}

export interface EaPreset {
  filename: string;
  title: string;
  profile: string;
  strategyId: number;
  strategyName: string;
  riskPercent: number;
  riskCap: number;
  maxSameDirRiskPct?: number;
  dailyLossPct: number;
  maxDrawdownPct: number;
  holidayGuard?: boolean;
  weekendClose: boolean;
  defaultSymbol: string;
  sizeBytes: number;
  encoding: string;
  params: EaPresetParam[];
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
