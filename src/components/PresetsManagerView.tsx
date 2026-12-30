import { useEffect, useState } from 'react';
import { CheckCircle2, Download, Play, ShieldAlert } from 'lucide-react';
import type { EaPreset } from '../types/trading';

interface PresetsManagerViewProps {
  onSimulatePreset: (strategyId: number, symbol: string, riskPct: number) => void;
}

export default function PresetsManagerView({ onSimulatePreset }: PresetsManagerViewProps) {
  const [presets, setPresets] = useState<EaPreset[]>([]);
  const [selectedFile, setSelectedFile] = useState<string | null>(null);
  const [loading, setLoading] = useState<boolean>(true);

  useEffect(() => {
    fetch('/api/ea/presets')
      .then((r) => r.json())
      .then((data) => {
        const list = Array.isArray(data.presets) ? (data.presets as EaPreset[]) : [];
        setPresets(list);
        if (list.length > 0) setSelectedFile(list[0].filename);
      })
      .catch(() => setPresets([]))
      .finally(() => setLoading(false));
  }, []);

  const active = presets.find((p) => p.filename === selectedFile) || presets[0] || null;

  return (
    <div className="flex flex-col gap-6">
      <div className="border-b border-[#DCE3ED] pb-4 dark:border-[#1D2636]">
        <h2 className="font-display text-xl font-bold tracking-tight text-slate-900 dark:text-[#E6ECF5]">
          Quantum Neon v1.26 Production Presets &amp; MT5 Deployment
        </h2>
        <p className="mt-1 max-w-3xl text-xs leading-relaxed text-slate-600 dark:text-[#8A99B0]">
          3 streamlined audited UTF-16LE (BOM + CRLF, 23 inputs) presets (Personal MaxProfit + FTMO Challenge FastPass + FTMO Funded Safe &lt;1%) read live from <code className="font-mono text-slate-800 dark:text-slate-200">ea/QuantumNeon/presets/*.set</code>. Download exact MT5-ready files or launch any preset directly in the Real-Tick Simulator.
        </p>
      </div>

      {loading ? (
        <div className="text-xs text-slate-500 dark:text-[#8A99B0]">Loading presets from disk...</div>
      ) : (
        <div className="grid grid-cols-1 gap-6 lg:grid-cols-12">
          {/* Left: Preset List */}
          <div className="flex flex-col gap-2.5 lg:col-span-5">
            {presets.map((p) => {
              const isSel = active?.filename === p.filename;
              return (
                <div
                  key={p.filename}
                  onClick={() => setSelectedFile(p.filename)}
                  className={`cursor-pointer rounded-lg border p-4 transition-colors ${
                    isSel
                      ? 'border-[#A67518] bg-white dark:border-[#D9A441] dark:bg-[#11161F]'
                      : 'border-[#DCE3ED] bg-white/80 hover:border-slate-300 dark:border-[#1D2636] dark:bg-[#11161F]/70 dark:hover:border-[#2A364B]'
                  }`}
                >
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <div className="font-display text-sm font-semibold text-slate-900 dark:text-[#E6ECF5]">
                        {p.title}
                      </div>
                      <div className="mt-0.5 font-mono text-[11px] text-slate-500 dark:text-[#8A99B0]">
                        {p.filename}
                      </div>
                    </div>
                    <span className="rounded bg-slate-100 px-2 py-0.5 text-[10px] font-medium text-slate-700 dark:bg-[#1D2636] dark:text-[#D9A441]">
                      {p.profile}
                    </span>
                  </div>

                  <div className="mt-3 grid grid-cols-3 gap-2 border-t border-[#DCE3ED] pt-2.5 font-mono text-[11px] tabular-nums sm:grid-cols-6 dark:border-[#1D2636]">
                    <div>
                      <div className="font-sans text-[10px] text-slate-500 dark:text-[#8A99B0]">Strategy</div>
                      <div className="font-semibold text-slate-900 dark:text-[#E6ECF5]">Enum {p.strategyId}</div>
                    </div>
                    <div>
                      <div className="font-sans text-[10px] text-slate-500 dark:text-[#8A99B0]">Risk%</div>
                      <div className="font-semibold text-[#A67518] dark:text-[#D9A441]">{p.riskPercent}%</div>
                    </div>
                    <div>
                      <div className="font-sans text-[10px] text-slate-500 dark:text-[#8A99B0]">RiskCap</div>
                      <div>{p.riskCap > 0 ? `${p.riskCap}R` : 'OFF'}</div>
                    </div>
                    <div>
                      <div className="font-sans text-[10px] text-slate-500 dark:text-[#8A99B0]">SameDir</div>
                      <div className={p.maxSameDirRiskPct && p.maxSameDirRiskPct > 0 ? 'font-semibold text-emerald-600 dark:text-emerald-400' : ''}>
                        {p.maxSameDirRiskPct && p.maxSameDirRiskPct > 0 ? `≤${p.maxSameDirRiskPct}%` : 'OFF'}
                      </div>
                    </div>
                    <div>
                      <div className="font-sans text-[10px] text-slate-500 dark:text-[#8A99B0]">Holiday</div>
                      <div className="text-emerald-600 dark:text-emerald-400">{p.holidayGuard !== false ? 'Guard ON' : 'OFF'}</div>
                    </div>
                    <div>
                      <div className="font-sans text-[10px] text-slate-500 dark:text-[#8A99B0]">Weekend</div>
                      <div>{p.weekendClose ? 'Flatten' : 'Hold'}</div>
                    </div>
                  </div>

                  <div className="mt-3 flex flex-wrap items-center gap-2">
                    <button
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        onSimulatePreset(p.strategyId, p.defaultSymbol, p.riskPercent);
                      }}
                      className="inline-flex items-center gap-1.5 rounded bg-[#A67518] px-3 py-1.5 text-xs font-semibold text-white hover:bg-[#8E6212] dark:bg-[#D9A441] dark:text-slate-950"
                    >
                      <Play className="h-3 w-3" />
                      Simulate in Terminal
                    </button>
                    <a
                      href={`/api/ea/presets/${encodeURIComponent(p.filename)}/download`}
                      onClick={(e) => e.stopPropagation()}
                      className="inline-flex items-center gap-1.5 rounded border border-[#DCE3ED] bg-[#F4F6F9] px-3 py-1.5 text-xs font-medium text-slate-700 hover:bg-slate-100 dark:border-[#1D2636] dark:bg-[#0D1118] dark:text-[#E6ECF5]"
                    >
                      <Download className="h-3 w-3" />
                      Download .set ({p.encoding})
                    </a>
                  </div>
                </div>
              );
            })}
          </div>

          {/* Right: 22-Input Parameter Table + MT5 Verification Guide */}
          <div className="flex flex-col gap-5 lg:col-span-7">
            {active && (
              <div className="overflow-hidden rounded-lg border border-[#DCE3ED] bg-white dark:border-[#1D2636] dark:bg-[#11161F]">
                <div className="flex flex-wrap items-center justify-between gap-2 border-b border-[#DCE3ED] px-4 py-3 dark:border-[#1D2636]">
                  <div>
                    <h3 className="font-display text-sm font-semibold text-slate-900 dark:text-[#E6ECF5]">
                      {active.filename} — {active.params.length} Inputs
                    </h3>
                    <div className="text-[11px] text-slate-500 dark:text-[#8A99B0]">
                      Linked Strategy: [{active.strategyId}] {active.strategyName} · {active.encoding} · {active.sizeBytes} bytes
                    </div>
                  </div>
                </div>
                <div className="max-h-[360px] overflow-y-auto">
                  <table className="w-full text-left font-mono text-xs tabular-nums">
                    <thead className="sticky top-0 bg-[#F4F6F9] text-[11px] text-slate-500 dark:bg-[#0D1118] dark:text-[#8A99B0]">
                      <tr>
                        <th className="px-4 py-2 font-sans font-semibold">Input Parameter</th>
                        <th className="px-4 py-2 text-right font-sans font-semibold">Preset Value</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100 dark:divide-[#1D2636]/70">
                      {active.params.map((row) => (
                        <tr key={row.key}>
                          <td className="px-4 py-1.5 text-slate-700 dark:text-slate-300">{row.key}</td>
                          <td className="px-4 py-1.5 text-right font-semibold text-slate-900 dark:text-[#D9A441]">
                            {row.value}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              </div>
            )}

            {/* Honest MT5 Production Checklist */}
            <div className="rounded-lg border border-[#DCE3ED] bg-white p-5 dark:border-[#1D2636] dark:bg-[#11161F]">
              <div className="flex items-center gap-2 font-display text-sm font-semibold text-slate-900 dark:text-[#E6ECF5]">
                <ShieldAlert className="h-4 w-4 text-[#A67518] dark:text-[#D9A441]" />
                MT5 Model=4 Authoritative Production Checklist
              </div>
              <p className="mt-1.5 text-xs leading-relaxed text-slate-600 dark:text-[#8A99B0]">
                This web simulator visualizes Quantum Neon v1.26 trade execution on 2021–2026 Exness real ticks, but it does <strong>not</strong> replace MetaTrader 5. Always validate final lot sizing, broker margin, and commission structure inside MT5 Strategy Tester before live deployment:
              </p>
              <ul className="mt-3 space-y-2 text-xs text-slate-700 dark:text-slate-300">
                {[
                  'Copy ea/QuantumNeon/Quantum Neon v1.26.ex5 into <MT5 Data Folder>/MQL5/Experts/ and load one of the 3 UTF-16LE presets (Personal MaxProfit, FTMO Challenge FastPass, or FTMO Funded Safe <1%) from ea/QuantumNeon/presets/.',
                  'Run Strategy Tester strictly with Model = Every tick based on real ticks (Model=4) and test both 100 ms and Random execution delay.',
                  'Stage 1 (FTMO Challenge & Verification $100K): use QuantumNeon_FTMO_Challenge_FastPass.set (DailyLoss=3.8%, MaxDD=8.0%, HolidayGuard=true, NewsFilter=true).',
                  'Stage 2 (FTMO Funded $100K): switch to QuantumNeon_FTMO_Funded_Safe1Pct.set (InpMaxSameDirRiskPct=0.85% hard <1% Trade Idea cap, DailyLoss=3.5%, MaxDD=7.5%, WeekendClose=true, HolidayGuard=true, NewsFilter=true).',
                ].map((item, i) => (
                  <li key={i} className="flex items-start gap-2">
                    <CheckCircle2 className="mt-0.5 h-3.5 w-3.5 shrink-0 text-emerald-600 dark:text-emerald-400" />
                    <span>{item}</span>
                  </li>
                ))}
              </ul>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
