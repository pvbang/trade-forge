import { useState } from 'react';
import { Search, X, Check, Plus, Settings, Code2 } from 'lucide-react';
import type { IndicatorDef } from '../types/trading';

interface IndicatorsCatalogModalProps {
  indicators: IndicatorDef[];
  enabledIds: string[];
  onToggleIndicator: (id: string) => void;
  onOpenSettings: (id: string) => void;
  onOpenInStudio: (id: string) => void;
  onClose: () => void;
}

export default function IndicatorsCatalogModal({
  indicators,
  enabledIds,
  onToggleIndicator,
  onOpenSettings,
  onOpenInStudio,
  onClose,
}: IndicatorsCatalogModalProps) {
  const [query, setQuery] = useState('');
  const [typeFilter, setTypeFilter] = useState<'all' | 'overlay' | 'pane' | 'active'>('all');

  const filtered = indicators.filter((ind) => {
    const q = query.trim().toLowerCase();
    const matchQuery =
      !q ||
      ind.name.toLowerCase().includes(q) ||
      ind.category.toLowerCase().includes(q) ||
      ind.bestFor.toLowerCase().includes(q);
    if (!matchQuery) return false;
    if (typeFilter === 'overlay') return ind.overlay;
    if (typeFilter === 'pane') return !ind.overlay;
    if (typeFilter === 'active') return enabledIds.includes(ind.id);
    return true;
  });

  return (
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-black/60 backdrop-blur-xs sm:items-center sm:p-4"
      onClick={onClose}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label="Indicators and Strategies"
        onClick={(e) => e.stopPropagation()}
        className="flex max-h-[85vh] w-full flex-col overflow-hidden rounded-t-2xl border border-slate-200 bg-white shadow-2xl sm:max-w-2xl sm:rounded-xl dark:border-[#243047] dark:bg-[#131722]"
      >
        <div className="mx-auto mt-2.5 h-1 w-10 rounded-full bg-slate-300 sm:hidden dark:bg-slate-700" />

        {/* Header */}
        <div className="flex items-center justify-between border-b border-slate-200 px-5 py-3.5 dark:border-[#1E2638]">
          <div>
            <h3 className="font-display text-base font-semibold text-slate-900 dark:text-slate-100">
              Indicators, Metrics & Strategies
            </h3>
            <p className="text-xs text-slate-500 dark:text-slate-400">
              Stack unlimited Pine Script v5/v6 indicators · {enabledIds.length} active on chart
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Close indicators catalog"
            className="flex h-10 w-10 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-[#1E2638] dark:hover:text-slate-100"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        {/* Search & Filter */}
        <div className="space-y-3 border-b border-slate-200 px-5 py-3 dark:border-[#1E2638]">
          <div className="relative">
            <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-slate-400" />
            <input
              type="text"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder="Search FVG, Liquidity, Order Flow, PO3, Squeeze, Alpha..."
              className="h-10 w-full rounded-lg border border-slate-300 bg-slate-50 pl-9 pr-3 text-sm text-slate-900 placeholder:text-slate-400 focus:border-[#E5A93B] focus:bg-white focus:outline-none dark:border-[#2A354D] dark:bg-[#0B0E14] dark:text-slate-100"
            />
          </div>

          <div className="flex items-center gap-1.5 overflow-x-auto text-xs">
            {(
              [
                { id: 'all', label: `All (${indicators.length})` },
                { id: 'active', label: `Active (${enabledIds.length})` },
                { id: 'overlay', label: 'Price Overlays' },
                { id: 'pane', label: 'Lower Oscillators' },
              ] as const
            ).map((f) => (
              <button
                key={f.id}
                type="button"
                onClick={() => setTypeFilter(f.id)}
                className={`min-h-[34px] rounded-md px-3 font-medium transition-colors whitespace-nowrap shrink-0 ${
                  typeFilter === f.id
                    ? 'bg-slate-900 text-white dark:bg-[#E5A93B] dark:text-slate-950'
                    : 'bg-slate-100 text-slate-600 hover:text-slate-900 dark:bg-[#1A2133] dark:text-slate-300'
                }`}
              >
                {f.label}
              </button>
            ))}
          </div>
        </div>

        {/* Indicator Rows */}
        <div className="flex-1 divide-y divide-slate-100 overflow-y-auto dark:divide-[#1E2638]/70">
          {filtered.map((ind) => {
            const isActive = enabledIds.includes(ind.id);
            return (
              <div
                key={ind.id}
                className="flex items-center justify-between gap-3 px-5 py-3.5 hover:bg-slate-50/80 dark:hover:bg-[#192030]"
              >
                <button
                  type="button"
                  onClick={() => onToggleIndicator(ind.id)}
                  className="min-w-0 flex-1 text-left"
                >
                  <div className="flex items-center gap-2">
                    <span className="truncate font-display text-sm font-semibold text-slate-900 dark:text-slate-100">
                      {ind.name}
                    </span>
                  </div>
                  <div className="mt-0.5 text-xs text-slate-500 dark:text-slate-400">
                    {ind.category} · {ind.overlay ? 'Overlay' : 'Lower Pane'} · {ind.timeframes}
                  </div>
                </button>

                <div className="flex items-center gap-1.5 shrink-0">
                  {isActive && (
                    <button
                      type="button"
                      onClick={() => {
                        onClose();
                        onOpenSettings(ind.id);
                      }}
                      aria-label={`Settings for ${ind.name}`}
                      className="flex h-10 w-10 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-200/70 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-[#243047] dark:hover:text-slate-100"
                    >
                      <Settings className="h-4 w-4" />
                    </button>
                  )}
                  <button
                    type="button"
                    onClick={() => {
                      onClose();
                      onOpenInStudio(ind.id);
                    }}
                    aria-label={`Source code for ${ind.name}`}
                    className="flex h-10 w-10 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-200/70 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-[#243047] dark:hover:text-slate-100"
                  >
                    <Code2 className="h-4 w-4" />
                  </button>
                  <button
                    type="button"
                    onClick={() => onToggleIndicator(ind.id)}
                    className={`inline-flex h-10 items-center gap-1 rounded-lg px-3.5 text-xs font-semibold transition-colors whitespace-nowrap ${
                      isActive
                        ? 'bg-emerald-600 text-white hover:bg-emerald-700'
                        : 'bg-slate-900 text-white hover:bg-slate-800 dark:bg-[#243047] dark:text-slate-100 dark:hover:bg-[#E5A93B] dark:hover:text-slate-950'
                    }`}
                  >
                    {isActive ? (
                      <>
                        <Check className="h-3.5 w-3.5" />
                        Added
                      </>
                    ) : (
                      <>
                        <Plus className="h-3.5 w-3.5" />
                        Add
                      </>
                    )}
                  </button>
                </div>
              </div>
            );
          })}
        </div>
      </div>
    </div>
  );
}
