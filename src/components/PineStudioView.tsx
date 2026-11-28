import { useState, useRef } from 'react';
import { Play, Plus, Download, Upload, RotateCcw, CheckCircle2, AlertTriangle } from 'lucide-react';
import LightweightChartCanvas from './LightweightChartCanvas';
import BacktestPanel from './BacktestPanel';
import { runBacktest } from '../engine/backtester';
import type {
  CandleBar,
  CompiledIndicatorRun,
  IndicatorDef,
  PineEngine,
  Timeframe,
} from '../types/trading';

interface PineStudioViewProps {
  indicators: IndicatorDef[];
  selectedId: string;
  onSelectIndicator: (id: string) => void;
  onUpdateCode: (id: string, newCode: string) => void;
  onCreateCustomIndicator: (name: string, code: string, overlay: boolean) => void;
  onResetCode: (id: string) => void;
  engine: PineEngine;
  onEngineChange: (engine: PineEngine) => void;
  bars: CandleBar[];
  symbol: string;
  interval: Timeframe;
  decimals: number;
  studioRun: CompiledIndicatorRun | null;
  isDark: boolean;
  onAddToMainChart: (id: string) => void;
  enabledIndicatorIds: string[];
}

const STARTER_CUSTOM_PINE = `//@version=5
indicator("Custom Institutional Breakout", overlay=true)

fastLen = input.int(10, "Fast EMA", minval=3, maxval=50)
slowLen = input.int(30, "Slow EMA", minval=10, maxval=120)
atrVal  = ta.atr(14)

fastEma = ta.ema(close, fastLen)
slowEma = ta.ema(close, slowLen)

buySig  = ta.crossover(fastEma, slowEma) and (close - open) >= atrVal * 0.25
sellSig = ta.crossunder(fastEma, slowEma) and (open - close) >= atrVal * 0.25

plot(fastEma, "Fast EMA", color=#38BDF8, linewidth=2)
plot(slowEma, "Slow EMA", color=#E5A93B, linewidth=2)

plotshape(buySig,  title="Long Signal",  style=shape.triangleup,   location=location.belowbar, color=#10B981, text="BUY",  textcolor=#10B981, size=size.small)
plotshape(sellSig, title="Short Signal", style=shape.triangledown, location=location.abovebar, color=#EF4444, text="SELL", textcolor=#EF4444, size=size.small)
`;

export default function PineStudioView({
  indicators,
  selectedId,
  onSelectIndicator,
  onUpdateCode,
  onCreateCustomIndicator,
  onResetCode,
  engine,
  onEngineChange,
  bars,
  symbol,
  interval,
  decimals,
  studioRun,
  isDark,
  onAddToMainChart,
  enabledIndicatorIds,
}: PineStudioViewProps) {
  const activeInd = indicators.find((i) => i.id === selectedId) || indicators[0];
  const [draftCode, setDraftCode] = useState<string>(activeInd?.code || '');
  const [lastSyncedId, setLastSyncedId] = useState<string>(activeInd?.id || '');
  const [riskReward, setRiskReward] = useState<number>(activeInd?.defaultRiskReward || 2.3);
  const [atrStopMult, setAtrStopMult] = useState<number>(activeInd?.defaultAtrStopMult || 1.45);
  const fileInputRef = useRef<HTMLInputElement | null>(null);

  if (activeInd && activeInd.id !== lastSyncedId) {
    setDraftCode(activeInd.code);
    setLastSyncedId(activeInd.id);
    setRiskReward(activeInd.defaultRiskReward);
    setAtrStopMult(activeInd.defaultAtrStopMult);
  }

  const handleCompile = () => {
    if (!activeInd) return;
    onUpdateCode(activeInd.id, draftCode);
  };

  const handleDownloadPine = () => {
    if (!activeInd) return;
    const blob = new Blob([draftCode], { type: 'text/plain;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `${activeInd.id}.pine`;
    a.click();
    URL.revokeObjectURL(url);
  };

  const handleImportFile = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = () => {
      const content = String(reader.result || '');
      if (!content.trim()) return;
      const overlay = !/overlay\s*=\s*false/i.test(content);
      const titleMatch = content.match(/indicator\(\s*["']([^"']+)["']/i);
      const name = titleMatch?.[1] || file.name.replace(/\.pine$/i, '');
      onCreateCustomIndicator(name, content, overlay);
    };
    reader.readAsText(file);
    e.target.value = '';
  };

  const handleNewScript = () => {
    const count = indicators.filter((i) => i.id.startsWith('custom-')).length + 1;
    onCreateCustomIndicator(`Custom Pine Strategy #${count}`, STARTER_CUSTOM_PINE, true);
  };

  const backtestMetrics =
    studioRun && studioRun.ok && activeInd
      ? runBacktest(
          bars,
          studioRun.signals,
          {
            indicatorId: activeInd.id,
            indicatorName: activeInd.name,
            symbol,
            interval,
          },
          { riskReward, atrStopMult }
        )
      : null;

  const isOnMainChart = activeInd ? enabledIndicatorIds.includes(activeInd.id) : false;

  return (
    <div className="flex flex-col gap-5">
      {/* Studio Toolbar */}
      <div className="flex flex-wrap items-center justify-between gap-4 rounded-lg border border-slate-200 bg-white px-4 py-3 dark:border-[#1E2638] dark:bg-[#111622]">
        <div className="flex flex-wrap items-center gap-3">
          <select
            value={activeInd?.id || ''}
            onChange={(e) => onSelectIndicator(e.target.value)}
            aria-label="Select Pine Script Indicator"
            className="rounded-md border border-slate-300 bg-white px-3 py-1.5 text-sm font-medium text-slate-900 focus:border-[#E5A93B] focus:outline-none dark:border-[#2A354D] dark:bg-[#0B0E14] dark:text-slate-100"
          >
            {indicators.map((ind) => (
              <option key={ind.id} value={ind.id}>
                {ind.name} ({ind.overlay ? 'Overlay' : 'Pane'})
              </option>
            ))}
          </select>

          <div className="flex items-center rounded-md border border-slate-200 bg-slate-100 p-0.5 text-xs dark:border-[#1E2638] dark:bg-[#0B0E14]">
            <button
              type="button"
              onClick={() => onEngineChange('resin')}
              className={`rounded px-2.5 py-1 font-medium transition-colors whitespace-nowrap shrink-0 ${
                engine === 'resin'
                  ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-slate-100'
                  : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
              }`}
            >
              Resin v5/v6
            </button>
            <button
              type="button"
              onClick={() => onEngineChange('pinets')}
              className={`rounded px-2.5 py-1 font-medium transition-colors whitespace-nowrap shrink-0 ${
                engine === 'pinets'
                  ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-slate-100'
                  : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
              }`}
            >
              PineTS (LuxAlgo)
            </button>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <input
            ref={fileInputRef}
            type="file"
            accept=".pine,.txt"
            onChange={handleImportFile}
            className="hidden"
          />
          <button
            type="button"
            onClick={() => fileInputRef.current?.click()}
            className="inline-flex items-center gap-1.5 rounded-md border border-slate-300 px-3 py-1.5 text-xs font-medium text-slate-700 hover:bg-slate-50 dark:border-[#2A354D] dark:text-slate-300 dark:hover:bg-[#161C2C] whitespace-nowrap shrink-0"
          >
            <Upload className="h-3.5 w-3.5" />
            Import .pine
          </button>
          <button
            type="button"
            onClick={handleDownloadPine}
            className="inline-flex items-center gap-1.5 rounded-md border border-slate-300 px-3 py-1.5 text-xs font-medium text-slate-700 hover:bg-slate-50 dark:border-[#2A354D] dark:text-slate-300 dark:hover:bg-[#161C2C] whitespace-nowrap shrink-0"
          >
            <Download className="h-3.5 w-3.5" />
            Export .pine
          </button>
          <button
            type="button"
            onClick={handleNewScript}
            className="inline-flex items-center gap-1.5 rounded-md border border-slate-300 px-3 py-1.5 text-xs font-medium text-slate-700 hover:bg-slate-50 dark:border-[#2A354D] dark:text-slate-300 dark:hover:bg-[#161C2C] whitespace-nowrap shrink-0"
          >
            <Plus className="h-3.5 w-3.5" />
            New Script
          </button>
          <button
            type="button"
            onClick={handleCompile}
            className="inline-flex items-center gap-1.5 rounded-md bg-[#E5A93B] px-3.5 py-1.5 text-xs font-semibold text-slate-950 hover:bg-[#d89b2d] whitespace-nowrap shrink-0"
          >
            <Play className="h-3.5 w-3.5" />
            Compile & Run
          </button>
        </div>
      </div>

      {/* Main Split: Code Editor + Live Chart Preview */}
      <div className="grid grid-cols-1 gap-5 lg:grid-cols-12">
        {/* Left: Pine Script v5/v6 Code Editor */}
        <div className="flex flex-col rounded-lg border border-slate-200 bg-white dark:border-[#1E2638] dark:bg-[#111622] lg:col-span-5">
          <div className="flex items-center justify-between border-b border-slate-200 px-4 py-2.5 dark:border-[#1E2638]">
            <div className="text-xs text-slate-600 dark:text-slate-300">
              <span className="font-mono font-semibold text-slate-900 dark:text-slate-100">
                {activeInd?.id}.pine
              </span>
              <span className="mx-2 text-slate-400">·</span>
              <span>{draftCode.split('\n').length} lines</span>
            </div>
            <div className="flex items-center gap-2">
              {activeInd && !activeInd.id.startsWith('custom-') && (
                <button
                  type="button"
                  onClick={() => {
                    onResetCode(activeInd.id);
                    const original = indicators.find((i) => i.id === activeInd.id);
                    if (original) setDraftCode(original.code);
                  }}
                  className="inline-flex items-center gap-1 text-xs text-slate-500 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-100"
                >
                  <RotateCcw className="h-3 w-3" />
                  Reset
                </button>
              )}
              {activeInd && !isOnMainChart && (
                <button
                  type="button"
                  onClick={() => onAddToMainChart(activeInd.id)}
                  className="text-xs font-medium text-[#B87D14] hover:underline dark:text-[#E5A93B]"
                >
                  Pin to Terminal
                </button>
              )}
            </div>
          </div>

          <textarea
            value={draftCode}
            onChange={(e) => setDraftCode(e.target.value)}
            spellCheck={false}
            aria-label="Pine Script Editor"
            className="h-[460px] w-full resize-none bg-slate-50 p-4 font-mono text-xs leading-relaxed text-slate-800 focus:outline-none dark:bg-[#0B0E14] dark:text-slate-200"
          />

          {/* Compiler Output Diagnostics */}
          <div className="border-t border-slate-200 px-4 py-3 text-xs dark:border-[#1E2638]">
            {studioRun?.ok ? (
              <div className="flex flex-wrap items-center justify-between gap-2 text-emerald-700 dark:text-emerald-400">
                <span className="inline-flex items-center gap-1.5 font-medium">
                  <CheckCircle2 className="h-3.5 w-3.5" />
                  Compiled cleanly on {studioRun.engine === 'resin' ? 'Resin v5/v6' : 'PineTS'}
                </span>
                <span className="font-mono tabular-nums text-slate-500 dark:text-slate-400">
                  {studioRun.executionMs}ms · {studioRun.signals.length} signals · {bars.length} bars
                </span>
              </div>
            ) : (
              <div className="flex items-start gap-2 text-red-600 dark:text-red-400">
                <AlertTriangle className="mt-0.5 h-3.5 w-3.5 shrink-0" />
                <div className="font-mono text-[11px]">
                  {studioRun?.errors?.join(' | ') || 'Ready to compile.'}
                </div>
              </div>
            )}

            {studioRun?.ok && studioRun.latestValues.length > 0 && (
              <div className="mt-2.5 flex flex-wrap items-center gap-x-4 gap-y-1 border-t border-slate-100 pt-2 font-mono text-[11px] tabular-nums dark:border-[#1E2638]">
                {studioRun.latestValues.map((lv, idx) => (
                  <span key={`${lv.label}-${idx}`} className="text-slate-600 dark:text-slate-300">
                    <span className="text-slate-400">{lv.label}:</span>{' '}
                    <span style={{ color: lv.color }}>
                      {lv.value !== null ? lv.value.toFixed(activeInd?.overlay ? decimals : 2) : 'na'}
                    </span>
                  </span>
                ))}
              </div>
            )}
          </div>
        </div>

        {/* Right: Live Preview Chart */}
        <div className="flex flex-col rounded-lg border border-slate-200 bg-white dark:border-[#1E2638] dark:bg-[#111622] lg:col-span-7">
          <div className="flex items-center justify-between border-b border-slate-200 px-4 py-2.5 text-xs dark:border-[#1E2638]">
            <span className="font-medium text-slate-900 dark:text-slate-100">
              Live Runtime Preview — {symbol} ({interval.toUpperCase()})
            </span>
            <span className="text-slate-500 dark:text-slate-400">
              Rendered via Lightweight Charts v5
            </span>
          </div>
          <LightweightChartCanvas
            bars={bars}
            runs={studioRun ? [studioRun] : []}
            decimals={decimals}
            symbol={symbol}
            interval={interval}
            isDark={isDark}
            height={420}
          />
        </div>
      </div>

      {/* Quantitative Backtest Panel */}
      <div className="rounded-lg border border-slate-200 bg-white p-5 dark:border-[#1E2638] dark:bg-[#111622]">
        <BacktestPanel
          metrics={backtestMetrics}
          decimals={decimals}
          riskReward={riskReward}
          atrStopMult={atrStopMult}
          onRiskRewardChange={setRiskReward}
          onAtrStopMultChange={setAtrStopMult}
        />
      </div>
    </div>
  );
}
