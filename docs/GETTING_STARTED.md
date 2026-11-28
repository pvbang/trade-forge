# Getting Started with AurumQuant

This guide covers everything you need to install, configure, run, and build **AurumQuant** locally on Windows, macOS, or Linux.

---

## 1. System Requirements

| Requirement | Minimum | Recommended |
| :--- | :--- | :--- |
| **Node.js** | `v18.18+` | `v20 LTS` or `v22 LTS` |
| **Package Manager** | `npm v9+` | `npm v10+` or `bun v1.1+` |
| **Operating System** | Windows 10/11, macOS 12+, Linux | Any modern 64-bit OS |
| **Browser** | Chrome 110+, Edge 110+, Firefox 115+, Safari 16+ | Chromium-based browser |
| **Network** | Outbound HTTPS for live Swissquote, Binance & Yahoo Finance feeds | Stable broadband connection |

> **No API keys required:** AurumQuant fetches live BBO quotes and historical OHLCV candles directly from public Swissquote, Binance, and Yahoo Finance endpoints out of the box.

---

## 2. Fast Setup on Windows (One-Click `run.bat`)

If you are on Windows, you do not need to type any terminal commands:

1. Ensure [Node.js LTS](https://nodejs.org/) is installed.
2. Double-click **`run.bat`** in the project root folder.

### What `run.bat` Does Automatically
- **Node.js Check:** Verifies `node` is on your `PATH` and validates version `>= 18`.
- **Dependency Check:** Verifies `node_modules` and critical packages (`tsx`, `vite`, `express`, `lightweight-charts`, `@nullarch/resin`, `pinets`). If any are missing, it automatically runs `npm install`.
- **Environment Bootstrap:** Copies `.env.example` to `.env` if `.env` does not yet exist.
- **Port Guard:** Detects if port `3000` (or custom `%PORT%`) is already listening and avoids conflicting launches.
- **Auto-Open Browser:** Starts a background health probe on `http://localhost:3000/api/market/instruments` and launches your default browser automatically once the server responds with `HTTP 200`.

### Custom Port on Windows
To launch on a different port (for example, `3001`), open Command Prompt in the repository folder and run:

```cmd
set PORT=3001
run.bat
```

---

## 3. Manual CLI Setup (Windows / macOS / Linux)

```bash
# 1. Clone the repository
git clone https://github.com/<your-org>/aurumquant.git
cd aurumquant

# 2. Install all dependencies
npm install

# (Optional) Or install faster with Bun:
# bun install

# 3. Start the full-stack development server (Express API + Vite SPA)
npm run dev
```

Once the console prints:

```text
AurumQuant server running on http://0.0.0.0:3000
```

Open **`http://localhost:3000`** in your browser.

---

## 4. Available npm Scripts

| Command | Action |
| :--- | :--- |
| `npm run dev` | Starts `server.ts` via `tsx` with Express API routes and Vite development middleware on port `3000`. |
| `npm run build` | Compiles and bundles the React + Tailwind v4 frontend into `dist/`. |
| `npm start` | Runs `node server.ts` directly (requires Node.js `v22.6+` native TypeScript execution; set `NODE_ENV=production` to serve `dist/`). |
| `npm run lint` | Runs strict TypeScript type-checking (`tsc --noEmit`). |
| `npm run preview` | Previews the static Vite bundle (frontend only; use `server.ts` for full API functionality). |
| `npm run clean` | Removes build artifacts (`dist/` and `server.js`). |

---

## 5. Production Build & Deployment

To serve the optimized static production bundle alongside the Express market data and analytics API:

```bash
# Build frontend assets into dist/
npm run build

# Run production server (works on Node 18, 20, 22, and 24)
NODE_ENV=production PORT=3000 npx tsx server.ts
```

On Windows PowerShell:

```powershell
npm run build
$env:NODE_ENV="production"
$env:PORT="3000"
npx tsx server.ts
```

On Node.js `v22.6+`, you may also run:

```bash
NODE_ENV=production npm start
```

---

## 6. Environment Variables

Create a `.env` file in the project root (or let `run.bat` generate one from `.env.example`):

| Variable | Required | Default | Description |
| :--- | :---: | :--- | :--- |
| `PORT` | No | `3000` | HTTP port bound by the Express server (`0.0.0.0:<PORT>`). |
| `NODE_ENV` | No | `development` | Set to `production` to serve pre-built static files from `dist/` instead of Vite dev middleware. |
| `TWELVEDATA_API_KEY` | No | `""` | Optional server-side key reserved for Twelve Data intraday feeds. Not required for built-in Swissquote/Binance/Yahoo feeds. |
| `DISABLE_HMR` | No | `false` | Set to `true` to disable Vite HMR file watching in containerized or CI environments. |

> **Security Note:** Never commit `.env` with personal secrets. `.env` is excluded by `.gitignore`.

---

## 7. Troubleshooting

### Port 3000 is already in use (`EADDRINUSE`)
Another process is already listening on port `3000`. Either stop the conflicting process or start AurumQuant on another port:

```bash
PORT=3005 npm run dev
```

### Live market feed returns HTTP 502 / 503
- Verify your machine or corporate firewall allows outbound HTTPS requests to:
  - `https://forex-data-feed.swissquote.com`
  - `https://api.binance.com`
  - `https://query1.finance.yahoo.com`
- If a single upstream temporarily hiccups, AurumQuant automatically falls back through its calibrated quote hierarchy (see [`ARCHITECTURE.md`](ARCHITECTURE.md)).

### `npm start` fails on Node.js 18 or 20 with syntax errors in `server.ts`
Node.js 18 and 20 do not execute `.ts` files natively. Use `tsx` instead:

```bash
NODE_ENV=production npx tsx server.ts
```

### TP/SL 1000 scan takes 15–30 seconds on first run
Scanning up to **68,000 historical candles** fetches multiple paginated 1,000-bar chunks from Binance in parallel batches and compiles/evaluates the Pine indicator across the full series. Subsequent runs within the 3-minute cache window complete in under 2 seconds.
