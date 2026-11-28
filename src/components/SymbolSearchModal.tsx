import { useState } from 'react';
import { Search, X } from 'lucide-react';
import type { InstrumentSpec, LiveQuote } from '../types/trading';

interface SymbolSearchModalProps {
  instruments: InstrumentSpec[];
  quotesMap: Record<string, LiveQuote>;
  activeSymbol: string;
  onSelectSymbol: (symbol: string) => void;
  onClose: () => void;
}

export default function SymbolSearchModal({
  instruments,
  quotesMap,
  activeSymbol,
  onSelectSymbol,
  onClose,
}: SymbolSearchModalProps) {
  const [query, setQuery] = useState('');
  const [category, setCategory] = useState<'all' | 'metals' | 'forex' | 'crypto'>('all');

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
        aria-label="Symbol Search"
        onClick={(e) => e.stopPropagation()}
        className="flex max-h-[85vh] w-full flex-col overflow-hidden rounded-t-2xl border border-slate-200 bg-white shadow-2xl sm:max-w-lg sm:rounded-xl dark:border-[#243047] dark:bg-[#131722]"
      >
        <div className="mx-auto mt-2.5 h-1 w-10 rounded-full bg-slate-300 sm:hidden dark:bg-slate-700" />

        <div className="flex items-center justify-between border-b border-slate-200 px-5 py-3.5 dark:border-[#1E2638]">
          <h3 className="font-display text-base font-semibold text-slate-900 dark:text-slate-100">
            Symbol Search
          </h3>
          <button
            type="button"
            onClick={onClose}
            aria-label="Close symbol search"
            className="flex h-10 w-10 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-[#1E2638]"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="space-y-3 border-b border-slate-200 px-5 py-3 dark:border-[#1E2638]">
          <div className="relative">
            <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-slate-400" />
            <input
              type="text"
              autoFocus
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder="Search XAUUSD, EURUSD, GBPUSD, USDJPY..."
              className="h-10 w-full rounded-lg border border-slate-300 bg-slate-50 pl-9 pr-3 text-sm text-slate-900 placeholder:text-slate-400 focus:border-[#E5A93B] focus:bg-white focus:outline-none dark:border-[#2A354D] dark:bg-[#0B0E14] dark:text-slate-100"
            />
          </div>
          <div className="flex items-center gap-1.5 text-xs">
            {(['all', 'metals', 'forex', 'crypto'] as const).map((cat) => (
              <button
                key={cat}
                type="button"
                onClick={() => setCategory(cat)}
                className={`min-h-[34px] rounded-md px-3 font-medium capitalize transition-colors ${
                  category === cat
                    ? 'bg-slate-900 text-white dark:bg-[#E5A93B] dark:text-slate-950'
                    : 'bg-slate-100 text-slate-600 hover:text-slate-900 dark:bg-[#1A2133] dark:text-slate-300'
                }`}
              >
                {cat}
              </button>
            ))}
          </div>
        </div>

        <div className="flex-1 divide-y divide-slate-100 overflow-y-auto dark:divide-[#1E2638]/70">
          {filtered.map((inst) => {
            const q = quotesMap[inst.symbol];
            const isSelected = inst.symbol === activeSymbol;
            const pct = q?.changePct ?? 0;

            return (
              <button
                key={inst.symbol}
                type="button"
                onClick={() => {
                  onSelectSymbol(inst.symbol);
                  onClose();
                }}
                className={`flex min-h-[56px] w-full items-center justify-between px-5 py-3 text-left transition-colors ${
                  isSelected
                    ? 'bg-amber-50/70 dark:bg-[#1B2335]'
                    : 'hover:bg-slate-50 dark:hover:bg-[#192030]'
                }`}
              >
                <div>
                  <div
                    className={`font-display text-sm font-semibold ${
                      isSelected
                        ? 'text-[#B87D14] dark:text-[#E5A93B]'
                        : 'text-slate-900 dark:text-slate-100'
                    }`}
                  >
                    {inst.displayName}
                  </div>
                  <div className="text-xs text-slate-500 dark:text-slate-400">
                    {inst.description} · {inst.category.toUpperCase()}
                  </div>
                </div>

                <div className="text-right font-mono tabular-nums">
                  <div className="text-sm font-semibold text-slate-900 dark:text-slate-100">
                    {q ? q.price.toFixed(inst.decimals) : '—'}
                  </div>
                  <div
                    className={`text-xs font-medium ${
                      !q
                        ? 'text-slate-400'
                        : pct >= 0
                          ? 'text-emerald-600 dark:text-emerald-400'
                          : 'text-red-600 dark:text-red-400'
                    }`}
                  >
                    {q ? `${pct >= 0 ? '+' : ''}${pct.toFixed(2)}%` : 'Live'}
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
