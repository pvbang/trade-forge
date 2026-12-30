import express from 'express';
import fs from 'node:fs';
import path from 'node:path';
import readline from 'node:readline';
import { spawn, type ChildProcessWithoutNullStreams } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import dotenv from 'dotenv';

dotenv.config();

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const PORT = Number(process.env.PORT || 3000);
const KNOWLEDGE_DIR = path.resolve(__dirname, 'knowledge_base');
const PRESETS_DIR = path.resolve(__dirname, 'ea/QuantumNeon/presets');
const BRIDGE_SCRIPT = path.resolve(__dirname, 'research/lab/phase9/scripts/qn_web_bridge.py');

type InstrumentCategory = 'metals' | 'indices' | 'forex' | 'crypto';
type AllowedInterval = '1m' | '5m' | '15m' | '30m' | '1h' | '4h' | '1d';

interface InstrumentConfig {
  symbol: string;
  displayName: string;
  category: InstrumentCategory;
  decimals: number;
  pipSize: number;
  description: string;
}

const INSTRUMENTS: InstrumentConfig[] = [
  // Metals (2)
  { symbol: 'XAUUSD', displayName: 'XAU / USD', category: 'metals', decimals: 2, pipSize: 0.1, description: 'Spot Gold vs US Dollar' },
  { symbol: 'XAGUSD', displayName: 'XAG / USD', category: 'metals', decimals: 3, pipSize: 0.01, description: 'Spot Silver vs US Dollar' },
  // Indices (4)
  { symbol: 'USTEC', displayName: 'USTEC (NAS100)', category: 'indices', decimals: 2, pipSize: 1.0, description: 'US Tech 100 Equity Index' },
  { symbol: 'US500', displayName: 'US500 (S&P 500)', category: 'indices', decimals: 2, pipSize: 0.5, description: 'US 500 Equity Index' },
  { symbol: 'US30', displayName: 'US30 (Dow 30)', category: 'indices', decimals: 2, pipSize: 1.0, description: 'US Wall Street 30 Index' },
  { symbol: 'DE30', displayName: 'DE30 (DAX 40)', category: 'indices', decimals: 2, pipSize: 1.0, description: 'Germany 40 Equity Index' },
  // Forex & Dollar Index (8)
  { symbol: 'EURUSD', displayName: 'EUR / USD', category: 'forex', decimals: 5, pipSize: 0.0001, description: 'Euro vs US Dollar' },
  { symbol: 'GBPUSD', displayName: 'GBP / USD', category: 'forex', decimals: 5, pipSize: 0.0001, description: 'British Pound vs US Dollar' },
  { symbol: 'USDJPY', displayName: 'USD / JPY', category: 'forex', decimals: 3, pipSize: 0.01, description: 'US Dollar vs Japanese Yen' },
  { symbol: 'GBPJPY', displayName: 'GBP / JPY', category: 'forex', decimals: 3, pipSize: 0.01, description: 'British Pound vs Japanese Yen' },
  { symbol: 'EURJPY', displayName: 'EUR / JPY', category: 'forex', decimals: 3, pipSize: 0.01, description: 'Euro vs Japanese Yen' },
  { symbol: 'AUDUSD', displayName: 'AUD / USD', category: 'forex', decimals: 5, pipSize: 0.0001, description: 'Australian Dollar vs US Dollar' },
  { symbol: 'USDCAD', displayName: 'USD / CAD', category: 'forex', decimals: 5, pipSize: 0.0001, description: 'US Dollar vs Canadian Dollar' },
  { symbol: 'DXY', displayName: 'DXY (US Dollar)', category: 'forex', decimals: 3, pipSize: 0.01, description: 'US Dollar Currency Index' },
  // Crypto (2)
  { symbol: 'BTCUSD', displayName: 'BTC / USD', category: 'crypto', decimals: 2, pipSize: 1.0, description: 'Bitcoin vs US Dollar (24/7)' },
  { symbol: 'ETHUSD', displayName: 'ETH / USD', category: 'crypto', decimals: 2, pipSize: 0.1, description: 'Ethereum vs US Dollar (24/7)' },
];

const INSTRUMENT_MAP = new Map<string, InstrumentConfig>(
  INSTRUMENTS.map((item) => [item.symbol, item])
);

const ALLOWED_INTERVALS = new Set<AllowedInterval>([
  '1m', '5m', '15m', '30m', '1h', '4h', '1d',
]);

// ==============================================================================
// PERSISTENT PYTHON REAL-TICK WORKER CLIENT (JSON-LINES RPC)
// ==============================================================================
interface PendingRpc {
  resolve: (data: unknown) => void;
  reject: (err: Error) => void;
  timer: NodeJS.Timeout;
}

class PythonBridgeClient {
  private proc: ChildProcessWithoutNullStreams | null = null;
  private ready = false;
  private readyPromise: Promise<void> | null = null;
  private reqCounter = 0;
  private pending = new Map<number, PendingRpc>();

  public isReady(): boolean {
    return this.ready && this.proc !== null;
  }

  public async ensureStarted(): Promise<void> {
    if (this.ready && this.proc) return;
    if (this.readyPromise) return this.readyPromise;

    this.readyPromise = new Promise<void>((resolve, reject) => {
      const pyBin = process.env.PYTHON_BIN || 'python';
      const child = spawn(pyBin, [BRIDGE_SCRIPT, '--worker'], {
        cwd: __dirname,
        shell: false,
        stdio: ['pipe', 'pipe', 'pipe'],
      });
      this.proc = child;
      this.ready = false;

      let settled = false;
      const startTimer = setTimeout(() => {
        if (!settled) {
          settled = true;
          this.readyPromise = null;
          try {
            child.kill();
          } catch {
            // ignore
          }
          reject(new Error('Python real-tick worker startup timed out'));
        }
      }, 30_000);

      const rl = readline.createInterface({ input: child.stdout });
      rl.on('line', (line) => {
        const trimmed = line.trim();
        if (!trimmed) return;
        let msg: Record<string, unknown>;
        try {
          msg = JSON.parse(trimmed);
        } catch {
          return;
        }
        if (msg.ready === true && !settled) {
          clearTimeout(startTimer);
          settled = true;
          this.ready = true;
          resolve();
          return;
        }
        const id = typeof msg.id === 'number' ? msg.id : null;
        if (id !== null) {
          const entry = this.pending.get(id);
          if (entry) {
            this.pending.delete(id);
            clearTimeout(entry.timer);
            if (msg.ok) {
              entry.resolve(msg.data);
            } else {
              entry.reject(new Error(String(msg.error || 'Python bridge error')));
            }
          }
        }
      });

      child.stderr.on('data', (chunk) => {
        const text = chunk.toString().trim();
        if (text && process.env.DEBUG_BRIDGE === '1') {
          console.error('[qn_web_bridge]', text);
        }
      });

      child.on('exit', (code) => {
        clearTimeout(startTimer);
        this.proc = null;
        this.ready = false;
        this.readyPromise = null;
        for (const [, p] of this.pending) {
          clearTimeout(p.timer);
          p.reject(new Error(`Python worker exited unexpectedly (code ${code})`));
        }
        this.pending.clear();
        if (!settled) {
          settled = true;
          reject(new Error(`Python worker exited before ready (code ${code})`));
        }
      });

      child.on('error', (err) => {
        clearTimeout(startTimer);
        this.proc = null;
        this.ready = false;
        this.readyPromise = null;
        if (!settled) {
          settled = true;
          reject(err);
        }
      });
    });

    return this.readyPromise;
  }

  public async call<T>(action: string, params: Record<string, unknown> = {}, timeoutMs = 90_000): Promise<T> {
    await this.ensureStarted();
    if (!this.proc || !this.ready) {
      throw new Error('Python worker not available');
    }
    const id = ++this.reqCounter;
    return new Promise<T>((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new Error(`Bridge RPC '${action}' timed out after ${timeoutMs}ms`));
      }, timeoutMs);

      this.pending.set(id, {
        resolve: (data) => resolve(data as T),
        reject,
        timer,
      });

      const payload = JSON.stringify({ id, action, params }) + '\n';
      this.proc!.stdin.write(payload, 'utf8', (err) => {
        if (err) {
          this.pending.delete(id);
          clearTimeout(timer);
          reject(err);
        }
      });
    });
  }

  public shutdown(): void {
    if (this.proc) {
      try {
        this.proc.kill();
      } catch {
        // ignore
      }
      this.proc = null;
    }
  }
}

const bridge = new PythonBridgeClient();

// Simple LRU cache for backtest responses
const backtestCache = new Map<string, unknown>();
const BACKTEST_CACHE_MAX = 64;

function getBacktestCached(key: string): unknown | undefined {
  if (!backtestCache.has(key)) return undefined;
  const val = backtestCache.get(key);
  backtestCache.delete(key);
  backtestCache.set(key, val);
  return val;
}

function setBacktestCached(key: string, val: unknown): void {
  if (backtestCache.has(key)) backtestCache.delete(key);
  backtestCache.set(key, val);
  if (backtestCache.size > BACKTEST_CACHE_MAX) {
    const firstKey = backtestCache.keys().next().value;
    if (firstKey !== undefined) backtestCache.delete(firstKey);
  }
}

// ==============================================================================
// PRESETS READER (UTF-16LE BOM-AWARE)
// ==============================================================================
interface PresetParam {
  key: string;
  value: string;
}

interface PresetInfo {
  filename: string;
  title: string;
  profile: string;
  strategyId: number;
  strategyName: string;
  riskPercent: number;
  riskCap: number;
  maxSameDirRiskPct: number;
  dailyLossPct: number;
  maxDrawdownPct: number;
  holidayGuard: boolean;
  weekendClose: boolean;
  defaultSymbol: string;
  sizeBytes: number;
  encoding: string;
  params: PresetParam[];
}

function decodeSetFile(buf: Buffer): { text: string; encoding: string } {
  if (buf.length >= 2 && buf[0] === 0xff && buf[1] === 0xfe) {
    return { text: buf.slice(2).toString('utf16le'), encoding: 'UTF-16LE (BOM)' };
  }
  return { text: buf.toString('utf8'), encoding: 'UTF-8' };
}

function inferPresetProfile(filename: string): { title: string; profile: string } {
  const base = filename.replace(/\.set$/i, '').replace(/^QuantumNeon_/, '');
  const title = base.replace(/_/g, ' ');
  if (/Challenge|FastPass/i.test(base)) return { title, profile: 'Stage 1 · FTMO Challenge ($100K)' };
  if (/Funded|Safe1Pct/i.test(base)) return { title, profile: 'Stage 2 · FTMO Funded <1% ($100K)' };
  if (/FTMO/i.test(base)) return { title, profile: 'Prop Firm (FTMO $100K)' };
  if (/Personal/i.test(base)) return { title, profile: 'Personal MaxProfit (Apex Hybrid)' };
  return { title, profile: 'Production Preset' };
}

function readAllPresets(catalog: Array<Record<string, unknown>>): PresetInfo[] {
  if (!fs.existsSync(PRESETS_DIR)) return [];
  const files = fs
    .readdirSync(PRESETS_DIR)
    .filter((f) => /^[a-zA-Z0-9_.-]+\.set$/i.test(f))
    .sort();

  return files.map((filename) => {
    const fullPath = path.resolve(PRESETS_DIR, filename);
    const buf = fs.readFileSync(fullPath);
    const { text, encoding } = decodeSetFile(buf);
    const params: PresetParam[] = [];
    const map = new Map<string, string>();
    for (const rawLine of text.split(/\r?\n/)) {
      const line = rawLine.trim();
      if (!line || line.startsWith(';') || line.startsWith('#')) continue;
      const eq = line.indexOf('=');
      if (eq <= 0) continue;
      const key = line.slice(0, eq).trim();
      const valRaw = line.slice(eq + 1).trim();
      const value = valRaw.split('||')[0].trim();
      params.push({ key, value });
      map.set(key, value);
    }

    const sid = Number(map.get('InpStrategy') ?? 0);
    const strat = catalog.find((s) => Number(s.id) === sid);
    const { title, profile } = inferPresetProfile(filename);

    return {
      filename,
      title,
      profile,
      strategyId: Number.isFinite(sid) ? sid : 0,
      strategyName: String(strat?.name || `Strategy #${sid}`),
      riskPercent: Number(map.get('InpRiskPercent') ?? 1.0),
      riskCap: Number(map.get('InpPortfolioRiskCap') ?? 0),
      maxSameDirRiskPct: Number(map.get('InpMaxSameDirRiskPct') ?? 0),
      dailyLossPct: Number(map.get('InpDailyLossPct') ?? 0),
      maxDrawdownPct: Number(map.get('InpMaxDrawdownPct') ?? 0),
      holidayGuard: String(map.get('InpHolidayGuard') ?? 'true').toLowerCase() === 'true',
      weekendClose: String(map.get('InpWeekendClose') ?? 'false').toLowerCase() === 'true',
      defaultSymbol: String(strat?.defaultSym || 'XAUUSD'),
      sizeBytes: buf.length,
      encoding,
      params,
    };
  });
}

// ==============================================================================
// KNOWLEDGE BASE INDEXER
// ==============================================================================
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

// ==============================================================================
// EXPRESS SERVER
// ==============================================================================
async function startServer() {
  const app = express();
  app.use(express.json({ limit: '1mb' }));

  // Warm up Python worker in background so first API call is instant
  bridge.ensureStarted().catch((err) => {
    console.error('[qn_web_bridge] Initial startup warning:', err.message);
  });

  app.get('/api/health', async (_req, res) => {
    try {
      const ping = await bridge.call<{ pong: boolean; markets: number; strategies: number }>('ping');
      res.json({
        status: 'ok',
        engine: 'Quantum Neon v1.26',
        markets: ping.markets,
        strategies: ping.strategies,
        workerReady: bridge.isReady(),
      });
    } catch (err) {
      res.status(503).json({
        status: 'degraded',
        engine: 'Quantum Neon v1.26',
        workerReady: false,
        error: err instanceof Error ? err.message : 'Worker unavailable',
      });
    }
  });

  app.get('/api/market/instruments', async (_req, res) => {
    try {
      const summaries = await bridge.call<Record<string, Record<string, unknown>>>('summaries');
      const instruments = INSTRUMENTS.map((inst) => ({
        ...inst,
        summary: summaries[inst.symbol] || null,
      }));
      res.json({ instruments, total: instruments.length, dataSource: 'Exness Real-Tick Local Parquet (2021–2026)' });
    } catch (err) {
      res.status(502).json({ error: err instanceof Error ? err.message : 'Failed to load instruments' });
    }
  });

  app.get('/api/market/ohlcv', async (req, res) => {
    const rawSymbol = String(req.query.symbol || 'XAUUSD').toUpperCase().trim();
    const rawInterval = String(req.query.interval || '15m').toLowerCase().trim() as AllowedInterval;
    const rawLimit = Number(req.query.limit || 1200);
    const rawFrom = req.query.from !== undefined ? Number(req.query.from) : undefined;
    const rawTo = req.query.to !== undefined ? Number(req.query.to) : undefined;
    const rawBefore = req.query.before !== undefined ? Number(req.query.before) : undefined;

    if (!INSTRUMENT_MAP.has(rawSymbol)) {
      res.status(400).json({ error: `Unsupported symbol: ${rawSymbol}` });
      return;
    }
    if (!ALLOWED_INTERVALS.has(rawInterval)) {
      res.status(400).json({ error: `Unsupported interval: ${rawInterval}` });
      return;
    }

    const limit = Number.isFinite(rawLimit) ? Math.min(Math.max(Math.floor(rawLimit), 50), 4000) : 1200;
    const params: Record<string, unknown> = { symbol: rawSymbol, interval: rawInterval, limit };
    if (typeof rawFrom === 'number' && Number.isFinite(rawFrom) && rawFrom > 0) params.fromSec = Math.floor(rawFrom);
    if (typeof rawTo === 'number' && Number.isFinite(rawTo) && rawTo > 0) params.toSec = Math.floor(rawTo);
    if (typeof rawBefore === 'number' && Number.isFinite(rawBefore) && rawBefore > 0) params.beforeSec = Math.floor(rawBefore);

    try {
      const data = await bridge.call<Record<string, unknown>>('ohlcv', params);
      res.json(data);
    } catch (err) {
      res.status(502).json({ error: err instanceof Error ? err.message : 'OHLCV load failed' });
    }
  });

  app.get('/api/ea/strategies', async (_req, res) => {
    try {
      const strategies = await bridge.call<Array<Record<string, unknown>>>('catalog');
      res.json({
        version: 'v1.26',
        total: strategies.length,
        dataSource: 'Exness Real-Tick Engine (2021–2026) + MT5 Model=4 2026 Benchmarks',
        strategies,
      });
    } catch (err) {
      res.status(502).json({ error: err instanceof Error ? err.message : 'Failed to load strategies' });
    }
  });

  app.post('/api/ea/backtest', async (req, res) => {
    const body = (req.body || {}) as Record<string, unknown>;
    const strategyId = Number(body.strategyId ?? 0);
    const symbol = String(body.symbol || 'XAUUSD').toUpperCase().trim();
    const costMult = Number(body.costMult ?? 1.0);
    const fromYear = Number(body.fromYear ?? 2021);
    const toYear = Number(body.toYear ?? 2026);
    const deposit = Number(body.deposit ?? 10000);
    const riskPct = Number(body.riskPct ?? 1.0);
    const compounding = body.compounding !== undefined ? Boolean(body.compounding) : true;

    if (!Number.isInteger(strategyId) || strategyId < 0 || strategyId > 19) {
      res.status(400).json({ error: `Invalid strategyId (expected 0..19): ${body.strategyId}` });
      return;
    }
    if (!INSTRUMENT_MAP.has(symbol)) {
      res.status(400).json({ error: `Unsupported symbol: ${symbol}` });
      return;
    }
    if (![1.0, 1.5, 2.0].includes(costMult)) {
      res.status(400).json({ error: `Invalid costMult (expected 1.0, 1.5, or 2.0): ${costMult}` });
      return;
    }

    const cleanFromYear = Math.max(2021, Math.min(2026, Math.floor(fromYear) || 2021));
    const cleanToYear = Math.max(cleanFromYear, Math.min(2026, Math.floor(toYear) || 2026));
    const cleanParams = {
      strategyId,
      symbol,
      costMult,
      fromYear: cleanFromYear,
      toYear: cleanToYear,
      deposit: Math.max(100, Math.min(10_000_000, Number.isFinite(deposit) ? deposit : 10000)),
      riskPct: Math.max(0.05, Math.min(10.0, Number.isFinite(riskPct) ? riskPct : 1.0)),
      compounding,
    };

    const cacheKey = JSON.stringify(cleanParams);
    const cached = getBacktestCached(cacheKey);
    if (cached) {
      res.json(cached);
      return;
    }

    try {
      const result = await bridge.call<Record<string, unknown>>('backtest', cleanParams, 120_000);
      setBacktestCached(cacheKey, result);
      res.json(result);
    } catch (err) {
      res.status(502).json({ error: err instanceof Error ? err.message : 'Backtest simulation failed' });
    }
  });

  app.get('/api/ea/presets', async (_req, res) => {
    try {
      const catalog = await bridge.call<Array<Record<string, unknown>>>('catalog');
      const presets = readAllPresets(catalog);
      res.json({ presets, total: presets.length });
    } catch (err) {
      res.status(502).json({ error: err instanceof Error ? err.message : 'Failed to load presets' });
    }
  });

  app.get('/api/ea/presets/:filename/download', (req, res) => {
    const filename = String(req.params.filename || '').trim();
    if (!/^[a-zA-Z0-9_.-]+\.set$/i.test(filename)) {
      res.status(400).json({ error: 'Invalid preset filename' });
      return;
    }
    const resolved = path.resolve(PRESETS_DIR, filename);
    if (!resolved.startsWith(PRESETS_DIR + path.sep)) {
      res.status(403).json({ error: 'Forbidden path' });
      return;
    }
    if (!fs.existsSync(resolved)) {
      res.status(404).json({ error: 'Preset file not found' });
      return;
    }
    const raw = fs.readFileSync(resolved);
    res.setHeader('Content-Type', 'application/octet-stream');
    res.setHeader('Content-Disposition', `attachment; filename="${filename}"`);
    res.send(raw);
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

  const server = app.listen(PORT, '0.0.0.0', () => {
    console.log(`Quantum Neon v1.26 Command Center running on http://0.0.0.0:${PORT}`);
  });

  const cleanup = () => {
    bridge.shutdown();
    server.close(() => process.exit(0));
  };
  process.on('SIGINT', cleanup);
  process.on('SIGTERM', cleanup);
}

startServer().catch((err) => {
  console.error('Failed to start Quantum Neon Command Center:', err);
  bridge.shutdown();
  process.exit(1);
});
