# REST API Reference

AurumQuant exposes a local JSON REST API on the Express backend (`server.ts`, default `http://localhost:3000`). All endpoints return `application/json`.

---

## 1. Market Data Endpoints

### `GET /api/market/instruments`
Returns metadata for all 12 supported instruments (symbol, display name, asset category, decimal precision, pip size, and description).

**Example**
```bash
curl http://localhost:3000/api/market/instruments
```

**Response (`200 OK`)**
```json
{
  "instruments": [
    {
      "symbol": "XAUUSD",
      "displayName": "XAU / USD",
      "category": "metals",
      "decimals": 2,
      "pipSize": 0.1,
      "description": "Spot Gold vs US Dollar"
    }
  ]
}
```

---

### `GET /api/market/quotes`
Returns live BBO quotes for all 12 instruments (Swissquote Live BBO for Metals & Forex, Binance Spot for Crypto), cached for 3 seconds with automatic fallback protection.

**Example**
```bash
curl http://localhost:3000/api/market/quotes
```

**Response (`200 OK`)**
```json
{
  "quotes": [
    {
      "symbol": "XAUUSD",
      "bid": 3653.18,
      "ask": 3653.81,
      "price": 3653.5,
      "spread": 6.3,
      "changePct": 3.02,
      "high24h": 3682.4,
      "low24h": 3541.2,
      "source": "Swissquote Live BBO",
      "updatedAt": 1795743600000
    }
  ],
  "updatedAt": 1795743600000
}
```

---

### `GET /api/market/ohlcv`
Fetches calibrated, strictly monotonic OHLCV candles for any supported instrument and timeframe, with cursor pagination for deep history scroll-back.

**Query Parameters**
| Parameter | Type | Default | Constraints / Notes |
| :--- | :--- | :--- | :--- |
| `symbol` | `string` | `XAUUSD` | One of: `XAUUSD`, `XAGUSD`, `EURUSD`, `GBPUSD`, `USDJPY`, `AUDUSD`, `USDCAD`, `USDCHF`, `GBPJPY`, `EURJPY`, `BTCUSD`, `ETHUSD` |
| `interval` | `string` | `15m` | One of: `1m`, `5m`, `15m`, `30m`, `1h`, `4h`, `1d` |
| `limit` | `number` | `800` | Clamped to `100`–`2000` bars per request |
| `before` | `number` | *(optional)* | Unix timestamp in **seconds**; returns candles strictly older than `before` |

**Example**
```bash
curl "http://localhost:3000/api/market/ohlcv?symbol=XAUUSD&interval=15m&limit=1000"
```

**Response (`200 OK`)**
```json
{
  "symbol": "XAUUSD",
  "interval": "15m",
  "source": "Spot Gold 24/7 Deep Feed (Swissquote-Calibrated)",
  "liveQuote": { "...": "..." },
  "bars": [
    {
      "time": 1795742700,
      "open": 3651.86,
      "high": 3653.99,
      "low": 3651.86,
      "close": 3653.5,
      "volume": 412.5
    }
  ],
  "hasMore": true,
  "oldestTime": 1794842700,
  "calibrationRatio": 1.00042,
  "updatedAt": 1795743600000
}
```

---

## 2. Deep Analytics Endpoint

### `POST /api/analytics/tp-sl-dashboard`
Executes a Pine Script indicator (built-in or custom source) across deep historical candles (up to 68,000 bars), enriches every signal with causal structural TP/SL levels, evaluates outcomes in pips and R-multiples, and returns the complete statistical dashboard payload.

**Request Body (`application/json`)**
```json
{
  "symbol": "XAUUSD",
  "interval": "15m",
  "scope": "single",
  "evalMode": "pure_tp_sl",
  "targetSignals": 1000,
  "indicatorId": "sovereign-macro-horizon-oracle",
  "indicatorName": "Sovereign Macro Horizon Oracle — 6-Lens Long-Term Predictor",
  "indicatorCode": "// optional custom Pine Script v5 source (max 64 KB)",
  "tpSlConfig": {
    "mode": "adaptive_mtf",
    "slBufferAtr": 0.32,
    "minSlAtr": 1.05,
    "maxSlAtr": 2.85,
    "minTpAtr": 1.25,
    "maxTpAtr": 7.5,
    "tpFrontRunAtr": 0.14,
    "maxSlToTpRatio": 1.5,
    "allowDefensiveRR": true
  }
}
```

| Field | Values / Limits |
| :--- | :--- |
| `scope` | `"single"` (default), `"mtf"` (`5m/15m/30m/1h`), or `"all_symbols"` (all 12 pairs) |
| `evalMode` | `"pure_tp_sl"` (default) or `"flip_exit"` |
| `targetSignals` | Clamped to `50`–`1000` |
| `indicatorCode` | Optional custom Pine v5/v6 string (`<= 65,536` bytes); falls back to built-in `indicatorId` if omitted |

**Example**
```bash
curl -X POST http://localhost:3000/api/analytics/tp-sl-dashboard \
  -H "Content-Type: application/json" \
  -d '{"symbol":"XAUUSD","interval":"15m","scope":"single","targetSignals":1000,"indicatorId":"sovereign-macro-horizon-oracle"}'
```

**Response (`200 OK`)**
Returns a `TpSlDashboardData` object containing:
- `summary` (net pips, avg pips, total R, TP/SL/open/flip counts, win rate, profit factor, max pip drawdown, streaks, avg R:R, avg bars held)
- `longStats` & `shortStats`
- `pipEquityCurve` (ordered cumulative pips & drawdown points)
- `buckets` (100-order stability clusters)
- `bySymbol` / `byTimeframe` breakdowns (when `scope` is `all_symbols` or `mtf`)
- `orders` (array of audited `TpSlOrderRecord` entries)
- `barsScanned`, `elapsedMs`, `historyLimited`, `historyNote`

---

## 3. Knowledge Codex Endpoints

### `GET /api/knowledge/files`
Lists metadata (filename, title, author, series, TL;DR excerpt, file size) for all 55 Markdown documents indexed from `knowledge_base/`.

```bash
curl http://localhost:3000/api/knowledge/files
```

### `GET /api/knowledge/file/:filename`
Returns the full raw Markdown content and parsed summary of a specific document. Filenames are strictly validated against `/^[a-zA-Z0-9_-]+\.md$/` to prevent directory traversal.

```bash
curl http://localhost:3000/api/knowledge/file/trading_yoshi_1.md
```
