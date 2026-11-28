import { Eye, EyeOff, History, Loader2, Crosshair } from 'lucide-react';
import type { BacktestMetrics, BacktestTrade, TpSlProfile } from '../types/trading';

interface BacktestPanelProps {
  metrics: BacktestMetrics | null;
  decimals: number;
  riskReward: number;
  atrStopMult: number;
  onRiskRewardChange: (v: number) => void;
  onAtrStopMultChange: (v: number) => void;
  slTpMode?: 'structural' | 'fixed_rr';
  onSlTpModeChange?: (mode: 'structural' | 'fixed_rr') => void;
  tpSlProfile?: TpSlProfile;
  onTpSlProfileChange?: (profile: TpSlProfile) => void;
  barsCount?: number;
  hasMoreHistory?: boolean;
  loadingMoreHistory?: boolean;
  onLoadMoreHistory?: () => void;
  showBacktestOnChart?: boolean;
  onToggleBacktestOnChart?: () => void;
  selectedTradeId?: number | null;
  onSelectTrade?: (trade: BacktestTrade) => void;
}

function formatTime(unixSec: number): string {
  const d = new Date(unixSec * 1000);
  return d.toLocaleString('en-US', {
    month: 'short',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  });
}

function EquityAndDrawdownSvg({
  curve,
}: {
  curve: Array<{ time: number; equityR: number; drawdownR: number }>;
}) {
  if (curve.length < 2) {
    return (
      <div className="flex h-40 items-center justify-center text-xs text-slate-500 dark:text-slate-400">
        Need at least 2 closed trades to render cumulative equity &amp; drawdown curve.
      </div>
    );
  }

  const width = 560;
  const eqHeight = 112;
  const ddHeight = 44;
  const totalHeight = eqHeight + ddHeight + 8;
  const padX = 10;
  const padY = 10;

  const eqValues = [0, ...curve.map((c) => c.equityR)];
  const ddValues = [0, ...curve.map((c) => c.drawdownR)];

  const minEq = Math.min(...eqValues, -0.5);
  const maxEq = Math.max(...eqValues, 0.5);
  const eqRange = Math.max(maxEq - minEq, 1);

  const maxDd = Math.max(...ddValues, 1);

  const toX = (idx: number) => padX + (idx / (eqValues.length - 1)) * (width - padX * 2);
  const toEqY = (v: number) => eqHeight - padY - ((v - minEq) / eqRange) * (eqHeight - padY * 2);

  const ddTop = eqHeight + 8;
  const toDdY = (dd: number) => ddTop + (dd / maxDd) * (ddHeight - 6);

  const zeroY = toEqY(0);
  const eqPath = eqValues
    .map((v, idx) => `${idx === 0 ? 'M' : 'L'} ${toX(idx).toFixed(1)} ${toEqY(v).toFixed(1)}`)
    .join(' ');
  const eqArea = `${eqPath} L ${toX(eqValues.length - 1).toFixed(1)} ${zeroY.toFixed(1)} L ${toX(0).toFixed(1)} ${zeroY.toFixed(1)} Z`;

  const ddPath = ddValues
    .map((v, idx) => `${idx === 0 ? 'M' : 'L'} ${toX(idx).toFixed(1)} ${toDdY(v).toFixed(1)}`)
    .join(' ');
  const ddArea = `${ddPath} L ${toX(ddValues.length - 1).toFixed(1)} ${ddTop.toFixed(1)} L ${toX(0).toFixed(1)} ${ddTop.toFixed(1)} Z`;

  const finalVal = eqValues[eqValues.length - 1];
  const strokeColor = finalVal >= 0 ? '#089981' : '#F23645';

  return (
    <svg viewBox={`0 0 ${width} ${totalHeight}`} className="h-44 w-full overflow-visible">
      {/* Equity Zero Baseline */}
      <line
        x1={padX}
        y1={zeroY}
        x2={width - padX}
        y2={zeroY}
        stroke="currentColor"
        className="text-slate-300 dark:text-slate-700"
        strokeDasharray="3 3"
        strokeWidth="1"
      />
      <path d={eqArea} fill={strokeColor} fillOpacity="0.14" />
      <path d={eqPath} fill="none" stroke={strokeColor} strokeWidth="2" strokeLinejoin="round" />
      <circle cx={toX(eqValues.length - 1)} cy={toEqY(finalVal)} r="3.5" fill={strokeColor} />

      {/* Drawdown Underwater Panel */}
      <line
        x1={padX}
        y1={ddTop}
        x2={width - padX}
        y2={ddTop}
        stroke="currentColor"
        className="text-slate-200 dark:text-slate-800"
        strokeWidth="1"
      />
      <path d={ddArea} fill="#F23645" fillOpacity="0.18" />
      <path d={ddPath} fill="none" stroke="#F23645" strokeOpacity="0.75" strokeWidth="1.25" />
    </svg>
  );
}

export default function BacktestPanel({
  metrics,
  decimals,
  riskReward,
  atrStopMult,
  onRiskRewardChange,
  onAtrStopMultChange,
  slTpMode = 'structural',
  onSlTpModeChange,
  tpSlProfile = 'winrate_mtf',
  onTpSlProfileChange,
  barsCount,
  hasMoreHistory = false,
  loadingMoreHistory = false,
  onLoadMoreHistory,
  showBacktestOnChart = false,
  onToggleBacktestOnChart,
  selectedTradeId = null,
  onSelectTrade,
}: BacktestPanelProps) {
  if (!metrics) {
    return (
      <div className="rounded-lg border border-slate-200 bg-white p-6 text-sm text-slate-500 dark:border-[#1E2638] dark:bg-[#111622] dark:text-slate-400">
        Select an active indicator with signals to evaluate quantitative performance on the loaded market series.
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-5">
      {/* Strategy Tester Header & Controls */}
      <div className="flex flex-wrap items-center justify-between gap-3 border-b border-slate-200 pb-4 dark:border-[#1E2638]">
        <div>
          <h3 className="font-display text-sm font-semibold text-slate-900 dark:text-slate-100">
            Strategy Tester — {metrics.indicatorName}
          </h3>
          <p className="mt-0.5 text-xs text-slate-500 dark:text-slate-400">
            {metrics.symbol} · {metrics.interval.toUpperCase()}
            {barsCount ? ` · ${barsCount.toLocaleString()} historical bars` : ''} · Next-bar open fill · 0.04R slippage
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          {onToggleBacktestOnChart && (
            <button
              type="button"
              onClick={onToggleBacktestOnChart}
              className={`inline-flex min-h-[32px] items-center gap-1.5 rounded-md border px-2.5 text-xs font-medium transition-colors ${
                showBacktestOnChart
                  ? 'border-[#E5A93B] bg-[#E5A93B]/15 text-[#B87D14] dark:text-[#E5A93B]'
                  : 'border-slate-300 text-slate-700 hover:bg-slate-100 dark:border-[#243047] dark:text-slate-300 dark:hover:bg-[#1A2233]'
              }`}
            >
              {showBacktestOnChart ? (
                <Eye className="h-3.5 w-3.5" />
              ) : (
                <EyeOff className="h-3.5 w-3.5" />
              )}
              <span>{showBacktestOnChart ? 'Trades on Chart: ON' : 'Plot Trades on Chart'}</span>
            </button>
          )}

          {onLoadMoreHistory && (
            <button
              type="button"
              disabled={!hasMoreHistory || loadingMoreHistory}
              onClick={onLoadMoreHistory}
              className="inline-flex min-h-[32px] items-center gap-1.5 rounded-md border border-slate-300 px-2.5 text-xs font-medium text-slate-700 transition-colors hover:bg-slate-100 disabled:opacity-45 dark:border-[#243047] dark:text-slate-200 dark:hover:bg-[#1A2233]"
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
      </div>

      {/* SL/TP Placement Mode Switch + Optional Fixed R:R Sliders */}
      <div className="flex flex-wrap items-center justify-between gap-3 text-xs">
        <div className="flex flex-wrap items-center gap-3">
          {onSlTpModeChange && (
            <div className="inline-flex items-center rounded-md border border-slate-200 bg-slate-100 p-0.5 dark:border-[#243047] dark:bg-[#0B0E14]">
              <button
                type="button"
                onClick={() => onSlTpModeChange('structural')}
                className={`rounded px-2.5 py-1 font-medium transition-colors ${
                  slTpMode === 'structural'
                    ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                    : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                }`}
              >
                Market Structure SL/TP
              </button>
              <button
                type="button"
                onClick={() => onSlTpModeChange('fixed_rr')}
                className={`rounded px-2.5 py-1 font-medium transition-colors ${
                  slTpMode === 'fixed_rr'
                    ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                    : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                }`}
              >
                Fixed ATR / R:R
              </button>
            </div>
          )}

          {slTpMode === 'structural' ? (
            <div className="flex flex-wrap items-center gap-2.5">
              {onTpSlProfileChange && (
                <div className="inline-flex items-center rounded-md border border-slate-200 bg-slate-100 p-0.5 dark:border-[#243047] dark:bg-[#0B0E14]">
                  {(
                    [
                      { id: 'classic_struct', label: 'Cấu trúc gốc' },
                      { id: 'winrate_mtf', label: 'Winrate MTF' },
                      { id: 'balanced_mtf', label: 'Cân bằng' },
                      { id: 'runner_mtf', label: 'Gồng Trend' },
                    ] as const
                  ).map((opt) => (
                    <button
                      key={opt.id}
                      type="button"
                      onClick={() => onTpSlProfileChange(opt.id)}
                      className={`rounded px-2 py-1 text-[11px] font-medium transition-colors whitespace-nowrap shrink-0 ${
                        tpSlProfile === opt.id
                          ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                          : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                      }`}
                    >
                      {opt.label}
                    </button>
                  ))}
                </div>
              )}
              <span className="text-[11px] text-slate-500 dark:text-slate-400">
                SL sau Cấu trúc + đệm quét · TP front-run cản gần nhất &amp; R:R động theo 4 kịch bản MTF
              </span>
            </div>
          ) : (
            <div className="flex flex-wrap items-center gap-4">
              <label className="flex items-center gap-2 text-slate-600 dark:text-slate-300">
                <span className="whitespace-nowrap">Target R:R</span>
                <input
                  type="range"
                  min="0.5"
                  max="4.0"
                  step="0.1"
                  value={riskReward}
                  onChange={(e) => onRiskRewardChange(Number(e.target.value))}
                  className="w-24 accent-[#E5A93B]"
                />
                <span className="w-9 font-mono font-medium tabular-nums text-slate-900 dark:text-slate-100">
                  1:{riskReward.toFixed(1)}
                </span>
              </label>

              <label className="flex items-center gap-2 text-slate-600 dark:text-slate-300">
                <span className="whitespace-nowrap">ATR Stop</span>
                <input
                  type="range"
                  min="0.8"
                  max="3.5"
                  step="0.1"
                  value={atrStopMult}
                  onChange={(e) => onAtrStopMultChange(Number(e.target.value))}
                  className="w-24 accent-[#E5A93B]"
                />
                <span className="w-10 font-mono font-medium tabular-nums text-slate-900 dark:text-slate-100">
                  {atrStopMult.toFixed(1)}×
                </span>
              </label>
            </div>
          )}
        </div>
      </div>

      {/* Key Metrics Strip (Flat hairline grid) */}
      <div className="grid grid-cols-2 gap-4 sm:grid-cols-3 lg:grid-cols-6">
        <div>
          <div className="text-xs text-slate-500 dark:text-slate-400">Net Performance</div>
          <div
            className={`mt-1 font-mono text-lg font-semibold tabular-nums ${
              metrics.netR >= 0
                ? 'text-emerald-600 dark:text-emerald-400'
                : 'text-red-600 dark:text-red-400'
            }`}
          >
            {metrics.netR >= 0 ? '+' : ''}
            {metrics.netR.toFixed(2)}R
          </div>
          <div className="font-mono text-[11px] tabular-nums text-slate-500 dark:text-slate-400">
            {metrics.netReturnPct >= 0 ? '+' : ''}
            {metrics.netReturnPct.toFixed(2)}% price
          </div>
        </div>

        <div>
          <div className="text-xs text-slate-500 dark:text-slate-400">Profit Factor</div>
          <div
            className={`mt-1 font-mono text-lg font-semibold tabular-nums ${
              metrics.profitFactor >= 1.3
                ? 'text-emerald-600 dark:text-emerald-400'
                : metrics.profitFactor >= 1.0
                  ? 'text-amber-600 dark:text-amber-400'
                  : 'text-red-600 dark:text-red-400'
            }`}
          >
            {metrics.profitFactor.toFixed(2)}
          </div>
          <div className="text-[11px] text-slate-500 dark:text-slate-400">
            {metrics.profitFactor >= 1.5
              ? 'Strong edge'
              : metrics.profitFactor >= 1
                ? 'Positive'
                : 'Negative'}
          </div>
        </div>

        <div>
          <div className="text-xs text-slate-500 dark:text-slate-400">Win Rate</div>
          <div className="mt-1 font-mono text-lg font-semibold tabular-nums text-slate-900 dark:text-slate-100">
            {metrics.winRate.toFixed(1)}%
          </div>
          <div className="font-mono text-[11px] tabular-nums text-slate-500 dark:text-slate-400">
            {metrics.wins}W / {metrics.losses}L ({metrics.totalTrades})
          </div>
        </div>

        <div>
          <div className="text-xs text-slate-500 dark:text-slate-400">Expectancy / Trade</div>
          <div
            className={`mt-1 font-mono text-lg font-semibold tabular-nums ${
              metrics.expectancyR >= 0
                ? 'text-emerald-600 dark:text-emerald-400'
                : 'text-red-600 dark:text-red-400'
            }`}
          >
            {metrics.expectancyR >= 0 ? '+' : ''}
            {metrics.expectancyR.toFixed(2)}R
          </div>
          <div className="font-mono text-[11px] tabular-nums text-slate-500 dark:text-slate-400">
            +{metrics.avgWinR.toFixed(1)}R / -{metrics.avgLossR.toFixed(1)}R
          </div>
        </div>

        <div>
          <div className="text-xs text-slate-500 dark:text-slate-400">Max Drawdown</div>
          <div className="mt-1 font-mono text-lg font-semibold tabular-nums text-slate-900 dark:text-slate-100">
            -{metrics.maxDrawdownR.toFixed(2)}R
          </div>
          <div className="font-mono text-[11px] tabular-nums text-slate-500 dark:text-slate-400">
            Streak {metrics.maxConsecWins}W / {metrics.maxConsecLosses}L
          </div>
        </div>

        <div>
          <div className="text-xs text-slate-500 dark:text-slate-400">SQN / Sharpe Proxy</div>
          <div className="mt-1 font-mono text-lg font-semibold tabular-nums text-slate-900 dark:text-slate-100">
            {metrics.sharpeProxy.toFixed(2)}
          </div>
          <div className="font-mono text-[11px] tabular-nums text-slate-500 dark:text-slate-400">
            Avg {metrics.avgBarsHeld} bars held
          </div>
        </div>
      </div>

      {/* Equity & Underwater Drawdown Curve */}
      <div className="border-t border-slate-200 pt-4 dark:border-[#1E2638]">
        <div className="mb-2 flex items-center justify-between text-xs text-slate-500 dark:text-slate-400">
          <span>Cumulative Equity &amp; Drawdown (R-Multiples)</span>
          <span className="font-mono tabular-nums">
            0.00R → {metrics.netR >= 0 ? '+' : ''}
            {metrics.netR.toFixed(2)}R · Max DD -{metrics.maxDrawdownR.toFixed(2)}R
          </span>
        </div>
        <EquityAndDrawdownSvg curve={metrics.equityCurve} />
      </div>

      {/* Interactive Trade Log — Click any row to jump chart & inspect Entry / SL / TP */}
      <div className="border-t border-slate-200 pt-4 dark:border-[#1E2638]">
        <div className="mb-2.5 flex items-center justify-between">
          <h4 className="font-display text-xs font-semibold text-slate-900 dark:text-slate-100">
            Executed Trade Log ({metrics.trades.length})
          </h4>
          <span className="text-xs text-slate-500 dark:text-slate-400">
            {onSelectTrade ? 'Click any trade to inspect SL / TP on chart' : 'Latest executions first'}
          </span>
        </div>

        {metrics.trades.length === 0 ? (
          <p className="py-4 text-xs text-slate-500 dark:text-slate-400">
            No closed or open trades triggered on this window. Load more historical bars or try another timeframe.
          </p>
        ) : (
          <div className="max-h-72 overflow-auto">
            <table className="w-full border-collapse text-left text-xs">
              <thead className="sticky top-0 bg-slate-50 text-slate-500 dark:bg-[#161C2C] dark:text-slate-400">
                <tr className="border-b border-slate-200 dark:border-[#1E2638]">
                  <th className="py-2 pr-3 font-medium">#</th>
                  <th className="py-2 pr-3 font-medium">Side</th>
                  <th className="py-2 pr-3 font-medium">Entry Time</th>
                  <th className="py-2 pr-3 text-right font-medium">Entry</th>
                  <th className="hidden py-2 pr-3 text-right font-medium md:table-cell">SL</th>
                  <th className="hidden py-2 pr-3 text-right font-medium md:table-cell">TP</th>
                  <th className="py-2 pr-3 text-right font-medium">Exit</th>
                  <th className="hidden py-2 pr-3 font-medium sm:table-cell">Result</th>
                  <th className="py-2 text-right font-medium">R-Multiple</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100 font-mono tabular-nums dark:divide-[#1E2638]/70">
                {metrics.trades.slice(0, 60).map((t) => {
                  const isSelected = selectedTradeId === t.id;
                  return (
                    <tr
                      key={t.id}
                      onClick={() => onSelectTrade?.(t)}
                      className={`transition-colors ${
                        onSelectTrade ? 'cursor-pointer' : ''
                      } ${
                        isSelected
                          ? 'bg-amber-50/90 dark:bg-[#1E2638]'
                          : 'hover:bg-slate-50/70 dark:hover:bg-[#161C2C]/60'
                      }`}
                    >
                      <td className="py-2 pr-3 text-slate-500 dark:text-slate-400">
                        <span className="inline-flex items-center gap-1">
                          {isSelected && <Crosshair className="h-3 w-3 text-[#E5A93B]" />}
                          {t.id}
                        </span>
                      </td>
                      <td className="py-2 pr-3 font-sans font-medium">
                        <span
                          className={
                            t.side === 'LONG'
                              ? 'text-emerald-600 dark:text-emerald-400'
                              : 'text-red-600 dark:text-red-400'
                          }
                        >
                          {t.side} · {t.label}
                        </span>
                      </td>
                      <td className="py-2 pr-3 text-slate-600 dark:text-slate-300">
                        {formatTime(t.entryTime)}
                      </td>
                      <td className="py-2 pr-3 text-right text-slate-900 dark:text-slate-100">
                        {t.entryPrice.toFixed(decimals)}
                      </td>
                      <td className="hidden py-2 pr-3 text-right text-red-600 md:table-cell dark:text-red-400">
                        {t.stopLoss.toFixed(decimals)}
                      </td>
                      <td className="hidden py-2 pr-3 text-right text-emerald-600 md:table-cell dark:text-emerald-400">
                        {t.takeProfit.toFixed(decimals)}
                      </td>
                      <td className="py-2 pr-3 text-right text-slate-900 dark:text-slate-100">
                        {t.exitPrice.toFixed(decimals)}
                      </td>
                      <td className="hidden py-2 pr-3 font-sans text-slate-600 sm:table-cell dark:text-slate-300">
                        {t.outcome === 'TP'
                          ? 'Target Hit'
                          : t.outcome === 'SL'
                            ? 'Stop Hit'
                            : t.outcome === 'OPEN'
                              ? 'Open (MTM)'
                              : 'Signal Flip'}
                      </td>
                      <td
                        className={`py-2 text-right font-semibold ${
                          t.rMultiple >= 0
                            ? 'text-emerald-600 dark:text-emerald-400'
                            : 'text-red-600 dark:text-red-400'
                        }`}
                      >
                        {t.rMultiple >= 0 ? '+' : ''}
                        {t.rMultiple.toFixed(2)}R
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
}
