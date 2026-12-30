import fs from 'node:fs';
import path from 'node:path';
import { ELITE_INDICATORS } from '../../../../src/data/indicators';
import { executePineIndicator } from '../../../../src/engine/pineRuntime';
import type { CandleBar } from '../../../../src/types/trading';

const DATA_DIR = path.resolve('research/lab/phase9/data');
const BARS_PATH = path.join(DATA_DIR, 'xau_bars_h1_m15.json');
const OUT_PATH = path.join(DATA_DIR, 'pine_signals.json');

async function main() {
  const raw = JSON.parse(fs.readFileSync(BARS_PATH, 'utf-8')) as Record<'H1' | 'M15', CandleBar[]>;
  const tfSec: Record<'H1' | 'M15', number> = { H1: 3600, M15: 900 };
  const results: Array<{
    id: string;
    name: string;
    tf: 'H1' | 'M15';
    ok: boolean;
    engine: string;
    ms: number;
    err: string;
    signals: Array<{ ts_close_ms: number; side: number; close: number }>;
  }> = [];

  for (const tf of ['H1', 'M15'] as const) {
    const bars = raw[tf];
    console.log(`\n=== Running ${ELITE_INDICATORS.length} Pine indicators on XAUUSD ${tf} (${bars.length} bars) ===`);
    for (const ind of ELITE_INDICATORS) {
      let run = await executePineIndicator(ind, bars, 'resin', null);
      if (!run.ok) {
        run = await executePineIndicator(ind, bars, 'pinets', null);
      }
      const sigs = (run.signals || []).map((s) => ({
        ts_close_ms: (s.time + tfSec[tf]) * 1000,
        side: s.side === 'LONG' ? 1 : -1,
        close: s.price,
      }));
      console.log(
        `  [${tf}] ${ind.id.padEnd(32)} | ok=${String(run.ok).padEnd(5)} eng=${run.engine.padEnd(6)} n=${String(sigs.length).padStart(5)} (${run.executionMs}ms)${run.ok ? '' : ' ERR=' + (run.errors[0] || '').slice(0, 60)}`
      );
      results.push({
        id: ind.id,
        name: ind.name,
        tf,
        ok: run.ok,
        engine: run.engine,
        ms: run.executionMs,
        err: run.ok ? '' : (run.errors[0] || ''),
        signals: sigs,
      });
    }
  }

  fs.writeFileSync(OUT_PATH, JSON.stringify(results));
  console.log(`\nSaved -> ${OUT_PATH}`);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
