import { useEffect, useRef, useState } from 'react';
import {
  AreaSeries,
  CandlestickSeries,
  ColorType,
  CrosshairMode,
  HistogramSeries,
  LineSeries,
  LineStyle,
  LineType,
  PriceScaleMode,
  createChart,
  createSeriesMarkers,
  type IChartApi,
  type IPriceLine,
  type ISeriesApi,
  type ISeriesMarkersPluginApi,
  type SeriesMarker,
  type SeriesType,
  type Time,
  type UTCTimestamp,
} from 'lightweight-charts';
import {
  Eye,
  EyeOff,
  Settings,
  Code2,
  X,
  ChevronDown,
  ChevronUp,
  ChevronsRight,
  Loader2,
  Activity,
  Zap,
  Tag,
  Target,
  Percent,
} from 'lucide-react';
import {
  computeHeikinAshi,
  type IndicatorSettingsState,
} from '../engine/pineParams';
import {
  SignalTradeZonesPrimitive,
  getSignalKey,
} from './SignalTradeZonesPrimitive';
import type {
  BacktestTrade,
  CandleBar,
  ChartStyleMode,
  CompiledIndicatorRun,
  HorizontalDrawing,
  SignalEvent,
} from '../types/trading';

interface LightweightChartCanvasProps {
  bars: CandleBar[];
  runs: CompiledIndicatorRun[];
  indicatorSettings?: Record<string, IndicatorSettingsState>;
  decimals: number;
  symbol: string;
  interval: string;
  isDark: boolean;
  height?: number;
  chartStyle?: ChartStyleMode;
  logScale?: boolean;
  fitSignal?: number;
  drawingMode?: 'none' | 'hline';
  drawings?: HorizontalDrawing[];
  onAddHorizontalLine?: (price: number) => void;
  onToggleVisibility?: (indicatorId: string) => void;
  onTogglePlots?: (indicatorId: string) => void;
  onToggleSignals?: (indicatorId: string) => void;
  onToggleSignalLabels?: (indicatorId: string) => void;
  onToggleConfidence?: (indicatorId: string) => void;
  onToggleTpSl?: (indicatorId: string) => void;
  onOpenSettings?: (indicatorId: string) => void;
  onOpenSource?: (indicatorId: string) => void;
  onRemoveIndicator?: (indicatorId: string) => void;
  interactiveLegend?: boolean;
  // Deep history lazy scroll-back
  hasMoreHistory?: boolean;
  loadingMoreHistory?: boolean;
  onLoadMoreHistory?: () => void;
  // Backtest overlay & trade / signal focus
  showBacktestOnChart?: boolean;
  backtestTrades?: BacktestTrade[];
  selectedTrade?: BacktestTrade | null;
  selectedSignal?: SignalEvent | null;
  onSelectSignal?: (sig: SignalEvent) => void;
  showSignalZones?: boolean;
  showSignalConfidence?: boolean;
  focusRequest?: { time: number; seq: number } | null;
  // Bar Replay cut-point selection
  replaySelectingCut?: boolean;
  isReplayActive?: boolean;
  onSelectReplayBar?: (barIndex: number) => void;
  // Vertical drag-to-resize support
  resizable?: boolean;
  minHeight?: number;
  maxHeight?: number;
  onHeightChange?: (newHeight: number) => void;
  onResetHeight?: () => void;
}

interface HoverOhlc {
  time: number;
  open: number;
  high: number;
  low: number;
  close: number;
  volume: number;
  changePct: number;
}

interface ManagedIndicatorSeries {
  series: ISeriesApi<SeriesType>;
  kind: 'line' | 'histogram';
  paneIdx: number;
  markersPlugin?: ISeriesMarkersPluginApi<Time>;
  priceLines: IPriceLine[];
}

interface BarsMeta {
  initialized: boolean;
  symbol: string;
  interval: string;
  chartStyle: ChartStyleMode;
  firstTime: number;
  lastTime: number;
  length: number;
  hadBarColors: boolean;
  firstSig: string;
  secondLastSig: string;
}

function barSignature(b: CandleBar | undefined): string {
  if (!b) return '';
  return `${b.time}|${b.open}|${b.high}|${b.low}|${b.close}`;
}

function formatPrice(value: number, decimals: number): string {
  return value.toLocaleString('en-US', {
    minimumFractionDigits: decimals,
    maximumFractionDigits: decimals,
  });
}

function resolvePlotLineType(style: string): LineType {
  if (style === 'stepline' || style === 'stepline_diamond') {
    return LineType.WithSteps;
  }
  return LineType.Curved;
}

function mapHlineStyle(style: string): LineStyle {
  if (style === 'dashed') return LineStyle.Dashed;
  if (style === 'solid') return LineStyle.Solid;
  return LineStyle.Dotted;
}

function clampLineWidth(w: number): 1 | 2 | 3 | 4 {
  if (w <= 1) return 1;
  if (w === 2) return 2;
  if (w === 3) return 3;
  return 4;
}

function buildBarColorMap(
  runs: CompiledIndicatorRun[],
  indicatorSettings: Record<string, IndicatorSettingsState>,
  length: number
): Array<string | null> | null {
  let colors: Array<string | null> | null = null;
  for (const run of runs) {
    if (!run.ok || run.engine !== 'resin' || !run.resinViz) continue;
    const st = indicatorSettings[run.indicatorId];
    if (st && (!st.visible || !st.showPlots)) continue;
    // eslint-disable-next-line @typescript-eslint/no-explicit-any
    const bcList = (run.resinViz as any).barcolors;
    if (!Array.isArray(bcList) || bcList.length === 0) continue;
    for (const bc of bcList) {
      const arr = Array.isArray(bc?.colors) ? bc.colors : Array.isArray(bc) ? bc : null;
      if (!arr) continue;
      if (!colors) colors = new Array<string | null>(length).fill(null);
      for (let i = 0; i < length && i < arr.length; i++) {
        if (typeof arr[i] === 'string' && arr[i]) {
          colors[i] = arr[i];
        }
      }
    }
  }
  return colors;
}

export default function LightweightChartCanvas({
  bars,
  runs,
  indicatorSettings = {},
  decimals,
  symbol,
  interval,
  isDark,
  height = 540,
  chartStyle = 'candles',
  logScale = false,
  fitSignal = 0,
  drawingMode = 'none',
  drawings = [],
  onAddHorizontalLine,
  onToggleVisibility,
  onTogglePlots,
  onToggleSignals,
  onToggleSignalLabels,
  onToggleConfidence,
  onToggleTpSl,
  onOpenSettings,
  onOpenSource,
  onRemoveIndicator,
  interactiveLegend = true,
  hasMoreHistory = false,
  loadingMoreHistory = false,
  onLoadMoreHistory,
  showBacktestOnChart = false,
  backtestTrades = [],
  selectedTrade = null,
  selectedSignal = null,
  onSelectSignal,
  showSignalZones = true,
  showSignalConfidence = true,
  focusRequest = null,
  replaySelectingCut = false,
  isReplayActive = false,
  onSelectReplayBar,
  resizable = false,
  minHeight = 340,
  maxHeight = 1200,
  onHeightChange,
  onResetHeight,
}: LightweightChartCanvasProps) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const chartRef = useRef<IChartApi | null>(null);
  const mainSeriesRef = useRef<ISeriesApi<SeriesType> | null>(null);
  const volSeriesRef = useRef<ISeriesApi<SeriesType> | null>(null);
  const mainMarkersRef = useRef<ISeriesMarkersPluginApi<Time> | null>(null);
  const signalZonesPrimitiveRef = useRef<SignalTradeZonesPrimitive | null>(null);
  const indicatorHandlesRef = useRef<Map<string, ManagedIndicatorSeries>>(new Map());
  const drawingLinesRef = useRef<IPriceLine[]>([]);
  const tradeLinesRef = useRef<IPriceLine[]>([]);

  // Mutable refs for event listeners (so chart NEVER tears down on state changes)
  const barsRef = useRef<CandleBar[]>([]);
  const displayBarMapRef = useRef<Map<number, CandleBar>>(new Map());
  const drawingModeRef = useRef(drawingMode);
  const onAddHorizontalLineRef = useRef(onAddHorizontalLine);
  const replaySelectingCutRef = useRef(replaySelectingCut);
  const onSelectReplayBarRef = useRef(onSelectReplayBar);
  const hasMoreHistoryRef = useRef(hasMoreHistory);
  const loadingMoreHistoryRef = useRef(loadingMoreHistory);
  const onLoadMoreHistoryRef = useRef(onLoadMoreHistory);
  const onSelectSignalRef = useRef(onSelectSignal);
  const visibleSignalsRef = useRef<SignalEvent[]>([]);
  const lastLoadTriggerRef = useRef<number>(0);
  const suppressRangeEventRef = useRef<boolean>(false);

  const prevBarsMetaRef = useRef<BarsMeta>({
    initialized: false,
    symbol: '',
    interval: '',
    chartStyle: 'candles',
    firstTime: 0,
    lastTime: 0,
    length: 0,
    hadBarColors: false,
    firstSig: '',
    secondLastSig: '',
  });

  const [hoverOhlc, setHoverOhlc] = useState<HoverOhlc | null>(null);
  const [scrolledLeft, setScrolledLeft] = useState<boolean>(false);
  const [legendExpanded, setLegendExpanded] = useState<boolean>(() =>
    typeof window !== 'undefined' ? window.innerWidth >= 768 : true
  );
  const [isMobileWidth, setIsMobileWidth] = useState<boolean>(() =>
    typeof window !== 'undefined' ? window.innerWidth < 640 : false
  );

  // Sync callback/mode refs immediately
  drawingModeRef.current = drawingMode;
  onAddHorizontalLineRef.current = onAddHorizontalLine;
  replaySelectingCutRef.current = replaySelectingCut;
  onSelectReplayBarRef.current = onSelectReplayBar;
  hasMoreHistoryRef.current = hasMoreHistory;
  loadingMoreHistoryRef.current = loadingMoreHistory;
  onLoadMoreHistoryRef.current = onLoadMoreHistory;
  onSelectSignalRef.current = onSelectSignal;

  useEffect(() => {
    const onResize = () => setIsMobileWidth(window.innerWidth < 640);
    window.addEventListener('resize', onResize);
    return () => window.removeEventListener('resize', onResize);
  }, []);

  const [isDraggingHeight, setIsDraggingHeight] = useState<boolean>(false);
  const [internalHeight, setInternalHeight] = useState<number>(height);

  useEffect(() => {
    setInternalHeight(height);
  }, [height]);

  const effectiveHeight = onHeightChange ? height : internalHeight;

  const visibleLowerPanes = runs.filter((r) => {
    if (!r.ok || r.overlay) return false;
    const st = indicatorSettings[r.indicatorId];
    return st ? st.visible && st.showPlots : true;
  }).length;

  const baseHeight = resizable
    ? effectiveHeight
    : isMobileWidth
      ? Math.min(effectiveHeight, 420)
      : effectiveHeight;
  const subPaneHeight = isMobileWidth ? 120 : 145;
  const computedHeight = baseHeight + Math.min(visibleLowerPanes, 4) * subPaneHeight;

  const handleResizePointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    if (!resizable) return;
    e.preventDefault();
    const startY = e.clientY;
    const startH = baseHeight;
    setIsDraggingHeight(true);

    const prevCursor = document.body.style.cursor;
    const prevUserSelect = document.body.style.userSelect;
    document.body.style.cursor = 'ns-resize';
    document.body.style.userSelect = 'none';

    const onMove = (ev: PointerEvent) => {
      const nextH = Math.round(
        Math.max(minHeight, Math.min(maxHeight, startH + (ev.clientY - startY)))
      );
      if (onHeightChange) {
        onHeightChange(nextH);
      } else {
        setInternalHeight(nextH);
      }
    };

    const onUp = () => {
      setIsDraggingHeight(false);
      document.body.style.cursor = prevCursor;
      document.body.style.userSelect = prevUserSelect;
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
      window.removeEventListener('pointercancel', onUp);
    };

    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);
    window.addEventListener('pointercancel', onUp);
  };

  // -------------------------------------------------------------------------
  // EFFECT 1: Chart Instance Lifecycle (ONLY recreates on Theme / Mobile / Chart Style)
  // -------------------------------------------------------------------------
  useEffect(() => {
    const el = containerRef.current;
    if (!el) return;

    const bgColor = isDark ? '#0B0E14' : '#FFFFFF';
    const textColor = isDark ? '#94A3B8' : '#475569';
    const gridColor = isDark ? 'rgba(30, 38, 56, 0.48)' : 'rgba(226, 232, 240, 0.8)';
    const borderColor = isDark ? '#1E2638' : '#E2E8F0';

    const chart = createChart(el, {
      width: el.clientWidth || 640,
      height: computedHeight,
      layout: {
        background: { type: ColorType.Solid, color: bgColor },
        textColor,
        fontFamily: '"JetBrains Mono", monospace',
        fontSize: isMobileWidth ? 10 : 11,
        panes: {
          separatorColor: borderColor,
          separatorHoverColor: '#E5A93B',
          enableResize: true,
        },
      },
      grid: {
        vertLines: { color: gridColor },
        horzLines: { color: gridColor },
      },
      crosshair: {
        mode: CrosshairMode.Normal,
        vertLine: {
          color: isDark ? 'rgba(229, 169, 59, 0.45)' : 'rgba(15, 23, 42, 0.35)',
          labelBackgroundColor: isDark ? '#1E2638' : '#0F172A',
        },
        horzLine: {
          color: isDark ? 'rgba(229, 169, 59, 0.45)' : 'rgba(15, 23, 42, 0.35)',
          labelBackgroundColor: isDark ? '#1E2638' : '#0F172A',
        },
      },
      rightPriceScale: {
        borderColor,
        mode: logScale ? PriceScaleMode.Logarithmic : PriceScaleMode.Normal,
        scaleMargins: { top: 0.08, bottom: 0.16 },
        minimumWidth: isMobileWidth ? 60 : 74,
      },
      timeScale: {
        borderColor,
        timeVisible: true,
        secondsVisible: false,
        rightOffset: isMobileWidth ? 5 : 10,
        barSpacing: isMobileWidth ? 9 : 8,
        shiftVisibleRangeOnNewBar: false,
      },
      handleScroll: {
        mouseWheel: true,
        pressedMouseMove: true,
        horzTouchDrag: true,
        vertTouchDrag: false,
      },
      handleScale: {
        axisPressedMouseMove: true,
        mouseWheel: true,
        pinch: true,
      },
    });

    const priceFormat = {
      type: 'price' as const,
      precision: decimals,
      minMove: Math.pow(10, -decimals),
    };

    let mainSeries: ISeriesApi<SeriesType>;
    if (chartStyle === 'line') {
      mainSeries = chart.addSeries(
        LineSeries,
        {
          color: '#E5A93B',
          lineWidth: 2,
          lineType: LineType.Curved,
          priceFormat,
          lastValueVisible: true,
          priceLineVisible: true,
        },
        0
      );
    } else if (chartStyle === 'area') {
      mainSeries = chart.addSeries(
        AreaSeries,
        {
          lineColor: '#E5A93B',
          topColor: 'rgba(229, 169, 59, 0.24)',
          bottomColor: 'rgba(229, 169, 59, 0.0)',
          lineWidth: 2,
          lineType: LineType.Curved,
          priceFormat,
          lastValueVisible: true,
          priceLineVisible: true,
        },
        0
      );
    } else {
      const isHollow = chartStyle === 'hollow';
      mainSeries = chart.addSeries(
        CandlestickSeries,
        {
          upColor: isHollow ? 'transparent' : '#089981',
          downColor: '#F23645',
          borderVisible: isHollow,
          borderUpColor: '#089981',
          borderDownColor: '#F23645',
          wickUpColor: '#089981',
          wickDownColor: '#F23645',
          priceFormat,
          lastValueVisible: true,
          priceLineVisible: true,
        },
        0
      );
    }

    const volSeries = chart.addSeries(
      HistogramSeries,
      {
        priceFormat: { type: 'volume' },
        priceScaleId: 'volume',
        lastValueVisible: false,
        priceLineVisible: false,
      },
      0
    );
    chart.priceScale('volume', 0).applyOptions({
      scaleMargins: { top: 0.87, bottom: 0.0 },
    });

    const mainMarkers = createSeriesMarkers(mainSeries, []);
    const signalZonesPrimitive = new SignalTradeZonesPrimitive();
    mainSeries.attachPrimitive(signalZonesPrimitive);

    chartRef.current = chart;
    mainSeriesRef.current = mainSeries;
    volSeriesRef.current = volSeries;
    mainMarkersRef.current = mainMarkers;
    signalZonesPrimitiveRef.current = signalZonesPrimitive;
    indicatorHandlesRef.current = new Map();
    drawingLinesRef.current = [];
    tradeLinesRef.current = [];
    prevBarsMetaRef.current = {
      initialized: false,
      symbol: '',
      interval: '',
      chartStyle,
      firstTime: 0,
      lastTime: 0,
      length: 0,
      hadBarColors: false,
      firstSig: '',
      secondLastSig: '',
    };

    // Click handler: Bar Replay cut-point OR Horizontal SNR Drawing
    chart.subscribeClick((param) => {
      if (replaySelectingCutRef.current && onSelectReplayBarRef.current) {
        const list = barsRef.current;
        if (list.length > 10 && param.time !== undefined) {
          const clickedTime = Number(param.time);
          let idx = list.findIndex((b) => b.time === clickedTime);
          if (idx === -1 && param.logical !== undefined) {
            idx = Math.max(15, Math.min(list.length - 2, Math.round(Number(param.logical))));
          }
          if (idx >= 15 && idx < list.length) {
            onSelectReplayBarRef.current(idx);
            return;
          }
        }
      }

      if (drawingModeRef.current === 'hline' && onAddHorizontalLineRef.current && param.point) {
        const price = mainSeries.coordinateToPrice(param.point.y);
        if (typeof price === 'number' && Number.isFinite(price)) {
          onAddHorizontalLineRef.current(price);
        }
        return;
      }

      // Click directly on or near a signal's zone/candle to inspect its Entry/SL/TP
      if (onSelectSignalRef.current && typeof param.time === 'number' && visibleSignalsRef.current.length > 0) {
        const t = param.time;
        const sigs = visibleSignalsRef.current;
        // Prefer exact zone hit [sig.time, sig.resolvedTime], choosing the nearest entry
        let best: SignalEvent | null = null;
        let bestDist = Infinity;
        for (const s of sigs) {
          const endT = s.resolvedTime ?? s.time;
          if (t >= s.time && t <= endT) {
            const d = Math.abs(t - s.time);
            if (d < bestDist) {
              bestDist = d;
              best = s;
            }
          }
        }
        if (best) {
          onSelectSignalRef.current(best);
        }
      }
    });

    // Crosshair hover OHLCV readout
    chart.subscribeCrosshairMove((param) => {
      if (!param.time || typeof param.time !== 'number') {
        setHoverOhlc(null);
        return;
      }
      const b = displayBarMapRef.current.get(param.time);
      if (b) {
        const chg = b.open > 0 ? ((b.close - b.open) / b.open) * 100 : 0;
        setHoverOhlc({
          time: b.time,
          open: b.open,
          high: b.high,
          low: b.low,
          close: b.close,
          volume: b.volume,
          changePct: chg,
        });
      }
    });

    // Visible range listener: Infinite Scroll-Back Lazy History Loader + "Jump to Live" cue
    chart.timeScale().subscribeVisibleLogicalRangeChange((range) => {
      if (!range || suppressRangeEventRef.current) return;
      const total = barsRef.current.length;
      if (total === 0) return;

      const awayFromRight = total - range.to > 30;
      setScrolledLeft((prev) => (prev === awayFromRight ? prev : awayFromRight));

      // Trigger deep historical load smoothly when user pans within 80 bars of left edge
      if (
        range.from < 80 &&
        hasMoreHistoryRef.current &&
        !loadingMoreHistoryRef.current &&
        onLoadMoreHistoryRef.current
      ) {
        const now = Date.now();
        if (now - lastLoadTriggerRef.current > 350) {
          lastLoadTriggerRef.current = now;
          onLoadMoreHistoryRef.current();
        }
      }
    });

    const resizeObserver = new ResizeObserver((entries) => {
      for (const entry of entries) {
        const { width } = entry.contentRect;
        if (width > 0) {
          chart.applyOptions({ width });
        }
      }
    });
    resizeObserver.observe(el);

    return () => {
      resizeObserver.disconnect();
      chart.remove();
      chartRef.current = null;
      mainSeriesRef.current = null;
      volSeriesRef.current = null;
      mainMarkersRef.current = null;
      signalZonesPrimitiveRef.current = null;
      indicatorHandlesRef.current.clear();
      drawingLinesRef.current = [];
      tradeLinesRef.current = [];
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [isDark, isMobileWidth, chartStyle]);

  // -------------------------------------------------------------------------
  // EFFECT 2: Dynamic Chart Options Sync (Height / Log Scale / Price Precision)
  // -------------------------------------------------------------------------
  useEffect(() => {
    const chart = chartRef.current;
    const mainSeries = mainSeriesRef.current;
    if (!chart || !mainSeries) return;

    chart.applyOptions({
      height: computedHeight,
      rightPriceScale: {
        mode: logScale ? PriceScaleMode.Logarithmic : PriceScaleMode.Normal,
      },
    });
    mainSeries.applyOptions({
      priceFormat: {
        type: 'price',
        precision: decimals,
        minMove: Math.pow(10, -decimals),
      },
    });
  }, [computedHeight, logScale, decimals]);

  // -------------------------------------------------------------------------
  // EFFECT 3: Incremental OHLCV Data Sync (Zero-Reload, Zero-Snap-Back!)
  // -------------------------------------------------------------------------
  useEffect(() => {
    const chart = chartRef.current;
    const mainSeries = mainSeriesRef.current;
    const volSeries = volSeriesRef.current;
    if (!chart || !mainSeries || !volSeries || bars.length === 0) return;

    const displayBars = chartStyle === 'heikin_ashi' ? computeHeikinAshi(bars) : bars;
    const barColors =
      chartStyle === 'line' || chartStyle === 'area'
        ? null
        : buildBarColorMap(runs, indicatorSettings, displayBars.length);
    const hasBarColors = Boolean(barColors);

    barsRef.current = bars;
    displayBarMapRef.current = new Map(displayBars.map((b) => [b.time, b]));

    const firstTime = bars[0].time;
    const lastTime = bars[bars.length - 1].time;
    const firstSig = barSignature(displayBars[0]);
    const secondLastSig = barSignature(displayBars[displayBars.length - 2]);
    const prev = prevBarsMetaRef.current;

    const isSameFeed =
      prev.initialized &&
      prev.symbol === symbol &&
      prev.interval === interval &&
      prev.chartStyle === chartStyle;

    const isLineOrArea = chartStyle === 'line' || chartStyle === 'area';

    const toMainPoint = (b: CandleBar, idx: number) => {
      if (isLineOrArea) {
        return { time: b.time as UTCTimestamp, value: b.close };
      }
      const safeHigh = Math.max(b.open, b.high, b.low, b.close);
      const safeLow = Math.min(b.open, b.high, b.low, b.close);
      const overrideCol = barColors ? barColors[idx] : null;
      return {
        time: b.time as UTCTimestamp,
        open: b.open,
        high: safeHigh,
        low: safeLow,
        close: b.close,
        ...(overrideCol
          ? {
              color: chartStyle === 'hollow' ? 'transparent' : overrideCol,
              wickColor: overrideCol,
              borderColor: overrideCol,
            }
          : {}),
      };
    };

    const toVolPoint = (b: CandleBar) => ({
      time: b.time as UTCTimestamp,
      value: b.volume,
      color:
        b.close >= b.open
          ? isDark
            ? 'rgba(8, 153, 129, 0.22)'
            : 'rgba(8, 153, 129, 0.24)'
          : isDark
            ? 'rgba(242, 54, 69, 0.22)'
            : 'rgba(242, 54, 69, 0.24)',
    });

    const saveMeta = () => {
      prevBarsMetaRef.current = {
        initialized: true,
        symbol,
        interval,
        chartStyle,
        firstTime,
        lastTime,
        length: bars.length,
        hadBarColors: hasBarColors,
        firstSig,
        secondLastSig,
      };
    };

    // CASE 1: Live tick update on ONLY the exact same rightmost candle -> O(1) series.update()!
    // Must verify prior bars did not change (e.g. from tail correction or ratio realignment)
    if (
      isSameFeed &&
      firstTime === prev.firstTime &&
      lastTime === prev.lastTime &&
      bars.length === prev.length &&
      hasBarColors === prev.hadBarColors &&
      firstSig === prev.firstSig &&
      secondLastSig === prev.secondLastSig
    ) {
      const lastIdx = displayBars.length - 1;
      try {
        mainSeries.update(toMainPoint(displayBars[lastIdx], lastIdx));
        volSeries.update(toVolPoint(bars[lastIdx]));
        return;
      } catch {
        // Fall through to full viewport-preserving setData if incremental update fails
      }
    }

    // CASE 2: Small live append (1–3 new candles formed on right edge, monotonic anchor, prior bars intact)
    const prevSecondLastMatches =
      prev.length >= 2 && barSignature(displayBars[prev.length - 2]) === prev.secondLastSig;
    const prevAnchorTimeMatches =
      prev.length >= 1 && displayBars[prev.length - 1]?.time === prev.lastTime;

    if (
      isSameFeed &&
      firstTime === prev.firstTime &&
      bars.length > prev.length &&
      bars.length - prev.length <= 3 &&
      hasBarColors === prev.hadBarColors &&
      firstSig === prev.firstSig &&
      prevAnchorTimeMatches &&
      (prev.length < 2 || prevSecondLastMatches)
    ) {
      const prevRange = chart.timeScale().getVisibleLogicalRange();
      const wasAtRightEdge = prevRange ? prevRange.to >= prev.length - 4 : true;
      const startIdx = Math.max(0, prev.length - 1);
      try {
        for (let i = startIdx; i < displayBars.length; i++) {
          mainSeries.update(toMainPoint(displayBars[i], i));
          volSeries.update(toVolPoint(bars[i]));
        }
        if (prevRange) {
          const delta = bars.length - prev.length;
          suppressRangeEventRef.current = true;
          if (wasAtRightEdge) {
            chart.timeScale().setVisibleLogicalRange({
              from: prevRange.from + delta,
              to: prevRange.to + delta,
            });
          } else {
            chart.timeScale().setVisibleLogicalRange(prevRange);
          }
          queueMicrotask(() => {
            suppressRangeEventRef.current = false;
          });
        }
        saveMeta();
        return;
      } catch {
        // Fall through to full viewport-preserving setData if incremental update throws
      }
    }

    // CASE 3: Historical bars prepended on the left (Infinite scroll-back!) -> ZERO pixel jump!
    if (isSameFeed && firstTime < prev.firstTime) {
      const prevRange = chart.timeScale().getVisibleLogicalRange();
      let prependedCount = 0;
      for (let i = 0; i < bars.length; i++) {
        if (bars[i].time >= prev.firstTime) {
          prependedCount = i;
          break;
        }
      }

      suppressRangeEventRef.current = true;
      mainSeries.setData(displayBars.map((b, i) => toMainPoint(b, i)));
      volSeries.setData(bars.map(toVolPoint));

      if (prevRange && prependedCount > 0) {
        chart.timeScale().setVisibleLogicalRange({
          from: prevRange.from + prependedCount,
          to: prevRange.to + prependedCount,
        });
      }
      queueMicrotask(() => {
        suppressRangeEventRef.current = false;
      });

      saveMeta();
      return;
    }

    // CASE 4: Full dataset swap (new symbol, new timeframe, tail correction/recalibration, barcolor toggle, or Replay cut)
    const prevRange = isSameFeed ? chart.timeScale().getVisibleLogicalRange() : null;
    const isReplayCutShrink = isSameFeed && bars.length < prev.length && firstTime === prev.firstTime;

    suppressRangeEventRef.current = true;
    mainSeries.setData(displayBars.map((b, i) => toMainPoint(b, i)));
    volSeries.setData(bars.map(toVolPoint));

    if (isSameFeed && prevRange && !isReplayCutShrink) {
      // Preserve exact user zoom & scroll position across background refreshes / ratio recalibrations
      const delta = bars.length - prev.length;
      const wasAtRightEdge = prevRange.to >= prev.length - 4;
      if (delta > 0 && wasAtRightEdge) {
        chart.timeScale().setVisibleLogicalRange({
          from: prevRange.from + delta,
          to: prevRange.to + delta,
        });
      } else {
        chart.timeScale().setVisibleLogicalRange(prevRange);
      }
    } else {
      // Fresh symbol/TF or Replay cut -> crisp TradingView framing at rightmost bars
      const visibleBars = isMobileWidth ? Math.min(bars.length, 65) : Math.min(bars.length, 140);
      const rightPad = isMobileWidth ? 4 : 8;
      chart.timeScale().setVisibleLogicalRange({
        from: Math.max(0, bars.length - visibleBars),
        to: bars.length + rightPad,
      });
      setScrolledLeft(false);
    }

    queueMicrotask(() => {
      suppressRangeEventRef.current = false;
    });

    saveMeta();
  }, [bars, symbol, interval, chartStyle, isDark, isMobileWidth, runs, indicatorSettings]);

  // -------------------------------------------------------------------------
  // EFFECT 4: In-Place Indicator Series + Markers + Backtest Overlay Reconciliation
  // -------------------------------------------------------------------------
  useEffect(() => {
    const chart = chartRef.current;
    const mainSeries = mainSeriesRef.current;
    const mainMarkers = mainMarkersRef.current;
    if (!chart || !mainSeries || !mainMarkers || bars.length === 0) return;

    const existingMap = indicatorHandlesRef.current;
    const nextKeys = new Set<string>();
    const mainMarkerByTime = new Map<string, SeriesMarker<Time>>();
    const visibleSignalByKey = new Map<string, SignalEvent>();

    // Helper: reuse or create an indicator series in-place without touching timeScale!
    const getOrCreateSeries = (
      key: string,
      kind: 'line' | 'histogram',
      paneIdx: number,
      // eslint-disable-next-line @typescript-eslint/no-explicit-any
      options: any
    ): ManagedIndicatorSeries => {
      nextKeys.add(key);
      const existing = existingMap.get(key);
      if (existing && existing.kind === kind && existing.paneIdx === paneIdx) {
        existing.series.applyOptions(options);
        return existing;
      }
      if (existing) {
        try {
          chart.removeSeries(existing.series);
        } catch {
          // ignore if already removed
        }
        existingMap.delete(key);
      }

      const series: ISeriesApi<SeriesType> =
        kind === 'histogram'
          ? chart.addSeries(HistogramSeries, options, paneIdx)
          : chart.addSeries(LineSeries, options, paneIdx);

      const handle: ManagedIndicatorSeries = {
        series,
        kind,
        paneIdx,
        priceLines: [],
      };
      existingMap.set(key, handle);
      return handle;
    };

    let nextSubPane = 1;

    for (const run of runs) {
      if (!run.ok) continue;
      const indSettings = indicatorSettings[run.indicatorId];
      if (indSettings && !indSettings.visible) continue;

      const showPlots = indSettings ? indSettings.showPlots : true;
      const showSignals = indSettings ? indSettings.showSignals : true;
      const showLabels = indSettings ? indSettings.showSignalLabels !== false : true;
      const showConf =
        showSignalConfidence && (indSettings ? indSettings.showConfidence !== false : true);
      const showTpSl = indSettings ? indSettings.showTpSl !== false : true;

      const formatMarkerText = (sig: SignalEvent): string => {
        const pct = typeof sig.confidencePct === 'number' ? `${sig.confidencePct}%` : '';
        if (isMobileWidth) {
          const shortSide = sig.side === 'LONG' ? 'B' : 'S';
          if (showLabels && showConf && pct) return `${shortSide} ${pct}`;
          if (showLabels) return shortSide;
          if (showConf && pct) return pct;
          return '';
        }
        if (showLabels && showConf && pct) return `${sig.label} · ${pct}`;
        if (showLabels) return sig.label;
        if (showConf && pct) return pct;
        return '';
      };

      const resolveStyle = (title: string, defaultColor: string, defaultWidth: number) => {
        const ov = indSettings?.plotStyles?.[title];
        return {
          visible: ov ? ov.visible : true,
          color: ov ? ov.color : defaultColor,
          linewidth: clampLineWidth(ov ? ov.linewidth : defaultWidth),
        };
      };

      if (run.overlay) {
        // Pane 0 Overlays (only drawn when showPlots is ON)
        if (showPlots && run.engine === 'resin' && run.resinViz) {
          // eslint-disable-next-line @typescript-eslint/no-explicit-any
          const plots = (run.resinViz.plots || []) as any[];
          plots.forEach((p, idx) => {
            const title = String(p.title || `Series_${idx}`);
            const st = resolveStyle(title, p.color || '#38BDF8', Number(p.linewidth || 2));
            if (!st.visible) return;

            const style = String(p.style || 'line');
            const lineType = resolvePlotLineType(style);
            const key = `${run.indicatorId}::0::line::${idx}::${title}`;

            const handle = getOrCreateSeries(key, 'line', 0, {
              color: st.color,
              lineWidth: st.linewidth,
              lineType,
              lastValueVisible: false,
              priceLineVisible: false,
              crosshairMarkerVisible: true,
              crosshairMarkerRadius: 3,
            });

            const pts = [];
            for (let i = 0; i < bars.length; i++) {
              const v = p.values?.[i];
              if (typeof v === 'number' && Number.isFinite(v)) {
                const perBarColor =
                  !indSettings?.plotStyles?.[title] && Array.isArray(p.colors) && p.colors[i]
                    ? p.colors[i]
                    : st.color;
                pts.push({ time: bars[i].time as UTCTimestamp, value: v, color: perBarColor });
              }
            }
            handle.series.setData(pts);
          });
        } else if (showPlots && run.engine === 'pinets' && run.pineTsPlots) {
          run.pineTsPlots.forEach((p, idx) => {
            const st = resolveStyle(p.title, p.color, p.linewidth || 2);
            if (!st.visible) return;
            const lineType = resolvePlotLineType(p.style);
            const key = `${run.indicatorId}::0::ptline::${idx}::${p.title}`;

            const handle = getOrCreateSeries(key, 'line', 0, {
              color: st.color,
              lineWidth: st.linewidth,
              lineType,
              lastValueVisible: false,
              priceLineVisible: false,
              crosshairMarkerVisible: true,
              crosshairMarkerRadius: 3,
            });

            const pts = [];
            for (let i = 0; i < bars.length; i++) {
              const v = p.values[i];
              if (typeof v === 'number' && Number.isFinite(v)) {
                pts.push({ time: bars[i].time as UTCTimestamp, value: v });
              }
            }
            handle.series.setData(pts);
          });
        }

        // Collect indicator signal markers & structural Entry/SL/TP zones
        if (showSignals && !showBacktestOnChart) {
          for (const sig of run.signals) {
            const mKey = `${sig.time}:${sig.side}`;
            if (!mainMarkerByTime.has(mKey)) {
              mainMarkerByTime.set(mKey, {
                time: sig.time as UTCTimestamp,
                position: sig.side === 'LONG' ? 'belowBar' : 'aboveBar',
                color: sig.side === 'LONG' ? '#089981' : '#F23645',
                shape: sig.side === 'LONG' ? 'arrowUp' : 'arrowDown',
                text: formatMarkerText(sig),
              });
            }
            if (showTpSl && !visibleSignalByKey.has(mKey)) {
              visibleSignalByKey.set(mKey, sig);
            }
          }
        }
      } else if (!showPlots) {
        // When oscillator plots/pane are hidden, project its buy/sell signals cleanly onto main candles
        if (showSignals && !showBacktestOnChart) {
          for (const sig of run.signals) {
            const mKey = `${sig.time}:${sig.side}`;
            if (!mainMarkerByTime.has(mKey)) {
              mainMarkerByTime.set(mKey, {
                time: sig.time as UTCTimestamp,
                position: sig.side === 'LONG' ? 'belowBar' : 'aboveBar',
                color: sig.side === 'LONG' ? '#089981' : '#F23645',
                shape: sig.side === 'LONG' ? 'arrowUp' : 'arrowDown',
                text: formatMarkerText(sig),
              });
            }
            if (showTpSl && !visibleSignalByKey.has(mKey)) {
              visibleSignalByKey.set(mKey, sig);
            }
          }
        }
      } else {
        // Dedicated synchronized lower oscillator pane (only open when showPlots is ON)
        const paneIdx = nextSubPane++;
        let paneHostHandle: ManagedIndicatorSeries | null = null;

        if (run.engine === 'resin' && run.resinViz) {
          const viz = run.resinViz;
          // eslint-disable-next-line @typescript-eslint/no-explicit-any
          const plots = (viz.plots || []) as any[];
          plots.forEach((p, idx) => {
            const title = String(p.title || `Osc_${idx}`);
            const st = resolveStyle(title, p.color || '#38BDF8', Number(p.linewidth || 2));
            if (!st.visible) return;

            const style = String(p.style || 'line');
            const isHist = style === 'histogram' || style === 'columns';
            const key = `${run.indicatorId}::${paneIdx}::${isHist ? 'hist' : 'line'}::${idx}::${title}`;

            const handle = isHist
              ? getOrCreateSeries(key, 'histogram', paneIdx, {
                  color: st.color,
                  base: Number(p.histbase || 0),
                  priceLineVisible: false,
                  lastValueVisible: false,
                })
              : getOrCreateSeries(key, 'line', paneIdx, {
                  color: st.color,
                  lineWidth: st.linewidth,
                  lineType: resolvePlotLineType(style),
                  priceLineVisible: false,
                  lastValueVisible: !paneHostHandle,
                  crosshairMarkerRadius: 3,
                });

            const pts = [];
            for (let i = 0; i < bars.length; i++) {
              const v = p.values?.[i];
              if (typeof v === 'number' && Number.isFinite(v)) {
                const col =
                  !indSettings?.plotStyles?.[title] && Array.isArray(p.colors) && p.colors[i]
                    ? p.colors[i]
                    : st.color;
                pts.push({ time: bars[i].time as UTCTimestamp, value: v, color: col });
              }
            }
            handle.series.setData(pts);
            if (!paneHostHandle) paneHostHandle = handle;
          });

          // Reconcile horizontal guide lines cleanly on paneHostHandle
          if (paneHostHandle) {
            const host: ManagedIndicatorSeries = paneHostHandle;
            for (const pl of host.priceLines) {
              try {
                host.series.removePriceLine(pl);
              } catch {
                // ignore
              }
            }
            host.priceLines = [];
            // eslint-disable-next-line @typescript-eslint/no-explicit-any
            if (Array.isArray((viz as any).hlines)) {
              // eslint-disable-next-line @typescript-eslint/no-explicit-any
              for (const h of (viz as any).hlines) {
                if (typeof h.price === 'number' && Number.isFinite(h.price)) {
                  const pl = host.series.createPriceLine({
                    price: h.price,
                    color: h.color || '#475569',
                    lineWidth: 1,
                    lineStyle: mapHlineStyle(String(h.linestyle || 'dotted')),
                    axisLabelVisible: false,
                    title: '',
                  });
                  host.priceLines.push(pl);
                }
              }
            }
          }
        } else if (run.engine === 'pinets' && run.pineTsPlots) {
          run.pineTsPlots.forEach((p, idx) => {
            const st = resolveStyle(p.title, p.color, p.linewidth || 2);
            if (!st.visible) return;
            const isHist = p.style === 'histogram' || p.style === 'columns';
            const key = `${run.indicatorId}::${paneIdx}::pt${isHist ? 'hist' : 'line'}::${idx}::${p.title}`;

            const handle = isHist
              ? getOrCreateSeries(key, 'histogram', paneIdx, {
                  color: st.color,
                  base: 0,
                  priceLineVisible: false,
                  lastValueVisible: false,
                })
              : getOrCreateSeries(key, 'line', paneIdx, {
                  color: st.color,
                  lineWidth: st.linewidth,
                  lineType: resolvePlotLineType(p.style),
                  priceLineVisible: false,
                  lastValueVisible: !paneHostHandle,
                });

            const pts = [];
            for (let i = 0; i < bars.length; i++) {
              const v = p.values[i];
              if (typeof v === 'number' && Number.isFinite(v)) {
                pts.push({ time: bars[i].time as UTCTimestamp, value: v });
              }
            }
            handle.series.setData(pts);
            if (!paneHostHandle) paneHostHandle = handle;
          });
        }

        // Lower-pane oscillator signal markers
        if (paneHostHandle) {
          const host: ManagedIndicatorSeries = paneHostHandle;
          if (!host.markersPlugin) {
            host.markersPlugin = createSeriesMarkers(host.series, []);
          }
          if (showSignals && run.signals.length > 0) {
            const oscMarkers: SeriesMarker<Time>[] = run.signals.map((sig) => ({
              time: sig.time as UTCTimestamp,
              position: sig.side === 'LONG' ? 'belowBar' : 'aboveBar',
              color: sig.side === 'LONG' ? '#089981' : '#F23645',
              shape: sig.side === 'LONG' ? 'arrowUp' : 'arrowDown',
              text: isMobileWidth ? '' : formatMarkerText(sig),
            }));
            host.markersPlugin.setMarkers(oscMarkers);
          } else {
            host.markersPlugin.setMarkers([]);
          }
          // Also allow lower-pane indicator signals to show TP/SL zones on main candles when showTpSl is ON
          if (showSignals && showTpSl && !showBacktestOnChart) {
            for (const sig of run.signals) {
              const mKey = `${sig.time}:${sig.side}`;
              if (!visibleSignalByKey.has(mKey)) {
                visibleSignalByKey.set(mKey, sig);
              }
            }
          }
        }
      }
    }

    // Remove any obsolete indicator series (hidden or removed indicators)
    for (const [key, handle] of existingMap.entries()) {
      if (!nextKeys.has(key)) {
        try {
          chart.removeSeries(handle.series);
        } catch {
          // ignore
        }
        existingMap.delete(key);
      }
    }

    // Backtest Mode Markers on Main Candles
    if (showBacktestOnChart && backtestTrades.length > 0) {
      const btMarkers: SeriesMarker<Time>[] = [];
      for (const tr of backtestTrades) {
        const isSel = selectedTrade && selectedTrade.id === tr.id;
        btMarkers.push({
          time: tr.entryTime as UTCTimestamp,
          position: tr.side === 'LONG' ? 'belowBar' : 'aboveBar',
          color: isSel ? '#E5A93B' : tr.side === 'LONG' ? '#089981' : '#F23645',
          shape: tr.side === 'LONG' ? 'arrowUp' : 'arrowDown',
          text: isMobileWidth
            ? `${tr.side === 'LONG' ? 'L' : 'S'}${tr.id}`
            : `${tr.side === 'LONG' ? 'LONG' : 'SHORT'} #${tr.id}`,
        });
        if (tr.outcome !== 'OPEN') {
          const win = tr.rMultiple >= 0;
          btMarkers.push({
            time: tr.exitTime as UTCTimestamp,
            position: tr.side === 'LONG' ? 'aboveBar' : 'belowBar',
            color: win ? '#10B981' : '#EF4444',
            shape: 'circle',
            text: isMobileWidth
              ? `${win ? '+' : ''}${tr.rMultiple.toFixed(1)}R`
              : `${tr.outcome} ${win ? '+' : ''}${tr.rMultiple.toFixed(1)}R`,
          });
        }
      }
      btMarkers.sort((a, b) => Number(a.time) - Number(b.time));
      mainMarkers.setMarkers(btMarkers);
    } else {
      const sortedMarkers = Array.from(mainMarkerByTime.values()).sort(
        (a, b) => Number(a.time) - Number(b.time)
      );
      mainMarkers.setMarkers(sortedMarkers);
    }

    // Sync Signal Entry/TP/SL Position Zones Primitive (ALL historical signals via viewport culling)
    const sortedSignals = Array.from(visibleSignalByKey.values()).sort(
      (a, b) => a.time - b.time
    );
    visibleSignalsRef.current = sortedSignals;
    const zonesPrim = signalZonesPrimitiveRef.current;
    if (zonesPrim) {
      const lastBarTime = bars[bars.length - 1]?.time ?? 0;
      const barIntervalSec =
        bars.length >= 2 ? Math.max(60, bars[bars.length - 1].time - bars[bars.length - 2].time) : 900;
      const confidenceVisibleByInd: Record<string, boolean> = {};
      for (const run of runs) {
        const st = indicatorSettings[run.indicatorId];
        confidenceVisibleByInd[run.indicatorId] = st ? st.showConfidence !== false : true;
      }
      zonesPrim.setConfig({
        signals: sortedSignals,
        selectedSignalKey: selectedSignal ? getSignalKey(selectedSignal) : null,
        decimals,
        isDark,
        enabled: showSignalZones && !showBacktestOnChart,
        showConfidence: showSignalConfidence,
        confidenceVisibleByInd,
        lastBarTime,
        barIntervalSec,
      });
    }
  }, [
    runs,
    indicatorSettings,
    bars,
    decimals,
    isDark,
    isMobileWidth,
    showBacktestOnChart,
    backtestTrades,
    selectedTrade,
    selectedSignal,
    showSignalZones,
    showSignalConfidence,
  ]);

  // -------------------------------------------------------------------------
  // EFFECT 5: Active / Selected Position Levels on Right Price Axis (Entry / TP / SL)
  // -------------------------------------------------------------------------
  useEffect(() => {
    const mainSeries = mainSeriesRef.current;
    if (!mainSeries) return;

    for (const pl of tradeLinesRef.current) {
      try {
        mainSeries.removePriceLine(pl);
      } catch {
        // ignore
      }
    }
    tradeLinesRef.current = [];

    if (showBacktestOnChart && selectedTrade) {
      const tpLine = mainSeries.createPriceLine({
        price: selectedTrade.takeProfit,
        color: '#10B981',
        lineWidth: 1,
        lineStyle: LineStyle.Dashed,
        axisLabelVisible: true,
        title: `TP #${selectedTrade.id}`,
      });
      const entryLine = mainSeries.createPriceLine({
        price: selectedTrade.entryPrice,
        color: '#E5A93B',
        lineWidth: 1,
        lineStyle: LineStyle.Solid,
        axisLabelVisible: true,
        title: `${selectedTrade.side} #${selectedTrade.id}`,
      });
      const slLine = mainSeries.createPriceLine({
        price: selectedTrade.stopLoss,
        color: '#EF4444',
        lineWidth: 1,
        lineStyle: LineStyle.Dashed,
        axisLabelVisible: true,
        title: `SL #${selectedTrade.id}`,
      });
      tradeLinesRef.current = [tpLine, entryLine, slLine];
      return;
    }

    if (showSignalZones && !showBacktestOnChart) {
      // Highlight right-axis Entry / TP / SL tags for selected signal OR latest visible TP/SL-enabled signal
      let focusSig: SignalEvent | null = null;
      if (selectedSignal) {
        const selSt = indicatorSettings[selectedSignal.indicatorId];
        const selAllowed =
          !selSt || (selSt.visible && selSt.showSignals && selSt.showTpSl !== false);
        if (selAllowed) focusSig = selectedSignal;
      }
      if (!focusSig) {
        const allVis: SignalEvent[] = [];
        for (const r of runs) {
          if (!r.ok) continue;
          const st = indicatorSettings[r.indicatorId];
          if (st && (!st.visible || !st.showSignals || st.showTpSl === false)) continue;
          allVis.push(...r.signals);
        }
        allVis.sort((a, b) => a.barIndex - b.barIndex);
        focusSig = allVis.length > 0 ? allVis[allVis.length - 1] : null;
      }

      if (
        focusSig &&
        typeof focusSig.entryPrice === 'number' &&
        typeof focusSig.stopLoss === 'number' &&
        typeof focusSig.takeProfit === 'number'
      ) {
        const tpLine = mainSeries.createPriceLine({
          price: focusSig.takeProfit,
          color: '#10B981',
          lineWidth: 1,
          lineStyle: LineStyle.Dotted,
          lineVisible: true,
          axisLabelVisible: true,
          title: 'TP',
        });
        const entryLine = mainSeries.createPriceLine({
          price: focusSig.entryPrice,
          color: '#E5A93B',
          lineWidth: 1,
          lineStyle: LineStyle.Dotted,
          lineVisible: true,
          axisLabelVisible: true,
          title: `ENTRY ${focusSig.side === 'LONG' ? '↑' : '↓'}`,
        });
        const slLine = mainSeries.createPriceLine({
          price: focusSig.stopLoss,
          color: '#EF4444',
          lineWidth: 1,
          lineStyle: LineStyle.Dotted,
          lineVisible: true,
          axisLabelVisible: true,
          title: 'SL',
        });
        tradeLinesRef.current = [tpLine, entryLine, slLine];
      }
    }
  }, [
    showBacktestOnChart,
    selectedTrade,
    selectedSignal,
    showSignalZones,
    runs,
    indicatorSettings,
    chartStyle,
    isDark,
  ]);

  // -------------------------------------------------------------------------
  // EFFECT 6: User Horizontal SNR Drawings Reconciliation
  // -------------------------------------------------------------------------
  useEffect(() => {
    const mainSeries = mainSeriesRef.current;
    if (!mainSeries) return;

    for (const pl of drawingLinesRef.current) {
      try {
        mainSeries.removePriceLine(pl);
      } catch {
        // ignore
      }
    }
    drawingLinesRef.current = drawings.map((d) =>
      mainSeries.createPriceLine({
        price: d.price,
        color: d.color || '#E5A93B',
        lineWidth: 1,
        lineStyle: LineStyle.Dashed,
        axisLabelVisible: true,
        title: d.label,
      })
    );
  }, [drawings, chartStyle, isDark]);

  // -------------------------------------------------------------------------
  // EFFECT 7: Fit Content & Jump-to-Trade Focus Triggers
  // -------------------------------------------------------------------------
  useEffect(() => {
    if (fitSignal > 0 && chartRef.current) {
      chartRef.current.timeScale().fitContent();
    }
  }, [fitSignal]);

  useEffect(() => {
    if (!focusRequest || !chartRef.current || barsRef.current.length === 0) return;
    const list = barsRef.current;
    let idx = list.findIndex((b) => b.time >= focusRequest.time);
    if (idx === -1) idx = list.length - 1;
    const half = isMobileWidth ? 26 : 55;
    chartRef.current.timeScale().setVisibleLogicalRange({
      from: Math.max(0, idx - half),
      to: Math.min(list.length + 8, idx + half),
    });
  }, [focusRequest, isMobileWidth]);

  const handleJumpToLatest = () => {
    const chart = chartRef.current;
    const total = barsRef.current.length;
    if (!chart || total === 0) return;
    const visibleBars = isMobileWidth ? Math.min(total, 65) : Math.min(total, 140);
    chart.timeScale().setVisibleLogicalRange({
      from: Math.max(0, total - visibleBars),
      to: total + (isMobileWidth ? 4 : 8),
    });
    setScrolledLeft(false);
  };

  const latestBar = bars.length > 0 ? bars[bars.length - 1] : null;
  const activeOhlc =
    hoverOhlc ||
    (latestBar
      ? {
          time: latestBar.time,
          open: latestBar.open,
          high: latestBar.high,
          low: latestBar.low,
          close: latestBar.close,
          volume: latestBar.volume,
          changePct:
            latestBar.open > 0
              ? ((latestBar.close - latestBar.open) / latestBar.open) * 100
              : 0,
        }
      : null);

  return (
    <div className="relative w-full overflow-hidden select-none">
      {/* Compact TradingView-style OHLCV + Collapsible Interactive Indicator Legend */}
      {activeOhlc && (
        <div className="absolute left-2 top-2 z-10 flex max-w-[calc(100%-82px)] flex-col items-start gap-1">
          {/* Compact 1-line OHLC Strip */}
          <div className="pointer-events-none flex flex-wrap items-center gap-x-2 gap-y-0.5 rounded bg-white/85 px-2 py-0.5 text-[11px] backdrop-blur-xs dark:bg-[#0B0E14]/85">
            <span className="font-display font-semibold text-slate-900 dark:text-slate-100">
              {symbol} · {interval.toUpperCase()}
              {chartStyle === 'heikin_ashi' ? ' · HA' : ''}
              {isReplayActive ? ' · REPLAY' : ''}
            </span>
            <span className="hidden font-mono tabular-nums text-slate-500 sm:inline dark:text-slate-400">
              O{' '}
              <span className="text-slate-900 dark:text-slate-200">
                {formatPrice(activeOhlc.open, decimals)}
              </span>
            </span>
            <span className="font-mono tabular-nums text-slate-500 dark:text-slate-400">
              H{' '}
              <span className="text-slate-900 dark:text-slate-200">
                {formatPrice(activeOhlc.high, decimals)}
              </span>
            </span>
            <span className="font-mono tabular-nums text-slate-500 dark:text-slate-400">
              L{' '}
              <span className="text-slate-900 dark:text-slate-200">
                {formatPrice(activeOhlc.low, decimals)}
              </span>
            </span>
            <span className="font-mono tabular-nums text-slate-500 dark:text-slate-400">
              C{' '}
              <span
                className={
                  activeOhlc.close >= activeOhlc.open
                    ? 'font-medium text-emerald-600 dark:text-emerald-400'
                    : 'font-medium text-red-600 dark:text-red-400'
                }
              >
                {formatPrice(activeOhlc.close, decimals)}
              </span>
            </span>
          </div>

          {/* TradingView Interactive Indicator Legend (Collapsible!) */}
          {interactiveLegend && runs.length > 0 && (
            <div className="flex flex-col items-start gap-1">
              <button
                type="button"
                onClick={() => setLegendExpanded((v) => !v)}
                className="inline-flex items-center gap-1 rounded border border-slate-200/80 bg-white/85 px-2 py-0.5 text-[11px] font-medium text-slate-700 backdrop-blur-xs hover:bg-white dark:border-[#243047] dark:bg-[#131722]/90 dark:text-slate-200 dark:hover:bg-[#1E2638]"
              >
                <span className="font-mono text-[#B87D14] dark:text-[#E5A93B]">fx</span>
                <span>{runs.length}</span>
                {legendExpanded ? (
                  <ChevronUp className="h-3 w-3 text-slate-400" />
                ) : (
                  <ChevronDown className="h-3 w-3 text-slate-400" />
                )}
              </button>

              {legendExpanded && (
                <div className="flex flex-col gap-1">
                  {runs.map((r) => {
                    const st = indicatorSettings[r.indicatorId];
                    const isVisible = st ? st.visible : true;
                    const plotsOn = st ? st.showPlots : true;
                    const signalsOn = st ? st.showSignals : true;
                    const labelsOn = st ? st.showSignalLabels !== false : true;
                    const confOn = st ? st.showConfidence !== false : true;
                    const tpSlOn = st ? st.showTpSl !== false : true;
                    return (
                      <div
                        key={r.indicatorId}
                        className={`flex items-center gap-1.5 rounded border border-slate-200/70 bg-white/90 px-2 py-0.5 text-[11px] backdrop-blur-xs dark:border-[#1E2638] dark:bg-[#111622]/92 ${
                          isVisible ? '' : 'opacity-55'
                        }`}
                      >
                        <span className="max-w-[140px] truncate font-medium text-slate-800 sm:max-w-[220px] dark:text-slate-200">
                          {r.name}
                        </span>

                        {isVisible && plotsOn && r.latestValues.length > 0 && (
                          <span className="hidden items-center gap-1.5 font-mono text-[10px] tabular-nums md:inline-flex">
                            {r.latestValues.slice(0, 3).map((lv, idx) => (
                              <span key={idx} style={{ color: lv.color }}>
                                {lv.value !== null
                                  ? lv.value.toFixed(r.overlay ? decimals : 1)
                                  : '—'}
                              </span>
                            ))}
                          </span>
                        )}

                        <div className="ml-1 flex items-center gap-0.5 border-l border-slate-200 pl-1.5 dark:border-[#243047]">
                          {onTogglePlots && (
                            <button
                              type="button"
                              onClick={() => onTogglePlots(r.indicatorId)}
                              title={
                                plotsOn
                                  ? 'Ẩn đường vẽ / cửa sổ dao động'
                                  : 'Hiện đường vẽ / cửa sổ dao động'
                              }
                              aria-label={plotsOn ? `Hide lines for ${r.name}` : `Show lines for ${r.name}`}
                              className={`flex h-6 w-6 items-center justify-center rounded transition-colors ${
                                isVisible && plotsOn
                                  ? 'bg-sky-500/15 text-sky-600 dark:text-sky-400'
                                  : 'text-slate-400 hover:bg-slate-200/70 hover:text-slate-800 dark:text-slate-500 dark:hover:bg-[#1E2638] dark:hover:text-slate-200'
                              }`}
                            >
                              <Activity className="h-3.5 w-3.5" />
                            </button>
                          )}
                          {onToggleSignals && (
                            <button
                              type="button"
                              onClick={() => onToggleSignals(r.indicatorId)}
                              title={
                                signalsOn
                                  ? 'Ẩn mũi tên tín hiệu Buy/Sell'
                                  : 'Hiện mũi tên tín hiệu Buy/Sell'
                              }
                              aria-label={
                                signalsOn
                                  ? `Hide signals for ${r.name}`
                                  : `Show signals for ${r.name}`
                              }
                              className={`flex h-6 w-6 items-center justify-center rounded transition-colors ${
                                isVisible && signalsOn
                                  ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-400'
                                  : 'text-slate-400 hover:bg-slate-200/70 hover:text-slate-800 dark:text-slate-500 dark:hover:bg-[#1E2638] dark:hover:text-slate-200'
                              }`}
                            >
                              <Zap className="h-3.5 w-3.5" />
                            </button>
                          )}
                          {onToggleSignalLabels && (
                            <button
                              type="button"
                              onClick={() => onToggleSignalLabels(r.indicatorId)}
                              title={
                                labelsOn
                                  ? 'Tắt nhãn chữ tín hiệu (chỉ hiện mũi tên ↑/↓)'
                                  : 'Bật nhãn chữ tên tín hiệu'
                              }
                              aria-label={
                                labelsOn
                                  ? `Hide signal text labels for ${r.name}`
                                  : `Show signal text labels for ${r.name}`
                              }
                              className={`flex h-6 w-6 items-center justify-center rounded transition-colors ${
                                isVisible && signalsOn && labelsOn
                                  ? 'bg-violet-500/15 text-violet-600 dark:text-violet-400'
                                  : 'text-slate-400 hover:bg-slate-200/70 hover:text-slate-800 dark:text-slate-500 dark:hover:bg-[#1E2638] dark:hover:text-slate-200'
                              }`}
                            >
                              <Tag className="h-3.5 w-3.5" />
                            </button>
                          )}
                          {onToggleConfidence && (
                            <button
                              type="button"
                              onClick={() => onToggleConfidence(r.indicatorId)}
                              title={
                                confOn
                                  ? 'Ẩn tỉ lệ % chắc chắn trên tín hiệu của chỉ báo này'
                                  : 'Hiện tỉ lệ % chắc chắn trên tín hiệu của chỉ báo này'
                              }
                              aria-label={
                                confOn
                                  ? `Hide certainty % for ${r.name}`
                                  : `Show certainty % for ${r.name}`
                              }
                              className={`flex h-6 w-6 items-center justify-center rounded transition-colors ${
                                isVisible && signalsOn && confOn && showSignalConfidence
                                  ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-400'
                                  : 'text-slate-400 hover:bg-slate-200/70 hover:text-slate-800 dark:text-slate-500 dark:hover:bg-[#1E2638] dark:hover:text-slate-200'
                              }`}
                            >
                              <Percent className="h-3.5 w-3.5" />
                            </button>
                          )}
                          {onToggleTpSl && (
                            <button
                              type="button"
                              onClick={() => onToggleTpSl(r.indicatorId)}
                              title={
                                tpSlOn
                                  ? 'Ẩn vùng Entry / TP / SL của chỉ báo này'
                                  : 'Hiện vùng Entry / TP / SL của chỉ báo này'
                              }
                              aria-label={
                                tpSlOn
                                  ? `Hide TP/SL zones for ${r.name}`
                                  : `Show TP/SL zones for ${r.name}`
                              }
                              className={`flex h-6 w-6 items-center justify-center rounded transition-colors ${
                                isVisible && signalsOn && tpSlOn && showSignalZones
                                  ? 'bg-[#E5A93B]/20 text-[#B87D14] dark:text-[#E5A93B]'
                                  : 'text-slate-400 hover:bg-slate-200/70 hover:text-slate-800 dark:text-slate-500 dark:hover:bg-[#1E2638] dark:hover:text-slate-200'
                              }`}
                            >
                              <Target className="h-3.5 w-3.5" />
                            </button>
                          )}
                          {onToggleVisibility && (
                            <button
                              type="button"
                              onClick={() => onToggleVisibility(r.indicatorId)}
                              title={isVisible ? 'Hide entire indicator' : 'Show indicator'}
                              aria-label={isVisible ? `Hide ${r.name}` : `Show ${r.name}`}
                              className="flex h-6 w-6 items-center justify-center rounded text-slate-500 hover:bg-slate-200/70 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-[#1E2638] dark:hover:text-slate-100"
                            >
                              {isVisible ? (
                                <Eye className="h-3.5 w-3.5" />
                              ) : (
                                <EyeOff className="h-3.5 w-3.5" />
                              )}
                            </button>
                          )}
                          {onOpenSettings && (
                            <button
                              type="button"
                              onClick={() => onOpenSettings(r.indicatorId)}
                              title="Settings (Inputs & Style)"
                              aria-label={`Settings for ${r.name}`}
                              className="flex h-6 w-6 items-center justify-center rounded text-slate-500 hover:bg-slate-200/70 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-[#1E2638] dark:hover:text-slate-100"
                            >
                              <Settings className="h-3.5 w-3.5" />
                            </button>
                          )}
                          {onOpenSource && (
                            <button
                              type="button"
                              onClick={() => onOpenSource(r.indicatorId)}
                              title="Open Pine Source Code"
                              aria-label={`Edit source for ${r.name}`}
                              className="hidden h-6 w-6 items-center justify-center rounded text-slate-500 hover:bg-slate-200/70 hover:text-slate-900 sm:flex dark:text-slate-400 dark:hover:bg-[#1E2638] dark:hover:text-slate-100"
                            >
                              <Code2 className="h-3.5 w-3.5" />
                            </button>
                          )}
                          {onRemoveIndicator && (
                            <button
                              type="button"
                              onClick={() => onRemoveIndicator(r.indicatorId)}
                              title="Remove indicator"
                              aria-label={`Remove ${r.name}`}
                              className="flex h-6 w-6 items-center justify-center rounded text-slate-500 hover:bg-red-500/15 hover:text-red-500 dark:text-slate-400"
                            >
                              <X className="h-3.5 w-3.5" />
                            </button>
                          )}
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          )}
        </div>
      )}

      {/* Subtle Historical Lazy-Load Progress Cue */}
      {loadingMoreHistory && (
        <div className="pointer-events-none absolute right-20 top-2.5 z-10 inline-flex items-center gap-1.5 rounded border border-slate-200/80 bg-white/90 px-2.5 py-1 text-[11px] font-medium text-slate-700 backdrop-blur-xs dark:border-[#243047] dark:bg-[#131722]/90 dark:text-slate-200">
          <Loader2 className="h-3 w-3 animate-spin text-[#E5A93B]" />
          <span>Loading older bars...</span>
        </div>
      )}

      {/* TradingView-style Jump to Latest Button (appears only when panned into history) */}
      {scrolledLeft && (
        <button
          type="button"
          onClick={handleJumpToLatest}
          title="Scroll to latest candle"
          aria-label="Scroll to latest candle"
          className="absolute bottom-9 right-20 z-10 flex h-8 w-8 items-center justify-center rounded-full border border-slate-200 bg-white/95 text-slate-700 shadow-sm transition-colors hover:border-[#E5A93B] hover:text-slate-950 dark:border-[#243047] dark:bg-[#131722]/95 dark:text-slate-200 dark:hover:border-[#E5A93B] dark:hover:text-[#E5A93B]"
        >
          <ChevronsRight className="h-4 w-4" />
        </button>
      )}

      {/* Drawing Mode Active Prompt */}
      {drawingMode === 'hline' && (
        <div className="pointer-events-none absolute bottom-3 left-1/2 z-10 -translate-x-1/2 rounded-md border border-[#E5A93B]/60 bg-[#0B0E14]/90 px-3 py-1 text-xs font-medium text-[#E5A93B]">
          Tap / click any price level to place a Horizontal SNR Line
        </div>
      )}

      {/* Bar Replay Cut-Selection Prompt */}
      {replaySelectingCut && (
        <div className="pointer-events-none absolute bottom-3 left-1/2 z-10 -translate-x-1/2 rounded-md border border-sky-400/70 bg-[#0B0E14]/92 px-3.5 py-1.5 text-xs font-medium text-sky-300 shadow-md">
          Click any historical candle on the chart to start Bar Replay from that bar
        </div>
      )}

      <div
        ref={containerRef}
        style={{ height: `${computedHeight}px` }}
        className={`w-full ${
          drawingMode === 'hline' || replaySelectingCut ? 'cursor-crosshair' : ''
        }`}
      />

      {/* Live Drag Height Readout (only visible while dragging) */}
      {isDraggingHeight && (
        <div className="pointer-events-none absolute bottom-6 left-1/2 z-20 -translate-x-1/2 rounded border border-[#E5A93B]/60 bg-[#0B0E14]/92 px-2.5 py-0.5 font-mono text-[11px] font-medium tabular-nums text-[#E5A93B] shadow-md">
          {computedHeight} px
        </div>
      )}

      {/* TradingView-style Bottom Vertical Resize Handle (Mouse & Touch Drag) */}
      {resizable && (
        <div
          role="separator"
          aria-orientation="horizontal"
          aria-label="Drag vertically to resize chart height"
          title="Drag up/down to resize chart · Double-click to reset"
          onPointerDown={handleResizePointerDown}
          onDoubleClick={() => {
            if (onResetHeight) onResetHeight();
            else setInternalHeight(height);
          }}
          className={`group flex h-4 w-full cursor-ns-resize touch-none items-center justify-center border-t transition-colors ${
            isDraggingHeight
              ? 'border-[#E5A93B] bg-[#E5A93B]/15'
              : 'border-slate-200 bg-slate-50/80 hover:border-[#E5A93B]/60 hover:bg-slate-100 dark:border-[#1E2638] dark:bg-[#0E131D] dark:hover:bg-[#161D2D]'
          }`}
        >
          <span
            className={`h-1 w-14 rounded-full transition-colors ${
              isDraggingHeight
                ? 'bg-[#E5A93B]'
                : 'bg-slate-300 group-hover:bg-[#E5A93B] dark:bg-slate-600'
            }`}
          />
        </div>
      )}
    </div>
  );
}
