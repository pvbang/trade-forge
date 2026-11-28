import { transpile, run as resinRun } from '@nullarch/resin';
import { PineTS } from 'pinets';
import type {
  CandleBar,
  CompiledIndicatorRun,
  IndicatorDef,
  PineEngine,
  SignalEvent,
  TpSlConfig,
} from '../types/trading';
import { enrichSignalsWithStructuralPlan } from './structuralLevels';

export interface ResinBarColumns {
  time: number[];
  open: number[];
  high: number[];
  low: number[];
  close: number[];
  volume: number[];
}

// Cache compiled Resin programs by source code so live ticks & Bar Replay step in ~1-3ms
// eslint-disable-next-line @typescript-eslint/no-explicit-any
const resinCompileCache = new Map<string, any>();
const MAX_COMPILE_CACHE = 64;

function getCompiledResin(code: string) {
  const cached = resinCompileCache.get(code);
  if (cached) return cached;

  let compiled = transpile(code);
  if (!compiled.ok) {
    const normalized = normalizeTradingViewPine(code);
    if (normalized !== code) {
      const retry = transpile(normalized);
      if (retry.ok) {
        compiled = retry;
      }
    }
  }

  if (compiled.ok) {
    if (resinCompileCache.size >= MAX_COMPILE_CACHE) {
      const firstKey = resinCompileCache.keys().next().value;
      if (firstKey !== undefined) resinCompileCache.delete(firstKey);
    }
    resinCompileCache.set(code, compiled);
  }
  return compiled;
}

/**
 * Lightweight TradingView compatibility shim (only invoked if strict Resin transpile fails):
 * - Normalizes `//@version=6` or `study(...)` headers
 * - Converts `strategy(...)` declarations into `indicator(...)`
 * - Translates basic `strategy.entry(..., strategy.long/short)` into visual `plotshape` markers
 */
function normalizeTradingViewPine(code: string): string {
  let out = code;
  out = out.replace(/\/\/@version\s*=\s*6/g, '//@version=5');
  out = out.replace(/^\s*study\s*\(/gm, 'indicator(');

  if (/^\s*strategy\s*\(/m.test(out)) {
    out = out.replace(/^\s*strategy\s*\(/gm, 'indicator(');
    // Strip strategy-only named arguments from indicator() header
    out = out.replace(
      /,\s*(?:initial_capital|default_qty_type|default_qty_value|commission_type|commission_value|slippage|pyramiding|currency|calc_on_every_tick|calc_on_order_fills|process_orders_on_close)\s*=\s*[^,)\n]+/g,
      ''
    );

    // Replace simple one-line `if cond\n    strategy.entry(..., strategy.long)` patterns
    const longVars: string[] = [];
    const shortVars: string[] = [];
    let idx = 0;

    out = out.replace(
      /^(\s*)if\s+(.+?)\r?\n\1[ \t]+strategy\.entry\s*\([^)]*strategy\.(long|short)[^)]*\)/gm,
      (_m, indent: string, cond: string, dir: string) => {
        idx += 1;
        const vName = `__strat_${dir}_${idx}`;
        if (dir === 'long') longVars.push(vName);
        else shortVars.push(vName);
        return `${indent}${vName} = ${cond}`;
      }
    );

    // Replace single-line `strategy.entry(..., strategy.long, when = cond)`
    out = out.replace(
      /strategy\.entry\s*\([^)]*strategy\.(long|short)[^)]*when\s*=\s*([^,)]+)[^)]*\)/g,
      (_m, dir: string, cond: string) => {
        idx += 1;
        const vName = `__strat_${dir}_${idx}`;
        if (dir === 'long') longVars.push(vName);
        else shortVars.push(vName);
        return `${vName} = ${cond}`;
      }
    );

    // Remove remaining unsupported strategy.close / strategy.exit calls safely
    out = out.replace(/^\s*strategy\.(?:exit|close|close_all|cancel|cancel_all)\s*\([^\n]*\)\s*$/gm, '');

    if (longVars.length > 0) {
      out += `\nplotshape(${longVars.join(' or ')}, title="Strategy Long", text="BUY", style=shape.triangleup, location=location.belowbar, color=color.new(#089981, 0), textcolor=color.white, size=size.small)\n`;
    }
    if (shortVars.length > 0) {
      out += `\nplotshape(${shortVars.join(' or ')}, title="Strategy Short", text="SELL", style=shape.triangledown, location=location.abovebar, color=color.new(#F23645, 0), textcolor=color.white, size=size.small)\n`;
    }
  }

  return out;
}

export function barsToResinColumns(bars: CandleBar[]): ResinBarColumns {
  const n = bars.length;
  const time = new Array<number>(n);
  const open = new Array<number>(n);
  const high = new Array<number>(n);
  const low = new Array<number>(n);
  const close = new Array<number>(n);
  const volume = new Array<number>(n);

  for (let i = 0; i < n; i++) {
    const b = bars[i];
    // Resin expects UNIX milliseconds in OHLCVData.time
    time[i] = b.time * 1000;
    open[i] = b.open;
    high[i] = b.high;
    low[i] = b.low;
    close[i] = b.close;
    volume[i] = b.volume;
  }

  return { time, open, high, low, close, volume };
}

function isLongLabel(title: string): boolean {
  const t = title.toLowerCase();
  return (
    t.includes('buy') ||
    t.includes('long') ||
    t.includes('bull') ||
    t.includes('reclaim l') ||
    t.includes('absorb l') ||
    t.includes('ote l') ||
    t.includes('rbs')
  );
}

function isShortLabel(title: string): boolean {
  const t = title.toLowerCase();
  return (
    t.includes('sell') ||
    t.includes('short') ||
    t.includes('bear') ||
    t.includes('reclaim s') ||
    t.includes('absorb s') ||
    t.includes('ote s') ||
    t.includes('sbr')
  );
}

function extractSignalsFromResin(
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  viz: any,
  bars: CandleBar[],
  indicator: Pick<IndicatorDef, 'id' | 'name' | 'signalPlots'>
): SignalEvent[] {
  const signals: SignalEvent[] = [];
  if (!viz) return signals;

  const longTitleTarget = indicator.signalPlots?.longShapeTitle?.toLowerCase();
  const shortTitleTarget = indicator.signalPlots?.shortShapeTitle?.toLowerCase();

  // 1. plotshape signals
  if (Array.isArray(viz.shapes)) {
    for (const shape of viz.shapes) {
      const title = String(shape.title || shape.text || '');
      const lower = title.toLowerCase();

      let side: 'LONG' | 'SHORT' | null = null;
      if (longTitleTarget && lower === longTitleTarget) {
        side = 'LONG';
      } else if (shortTitleTarget && lower === shortTitleTarget) {
        side = 'SHORT';
      } else if (!longTitleTarget && !shortTitleTarget) {
        if (isLongLabel(lower)) side = 'LONG';
        else if (isShortLabel(lower)) side = 'SHORT';
      }

      if (!side || !Array.isArray(shape.condition)) continue;

      for (let i = 0; i < shape.condition.length && i < bars.length; i++) {
        if (shape.condition[i]) {
          signals.push({
            barIndex: i,
            time: bars[i].time,
            side,
            price: bars[i].close,
            label: shape.text || shape.title || side,
            indicatorId: indicator.id,
            indicatorName: indicator.name,
          });
        }
      }
    }
  }

  // 2. plotchar signals (for TradingView community scripts using plotchar)
  if (Array.isArray(viz.chars) && !longTitleTarget && !shortTitleTarget) {
    for (const ch of viz.chars) {
      const title = String(ch.title || ch.text || '');
      const lower = title.toLowerCase();
      let side: 'LONG' | 'SHORT' | null = null;
      if (isLongLabel(lower)) side = 'LONG';
      else if (isShortLabel(lower)) side = 'SHORT';

      if (!side || !Array.isArray(ch.condition)) continue;
      for (let i = 0; i < ch.condition.length && i < bars.length; i++) {
        if (ch.condition[i]) {
          signals.push({
            barIndex: i,
            time: bars[i].time,
            side,
            price: bars[i].close,
            label: ch.text || ch.char || ch.title || side,
            indicatorId: indicator.id,
            indicatorName: indicator.name,
          });
        }
      }
    }
  }

  // 3. plotarrow signals
  if (Array.isArray(viz.arrows) && !longTitleTarget && !shortTitleTarget) {
    for (const arr of viz.arrows) {
      const vals = Array.isArray(arr.values) ? arr.values : [];
      for (let i = 0; i < vals.length && i < bars.length; i++) {
        const v = vals[i];
        if (typeof v === 'number' && Number.isFinite(v) && v !== 0) {
          signals.push({
            barIndex: i,
            time: bars[i].time,
            side: v > 0 ? 'LONG' : 'SHORT',
            price: bars[i].close,
            label: arr.title || (v > 0 ? 'LONG' : 'SHORT'),
            indicatorId: indicator.id,
            indicatorName: indicator.name,
          });
        }
      }
    }
  }

  return signals.sort((a, b) => a.barIndex - b.barIndex);
}

function normalizeColor(c: unknown, fallback = '#E5A93B'): string {
  if (typeof c !== 'string' || !c) return fallback;
  if (c.startsWith('#') || c.startsWith('rgb')) return c;
  const named: Record<string, string> = {
    teal: '#14B8A6',
    green: '#10B981',
    lime: '#22C55E',
    red: '#EF4444',
    orange: '#F59E0B',
    yellow: '#EAB308',
    blue: '#3B82F6',
    aqua: '#06B6D4',
    purple: '#A855F7',
    fuchsia: '#EC4899',
    gray: '#94A3B8',
    silver: '#CBD5E1',
    white: '#F8FAFC',
  };
  return named[c.toLowerCase()] || fallback;
}

export async function executePineIndicator(
  indicator: Pick<IndicatorDef, 'id' | 'name' | 'overlay' | 'code' | 'signalPlots'>,
  bars: CandleBar[],
  engine: PineEngine,
  tpSlConfig?: Partial<TpSlConfig> | null
): Promise<CompiledIndicatorRun> {
  const start = performance.now();

  if (bars.length < 10) {
    return {
      indicatorId: indicator.id,
      name: indicator.name,
      engine,
      overlay: indicator.overlay,
      ok: false,
      errors: ['Waiting for sufficient market candles (minimum 10 bars).'],
      executionMs: 0,
      signals: [],
      latestValues: [],
    };
  }

  if (engine === 'resin') {
    try {
      const compiled = getCompiledResin(indicator.code);
      if (!compiled.ok) {
        return {
          indicatorId: indicator.id,
          name: indicator.name,
          engine: 'resin',
          overlay: indicator.overlay,
          ok: false,
          errors: (compiled.errors || ['Compilation failed']).map(String),
          executionMs: Math.round((performance.now() - start) * 10) / 10,
          signals: [],
          latestValues: [],
        };
      }

      const columns = barsToResinColumns(bars);
      const result = resinRun(compiled, columns);
      const viz = result.viz;
      const overlay = typeof viz?.overlay === 'boolean' ? viz.overlay : indicator.overlay;
      const rawSignals = extractSignalsFromResin(viz, bars, indicator);
      const signals = enrichSignalsWithStructuralPlan(bars, rawSignals, tpSlConfig);

      const latestValues: Array<{ label: string; value: number | null; color: string }> = [];
      if (Array.isArray(viz?.plots)) {
        for (const p of viz.plots) {
          const vals = Array.isArray(p.values) ? p.values : [];
          let lastVal: number | null = null;
          for (let k = vals.length - 1; k >= 0; k--) {
            const v = vals[k];
            if (typeof v === 'number' && Number.isFinite(v)) {
              lastVal = v;
              break;
            }
          }
          latestValues.push({
            label: p.title || 'Series',
            value: lastVal,
            color: normalizeColor(
              p.color || (Array.isArray(p.colors) ? p.colors[p.colors.length - 1] : null)
            ),
          });
        }
      }

      return {
        indicatorId: indicator.id,
        name: indicator.name,
        engine: 'resin',
        overlay,
        ok: true,
        errors: [],
        executionMs: Math.round((performance.now() - start) * 10) / 10,
        resinViz: viz,
        signals,
        latestValues: latestValues.slice(0, 6),
      };
    } catch (err) {
      return {
        indicatorId: indicator.id,
        name: indicator.name,
        engine: 'resin',
        overlay: indicator.overlay,
        ok: false,
        errors: [err instanceof Error ? err.message : String(err)],
        executionMs: Math.round((performance.now() - start) * 10) / 10,
        signals: [],
        latestValues: [],
      };
    }
  }

  // Engine === 'pinets' (LuxAlgo PineTS native runtime)
  try {
    const ptBars = bars.map((b) => ({
      openTime: b.time * 1000,
      open: b.open,
      high: b.high,
      low: b.low,
      close: b.close,
      volume: b.volume,
    }));

    const pineTS = new PineTS(ptBars);
    // eslint-disable-next-line @typescript-eslint/no-explicit-any
    const ptResult: any = await pineTS.run(indicator.code);

    const plotsObj = ptResult?.plots || {};
    const pineTsPlots: CompiledIndicatorRun['pineTsPlots'] = [];
    const signals: SignalEvent[] = [];
    const latestValues: Array<{ label: string; value: number | null; color: string }> = [];

    const longTitleTarget = indicator.signalPlots?.longShapeTitle?.toLowerCase();
    const shortTitleTarget = indicator.signalPlots?.shortShapeTitle?.toLowerCase();

    for (const [key, plotData] of Object.entries(plotsObj)) {
      if (key.startsWith('__')) continue;
      // eslint-disable-next-line @typescript-eslint/no-explicit-any
      const entry = plotData as any;
      const rawData: Array<{ time?: number; value?: number | boolean | null }> = Array.isArray(
        entry?.data
      )
        ? entry.data
        : [];
      const opts = entry?.options || {};
      const title = String(opts.title || key);
      const lower = title.toLowerCase();

      const isShape =
        opts.style === 'shape' ||
        typeof opts.shape === 'string' ||
        rawData.some((d) => typeof d?.value === 'boolean');

      if (isShape) {
        let side: 'LONG' | 'SHORT' | null = null;
        if (longTitleTarget && lower === longTitleTarget) side = 'LONG';
        else if (shortTitleTarget && lower === shortTitleTarget) side = 'SHORT';
        else if (!longTitleTarget && !shortTitleTarget) {
          if (isLongLabel(lower)) side = 'LONG';
          else if (isShortLabel(lower)) side = 'SHORT';
        }
        if (side) {
          for (let i = 0; i < rawData.length && i < bars.length; i++) {
            const v = rawData[i]?.value;
            if (v === true || (typeof v === 'number' && Number.isFinite(v) && v !== 0)) {
              signals.push({
                barIndex: i,
                time: bars[i].time,
                side,
                price: bars[i].close,
                label: String(opts.text || title || side),
                indicatorId: indicator.id,
                indicatorName: indicator.name,
              });
            }
          }
        }
        continue;
      }

      const values: Array<number | null> = new Array(bars.length).fill(null);
      for (let i = 0; i < rawData.length && i < bars.length; i++) {
        const v = rawData[i]?.value;
        values[i] = typeof v === 'number' && Number.isFinite(v) ? v : null;
      }

      const color = normalizeColor(opts.color, '#E5A93B');
      pineTsPlots.push({
        title,
        color,
        style: String(opts.style || 'line'),
        linewidth: Number(opts.linewidth || 2),
        values,
      });

      let lastVal: number | null = null;
      for (let k = values.length - 1; k >= 0; k--) {
        if (values[k] !== null) {
          lastVal = values[k];
          break;
        }
      }
      latestValues.push({ label: title, value: lastVal, color });
    }

    const overlay =
      typeof ptResult?.indicator?.overlay === 'boolean'
        ? ptResult.indicator.overlay
        : indicator.overlay;

    return {
      indicatorId: indicator.id,
      name: indicator.name,
      engine: 'pinets',
      overlay,
      ok: true,
      errors: [],
      executionMs: Math.round((performance.now() - start) * 10) / 10,
      pineTsPlots,
      signals: enrichSignalsWithStructuralPlan(
        bars,
        signals.sort((a, b) => a.barIndex - b.barIndex),
        tpSlConfig
      ),
      latestValues: latestValues.slice(0, 6),
    };
  } catch (err) {
    return {
      indicatorId: indicator.id,
      name: indicator.name,
      engine: 'pinets',
      overlay: indicator.overlay,
      ok: false,
      errors: [err instanceof Error ? err.message : String(err)],
      executionMs: Math.round((performance.now() - start) * 10) / 10,
      signals: [],
      latestValues: [],
    };
  }
}
