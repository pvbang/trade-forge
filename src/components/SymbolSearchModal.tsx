import { useState } from 'react';
import { Search, X } from 'lucide-react';
import type { InstrumentCategory, InstrumentSpec } from '../types/trading';

interface SymbolSearchModalProps {
  instruments: InstrumentSpec[];
  activeSymbol: string;
  onSelectSymbol: (symbol: string) => void;
  onClose: () => void;
}

const CATEGORIES: Array<{ id: 'all' | InstrumentCategory; label: string }> = [
  { id: 'all', label: 'All (16)' },
  { id: 'metals', label: 'Metals' },
  { id: 'indices', label: 'Indices' },
  { id: 'forex', label: 'Forex' },
  { id: 'crypto', label: 'Crypto' },
];

export default function SymbolSearchModal({
  instruments,
  activeSymbol,
  onSelectSymbol,
  onClose,
}: SymbolSearchModalProps) {
  const [query, setQuery] = useState('');
  const [category, setCategory] = useState<'all' | InstrumentCategory>('all');

  const filtered = instruments.filter((inst) => {
    const matchCat = category === 'all' || inst.category === category;
    const q = query.trim().toLowerCase();
    const matchQ =
      !q ||
      inst.symbol.toLowerCase().includes(q) ||
      inst.displayName.toLowerCase().includes(q) ||
      inst.description.toLowerCase().includes(q);
    return matchCat && matchQ;
  });

  return (
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-black/60 backdrop-blur-xs sm:items-center sm:p-4"
      onClick={onClose}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label="Select Real-Tick Market"
        onClick={(e) => e.stopPropagation()}
        className="flex max-h-[85vh] w-full flex-col overflow-hidden rounded-t-xl border border-[#DCE3ED] bg-white shadow-2xl sm:max-w-lg sm:rounded-xl dark:border-[#1D2636] dark:bg-[#11161F]"
      >
        <div className="flex items-center justify-between border-b border-[#DCE3ED] px-5 py-3.5 dark:border-[#1D2636]">
          <div>
            <h3 className="font-display text-base font-semibold text-slate-900 dark:text-[#E6ECF5]">
              Select Real-Tick Market
            </h3>
            <p className="text-xs text-slate-500 dark:text-[#8A99B0]">
              16 local Exness real-tick datasets (2021–2026)
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Close market selector"
            className="flex h-9 w-9 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 hover:text-slate-900 dark:text-[#8A99B0] dark:hover:bg-[#1D2636]"
          >
            <X className="h-4 w-4" />
          </button>
        </div>

        <div className="space-y-3 border-b border-[#DCE3ED] px-5 py-3 dark:border-[#1D2636]">
          <div className="relative">
            <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-slate-400" />
            <input
              type="text"
              autoFocus
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder="Search XAUUSD, BTCUSD, USTEC, EURUSD, USDJPY..."
              className="h-9 w-full rounded-md border border-[#DCE3ED] bg-[#F4F6F9] pl-9 pr-3 text-sm text-slate-900 placeholder:text-slate-400 focus:border-[#D9A441] focus:bg-white focus:outline-none dark:border-[#1D2636] dark:bg-[#0A0D12] dark:text-[#E6ECF5]"
            />
          </div>
          <div className="flex flex-wrap items-center gap-1.5 text-xs">
            {CATEGORIES.map((cat) => (
              <button
                key={cat.id}
                type="button"
                onClick={() => setCategory(cat.id)}
                className={`rounded-md px-2.5 py-1.5 font-medium transition-colors ${
                  category === cat.id
                    ? 'bg-slate-900 text-white dark:bg-[#D9A441] dark:text-slate-950'
                    : 'bg-slate-100 text-slate-600 hover:text-slate-900 dark:bg-[#171E2B] dark:text-[#8A99B0] dark:hover:text-[#E6ECF5]'
                }`}
              >
                {cat.label}
              </button>
            ))}
          </div>
        </div>

        <div className="flex-1 divide-y divide-slate-100 overflow-y-auto dark:divide-[#1D2636]/70">
          {filtered.map((inst) => {
            const sum = inst.summary;
            const isSelected = inst.symbol === activeSymbol;
            const pct = sum?.changePct ?? 0;

            return (
              <button
                key={inst.symbol}
                type="button"
                onClick={() => {
                  onSelectSymbol(inst.symbol);
                  onClose();
                }}
                className={`flex w-full items-center justify-between px-5 py-3 text-left transition-colors ${
                  isSelected
                    ? 'bg-amber-50/70 dark:bg-[#171E2B]'
                    : 'hover:bg-slate-50 dark:hover:bg-[#151C28]'
                }`}
              >
                <div>
                  <div className="flex items-center gap-2">
                    <span
                      className={`font-display text-sm font-semibold ${
                        isSelected
                          ? 'text-[#A67518] dark:text-[#D9A441]'
                          : 'text-slate-900 dark:text-[#E6ECF5]'
                      }`}
                    >
                      {inst.displayName}
                    </span>
                    <span className="rounded bg-slate-100 px-1.5 py-0.5 text-[10px] font-medium capitalize text-slate-600 dark:bg-[#1D2636] dark:text-[#8A99B0]">
                      {inst.category}
                    </span>
                  </div>
                  <div className="mt-0.5 text-xs text-slate-500 dark:text-[#8A99B0]">
                    {inst.description} · 2021–2026 Real Ticks
                  </div>
                </div>

                <div className="text-right font-mono tabular-nums">
                  <div className="text-sm font-semibold text-slate-900 dark:text-[#E6ECF5]">
                    {sum ? sum.lastClose.toFixed(inst.decimals) : '—'}
                  </div>
                  <div
                    className={`text-xs font-medium ${
                      !sum
                        ? 'text-slate-400'
                        : pct >= 0
                          ? 'text-emerald-600 dark:text-emerald-400'
                          : 'text-rose-600 dark:text-rose-400'
                    }`}
                  >
                    {sum ? `${pct >= 0 ? '+' : ''}${pct.toFixed(2)}% (last D1)` : 'Parquet'}
                  </div>
                </div>
              </button>
            );
          })}
        </div>
      </div>
    </div>
  );
}
