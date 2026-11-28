import { useState } from 'react';
import { X, RotateCcw, Target, Sliders, Palette } from 'lucide-react';
import {
  parsePineInputs,
  parsePinePlots,
  type IndicatorSettingsState,
} from '../engine/pineParams';
import { normalizeTpSlConfig } from '../engine/structuralLevels';
import type { IndicatorDef, TpSlConfig, TpSlMode } from '../types/trading';

interface IndicatorSettingsModalProps {
  indicator: IndicatorDef;
  settings: IndicatorSettingsState;
  onChange: (next: IndicatorSettingsState) => void;
  onResetDefaults: () => void;
  onClose: () => void;
}

const COLOR_SWATCHES = [
  '#10B981',
  '#EF4444',
  '#38BDF8',
  '#E5A93B',
  '#F59E0B',
  '#A855F7',
  '#EC4899',
  '#94A3B8',
  '#E2E8F0',
];

const TPSL_MODE_OPTIONS: Array<{ id: TpSlMode; label: string; desc: string }> = [
  {
    id: 'adaptive_mtf',
    label: 'Adaptive MTF',
    desc: 'Tự động tính R:R theo xu hướng đa khung (HTF1/HTF2), Cấu trúc, Thanh khoản, Order Flow & Biên độ (KER).',
  },
  {
    id: 'structural_swing',
    label: 'Structural Swing',
    desc: 'Bám thuần đỉnh/đáy Swing, MSNR & PDH/PDL trên khung hiện tại.',
  },
  {
    id: 'fixed_rr',
    label: 'Fixed ATR & R:R',
    desc: 'Đặt SL theo bội số ATR cố định và nhân trực tiếp tỉ lệ R:R mục tiêu.',
  },
];

export default function IndicatorSettingsModal({
  indicator,
  settings,
  onChange,
  onResetDefaults,
  onClose,
}: IndicatorSettingsModalProps) {
  const [tab, setTab] = useState<'inputs' | 'tpsl' | 'style'>('inputs');

  const inputDefs = parsePineInputs(indicator.code);
  const plotDefs = parsePinePlots(indicator.code);
  const tpSl = normalizeTpSlConfig(
    settings.tpSl,
    indicator.defaultRiskReward,
    indicator.defaultAtrStopMult
  );
  const showSignalLabels = settings.showSignalLabels !== false;
  const showConfidence = settings.showConfidence !== false;
  const showTpSl = settings.showTpSl !== false;

  const updateInput = (varName: string, value: number | boolean) => {
    onChange({
      ...settings,
      inputs: {
        ...settings.inputs,
        [varName]: value,
      },
    });
  };

  const updateTpSl = (patch: Partial<TpSlConfig>) => {
    const merged = normalizeTpSlConfig(
      { ...tpSl, ...patch },
      indicator.defaultRiskReward,
      indicator.defaultAtrStopMult
    );
    onChange({
      ...settings,
      tpSl: merged,
    });
  };

  const updatePlotStyle = (
    title: string,
    patch: Partial<{ visible: boolean; color: string; linewidth: number }>
  ) => {
    const existing = settings.plotStyles[title] || {
      visible: true,
      color: '#38BDF8',
      linewidth: 2,
    };
    onChange({
      ...settings,
      plotStyles: {
        ...settings.plotStyles,
        [title]: {
          ...existing,
          ...patch,
        },
      },
    });
  };

  const minAllowedRR =
    tpSl.allowDefensiveRR && tpSl.maxSlToTpRatio > 0
      ? (1 / tpSl.maxSlToTpRatio).toFixed(2)
      : '1.00';

  return (
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-black/60 backdrop-blur-xs sm:items-center sm:p-4"
      onClick={onClose}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label={`${indicator.name} Settings`}
        onClick={(e) => e.stopPropagation()}
        className="flex max-h-[88vh] w-full flex-col overflow-hidden rounded-t-2xl border border-slate-200 bg-white shadow-2xl sm:max-w-xl sm:rounded-xl dark:border-[#243047] dark:bg-[#131722]"
      >
        {/* Mobile grab handle */}
        <div className="mx-auto mt-2.5 h-1 w-10 rounded-full bg-slate-300 sm:hidden dark:bg-slate-700" />

        {/* Header */}
        <div className="flex items-center justify-between border-b border-slate-200 px-5 py-3.5 dark:border-[#1E2638]">
          <div className="min-w-0 pr-3">
            <h3 className="truncate font-display text-base font-semibold text-slate-900 dark:text-slate-100">
              {indicator.name}
            </h3>
            <div className="text-xs text-slate-500 dark:text-slate-400">
              {indicator.category} · {indicator.overlay ? 'Main Chart Overlay' : 'Lower Pane'}
            </div>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Close settings"
            className="flex h-10 w-10 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-[#1E2638] dark:hover:text-slate-100"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        {/* 3 Tabs: Inputs / TP-SL & R:R / Style */}
        <div className="flex border-b border-slate-200 px-5 dark:border-[#1E2638]">
          <button
            type="button"
            onClick={() => setTab('inputs')}
            className={`relative mr-5 inline-flex items-center gap-1.5 py-3 text-sm font-medium transition-colors ${
              tab === 'inputs'
                ? 'text-slate-950 dark:text-slate-100'
                : 'text-slate-500 hover:text-slate-800 dark:text-slate-400 dark:hover:text-slate-200'
            }`}
          >
            <Sliders className="h-3.5 w-3.5" />
            <span>Inputs ({inputDefs.length})</span>
            {tab === 'inputs' && (
              <span className="absolute inset-x-0 bottom-0 h-0.5 bg-[#E5A93B]" />
            )}
          </button>

          <button
            type="button"
            onClick={() => setTab('tpsl')}
            className={`relative mr-5 inline-flex items-center gap-1.5 py-3 text-sm font-medium transition-colors ${
              tab === 'tpsl'
                ? 'text-slate-950 dark:text-slate-100'
                : 'text-slate-500 hover:text-slate-800 dark:text-slate-400 dark:hover:text-slate-200'
            }`}
          >
            <Target className="h-3.5 w-3.5 text-[#E5A93B]" />
            <span>TP / SL &amp; R:R</span>
            {tab === 'tpsl' && (
              <span className="absolute inset-x-0 bottom-0 h-0.5 bg-[#E5A93B]" />
            )}
          </button>

          <button
            type="button"
            onClick={() => setTab('style')}
            className={`relative inline-flex items-center gap-1.5 py-3 text-sm font-medium transition-colors ${
              tab === 'style'
                ? 'text-slate-950 dark:text-slate-100'
                : 'text-slate-500 hover:text-slate-800 dark:text-slate-400 dark:hover:text-slate-200'
            }`}
          >
            <Palette className="h-3.5 w-3.5" />
            <span>Style ({plotDefs.length})</span>
            {tab === 'style' && (
              <span className="absolute inset-x-0 bottom-0 h-0.5 bg-[#E5A93B]" />
            )}
          </button>
        </div>

        {/* Scrollable Content */}
        <div className="flex-1 overflow-y-auto px-5 py-4">
          {tab === 'inputs' ? (
            inputDefs.length === 0 ? (
              <p className="py-6 text-center text-sm text-slate-500 dark:text-slate-400">
                This script defines no configurable <code className="font-mono">input.*</code> parameters. Edit parameters directly in Pine Studio.
              </p>
            ) : (
              <div className="space-y-3.5">
                {inputDefs.map((param) => {
                  const currentVal =
                    param.varName in settings.inputs
                      ? settings.inputs[param.varName]
                      : param.defaultValue;

                  if (param.type === 'bool') {
                    return (
                      <label
                        key={param.varName}
                        className="flex min-h-[42px] cursor-pointer items-center justify-between gap-4 border-b border-slate-100 pb-2.5 last:border-b-0 dark:border-[#1E2638]/60"
                      >
                        <span className="text-sm text-slate-700 dark:text-slate-200">
                          {param.title}
                        </span>
                        <input
                          type="checkbox"
                          checked={Boolean(currentVal)}
                          onChange={(e) => updateInput(param.varName, e.target.checked)}
                          className="h-5 w-5 rounded accent-[#E5A93B]"
                        />
                      </label>
                    );
                  }

                  const numVal = Number(currentVal);
                  return (
                    <div
                      key={param.varName}
                      className="flex flex-col gap-2 border-b border-slate-100 pb-3 last:border-b-0 sm:flex-row sm:items-center sm:justify-between dark:border-[#1E2638]/60"
                    >
                      <div className="min-w-0">
                        <div className="text-sm font-medium text-slate-800 dark:text-slate-200">
                          {param.title}
                        </div>
                        {param.minval !== undefined && param.maxval !== undefined && (
                          <div className="font-mono text-[11px] text-slate-500 dark:text-slate-400">
                            Range {param.minval} – {param.maxval}
                          </div>
                        )}
                      </div>

                      <div className="flex items-center gap-3">
                        {param.minval !== undefined && param.maxval !== undefined && (
                          <input
                            type="range"
                            min={param.minval}
                            max={param.maxval}
                            step={param.step ?? (param.type === 'float' ? 0.05 : 1)}
                            value={numVal}
                            onChange={(e) => updateInput(param.varName, Number(e.target.value))}
                            className="w-28 accent-[#E5A93B]"
                          />
                        )}
                        <input
                          type="number"
                          min={param.minval}
                          max={param.maxval}
                          step={param.step ?? (param.type === 'float' ? 0.05 : 1)}
                          value={numVal}
                          onChange={(e) => {
                            const v = Number(e.target.value);
                            if (Number.isFinite(v)) updateInput(param.varName, v);
                          }}
                          className="h-9 w-24 rounded-md border border-slate-300 bg-white px-2.5 text-right font-mono text-sm tabular-nums text-slate-900 focus:border-[#E5A93B] focus:outline-none dark:border-[#2A354D] dark:bg-[#0B0E14] dark:text-slate-100"
                        />
                      </div>
                    </div>
                  );
                })}
              </div>
            )
          ) : tab === 'tpsl' ? (
            <div className="space-y-4">
              {/* Show TP/SL Master Toggle for this indicator */}
              <label className="flex min-h-[44px] cursor-pointer items-center justify-between gap-3 rounded-lg border border-slate-200 bg-slate-50 px-3.5 py-2.5 dark:border-[#243047] dark:bg-[#0E131D]">
                <div>
                  <div className="text-sm font-semibold text-slate-900 dark:text-slate-100">
                    Hiển thị vùng Entry / TP / SL trên biểu đồ
                  </div>
                  <div className="text-xs text-slate-500 dark:text-slate-400">
                    Bật hoặc tắt riêng vùng TP/SL và nhãn giá trục phải của chỉ báo này
                  </div>
                </div>
                <input
                  type="checkbox"
                  checked={showTpSl}
                  onChange={(e) => onChange({ ...settings, showTpSl: e.target.checked })}
                  className="h-5 w-5 rounded accent-[#E5A93B]"
                />
              </label>

              {/* Mode Selector */}
              <div>
                <div className="mb-2 text-xs font-semibold tracking-wide text-slate-500 uppercase dark:text-slate-400">
                  Phương pháp tính TP / SL &amp; R:R
                </div>
                <div className="grid grid-cols-3 gap-2">
                  {TPSL_MODE_OPTIONS.map((opt) => (
                    <button
                      key={opt.id}
                      type="button"
                      onClick={() => updateTpSl({ mode: opt.id })}
                      className={`rounded-lg border px-2.5 py-2 text-center text-xs font-semibold transition-colors ${
                        tpSl.mode === opt.id
                          ? 'border-[#E5A93B] bg-[#E5A93B]/15 text-[#9C680E] dark:text-[#E5A93B]'
                          : 'border-slate-200 bg-white text-slate-600 hover:bg-slate-50 dark:border-[#243047] dark:bg-[#0B0E14] dark:text-slate-300 dark:hover:bg-[#161C2C]'
                      }`}
                    >
                      {opt.label}
                    </button>
                  ))}
                </div>
                <p className="mt-2 text-xs leading-relaxed text-slate-600 dark:text-slate-400">
                  {TPSL_MODE_OPTIONS.find((m) => m.id === tpSl.mode)?.desc}
                </p>
              </div>

              {tpSl.mode === 'adaptive_mtf' && (
                <div className="rounded-lg border border-amber-500/25 bg-amber-500/5 px-3.5 py-2.5 text-[11px] leading-relaxed text-slate-700 dark:text-slate-300">
                  <div className="mb-1 font-semibold text-[#B87D14] dark:text-[#E5A93B]">
                    Quy luật 4 bối cảnh R:R tự thích ứng (100% Nhân quả)
                  </div>
                  <div>• <b>Thuận HTF + Dòng tiền mạnh</b>: Mở rộng TP tới thanh khoản ngoại biên (1.8R–4.5R+).</div>
                  <div>• <b>Cấu trúc tiêu chuẩn</b>: Chốt trước Swing/MSNR/PDH-PDL tiếp theo (1.2R–2.6R).</div>
                  <div>• <b>Sideway (KER thấp) / Ngược HTF gặp tường cản</b>: Chặn trước tường HTF1/EQ50, cho phép R:R phòng thủ (min 1:{minAllowedRR}) nhưng không bao giờ scalping dưới {tpSl.minTpAtr.toFixed(2)}×ATR.</div>
                </div>
              )}

              {tpSl.mode === 'fixed_rr' ? (
                <div className="space-y-3.5 border-t border-slate-200 pt-3.5 dark:border-[#1E2638]">
                  <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
                    <div>
                      <div className="text-sm font-medium text-slate-800 dark:text-slate-200">
                        Khoảng cách SL cố định (× ATR)
                      </div>
                      <div className="font-mono text-[11px] text-slate-500 dark:text-slate-400">
                        Range 0.5 – 5.0 ATR
                      </div>
                    </div>
                    <div className="flex items-center gap-3">
                      <input
                        type="range"
                        min={0.5}
                        max={5.0}
                        step={0.1}
                        value={tpSl.fixedAtrStopMult}
                        onChange={(e) => updateTpSl({ fixedAtrStopMult: Number(e.target.value) })}
                        className="w-28 accent-[#E5A93B]"
                      />
                      <input
                        type="number"
                        min={0.5}
                        max={5.0}
                        step={0.1}
                        value={tpSl.fixedAtrStopMult}
                        onChange={(e) => updateTpSl({ fixedAtrStopMult: Number(e.target.value) })}
                        className="h-9 w-24 rounded-md border border-slate-300 bg-white px-2.5 text-right font-mono text-sm tabular-nums text-slate-900 dark:border-[#2A354D] dark:bg-[#0B0E14] dark:text-slate-100"
                      />
                    </div>
                  </div>

                  <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
                    <div>
                      <div className="text-sm font-medium text-slate-800 dark:text-slate-200">
                        Tỉ lệ R:R mục tiêu (1 : R)
                      </div>
                      <div className="font-mono text-[11px] text-slate-500 dark:text-slate-400">
                        Range 0.67 – 8.0
                      </div>
                    </div>
                    <div className="flex items-center gap-3">
                      <input
                        type="range"
                        min={0.67}
                        max={8.0}
                        step={0.1}
                        value={tpSl.fixedRiskReward}
                        onChange={(e) => updateTpSl({ fixedRiskReward: Number(e.target.value) })}
                        className="w-28 accent-[#E5A93B]"
                      />
                      <input
                        type="number"
                        min={0.67}
                        max={8.0}
                        step={0.1}
                        value={tpSl.fixedRiskReward}
                        onChange={(e) => updateTpSl({ fixedRiskReward: Number(e.target.value) })}
                        className="h-9 w-24 rounded-md border border-slate-300 bg-white px-2.5 text-right font-mono text-sm tabular-nums text-slate-900 dark:border-[#2A354D] dark:bg-[#0B0E14] dark:text-slate-100"
                      />
                    </div>
                  </div>
                </div>
              ) : (
                <div className="space-y-3.5 border-t border-slate-200 pt-3.5 dark:border-[#1E2638]">
                  {/* Defensive R:R toggle */}
                  <label className="flex min-h-[42px] cursor-pointer items-center justify-between gap-4">
                    <div>
                      <div className="text-sm font-medium text-slate-800 dark:text-slate-200">
                        Cho phép R:R Phòng Thủ Linh Hoạt
                      </div>
                      <div className="text-[11px] text-slate-500 dark:text-slate-400">
                        Cho phép SL xa hơn TP (đến giới hạn SL/TP) khi ngược HTF hoặc đi ngang biên độ
                      </div>
                    </div>
                    <input
                      type="checkbox"
                      checked={tpSl.allowDefensiveRR}
                      onChange={(e) => updateTpSl({ allowDefensiveRR: e.target.checked })}
                      className="h-5 w-5 rounded accent-[#E5A93B]"
                    />
                  </label>

                  {/* Max SL / TP Ratio */}
                  <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
                    <div>
                      <div className="text-sm font-medium text-slate-800 dark:text-slate-200">
                        Trần tỉ lệ SL / TP tối đa
                      </div>
                      <div className="font-mono text-[11px] text-slate-500 dark:text-slate-400">
                        Tối đa 1.50 (Min R:R = 1:{minAllowedRR})
                      </div>
                    </div>
                    <div className="flex items-center gap-3">
                      <input
                        type="range"
                        min={0.6}
                        max={1.5}
                        step={0.05}
                        disabled={!tpSl.allowDefensiveRR}
                        value={tpSl.maxSlToTpRatio}
                        onChange={(e) => updateTpSl({ maxSlToTpRatio: Number(e.target.value) })}
                        className="w-28 accent-[#E5A93B] disabled:opacity-40"
                      />
                      <input
                        type="number"
                        min={0.6}
                        max={1.5}
                        step={0.05}
                        disabled={!tpSl.allowDefensiveRR}
                        value={tpSl.maxSlToTpRatio}
                        onChange={(e) => updateTpSl({ maxSlToTpRatio: Number(e.target.value) })}
                        className="h-9 w-24 rounded-md border border-slate-300 bg-white px-2.5 text-right font-mono text-sm tabular-nums text-slate-900 disabled:opacity-40 dark:border-[#2A354D] dark:bg-[#0B0E14] dark:text-slate-100"
                      />
                    </div>
                  </div>

                  {/* Min TP ATR (Anti micro-scalping) */}
                  <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
                    <div>
                      <div className="text-sm font-medium text-slate-800 dark:text-slate-200">
                        Sàn TP tối thiểu (× ATR · Chống scalp quá ngắn)
                      </div>
                      <div className="font-mono text-[11px] text-slate-500 dark:text-slate-400">
                        Range 0.6 – 4.0 ATR
                      </div>
                    </div>
                    <div className="flex items-center gap-3">
                      <input
                        type="range"
                        min={0.6}
                        max={4.0}
                        step={0.05}
                        value={tpSl.minTpAtr}
                        onChange={(e) => updateTpSl({ minTpAtr: Number(e.target.value) })}
                        className="w-28 accent-[#E5A93B]"
                      />
                      <input
                        type="number"
                        min={0.6}
                        max={4.0}
                        step={0.05}
                        value={tpSl.minTpAtr}
                        onChange={(e) => updateTpSl({ minTpAtr: Number(e.target.value) })}
                        className="h-9 w-24 rounded-md border border-slate-300 bg-white px-2.5 text-right font-mono text-sm tabular-nums text-slate-900 dark:border-[#2A354D] dark:bg-[#0B0E14] dark:text-slate-100"
                      />
                    </div>
                  </div>

                  {/* Max TP ATR */}
                  <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
                    <div>
                      <div className="text-sm font-medium text-slate-800 dark:text-slate-200">
                        Trần TP tối đa (× ATR)
                      </div>
                      <div className="font-mono text-[11px] text-slate-500 dark:text-slate-400">
                        Range 2.0 – 12.0 ATR
                      </div>
                    </div>
                    <div className="flex items-center gap-3">
                      <input
                        type="range"
                        min={2.0}
                        max={12.0}
                        step={0.25}
                        value={tpSl.maxTpAtr}
                        onChange={(e) => updateTpSl({ maxTpAtr: Number(e.target.value) })}
                        className="w-28 accent-[#E5A93B]"
                      />
                      <input
                        type="number"
                        min={2.0}
                        max={12.0}
                        step={0.25}
                        value={tpSl.maxTpAtr}
                        onChange={(e) => updateTpSl({ maxTpAtr: Number(e.target.value) })}
                        className="h-9 w-24 rounded-md border border-slate-300 bg-white px-2.5 text-right font-mono text-sm tabular-nums text-slate-900 dark:border-[#2A354D] dark:bg-[#0B0E14] dark:text-slate-100"
                      />
                    </div>
                  </div>

                  {/* SL Buffer ATR */}
                  <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
                    <div>
                      <div className="text-sm font-medium text-slate-800 dark:text-slate-200">
                        Đệm SL chống quét râu &amp; spread (× ATR)
                      </div>
                      <div className="font-mono text-[11px] text-slate-500 dark:text-slate-400">
                        Range 0.05 – 1.0 ATR
                      </div>
                    </div>
                    <div className="flex items-center gap-3">
                      <input
                        type="range"
                        min={0.05}
                        max={1.0}
                        step={0.05}
                        value={tpSl.slBufferAtr}
                        onChange={(e) => updateTpSl({ slBufferAtr: Number(e.target.value) })}
                        className="w-28 accent-[#E5A93B]"
                      />
                      <input
                        type="number"
                        min={0.05}
                        max={1.0}
                        step={0.05}
                        value={tpSl.slBufferAtr}
                        onChange={(e) => updateTpSl({ slBufferAtr: Number(e.target.value) })}
                        className="h-9 w-24 rounded-md border border-slate-300 bg-white px-2.5 text-right font-mono text-sm tabular-nums text-slate-900 dark:border-[#2A354D] dark:bg-[#0B0E14] dark:text-slate-100"
                      />
                    </div>
                  </div>

                  {/* Min / Max SL ATR */}
                  <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                    <div className="rounded-lg border border-slate-200 p-2.5 dark:border-[#1E2638]">
                      <div className="text-xs font-medium text-slate-700 dark:text-slate-300">
                        Min SL (× ATR)
                      </div>
                      <div className="mt-1.5 flex items-center gap-2">
                        <input
                          type="range"
                          min={0.5}
                          max={3.0}
                          step={0.05}
                          value={tpSl.minSlAtr}
                          onChange={(e) => updateTpSl({ minSlAtr: Number(e.target.value) })}
                          className="flex-1 accent-[#E5A93B]"
                        />
                        <input
                          type="number"
                          min={0.5}
                          max={3.0}
                          step={0.05}
                          value={tpSl.minSlAtr}
                          onChange={(e) => updateTpSl({ minSlAtr: Number(e.target.value) })}
                          className="h-8 w-16 rounded border border-slate-300 bg-white px-1.5 text-right font-mono text-xs dark:border-[#2A354D] dark:bg-[#0B0E14] dark:text-slate-100"
                        />
                      </div>
                    </div>

                    <div className="rounded-lg border border-slate-200 p-2.5 dark:border-[#1E2638]">
                      <div className="text-xs font-medium text-slate-700 dark:text-slate-300">
                        Max SL (× ATR)
                      </div>
                      <div className="mt-1.5 flex items-center gap-2">
                        <input
                          type="range"
                          min={1.2}
                          max={6.0}
                          step={0.05}
                          value={tpSl.maxSlAtr}
                          onChange={(e) => updateTpSl({ maxSlAtr: Number(e.target.value) })}
                          className="flex-1 accent-[#E5A93B]"
                        />
                        <input
                          type="number"
                          min={1.2}
                          max={6.0}
                          step={0.05}
                          value={tpSl.maxSlAtr}
                          onChange={(e) => updateTpSl({ maxSlAtr: Number(e.target.value) })}
                          className="h-8 w-16 rounded border border-slate-300 bg-white px-1.5 text-right font-mono text-xs dark:border-[#2A354D] dark:bg-[#0B0E14] dark:text-slate-100"
                        />
                      </div>
                    </div>
                  </div>

                  {/* TP Front-Run Cushion */}
                  <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
                    <div>
                      <div className="text-sm font-medium text-slate-800 dark:text-slate-200">
                        Đệm TP chặn trước cản Front-Run (× ATR)
                      </div>
                      <div className="font-mono text-[11px] text-slate-500 dark:text-slate-400">
                        Range 0.0 – 0.6 ATR
                      </div>
                    </div>
                    <div className="flex items-center gap-3">
                      <input
                        type="range"
                        min={0.0}
                        max={0.6}
                        step={0.02}
                        value={tpSl.tpFrontRunAtr}
                        onChange={(e) => updateTpSl({ tpFrontRunAtr: Number(e.target.value) })}
                        className="w-28 accent-[#E5A93B]"
                      />
                      <input
                        type="number"
                        min={0.0}
                        max={0.6}
                        step={0.02}
                        value={tpSl.tpFrontRunAtr}
                        onChange={(e) => updateTpSl({ tpFrontRunAtr: Number(e.target.value) })}
                        className="h-9 w-24 rounded-md border border-slate-300 bg-white px-2.5 text-right font-mono text-sm tabular-nums text-slate-900 dark:border-[#2A354D] dark:bg-[#0B0E14] dark:text-slate-100"
                      />
                    </div>
                  </div>
                </div>
              )}
            </div>
          ) : (
            <div className="space-y-4">
              {/* Master Visibility, Signal Markers, Signal Labels & TP/SL Toggles */}
              <div className="space-y-2 border-b border-slate-200 pb-4 dark:border-[#1E2638]">
                <label className="flex min-h-[42px] cursor-pointer items-center justify-between gap-3">
                  <div>
                    <div className="text-sm font-medium text-slate-900 dark:text-slate-100">
                      Show Indicator on Chart
                    </div>
                    <div className="text-xs text-slate-500 dark:text-slate-400">
                      Toggle all plots, signals, and TP/SL zones for this indicator
                    </div>
                  </div>
                  <input
                    type="checkbox"
                    checked={settings.visible}
                    onChange={(e) => onChange({ ...settings, visible: e.target.checked })}
                    className="h-5 w-5 rounded accent-[#E5A93B]"
                  />
                </label>

                <label className="flex min-h-[42px] cursor-pointer items-center justify-between gap-3">
                  <div>
                    <div className="text-sm font-medium text-slate-900 dark:text-slate-100">
                      Plotted Lines &amp; Zones
                    </div>
                    <div className="text-xs text-slate-500 dark:text-slate-400">
                      {indicator.overlay
                        ? 'Show EMA / FVG / channel lines on the main chart'
                        : 'Open lower oscillator pane with indicator curves'}
                    </div>
                  </div>
                  <input
                    type="checkbox"
                    checked={settings.showPlots}
                    onChange={(e) => onChange({ ...settings, showPlots: e.target.checked })}
                    className="h-5 w-5 rounded accent-[#E5A93B]"
                  />
                </label>

                <label className="flex min-h-[42px] cursor-pointer items-center justify-between gap-3">
                  <div>
                    <div className="text-sm font-medium text-slate-900 dark:text-slate-100">
                      Buy / Sell Signal Arrows
                    </div>
                    <div className="text-xs text-slate-500 dark:text-slate-400">
                      Display entry signal arrows directly on candles
                    </div>
                  </div>
                  <input
                    type="checkbox"
                    checked={settings.showSignals}
                    onChange={(e) => onChange({ ...settings, showSignals: e.target.checked })}
                    className="h-5 w-5 rounded accent-[#E5A93B]"
                  />
                </label>

                <label className="flex min-h-[42px] cursor-pointer items-center justify-between gap-3">
                  <div>
                    <div className="text-sm font-medium text-slate-900 dark:text-slate-100">
                      Signal Text Labels
                    </div>
                    <div className="text-xs text-slate-500 dark:text-slate-400">
                      Bật để hiện nhãn tên tín hiệu; tắt để chỉ hiển thị mũi tên ↑ / ↓ sạch
                    </div>
                  </div>
                  <input
                    type="checkbox"
                    checked={showSignalLabels}
                    onChange={(e) =>
                      onChange({ ...settings, showSignalLabels: e.target.checked })
                    }
                    className="h-5 w-5 rounded accent-[#E5A93B]"
                  />
                </label>

                <label className="flex min-h-[42px] cursor-pointer items-center justify-between gap-3">
                  <div>
                    <div className="text-sm font-medium text-slate-900 dark:text-slate-100">
                      Signal Certainty (%)
                    </div>
                    <div className="text-xs text-slate-500 dark:text-slate-400">
                      Bật/tắt hiển thị tỉ lệ % chắc chắn trên mũi tên tín hiệu và thẻ Entry
                    </div>
                  </div>
                  <input
                    type="checkbox"
                    checked={showConfidence}
                    onChange={(e) =>
                      onChange({ ...settings, showConfidence: e.target.checked })
                    }
                    className="h-5 w-5 rounded accent-[#E5A93B]"
                  />
                </label>

                <label className="flex min-h-[42px] cursor-pointer items-center justify-between gap-3">
                  <div>
                    <div className="text-sm font-medium text-slate-900 dark:text-slate-100">
                      Entry / TP / SL Position Zones
                    </div>
                    <div className="text-xs text-slate-500 dark:text-slate-400">
                      Bật/tắt hiển thị hộp TP/SL và nhãn giá Entry-TP-SL trên biểu đồ
                    </div>
                  </div>
                  <input
                    type="checkbox"
                    checked={showTpSl}
                    onChange={(e) => onChange({ ...settings, showTpSl: e.target.checked })}
                    className="h-5 w-5 rounded accent-[#E5A93B]"
                  />
                </label>
              </div>

              {/* Per-Plot Series Styling */}
              {plotDefs.map((pl) => {
                const st = settings.plotStyles[pl.title] || {
                  visible: true,
                  color: pl.defaultColor,
                  linewidth: pl.defaultLinewidth,
                };
                return (
                  <div
                    key={pl.title}
                    className="flex flex-col gap-2.5 border-b border-slate-100 pb-3.5 last:border-b-0 dark:border-[#1E2638]/70"
                  >
                    <div className="flex items-center justify-between gap-3">
                      <label className="flex min-h-[40px] cursor-pointer items-center gap-2.5">
                        <input
                          type="checkbox"
                          checked={st.visible}
                          onChange={(e) => updatePlotStyle(pl.title, { visible: e.target.checked })}
                          className="h-4 w-4 rounded accent-[#E5A93B]"
                        />
                        <span className="text-sm font-medium text-slate-800 dark:text-slate-200">
                          {pl.title}
                        </span>
                      </label>

                      {/* Line Thickness Selector */}
                      <div className="flex items-center gap-1 rounded-md bg-slate-100 p-0.5 dark:bg-[#0B0E14]">
                        {[1, 2, 3, 4].map((w) => (
                          <button
                            key={w}
                            type="button"
                            onClick={() => updatePlotStyle(pl.title, { linewidth: w })}
                            className={`h-8 w-8 rounded font-mono text-xs font-medium transition-colors ${
                              st.linewidth === w
                                ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-[#E5A93B]'
                                : 'text-slate-500 hover:text-slate-900 dark:text-slate-400'
                            }`}
                          >
                            {w}px
                          </button>
                        ))}
                      </div>
                    </div>

                    {/* Color Swatch Picker */}
                    <div className="flex flex-wrap items-center gap-2 pl-6">
                      {COLOR_SWATCHES.map((hex) => (
                        <button
                          key={hex}
                          type="button"
                          onClick={() => updatePlotStyle(pl.title, { color: hex })}
                          aria-label={`Set ${pl.title} color to ${hex}`}
                          className={`h-6 w-6 rounded-full border-2 transition-transform ${
                            st.color.toLowerCase() === hex.toLowerCase()
                              ? 'scale-110 border-slate-900 dark:border-white'
                              : 'border-transparent hover:scale-105'
                          }`}
                          style={{ backgroundColor: hex }}
                        />
                      ))}
                      <input
                        type="color"
                        value={st.color.startsWith('#') ? st.color : '#38BDF8'}
                        onChange={(e) => updatePlotStyle(pl.title, { color: e.target.value })}
                        aria-label={`Custom color for ${pl.title}`}
                        className="h-6 w-8 cursor-pointer rounded border border-slate-300 bg-transparent dark:border-[#2A354D]"
                      />
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </div>

        {/* Footer */}
        <div className="flex items-center justify-between border-t border-slate-200 px-5 py-3.5 dark:border-[#1E2638]">
          <button
            type="button"
            onClick={onResetDefaults}
            className="inline-flex min-h-[40px] items-center gap-1.5 rounded-md border border-slate-300 px-3.5 text-xs font-medium text-slate-700 hover:bg-slate-50 dark:border-[#2A354D] dark:text-slate-300 dark:hover:bg-[#1E2638]"
          >
            <RotateCcw className="h-3.5 w-3.5" />
            Defaults
          </button>
          <button
            type="button"
            onClick={onClose}
            className="min-h-[40px] rounded-md bg-[#E5A93B] px-5 text-xs font-semibold text-slate-950 hover:bg-[#d89b2d]"
          >
            Apply &amp; Close
          </button>
        </div>
      </div>
    </div>
  );
}
