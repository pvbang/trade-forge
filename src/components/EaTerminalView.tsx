import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  AlertTriangle,
  ArrowRight,
  ChevronDown,
  Layers,
  Search,
  ShieldCheck,
} from 'lucide-react';
import EaChartCanvas from './EaChartCanvas';
import SymbolSearchModal from './SymbolSearchModal';
import type {
  CandleBar,
  ChartStyleMode,
  EaBacktestResponse,
  EaStrategyMeta,
  EaTrade,
  InstrumentSpec,
  OhlcvResponse,
  Timeframe,
} from '../types/trading';

interface EaTerminalViewProps {
  instruments: InstrumentSpec[];
  strategies: EaStrategyMeta[];
  symbol: string;
  strategyId: number;
  riskPct: number;
  isDark: boolean;
  onChangeSymbol: (sym: string) => void;
  onChangeStrategyId: (id: number) => void;
  onChangeRiskPct: (r: number) => void;
}

type PeriodKey = '2026' | '2025' | '2024' | '2023' | '2022' | '2021' | '2025-2026' | 'all';

const PERIOD_BOUNDS: Record<PeriodKey, { label: string; fromYear: number; toYear: number }> = {
  '2026': { label: '2026 (OOS)', fromYear: 2026, toYear: 2026 },
  '2025': { label: '2025 (OOS)', fromYear: 2025, toYear: 2025 },
  '2024': { label: '2024', fromYear: 2024, toYear: 2024 },
  '2023': { label: '2023', fromYear: 2023, toYear: 2023 },
  '2022': { label: '2022', fromYear: 2022, toYear: 2022 },
  '2021': { label: '2021', fromYear: 2021, toYear: 2021 },
  '2025-2026': { label: '2025–2026 OOS', fromYear: 2025, toYear: 2026 },
  all: { label: 'Full 6Y (2021–2026)', fromYear: 2021, toYear: 2026 },
};

const TIMEFRAMES: Timeframe[] = ['5m', '15m', '30m', '1h', '4h', '1d'];
const TF_SEC: Record<Timeframe, number> = {
  '1m': 60,
  '5m': 300,
  '15m': 900,
  '30m': 1800,
  '1h': 3600,
  '4h': 14400,
  '1d': 86400,
};

function formatUtc(sec: number): string {
  const d = new Date(sec * 1000);
  return d.toISOString().replace('T', ' ').slice(0, 16) + ' UTC';
}

function formatHold(mins: number): string {
  if (mins < 60) return `${mins}m`;
  const h = Math.floor(mins / 60);
  const m = mins % 60;
  if (h < 24) return `${h}h ${m}m`;
  const d = Math.floor(h / 24);
  return `${d}d ${h % 24}h`;
}

function EquityAndDrawdownSvg({
  points,
  isDark,
}: {
  points: NonNullable<EaBacktestResponse['equityCurve']>;
  isDark: boolean;
}) {
  if (points.length < 2) {
    return (
      <div className="flex h-52 items-center justify-center text-xs text-slate-500 dark:text-[#8A99B0]">
        Not enough trades in this window to draw equity curve.
      </div>
    );
  }

  const W = 880;
  const H_EQ = 165;
  const H_DD = 72;
  const PAD_L = 62;
  const PAD_R = 16;
  const PAD_T = 14;
  const PAD_B = 14;

  const eqVals = points.map((p) => p.equityUsd);
  const minEq = Math.min(...eqVals);
  const maxEq = Math.max(...eqVals);
  const eqRange = Math.max(1, maxEq - minEq);

  const ddVals = points.map((p) => p.ddPct);
  const maxDd = Math.max(1, ...ddVals);

  const xAt = (i: number) => PAD_L + (i / (points.length - 1)) * (W - PAD_L - PAD_R);
  const yEq = (v: number) => PAD_T + (1 - (v - minEq) / eqRange) * (H_EQ - PAD_T - PAD_B);
  const yDd = (v: number) => 8 + (v / maxDd) * (H_DD - 18);

  const eqLine = points.map((p, i) => `${i === 0 ? 'M' : 'L'}${xAt(i).toFixed(1)},${yEq(p.equityUsd).toFixed(1)}`).join(' ');
  const eqArea = `${eqLine} L${xAt(points.length - 1).toFixed(1)},${H_EQ - PAD_B} L${PAD_L},${H_EQ - PAD_B} Z`;

  const ddLine = points.map((p, i) => `${i === 0 ? 'M' : 'L'}${xAt(i).toFixed(1)},${yDd(p.ddPct).toFixed(1)}`).join(' ');
  const ddArea = `${ddLine} L${xAt(points.length - 1).toFixed(1)},8 L${PAD_L},8 Z`;

  const startEq = points[0].equityUsd;
  const endEq = points[points.length - 1].equityUsd;
  const isPos = endEq >= startEq;

  return (
    <div className="space-y-1.5">
      <svg viewBox={`0 0 ${W} ${H_EQ}`} className="h-[170px] w-full">
        <defs>
          <linearGradient id="qnEqGrad" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor={isPos ? '#10B981' : '#F43F5E'} stopOpacity={isDark ? 0.28 : 0.22} />
            <stop offset="100%" stopColor={isPos ? '#10B981' : '#F43F5E'} stopOpacity={0.0} />
          </linearGradient>
        </defs>
        {[0, 0.5, 1].map((frac) => {
          const val = minEq + frac * eqRange;
          const y = yEq(val);
          return (
            <g key={frac}>
              <line
                x1={PAD_L}
                x2={W - PAD_R}
                y1={y}
                y2={y}
                stroke={isDark ? '#1D2636' : '#E2E8F0'}
                strokeWidth="1"
              />
              <text
                x={PAD_L - 8}
                y={y + 3}
                textAnchor="end"
                fill={isDark ? '#8A99B0' : '#64748B'}
                fontSize="10"
                fontFamily="JetBrains Mono, monospace"
              >
                ${val >= 1000 ? `${(val / 1000).toFixed(1)}k` : val.toFixed(0)}
              </text>
            </g>
          );
        })}
        <path d={eqArea} fill="url(#qnEqGrad)" />
        <path d={eqLine} fill="none" stroke={isPos ? '#10B981' : '#F43F5E'} strokeWidth="2" />
      </svg>

      <svg viewBox={`0 0 ${W} ${H_DD}`} className="h-[72px] w-full">
        <line x1={PAD_L} x2={W - PAD_R} y1={8} y2={8} stroke={isDark ? '#1D2636' : '#E2E8F0'} strokeWidth="1" />
        <line x1={PAD_L} x2={W - PAD_R} y1={H_DD - 10} y2={H_DD - 10} stroke={isDark ? '#1D2636' : '#E2E8F0'} strokeWidth="1" strokeDasharray="3 3" />
        <text x={PAD_L - 8} y={11} textAnchor="end" fill={isDark ? '#8A99B0' : '#64748B'} fontSize="10" fontFamily="JetBrains Mono, monospace">
          0%
        </text>
        <text x={PAD_L - 8} y={H_DD - 7} textAnchor="end" fill="#F43F5E" fontSize="10" fontFamily="JetBrains Mono, monospace">
          -{maxDd.toFixed(1)}%
        </text>
        <path d={ddArea} fill="rgba(244, 63, 94, 0.22)" />
        <path d={ddLine} fill="none" stroke="#F43F5E" strokeWidth="1.4" />
      </svg>
    </div>
  );
}

export default function EaTerminalView({
  instruments,
  strategies,
  symbol,
  strategyId,
  riskPct,
  isDark,
  onChangeSymbol,
  onChangeStrategyId,
  onChangeRiskPct,
}: EaTerminalViewProps) {
  const [interval, setIntervalState] = useState<Timeframe>('15m');
  const [period, setPeriod] = useState<PeriodKey>('2026');
  const [costMult, setCostMult] = useState<1.0 | 1.5 | 2.0>(1.0);
  const [deposit, setDeposit] = useState<number>(10000);
  const [compounding, setCompounding] = useState<boolean>(true);
  const [showZones, setShowZones] = useState<boolean>(true);
  const [chartStyle, setChartStyle] = useState<ChartStyleMode>('candles');
  const [showSymbolModal, setShowSymbolModal] = useState<boolean>(false);

  const [bars, setBars] = useState<CandleBar[]>([]);
  const [barsSymbol, setBarsSymbol] = useState<string>(symbol);
  const [loadingBars, setLoadingBars] = useState<boolean>(false);
  const [backtest, setBacktest] = useState<EaBacktestResponse | null>(null);
  const [loadingSim, setLoadingSim] = useState<boolean>(false);
  const [simError, setSimError] = useState<string | null>(null);

  const barsReqIdRef = useRef<number>(0);
  const simReqIdRef = useRef<number>(0);
  const intervalRef = useRef<Timeframe>(interval);
  intervalRef.current = interval;

  const [selectedTradeId, setSelectedTradeId] = useState<number | null>(null);
  const [isPlaying, setIsPlaying] = useState<boolean>(false);
  const [playbackSpeed, setPlaybackSpeed] = useState<1 | 2 | 4>(1);

  const [analyticsTab, setAnalyticsTab] = useState<'equity' | 'ledger' | 'attribution'>('equity');
  const [ledgerSide, setLedgerSide] = useState<'ALL' | 'LONG' | 'SHORT'>('ALL');
  const [ledgerOutcome, setLedgerOutcome] = useState<'ALL' | 'WIN' | 'LOSS'>('ALL');
  const [ledgerSub, setLedgerSub] = useState<string>('ALL');
  const [ledgerQuery, setLedgerQuery] = useState<string>('');
  const [ledgerPage, setLedgerPage] = useState<number>(0);

  const activeInst = useMemo(
    () => instruments.find((i) => i.symbol === symbol) || instruments[0],
    [instruments, symbol]
  );
  const activeStrat = useMemo(
    () => strategies.find((s) => s.id === strategyId) || strategies[0],
    [strategies, strategyId]
  );

  const decimals = activeInst?.decimals ?? 2;
  const periodCfg = PERIOD_BOUNDS[period];

  const trades = useMemo(
    () => (backtest && backtest.symbol === symbol && backtest.strategyId === strategyId ? backtest.trades ?? [] : []),
    [backtest, symbol, strategyId]
  );
  const selectedTrade = useMemo(
    () => (selectedTradeId !== null ? trades.find((t) => t.id === selectedTradeId) ?? null : null),
    [trades, selectedTradeId]
  );

  // Fetch OHLCV centered around a timestamp or period (guarded by monotonic request ID to prevent stale overwrites)
  const fetchBarsWindow = useCallback(
    async (sym: string, tf: Timeframe, centerSec?: number) => {
      const reqId = ++barsReqIdRef.current;
      setLoadingBars(true);
      try {
        const tfSec = TF_SEC[tf];
        const params = new URLSearchParams({ symbol: sym, interval: tf, limit: '1500' });
        if (centerSec) {
          const halfSpan = tfSec * 700;
          params.set('from', String(Math.max(1609459200, Math.floor(centerSec - halfSpan))));
          params.set('to', String(Math.floor(centerSec + halfSpan)));
        } else {
          const fromSec = Math.floor(Date.UTC(periodCfg.fromYear, 0, 1) / 1000);
          const toSec = Math.floor(Date.UTC(periodCfg.toYear + 1, 0, 1) / 1000) - 1;
          params.set('from', String(fromSec));
          params.set('to', String(toSec));
        }
        const res = await fetch(`/api/market/ohlcv?${params.toString()}`);
        if (!res.ok) throw new Error(`OHLCV HTTP ${res.status}`);
        const data = (await res.json()) as OhlcvResponse;
        if (reqId !== barsReqIdRef.current) return;
        setBars(data.bars || []);
        setBarsSymbol(sym);
      } catch {
        // Keep previous bars on transient failure
      } finally {
        if (reqId === barsReqIdRef.current) setLoadingBars(false);
      }
    },
    [periodCfg.fromYear, periodCfg.toYear]
  );

  // Run backtest whenever core simulation parameters change (150ms debounce + monotonic simReqIdRef)
  useEffect(() => {
    const reqId = ++simReqIdRef.current;
    const controller = new AbortController();
    setLoadingSim(true);
    setSimError(null);
    setIsPlaying(false);
    setLedgerPage(0);
    setLedgerSub('ALL');
    setSelectedTradeId(null);

    const debounceTimer = setTimeout(() => {
      fetch('/api/ea/backtest', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        signal: controller.signal,
        body: JSON.stringify({
          strategyId,
          symbol,
          costMult,
          fromYear: periodCfg.fromYear,
          toYear: periodCfg.toYear,
          deposit,
          riskPct,
          compounding,
        }),
      })
        .then(async (res) => {
          const json = await res.json();
          if (!res.ok) throw new Error(json.error || `HTTP ${res.status}`);
          return json as EaBacktestResponse;
        })
        .then((data) => {
          if (reqId !== simReqIdRef.current) return;
          setBacktest(data);
          const tfNow = intervalRef.current;
          if (!data.unsupportedOnSymbol && data.trades && data.trades.length > 0) {
            const recentWins = data.trades.slice(-30).filter((t) => t.rMultiple > 0);
            const initial = recentWins.length > 0 ? recentWins[recentWins.length - 1] : data.trades[data.trades.length - 1];
            setSelectedTradeId(initial.id);
            fetchBarsWindow(symbol, tfNow, initial.entryTime);
          } else {
            setSelectedTradeId(null);
            fetchBarsWindow(symbol, tfNow);
          }
        })
        .catch((err) => {
          if (reqId !== simReqIdRef.current || (err instanceof Error && err.name === 'AbortError')) return;
          setSimError(err instanceof Error ? err.message : 'Simulation failed');
        })
        .finally(() => {
          if (reqId === simReqIdRef.current) setLoadingSim(false);
        });
    }, 150);

    return () => {
      clearTimeout(debounceTimer);
      controller.abort();
    };
  }, [strategyId, symbol, costMult, periodCfg.fromYear, periodCfg.toYear, deposit, riskPct, compounding, fetchBarsWindow]);

  // Refetch bars when timeframe changes (keeping focus on selected trade if present)
  const prevIntervalRef = useRef<Timeframe>(interval);
  useEffect(() => {
    if (prevIntervalRef.current !== interval) {
      prevIntervalRef.current = interval;
      fetchBarsWindow(symbol, interval, selectedTrade?.entryTime);
    }
  }, [interval, symbol, selectedTrade?.entryTime, fetchBarsWindow]);

  // Ensure bars cover the selected trade whenever user clicks a trade or steps playback
  const handleSelectTrade = useCallback(
    (tradeId: number) => {
      setSelectedTradeId(tradeId);
      const tr = trades.find((t) => t.id === tradeId);
      if (!tr) return;
      const loadedLo = bars.length > 0 ? bars[0].time : Infinity;
      const loadedHi = bars.length > 0 ? bars[bars.length - 1].time : -Infinity;
      const pad = TF_SEC[interval] * 40;
      if (tr.entryTime < loadedLo + pad || tr.exitTime > loadedHi - pad) {
        fetchBarsWindow(symbol, interval, tr.entryTime);
      }
    },
    [trades, bars, interval, symbol, fetchBarsWindow]
  );

  const handleStepTrade = useCallback(
    (dir: 'first' | 'prev' | 'next' | 'last') => {
      if (trades.length === 0) return;
      const curIdx = selectedTradeId !== null ? trades.findIndex((t) => t.id === selectedTradeId) : -1;
      let nextIdx = curIdx;
      if (dir === 'first') nextIdx = 0;
      else if (dir === 'last') nextIdx = trades.length - 1;
      else if (dir === 'prev') nextIdx = curIdx <= 0 ? 0 : curIdx - 1;
      else if (dir === 'next') nextIdx = curIdx < 0 ? 0 : Math.min(trades.length - 1, curIdx + 1);
      handleSelectTrade(trades[nextIdx].id);
    },
    [trades, selectedTradeId, handleSelectTrade]
  );

  // Auto-step playback timer (pure state updates via refs — zero side effects inside state updater)
  const selectedTradeIdRef = useRef<number | null>(selectedTradeId);
  selectedTradeIdRef.current = selectedTradeId;
  const barsRef = useRef<CandleBar[]>(bars);
  barsRef.current = bars;

  useEffect(() => {
    if (!isPlaying || trades.length === 0) return;
    const ms = playbackSpeed === 4 ? 450 : playbackSpeed === 2 ? 900 : 1650;
    const timer = setInterval(() => {
      const curId = selectedTradeIdRef.current;
      const idx = curId !== null ? trades.findIndex((t) => t.id === curId) : -1;
      if (idx >= trades.length - 1) {
        setIsPlaying(false);
        return;
      }
      const nxt = trades[Math.max(0, idx + 1)];
      setSelectedTradeId(nxt.id);
      const curBars = barsRef.current;
      const loadedLo = curBars.length > 0 ? curBars[0].time : Infinity;
      const loadedHi = curBars.length > 0 ? curBars[curBars.length - 1].time : -Infinity;
      if (nxt.entryTime < loadedLo || nxt.exitTime > loadedHi) {
        fetchBarsWindow(symbol, intervalRef.current, nxt.entryTime);
      }
    }, ms);
    return () => clearInterval(timer);
  }, [isPlaying, playbackSpeed, trades, symbol, fetchBarsWindow]);

  // Filtered Trade Ledger
  const subEngineNames = useMemo(
    () => Array.from(new Set(trades.map((t) => t.subEngine))).sort(),
    [trades]
  );

  const filteredLedger = useMemo(() => {
    const q = ledgerQuery.trim().toLowerCase();
    return trades
      .filter((t) => {
        if (ledgerSide !== 'ALL' && t.side !== ledgerSide) return false;
        if (ledgerOutcome === 'WIN' && t.rMultiple <= 0) return false;
        if (ledgerOutcome === 'LOSS' && t.rMultiple > 0) return false;
        if (ledgerSub !== 'ALL' && t.subEngine !== ledgerSub) return false;
        if (q) {
          const hit =
            String(t.id).includes(q) ||
            t.subEngine.toLowerCase().includes(q) ||
            t.reason.toLowerCase().includes(q) ||
            formatUtc(t.entryTime).toLowerCase().includes(q);
          if (!hit) return false;
        }
        return true;
      })
      .slice()
      .reverse();
  }, [trades, ledgerSide, ledgerOutcome, ledgerSub, ledgerQuery]);

  const PAGE_SIZE = 50;
  const pageCount = Math.max(1, Math.ceil(filteredLedger.length / PAGE_SIZE));
  const pagedTrades = filteredLedger.slice(ledgerPage * PAGE_SIZE, (ledgerPage + 1) * PAGE_SIZE);

  // Grouped strategy options across the 6 v1.25 operating groups
  const groupedStrategies = useMemo(() => {
    const groups: Record<string, { label: string; items: EaStrategyMeta[] }> = {
      HYBRID: { label: '1 · [HYBRID] Apex Hybrid Default (0)', items: [] },
      FLAGSHIP: { label: '2 · [FLAGSHIP] Intraday High-WR (1–6)', items: [] },
      SNIPER: { label: '3 · [SNIPER] High-R:R Convex (7–8)', items: [] },
      ATR_ADAPT: { label: '4 · [ATR-ADAPT] Volatility-Adaptive (9–10)', items: [] },
      SWING_MULTI: { label: '5 · [SWING / MULTI] Long-Hold & Multi-Asset (11–15)', items: [] },
      LEGACY_SCALP: { label: '6 · [LEGACY / SCALP!] Ping-Sensitive / High DD (16–19)', items: [] },
    };
    for (const s of strategies) {
      if (groups[s.group]) groups[s.group].items.push(s);
    }
    return Object.values(groups).filter((g) => g.items.length > 0);
  }, [strategies]);

  const sniperTrioStrat = useMemo(
    () => strategies.find((s) => s.enum === 'QN_STRAT_SNIPER_CONVEX_TRIO'),
    [strategies]
  );

  // Monthly heatmap grid
  const monthlyGrid = useMemo(() => {
    const map = new Map<string, { netR: number; trades: number }>();
    const yearsSet = new Set<number>();
    for (const m of backtest?.monthly ?? []) {
      map.set(`${m.year}-${m.month}`, { netR: m.netR, trades: m.trades });
      yearsSet.add(m.year);
    }
    return { map, years: Array.from(yearsSet).sort() };
  }, [backtest?.monthly]);

  const m = backtest?.metrics;
  const mt5 = backtest?.mt5Reference ?? activeStrat?.mt5_2026 ?? null;

  return (
    <div className="flex flex-col gap-4">
      {/* Execution Control Bar */}
      <div className="flex flex-wrap items-center gap-2 rounded-lg border border-[#DCE3ED] bg-white px-3.5 py-2.5 text-xs dark:border-[#1D2636] dark:bg-[#11161F]">
        {/* Market Picker */}
        <button
          type="button"
          onClick={() => setShowSymbolModal(true)}
          className="inline-flex h-8 items-center gap-2 rounded-md border border-[#DCE3ED] bg-[#F4F6F9] px-3 font-display font-semibold text-slate-900 hover:border-[#A67518] dark:border-[#1D2636] dark:bg-[#0A0D12] dark:text-[#E6ECF5] dark:hover:border-[#D9A441]"
        >
          <span>{activeInst?.displayName || symbol}</span>
          <ChevronDown className="h-3.5 w-3.5 text-slate-400" />
        </button>

        {/* Strategy Selector (v1.25 6-Group Enum 0..19) */}
        <div className="relative min-w-[260px] flex-1 sm:max-w-[360px]">
          <select
            aria-label="Select Quantum Neon Strategy"
            value={strategyId}
            onChange={(e) => onChangeStrategyId(Number(e.target.value))}
            className="h-8 w-full appearance-none rounded-md border border-[#DCE3ED] bg-[#F4F6F9] pl-3 pr-8 font-medium text-slate-900 focus:border-[#A67518] focus:outline-none dark:border-[#1D2636] dark:bg-[#0A0D12] dark:text-[#E6ECF5] dark:focus:border-[#D9A441]"
          >
            {groupedStrategies.map((grp) => (
              <optgroup key={grp.label} label={grp.label}>
                {grp.items.map((s) => (
                  <option key={s.id} value={s.id}>
                    [{s.id}] {s.dropdownLabel || s.name} ({s.defaultSym})
                  </option>
                ))}
              </optgroup>
            ))}
          </select>
          <ChevronDown className="pointer-events-none absolute right-2.5 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-slate-400" />
        </div>

        {/* Timeframes */}
        <div className="flex items-center rounded-md border border-[#DCE3ED] bg-[#F4F6F9] p-0.5 dark:border-[#1D2636] dark:bg-[#0A0D12]">
          {TIMEFRAMES.map((tf) => (
            <button
              key={tf}
              type="button"
              onClick={() => setIntervalState(tf)}
              className={`rounded px-2 py-1 font-mono text-[11px] font-medium transition-colors ${
                interval === tf
                  ? 'bg-slate-900 text-white dark:bg-[#1D2636] dark:text-[#D9A441]'
                  : 'text-slate-600 hover:text-slate-900 dark:text-[#8A99B0] dark:hover:text-[#E6ECF5]'
              }`}
            >
              {tf}
            </button>
          ))}
        </div>

        {/* Period Window */}
        <select
          aria-label="Backtest Period"
          value={period}
          onChange={(e) => setPeriod(e.target.value as PeriodKey)}
          className="h-8 rounded-md border border-[#DCE3ED] bg-[#F4F6F9] px-2.5 font-medium text-slate-800 focus:border-[#A67518] focus:outline-none dark:border-[#1D2636] dark:bg-[#0A0D12] dark:text-[#E6ECF5]"
        >
          {(Object.keys(PERIOD_BOUNDS) as PeriodKey[]).map((k) => (
            <option key={k} value={k}>
              {PERIOD_BOUNDS[k].label}
            </option>
          ))}
        </select>

        {/* Cost Stress */}
        <div className="flex items-center rounded-md border border-[#DCE3ED] bg-[#F4F6F9] p-0.5 dark:border-[#1D2636] dark:bg-[#0A0D12]">
          {([1.0, 1.5, 2.0] as const).map((cm) => (
            <button
              key={cm}
              type="button"
              onClick={() => setCostMult(cm)}
              className={`rounded px-2 py-1 font-mono text-[11px] font-medium transition-colors ${
                costMult === cm
                  ? cm === 2.0
                    ? 'bg-rose-600 text-white'
                    : 'bg-slate-900 text-white dark:bg-[#D9A441] dark:text-slate-950'
                  : 'text-slate-600 hover:text-slate-900 dark:text-[#8A99B0]'
              }`}
            >
              {cm.toFixed(1)}×
            </button>
          ))}
        </div>

        {/* Deposit & Risk% */}
        <div className="flex items-center gap-1.5 rounded-md border border-[#DCE3ED] bg-[#F4F6F9] px-2 py-1 font-mono text-[11px] dark:border-[#1D2636] dark:bg-[#0A0D12]">
          <span className="text-slate-500 dark:text-[#8A99B0]">$</span>
          <input
            type="number"
            aria-label="Initial Deposit USD"
            min={500}
            max={1000000}
            step={1000}
            value={deposit}
            onChange={(e) => setDeposit(Math.max(100, Number(e.target.value) || 10000))}
            className="w-16 bg-transparent text-slate-900 focus:outline-none dark:text-[#E6ECF5]"
          />
          <span className="text-slate-400">|</span>
          <input
            type="number"
            aria-label="Risk Percent per Trade"
            min={0.1}
            max={5.0}
            step={0.1}
            value={riskPct}
            onChange={(e) => onChangeRiskPct(Math.max(0.05, Math.min(10, Number(e.target.value) || 1.0)))}
            className="w-10 bg-transparent text-right text-slate-900 focus:outline-none dark:text-[#E6ECF5]"
          />
          <span className="text-slate-500 dark:text-[#8A99B0]">%R</span>
        </div>

        {/* Compounding + Zones + Chart Style */}
        <button
          type="button"
          onClick={() => setCompounding((v) => !v)}
          className={`h-8 rounded-md border px-2.5 font-medium transition-colors ${
            compounding
              ? 'border-[#A67518]/50 bg-amber-50 text-[#A67518] dark:border-[#D9A441]/50 dark:bg-[#D9A441]/10 dark:text-[#D9A441]'
              : 'border-[#DCE3ED] text-slate-600 dark:border-[#1D2636] dark:text-[#8A99B0]'
          }`}
        >
          {compounding ? 'Compound' : 'Fixed $'}
        </button>

        <button
          type="button"
          onClick={() => setShowZones((v) => !v)}
          className={`inline-flex h-8 items-center gap-1 rounded-md border px-2.5 font-medium transition-colors ${
            showZones
              ? 'border-sky-500/50 bg-sky-50 text-sky-700 dark:border-[#38BDF8]/40 dark:bg-[#38BDF8]/10 dark:text-[#38BDF8]'
              : 'border-[#DCE3ED] text-slate-600 dark:border-[#1D2636] dark:text-[#8A99B0]'
          }`}
        >
          <Layers className="h-3.5 w-3.5" />
          Zones
        </button>

        <select
          aria-label="Chart Style"
          value={chartStyle}
          onChange={(e) => setChartStyle(e.target.value as ChartStyleMode)}
          className="h-8 rounded-md border border-[#DCE3ED] bg-[#F4F6F9] px-2 text-slate-700 focus:outline-none dark:border-[#1D2636] dark:bg-[#0A0D12] dark:text-[#8A99B0]"
        >
          <option value="candles">Candles</option>
          <option value="hollow">Hollow</option>
          <option value="heikin_ashi">Heikin Ashi</option>
        </select>
      </div>

      {/* Unsupported Symbol Guard (Zero Fabricated Data) */}
      {backtest?.unsupportedOnSymbol && (
        <div className="flex flex-wrap items-center justify-between gap-4 rounded-lg border border-amber-500/40 bg-amber-50/80 px-4 py-3.5 text-sm dark:border-[#D9A441]/40 dark:bg-[#D9A441]/10">
          <div className="flex items-start gap-3">
            <AlertTriangle className="mt-0.5 h-5 w-5 shrink-0 text-[#A67518] dark:text-[#D9A441]" />
            <div>
              <div className="font-display font-semibold text-slate-900 dark:text-[#E6ECF5]">
                {backtest.strategyName} is calibrated exclusively for {backtest.recommendedSymbol}
              </div>
              <p className="mt-0.5 text-xs leading-relaxed text-slate-700 dark:text-slate-300">
                {backtest.message}
              </p>
            </div>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={() => onChangeSymbol(backtest.recommendedSymbol || 'XAUUSD')}
              className="inline-flex items-center gap-1.5 rounded-md bg-[#A67518] px-3 py-1.5 text-xs font-semibold text-white hover:bg-[#8E6212] dark:bg-[#D9A441] dark:text-slate-950"
            >
              Switch to {backtest.recommendedSymbol || 'XAUUSD'}
              <ArrowRight className="h-3.5 w-3.5" />
            </button>
            {sniperTrioStrat && (
              <button
                type="button"
                onClick={() => onChangeStrategyId(sniperTrioStrat.id)}
                className="rounded-md border border-[#DCE3ED] bg-white px-3 py-1.5 text-xs font-medium text-slate-800 hover:bg-slate-50 dark:border-[#1D2636] dark:bg-[#11161F] dark:text-[#E6ECF5]"
              >
                Run {sniperTrioStrat.name} ({sniperTrioStrat.id}) on {symbol}
              </button>
            )}
          </div>
        </div>
      )}

      {simError && (
        <div className="rounded-lg border border-rose-500/40 bg-rose-50 px-4 py-3 text-xs text-rose-700 dark:bg-rose-950/30 dark:text-rose-300">
          Simulation error: {simError}
        </div>
      )}

      {/* Main Split Stage: Chart + Forensic Inspector */}
      <div className="grid grid-cols-1 gap-4 xl:grid-cols-12">
        <div className="xl:col-span-9">
          <EaChartCanvas
            symbol={symbol}
            interval={interval}
            decimals={decimals}
            bars={barsSymbol === symbol ? bars : []}
            trades={trades}
            selectedTradeId={selectedTradeId}
            onSelectTrade={handleSelectTrade}
            showZones={showZones}
            chartStyle={chartStyle}
            isDark={isDark}
            loading={loadingBars || loadingSim}
            isPlaying={isPlaying}
            playbackSpeed={playbackSpeed}
            onTogglePlay={() => setIsPlaying((p) => !p)}
            onChangeSpeed={setPlaybackSpeed}
            onStepTrade={handleStepTrade}
          />
        </div>

        {/* Right Inspector Rail */}
        <aside className="flex flex-col gap-3 xl:col-span-3">
          {/* Forensic Selected Trade Inspector */}
          <div className="rounded-lg border border-[#DCE3ED] bg-white p-4 dark:border-[#1D2636] dark:bg-[#11161F]">
            <div className="flex items-center justify-between border-b border-[#DCE3ED] pb-2.5 dark:border-[#1D2636]">
              <h3 className="font-display text-sm font-semibold text-slate-900 dark:text-[#E6ECF5]">
                Trade Forensic Inspector
              </h3>
              {selectedTrade && (
                <span className="font-mono text-[11px] text-slate-500 dark:text-[#8A99B0]">
                  #{selectedTrade.id}
                </span>
              )}
            </div>

            {selectedTrade ? (
              <div className="mt-3 space-y-3 text-xs">
                <div className="flex items-center justify-between">
                  <div className="flex items-center gap-2">
                    <span
                      className={`rounded px-2 py-0.5 font-mono text-[11px] font-semibold ${
                        selectedTrade.side === 'LONG'
                          ? 'bg-emerald-500/15 text-emerald-700 dark:text-emerald-400'
                          : 'bg-rose-500/15 text-rose-700 dark:text-rose-400'
                      }`}
                    >
                      {selectedTrade.side}
                    </span>
                    <span className="font-medium text-slate-800 dark:text-[#E6ECF5]">
                      {selectedTrade.subEngine}
                    </span>
                  </div>
                  <span className="rounded border border-[#DCE3ED] px-1.5 py-0.5 font-mono text-[10px] text-slate-600 dark:border-[#1D2636] dark:text-[#8A99B0]">
                    {selectedTrade.reason}
                  </span>
                </div>

                {/* Primary Outcome */}
                <div className="flex items-baseline justify-between rounded-md bg-[#F4F6F9] px-3 py-2 font-mono tabular-nums dark:bg-[#0A0D12]">
                  <div>
                    <div className="text-[10px] text-slate-500 dark:text-[#8A99B0]">Realized R</div>
                    <div
                      className={`text-base font-bold ${
                        selectedTrade.rMultiple >= 0
                          ? 'text-emerald-600 dark:text-emerald-400'
                          : 'text-rose-600 dark:text-rose-400'
                      }`}
                    >
                      {selectedTrade.rMultiple >= 0 ? '+' : ''}
                      {selectedTrade.rMultiple.toFixed(2)}R
                    </div>
                  </div>
                  <div className="text-right">
                    <div className="text-[10px] text-slate-500 dark:text-[#8A99B0]">PnL ({riskPct}% risk)</div>
                    <div
                      className={`text-sm font-semibold ${
                        selectedTrade.pnlUsd >= 0
                          ? 'text-emerald-600 dark:text-emerald-400'
                          : 'text-rose-600 dark:text-rose-400'
                      }`}
                    >
                      {selectedTrade.pnlUsd >= 0 ? '+' : ''}$
                      {selectedTrade.pnlUsd.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                    </div>
                  </div>
                </div>

                {/* Price Levels */}
                <dl className="grid grid-cols-2 gap-y-2 border-t border-[#DCE3ED] pt-2.5 font-mono text-[11px] tabular-nums dark:border-[#1D2636]">
                  <dt className="font-sans text-slate-500 dark:text-[#8A99B0]">Entry Price</dt>
                  <dd className="text-right font-semibold text-[#A67518] dark:text-[#D9A441]">
                    {selectedTrade.entryPrice.toFixed(decimals)}
                  </dd>

                  <dt className="font-sans text-slate-500 dark:text-[#8A99B0]">Initial SL</dt>
                  <dd className="text-right text-rose-600 dark:text-rose-400">
                    {selectedTrade.stopLoss.toFixed(decimals)}
                  </dd>

                  <dt className="font-sans text-slate-500 dark:text-[#8A99B0]">Exit Price</dt>
                  <dd className="text-right font-semibold text-slate-900 dark:text-[#E6ECF5]">
                    {selectedTrade.exitPrice.toFixed(decimals)}
                  </dd>

                  <dt className="font-sans text-slate-500 dark:text-[#8A99B0]">Risk Distance</dt>
                  <dd className="text-right text-slate-700 dark:text-slate-300">
                    {selectedTrade.riskDist.toFixed(decimals)} (
                    {selectedTrade.entryPrice > 0
                      ? ((selectedTrade.riskDist / selectedTrade.entryPrice) * 100).toFixed(2)
                      : '0.00'}
                    %)
                  </dd>

                  <dt className="font-sans text-slate-500 dark:text-[#8A99B0]">Hold Duration</dt>
                  <dd className="text-right text-slate-700 dark:text-slate-300">
                    {formatHold(selectedTrade.holdMins)}
                  </dd>

                  <dt className="font-sans text-slate-500 dark:text-[#8A99B0]">Entry UTC</dt>
                  <dd className="text-right text-[10px] text-slate-600 dark:text-[#8A99B0]">
                    {formatUtc(selectedTrade.entryTime).replace(' UTC', '')}
                  </dd>

                  <dt className="font-sans text-slate-500 dark:text-[#8A99B0]">Exit UTC</dt>
                  <dd className="text-right text-[10px] text-slate-600 dark:text-[#8A99B0]">
                    {formatUtc(selectedTrade.exitTime).replace(' UTC', '')}
                  </dd>
                </dl>

                {/* MFE / MAE Excursion Meter */}
                <div className="border-t border-[#DCE3ED] pt-2.5 dark:border-[#1D2636]">
                  <div className="flex items-center justify-between font-mono text-[11px] tabular-nums">
                    <span className="text-rose-600 dark:text-rose-400">MAE {selectedTrade.maeR.toFixed(2)}R</span>
                    <span className="text-emerald-600 dark:text-emerald-400">MFE +{selectedTrade.mfeR.toFixed(2)}R</span>
                  </div>
                  <div className="mt-1.5 flex h-1.5 overflow-hidden rounded-full bg-slate-200 dark:bg-[#1D2636]">
                    <div
                      className="bg-rose-500"
                      style={{
                        width: `${Math.min(50, Math.abs(selectedTrade.maeR) * 40)}%`,
                      }}
                    />
                    <div
                      className="bg-emerald-500"
                      style={{
                        width: `${Math.min(100, Math.max(4, selectedTrade.mfeR * 12))}%`,
                      }}
                    />
                  </div>
                </div>
              </div>
            ) : (
              <p className="mt-3 text-xs text-slate-500 dark:text-[#8A99B0]">
                Select any trade in the ledger or use the Playback Ribbon to inspect exact Entry, SL, BE/Trail, and MFE/MAE telemetry.
              </p>
            )}
          </div>

          {/* Strategy Brief + Authoritative MT5 2026 Reference */}
          {activeStrat && (
            <div className="rounded-lg border border-[#DCE3ED] bg-white p-4 dark:border-[#1D2636] dark:bg-[#11161F]">
              <div className="flex items-center justify-between gap-2">
                <h3 className="font-display text-sm font-semibold text-slate-900 dark:text-[#E6ECF5]">
                  [{activeStrat.id}] {activeStrat.name}
                </h3>
                <span
                  className={`rounded px-1.5 py-0.5 font-mono text-[10px] font-semibold ${
                    activeStrat.group === 'LEGACY_SCALP'
                      ? 'bg-rose-500/15 text-rose-700 dark:text-rose-400'
                      : activeStrat.group === 'FLAGSHIP'
                        ? 'bg-amber-500/15 text-[#A67518] dark:text-[#D9A441]'
                        : activeStrat.group === 'SNIPER' || activeStrat.group === 'HYBRID'
                          ? 'bg-emerald-500/15 text-emerald-700 dark:text-emerald-400'
                          : 'bg-slate-100 text-slate-600 dark:bg-[#1D2636] dark:text-[#8A99B0]'
                  }`}
                >
                  {activeStrat.groupBadge || activeStrat.group}
                </span>
              </div>
              <p className="mt-1.5 text-xs leading-relaxed text-slate-600 dark:text-[#8A99B0]">
                {activeStrat.summary}
              </p>
              <div className="mt-2 font-mono text-[10px] text-slate-500 dark:text-[#8A99B0]">
                Engine: {activeStrat.engine} · Magic {activeStrat.magic}
              </div>

              {mt5 && (
                <div className="mt-3 rounded-md border border-emerald-500/30 bg-emerald-50/50 p-2.5 dark:border-emerald-500/25 dark:bg-emerald-950/20">
                  <div className="flex items-center gap-1.5 text-[11px] font-semibold text-emerald-800 dark:text-emerald-300">
                    <ShieldCheck className="h-3.5 w-3.5" />
                    MT5 Model=4 Benchmark (2026 · {mt5.sym})
                  </div>
                  <div className="mt-1.5 grid grid-cols-3 gap-2 font-mono text-[11px] tabular-nums">
                    <div>
                      <div className="text-[10px] text-slate-500 dark:text-[#8A99B0]">Return</div>
                      <div className="font-semibold text-emerald-700 dark:text-emerald-400">
                        {mt5.netUsd > 0 ? `+${mt5.retPct.toFixed(1)}%` : 'Ref Log'}
                      </div>
                    </div>
                    <div>
                      <div className="text-[10px] text-slate-500 dark:text-[#8A99B0]">PF / WR</div>
                      <div className="font-semibold text-slate-900 dark:text-[#E6ECF5]">
                        {mt5.pf.toFixed(2)} / {mt5.wr.toFixed(0)}%
                      </div>
                    </div>
                    <div>
                      <div className="text-[10px] text-slate-500 dark:text-[#8A99B0]">EqDD</div>
                      <div className="font-semibold text-slate-900 dark:text-[#E6ECF5]">
                        {mt5.eqDdPct.toFixed(2)}%
                      </div>
                    </div>
                  </div>
                </div>
              )}
            </div>
          )}
        </aside>
      </div>

      {/* Lower Analytics Deck */}
      {m && !backtest?.unsupportedOnSymbol && (
        <section className="overflow-hidden rounded-lg border border-[#DCE3ED] bg-white dark:border-[#1D2636] dark:bg-[#11161F]">
          {/* Hairline-Divided KPI Ledger Strip */}
          <div className="grid grid-cols-2 divide-x divide-y divide-[#DCE3ED] border-b border-[#DCE3ED] sm:grid-cols-4 lg:grid-cols-8 lg:divide-y-0 dark:divide-[#1D2636] dark:border-[#1D2636]">
            {[
              {
                label: 'Net Profit',
                val: `${m.netUsd >= 0 ? '+' : ''}$${m.netUsd.toLocaleString('en-US', { maximumFractionDigits: 0 })}`,
                sub: `${m.returnPct >= 0 ? '+' : ''}${m.returnPct.toFixed(1)}%`,
                tone: m.netUsd >= 0 ? 'pos' : 'neg',
              },
              {
                label: 'Net R',
                val: `${m.netR >= 0 ? '+' : ''}${m.netR.toFixed(1)}R`,
                sub: `Calmar ${m.calmar.toFixed(2)}`,
                tone: m.netR >= 0 ? 'pos' : 'neg',
              },
              {
                label: 'Profit Factor',
                val: m.profitFactor.toFixed(2),
                sub: `MaxW +${m.maxWinR.toFixed(1)}R`,
                tone: m.profitFactor >= 1.3 ? 'pos' : 'neu',
              },
              {
                label: 'Win Rate',
                val: `${m.winRate.toFixed(1)}%`,
                sub: `MaxCL ${m.maxConsecLosses}`,
                tone: 'neu',
              },
              {
                label: 'Realized R:R',
                val: `${m.rrAll.toFixed(2)}×`,
                sub: `Sig ${m.rrSig.toFixed(2)}×`,
                tone: m.rrAll >= 1.5 ? 'gold' : 'neu',
              },
              {
                label: 'Max Drawdown',
                val: `-${m.maxDdPct.toFixed(1)}%`,
                sub: `${m.maxDdR.toFixed(1)}R`,
                tone: 'neg',
              },
              {
                label: 'Trades',
                val: m.trades.toLocaleString(),
                sub: `${m.tradesPerDay.toFixed(2)} / day`,
                tone: 'neu',
              },
              {
                label: 'Positive Years',
                val: `${m.positiveYears} / ${m.totalYears}`,
                sub: `Hold ${m.avgHoldHours.toFixed(1)}h`,
                tone: m.positiveYears === m.totalYears ? 'pos' : 'neu',
              },
            ].map((k) => (
              <div key={k.label} className="px-3.5 py-2.5">
                <div className="text-[11px] text-slate-500 dark:text-[#8A99B0]">{k.label}</div>
                <div
                  className={`mt-0.5 font-mono text-sm font-bold tabular-nums ${
                    k.tone === 'pos'
                      ? 'text-emerald-600 dark:text-emerald-400'
                      : k.tone === 'neg'
                        ? 'text-rose-600 dark:text-rose-400'
                        : k.tone === 'gold'
                          ? 'text-[#A67518] dark:text-[#D9A441]'
                          : 'text-slate-900 dark:text-[#E6ECF5]'
                  }`}
                >
                  {k.val}
                </div>
                <div className="font-mono text-[10px] tabular-nums text-slate-500 dark:text-[#8A99B0]">
                  {k.sub}
                </div>
              </div>
            ))}
          </div>

          {/* Analytics Tabs */}
          <div className="flex flex-wrap items-center justify-between gap-2 border-b border-[#DCE3ED] px-4 py-2 dark:border-[#1D2636]">
            <div className="flex items-center gap-1 text-xs">
              {(
                [
                  ['equity', 'Equity & Yearly Breakdown'],
                  ['ledger', `Trade Ledger (${trades.length})`],
                  ['attribution', 'Sub-Engines & Monthly Heatmap'],
                ] as const
              ).map(([tabId, label]) => (
                <button
                  key={tabId}
                  type="button"
                  onClick={() => setAnalyticsTab(tabId)}
                  className={`rounded-md px-3 py-1.5 font-medium transition-colors ${
                    analyticsTab === tabId
                      ? 'bg-slate-900 text-white dark:bg-[#1D2636] dark:text-[#D9A441]'
                      : 'text-slate-600 hover:bg-slate-100 dark:text-[#8A99B0] dark:hover:bg-[#171E2B]'
                  }`}
                >
                  {label}
                </button>
              ))}
            </div>
            <div className="text-[11px] text-slate-500 dark:text-[#8A99B0]">
              {backtest?.costModelNote}
            </div>
          </div>

          {/* Tab Content */}
          <div className="p-4">
            {analyticsTab === 'equity' && (
              <div className="grid grid-cols-1 gap-6 lg:grid-cols-12">
                <div className="lg:col-span-8">
                  <EquityAndDrawdownSvg points={backtest?.equityCurve ?? []} isDark={isDark} />
                </div>
                <div className="lg:col-span-4">
                  <div className="text-xs font-semibold text-slate-800 dark:text-[#E6ECF5]">
                    Yearly Real-Tick Breakdown
                  </div>
                  <div className="mt-2 overflow-x-auto">
                    <table className="w-full text-left font-mono text-xs tabular-nums">
                      <thead>
                        <tr className="border-b border-[#DCE3ED] text-[11px] text-slate-500 dark:border-[#1D2636] dark:text-[#8A99B0]">
                          <th className="py-1.5 font-sans font-medium">Year</th>
                          <th className="py-1.5 text-right font-sans font-medium">Trades</th>
                          <th className="py-1.5 text-right font-sans font-medium">WR%</th>
                          <th className="py-1.5 text-right font-sans font-medium">PF</th>
                          <th className="py-1.5 text-right font-sans font-medium">Net R</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-100 dark:divide-[#1D2636]/70">
                        {(backtest?.yearly ?? []).map((yr) => (
                          <tr key={yr.year}>
                            <td className="py-1.5 font-semibold text-slate-900 dark:text-[#E6ECF5]">{yr.year}</td>
                            <td className="py-1.5 text-right text-slate-600 dark:text-[#8A99B0]">{yr.trades}</td>
                            <td className="py-1.5 text-right text-slate-600 dark:text-[#8A99B0]">{yr.winRate.toFixed(1)}%</td>
                            <td className="py-1.5 text-right text-slate-700 dark:text-slate-300">{yr.pf.toFixed(2)}</td>
                            <td
                              className={`py-1.5 text-right font-semibold ${
                                yr.netR >= 0 ? 'text-emerald-600 dark:text-emerald-400' : 'text-rose-600 dark:text-rose-400'
                              }`}
                            >
                              {yr.netR >= 0 ? '+' : ''}
                              {yr.netR.toFixed(1)}R
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>
              </div>
            )}

            {analyticsTab === 'ledger' && (
              <div className="space-y-3">
                <div className="flex flex-wrap items-center justify-between gap-2 text-xs">
                  <div className="flex flex-wrap items-center gap-2">
                    <div className="relative">
                      <Search className="pointer-events-none absolute left-2.5 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-slate-400" />
                      <input
                        type="text"
                        value={ledgerQuery}
                        onChange={(e) => {
                          setLedgerQuery(e.target.value);
                          setLedgerPage(0);
                        }}
                        placeholder="Filter by #id, engine, reason, date..."
                        className="h-8 w-56 rounded-md border border-[#DCE3ED] bg-[#F4F6F9] pl-8 pr-2.5 text-xs text-slate-900 focus:border-[#D9A441] focus:outline-none dark:border-[#1D2636] dark:bg-[#0A0D12] dark:text-[#E6ECF5]"
                      />
                    </div>

                    <select
                      aria-label="Filter by Side"
                      value={ledgerSide}
                      onChange={(e) => {
                        setLedgerSide(e.target.value as 'ALL' | 'LONG' | 'SHORT');
                        setLedgerPage(0);
                      }}
                      className="h-8 rounded-md border border-[#DCE3ED] bg-[#F4F6F9] px-2 text-xs dark:border-[#1D2636] dark:bg-[#0A0D12]"
                    >
                      <option value="ALL">All Sides</option>
                      <option value="LONG">Long Only</option>
                      <option value="SHORT">Short Only</option>
                    </select>

                    <select
                      aria-label="Filter by Outcome"
                      value={ledgerOutcome}
                      onChange={(e) => {
                        setLedgerOutcome(e.target.value as 'ALL' | 'WIN' | 'LOSS');
                        setLedgerPage(0);
                      }}
                      className="h-8 rounded-md border border-[#DCE3ED] bg-[#F4F6F9] px-2 text-xs dark:border-[#1D2636] dark:bg-[#0A0D12]"
                    >
                      <option value="ALL">All Outcomes</option>
                      <option value="WIN">Winners (&gt;0R)</option>
                      <option value="LOSS">Losers (≤0R)</option>
                    </select>

                    {subEngineNames.length > 1 && (
                      <select
                        aria-label="Filter by Sub-Engine"
                        value={ledgerSub}
                        onChange={(e) => {
                          setLedgerSub(e.target.value);
                          setLedgerPage(0);
                        }}
                        className="h-8 rounded-md border border-[#DCE3ED] bg-[#F4F6F9] px-2 text-xs dark:border-[#1D2636] dark:bg-[#0A0D12]"
                      >
                        <option value="ALL">All Sub-Engines</option>
                        {subEngineNames.map((nm) => (
                          <option key={nm} value={nm}>
                            {nm}
                          </option>
                        ))}
                      </select>
                    )}
                  </div>

                  <div className="flex items-center gap-2 font-mono text-[11px] text-slate-500 dark:text-[#8A99B0]">
                    <span>
                      Showing {filteredLedger.length === 0 ? 0 : ledgerPage * PAGE_SIZE + 1}–
                      {Math.min((ledgerPage + 1) * PAGE_SIZE, filteredLedger.length)} of {filteredLedger.length}
                    </span>
                    <button
                      type="button"
                      disabled={ledgerPage === 0}
                      onClick={() => setLedgerPage((p) => Math.max(0, p - 1))}
                      className="rounded border border-[#DCE3ED] px-2 py-0.5 disabled:opacity-40 dark:border-[#1D2636]"
                    >
                      Prev
                    </button>
                    <button
                      type="button"
                      disabled={ledgerPage >= pageCount - 1}
                      onClick={() => setLedgerPage((p) => Math.min(pageCount - 1, p + 1))}
                      className="rounded border border-[#DCE3ED] px-2 py-0.5 disabled:opacity-40 dark:border-[#1D2636]"
                    >
                      Next
                    </button>
                  </div>
                </div>

                <div className="max-h-[340px] overflow-auto rounded border border-[#DCE3ED] dark:border-[#1D2636]">
                  <table className="w-full text-left font-mono text-xs tabular-nums">
                    <thead className="sticky top-0 bg-[#F4F6F9] text-[11px] text-slate-500 dark:bg-[#0D1118] dark:text-[#8A99B0]">
                      <tr>
                        <th className="px-3 py-2 font-sans font-medium">#</th>
                        <th className="px-3 py-2 font-sans font-medium">Entry UTC</th>
                        <th className="px-3 py-2 font-sans font-medium">Engine</th>
                        <th className="px-3 py-2 font-sans font-medium">Side</th>
                        <th className="px-3 py-2 text-right font-sans font-medium">Entry</th>
                        <th className="px-3 py-2 text-right font-sans font-medium">SL</th>
                        <th className="px-3 py-2 text-right font-sans font-medium">Exit</th>
                        <th className="px-3 py-2 font-sans font-medium">Reason</th>
                        <th className="px-3 py-2 text-right font-sans font-medium">R</th>
                        <th className="px-3 py-2 text-right font-sans font-medium">PnL $</th>
                        <th className="px-3 py-2 text-right font-sans font-medium">Hold</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100 dark:divide-[#1D2636]/70">
                      {pagedTrades.map((t: EaTrade) => {
                        const isSel = t.id === selectedTradeId;
                        return (
                          <tr
                            key={t.id}
                            onClick={() => handleSelectTrade(t.id)}
                            className={`cursor-pointer transition-colors ${
                              isSel
                                ? 'bg-amber-50/90 dark:bg-[#D9A441]/15'
                                : 'hover:bg-slate-50 dark:hover:bg-[#171E2B]'
                            }`}
                          >
                            <td className="px-3 py-1.5 text-slate-500 dark:text-[#8A99B0]">{t.id}</td>
                            <td className="px-3 py-1.5 text-slate-700 dark:text-slate-300">
                              {formatUtc(t.entryTime).replace(' UTC', '')}
                            </td>
                            <td className="px-3 py-1.5 font-sans text-slate-800 dark:text-[#E6ECF5]">{t.subEngine}</td>
                            <td className="px-3 py-1.5">
                              <span
                                className={`font-semibold ${
                                  t.side === 'LONG' ? 'text-emerald-600 dark:text-emerald-400' : 'text-rose-600 dark:text-rose-400'
                                }`}
                              >
                                {t.side}
                              </span>
                            </td>
                            <td className="px-3 py-1.5 text-right">{t.entryPrice.toFixed(decimals)}</td>
                            <td className="px-3 py-1.5 text-right text-rose-500">{t.stopLoss.toFixed(decimals)}</td>
                            <td className="px-3 py-1.5 text-right">{t.exitPrice.toFixed(decimals)}</td>
                            <td className="px-3 py-1.5 text-[11px] text-slate-500 dark:text-[#8A99B0]">{t.reason}</td>
                            <td
                              className={`px-3 py-1.5 text-right font-semibold ${
                                t.rMultiple >= 0 ? 'text-emerald-600 dark:text-emerald-400' : 'text-rose-600 dark:text-rose-400'
                              }`}
                            >
                              {t.rMultiple >= 0 ? '+' : ''}
                              {t.rMultiple.toFixed(2)}R
                            </td>
                            <td
                              className={`px-3 py-1.5 text-right ${
                                t.pnlUsd >= 0 ? 'text-emerald-600 dark:text-emerald-400' : 'text-rose-600 dark:text-rose-400'
                              }`}
                            >
                              {t.pnlUsd >= 0 ? '+' : ''}${t.pnlUsd.toFixed(0)}
                            </td>
                            <td className="px-3 py-1.5 text-right text-slate-500 dark:text-[#8A99B0]">
                              {formatHold(t.holdMins)}
                            </td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
              </div>
            )}

            {analyticsTab === 'attribution' && (
              <div className="grid grid-cols-1 gap-6 lg:grid-cols-12">
                <div className="lg:col-span-5">
                  <h4 className="font-display text-xs font-semibold text-slate-900 dark:text-[#E6ECF5]">
                    Sub-Engine Attribution
                  </h4>
                  <div className="mt-2 overflow-x-auto">
                    <table className="w-full text-left font-mono text-xs tabular-nums">
                      <thead>
                        <tr className="border-b border-[#DCE3ED] text-[11px] text-slate-500 dark:border-[#1D2636] dark:text-[#8A99B0]">
                          <th className="py-1.5 font-sans font-medium">Sub-Engine</th>
                          <th className="py-1.5 text-right font-sans font-medium">Trades</th>
                          <th className="py-1.5 text-right font-sans font-medium">WR%</th>
                          <th className="py-1.5 text-right font-sans font-medium">PF</th>
                          <th className="py-1.5 text-right font-sans font-medium">MaxW</th>
                          <th className="py-1.5 text-right font-sans font-medium">Net R</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-100 dark:divide-[#1D2636]/70">
                        {(backtest?.subEngines ?? []).map((se) => (
                          <tr key={se.name}>
                            <td className="py-1.5 font-sans font-medium text-slate-900 dark:text-[#E6ECF5]">{se.name}</td>
                            <td className="py-1.5 text-right text-slate-600 dark:text-[#8A99B0]">{se.trades}</td>
                            <td className="py-1.5 text-right text-slate-600 dark:text-[#8A99B0]">{se.winRate.toFixed(1)}%</td>
                            <td className="py-1.5 text-right">{se.pf.toFixed(2)}</td>
                            <td className="py-1.5 text-right text-[#A67518] dark:text-[#D9A441]">+{se.maxWinR.toFixed(1)}R</td>
                            <td
                              className={`py-1.5 text-right font-semibold ${
                                se.netR >= 0 ? 'text-emerald-600 dark:text-emerald-400' : 'text-rose-600 dark:text-rose-400'
                              }`}
                            >
                              {se.netR >= 0 ? '+' : ''}
                              {se.netR.toFixed(1)}R
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>

                <div className="lg:col-span-7">
                  <h4 className="font-display text-xs font-semibold text-slate-900 dark:text-[#E6ECF5]">
                    Monthly R-Return Heatmap
                  </h4>
                  <div className="mt-2 overflow-x-auto">
                    <table className="w-full text-center font-mono text-[11px] tabular-nums">
                      <thead>
                        <tr className="text-slate-500 dark:text-[#8A99B0]">
                          <th className="py-1 text-left font-sans font-medium">Year</th>
                          {['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'].map((mo, i) => (
                            <th key={i} className="px-1 py-1 font-sans font-medium">
                              {mo}
                            </th>
                          ))}
                        </tr>
                      </thead>
                      <tbody>
                        {monthlyGrid.years.map((yr) => (
                          <tr key={yr}>
                            <td className="py-1 pr-2 text-left font-semibold text-slate-800 dark:text-[#E6ECF5]">{yr}</td>
                            {Array.from({ length: 12 }, (_, idx) => {
                              const cell = monthlyGrid.map.get(`${yr}-${idx + 1}`);
                              if (!cell) {
                                return (
                                  <td key={idx} className="p-0.5">
                                    <div className="rounded bg-slate-100 py-1 text-slate-400 dark:bg-[#0D1118] dark:text-slate-600">
                                      ·
                                    </div>
                                  </td>
                                );
                              }
                              const v = cell.netR;
                              const bg =
                                v >= 15
                                  ? 'bg-emerald-600/30 text-emerald-700 dark:text-emerald-300'
                                  : v > 0
                                    ? 'bg-emerald-500/15 text-emerald-700 dark:text-emerald-400'
                                    : v <= -10
                                      ? 'bg-rose-600/30 text-rose-700 dark:text-rose-300'
                                      : 'bg-rose-500/15 text-rose-700 dark:text-rose-400';
                              return (
                                <td key={idx} className="p-0.5" title={`${yr}-${idx + 1}: ${v >= 0 ? '+' : ''}${v.toFixed(1)}R (${cell.trades} trades)`}>
                                  <div className={`rounded py-1 font-medium ${bg}`}>
                                    {v >= 0 ? '+' : ''}
                                    {v.toFixed(0)}
                                  </div>
                                </td>
                              );
                            })}
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>
              </div>
            )}
          </div>
        </section>
      )}

      {showSymbolModal && (
        <SymbolSearchModal
          instruments={instruments}
          activeSymbol={symbol}
          onSelectSymbol={onChangeSymbol}
          onClose={() => setShowSymbolModal(false)}
        />
      )}
    </div>
  );
}
