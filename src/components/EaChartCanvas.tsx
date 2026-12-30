import { useEffect, useMemo, useRef, useState } from 'react';
import {
  CandlestickSeries,
  ColorType,
  CrosshairMode,
  createChart,
  createSeriesMarkers,
  type IChartApi,
  type ISeriesApi,
  type ISeriesMarkersPluginApi,
  type SeriesMarker,
  type Time,
  type UTCTimestamp,
} from 'lightweight-charts';
import {
  ChevronFirst,
  ChevronLast,
  ChevronLeft,
  ChevronRight,
  Maximize2,
  Pause,
  Play,
} from 'lucide-react';
import { EaTradeZonesPrimitive, snapTimeToBar } from './EaTradeZonesPrimitive';
import type { CandleBar, ChartStyleMode, EaTrade, Timeframe } from '../types/trading';

interface EaChartCanvasProps {
  symbol: string;
  interval: Timeframe;
  decimals: number;
  bars: CandleBar[];
  trades: EaTrade[];
  selectedTradeId: number | null;
  onSelectTrade: (tradeId: number) => void;
  showZones: boolean;
  chartStyle: ChartStyleMode;
  isDark: boolean;
  loading: boolean;
  isPlaying: boolean;
  playbackSpeed: 1 | 2 | 4;
  onTogglePlay: () => void;
  onChangeSpeed: (speed: 1 | 2 | 4) => void;
  onStepTrade: (dir: 'first' | 'prev' | 'next' | 'last') => void;
}

const TF_SEC: Record<Timeframe, number> = {
  '1m': 60,
  '5m': 300,
  '15m': 900,
  '30m': 1800,
  '1h': 3600,
  '4h': 14400,
  '1d': 86400,
};

function toHeikinAshi(bars: CandleBar[]): CandleBar[] {
  if (bars.length === 0) return [];
  const out: CandleBar[] = [];
  let prevO = bars[0].open;
  let prevC = (bars[0].open + bars[0].high + bars[0].low + bars[0].close) / 4;
  for (let i = 0; i < bars.length; i++) {
    const b = bars[i];
    const haC = (b.open + b.high + b.low + b.close) / 4;
    const haO = i === 0 ? (b.open + b.close) / 2 : (prevO + prevC) / 2;
    const haH = Math.max(b.high, haO, haC);
    const haL = Math.min(b.low, haO, haC);
    out.push({ ...b, open: haO, high: haH, low: haL, close: haC });
    prevO = haO;
    prevC = haC;
  }
  return out;
}

export default function EaChartCanvas({
  symbol,
  interval,
  decimals,
  bars,
  trades,
  selectedTradeId,
  onSelectTrade,
  showZones,
  chartStyle,
  isDark,
  loading,
  isPlaying,
  playbackSpeed,
  onTogglePlay,
  onChangeSpeed,
  onStepTrade,
}: EaChartCanvasProps) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const chartRef = useRef<IChartApi | null>(null);
  const seriesRef = useRef<ISeriesApi<'Candlestick'> | null>(null);
  const markersRef = useRef<ISeriesMarkersPluginApi<Time> | null>(null);
  const primitiveRef = useRef<EaTradeZonesPrimitive | null>(null);

  const [hoverBar, setHoverBar] = useState<CandleBar | null>(null);

  const displayBars = useMemo(
    () => (chartStyle === 'heikin_ashi' ? toHeikinAshi(bars) : bars),
    [bars, chartStyle]
  );

  const selectedTradeIndex = useMemo(
    () => (selectedTradeId !== null ? trades.findIndex((t) => t.id === selectedTradeId) : -1),
    [trades, selectedTradeId]
  );
  const selectedTrade = selectedTradeIndex >= 0 ? trades[selectedTradeIndex] : null;

  // Create chart instance once
  useEffect(() => {
    const el = containerRef.current;
    if (!el) return;

    const chart = createChart(el, {
      width: el.clientWidth,
      height: 500,
      layout: {
        background: { type: ColorType.Solid, color: isDark ? '#0D1118' : '#FFFFFF' },
        textColor: isDark ? '#8A99B0' : '#475569',
        fontFamily: '"JetBrains Mono", monospace',
        fontSize: 11,
      },
      grid: {
        vertLines: { color: isDark ? 'rgba(29, 38, 54, 0.55)' : 'rgba(220, 227, 237, 0.7)' },
        horzLines: { color: isDark ? 'rgba(29, 38, 54, 0.55)' : 'rgba(220, 227, 237, 0.7)' },
      },
      crosshair: {
        mode: CrosshairMode.Normal,
        vertLine: { color: isDark ? 'rgba(217, 164, 65, 0.45)' : 'rgba(166, 117, 24, 0.45)' },
        horzLine: { color: isDark ? 'rgba(217, 164, 65, 0.45)' : 'rgba(166, 117, 24, 0.45)' },
      },
      rightPriceScale: {
        borderColor: isDark ? '#1D2636' : '#DCE3ED',
      },
      timeScale: {
        borderColor: isDark ? '#1D2636' : '#DCE3ED',
        timeVisible: true,
        secondsVisible: false,
      },
    });

    const series = chart.addSeries(CandlestickSeries, {
      upColor: '#10B981',
      downColor: '#F43F5E',
      wickUpColor: '#10B981',
      wickDownColor: '#F43F5E',
      borderVisible: false,
      priceFormat: {
        type: 'price',
        precision: decimals,
        minMove: Number((1 / Math.pow(10, decimals)).toFixed(decimals)),
      },
    });

    const primitive = new EaTradeZonesPrimitive();
    series.attachPrimitive(primitive);
    const markersPlugin = createSeriesMarkers(series, []);

    chartRef.current = chart;
    seriesRef.current = series;
    primitiveRef.current = primitive;
    markersRef.current = markersPlugin;

    const ro = new ResizeObserver(() => {
      if (containerRef.current && chartRef.current) {
        chartRef.current.applyOptions({ width: containerRef.current.clientWidth });
      }
    });
    ro.observe(el);

    return () => {
      ro.disconnect();
      markersPlugin.detach();
      series.detachPrimitive(primitive);
      chart.remove();
      chartRef.current = null;
      seriesRef.current = null;
      primitiveRef.current = null;
      markersRef.current = null;
    };
  }, []);

  // Theme & chart style updates
  useEffect(() => {
    const chart = chartRef.current;
    const series = seriesRef.current;
    if (!chart || !series) return;

    chart.applyOptions({
      layout: {
        background: { type: ColorType.Solid, color: isDark ? '#0D1118' : '#FFFFFF' },
        textColor: isDark ? '#8A99B0' : '#475569',
      },
      grid: {
        vertLines: { color: isDark ? 'rgba(29, 38, 54, 0.55)' : 'rgba(220, 227, 237, 0.7)' },
        horzLines: { color: isDark ? 'rgba(29, 38, 54, 0.55)' : 'rgba(220, 227, 237, 0.7)' },
      },
      rightPriceScale: { borderColor: isDark ? '#1D2636' : '#DCE3ED' },
      timeScale: { borderColor: isDark ? '#1D2636' : '#DCE3ED' },
    });

    series.applyOptions({
      upColor: chartStyle === 'hollow' ? 'transparent' : '#10B981',
      downColor: '#F43F5E',
      borderVisible: chartStyle === 'hollow',
      borderUpColor: '#10B981',
      borderDownColor: '#F43F5E',
      wickUpColor: '#10B981',
      wickDownColor: '#F43F5E',
      priceFormat: {
        type: 'price',
        precision: decimals,
        minMove: Number((1 / Math.pow(10, decimals)).toFixed(decimals)),
      },
    });
  }, [isDark, chartStyle, decimals]);

  // Crosshair bar hover HUD
  useEffect(() => {
    const chart = chartRef.current;
    if (!chart) return;
    const barMap = new Map<number, CandleBar>();
    for (const b of bars) barMap.set(b.time, b);

    const handler = (param: { time?: Time }) => {
      if (typeof param.time === 'number') {
        const found = barMap.get(param.time);
        if (found) {
          setHoverBar(found);
          return;
        }
      }
      setHoverBar(bars.length > 0 ? bars[bars.length - 1] : null);
    };
    chart.subscribeCrosshairMove(handler);
    return () => {
      chart.unsubscribeCrosshairMove(handler);
    };
  }, [bars]);

  // Feed candles, markers, and trade zones primitive
  useEffect(() => {
    const series = seriesRef.current;
    const markersPlugin = markersRef.current;
    const primitive = primitiveRef.current;
    if (!series || !markersPlugin || !primitive) return;

    const lwcData = displayBars.map((b) => ({
      time: b.time as UTCTimestamp,
      open: b.open,
      high: b.high,
      low: b.low,
      close: b.close,
    }));
    series.setData(lwcData);
    setHoverBar(bars.length > 0 ? bars[bars.length - 1] : null);

    // Build Lightweight Charts v5 entry/exit markers snapped to loaded bars
    if (bars.length > 0 && trades.length > 0) {
      const firstT = bars[0].time;
      const lastT = bars[bars.length - 1].time;
      const visibleTrades = trades.filter((t) => t.exitTime >= firstT && t.entryTime <= lastT);
      // Cap markers to 240 to stay crisp & ultra-fast
      const step = visibleTrades.length > 240 ? Math.ceil(visibleTrades.length / 240) : 1;
      const markers: SeriesMarker<Time>[] = [];
      for (let i = 0; i < visibleTrades.length; i++) {
        const t = visibleTrades[i];
        const isSel = t.id === selectedTradeId;
        if (!isSel && i % step !== 0) continue;

        const snappedEntry = snapTimeToBar(bars, t.entryTime);
        if (snappedEntry !== null) {
          markers.push({
            time: snappedEntry as UTCTimestamp,
            position: t.side === 'LONG' ? 'belowBar' : 'aboveBar',
            color: isSel ? '#D9A441' : t.side === 'LONG' ? '#10B981' : '#F43F5E',
            shape: t.side === 'LONG' ? 'arrowUp' : 'arrowDown',
            text: isSel ? `#${t.id} ${t.subEngine}` : '',
            size: isSel ? 2 : 1,
          });
        }
        if (isSel) {
          const snappedExit = snapTimeToBar(bars, t.exitTime);
          if (snappedExit !== null) {
            markers.push({
              time: snappedExit as UTCTimestamp,
              position: t.side === 'LONG' ? 'aboveBar' : 'belowBar',
              color: t.rMultiple >= 0 ? '#38BDF8' : '#F43F5E',
              shape: 'circle',
              text: `${t.rMultiple >= 0 ? '+' : ''}${t.rMultiple.toFixed(2)}R`,
              size: 1.5,
            });
          }
        }
      }
      markers.sort((a, b) => Number(a.time) - Number(b.time));
      markersPlugin.setMarkers(markers);
    } else {
      markersPlugin.setMarkers([]);
    }

    primitive.setConfig({
      trades,
      bars,
      selectedTradeId,
      decimals,
      isDark,
      enabled: showZones,
    });
  }, [displayBars, bars, trades, selectedTradeId, decimals, isDark, showZones]);

  // Smoothly focus chart viewport on the selected trade
  useEffect(() => {
    const chart = chartRef.current;
    if (!chart || bars.length === 0) return;

    if (selectedTrade) {
      const tfSec = TF_SEC[interval];
      const padLeft = Math.max(tfSec * 32, (selectedTrade.exitTime - selectedTrade.entryTime) * 0.45);
      const padRight = Math.max(tfSec * 24, (selectedTrade.exitTime - selectedTrade.entryTime) * 0.35);
      const from = Math.max(bars[0].time, Math.floor(selectedTrade.entryTime - padLeft));
      const to = Math.min(bars[bars.length - 1].time, Math.ceil(selectedTrade.exitTime + padRight));
      if (to > from + tfSec * 4) {
        try {
          chart.timeScale().setVisibleRange({
            from: from as UTCTimestamp,
            to: to as UTCTimestamp,
          });
        } catch {
          chart.timeScale().fitContent();
        }
      }
    } else {
      chart.timeScale().fitContent();
    }
  }, [selectedTrade, bars, interval]);

  const activeBar = hoverBar ?? (bars.length > 0 ? bars[bars.length - 1] : null);

  return (
    <div className="flex flex-col overflow-hidden rounded-lg border border-[#DCE3ED] bg-white dark:border-[#1D2636] dark:bg-[#0D1118]">
      {/* Compact Chart Telemetry Strip */}
      <div className="flex flex-wrap items-center justify-between gap-2 border-b border-[#DCE3ED] px-3.5 py-2 text-xs dark:border-[#1D2636]">
        <div className="flex flex-wrap items-center gap-3">
          <span className="font-display font-semibold text-slate-900 dark:text-[#E6ECF5]">
            {symbol} · {interval.toUpperCase()}
          </span>
          {activeBar && (
            <div className="flex flex-wrap items-center gap-2.5 font-mono text-[11px] tabular-nums text-slate-600 dark:text-[#8A99B0]">
              <span>O <strong className="text-slate-900 dark:text-[#E6ECF5]">{activeBar.open.toFixed(decimals)}</strong></span>
              <span>H <strong className="text-emerald-600 dark:text-emerald-400">{activeBar.high.toFixed(decimals)}</strong></span>
              <span>L <strong className="text-rose-600 dark:text-rose-400">{activeBar.low.toFixed(decimals)}</strong></span>
              <span>C <strong className="text-slate-900 dark:text-[#E6ECF5]">{activeBar.close.toFixed(decimals)}</strong></span>
              {typeof activeBar.spread === 'number' && activeBar.spread > 0 && (
                <span className="text-slate-500 dark:text-slate-400">
                  AvgSpd {activeBar.spread.toFixed(decimals)}
                </span>
              )}
            </div>
          )}
        </div>

        <div className="flex items-center gap-2">
          <span className="hidden text-[11px] text-slate-500 sm:inline dark:text-[#8A99B0]">
            {bars.length.toLocaleString()} real-tick bars loaded
          </span>
          <button
            type="button"
            onClick={() => chartRef.current?.timeScale().fitContent()}
            title="Fit loaded bars"
            className="inline-flex h-7 items-center gap-1 rounded border border-[#DCE3ED] px-2 text-[11px] text-slate-600 hover:bg-slate-100 dark:border-[#1D2636] dark:text-[#8A99B0] dark:hover:bg-[#171E2B]"
          >
            <Maximize2 className="h-3 w-3" />
            Fit
          </button>
        </div>
      </div>

      {/* Lightweight Charts v5 Canvas */}
      <div className="relative w-full">
        <div ref={containerRef} className="h-[500px] w-full" />
        {loading && (
          <div className="pointer-events-none absolute inset-0 flex items-center justify-center bg-white/55 backdrop-blur-[1px] dark:bg-[#0A0D12]/60">
            <div className="rounded-md border border-[#DCE3ED] bg-white px-4 py-2 text-xs font-medium text-slate-700 shadow-sm dark:border-[#1D2636] dark:bg-[#11161F] dark:text-[#E6ECF5]">
              Loading Exness real-tick bars &amp; EA executions...
            </div>
          </div>
        )}
      </div>

      {/* Integrated Trade Step-Through Playback Ribbon */}
      <div className="flex flex-wrap items-center justify-between gap-3 border-t border-[#DCE3ED] bg-[#F8FAFC] px-3.5 py-2 text-xs dark:border-[#1D2636] dark:bg-[#11161F]">
        <div className="flex items-center gap-1">
          <span className="mr-1.5 font-medium text-slate-600 dark:text-[#8A99B0]">
            Trade Replay
          </span>
          <button
            type="button"
            disabled={trades.length === 0}
            onClick={() => onStepTrade('first')}
            aria-label="First trade"
            className="flex h-7 w-7 items-center justify-center rounded border border-[#DCE3ED] bg-white text-slate-700 hover:bg-slate-100 disabled:opacity-40 dark:border-[#1D2636] dark:bg-[#0D1118] dark:text-slate-200 dark:hover:bg-[#1A2231]"
          >
            <ChevronFirst className="h-3.5 w-3.5" />
          </button>
          <button
            type="button"
            disabled={trades.length === 0}
            onClick={() => onStepTrade('prev')}
            aria-label="Previous trade"
            className="flex h-7 w-7 items-center justify-center rounded border border-[#DCE3ED] bg-white text-slate-700 hover:bg-slate-100 disabled:opacity-40 dark:border-[#1D2636] dark:bg-[#0D1118] dark:text-slate-200 dark:hover:bg-[#1A2231]"
          >
            <ChevronLeft className="h-3.5 w-3.5" />
          </button>
          <button
            type="button"
            disabled={trades.length === 0}
            onClick={onTogglePlay}
            aria-label={isPlaying ? 'Pause trade replay' : 'Play trade replay'}
            className={`inline-flex h-7 items-center gap-1 rounded px-2.5 font-medium transition-colors disabled:opacity-40 ${
              isPlaying
                ? 'bg-[#38BDF8] text-slate-950'
                : 'bg-[#A67518] text-white hover:bg-[#8E6212] dark:bg-[#D9A441] dark:text-slate-950 dark:hover:bg-[#e3b254]'
            }`}
          >
            {isPlaying ? <Pause className="h-3.5 w-3.5" /> : <Play className="h-3.5 w-3.5" />}
            <span>{isPlaying ? 'Pause' : 'Step Play'}</span>
          </button>
          <button
            type="button"
            disabled={trades.length === 0}
            onClick={() => onStepTrade('next')}
            aria-label="Next trade"
            className="flex h-7 w-7 items-center justify-center rounded border border-[#DCE3ED] bg-white text-slate-700 hover:bg-slate-100 disabled:opacity-40 dark:border-[#1D2636] dark:bg-[#0D1118] dark:text-slate-200 dark:hover:bg-[#1A2231]"
          >
            <ChevronRight className="h-3.5 w-3.5" />
          </button>
          <button
            type="button"
            disabled={trades.length === 0}
            onClick={() => onStepTrade('last')}
            aria-label="Latest trade"
            className="flex h-7 w-7 items-center justify-center rounded border border-[#DCE3ED] bg-white text-slate-700 hover:bg-slate-100 disabled:opacity-40 dark:border-[#1D2636] dark:bg-[#0D1118] dark:text-slate-200 dark:hover:bg-[#1A2231]"
          >
            <ChevronLast className="h-3.5 w-3.5" />
          </button>

          <div className="ml-1.5 flex items-center rounded border border-[#DCE3ED] bg-white p-0.5 dark:border-[#1D2636] dark:bg-[#0D1118]">
            {([1, 2, 4] as const).map((sp) => (
              <button
                key={sp}
                type="button"
                onClick={() => onChangeSpeed(sp)}
                className={`rounded px-1.5 py-0.5 font-mono text-[10px] font-medium ${
                  playbackSpeed === sp
                    ? 'bg-slate-900 text-white dark:bg-[#1D2636] dark:text-[#D9A441]'
                    : 'text-slate-500 hover:text-slate-800 dark:text-[#8A99B0]'
                }`}
              >
                {sp}×
              </button>
            ))}
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-3 font-mono text-[11px] tabular-nums">
          {selectedTrade ? (
            <>
              <span className="text-slate-500 dark:text-[#8A99B0]">
                Trade <strong className="text-slate-900 dark:text-[#E6ECF5]">{selectedTradeIndex + 1}</strong> / {trades.length}
              </span>
              <span
                className={`rounded px-1.5 py-0.5 font-semibold ${
                  selectedTrade.side === 'LONG'
                    ? 'bg-emerald-500/15 text-emerald-700 dark:text-emerald-400'
                    : 'bg-rose-500/15 text-rose-700 dark:text-rose-400'
                }`}
              >
                {selectedTrade.side}
              </span>
              <span className="text-slate-700 dark:text-slate-300">{selectedTrade.subEngine}</span>
              <span
                className={`font-semibold ${
                  selectedTrade.rMultiple >= 0
                    ? 'text-emerald-600 dark:text-emerald-400'
                    : 'text-rose-600 dark:text-rose-400'
                }`}
              >
                {selectedTrade.rMultiple >= 0 ? '+' : ''}
                {selectedTrade.rMultiple.toFixed(2)}R ({selectedTrade.pnlUsd >= 0 ? '+' : ''}$
                {selectedTrade.pnlUsd.toLocaleString('en-US', { maximumFractionDigits: 0 })})
              </span>
            </>
          ) : (
            <span className="text-slate-500 dark:text-[#8A99B0]">
              {trades.length > 0 ? `${trades.length} trades ready — click any trade to inspect` : 'No trades in selected period'}
            </span>
          )}
          {trades.length > 0 && (
            <button
              type="button"
              onClick={() => {
                const best = trades.reduce((acc, t) => (t.rMultiple > acc.rMultiple ? t : acc), trades[0]);
                onSelectTrade(best.id);
              }}
              className="rounded border border-[#DCE3ED] px-2 py-0.5 font-sans text-[11px] font-medium text-[#A67518] hover:bg-amber-50 dark:border-[#1D2636] dark:text-[#D9A441] dark:hover:bg-[#171E2B]"
            >
              Jump to Best Runner
            </button>
          )}
        </div>
      </div>
    </div>
  );
}
