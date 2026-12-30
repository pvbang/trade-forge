import { useMemo, useState } from 'react';
import { ArrowUpDown, Play } from 'lucide-react';
import type { EaStrategyMeta, Mt5FairCell, StrategyGroupCode } from '../types/trading';

interface StrategyMatrixViewProps {
  strategies: EaStrategyMeta[];
  onInspectStrategy: (strategyId: number, symbol: string) => void;
}

type MatrixMode = 'base1x' | 'stress2x' | 'mt5_fair';
type SortKey = 'id' | 'net_r' | 'pf' | 'wr' | 'rr' | 'dd_r' | 'calmar' | 'pos_yrs' | 'pos_m_pct' | 'stag_d';
type Mt5Sizing = 'fixed' | 'risk1';
type Mt5Cap = 'c0' | 'c6';
type Mt5Delay = 'd10' | 'd100' | 'drnd';

const YEARS = ['2021', '2022', '2023', '2024', '2025', '2026'];

const GROUP_PILLS: Array<{ code: 'ALL' | StrategyGroupCode; label: string }> = [
  { code: 'ALL', label: 'All 20' },
  { code: 'FLAGSHIP', label: '[FLAGSHIP] 0–5' },
  { code: 'SNIPER', label: '[SNIPER] 6–7' },
  { code: 'HYBRID', label: '[HYBRID] 8' },
  { code: 'ATR_ADAPT', label: '[ATR-ADAPT] 9–10' },
  { code: 'SWING_MULTI', label: '[SWING / MULTI] 11–15' },
  { code: 'LEGACY_SCALP', label: '[LEGACY / SCALP!] 16–19' },
];

function groupBadgeTone(group: StrategyGroupCode): string {
  switch (group) {
    case 'FLAGSHIP':
      return 'bg-amber-500/15 text-[#A67518] dark:text-[#D9A441]';
    case 'SNIPER':
      return 'bg-cyan-500/15 text-cyan-700 dark:text-cyan-400';
    case 'HYBRID':
      return 'bg-emerald-500/15 text-emerald-700 dark:text-emerald-400';
    case 'ATR_ADAPT':
      return 'bg-sky-500/15 text-sky-700 dark:text-sky-400';
    case 'SWING_MULTI':
      return 'bg-indigo-500/15 text-indigo-700 dark:text-indigo-300';
    case 'LEGACY_SCALP':
      return 'bg-rose-500/15 text-rose-700 dark:text-rose-400';
  }
}

function fmtHold(mins: number): string {
  if (!Number.isFinite(mins) || mins <= 0) return '—';
  if (mins < 60) return `${Math.round(mins)}m`;
  const h = mins / 60;
  if (h < 24) return `${h.toFixed(1)}h`;
  return `${(h / 24).toFixed(1)}d`;
}

export default function StrategyMatrixView({
  strategies,
  onInspectStrategy,
}: StrategyMatrixViewProps) {
  const [mode, setMode] = useState<MatrixMode>('mt5_fair');
  const [groupFilter, setGroupFilter] = useState<'ALL' | StrategyGroupCode>('ALL');
  const [pyCap, setPyCap] = useState<'off' | 'cap6'>('off');
  const [sortKey, setSortKey] = useState<SortKey>('id');
  const [sortAsc, setSortAsc] = useState<boolean>(true);

  const [mt5Sizing, setMt5Sizing] = useState<Mt5Sizing>('risk1');
  const [mt5Cap, setMt5Cap] = useState<Mt5Cap>('c0');
  const [mt5Delay, setMt5Delay] = useState<Mt5Delay>('d100');

  const fixedLotLabel = useMemo(() => {
    const fl = strategies.find((s) => s.mt5_fair?.fixedLotUsed)?.mt5_fair?.fixedLotUsed;
    return fl ? `${fl.toFixed(2)} lot` : 'Fixed Lot';
  }, [strategies]);

  const toggleSort = (k: SortKey) => {
    if (sortKey === k) setSortAsc((v) => !v);
    else {
      setSortKey(k);
      setSortAsc(k === 'id' || k === 'dd_r' || k === 'stag_d');
    }
  };

  const getPyStats = (s: EaStrategyMeta) => {
    if (mode === 'stress2x') {
      return pyCap === 'cap6' && s.stats_cap6_2x ? s.stats_cap6_2x : s.stats_2x;
    }
    return pyCap === 'cap6' && s.stats_cap6_1x ? s.stats_cap6_1x : s.stats_1x;
  };

  const getMt5Cell = (s: EaStrategyMeta): { cell: Mt5FairCell | null; eqOffNote: boolean; pfRet: number | null } => {
    const fair = s.mt5_fair;
    if (!fair) return { cell: null, eqOffNote: false, pfRet: null };
    const wantKey = `${mt5Sizing}_${mt5Cap}`;
    const fallbackKey = `${mt5Sizing}_c0`;
    const bucket = fair.buckets[wantKey];
    if (bucket && bucket[mt5Delay]) {
      return { cell: bucket[mt5Delay], eqOffNote: false, pfRet: fair.pfRetentionPct[wantKey] ?? null };
    }
    if (mt5Cap === 'c6' && fair.buckets[fallbackKey]?.[mt5Delay]) {
      return { cell: fair.buckets[fallbackKey][mt5Delay], eqOffNote: true, pfRet: fair.pfRetentionPct[fallbackKey] ?? null };
    }
    return { cell: null, eqOffNote: false, pfRet: null };
  };

  const rows = useMemo(() => {
    const filtered = strategies.filter((s) => groupFilter === 'ALL' || s.group === groupFilter);
    return filtered.slice().sort((a, b) => {
      if (mode === 'mt5_fair') {
        const ca = getMt5Cell(a).cell;
        const cb = getMt5Cell(b).cell;
        if (sortKey === 'id') return sortAsc ? a.id - b.id : b.id - a.id;
        const mapVal = (c: Mt5FairCell | null) => {
          if (!c) return -1e9;
          if (sortKey === 'net_r') return c.netUsd;
          if (sortKey === 'pf') return c.pf;
          if (sortKey === 'wr') return c.wr;
          if (sortKey === 'rr') return c.rr;
          if (sortKey === 'dd_r') return c.eqDdRelPct;
          if (sortKey === 'calmar') return c.calmar;
          return c.trades;
        };
        return sortAsc ? mapVal(ca) - mapVal(cb) : mapVal(cb) - mapVal(ca);
      }
      const sa = getPyStats(a);
      const sb = getPyStats(b);
      const va = sortKey === 'id' ? a.id : sa[sortKey];
      const vb = sortKey === 'id' ? b.id : sb[sortKey];
      return sortAsc ? va - vb : vb - va;
    });
  }, [strategies, groupFilter, mode, pyCap, mt5Sizing, mt5Cap, mt5Delay, sortKey, sortAsc]);

  return (
    <div className="flex flex-col gap-5">
      <div className="flex flex-wrap items-end justify-between gap-4 border-b border-[#DCE3ED] pb-4 dark:border-[#1D2636]">
        <div className="max-w-2xl">
          <h2 className="font-display text-xl font-bold tracking-tight text-slate-900 dark:text-[#E6ECF5]">
            Quantum Neon v1.24 — 20-Strategy Fair Benchmark &amp; 6-Year Matrix (6 Groups · Enum 0–19)
          </h2>
          <p className="mt-1 text-xs leading-relaxed text-slate-600 dark:text-[#8A99B0]">
            Apples-to-apples MT5 Strategy Tester Model=4 (2026, $10k, AllowOverlap=true, News=false, Fixed Lot vs Risk 1.0%, Cap OFF vs 6.0R, 10ms / 100ms / Random delay) alongside 6-year Exness Real-Tick Base 1.0× &amp; Stress 2.0× (2021–2026).
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2 text-xs">
          <div className="flex items-center rounded-md border border-[#DCE3ED] bg-white p-0.5 dark:border-[#1D2636] dark:bg-[#11161F]">
            {(
              [
                ['mt5_fair', 'MT5 Fair 2026 (Model=4)'],
                ['base1x', 'Python Base 1.0× (6Y)'],
                ['stress2x', 'Python Stress 2.0× (6Y)'],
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

      {/* Group Filter Pills (6 Groups) + Mode-Specific Controls */}
      <div className="flex flex-wrap items-center justify-between gap-3 text-xs">
        <div className="flex flex-wrap items-center gap-1.5">
          {GROUP_PILLS.map(({ code, label }) => (
            <button
              key={code}
              type="button"
              onClick={() => setGroupFilter(code)}
              className={`rounded-md px-2.5 py-1.5 font-mono text-[11px] font-medium transition-colors ${
                groupFilter === code
                  ? code === 'LEGACY_SCALP'
                    ? 'bg-rose-600 text-white'
                    : 'bg-slate-900 text-white dark:bg-[#1D2636] dark:text-[#D9A441]'
                  : 'border border-[#DCE3ED] bg-white text-slate-600 hover:text-slate-900 dark:border-[#1D2636] dark:bg-[#11161F] dark:text-[#8A99B0]'
              }`}
            >
              {label}
            </button>
          ))}
        </div>

        {mode === 'mt5_fair' ? (
          <div className="flex flex-wrap items-center gap-2">
            {/* Sizing Toggle */}
            <div className="flex items-center rounded-md border border-[#DCE3ED] bg-white p-0.5 dark:border-[#1D2636] dark:bg-[#11161F]">
              {(
                [
                  ['fixed', `Fixed (${fixedLotLabel})`],
                  ['risk1', 'Risk 1.0%'],
                ] as const
              ).map(([sz, lbl]) => (
                <button
                  key={sz}
                  type="button"
                  onClick={() => setMt5Sizing(sz)}
                  className={`rounded px-2.5 py-1 font-mono text-[11px] font-medium ${
                    mt5Sizing === sz
                      ? 'bg-slate-900 text-white dark:bg-[#D9A441] dark:text-slate-950'
                      : 'text-slate-600 dark:text-[#8A99B0]'
                  }`}
                >
                  {lbl}
                </button>
              ))}
            </div>

            {/* Cap Toggle */}
            <div className="flex items-center rounded-md border border-[#DCE3ED] bg-white p-0.5 dark:border-[#1D2636] dark:bg-[#11161F]">
              {(
                [
                  ['c0', 'Cap OFF'],
                  ['c6', 'Cap 6.0R'],
                ] as const
              ).map(([cp, lbl]) => (
                <button
                  key={cp}
                  type="button"
                  onClick={() => setMt5Cap(cp)}
                  className={`rounded px-2.5 py-1 font-mono text-[11px] font-medium ${
                    mt5Cap === cp
                      ? 'bg-slate-900 text-white dark:bg-[#1D2636] dark:text-[#D9A441]'
                      : 'text-slate-600 dark:text-[#8A99B0]'
                  }`}
                >
                  {lbl}
                </button>
              ))}
            </div>

            {/* Latency Toggle */}
            <div className="flex items-center rounded-md border border-[#DCE3ED] bg-white p-0.5 dark:border-[#1D2636] dark:bg-[#11161F]">
              {(
                [
                  ['d10', '10 ms'],
                  ['d100', '100 ms'],
                  ['drnd', 'Random'],
                ] as const
              ).map(([dl, lbl]) => (
                <button
                  key={dl}
                  type="button"
                  onClick={() => setMt5Delay(dl)}
                  className={`rounded px-2.5 py-1 font-mono text-[11px] font-medium ${
                    mt5Delay === dl
                      ? dl === 'drnd'
                        ? 'bg-rose-600 text-white'
                        : 'bg-slate-900 text-white dark:bg-[#1D2636] dark:text-[#38BDF8]'
                      : 'text-slate-600 dark:text-[#8A99B0]'
                  }`}
                >
                  {lbl}
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="flex items-center gap-2">
            <span className="text-[11px] text-slate-500 dark:text-[#8A99B0]">Portfolio Cap:</span>
            <div className="flex items-center rounded-md border border-[#DCE3ED] bg-white p-0.5 dark:border-[#1D2636] dark:bg-[#11161F]">
              {(
                [
                  ['off', 'Cap OFF'],
                  ['cap6', 'Cap 6.0R'],
                ] as const
              ).map(([cp, lbl]) => (
                <button
                  key={cp}
                  type="button"
                  onClick={() => setPyCap(cp)}
                  className={`rounded px-2.5 py-1 font-mono text-[11px] font-medium ${
                    pyCap === cp
                      ? 'bg-slate-900 text-white dark:bg-[#1D2636] dark:text-[#D9A441]'
                      : 'text-slate-600 dark:text-[#8A99B0]'
                  }`}
                >
                  {lbl}
                </button>
              ))}
            </div>
          </div>
        )}
      </div>

      {/* Matrix Table */}
      <div className="overflow-x-auto rounded-lg border border-[#DCE3ED] bg-white dark:border-[#1D2636] dark:bg-[#11161F]">
        {mode !== 'mt5_fair' ? (
          <table className="w-full text-left font-mono text-xs tabular-nums">
            <thead className="border-b border-[#DCE3ED] bg-[#F4F6F9] text-[11px] text-slate-500 dark:border-[#1D2636] dark:bg-[#0D1118] dark:text-[#8A99B0]">
              <tr>
                <th className="cursor-pointer px-3 py-2.5 font-sans font-semibold" onClick={() => toggleSort('id')}>
                  <span className="inline-flex items-center gap-1">ID <ArrowUpDown className="h-3 w-3" /></span>
                </th>
                <th className="px-3 py-2.5 font-sans font-semibold">Group &amp; Strategy</th>
                <th className="px-2 py-2.5 font-sans font-semibold">Sym</th>
                <th className="px-2 py-2.5 text-right font-sans font-semibold">Tr (m≥)</th>
                <th className="px-2 py-2.5 text-right font-sans font-semibold">Hold</th>
                <th className="cursor-pointer px-2 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('wr')}>WR%</th>
                <th className="cursor-pointer px-2 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('rr')}>R:R</th>
                <th className="cursor-pointer px-2 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('pf')}>PF</th>
                {YEARS.map((y) => (
                  <th key={y} className="px-1.5 py-2.5 text-right font-sans font-semibold">{y}</th>
                ))}
                <th className="cursor-pointer px-2 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('net_r')}>Net R</th>
                <th className="cursor-pointer px-2 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('dd_r')}>DD_R</th>
                <th className="cursor-pointer px-2 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('calmar')}>Cal</th>
                <th className="cursor-pointer px-2 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('stag_d')}>Stag</th>
                <th className="cursor-pointer px-2 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('pos_m_pct')}>PosM</th>
                <th className="px-2 py-2.5 text-right font-sans font-semibold">ρ(P)</th>
                <th className="cursor-pointer px-2 py-2.5 text-center font-sans font-semibold" onClick={() => toggleSort('pos_yrs')}>Y+</th>
                <th className="px-2.5 py-2.5 text-right font-sans font-semibold">Action</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100 dark:divide-[#1D2636]/70">
              {rows.map((s) => {
                const st = getPyStats(s);
                return (
                  <tr key={s.id} className="hover:bg-slate-50 dark:hover:bg-[#161D2A]">
                    <td className="px-3 py-2.5 font-semibold text-slate-500 dark:text-[#8A99B0]">{s.id}</td>
                    <td className="px-3 py-2.5 font-sans">
                      <div className="flex items-center gap-1.5">
                        <span className={`rounded px-1.5 py-0.5 font-mono text-[10px] font-semibold ${groupBadgeTone(s.group)}`}>
                          {s.groupBadge}
                        </span>
                        <span className="font-semibold text-slate-900 dark:text-[#E6ECF5]">{s.name}</span>
                      </div>
                      <div className="mt-0.5 text-[11px] text-slate-500 dark:text-[#8A99B0]">{s.style}</div>
                    </td>
                    <td className="px-2 py-2.5 text-slate-600 dark:text-slate-300">{s.defaultSym}</td>
                    <td className="px-2 py-2.5 text-right text-slate-700 dark:text-slate-300">
                      {st.n.toLocaleString()} <span className="text-[10px] text-slate-400">({st.min_n_mo})</span>
                    </td>
                    <td className="px-2 py-2.5 text-right text-slate-600 dark:text-[#8A99B0]">{fmtHold(st.avg_hold_min)}</td>
                    <td className="px-2 py-2.5 text-right">{st.wr.toFixed(1)}%</td>
                    <td className="px-2 py-2.5 text-right text-[#A67518] dark:text-[#D9A441]">{st.rr.toFixed(2)}×</td>
                    <td className={`px-2 py-2.5 text-right font-semibold ${st.pf >= 1.3 ? 'text-emerald-600 dark:text-emerald-400' : st.pf < 1.0 ? 'text-rose-600 dark:text-rose-400' : ''}`}>
                      {st.pf.toFixed(2)}
                    </td>
                    {YEARS.map((y) => {
                      const v = st.years[y] ?? 0;
                      return (
                        <td
                          key={y}
                          className={`px-1.5 py-2.5 text-right ${
                            v > 0 ? 'text-emerald-600 dark:text-emerald-400' : v < 0 ? 'text-rose-600 dark:text-rose-400' : 'text-slate-400'
                          }`}
                        >
                          {v >= 0 ? '+' : ''}
                          {v.toFixed(0)}
                        </td>
                      );
                    })}
                    <td className={`px-2 py-2.5 text-right font-bold ${st.net_r >= 0 ? 'text-emerald-600 dark:text-emerald-400' : 'text-rose-600 dark:text-rose-400'}`}>
                      {st.net_r >= 0 ? '+' : ''}
                      {st.net_r.toFixed(1)}R
                    </td>
                    <td className="px-2 py-2.5 text-right text-rose-600 dark:text-rose-400">{st.dd_r.toFixed(1)}</td>
                    <td className="px-2 py-2.5 text-right font-semibold">{st.calmar.toFixed(2)}</td>
                    <td className="px-2 py-2.5 text-right text-slate-600 dark:text-[#8A99B0]">{st.stag_d}d</td>
                    <td className="px-2 py-2.5 text-right text-slate-600 dark:text-[#8A99B0]">{st.pos_m_pct.toFixed(0)}%</td>
                    <td className="px-2 py-2.5 text-right text-slate-600 dark:text-[#8A99B0]">{st.corr_daily_penta.toFixed(2)}</td>
                    <td className="px-2 py-2.5 text-center">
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
                    <td className="px-2.5 py-2.5 text-right font-sans">
                      <button
                        type="button"
                        onClick={() => onInspectStrategy(s.id, s.defaultSym)}
                        className="inline-flex items-center gap-1 rounded border border-[#DCE3ED] bg-[#F4F6F9] px-2 py-1 text-[11px] font-medium text-slate-800 hover:border-[#A67518] hover:text-[#A67518] dark:border-[#1D2636] dark:bg-[#0D1118] dark:text-[#E6ECF5] dark:hover:border-[#D9A441] dark:hover:text-[#D9A441]"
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
                <th className="cursor-pointer px-3 py-2.5 font-sans font-semibold" onClick={() => toggleSort('id')}>
                  <span className="inline-flex items-center gap-1">ID <ArrowUpDown className="h-3 w-3" /></span>
                </th>
                <th className="px-3 py-2.5 font-sans font-semibold">Group &amp; Strategy</th>
                <th className="px-2 py-2.5 font-sans font-semibold">MT5 Sym</th>
                <th className="px-2 py-2.5 text-right font-sans font-semibold">Trades</th>
                <th className="px-2 py-2.5 text-right font-sans font-semibold">Hold</th>
                <th className="cursor-pointer px-2 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('wr')}>WR%</th>
                <th className="cursor-pointer px-2 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('rr')}>R:R</th>
                <th className="cursor-pointer px-2 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('pf')}>PF</th>
                <th className="px-2 py-2.5 text-right font-sans font-semibold">PF Ret%</th>
                <th className="cursor-pointer px-2 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('net_r')}>Net USD (%)</th>
                <th className="cursor-pointer px-2 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('dd_r')}>EqDD%</th>
                <th className="cursor-pointer px-2 py-2.5 text-right font-sans font-semibold" onClick={() => toggleSort('calmar')}>Calmar</th>
                <th className="px-2 py-2.5 text-right font-sans font-semibold">CL</th>
                <th className="px-2 py-2.5 text-right font-sans font-semibold">0.01%</th>
                <th className="px-2 py-2.5 text-right font-sans font-semibold">Warns</th>
                <th className="px-2.5 py-2.5 text-right font-sans font-semibold">Action</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100 dark:divide-[#1D2636]/70">
              {rows.map((s) => {
                const { cell, eqOffNote, pfRet } = getMt5Cell(s);
                return (
                  <tr key={s.id} className="hover:bg-slate-50 dark:hover:bg-[#161D2A]">
                    <td className="px-3 py-2.5 font-semibold text-slate-500 dark:text-[#8A99B0]">{s.id}</td>
                    <td className="px-3 py-2.5 font-sans">
                      <div className="flex items-center gap-1.5">
                        <span className={`rounded px-1.5 py-0.5 font-mono text-[10px] font-semibold ${groupBadgeTone(s.group)}`}>
                          {s.groupBadge}
                        </span>
                        <span className="font-semibold text-slate-900 dark:text-[#E6ECF5]">{s.name}</span>
                        {eqOffNote && (
                          <span className="rounded bg-slate-100 px-1 py-0.5 font-mono text-[9px] text-slate-500 dark:bg-[#1D2636] dark:text-[#8A99B0]">
                            ≡OFF
                          </span>
                        )}
                      </div>
                      <div className="mt-0.5 text-[11px] text-slate-500 dark:text-[#8A99B0]">{s.engine}</div>
                    </td>
                    <td className="px-2 py-2.5">{cell?.sym ?? s.mt5Sym}</td>
                    <td className="px-2 py-2.5 text-right">{cell ? cell.trades.toLocaleString() : '—'}</td>
                    <td className="px-2 py-2.5 text-right text-slate-600 dark:text-[#8A99B0]">{cell ? fmtHold(cell.avgHoldMin) : '—'}</td>
                    <td className="px-2 py-2.5 text-right">{cell ? `${cell.wr.toFixed(1)}%` : '—'}</td>
                    <td className="px-2 py-2.5 text-right text-[#A67518] dark:text-[#D9A441]">{cell ? `${cell.rr.toFixed(2)}×` : '—'}</td>
                    <td className={`px-2 py-2.5 text-right font-semibold ${cell && cell.pf >= 1.5 ? 'text-emerald-600 dark:text-emerald-400' : cell && cell.pf < 1.0 ? 'text-rose-600 dark:text-rose-400' : ''}`}>
                      {cell ? cell.pf.toFixed(2) : '—'}
                    </td>
                    <td className={`px-2 py-2.5 text-right ${pfRet !== null && pfRet < 75 ? 'text-rose-600 dark:text-rose-400 font-semibold' : 'text-slate-600 dark:text-[#8A99B0]'}`}>
                      {pfRet !== null ? `${pfRet.toFixed(0)}%` : '—'}
                    </td>
                    <td className={`px-2 py-2.5 text-right font-bold ${cell && cell.netUsd >= 0 ? 'text-emerald-600 dark:text-emerald-400' : 'text-rose-600 dark:text-rose-400'}`}>
                      {cell
                        ? `${cell.netUsd >= 0 ? '+' : '-'}$${Math.abs(cell.netUsd).toLocaleString('en-US', { maximumFractionDigits: 0 })} (${cell.retPct >= 0 ? '+' : ''}${cell.retPct.toFixed(1)}%)`
                        : 'Pending'}
                    </td>
                    <td className="px-2 py-2.5 text-right text-rose-600 dark:text-rose-400">{cell ? `${cell.eqDdRelPct.toFixed(2)}%` : '—'}</td>
                    <td className="px-2 py-2.5 text-right font-semibold">{cell ? cell.calmar.toFixed(2) : '—'}</td>
                    <td className="px-2 py-2.5 text-right">{cell ? cell.maxCl : '—'}</td>
                    <td className="px-2 py-2.5 text-right text-slate-600 dark:text-[#8A99B0]">{cell ? `${cell.minlotPct.toFixed(1)}%` : '—'}</td>
                    <td className={`px-2 py-2.5 text-right ${cell && cell.execWarns >= 20 ? 'text-rose-600 dark:text-rose-400 font-semibold' : 'text-slate-500 dark:text-[#8A99B0]'}`}>
                      {cell ? cell.execWarns : '—'}
                    </td>
                    <td className="px-2.5 py-2.5 text-right font-sans">
                      <button
                        type="button"
                        onClick={() => onInspectStrategy(s.id, s.defaultSym)}
                        className="inline-flex items-center gap-1 rounded border border-[#DCE3ED] bg-[#F4F6F9] px-2 py-1 text-[11px] font-medium text-slate-800 hover:border-[#A67518] hover:text-[#A67518] dark:border-[#1D2636] dark:bg-[#0D1118] dark:text-[#E6ECF5]"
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
