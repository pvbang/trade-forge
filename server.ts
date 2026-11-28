import express from 'express';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import dotenv from 'dotenv';
import { ELITE_INDICATORS } from './src/data/indicators';
import { executePineIndicator } from './src/engine/pineRuntime';
import { aggregateTpSlDashboard, evaluateSignalsForTpSlPips } from './src/engine/tpSlAnalytics';
import type { IndicatorDef, TpSlEvalMode, TpSlOrderRecord, TpSlScope } from './src/types/trading';

dotenv.config();

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const PORT = Number(process.env.PORT || 3000);
const KNOWLEDGE_DIR = path.resolve(__dirname, 'knowledge_base');

interface InstrumentConfig {
  symbol: string;
  displayName: string;
  category: 'metals' | 'forex' | 'crypto';
  decimals: number;
  pipSize: number;
  description: string;
  swissquote?: [string, string];
  yahoo: string;
  binance?: string;
}

const INSTRUMENTS: InstrumentConfig[] = [
  {
    symbol: 'XAUUSD',
    displayName: 'XAU / USD',
    category: 'metals',
    decimals: 2,
    pipSize: 0.1,
    description: 'Spot Gold vs US Dollar',
    swissquote: ['XAU', 'USD'],
    yahoo: 'GC=F',
    binance: 'PAXGUSDT',
  },
  {
    symbol: 'XAGUSD',
    displayName: 'XAG / USD',
    category: 'metals',
    decimals: 3,
    pipSize: 0.01,
    description: 'Spot Silver vs US Dollar',
    swissquote: ['XAG', 'USD'],
    yahoo: 'SI=F',
  },
  {
    symbol: 'EURUSD',
    displayName: 'EUR / USD',
    category: 'forex',
    decimals: 5,
    pipSize: 0.0001,
    description: 'Euro vs US Dollar',
    swissquote: ['EUR', 'USD'],
    yahoo: 'EURUSD=X',
  },
  {
    symbol: 'GBPUSD',
    displayName: 'GBP / USD',
    category: 'forex',
    decimals: 5,
    pipSize: 0.0001,
    description: 'British Pound vs US Dollar',
    swissquote: ['GBP', 'USD'],
    yahoo: 'GBPUSD=X',
  },
  {
    symbol: 'USDJPY',
    displayName: 'USD / JPY',
    category: 'forex',
    decimals: 3,
    pipSize: 0.01,
    description: 'US Dollar vs Japanese Yen',
    swissquote: ['USD', 'JPY'],
    yahoo: 'USDJPY=X',
  },
  {
    symbol: 'AUDUSD',
    displayName: 'AUD / USD',
    category: 'forex',
    decimals: 5,
    pipSize: 0.0001,
    description: 'Australian Dollar vs US Dollar',
    swissquote: ['AUD', 'USD'],
    yahoo: 'AUDUSD=X',
  },
  {
    symbol: 'USDCAD',
    displayName: 'USD / CAD',
    category: 'forex',
    decimals: 5,
    pipSize: 0.0001,
    description: 'US Dollar vs Canadian Dollar',
    swissquote: ['USD', 'CAD'],
    yahoo: 'USDCAD=X',
  },
  {
    symbol: 'USDCHF',
    displayName: 'USD / CHF',
    category: 'forex',
    decimals: 5,
    pipSize: 0.0001,
    description: 'US Dollar vs Swiss Franc',
    swissquote: ['USD', 'CHF'],
    yahoo: 'USDCHF=X',
  },
  {
    symbol: 'GBPJPY',
    displayName: 'GBP / JPY',
    category: 'forex',
    decimals: 3,
    pipSize: 0.01,
    description: 'British Pound vs Japanese Yen',
    swissquote: ['GBP', 'JPY'],
    yahoo: 'GBPJPY=X',
  },
  {
    symbol: 'EURJPY',
    displayName: 'EUR / JPY',
    category: 'forex',
    decimals: 3,
    pipSize: 0.01,
    description: 'Euro vs Japanese Yen',
    swissquote: ['EUR', 'JPY'],
    yahoo: 'EURJPY=X',
  },
  {
    symbol: 'BTCUSD',
    displayName: 'BTC / USD',
    category: 'crypto',
    decimals: 2,
    pipSize: 1.0,
    description: 'Bitcoin Perpetual / Spot',
    yahoo: 'BTC-USD',
    binance: 'BTCUSDT',
  },
  {
    symbol: 'ETHUSD',
    displayName: 'ETH / USD',
    category: 'crypto',
    decimals: 2,
    pipSize: 0.1,
    description: 'Ethereum Perpetual / Spot',
    yahoo: 'ETH-USD',
    binance: 'ETHUSDT',
  },
];

const INSTRUMENT_MAP = new Map<string, InstrumentConfig>(
  INSTRUMENTS.map((item) => [item.symbol, item])
);

type AllowedInterval = '1m' | '5m' | '15m' | '30m' | '1h' | '4h' | '1d';

const ALLOWED_INTERVALS = new Set<AllowedInterval>([
  '1m',
  '5m',
  '15m',
  '30m',
  '1h',
  '4h',
  '1d',
]);

const INTERVAL_SECONDS: Record<AllowedInterval, number> = {
  '1m': 60,
  '5m': 300,
  '15m': 900,
  '30m': 1800,
  '1h': 3600,
  '4h': 14400,
  '1d': 86400,
};

interface CandleBar {
  time: number;
  open: number;
  high: number;
  low: number;
  close: number;
  volume: number;
}

interface LiveQuote {
  symbol: string;
  bid: number;
  ask: number;
  price: number;
  spread: number;
  changePct: number;
  high24h: number;
  low24h: number;
  source: string;
  updatedAt: number;
}

interface CacheEntry<T> {
  data: T;
  expiresAt: number;
}

interface Yahoo24hRef {
  refOpen: number;
  high24h: number;
  low24h: number;
  lastClose: number;
}

const ohlcvCache = new Map<string, CacheEntry<{ bars: CandleBar[]; source: string }>>();
const deepAnalyticsBarsCache = new Map<string, CacheEntry<CandleBar[]>>();
const quoteCache = new Map<string, CacheEntry<LiveQuote>>();
const lastGoodQuoteCache = new Map<string, LiveQuote>();
const yahoo24hRefCache = new Map<string, CacheEntry<Yahoo24hRef>>();
const yahooBasisRatioCache = new Map<string, number>();

function roundTo(val: number, decimals: number): number {
  const factor = Math.pow(10, decimals);
  return Math.round(val * factor) / factor;
}

function sanitizeCandleBar(b: CandleBar, decimals?: number): CandleBar {
  const o = decimals !== undefined ? roundTo(b.open, decimals) : b.open;
  const hRaw = decimals !== undefined ? roundTo(b.high, decimals) : b.high;
  const lRaw = decimals !== undefined ? roundTo(b.low, decimals) : b.low;
  const c = decimals !== undefined ? roundTo(b.close, decimals) : b.close;
  return {
    time: b.time,
    open: o,
    high: Math.max(o, hRaw, lRaw, c),
    low: Math.min(o, hRaw, lRaw, c),
    close: c,
    volume: Number.isFinite(b.volume) && b.volume >= 0 ? b.volume : 0,
  };
}

function computeMedianRange(bars: CandleBar[], lookback = 24): number {
  if (bars.length < 2) return 0;
  // Exclude the current forming rightmost candle when computing baseline volatility
  const end = bars.length - 1;
  const start = Math.max(0, end - lookback);
  const ranges: number[] = [];
  for (let i = start; i < end; i++) {
    const r = bars[i].high - bars[i].low;
    if (Number.isFinite(r) && r > 0) ranges.push(r);
  }
  if (ranges.length === 0) return 0;
  ranges.sort((a, b) => a - b);
  return ranges[Math.floor(ranges.length / 2)];
}

/**
 * Applies a live quote tick to the rightmost candle safely:
 * - Never mutates stale/closed-market historical bars (older than 2 intervals)
 * - Opens a fresh aligned candle when a new timeframe bucket has rolled over
 * - Rejects abnormal cross-feed spikes using a volatility-aware guard
 */
function applyLiveQuoteToBars(
  bars: CandleBar[],
  liveQuote: LiveQuote | null,
  interval: AllowedInterval,
  inst: InstrumentConfig
): void {
  if (bars.length === 0 || !liveQuote || !Number.isFinite(liveQuote.price) || liveQuote.price <= 0) {
    return;
  }

  const intervalSec = INTERVAL_SECONDS[interval];
  const nowSec = Math.floor(Date.now() / 1000);
  const finalBar = bars[bars.length - 1];

  // Do not mutate historical bars when the market is closed or the feed is stale
  if (nowSec - finalBar.time >= intervalSec * 2) {
    return;
  }

  const price = roundTo(liveQuote.price, inst.decimals);
  const medianRange = computeMedianRange(bars);
  const maxPctJump = inst.category === 'crypto' ? 0.015 : 0.0035;
  const maxAllowedDelta = Math.max(medianRange * 4, finalBar.close * maxPctJump, inst.pipSize * 15);

  if (Math.abs(price - finalBar.close) > maxAllowedDelta) {
    return;
  }

  const currentBucket = Math.floor(nowSec / intervalSec) * intervalSec;
  if (currentBucket > finalBar.time && currentBucket - finalBar.time <= intervalSec) {
    // New timeframe candle just opened — append cleanly instead of distorting the closed candle
    const open = finalBar.close;
    bars.push({
      time: currentBucket,
      open,
      high: Math.max(open, price),
      low: Math.min(open, price),
      close: price,
      volume: 0,
    });
  } else {
    finalBar.close = price;
    finalBar.high = Math.max(finalBar.high, finalBar.open, price);
    finalBar.low = Math.min(finalBar.low, finalBar.open, price);
  }
}

async function fetchJsonWithTimeout(url: string, timeoutMs = 6000): Promise<unknown> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(url, {
      signal: controller.signal,
      headers: {
        'User-Agent': 'Mozilla/5.0 (compatible; AurumQuant/1.0)',
        Accept: 'application/json',
      },
    });
    if (!res.ok) {
      throw new Error(`HTTP ${res.status}`);
    }
    return await res.json();
  } finally {
    clearTimeout(timer);
  }
}

async function fetchSwissquoteBbo(base: string, quote: string): Promise<{ bid: number; ask: number } | null> {
  const url = `https://forex-data-feed.swissquote.com/public-quotes/bboquotes/instrument/${encodeURIComponent(base)}/${encodeURIComponent(quote)}`;

  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const payload = (await fetchJsonWithTimeout(url, 4000)) as Array<{
        spreadProfilePrices?: Array<{ spreadProfile?: string; bid?: number; ask?: number }>;
      }>;
      if (Array.isArray(payload) && payload.length > 0) {
        const allProfiles = payload.flatMap((entry) =>
          Array.isArray(entry?.spreadProfilePrices) ? entry.spreadProfilePrices : []
        );
        const validProfiles = allProfiles.filter(
          (p) =>
            typeof p.bid === 'number' &&
            typeof p.ask === 'number' &&
            Number.isFinite(p.bid) &&
            Number.isFinite(p.ask) &&
            p.bid > 0 &&
            p.ask >= p.bid
        );
        const chosen =
          validProfiles.find((p) => p.spreadProfile === 'prime') ||
          validProfiles.find((p) => p.spreadProfile === 'premium') ||
          validProfiles[0];
        if (chosen && typeof chosen.bid === 'number' && typeof chosen.ask === 'number') {
          return { bid: chosen.bid, ask: chosen.ask };
        }
      }
    } catch {
      // retry once on transient Swissquote hiccup
    }
    if (attempt === 0) {
      await new Promise((r) => setTimeout(r, 220));
    }
  }
  return null;
}

async function fetchBinanceKlines(
  symbol: string,
  interval: AllowedInterval,
  limit: number,
  beforeSec?: number
): Promise<CandleBar[]> {
  const safeLimit = Math.min(Math.max(limit, 100), 1000);
  const endTimeParam =
    typeof beforeSec === 'number' && Number.isFinite(beforeSec) && beforeSec > 0
      ? `&endTime=${Math.floor(beforeSec * 1000) - 1}`
      : '';
  const url = `https://api.binance.com/api/v3/klines?symbol=${encodeURIComponent(symbol)}&interval=${encodeURIComponent(interval)}&limit=${safeLimit}${endTimeParam}`;
  const raw = (await fetchJsonWithTimeout(url, 6500)) as Array<Array<string | number>>;
  if (!Array.isArray(raw)) return [];
  const bars: CandleBar[] = [];
  let prevTime = -1;
  for (const row of raw) {
    const t = Math.floor(Number(row[0]) / 1000);
    const o = Number(row[1]);
    const h = Number(row[2]);
    const l = Number(row[3]);
    const c = Number(row[4]);
    const v = Number(row[5]);
    if (
      Number.isFinite(t) &&
      t > prevTime &&
      Number.isFinite(o) &&
      Number.isFinite(h) &&
      Number.isFinite(l) &&
      Number.isFinite(c) &&
      o > 0 &&
      c > 0
    ) {
      prevTime = t;
      bars.push(sanitizeCandleBar({ time: t, open: o, high: h, low: l, close: c, volume: v }));
    }
  }
  return bars;
}

function mapYahooDeepWindow(interval: AllowedInterval): {
  yfInterval: string;
  lookbackDays: number;
  aggregate4h: boolean;
} {
  switch (interval) {
    case '1m':
      return { yfInterval: '1m', lookbackDays: 7, aggregate4h: false };
    case '5m':
      return { yfInterval: '5m', lookbackDays: 59, aggregate4h: false };
    case '15m':
      return { yfInterval: '15m', lookbackDays: 59, aggregate4h: false };
    case '30m':
      return { yfInterval: '30m', lookbackDays: 59, aggregate4h: false };
    case '1h':
      return { yfInterval: '60m', lookbackDays: 720, aggregate4h: false };
    case '4h':
      return { yfInterval: '60m', lookbackDays: 720, aggregate4h: true };
    case '1d':
      return { yfInterval: '1d', lookbackDays: 3650, aggregate4h: false };
  }
}

/**
 * Aligns Yahoo Finance bars to exact timeframe bucket boundaries and merges
 * Yahoo's unaligned partial snapshot bars (e.g. 02:04:46 inside a 02:00:00 15m candle)
 * cleanly into their parent candle so timestamps are strictly aligned and monotonic.
 */
function alignAndMergeBars(bars: CandleBar[], intervalSec: number, decimals?: number): CandleBar[] {
  const buckets = new Map<number, CandleBar>();
  for (const b of bars) {
    const bucketTime = Math.floor(b.time / intervalSec) * intervalSec;
    const existing = buckets.get(bucketTime);
    if (!existing) {
      buckets.set(bucketTime, sanitizeCandleBar({ ...b, time: bucketTime }, decimals));
    } else {
      existing.high = Math.max(existing.high, b.high, b.open, b.close);
      existing.low = Math.min(existing.low, b.low, b.open, b.close);
      existing.close = decimals !== undefined ? roundTo(b.close, decimals) : b.close;
      existing.volume += b.volume;
      if (decimals !== undefined) {
        existing.high = roundTo(existing.high, decimals);
        existing.low = roundTo(existing.low, decimals);
      }
    }
  }
  return Array.from(buckets.values()).sort((a, b) => a.time - b.time);
}

async function fetchYahooOhlcv(
  yahooSymbol: string,
  interval: AllowedInterval,
  decimals?: number,
  periodEndSec?: number
): Promise<CandleBar[]> {
  const { yfInterval, lookbackDays } = mapYahooDeepWindow(interval);
  const nowSec = Math.floor(Date.now() / 1000);
  const p2 = periodEndSec && periodEndSec > 0 ? Math.min(periodEndSec, nowSec) : nowSec;
  const p1 = Math.max(0, p2 - lookbackDays * 86400);
  const url = `https://query1.finance.yahoo.com/v8/finance/chart/${encodeURIComponent(yahooSymbol)}?interval=${encodeURIComponent(yfInterval)}&period1=${p1}&period2=${p2}`;
  const json = (await fetchJsonWithTimeout(url, 7000)) as {
    chart?: {
      result?: Array<{
        timestamp?: number[];
        indicators?: {
          quote?: Array<{
            open?: Array<number | null>;
            high?: Array<number | null>;
            low?: Array<number | null>;
            close?: Array<number | null>;
            volume?: Array<number | null>;
          }>;
        };
      }>;
    };
  };

  const result = json.chart?.result?.[0];
  const timestamps = result?.timestamp || [];
  const quote = result?.indicators?.quote?.[0];
  if (!quote || timestamps.length === 0) return [];

  const bars: CandleBar[] = [];
  let prevTime = -1;
  for (let i = 0; i < timestamps.length; i++) {
    const t = timestamps[i];
    const o = quote.open?.[i];
    const h = quote.high?.[i];
    const l = quote.low?.[i];
    const c = quote.close?.[i];
    const v = quote.volume?.[i];

    if (
      typeof t !== 'number' ||
      typeof o !== 'number' ||
      typeof h !== 'number' ||
      typeof l !== 'number' ||
      typeof c !== 'number' ||
      !Number.isFinite(o) ||
      !Number.isFinite(h) ||
      !Number.isFinite(l) ||
      !Number.isFinite(c) ||
      o <= 0 ||
      c <= 0
    ) {
      continue;
    }
    if (t <= prevTime) continue;
    prevTime = t;

    const tickVolume =
      typeof v === 'number' && Number.isFinite(v) && v > 0
        ? v
        : Math.max(10, Math.round(((Math.max(h - l, Math.abs(c - o)) / c) * 1_000_000) + 50));

    bars.push({
      time: t,
      open: o,
      high: Math.max(o, h, l, c),
      low: Math.min(o, h, l, c),
      close: c,
      volume: tickVolume,
    });
  }

  return alignAndMergeBars(bars, INTERVAL_SECONDS[interval], decimals);
}

async function getYahoo24hRef(inst: InstrumentConfig): Promise<Yahoo24hRef | null> {
  const cached = yahoo24hRefCache.get(inst.symbol);
  if (cached && cached.expiresAt > Date.now()) {
    return cached.data;
  }
  try {
    const nowSec = Math.floor(Date.now() / 1000);
    const p1 = nowSec - 4 * 86400; // Lightweight 4-day window (not 365 days!)
    const url = `https://query1.finance.yahoo.com/v8/finance/chart/${encodeURIComponent(inst.yahoo)}?interval=60m&period1=${p1}&period2=${nowSec}`;
    const json = (await fetchJsonWithTimeout(url, 5000)) as {
      chart?: {
        result?: Array<{
          indicators?: {
            quote?: Array<{
              open?: Array<number | null>;
              high?: Array<number | null>;
              low?: Array<number | null>;
              close?: Array<number | null>;
            }>;
          };
        }>;
      };
    };
    const q = json.chart?.result?.[0]?.indicators?.quote?.[0];
    if (!q || !Array.isArray(q.close)) return null;
    const valid: Array<{ o: number; h: number; l: number; c: number }> = [];
    for (let i = 0; i < q.close.length; i++) {
      const o = q.open?.[i];
      const h = q.high?.[i];
      const l = q.low?.[i];
      const c = q.close?.[i];
      if (
        typeof o === 'number' &&
        typeof h === 'number' &&
        typeof l === 'number' &&
        typeof c === 'number' &&
        o > 0 &&
        c > 0
      ) {
        valid.push({ o, h: Math.max(o, h, l, c), l: Math.min(o, h, l, c), c });
      }
    }
    if (valid.length < 2) return null;
    const recent24 = valid.slice(-24);
    const ref: Yahoo24hRef = {
      refOpen: recent24[0].o,
      high24h: Math.max(...recent24.map((b) => b.h)),
      low24h: Math.min(...recent24.map((b) => b.l)),
      lastClose: valid[valid.length - 1].c,
    };
    yahoo24hRefCache.set(inst.symbol, { data: ref, expiresAt: Date.now() + 60_000 });
    return ref;
  } catch {
    return cached?.data ?? null;
  }
}

async function fetchBinanceTicker(binanceSymbol: string): Promise<{
  price: number;
  changePct: number;
  high24h: number;
  low24h: number;
} | null> {
  try {
    const url = `https://api.binance.com/api/v3/ticker/24hr?symbol=${encodeURIComponent(binanceSymbol)}`;
    const d = (await fetchJsonWithTimeout(url, 4000)) as {
      lastPrice?: string;
      priceChangePercent?: string;
      highPrice?: string;
      lowPrice?: string;
    };
    const price = Number(d.lastPrice);
    if (!Number.isFinite(price) || price <= 0) return null;
    return {
      price,
      changePct: Number(d.priceChangePercent) || 0,
      high24h: Number(d.highPrice) || price,
      low24h: Number(d.lowPrice) || price,
    };
  } catch {
    return null;
  }
}

const spotRatioCache = new Map<string, number>();

async function getLiveQuoteForInstrument(inst: InstrumentConfig): Promise<LiveQuote | null> {
  const cached = quoteCache.get(inst.symbol);
  if (cached && cached.expiresAt > Date.now()) {
    return cached.data;
  }

  let bid = 0;
  let ask = 0;
  let price = 0;
  let changePct = 0;
  let high24h = 0;
  let low24h = 0;
  let source = '';

  if (inst.category === 'crypto' && inst.binance) {
    const ticker = await fetchBinanceTicker(inst.binance);
    if (ticker) {
      price = roundTo(ticker.price, inst.decimals);
      bid = roundTo(price - inst.pipSize * 0.5, inst.decimals);
      ask = roundTo(price + inst.pipSize * 0.5, inst.decimals);
      changePct = ticker.changePct;
      high24h = roundTo(ticker.high24h, inst.decimals);
      low24h = roundTo(ticker.low24h, inst.decimals);
      source = 'Binance Spot';
    }
  } else if (inst.swissquote) {
    const [bbo, yfRef] = await Promise.all([
      fetchSwissquoteBbo(inst.swissquote[0], inst.swissquote[1]),
      getYahoo24hRef(inst),
    ]);

    if (bbo) {
      bid = roundTo(bbo.bid, inst.decimals);
      ask = roundTo(bbo.ask, inst.decimals);
      price = roundTo((bbo.bid + bbo.ask) / 2, inst.decimals);
      source = 'Swissquote Live BBO';

      if (yfRef && yfRef.lastClose > 0) {
        const basisRatio = price / yfRef.lastClose;
        if (Math.abs(basisRatio - 1) < 0.08) {
          const prevBasis = yahooBasisRatioCache.get(inst.symbol);
          yahooBasisRatioCache.set(
            inst.symbol,
            prevBasis ? prevBasis * 0.7 + basisRatio * 0.3 : basisRatio
          );
        }
        changePct = yfRef.refOpen > 0 ? ((yfRef.lastClose - yfRef.refOpen) / yfRef.refOpen) * 100 : 0;
        high24h = roundTo(yfRef.high24h * basisRatio, inst.decimals);
        low24h = roundTo(yfRef.low24h * basisRatio, inst.decimals);
      } else {
        high24h = price;
        low24h = price;
      }
    } else {
      // Swissquote transient miss: NEVER emit raw uncalibrated futures (GC=F / SI=F) price!
      // 1) If we have a recent Swissquote quote (< 30s old), keep serving it smoothly
      const prevGood = lastGoodQuoteCache.get(inst.symbol);
      if (prevGood && Date.now() - prevGood.updatedAt < 30_000) {
        quoteCache.set(inst.symbol, { data: prevGood, expiresAt: Date.now() + 2000 });
        return prevGood;
      }

      // 2) For XAUUSD, use 24/7 PAXGUSDT calibrated with known spotRatio
      if (inst.binance) {
        const ticker = await fetchBinanceTicker(inst.binance);
        if (ticker) {
          const ratio = spotRatioCache.get(inst.symbol) ?? 1;
          price = roundTo(ticker.price * ratio, inst.decimals);
          bid = roundTo(price - inst.pipSize * 3, inst.decimals);
          ask = roundTo(price + inst.pipSize * 3, inst.decimals);
          changePct = ticker.changePct;
          high24h = roundTo(ticker.high24h * ratio, inst.decimals);
          low24h = roundTo(ticker.low24h * ratio, inst.decimals);
          source = 'Spot-Calibrated Fallback';
        }
      }

      // 3) Last resort: Yahoo Finance calibrated by cached spot/futures basis ratio
      if (price <= 0 && yfRef && yfRef.lastClose > 0) {
        const basis = yahooBasisRatioCache.get(inst.symbol) ?? 1;
        price = roundTo(yfRef.lastClose * basis, inst.decimals);
        bid = roundTo(price - inst.pipSize, inst.decimals);
        ask = roundTo(price + inst.pipSize, inst.decimals);
        changePct = yfRef.refOpen > 0 ? ((yfRef.lastClose - yfRef.refOpen) / yfRef.refOpen) * 100 : 0;
        high24h = roundTo(yfRef.high24h * basis, inst.decimals);
        low24h = roundTo(yfRef.low24h * basis, inst.decimals);
        source = 'Yahoo Finance (Calibrated)';
      }
    }
  }

  if (price <= 0) {
    return lastGoodQuoteCache.get(inst.symbol) ?? null;
  }

  const quote: LiveQuote = {
    symbol: inst.symbol,
    bid,
    ask,
    price,
    spread: roundTo(Math.max(0, ask - bid) / inst.pipSize, 1),
    changePct: roundTo(changePct, 2),
    high24h: high24h || price,
    low24h: low24h || price,
    source,
    updatedAt: Date.now(),
  };

  if (source === 'Swissquote Live BBO' || source === 'Binance Spot') {
    lastGoodQuoteCache.set(inst.symbol, quote);
  }
  quoteCache.set(inst.symbol, { data: quote, expiresAt: Date.now() + 3000 });
  return quote;
}

function updateSmoothedSpotRatio(symbol: string, targetRatio: number): number {
  const prev = spotRatioCache.get(symbol);
  if (!prev) {
    spotRatioCache.set(symbol, targetRatio);
    return targetRatio;
  }
  // Smooth & clamp per-update ratio drift (<= 0.15% per poll) to prevent cross-exchange basis spikes
  const maxStep = prev * 0.0015;
  const rawBlended = prev * 0.72 + targetRatio * 0.28;
  const clamped = Math.max(prev - maxStep, Math.min(prev + maxStep, rawBlended));
  spotRatioCache.set(symbol, clamped);
  return clamped;
}

async function getOhlcvForInstrument(
  inst: InstrumentConfig,
  interval: AllowedInterval,
  limit: number,
  beforeSec?: number
): Promise<{
  bars: CandleBar[];
  source: string;
  liveQuote: LiveQuote | null;
  hasMore: boolean;
  calibrationRatio: number;
}> {
  const safeLimit = Math.min(Math.max(limit, 100), 2000);
  const liveQuotePromise = beforeSec ? Promise.resolve(null) : getLiveQuoteForInstrument(inst);

  // 1. Paginated Binance feeds (XAUUSD via 24/7 PAXGUSDT calibrated to Swissquote spot + BTCUSD + ETHUSD)
  if (inst.binance) {
    const isGold = inst.symbol === 'XAUUSD';
    const cacheKey = `${inst.symbol}:${interval}:${safeLimit}:${beforeSec || 'latest'}`;
    const fullLatestKey = `${inst.symbol}:${interval}:1000:latest`;
    const cached = ohlcvCache.get(cacheKey);
    const cachedFull = !beforeSec && safeLimit < 1000 ? ohlcvCache.get(fullLatestKey) : undefined;
    let bars: CandleBar[] = [];
    let wasFreshFetch = false;
    let source = isGold
      ? 'Spot Gold 24/7 Deep Feed (Swissquote-Calibrated)'
      : 'Binance Real-Time OHLCV';

    if (cached && cached.expiresAt > Date.now()) {
      bars = cached.data.bars.map((b) => ({ ...b }));
      source = cached.data.source;
    } else if (cachedFull && cachedFull.expiresAt > Date.now()) {
      bars = cachedFull.data.bars.slice(-safeLimit).map((b) => ({ ...b }));
      source = cachedFull.data.source;
    } else {
      if (safeLimit > 1000) {
        // Fetch 2 concurrent 1,000-bar pages seamlessly for 2x faster deep scroll-back
        const anchorSec = beforeSec ?? Math.floor(Date.now() / 1000);
        const intervalSec = INTERVAL_SECONDS[interval];
        const olderBeforeSec = anchorSec - 1000 * intervalSec;
        const [pageNew, pageOld] = await Promise.all([
          fetchBinanceKlines(inst.binance, interval, 1000, beforeSec),
          fetchBinanceKlines(inst.binance, interval, safeLimit - 1000, olderBeforeSec).catch(() => []),
        ]);
        const mergedMap = new Map<number, CandleBar>();
        for (const b of pageOld) mergedMap.set(b.time, b);
        for (const b of pageNew) mergedMap.set(b.time, b);
        bars = Array.from(mergedMap.values()).sort((a, b) => a.time - b.time);
        if (beforeSec) {
          bars = bars.filter((b) => b.time < beforeSec);
        }
      } else {
        bars = await fetchBinanceKlines(inst.binance, interval, safeLimit, beforeSec);
      }
      wasFreshFetch = true;
      if (bars.length > 0) {
        const ttlMs = beforeSec ? 300_000 : interval === '1m' ? 4000 : interval === '5m' ? 8000 : 12000;
        ohlcvCache.set(cacheKey, {
          data: { bars: bars.map((b) => ({ ...b })), source },
          expiresAt: Date.now() + ttlMs,
        });
      }
    }

    const liveQuote = await liveQuotePromise;
    let calibrationRatio = 1;

    if (isGold && bars.length > 0) {
      let ratio = spotRatioCache.get(inst.symbol) ?? 1;
      // Only recalibrate spotRatio using genuine Swissquote BBO + fresh PAXG bars
      if (
        !beforeSec &&
        wasFreshFetch &&
        liveQuote &&
        liveQuote.price > 0 &&
        liveQuote.source === 'Swissquote Live BBO'
      ) {
        const lastClose = bars[bars.length - 1].close;
        const diffRatio = Math.abs(liveQuote.price - lastClose) / lastClose;
        if (diffRatio < 0.05) {
          ratio = updateSmoothedSpotRatio(inst.symbol, liveQuote.price / lastClose);
        }
      }
      calibrationRatio = ratio;
      if (Math.abs(ratio - 1) > 0.00005) {
        bars = bars.map((b) =>
          sanitizeCandleBar(
            {
              time: b.time,
              open: b.open * ratio,
              high: b.high * ratio,
              low: b.low * ratio,
              close: b.close * ratio,
              volume: b.volume,
            },
            inst.decimals
          )
        );
      }
      if (!beforeSec && liveQuote && liveQuote.source === 'Swissquote Live BBO') {
        applyLiveQuoteToBars(bars, liveQuote, interval, inst);
      }
    } else if (!beforeSec && liveQuote && liveQuote.source === 'Binance Spot') {
      applyLiveQuoteToBars(bars, liveQuote, interval, inst);
    }

    return {
      bars,
      source,
      liveQuote,
      hasMore: bars.length >= Math.floor(safeLimit * 0.8),
      calibrationRatio,
    };
  }

  // 2. Deep cached Yahoo Finance feeds (Forex majors & Silver: 2,000 - 6,000+ historical bars with instant pagination!)
  const cacheKey = `${inst.symbol}:${interval}:deep`;
  const cached = ohlcvCache.get(cacheKey);
  let fullBars: CandleBar[] = [];
  let wasFreshFetch = false;
  let source = 'Yahoo Finance Deep FX + Swissquote BBO';

  if (cached && cached.expiresAt > Date.now()) {
    fullBars = cached.data.bars.map((b) => ({ ...b }));
    source = cached.data.source;
  } else {
    fullBars = await fetchYahooOhlcv(inst.yahoo, interval, inst.decimals);
    wasFreshFetch = true;
    if (fullBars.length > 0) {
      const ttlMs = interval === '1m' ? 6000 : interval === '5m' ? 12000 : 18000;
      ohlcvCache.set(cacheKey, {
        data: { bars: fullBars.map((b) => ({ ...b })), source },
        expiresAt: Date.now() + ttlMs,
      });
    }
  }

  const liveQuote = await liveQuotePromise;
  let calibrationRatio = 1;

  // Calibrate metals (XAGUSD) to spot ratio cleanly using fresh Swissquote BBO only
  if (inst.category === 'metals' && fullBars.length > 0) {
    let ratio = spotRatioCache.get(inst.symbol) ?? 1;
    if (
      !beforeSec &&
      wasFreshFetch &&
      liveQuote &&
      liveQuote.price > 0 &&
      liveQuote.source === 'Swissquote Live BBO'
    ) {
      const lastClose = fullBars[fullBars.length - 1].close;
      const diffRatio = Math.abs(liveQuote.price - lastClose) / lastClose;
      if (diffRatio > 0.0005 && diffRatio < 0.05) {
        ratio = updateSmoothedSpotRatio(inst.symbol, liveQuote.price / lastClose);
      }
    }
    calibrationRatio = ratio;
    if (Math.abs(ratio - 1) > 0.0002) {
      fullBars = fullBars.map((b) =>
        sanitizeCandleBar(
          {
            time: b.time,
            open: b.open * ratio,
            high: b.high * ratio,
            low: b.low * ratio,
            close: b.close * ratio,
            volume: b.volume,
          },
          inst.decimals
        )
      );
    }
  }

  if (!beforeSec && fullBars.length > 0 && liveQuote && liveQuote.source === 'Swissquote Live BBO') {
    applyLiveQuoteToBars(fullBars, liveQuote, interval, inst);
  }

  // Slice paginated chunk for ?before=<unixSec>
  let filtered = fullBars;
  if (typeof beforeSec === 'number' && Number.isFinite(beforeSec) && beforeSec > 0) {
    filtered = fullBars.filter((b) => b.time < beforeSec);
  }

  const startIdx = Math.max(0, filtered.length - safeLimit);
  const sliced = filtered.slice(startIdx);
  const hasMore = startIdx > 0;

  return { bars: sliced, source, liveQuote, hasMore, calibrationRatio };
}

function classifySeries(filename: string): 'Yoshi SMC/ICT' | 'Trading Miền Trung' | 'Price Action & Exp' | 'NNH Foundation' {
  if (filename.startsWith('trading_yoshi_')) return 'Yoshi SMC/ICT';
  if (filename.startsWith('trading_mientrung_')) return 'Trading Miền Trung';
  if (filename.startsWith('trading_nnh_')) return 'NNH Foundation';
  return 'Price Action & Exp';
}

interface KnowledgeDocSummary {
  filename: string;
  title: string;
  author: string;
  series: 'Yoshi SMC/ICT' | 'Trading Miền Trung' | 'Price Action & Exp' | 'NNH Foundation';
  tldr: string;
  sizeBytes: number;
}

let cachedKnowledgeIndex: KnowledgeDocSummary[] | null = null;

function getKnowledgeIndex(): KnowledgeDocSummary[] {
  if (cachedKnowledgeIndex) return cachedKnowledgeIndex;
  if (!fs.existsSync(KNOWLEDGE_DIR)) return [];
  const files = fs
    .readdirSync(KNOWLEDGE_DIR)
    .filter((f) => /^[a-zA-Z0-9_-]+\.md$/.test(f))
    .sort();

  cachedKnowledgeIndex = files.map((filename) => {
    const fullPath = path.resolve(KNOWLEDGE_DIR, filename);
    const stat = fs.statSync(fullPath);
    const content = fs.readFileSync(fullPath, 'utf8');
    const titleMatch = content.match(/title:\s*"?([^"\n]+)"?/);
    const authorMatch = content.match(/source_author:\s*"?([^"\n]+)"?/);
    const tldrMatch = content.match(/##\s*0\.\s*TL;DR([\s\S]*?)(?=\n##\s*1\.)/);
    const cleanTldr = (tldrMatch?.[1] || '')
      .replace(/\[cite:\s*\d+\]/g, '')
      .replace(/\[NÓI\]|\[HÌNH\]|\[NÓI,\s*HÌNH\]/g, '')
      .replace(/\s+/g, ' ')
      .trim()
      .slice(0, 260);

    return {
      filename,
      title: (titleMatch?.[1] || filename.replace(/\.md$/, '')).trim(),
      author: (authorMatch?.[1] || 'Repository Archive').replace(/\[cite:\s*\d+\]/g, '').trim(),
      series: classifySeries(filename),
      tldr: cleanTldr,
      sizeBytes: stat.size,
    };
  });

  return cachedKnowledgeIndex;
}

async function startServer() {
  const app = express();
  app.use(express.json({ limit: '1mb' }));

  app.get('/api/market/instruments', (_req, res) => {
    res.json({
      instruments: INSTRUMENTS.map(({ symbol, displayName, category, decimals, pipSize, description }) => ({
        symbol,
        displayName,
        category,
        decimals,
        pipSize,
        description,
      })),
    });
  });

  app.get('/api/market/quotes', async (_req, res) => {
    try {
      const results = await Promise.all(INSTRUMENTS.map((inst) => getLiveQuoteForInstrument(inst)));
      const quotes = results.filter((q): q is LiveQuote => q !== null);
      res.json({ quotes, updatedAt: Date.now() });
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Failed to fetch live quotes';
      res.status(502).json({ error: message });
    }
  });

  app.get('/api/market/ohlcv', async (req, res) => {
    const rawSymbol = String(req.query.symbol || 'XAUUSD').toUpperCase().trim();
    const rawInterval = String(req.query.interval || '15m').toLowerCase().trim() as AllowedInterval;
    const rawLimit = Number(req.query.limit || 800);
    const rawBefore = req.query.before !== undefined ? Number(req.query.before) : undefined;

    const inst = INSTRUMENT_MAP.get(rawSymbol);
    if (!inst) {
      res.status(400).json({ error: `Unsupported symbol: ${rawSymbol}` });
      return;
    }
    if (!ALLOWED_INTERVALS.has(rawInterval)) {
      res.status(400).json({ error: `Unsupported interval: ${rawInterval}` });
      return;
    }

    const limit = Number.isFinite(rawLimit) ? Math.min(Math.max(Math.floor(rawLimit), 100), 2000) : 800;
    const beforeSec =
      typeof rawBefore === 'number' && Number.isFinite(rawBefore) && rawBefore > 0
        ? Math.floor(rawBefore)
        : undefined;

    try {
      const { bars, source, liveQuote, hasMore, calibrationRatio } = await getOhlcvForInstrument(
        inst,
        rawInterval,
        limit,
        beforeSec
      );
      if (bars.length === 0 && !beforeSec) {
        res.status(503).json({ error: `No OHLCV data returned for ${inst.symbol}` });
        return;
      }
      res.json({
        symbol: inst.symbol,
        interval: rawInterval,
        source,
        liveQuote,
        bars,
        hasMore,
        oldestTime: bars.length > 0 ? bars[0].time : null,
        calibrationRatio,
        updatedAt: Date.now(),
      });
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Market data upstream error';
      res.status(502).json({ error: message });
    }
  });

  async function fetchDeepBarsForAnalytics(
    inst: InstrumentConfig,
    interval: AllowedInterval,
    targetBars: number
  ): Promise<{ bars: CandleBar[]; exchangeCapped: boolean }> {
    const cacheKey = `${inst.symbol}:${interval}`;
    const cached = deepAnalyticsBarsCache.get(cacheKey);
    if (cached && cached.expiresAt > Date.now() && cached.data.length >= targetBars * 0.92) {
      return {
        bars: cached.data.slice(-targetBars),
        exchangeCapped: !inst.binance,
      };
    }

    if (inst.binance) {
      const intervalMs = INTERVAL_SECONDS[interval] * 1000;
      const numChunks = Math.min(68, Math.max(1, Math.ceil(targetBars / 1000)));
      const nowMs = Date.now();
      const map = new Map<number, CandleBar>();

      // Seed from any cached deeper/shorter fetch first
      if (cached && cached.expiresAt > Date.now()) {
        for (const b of cached.data) map.set(b.time, b);
      }

      let reachedInception = false;
      const batchSize = 6;
      for (let batch = 0; batch < numChunks; batch += batchSize) {
        const reqs: Array<Promise<CandleBar[]>> = [];
        for (let k = batch; k < Math.min(batch + batchSize, numChunks); k++) {
          const beforeSec = k === 0 ? undefined : Math.floor((nowMs - k * 1000 * intervalMs) / 1000);
          reqs.push(
            fetchBinanceKlines(inst.binance, interval, 1000, beforeSec).catch(() => [])
          );
        }
        const results = await Promise.all(reqs);
        let batchGotBars = 0;
        for (const chunk of results) {
          batchGotBars += chunk.length;
          for (const b of chunk) {
            if (!map.has(b.time)) map.set(b.time, b);
          }
          if (chunk.length < 200) {
            reachedInception = true;
          }
        }
        if (batchGotBars === 0 || reachedInception) break;
        if (map.size >= targetBars) break;
      }

      let bars = Array.from(map.values()).sort((a, b) => a.time - b.time);

      // Calibrate XAUUSD PAXGUSDT bars cleanly to live Swissquote spot ratio
      if (inst.symbol === 'XAUUSD' && bars.length > 0) {
        let ratio = spotRatioCache.get(inst.symbol);
        if (!ratio) {
          const live = await getLiveQuoteForInstrument(inst).catch(() => null);
          const lastClose = bars[bars.length - 1].close;
          if (live && live.price > 0 && lastClose > 0) {
            const diff = Math.abs(live.price - lastClose) / lastClose;
            if (diff < 0.05) {
              ratio = updateSmoothedSpotRatio(inst.symbol, live.price / lastClose);
            }
          }
        }
        if (ratio && Math.abs(ratio - 1) > 0.00005) {
          bars = bars.map((b) =>
            sanitizeCandleBar(
              {
                time: b.time,
                open: b.open * ratio!,
                high: b.high * ratio!,
                low: b.low * ratio!,
                close: b.close * ratio!,
                volume: b.volume,
              },
              inst.decimals
            )
          );
        }
      }

      if (bars.length > 0) {
        deepAnalyticsBarsCache.set(cacheKey, {
          data: bars,
          expiresAt: Date.now() + 180_000,
        });
      }

      return {
        bars: bars.slice(-targetBars),
        exchangeCapped: reachedInception,
      };
    }

    // Yahoo Finance deep history (Forex majors & XAGUSD)
    if (cached && cached.expiresAt > Date.now() && cached.data.length > 0) {
      return { bars: cached.data, exchangeCapped: true };
    }

    let bars = await fetchYahooOhlcv(inst.yahoo, interval, inst.decimals).catch(() => []);
    if (inst.category === 'metals' && bars.length > 0) {
      let ratio = spotRatioCache.get(inst.symbol);
      if (!ratio) {
        const live = await getLiveQuoteForInstrument(inst).catch(() => null);
        const lastClose = bars[bars.length - 1].close;
        if (live && live.price > 0 && lastClose > 0) {
          const diff = Math.abs(live.price - lastClose) / lastClose;
          if (diff > 0.0005 && diff < 0.05) {
            ratio = updateSmoothedSpotRatio(inst.symbol, live.price / lastClose);
          }
        }
      }
      if (ratio && Math.abs(ratio - 1) > 0.0002) {
        bars = bars.map((b) =>
          sanitizeCandleBar(
            {
              time: b.time,
              open: b.open * ratio!,
              high: b.high * ratio!,
              low: b.low * ratio!,
              close: b.close * ratio!,
              volume: b.volume,
            },
            inst.decimals
          )
        );
      }
    }

    if (bars.length > 0) {
      deepAnalyticsBarsCache.set(cacheKey, {
        data: bars,
        expiresAt: Date.now() + 180_000,
      });
    }

    return { bars, exchangeCapped: true };
  }

  app.post('/api/analytics/tp-sl-dashboard', async (req, res) => {
    const tStart = performance.now();
    try {
      const body = (req.body || {}) as {
        symbol?: string;
        interval?: string;
        scope?: string;
        evalMode?: string;
        targetSignals?: number;
        indicatorId?: string;
        indicatorName?: string;
        indicatorCode?: string;
        signalPlots?: IndicatorDef['signalPlots'];
        tpSlConfig?: Record<string, unknown>;
      };

      const rawSymbol = String(body.symbol || 'XAUUSD').toUpperCase().trim();
      const rawInterval = String(body.interval || '15m').toLowerCase().trim() as AllowedInterval;
      const scope: TpSlScope =
        body.scope === 'mtf' || body.scope === 'all_symbols' ? body.scope : 'single';
      const evalMode: TpSlEvalMode =
        body.evalMode === 'flip_exit' ? 'flip_exit' : 'pure_tp_sl';
      const targetSignals = Math.min(
        1000,
        Math.max(50, Math.floor(Number(body.targetSignals) || 1000))
      );

      const inst = INSTRUMENT_MAP.get(rawSymbol);
      if (!inst) {
        res.status(400).json({ error: `Unsupported symbol: ${rawSymbol}` });
        return;
      }
      if (!ALLOWED_INTERVALS.has(rawInterval)) {
        res.status(400).json({ error: `Unsupported interval: ${rawInterval}` });
        return;
      }

      const builtinInd =
        ELITE_INDICATORS.find((i) => i.id === body.indicatorId) || ELITE_INDICATORS[0];
      const customCode =
        typeof body.indicatorCode === 'string' &&
        body.indicatorCode.trim().length > 20 &&
        body.indicatorCode.length <= 65_536
          ? body.indicatorCode
          : builtinInd.code;

      const targetIndicator: Pick<IndicatorDef, 'id' | 'name' | 'overlay' | 'code' | 'signalPlots'> = {
        id: String(body.indicatorId || builtinInd.id),
        name: String(body.indicatorName || builtinInd.name),
        overlay: builtinInd.overlay,
        code: customCode,
        signalPlots: body.signalPlots ?? builtinInd.signalPlots,
      };

      const tpSlConfig =
        body.tpSlConfig && typeof body.tpSlConfig === 'object' ? body.tpSlConfig : undefined;

      const allOrders: TpSlOrderRecord[] = [];
      let barsScanned = 0;
      let historyLimited = false;
      let historyNote: string | undefined;

      if (scope === 'single') {
        // Estimate bar depth needed for targetSignals; expand once if Binance has deeper history
        let reqBars = inst.binance
          ? Math.min(60_000, Math.max(8_000, Math.round(targetSignals * 40)))
          : 15_000;

        let { bars, exchangeCapped } = await fetchDeepBarsForAnalytics(inst, rawInterval, reqBars);
        let run = await executePineIndicator(targetIndicator, bars, 'resin', tpSlConfig);

        if (
          inst.binance &&
          !exchangeCapped &&
          run.ok &&
          run.signals.length < targetSignals &&
          reqBars < 68_000
        ) {
          reqBars = 68_000;
          const expanded = await fetchDeepBarsForAnalytics(inst, rawInterval, reqBars);
          bars = expanded.bars;
          exchangeCapped = expanded.exchangeCapped;
          run = await executePineIndicator(targetIndicator, bars, 'resin', tpSlConfig);
        }

        barsScanned = bars.length;
        if (run.ok) {
          const evaluated = evaluateSignalsForTpSlPips(
            bars,
            run.signals,
            {
              symbol: inst.symbol,
              displayName: inst.displayName,
              interval: rawInterval,
              decimals: inst.decimals,
              pipSize: inst.pipSize,
            },
            evalMode
          );
          allOrders.push(...evaluated);
        }

        if (allOrders.length < targetSignals) {
          historyLimited = true;
          historyNote = inst.binance
            ? `Đã quét tối đa ${barsScanned.toLocaleString()} nến lịch sử khả dụng của ${inst.displayName} (${rawInterval.toUpperCase()}), thu được ${allOrders.length} lệnh.`
            : `Nguồn dữ liệu lịch sử tối đa cho ${inst.displayName} (${rawInterval.toUpperCase()}) hiện có ${barsScanned.toLocaleString()} nến (${allOrders.length} lệnh). Chuyển sang "Đa khung (MTF)" hoặc "Toàn thị trường" để gom đủ ${targetSignals.toLocaleString()} lệnh.`;
        }
      } else if (scope === 'mtf') {
        const tfs: AllowedInterval[] = ['5m', '15m', '30m', '1h'];
        const perTfBars = inst.binance ? Math.min(18_000, Math.max(5_000, targetSignals * 15)) : 15_000;

        const tfRuns = await Promise.all(
          tfs.map(async (tf) => {
            const { bars } = await fetchDeepBarsForAnalytics(inst, tf, perTfBars);
            const run = await executePineIndicator(targetIndicator, bars, 'resin', tpSlConfig);
            return { tf, bars, run };
          })
        );

        for (const { tf, bars, run } of tfRuns) {
          barsScanned += bars.length;
          if (!run.ok) continue;
          const evaluated = evaluateSignalsForTpSlPips(
            bars,
            run.signals,
            {
              symbol: inst.symbol,
              displayName: inst.displayName,
              interval: tf,
              decimals: inst.decimals,
              pipSize: inst.pipSize,
            },
            evalMode
          );
          allOrders.push(...evaluated);
        }

        if (allOrders.length < targetSignals) {
          historyLimited = true;
          historyNote = `Đã tổng hợp 4 khung (5M · 15M · 30M · 1H) trên ${barsScanned.toLocaleString()} nến lịch sử của ${inst.displayName}, thu được ${allOrders.length} lệnh.`;
        }
      } else {
        // scope === 'all_symbols'
        const perSymBinanceBars = Math.min(14_000, Math.max(5_000, Math.round(targetSignals * 10)));
        const batchSize = 4;
        for (let b = 0; b < INSTRUMENTS.length; b += batchSize) {
          const group = INSTRUMENTS.slice(b, b + batchSize);
          const groupRes = await Promise.all(
            group.map(async (symInst) => {
              const { bars } = await fetchDeepBarsForAnalytics(
                symInst,
                rawInterval,
                symInst.binance ? perSymBinanceBars : 15_000
              );
              const run = await executePineIndicator(targetIndicator, bars, 'resin', tpSlConfig);
              return { symInst, bars, run };
            })
          );

          for (const { symInst, bars, run } of groupRes) {
            barsScanned += bars.length;
            if (!run.ok) continue;
            const evaluated = evaluateSignalsForTpSlPips(
              bars,
              run.signals,
              {
                symbol: symInst.symbol,
                displayName: symInst.displayName,
                interval: rawInterval,
                decimals: symInst.decimals,
                pipSize: symInst.pipSize,
              },
              evalMode
            );
            allOrders.push(...evaluated);
          }
        }

        if (allOrders.length < targetSignals) {
          historyLimited = true;
          historyNote = `Đã quét toàn bộ ${INSTRUMENTS.length} cặp tài sản trên khung ${rawInterval.toUpperCase()} (${barsScanned.toLocaleString()} nến), thu được ${allOrders.length} lệnh.`;
        }
      }

      const dashboard = aggregateTpSlDashboard(allOrders, {
        symbol: inst.symbol,
        displayName: inst.displayName,
        interval: rawInterval,
        scope,
        evalMode,
        indicatorId: targetIndicator.id,
        indicatorName: targetIndicator.name,
        targetSignals,
        barsScanned,
        historyLimited,
        historyNote,
        elapsedMs: performance.now() - tStart,
      });

      res.json(dashboard);
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Analytics engine error';
      res.status(500).json({ error: message });
    }
  });

  app.get('/api/knowledge/files', (_req, res) => {
    const files = getKnowledgeIndex();
    res.json({ files, total: files.length });
  });

  app.get('/api/knowledge/file/:filename', (req, res) => {
    const filename = String(req.params.filename || '').trim();
    if (!/^[a-zA-Z0-9_-]+\.md$/.test(filename)) {
      res.status(400).json({ error: 'Invalid filename' });
      return;
    }
    const resolved = path.resolve(KNOWLEDGE_DIR, filename);
    if (!resolved.startsWith(KNOWLEDGE_DIR + path.sep)) {
      res.status(403).json({ error: 'Forbidden path' });
      return;
    }
    if (!fs.existsSync(resolved)) {
      res.status(404).json({ error: 'Document not found' });
      return;
    }
    const content = fs.readFileSync(resolved, 'utf8');
    const summary = getKnowledgeIndex().find((d) => d.filename === filename) || null;
    res.json({ filename, summary, content });
  });

  const isProd = process.env.NODE_ENV === 'production';
  if (!isProd) {
    const { createServer: createViteServer } = await import('vite');
    const vite = await createViteServer({
      server: { middlewareMode: true },
      appType: 'spa',
    });
    app.use(vite.middlewares);
  } else {
    const distDir = path.resolve(__dirname, 'dist');
    app.use(express.static(distDir));
    app.get('*', (_req, res) => {
      res.sendFile(path.resolve(distDir, 'index.html'));
    });
  }

  app.listen(PORT, '0.0.0.0', () => {
    console.log(`AurumQuant server running on http://0.0.0.0:${PORT}`);
  });
}

startServer().catch((err) => {
  console.error('Failed to start AurumQuant server:', err);
  process.exit(1);
});
