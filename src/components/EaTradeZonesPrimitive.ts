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
import type { CandleBar, EaTrade } from '../types/trading';

export interface EaZoneRenderConfig {
  trades: EaTrade[];
  bars: CandleBar[];
  selectedTradeId: number | null;
  decimals: number;
  isDark: boolean;
  enabled: boolean;
}

interface ComputedTradeZone {
  trade: EaTrade;
  x1: number;
  x2: number;
  yEntry: number;
  ySl: number;
  yExit: number;
  isSelected: boolean;
}

/**
 * Binary-search the candle bar whose timestamp is the closest bar.time <= targetSec.
 * Ensures Lightweight Charts timeToCoordinate() ALWAYS resolves even when a tick fill
 * happened mid-bar (e.g. 14:07:22 on a 15m or 1h chart).
 */
export function snapTimeToBar(bars: CandleBar[], targetSec: number): number | null {
  const n = bars.length;
  if (n === 0) return null;
  if (targetSec < bars[0].time) return null;
  if (targetSec >= bars[n - 1].time) return bars[n - 1].time;

  let lo = 0;
  let hi = n - 1;
  while (lo <= hi) {
    const mid = (lo + hi) >> 1;
    const t = bars[mid].time;
    if (t === targetSec) return t;
    if (t < targetSec) lo = mid + 1;
    else hi = mid - 1;
  }
  return bars[Math.max(0, hi)].time;
}

function formatPrice(val: number, decimals: number): string {
  return val.toLocaleString('en-US', {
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
 * Lightweight Charts v5 Series Primitive rendering Quantum Neon EA trade executions
 * (Entry spine, Initial SL Risk Box, Realized Exit / Profit Box, optional TP target line,
 * and diagonal Entry->Exit path for the active/selected trade) at 60fps.
 */
export class EaTradeZonesPrimitive implements ISeriesPrimitive<Time> {
  private _attached: SeriesAttachedParameter<Time, SeriesType> | null = null;
  private _config: EaZoneRenderConfig = {
    trades: [],
    bars: [],
    selectedTradeId: null,
    decimals: 2,
    isDark: true,
    enabled: true,
  };
  private _computed: ComputedTradeZone[] = [];
  private _bgView: IPrimitivePaneView;
  private _fgView: IPrimitivePaneView;

  constructor() {
    this._bgView = {
      zOrder: (): PrimitivePaneViewZOrder => 'bottom',
      renderer: (): IPrimitivePaneRenderer => ({
        draw: (target) => {
          if (!this._config.enabled || this._computed.length === 0) return;
          target.useMediaCoordinateSpace(({ context: ctx, mediaSize }) => {
            this._drawBg(ctx, mediaSize.width, mediaSize.height);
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
            this._drawFg(ctx, mediaSize.width, mediaSize.height);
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

  public setConfig(config: EaZoneRenderConfig): void {
    this._config = config;
    this.updateAllViews();
    this._attached?.requestUpdate();
  }

  public updateAllViews(): void {
    this._computed = [];
    if (!this._attached || !this._config.enabled || this._config.trades.length === 0 || this._config.bars.length === 0) {
      return;
    }

    const { chart, series } = this._attached;
    const timeScale = chart.timeScale();
    const { trades, bars, selectedTradeId } = this._config;

    const firstBarTime = bars[0].time;
    const lastBarTime = bars[bars.length - 1].time;
    const visRange = timeScale.getVisibleRange();
    const visFrom = visRange && typeof visRange.from === 'number' ? Number(visRange.from) - 86400 : firstBarTime;
    const visTo = visRange && typeof visRange.to === 'number' ? Number(visRange.to) + 86400 : lastBarTime;

    const inView: EaTrade[] = [];
    for (let i = 0; i < trades.length; i++) {
      const tr = trades[i];
      if (tr.exitTime < Math.max(firstBarTime, visFrom)) continue;
      if (tr.entryTime > Math.min(lastBarTime, visTo)) continue;
      inView.push(tr);
    }

    let renderList = inView;
    if (inView.length > 120) {
      const stride = inView.length / 118;
      const picked = new Set<EaTrade>();
      for (let i = 0; i < 118; i++) {
        picked.add(inView[Math.min(inView.length - 1, Math.floor(i * stride))]);
      }
      if (selectedTradeId !== null) {
        const sel = inView.find((t) => t.id === selectedTradeId);
        if (sel) picked.add(sel);
      }
      renderList = Array.from(picked).sort((a, b) => a.entryTime - b.entryTime);
    }

    const barSpacing = timeScale.options().barSpacing || 8;
    const sApi = series as ISeriesApi<SeriesType>;

    for (const tr of renderList) {
      const snap1 = snapTimeToBar(bars, Math.max(tr.entryTime, firstBarTime));
      const snap2 = snapTimeToBar(bars, Math.min(tr.exitTime, lastBarTime));
      if (snap1 === null || snap2 === null) continue;

      const x1Raw = timeScale.timeToCoordinate(snap1 as UTCTimestamp);
      const x2Raw = timeScale.timeToCoordinate(snap2 as UTCTimestamp);
      if (x1Raw === null && x2Raw === null) continue;

      const x1 = x1Raw ?? (x2Raw! - Math.max(barSpacing * 4, 24));
      let x2 = x2Raw ?? (x1Raw! + Math.max(barSpacing * 4, 24));
      x2 = Math.max(x2, x1 + Math.max(barSpacing * 2.5, 16));

      const yEntry = sApi.priceToCoordinate(tr.entryPrice);
      const ySl = sApi.priceToCoordinate(tr.stopLoss);
      const yExit = sApi.priceToCoordinate(tr.exitPrice);
      if (yEntry === null || ySl === null || yExit === null) continue;

      this._computed.push({
        trade: tr,
        x1,
        x2,
        yEntry,
        ySl,
        yExit,
        isSelected: tr.id === selectedTradeId,
      });
    }
  }

  public paneViews(): readonly IPrimitivePaneView[] {
    return [this._bgView, this._fgView];
  }

  private _drawBg(ctx: CanvasRenderingContext2D, width: number, height: number): void {
    const isDark = this._config.isDark;
    ctx.save();
    for (const z of this._computed) {
      if (z.x2 < -10 || z.x1 > width + 10) continue;
      const dx1 = Math.max(0, z.x1);
      const dx2 = Math.min(width, z.x2);
      const bw = dx2 - dx1;
      if (bw <= 1) continue;

      const emp = z.isSelected;
      const isWin = z.trade.rMultiple > 0;

      // Initial Risk Zone (Entry <-> Initial SL)
      const slTop = Math.max(0, Math.min(z.yEntry, z.ySl));
      const slBot = Math.min(height, Math.max(z.yEntry, z.ySl));
      if (slBot > slTop) {
        const a = emp ? (isDark ? 0.19 : 0.15) : isDark ? 0.08 : 0.07;
        ctx.fillStyle = `rgba(244, 63, 94, ${a})`;
        ctx.fillRect(dx1, slTop, bw, slBot - slTop);
      }

      // Realized PnL / Reward Zone (Entry <-> Exit)
      const exTop = Math.max(0, Math.min(z.yEntry, z.yExit));
      const exBot = Math.min(height, Math.max(z.yEntry, z.yExit));
      if (exBot > exTop && isWin) {
        const a = emp ? (isDark ? 0.22 : 0.18) : isDark ? 0.095 : 0.08;
        ctx.fillStyle = `rgba(16, 185, 129, ${a})`;
        ctx.fillRect(dx1, exTop, bw, exBot - exTop);
      }
    }
    ctx.restore();
  }

  private _drawFg(ctx: CanvasRenderingContext2D, width: number, height: number): void {
    const { decimals, isDark } = this._config;
    ctx.save();
    ctx.font = '600 10px "JetBrains Mono", monospace';
    ctx.textBaseline = 'middle';

    // Draw non-selected first, then selected on top
    const ordered = this._computed.slice().sort((a, b) => Number(a.isSelected) - Number(b.isSelected));

    for (const z of ordered) {
      if (z.x2 < -10 || z.x1 > width + 10) continue;
      const dx1 = Math.max(0, z.x1);
      const dx2 = Math.min(width, z.x2);
      const bw = dx2 - dx1;
      if (bw <= 1) continue;

      const emp = z.isSelected;
      const isWin = z.trade.rMultiple > 0;
      const lineOp = emp ? 0.96 : 0.55;

      // 1. Initial SL line (Crimson dashed)
      if (z.ySl >= -4 && z.ySl <= height + 4) {
        ctx.strokeStyle = `rgba(244, 63, 94, ${lineOp})`;
        ctx.lineWidth = emp ? 1.5 : 0.95;
        ctx.setLineDash([4, 3]);
        ctx.beginPath();
        ctx.moveTo(dx1, z.ySl);
        ctx.lineTo(dx2, z.ySl);
        ctx.stroke();
      }

      // 2. Exit Price line (Emerald if win, Rose if loss)
      if (z.yExit >= -4 && z.yExit <= height + 4) {
        ctx.strokeStyle = isWin
          ? `rgba(16, 185, 129, ${lineOp})`
          : `rgba(244, 63, 94, ${lineOp})`;
        ctx.lineWidth = emp ? 1.8 : 1.0;
        ctx.setLineDash([]);
        ctx.beginPath();
        ctx.moveTo(dx1, z.yExit);
        ctx.lineTo(dx2, z.yExit);
        ctx.stroke();
      }

      // 3. Entry spine (Sovereign Gold) + anchor dot
      if (z.yEntry >= -4 && z.yEntry <= height + 4) {
        ctx.setLineDash([]);
        ctx.strokeStyle = emp
          ? '#D9A441'
          : isDark
            ? 'rgba(217, 164, 65, 0.65)'
            : 'rgba(166, 117, 24, 0.68)';
        ctx.lineWidth = emp ? 1.7 : 1.0;
        ctx.beginPath();
        ctx.moveTo(dx1, z.yEntry);
        ctx.lineTo(dx2, z.yEntry);
        ctx.stroke();

        if (z.x1 >= 0 && z.x1 <= width) {
          ctx.fillStyle = z.trade.side === 'LONG' ? '#10B981' : '#F43F5E';
          ctx.beginPath();
          ctx.arc(z.x1, z.yEntry, emp ? 4 : 2.4, 0, Math.PI * 2);
          ctx.fill();
          ctx.strokeStyle = isDark ? '#0A0D12' : '#FFFFFF';
          ctx.lineWidth = 1.2;
          ctx.stroke();
        }
      }

      // 4. For the selected trade: diagonal Entry -> Exit execution path + Cyan Exit dot + crisp badges
      if (emp) {
        ctx.save();
        ctx.strokeStyle = isDark ? 'rgba(56, 189, 248, 0.85)' : 'rgba(2, 132, 199, 0.85)';
        ctx.lineWidth = 1.4;
        ctx.setLineDash([3, 3]);
        ctx.beginPath();
        ctx.moveTo(z.x1, z.yEntry);
        ctx.lineTo(z.x2, z.yExit);
        ctx.stroke();
        ctx.restore();

        if (z.x2 >= 0 && z.x2 <= width && z.yExit >= 0 && z.yExit <= height) {
          ctx.fillStyle = isDark ? '#38BDF8' : '#0284C7';
          ctx.beginPath();
          ctx.arc(z.x2, z.yExit, 4, 0, Math.PI * 2);
          ctx.fill();
          ctx.strokeStyle = isDark ? '#0A0D12' : '#FFFFFF';
          ctx.lineWidth = 1.2;
          ctx.stroke();
        }

        const drawBadge = (text: string, y: number, bg: string, fg: string, border: string, anchorX: number) => {
          if (y < 10 || y > height - 10) return;
          const padX = 6;
          const h = 16;
          const tw = ctx.measureText(text).width;
          const w = tw + padX * 2;
          const bx = Math.max(4, Math.min(width - w - 4, anchorX));
          const by = Math.max(2, Math.min(height - h - 2, y - h / 2));

          ctx.setLineDash([]);
          drawRoundedRect(ctx, bx, by, w, h, 3);
          ctx.fillStyle = bg;
          ctx.fill();
          ctx.strokeStyle = border;
          ctx.lineWidth = 0.9;
          ctx.stroke();
          ctx.fillStyle = fg;
          ctx.fillText(text, bx + padX, by + h / 2 + 0.5);
        };

        const rSign = z.trade.rMultiple >= 0 ? '+' : '';
        const exitLabel = `${z.trade.reason} ${rSign}${z.trade.rMultiple.toFixed(2)}R (${formatPrice(z.trade.exitPrice, decimals)})`;
        const entryLabel = `${z.trade.side} · ${z.trade.subEngine} @ ${formatPrice(z.trade.entryPrice, decimals)}`;
        const slLabel = `SL ${formatPrice(z.trade.stopLoss, decimals)}`;

        // Vertical collision avoidance so Entry & Exit badges never overlap even on tight scalps
        let yEntryBadge = z.yEntry;
        let yExitBadge = z.yExit;
        if (Math.abs(yExitBadge - yEntryBadge) < 22) {
          if (yExitBadge >= yEntryBadge) {
            yEntryBadge = z.yEntry - 11;
            yExitBadge = z.yExit + 11;
          } else {
            yEntryBadge = z.yEntry + 11;
            yExitBadge = z.yExit - 11;
          }
        }

        drawBadge(
          exitLabel,
          yExitBadge,
          isWin
            ? isDark ? 'rgba(6, 78, 59, 0.95)' : 'rgba(236, 253, 245, 0.97)'
            : isDark ? 'rgba(136, 19, 55, 0.95)' : 'rgba(255, 241, 242, 0.97)',
          isWin ? (isDark ? '#6EE7B7' : '#047857') : isDark ? '#FDA4AF' : '#BE123C',
          isWin ? 'rgba(16, 185, 129, 0.85)' : 'rgba(244, 63, 94, 0.85)',
          dx2 + 6 > width - 170 ? dx1 : dx2 + 6
        );

        drawBadge(
          entryLabel,
          yEntryBadge,
          isDark ? 'rgba(17, 22, 31, 0.95)' : 'rgba(255, 251, 235, 0.97)',
          isDark ? '#F2C56B' : '#92400E',
          'rgba(217, 164, 65, 0.85)',
          dx1
        );

        if (Math.abs(z.ySl - yExitBadge) > 20 && Math.abs(z.ySl - yEntryBadge) > 20) {
          drawBadge(
            slLabel,
            z.ySl,
            isDark ? 'rgba(136, 19, 55, 0.92)' : 'rgba(255, 241, 242, 0.97)',
            isDark ? '#FDA4AF' : '#BE123C',
            'rgba(244, 63, 94, 0.78)',
            dx1
          );
        }
      }
    }

    ctx.restore();
  }
}
