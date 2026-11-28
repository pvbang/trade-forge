import type {
  ISeriesApi,
  ISeriesPrimitive,
  IPrimitivePaneRenderer,
  IPrimitivePaneView,
  PrimitivePaneViewZOrder,
  SeriesAttachedParameter,
  SeriesType,
  Time,
  UTCTimestamp,
} from 'lightweight-charts';
import type { SignalEvent } from '../types/trading';

export interface SignalZoneRenderConfig {
  signals: SignalEvent[];
  selectedSignalKey: string | null;
  decimals: number;
  isDark: boolean;
  enabled: boolean;
  showConfidence: boolean;
  confidenceVisibleByInd?: Record<string, boolean>;
  lastBarTime: number;
  barIntervalSec: number;
}

interface ComputedZoneRect {
  sig: SignalEvent;
  x1: number;
  x2: number;
  yEntry: number;
  yTp: number;
  ySl: number;
  isSelected: boolean;
  isLatest: boolean;
}

export function getSignalKey(sig: SignalEvent): string {
  return `${sig.indicatorId}:${sig.time}:${sig.side}`;
}

function formatPriceCompact(value: number, decimals: number): string {
  return value.toLocaleString('en-US', {
    minimumFractionDigits: decimals,
    maximumFractionDigits: decimals,
  });
}

function drawRoundedRect(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  r: number
) {
  const rad = Math.min(r, w / 2, h / 2);
  ctx.beginPath();
  ctx.moveTo(x + rad, y);
  ctx.lineTo(x + w - rad, y);
  ctx.quadraticCurveTo(x + w, y, x + w, y + rad);
  ctx.lineTo(x + w, y + h - rad);
  ctx.quadraticCurveTo(x + w, y + h, x + w - rad, y + h);
  ctx.lineTo(x + rad, y + h);
  ctx.quadraticCurveTo(x, y + h, x, y + h - rad);
  ctx.lineTo(x, y + rad);
  ctx.quadraticCurveTo(x, y, x + rad, y);
  ctx.closePath();
}

/**
 * TradingView-grade Lightweight Charts v5 Series Primitive that draws
 * crisp Entry / TP / SL Risk-Reward Position Zones for every signal directly
 * on the 60fps chart canvas (zero DOM drift, auto-scales on pan/zoom).
 */
export class SignalTradeZonesPrimitive implements ISeriesPrimitive<Time> {
  private _attached: SeriesAttachedParameter<Time, SeriesType> | null = null;
  private _config: SignalZoneRenderConfig = {
    signals: [],
    selectedSignalKey: null,
    decimals: 2,
    isDark: true,
    enabled: true,
    showConfidence: true,
    lastBarTime: 0,
    barIntervalSec: 900,
  };
  private _computed: ComputedZoneRect[] = [];
  private _bgView: IPrimitivePaneView;
  private _fgView: IPrimitivePaneView;

  constructor() {
    this._bgView = {
      zOrder: (): PrimitivePaneViewZOrder => 'bottom',
      renderer: (): IPrimitivePaneRenderer => ({
        draw: (target) => {
          if (!this._config.enabled || this._computed.length === 0) return;
          target.useMediaCoordinateSpace(({ context: ctx, mediaSize }) => {
            this._drawZonesBackground(ctx, mediaSize.width, mediaSize.height);
          });
        },
      }),
    };

    this._fgView = {
      zOrder: (): PrimitivePaneViewZOrder => 'top',
      renderer: (): IPrimitivePaneRenderer => ({
        draw: (target) => {
          if (!this._config.enabled || this._computed.length === 0) return;
          target.useMediaCoordinateSpace(({ context: ctx, mediaSize }) => {
            this._drawZonesForeground(ctx, mediaSize.width, mediaSize.height);
          });
        },
      }),
    };
  }

  public attached(param: SeriesAttachedParameter<Time, SeriesType>): void {
    this._attached = param;
    this.updateAllViews();
  }

  public detached(): void {
    this._attached = null;
    this._computed = [];
  }

  public setConfig(config: SignalZoneRenderConfig): void {
    this._config = config;
    this.updateAllViews();
    this._attached?.requestUpdate();
  }

  public updateAllViews(): void {
    this._computed = [];
    if (!this._attached || !this._config.enabled || this._config.signals.length === 0) {
      return;
    }

    const { chart, series } = this._attached;
    const timeScale = chart.timeScale();
    const { signals, selectedSignalKey, lastBarTime, barIntervalSec } = this._config;
    const latestKey =
      signals.length > 0 ? getSignalKey(signals[signals.length - 1]) : null;

    // Viewport-aware culling across ALL historical signals (zero 32-signal cutoff!)
    const visRange = timeScale.getVisibleRange();
    const padSec = Math.max(barIntervalSec * 24, 3600);
    const visFrom =
      visRange && typeof visRange.from === 'number' ? Number(visRange.from) - padSec : -Infinity;
    const visTo =
      visRange && typeof visRange.to === 'number' ? Number(visRange.to) + padSec : Infinity;

    const inView: SignalEvent[] = [];
    for (let i = 0; i < signals.length; i++) {
      const sig = signals[i];
      const endTime = sig.resolvedTime ?? lastBarTime;
      if (endTime < visFrom) continue;
      if (sig.time > visTo) break; // signals are sorted ascending by time
      inView.push(sig);
    }

    // If zoomed way out showing hundreds of signals at once, keep up to 140 evenly + always include selected/latest
    let renderList = inView;
    if (inView.length > 140) {
      const stride = inView.length / 138;
      const picked = new Set<SignalEvent>();
      for (let i = 0; i < 138; i++) {
        picked.add(inView[Math.min(inView.length - 1, Math.floor(i * stride))]);
      }
      for (const s of inView) {
        const k = getSignalKey(s);
        if (k === selectedSignalKey || k === latestKey) picked.add(s);
      }
      renderList = Array.from(picked).sort((a, b) => a.time - b.time);
    }

    const barSpacing = timeScale.options().barSpacing || 8;

    for (const sig of renderList) {
      if (
        sig.entryPrice === undefined ||
        sig.stopLoss === undefined ||
        sig.takeProfit === undefined
      ) {
        continue;
      }

      const x1Raw = timeScale.timeToCoordinate(sig.time as UTCTimestamp);
      const endTime = sig.resolvedTime ?? lastBarTime;
      const x2Raw = timeScale.timeToCoordinate(endTime as UTCTimestamp);

      let x1 = x1Raw ?? 0;
      let x2 = x2Raw ?? 0;

      if (x1Raw === null && x2Raw === null) {
        // Trade spans across the entire visible viewport (started before visFrom, ends after visTo)
        if (sig.time <= visFrom && endTime >= visTo) {
          const paneW = chart.paneSize().width || 1200;
          x1 = -10;
          x2 = paneW + 10;
        } else {
          continue;
        }
      } else if (x1Raw !== null && x2Raw === null) {
        const spanBars = Math.max(6, (sig.resolvedBarIndex ?? sig.barIndex + 10) - sig.barIndex);
        x2 = x1Raw + spanBars * barSpacing;
      } else if (x1Raw === null && x2Raw !== null) {
        const spanBars = Math.max(6, (sig.resolvedBarIndex ?? sig.barIndex + 10) - sig.barIndex);
        x1 = x2Raw - spanBars * barSpacing;
      }

      // Active signals extend neatly a few bars past the rightmost candle
      if (sig.status === 'ACTIVE') {
        x2 = Math.max(x2 + barSpacing * 4.5, x1 + barSpacing * 8);
      } else {
        // Ensure even fast 1-2 bar resolutions remain cleanly legible
        x2 = Math.max(x2, x1 + Math.max(barSpacing * 4, 24));
      }

      const yEntry = (series as ISeriesApi<SeriesType>).priceToCoordinate(sig.entryPrice);
      const yTp = (series as ISeriesApi<SeriesType>).priceToCoordinate(sig.takeProfit);
      const ySl = (series as ISeriesApi<SeriesType>).priceToCoordinate(sig.stopLoss);

      if (yEntry === null || yTp === null || ySl === null) continue;

      const key = getSignalKey(sig);
      this._computed.push({
        sig,
        x1,
        x2,
        yEntry,
        yTp,
        ySl,
        isSelected: selectedSignalKey === key,
        isLatest: latestKey === key,
      });
    }
  }

  public paneViews(): readonly IPrimitivePaneView[] {
    return [this._bgView, this._fgView];
  }

  private _drawZonesBackground(
    ctx: CanvasRenderingContext2D,
    width: number,
    height: number
  ): void {
    const isDark = this._config.isDark;

    ctx.save();
    for (const z of this._computed) {
      if (z.x2 < -10 || z.x1 > width + 10) continue;
      const drawX1 = Math.max(0, z.x1);
      const drawX2 = Math.min(width, z.x2);
      const boxW = drawX2 - drawX1;
      if (boxW <= 1) continue;

      const emphasized = z.isSelected || z.sig.status === 'ACTIVE' || z.isLatest;
      const tpAlpha = emphasized ? (isDark ? 0.16 : 0.14) : isDark ? 0.085 : 0.075;
      const slAlpha = emphasized ? (isDark ? 0.16 : 0.14) : isDark ? 0.085 : 0.075;

      // Profit zone box (Entry <-> TP)
      const tpTop = Math.max(0, Math.min(z.yEntry, z.yTp));
      const tpBot = Math.min(height, Math.max(z.yEntry, z.yTp));
      if (tpBot > tpTop) {
        ctx.fillStyle = `rgba(16, 185, 129, ${tpAlpha})`;
        ctx.fillRect(drawX1, tpTop, boxW, tpBot - tpTop);
      }

      // Risk zone box (Entry <-> SL)
      const slTop = Math.max(0, Math.min(z.yEntry, z.ySl));
      const slBot = Math.min(height, Math.max(z.yEntry, z.ySl));
      if (slBot > slTop) {
        ctx.fillStyle = `rgba(239, 68, 68, ${slAlpha})`;
        ctx.fillRect(drawX1, slTop, boxW, slBot - slTop);
      }
    }
    ctx.restore();
  }

  private _drawZonesForeground(
    ctx: CanvasRenderingContext2D,
    width: number,
    height: number
  ): void {
    const { decimals, isDark } = this._config;

    ctx.save();
    ctx.font = '600 10px "JetBrains Mono", monospace';
    ctx.textBaseline = 'middle';

    for (const z of this._computed) {
      if (z.x2 < -10 || z.x1 > width + 10) continue;
      const drawX1 = Math.max(0, z.x1);
      const drawX2 = Math.min(width, z.x2);
      const boxW = drawX2 - drawX1;
      if (boxW <= 2) continue;

      const emphasized = z.isSelected || z.sig.status === 'ACTIVE' || z.isLatest;
      const lineW = emphasized ? 1.5 : 1;
      const lineOpacity = emphasized ? 0.95 : 0.62;

      // 1. TP horizontal level line (Emerald)
      if (z.yTp >= -4 && z.yTp <= height + 4) {
        ctx.strokeStyle = `rgba(16, 185, 129, ${lineOpacity})`;
        ctx.lineWidth = lineW;
        ctx.setLineDash(z.sig.status === 'TP' ? [] : [4, 3]);
        ctx.beginPath();
        ctx.moveTo(drawX1, z.yTp);
        ctx.lineTo(drawX2, z.yTp);
        ctx.stroke();
      }

      // 2. SL horizontal level line (Crimson)
      if (z.ySl >= -4 && z.ySl <= height + 4) {
        ctx.strokeStyle = `rgba(239, 68, 68, ${lineOpacity})`;
        ctx.lineWidth = lineW;
        ctx.setLineDash(z.sig.status === 'SL' ? [] : [4, 3]);
        ctx.beginPath();
        ctx.moveTo(drawX1, z.ySl);
        ctx.lineTo(drawX2, z.ySl);
        ctx.stroke();
      }

      // 3. Entry horizontal spine line (Gold) + Anchor dot on signal candle
      if (z.yEntry >= -4 && z.yEntry <= height + 4) {
        ctx.setLineDash([]);
        ctx.strokeStyle = emphasized
          ? '#E5A93B'
          : isDark
            ? 'rgba(229, 169, 59, 0.72)'
            : 'rgba(184, 125, 20, 0.75)';
        ctx.lineWidth = emphasized ? 1.6 : 1.1;
        ctx.beginPath();
        ctx.moveTo(drawX1, z.yEntry);
        ctx.lineTo(drawX2, z.yEntry);
        ctx.stroke();

        // Anchor dot at exact signal bar entry
        if (z.x1 >= 0 && z.x1 <= width) {
          ctx.fillStyle = z.sig.side === 'LONG' ? '#10B981' : '#EF4444';
          ctx.beginPath();
          ctx.arc(z.x1, z.yEntry, emphasized ? 3.5 : 2.5, 0, Math.PI * 2);
          ctx.fill();
          ctx.strokeStyle = isDark ? '#0B0E14' : '#FFFFFF';
          ctx.lineWidth = 1.2;
          ctx.stroke();
        }
      }

      // 4. Crisp inline badges (TP / ENTRY / SL) — auto-hidden when zoomed out narrow
      const showLabels = emphasized ? boxW >= 44 : boxW >= 68;
      if (!showLabels) continue;

      const drawBadge = (
        text: string,
        y: number,
        bg: string,
        fg: string,
        border: string,
        alignInside: 'above' | 'below' | 'center'
      ) => {
        if (y < 8 || y > height - 8) return;
        const padX = 5;
        const h = 15;
        const tw = ctx.measureText(text).width;
        const w = tw + padX * 2;
        if (w > boxW + 26 && !emphasized) return;

        let bx = drawX2 - w - 3;
        if (bx < drawX1 + 2) bx = drawX1 + 2;
        if (bx + w > width - 4) bx = width - w - 4;

        let by = y - h / 2;
        if (alignInside === 'above') by = y - h - 2;
        else if (alignInside === 'below') by = y + 2;

        by = Math.max(2, Math.min(height - h - 2, by));

        ctx.setLineDash([]);
        drawRoundedRect(ctx, bx, by, w, h, 3);
        ctx.fillStyle = bg;
        ctx.fill();
        ctx.strokeStyle = border;
        ctx.lineWidth = 0.85;
        ctx.stroke();

        ctx.fillStyle = fg;
        ctx.fillText(text, bx + padX, by + h / 2 + 0.5);
      };

      const tpText =
        `TP ${formatPriceCompact(z.sig.takeProfit!, decimals)}` +
        (z.sig.status === 'TP' ? ' ✓' : '');
      const slText =
        `SL ${formatPriceCompact(z.sig.stopLoss!, decimals)}` +
        (z.sig.status === 'SL' ? ' ✕' : '');
      const rrStr =
        typeof z.sig.rrRatio === 'number' ? ` · 1:${z.sig.rrRatio.toFixed(1)}` : '';
      const allowConf =
        this._config.showConfidence &&
        this._config.confidenceVisibleByInd?.[z.sig.indicatorId] !== false &&
        typeof z.sig.confidencePct === 'number';
      const confStr = allowConf ? ` · ${z.sig.confidencePct}%` : '';
      const entryText = `E ${formatPriceCompact(z.sig.entryPrice!, decimals)}${rrStr}${confStr}`;

      const isLong = z.sig.side === 'LONG';
      const tpSpace = Math.abs(z.yEntry - z.yTp);
      const slSpace = Math.abs(z.yEntry - z.ySl);

      // TP badge
      if (tpSpace >= 16 || emphasized) {
        drawBadge(
          tpText,
          z.yTp,
          isDark ? 'rgba(6, 78, 59, 0.92)' : 'rgba(236, 253, 245, 0.96)',
          isDark ? '#6EE7B7' : '#047857',
          'rgba(16, 185, 129, 0.75)',
          isLong ? 'below' : 'above'
        );
      }

      // SL badge
      if (slSpace >= 16 || emphasized) {
        drawBadge(
          slText,
          z.ySl,
          isDark ? 'rgba(127, 29, 29, 0.92)' : 'rgba(254, 242, 242, 0.96)',
          isDark ? '#FCA5A5' : '#B91C1C',
          'rgba(239, 68, 68, 0.75)',
          isLong ? 'above' : 'below'
        );
      }

      // Entry + natural structural R:R badge (only when tall enough not to collide with TP/SL)
      if ((tpSpace >= 30 && slSpace >= 22) || emphasized) {
        drawBadge(
          entryText,
          z.yEntry,
          isDark ? 'rgba(20, 26, 40, 0.94)' : 'rgba(255, 251, 235, 0.97)',
          isDark ? '#F5C45E' : '#92400E',
          'rgba(229, 169, 59, 0.78)',
          'center'
        );
      }
    }

    ctx.restore();
  }
}
