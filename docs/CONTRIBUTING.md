# Contributing to AurumQuant

Thank you for your interest in contributing to **AurumQuant**. We welcome pull requests for new non-repainting Pine Script indicators, additional market instruments, chart UX enhancements, bug fixes, and documentation improvements.

---

## 1. Development Workflow

```bash
# Fork & clone the repository
git clone https://github.com/<your-username>/aurumquant.git
cd aurumquant

# Install dependencies
npm install

# Run local dev server (Express API + Vite SPA on port 3000)
npm run dev
```

Before opening a pull request, always run both type-checking and a production build:

```bash
npm run lint
npm run build
```

---

## 2. Adding a New Built-In Pine Script Indicator

1. Open `src/data/indicators.ts` and append a new `IndicatorDef` entry to `ELITE_INDICATORS`.
2. Verify strict **non-repainting causality**:
   - No future lookahead references or unconfirmed higher-timeframe peeking.
   - Use single-line `input.int(...)`, `input.float(...)`, and `input.bool(...)` calls so the **Indicator Settings** modal automatically parses all parameters.
   - Emit explicit `plotshape(...)` calls for long and short signals and declare matching `signalPlots: { longShapeTitle, shortShapeTitle }`.
3. Test your indicator in:
   - **Chart Terminal** (both `Resin` and `PineTS` engines, Light & Dark modes)
   - **Bar Replay** (confirm zero signal drift when stepping forward bar by bar)
   - **TP/SL 1000 Dashboard** (confirm stable execution across 10,000+ historical bars)

---

## 3. Adding a New Market Instrument

1. Add the instrument configuration to `INSTRUMENTS` in `server.ts` (including `symbol`, `displayName`, `category`, `decimals`, `pipSize`, and `yahoo` / `swissquote` / `binance` feed mappings).
2. Add the matching `InstrumentSpec` to `DEFAULT_INSTRUMENTS` in `src/App.tsx`.
3. Verify `/api/market/quotes` and `/api/market/ohlcv?symbol=<NEW_SYMBOL>&interval=15m` return clean, monotonic candles with accurate decimal formatting.

---

## 4. Coding & Security Standards

- **TypeScript Strictness:** Keep `npm run lint` (`tsc --noEmit`) passing with zero errors.
- **Zero Secrets in Code:** Never commit API keys, tokens, or `.env` files. Add any new optional env vars to `.env.example`.
- **Safe Rendering:** Never inject untrusted Markdown or user strings via `dangerouslySetInnerHTML`.
- **Path Validation:** Any new file-serving routes must validate filenames against strict allowlist regexes and verify `path.resolve(...)` stays inside the target directory.

---

## 5. Pull Request Checklist

- [ ] `npm run lint` passes cleanly
- [ ] `npm run build` succeeds without errors
- [ ] Tested on both Dark and Light themes
- [ ] New indicators verified non-repainting under Bar Replay
- [ ] Documentation in `README.md` or `docs/` updated if behavior or APIs changed
