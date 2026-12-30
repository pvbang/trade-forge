import { useCallback, useEffect, useState } from 'react';
import {
  Activity,
  BookOpen,
  Moon,
  ShieldCheck,
  SlidersHorizontal,
  Sun,
  Table2,
} from 'lucide-react';
import EaTerminalView from './components/EaTerminalView';
import StrategyMatrixView from './components/StrategyMatrixView';
import PresetsManagerView from './components/PresetsManagerView';
import KnowledgeCodexView from './components/KnowledgeCodexView';
import type { EaStrategyMeta, InstrumentSpec, WorkspaceTab } from './types/trading';

export default function App() {
  const [activeTab, setActiveTab] = useState<WorkspaceTab>('terminal');
  const [isDark, setIsDark] = useState<boolean>(true);
  const [instruments, setInstruments] = useState<InstrumentSpec[]>([]);
  const [strategies, setStrategies] = useState<EaStrategyMeta[]>([]);
  const [bootError, setBootError] = useState<string | null>(null);

  const [symbol, setSymbol] = useState<string>('XAUUSD');
  const [strategyId, setStrategyId] = useState<number>(8);
  const [riskPct, setRiskPct] = useState<number>(1.0);

  useEffect(() => {
    window.scrollTo({ top: 0, behavior: 'instant' as ScrollBehavior });
  }, [activeTab]);

  useEffect(() => {
    const root = document.documentElement;
    if (isDark) root.classList.add('dark');
    else root.classList.remove('dark');
  }, [isDark]);

  useEffect(() => {
    Promise.all([
      fetch('/api/market/instruments').then((r) => {
        if (!r.ok) throw new Error(`Instruments HTTP ${r.status}`);
        return r.json();
      }),
      fetch('/api/ea/strategies').then((r) => {
        if (!r.ok) throw new Error(`Strategies HTTP ${r.status}`);
        return r.json();
      }),
    ])
      .then(([instRes, stratRes]) => {
        if (Array.isArray(instRes.instruments)) setInstruments(instRes.instruments);
        if (Array.isArray(stratRes.strategies)) setStrategies(stratRes.strategies);
      })
      .catch((err) => {
        setBootError(err instanceof Error ? err.message : 'Failed to connect to Quantum Neon backend');
      });
  }, []);

  const handleInspectStrategy = useCallback((sid: number, sym: string) => {
    setStrategyId(sid);
    setSymbol(sym);
    setActiveTab('terminal');
  }, []);

  const handleSimulatePreset = useCallback((sid: number, sym: string, risk: number) => {
    setStrategyId(sid);
    setSymbol(sym);
    setRiskPct(risk);
    setActiveTab('terminal');
  }, []);

  const NAV_ITEMS: Array<{ id: WorkspaceTab; label: string; icon: typeof Activity }> = [
    { id: 'terminal', label: 'Terminal & Replay', icon: Activity },
    { id: 'matrix', label: '20-Strategy Matrix', icon: Table2 },
    { id: 'presets', label: 'Presets & MT5', icon: SlidersHorizontal },
    { id: 'codex', label: 'Knowledge Codex', icon: BookOpen },
  ];

  return (
    <div className="min-h-screen bg-[#F4F6F9] text-[#0F172A] dark:bg-[#0A0D12] dark:text-[#E6ECF5]">
      {/* Precision Top Command Bar */}
      <header className="sticky top-0 z-40 border-b border-[#DCE3ED] bg-white/95 backdrop-blur-sm dark:border-[#1D2636] dark:bg-[#0D1118]/95">
        <div className="mx-auto flex max-w-[1640px] flex-wrap items-center justify-between gap-3 px-4 py-2.5">
          {/* Brand Wordmark */}
          <div className="flex items-center gap-3">
            <div className="flex h-8 w-8 items-center justify-center rounded-md border border-[#A67518]/40 bg-[#A67518]/10 font-mono text-xs font-bold text-[#A67518] dark:border-[#D9A441]/40 dark:bg-[#D9A441]/10 dark:text-[#D9A441]">
              QN
            </div>
            <div>
              <div className="flex items-center gap-2">
                <span className="font-display text-sm font-bold tracking-tight text-slate-900 dark:text-[#E6ECF5]">
                  Quantum Neon v1.24
                </span>
                <span className="hidden rounded border border-[#DCE3ED] px-1.5 py-0.5 font-mono text-[10px] text-slate-500 sm:inline dark:border-[#1D2636] dark:text-[#8A99B0]">
                  EA Command Center
                </span>
              </div>
            </div>
          </div>

          {/* Primary Navigation */}
          <nav aria-label="Main workspaces" className="flex flex-wrap items-center gap-1">
            {NAV_ITEMS.map(({ id, label, icon: Icon }) => {
              const active = activeTab === id;
              return (
                <button
                  key={id}
                  type="button"
                  onClick={() => setActiveTab(id)}
                  className={`inline-flex items-center gap-1.5 rounded-md px-3 py-1.5 text-xs font-medium transition-colors whitespace-nowrap ${
                    active
                      ? 'bg-slate-900 text-white dark:bg-[#1D2636] dark:text-[#D9A441]'
                      : 'text-slate-600 hover:bg-slate-100 hover:text-slate-900 dark:text-[#8A99B0] dark:hover:bg-[#151C28] dark:hover:text-[#E6ECF5]'
                  }`}
                >
                  <Icon className="h-3.5 w-3.5" />
                  <span>{label}</span>
                </button>
              );
            })}
          </nav>

          {/* Right Status + Theme Switch */}
          <div className="flex items-center gap-2">
            <div
              title="Web Simulator visualizes EA logic on 2021-2026 Exness Real Ticks; always use MT5 Strategy Tester Model=4 as the authoritative production benchmark."
              className="hidden items-center gap-1.5 rounded-md border border-emerald-500/30 bg-emerald-50/70 px-2.5 py-1 text-[11px] font-medium text-emerald-800 md:inline-flex dark:border-emerald-500/25 dark:bg-emerald-950/30 dark:text-emerald-300"
            >
              <ShieldCheck className="h-3.5 w-3.5" />
              <span>Real-Tick Visual Lab · MT5 Model=4 Standard</span>
            </div>

            <button
              type="button"
              onClick={() => setIsDark((d) => !d)}
              aria-label="Toggle color theme"
              className="flex h-8 w-8 items-center justify-center rounded-md border border-[#DCE3ED] bg-[#F4F6F9] text-slate-700 hover:bg-slate-200 dark:border-[#1D2636] dark:bg-[#11161F] dark:text-[#8A99B0] dark:hover:text-[#E6ECF5]"
            >
              {isDark ? <Sun className="h-4 w-4" /> : <Moon className="h-4 w-4" />}
            </button>
          </div>
        </div>
      </header>

      {/* Main Content */}
      <main className="mx-auto max-w-[1640px] px-4 py-4">
        {bootError && (
          <div className="mb-4 rounded-lg border border-rose-500/40 bg-rose-50 px-4 py-3 text-xs text-rose-700 dark:bg-rose-950/30 dark:text-rose-300">
            Backend connection warning: {bootError}
          </div>
        )}

        {activeTab === 'terminal' && (
          <EaTerminalView
            instruments={instruments}
            strategies={strategies}
            symbol={symbol}
            strategyId={strategyId}
            riskPct={riskPct}
            isDark={isDark}
            onChangeSymbol={setSymbol}
            onChangeStrategyId={setStrategyId}
            onChangeRiskPct={setRiskPct}
          />
        )}

        {activeTab === 'matrix' && (
          <StrategyMatrixView
            strategies={strategies}
            onInspectStrategy={handleInspectStrategy}
          />
        )}

        {activeTab === 'presets' && (
          <PresetsManagerView onSimulatePreset={handleSimulatePreset} />
        )}

        {activeTab === 'codex' && <KnowledgeCodexView />}
      </main>
    </div>
  );
}
