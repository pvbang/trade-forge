import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  ChevronLeft,
  ChevronRight,
  Crosshair,
  Download,
  RefreshCw,
  Search,
  TrendingDown,
  TrendingUp,
} from 'lucide-react';
import { applyPineInputsToCode, type IndicatorSettingsState } from '../engine/pineParams';
import type {
  IndicatorDef,
  InstrumentSpec,
  Timeframe,
  TpSlBucketStats,
  TpSlDashboardData,
  TpSlEvalMode,
  TpSlOrderRecord,
  TpSlPipCurvePoint,
  TpSlScope,
} from '../types/trading';

interface TpSlDashboardViewProps {
  instruments: InstrumentSpec[];
  symbol: string;
  interval: Timeframe;
  onSymbolChange: (symbol: string) => void;
  onIntervalChange: (tf: Timeframe) => void;
  indicators: IndicatorDef[];
  indicatorSettings: Record<string, IndicatorSettingsState>;
  selectedIndicatorId: string;
  onSelectIndicatorId: (id: string) => void;
  compact?: boolean;
  onExpandFull?: () => void;
  onInspectOrder?: (order: TpSlOrderRecord) => void;
}

const TIMEFRAME_OPTIONS: Timeframe[] = ['1m', '5m', '15m', '30m', '1h', '4h', '1d'];
const TARGET_OPTIONS = [100, 250, 500, 1000] as const;

type OrderFilter = 'ALL' | 'TP' | 'SL' | 'OPEN' | 'LONG' | 'SHORT';

function formatPips(val: number, withSign = true): string {
  const abs = Math.abs(val);
  const formatted =
    abs >= 1000
      ? abs.toLocaleString('en-US', { minimumFractionDigits: 1, maximumFractionDigits: 1 })
      : abs.toFixed(1);
  if (!withSign) return formatted;
  if (val > 0) return `+${formatted}`;
  if (val < 0) return `-${formatted}`;
  return '0.0';
}

function formatDateTime(unixSec: number): string {
  return new Date(unixSec * 1000).toLocaleString('en-US', {
    month: 'short',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  });
}

function formatDateShort(unixSec: number | null): string {
  if (!unixSec) return '—';
  return new Date(unixSec * 1000).toLocaleDateString('vi-VN', {
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
  });
}

function PipEquityCurveChart({ curve }: { curve: TpSlPipCurvePoint[] }) {
  const [hoverIdx, setHoverIdx] = useState<number | null>(null);

  if (curve.length < 2) {
    return (
      <div className="flex h-56 items-center justify-center text-xs text-slate-500 dark:text-slate-400">
        Cần tối thiểu 2 lệnh đã chốt để vẽ đường cong lợi nhuận theo Pip.
      </div>
    );
  }

  const width = 680;
  const eqHeight = 152;
  const ddHeight = 46;
  const gap = 10;
  const totalHeight = eqHeight + gap + ddHeight;
  const padX = 12;
  const padY = 14;

  const eqVals = curve.map((c) => c.cumPips);
  const ddVals = curve.map((c) => c.drawdownPips);

  const minEq = Math.min(0, ...eqVals);
  const maxEq = Math.max(0, ...eqVals);
  const eqSpan = Math.max(maxEq - minEq, 10);
  const maxDd = Math.max(...ddVals, 10);

  const toX = (i: number) =>
    padX + (i / Math.max(1, curve.length - 1)) * (width - padX * 2);
  const toEqY = (v: number) =>
    eqHeight - padY - ((v - minEq) / eqSpan) * (eqHeight - padY * 2);

  const ddTop = eqHeight + gap;
  const toDdY = (dd: number) => ddTop + (dd / maxDd) * (ddHeight - 6);

  const zeroY = toEqY(0);
  const eqPath = curve
    .map((pt, i) => `${i === 0 ? 'M' : 'L'} ${toX(i).toFixed(1)} ${toEqY(pt.cumPips).toFixed(1)}`)
    .join(' ');
  const eqArea = `${eqPath} L ${toX(curve.length - 1).toFixed(1)} ${zeroY.toFixed(1)} L ${toX(0).toFixed(1)} ${zeroY.toFixed(1)} Z`;

  const ddPath = curve
    .map((pt, i) => `${i === 0 ? 'M' : 'L'} ${toX(i).toFixed(1)} ${toDdY(pt.drawdownPips).toFixed(1)}`)
    .join(' ');
  const ddArea = `${ddPath} L ${toX(curve.length - 1).toFixed(1)} ${ddTop.toFixed(1)} L ${toX(0).toFixed(1)} ${ddTop.toFixed(1)} Z`;

  const finalPt = curve[curve.length - 1];
  const strokeColor = finalPt.cumPips >= 0 ? '#089981' : '#F23645';
  const hovered = hoverIdx !== null ? curve[hoverIdx] : null;

  const handleMouseMove = (e: React.MouseEvent<SVGSVGElement>) => {
    const rect = e.currentTarget.getBoundingClientRect();
    if (rect.width <= 0) return;
    const relX = ((e.clientX - rect.left) / rect.width) * width;
    const norm = Math.max(0, Math.min(1, (relX - padX) / (width - padX * 2)));
    const idx = Math.round(norm * (curve.length - 1));
    setHoverIdx(idx);
  };

  return (
    <div className="relative">
      <div className="mb-2 flex flex-wrap items-center justify-between gap-2 text-xs">
        <span className="font-medium text-slate-700 dark:text-slate-300">
          Lợi nhuận lũy kế &amp; Sụt giảm (Pips)
        </span>
        {hovered ? (
          <div className="flex flex-wrap items-center gap-2 font-mono text-[11px] tabular-nums text-slate-600 dark:text-slate-300">
            <span>Lệnh #{hovered.seq}</span>
            <span aria-hidden="true">·</span>
            <span>{formatDateTime(hovered.time)}</span>
            <span aria-hidden="true">·</span>
            <span
              className={
                hovered.outcome === 'TP'
                  ? 'font-semibold text-emerald-600 dark:text-emerald-400'
                  : hovered.outcome === 'SL'
                    ? 'font-semibold text-red-600 dark:text-red-400'
                    : 'text-slate-500'
              }
            >
              {hovered.outcome} ({formatPips(hovered.deltaPips)}p)
            </span>
            <span aria-hidden="true">·</span>
            <span
              className={`font-semibold ${
                hovered.cumPips >= 0
                  ? 'text-emerald-600 dark:text-emerald-400'
                  : 'text-red-600 dark:text-red-400'
              }`}
            >
              Lũy kế {formatPips(hovered.cumPips)} pips
            </span>
          </div>
        ) : (
          <span className="font-mono text-[11px] tabular-nums text-slate-500 dark:text-slate-400">
            0.0 → {formatPips(finalPt.cumPips)} pips · Max DD -{formatPips(maxDd, false)} pips
          </span>
        )}
      </div>

      <svg
        viewBox={`0 0 ${width} ${totalHeight}`}
        onMouseMove={handleMouseMove}
        onMouseLeave={() => setHoverIdx(null)}
        className="h-56 w-full cursor-crosshair select-none overflow-visible"
      >
        {/* Zero line */}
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
        <text
          x={padX + 2}
          y={zeroY - 4}
          fontSize="9"
          className="fill-slate-400 font-mono"
        >
          0 pips
        </text>

        {/* Equity Area & Line */}
        <path d={eqArea} fill={strokeColor} fillOpacity="0.13" />
        <path
          d={eqPath}
          fill="none"
          stroke={strokeColor}
          strokeWidth="2"
          strokeLinejoin="round"
        />
        <circle
          cx={toX(curve.length - 1)}
          cy={toEqY(finalPt.cumPips)}
          r="3.5"
          fill={strokeColor}
        />

        {/* Drawdown Panel */}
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
        <path d={ddPath} fill="none" stroke="#F23645" strokeOpacity="0.8" strokeWidth="1.25" />

        {/* Hover Crosshair */}
        {hoverIdx !== null && hovered && (
          <g>
            <line
              x1={toX(hoverIdx)}
              y1={padY}
              x2={toX(hoverIdx)}
              y2={totalHeight}
              stroke="#E5A93B"
              strokeWidth="1"
              strokeDasharray="2 2"
            />
            <circle
              cx={toX(hoverIdx)}
              cy={toEqY(hovered.cumPips)}
              r="4"
              fill="#E5A93B"
              stroke="#0B0E14"
              strokeWidth="1.5"
            />
          </g>
        )}
      </svg>
    </div>
  );
}

function BucketConsistencyChart({ buckets }: { buckets: TpSlBucketStats[] }) {
  if (buckets.length === 0) return null;
  const maxAbs = Math.max(10, ...buckets.map((b) => Math.abs(b.netPips)));

  return (
    <div className="grid grid-cols-2 gap-2 sm:grid-cols-5 lg:grid-cols-10">
      {buckets.map((b) => {
        const pct = Math.min(100, Math.round((Math.abs(b.netPips) / maxAbs) * 100));
        const positive = b.netPips >= 0;
        return (
          <div
            key={b.label}
            className="flex flex-col justify-between rounded-md border border-slate-200/80 bg-slate-50/60 p-2.5 dark:border-[#1E2638] dark:bg-[#0B0E14]"
          >
            <div className="flex items-center justify-between text-[10px] text-slate-500 dark:text-slate-400">
              <span className="font-mono tabular-nums">{b.label}</span>
              <span className="font-mono tabular-nums">{b.winRatePct.toFixed(0)}%</span>
            </div>

            {/* Vertical bar */}
            <div className="my-2 flex h-14 items-end">
              <div className="relative h-full w-full overflow-hidden rounded-xs bg-slate-200/70 dark:bg-[#161C2C]">
                <div
                  className={`absolute inset-x-0 bottom-0 transition-all ${
                    positive ? 'bg-emerald-500/80' : 'bg-red-500/80'
                  }`}
                  style={{ height: `${Math.max(8, pct)}%` }}
                />
              </div>
            </div>

            <div className="font-mono text-[11px] font-semibold tabular-nums">
              <div
                className={
                  positive
                    ? 'text-emerald-600 dark:text-emerald-400'
                    : 'text-red-600 dark:text-red-400'
                }
              >
                {formatPips(b.netPips)}p
              </div>
              <div className="mt-0.5 text-[10px] font-normal text-slate-500 dark:text-slate-400">
                {b.tp} TP · {b.sl} SL
              </div>
            </div>
          </div>
        );
      })}
    </div>
  );
}

export default function TpSlDashboardView({
  instruments,
  symbol,
  interval,
  onSymbolChange,
  onIntervalChange,
  indicators,
  indicatorSettings,
  selectedIndicatorId,
  onSelectIndicatorId,
  compact = false,
  onExpandFull,
  onInspectOrder,
}: TpSlDashboardViewProps) {
  const [scope, setScope] = useState<TpSlScope>('single');
  const [targetSignals, setTargetSignals] = useState<number>(1000);
  const [evalMode, setEvalMode] = useState<TpSlEvalMode>('pure_tp_sl');
  const [data, setData] = useState<TpSlDashboardData | null>(null);
  const [loading, setLoading] = useState<boolean>(true);
  const [error, setError] = useState<string | null>(null);

  // Ledger filtering, search & pagination
  const [orderFilter, setOrderFilter] = useState<OrderFilter>('ALL');
  const [searchQuery, setSearchQuery] = useState<string>('');
  const [page, setPage] = useState<number>(1);
  const [breakdownView, setBreakdownView] = useState<'buckets' | 'symbols' | 'timeframes'>(
    'buckets'
  );
  const pageSize = compact ? 25 : 50;

  const activeIndicator = useMemo(
    () => indicators.find((i) => i.id === selectedIndicatorId) || indicators[0],
    [indicators, selectedIndicatorId]
  );

  const reqSeqRef = useRef<number>(0);

  const fetchDashboard = useCallback(async () => {
    const seq = ++reqSeqRef.current;
    setLoading(true);
    setError(null);
    try {
      const settings = indicatorSettings[activeIndicator.id];
      const patchedCode = applyPineInputsToCode(activeIndicator.code, settings?.inputs);

      const res = await fetch('/api/analytics/tp-sl-dashboard', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          symbol,
          interval,
          scope,
          evalMode,
          targetSignals,
          indicatorId: activeIndicator.id,
          indicatorName: activeIndicator.name,
          indicatorCode: patchedCode,
          signalPlots: activeIndicator.signalPlots,
          tpSlConfig: settings?.tpSl,
        }),
      });
      if (!res.ok) {
        const body = await res.json().catch(() => ({}));
        throw new Error(body.error || `HTTP ${res.status}`);
      }
      const json: TpSlDashboardData = await res.json();
      if (reqSeqRef.current !== seq) return;
      setData(json);
      setPage(1);
      if (scope === 'all_symbols') setBreakdownView('symbols');
      else if (scope === 'mtf') setBreakdownView('timeframes');
      else setBreakdownView('buckets');
    } catch (err) {
      if (reqSeqRef.current !== seq) return;
      setError(err instanceof Error ? err.message : 'Không thể quét dữ liệu lịch sử');
    } finally {
      if (reqSeqRef.current === seq) {
        setLoading(false);
      }
    }
  }, [symbol, interval, scope, evalMode, targetSignals, activeIndicator, indicatorSettings]);

  useEffect(() => {
    fetchDashboard();
  }, [fetchDashboard]);

  const filteredOrders = useMemo(() => {
    if (!data) return [];
    const q = searchQuery.trim().toLowerCase();
    return data.orders.filter((o) => {
      if (orderFilter === 'TP' && o.outcome !== 'TP') return false;
      if (orderFilter === 'SL' && o.outcome !== 'SL') return false;
      if (orderFilter === 'OPEN' && o.outcome !== 'OPEN') return false;
      if (orderFilter === 'LONG' && o.side !== 'LONG') return false;
      if (orderFilter === 'SHORT' && o.side !== 'SHORT') return false;
      if (q) {
        const hay = `${o.symbol} ${o.displayName} ${o.interval} ${o.side} ${o.outcome} ${o.slReason} ${o.tpReason} ${o.label}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
  }, [data, orderFilter, searchQuery]);

  const totalPages = Math.max(1, Math.ceil(filteredOrders.length / pageSize));
  const safePage = Math.min(page, totalPages);
  const pagedOrders = useMemo(
    () => filteredOrders.slice((safePage - 1) * pageSize, safePage * pageSize),
    [filteredOrders, safePage, pageSize]
  );

  const handleExportCsv = () => {
    if (!data || data.orders.length === 0) return;
    const headers = [
      'Seq',
      'Symbol',
      'Timeframe',
      'Side',
      'EntryTime',
      'ExitTime',
      'Entry',
      'SL',
      'TP',
      'Exit',
      'Outcome',
      'PnL_Pips',
      'R_Multiple',
      'RR_Ratio',
      'BarsHeld',
      'SL_Structure',
      'TP_Structure',
    ];
    const rows = data.orders.map((o) => [
      o.seq,
      o.symbol,
      o.interval.toUpperCase(),
      o.side,
      new Date(o.entryTime * 1000).toISOString(),
      new Date(o.exitTime * 1000).toISOString(),
      o.entryPrice.toFixed(o.decimals),
      o.stopLoss.toFixed(o.decimals),
      o.takeProfit.toFixed(o.decimals),
      o.exitPrice.toFixed(o.decimals),
      o.outcome,
      o.pnlPips.toFixed(1),
      o.rMultiple.toFixed(2),
      o.rrRatio.toFixed(2),
      o.barsHeld,
      `"${o.slReason.replace(/"/g, '""')}"`,
      `"${o.tpReason.replace(/"/g, '""')}"`,
    ]);
    const csv = [headers.join(','), ...rows.map((r) => r.join(','))].join('\n');
    const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `tp-sl-${data.symbol}-${data.interval}-${data.totalSignals}orders.csv`;
    a.click();
    URL.revokeObjectURL(url);
  };

  const tpPctOfTotal =
    data && data.totalSignals > 0 ? (data.tpCount / data.totalSignals) * 100 : 0;
  const slPctOfTotal =
    data && data.totalSignals > 0 ? (data.slCount / data.totalSignals) * 100 : 0;
  const flipPctOfTotal =
    data && data.totalSignals > 0 ? (data.flipCount / data.totalSignals) * 100 : 0;
  const openPctOfTotal =
    data && data.totalSignals > 0 ? (data.openCount / data.totalSignals) * 100 : 0;

  return (
    <div className="flex flex-col gap-5">
      {/* Header & Control Strip */}
      <div className="flex flex-col gap-3 border-b border-slate-200 pb-4 dark:border-[#1E2638]">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <h2 className="font-display text-base font-bold tracking-tight text-slate-900 md:text-lg dark:text-slate-100">
              Thống Kê Chạm TP / SL &amp; Lời Lỗ Pip ({targetSignals.toLocaleString()} Lệnh Gần Nhất)
            </h2>
            <p className="mt-1 flex flex-wrap items-center gap-x-2 gap-y-0.5 text-xs text-slate-500 dark:text-slate-400">
              <span>
                {scope === 'all_symbols'
                  ? `Toàn thị trường (${instruments.length} cặp) · ${interval.toUpperCase()}`
                  : scope === 'mtf'
                    ? `${data?.displayName || symbol} · Đa khung (5M / 15M / 30M / 1H)`
                    : `${data?.displayName || symbol} · ${interval.toUpperCase()}`}
              </span>
              <span aria-hidden="true">·</span>
              <span className="font-mono tabular-nums">
                {data ? `${data.barsScanned.toLocaleString()} nến lịch sử` : 'Đang quét...'}
              </span>
              {data && data.dateFrom && data.dateTo && (
                <>
                  <span aria-hidden="true">·</span>
                  <span className="font-mono tabular-nums">
                    {formatDateShort(data.dateFrom)} – {formatDateShort(data.dateTo)}
                  </span>
                </>
              )}
              <span aria-hidden="true">·</span>
              <span>Cấu trúc thị trường (Không repaint)</span>
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            {compact && onExpandFull && (
              <button
                type="button"
                onClick={onExpandFull}
                className="inline-flex min-h-[34px] items-center gap-1.5 rounded-md border border-[#E5A93B] bg-[#E5A93B]/15 px-3 text-xs font-semibold text-[#B87D14] transition-colors hover:bg-[#E5A93B]/25 whitespace-nowrap shrink-0 dark:text-[#E5A93B]"
              >
                Mở toàn màn hình
              </button>
            )}

            <button
              type="button"
              onClick={fetchDashboard}
              disabled={loading}
              className="inline-flex min-h-[34px] items-center gap-1.5 rounded-md border border-slate-300 px-3 text-xs font-medium text-slate-700 transition-colors hover:bg-slate-100 disabled:opacity-50 whitespace-nowrap shrink-0 dark:border-[#243047] dark:text-slate-200 dark:hover:bg-[#1A2233]"
            >
              <RefreshCw className={`h-3.5 w-3.5 ${loading ? 'animate-spin text-[#E5A93B]' : ''}`} />
              <span>Quét lại</span>
            </button>

            <button
              type="button"
              onClick={handleExportCsv}
              disabled={!data || data.orders.length === 0}
              className="inline-flex min-h-[34px] items-center gap-1.5 rounded-md border border-slate-300 px-3 text-xs font-medium text-slate-700 transition-colors hover:bg-slate-100 disabled:opacity-40 whitespace-nowrap shrink-0 dark:border-[#243047] dark:text-slate-200 dark:hover:bg-[#1A2233]"
            >
              <Download className="h-3.5 w-3.5" />
              <span>Xuất CSV</span>
            </button>
          </div>
        </div>

        {/* Interactive Filter Controls Bar */}
        <div className="flex flex-wrap items-center gap-2 text-xs">
          {/* Symbol & TF selectors (shown in full dashboard view) */}
          {!compact && (
            <>
              <select
                value={symbol}
                onChange={(e) => onSymbolChange(e.target.value)}
                aria-label="Chọn cặp tài sản"
                className="min-h-[34px] rounded-md border border-slate-300 bg-white px-2.5 font-mono text-xs font-semibold text-slate-800 dark:border-[#243047] dark:bg-[#0B0E14] dark:text-slate-100"
              >
                {instruments.map((inst) => (
                  <option key={inst.symbol} value={inst.symbol}>
                    {inst.displayName}
                  </option>
                ))}
              </select>

              <select
                value={interval}
                onChange={(e) => onIntervalChange(e.target.value as Timeframe)}
                aria-label="Chọn khung thời gian"
                className="min-h-[34px] rounded-md border border-slate-300 bg-white px-2.5 font-mono text-xs font-semibold text-slate-800 dark:border-[#243047] dark:bg-[#0B0E14] dark:text-slate-100"
              >
                {TIMEFRAME_OPTIONS.map((tf) => (
                  <option key={tf} value={tf}>
                    {tf.toUpperCase()}
                  </option>
                ))}
              </select>
            </>
          )}

          {/* Indicator selector */}
          <select
            value={activeIndicator.id}
            onChange={(e) => onSelectIndicatorId(e.target.value)}
            aria-label="Chọn chỉ báo"
            className="min-h-[34px] max-w-[240px] truncate rounded-md border border-slate-300 bg-white px-2.5 text-xs font-medium text-slate-800 dark:border-[#243047] dark:bg-[#0B0E14] dark:text-slate-200"
          >
            {indicators.map((ind) => (
              <option key={ind.id} value={ind.id}>
                {ind.shortName} — {ind.name}
              </option>
            ))}
          </select>

          {/* Scope Segmented Control */}
          <div className="inline-flex items-center rounded-md border border-slate-200 bg-slate-100 p-0.5 dark:border-[#243047] dark:bg-[#0B0E14]">
            {(
              [
                { id: 'single', label: 'Cặp hiện tại' },
                { id: 'mtf', label: 'Đa khung (MTF)' },
                { id: 'all_symbols', label: 'Toàn thị trường' },
              ] as const
            ).map((opt) => (
              <button
                key={opt.id}
                type="button"
                onClick={() => setScope(opt.id)}
                className={`rounded px-2.5 py-1 font-medium transition-colors whitespace-nowrap shrink-0 ${
                  scope === opt.id
                    ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                    : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                }`}
              >
                {opt.label}
              </button>
            ))}
          </div>

          {/* Sample Size Segmented Control */}
          <div className="inline-flex items-center rounded-md border border-slate-200 bg-slate-100 p-0.5 font-mono tabular-nums dark:border-[#243047] dark:bg-[#0B0E14]">
            {TARGET_OPTIONS.map((cnt) => (
              <button
                key={cnt}
                type="button"
                onClick={() => setTargetSignals(cnt)}
                className={`rounded px-2.5 py-1 font-medium transition-colors whitespace-nowrap shrink-0 ${
                  targetSignals === cnt
                    ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                    : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                }`}
              >
                {cnt.toLocaleString()}
              </button>
            ))}
          </div>

          {/* Evaluation Mode Toggle */}
          <div className="inline-flex items-center rounded-md border border-slate-200 bg-slate-100 p-0.5 dark:border-[#243047] dark:bg-[#0B0E14]">
            <button
              type="button"
              onClick={() => setEvalMode('pure_tp_sl')}
              className={`rounded px-2.5 py-1 font-medium transition-colors whitespace-nowrap shrink-0 ${
                evalMode === 'pure_tp_sl'
                  ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                  : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
              }`}
            >
              TP / SL thuần
            </button>
            <button
              type="button"
              onClick={() => setEvalMode('flip_exit')}
              className={`rounded px-2.5 py-1 font-medium transition-colors whitespace-nowrap shrink-0 ${
                evalMode === 'flip_exit'
                  ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                  : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
              }`}
            >
              Thoát đảo chiều
            </button>
          </div>
        </div>
      </div>

      {/* Loading Skeleton */}
      {loading && !data && (
        <div className="flex flex-col gap-4 py-4">
          <div className="flex items-center gap-2 text-xs text-slate-500 dark:text-slate-400">
            <RefreshCw className="h-3.5 w-3.5 animate-spin text-[#E5A93B]" />
            <span>
              Đang tải nến lịch sử sâu &amp; kiểm toán {targetSignals.toLocaleString()} tín hiệu gần nhất...
            </span>
          </div>
          <div className="grid grid-cols-2 gap-4 lg:grid-cols-5">
            {Array.from({ length: 5 }).map((_, i) => (
              <div
                key={i}
                className="h-24 animate-pulse rounded-lg border border-slate-200 bg-slate-100 dark:border-[#1E2638] dark:bg-[#161C2C]"
              />
            ))}
          </div>
          <div className="h-56 animate-pulse rounded-lg border border-slate-200 bg-slate-100 dark:border-[#1E2638] dark:bg-[#161C2C]" />
        </div>
      )}

      {/* Error State */}
      {error && (
        <div className="flex flex-wrap items-center justify-between gap-3 rounded-lg border border-red-300 bg-red-50/70 p-4 text-xs text-red-700 dark:border-red-500/30 dark:bg-red-500/10 dark:text-red-300">
          <span>Lỗi khi quét lịch sử TP/SL: {error}</span>
          <button
            type="button"
            onClick={fetchDashboard}
            className="rounded-md bg-red-600 px-3 py-1.5 font-medium text-white hover:bg-red-700"
          >
            Thử lại
          </button>
        </div>
      )}

      {/* Populated Dashboard */}
      {data && (
        <div className={`flex flex-col gap-5 transition-opacity ${loading ? 'opacity-65' : ''}`}>
          {/* History-Cap Notice for Yahoo FX pairs when single TF has < targetSignals */}
          {data.historyLimited && data.historyNote && (
            <div className="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-amber-300/70 bg-amber-50/70 px-3.5 py-2.5 text-xs text-amber-900 dark:border-[#E5A93B]/30 dark:bg-[#E5A93B]/10 dark:text-amber-200">
              <span>{data.historyNote}</span>
              {scope === 'single' && (
                <div className="flex items-center gap-2 shrink-0">
                  <button
                    type="button"
                    onClick={() => setScope('mtf')}
                    className="rounded border border-amber-400/60 px-2.5 py-1 font-medium hover:bg-amber-200/50 dark:border-[#E5A93B]/40 dark:hover:bg-[#E5A93B]/20"
                  >
                    Gom Đa khung (MTF)
                  </button>
                  <button
                    type="button"
                    onClick={() => setScope('all_symbols')}
                    className="rounded border border-amber-400/60 px-2.5 py-1 font-medium hover:bg-amber-200/50 dark:border-[#E5A93B]/40 dark:hover:bg-[#E5A93B]/20"
                  >
                    Gom Toàn thị trường
                  </button>
                </div>
              )}
            </div>
          )}

          {/* 5-Column Headline KPI Strip (Flat hairline grid) */}
          <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-5">
            {/* 1. Net Pips */}
            <div className="rounded-lg border border-slate-200 bg-slate-50/60 p-3.5 dark:border-[#1E2638] dark:bg-[#0B0E14]">
              <div className="text-xs text-slate-500 dark:text-slate-400">
                Tổng Lời / Lỗ (Net Pips)
              </div>
              <div
                className={`mt-1.5 font-mono text-2xl font-bold tabular-nums ${
                  data.netPips >= 0
                    ? 'text-emerald-600 dark:text-emerald-400'
                    : 'text-red-600 dark:text-red-400'
                }`}
              >
                {formatPips(data.netPips)}
                <span className="ml-1 text-xs font-medium">pips</span>
              </div>
              <div className="mt-1 font-mono text-[11px] tabular-nums text-slate-500 dark:text-slate-400">
                TB {formatPips(data.expectancyPips)}p/lệnh · {data.netR >= 0 ? '+' : ''}
                {data.netR.toFixed(1)}R
              </div>
            </div>

            {/* 2. TP Hits */}
            <div className="rounded-lg border border-slate-200 bg-slate-50/60 p-3.5 dark:border-[#1E2638] dark:bg-[#0B0E14]">
              <div className="text-xs text-slate-500 dark:text-slate-400">
                Số Lệnh Chạm TP
              </div>
              <div className="mt-1.5 font-mono text-2xl font-bold tabular-nums text-emerald-600 dark:text-emerald-400">
                {data.tpCount.toLocaleString()}
                <span className="ml-1.5 text-xs font-medium text-slate-500 dark:text-slate-400">
                  / {data.totalSignals.toLocaleString()}
                </span>
              </div>
              <div className="mt-1 font-mono text-[11px] tabular-nums text-emerald-600/90 dark:text-emerald-400/90">
                +{formatPips(data.grossWinPips, false)}p · TB +{formatPips(data.avgWinPips, false)}p
              </div>
            </div>

            {/* 3. SL Hits */}
            <div className="rounded-lg border border-slate-200 bg-slate-50/60 p-3.5 dark:border-[#1E2638] dark:bg-[#0B0E14]">
              <div className="text-xs text-slate-500 dark:text-slate-400">
                Số Lệnh Chạm SL
              </div>
              <div className="mt-1.5 font-mono text-2xl font-bold tabular-nums text-red-600 dark:text-red-400">
                {data.slCount.toLocaleString()}
                <span className="ml-1.5 text-xs font-medium text-slate-500 dark:text-slate-400">
                  / {data.totalSignals.toLocaleString()}
                </span>
              </div>
              <div className="mt-1 font-mono text-[11px] tabular-nums text-red-600/90 dark:text-red-400/90">
                -{formatPips(data.grossLossPips, false)}p · TB -{formatPips(data.avgLossPips, false)}p
              </div>
            </div>

            {/* 4. Win Rate & Profit Factor */}
            <div className="rounded-lg border border-slate-200 bg-slate-50/60 p-3.5 dark:border-[#1E2638] dark:bg-[#0B0E14]">
              <div className="text-xs text-slate-500 dark:text-slate-400">
                Tỷ Lệ Thắng &amp; Profit Factor
              </div>
              <div className="mt-1.5 flex items-baseline gap-2 font-mono text-2xl font-bold tabular-nums text-slate-900 dark:text-slate-100">
                <span>{data.winRatePct.toFixed(1)}%</span>
                <span
                  className={`text-sm font-semibold ${
                    data.profitFactorPips >= 1.2
                      ? 'text-emerald-600 dark:text-emerald-400'
                      : data.profitFactorPips >= 1.0
                        ? 'text-amber-600 dark:text-amber-400'
                        : 'text-red-600 dark:text-red-400'
                  }`}
                >
                  PF {data.profitFactorPips.toFixed(2)}
                </span>
              </div>
              <div className="mt-1 font-mono text-[11px] tabular-nums text-slate-500 dark:text-slate-400">
                R:R 1:{data.avgRR.toFixed(2)} · Chuỗi {data.maxWinStreak}W / {data.maxLossStreak}L
              </div>
            </div>

            {/* 5. Open & Max Drawdown */}
            <div className="col-span-2 rounded-lg border border-slate-200 bg-slate-50/60 p-3.5 sm:col-span-1 dark:border-[#1E2638] dark:bg-[#0B0E14]">
              <div className="text-xs text-slate-500 dark:text-slate-400">
                Đang Mở &amp; Max DD (Pip)
              </div>
              <div className="mt-1.5 font-mono text-2xl font-bold tabular-nums text-slate-900 dark:text-slate-100">
                -{formatPips(data.maxDrawdownPips, false)}
                <span className="ml-1 text-xs font-medium text-slate-500 dark:text-slate-400">p DD</span>
              </div>
              <div className="mt-1 font-mono text-[11px] tabular-nums text-slate-500 dark:text-slate-400">
                {data.openCount} lệnh mở
                {data.openCount > 0 ? ` (${formatPips(data.floatingPips)}p)` : ''} · TB{' '}
                {data.avgBarsHeld} nến
              </div>
            </div>
          </div>

          {/* 2-Column Analytical Row: Pip Equity Curve (8 cols) + Ratio & Long/Short (4 cols) */}
          <div className="grid grid-cols-1 items-stretch gap-4 lg:grid-cols-12">
            {/* Cumulative Pip Equity & Drawdown */}
            <div className="flex flex-col justify-between rounded-lg border border-slate-200 bg-white p-4 lg:col-span-8 dark:border-[#1E2638] dark:bg-[#111622]">
              <PipEquityCurveChart curve={data.pipCurve} />
            </div>

            {/* TP vs SL Proportion + Long vs Short Breakdown */}
            <div className="flex flex-col justify-between gap-4 rounded-lg border border-slate-200 bg-white p-4 lg:col-span-4 dark:border-[#1E2638] dark:bg-[#111622]">
              <div>
                <div className="flex items-center justify-between text-xs font-medium text-slate-700 dark:text-slate-300">
                  <span>Tỷ trọng Kết quả ({data.totalSignals.toLocaleString()} lệnh)</span>
                  <span className="font-mono text-[11px] tabular-nums text-slate-500 dark:text-slate-400">
                    {data.closedCount} đã chốt
                  </span>
                </div>

                {/* Proportional Bar */}
                <div className="mt-2.5 flex h-3 w-full overflow-hidden rounded-xs bg-slate-200 dark:bg-[#161C2C]">
                  {tpPctOfTotal > 0 && (
                    <div
                      className="bg-emerald-500 transition-all"
                      style={{ width: `${tpPctOfTotal}%` }}
                      title={`TP: ${data.tpCount}`}
                    />
                  )}
                  {slPctOfTotal > 0 && (
                    <div
                      className="bg-red-500 transition-all"
                      style={{ width: `${slPctOfTotal}%` }}
                      title={`SL: ${data.slCount}`}
                    />
                  )}
                  {flipPctOfTotal > 0 && (
                    <div
                      className="bg-slate-400 transition-all"
                      style={{ width: `${flipPctOfTotal}%` }}
                      title={`Flip: ${data.flipCount}`}
                    />
                  )}
                  {openPctOfTotal > 0 && (
                    <div
                      className="bg-[#E5A93B] transition-all"
                      style={{ width: `${openPctOfTotal}%` }}
                      title={`Open: ${data.openCount}`}
                    />
                  )}
                </div>

                <div className="mt-2.5 flex flex-wrap items-center justify-between gap-2 font-mono text-[11px] tabular-nums">
                  <span className="text-emerald-600 dark:text-emerald-400">
                    TP {data.tpCount} ({tpPctOfTotal.toFixed(1)}%)
                  </span>
                  <span className="text-red-600 dark:text-red-400">
                    SL {data.slCount} ({slPctOfTotal.toFixed(1)}%)
                  </span>
                  {data.flipCount > 0 && (
                    <span className="text-slate-500 dark:text-slate-400">
                      Flip {data.flipCount}
                    </span>
                  )}
                  <span className="text-[#B87D14] dark:text-[#E5A93B]">
                    Mở {data.openCount}
                  </span>
                </div>
              </div>

              {/* LONG vs SHORT Comparison */}
              <div className="border-t border-slate-200 pt-3 dark:border-[#1E2638]">
                <div className="mb-2 text-xs font-medium text-slate-700 dark:text-slate-300">
                  Phân tích theo Chiều (LONG vs SHORT)
                </div>
                <table className="w-full border-collapse text-xs">
                  <thead>
                    <tr className="border-b border-slate-200 text-slate-500 dark:border-[#1E2638] dark:text-slate-400">
                      <th className="py-1.5 text-left font-medium">Chiều</th>
                      <th className="py-1.5 text-right font-medium">TP / SL</th>
                      <th className="py-1.5 text-right font-medium">WR</th>
                      <th className="py-1.5 text-right font-medium">Net Pips</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100 font-mono tabular-nums dark:divide-[#1E2638]/70">
                    <tr>
                      <td className="py-2 font-sans font-semibold text-emerald-600 dark:text-emerald-400">
                        ▲ LONG ({data.longStats.total})
                      </td>
                      <td className="py-2 text-right text-slate-700 dark:text-slate-300">
                        <span className="text-emerald-600 dark:text-emerald-400">
                          {data.longStats.tp}
                        </span>
                        {' / '}
                        <span className="text-red-600 dark:text-red-400">{data.longStats.sl}</span>
                      </td>
                      <td className="py-2 text-right text-slate-700 dark:text-slate-300">
                        {data.longStats.winRatePct.toFixed(1)}%
                      </td>
                      <td
                        className={`py-2 text-right font-semibold ${
                          data.longStats.netPips >= 0
                            ? 'text-emerald-600 dark:text-emerald-400'
                            : 'text-red-600 dark:text-red-400'
                        }`}
                      >
                        {formatPips(data.longStats.netPips)}p
                      </td>
                    </tr>
                    <tr>
                      <td className="py-2 font-sans font-semibold text-red-600 dark:text-red-400">
                        ▼ SHORT ({data.shortStats.total})
                      </td>
                      <td className="py-2 text-right text-slate-700 dark:text-slate-300">
                        <span className="text-emerald-600 dark:text-emerald-400">
                          {data.shortStats.tp}
                        </span>
                        {' / '}
                        <span className="text-red-600 dark:text-red-400">{data.shortStats.sl}</span>
                      </td>
                      <td className="py-2 text-right text-slate-700 dark:text-slate-300">
                        {data.shortStats.winRatePct.toFixed(1)}%
                      </td>
                      <td
                        className={`py-2 text-right font-semibold ${
                          data.shortStats.netPips >= 0
                            ? 'text-emerald-600 dark:text-emerald-400'
                            : 'text-red-600 dark:text-red-400'
                        }`}
                      >
                        {formatPips(data.shortStats.netPips)}p
                      </td>
                    </tr>
                  </tbody>
                </table>
                <div className="mt-2 flex items-center justify-between font-mono text-[11px] tabular-nums text-slate-500 dark:text-slate-400">
                  <span>Lệnh lời nhất: +{formatPips(data.bestTradePips, false)}p</span>
                  <span>Lệnh lỗ nhất: {formatPips(data.worstTradePips)}p</span>
                </div>
              </div>
            </div>
          </div>

          {/* Consistency & Group Breakdown Section */}
          <div className="border-t border-slate-200 pt-4 dark:border-[#1E2638]">
            <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
              <div className="text-xs font-semibold text-slate-900 dark:text-slate-100">
                {breakdownView === 'buckets'
                  ? 'Độ ổn định theo từng cụm lệnh (Cũ → Mới nhất)'
                  : breakdownView === 'symbols'
                    ? 'Hiệu suất TP / SL & Pip theo từng Cặp tài sản'
                    : 'Hiệu suất TP / SL & Pip theo từng Khung thời gian'}
              </div>
              <div className="inline-flex items-center rounded-md border border-slate-200 bg-slate-100 p-0.5 text-xs dark:border-[#243047] dark:bg-[#0B0E14]">
                <button
                  type="button"
                  onClick={() => setBreakdownView('buckets')}
                  className={`rounded px-2.5 py-1 font-medium transition-colors whitespace-nowrap shrink-0 ${
                    breakdownView === 'buckets'
                      ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                      : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                  }`}
                >
                  Theo cụm lệnh
                </button>
                {data.bySymbol.length > 1 && (
                  <button
                    type="button"
                    onClick={() => setBreakdownView('symbols')}
                    className={`rounded px-2.5 py-1 font-medium transition-colors whitespace-nowrap shrink-0 ${
                      breakdownView === 'symbols'
                        ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                        : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                    }`}
                  >
                    Theo cặp ({data.bySymbol.length})
                  </button>
                )}
                {data.byTimeframe.length > 1 && (
                  <button
                    type="button"
                    onClick={() => setBreakdownView('timeframes')}
                    className={`rounded px-2.5 py-1 font-medium transition-colors whitespace-nowrap shrink-0 ${
                      breakdownView === 'timeframes'
                        ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                        : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                    }`}
                  >
                    Theo khung ({data.byTimeframe.length})
                  </button>
                )}
              </div>
            </div>

            {breakdownView === 'buckets' ? (
              <BucketConsistencyChart buckets={data.byBucket} />
            ) : (
              <div className="overflow-x-auto">
                <table className="w-full border-collapse text-left text-xs">
                  <thead className="bg-slate-50 text-slate-500 dark:bg-[#161C2C] dark:text-slate-400">
                    <tr className="border-b border-slate-200 dark:border-[#1E2638]">
                      <th className="px-3 py-2 font-medium">
                        {breakdownView === 'symbols' ? 'Cặp tài sản' : 'Khung thời gian'}
                      </th>
                      <th className="px-3 py-2 text-right font-medium">Tổng lệnh</th>
                      <th className="px-3 py-2 text-right font-medium">Chạm TP</th>
                      <th className="px-3 py-2 text-right font-medium">Chạm SL</th>
                      <th className="px-3 py-2 text-right font-medium">Win Rate</th>
                      <th className="px-3 py-2 text-right font-medium">Tổng Pip Lời</th>
                      <th className="px-3 py-2 text-right font-medium">Tổng Pip Lỗ</th>
                      <th className="px-3 py-2 text-right font-medium">Lời / Lỗ Ròng</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100 font-mono tabular-nums dark:divide-[#1E2638]/70">
                    {(breakdownView === 'symbols' ? data.bySymbol : data.byTimeframe).map((g) => (
                      <tr
                        key={g.key}
                        className="hover:bg-slate-50/70 dark:hover:bg-[#161C2C]/60"
                      >
                        <td className="px-3 py-2 font-sans font-semibold text-slate-900 dark:text-slate-100">
                          {g.label}
                        </td>
                        <td className="px-3 py-2 text-right text-slate-600 dark:text-slate-300">
                          {g.total}
                        </td>
                        <td className="px-3 py-2 text-right text-emerald-600 dark:text-emerald-400">
                          {g.tp}
                        </td>
                        <td className="px-3 py-2 text-right text-red-600 dark:text-red-400">
                          {g.sl}
                        </td>
                        <td className="px-3 py-2 text-right text-slate-700 dark:text-slate-200">
                          {g.winRatePct.toFixed(1)}%
                        </td>
                        <td className="px-3 py-2 text-right text-emerald-600 dark:text-emerald-400">
                          +{formatPips(g.grossWinPips, false)}p
                        </td>
                        <td className="px-3 py-2 text-right text-red-600 dark:text-red-400">
                          -{formatPips(g.grossLossPips, false)}p
                        </td>
                        <td
                          className={`px-3 py-2 text-right font-semibold ${
                            g.netPips >= 0
                              ? 'text-emerald-600 dark:text-emerald-400'
                              : 'text-red-600 dark:text-red-400'
                          }`}
                        >
                          {formatPips(g.netPips)}p
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          {/* 1,000-Order Audit Ledger */}
          <div className="border-t border-slate-200 pt-4 dark:border-[#1E2638]">
            <div className="mb-3 flex flex-wrap items-center justify-between gap-3">
              <div className="flex flex-wrap items-center gap-1 rounded-md border border-slate-200 bg-slate-100 p-0.5 text-xs dark:border-[#243047] dark:bg-[#0B0E14]">
                {(
                  [
                    { id: 'ALL', label: `Tất cả (${data.totalSignals})` },
                    { id: 'TP', label: `Chạm TP (${data.tpCount})` },
                    { id: 'SL', label: `Chạm SL (${data.slCount})` },
                    { id: 'OPEN', label: `Đang mở (${data.openCount})` },
                    { id: 'LONG', label: `LONG (${data.longStats.total})` },
                    { id: 'SHORT', label: `SHORT (${data.shortStats.total})` },
                  ] as const
                ).map((tab) => (
                  <button
                    key={tab.id}
                    type="button"
                    onClick={() => {
                      setOrderFilter(tab.id);
                      setPage(1);
                    }}
                    className={`rounded px-2.5 py-1 font-medium transition-colors whitespace-nowrap shrink-0 ${
                      orderFilter === tab.id
                        ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                        : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                    }`}
                  >
                    {tab.label}
                  </button>
                ))}
              </div>

              <div className="relative min-w-[200px] flex-1 sm:max-w-[260px]">
                <Search className="pointer-events-none absolute top-1/2 left-2.5 h-3.5 w-3.5 -translate-y-1/2 text-slate-400" />
                <input
                  type="text"
                  value={searchQuery}
                  onChange={(e) => {
                    setSearchQuery(e.target.value);
                    setPage(1);
                  }}
                  placeholder="Tìm cặp, cấu trúc SL / TP..."
                  className="w-full rounded-md border border-slate-300 bg-white py-1.5 pr-3 pl-8 text-xs text-slate-800 placeholder:text-slate-400 focus:border-[#E5A93B] focus:outline-none dark:border-[#243047] dark:bg-[#0B0E14] dark:text-slate-200"
                />
              </div>
            </div>

            {filteredOrders.length === 0 ? (
              <p className="py-8 text-center text-xs text-slate-500 dark:text-slate-400">
                Không có lệnh nào khớp với bộ lọc hiện tại.
              </p>
            ) : (
              <>
                <div className="overflow-x-auto">
                  <table className="w-full border-collapse text-left text-xs">
                    <thead className="sticky top-0 bg-slate-50 text-slate-500 dark:bg-[#161C2C] dark:text-slate-400">
                      <tr className="border-b border-slate-200 dark:border-[#1E2638]">
                        <th className="py-2 pr-2.5 font-medium">#</th>
                        <th className="py-2 pr-3 font-medium">Thời gian vào</th>
                        {(scope === 'all_symbols' || scope === 'mtf') && (
                          <th className="py-2 pr-3 font-medium">Cặp / TF</th>
                        )}
                        <th className="py-2 pr-3 font-medium">Chiều</th>
                        <th className="py-2 pr-3 text-right font-medium">Entry</th>
                        <th className="hidden py-2 pr-3 text-right font-medium md:table-cell">SL</th>
                        <th className="hidden py-2 pr-3 text-right font-medium md:table-cell">TP</th>
                        <th className="py-2 pr-3 font-medium">Kết quả</th>
                        <th className="py-2 pr-3 text-right font-medium">Lời / Lỗ (Pip)</th>
                        <th className="hidden py-2 pr-3 text-right font-medium sm:table-cell">R:R</th>
                        <th className="hidden py-2 pr-3 text-right font-medium lg:table-cell">Nến</th>
                        <th className="hidden py-2 font-medium xl:table-cell">Cấu trúc SL → TP</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100 font-mono tabular-nums dark:divide-[#1E2638]/70">
                      {pagedOrders.map((o) => (
                        <tr
                          key={`${o.symbol}-${o.interval}-${o.seq}-${o.entryTime}`}
                          onClick={() => onInspectOrder?.(o)}
                          className={`transition-colors ${
                            onInspectOrder
                              ? 'cursor-pointer hover:bg-slate-50/80 dark:hover:bg-[#161C2C]/70'
                              : ''
                          }`}
                        >
                          <td className="py-2 pr-2.5 text-slate-500 dark:text-slate-400">
                            <span className="inline-flex items-center gap-1">
                              {onInspectOrder && (
                                <Crosshair className="h-3 w-3 text-slate-400 opacity-60" />
                              )}
                              {o.seq}
                            </span>
                          </td>
                          <td className="py-2 pr-3 whitespace-nowrap text-slate-600 dark:text-slate-300">
                            {formatDateTime(o.entryTime)}
                          </td>
                          {(scope === 'all_symbols' || scope === 'mtf') && (
                            <td className="py-2 pr-3 font-sans font-medium whitespace-nowrap text-slate-800 dark:text-slate-200">
                              {o.displayName} · {o.interval.toUpperCase()}
                            </td>
                          )}
                          <td className="py-2 pr-3 font-sans font-semibold whitespace-nowrap">
                            <span
                              className={`inline-flex items-center gap-1 ${
                                o.side === 'LONG'
                                  ? 'text-emerald-600 dark:text-emerald-400'
                                  : 'text-red-600 dark:text-red-400'
                              }`}
                            >
                              {o.side === 'LONG' ? (
                                <TrendingUp className="h-3.5 w-3.5" />
                              ) : (
                                <TrendingDown className="h-3.5 w-3.5" />
                              )}
                              {o.side}
                            </span>
                          </td>
                          <td className="py-2 pr-3 text-right text-slate-900 dark:text-slate-100">
                            {o.entryPrice.toFixed(o.decimals)}
                          </td>
                          <td className="hidden py-2 pr-3 text-right text-red-600 md:table-cell dark:text-red-400">
                            {o.stopLoss.toFixed(o.decimals)}
                          </td>
                          <td className="hidden py-2 pr-3 text-right text-emerald-600 md:table-cell dark:text-emerald-400">
                            {o.takeProfit.toFixed(o.decimals)}
                          </td>
                          <td className="py-2 pr-3 font-sans font-semibold whitespace-nowrap">
                            <span
                              className={
                                o.outcome === 'TP'
                                  ? 'text-emerald-600 dark:text-emerald-400'
                                  : o.outcome === 'SL'
                                    ? 'text-red-600 dark:text-red-400'
                                    : o.outcome === 'OPEN'
                                      ? 'text-[#B87D14] dark:text-[#E5A93B]'
                                      : 'text-slate-500 dark:text-slate-400'
                              }
                            >
                              {o.outcome === 'TP'
                                ? 'TP ✓'
                                : o.outcome === 'SL'
                                  ? 'SL ✕'
                                  : o.outcome === 'OPEN'
                                    ? 'Đang mở'
                                    : 'Đảo chiều'}
                            </span>
                          </td>
                          <td
                            className={`py-2 pr-3 text-right font-semibold whitespace-nowrap ${
                              o.pnlPips >= 0
                                ? 'text-emerald-600 dark:text-emerald-400'
                                : 'text-red-600 dark:text-red-400'
                            }`}
                          >
                            {formatPips(o.pnlPips)}p
                          </td>
                          <td className="hidden py-2 pr-3 text-right text-slate-600 sm:table-cell dark:text-slate-300">
                            1:{o.rrRatio.toFixed(1)}
                          </td>
                          <td className="hidden py-2 pr-3 text-right text-slate-500 lg:table-cell dark:text-slate-400">
                            {o.barsHeld}
                          </td>
                          <td className="hidden max-w-[230px] truncate py-2 font-sans text-[11px] text-slate-500 xl:table-cell dark:text-slate-400">
                            {o.slReason} → {o.tpReason}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>

                {/* Pagination Bar */}
                <div className="mt-3 flex flex-wrap items-center justify-between gap-2 border-t border-slate-200 pt-3 text-xs text-slate-500 dark:border-[#1E2638] dark:text-slate-400">
                  <span className="font-mono tabular-nums">
                    Hiển thị {(safePage - 1) * pageSize + 1}–
                    {Math.min(safePage * pageSize, filteredOrders.length)} /{' '}
                    {filteredOrders.length.toLocaleString()} lệnh
                  </span>
                  <div className="flex items-center gap-1.5">
                    <button
                      type="button"
                      disabled={safePage <= 1}
                      onClick={() => setPage((p) => Math.max(1, p - 1))}
                      className="inline-flex min-h-[30px] items-center gap-1 rounded border border-slate-300 px-2.5 font-medium text-slate-700 hover:bg-slate-100 disabled:opacity-40 dark:border-[#243047] dark:text-slate-200 dark:hover:bg-[#1A2233]"
                    >
                      <ChevronLeft className="h-3.5 w-3.5" />
                      Trước
                    </button>
                    <span className="px-2 font-mono tabular-nums text-slate-700 dark:text-slate-300">
                      Trang {safePage} / {totalPages}
                    </span>
                    <button
                      type="button"
                      disabled={safePage >= totalPages}
                      onClick={() => setPage((p) => Math.min(totalPages, p + 1))}
                      className="inline-flex min-h-[30px] items-center gap-1 rounded border border-slate-300 px-2.5 font-medium text-slate-700 hover:bg-slate-100 disabled:opacity-40 dark:border-[#243047] dark:text-slate-200 dark:hover:bg-[#1A2233]"
                    >
                      Sau
                      <ChevronRight className="h-3.5 w-3.5" />
                    </button>
                  </div>
                </div>
              </>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
