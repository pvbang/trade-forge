import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  RefreshCw,
  Sun,
  Moon,
  Code2,
  TrendingUp,
  TrendingDown,
  AlertCircle,
  Search,
  SlidersHorizontal,
  Minus,
  Trash2,
  Maximize2,
  PanelRight,
  CandlestickChart,
  BarChart3,
  BookOpen,
  Terminal,
  Eye,
  EyeOff,
  Settings,
  X,
  Plus,
  Rewind,
  Play,
  Pause,
  SkipForward,
  Scissors,
  FlaskConical,
  History,
  ChevronsUpDown,
  Activity,
  Zap,
  Tag,
  Target,
  Percent,
} from 'lucide-react';
import LightweightChartCanvas from './components/LightweightChartCanvas';
import BacktestPanel from './components/BacktestPanel';
import WealthAcceleratorPanel from './components/WealthAcceleratorPanel';
import TpSlDashboardView from './components/TpSlDashboardView';
import PineStudioView from './components/PineStudioView';
import IndicatorsHubView from './components/IndicatorsHubView';
import KnowledgeCodexView from './components/KnowledgeCodexView';
import IndicatorSettingsModal from './components/IndicatorSettingsModal';
import IndicatorsCatalogModal from './components/IndicatorsCatalogModal';
import SymbolSearchModal from './components/SymbolSearchModal';
import MtfConfluenceStrip from './components/MtfConfluenceStrip';
import { getSignalKey } from './components/SignalTradeZonesPrimitive';
import { ELITE_INDICATORS } from './data/indicators';
import { executePineIndicator } from './engine/pineRuntime';
import {
  applyPineInputsToCode,
  buildDefaultIndicatorSettings,
  type IndicatorSettingsState,
} from './engine/pineParams';
import { runBacktest } from './engine/backtester';
import type {
  BacktestTrade,
  CandleBar,
  ChartStyleMode,
  CompiledIndicatorRun,
  HorizontalDrawing,
  IndicatorDef,
  InstrumentSpec,
  LiveQuote,
  OhlcvResponse,
  PineEngine,
  SignalEvent,
  Timeframe,
  TpSlOrderRecord,
} from './types/trading';

type NavTab = 'terminal' | 'dashboard' | 'markets' | 'studio' | 'indicators' | 'codex';

const DEFAULT_INSTRUMENTS: InstrumentSpec[] = [
  { symbol: 'XAUUSD', displayName: 'XAU/USD', category: 'metals', decimals: 2, pipSize: 0.1, description: 'Spot Gold vs US Dollar' },
  { symbol: 'XAGUSD', displayName: 'XAG/USD', category: 'metals', decimals: 3, pipSize: 0.01, description: 'Spot Silver vs US Dollar' },
  { symbol: 'EURUSD', displayName: 'EUR/USD', category: 'forex', decimals: 5, pipSize: 0.0001, description: 'Euro vs US Dollar' },
  { symbol: 'GBPUSD', displayName: 'GBP/USD', category: 'forex', decimals: 5, pipSize: 0.0001, description: 'British Pound vs US Dollar' },
  { symbol: 'USDJPY', displayName: 'USD/JPY', category: 'forex', decimals: 3, pipSize: 0.01, description: 'US Dollar vs Japanese Yen' },
  { symbol: 'AUDUSD', displayName: 'AUD/USD', category: 'forex', decimals: 5, pipSize: 0.0001, description: 'Australian Dollar vs US Dollar' },
  { symbol: 'USDCAD', displayName: 'USD/CAD', category: 'forex', decimals: 5, pipSize: 0.0001, description: 'US Dollar vs Canadian Dollar' },
  { symbol: 'USDCHF', displayName: 'USD/CHF', category: 'forex', decimals: 5, pipSize: 0.0001, description: 'US Dollar vs Swiss Franc' },
  { symbol: 'GBPJPY', displayName: 'GBP/JPY', category: 'forex', decimals: 3, pipSize: 0.01, description: 'British Pound vs Japanese Yen' },
  { symbol: 'EURJPY', displayName: 'EUR/JPY', category: 'forex', decimals: 3, pipSize: 0.01, description: 'Euro vs Japanese Yen' },
  { symbol: 'BTCUSD', displayName: 'BTC/USD', category: 'crypto', decimals: 2, pipSize: 1.0, description: 'Bitcoin Spot' },
  { symbol: 'ETHUSD', displayName: 'ETH/USD', category: 'crypto', decimals: 2, pipSize: 0.1, description: 'Ethereum Spot' },
];

const TIMEFRAMES: Timeframe[] = ['1m', '5m', '15m', '30m', '1h', '4h', '1d'];

const INTERVAL_SECONDS: Record<Timeframe, number> = {
  '1m': 60,
  '5m': 300,
  '15m': 900,
  '30m': 1800,
  '1h': 3600,
  '4h': 14400,
  '1d': 86400,
};

function roundPrice(val: number, decimals: number): number {
  const factor = Math.pow(10, decimals);
  return Math.round(val * factor) / factor;
}

function sanitizeBarsList(list: CandleBar[]): CandleBar[] {
  const out: CandleBar[] = [];
  let prevTime = -1;
  for (const b of list) {
    if (
      !Number.isFinite(b.time) ||
      b.time <= prevTime ||
      !Number.isFinite(b.open) ||
      !Number.isFinite(b.high) ||
      !Number.isFinite(b.low) ||
      !Number.isFinite(b.close) ||
      b.open <= 0 ||
      b.close <= 0
    ) {
      continue;
    }
    prevTime = b.time;
    out.push({
      time: b.time,
      open: b.open,
      high: Math.max(b.open, b.high, b.low, b.close),
      low: Math.min(b.open, b.high, b.low, b.close),
      close: b.close,
      volume: Number.isFinite(b.volume) && b.volume >= 0 ? b.volume : 0,
    });
  }
  return out;
}

function scaleBarsUniformly(list: CandleBar[], factor: number, decimals: number): CandleBar[] {
  if (Math.abs(factor - 1) <= 0.00005) return list;
  return list.map((b) => {
    const o = roundPrice(b.open * factor, decimals);
    const h = roundPrice(b.high * factor, decimals);
    const l = roundPrice(b.low * factor, decimals);
    const c = roundPrice(b.close * factor, decimals);
    return {
      time: b.time,
      open: o,
      high: Math.max(o, h, l, c),
      low: Math.min(o, h, l, c),
      close: c,
      volume: b.volume,
    };
  });
}

function getRecentMedianRange(list: CandleBar[], lookback = 24): number {
  if (list.length < 2) return 0;
  const end = list.length - 1;
  const start = Math.max(0, end - lookback);
  const ranges: number[] = [];
  for (let i = start; i < end; i++) {
    const r = list[i].high - list[i].low;
    if (Number.isFinite(r) && r > 0) ranges.push(r);
  }
  if (ranges.length === 0) return 0;
  ranges.sort((a, b) => a - b);
  return ranges[Math.floor(ranges.length / 2)];
}

const CHART_STYLE_OPTIONS: Array<{ id: ChartStyleMode; label: string }> = [
  { id: 'candles', label: 'Candles' },
  { id: 'hollow', label: 'Hollow' },
  { id: 'heikin_ashi', label: 'Heikin Ashi' },
  { id: 'line', label: 'Line' },
  { id: 'area', label: 'Area' },
];

function formatTimestamp(unixSec: number): string {
  return new Date(unixSec * 1000).toLocaleString('en-US', {
    month: 'short',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  });
}

export default function App() {
  const [activeTab, setActiveTab] = useState<NavTab>('terminal');
  const [isDark, setIsDark] = useState<boolean>(true);

  // Market state
  const [instruments] = useState<InstrumentSpec[]>(DEFAULT_INSTRUMENTS);
  const [watchlistFilter, setWatchlistFilter] = useState<'all' | 'metals' | 'forex' | 'crypto'>('all');
  const [symbol, setSymbol] = useState<string>('XAUUSD');
  const [interval, setIntervalTf] = useState<Timeframe>('15m');
  const [bars, setBars] = useState<CandleBar[]>([]);
  const [feedSource, setFeedSource] = useState<string>('');
  const [quotesMap, setQuotesMap] = useState<Record<string, LiveQuote>>({});
  const [loadingChart, setLoadingChart] = useState<boolean>(true);
  const [chartError, setChartError] = useState<string | null>(null);
  const [hasMoreHistory, setHasMoreHistory] = useState<boolean>(true);
  const [loadingMoreHistory, setLoadingMoreHistory] = useState<boolean>(false);
  const loadingMoreRef = useRef<boolean>(false);
  const oldestTimeRef = useRef<number | null>(null);
  const barsLenRef = useRef<number>(0);
  const activeFeedKeyRef = useRef<string>('XAUUSD:15m');
  const loadedFeedKeyRef = useRef<string>('');
  const fetchSeqRef = useRef<number>(0);
  const barsRatioRef = useRef<number>(1);
  const replayIndexRef = useRef<number | null>(null);

  // Bar Replay & Backtest Visual Overlay state
  const [replayIndex, setReplayIndex] = useState<number | null>(null);
  const [replaySelectingCut, setReplaySelectingCut] = useState<boolean>(false);
  const [replayPlaying, setReplayPlaying] = useState<boolean>(false);
  const [replaySpeedMs, setReplaySpeedMs] = useState<number>(600);
  const [showBacktestOnChart, setShowBacktestOnChart] = useState<boolean>(false);
  const [selectedTrade, setSelectedTrade] = useState<BacktestTrade | null>(null);
  const [selectedSignal, setSelectedSignal] = useState<SignalEvent | null>(null);
  const [showSignalZones, setShowSignalZones] = useState<boolean>(true);
  const [showSignalConfidence, setShowSignalConfidence] = useState<boolean>(() => {
    if (typeof window === 'undefined') return true;
    try {
      const saved = window.localStorage.getItem('aurumquant_show_confidence');
      if (saved === 'false') return false;
    } catch {
      // ignore storage errors
    }
    return true;
  });
  const [focusRequest, setFocusRequest] = useState<{ time: number; seq: number } | null>(null);

  // TradingView Chart Controls state
  const [chartStyle, setChartStyle] = useState<ChartStyleMode>('candles');
  const [logScale, setLogScale] = useState<boolean>(false);
  const [fitSignal, setFitSignal] = useState<number>(0);
  const [drawingMode, setDrawingMode] = useState<'none' | 'hline'>('none');
  const [drawingsBySymbol, setDrawingsBySymbol] = useState<Record<string, HorizontalDrawing[]>>({});
  const [showRightPanel, setShowRightPanel] = useState<boolean>(true);
  const [chartHeight, setChartHeight] = useState<number>(() => {
    if (typeof window === 'undefined') return 660;
    try {
      const saved = Number(window.localStorage.getItem('aurumquant_chart_height'));
      if (Number.isFinite(saved) && saved >= 340 && saved <= 1200) {
        return Math.round(saved);
      }
    } catch {
      // ignore storage access errors
    }
    return window.innerWidth < 640
      ? 460
      : Math.max(640, Math.min(820, Math.round(window.innerHeight - 195)));
  });

  const getDefaultChartHeight = useCallback(() => {
    if (typeof window === 'undefined') return 660;
    return window.innerWidth < 640
      ? 460
      : Math.max(640, Math.min(820, Math.round(window.innerHeight - 195)));
  }, []);

  const handleChartHeightChange = useCallback((nextHeight: number) => {
    setChartHeight(nextHeight);
    try {
      window.localStorage.setItem('aurumquant_chart_height', String(nextHeight));
    } catch {
      // ignore
    }
  }, []);

  const handleResetChartHeight = useCallback(() => {
    const def = getDefaultChartHeight();
    setChartHeight(def);
    try {
      window.localStorage.removeItem('aurumquant_chart_height');
    } catch {
      // ignore
    }
  }, [getDefaultChartHeight]);

  const handleToggleExpandChartHeight = () => {
    if (typeof window === 'undefined') return;
    const expandedTarget = Math.max(780, Math.min(1100, Math.round(window.innerHeight - 120)));
    if (chartHeight >= expandedTarget - 40) {
      handleResetChartHeight();
    } else {
      handleChartHeightChange(expandedTarget);
    }
  };

  // Modals / Bottom Sheets (TradingView UX)
  const [showSymbolModal, setShowSymbolModal] = useState<boolean>(false);
  const [showIndicatorsModal, setShowIndicatorsModal] = useState<boolean>(false);
  const [settingsIndicatorId, setSettingsIndicatorId] = useState<string | null>(null);

  // Pine Script Engine & Unlimited Stacked Indicators + Per-Indicator Settings
  const [engine, setEngine] = useState<PineEngine>('resin');
  const [indicators, setIndicators] = useState<IndicatorDef[]>(() =>
    ELITE_INDICATORS.map((i) => ({ ...i }))
  );
  const [enabledIds, setEnabledIds] = useState<string[]>(() =>
    ELITE_INDICATORS.filter((i) => i.defaultEnabled).map((i) => i.id)
  );
  const [indicatorSettings, setIndicatorSettings] = useState<Record<string, IndicatorSettingsState>>(() => {
    const initial: Record<string, IndicatorSettingsState> = {};
    for (const ind of ELITE_INDICATORS) {
      initial[ind.id] = buildDefaultIndicatorSettings(
        ind.code,
        ind.defaultRiskReward,
        ind.defaultAtrStopMult
      );
    }
    return initial;
  });
  const [compiledRuns, setCompiledRuns] = useState<CompiledIndicatorRun[]>([]);

  // Pine Studio state
  const [studioIndicatorId, setStudioIndicatorId] = useState<string>(ELITE_INDICATORS[0].id);
  const [studioRun, setStudioRun] = useState<CompiledIndicatorRun | null>(null);

  // Terminal bottom drawer tab & backtest params
  const [bottomTab, setBottomTab] = useState<'signals' | 'backtest' | 'tpsl' | 'wealth'>('signals');
  const [backtestIndId, setBacktestIndId] = useState<string>(ELITE_INDICATORS[0].id);
  const [btSlTpMode, setBtSlTpMode] = useState<'structural' | 'fixed_rr'>('structural');
  const [btRiskReward, setBtRiskReward] = useState<number>(ELITE_INDICATORS[0].defaultRiskReward);
  const [btAtrStop, setBtAtrStop] = useState<number>(ELITE_INDICATORS[0].defaultAtrStopMult);

  // Knowledge Codex deep-link state
  const [pendingKnowledgeFile, setPendingKnowledgeFile] = useState<string | null>(null);

  const activeInstrument = useMemo(
    () => instruments.find((i) => i.symbol === symbol) || instruments[0],
    [instruments, symbol]
  );

  activeFeedKeyRef.current = `${symbol}:${interval}`;
  replayIndexRef.current = replayIndex;

  // Sync Tailwind dark class on <html>
  useEffect(() => {
    const root = document.documentElement;
    if (isDark) root.classList.add('dark');
    else root.classList.remove('dark');
  }, [isDark]);

  // Keep refs synchronized for history pagination without dependency churn
  useEffect(() => {
    oldestTimeRef.current = bars.length > 0 ? bars[0].time : null;
    barsLenRef.current = bars.length;
  }, [bars]);

  // Fetch OHLCV bars: initial load pulls 1,000 deep bars; silent 15s poll merges tail ONLY (zero history loss & zero jump!)
  const fetchOhlcv = useCallback(
    async (silent = false) => {
      const feedKey = `${symbol}:${interval}`;
      const reqSeq = ++fetchSeqRef.current;

      if (!silent) {
        loadedFeedKeyRef.current = '';
        setLoadingChart(true);
        setChartError(null);
        setReplayIndex(null);
        setReplaySelectingCut(false);
        setReplayPlaying(false);
        setSelectedTrade(null);
      }
      try {
        const reqLimit = silent ? 100 : 1000;
        const res = await fetch(
          `/api/market/ohlcv?symbol=${encodeURIComponent(symbol)}&interval=${encodeURIComponent(interval)}&limit=${reqLimit}`
        );
        if (!res.ok) {
          const errBody = await res.json().catch(() => ({}));
          throw new Error(errBody.error || `HTTP ${res.status}`);
        }
        const data: OhlcvResponse = await res.json();

        // Discard stale responses if user switched symbol/timeframe while request was in flight
        if (activeFeedKeyRef.current !== feedKey) return;
        if (!silent && fetchSeqRef.current !== reqSeq) return;

        const incoming = sanitizeBarsList(data.bars || []);
        const incomingRatio =
          typeof data.calibrationRatio === 'number' && Number.isFinite(data.calibrationRatio) && data.calibrationRatio > 0
            ? data.calibrationRatio
            : 1;

        if (!silent) {
          barsRatioRef.current = incomingRatio;
          loadedFeedKeyRef.current = feedKey;
          setBars(incoming);
          setHasMoreHistory(Boolean(data.hasMore));
        } else if (incoming.length > 0 && loadedFeedKeyRef.current === feedKey) {
          const prevRatio = barsRatioRef.current || 1;
          const adjustFactor = incomingRatio / prevRatio;
          barsRatioRef.current = incomingRatio;

          setBars((prev) => {
            if (prev.length === 0) return incoming;
            // Merge incoming tail onto existing deep historical array without discarding older bars
            const firstIncomingTime = incoming[0].time;
            let cutIdx = prev.length;
            while (cutIdx > 0 && prev[cutIdx - 1].time >= firstIncomingTime) {
              cutIdx--;
            }
            const alignedPrefix =
              cutIdx > 0
                ? scaleBarsUniformly(prev.slice(0, cutIdx), adjustFactor, activeInstrument.decimals)
                : [];
            const merged = cutIdx === 0 ? incoming : [...alignedPrefix, ...incoming];

            // Avoid unnecessary state churn only if length, prefix ratio, and last 2 candles are identical
            if (Math.abs(adjustFactor - 1) <= 0.00005 && merged.length === prev.length) {
              const checkCount = Math.min(3, merged.length);
              let identical = true;
              for (let k = 1; k <= checkCount; k++) {
                const a = merged[merged.length - k];
                const b = prev[prev.length - k];
                if (
                  a.time !== b.time ||
                  a.open !== b.open ||
                  a.high !== b.high ||
                  a.low !== b.low ||
                  a.close !== b.close
                ) {
                  identical = false;
                  break;
                }
              }
              if (identical) return prev;
            }
            return merged;
          });
        }

        setFeedSource(data.source || 'Live Feed');
        if (data.liveQuote) {
          setQuotesMap((prev) => ({ ...prev, [data.liveQuote!.symbol]: data.liveQuote! }));
        }
        setChartError(null);
      } catch (err) {
        if (!silent && activeFeedKeyRef.current === feedKey) {
          setChartError(err instanceof Error ? err.message : 'Unable to load market data');
        }
      } finally {
        if (!silent && activeFeedKeyRef.current === feedKey) {
          setLoadingChart(false);
        }
      }
    },
    [symbol, interval, activeInstrument.decimals]
  );

  // Deep history scroll-back: load 2,000 older historical candles per chunk up to 40,000 bars (>1 year on 15M!)
  const MAX_CHART_BARS = 40000;
  const handleLoadMoreHistory = useCallback(async () => {
    const oldest = oldestTimeRef.current;
    const feedKey = `${symbol}:${interval}`;
    if (loadingMoreRef.current || !oldest || barsLenRef.current >= MAX_CHART_BARS) return;

    loadingMoreRef.current = true;
    setLoadingMoreHistory(true);
    try {
      const res = await fetch(
        `/api/market/ohlcv?symbol=${encodeURIComponent(symbol)}&interval=${encodeURIComponent(interval)}&limit=2000&before=${oldest}`
      );
      if (!res.ok) return;
      const data: OhlcvResponse = await res.json();
      if (activeFeedKeyRef.current !== feedKey) return;

      const olderRaw = sanitizeBarsList((data.bars || []).filter((b) => b.time < oldest));

      if (olderRaw.length === 0) {
        setHasMoreHistory(false);
        return;
      }

      const incomingRatio =
        typeof data.calibrationRatio === 'number' && Number.isFinite(data.calibrationRatio) && data.calibrationRatio > 0
          ? data.calibrationRatio
          : 1;
      const currentRatio = barsRatioRef.current || 1;
      const older = scaleBarsUniformly(olderRaw, currentRatio / incomingRatio, activeInstrument.decimals);

      setBars((prev) => {
        if (prev.length === 0) return older;
        const firstExisting = prev[0].time;
        const cleanOlder = older.filter((b) => b.time < firstExisting);
        if (cleanOlder.length === 0) return prev;
        return [...cleanOlder, ...prev];
      });

      // Keep Bar Replay cursor anchored to the exact same historical bar if replay is active
      setReplayIndex((prevIdx) => (prevIdx !== null ? prevIdx + older.length : null));
      setHasMoreHistory(Boolean(data.hasMore) && barsLenRef.current + older.length < MAX_CHART_BARS);
    } catch {
      // keep existing bars intact
    } finally {
      loadingMoreRef.current = false;
      setLoadingMoreHistory(false);
    }
  }, [symbol, interval, activeInstrument.decimals]);

  useEffect(() => {
    setSelectedSignal(null);
    fetchOhlcv(false);
    const pollMs = interval === '1m' ? 8000 : 15000;
    const timer = window.setInterval(() => {
      fetchOhlcv(true);
    }, pollMs);
    return () => window.clearInterval(timer);
  }, [fetchOhlcv, interval]);

  // Poll live BBO quotes every 5s (updates last candle incrementally — zero chart reload & spike-guarded!)
  useEffect(() => {
    let active = true;
    const feedKey = `${symbol}:${interval}`;
    const intervalSec = INTERVAL_SECONDS[interval];

    const pollQuotes = async () => {
      try {
        const res = await fetch('/api/market/quotes');
        if (!res.ok) return;
        const data = await res.json();
        if (!active || !Array.isArray(data.quotes)) return;
        const nextMap: Record<string, LiveQuote> = {};
        for (const q of data.quotes as LiveQuote[]) {
          nextMap[q.symbol] = q;
        }
        setQuotesMap((prev) => ({ ...prev, ...nextMap }));

        // Only apply live tick when the active symbol/timeframe bars are loaded and not in Replay mode
        if (loadedFeedKeyRef.current !== feedKey || replayIndexRef.current !== null) {
          return;
        }

        const liveActive = nextMap[symbol];
        if (!liveActive || !Number.isFinite(liveActive.price) || liveActive.price <= 0) {
          return;
        }

        const tickPrice = roundPrice(liveActive.price, activeInstrument.decimals);
        const nowSec = Math.floor(Date.now() / 1000);

        setBars((prevBars) => {
          if (prevBars.length === 0 || loadedFeedKeyRef.current !== feedKey) return prevBars;
          const last = prevBars[prevBars.length - 1];

          // Never mutate stale / closed-market bars older than 2 candle intervals
          if (nowSec - last.time >= intervalSec * 2) {
            return prevBars;
          }

          // Volatility-aware spike guard: reject abnormal cross-feed jumps that would distort candle length
          const medianRange = getRecentMedianRange(prevBars);
          const maxPctJump = activeInstrument.category === 'crypto' ? 0.015 : 0.0035;
          const maxAllowedDelta = Math.max(
            medianRange * 4,
            last.close * maxPctJump,
            activeInstrument.pipSize * 15
          );
          if (Math.abs(tickPrice - last.close) > maxAllowedDelta) {
            return prevBars;
          }

          const currentBucket = Math.floor(nowSec / intervalSec) * intervalSec;
          if (currentBucket > last.time && currentBucket - last.time <= intervalSec) {
            // Candle rolled over to the next interval — open a fresh bar cleanly instead of stretching the closed bar
            const open = last.close;
            return [
              ...prevBars,
              {
                time: currentBucket,
                open,
                high: Math.max(open, tickPrice),
                low: Math.min(open, tickPrice),
                close: tickPrice,
                volume: 0,
              },
            ];
          }

          const nextHigh = Math.max(last.high, last.open, tickPrice);
          const nextLow = Math.min(last.low, last.open, tickPrice);
          if (last.close === tickPrice && last.high === nextHigh && last.low === nextLow) {
            return prevBars;
          }

          const updated = prevBars.slice();
          updated[updated.length - 1] = {
            ...last,
            close: tickPrice,
            high: nextHigh,
            low: nextLow,
          };
          return updated;
        });
      } catch {
        // retry silently on next interval
      }
    };

    pollQuotes();
    const timer = window.setInterval(pollQuotes, 5000);
    return () => {
      active = false;
      window.clearInterval(timer);
    };
  }, [symbol, interval, activeInstrument.category, activeInstrument.decimals, activeInstrument.pipSize]);

  // Bar Replay auto-step timer
  useEffect(() => {
    if (!replayPlaying || replayIndex === null) return;
    const timer = window.setInterval(() => {
      setReplayIndex((curr) => {
        if (curr === null) return null;
        if (curr >= barsLenRef.current - 1) {
          setReplayPlaying(false);
          return curr;
        }
        return curr + 1;
      });
    }, replaySpeedMs);
    return () => window.clearInterval(timer);
  }, [replayPlaying, replayIndex, replaySpeedMs]);

  // Active chart series slice: strictly hides future bars during Bar Replay (zero lookahead!)
  const displayBars = useMemo(() => {
    if (replayIndex === null) return bars;
    const safeEnd = Math.max(15, Math.min(bars.length, replayIndex + 1));
    return bars.slice(0, safeEnd);
  }, [bars, replayIndex]);

  // Execute ALL enabled Pine indicators with their live Settings -> Inputs overrides applied
  useEffect(() => {
    let cancelled = false;
    async function runStack() {
      if (displayBars.length < 10) {
        setCompiledRuns([]);
        return;
      }
      const activeList = indicators.filter((ind) => enabledIds.includes(ind.id));
      const results: CompiledIndicatorRun[] = [];
      for (const ind of activeList) {
        if (cancelled) return;
        const settings = indicatorSettings[ind.id];
        const patchedCode = applyPineInputsToCode(ind.code, settings?.inputs);
        const out = await executePineIndicator(
          { ...ind, code: patchedCode },
          displayBars,
          engine,
          settings?.tpSl
        );
        results.push(out);
      }
      if (!cancelled) {
        setCompiledRuns(results);
      }
    }
    runStack();
    return () => {
      cancelled = true;
    };
  }, [displayBars, indicators, enabledIds, engine, indicatorSettings]);

  // Execute selected Pine Studio script independently
  useEffect(() => {
    let cancelled = false;
    async function runStudio() {
      const target = indicators.find((i) => i.id === studioIndicatorId);
      if (!target || displayBars.length < 10) {
        setStudioRun(null);
        return;
      }
      const st = indicatorSettings[target.id];
      const out = await executePineIndicator(target, displayBars, engine, st?.tpSl);
      if (!cancelled) setStudioRun(out);
    }
    runStudio();
    return () => {
      cancelled = true;
    };
  }, [displayBars, indicators, studioIndicatorId, engine, indicatorSettings]);

  const handleToggleIndicator = (id: string) => {
    setEnabledIds((prev) =>
      prev.includes(id) ? prev.filter((item) => item !== id) : [...prev, id]
    );
    const ind = indicators.find((i) => i.id === id);
    if (ind && !indicatorSettings[id]) {
      setIndicatorSettings((prev) => ({
        ...prev,
        [id]: buildDefaultIndicatorSettings(
          ind.code,
          ind.defaultRiskReward,
          ind.defaultAtrStopMult
        ),
      }));
    }
  };

  const handleToggleIndicatorVisibility = (id: string) => {
    const ind = indicators.find((i) => i.id === id);
    setIndicatorSettings((prev) => {
      const curr =
        prev[id] ||
        buildDefaultIndicatorSettings(
          ind?.code || '',
          ind?.defaultRiskReward,
          ind?.defaultAtrStopMult
        );
      return {
        ...prev,
        [id]: { ...curr, visible: !curr.visible },
      };
    });
  };

  const handleToggleIndicatorPlots = (id: string) => {
    const ind = indicators.find((i) => i.id === id);
    setIndicatorSettings((prev) => {
      const curr =
        prev[id] ||
        buildDefaultIndicatorSettings(
          ind?.code || '',
          ind?.defaultRiskReward,
          ind?.defaultAtrStopMult
        );
      const nextPlots = !curr.showPlots;
      return {
        ...prev,
        [id]: { ...curr, visible: nextPlots ? true : curr.visible, showPlots: nextPlots },
      };
    });
  };

  const handleToggleIndicatorSignals = (id: string) => {
    const ind = indicators.find((i) => i.id === id);
    setIndicatorSettings((prev) => {
      const curr =
        prev[id] ||
        buildDefaultIndicatorSettings(
          ind?.code || '',
          ind?.defaultRiskReward,
          ind?.defaultAtrStopMult
        );
      const nextSignals = !curr.showSignals;
      return {
        ...prev,
        [id]: { ...curr, visible: nextSignals ? true : curr.visible, showSignals: nextSignals },
      };
    });
  };

  const handleToggleIndicatorSignalLabels = (id: string) => {
    const ind = indicators.find((i) => i.id === id);
    setIndicatorSettings((prev) => {
      const curr =
        prev[id] ||
        buildDefaultIndicatorSettings(
          ind?.code || '',
          ind?.defaultRiskReward,
          ind?.defaultAtrStopMult
        );
      const nextLabels = curr.showSignalLabels === false;
      return {
        ...prev,
        [id]: {
          ...curr,
          visible: nextLabels ? true : curr.visible,
          showSignals: nextLabels ? true : curr.showSignals,
          showSignalLabels: nextLabels,
        },
      };
    });
  };

  const handleToggleGlobalConfidence = () => {
    setShowSignalConfidence((prev) => {
      const next = !prev;
      try {
        window.localStorage.setItem('aurumquant_show_confidence', String(next));
      } catch {
        // ignore storage errors
      }
      return next;
    });
  };

  const handleToggleIndicatorConfidence = (id: string) => {
    const ind = indicators.find((i) => i.id === id);
    let turningOn = false;
    setIndicatorSettings((prev) => {
      const curr =
        prev[id] ||
        buildDefaultIndicatorSettings(
          ind?.code || '',
          ind?.defaultRiskReward,
          ind?.defaultAtrStopMult
        );
      const nextConf = curr.showConfidence === false;
      turningOn = nextConf;
      return {
        ...prev,
        [id]: {
          ...curr,
          visible: nextConf ? true : curr.visible,
          showSignals: nextConf ? true : curr.showSignals,
          showConfidence: nextConf,
        },
      };
    });
    if (turningOn) {
      setShowSignalConfidence(true);
      try {
        window.localStorage.setItem('aurumquant_show_confidence', 'true');
      } catch {
        // ignore storage errors
      }
    }
  };

  const handleToggleIndicatorTpSl = (id: string) => {
    const ind = indicators.find((i) => i.id === id);
    let turningOn = false;
    setIndicatorSettings((prev) => {
      const curr =
        prev[id] ||
        buildDefaultIndicatorSettings(
          ind?.code || '',
          ind?.defaultRiskReward,
          ind?.defaultAtrStopMult
        );
      const nextTpSl = curr.showTpSl === false;
      turningOn = nextTpSl;
      return {
        ...prev,
        [id]: {
          ...curr,
          visible: nextTpSl ? true : curr.visible,
          showSignals: nextTpSl ? true : curr.showSignals,
          showTpSl: nextTpSl,
        },
      };
    });
    if (turningOn) {
      setShowSignalZones(true);
    }
  };

  const handleUpdateIndicatorSettings = (id: string, next: IndicatorSettingsState) => {
    setIndicatorSettings((prev) => ({ ...prev, [id]: next }));
  };

  const handleResetIndicatorSettings = (id: string) => {
    const ind = indicators.find((i) => i.id === id);
    if (!ind) return;
    setIndicatorSettings((prev) => ({
      ...prev,
      [id]: buildDefaultIndicatorSettings(
        ind.code,
        ind.defaultRiskReward,
        ind.defaultAtrStopMult
      ),
    }));
  };

  const handleUpdateIndicatorCode = (id: string, newCode: string) => {
    const isOverlay = !/overlay\s*=\s*false/i.test(newCode);
    const existing = indicators.find((i) => i.id === id);
    setIndicators((prev) =>
      prev.map((ind) => (ind.id === id ? { ...ind, code: newCode, overlay: isOverlay } : ind))
    );
    setIndicatorSettings((prev) => ({
      ...prev,
      [id]: buildDefaultIndicatorSettings(
        newCode,
        existing?.defaultRiskReward,
        existing?.defaultAtrStopMult
      ),
    }));
  };

  const handleResetIndicatorCode = (id: string) => {
    const base = ELITE_INDICATORS.find((i) => i.id === id);
    if (!base) return;
    setIndicators((prev) => prev.map((ind) => (ind.id === id ? { ...base } : ind)));
    setIndicatorSettings((prev) => ({
      ...prev,
      [id]: buildDefaultIndicatorSettings(
        base.code,
        base.defaultRiskReward,
        base.defaultAtrStopMult
      ),
    }));
  };

  const handleCreateCustomIndicator = (name: string, code: string, overlay: boolean) => {
    const id = `custom-${Date.now()}`;
    const newInd: IndicatorDef = {
      id,
      name,
      shortName: name.slice(0, 12).toUpperCase(),
      category: 'Quant Composite',
      overlay,
      defaultEnabled: true,
      bestFor: 'Custom User Strategy',
      timeframes: 'Any',
      thesis: 'Custom user-authored or imported Pine Script v5/v6 indicator running natively via open-source runtime.',
      edgeSummary: 'Live customizable Pine Script execution with instant backtesting.',
      knowledgeSources: [],
      signalPlots: {},
      defaultRiskReward: 2.2,
      defaultAtrStopMult: 1.5,
      code,
    };
    setIndicators((prev) => [...prev, newInd]);
    setIndicatorSettings((prev) => ({
      ...prev,
      [id]: buildDefaultIndicatorSettings(code),
    }));
    setEnabledIds((prev) => [...prev, id]);
    setStudioIndicatorId(id);
  };

  const handleAddHorizontalLine = useCallback(
    (price: number) => {
      const decimals = activeInstrument.decimals;
      const rounded = Number(price.toFixed(decimals));
      setDrawingsBySymbol((prev) => {
        const current = prev[symbol] || [];
        return {
          ...prev,
          [symbol]: [
            ...current,
            {
              id: `hl-${Date.now()}`,
              price: rounded,
              label: `SNR ${rounded.toFixed(decimals)}`,
              color: '#E5A93B',
            },
          ],
        };
      });
      setDrawingMode('none');
    },
    [symbol, activeInstrument.decimals]
  );

  const handleClearDrawings = () => {
    setDrawingsBySymbol((prev) => ({ ...prev, [symbol]: [] }));
  };

  const handleOpenInStudio = (id: string) => {
    setStudioIndicatorId(id);
    setActiveTab('studio');
  };

  const handleLoadIndicatorFromCodex = (indicatorId: string) => {
    setEnabledIds((prev) => (prev.includes(indicatorId) ? prev : [...prev, indicatorId]));
    setBacktestIndId(indicatorId);
    setActiveTab('terminal');
  };

  const handleOpenKnowledgeFile = (filename: string) => {
    setPendingKnowledgeFile(filename);
    setActiveTab('codex');
  };

  const currentDrawings = drawingsBySymbol[symbol] || [];

  const allRecentSignals = useMemo(() => {
    return compiledRuns
      .filter((r) => indicatorSettings[r.indicatorId]?.visible !== false)
      .flatMap((r) => r.signals)
      .sort((a, b) => b.time - a.time);
  }, [compiledRuns, indicatorSettings]);

  const activeAnalyticsRun = useMemo(() => {
    return (
      compiledRuns.find((r) => r.indicatorId === backtestIndId && r.ok) ||
      compiledRuns.find((r) => r.ok) ||
      null
    );
  }, [compiledRuns, backtestIndId]);

  const terminalBacktestMetrics = useMemo(() => {
    if (displayBars.length < 20 || !activeAnalyticsRun) return null;
    return runBacktest(
      displayBars,
      activeAnalyticsRun.signals,
      {
        indicatorId: activeAnalyticsRun.indicatorId,
        indicatorName: activeAnalyticsRun.name,
        symbol,
        interval,
      },
      { slTpMode: btSlTpMode, riskReward: btRiskReward, atrStopMult: btAtrStop }
    );
  }, [displayBars, activeAnalyticsRun, symbol, interval, btSlTpMode, btRiskReward, btAtrStop]);

  const handleSelectReplayBar = useCallback((barIndex: number) => {
    setReplayIndex(barIndex);
    setReplaySelectingCut(false);
    setReplayPlaying(false);
  }, []);

  const handleToggleReplayMode = () => {
    if (replayIndex !== null || replaySelectingCut) {
      setReplayIndex(null);
      setReplaySelectingCut(false);
      setReplayPlaying(false);
    } else {
      setDrawingMode('none');
      setReplaySelectingCut(true);
    }
  };

  const handleExitReplay = () => {
    setReplayIndex(null);
    setReplaySelectingCut(false);
    setReplayPlaying(false);
  };

  const handleToggleBacktestMode = () => {
    setShowBacktestOnChart((prev) => {
      const next = !prev;
      if (next) {
        setBottomTab('backtest');
      } else {
        setSelectedTrade(null);
      }
      return next;
    });
  };

  const handleSelectTrade = (trade: BacktestTrade) => {
    setSelectedTrade(trade);
    setShowBacktestOnChart(true);
    setFocusRequest({ time: trade.entryTime, seq: Date.now() });
  };

  const handleFocusSignal = (sig: SignalEvent) => {
    setSelectedSignal(sig);
    setShowBacktestOnChart(false);
    setShowSignalZones(true);
    setFocusRequest({ time: sig.time, seq: Date.now() });
  };

  const handleInspectTpSlOrder = async (order: TpSlOrderRecord) => {
    const sameFeed = order.symbol === symbol && order.interval === interval;
    if (order.symbol !== symbol) setSymbol(order.symbol);
    if (order.interval !== interval) setIntervalTf(order.interval);
    setShowBacktestOnChart(false);
    setShowSignalZones(true);
    setActiveTab('terminal');

    // If order is older than currently loaded bars on the same feed, auto-load history back past entryTime
    if (sameFeed && oldestTimeRef.current && order.entryTime < oldestTimeRef.current) {
      const feedKey = `${symbol}:${interval}`;
      const warmupSec = INTERVAL_SECONDS[interval] * 250;
      const targetSec = order.entryTime - warmupSec;
      let curOldest = oldestTimeRef.current;
      let curCount = barsLenRef.current;
      const fetchedChunks: CandleBar[][] = [];

      loadingMoreRef.current = true;
      setLoadingMoreHistory(true);
      try {
        while (curOldest > targetSec && curCount < MAX_CHART_BARS && fetchedChunks.length < 18) {
          const res = await fetch(
            `/api/market/ohlcv?symbol=${encodeURIComponent(symbol)}&interval=${encodeURIComponent(interval)}&limit=2000&before=${curOldest}`
          );
          if (!res.ok) break;
          const data: OhlcvResponse = await res.json();
          if (activeFeedKeyRef.current !== feedKey) return;
          const olderRaw = sanitizeBarsList((data.bars || []).filter((b) => b.time < curOldest));
          if (olderRaw.length === 0) {
            setHasMoreHistory(false);
            break;
          }
          const incomingRatio =
            typeof data.calibrationRatio === 'number' &&
            Number.isFinite(data.calibrationRatio) &&
            data.calibrationRatio > 0
              ? data.calibrationRatio
              : 1;
          const currentRatio = barsRatioRef.current || 1;
          const scaled = scaleBarsUniformly(
            olderRaw,
            currentRatio / incomingRatio,
            activeInstrument.decimals
          );
          fetchedChunks.push(scaled);
          curOldest = scaled[0].time;
          curCount += scaled.length;
          if (!data.hasMore) {
            setHasMoreHistory(false);
            break;
          }
        }
        if (fetchedChunks.length > 0 && activeFeedKeyRef.current === feedKey) {
          const combinedOlder = fetchedChunks.reverse().flat();
          setBars((prev) => {
            if (prev.length === 0) return combinedOlder;
            const firstExisting = prev[0].time;
            const cleanOlder = combinedOlder.filter((b) => b.time < firstExisting);
            return cleanOlder.length > 0 ? [...cleanOlder, ...prev] : prev;
          });
        }
      } catch {
        // fallback cleanly to focusing nearest available bar
      } finally {
        loadingMoreRef.current = false;
        setLoadingMoreHistory(false);
      }
    }

    setFocusRequest({ time: order.entryTime, seq: Date.now() });
  };

  const focusedSignal = selectedSignal ?? allRecentSignals[0] ?? null;

  const activeQuote = quotesMap[symbol] || null;
  const latestBar = displayBars.length > 0 ? displayBars[displayBars.length - 1] : null;
  const displayPrice =
    replayIndex !== null
      ? (latestBar?.close ?? 0)
      : (activeQuote?.price ?? latestBar?.close ?? 0);

  const filteredWatchlist =
    watchlistFilter === 'all'
      ? instruments
      : instruments.filter((i) => i.category === watchlistFilter);

  const settingsIndicator = settingsIndicatorId
    ? indicators.find((i) => i.id === settingsIndicatorId) || null
    : null;

  return (
    <div className="min-h-screen bg-[#F8FAFC] pb-16 text-[#0F172A] md:pb-0 dark:bg-[#0B0E14] dark:text-[#E2E8F0]">
      {/* Desktop Top Navigation Bar (Strict 3-Zone Contract) */}
      <header className="sticky top-0 z-30 hidden border-b border-slate-200 bg-white/95 backdrop-blur-sm md:block dark:border-[#1E2638] dark:bg-[#0B0E14]/95">
        <div className="mx-auto flex h-13 max-w-[1680px] items-center justify-between gap-8 px-5">
          {/* Zone 1: Single text element wordmark */}
          <button
            type="button"
            onClick={() => setActiveTab('terminal')}
            className="font-display text-lg font-bold tracking-tight text-slate-900 whitespace-nowrap shrink-0 dark:text-slate-100"
          >
            AurumQuant
          </button>

          {/* Zone 2: 4 concise single-line navigation links */}
          <nav
            aria-label="Primary Navigation"
            className="flex items-center gap-6 text-sm font-medium"
          >
            {(
              [
                { id: 'terminal', label: 'Chart' },
                { id: 'dashboard', label: 'TP/SL 1000' },
                { id: 'studio', label: 'Pine Studio' },
                { id: 'indicators', label: 'Indicators' },
                { id: 'codex', label: 'Knowledge Codex' },
              ] as const
            ).map((item) => (
              <button
                key={item.id}
                type="button"
                onClick={() => setActiveTab(item.id)}
                className={`relative py-3.5 transition-colors whitespace-nowrap shrink-0 ${
                  activeTab === item.id
                    ? 'text-slate-950 dark:text-slate-100'
                    : 'text-slate-500 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                }`}
              >
                {item.label}
                {activeTab === item.id && (
                  <span className="absolute inset-x-0 bottom-0 h-0.5 bg-[#E5A93B]" />
                )}
              </button>
            ))}
          </nav>

          {/* Zone 3: 1 primary action */}
          <div className="flex items-center shrink-0">
            <button
              type="button"
              onClick={() => setActiveTab(activeTab === 'studio' ? 'terminal' : 'studio')}
              className="rounded-md bg-[#E5A93B] px-4 py-1.5 text-xs font-semibold text-slate-950 transition-colors hover:bg-[#d89b2d] whitespace-nowrap shrink-0"
            >
              {activeTab === 'studio' ? 'Live Chart' : 'Open Pine IDE'}
            </button>
          </div>
        </div>
      </header>

      {/* Mobile Compact TradingView Top Bar (h-12, zero text clipping, >=44px touch targets) */}
      <header className="sticky top-0 z-30 flex h-12 items-center justify-between border-b border-slate-200 bg-white/95 px-2.5 backdrop-blur-sm md:hidden dark:border-[#1E2638] dark:bg-[#0B0E14]/95">
        {activeTab === 'terminal' ? (
          <>
            <button
              type="button"
              onClick={() => setShowSymbolModal(true)}
              className="flex min-h-[44px] items-center gap-2 rounded-lg px-2 text-left active:bg-slate-100 dark:active:bg-[#161C2C]"
            >
              <Search className="h-4 w-4 text-[#E5A93B]" />
              <div className="leading-tight">
                <div className="font-display text-sm font-bold text-slate-900 dark:text-slate-100">
                  {activeInstrument.displayName}
                </div>
                <div className="flex items-center gap-1.5 font-mono text-[11px] tabular-nums">
                  <span className="text-slate-700 dark:text-slate-300">
                    {displayPrice > 0 ? displayPrice.toFixed(activeInstrument.decimals) : '—'}
                  </span>
                  {activeQuote && (
                    <span
                      className={
                        activeQuote.changePct >= 0
                          ? 'text-emerald-600 dark:text-emerald-400'
                          : 'text-red-600 dark:text-red-400'
                      }
                    >
                      {activeQuote.changePct >= 0 ? '+' : ''}
                      {activeQuote.changePct.toFixed(2)}%
                    </span>
                  )}
                </div>
              </div>
            </button>

            <div className="flex items-center gap-1">
              <button
                type="button"
                onClick={() => setShowIndicatorsModal(true)}
                className="inline-flex min-h-[40px] items-center gap-1.5 rounded-lg bg-slate-100 px-3 text-xs font-semibold text-slate-900 dark:bg-[#161C2C] dark:text-slate-100"
              >
                <SlidersHorizontal className="h-3.5 w-3.5 text-[#E5A93B]" />
                <span>fx {enabledIds.length}</span>
              </button>
              <button
                type="button"
                onClick={() => setIsDark((d) => !d)}
                aria-label="Toggle Theme"
                className="flex h-10 w-10 items-center justify-center rounded-lg text-slate-600 dark:text-slate-300"
              >
                {isDark ? <Sun className="h-4 w-4" /> : <Moon className="h-4 w-4" />}
              </button>
            </div>
          </>
        ) : (
          <>
            <span className="pl-2 font-display text-base font-bold text-slate-900 dark:text-slate-100">
              {activeTab === 'dashboard'
                ? 'TP/SL 1000 Dashboard'
                : activeTab === 'markets'
                  ? 'Watchlist'
                  : activeTab === 'studio'
                    ? 'Pine Studio'
                    : activeTab === 'indicators'
                      ? 'Indicators'
                      : 'Knowledge Codex'}
            </span>
            <button
              type="button"
              onClick={() => setIsDark((d) => !d)}
              aria-label="Toggle Theme"
              className="flex h-10 w-10 items-center justify-center rounded-lg text-slate-600 dark:text-slate-300"
            >
              {isDark ? <Sun className="h-4 w-4" /> : <Moon className="h-4 w-4" />}
            </button>
          </>
        )}
      </header>

      {/* Main Content Area */}
      <main className="mx-auto max-w-[1680px] md:px-4 md:py-3">
        {/* ================= CHART TERMINAL (TRADINGVIEW WORKSPACE) ================= */}
        {activeTab === 'terminal' && (
          <div className="flex flex-col gap-3">
            {/* TradingView Single-Row Chart Toolbar (Compact, Horizontally Scrollable on Mobile) */}
            <div className="flex items-center gap-1.5 overflow-x-auto border-b border-slate-200 bg-white px-2 py-1.5 md:rounded-lg md:border md:px-3 dark:border-[#1E2638] dark:bg-[#111622]">
              {/* Desktop Symbol Trigger */}
              <button
                type="button"
                onClick={() => setShowSymbolModal(true)}
                className="hidden items-center gap-2 rounded-md px-2.5 py-1.5 text-left hover:bg-slate-100 md:inline-flex dark:hover:bg-[#1A2233] shrink-0"
              >
                <Search className="h-3.5 w-3.5 text-[#E5A93B]" />
                <span className="font-display text-sm font-bold text-slate-900 dark:text-slate-100">
                  {activeInstrument.displayName}
                </span>
                <span className="font-mono text-xs font-semibold tabular-nums text-slate-700 dark:text-slate-300">
                  {displayPrice > 0 ? displayPrice.toFixed(activeInstrument.decimals) : '—'}
                </span>
                {activeQuote && (
                  <span
                    className={`font-mono text-[11px] font-semibold tabular-nums ${
                      activeQuote.changePct >= 0
                        ? 'text-emerald-600 dark:text-emerald-400'
                        : 'text-red-600 dark:text-red-400'
                    }`}
                  >
                    {activeQuote.changePct >= 0 ? '+' : ''}
                    {activeQuote.changePct.toFixed(2)}%
                  </span>
                )}
              </button>

              <span className="hidden h-5 w-px bg-slate-200 md:block dark:bg-[#1E2638]" />

              {/* Timeframes */}
              <div className="flex items-center gap-0.5 shrink-0">
                {TIMEFRAMES.map((tf) => (
                  <button
                    key={tf}
                    type="button"
                    onClick={() => setIntervalTf(tf)}
                    className={`min-h-[34px] rounded px-2 font-mono text-xs font-medium transition-colors whitespace-nowrap shrink-0 ${
                      interval === tf
                        ? 'bg-slate-900 text-white dark:bg-[#1E2638] dark:text-[#E5A93B]'
                        : 'text-slate-600 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-[#1A2233] dark:hover:text-slate-100'
                    }`}
                  >
                    {tf.toUpperCase()}
                  </button>
                ))}
              </div>

              <span className="h-5 w-px bg-slate-200 shrink-0 dark:bg-[#1E2638]" />

              {/* Chart Style Selector (Candles / Hollow / Heikin Ashi / Line / Area) */}
              <select
                value={chartStyle}
                onChange={(e) => setChartStyle(e.target.value as ChartStyleMode)}
                aria-label="Chart Style"
                className="min-h-[34px] rounded bg-transparent px-2 text-xs font-medium text-slate-700 hover:bg-slate-100 focus:outline-none dark:text-slate-200 dark:hover:bg-[#1A2233] shrink-0"
              >
                {CHART_STYLE_OPTIONS.map((opt) => (
                  <option
                    key={opt.id}
                    value={opt.id}
                    className="bg-white text-slate-900 dark:bg-[#131722] dark:text-slate-100"
                  >
                    {opt.label}
                  </option>
                ))}
              </select>

              <span className="h-5 w-px bg-slate-200 shrink-0 dark:bg-[#1E2638]" />

              {/* Indicators Catalog Button (TradingView fx Indicators) */}
              <button
                type="button"
                onClick={() => setShowIndicatorsModal(true)}
                className="inline-flex min-h-[34px] items-center gap-1.5 rounded px-2.5 text-xs font-semibold text-slate-800 hover:bg-slate-100 dark:text-slate-100 dark:hover:bg-[#1A2233] whitespace-nowrap shrink-0"
              >
                <SlidersHorizontal className="h-3.5 w-3.5 text-[#E5A93B]" />
                <span>Indicators ({enabledIds.length})</span>
              </button>

              <span className="h-5 w-px bg-slate-200 shrink-0 dark:bg-[#1E2638]" />

              {/* TradingView Bar Replay Mode */}
              <button
                type="button"
                onClick={handleToggleReplayMode}
                title="TradingView Bar Replay — step bar-by-bar without lookahead"
                className={`inline-flex min-h-[34px] items-center gap-1 rounded px-2.5 text-xs font-medium transition-colors whitespace-nowrap shrink-0 ${
                  replayIndex !== null || replaySelectingCut
                    ? 'bg-sky-500 text-white font-semibold'
                    : 'text-slate-600 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-300 dark:hover:bg-[#1A2233]'
                }`}
              >
                <Rewind className="h-3.5 w-3.5" />
                <span>Replay</span>
              </button>

              {/* Backtest Visual Mode Toggle */}
              <button
                type="button"
                onClick={handleToggleBacktestMode}
                title="Backtest Mode — plot entry/exit trades & SL/TP levels on chart"
                className={`inline-flex min-h-[34px] items-center gap-1 rounded px-2.5 text-xs font-medium transition-colors whitespace-nowrap shrink-0 ${
                  showBacktestOnChart
                    ? 'bg-[#E5A93B] text-slate-950 font-semibold'
                    : 'text-slate-600 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-300 dark:hover:bg-[#1A2233]'
                }`}
              >
                <FlaskConical className="h-3.5 w-3.5" />
                <span>Backtest</span>
              </button>

              {/* On-Chart Signal Certainty % Master Toggle */}
              <button
                type="button"
                onClick={handleToggleGlobalConfidence}
                title={
                  showSignalConfidence
                    ? 'Tắt hiển thị tỉ lệ % chắc chắn trên biểu đồ'
                    : 'Bật hiển thị tỉ lệ % chắc chắn trên biểu đồ'
                }
                className={`inline-flex min-h-[34px] items-center gap-1 rounded px-2 text-xs font-medium transition-colors whitespace-nowrap shrink-0 ${
                  showSignalConfidence
                    ? 'bg-emerald-500/15 text-emerald-700 font-semibold dark:text-emerald-400'
                    : 'text-slate-600 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-300 dark:hover:bg-[#1A2233]'
                }`}
              >
                <Percent className="h-3.5 w-3.5" />
                <span>{showSignalConfidence ? 'ON' : 'OFF'}</span>
              </button>

              <span className="h-5 w-px bg-slate-200 shrink-0 dark:bg-[#1E2638]" />

              {/* Horizontal SNR Line Drawing Tool */}
              <button
                type="button"
                onClick={() => {
                  setReplaySelectingCut(false);
                  setDrawingMode((m) => (m === 'hline' ? 'none' : 'hline'));
                }}
                title="Draw Horizontal Support/Resistance Line"
                className={`inline-flex min-h-[34px] items-center gap-1 rounded px-2.5 text-xs font-medium transition-colors whitespace-nowrap shrink-0 ${
                  drawingMode === 'hline'
                    ? 'bg-[#E5A93B] text-slate-950 font-semibold'
                    : 'text-slate-600 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-300 dark:hover:bg-[#1A2233]'
                }`}
              >
                <Minus className="h-3.5 w-3.5" />
                <span>H-Line</span>
              </button>

              {currentDrawings.length > 0 && (
                <button
                  type="button"
                  onClick={handleClearDrawings}
                  title="Clear drawn lines"
                  className="inline-flex min-h-[34px] items-center gap-1 rounded px-2 text-xs text-red-600 hover:bg-red-500/10 dark:text-red-400 whitespace-nowrap shrink-0"
                >
                  <Trash2 className="h-3.5 w-3.5" />
                  <span>{currentDrawings.length}</span>
                </button>
              )}

              {/* Log Scale & Auto Fit */}
              <button
                type="button"
                onClick={() => setLogScale((v) => !v)}
                className={`min-h-[34px] rounded px-2 font-mono text-xs font-medium whitespace-nowrap shrink-0 ${
                  logScale
                    ? 'bg-slate-900 text-white dark:bg-[#1E2638] dark:text-[#E5A93B]'
                    : 'text-slate-500 hover:bg-slate-100 dark:text-slate-400 dark:hover:bg-[#1A2233]'
                }`}
              >
                LOG
              </button>

              <button
                type="button"
                onClick={() => setFitSignal((n) => n + 1)}
                title="Fit chart content"
                aria-label="Reset chart zoom"
                className="flex min-h-[34px] min-w-[34px] items-center justify-center rounded text-slate-500 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-[#1A2233] dark:hover:text-slate-100 shrink-0"
              >
                <Maximize2 className="h-3.5 w-3.5" />
              </button>

              <button
                type="button"
                onClick={handleToggleExpandChartHeight}
                title="Expand / Restore Chart Height (or drag bottom edge)"
                aria-label="Expand or restore chart height"
                className="flex min-h-[34px] min-w-[34px] items-center justify-center rounded text-slate-500 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-[#1A2233] dark:hover:text-slate-100 shrink-0"
              >
                <ChevronsUpDown className="h-3.5 w-3.5" />
              </button>

              {/* Right-aligned Runtime Engine Switch + Refresh + Theme + Watchlist Toggle */}
              <div className="ml-auto flex items-center gap-1.5 pl-2 shrink-0">
                <div className="flex items-center rounded bg-slate-100 p-0.5 text-[11px] dark:bg-[#0B0E14]">
                  <button
                    type="button"
                    onClick={() => setEngine('resin')}
                    className={`rounded px-2 py-1 font-medium transition-colors whitespace-nowrap ${
                      engine === 'resin'
                        ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-slate-100'
                        : 'text-slate-500 dark:text-slate-400'
                    }`}
                  >
                    Resin
                  </button>
                  <button
                    type="button"
                    onClick={() => setEngine('pinets')}
                    className={`rounded px-2 py-1 font-medium transition-colors whitespace-nowrap ${
                      engine === 'pinets'
                        ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-slate-100'
                        : 'text-slate-500 dark:text-slate-400'
                    }`}
                  >
                    PineTS
                  </button>
                </div>

                <button
                  type="button"
                  onClick={() => fetchOhlcv(false)}
                  aria-label="Refresh candles"
                  className="flex h-8 w-8 items-center justify-center rounded text-slate-500 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-[#1A2233]"
                >
                  <RefreshCw className={`h-3.5 w-3.5 ${loadingChart ? 'animate-spin' : ''}`} />
                </button>

                <button
                  type="button"
                  onClick={() => setIsDark((d) => !d)}
                  aria-label="Toggle Light or Dark Theme"
                  className="hidden h-8 w-8 items-center justify-center rounded text-slate-500 hover:bg-slate-100 hover:text-slate-900 md:flex dark:text-slate-400 dark:hover:bg-[#1A2233]"
                >
                  {isDark ? <Sun className="h-3.5 w-3.5" /> : <Moon className="h-3.5 w-3.5" />}
                </button>

                <button
                  type="button"
                  onClick={() => setShowRightPanel((v) => !v)}
                  title="Toggle Right Watchlist & Object Tree"
                  aria-label="Toggle Right Panel"
                  className={`hidden h-8 w-8 items-center justify-center rounded xl:flex ${
                    showRightPanel
                      ? 'bg-slate-200/80 text-slate-900 dark:bg-[#1E2638] dark:text-[#E5A93B]'
                      : 'text-slate-500 hover:bg-slate-100 dark:text-slate-400 dark:hover:bg-[#1A2233]'
                  }`}
                >
                  <PanelRight className="h-4 w-4" />
                </button>
              </div>
            </div>

            {/* Main TradingView Grid: Full Chart on Left + Collapsible Watchlist & Object Tree on Right (Desktop) */}
            <div className="grid grid-cols-1 gap-3 xl:grid-cols-12">
              <div
                className={`flex flex-col gap-3 ${
                  showRightPanel ? 'xl:col-span-9' : 'xl:col-span-12'
                }`}
              >
                {/* TradingView Bar Replay Floating Control Strip */}
                {(replayIndex !== null || replaySelectingCut) && (
                  <div className="mx-2 flex flex-wrap items-center justify-between gap-2 rounded-lg border border-sky-500/40 bg-sky-50 px-3 py-2 text-xs md:mx-0 dark:border-sky-500/35 dark:bg-[#0F1B2D]">
                    <div className="flex flex-wrap items-center gap-1.5">
                      <span className="font-display font-semibold text-sky-700 dark:text-sky-300">
                        Bar Replay
                      </span>
                      <button
                        type="button"
                        onClick={() => {
                          setReplayPlaying(false);
                          setReplaySelectingCut((v) => !v);
                        }}
                        className={`inline-flex min-h-[30px] items-center gap-1 rounded px-2.5 font-medium transition-colors ${
                          replaySelectingCut
                            ? 'bg-sky-500 text-white'
                            : 'bg-white text-slate-700 hover:bg-slate-100 dark:bg-[#16243A] dark:text-slate-200'
                        }`}
                      >
                        <Scissors className="h-3.5 w-3.5" />
                        <span>{replaySelectingCut ? 'Click Candle...' : 'Jump to Bar'}</span>
                      </button>

                      {replayIndex !== null && (
                        <>
                          <button
                            type="button"
                            onClick={() => setReplayPlaying((p) => !p)}
                            disabled={replayIndex >= bars.length - 1}
                            className="inline-flex min-h-[30px] items-center gap-1 rounded bg-sky-600 px-3 font-semibold text-white hover:bg-sky-500 disabled:opacity-45"
                          >
                            {replayPlaying ? (
                              <>
                                <Pause className="h-3.5 w-3.5" />
                                <span>Pause</span>
                              </>
                            ) : (
                              <>
                                <Play className="h-3.5 w-3.5" />
                                <span>Play</span>
                              </>
                            )}
                          </button>

                          <button
                            type="button"
                            onClick={() => {
                              setReplayPlaying(false);
                              setReplayIndex((curr) =>
                                curr !== null ? Math.min(bars.length - 1, curr + 1) : null
                              );
                            }}
                            disabled={replayIndex >= bars.length - 1}
                            className="inline-flex min-h-[30px] items-center gap-1 rounded bg-white px-2.5 font-medium text-slate-700 hover:bg-slate-100 disabled:opacity-45 dark:bg-[#16243A] dark:text-slate-200"
                          >
                            <SkipForward className="h-3.5 w-3.5" />
                            <span>+1 Bar</span>
                          </button>

                          <select
                            value={replaySpeedMs}
                            onChange={(e) => setReplaySpeedMs(Number(e.target.value))}
                            aria-label="Replay speed"
                            className="min-h-[30px] rounded bg-white px-2 font-mono text-xs text-slate-800 dark:bg-[#16243A] dark:text-slate-200"
                          >
                            <option value={950}>1x</option>
                            <option value={600}>2x</option>
                            <option value={300}>4x</option>
                            <option value={140}>8x</option>
                          </select>
                        </>
                      )}
                    </div>

                    <div className="flex items-center gap-3">
                      {replayIndex !== null && latestBar && (
                        <span className="font-mono text-[11px] tabular-nums text-slate-600 dark:text-slate-300">
                          Bar {(replayIndex + 1).toLocaleString()} / {bars.length.toLocaleString()} ·{' '}
                          {formatTimestamp(latestBar.time)}
                        </span>
                      )}
                      <button
                        type="button"
                        onClick={handleExitReplay}
                        className="inline-flex min-h-[28px] items-center gap-1 rounded px-2 font-medium text-slate-600 hover:bg-slate-200/70 hover:text-slate-900 dark:text-slate-300 dark:hover:bg-[#1D2D46]"
                      >
                        <X className="h-3.5 w-3.5" />
                        <span>Exit</span>
                      </button>
                    </div>
                  </div>
                )}

                {/* Live 5-Timeframe MTF Confluence Matrix Strip */}
                <MtfConfluenceStrip
                  symbol={symbol}
                  activeInterval={interval}
                  onSelectInterval={setIntervalTf}
                />

                {/* Chart Canvas Container */}
                <div className="overflow-hidden border-y border-slate-200 bg-white md:rounded-lg md:border dark:border-[#1E2638] dark:bg-[#0B0E14]">
                  {chartError ? (
                    <div className="flex h-[420px] flex-col items-center justify-center gap-3 p-6 text-center">
                      <AlertCircle className="h-7 w-7 text-red-500" />
                      <div className="font-display text-sm font-semibold text-slate-900 dark:text-slate-100">
                        Market Feed Temporarily Unavailable
                      </div>
                      <p className="max-w-md text-xs text-slate-500 dark:text-slate-400">
                        {chartError}
                      </p>
                      <button
                        type="button"
                        onClick={() => fetchOhlcv(false)}
                        className="rounded-md bg-[#E5A93B] px-4 py-2 text-xs font-semibold text-slate-950"
                      >
                        Retry Connection
                      </button>
                    </div>
                  ) : loadingChart && bars.length === 0 ? (
                    <div className="flex h-[420px] items-center justify-center px-4 text-center text-sm text-slate-500 dark:text-slate-400">
                      Loading live {activeInstrument.displayName} ({interval.toUpperCase()}) feed...
                    </div>
                  ) : (
                    <LightweightChartCanvas
                      bars={displayBars}
                      runs={compiledRuns}
                      indicatorSettings={indicatorSettings}
                      decimals={activeInstrument.decimals}
                      symbol={activeInstrument.displayName}
                      interval={interval}
                      isDark={isDark}
                      height={chartHeight}
                      resizable
                      minHeight={340}
                      maxHeight={1200}
                      onHeightChange={handleChartHeightChange}
                      onResetHeight={handleResetChartHeight}
                      chartStyle={chartStyle}
                      logScale={logScale}
                      fitSignal={fitSignal}
                      drawingMode={drawingMode}
                      drawings={currentDrawings}
                      onAddHorizontalLine={handleAddHorizontalLine}
                      onToggleVisibility={handleToggleIndicatorVisibility}
                      onTogglePlots={handleToggleIndicatorPlots}
                      onToggleSignals={handleToggleIndicatorSignals}
                      onToggleSignalLabels={handleToggleIndicatorSignalLabels}
                      onToggleConfidence={handleToggleIndicatorConfidence}
                      onToggleTpSl={handleToggleIndicatorTpSl}
                      onOpenSettings={(id) => setSettingsIndicatorId(id)}
                      onOpenSource={handleOpenInStudio}
                      onRemoveIndicator={handleToggleIndicator}
                      hasMoreHistory={hasMoreHistory && replayIndex === null}
                      loadingMoreHistory={loadingMoreHistory}
                      onLoadMoreHistory={handleLoadMoreHistory}
                      showBacktestOnChart={showBacktestOnChart}
                      backtestTrades={terminalBacktestMetrics?.trades || []}
                      selectedTrade={selectedTrade}
                      selectedSignal={selectedSignal}
                      onSelectSignal={setSelectedSignal}
                      showSignalZones={showSignalZones}
                      showSignalConfidence={showSignalConfidence}
                      focusRequest={focusRequest}
                      replaySelectingCut={replaySelectingCut}
                      isReplayActive={replayIndex !== null}
                      onSelectReplayBar={handleSelectReplayBar}
                    />
                  )}
                </div>

                {/* Live Bid/Ask + Loaded Historical Bars + Quick History Load Meta Strip */}
                <div className="flex flex-wrap items-center justify-between gap-2 px-3 text-[11px] text-slate-500 md:px-1 dark:text-slate-400">
                  <div className="flex flex-wrap items-center gap-x-3 gap-y-1 font-mono tabular-nums">
                    <span>{feedSource || activeInstrument.description}</span>
                    <span>
                      {bars.length.toLocaleString()} bars
                      {bars.length > 0
                        ? ` · từ ${new Date(bars[0].time * 1000).toLocaleDateString('vi-VN', {
                            day: '2-digit',
                            month: '2-digit',
                            year: 'numeric',
                          })}`
                        : ''}
                    </span>
                    {activeQuote && (
                      <>
                        <span>
                          Bid{' '}
                          <strong className="text-slate-800 dark:text-slate-200">
                            {activeQuote.bid.toFixed(activeInstrument.decimals)}
                          </strong>
                        </span>
                        <span>
                          Ask{' '}
                          <strong className="text-slate-800 dark:text-slate-200">
                            {activeQuote.ask.toFixed(activeInstrument.decimals)}
                          </strong>
                        </span>
                        <span>Spread {activeQuote.spread}p</span>
                      </>
                    )}
                  </div>
                  <div className="flex items-center gap-3">
                    {hasMoreHistory && (
                      <button
                        type="button"
                        disabled={loadingMoreHistory}
                        onClick={handleLoadMoreHistory}
                        className="inline-flex items-center gap-1 font-medium text-slate-600 hover:text-slate-900 disabled:opacity-50 dark:text-slate-300 dark:hover:text-slate-100"
                      >
                        <History className="h-3.5 w-3.5 text-[#E5A93B]" />
                        <span>{loadingMoreHistory ? 'Đang tải...' : '+2,000 History'}</span>
                      </button>
                    )}
                    <button
                      type="button"
                      onClick={() => setShowIndicatorsModal(true)}
                      className="inline-flex items-center gap-1 font-medium text-[#B87D14] hover:underline dark:text-[#E5A93B]"
                    >
                      <Plus className="h-3.5 w-3.5" />
                      Add / Manage Indicators
                    </button>
                  </div>
                </div>

                {/* TradingView Bottom Panel: Live Signal Tape & Strategy Tester */}
                <div className="mx-2 rounded-lg border border-slate-200 bg-white p-4 md:mx-0 md:p-5 dark:border-[#1E2638] dark:bg-[#111622]">
                  <div className="mb-4 flex flex-wrap items-center justify-between gap-3 border-b border-slate-200 pb-3 dark:border-[#1E2638]">
                    <div className="flex items-center gap-1 rounded-lg bg-slate-100 p-1 text-xs dark:bg-[#0B0E14]">
                      <button
                        type="button"
                        onClick={() => setBottomTab('signals')}
                        className={`min-h-[34px] rounded-md px-3 font-medium transition-colors whitespace-nowrap shrink-0 ${
                          bottomTab === 'signals'
                            ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-slate-100'
                            : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                        }`}
                      >
                        Signal Tape ({allRecentSignals.length})
                      </button>
                      <button
                        type="button"
                        onClick={() => setBottomTab('backtest')}
                        className={`min-h-[34px] rounded-md px-3 font-medium transition-colors whitespace-nowrap shrink-0 ${
                          bottomTab === 'backtest'
                            ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-slate-100'
                            : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                        }`}
                      >
                        Strategy Tester
                      </button>
                      <button
                        type="button"
                        onClick={() => setBottomTab('tpsl')}
                        className={`min-h-[34px] rounded-md px-3 font-medium transition-colors whitespace-nowrap shrink-0 ${
                          bottomTab === 'tpsl'
                            ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                            : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                        }`}
                      >
                        TP/SL 1000 Pip
                      </button>
                      <button
                        type="button"
                        onClick={() => setBottomTab('wealth')}
                        className={`min-h-[34px] rounded-md px-3 font-medium transition-colors whitespace-nowrap shrink-0 ${
                          bottomTab === 'wealth'
                            ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                            : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                        }`}
                      >
                        Wealth / Kelly
                      </button>
                    </div>

                    {bottomTab === 'signals' && (
                      <div className="flex flex-wrap items-center gap-2">
                        <button
                          type="button"
                          onClick={handleToggleGlobalConfidence}
                          className={`inline-flex min-h-[32px] items-center gap-1.5 rounded-md border px-2.5 text-xs font-medium transition-colors ${
                            showSignalConfidence
                              ? 'border-emerald-500/60 bg-emerald-500/10 text-emerald-700 dark:text-emerald-400'
                              : 'border-slate-300 text-slate-600 hover:bg-slate-100 dark:border-[#243047] dark:text-slate-300 dark:hover:bg-[#1A2233]'
                          }`}
                        >
                          <Percent className="h-3.5 w-3.5" />
                          <span>{showSignalConfidence ? 'Certainty %: ON' : 'Certainty %: OFF'}</span>
                        </button>
                        <button
                          type="button"
                          onClick={() => setShowSignalZones((v) => !v)}
                          className={`inline-flex min-h-[32px] items-center gap-1.5 rounded-md border px-2.5 text-xs font-medium transition-colors ${
                            showSignalZones
                              ? 'border-[#E5A93B] bg-[#E5A93B]/15 text-[#B87D14] dark:text-[#E5A93B]'
                              : 'border-slate-300 text-slate-600 hover:bg-slate-100 dark:border-[#243047] dark:text-slate-300 dark:hover:bg-[#1A2233]'
                          }`}
                        >
                          {showSignalZones ? (
                            <Eye className="h-3.5 w-3.5" />
                          ) : (
                            <EyeOff className="h-3.5 w-3.5" />
                          )}
                          <span>{showSignalZones ? 'Entry / SL / TP Zones: ON' : 'Entry / SL / TP Zones: OFF'}</span>
                        </button>
                      </div>
                    )}

                    {(bottomTab === 'backtest' || bottomTab === 'wealth') &&
                      compiledRuns.filter((r) => r.ok).length > 0 && (
                      <select
                        value={activeAnalyticsRun?.indicatorId || ''}
                        onChange={(e) => {
                          const id = e.target.value;
                          setBacktestIndId(id);
                          const ind = indicators.find((i) => i.id === id);
                          if (ind) {
                            setBtRiskReward(ind.defaultRiskReward);
                            setBtAtrStop(ind.defaultAtrStopMult);
                          }
                        }}
                        aria-label="Choose indicator to backtest"
                        className="min-h-[34px] rounded-md border border-slate-300 bg-white px-2.5 text-xs font-medium text-slate-800 dark:border-[#2A354D] dark:bg-[#0B0E14] dark:text-slate-200"
                      >
                        {compiledRuns
                          .filter((r) => r.ok)
                          .map((r) => (
                            <option key={r.indicatorId} value={r.indicatorId}>
                              {r.name}
                            </option>
                          ))}
                      </select>
                    )}
                  </div>

                  {bottomTab === 'signals' ? (
                    allRecentSignals.length === 0 ? (
                      <p className="py-5 text-center text-xs text-slate-500 dark:text-slate-400">
                        No signals fired by the active indicators on this timeframe window. Tap{' '}
                        <button
                          type="button"
                          onClick={() => setShowIndicatorsModal(true)}
                          className="font-medium text-[#E5A93B] underline"
                        >
                          Indicators
                        </button>{' '}
                        to add more strategies.
                      </p>
                    ) : (
                      <div className="flex flex-col gap-3">
                        {/* Focused / Latest Signal Structural Trade Plan & 6-Lens Certainty Card */}
                        {focusedSignal &&
                          typeof focusedSignal.entryPrice === 'number' &&
                          typeof focusedSignal.stopLoss === 'number' &&
                          typeof focusedSignal.takeProfit === 'number' && (
                            <div className="flex flex-col gap-3 rounded-lg border border-slate-200 bg-slate-50/80 p-3 text-xs dark:border-[#1E2638] dark:bg-[#0B0E14]">
                              <div className="grid grid-cols-1 gap-2 sm:grid-cols-4">
                                <div className="flex flex-col justify-center">
                                  <div className="flex flex-wrap items-center gap-x-2 gap-y-0.5">
                                    <span
                                      className={`font-display font-bold ${
                                        focusedSignal.side === 'LONG'
                                          ? 'text-emerald-600 dark:text-emerald-400'
                                          : 'text-red-600 dark:text-red-400'
                                      }`}
                                    >
                                      {focusedSignal.side === 'LONG' ? '▲ LONG' : '▼ SHORT'} · {focusedSignal.label}
                                    </span>
                                    {typeof focusedSignal.confidencePct === 'number' && (
                                      <span
                                        className={`font-mono text-xs font-bold tabular-nums ${
                                          focusedSignal.confidencePct >= 78
                                            ? 'text-emerald-600 dark:text-emerald-400'
                                            : focusedSignal.confidencePct >= 62
                                              ? 'text-[#B87D14] dark:text-[#E5A93B]'
                                              : 'text-slate-500 dark:text-slate-400'
                                        }`}
                                      >
                                        {focusedSignal.confidencePct}%
                                      </span>
                                    )}
                                    {focusedSignal.status && (
                                      <span
                                        className={`font-mono text-[10px] font-semibold ${
                                          focusedSignal.status === 'TP'
                                            ? 'text-emerald-600 dark:text-emerald-400'
                                            : focusedSignal.status === 'SL'
                                              ? 'text-red-600 dark:text-red-400'
                                              : focusedSignal.status === 'ACTIVE'
                                                ? 'text-[#B87D14] dark:text-[#E5A93B]'
                                                : 'text-slate-500 dark:text-slate-400'
                                        }`}
                                      >
                                        ·{' '}
                                        {focusedSignal.status === 'TP'
                                          ? 'TP HIT'
                                          : focusedSignal.status === 'SL'
                                            ? 'SL HIT'
                                            : focusedSignal.status === 'ACTIVE'
                                              ? 'ACTIVE'
                                              : 'FLIP'}
                                      </span>
                                    )}
                                  </div>
                                  <span className="mt-0.5 font-mono text-[11px] tabular-nums text-slate-500 dark:text-slate-400">
                                    {formatTimestamp(focusedSignal.time)}
                                    {typeof focusedSignal.rrRatio === 'number'
                                      ? ` · R:R 1:${focusedSignal.rrRatio.toFixed(2)}`
                                      : ''}
                                    {focusedSignal.horizonLabel ? ` · ${focusedSignal.horizonLabel}` : ''}
                                  </span>
                                  {focusedSignal.regimeLabel && (
                                    <span className="mt-1 text-[10px] font-medium text-slate-600 dark:text-slate-400">
                                      {focusedSignal.regimeLabel}
                                      {focusedSignal.mtfContext ? ` · ${focusedSignal.mtfContext}` : ''}
                                    </span>
                                  )}
                                </div>

                                <div className="flex flex-col justify-center border-slate-200 sm:border-l sm:pl-3 dark:border-[#1E2638]">
                                  <span className="text-[10px] font-semibold tracking-wide text-slate-500 uppercase dark:text-slate-400">
                                    Entry (Đóng nến)
                                  </span>
                                  <span className="mt-0.5 font-mono text-sm font-semibold tabular-nums text-[#B87D14] dark:text-[#E5A93B]">
                                    {focusedSignal.entryPrice.toFixed(activeInstrument.decimals)}
                                  </span>
                                  <span className="truncate text-[10px] text-slate-500 dark:text-slate-400">
                                    {focusedSignal.indicatorName}
                                  </span>
                                </div>

                                <div className="flex flex-col justify-center border-slate-200 sm:border-l sm:pl-3 dark:border-[#1E2638]">
                                  <span className="text-[10px] font-semibold tracking-wide text-red-600 uppercase dark:text-red-400">
                                    Stop Loss (Cấu trúc)
                                  </span>
                                  <span className="mt-0.5 font-mono text-sm font-semibold tabular-nums text-red-600 dark:text-red-400">
                                    {focusedSignal.stopLoss.toFixed(activeInstrument.decimals)}
                                  </span>
                                  <span className="truncate text-[10px] text-slate-500 dark:text-slate-400">
                                    {focusedSignal.slReason || 'Vô hiệu hóa cấu trúc'}
                                  </span>
                                </div>

                                <div className="flex flex-col justify-center border-slate-200 sm:border-l sm:pl-3 dark:border-[#1E2638]">
                                  <span className="text-[10px] font-semibold tracking-wide text-emerald-600 uppercase dark:text-emerald-400">
                                    Take Profit (Thanh khoản)
                                  </span>
                                  <span className="mt-0.5 font-mono text-sm font-semibold tabular-nums text-emerald-600 dark:text-emerald-400">
                                    {focusedSignal.takeProfit.toFixed(activeInstrument.decimals)}
                                  </span>
                                  <span className="truncate text-[10px] text-slate-500 dark:text-slate-400">
                                    {focusedSignal.tpReason || 'Mục tiêu cấu trúc đối diện'}
                                  </span>
                                </div>
                              </div>

                              {/* 6-Perspective Long-Term Reasoning Breakdown */}
                              {focusedSignal.perspectives && focusedSignal.perspectives.length > 0 && (
                                <div className="border-t border-slate-200 pt-2.5 dark:border-[#1E2638]">
                                  {focusedSignal.forecastSummary && (
                                    <p className="mb-2 text-[11px] leading-relaxed text-slate-700 dark:text-slate-300">
                                      {focusedSignal.forecastSummary}
                                    </p>
                                  )}
                                  <div className="grid grid-cols-1 gap-x-4 gap-y-2 sm:grid-cols-2 lg:grid-cols-3">
                                    {focusedSignal.perspectives.map((p) => {
                                      const pct = Math.round((p.score / Math.max(1, p.maxScore)) * 100);
                                      const barColor =
                                        p.verdict === 'ALIGNED'
                                          ? 'bg-emerald-500'
                                          : p.verdict === 'MIXED'
                                            ? 'bg-[#E5A93B]'
                                            : 'bg-red-500/80';
                                      return (
                                        <div key={p.id} className="min-w-0">
                                          <div className="flex items-center justify-between gap-2 text-[11px]">
                                            <span className="truncate font-medium text-slate-800 dark:text-slate-200">
                                              {p.label}
                                            </span>
                                            <span className="font-mono text-[10px] font-semibold tabular-nums text-slate-500 dark:text-slate-400">
                                              {p.score}/{p.maxScore}
                                            </span>
                                          </div>
                                          <div className="mt-1 h-1 w-full overflow-hidden rounded-full bg-slate-200 dark:bg-[#1E2638]">
                                            <div
                                              className={`h-full rounded-full ${barColor}`}
                                              style={{ width: `${Math.min(100, Math.max(6, pct))}%` }}
                                            />
                                          </div>
                                          <div className="mt-0.5 truncate text-[10px] text-slate-500 dark:text-slate-400">
                                            {p.detail}
                                          </div>
                                        </div>
                                      );
                                    })}
                                  </div>
                                </div>
                              )}
                            </div>
                          )}

                        <div className="max-h-64 overflow-auto">
                          <table className="w-full border-collapse text-left text-xs">
                            <thead className="sticky top-0 bg-slate-50 text-slate-500 dark:bg-[#161C2C] dark:text-slate-400">
                              <tr className="border-b border-slate-200 dark:border-[#1E2638]">
                                <th className="py-2 pr-3 font-medium">Time</th>
                                <th className="py-2 pr-3 font-medium">Side</th>
                                <th className="py-2 pr-3 text-right font-medium">Chắc chắn</th>
                                <th className="py-2 pr-3 text-right font-medium">Entry</th>
                                <th className="py-2 pr-3 text-right font-medium">SL</th>
                                <th className="py-2 pr-3 text-right font-medium">TP</th>
                                <th className="hidden py-2 pr-3 text-right font-medium sm:table-cell">R:R</th>
                                <th className="hidden py-2 pr-3 text-right font-medium sm:table-cell">Pip</th>
                                <th className="hidden py-2 pr-3 font-medium md:table-cell">Status</th>
                                <th className="hidden py-2 font-medium lg:table-cell">Cấu trúc SL / TP</th>
                              </tr>
                            </thead>
                            <tbody className="divide-y divide-slate-100 dark:divide-[#1E2638]/70">
                              {allRecentSignals.slice(0, 200).map((sig, idx) => {
                                const isSel =
                                  focusedSignal !== null &&
                                  getSignalKey(focusedSignal) === getSignalKey(sig);
                                const entryP = sig.entryPrice ?? sig.price;
                                const pipSize = Math.max(activeInstrument.pipSize, 1e-9);
                                const pipVal =
                                  sig.status === 'TP' && typeof sig.takeProfit === 'number'
                                    ? Math.abs(sig.takeProfit - entryP) / pipSize
                                    : sig.status === 'SL' && typeof sig.stopLoss === 'number'
                                      ? -(Math.abs(entryP - sig.stopLoss) / pipSize)
                                      : latestBar
                                        ? ((sig.side === 'LONG'
                                            ? latestBar.close - entryP
                                            : entryP - latestBar.close) /
                                            pipSize)
                                        : null;
                                return (
                                  <tr
                                    key={`${sig.indicatorId}-${sig.time}-${idx}`}
                                    onClick={() => handleFocusSignal(sig)}
                                    className={`cursor-pointer transition-colors ${
                                      isSel
                                        ? 'bg-amber-50/90 dark:bg-[#1A2234]'
                                        : 'hover:bg-slate-50/70 dark:hover:bg-[#161C2C]/60'
                                    }`}
                                  >
                                    <td className="py-2 pr-3 font-mono tabular-nums text-slate-500 dark:text-slate-400">
                                      {formatTimestamp(sig.time)}
                                    </td>
                                    <td className="py-2 pr-3 font-semibold">
                                      <span
                                        className={`inline-flex items-center gap-1 ${
                                          sig.side === 'LONG'
                                            ? 'text-emerald-600 dark:text-emerald-400'
                                            : 'text-red-600 dark:text-red-400'
                                        }`}
                                      >
                                        {sig.side === 'LONG' ? (
                                          <TrendingUp className="h-3.5 w-3.5" />
                                        ) : (
                                          <TrendingDown className="h-3.5 w-3.5" />
                                        )}
                                        {sig.side}
                                      </span>
                                    </td>
                                    <td
                                      className={`py-2 pr-3 text-right font-mono font-semibold tabular-nums ${
                                        typeof sig.confidencePct !== 'number'
                                          ? 'text-slate-400'
                                          : sig.confidencePct >= 78
                                            ? 'text-emerald-600 dark:text-emerald-400'
                                            : sig.confidencePct >= 62
                                              ? 'text-[#B87D14] dark:text-[#E5A93B]'
                                              : 'text-slate-500 dark:text-slate-400'
                                      }`}
                                    >
                                      {typeof sig.confidencePct === 'number'
                                        ? `${sig.confidencePct}%`
                                        : '—'}
                                    </td>
                                    <td className="py-2 pr-3 text-right font-mono font-medium tabular-nums text-slate-900 dark:text-slate-100">
                                      {entryP.toFixed(activeInstrument.decimals)}
                                    </td>
                                    <td className="py-2 pr-3 text-right font-mono tabular-nums text-red-600 dark:text-red-400">
                                      {typeof sig.stopLoss === 'number'
                                        ? sig.stopLoss.toFixed(activeInstrument.decimals)
                                        : '—'}
                                    </td>
                                    <td className="py-2 pr-3 text-right font-mono tabular-nums text-emerald-600 dark:text-emerald-400">
                                      {typeof sig.takeProfit === 'number'
                                        ? sig.takeProfit.toFixed(activeInstrument.decimals)
                                        : '—'}
                                    </td>
                                    <td className="hidden py-2 pr-3 text-right font-mono tabular-nums text-slate-600 sm:table-cell dark:text-slate-300">
                                      {typeof sig.rrRatio === 'number'
                                        ? `1:${sig.rrRatio.toFixed(1)}`
                                        : '—'}
                                    </td>
                                    <td
                                      className={`hidden py-2 pr-3 text-right font-mono font-semibold tabular-nums sm:table-cell ${
                                        pipVal === null
                                          ? 'text-slate-400'
                                          : pipVal >= 0
                                            ? 'text-emerald-600 dark:text-emerald-400'
                                            : 'text-red-600 dark:text-red-400'
                                      }`}
                                    >
                                      {pipVal !== null
                                        ? `${pipVal >= 0 ? '+' : ''}${pipVal.toFixed(1)}p`
                                        : '—'}
                                    </td>
                                    <td className="hidden py-2 pr-3 font-mono text-[11px] font-semibold md:table-cell">
                                      <span
                                        className={
                                          sig.status === 'TP'
                                            ? 'text-emerald-600 dark:text-emerald-400'
                                            : sig.status === 'SL'
                                              ? 'text-red-600 dark:text-red-400'
                                              : sig.status === 'ACTIVE'
                                                ? 'text-[#B87D14] dark:text-[#E5A93B]'
                                                : 'text-slate-400'
                                        }
                                      >
                                        {sig.status === 'TP'
                                          ? 'TP ✓'
                                          : sig.status === 'SL'
                                            ? 'SL ✕'
                                            : sig.status === 'ACTIVE'
                                              ? 'ACTIVE'
                                              : 'FLIP'}
                                      </span>
                                    </td>
                                    <td className="hidden max-w-[230px] truncate py-2 text-[11px] text-slate-500 lg:table-cell dark:text-slate-400">
                                      {sig.slReason && sig.tpReason
                                        ? `${sig.slReason} → ${sig.tpReason}`
                                        : sig.label}
                                    </td>
                                  </tr>
                                );
                              })}
                            </tbody>
                          </table>
                        </div>
                      </div>
                    )
                  ) : bottomTab === 'backtest' ? (
                    <BacktestPanel
                      metrics={terminalBacktestMetrics}
                      decimals={activeInstrument.decimals}
                      riskReward={btRiskReward}
                      atrStopMult={btAtrStop}
                      onRiskRewardChange={setBtRiskReward}
                      onAtrStopMultChange={setBtAtrStop}
                      slTpMode={btSlTpMode}
                      onSlTpModeChange={setBtSlTpMode}
                      barsCount={displayBars.length}
                      hasMoreHistory={hasMoreHistory && replayIndex === null}
                      loadingMoreHistory={loadingMoreHistory}
                      onLoadMoreHistory={handleLoadMoreHistory}
                      showBacktestOnChart={showBacktestOnChart}
                      onToggleBacktestOnChart={handleToggleBacktestMode}
                      selectedTradeId={selectedTrade?.id ?? null}
                      onSelectTrade={handleSelectTrade}
                    />
                  ) : bottomTab === 'wealth' ? (
                    <WealthAcceleratorPanel
                      bars={displayBars}
                      signals={activeAnalyticsRun?.signals || []}
                      indicatorName={activeAnalyticsRun?.name || 'Active Indicator'}
                      symbol={symbol}
                      interval={interval}
                      decimals={activeInstrument.decimals}
                      hasMoreHistory={hasMoreHistory && replayIndex === null}
                      loadingMoreHistory={loadingMoreHistory}
                      onLoadMoreHistory={handleLoadMoreHistory}
                    />
                  ) : (
                    <TpSlDashboardView
                      instruments={instruments}
                      symbol={symbol}
                      interval={interval}
                      onSymbolChange={setSymbol}
                      onIntervalChange={setIntervalTf}
                      indicators={indicators}
                      indicatorSettings={indicatorSettings}
                      selectedIndicatorId={backtestIndId}
                      onSelectIndicatorId={setBacktestIndId}
                      compact
                      onExpandFull={() => setActiveTab('dashboard')}
                      onInspectOrder={handleInspectTpSlOrder}
                    />
                  )}
                </div>
              </div>

              {/* TradingView Right Sidebar (Desktop Only — Mobile uses dedicated Watchlist tab & fx Sheet) */}
              {showRightPanel && (
                <aside className="hidden flex-col gap-3 xl:col-span-3 xl:flex">
                  {/* Watchlist Card */}
                  <div className="flex flex-col rounded-lg border border-slate-200 bg-white dark:border-[#1E2638] dark:bg-[#111622]">
                    <div className="flex items-center justify-between border-b border-slate-200 px-3.5 py-2.5 dark:border-[#1E2638]">
                      <h2 className="font-display text-xs font-semibold text-slate-900 dark:text-slate-100">
                        Watchlist
                      </h2>
                      <span className="inline-flex items-center gap-1.5 text-[11px] font-medium text-emerald-600 dark:text-emerald-400">
                        <span className="h-1.5 w-1.5 rounded-full bg-emerald-500" />
                        Live · 5s
                      </span>
                    </div>

                    <div className="flex items-center gap-1 border-b border-slate-200 px-2.5 py-1.5 text-[11px] dark:border-[#1E2638]">
                      {(['all', 'metals', 'forex', 'crypto'] as const).map((cat) => (
                        <button
                          key={cat}
                          type="button"
                          onClick={() => setWatchlistFilter(cat)}
                          className={`rounded px-2 py-1 font-medium capitalize transition-colors ${
                            watchlistFilter === cat
                              ? 'bg-slate-900 text-white dark:bg-[#1E2638] dark:text-[#E5A93B]'
                              : 'text-slate-500 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                          }`}
                        >
                          {cat}
                        </button>
                      ))}
                    </div>

                    <div className="max-h-[340px] divide-y divide-slate-100 overflow-y-auto dark:divide-[#1E2638]/70">
                      {filteredWatchlist.map((inst) => {
                        const q = quotesMap[inst.symbol];
                        const isSelected = inst.symbol === symbol;
                        const pct = q?.changePct ?? 0;

                        return (
                          <button
                            key={inst.symbol}
                            type="button"
                            onClick={() => setSymbol(inst.symbol)}
                            className={`flex w-full items-center justify-between px-3.5 py-2 text-left transition-colors ${
                              isSelected
                                ? 'bg-amber-50/70 dark:bg-[#161C2C]'
                                : 'hover:bg-slate-50 dark:hover:bg-[#161C2C]/60'
                            }`}
                          >
                            <div className="min-w-0">
                              <div
                                className={`font-display text-xs font-semibold ${
                                  isSelected
                                    ? 'text-[#B87D14] dark:text-[#E5A93B]'
                                    : 'text-slate-900 dark:text-slate-100'
                                }`}
                              >
                                {inst.displayName}
                              </div>
                              <div className="truncate text-[10px] text-slate-500 dark:text-slate-400">
                                {inst.description}
                              </div>
                            </div>

                            <div className="text-right font-mono tabular-nums">
                              <div className="text-xs font-semibold text-slate-900 dark:text-slate-100">
                                {q ? q.price.toFixed(inst.decimals) : '—'}
                              </div>
                              <div
                                className={`text-[10px] font-medium ${
                                  !q
                                    ? 'text-slate-400'
                                    : pct >= 0
                                      ? 'text-emerald-600 dark:text-emerald-400'
                                      : 'text-red-600 dark:text-red-400'
                                }`}
                              >
                                {q ? `${pct >= 0 ? '+' : ''}${pct.toFixed(2)}%` : '—'}
                              </div>
                            </div>
                          </button>
                        );
                      })}
                    </div>
                  </div>

                  {/* TradingView Object Tree / Active Indicators Manager */}
                  <div className="flex flex-col rounded-lg border border-slate-200 bg-white p-3.5 dark:border-[#1E2638] dark:bg-[#111622]">
                    <div className="mb-2.5 flex items-center justify-between">
                      <span className="font-display text-xs font-semibold text-slate-900 dark:text-slate-100">
                        Active Indicators ({enabledIds.length})
                      </span>
                      <button
                        type="button"
                        onClick={() => setShowIndicatorsModal(true)}
                        className="inline-flex items-center gap-1 text-[11px] font-semibold text-[#B87D14] hover:underline dark:text-[#E5A93B]"
                      >
                        <Plus className="h-3 w-3" />
                        Add fx
                      </button>
                    </div>

                    {enabledIds.length === 0 ? (
                      <p className="py-3 text-center text-xs text-slate-500 dark:text-slate-400">
                        No indicators active. Click Add fx to load Pine scripts.
                      </p>
                    ) : (
                      <div className="space-y-1.5">
                        {indicators
                          .filter((ind) => enabledIds.includes(ind.id))
                          .map((ind) => {
                            const st = indicatorSettings[ind.id];
                            const isVis = st ? st.visible : true;
                            const plotsOn = st ? st.showPlots : false;
                            const signalsOn = st ? st.showSignals : true;
                            const labelsOn = st ? st.showSignalLabels !== false : true;
                            const confOn = st ? st.showConfidence !== false : true;
                            const tpSlOn = st ? st.showTpSl !== false : true;
                            return (
                              <div
                                key={ind.id}
                                className={`flex items-center justify-between gap-2 rounded-md border border-slate-200/80 px-2.5 py-2 text-xs dark:border-[#1E2638] ${
                                  isVis ? '' : 'opacity-55'
                                }`}
                              >
                                <div className="min-w-0 flex-1">
                                  <div className="truncate font-medium text-slate-800 dark:text-slate-200">
                                    {ind.name}
                                  </div>
                                  <div className="text-[10px] text-slate-500 dark:text-slate-400">
                                    {ind.overlay ? 'Overlay' : 'Lower Pane'}
                                    {plotsOn ? ' · Lines' : ''}
                                    {signalsOn ? (labelsOn ? ' · Signals' : ' · Arrows') : ''}
                                    {confOn && showSignalConfidence ? ' · %' : ''}
                                    {tpSlOn ? ' · TP/SL' : ''}
                                  </div>
                                </div>
                                <div className="flex items-center gap-0.5 shrink-0">
                                  <button
                                    type="button"
                                    onClick={() => handleToggleIndicatorPlots(ind.id)}
                                    title={plotsOn ? 'Ẩn đường vẽ' : 'Hiện đường vẽ'}
                                    className={`rounded p-1 transition-colors ${
                                      isVis && plotsOn
                                        ? 'bg-sky-500/15 text-sky-600 dark:text-sky-400'
                                        : 'text-slate-400 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-500 dark:hover:bg-[#1E2638] dark:hover:text-slate-100'
                                    }`}
                                  >
                                    <Activity className="h-3.5 w-3.5" />
                                  </button>
                                  <button
                                    type="button"
                                    onClick={() => handleToggleIndicatorSignals(ind.id)}
                                    title={signalsOn ? 'Ẩn mũi tên tín hiệu' : 'Hiện mũi tên tín hiệu'}
                                    className={`rounded p-1 transition-colors ${
                                      isVis && signalsOn
                                        ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-400'
                                        : 'text-slate-400 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-500 dark:hover:bg-[#1E2638] dark:hover:text-slate-100'
                                    }`}
                                  >
                                    <Zap className="h-3.5 w-3.5" />
                                  </button>
                                  <button
                                    type="button"
                                    onClick={() => handleToggleIndicatorSignalLabels(ind.id)}
                                    title={
                                      labelsOn
                                        ? 'Tắt nhãn chữ tín hiệu (chỉ hiện mũi tên ↑/↓)'
                                        : 'Bật nhãn chữ tên tín hiệu'
                                    }
                                    className={`rounded p-1 transition-colors ${
                                      isVis && signalsOn && labelsOn
                                        ? 'bg-violet-500/15 text-violet-600 dark:text-violet-400'
                                        : 'text-slate-400 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-500 dark:hover:bg-[#1E2638] dark:hover:text-slate-100'
                                    }`}
                                  >
                                    <Tag className="h-3.5 w-3.5" />
                                  </button>
                                  <button
                                    type="button"
                                    onClick={() => handleToggleIndicatorConfidence(ind.id)}
                                    title={
                                      confOn
                                        ? 'Ẩn tỉ lệ % chắc chắn trên tín hiệu'
                                        : 'Hiện tỉ lệ % chắc chắn trên tín hiệu'
                                    }
                                    className={`rounded p-1 transition-colors ${
                                      isVis && signalsOn && confOn && showSignalConfidence
                                        ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-400'
                                        : 'text-slate-400 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-500 dark:hover:bg-[#1E2638] dark:hover:text-slate-100'
                                    }`}
                                  >
                                    <Percent className="h-3.5 w-3.5" />
                                  </button>
                                  <button
                                    type="button"
                                    onClick={() => handleToggleIndicatorTpSl(ind.id)}
                                    title={tpSlOn ? 'Ẩn vùng TP/SL' : 'Hiện vùng TP/SL'}
                                    className={`rounded p-1 transition-colors ${
                                      isVis && signalsOn && tpSlOn && showSignalZones
                                        ? 'bg-[#E5A93B]/20 text-[#B87D14] dark:text-[#E5A93B]'
                                        : 'text-slate-400 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-500 dark:hover:bg-[#1E2638] dark:hover:text-slate-100'
                                    }`}
                                  >
                                    <Target className="h-3.5 w-3.5" />
                                  </button>
                                  <button
                                    type="button"
                                    onClick={() => handleToggleIndicatorVisibility(ind.id)}
                                    title={isVis ? 'Hide indicator' : 'Show indicator'}
                                    className="rounded p-1 text-slate-500 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-[#1E2638] dark:hover:text-slate-100"
                                  >
                                    {isVis ? (
                                      <Eye className="h-3.5 w-3.5" />
                                    ) : (
                                      <EyeOff className="h-3.5 w-3.5" />
                                    )}
                                  </button>
                                  <button
                                    type="button"
                                    onClick={() => setSettingsIndicatorId(ind.id)}
                                    title="Settings"
                                    className="rounded p-1 text-slate-500 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-[#1E2638] dark:hover:text-slate-100"
                                  >
                                    <Settings className="h-3.5 w-3.5" />
                                  </button>
                                  <button
                                    type="button"
                                    onClick={() => handleOpenInStudio(ind.id)}
                                    title="Edit Pine Source"
                                    className="rounded p-1 text-slate-500 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-[#1E2638] dark:hover:text-slate-100"
                                  >
                                    <Code2 className="h-3.5 w-3.5" />
                                  </button>
                                  <button
                                    type="button"
                                    onClick={() => handleToggleIndicator(ind.id)}
                                    title="Remove"
                                    className="rounded p-1 text-slate-500 hover:bg-red-500/15 hover:text-red-500 dark:text-slate-400"
                                  >
                                    <X className="h-3.5 w-3.5" />
                                  </button>
                                </div>
                              </div>
                            );
                          })}
                      </div>
                    )}
                  </div>
                </aside>
              )}
            </div>
          </div>
        )}

        {/* ================= DEDICATED TP/SL 1,000-ORDER PIP DASHBOARD ================= */}
        {activeTab === 'dashboard' && (
          <div className="px-3 py-3 md:px-0 md:py-2">
            <div className="rounded-lg border border-slate-200 bg-white p-4 md:p-6 dark:border-[#1E2638] dark:bg-[#111622]">
              <TpSlDashboardView
                instruments={instruments}
                symbol={symbol}
                interval={interval}
                onSymbolChange={setSymbol}
                onIntervalChange={setIntervalTf}
                indicators={indicators}
                indicatorSettings={indicatorSettings}
                selectedIndicatorId={backtestIndId}
                onSelectIndicatorId={setBacktestIndId}
                onInspectOrder={handleInspectTpSlOrder}
              />
            </div>
          </div>
        )}

        {/* ================= MOBILE DEDICATED MARKETS / WATCHLIST VIEW ================= */}
        {activeTab === 'markets' && (
          <div className="px-3 py-3">
            <div className="mb-3 flex items-center gap-1.5 overflow-x-auto text-xs">
              {(['all', 'metals', 'forex', 'crypto'] as const).map((cat) => (
                <button
                  key={cat}
                  type="button"
                  onClick={() => setWatchlistFilter(cat)}
                  className={`min-h-[38px] rounded-lg px-3.5 font-medium capitalize transition-colors ${
                    watchlistFilter === cat
                      ? 'bg-slate-900 text-white dark:bg-[#E5A93B] dark:text-slate-950'
                      : 'bg-white text-slate-600 border border-slate-200 dark:border-[#1E2638] dark:bg-[#111622] dark:text-slate-300'
                  }`}
                >
                  {cat}
                </button>
              ))}
            </div>

            <div className="divide-y divide-slate-100 overflow-hidden rounded-xl border border-slate-200 bg-white dark:divide-[#1E2638] dark:border-[#1E2638] dark:bg-[#111622]">
              {filteredWatchlist.map((inst) => {
                const q = quotesMap[inst.symbol];
                const pct = q?.changePct ?? 0;
                const isSelected = inst.symbol === symbol;
                return (
                  <button
                    key={inst.symbol}
                    type="button"
                    onClick={() => {
                      setSymbol(inst.symbol);
                      setActiveTab('terminal');
                    }}
                    className={`flex min-h-[60px] w-full items-center justify-between px-4 py-3 text-left active:bg-slate-100 dark:active:bg-[#161C2C] ${
                      isSelected ? 'bg-amber-50/50 dark:bg-[#161C2C]' : ''
                    }`}
                  >
                    <div>
                      <div className="font-display text-sm font-bold text-slate-900 dark:text-slate-100">
                        {inst.displayName}
                      </div>
                      <div className="text-xs text-slate-500 dark:text-slate-400">
                        {inst.description}
                        {q ? ` · Spread ${q.spread}p` : ''}
                      </div>
                    </div>
                    <div className="text-right font-mono tabular-nums">
                      <div className="text-sm font-bold text-slate-900 dark:text-slate-100">
                        {q ? q.price.toFixed(inst.decimals) : '—'}
                      </div>
                      <div
                        className={`text-xs font-semibold ${
                          !q
                            ? 'text-slate-400'
                            : pct >= 0
                              ? 'text-emerald-600 dark:text-emerald-400'
                              : 'text-red-600 dark:text-red-400'
                        }`}
                      >
                        {q ? `${pct >= 0 ? '+' : ''}${pct.toFixed(2)}%` : 'Loading'}
                      </div>
                    </div>
                  </button>
                );
              })}
            </div>
          </div>
        )}

        {/* ================= PINE STUDIO VIEW ================= */}
        {activeTab === 'studio' && (
          <div className="px-3 py-3 md:px-0 md:py-2">
            <PineStudioView
              indicators={indicators}
              selectedId={studioIndicatorId}
              onSelectIndicator={setStudioIndicatorId}
              onUpdateCode={handleUpdateIndicatorCode}
              onCreateCustomIndicator={handleCreateCustomIndicator}
              onResetCode={handleResetIndicatorCode}
              engine={engine}
              onEngineChange={setEngine}
              bars={bars}
              symbol={activeInstrument.displayName}
              interval={interval}
              decimals={activeInstrument.decimals}
              studioRun={studioRun}
              isDark={isDark}
              onAddToMainChart={(id) => {
                setEnabledIds((prev) => (prev.includes(id) ? prev : [...prev, id]));
                setActiveTab('terminal');
              }}
              enabledIndicatorIds={enabledIds}
            />
          </div>
        )}

        {/* ================= ALPHA INDICATORS HUB ================= */}
        {activeTab === 'indicators' && (
          <div className="px-3 py-3 md:px-0 md:py-2">
            <IndicatorsHubView
              indicators={indicators}
              enabledIds={enabledIds}
              onToggleIndicator={handleToggleIndicator}
              onOpenInStudio={handleOpenInStudio}
              onOpenKnowledgeFile={handleOpenKnowledgeFile}
              bars={bars}
              symbol={activeInstrument.displayName}
              interval={interval}
              engine={engine}
            />
          </div>
        )}

        {/* ================= KNOWLEDGE CODEX VIEW ================= */}
        {activeTab === 'codex' && (
          <div className="px-3 py-3 md:px-0 md:py-2">
            <KnowledgeCodexView
              initialFilename={pendingKnowledgeFile}
              onClearInitialFilename={() => setPendingKnowledgeFile(null)}
              onLoadIndicatorOnChart={handleLoadIndicatorFromCodex}
            />
          </div>
        )}
      </main>

      {/* Mobile Fixed Bottom Navigation Bar (Thumb-Zone Ergonomics, h-14) */}
      <nav
        aria-label="Mobile Navigation"
        className="fixed inset-x-0 bottom-0 z-40 grid h-14 grid-cols-5 border-t border-slate-200 bg-white/95 backdrop-blur-md md:hidden dark:border-[#1E2638] dark:bg-[#0B0E14]/95"
      >
        {(
          [
            { id: 'terminal', label: 'Chart', Icon: CandlestickChart },
            { id: 'dashboard', label: 'TP/SL', Icon: Target },
            { id: 'markets', label: 'Markets', Icon: BarChart3 },
            { id: 'studio', label: 'Studio', Icon: Terminal },
            { id: 'codex', label: 'Codex', Icon: BookOpen },
          ] as const
        ).map(({ id, label, Icon }) => {
          const active = activeTab === id;
          return (
            <button
              key={id}
              type="button"
              onClick={() => setActiveTab(id)}
              className={`flex flex-col items-center justify-center gap-0.5 transition-colors ${
                active
                  ? 'text-[#B87D14] dark:text-[#E5A93B]'
                  : 'text-slate-500 dark:text-slate-400'
              }`}
            >
              <Icon className="h-5 w-5" />
              <span className="text-[10px] font-medium tracking-tight">{label}</span>
            </button>
          );
        })}
      </nav>

      {/* TradingView-style Modals & Mobile Bottom Sheets */}
      {showSymbolModal && (
        <SymbolSearchModal
          instruments={instruments}
          quotesMap={quotesMap}
          activeSymbol={symbol}
          onSelectSymbol={(sym) => {
            setSymbol(sym);
            setActiveTab('terminal');
          }}
          onClose={() => setShowSymbolModal(false)}
        />
      )}

      {showIndicatorsModal && (
        <IndicatorsCatalogModal
          indicators={indicators}
          enabledIds={enabledIds}
          onToggleIndicator={handleToggleIndicator}
          onOpenSettings={(id) => setSettingsIndicatorId(id)}
          onOpenInStudio={handleOpenInStudio}
          onClose={() => setShowIndicatorsModal(false)}
        />
      )}

      {settingsIndicator && (
        <IndicatorSettingsModal
          indicator={settingsIndicator}
          settings={
            indicatorSettings[settingsIndicator.id] ||
            buildDefaultIndicatorSettings(
              settingsIndicator.code,
              settingsIndicator.defaultRiskReward,
              settingsIndicator.defaultAtrStopMult
            )
          }
          onChange={(next) => handleUpdateIndicatorSettings(settingsIndicator.id, next)}
          onResetDefaults={() => handleResetIndicatorSettings(settingsIndicator.id)}
          onClose={() => setSettingsIndicatorId(null)}
        />
      )}
    </div>
  );
}
