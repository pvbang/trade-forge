import type { CandleBar, TpSlConfig } from '../types/trading';
import { normalizeTpSlConfig } from './structuralLevels';

export interface PineInputParam {
  varName: string;
  title: string;
  type: 'int' | 'float' | 'bool';
  defaultValue: number | boolean;
  minval?: number;
  maxval?: number;
  step?: number;
}

export interface PinePlotStyleDef {
  title: string;
  defaultColor: string;
  defaultLinewidth: number;
  kind: 'plot' | 'shape';
}

export interface PlotStyleOverride {
  visible: boolean;
  color: string;
  linewidth: number;
}

export interface IndicatorSettingsState {
  visible: boolean;
  showPlots: boolean;
  showSignals: boolean;
  showSignalLabels: boolean;
  showConfidence: boolean;
  showTpSl: boolean;
  tpSl: TpSlConfig;
  inputs: Record<string, number | boolean>;
  plotStyles: Record<string, PlotStyleOverride>;
}

/**
 * Dynamically extracts `input.int`, `input.float`, and `input.bool` parameters
 * from any Pine Script v5/v6 source so the TradingView-style Settings modal works
 * seamlessly for both built-in and custom user scripts.
 */
export function parsePineInputs(code: string): PineInputParam[] {
  const params: PineInputParam[] = [];
  const lines = code.split('\n');

  const inputRegex =
    /^\s*([a-zA-Z_][a-zA-Z0-9_]*)\s*=\s*input\.(int|float|bool)\s*\(([^)]+)\)/;

  for (const line of lines) {
    if (line.trim().startsWith('//')) continue;
    const match = line.match(inputRegex);
    if (!match) continue;

    const varName = match[1];
    const kind = match[2] as 'int' | 'float' | 'bool';
    const argsStr = match[3];

    // Parse first argument (default value) and optional title/minval/maxval
    const firstComma = argsStr.indexOf(',');
    const rawDefault = (firstComma >= 0 ? argsStr.slice(0, firstComma) : argsStr).trim();
    const rest = firstComma >= 0 ? argsStr.slice(firstComma + 1) : '';

    let defaultValue: number | boolean;
    if (kind === 'bool') {
      defaultValue = rawDefault === 'true';
    } else {
      const parsed = Number(rawDefault);
      if (!Number.isFinite(parsed)) continue;
      defaultValue = parsed;
    }

    const titleMatch = rest.match(/["']([^"']+)["']/);
    const title = titleMatch ? titleMatch[1] : varName;

    const minMatch = rest.match(/minval\s*=\s*(-?\d+(?:\.\d+)?)/);
    const maxMatch = rest.match(/maxval\s*=\s*(-?\d+(?:\.\d+)?)/);
    const stepMatch = rest.match(/step\s*=\s*(\d+(?:\.\d+)?)/);

    params.push({
      varName,
      title,
      type: kind,
      defaultValue,
      minval: minMatch ? Number(minMatch[1]) : undefined,
      maxval: maxMatch ? Number(maxMatch[1]) : undefined,
      step: stepMatch ? Number(stepMatch[1]) : kind === 'float' ? 0.05 : 1,
    });
  }

  return params;
}

/**
 * Rewrites `input.int/float/bool` default values in Pine source with user-selected
 * settings overrides before compiling with Resin or PineTS.
 */
export function applyPineInputsToCode(
  code: string,
  overrides: Record<string, number | boolean> | undefined
): string {
  if (!overrides || Object.keys(overrides).length === 0) return code;

  const lines = code.split('\n');
  const inputRegex =
    /^(\s*([a-zA-Z_][a-zA-Z0-9_]*)\s*=\s*input\.(int|float|bool)\s*\(\s*)([^,)]+)(.*)$/;

  return lines
    .map((line) => {
      if (line.trim().startsWith('//')) return line;
      const m = line.match(inputRegex);
      if (!m) return line;
      const varName = m[2];
      if (!(varName in overrides)) return line;
      const nextVal = overrides[varName];
      const formatted =
        typeof nextVal === 'boolean'
          ? nextVal
            ? 'true'
            : 'false'
          : String(nextVal);
      return `${m[1]}${formatted}${m[5]}`;
    })
    .join('\n');
}

/**
 * Extracts `plot(...)` declarations for the TradingView Settings -> Style tab.
 */
export function parsePinePlots(code: string): PinePlotStyleDef[] {
  const defs: PinePlotStyleDef[] = [];
  const lines = code.split('\n');

  for (const line of lines) {
    const trimmed = line.trim();
    if (trimmed.startsWith('//')) continue;

    if (trimmed.startsWith('plot(')) {
      const titleMatch =
        trimmed.match(/title\s*=\s*["']([^"']+)["']/) ||
        trimmed.match(/^plot\([^,]+,\s*["']([^"']+)["']/);
      const colorMatch = trimmed.match(/color\s*=\s*(#[0-9a-fA-F]{6})/);
      const lwMatch = trimmed.match(/linewidth\s*=\s*(\d+)/);
      const title = titleMatch ? titleMatch[1] : `Plot ${defs.length + 1}`;
      defs.push({
        title,
        defaultColor: colorMatch ? colorMatch[1] : '#38BDF8',
        defaultLinewidth: lwMatch ? Number(lwMatch[1]) : 2,
        kind: 'plot',
      });
    }
  }

  return defs;
}

export function buildDefaultIndicatorSettings(
  code: string,
  defaultRiskReward?: number,
  defaultAtrStopMult?: number
): IndicatorSettingsState {
  const inputs: Record<string, number | boolean> = {};
  for (const p of parsePineInputs(code)) {
    inputs[p.varName] = p.defaultValue;
  }

  const plotStyles: Record<string, PlotStyleOverride> = {};
  for (const pl of parsePinePlots(code)) {
    plotStyles[pl.title] = {
      visible: true,
      color: pl.defaultColor,
      linewidth: pl.defaultLinewidth,
    };
  }

  return {
    visible: true,
    showPlots: false,
    showSignals: true,
    showSignalLabels: true,
    showConfidence: true,
    showTpSl: true,
    tpSl: normalizeTpSlConfig(null, defaultRiskReward, defaultAtrStopMult),
    inputs,
    plotStyles,
  };
}

/**
 * Computes classic Heikin Ashi candles from standard OHLC bars (implements trading_yoshi_4.md).
 */
export function computeHeikinAshi(bars: CandleBar[]): CandleBar[] {
  if (bars.length === 0) return [];
  const out: CandleBar[] = new Array(bars.length);

  for (let i = 0; i < bars.length; i++) {
    const b = bars[i];
    const haClose = (b.open + b.high + b.low + b.close) / 4;
    const haOpen =
      i === 0 ? (b.open + b.close) / 2 : (out[i - 1].open + out[i - 1].close) / 2;
    const haHigh = Math.max(b.high, haOpen, haClose);
    const haLow = Math.min(b.low, haOpen, haClose);
    out[i] = {
      time: b.time,
      open: haOpen,
      high: haHigh,
      low: haLow,
      close: haClose,
      volume: b.volume,
    };
  }

  return out;
}
