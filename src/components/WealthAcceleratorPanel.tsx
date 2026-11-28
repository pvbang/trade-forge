import { useMemo, useState } from 'react';
import { History, Loader2 } from 'lucide-react';
import {
  simulateWealthAcceleration,
  type StrategyCompoundingStats,
  type WealthSimConfig,
} from '../engine/wealthAccelerator';
import type { CandleBar, SignalEvent, Timeframe } from '../types/trading';

interface WealthAcceleratorPanelProps {
  bars: CandleBar[];
  signals: SignalEvent[];
  indicatorName: string;
  symbol: string;
  interval: Timeframe;
  decimals: number;
  hasMoreHistory?: boolean;
  loadingMoreHistory?: boolean;
  onLoadMoreHistory?: () => void;
}

const CAPITAL_PRESETS = [
  { label: '$1K', value: 1000 },
  { label: '$10K', value: 10000 },
  { label: '$25K', value: 25000 },
  { label: '$100K', value: 100000 },
];

const TARGET_PRESETS = [
  { label: '$100K', value: 100000 },
  { label: '$1M', value: 1000000 },
  { label: '$5M', value: 5000000 },
];

function formatUsd(val: number): string {
  const abs = Math.abs(val);
  const sign = val < 0 ? '-' : '';
  if (abs >= 1_000_000) return `${sign}$${(abs / 1_000_000).toFixed(2)}M`;
  if (abs >= 100_000) return `${sign}$${(abs / 1_000).toFixed(1)}K`;
  return `${sign}$${abs.toLocaleString('en-US', {
    minimumFractionDigits: 0,
    maximumFractionDigits: 0,
  })}`;
}

function formatDate(unixSec: number): string {
  return new Date(unixSec * 1000).toLocaleString('en-US', {
    month: 'short',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  });
}

function MultiCurveComparisonSvg({
  startingCapital,
  flat,
  kelly,
  runner,
}: {
  startingCapital: number;
  flat: StrategyCompoundingStats;
  kelly: StrategyCompoundingStats;
  runner: StrategyCompoundingStats;
}) {
  const [hoverIdx, setHoverIdx] = useState<number | null>(null);

  const maxLen = Math.max(flat.curve.length, kelly.curve.length, runner.curve.length);
  if (maxLen < 2) {
    return (
      <div className="flex h-48 items-center justify-center text-xs text-slate-500 dark:text-slate-400">
        Need at least 2 historical trades on this window to render compounding curves. Click Load Older Bars to expand history.
      </div>
    );
  }

  const width = 680;
  const height = 192;
  const padLeft = 56;
  const padRight = 14;
  const padTop = 14;
  const padBottom = 22;

  const flatSeries = [startingCapital, ...flat.curve.map((p) => p.equity)];
  const kellySeries = [startingCapital, ...kelly.curve.map((p) => p.equity)];
  const runnerSeries = [startingCapital, ...runner.curve.map((p) => p.equity)];

  const allVals = [...flatSeries, ...kellySeries, ...runnerSeries];
  const minVal = Math.min(...allVals, startingCapital * 0.92);
  const maxVal = Math.max(...allVals, startingCapital * 1.08);
  const range = Math.max(maxVal - minVal, 1);

  const toX = (idx: number, total: number) =>
    padLeft + (idx / Math.max(1, total - 1)) * (width - padLeft - padRight);
  const toY = (v: number) =>
    height - padBottom - ((v - minVal) / range) * (height - padTop - padBottom);

  const buildPath = (series: number[]) =>
    series
      .map((v, i) => `${i === 0 ? 'M' : 'L'} ${toX(i, series.length).toFixed(1)} ${toY(v).toFixed(1)}`)
      .join(' ');

  const runnerPath = buildPath(runnerSeries);
  const kellyPath = buildPath(kellySeries);
  const flatPath = buildPath(flatSeries);
  const baseLineY = toY(startingCapital);

  const runnerArea = `${runnerPath} L ${toX(runnerSeries.length - 1, runnerSeries.length).toFixed(1)} ${(height - padBottom).toFixed(1)} L ${toX(0, runnerSeries.length).toFixed(1)} ${(height - padBottom).toFixed(1)} Z`;

  const gridLevels = [minVal, startingCapital, (minVal + maxVal) / 2, maxVal].filter(
    (v, idx, arr) => arr.findIndex((x) => Math.abs(x - v) < range * 0.08) === idx
  );

  const maxPoints = Math.max(flatSeries.length, kellySeries.length, runnerSeries.length);
  const activeIdx =
    hoverIdx !== null ? Math.max(0, Math.min(maxPoints - 1, hoverIdx)) : null;

  const getValAt = (series: number[], idx: number) =>
    series[Math.min(idx, series.length - 1)] ?? startingCapital;

  return (
    <div className="relative">
      <svg
        viewBox={`0 0 ${width} ${height}`}
        className="h-48 w-full select-none overflow-visible"
        onMouseLeave={() => setHoverIdx(null)}
        onMouseMove={(e) => {
          const rect = e.currentTarget.getBoundingClientRect();
          const relX = ((e.clientX - rect.left) / rect.width) * width;
          const ratio = Math.max(
            0,
            Math.min(1, (relX - padLeft) / (width - padLeft - padRight))
          );
          setHoverIdx(Math.round(ratio * (maxPoints - 1)));
        }}
      >
        {gridLevels.map((lv, idx) => {
          const y = toY(lv);
          const isStart = Math.abs(lv - startingCapital) < 1e-6;
          return (
            <g key={idx}>
              <line
                x1={padLeft}
                y1={y}
                x2={width - padRight}
                y2={y}
                stroke="currentColor"
                className={
                  isStart
                    ? 'text-slate-400/70 dark:text-slate-600'
                    : 'text-slate-200 dark:text-[#1E2638]'
                }
                strokeDasharray={isStart ? '3 3' : undefined}
                strokeWidth="1"
              />
              <text
                x={padLeft - 6}
                y={y + 3}
                textAnchor="end"
                className="fill-slate-500 font-mono text-[9px] tabular-nums dark:fill-slate-400"
              >
                {formatUsd(lv)}
              </text>
            </g>
          );
        })}

        {/* Baseline */}
        <line
          x1={padLeft}
          y1={baseLineY}
          x2={width - padRight}
          y2={baseLineY}
          stroke="currentColor"
          className="text-slate-300 dark:text-slate-700"
          strokeDasharray="3 3"
          strokeWidth="1"
        />

        {/* Runner fill */}
        <path d={runnerArea} fill="#E5A93B" fillOpacity="0.10" />

        {/* Flat Risk (Slate/Blue) */}
        <path
          d={flatPath}
          fill="none"
          stroke="#64748B"
          strokeWidth="1.5"
          strokeLinejoin="round"
        />

        {/* Conviction-Kelly (Emerald) */}
        <path
          d={kellyPath}
          fill="none"
          stroke="#089981"
          strokeWidth="1.9"
          strokeLinejoin="round"
        />

        {/* Macro Asymmetric Runner (Gold) */}
        <path
          d={runnerPath}
          fill="none"
          stroke="#E5A93B"
          strokeWidth="2.3"
          strokeLinejoin="round"
        />

        {/* End dots */}
        <circle
          cx={toX(flatSeries.length - 1, flatSeries.length)}
          cy={toY(flatSeries[flatSeries.length - 1])}
          r="2.5"
          fill="#64748B"
        />
        <circle
          cx={toX(kellySeries.length - 1, kellySeries.length)}
          cy={toY(kellySeries[kellySeries.length - 1])}
          r="3"
          fill="#089981"
        />
        <circle
          cx={toX(runnerSeries.length - 1, runnerSeries.length)}
          cy={toY(runnerSeries[runnerSeries.length - 1])}
          r="3.5"
          fill="#E5A93B"
        />

        {/* Interactive hover crosshair */}
        {activeIdx !== null && (
          <line
            x1={toX(activeIdx, maxPoints)}
            y1={padTop}
            x2={toX(activeIdx, maxPoints)}
            y2={height - padBottom}
            stroke="#E5A93B"
            strokeOpacity="0.6"
            strokeDasharray="2 2"
            strokeWidth="1"
          />
        )}

        {/* Axis endpoints */}
        <text
          x={padLeft}
          y={height - 4}
          className="fill-slate-500 font-mono text-[9px] dark:fill-slate-400"
        >
          Trade #0
        </text>
        <text
          x={width - padRight}
          y={height - 4}
          textAnchor="end"
          className="fill-slate-500 font-mono text-[9px] tabular-nums dark:fill-slate-400"
        >
          Trade #{maxPoints - 1}
        </text>
      </svg>

      {activeIdx !== null && (
        <div className="mt-1 flex flex-wrap items-center justify-between gap-2 border-t border-slate-200 pt-1.5 font-mono text-[11px] tabular-nums dark:border-[#1E2638]">
          <span className="text-slate-500 dark:text-slate-400">
            Trade #{activeIdx}
          </span>
          <div className="flex flex-wrap items-center gap-4">
            <span className="text-slate-600 dark:text-slate-300">
              Flat: {formatUsd(getValAt(flatSeries, activeIdx))}
            </span>
            <span className="text-emerald-600 dark:text-emerald-400">
              Kelly: {formatUsd(getValAt(kellySeries, activeIdx))}
            </span>
            <span className="font-semibold text-[#B87D14] dark:text-[#E5A93B]">
              Runner: {formatUsd(getValAt(runnerSeries, activeIdx))}
            </span>
          </div>
        </div>
      )}
    </div>
  );
}

export default function WealthAcceleratorPanel({
  bars,
  signals,
  indicatorName,
  symbol,
  interval,
  decimals,
  hasMoreHistory = false,
  loadingMoreHistory = false,
  onLoadMoreHistory,
}: WealthAcceleratorPanelProps) {
  const [startingCapital, setStartingCapital] = useState<number>(10000);
  const [baseRiskPct, setBaseRiskPct] = useState<number>(1.5);
  const [targetCapital, setTargetCapital] = useState<number>(1000000);
  const [trailAtrMult, setTrailAtrMult] = useState<number>(3.0);
  const [activeLogStrat, setActiveLogStrat] = useState<
    'macroRunner' | 'convictionKelly' | 'flat'
  >('macroRunner');

  const config: WealthSimConfig = useMemo(
    () => ({
      startingCapital,
      baseRiskPct,
      targetCapital,
      trailAtrMult,
      trailActivateR: 2.5,
      maxRiskCapPct: Math.min(6.0, baseRiskPct * 2.5),
      slippageR: 0.04,
    }),
    [startingCapital, baseRiskPct, targetCapital, trailAtrMult]
  );

  const result = useMemo(
    () => simulateWealthAcceleration(bars, signals, config),
    [bars, signals, config]
  );

  const { flat, convictionKelly, macroRunner } = result.strategies;
  const stratList = [macroRunner, convictionKelly, flat];
  const inspected = result.strategies[activeLogStrat];

  return (
    <div className="flex flex-col gap-5">
      {/* Header & History Action */}
      <div className="flex flex-wrap items-center justify-between gap-3 border-b border-slate-200 pb-4 dark:border-[#1E2638]">
        <div>
          <h3 className="font-display text-sm font-semibold text-slate-900 dark:text-slate-100">
            Conviction-Kelly &amp; Asymmetric Wealth Engine — {indicatorName}
          </h3>
          <p className="mt-0.5 text-xs text-slate-500 dark:text-slate-400">
            {symbol} · {interval.toUpperCase()} · {bars.length.toLocaleString()} causal bars ·{' '}
            {signals.length} signals · Next-bar open fill · 0.04R slippage · Anti-ruin DD throttle
          </p>
        </div>

        {onLoadMoreHistory && (
          <button
            type="button"
            disabled={!hasMoreHistory || loadingMoreHistory}
            onClick={onLoadMoreHistory}
            className="inline-flex min-h-[34px] items-center gap-1.5 rounded-md border border-slate-300 px-3 text-xs font-medium text-slate-700 transition-colors hover:bg-slate-100 disabled:opacity-45 whitespace-nowrap shrink-0 dark:border-[#243047] dark:text-slate-200 dark:hover:bg-[#1A2233]"
          >
            {loadingMoreHistory ? (
              <Loader2 className="h-3.5 w-3.5 animate-spin text-[#E5A93B]" />
            ) : (
              <History className="h-3.5 w-3.5 text-[#E5A93B]" />
            )}
            <span>
              {loadingMoreHistory
                ? 'Loading...'
                : hasMoreHistory
                  ? '+ Load 2,000 Older Bars'
                  : 'Max History Loaded'}
            </span>
          </button>
        )}
      </div>

      {/* Interactive Capital, Target & Risk Controls */}
      <div className="flex flex-wrap items-center justify-between gap-4 text-xs">
        <div className="flex flex-wrap items-center gap-4">
          <div className="flex items-center gap-2">
            <span className="text-slate-500 dark:text-slate-400">Start</span>
            <div className="inline-flex items-center rounded-md border border-slate-200 bg-slate-100 p-0.5 dark:border-[#243047] dark:bg-[#0B0E14]">
              {CAPITAL_PRESETS.map((p) => (
                <button
                  key={p.value}
                  type="button"
                  onClick={() => setStartingCapital(p.value)}
                  className={`rounded px-2.5 py-1 font-mono text-[11px] font-medium transition-colors whitespace-nowrap shrink-0 ${
                    startingCapital === p.value
                      ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                      : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                  }`}
                >
                  {p.label}
                </button>
              ))}
            </div>
          </div>

          <div className="flex items-center gap-2">
            <span className="text-slate-500 dark:text-slate-400">Target</span>
            <div className="inline-flex items-center rounded-md border border-slate-200 bg-slate-100 p-0.5 dark:border-[#243047] dark:bg-[#0B0E14]">
              {TARGET_PRESETS.map((p) => (
                <button
                  key={p.value}
                  type="button"
                  onClick={() => setTargetCapital(p.value)}
                  className={`rounded px-2.5 py-1 font-mono text-[11px] font-medium transition-colors whitespace-nowrap shrink-0 ${
                    targetCapital === p.value
                      ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                      : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                  }`}
                >
                  {p.label}
                </button>
              ))}
            </div>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-4">
          <label className="flex items-center gap-2 text-slate-600 dark:text-slate-300">
            <span className="whitespace-nowrap">Base Risk</span>
            <input
              type="range"
              min="0.5"
              max="3.5"
              step="0.25"
              value={baseRiskPct}
              onChange={(e) => setBaseRiskPct(Number(e.target.value))}
              className="w-24 accent-[#E5A93B]"
            />
            <span className="w-11 font-mono font-semibold tabular-nums text-slate-900 dark:text-slate-100">
              {baseRiskPct.toFixed(2)}%
            </span>
          </label>

          <label className="flex items-center gap-2 text-slate-600 dark:text-slate-300">
            <span className="whitespace-nowrap">Trail ATR</span>
            <input
              type="range"
              min="2.0"
              max="4.5"
              step="0.25"
              value={trailAtrMult}
              onChange={(e) => setTrailAtrMult(Number(e.target.value))}
              className="w-24 accent-[#E5A93B]"
            />
            <span className="w-10 font-mono font-semibold tabular-nums text-slate-900 dark:text-slate-100">
              {trailAtrMult.toFixed(2)}×
            </span>
          </label>
        </div>
      </div>

      {/* 3-Strategy Comparison Strip (Flat Hairline Columns — Zero Nested Cards) */}
      <div className="grid grid-cols-1 gap-4 border-t border-slate-200 pt-4 md:grid-cols-3 dark:border-[#1E2638]">
        {stratList.map((st) => {
          const isPositive = st.netReturnPct >= 0;
          const accent =
            st.id === 'macroRunner'
              ? 'text-[#B87D14] dark:text-[#E5A93B]'
              : st.id === 'convictionKelly'
                ? 'text-emerald-600 dark:text-emerald-400'
                : 'text-slate-700 dark:text-slate-300';
          return (
            <div
              key={st.id}
              className="flex flex-col justify-between gap-2 border-b border-slate-200 pb-3 md:border-b-0 md:border-r md:pr-4 md:pb-0 last:border-0 dark:border-[#1E2638]"
            >
              <div>
                <div className={`font-display text-xs font-semibold ${accent}`}>
                  {st.name}
                </div>
                <div className="text-[11px] text-slate-500 dark:text-slate-400">
                  {st.subtitle}
                </div>
              </div>

              <div className="flex items-baseline justify-between gap-2">
                <span className="font-mono text-xl font-bold tabular-nums text-slate-900 dark:text-slate-100">
                  {formatUsd(st.endingEquity)}
                </span>
                <span
                  className={`font-mono text-xs font-semibold tabular-nums ${
                    isPositive
                      ? 'text-emerald-600 dark:text-emerald-400'
                      : 'text-red-600 dark:text-red-400'
                  }`}
                >
                  {isPositive ? '+' : ''}
                  {st.netReturnPct.toFixed(1)}% ({st.multiplier.toFixed(2)}×)
                </span>
              </div>

              <div className="grid grid-cols-3 gap-2 font-mono text-[11px] tabular-nums text-slate-600 dark:text-slate-400">
                <div>
                  <div className="font-sans text-[10px] text-slate-400 dark:text-slate-500">
                    Max DD
                  </div>
                  <div className="font-semibold text-slate-800 dark:text-slate-200">
                    -{st.maxDrawdownPct.toFixed(1)}%
                  </div>
                </div>
                <div>
                  <div className="font-sans text-[10px] text-slate-400 dark:text-slate-500">
                    Exp / Best
                  </div>
                  <div className="font-semibold text-slate-800 dark:text-slate-200">
                    {st.expectancyR >= 0 ? '+' : ''}
                    {st.expectancyR.toFixed(2)}R / +{st.bestTradeR.toFixed(1)}R
                  </div>
                </div>
                <div>
                  <div className="font-sans text-[10px] text-slate-400 dark:text-slate-500">
                    To {formatUsd(targetCapital)}
                  </div>
                  <div className="font-semibold text-slate-800 dark:text-slate-200">
                    {st.tradesToTarget !== null
                      ? `~${st.tradesToTarget.toLocaleString()} tr`
                      : 'N/A (g ≤ 0)'}
                  </div>
                </div>
              </div>
            </div>
          );
        })}
      </div>

      {/* Multi-Curve Compounding Trajectory Chart */}
      <div className="border-t border-slate-200 pt-4 dark:border-[#1E2638]">
        <div className="mb-2 flex flex-wrap items-center justify-between gap-2 text-xs">
          <span className="font-medium text-slate-700 dark:text-slate-300">
            Realized Equity Compounding Curve (Hover to inspect each trade)
          </span>
          <div className="flex flex-wrap items-center gap-4 font-mono text-[11px] tabular-nums">
            <span className="text-[#B87D14] dark:text-[#E5A93B]">
              ━ Hybrid Runner ({formatUsd(macroRunner.endingEquity)})
            </span>
            <span className="text-emerald-600 dark:text-emerald-400">
              ━ Conviction-Kelly ({formatUsd(convictionKelly.endingEquity)})
            </span>
            <span className="text-slate-500 dark:text-slate-400">
              ━ Flat {baseRiskPct.toFixed(1)}% ({formatUsd(flat.endingEquity)})
            </span>
          </div>
        </div>

        <MultiCurveComparisonSvg
          startingCapital={startingCapital}
          flat={flat}
          kelly={convictionKelly}
          runner={macroRunner}
        />
      </div>

      {/* Empirical Kelly & Risk-of-Ruin Governance Matrix */}
      <div className="border-t border-slate-200 pt-4 dark:border-[#1E2638]">
        <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
          <h4 className="font-display text-xs font-semibold text-slate-900 dark:text-slate-100">
            Kelly Criterion &amp; Risk-of-Ruin Telemetry
          </h4>
          <span className="text-[11px] text-slate-500 dark:text-slate-400">
            Geometric growth rate g% computed directly from realized compounding curve
          </span>
        </div>

        <div className="overflow-x-auto">
          <table className="w-full border-collapse text-left text-xs">
            <thead>
              <tr className="border-b border-slate-200 text-slate-500 dark:border-[#1E2638] dark:text-slate-400">
                <th className="py-2 pr-3 font-medium">Execution Model</th>
                <th className="py-2 pr-3 text-right font-medium">Trades</th>
                <th className="py-2 pr-3 text-right font-medium">Win Rate</th>
                <th className="py-2 pr-3 text-right font-medium">PF</th>
                <th className="py-2 pr-3 text-right font-medium">Avg Risk</th>
                <th className="py-2 pr-3 text-right font-medium">¼ Kelly / ½ Kelly</th>
                <th className="py-2 pr-3 text-right font-medium">Calmar</th>
                <th className="py-2 text-right font-medium">Geo Growth / Trade</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100 font-mono tabular-nums dark:divide-[#1E2638]/70">
              {stratList.map((st) => (
                <tr key={st.id} className="hover:bg-slate-50/70 dark:hover:bg-[#161C2C]/60">
                  <td className="py-2 pr-3 font-sans font-medium text-slate-900 dark:text-slate-100">
                    {st.name}
                  </td>
                  <td className="py-2 pr-3 text-right text-slate-600 dark:text-slate-300">
                    {st.totalTrades}
                  </td>
                  <td className="py-2 pr-3 text-right text-slate-600 dark:text-slate-300">
                    {st.winRatePct.toFixed(1)}%
                  </td>
                  <td className="py-2 pr-3 text-right text-slate-900 dark:text-slate-100">
                    {st.profitFactor.toFixed(2)}
                  </td>
                  <td className="py-2 pr-3 text-right text-slate-600 dark:text-slate-300">
                    {st.avgRiskPct.toFixed(2)}%
                  </td>
                  <td className="py-2 pr-3 text-right text-slate-900 dark:text-slate-100">
                    {st.quarterKellyPct.toFixed(1)}% / {st.halfKellyPct.toFixed(1)}%
                  </td>
                  <td className="py-2 pr-3 text-right text-slate-700 dark:text-slate-300">
                    {st.calmarRatio.toFixed(2)}
                  </td>
                  <td
                    className={`py-2 text-right font-semibold ${
                      st.geoGrowthPerTradePct >= 0
                        ? 'text-emerald-600 dark:text-emerald-400'
                        : 'text-red-600 dark:text-red-400'
                    }`}
                  >
                    {st.geoGrowthPerTradePct >= 0 ? '+' : ''}
                    {st.geoGrowthPerTradePct.toFixed(2)}%
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>

      {/* Compounded Execution Ledger */}
      <div className="border-t border-slate-200 pt-4 dark:border-[#1E2638]">
        <div className="mb-2.5 flex flex-wrap items-center justify-between gap-2">
          <h4 className="font-display text-xs font-semibold text-slate-900 dark:text-slate-100">
            Compounded Position Ledger ({inspected.trades.length})
          </h4>
          <div className="inline-flex items-center rounded-md border border-slate-200 bg-slate-100 p-0.5 text-[11px] dark:border-[#243047] dark:bg-[#0B0E14]">
            {(
              [
                { id: 'macroRunner', label: 'Hybrid Runner' },
                { id: 'convictionKelly', label: 'Conviction-Kelly' },
                { id: 'flat', label: 'Flat Risk' },
              ] as const
            ).map((opt) => (
              <button
                key={opt.id}
                type="button"
                onClick={() => setActiveLogStrat(opt.id)}
                className={`rounded px-2.5 py-1 font-medium transition-colors whitespace-nowrap shrink-0 ${
                  activeLogStrat === opt.id
                    ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                    : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                }`}
              >
                {opt.label}
              </button>
            ))}
          </div>
        </div>

        {inspected.trades.length === 0 ? (
          <p className="py-4 text-xs text-slate-500 dark:text-slate-400">
            No trades triggered on the current chart window. Load older historical bars or switch timeframe.
          </p>
        ) : (
          <div className="max-h-64 overflow-auto">
            <table className="w-full border-collapse text-left text-xs">
              <thead className="sticky top-0 bg-slate-50 text-slate-500 dark:bg-[#161C2C] dark:text-slate-400">
                <tr className="border-b border-slate-200 dark:border-[#1E2638]">
                  <th className="py-2 pr-3 font-medium">#</th>
                  <th className="py-2 pr-3 font-medium">Side</th>
                  <th className="py-2 pr-3 font-medium">Entry Time</th>
                  <th className="py-2 pr-3 text-right font-medium">Certainty</th>
                  <th className="py-2 pr-3 text-right font-medium">Risk %</th>
                  <th className="hidden py-2 pr-3 text-right font-medium md:table-cell">Entry → Exit</th>
                  <th className="py-2 pr-3 font-medium">Exit</th>
                  <th className="py-2 pr-3 text-right font-medium">Net R</th>
                  <th className="py-2 text-right font-medium">Equity</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100 font-mono tabular-nums dark:divide-[#1E2638]/70">
                {inspected.trades.slice(0, 60).map((t) => (
                  <tr
                    key={t.id}
                    className="hover:bg-slate-50/70 dark:hover:bg-[#161C2C]/60"
                  >
                    <td className="py-2 pr-3 text-slate-500 dark:text-slate-400">{t.id}</td>
                    <td
                      className={`py-2 pr-3 font-sans font-semibold ${
                        t.side === 'LONG'
                          ? 'text-emerald-600 dark:text-emerald-400'
                          : 'text-red-600 dark:text-red-400'
                      }`}
                    >
                      {t.side}
                    </td>
                    <td className="py-2 pr-3 text-slate-600 dark:text-slate-300">
                      {formatDate(t.entryTime)}
                    </td>
                    <td className="py-2 pr-3 text-right text-slate-700 dark:text-slate-300">
                      {t.confidencePct}%
                    </td>
                    <td className="py-2 pr-3 text-right text-[#B87D14] dark:text-[#E5A93B]">
                      {t.riskPct.toFixed(2)}%
                    </td>
                    <td className="hidden py-2 pr-3 text-right text-slate-600 md:table-cell dark:text-slate-300">
                      {t.entryPrice.toFixed(decimals)} → {t.exitPrice.toFixed(decimals)}
                    </td>
                    <td className="py-2 pr-3 font-sans text-slate-600 dark:text-slate-300">
                      {t.outcome === 'TRAIL'
                        ? '50% TP + Trail'
                        : t.outcome === 'TP'
                          ? 'Target Hit'
                          : t.outcome === 'SL'
                            ? 'Stop Hit'
                            : t.outcome === 'FLIP'
                              ? 'Signal Flip'
                              : 'Open'}
                    </td>
                    <td
                      className={`py-2 pr-3 text-right font-semibold ${
                        t.rMultiple >= 0
                          ? 'text-emerald-600 dark:text-emerald-400'
                          : 'text-red-600 dark:text-red-400'
                      }`}
                    >
                      {t.rMultiple >= 0 ? '+' : ''}
                      {t.rMultiple.toFixed(2)}R
                    </td>
                    <td className="py-2 text-right font-semibold text-slate-900 dark:text-slate-100">
                      {formatUsd(t.equityAfter)}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
}
