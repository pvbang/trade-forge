import { useEffect, useState } from 'react';
import { Code2, Layers, Check, Plus, RefreshCw } from 'lucide-react';
import { executePineIndicator } from '../engine/pineRuntime';
import { runBacktest } from '../engine/backtester';
import type {
  BacktestMetrics,
  CandleBar,
  IndicatorDef,
  PineEngine,
  Timeframe,
} from '../types/trading';

interface IndicatorsHubViewProps {
  indicators: IndicatorDef[];
  enabledIds: string[];
  onToggleIndicator: (id: string) => void;
  onOpenInStudio: (id: string) => void;
  onOpenKnowledgeFile: (filename: string) => void;
  bars: CandleBar[];
  symbol: string;
  interval: Timeframe;
  engine: PineEngine;
}

export default function IndicatorsHubView({
  indicators,
  enabledIds,
  onToggleIndicator,
  onOpenInStudio,
  onOpenKnowledgeFile,
  bars,
  symbol,
  interval,
  engine,
}: IndicatorsHubViewProps) {
  const [categoryFilter, setCategoryFilter] = useState<string>('All');
  const [benchmarks, setBenchmarks] = useState<
    Record<string, { metrics: BacktestMetrics; executionMs: number; signals: number }>
  >({});
  const [isEvaluating, setIsEvaluating] = useState<boolean>(false);

  const categories = ['All', ...Array.from(new Set(indicators.map((i) => i.category)))];

  useEffect(() => {
    let cancelled = false;
    async function evaluateAll() {
      if (bars.length < 30) return;
      setIsEvaluating(true);
      const next: Record<
        string,
        { metrics: BacktestMetrics; executionMs: number; signals: number }
      > = {};

      for (const ind of indicators) {
        if (cancelled) return;
        const res = await executePineIndicator(ind, bars, engine);
        if (res.ok) {
          const bt = runBacktest(
            bars,
            res.signals,
            {
              indicatorId: ind.id,
              indicatorName: ind.name,
              symbol,
              interval,
            },
            {
              riskReward: ind.defaultRiskReward,
              atrStopMult: ind.defaultAtrStopMult,
            }
          );
          next[ind.id] = {
            metrics: bt,
            executionMs: res.executionMs,
            signals: res.signals.length,
          };
        }
      }

      if (!cancelled) {
        setBenchmarks(next);
        setIsEvaluating(false);
      }
    }

    evaluateAll();
    return () => {
      cancelled = true;
    };
  }, [indicators, bars, symbol, interval, engine]);

  const visibleIndicators =
    categoryFilter === 'All'
      ? indicators
      : indicators.filter((i) => i.category === categoryFilter);

  return (
    <div className="flex flex-col gap-6">
      {/* Header & Category Filter */}
      <div className="flex flex-wrap items-end justify-between gap-4 border-b border-slate-200 pb-5 dark:border-[#1E2638]">
        <div className="max-w-2xl">
          <h2 className="font-display text-2xl font-bold tracking-tight text-slate-900 dark:text-slate-100">
            Elite Pine Script v5 Indicators
          </h2>
          <p className="mt-1.5 text-sm leading-relaxed text-slate-600 dark:text-slate-400">
            Synthesized from 60+ institutional price action, SMC/ICT, liquidity, and J.P. Morgan systematic sources. Every metric below is live-evaluated right now on{' '}
            <span className="font-mono font-medium text-slate-900 dark:text-slate-200">
              {symbol} ({interval.toUpperCase()})
            </span>{' '}
            via {engine === 'resin' ? 'Resin v5/v6' : 'PineTS'} — stack unlimited indicators simultaneously on the terminal.
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-1 rounded-lg bg-slate-100 p-1 dark:bg-[#111622]">
          {categories.map((cat) => (
            <button
              key={cat}
              type="button"
              onClick={() => setCategoryFilter(cat)}
              className={`rounded-md px-3 py-1.5 text-xs font-medium transition-colors whitespace-nowrap shrink-0 ${
                categoryFilter === cat
                  ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-slate-100'
                  : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
              }`}
            >
              {cat}
            </button>
          ))}
        </div>
      </div>

      {/* Live Multi-Indicator Comparison Matrix */}
      <div className="rounded-lg border border-slate-200 bg-white dark:border-[#1E2638] dark:bg-[#111622]">
        <div className="flex items-center justify-between border-b border-slate-200 px-5 py-3.5 dark:border-[#1E2638]">
          <h3 className="font-display text-sm font-semibold text-slate-900 dark:text-slate-100">
            Live Quantitative Evaluation Matrix ({symbol} · {interval.toUpperCase()} · {bars.length} bars)
          </h3>
          <span className="inline-flex items-center gap-1.5 text-xs text-slate-500 dark:text-slate-400">
            {isEvaluating && <RefreshCw className="h-3.5 w-3.5 animate-spin" />}
            {isEvaluating ? 'Running live Pine evaluation...' : 'Non-repainting next-bar-open backtest'}
          </span>
        </div>
        <div className="overflow-x-auto">
          <table className="w-full border-collapse text-left text-xs">
            <thead>
              <tr className="border-b border-slate-200 bg-slate-50 text-slate-500 dark:border-[#1E2638] dark:bg-[#161C2C] dark:text-slate-400">
                <th className="px-5 py-2.5 font-medium">Indicator</th>
                <th className="px-3 py-2.5 font-medium">Pane</th>
                <th className="px-3 py-2.5 text-right font-medium">Trades</th>
                <th className="px-3 py-2.5 text-right font-medium">Win Rate</th>
                <th className="px-3 py-2.5 text-right font-medium">Profit Factor</th>
                <th className="px-3 py-2.5 text-right font-medium">Expectancy</th>
                <th className="px-3 py-2.5 text-right font-medium">Net R</th>
                <th className="px-5 py-2.5 text-right font-medium">Runtime</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100 dark:divide-[#1E2638]/70">
              {visibleIndicators.map((ind) => {
                const bm = benchmarks[ind.id];
                const m = bm?.metrics;
                return (
                  <tr
                    key={ind.id}
                    className="hover:bg-slate-50/70 dark:hover:bg-[#161C2C]/60"
                  >
                    <td className="px-5 py-3 font-medium text-slate-900 dark:text-slate-100">
                      {ind.name}
                    </td>
                    <td className="px-3 py-3 text-slate-500 dark:text-slate-400">
                      {ind.overlay ? 'Price Overlay' : 'Lower Oscillator'}
                    </td>
                    <td className="px-3 py-3 text-right font-mono tabular-nums text-slate-700 dark:text-slate-300">
                      {m ? m.totalTrades : '—'}
                    </td>
                    <td className="px-3 py-3 text-right font-mono tabular-nums text-slate-900 dark:text-slate-100">
                      {m ? `${m.winRate.toFixed(1)}%` : '—'}
                    </td>
                    <td
                      className={`px-3 py-3 text-right font-mono font-semibold tabular-nums ${
                        !m
                          ? 'text-slate-400'
                          : m.profitFactor >= 1.3
                            ? 'text-emerald-600 dark:text-emerald-400'
                            : m.profitFactor >= 1.0
                              ? 'text-amber-600 dark:text-amber-400'
                              : 'text-red-600 dark:text-red-400'
                      }`}
                    >
                      {m ? m.profitFactor.toFixed(2) : '—'}
                    </td>
                    <td
                      className={`px-3 py-3 text-right font-mono tabular-nums ${
                        !m
                          ? 'text-slate-400'
                          : m.expectancyR >= 0
                            ? 'text-emerald-600 dark:text-emerald-400'
                            : 'text-red-600 dark:text-red-400'
                      }`}
                    >
                      {m ? `${m.expectancyR >= 0 ? '+' : ''}${m.expectancyR.toFixed(2)}R` : '—'}
                    </td>
                    <td
                      className={`px-3 py-3 text-right font-mono font-semibold tabular-nums ${
                        !m
                          ? 'text-slate-400'
                          : m.netR >= 0
                            ? 'text-emerald-600 dark:text-emerald-400'
                            : 'text-red-600 dark:text-red-400'
                      }`}
                    >
                      {m ? `${m.netR >= 0 ? '+' : ''}${m.netR.toFixed(2)}R` : '—'}
                    </td>
                    <td className="px-5 py-3 text-right font-mono tabular-nums text-slate-500 dark:text-slate-400">
                      {bm ? `${bm.executionMs}ms` : '—'}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </div>

      {/* Indicator Architecture Cards (Clean single-elevation, zero-pill metadata) */}
      <div className="grid grid-cols-1 gap-5 lg:grid-cols-2">
        {visibleIndicators.map((ind) => {
          const isEnabled = enabledIds.includes(ind.id);
          const bm = benchmarks[ind.id];
          const m = bm?.metrics;

          return (
            <article
              key={ind.id}
              className="flex flex-col justify-between rounded-lg border border-slate-200 bg-white p-6 dark:border-[#1E2638] dark:bg-[#111622]"
            >
              <div>
                <div className="flex items-start justify-between gap-4">
                  <div>
                    <div className="text-xs text-slate-500 dark:text-slate-400">
                      {ind.category} · {ind.overlay ? 'Main Chart Overlay' : 'Lower Pane Oscillator'} · {ind.timeframes}
                    </div>
                    <h3 className="mt-1 font-display text-lg font-semibold text-slate-900 dark:text-slate-100">
                      {ind.name}
                    </h3>
                  </div>

                  {m && (
                    <div className="text-right font-mono tabular-nums">
                      <div
                        className={`text-base font-bold ${
                          m.netR >= 0
                            ? 'text-emerald-600 dark:text-emerald-400'
                            : 'text-red-600 dark:text-red-400'
                        }`}
                      >
                        {m.netR >= 0 ? '+' : ''}
                        {m.netR.toFixed(2)}R
                      </div>
                      <div className="text-[11px] text-slate-500 dark:text-slate-400">
                        PF {m.profitFactor.toFixed(2)} · WR {m.winRate.toFixed(0)}%
                      </div>
                    </div>
                  )}
                </div>

                <p className="mt-3 text-sm leading-relaxed text-slate-600 dark:text-slate-300">
                  {ind.thesis}
                </p>

                <div className="mt-4 border-t border-slate-100 pt-3 text-xs text-slate-600 dark:border-[#1E2638] dark:text-slate-400">
                  <span className="font-semibold text-slate-900 dark:text-slate-200">
                    Optimal Domain:{' '}
                  </span>
                  {ind.bestFor}
                </div>

                {ind.knowledgeSources.length > 0 && (
                  <div className="mt-2.5 flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-slate-500 dark:text-slate-400">
                    <span className="font-medium text-slate-700 dark:text-slate-300">
                      Derived from:
                    </span>
                    {ind.knowledgeSources.map((src, idx) => (
                      <span key={src} className="inline-flex items-center gap-2">
                        {src.endsWith('.md') ? (
                          <button
                            type="button"
                            onClick={() => onOpenKnowledgeFile(src)}
                            className="font-mono text-[11px] text-[#B87D14] hover:underline dark:text-[#E5A93B]"
                          >
                            {src}
                          </button>
                        ) : (
                          <span className="font-mono text-[11px] text-slate-500 dark:text-slate-400">
                            {src}
                          </span>
                        )}
                        {idx < ind.knowledgeSources.length - 1 && (
                          <span aria-hidden="true">·</span>
                        )}
                      </span>
                    ))}
                  </div>
                )}
              </div>

              <div className="mt-5 flex flex-wrap items-center justify-between gap-3 border-t border-slate-100 pt-4 dark:border-[#1E2638]">
                <button
                  type="button"
                  onClick={() => onToggleIndicator(ind.id)}
                  className={`inline-flex items-center gap-1.5 rounded-md px-3.5 py-2 text-xs font-semibold transition-colors whitespace-nowrap shrink-0 ${
                    isEnabled
                      ? 'bg-emerald-600 text-white hover:bg-emerald-700'
                      : 'bg-slate-900 text-white hover:bg-slate-800 dark:bg-[#E5A93B] dark:text-slate-950 dark:hover:bg-[#d89b2d]'
                  }`}
                >
                  {isEnabled ? (
                    <>
                      <Check className="h-3.5 w-3.5" />
                      Active on Chart
                    </>
                  ) : (
                    <>
                      <Plus className="h-3.5 w-3.5" />
                      Stack on Chart
                    </>
                  )}
                </button>

                <button
                  type="button"
                  onClick={() => onOpenInStudio(ind.id)}
                  className="inline-flex items-center gap-1.5 rounded-md border border-slate-300 px-3.5 py-2 text-xs font-medium text-slate-700 hover:bg-slate-50 dark:border-[#2A354D] dark:text-slate-200 dark:hover:bg-[#161C2C] whitespace-nowrap shrink-0"
                >
                  <Code2 className="h-3.5 w-3.5" />
                  Edit .pine & Backtest
                </button>
              </div>
            </article>
          );
        })}
      </div>

      {/* Stacking Tip */}
      <div className="flex flex-wrap items-center justify-between gap-3 rounded-lg border border-slate-200 bg-slate-50 px-5 py-3.5 text-xs text-slate-600 dark:border-[#1E2638] dark:bg-[#111622] dark:text-slate-400">
        <span className="inline-flex items-center gap-2">
          <Layers className="h-4 w-4 text-[#E5A93B]" />
          <span>
            Recommended institutional stack: pair 1 Price Overlay (e.g. Kinetic FVG + OTE or Apex Liquidity Reclaim) with 1 Lower Oscillator (Order Flow Delta or Multi-Factor Alpha Index) for orthogonal confluence.
          </span>
        </span>
        <span className="font-mono text-slate-500">
          {enabledIds.length} active on terminal
        </span>
      </div>
    </div>
  );
}
