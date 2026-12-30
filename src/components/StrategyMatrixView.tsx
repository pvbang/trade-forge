import { useMemo, useState } from 'react';
import { ArrowUpDown, Play } from 'lucide-react';
import type { EaStrategyMeta } from '../types/trading';

interface StrategyMatrixViewProps {
  strategies: EaStrategyMeta[];
  onInspectStrategy: (strategyId: number, symbol: string) => void;
}

type MatrixMode = 'base1x' | 'stress2x' | 'mt5_2026';
type SortKey = 'id' | 'net_r' | 'pf' | 'wr' | 'rr' | 'dd_r' | 'calmar' | 'pos_yrs';

const YEARS = ['2021', '2022', '2023', '2024', '2025', '2026'];

export default function StrategyMatrixView({
  strategies,
  onInspectStrategy,
}: StrategyMatrixViewProps) {
  const [mode, setMode] = useState<MatrixMode>('base1x');
  const [groupFilter, setGroupFilter] = useState<'ALL' | 'A' | 'B' | 'C' | 'D'>('ALL');
  const [sortKey, setSortKey] = useState<SortKey>('id');
  const [sortAsc, setSortAsc] = useState<boolean>(true);

  const toggleSort = (k: SortKey) => {
    if (sortKey === k) setSortAsc((v) => !v);
    else {
      setSortKey(k);
      setSortAsc(k === 'id' || k === 'dd_r');
    }
  };

  const rows = useMemo(() => {
    const filtered = strategies.filter((s) => groupFilter === 'ALL' || s.group === groupFilter);
    return filtered.slice().sort((a, b) => {
      const sa = mode === 'stress2x' ? a.stats_2x : a.stats_1x;
      const sb = mode === 'stress2x' ? b.stats_2x : b.stats_1x;
      const va = sortKey === 'id' ? a.id : sa[sortKey];
      const vb = sortKey === 'id' ? b.id : sb[sortKey];
      return sortAsc ? va - vb : vb - va;
    });
  }, [strategies, groupFilter, mode, sortKey, sortAsc]);

  return (
    <div className="flex flex-col gap-5">
      <div className="flex flex-wrap items-end justify-between gap-4 border-b border-[#DCE3ED] pb-4 dark:border-[#1D2636]">
        <div className="max-w-2xl">
          <h2 className="font-display text-xl font-bold tracking-tight text-slate-900 dark:text-[#E6ECF5]">
            20-Strategy 6-Year Real-Tick Comparison Matrix (Enum 0–19)
          </h2>
          <p className="mt-1 text-xs leading-relaxed text-slate-600 dark:text-[#8A99B0]">
            Transparent year-by-year performance across 2021–2026 on Exness real ticks (full Bid/Ask + slippage + commission + DST Wed-3× swap), alongside Stress 2.0× and authoritative MT5 Strategy Tester Model=4 2026 benchmarks.
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2 text-xs">
          <div className="flex items-center rounded-md border border-[#DCE3ED] bg-white p-0.5 dark:border-[#1D2636] dark:bg-[#11161F]">
            {(
              [
                ['base1x', 'Base 1.0× (6Y)'],
                ['stress2x', 'Stress 2.0× (6Y)'],
                ['mt5_2026', 'MT5 Model=4 (2026)'],
              ] as const
            ).map(([m, label]) => (
              <button
                key={m}
                type="button"
                onClick={() => setMode(m)}
                className={`rounded px-3 py-1.5 font-medium transition-colors ${
                  mode === m
                    ? m === 'stress2x'
                      ? 'bg-rose-600 text-white'
                      : 'bg-slate-900 text-white dark:bg-[#D9A441] dark:text-slate-950'
                    : 'text-slate-600 hover:text-slate-900 dark:text-[#8A99B0] dark:hover:text-[#E6ECF5]'
                }`}
              >
                {label}
              </button>
            ))}
          </div>
        </div>
      </div>

      {/* Group Filter Pills */}
      <div className="flex flex-wrap items-center justify-between gap-3 text-xs">
        <div className="flex flex-wrap items-center gap-1.5">
          {(
            [
              ['ALL', 'All 20 Strategies'],
              ['A', 'Group A · Flagship (0–7)'],
              ['B', 'Group B · Legacy & Swing (8–13)'],
              ['C', 'Group C · Multi-Asset (14–16)'],
              ['D', 'Group D · Sniper Convex (17–19)'],
            ] as const
          ).map(([g, label]) => (
            <button
              key={g}
              type="button"
              onClick={() => setGroupFilter(g)}
              className={`rounded-md px-3 py-1.5 font-medium transition-colors ${
                groupFilter === g
                  ? 'bg-slate-900 text-white dark:bg-[#1D2636] dark:text-[#D9A441]'
                  : 'border border-[#DCE3ED] bg-white text-slate-600 hover:text-slate-900 dark:border-[#1D2636] dark:bg-[#11161F] dark:text-[#8A99B0]'
              }`}
            >
              {label}
            </button>
          ))}
        </div>
        <span className="text-[11px] text-slate-500 dark:text-[#8A99B0]">
          Click any column header to sort · Click Replay to inspect real executions on chart
        </span>
      </div>

      {/* Matrix Table */}
      <div className="overflow-x-auto rounded-lg border border-[#DCE3ED] bg-white dark:border-[#1D2636] dark:bg-[#11161F]">
        {mode !== 'mt5_2026' ? (
          <table className="w-full text-left font-mono text-xs tabular-nums">
            <thead className="border-b border-[#DCE3ED] bg-[#F4F6F9] text-[11px] text-slate-500 dark:border-[#1D2636] dark:bg-[#0D1118] dark:text-[#8A99B0]">
              <tr>
                <th className="cursor-pointer px-3 py-2.5 font-sans font-semibold" onClick={() => toggleSort('id')}>
                  <span className="inline-flex items-center gap-1">ID <ArrowUpDown className="h-3 w-3" /></span>
                </th>
                <th className="px-3 py-2.5 font-sans font-semibold">Strategy</th>
                <th className="px-2.5 py-2.5 font-sans font-semibold">Sym</th>
                <th className="px-2.5 py-2.5 text-right font-sans font-semibold">Trades</th>
                <th className="cursor-pointer px-2.5 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('wr')}>
                  WR%
                </th>
                <th className="cursor-pointer px-2.5 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('rr')}>
                  R:R
                </th>
                <th className="cursor-pointer px-2.5 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('pf')}>
                  PF
                </th>
                {YEARS.map((y) => (
                  <th key={y} className="px-2 py-2.5 text-right font-sans font-semibold">
                    {y}
                  </th>
                ))}
                <th className="cursor-pointer px-2.5 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('net_r')}>
                  Net R
                </th>
                <th className="cursor-pointer px-2.5 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('dd_r')}>
                  MaxDD
                </th>
                <th className="cursor-pointer px-2.5 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('calmar')}>
                  Calmar
                </th>
                <th className="cursor-pointer px-2.5 py-2.5 text-center font-sans font-semibold" onClick={() => toggleSort('pos_yrs')}>
                  Yrs+
                </th>
                <th className="px-3 py-2.5 text-right font-sans font-semibold">Action</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100 dark:divide-[#1D2636]/70">
              {rows.map((s) => {
                const st = mode === 'stress2x' ? s.stats_2x : s.stats_1x;
                return (
                  <tr key={s.id} className="hover:bg-slate-50 dark:hover:bg-[#161D2A]">
                    <td className="px-3 py-2.5 font-semibold text-slate-500 dark:text-[#8A99B0]">{s.id}</td>
                    <td className="px-3 py-2.5 font-sans">
                      <div className="font-semibold text-slate-900 dark:text-[#E6ECF5]">{s.name}</div>
                      <div className="text-[11px] text-slate-500 dark:text-[#8A99B0]">{s.style}</div>
                    </td>
                    <td className="px-2.5 py-2.5 text-slate-600 dark:text-slate-300">{s.defaultSym}</td>
                    <td className="px-2.5 py-2.5 text-right text-slate-700 dark:text-slate-300">
                      {st.n.toLocaleString()}
                    </td>
                    <td className="px-2.5 py-2.5 text-right">{st.wr.toFixed(1)}%</td>
                    <td className="px-2.5 py-2.5 text-right text-[#A67518] dark:text-[#D9A441]">
                      {st.rr.toFixed(2)}×
                    </td>
                    <td className={`px-2.5 py-2.5 text-right font-semibold ${st.pf >= 1.3 ? 'text-emerald-600 dark:text-emerald-400' : st.pf < 1.0 ? 'text-rose-600 dark:text-rose-400' : ''}`}>
                      {st.pf.toFixed(2)}
                    </td>
                    {YEARS.map((y) => {
                      const v = st.years[y] ?? 0;
                      return (
                        <td
                          key={y}
                          className={`px-2 py-2.5 text-right ${
                            v > 0
                              ? 'text-emerald-600 dark:text-emerald-400'
                              : v < 0
                                ? 'text-rose-600 dark:text-rose-400'
                                : 'text-slate-400'
                          }`}
                        >
                          {v >= 0 ? '+' : ''}
                          {v.toFixed(1)}
                        </td>
                      );
                    })}
                    <td
                      className={`px-2.5 py-2.5 text-right font-bold ${
                        st.net_r >= 0 ? 'text-emerald-600 dark:text-emerald-400' : 'text-rose-600 dark:text-rose-400'
                      }`}
                    >
                      {st.net_r >= 0 ? '+' : ''}
                      {st.net_r.toFixed(1)}R
                    </td>
                    <td className="px-2.5 py-2.5 text-right text-rose-600 dark:text-rose-400">
                      {st.dd_r.toFixed(1)}R
                    </td>
                    <td className="px-2.5 py-2.5 text-right font-semibold">{st.calmar.toFixed(2)}</td>
                    <td className="px-2.5 py-2.5 text-center">
                      <span
                        className={`inline-block rounded px-1.5 py-0.5 text-[11px] font-semibold ${
                          st.pos_yrs === 6
                            ? 'bg-emerald-500/15 text-emerald-700 dark:text-emerald-400'
                            : st.pos_yrs >= 5
                              ? 'bg-amber-500/15 text-[#A67518] dark:text-[#D9A441]'
                              : 'bg-rose-500/15 text-rose-700 dark:text-rose-400'
                        }`}
                      >
                        {st.pos_yrs}/6
                      </span>
                    </td>
                    <td className="px-3 py-2.5 text-right font-sans">
                      <button
                        type="button"
                        onClick={() => onInspectStrategy(s.id, s.defaultSym)}
                        className="inline-flex items-center gap-1 rounded border border-[#DCE3ED] bg-[#F4F6F9] px-2.5 py-1 text-[11px] font-medium text-slate-800 hover:border-[#A67518] hover:text-[#A67518] dark:border-[#1D2636] dark:bg-[#0D1118] dark:text-[#E6ECF5] dark:hover:border-[#D9A441] dark:hover:text-[#D9A441]"
                      >
                        <Play className="h-3 w-3" />
                        Replay
                      </button>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        ) : (
          <table className="w-full text-left font-mono text-xs tabular-nums">
            <thead className="border-b border-[#DCE3ED] bg-[#F4F6F9] text-[11px] text-slate-500 dark:border-[#1D2636] dark:bg-[#0D1118] dark:text-[#8A99B0]">
              <tr>
                <th className="px-3 py-2.5 font-sans font-semibold">ID</th>
                <th className="px-3 py-2.5 font-sans font-semibold">Strategy</th>
                <th className="px-3 py-2.5 font-sans font-semibold">MT5 Symbol</th>
                <th className="px-3 py-2.5 text-right font-sans font-semibold">Deposit / Risk</th>
                <th className="px-3 py-2.5 text-right font-sans font-semibold">Trades</th>
                <th className="px-3 py-2.5 text-right font-sans font-semibold">WR%</th>
                <th className="px-3 py-2.5 text-right font-sans font-semibold">R:R</th>
                <th className="px-3 py-2.5 text-right font-sans font-semibold">PF</th>
                <th className="px-3 py-2.5 text-right font-sans font-semibold">Net USD (%)</th>
                <th className="px-3 py-2.5 text-right font-sans font-semibold">EqDD%</th>
                <th className="px-3 py-2.5 text-right font-sans font-semibold">MaxCL</th>
                <th className="px-3 py-2.5 text-right font-sans font-semibold">Action</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100 dark:divide-[#1D2636]/70">
              {rows.map((s) => {
                const m = s.mt5_2026;
                return (
                  <tr key={s.id} className="hover:bg-slate-50 dark:hover:bg-[#161D2A]">
                    <td className="px-3 py-2.5 font-semibold text-slate-500 dark:text-[#8A99B0]">{s.id}</td>
                    <td className="px-3 py-2.5 font-sans">
                      <div className="font-semibold text-slate-900 dark:text-[#E6ECF5]">{s.name}</div>
                      <div className="text-[11px] text-slate-500 dark:text-[#8A99B0]">{s.engine}</div>
                    </td>
                    <td className="px-3 py-2.5">{m?.sym ?? s.defaultSym}</td>
                    <td className="px-3 py-2.5 text-right">
                      {m ? `$${(m.dep / 1000).toFixed(0)}k · ${m.risk}%` : '—'}
                    </td>
                    <td className="px-3 py-2.5 text-right">{m ? m.trades.toLocaleString() : '—'}</td>
                    <td className="px-3 py-2.5 text-right">{m ? `${m.wr.toFixed(1)}%` : '—'}</td>
                    <td className="px-3 py-2.5 text-right text-[#A67518] dark:text-[#D9A441]">
                      {m ? `${m.rr.toFixed(2)}×` : '—'}
                    </td>
                    <td className="px-3 py-2.5 text-right font-semibold text-emerald-600 dark:text-emerald-400">
                      {m ? m.pf.toFixed(2) : '—'}
                    </td>
                    <td className="px-3 py-2.5 text-right font-bold text-emerald-600 dark:text-emerald-400">
                      {m && m.netUsd > 0 ? `+$${m.netUsd.toLocaleString('en-US', { maximumFractionDigits: 0 })} (+${m.retPct.toFixed(1)}%)` : 'Ref Log'}
                    </td>
                    <td className="px-3 py-2.5 text-right text-rose-600 dark:text-rose-400">
                      {m ? `${m.eqDdPct.toFixed(2)}%` : '—'}
                    </td>
                    <td className="px-3 py-2.5 text-right">{m ? m.maxCl : '—'}</td>
                    <td className="px-3 py-2.5 text-right font-sans">
                      <button
                        type="button"
                        onClick={() => onInspectStrategy(s.id, s.defaultSym)}
                        className="inline-flex items-center gap-1 rounded border border-[#DCE3ED] bg-[#F4F6F9] px-2.5 py-1 text-[11px] font-medium text-slate-800 hover:border-[#A67518] hover:text-[#A67518] dark:border-[#1D2636] dark:bg-[#0D1118] dark:text-[#E6ECF5]"
                      >
                        <Play className="h-3 w-3" />
                        Replay
                      </button>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        )}
      </div>
    </div>
  );
}
