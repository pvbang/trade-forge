import { useEffect, useMemo, useState } from 'react';
import { Layers, TrendingDown, TrendingUp, Minus } from 'lucide-react';
import type { CandleBar, OhlcvResponse, Timeframe } from '../types/trading';

interface MtfConfluenceStripProps {
  symbol: string;
  activeInterval: Timeframe;
  onSelectInterval: (tf: Timeframe) => void;
}

type BiasDirection = 'BULL' | 'BEAR' | 'NEUTRAL';

interface TfBiasState {
  tf: Timeframe;
  label: string;
  bias: BiasDirection;
  strength: number; // 0-100 normalized trend separation
  loading: boolean;
}

const SCAN_TIMEFRAMES: { tf: Timeframe; label: string }[] = [
  { tf: '5m', label: 'M5' },
  { tf: '15m', label: 'M15' },
  { tf: '1h', label: 'H1' },
  { tf: '4h', label: 'H4' },
  { tf: '1d', label: 'D1' },
];

const HTF_LADDER_LABELS: Record<Timeframe, string> = {
  '1m': 'M5 · M15 · H1',
  '5m': 'M15 · H1 · H4',
  '15m': 'H1 · H4 · D1',
  '30m': 'H2 · H4 · D1',
  '1h': 'H4 · D1 · W1',
  '4h': 'D1 · W1 · 1M',
  '1d': 'W1 · 1M · 3M',
};

function computeEma(values: number[], period: number): number[] {
  const out: number[] = new Array(values.length);
  if (values.length === 0) return out;
  const k = 2 / (period + 1);
  out[0] = values[0];
  for (let i = 1; i < values.length; i++) {
    out[i] = values[i] * k + out[i - 1] * (1 - k);
  }
  return out;
}

function computeAtr(bars: CandleBar[], period = 14): number {
  if (bars.length < 2) return 0.00001;
  let atr = bars[0].high - bars[0].low;
  for (let i = 1; i < bars.length; i++) {
    const tr = Math.max(
      bars[i].high - bars[i].low,
      Math.abs(bars[i].high - bars[i - 1].close),
      Math.abs(bars[i].low - bars[i - 1].close)
    );
    atr = i < period ? (atr * i + tr) / (i + 1) : (atr * (period - 1) + tr) / period;
  }
  return Math.max(atr, 0.00001);
}

/**
 * Strictly causal closed-bar directional state for a single timeframe.
 * Uses the last fully closed bar (bars.length - 2) to guarantee non-repainting reads.
 */
function evaluateTimeframeBias(bars: CandleBar[]): { bias: BiasDirection; strength: number } {
  if (bars.length < 25) return { bias: 'NEUTRAL', strength: 0 };
  const closed = bars.slice(0, bars.length - 1);
  const closes = closed.map((b) => b.close);
  const ema8 = computeEma(closes, 8);
  const ema21 = computeEma(closes, 21);
  const ema55 = computeEma(closes, 55);
  const atr = computeAtr(closed, 14);

  const idx = closes.length - 1;
  const c = closes[idx];
  const e8 = ema8[idx];
  const e21 = ema21[idx];
  const e55 = ema55[idx];

  const sep = Math.abs(e8 - e21) / atr;
  const strength = Math.min(100, Math.round(sep * 100));

  const bullCore = c > e21 && e8 > e21;
  const bearCore = c < e21 && e8 < e21;

  if (bullCore && (c > e55 || sep >= 0.22)) {
    return { bias: 'BULL', strength };
  }
  if (bearCore && (c < e55 || sep >= 0.22)) {
    return { bias: 'BEAR', strength };
  }
  return { bias: 'NEUTRAL', strength };
}

export default function MtfConfluenceStrip({
  symbol,
  activeInterval,
  onSelectInterval,
}: MtfConfluenceStripProps) {
  const [states, setStates] = useState<TfBiasState[]>(() =>
    SCAN_TIMEFRAMES.map((item) => ({
      tf: item.tf,
      label: item.label,
      bias: 'NEUTRAL',
      strength: 0,
      loading: true,
    }))
  );

  useEffect(() => {
    const controller = new AbortController();
    let cancelled = false;

    setStates(
      SCAN_TIMEFRAMES.map((item) => ({
        tf: item.tf,
        label: item.label,
        bias: 'NEUTRAL',
        strength: 0,
        loading: true,
      }))
    );

    const scanAll = async () => {
      const results = await Promise.all(
        SCAN_TIMEFRAMES.map(async (item): Promise<TfBiasState> => {
          try {
            const res = await fetch(
              `/api/market/ohlcv?symbol=${encodeURIComponent(symbol)}&interval=${item.tf}&limit=120`,
              { signal: controller.signal }
            );
            if (!res.ok) {
              return { tf: item.tf, label: item.label, bias: 'NEUTRAL', strength: 0, loading: false };
            }
            const payload = (await res.json()) as OhlcvResponse;
            const evalRes = evaluateTimeframeBias(payload.bars || []);
            return {
              tf: item.tf,
              label: item.label,
              bias: evalRes.bias,
              strength: evalRes.strength,
              loading: false,
            };
          } catch {
            return { tf: item.tf, label: item.label, bias: 'NEUTRAL', strength: 0, loading: false };
          }
        })
      );

      if (!cancelled) {
        setStates(results);
      }
    };

    void scanAll();
    const timer = window.setInterval(() => {
      void scanAll();
    }, 60_000);

    return () => {
      cancelled = true;
      controller.abort();
      window.clearInterval(timer);
    };
  }, [symbol]);

  const consensus = useMemo(() => {
    const ready = states.filter((s) => !s.loading);
    if (ready.length === 0) {
      return { label: 'SCANNING', tone: 'neutral' as const };
    }
    const bullCount = ready.filter((s) => s.bias === 'BULL').length;
    const bearCount = ready.filter((s) => s.bias === 'BEAR').length;
    if (bullCount >= 4) return { label: `${bullCount}/5 BULLISH`, tone: 'bull' as const };
    if (bearCount >= 4) return { label: `${bearCount}/5 BEARISH`, tone: 'bear' as const };
    if (bullCount > bearCount && bullCount >= 3) return { label: `${bullCount}/5 BULL BIAS`, tone: 'bull' as const };
    if (bearCount > bullCount && bearCount >= 3) return { label: `${bearCount}/5 BEAR BIAS`, tone: 'bear' as const };
    return { label: `${bullCount}↑ · ${bearCount}↓ MIXED`, tone: 'neutral' as const };
  }, [states]);

  return (
    <div className="mx-2 flex flex-wrap items-center justify-between gap-2 rounded-lg border border-slate-200 bg-white px-3 py-1.5 text-xs md:mx-0 dark:border-[#1E2638] dark:bg-[#111622]">
      <div className="flex flex-wrap items-center gap-2">
        <div className="inline-flex items-center gap-1.5 pr-1 text-[11px] font-semibold tracking-wide text-slate-600 uppercase dark:text-slate-300">
          <Layers className="h-3.5 w-3.5 text-[#E5A93B]" />
          <span>MTF Matrix</span>
        </div>

        <div className="flex flex-wrap items-center gap-1">
          {states.map((item) => {
            const isActive = item.tf === activeInterval;
            const toneClass =
              item.loading
                ? 'border-slate-200 text-slate-400 dark:border-[#1E2638] dark:text-slate-500'
                : item.bias === 'BULL'
                  ? 'border-emerald-500/30 bg-emerald-500/10 text-emerald-700 dark:text-emerald-400'
                  : item.bias === 'BEAR'
                    ? 'border-red-500/30 bg-red-500/10 text-red-700 dark:text-red-400'
                    : 'border-slate-200 bg-slate-50 text-slate-600 dark:border-[#243047] dark:bg-[#161D2E] dark:text-slate-400';

            return (
              <button
                key={item.tf}
                type="button"
                onClick={() => onSelectInterval(item.tf)}
                title={`Switch chart to ${item.label} (${item.bias} · ${item.strength}% HTF separation)`}
                className={`inline-flex min-h-[26px] items-center gap-1 rounded border px-2 font-mono text-[11px] font-semibold transition-colors ${toneClass} ${
                  isActive ? 'ring-1 ring-[#E5A93B] ring-offset-1 ring-offset-white dark:ring-offset-[#111622]' : 'hover:opacity-90'
                }`}
              >
                <span>{item.label}</span>
                {item.loading ? (
                  <Minus className="h-3 w-3 opacity-50" />
                ) : item.bias === 'BULL' ? (
                  <TrendingUp className="h-3 w-3" />
                ) : item.bias === 'BEAR' ? (
                  <TrendingDown className="h-3 w-3" />
                ) : (
                  <Minus className="h-3 w-3 opacity-70" />
                )}
              </button>
            );
          })}
        </div>
      </div>

      <div className="flex flex-wrap items-center gap-3 font-mono text-[11px]">
        <span className="hidden text-slate-500 sm:inline dark:text-slate-400">
          Sync HTF:{' '}
          <strong className="font-semibold text-slate-700 dark:text-slate-200">
            {HTF_LADDER_LABELS[activeInterval]}
          </strong>
        </span>
        <span
          className={`font-semibold tracking-wide ${
            consensus.tone === 'bull'
              ? 'text-emerald-600 dark:text-emerald-400'
              : consensus.tone === 'bear'
                ? 'text-red-600 dark:text-red-400'
                : 'text-slate-500 dark:text-slate-400'
          }`}
        >
          {consensus.label}
        </span>
      </div>
    </div>
  );
}
