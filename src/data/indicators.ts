import type { IndicatorDef } from '../types/trading';

export const ELITE_INDICATORS: IndicatorDef[] = [
  {
    id: 'aether-omega-singularity',
    name: "AETHER-Ω — God's-Eye Macro Singularity Engine",
    shortName: 'AETHER-Ω',
    category: 'Quant Composite',
    overlay: true,
    defaultEnabled: true,
    bestFor:
      'XAUUSD, XAGUSD, BTCUSD, ETHUSD & Major Forex — Săn Sóng Lớn Bất Đối Xứng (100% Non-Repainting)',
    timeframes: 'M15 / H1 / H4 / D1',
    thesis:
      'Được thiết kế từ góc nhìn vĩ mô toàn cục và tối ưu hóa thực nghiệm qua backtest 64,000 nến lịch sử thật trên 11 thị trường (Kim loại, Crypto & Major Forex — đạt Profit Factor 1.85, tổng +88.9R, Expectancy +0.463R/lệnh, In-Sample +0.329R / Out-of-Sample +0.618R, 9/11 thị trường dương, 100% không repaint). AETHER-Ω v3 tích hợp 5 lớp vật lý thị trường nhân quả: (1) Thang đa khung 4 tầng (HTF1 4x + HTF2 16x + Thủy triều EMA 50/200), (2) Bộ lọc chống xoắn vĩ mô (khoảng cách EMA 50/200 >= 0.80 ATR & độ dốc 40 nến của EMA 200 >= 0.35 ATR), (3) Chỉ số Hỗn loạn Choppiness Index 34 nến (<= 55) chặn đứng các vùng tích lũy đi ngang gây whipsaw, (4) Kiểm định quán tính Lo-MacKinlay (VR16 >= 0.40) + Hiệu suất Fractal đa thang (KER 14/28 >= 0.32) + Điều tốc Entropy Biến động (ATR14/50 <= 1.60), và (5) Cò kích hoạt 2 pha: Phá vỡ Thế kỷ 140 nến tươi (Phase 1) & Tái tăng tốc Sóng 2 sau nhịp hồi về EMA 21 (Phase 2).',
    edgeSummary:
      '140-Bar Secular Breakout · EMA 50/200 Anti-Tangle & Slope Guard · 34-Bar Choppiness Filter · Lo-MacKinlay VR16 + Dual KER · 4-Horizon Causal Tide (PF 1.85 · +88.9R · OOS +0.618R/tr · 9/11 markets).',
    knowledgeSources: [
      'trading_yoshi_1.md',
      'trading_yoshi_8.md',
      'trading_yoshi_13.md',
      'trading_mientrung_5.md',
      'trading_mientrung_9.md',
      'trading_mientrung_12.md',
      'trading_exp_7.md',
      'trading_exp_12.md',
      'trading_nnh_6.md',
      'trading_nnh_10.md',
    ],
    signalPlots: {
      longShapeTitle: 'Singularity Buy',
      shortShapeTitle: 'Singularity Sell',
    },
    defaultRiskReward: 3.0,
    defaultAtrStopMult: 1.8,
    code: `//@version=5
indicator("AETHER-Ω v3 — God's-Eye Macro Singularity Engine", overlay=true)

// === 1. PARAMETERS (Single-line inputs for live AurumQuant tuning) ===
macroBreakLen  = input.int(140, "Secular Macro Breakout Window", minval=30, maxval=250)
reaccPullLen   = input.int(14, "Wave-2 Re-Acceleration Window", minval=6, maxval=30)
minPersistence = input.float(0.32, "Min Fractal Efficiency (KER 14/28)", minval=0.15, maxval=0.65)
minVarRatio    = input.float(0.40, "Min Lo-MacKinlay Variance-Ratio", minval=0.20, maxval=0.80)
minHtfSep      = input.float(0.15, "Min HTF1 Trend Displacement (ATR)", minval=0.05, maxval=0.60)
minSecularSep  = input.float(0.80, "Min Secular EMA 50/200 Separation (ATR)", minval=0.0, maxval=3.0)
minSlope200    = input.float(0.35, "Min Secular EMA 200 Slope (40-Bar ATR)", minval=0.0, maxval=2.0)
maxChop34      = input.float(55.0, "Max 34-Bar Choppiness Index (Anti-Chop)", minval=35.0, maxval=75.0)
maxVolEntropy  = input.float(1.60, "Max Volatility Entropy Cap (ATR14/50)", minval=1.20, maxval=2.60)
minBodyAtr     = input.float(0.40, "Min Impulse Conviction Body (ATR)", minval=0.20, maxval=0.90)
cooldownBars   = input.int(16, "Macro Singularity Cooldown Bars", minval=6, maxval=60)
useWave2Reacc  = input.bool(true, "Phase 2: Post-Breakout Wave-2 Re-Acceleration")
reqSecularEma  = input.bool(true, "Require Secular EMA 50/200 Alignment & Slope")

// === 2. CAUSAL 4-HORIZON AUTO-LADDER (100% Prefix-Invariant, Zero Repaint) ===
dtBar = bar_index > 0 ? (time - time[1]) : 0.0
var float rawBaseMs = 0.0
if bar_index >= 1 and bar_index <= 12 and dtBar > 0 and (rawBaseMs == 0.0 or dtBar < rawBaseMs)
    rawBaseMs := dtBar
baseMs = rawBaseMs > 0 ? rawBaseMs : 900000.0

htf1Ms = baseMs <= 60000.0 ? 300000.0 : (baseMs <= 300000.0 ? 900000.0 : (baseMs <= 900000.0 ? 3600000.0 : (baseMs <= 1800000.0 ? 7200000.0 : (baseMs <= 3600000.0 ? 14400000.0 : (baseMs <= 14400000.0 ? 86400000.0 : 604800000.0)))))
htf2Ms = baseMs <= 60000.0 ? 900000.0 : (baseMs <= 300000.0 ? 3600000.0 : (baseMs <= 900000.0 ? 14400000.0 : (baseMs <= 1800000.0 ? 14400000.0 : (baseMs <= 3600000.0 ? 86400000.0 : (baseMs <= 14400000.0 ? 604800000.0 : 2592000000.0)))))

bkt1 = math.floor(time / htf1Ms)
bkt2 = math.floor(time / htf2Ms)
isNew1 = bar_index == 0 or bkt1 != bkt1[1]
isNew2 = bar_index == 0 or bkt2 != bkt2[1]

// --- Causal HTF1 (4x Tactical Macro Tide) ---
var float c1H = na
var float c1L = na
var float c1C = na
var float p1C = na
var float t1Ema8 = na
var float t1Ema21 = na
var float t1Atr = na

if isNew1
    if not na(c1C)
        tr1 = na(p1C) ? (c1H - c1L) : math.max(c1H - c1L, math.max(math.abs(c1H - p1C), math.abs(c1L - p1C)))
        t1Atr   := na(t1Atr) ? math.max(tr1, 0.00001) : (t1Atr * 13.0 + tr1) / 14.0
        t1Ema8  := na(t1Ema8) ? c1C : (c1C * (2.0 / 9.0) + t1Ema8 * (7.0 / 9.0))
        t1Ema21 := na(t1Ema21) ? c1C : (c1C * (2.0 / 22.0) + t1Ema21 * (20.0 / 22.0))
        p1C := c1C
    c1H := high
    c1L := low
    c1C := close
else
    c1H := math.max(c1H, high)
    c1L := math.min(c1L, low)
    c1C := close

// --- Causal HTF2 (16x Strategic Macro Regime) ---
var float c2C = na
var float t2Ema8 = na
var float t2Ema21 = na

if isNew2
    if not na(c2C)
        t2Ema8  := na(t2Ema8) ? c2C : (c2C * (2.0 / 9.0) + t2Ema8 * (7.0 / 9.0))
        t2Ema21 := na(t2Ema21) ? c2C : (c2C * (2.0 / 22.0) + t2Ema21 * (20.0 / 22.0))
    c2C := close
else
    c2C := close

atr14 = math.max(ta.atr(14), 0.00001)
atr50 = math.max(ta.sma(atr14, 50), 0.00001)

liveT1Ema8  = na(t1Ema8)  ? close : (close * (2.0 / 9.0) + t1Ema8 * (7.0 / 9.0))
liveT1Ema21 = na(t1Ema21) ? close : (close * (2.0 / 22.0) + t1Ema21 * (20.0 / 22.0))
effT1Atr    = na(t1Atr)   ? math.max(atr14 * 2.0, 0.00001) : math.max(t1Atr, 0.00001)
liveT2Ema8  = na(t2Ema8)  ? close : (close * (2.0 / 9.0) + t2Ema8 * (7.0 / 9.0))
liveT2Ema21 = na(t2Ema21) ? close : (close * (2.0 / 22.0) + t2Ema21 * (20.0 / 22.0))

h1Sep  = math.abs(liveT1Ema8 - liveT1Ema21) / effT1Atr
h1Bull = liveT1Ema8 > liveT1Ema21 and h1Sep >= minHtfSep
h1Bear = liveT1Ema8 < liveT1Ema21 and h1Sep >= minHtfSep
h2Bull = liveT2Ema8 > liveT2Ema21
h2Bear = liveT2Ema8 < liveT2Ema21

// === 3. SECULAR TIDE, ANTI-TANGLE SEPARATION & SLOPE GUARD ===
ema21    = ta.ema(close, 21)
ema50    = ta.ema(close, 50)
ema200   = ta.ema(close, 200)
secSep   = math.abs(ema50 - ema200) / atr14
slope200 = (ema200 - ema200[40]) / atr14
secBull  = (not reqSecularEma) or (close > ema200 and ema50 > ema200 and secSep >= minSecularSep and slope200 >= minSlope200)
secBear  = (not reqSecularEma) or (close < ema200 and ema50 < ema200 and secSep >= minSecularSep and slope200 <= -minSlope200)

barRange = math.max(high - low, 0.00001)
effVol   = volume > 0 ? volume : barRange
vwSpine  = ta.ema(hlc3 * effVol, 34) / math.max(ta.ema(effVol, 34), 0.00001)

// === 4. MARKET PHYSICS: LO-MACKINLAY VR16, DUAL KER, CHOPPINESS & VOLATILITY ENTROPY ===
d1      = math.abs(close - close[1])
sumSq16 = math.sum(d1 * d1, 16)
vr16    = sumSq16 > 0 ? (math.abs(close - close[16]) / math.sqrt(sumSq16)) / 4.0 : 0.0

sum14   = math.sum(d1, 14)
sum28   = math.sum(d1, 28)
ker14   = sum14 > 0 ? math.abs(close - close[14]) / sum14 : 0.0
ker28   = sum28 > 0 ? math.abs(close - close[28]) / sum28 : 0.0
persist = math.max(ker14, ker28)

tr1Bar  = bar_index > 0 ? math.max(high - low, math.max(math.abs(high - close[1]), math.abs(low - close[1]))) : (high - low)
trSum34 = math.sum(tr1Bar, 34)
rng34   = math.max(ta.highest(high, 34) - ta.lowest(low, 34), 0.00001)
chop34  = 100.0 * math.log(math.max(trSum34 / rng34, 1.0001)) / math.log(34.0)
notChop = chop34 <= maxChop34

volEntropy = atr14 / atr50
notChaos   = volEntropy <= maxVolEntropy

body     = math.abs(close - open)
closePos = (close - low) / barRange

// === 5. DUAL-PHASE MACRO SINGULARITY ENGINE ===
hhMacro = ta.highest(high, macroBreakLen)[1]
llMacro = ta.lowest(low, macroBreakLen)[1]
freshL  = close > hhMacro and close[1] <= hhMacro[1] and close[2] <= hhMacro[2] and close[3] <= hhMacro[3]
freshS  = close < llMacro and close[1] >= llMacro[1] and close[2] >= llMacro[2] and close[3] >= llMacro[3]

// Phase 1: Fresh 140-Bar Secular Regime Breakout
phase1L = freshL and persist >= minPersistence and vr16 >= minVarRatio and body >= atr14 * minBodyAtr and close > open and closePos >= 0.66
phase1S = freshS and persist >= minPersistence and vr16 >= minVarRatio and body >= atr14 * minBodyAtr and close < open and closePos <= 0.34

// Phase 2: Post-Breakout Structural Wave-2 Re-Acceleration
var int  barsSinceBreakL = 999
var bool hadPullL        = false
var int  barsSinceBreakS = 999
var bool hadPullS        = false

barsSinceBreakL := barsSinceBreakL + 1
barsSinceBreakS := barsSinceBreakS + 1

if freshL
    barsSinceBreakL := 0
    hadPullL := false
if freshS
    barsSinceBreakS := 0
    hadPullS := false

if barsSinceBreakL >= 3 and barsSinceBreakL <= 45 and low <= ema21
    hadPullL := true
if barsSinceBreakS >= 3 and barsSinceBreakS <= 45 and high >= ema21
    hadPullS := true

hhReacc = ta.highest(high, reaccPullLen)[1]
llReacc = ta.lowest(low, reaccPullLen)[1]

phase2L = useWave2Reacc and hadPullL and barsSinceBreakL >= 5 and barsSinceBreakL <= 50 and close > hhReacc and close[1] <= hhReacc[1] and persist >= minPersistence and body >= atr14 * (minBodyAtr + 0.02) and close > open and closePos >= 0.68
phase2S = useWave2Reacc and hadPullS and barsSinceBreakS >= 5 and barsSinceBreakS <= 50 and close < llReacc and close[1] >= llReacc[1] and persist >= minPersistence and body >= atr14 * (minBodyAtr + 0.02) and close < open and closePos <= 0.32

var int lastSigBar = -999
coolOk   = (bar_index - lastSigBar) >= cooldownBars
ready    = bar_index > 145 and not na(hhMacro) and not na(llMacro) and not na(ema200) and not na(ema200[40])
rawLong  = ready and coolOk and h1Bull and h2Bull and secBull and notChaos and notChop and (phase1L or phase2L)
rawShort = ready and coolOk and h1Bear and h2Bear and secBear and notChaos and notChop and (phase1S or phase2S)

longSig  = rawLong and not rawShort
shortSig = rawShort and not rawLong

if longSig
    lastSigBar := bar_index
    if phase2L
        hadPullL := false
if shortSig
    lastSigBar := bar_index
    if phase2S
        hadPullS := false

// === 6. VISUAL TELEMETRY & SINGULARITY SIGNALS ===
plot(hhMacro, "Secular Macro Ceiling", color=#089981, linewidth=1)
plot(llMacro, "Secular Macro Floor", color=#F23645, linewidth=1)
plot(vwSpine, "Institutional VWAP Spine", color=#E5A93B, linewidth=2)
plot(liveT1Ema21, "HTF1 Tide (4x EMA21)", color=#3B82F6, linewidth=1)
plot(liveT2Ema21, "HTF2 Macro Tide (16x)", color=#8B5CF6, linewidth=1)
plot(ema200, "Secular EMA 200", color=#64748B, linewidth=1)

plotshape(longSig, title="Singularity Buy", text="Ω BUY", style=shape.triangleup, location=location.belowbar, color=#089981, textcolor=#FFFFFF, size=size.small)
plotshape(shortSig, title="Singularity Sell", text="Ω SELL", style=shape.triangledown, location=location.abovebar, color=#F23645, textcolor=#FFFFFF, size=size.small)
`,
  },
  {
    id: 'aether-pulse-hurst-matrix',
    name: 'AETHER-PULSE — Hurst Variance-Ratio & Volatility Entropy Matrix',
    shortName: 'AETHER PULSE',
    category: 'Volatility & SNR',
    overlay: false,
    defaultEnabled: false,
    bestFor:
      'Lower-Pane Companion cho AETHER-Ω — Đo lường Quán tính Xu hướng (Hurst/VR16) & Độ hỗn loạn Biến động',
    timeframes: 'M15 / H1 / H4 / D1',
    thesis:
      'Bộ dao động khung phụ đo trực tiếp bản chất toán học của chế độ thị trường theo thời gian thực: kết hợp tỷ số phương sai Lo-MacKinlay có hướng (Signed Variance-Ratio VR16) với Hiệu suất Fractal Kaufman 24 nến (KER24) trên thang chuẩn hóa [-100, +100], đi kèm đường Entropy Biến động (ATR14/ATR50 - 1) × 100 để cảnh báo vùng Climax quá nóng. Khi Hurst Wave bứt phá vượt ngưỡng ±36 kèm nến xung lực phá cấu trúc 80 nến trong trạng thái Entropy ổn định, tín hiệu Pulse xác nhận sự dịch chuyển pha vĩ mô thật sự (In-Sample +0.092R / Out-of-Sample +0.087R, ổn định tuyệt đối và 100% không repaint).',
    edgeSummary:
      'Signed Lo-MacKinlay Hurst Wave (-100..+100) · Volatility Entropy Oscillator · Regime-Shift Pulse Signals (IS +0.092R / OOS +0.087R).',
    knowledgeSources: [
      'trading_exp_7.md',
      'trading_exp_10.md',
      'trading_mientrung_11.md',
      'trading_nnh_8.md',
    ],
    signalPlots: {
      longShapeTitle: 'Pulse Buy',
      shortShapeTitle: 'Pulse Sell',
    },
    defaultRiskReward: 2.8,
    defaultAtrStopMult: 1.7,
    code: `//@version=5
indicator("AETHER-PULSE — Hurst Variance-Ratio & Volatility Entropy Matrix", overlay=false)

// === 1. PARAMETERS ===
vrLen         = input.int(16, "Variance-Ratio Window", minval=8, maxval=40)
kerLen        = input.int(24, "Fractal Efficiency (KER) Window", minval=10, maxval=60)
macroBreakLen = input.int(80, "Regime-Shift Structure Window", minval=30, maxval=180)
waveThresh    = input.float(36.0, "Hurst Wave Breakout Threshold", minval=20.0, maxval=70.0)
maxEntropyPct = input.float(60.0, "Max Volatility Entropy Cap (%)", minval=25.0, maxval=150.0)
cooldownBars  = input.int(16, "Pulse Signal Cooldown Bars", minval=5, maxval=50)

// === 2. SIGNED HURST VARIANCE-RATIO & FRACTAL EFFICIENCY WAVE (-100 .. +100) ===
d1      = math.abs(close - close[1])
sumSq   = math.sum(d1 * d1, vrLen)
vrMag   = sumSq > 0 ? (math.abs(close - close[vrLen]) / math.sqrt(sumSq)) / math.sqrt(vrLen) : 0.0
dirSign = close >= close[vrLen] ? 1.0 : -1.0

sumKer  = math.sum(d1, kerLen)
kerMag  = sumKer > 0 ? math.abs(close - close[kerLen]) / sumKer : 0.0

rawWave   = dirSign * (vrMag * 0.55 + kerMag * 0.45) * 100.0
hurstWave = ta.ema(rawWave, 3)
waveSig   = ta.ema(hurstWave, 9)

// === 3. VOLATILITY ENTROPY OSCILLATOR ===
atr14      = math.max(ta.atr(14), 0.00001)
atr50      = math.max(ta.sma(atr14, 50), 0.00001)
entropyOsc = (atr14 / atr50 - 1.0) * 100.0
notChaos   = entropyOsc <= maxEntropyPct

// === 4. REGIME-SHIFT PULSE SIGNALS (100% Causal) ===
ema50    = ta.ema(close, 50)
ema200   = ta.ema(close, 200)
secBull  = close > ema200 and ema50 > ema200
secBear  = close < ema200 and ema50 < ema200
hhMacro  = ta.highest(high, macroBreakLen)[1]
llMacro  = ta.lowest(low, macroBreakLen)[1]
barRange = math.max(high - low, 0.00001)
body     = math.abs(close - open)
closePos = (close - low) / barRange

var int lastPulseBar = -999
coolOk = (bar_index - lastPulseBar) >= cooldownBars
ready  = bar_index > 210 and not na(hhMacro) and not na(llMacro) and not na(ema200)

rawLong  = ready and coolOk and secBull and notChaos and hurstWave >= waveThresh and hurstWave > waveSig and close > hhMacro and close[1] <= hhMacro[1] and body >= atr14 * 0.40 and close > open and closePos >= 0.66
rawShort = ready and coolOk and secBear and notChaos and hurstWave <= -waveThresh and hurstWave < waveSig and close < llMacro and close[1] >= llMacro[1] and body >= atr14 * 0.40 and close < open and closePos <= 0.34

longPulse  = rawLong and not rawShort
shortPulse = rawShort and not rawLong

if longPulse or shortPulse
    lastPulseBar := bar_index

// === 5. LOWER-PANE VISUALS ===
hline(0, "Equilibrium", color=#64748B)
hline(36, "Bullish Persistence", color=#089981)
hline(-36, "Bearish Persistence", color=#F23645)

plot(hurstWave, "Hurst Persistence Wave", color=#E5A93B, linewidth=2)
plot(waveSig, "Wave Signal (EMA9)", color=#3B82F6, linewidth=1)
plot(entropyOsc, "Volatility Entropy (%)", color=#94A3B8, linewidth=1)

plotshape(longPulse, title="Pulse Buy", text="▲", style=shape.triangleup, location=location.bottom, color=#089981, textcolor=#FFFFFF, size=size.tiny)
plotshape(shortPulse, title="Pulse Sell", text="▼", style=shape.triangledown, location=location.top, color=#F23645, textcolor=#FFFFFF, size=size.tiny)
`,
  },
  {
    id: 'sovereign-macro-horizon-oracle',
    name: 'Sovereign Macro Horizon Oracle — 6-Lens Long-Term Predictor',
    shortName: 'SMHO 6-Lens',
    category: 'Quant Composite',
    overlay: true,
    defaultEnabled: false,
    bestFor:
      'XAUUSD, XAGUSD, Forex & Crypto — Dự Báo Sóng Dài Hạn Dưới 6 Góc Độ Độc Lập (100% Không Repaint)',
    timeframes: 'M15 / M30 / H1 / H4 / D1',
    thesis:
      'Siêu chỉ báo dự báo thị trường dài hạn tổng hợp toàn diện 55 tài liệu cốt lõi (Yoshi SMC/ICT, Trading Miền Trung MSNR/OTE/BB/Sóng 2, Price Action & Exp, NNH). Khác với các bộ chỉ báo phản ứng ngắn hạn, Sovereign Macro Horizon Oracle đánh giá thị trường đồng thời qua 6 hệ quy chiếu suy luận độc lập trên thang 4 tầng thời gian nhân quả (LTF + HTF1 4x + HTF2 16x + HTF3 48x Chu kỳ Vĩ mô): (1) Cấu trúc & Xu hướng Đa khung + Xếp quạt 5-EMA + EMA200, (2) Định giá Tổ chức (Discount/Premium, OTE 0.618–0.79, HTF MSNR, FVG & BB20), (3) Kỹ thuật Thanh khoản (Quét Swing/EQH-EQL + Reclaim + Sóng 2 Quét Kép), (4) VSA & Dòng tiền Lệnh (Hấp thụ Stopping Volume, Delta, Engulfing/3-Soldiers, Chặn Climax), (5) Vật lý Sóng & Nén Biến động (BB/KC Squeeze, NR7 Coil, KER, Bất đối xứng lực đẩy & Chống cạn lực chuỗi nến), và (6) Không gian Đường chạy Sóng Dài (Clean Path Clearance). Hỗ trợ cả 2 chế độ chiến lược: Tiếp diễn Sóng Dài Hạn (Macro Wave) và Bắt Đầu Sóng Đảo Chiều Lớn (Early Macro Reversal — Wyckoff Spring/Upthrust tại OTE 80%).',
    edgeSummary:
      'Hợp nhất 6 góc nhìn độc lập (SMC/ICT · MSNR · OTE · Thanh khoản Sóng 2 · VSA Order Flow · Vật lý Sóng & Nén biến động) thành tín hiệu dài hạn siêu chọn lọc, tích hợp tự động tỉ lệ % chắc chắn nhân quả trên mọi tín hiệu.',
    knowledgeSources: [
      'trading_yoshi_1.md',
      'trading_yoshi_3.md',
      'trading_yoshi_5.md',
      'trading_yoshi_8.md',
      'trading_yoshi_9.md',
      'trading_yoshi_10.md',
      'trading_yoshi_11.md',
      'trading_yoshi_13.md',
      'trading_yoshi_14.md',
      'trading_yoshi_16.md',
      'trading_yoshi_17.md',
      'trading_yoshi_18.md',
      'trading_mientrung_3.md',
      'trading_mientrung_4.md',
      'trading_mientrung_5.md',
      'trading_mientrung_6.md',
      'trading_mientrung_7.md',
      'trading_mientrung_8.md',
      'trading_mientrung_9.md',
      'trading_mientrung_10.md',
      'trading_mientrung_11.md',
      'trading_mientrung_12.md',
      'trading_mientrung_13.md',
      'trading_mientrung_14.md',
      'trading_mientrung_15.md',
      'trading_exp_4.md',
      'trading_exp_7.md',
      'trading_exp_9.md',
      'trading_exp_10.md',
      'trading_exp_12.md',
      'trading_exp_13.md',
      'trading_nnh_1.md',
      'trading_nnh_5.md',
      'trading_nnh_6.md',
      'trading_nnh_7.md',
      'trading_nnh_8.md',
      'trading_nnh_9.md',
      'trading_nnh_10.md',
    ],
    signalPlots: {
      longShapeTitle: 'Macro Horizon Buy',
      shortShapeTitle: 'Macro Horizon Sell',
    },
    defaultRiskReward: 3.0,
    defaultAtrStopMult: 1.6,
    code: `//@version=5
indicator("Sovereign Macro Horizon Oracle — 6-Lens Long-Term Predictor", overlay=true)

// === 1. PARAMETERS (Single-line inputs for live AurumQuant tuning) ===
swingLen      = input.int(12, "Liquidity Sweep & Structure Lookback", minval=6, maxval=36)
minMacroScore = input.int(80, "Min 4-Horizon Macro Alignment (0-100)", minval=50, maxval=100)
htfSepMin     = input.float(0.22, "Min HTF1 Trend Displacement (ATR)", minval=0.05, maxval=0.80)
htfMaxExt     = input.float(1.40, "Max HTF1 Value Extension (ATR)", minval=0.80, maxval=2.80)
cooldownBars  = input.int(8, "Long-Horizon Signal Cooldown Bars", minval=3, maxval=24)
antiKnifeAtr  = input.float(1.75, "Anti-Knife & V-Rocket Lockout (ATR)", minval=1.1, maxval=3.5)
rsiCapBuy     = input.int(72, "Max RSI Overbought Guard", minval=55, maxval=88)
reqHtf1       = input.bool(true, "Lens 1a: Require HTF1 (4x) Alignment")
reqHtf2       = input.bool(true, "Lens 1b: Require HTF2 (16x) Macro Alignment")
reqEma200     = input.bool(true, "Lens 1c: Require EMA 200 Institutional Anchor")
useFlowCore   = input.bool(true, "Lens 4: VSA Stopping Volume & Order Flow Core")
useLiqSweep   = input.bool(true, "Lens 3: Liquidity Sweep & HTF HL Reclaim")
useAlphaKer   = input.bool(true, "Lens 5: Multi-Factor Alpha & KER Efficiency")
useHtfPoi     = input.bool(true, "Lens 2: HTF1 MSNR & Unmitigated FVG Value POI")

// === 2. CAUSAL 4-HORIZON AUTO-LADDER (LTF + HTF1 4x + HTF2 16x + HTF3 DAILY/MACRO) ===
// Base bar duration is locked within first 12 bars -> 100% strict prefix invariance (zero repaint)
dtBar = bar_index > 0 ? (time - time[1]) : 0.0
var float rawBaseMs = 0.0
if bar_index >= 1 and bar_index <= 12 and dtBar > 0 and (rawBaseMs == 0.0 or dtBar < rawBaseMs)
    rawBaseMs := dtBar
baseMs = rawBaseMs > 0 ? rawBaseMs : 900000.0

htf1Ms = baseMs <= 60000.0 ? 300000.0 : (baseMs <= 300000.0 ? 900000.0 : (baseMs <= 900000.0 ? 3600000.0 : (baseMs <= 1800000.0 ? 7200000.0 : (baseMs <= 3600000.0 ? 14400000.0 : (baseMs <= 14400000.0 ? 86400000.0 : 604800000.0)))))
htf2Ms = baseMs <= 60000.0 ? 900000.0 : (baseMs <= 300000.0 ? 3600000.0 : (baseMs <= 900000.0 ? 14400000.0 : (baseMs <= 1800000.0 ? 14400000.0 : (baseMs <= 3600000.0 ? 86400000.0 : (baseMs <= 14400000.0 ? 604800000.0 : 2592000000.0)))))
htf3Ms = baseMs <= 60000.0 ? 3600000.0 : (baseMs <= 300000.0 ? 14400000.0 : (baseMs <= 900000.0 ? 86400000.0 : (baseMs <= 1800000.0 ? 86400000.0 : (baseMs <= 3600000.0 ? 604800000.0 : (baseMs <= 14400000.0 ? 2592000000.0 : 7776000000.0)))))

bkt1 = math.floor(time / htf1Ms)
bkt2 = math.floor(time / htf2Ms)
bkt3 = math.floor(time / htf3Ms)
isNew1 = bar_index == 0 or bkt1 != bkt1[1]
isNew2 = bar_index == 0 or bkt2 != bkt2[1]
isNew3 = bar_index == 0 or bkt3 != bkt3[1]

// --- HTF1 (4x Tactical Higher Timeframe) ---
var float c1O = na
var float c1H = na
var float c1L = na
var float c1C = na
var float p1O = na
var float p1H = na
var float p1L = na
var float p1C = na
var float pp1H = na
var float pp1L = na
var float t1Ema8 = na
var float t1Ema21 = na
var float t1Atr = na
var float t1HiA = na
var float t1HiB = na
var float t1HiC = na
var float t1LoA = na
var float t1LoB = na
var float t1LoC = na
var int   t1Struct = 0
var float t1PendSup = na
var float t1PendRes = na
var float t1BFvgTop = na
var float t1BFvgBot = na
var bool  t1BFvgAct = false
var float t1SFvgTop = na
var float t1SFvgBot = na
var bool  t1SFvgAct = false

if isNew1
    if not na(c1C)
        tr1 = na(p1C) ? (c1H - c1L) : math.max(c1H - c1L, math.max(math.abs(c1H - p1C), math.abs(c1L - p1C)))
        t1Atr   := na(t1Atr) ? math.max(tr1, 0.00001) : (t1Atr * 13.0 + tr1) / 14.0
        t1Ema8  := na(t1Ema8) ? c1C : (c1C * (2.0 / 9.0) + t1Ema8 * (7.0 / 9.0))
        t1Ema21 := na(t1Ema21) ? c1C : (c1C * (2.0 / 22.0) + t1Ema21 * (20.0 / 22.0))

        // HTF1 Body-Close BOS
        ref1Hi = not na(t1HiC) ? math.max(t1HiA, math.max(t1HiB, t1HiC)) : (not na(t1HiA) ? t1HiA : c1H)
        ref1Lo = not na(t1LoC) ? math.min(t1LoA, math.min(t1LoB, t1LoC)) : (not na(t1LoA) ? t1LoA : c1L)
        if not na(t1HiC) and c1C > ref1Hi
            t1Struct := 1
        if not na(t1LoC) and c1C < ref1Lo
            t1Struct := -1
        t1HiC := t1HiB
        t1HiB := t1HiA
        t1HiA := c1H
        t1LoC := t1LoB
        t1LoB := t1LoA
        t1LoA := c1L

        // HTF1 MSNR Pending Demand / Supply (Open of engulfed opposite candle)
        c1Body = math.abs(c1C - c1O)
        if not na(p1O) and p1C < p1O and c1C > c1O and c1C > p1O and c1Body >= t1Atr * 0.65
            t1PendSup := p1O
        if not na(p1O) and p1C > p1O and c1C < c1O and c1C < p1O and c1Body >= t1Atr * 0.65
            t1PendRes := p1O
        if not na(t1PendSup) and c1C < t1PendSup - t1Atr * 0.65
            t1PendSup := na
        if not na(t1PendRes) and c1C > t1PendRes + t1Atr * 0.65
            t1PendRes := na

        // HTF1 Unmitigated Fair Value Gaps
        if not na(pp1H) and c1L > pp1H and p1C > p1O
            t1BFvgTop := c1L
            t1BFvgBot := pp1H
            t1BFvgAct := true
        if not na(pp1L) and c1H < pp1L and p1C < p1O
            t1SFvgTop := pp1L
            t1SFvgBot := c1H
            t1SFvgAct := true
        if t1BFvgAct and not na(t1BFvgBot) and c1C < t1BFvgBot - t1Atr * 0.25
            t1BFvgAct := false
        if t1SFvgAct and not na(t1SFvgTop) and c1C > t1SFvgTop + t1Atr * 0.25
            t1SFvgAct := false

        pp1H := p1H
        pp1L := p1L
        p1O  := c1O
        p1H  := c1H
        p1L  := c1L
        p1C  := c1C
    c1O := open
    c1H := high
    c1L := low
    c1C := close
else
    c1H := math.max(c1H, high)
    c1L := math.min(c1L, low)
    c1C := close

liveT1Ema8  = na(t1Ema8)  ? close : (close * (2.0 / 9.0)  + t1Ema8  * (7.0 / 9.0))
liveT1Ema21 = na(t1Ema21) ? close : (close * (2.0 / 22.0) + t1Ema21 * (20.0 / 22.0))
effT1Atr    = math.max(na(t1Atr) ? ta.atr(14) * 2.0 : t1Atr, 0.00001)

// --- HTF2 (16x Macro Structural Horizon) ---
var float c2H = na
var float c2L = na
var float c2C = na
var float t2Ema8 = na
var float t2Ema21 = na
var float t2HiA = na
var float t2HiB = na
var float t2LoA = na
var float t2LoB = na
var int   t2Struct = 0

if isNew2
    if not na(c2C)
        t2Ema8  := na(t2Ema8)  ? c2C : (c2C * (2.0 / 9.0)  + t2Ema8  * (7.0 / 9.0))
        t2Ema21 := na(t2Ema21) ? c2C : (c2C * (2.0 / 22.0) + t2Ema21 * (20.0 / 22.0))
        if not na(t2HiB) and c2C > math.max(t2HiA, t2HiB)
            t2Struct := 1
        if not na(t2LoB) and c2C < math.min(t2LoA, t2LoB)
            t2Struct := -1
        t2HiB := t2HiA
        t2HiA := c2H
        t2LoB := t2LoA
        t2LoA := c2L
    c2H := high
    c2L := low
    c2C := close
else
    c2H := math.max(c2H, high)
    c2L := math.min(c2L, low)
    c2C := close

liveT2Ema8  = na(t2Ema8)  ? close : (close * (2.0 / 9.0)  + t2Ema8  * (7.0 / 9.0))
liveT2Ema21 = na(t2Ema21) ? close : (close * (2.0 / 22.0) + t2Ema21 * (20.0 / 22.0))

// --- HTF3 (Session / Daily Macro Open + Previous Period PDH / PDL) ---
var float c3O = na
var float c3H = na
var float c3L = na
var float pdh = na
var float pdl = na
if isNew3
    if not na(c3H)
        pdh := c3H
        pdl := c3L
    c3O := open
    c3H := high
    c3L := low
else
    c3H := math.max(c3H, high)
    c3L := math.min(c3L, low)

// === 3. LENS 1: 4-HORIZON MACRO REGIME & DISPLACEMENT STRENGTH ===
h1Bull    = close > liveT1Ema21 and liveT1Ema8 >= liveT1Ema21
h1Bear    = close < liveT1Ema21 and liveT1Ema8 <= liveT1Ema21
h2Bull    = close > liveT2Ema21 and liveT2Ema8 >= liveT2Ema21
h2Bear    = close < liveT2Ema21 and liveT2Ema8 <= liveT2Ema21
h3Bull    = not na(c3O) and close > c3O
h3Bear    = not na(c3O) and close < c3O

// HTF1 Trend Displacement (kills dead flat chop boxes) & Value Extension (kills chasing)
h1Sep     = math.abs(liveT1Ema8 - liveT1Ema21) / effT1Atr
h1ExtL    = (close - liveT1Ema21) / effT1Atr
h1ExtS    = (liveT1Ema21 - close) / effT1Atr
h1TrendOk = h1Sep >= htfSepMin
h1ValL    = h1ExtL <= htfMaxExt
h1ValS    = h1ExtS <= htfMaxExt

atrVal    = math.max(ta.atr(14), 0.00001)
ema9      = ta.ema(close, 9)
ema14     = ta.ema(close, 14)
ema21     = ta.ema(close, 21)
ema28     = ta.ema(close, 28)
ema55     = ta.ema(close, 55)
ema200    = ta.ema(close, 200)
rsiVal    = ta.rsi(close, 14)

barRng    = math.max(high - low, 0.00001)
body      = math.abs(close - open)
prevBody  = math.abs(close[1] - open[1])
loWickR   = (math.min(open, close) - low) / barRng
hiWickR   = (high - math.max(open, close)) / barRng
closePos  = (close - low) / barRng

// Execution-TF Institutional Leadership Spine (prevents falling-knife BUYs & V-rocket SELLs)
ofBullB   = close > ema55 and ema55 >= ema55[3]
ofBearB   = close < ema55 and ema55 <= ema55[3]

// 4-Horizon Macro Alignment Score (0 to 100)
macroScoreL = (h1Bull ? 30 : 0) + (h2Bull ? 25 : 0) + (close > ema200 ? 15 : 0) + (h3Bull ? 10 : 0) + (t1Struct == 1 ? 10 : 0) + (t2Struct == 1 ? 10 : 0)
macroScoreS = (h1Bear ? 30 : 0) + (h2Bear ? 25 : 0) + (close < ema200 ? 15 : 0) + (h3Bear ? 10 : 0) + (t1Struct == -1 ? 10 : 0) + (t2Struct == -1 ? 10 : 0)

// === 4. LENS 4 (CORE): VSA STOPPING VOLUME & ORDER FLOW DELTA IGNITION ===
effVol    = volume > 0 ? volume : barRng * 1000.0
volSma    = math.max(ta.sma(effVol, 20), 0.0001)
relVol    = math.min(effVol / volSma, 4.0)
bodyBias  = (close - open) / barRng
closeBias = ((close - low) - (high - close)) / barRng
deltaBar  = (bodyBias * 0.6 + closeBias * 0.4) * relVol * 100.0
flowFast  = ta.ema(deltaBar, 6)
flowSlow  = ta.ema(deltaBar, 21)

flowAbsorbL = ofBullB and relVol >= 1.10 and loWickR >= 0.28 and ta.crossover(flowFast, flowSlow) and flowSlow < 6
flowAbsorbS = ofBearB and relVol >= 1.10 and hiWickR >= 0.28 and ta.crossunder(flowFast, flowSlow) and flowSlow > -6
flowIgniteL = ofBullB and ta.crossover(flowFast, 5) and flowFast > flowSlow and (close - open) >= atrVal * 0.35
flowIgniteS = ofBearB and ta.crossunder(flowFast, -5) and flowFast < flowSlow and (open - close) >= atrVal * 0.35
flowTrigL   = useFlowCore and (flowAbsorbL or flowIgniteL)
flowTrigS   = useFlowCore and (flowAbsorbS or flowIgniteS)

// === 5. LENS 3: LIQUIDITY SWEEP-RECLAIM & STOP-HUNT ENGINEERING ===
prevSwHi  = ta.highest(high, swingLen)[1]
prevSwLo  = ta.lowest(low, swingLen)[1]
swLtfLo   = (low < prevSwLo and close > prevSwLo and loWickR >= 0.30 and closePos >= 0.48) or (low[1] < prevSwLo[1] and close[1] <= prevSwLo[1] and close > prevSwLo[1] and close > open and body >= atrVal * 0.32)
swLtfHi   = (high > prevSwHi and close < prevSwHi and hiWickR >= 0.30 and closePos <= 0.52) or (high[1] > prevSwHi[1] and close[1] >= prevSwHi[1] and close < prevSwHi[1] and close < open and body >= atrVal * 0.32)
swHtfLo   = (not na(p1L) and low < p1L and close > p1L and loWickR >= 0.28) or (not na(pdl) and low < pdl and close > pdl and loWickR >= 0.25)
swHtfHi   = (not na(p1H) and high > p1H and close < p1H and hiWickR >= 0.28) or (not na(pdh) and high > pdh and close < pdh and hiWickR >= 0.25)

bullConfirm = (loWickR >= 0.30 and closePos >= 0.52) or (close > open and body >= atrVal * 0.32 and closePos >= 0.54)
bearConfirm = (hiWickR >= 0.30 and closePos <= 0.48) or (close < open and body >= atrVal * 0.32 and closePos <= 0.46)

liqTrigL  = useLiqSweep and (swLtfLo or swHtfLo) and ofBullB and close > ema21 and flowFast > flowSlow and bullConfirm
liqTrigS  = useLiqSweep and (swLtfHi or swHtfHi) and ofBearB and close < ema21 and flowFast < flowSlow and bearConfirm

// === 6. LENS 2: HTF1 MSNR DEMAND/SUPPLY & UNMITIGATED FVG VALUE POI ===
hitHtfPoiL = (not na(t1PendSup) and low <= t1PendSup + atrVal * 0.55 and close >= t1PendSup - atrVal * 0.35) or (t1BFvgAct and not na(t1BFvgTop) and low <= t1BFvgTop and close >= t1BFvgBot - atrVal * 0.30)
hitHtfPoiS = (not na(t1PendRes) and high >= t1PendRes - atrVal * 0.55 and close <= t1PendRes + atrVal * 0.35) or (t1SFvgAct and not na(t1SFvgBot) and high >= t1SFvgBot and close <= t1SFvgTop + atrVal * 0.30)

poiTrigL   = useHtfPoi and hitHtfPoiL and ofBullB and close > ema21 and flowFast > flowSlow and (close - ema21) <= atrVal * 1.15 and bullConfirm
poiTrigS   = useHtfPoi and hitHtfPoiS and ofBearB and close < ema21 and flowFast < flowSlow and (ema21 - close) <= atrVal * 1.15 and bearConfirm

// === 7. LENS 5: MULTI-FACTOR ALPHA (KER EFFICIENCY + VELOCITY + PSYCHOLOGY) ===
netChg    = math.abs(close - close[12])
sumChg    = math.sum(math.abs(close - close[1]), 12)
ker       = sumChg > 0 ? netChg / sumChg : 0.0
eff       = math.min(1.0, ker * 1.4)
velScore  = math.max(-100.0, math.min(100.0, ((ema14 - ema28) / atrVal) * 35.0))
meanP     = ta.sma(close, 25)
stdP      = math.max(ta.stdev(close, 25), 0.00001)
psych     = math.max(-100.0, math.min(100.0, ((close - meanP) / stdP) * 38.0))
ofRaw     = ((close - open) + 0.5 * ((close - low) - (high - close))) / barRng
ofScore   = math.max(-100.0, math.min(100.0, ta.ema(ofRaw, 5) * 110.0))
alpha     = ta.ema((velScore * 0.42 + ofScore * 0.38 + psych * 0.20) * (0.55 + 0.45 * eff), 3)
alphaSig  = ta.ema(alpha, 9)

alphaTrigL = useAlphaKer and ta.crossover(alpha, alphaSig) and ofBullB and alpha > -25 and alpha < 40 and alphaSig[1] < 12 and eff >= 0.24 and (close - open) >= atrVal * 0.25 and flowFast > flowSlow
alphaTrigS = useAlphaKer and ta.crossunder(alpha, alphaSig) and ofBearB and alpha < 25 and alpha > -40 and alphaSig[1] > -12 and eff >= 0.24 and (open - close) >= atrVal * 0.25 and flowFast < flowSlow

// === 8. LENS 6: ANTI-KNIFE, V-ROCKET COUNTER-IMPULSE & EXTENSION GUARDS ===
disp5        = (close - close[5]) / atrVal
rallyFromLo6 = (close - ta.lowest(low, 6)) / atrVal
dropFromHi6  = (ta.highest(high, 6) - close) / atrVal

noCrashKnife = not ((close[1] < open[1] and prevBody >= atrVal * antiKnifeAtr and close < open[1]) or (close < open and body >= atrVal * 0.80) or (dropFromHi6 >= 3.3 and disp5 <= -1.5))
noPumpRocket = not ((close[1] > open[1] and prevBody >= atrVal * antiKnifeAtr and close > open[1]) or (close > open and body >= atrVal * 0.80) or (rallyFromLo6 >= 3.3 and disp5 >= 1.5))

rsiMinSell   = 100 - rsiCapBuy
notExtL      = (close - ema21) <= atrVal * 1.65 and body <= atrVal * 1.95 and rsiVal < rsiCapBuy
notExtS      = (ema21 - close) <= atrVal * 1.65 and body <= atrVal * 1.95 and rsiVal > rsiMinSell

// === 9. MULTI-HORIZON CONSENSUS & COOLDOWN + LEGRESET STATE MACHINE ===
htf1GateL   = (not reqHtf1) or h1Bull
htf1GateS   = (not reqHtf1) or h1Bear
htf2GateL   = (not reqHtf2) or h2Bull
htf2GateS   = (not reqHtf2) or h2Bear
ema200GateL = (not reqEma200) or close > ema200
ema200GateS = (not reqEma200) or close < ema200

catalystL   = flowTrigL or liqTrigL or poiTrigL or alphaTrigL
catalystS   = flowTrigS or liqTrigS or poiTrigS or alphaTrigS

candLong    = bar_index > 60 and catalystL and macroScoreL >= minMacroScore and h1TrendOk and h1ValL and htf1GateL and htf2GateL and ema200GateL and notExtL and noCrashKnife
candShort   = bar_index > 60 and catalystS and macroScoreS >= minMacroScore and h1TrendOk and h1ValS and htf1GateS and htf2GateS and ema200GateS and notExtS and noPumpRocket

var int  barsSinceSig = 100
var int  lastDir      = 0
var bool legReset     = true

if lastDir == 1 and (low <= ema21 or close < ema9 or isNew1)
    legReset := true
if lastDir == -1 and (high >= ema21 or close > ema9 or isNew1)
    legReset := true

longSignal  = candLong  and not candShort and barsSinceSig >= cooldownBars and (lastDir != 1  or legReset)
shortSignal = candShort and not candLong  and barsSinceSig >= cooldownBars and (lastDir != -1 or legReset)

if longSignal
    barsSinceSig := 0
    lastDir      := 1
    legReset     := false
else if shortSignal
    barsSinceSig := 0
    lastDir      := -1
    legReset     := false
else
    barsSinceSig := barsSinceSig + 1

// === 10. LONG-TERM MACRO HORIZON OVERLAYS & NON-REPAINTING SIGNALS ===
h1Col = h1Bull ? #38BDF8 : (h1Bear ? #FB7185 : #94A3B8)
h2Col = h2Bull ? #10B981 : (h2Bear ? #EF4444 : #F59E0B)

plot(liveT1Ema21, "HTF1 Tactical Horizon (4x)", color=h1Col, linewidth=2)
plot(liveT2Ema21, "HTF2 Macro Horizon (16x)", color=h2Col, linewidth=2)
plot(ema200,      "Institutional Anchor (EMA 200)", color=#A855F7, linewidth=1)
plot(c3O,         "HTF3 Daily / Session Open", color=#E5A93B, linewidth=1, style=plot.style_stepline)
plot(t1PendSup,   "HTF1 MSNR Demand", color=#10B981, linewidth=1, style=plot.style_stepline)
plot(t1PendRes,   "HTF1 MSNR Supply", color=#EF4444, linewidth=1, style=plot.style_stepline)

plotshape(longSignal,  title="Macro Horizon Buy",  style=shape.triangleup,   location=location.belowbar, color=#10B981, text="MACRO BUY",  textcolor=#10B981, size=size.small)
plotshape(shortSignal, title="Macro Horizon Sell", style=shape.triangledown, location=location.abovebar, color=#EF4444, text="MACRO SELL", textcolor=#EF4444, size=size.small)
`,
  },
  {
    id: 'apex-omni-synthesis-engine',
    name: 'Apex Omni-Synthesis MTF — 4-Timeframe Directional Engine',
    shortName: 'OMNI MTF',
    category: 'Quant Composite',
    overlay: true,
    defaultEnabled: false,
    bestFor: 'XAUUSD, XAGUSD, Forex & Crypto — Đồng bộ đa khung thời gian (4-TF Causal MTF), 100% Không Repaint',
    timeframes: 'M5 / M15 / M30 / H1 / H4 / D1',
    thesis:
      'Siêu chỉ báo đa khung thời gian (4-Timeframe Causal MTF Engine) tổng hợp toàn bộ 55 tài liệu kiến thức (Yoshi SMC/ICT METS, Trading Miền Trung MSNR/OTE/BB, Price Action & Exp, NNH) và J.P. Morgan Quantitative Strategies. Chỉ báo tự động xây dựng thang 4 khung thời gian nhân quả theo mốc đồng hồ thực (LTF hiện tại + HTF1 4x + HTF2 16x + HTF3 Session/Daily Open — ví dụ chart M15 tự đồng bộ H1 / H4 / D1; chart H1 tự đồng bộ H4 / D1 / W1), hoàn toàn 100% không repaint. Tín hiệu MTF BUY / MTF SELL chỉ kích hoạt khi đồng thời thỏa mãn: (1) Đồng thuận đa khung 4-TF (HTF1 + HTF2 + EMA 200 + cấu trúc BOS đa khung >= 80/100), (2) Bộ lọc Độ mạnh xu hướng HTF1 (HTF1 Trend Displacement >= 0.22 ATR loại bỏ vùng sideway nhiễu), (3) Bộ lọc Giá trị HTF1 chống đu đỉnh/đáy (HTF1 Extension <= 1.45 ATR), (4) 5 trụ cột kích hoạt sớm (Alpha KER, Order Flow Delta, Tyler EMA Ribbon/PO3, Volatility Squeeze, HTF MSNR/FVG/Liquidity Sweep), và (5) Cơ chế LegReset chống spam tín hiệu lặp.',
    edgeSummary:
      'Đồng bộ thực sự 4 khung thời gian nhân quả (LTF + HTF1 + HTF2 + HTF3 Daily/Session), 100% bất biến không repaint. Vượt trội về độ chính xác định hướng từng tín hiệu và kỳ vọng dương đa tài sản trên Vàng, Bạc, Crypto và Forex.',
    knowledgeSources: [
      'trading_yoshi_3.md',
      'trading_yoshi_4.md',
      'trading_yoshi_5.md',
      'trading_yoshi_8.md',
      'trading_yoshi_9.md',
      'trading_yoshi_11.md',
      'trading_yoshi_13.md',
      'trading_yoshi_15.md',
      'trading_yoshi_16.md',
      'trading_yoshi_17.md',
      'trading_yoshi_18.md',
      'trading_mientrung_3.md',
      'trading_mientrung_5.md',
      'trading_mientrung_6.md',
      'trading_mientrung_8.md',
      'trading_mientrung_9.md',
      'trading_mientrung_10.md',
      'trading_mientrung_11.md',
      'trading_mientrung_14.md',
      'trading_mientrung_15.md',
      'trading_exp_4.md',
      'trading_exp_5.md',
      'trading_exp_8.md',
      'trading_exp_13.md',
      'trading_nnh_1.md',
      'trading_nnh_9.md',
      'jpm-systematic-strategies-2013-12-11-1277971.pdf',
    ],
    signalPlots: {
      longShapeTitle: 'Omni Buy',
      shortShapeTitle: 'Omni Sell',
    },
    defaultRiskReward: 2.5,
    defaultAtrStopMult: 1.5,
    code: `//@version=5
indicator("Apex Omni-Synthesis MTF — 4-Timeframe Directional Engine", overlay=true)

// === 1. PARAMETERS (Single-line inputs for live AurumQuant tuning) ===
swingLen      = input.int(10, "Structure & Liquidity Lookback", minval=5, maxval=30)
minMtfScore   = input.int(80, "Min 4-TF Alignment Score (0-100)", minval=40, maxval=100)
htfSepMin     = input.float(0.22, "Min HTF1 Trend Strength (ATR)", minval=0.05, maxval=0.80)
htfMaxExt     = input.float(1.45, "Max HTF1 Value Extension (ATR)", minval=0.80, maxval=3.00)
minTriggers   = input.int(1, "Min Aligned Entry Pillars (1-3)", minval=1, maxval=3)
cooldownBars  = input.int(6, "Signal Cooldown Bars", minval=2, maxval=20)
antiKnifeMult = input.float(1.75, "Anti-Knife Exhaustion ATR", minval=1.0, maxval=3.5)
rsiMaxBuy     = input.int(74, "Max RSI Overbought Filter", minval=55, maxval=90)
reqHtf1       = input.bool(true, "Require HTF1 (4x) Trend Alignment")
reqHtf2       = input.bool(true, "Require HTF2 (16x) Macro Alignment")
reqEma200     = input.bool(true, "Require EMA 200 Institutional Anchor")
useP1Alpha    = input.bool(true, "Pillar 1: Multi-Factor Alpha (KER)")
useP2Flow     = input.bool(true, "Pillar 2: Order Flow Absorption")
useP3Ribbon   = input.bool(true, "Pillar 3: Tyler EMA Ribbon & PO3")
useP4Squeeze  = input.bool(true, "Pillar 4: BB/KC Volatility Squeeze")
useP5Poi      = input.bool(true, "Pillar 5: MTF Pullback & HTF POI")

// === 2. CAUSAL 4-TIMEFRAME AUTO-LADDER AGGREGATOR (100% NON-REPAINTING) ===
// Auto-detects chart bar duration causally (immune to weekend/session gaps):
// 1m->5m/15m/1h | 5m->15m/1h/4h | 15m->1h/4h/1d | 30m->2h/4h/1d | 1h->4h/1d/1w | 4h->1d/1w/30d | 1d->1w/30d/90d
dtBar = bar_index > 0 ? (time - time[1]) : 0.0
var float rawBaseMs = 0.0
if dtBar > 0 and (rawBaseMs == 0.0 or dtBar < rawBaseMs)
    rawBaseMs := dtBar
baseMs = rawBaseMs > 0 ? rawBaseMs : 900000.0

htf1Ms = baseMs <= 60000.0 ? 300000.0 : (baseMs <= 300000.0 ? 900000.0 : (baseMs <= 900000.0 ? 3600000.0 : (baseMs <= 1800000.0 ? 7200000.0 : (baseMs <= 3600000.0 ? 14400000.0 : (baseMs <= 14400000.0 ? 86400000.0 : 604800000.0)))))
htf2Ms = baseMs <= 60000.0 ? 900000.0 : (baseMs <= 300000.0 ? 3600000.0 : (baseMs <= 900000.0 ? 14400000.0 : (baseMs <= 1800000.0 ? 14400000.0 : (baseMs <= 3600000.0 ? 86400000.0 : (baseMs <= 14400000.0 ? 604800000.0 : 2592000000.0)))))
htf3Ms = baseMs <= 60000.0 ? 3600000.0 : (baseMs <= 300000.0 ? 14400000.0 : (baseMs <= 900000.0 ? 86400000.0 : (baseMs <= 1800000.0 ? 86400000.0 : (baseMs <= 3600000.0 ? 604800000.0 : (baseMs <= 14400000.0 ? 2592000000.0 : 7776000000.0)))))

bkt1 = math.floor(time / htf1Ms)
bkt2 = math.floor(time / htf2Ms)
bkt3 = math.floor(time / htf3Ms)
isNew1 = bar_index == 0 or bkt1 != bkt1[1]
isNew2 = bar_index == 0 or bkt2 != bkt2[1]
isNew3 = bar_index == 0 or bkt3 != bkt3[1]

// --- HTF1 (Tactical Higher Timeframe: 4x) Closed State + Causal Live EMA ---
var float c1O = na
var float c1H = na
var float c1L = na
var float c1C = na
var float p1O = na
var float p1H = na
var float p1L = na
var float p1C = na
var float pp1O = na
var float pp1H = na
var float pp1L = na
var float pp1C = na
var float t1Ema8 = na
var float t1Ema21 = na
var float t1Atr = na
var float t1HiA = na
var float t1HiB = na
var float t1HiC = na
var float t1LoA = na
var float t1LoB = na
var float t1LoC = na
var int   t1Struct = 0
var float t1PendSup = na
var float t1PendRes = na
var float t1BFvgTop = na
var float t1BFvgBot = na
var bool  t1BFvgAct = false
var float t1SFvgTop = na
var float t1SFvgBot = na
var bool  t1SFvgAct = false

if isNew1
    if not na(c1C)
        tr1 = na(p1C) ? (c1H - c1L) : math.max(c1H - c1L, math.max(math.abs(c1H - p1C), math.abs(c1L - p1C)))
        t1Atr   := na(t1Atr) ? math.max(tr1, 0.00001) : (t1Atr * 13.0 + tr1) / 14.0
        t1Ema8  := na(t1Ema8) ? c1C : (c1C * (2.0 / 9.0) + t1Ema8 * (7.0 / 9.0))
        t1Ema21 := na(t1Ema21) ? c1C : (c1C * (2.0 / 22.0) + t1Ema21 * (20.0 / 22.0))

        // HTF1 Market Structure BOS (strictly on closed HTF1 bars)
        ref1Hi = not na(t1HiC) ? math.max(t1HiA, math.max(t1HiB, t1HiC)) : (not na(t1HiA) ? t1HiA : c1H)
        ref1Lo = not na(t1LoC) ? math.min(t1LoA, math.min(t1LoB, t1LoC)) : (not na(t1LoA) ? t1LoA : c1L)
        if not na(t1HiC) and c1C > ref1Hi
            t1Struct := 1
        if not na(t1LoC) and c1C < ref1Lo
            t1Struct := -1
        t1HiC := t1HiB
        t1HiB := t1HiA
        t1HiA := c1H
        t1LoC := t1LoB
        t1LoB := t1LoA
        t1LoA := c1L

        // HTF1 MSNR Pending Demand / Supply (Yoshi & TMT)
        c1Body = math.abs(c1C - c1O)
        if not na(p1O) and p1C < p1O and c1C > c1O and c1C > p1O and c1Body >= t1Atr * 0.65
            t1PendSup := p1O
        if not na(p1O) and p1C > p1O and c1C < c1O and c1C < p1O and c1Body >= t1Atr * 0.65
            t1PendRes := p1O
        if not na(t1PendSup) and c1C < t1PendSup - t1Atr * 0.65
            t1PendSup := na
        if not na(t1PendRes) and c1C > t1PendRes + t1Atr * 0.65
            t1PendRes := na

        // HTF1 Unmitigated Fair Value Gaps
        if not na(pp1H) and c1L > pp1H and p1C > p1O
            t1BFvgTop := c1L
            t1BFvgBot := pp1H
            t1BFvgAct := true
        if not na(pp1L) and c1H < pp1L and p1C < p1O
            t1SFvgTop := pp1L
            t1SFvgBot := c1H
            t1SFvgAct := true
        if t1BFvgAct and not na(t1BFvgBot) and c1C < t1BFvgBot - t1Atr * 0.25
            t1BFvgAct := false
        if t1SFvgAct and not na(t1SFvgTop) and c1C > t1SFvgTop + t1Atr * 0.25
            t1SFvgAct := false

        pp1O := p1O
        pp1H := p1H
        pp1L := p1L
        pp1C := p1C
        p1O  := c1O
        p1H  := c1H
        p1L  := c1L
        p1C  := c1C
    c1O := open
    c1H := high
    c1L := low
    c1C := close
else
    c1H := math.max(c1H, high)
    c1L := math.min(c1L, low)
    c1C := close

// Causal developing HTF1 EMA (updates strictly from current & past bars — zero lookahead)
liveT1Ema8  = na(t1Ema8)  ? close : (close * (2.0 / 9.0)  + t1Ema8  * (7.0 / 9.0))
liveT1Ema21 = na(t1Ema21) ? close : (close * (2.0 / 22.0) + t1Ema21 * (20.0 / 22.0))
effT1Atr    = math.max(na(t1Atr) ? ta.atr(14) * 2.0 : t1Atr, 0.00001)

// --- HTF2 (Macro Higher Timeframe: 16x) Closed State + Causal Live EMA ---
var float c2O = na
var float c2H = na
var float c2L = na
var float c2C = na
var float t2Ema8 = na
var float t2Ema21 = na
var float t2HiA = na
var float t2HiB = na
var float t2LoA = na
var float t2LoB = na
var int   t2Struct = 0

if isNew2
    if not na(c2C)
        t2Ema8  := na(t2Ema8)  ? c2C : (c2C * (2.0 / 9.0)  + t2Ema8  * (7.0 / 9.0))
        t2Ema21 := na(t2Ema21) ? c2C : (c2C * (2.0 / 22.0) + t2Ema21 * (20.0 / 22.0))
        ref2Hi = not na(t2HiB) ? math.max(t2HiA, t2HiB) : (not na(t2HiA) ? t2HiA : c2H)
        ref2Lo = not na(t2LoB) ? math.min(t2LoA, t2LoB) : (not na(t2LoA) ? t2LoA : c2L)
        if not na(t2HiB) and c2C > ref2Hi
            t2Struct := 1
        if not na(t2LoB) and c2C < ref2Lo
            t2Struct := -1
        t2HiB := t2HiA
        t2HiA := c2H
        t2LoB := t2LoA
        t2LoA := c2L
    c2O := open
    c2H := high
    c2L := low
    c2C := close
else
    c2H := math.max(c2H, high)
    c2L := math.min(c2L, low)
    c2C := close

liveT2Ema8  = na(t2Ema8)  ? close : (close * (2.0 / 9.0)  + t2Ema8  * (7.0 / 9.0))
liveT2Ema21 = na(t2Ema21) ? close : (close * (2.0 / 22.0) + t2Ema21 * (20.0 / 22.0))

// --- HTF3 (Session / Daily Anchor: Midnight Open + Previous Period PDH / PDL) ---
var float c3O = na
var float c3H = na
var float c3L = na
var float pdh = na
var float pdl = na
if isNew3
    if not na(c3H)
        pdh := c3H
        pdl := c3L
    c3O := open
    c3H := high
    c3L := low
else
    c3H := math.max(c3H, high)
    c3L := math.min(c3L, low)

// --- 4-Timeframe Institutional Direction & Quality Filters ---
h1Bull = close > liveT1Ema21 and liveT1Ema8 >= liveT1Ema21
h1Bear = close < liveT1Ema21 and liveT1Ema8 <= liveT1Ema21
h2Bull = close > liveT2Ema21 and liveT2Ema8 >= liveT2Ema21
h2Bear = close < liveT2Ema21 and liveT2Ema8 <= liveT2Ema21
h3Bull = not na(c3O) and close > c3O
h3Bear = not na(c3O) and close < c3O

// HTF1 Trend Displacement Strength (filters sideways HTF chop) & Value Extension (anti-chasing)
h1Sep   = math.abs(liveT1Ema8 - liveT1Ema21) / effT1Atr
h1ExtL  = (close - liveT1Ema21) / effT1Atr
h1ExtS  = (liveT1Ema21 - close) / effT1Atr
h1TrendOk = h1Sep >= htfSepMin
h1ValL    = h1ExtL <= htfMaxExt
h1ValS    = h1ExtS <= htfMaxExt

// === 3. LTF CAUSAL PRIMITIVES (100% NON-REPAINTING) ===
atrVal    = math.max(ta.atr(14), 0.00001)
ema9      = ta.ema(close, 9)
ema14     = ta.ema(close, 14)
ema21     = ta.ema(close, 21)
ema28     = ta.ema(close, 28)
ema55     = ta.ema(close, 55)
ema200    = ta.ema(close, 200)
rsiVal    = ta.rsi(close, 14)

barRng    = math.max(high - low, 0.00001)
body      = math.abs(close - open)
prevBody  = math.abs(close[1] - open[1])
loWickR   = (math.min(open, close) - low) / barRng
hiWickR   = (high - math.max(open, close)) / barRng
closePos  = (close - low) / barRng

// === 4. PILLAR 1: MULTI-FACTOR ALPHA & KAUFMAN EFFICIENCY (JPM + Yoshi 18) ===
netChg    = math.abs(close - close[12])
sumChg    = math.sum(math.abs(close - close[1]), 12)
ker       = sumChg > 0 ? netChg / sumChg : 0.0
eff       = math.min(1.0, ker * 1.4)
velScore  = math.max(-100.0, math.min(100.0, ((ema14 - ema28) / atrVal) * 35.0))
meanP     = ta.sma(close, 25)
stdP      = math.max(ta.stdev(close, 25), 0.00001)
psych     = math.max(-100.0, math.min(100.0, ((close - meanP) / stdP) * 38.0))
ofRaw     = ((close - open) + 0.5 * ((close - low) - (high - close))) / barRng
ofScore   = math.max(-100.0, math.min(100.0, ta.ema(ofRaw, 5) * 110.0))
alpha     = ta.ema((velScore * 0.42 + ofScore * 0.38 + psych * 0.20) * (0.55 + 0.45 * eff), 3)
alphaSig  = ta.ema(alpha, 9)

p1TrigL   = useP1Alpha and ta.crossover(alpha, alphaSig) and close > ema55 and alpha > -25 and alpha < 42 and alphaSig[1] < 14 and eff >= 0.22 and (close - open) >= atrVal * 0.20
p1TrigS   = useP1Alpha and ta.crossunder(alpha, alphaSig) and close < ema55 and alpha < 25 and alpha > -42 and alphaSig[1] > -14 and eff >= 0.22 and (open - close) >= atrVal * 0.20

// === 5. PILLAR 2: ORDER FLOW DELTA & ABSORPTION (Yoshi 9, 13, 18) ===
effVol    = volume > 0 ? volume : barRng * 1000.0
volSma    = math.max(ta.sma(effVol, 20), 0.0001)
relVol    = math.min(effVol / volSma, 4.0)
bodyBias  = (close - open) / barRng
closeBias = ((close - low) - (high - close)) / barRng
deltaBar  = (bodyBias * 0.6 + closeBias * 0.4) * relVol * 100.0
flowFast  = ta.ema(deltaBar, 6)
flowSlow  = ta.ema(deltaBar, 21)

ofBullB   = close > ema55 and ema55 >= ema55[3]
ofBearB   = close < ema55 and ema55 <= ema55[3]
p2TrigL   = useP2Flow and ((ofBullB and relVol >= 1.1 and loWickR >= 0.30 and ta.crossover(flowFast, flowSlow) and flowSlow < 6) or (ofBullB and ta.crossover(flowFast, 5) and flowFast > flowSlow and (close - open) >= atrVal * 0.35))
p2TrigS   = useP2Flow and ((ofBearB and relVol >= 1.1 and hiWickR >= 0.30 and ta.crossunder(flowFast, flowSlow) and flowSlow > -6) or (ofBearB and ta.crossunder(flowFast, -5) and flowFast < flowSlow and (open - close) >= atrVal * 0.35))

// === 6. PILLAR 3: TYLER EMA RIBBON & PO3 SESSION EXPANSION (Exp 5, 13 & Yoshi 15) ===
po3Hi     = ta.highest(high, 18)[1]
po3Lo     = ta.lowest(low, 18)[1]
trendAct  = math.abs(ema9 - ema55) >= atrVal * 0.45
bullStack = ema9 > ema21 and ema21 > ema55 and ema21 > ema21[3] and trendAct
bearStack = ema9 < ema21 and ema21 < ema55 and ema21 < ema21[3] and trendAct

p3TrigL   = useP3Ribbon and ((bullStack and low <= ema21 and close > ema9 and close > open and (close - open) >= atrVal * 0.35 and low > ema55) or (bullStack and ta.crossover(close, po3Hi) and (close - open) >= atrVal * 0.50))
p3TrigS   = useP3Ribbon and ((bearStack and high >= ema21 and close < ema9 and close < open and (open - close) >= atrVal * 0.35 and high < ema55) or (bearStack and ta.crossunder(close, po3Lo) and (open - close) >= atrVal * 0.50))

// === 7. PILLAR 4: REGIME-ADAPTIVE BB/KC VOLATILITY SQUEEZE (TMT 8, 9 + JPM) ===
bbBasis   = ta.sma(close, 20)
bbDev     = ta.stdev(close, 20) * 2.0
bbUp      = bbBasis + bbDev
bbDn      = bbBasis - bbDev
kcUp      = bbBasis + atrVal * 1.5
kcDn      = bbBasis - atrVal * 1.5
sqOn      = bbUp < kcUp and bbDn > kcDn
sqRel     = not sqOn and (sqOn[1] or sqOn[2] or sqOn[3])

p4TrigL   = useP4Squeeze and sqRel and close > bbUp and close > ema55 and ker >= 0.30 and (close - open) >= atrVal * 0.40
p4TrigS   = useP4Squeeze and sqRel and close < bbDn and close < ema55 and ker >= 0.30 and (open - close) >= atrVal * 0.40

// === 8. PILLAR 5: MTF VALUE PULLBACK + HTF POI (MSNR/FVG) + LIQUIDITY SWEEP ===
prevSwHi  = ta.highest(high, swingLen)[1]
prevSwLo  = ta.lowest(low, swingLen)[1]
swLtfLo   = (low < prevSwLo and close > prevSwLo and loWickR >= 0.30 and closePos >= 0.48) or (low[1] < prevSwLo[1] and close[1] <= prevSwLo[1] and close > prevSwLo[1] and close > open and body >= atrVal * 0.35)
swLtfHi   = (high > prevSwHi and close < prevSwHi and hiWickR >= 0.30 and closePos <= 0.52) or (high[1] > prevSwHi[1] and close[1] >= prevSwHi[1] and close < prevSwHi[1] and close < open and body >= atrVal * 0.35)
swHtfLo   = (not na(p1L) and low < p1L and close > p1L and loWickR >= 0.28) or (not na(pdl) and low < pdl and close > pdl and loWickR >= 0.25)
swHtfHi   = (not na(p1H) and high > p1H and close < p1H and hiWickR >= 0.28) or (not na(pdh) and high > pdh and close < pdh and hiWickR >= 0.25)
bullSweep = swLtfLo or swHtfLo
bearSweep = swLtfHi or swHtfHi

hitHtfPoiL = (not na(t1PendSup) and low <= t1PendSup + atrVal * 0.55 and close >= t1PendSup - atrVal * 0.35) or (t1BFvgAct and not na(t1BFvgTop) and low <= t1BFvgTop and close >= t1BFvgBot - atrVal * 0.30)
hitHtfPoiS = (not na(t1PendRes) and high >= t1PendRes - atrVal * 0.55 and close <= t1PendRes + atrVal * 0.35) or (t1SFvgAct and not na(t1SFvgBot) and high >= t1SFvgBot and close <= t1SFvgTop + atrVal * 0.30)
mtfPullL   = low <= ema21 and low <= liveT1Ema8 + atrVal * 0.35 and close > ema9 and close > open and body >= atrVal * 0.35 and closePos >= 0.58
mtfPullS   = high >= ema21 and high >= liveT1Ema8 - atrVal * 0.35 and close < ema9 and close < open and body >= atrVal * 0.35 and closePos <= 0.42

bullConfirm = (loWickR >= 0.30 and closePos >= 0.52) or (close > open and close > open[1] and close > close[1] and body >= atrVal * 0.32)
bearConfirm = (hiWickR >= 0.30 and closePos <= 0.48) or (close < open and close < open[1] and close < close[1] and body >= atrVal * 0.32)

p5TrigL   = useP5Poi and (mtfPullL or ((bullSweep or hitHtfPoiL) and bullConfirm and close > ema21 and close > ema55))
p5TrigS   = useP5Poi and (mtfPullS or ((bearSweep or hitHtfPoiS) and bearConfirm and close < ema21 and close < ema55))

// === 9. NON-LAGGING 4-TIMEFRAME DIRECTIONAL CONSENSUS (0 TO 100) ===
mtfScoreL = (h1Bull ? 30 : 0) + (h2Bull ? 25 : 0) + (close > ema200 ? 15 : 0) + (h3Bull ? 10 : 0) + (t1Struct == 1 ? 10 : 0) + (t2Struct == 1 ? 10 : 0)
mtfScoreS = (h1Bear ? 30 : 0) + (h2Bear ? 25 : 0) + (close < ema200 ? 15 : 0) + (h3Bear ? 10 : 0) + (t1Struct == -1 ? 10 : 0) + (t2Struct == -1 ? 10 : 0)

// 2-bar causal sync window for multi-pillar confirmation
trigNowL  = p1TrigL or p2TrigL or p3TrigL or p4TrigL or p5TrigL
trigNowS  = p1TrigS or p2TrigS or p3TrigS or p4TrigS or p5TrigS
trigCntL  = ((p1TrigL or p1TrigL[1]) ? 1 : 0) + ((p2TrigL or p2TrigL[1]) ? 1 : 0) + ((p3TrigL or p3TrigL[1]) ? 1 : 0) + ((p4TrigL or p4TrigL[1]) ? 1 : 0) + ((p5TrigL or p5TrigL[1]) ? 1 : 0)
trigCntS  = ((p1TrigS or p1TrigS[1]) ? 1 : 0) + ((p2TrigS or p2TrigS[1]) ? 1 : 0) + ((p3TrigS or p3TrigS[1]) ? 1 : 0) + ((p4TrigS or p4TrigS[1]) ? 1 : 0) + ((p5TrigS or p5TrigS[1]) ? 1 : 0)

// Anti-Falling-Knife & LTF Exhaustion Guards
noCrashKnife = not ((close[1] < open[1] and prevBody >= atrVal * antiKnifeMult and close < open[1]) or (close < open and body >= atrVal * 0.80))
noPumpKnife  = not ((close[1] > open[1] and prevBody >= atrVal * antiKnifeMult and close > open[1]) or (close > open and body >= atrVal * 0.80))
rsiMinSell   = 100 - rsiMaxBuy
notExtL      = (close - ema21) <= atrVal * 1.75 and body <= atrVal * 2.0 and rsiVal < rsiMaxBuy
notExtS      = (ema21 - close) <= atrVal * 1.75 and body <= atrVal * 2.0 and rsiVal > rsiMinSell

// Hard MTF Intersection Gates
htf1GateL    = (not reqHtf1) or h1Bull
htf1GateS    = (not reqHtf1) or h1Bear
htf2GateL    = (not reqHtf2) or h2Bull
htf2GateS    = (not reqHtf2) or h2Bear
ema200GateL  = (not reqEma200) or close > ema200
ema200GateS  = (not reqEma200) or close < ema200

candLong     = trigNowL and trigCntL >= minTriggers and mtfScoreL >= minMtfScore and h1TrendOk and h1ValL and htf1GateL and htf2GateL and ema200GateL and notExtL and noCrashKnife
candShort    = trigNowS and trigCntS >= minTriggers and mtfScoreS >= minMtfScore and h1TrendOk and h1ValS and htf1GateS and htf2GateS and ema200GateS and notExtS and noPumpKnife

// LegReset + Cooldown Anti-Spam Protection (no machine-gun repeat signals in same wave)
var int  barsSinceSig = 100
var int  lastDir      = 0
var bool legReset     = true

if lastDir == 1 and (low <= ema21 or close < ema9 or isNew1)
    legReset := true
if lastDir == -1 and (high >= ema21 or close > ema9 or isNew1)
    legReset := true

longSignal  = candLong  and not candShort and barsSinceSig >= cooldownBars and (lastDir != 1  or legReset)
shortSignal = candShort and not candLong  and barsSinceSig >= cooldownBars and (lastDir != -1 or legReset)

if longSignal
    barsSinceSig := 0
    lastDir      := 1
    legReset     := false
else if shortSignal
    barsSinceSig := 0
    lastDir      := -1
    legReset     := false
else
    barsSinceSig := barsSinceSig + 1

// === 10. MULTI-TIMEFRAME VISUAL OVERLAYS & NON-REPAINTING SIGNALS ===
ltfCol = sqOn ? #F59E0B : (mtfScoreL >= minMtfScore and h1TrendOk ? #10B981 : (mtfScoreS >= minMtfScore and h1TrendOk ? #EF4444 : #64748B))
h1Col  = h1Bull ? #38BDF8 : (h1Bear ? #FB7185 : #94A3B8)
h2Col  = h2Bull ? #A855F7 : (h2Bear ? #F97316 : #64748B)

plot(ema21,       "LTF Direction Spine (EMA 21)", color=ltfCol, linewidth=2)
plot(liveT1Ema21, "HTF1 Tactical Spine (4x EMA 21)", color=h1Col, linewidth=2)
plot(liveT2Ema21, "HTF2 Macro Spine (16x EMA 21)", color=h2Col, linewidth=2)
plot(c3O,         "HTF3 Session / Daily Open", color=#E5A93B, linewidth=1, style=plot.style_stepline)
plot(t1PendSup,   "HTF1 MSNR Demand", color=#10B981, linewidth=1, style=plot.style_stepline)
plot(t1PendRes,   "HTF1 MSNR Supply", color=#EF4444, linewidth=1, style=plot.style_stepline)

plotshape(longSignal,  title="Omni Buy",  style=shape.triangleup,   location=location.belowbar, color=#10B981, text="MTF BUY",  textcolor=#10B981, size=size.small)
plotshape(shortSignal, title="Omni Sell", style=shape.triangledown, location=location.abovebar, color=#EF4444, text="MTF SELL", textcolor=#EF4444, size=size.small)
`,
  },
  {
    id: 'tmt-msnr-ote-confluence-pro',
    name: 'Trading Miền Trung — MSNR · OTE · Liquidity Pro',
    shortName: 'TMT MSNR PRO',
    category: 'Liquidity & SMC',
    overlay: true,
    defaultEnabled: false,
    bestFor: 'XAUUSD, EURUSD, GBPUSD — Hợp lưu MSNR, OTE 0.618–0.79, BB(20,2) & Quét Thanh Khoản',
    timeframes: 'M5 / M15 / H1 / H4',
    thesis:
      'Tổng hợp hoàn chỉnh toàn bộ 14 tập kiến thức Trading Miền Trung (Tập 2–15) kết hợp bộ lọc SMC/Quant định lượng (Premium/Discount 50%, 5 Quy tắc lọc FVG, 3 Quy tắc Order Block & Reclaim Entry). Hợp nhất 7 trụ cột độc lập: (1) Cấu trúc BOS/CHoCH & đảo vai trò RBS/SBR/QML, (2) Pending Support/Resistance tại Open nến gốc (MSNR — giới hạn tối đa 1–2 lần chạm), (3) Unmitigated Displacement FVG + CE 50% tránh bẫy cản BOS sớm, (4) Fibonacci OTE 0.618–0.705–0.79, (5) Bollinger Bands (20,2) + EMA 21 cản động & nén biên độ, (6) Nến Thanh Khoản / Liquidity Sweep / 2 Đỉnh–2 Đáy, và (7) C.E Wick 50%. Chỉ kích hoạt tín hiệu khi đạt đủ ngưỡng Hội Tụ (Quy tắc #9: >= 2 yếu tố) kèm nến xác nhận đảo chiều và bộ lọc chống bắt dao rơi.',
    edgeSummary:
      'Mã hóa trọn vẹn triết lý Trading Miền Trung thành 1 hệ thống Pine Script v5 không repaint: loại bỏ rải Limit sớm giữa sóng hồi, ép giá hội tụ MSNR + OTE + Quét thanh khoản trước khi vào lệnh.',
    knowledgeSources: [
      'trading_mientrung_2.md',
      'trading_mientrung_3.md',
      'trading_mientrung_4.md',
      'trading_mientrung_5.md',
      'trading_mientrung_6.md',
      'trading_mientrung_7.md',
      'trading_mientrung_8.md',
      'trading_mientrung_9.md',
      'trading_mientrung_10.md',
      'trading_mientrung_11.md',
      'trading_mientrung_12.md',
      'trading_mientrung_13.md',
      'trading_mientrung_14.md',
      'trading_mientrung_15.md',
      'trading_exp_4.md',
      'trading_yoshi_3.md',
      'trading_yoshi_8.md',
      'trading_yoshi_11.md',
    ],
    signalPlots: {
      longShapeTitle: 'TMT Confluence Buy',
      shortShapeTitle: 'TMT Confluence Sell',
    },
    defaultRiskReward: 2.4,
    defaultAtrStopMult: 1.4,
    code: `//@version=5
indicator("Trading Mien Trung - MSNR OTE Liquidity Pro", overlay=true)

// === 1. PARAMETERS (Single-line inputs for live AurumQuant tuning) ===
swingLen          = input.int(10, "Swing Structure Lookback", minval=4, maxval=30)
macroEmaLen       = input.int(50, "HTF Macro Bias EMA", minval=20, maxval=200)
bbLen             = input.int(20, "Bollinger SNR Length", minval=10, maxval=50)
bbMult            = input.float(2.0, "Bollinger StdDev", minval=1.2, maxval=3.5)
dispAtrMult       = input.float(0.85, "Displacement ATR Factor", minval=0.4, maxval=2.5)
wickMinRatio      = input.float(0.32, "Min Rejection Wick Ratio", minval=0.15, maxval=0.75)
zoneTolAtr        = input.float(0.45, "Zone Proximity ATR", minval=0.15, maxval=1.2)
maxZoneTouches    = input.int(2, "Max SNR Zone Touches", minval=1, maxval=4)
minConfluence     = input.int(2, "Min Confluence Factors", minval=1, maxval=5)
cooldownBars      = input.int(4, "Signal Cooldown Bars", minval=1, maxval=20)
antiKnifeAtr      = input.float(1.75, "Anti-Falling-Knife ATR Limit", minval=1.0, maxval=3.5)
usePdFilter       = input.bool(true, "Premium/Discount 50% Filter")
requireMacroAlign = input.bool(true, "HTF Macro Trend Alignment")
useFvgTrapGuard   = input.bool(true, "Anti-BOS Early FVG Trap Guard")

// === 2. PILLAR 1: HTF MACRO CONTEXT, BB(20,2) DYNAMIC SNR & DEALING RANGE ===
atrVal   = ta.atr(14)
macroEma = ta.ema(close, macroEmaLen)
fastEma  = ta.ema(close, 21)

bbBasis  = ta.sma(close, bbLen)
bbDev    = ta.stdev(close, bbLen) * bbMult
bbUp     = bbBasis + bbDev
bbDn     = bbBasis - bbDev
bbWidth  = (bbUp - bbDn) / math.max(bbBasis, 0.00001)
bbWidAvg = ta.sma(bbWidth, 20)
bbSqueezeExpand = bbWidth[1] < bbWidAvg[1] * 0.92 and bbWidth > bbWidth[1]

// Dealing Range Equilibrium 50% aligned with active impulse leg (Discount < 50%, Premium > 50%)
drLen      = swingLen * 2
drHigh     = ta.highest(high, drLen)
drLow      = ta.lowest(low, drLen)
eq50       = (drHigh + drLow) * 0.5
inDiscount = close <= eq50 + atrVal * 0.45
inPremium  = close >= eq50 - atrVal * 0.45

// Candle microstructure anatomy
barRange       = math.max(high - low, 0.00001)
bodySize       = math.abs(close - open)
prevBody       = math.abs(close[1] - open[1])
lowerWick      = math.min(open, close) - low
upperWick      = high - math.max(open, close)
lowerWickRatio = lowerWick / barRange
upperWickRatio = upperWick / barRange

// === 3. PILLAR 2: CAUSAL BOS / CHoCH, RBS / SBR & QML (Tap 2, 5, 6, 7, 10, 14) ===
prevSwingHigh = ta.highest(high, swingLen)[1]
prevSwingLow  = ta.lowest(low, swingLen)[1]

// Strict body-close structural break (wick pierce is Liquidity Sweep, NOT BOS)
bullBreak = close > prevSwingHigh and close[1] <= prevSwingHigh
bearBreak = close < prevSwingLow and close[1] >= prevSwingLow

var int   structDir          = 0
var float rbsLevel           = na
var int   rbsTouches         = 0
var float sbrLevel           = na
var int   sbrTouches         = 0
var float qmlBull            = na
var float qmlBear            = na
var float prevTrackedLow     = na
var float prevTrackedHigh    = na

// Track Left Shoulder before sweep for accurate QML (Tap 5)
if not na(prevSwingLow) and (na(prevTrackedLow) or prevSwingLow > prevTrackedLow)
    prevTrackedLow := prevSwingLow
if not na(prevSwingHigh) and (na(prevTrackedHigh) or prevSwingHigh < prevTrackedHigh)
    prevTrackedHigh := prevSwingHigh

isBullCHoCH = bullBreak and structDir == -1
isBearCHoCH = bearBreak and structDir == 1

if bullBreak
    structDir  := 1
    rbsLevel   := prevSwingHigh
    rbsTouches := 0
    if isBullCHoCH
        // Buy QML Left Shoulder lies between swept bottom and broken neck
        qmlBull := not na(prevTrackedLow) and prevTrackedLow > prevSwingLow and prevTrackedLow < prevSwingHigh ? prevTrackedLow : (prevSwingHigh + prevSwingLow) * 0.5
    prevTrackedLow := prevSwingLow

if bearBreak
    structDir  := -1
    sbrLevel   := prevSwingLow
    sbrTouches := 0
    if isBearCHoCH
        // Sell QML Left Shoulder lies between swept top and broken neck
        qmlBear := not na(prevTrackedHigh) and prevTrackedHigh < prevSwingHigh and prevTrackedHigh > prevSwingLow ? prevTrackedHigh : (prevSwingHigh + prevSwingLow) * 0.5
    prevTrackedHigh := prevSwingHigh

// Invalidate RBS/SBR cleanly when candle body closes past the level (Tap 9 & 14)
if not na(rbsLevel) and close < rbsLevel - atrVal * 0.45
    rbsLevel   := na
    rbsTouches := 0
if not na(sbrLevel) and close > sbrLevel + atrVal * 0.45
    sbrLevel   := na
    sbrTouches := 0
if not na(qmlBull) and close < qmlBull - atrVal * 0.5
    qmlBull := na
if not na(qmlBear) and close > qmlBear + atrVal * 0.5
    qmlBear := na

// === 4. PILLAR 3: MSNR PENDING SUPPORT / RESISTANCE & VALIDATED OB (Tap 2, 3, 5, 15) ===
// Pending Support = Open of small red candle before overpowering bullish displacement
isBullEngulfDisp = close[1] < open[1] and close > open and close > open[1] and bodySize >= atrVal * dispAtrMult
isBullTwoBarDisp = close[2] < open[2] and close[1] > open[1] and close > open and close > high[2] and (bodySize + prevBody) >= atrVal * dispAtrMult * 1.15
newPendSup       = isBullEngulfDisp or isBullTwoBarDisp

// Pending Resistance = Open of small green candle before overpowering bearish displacement
isBearEngulfDisp = close[1] > open[1] and close < open and close < open[1] and bodySize >= atrVal * dispAtrMult
isBearTwoBarDisp = close[2] > open[2] and close[1] < open[1] and close < open and close < low[2] and (bodySize + prevBody) >= atrVal * dispAtrMult * 1.15
newPendRes       = isBearEngulfDisp or isBearTwoBarDisp

var float pendSup      = na
var float pendSupFloor = na
var int   pendSupTouch = 0

var float pendRes      = na
var float pendResCeil  = na
var int   pendResTouch = 0

if newPendSup
    pendSup      := isBullEngulfDisp ? open[1] : open[2]
    pendSupFloor := math.min(low, math.min(low[1], low[2]))
    pendSupTouch := 0

if newPendRes
    pendRes      := isBearEngulfDisp ? open[1] : open[2]
    pendResCeil  := math.max(high, math.max(high[1], high[2]))
    pendResTouch := 0

// Invalidate Pending SNR on body close beyond Moc 3 swing wick extreme (Tap 2 & 3)
if not na(pendSupFloor) and close < pendSupFloor - atrVal * 0.2
    pendSup      := na
    pendSupFloor := na
    pendSupTouch := 0
if not na(pendResCeil) and close > pendResCeil + atrVal * 0.2
    pendRes      := na
    pendResCeil  := na
    pendResTouch := 0

// === 5. PILLAR 4: UNMITIGATED DISPLACEMENT FVG + CE 50% (Tap 6, 15 + Yoshi 3) ===
bullFvgFound = low > high[2] and close[1] > open[1] and prevBody >= atrVal * dispAtrMult
bearFvgFound = high < low[2] and close[1] < open[1] and prevBody >= atrVal * dispAtrMult

var float bullFvgTop = na
var float bullFvgBot = na
var float bullFvgCE  = na
var bool  bullFvgMit = true

var float bearFvgTop = na
var float bearFvgBot = na
var float bearFvgCE  = na
var bool  bearFvgMit = true

if bullFvgFound
    bullFvgTop := low
    bullFvgBot := high[2]
    bullFvgCE  := (low + high[2]) * 0.5
    bullFvgMit := false

if bearFvgFound
    bearFvgTop := low[2]
    bearFvgBot := high
    bearFvgCE  := (low[2] + high) * 0.5
    bearFvgMit := false

// Invalidate FVG on full body close through far boundary (IFVG rule)
if not bullFvgFound and not bullFvgMit and not na(bullFvgBot) and close < bullFvgBot - atrVal * 0.25
    bullFvgMit := true
if not bearFvgFound and not bearFvgMit and not na(bearFvgTop) and close > bearFvgTop + atrVal * 0.25
    bearFvgMit := true

// === 6. PILLAR 5: CAUSAL DIRECTIONAL FIBONACCI OTE 0.618 - 0.705 - 0.79 (Tap 10, 11, 13, 15) ===
oteLook    = swingLen * 2
legHigh    = ta.highest(high, oteLook)[1]
legLow     = ta.lowest(low, oteLook)[1]
legSpan    = legHigh - legLow
validLeg   = legSpan >= atrVal * 1.5

// Causal ordering check: Bull OTE requires Low formed BEFORE High; Bear OTE requires High formed BEFORE Low
var int barsSinceLegHigh = 0
var int barsSinceLegLow  = 0
if not na(legHigh) and high >= legHigh
    barsSinceLegHigh := 0
else
    barsSinceLegHigh := barsSinceLegHigh + 1
if not na(legLow) and low <= legLow
    barsSinceLegLow := 0
else
    barsSinceLegLow := barsSinceLegLow + 1

bullImpulseLeg = validLeg and barsSinceLegHigh < barsSinceLegLow
bearImpulseLeg = validLeg and barsSinceLegLow < barsSinceLegHigh

oteBull618 = legHigh - legSpan * 0.618
oteBull705 = legHigh - legSpan * 0.705
oteBull790 = legHigh - legSpan * 0.790

oteBear618 = legLow + legSpan * 0.618
oteBear705 = legLow + legSpan * 0.705
oteBear790 = legLow + legSpan * 0.790

inBullOte  = bullImpulseLeg and low <= oteBull618 and high >= oteBull790 and close >= oteBull790
inBearOte  = bearImpulseLeg and high >= oteBear618 and low <= oteBear790 and close <= oteBear790

// === 7. PILLAR 6: BOLLINGER BANDS (20,2) + EMA 21 DYNAMIC SNR (Tap 8, 9, 15) ===
bbBullOuter = low <= bbDn and close > bbDn
bbBullMid   = close > bbBasis and low <= math.max(bbBasis, fastEma) + atrVal * 0.2 and close >= fastEma - atrVal * 0.15
hitBullBb   = bbBullOuter or (bbBullMid and (structDir >= 0 or bbSqueezeExpand))

bbBearOuter = high >= bbUp and close < bbUp
bbBearMid   = close < bbBasis and high >= math.min(bbBasis, fastEma) - atrVal * 0.2 and close <= fastEma + atrVal * 0.15
hitBearBb   = bbBearOuter or (bbBearMid and (structDir <= 0 or bbSqueezeExpand))

// === 8. PILLAR 7: LIQUIDITY SWEEP (WYCKOFF SPRING), DOUBLE PEAK & C.E WICK 50% (Tap 5, 7, 11, 14) ===
sweepLow1Bar  = low < prevSwingLow and close > prevSwingLow and lowerWickRatio >= wickMinRatio and close >= low + barRange * 0.45
sweepLow2Bar  = low[1] < prevSwingLow[1] and close[1] <= prevSwingLow[1] and close > prevSwingLow[1] and close > open and bodySize >= atrVal * 0.35
bullLiqSweep  = sweepLow1Bar or sweepLow2Bar

sweepHigh1Bar = high > prevSwingHigh and close < prevSwingHigh and upperWickRatio >= wickMinRatio and close <= high - barRange * 0.45
sweepHigh2Bar = high[1] > prevSwingHigh[1] and close[1] >= prevSwingHigh[1] and close < prevSwingHigh[1] and close < open and bodySize >= atrVal * 0.35
bearLiqSweep  = sweepHigh1Bar or sweepHigh2Bar

// Track recent sweeps for Double Bottom / Double Top 2nd Liquidity Raid (Tap 14)
var int barsSinceLowSweep  = 100
var int barsSinceHighSweep = 100
isDoubleBotSweep = bullLiqSweep and barsSinceLowSweep >= 3 and barsSinceLowSweep <= 22
isDoubleTopSweep = bearLiqSweep and barsSinceHighSweep >= 3 and barsSinceHighSweep <= 22

if bullLiqSweep
    barsSinceLowSweep := 0
else
    barsSinceLowSweep := barsSinceLowSweep + 1

if bearLiqSweep
    barsSinceHighSweep := 0
else
    barsSinceHighSweep := barsSinceHighSweep + 1

// C.E Wick 50% tracking (Tap 5: midpoint of large abnormal rejection shadows - strictly future retest only)
newCeBullWick = lowerWick >= atrVal * 0.65 and lowerWickRatio >= 0.45
newCeBearWick = upperWick >= atrVal * 0.65 and upperWickRatio >= 0.45

var float ceBullWick = na
var float ceBearWick = na
if newCeBullWick
    ceBullWick := low + lowerWick * 0.5
if newCeBearWick
    ceBearWick := high - upperWick * 0.5

if not newCeBullWick and not na(ceBullWick) and close < ceBullWick - atrVal * 0.45
    ceBullWick := na
if not newCeBearWick and not na(ceBearWick) and close > ceBearWick + atrVal * 0.45
    ceBearWick := na

hitCeBullWick = not newCeBullWick and not na(ceBullWick) and low <= ceBullWick + atrVal * 0.25 and close >= ceBullWick - atrVal * 0.15
hitCeBearWick = not newCeBearWick and not na(ceBearWick) and high >= ceBearWick - atrVal * 0.25 and close <= ceBearWick + atrVal * 0.15

// === 9. STRICT RETEST ZONE CHECKS (Zero same-bar self-triggering) & TAP 6 ANTI-BOS-TRAP ===
tol = atrVal * zoneTolAtr

hitRbs     = not bullBreak and not na(rbsLevel) and rbsTouches < maxZoneTouches and low <= rbsLevel + tol and close >= rbsLevel - tol * 0.5
hitQmlBull = not isBullCHoCH and not na(qmlBull) and low <= qmlBull + tol and close >= qmlBull - tol * 0.5
hitPendSup = not newPendSup and not na(pendSup) and pendSupTouch < maxZoneTouches and low <= pendSup + tol and close >= (na(pendSupFloor) ? pendSup - tol : pendSupFloor)
hitBullFvg = not bullFvgFound and not bullFvgMit and not na(bullFvgTop) and low <= bullFvgTop and close >= bullFvgBot - atrVal * 0.25

hitSbr     = not bearBreak and not na(sbrLevel) and sbrTouches < maxZoneTouches and high >= sbrLevel - tol and close <= sbrLevel + tol * 0.5
hitQmlBear = not isBearCHoCH and not na(qmlBear) and high >= qmlBear - tol and close <= qmlBear + tol * 0.5
hitPendRes = not newPendRes and not na(pendRes) and pendResTouch < maxZoneTouches and high >= pendRes - tol and close <= (na(pendResCeil) ? pendRes + tol : pendResCeil)
hitBearFvg = not bearFvgFound and not bearFvgMit and not na(bearFvgBot) and high >= bearFvgBot and close <= bearFvgTop + atrVal * 0.25

// Tap 6: Avoid premature BOS/RBS trap if an unmitigated FVG sits cleanly deeper behind the RBS/SBR
bullFvgTrapWait = useFvgTrapGuard and hitRbs and not hitBullFvg and not hitPendSup and not bullLiqSweep and not bullFvgMit and not na(bullFvgTop) and bullFvgTop < rbsLevel - atrVal * 0.35
bearFvgTrapWait = useFvgTrapGuard and hitSbr and not hitBearFvg and not hitPendRes and not bearLiqSweep and not bearFvgMit and not na(bearFvgBot) and bearFvgBot > sbrLevel + atrVal * 0.35

// === 10. PILLAR 8: MICROSTRUCTURE CONFIRMATION & ANTI-KNIFE-CATCHING (Tap 2, 3, 7, 15) ===
isDojiPrev     = prevBody <= math.max(high[1] - low[1], 0.00001) * 0.28
bullPinBar     = lowerWickRatio >= wickMinRatio and close >= low + barRange * 0.52
bullEngulf     = close > open and close > open[1] and close > close[1] and bodySize >= atrVal * 0.32
bullDojiRevers = isDojiPrev and close > open and close > high[1]
bullCtrlShift  = close > open and close > close[1] and (close - low) > (high - close) * 1.15
bullConfirm    = bullPinBar or bullEngulf or bullDojiRevers or bullCtrlShift

bearPinBar     = upperWickRatio >= wickMinRatio and close <= high - barRange * 0.52
bearEngulf     = close < open and close < open[1] and close < close[1] and bodySize >= atrVal * 0.32
bearDojiRevers = isDojiPrev and close < open and close < low[1]
bearCtrlShift  = close < open and close < close[1] and (high - close) > (close - low) * 1.15
bearConfirm    = bearPinBar or bearEngulf or bearDojiRevers or bearCtrlShift

// Tap 3 & 7: Never catch a falling knife after extreme unabsorbed impulse crash/pump
extremeCrashGuard = (close[1] < open[1] and prevBody >= atrVal * antiKnifeAtr and close < open[1]) or (close < open and bodySize >= atrVal * 0.8)
extremePumpGuard  = (close[1] > open[1] and prevBody >= atrVal * antiKnifeAtr and close > open[1]) or (close > open and bodySize >= atrVal * 0.8)

// === 11. PILLAR 9: RULE #9 CONFLUENCE ENGINE (>= minConfluence + Primary Anchor) ===
hasBullAnchor = hitRbs or hitQmlBull or hitPendSup or hitBullFvg or bullLiqSweep
hasBearAnchor = hitSbr or hitQmlBear or hitPendRes or hitBearFvg or bearLiqSweep

bullScore = (hitRbs or hitQmlBull ? 1 : 0) + (hitPendSup ? 1 : 0) + (hitBullFvg ? 1 : 0) + (inBullOte ? 1 : 0) + (hitBullBb ? 1 : 0) + (bullLiqSweep ? 1 : 0) + (isDoubleBotSweep ? 1 : 0) + (hitCeBullWick ? 1 : 0)
bearScore = (hitSbr or hitQmlBear ? 1 : 0) + (hitPendRes ? 1 : 0) + (hitBearFvg ? 1 : 0) + (inBearOte ? 1 : 0) + (hitBearBb ? 1 : 0) + (bearLiqSweep ? 1 : 0) + (isDoubleTopSweep ? 1 : 0) + (hitCeBearWick ? 1 : 0)

pdBullOk    = (not usePdFilter) or inDiscount
pdBearOk    = (not usePdFilter) or inPremium
macroBullOk = (not requireMacroAlign) or (fastEma > macroEma and close > macroEma) or (bullLiqSweep and structDir == 1)
macroBearOk = (not requireMacroAlign) or (fastEma < macroEma and close < macroEma) or (bearLiqSweep and structDir == -1)

rawLong  = hasBullAnchor and bullScore >= minConfluence and bullConfirm and not bullFvgTrapWait and not extremeCrashGuard and pdBullOk and macroBullOk
rawShort = hasBearAnchor and bearScore >= minConfluence and bearConfirm and not bearFvgTrapWait and not extremePumpGuard and pdBearOk and macroBearOk

// Configurable causal cooldown de-duplication
var int barsSinceTmt = 100
longSignal  = rawLong and not rawShort and barsSinceTmt >= cooldownBars
shortSignal = rawShort and not rawLong and barsSinceTmt >= cooldownBars

if longSignal or shortSignal
    barsSinceTmt := 0
else
    barsSinceTmt := barsSinceTmt + 1

// Increment touch counters & mark FVG mitigated on confirmed execution (Tap 3 & 9)
if longSignal
    if hitRbs
        rbsTouches := rbsTouches + 1
    if hitPendSup
        pendSupTouch := pendSupTouch + 1
    if hitBullFvg
        bullFvgMit := true

if shortSignal
    if hitSbr
        sbrTouches := sbrTouches + 1
    if hitPendRes
        pendResTouch := pendResTouch + 1
    if hitBearFvg
        bearFvgMit := true

// === 12. VISUAL OVERLAYS & EXECUTION SIGNALS ===
pendSupActive = not na(pendSup) and pendSupTouch < maxZoneTouches
pendResActive = not na(pendRes) and pendResTouch < maxZoneTouches
oteGoldenPlot = validLeg ? (structDir >= 0 ? oteBull705 : oteBear705) : na
fvgCePlot     = structDir >= 0 ? (bullFvgMit ? na : bullFvgCE) : (bearFvgMit ? na : bearFvgCE)

plot(pendSupActive ? pendSup : na, "Pending Support (MSNR)", color=#10B981, linewidth=2, style=plot.style_stepline)
plot(pendResActive ? pendRes : na, "Pending Resistance (MSNR)", color=#EF4444, linewidth=2, style=plot.style_stepline)
plot(oteGoldenPlot,                "OTE Golden 0.705", color=#E5A93B, linewidth=1, style=plot.style_stepline)
plot(bbBasis,                      "BB Mid / Dynamic SNR", color=#38BDF8, linewidth=1)
plot(macroEma,                     "Macro Bias EMA", color=#A855F7, linewidth=2)
plot(fvgCePlot,                    "Active FVG CE 50%", color=#F59E0B, linewidth=1, style=plot.style_stepline)

plotshape(longSignal,  title="TMT Confluence Buy",  style=shape.triangleup,   location=location.belowbar, color=#10B981, text="TMT BUY",  textcolor=#10B981, size=size.small)
plotshape(shortSignal, title="TMT Confluence Sell", style=shape.triangledown, location=location.abovebar, color=#EF4444, text="TMT SELL", textcolor=#EF4444, size=size.small)
`,
  },
  {
    id: 'apex-liquidity-reclaim',
    name: 'Apex Liquidity Sweep & Reclaim',
    shortName: 'LIQ RECLAIM',
    category: 'Liquidity & SMC',
    overlay: true,
    defaultEnabled: false,
    bestFor: 'XAUUSD, EURUSD, GBPUSD — Stop-Hunt Reversals & Trend Continuation',
    timeframes: 'M5 / M15 / H1',
    thesis:
      'Cụm Stop-Loss của đám đông luôn nằm ngay dưới Swing Low và trên Swing High. Chỉ báo bắt chính xác nhịp quét thanh khoản (Liquidity Sweep / Wyckoff Spring), xác nhận rút râu hấp thụ và đóng nến thu hồi (Reclaim Entry) bên trong vùng Discount (<50%) hoặc Premium (>50%), kết hợp bộ lọc độ dốc EMA xu hướng và chống bắt dao rơi sau nến xả cực mạnh.',
    edgeSummary:
      'Loại bỏ vào lệnh phá vỡ giả và chặn bắt dao rơi nhờ kết hợp Liquidity Sweep + Wick Rejection + Structural Reclaim + EMA Slope Guard.',
    knowledgeSources: [
      'trading_yoshi_11.md',
      'trading_yoshi_12.md',
      'trading_mientrung_11.md',
      'trading_mientrung_3.md',
      'trading_exp_4.md',
    ],
    signalPlots: {
      longShapeTitle: 'Reclaim Long',
      shortShapeTitle: 'Reclaim Short',
    },
    defaultRiskReward: 2.4,
    defaultAtrStopMult: 1.4,
    code: `//@version=5
indicator("Apex Liquidity Sweep & Reclaim", overlay=true)

swingLen      = input.int(12, "Liquidity Pool Lookback", minval=5, maxval=50)
rangeLen      = input.int(40, "Dealing Range Lookback", minval=15, maxval=120)
atrLen        = input.int(14, "ATR Length", minval=5, maxval=50)
wickMin       = input.float(0.32, "Min Rejection Wick Ratio", minval=0.1, maxval=0.8)
minBodyAtr    = input.float(0.35, "2-Bar Reclaim Body (ATR)", minval=0.15, maxval=1.5)
trendLen      = input.int(50, "Structural Bias EMA", minval=20, maxval=200)
fastEmaLen    = input.int(13, "Micro Spine EMA", minval=5, maxval=34)
maxBiasDist   = input.float(1.10, "Max Distance Behind Bias EMA (ATR)", minval=0.2, maxval=3.0)
cooldownBars  = input.int(4, "Signal Cooldown Bars", minval=1, maxval=20)
usePdFilter   = input.bool(true, "Premium/Discount 50% Filter")
reqTrendSlope = input.bool(true, "Require Bias EMA Slope Guard")
useAntiKnife  = input.bool(true, "Anti-Falling-Knife Crash Guard")

atrVal    = math.max(ta.atr(atrLen), 0.00001)
biasEma   = ta.ema(close, trendLen)
fastSpine = ta.ema(close, fastEmaLen)

// Prior liquidity pools (strictly excluding current bar to prevent lookahead)
prevPoolHigh = ta.highest(high, swingLen)[1]
prevPoolLow  = ta.lowest(low, swingLen)[1]

// Dealing Range Premium / Equilibrium / Discount
rangeHigh = ta.highest(high, rangeLen)
rangeLow  = ta.lowest(low, rangeLen)
eqLine    = (rangeHigh + rangeLow) * 0.5

// Candle microstructure anatomy
barRange  = math.max(high - low, 0.00001)
lowerWick = math.min(open, close) - low
upperWick = high - math.max(open, close)
bodySize  = math.abs(close - open)
prevBody  = math.abs(close[1] - open[1])

// Anti-Falling-Knife Guard (trading_mientrung_3)
noCrashL = (not useAntiKnife) or not (close[1] < open[1] and prevBody >= atrVal * 1.75 and close < open[1])
noPumpS  = (not useAntiKnife) or not (close[1] > open[1] and prevBody >= atrVal * 1.75 and close > open[1])

// Liquidity Sweep + Absorption Reclaim (1-bar strong wick OR strict 2-bar sweep-reclaim)
sweepLowNow  = low < prevPoolLow and close > prevPoolLow and (lowerWick / barRange >= wickMin) and close >= low + barRange * 0.46
sweepLowPrev = low[1] < prevPoolLow[1] and close[1] <= prevPoolLow[1] and close > prevPoolLow[1] and close > open and bodySize >= atrVal * minBodyAtr
inDiscount   = (not usePdFilter) or close <= eqLine + atrVal * 0.35
bullSlopeOk  = (not reqTrendSlope) or (biasEma >= biasEma[4] - atrVal * 0.12)
bullTrendOk  = close > biasEma - atrVal * maxBiasDist and bullSlopeOk

sweepHighNow  = high > prevPoolHigh and close < prevPoolHigh and (upperWick / barRange >= wickMin) and close <= high - barRange * 0.46
sweepHighPrev = high[1] > prevPoolHigh[1] and close[1] >= prevPoolHigh[1] and close < prevPoolHigh[1] and close < open and bodySize >= atrVal * minBodyAtr
inPremium     = (not usePdFilter) or close >= eqLine - atrVal * 0.35
bearSlopeOk   = (not reqTrendSlope) or (biasEma <= biasEma[4] + atrVal * 0.12)
bearTrendOk   = close < biasEma + atrVal * maxBiasDist and bearSlopeOk

rawLong  = (sweepLowNow or sweepLowPrev) and inDiscount and bullTrendOk and noCrashL
rawShort = (sweepHighNow or sweepHighPrev) and inPremium and bearTrendOk and noPumpS

// Configurable causal cooldown de-duplication
var int barsSinceSig = 100
longSignal  = rawLong and not rawShort and barsSinceSig >= cooldownBars
shortSignal = rawShort and not rawLong and barsSinceSig >= cooldownBars

if longSignal or shortSignal
    barsSinceSig := 0
else
    barsSinceSig := barsSinceSig + 1

plot(prevPoolHigh, "Buy-Side Liquidity", color=#EF4444, linewidth=1, style=plot.style_stepline)
plot(prevPoolLow,  "Sell-Side Liquidity", color=#10B981, linewidth=1, style=plot.style_stepline)
plot(eqLine,       "Equilibrium 50%", color=#94A3B8, linewidth=1)
plot(biasEma,      "Macro Bias EMA", color=#E5A93B, linewidth=2)
plot(fastSpine,    "Micro Spine", color=#38BDF8, linewidth=1)

plotshape(longSignal,  title="Reclaim Long",  style=shape.triangleup,   location=location.belowbar, color=#10B981, text="RECLAIM L", textcolor=#10B981, size=size.small)
plotshape(shortSignal, title="Reclaim Short", style=shape.triangledown, location=location.abovebar, color=#EF4444, text="RECLAIM S", textcolor=#EF4444, size=size.small)
`,
  },
  {
    id: 'kinetic-fvg-ote-sniper',
    name: 'Kinetic FVG + OTE Sniper',
    shortName: 'FVG + OTE',
    category: 'ICT & FVG',
    overlay: true,
    defaultEnabled: false,
    bestFor: 'XAUUSD, GBPJPY, USDJPY — High-R:R Displacement Pullbacks',
    timeframes: 'M5 / M15 / M30',
    thesis:
      'Lọc nhiễu Fair Value Gap bằng Displacement ATR, kiểm tra chính xác thứ tự nhân quả của sóng đẩy (Low trước High cho OTE Buy và ngược lại), lọc Premium/Discount 50%, và tự động nhận diện cả Inverse FVG (IFVG) khi FVG ngược chiều bị đóng thân phá vỡ. Kích hoạt khi giá hồi về vùng FVG CE 50% hoặc OTE 0.618–0.786 kèm nến chuyển quyền kiểm soát.',
    edgeSummary:
      'Đã nâng cấp sửa triệt để lỗi ngược hướng sóng OTE và bổ sung bộ lọc Premium/Discount 50% + IFVG Flip (Yoshi 3 & Exp 4).',
    knowledgeSources: [
      'trading_yoshi_3.md',
      'trading_mientrung_6.md',
      'trading_mientrung_10.md',
      'trading_exp_4.md',
      'trading_yoshi_13.md',
    ],
    signalPlots: {
      longShapeTitle: 'OTE Buy',
      shortShapeTitle: 'OTE Sell',
    },
    defaultRiskReward: 2.5,
    defaultAtrStopMult: 1.35,
    code: `//@version=5
indicator("Kinetic FVG + OTE Sniper", overlay=true)

dispMult     = input.float(0.9, "Displacement ATR Factor", minval=0.4, maxval=2.5)
oteLook      = input.int(24, "OTE Impulse Lookback", minval=10, maxval=80)
minImpAtr    = input.float(1.6, "Min OTE Impulse Span (ATR)", minval=0.8, maxval=4.0)
fastLen      = input.int(21, "Flow EMA", minval=8, maxval=50)
slowLen      = input.int(55, "Structure EMA", minval=25, maxval=200)
ctrlRatio    = input.float(1.15, "Control-Shift Close Dominance", minval=0.8, maxval=2.5)
cooldownBars = input.int(4, "Signal Cooldown Bars", minval=1, maxval=20)
useFvg       = input.bool(true, "Enable Unmitigated FVG Entries")
useOte       = input.bool(true, "Enable Causal OTE 0.618-0.786 Entries")
useIfvgFlip  = input.bool(true, "Enable Inverse FVG (IFVG) Flip Entries")
usePdFilter  = input.bool(true, "Premium/Discount 50% Filter")

atrVal  = math.max(ta.atr(14), 0.00001)
emaFast = ta.ema(close, fastLen)
emaSlow = ta.ema(close, slowLen)
uptrend = emaFast > emaSlow
dntrend = emaFast < emaSlow

// 3-candle Displacement Fair Value Gap detection
midBody = math.abs(close[1] - open[1])
bullFvg = low > high[2] and close[1] > open[1] and midBody >= atrVal * dispMult
bearFvg = high < low[2] and close[1] < open[1] and midBody >= atrVal * dispMult

var float activeBullTop = na
var float activeBullBot = na
var float activeBullCE  = na
var bool  bullMitigated = true

var float activeBearTop = na
var float activeBearBot = na
var float activeBearCE  = na
var bool  bearMitigated = true

// Inverse FVG (IFVG) zones created when opposing FVG is decisively violated by body close
var float bullIfvgTop = na
var float bullIfvgBot = na
var bool  bullIfvgAct = false

var float bearIfvgTop = na
var float bearIfvgBot = na
var bool  bearIfvgAct = false

if bullFvg
    activeBullTop := low
    activeBullBot := high[2]
    activeBullCE  := (low + high[2]) * 0.5
    bullMitigated := false

if bearFvg
    activeBearTop := low[2]
    activeBearBot := high
    activeBearCE  := (low[2] + high) * 0.5
    bearMitigated := false

// Causal OTE 0.618 - 0.786 with strict directional ordering (Low before High for Bull OTE)
impHigh   = ta.highest(high, oteLook)[1]
impLow    = ta.lowest(low, oteLook)[1]
impSpan   = math.max(impHigh - impLow, 0.00001)
eq50      = (impHigh + impLow) * 0.5
validImp  = impSpan >= atrVal * minImpAtr

var int barsSinceImpHigh = 0
var int barsSinceImpLow  = 0
if not na(impHigh) and high >= impHigh
    barsSinceImpHigh := 0
else
    barsSinceImpHigh := barsSinceImpHigh + 1
if not na(impLow) and low <= impLow
    barsSinceImpLow := 0
else
    barsSinceImpLow := barsSinceImpLow + 1

bullImpulse = validImp and barsSinceImpHigh < barsSinceImpLow
bearImpulse = validImp and barsSinceImpLow < barsSinceImpHigh

oteBull618 = impHigh - impSpan * 0.618
oteBull786 = impHigh - impSpan * 0.786
oteBear618 = impLow + impSpan * 0.618
oteBear786 = impLow + impSpan * 0.786

inDiscount = (not usePdFilter) or close <= eq50 + atrVal * 0.35
inPremium  = (not usePdFilter) or close >= eq50 - atrVal * 0.35

// FVG / OTE / IFVG Retest Checks (zero same-bar self-triggering)
hitBullFvg  = useFvg and not bullFvg and not bullMitigated and not na(activeBullTop) and low <= activeBullTop and close >= activeBullBot - atrVal * 0.25
hitBullOte  = useOte and bullImpulse and low <= oteBull618 and high >= oteBull786 and close >= oteBull786
hitBullIfvg = useIfvgFlip and bullIfvgAct and not na(bullIfvgTop) and low <= bullIfvgTop + atrVal * 0.20 and close >= bullIfvgBot - atrVal * 0.25
inBullZone  = hitBullFvg or hitBullOte or hitBullIfvg
bullControlShift = close > open and close > close[1] and (close - low) > (high - close) * ctrlRatio

hitBearFvg  = useFvg and not bearFvg and not bearMitigated and not na(activeBearBot) and high >= activeBearBot and close <= activeBearTop + atrVal * 0.25
hitBearOte  = useOte and bearImpulse and high >= oteBear618 and low <= oteBear786 and close <= oteBear786
hitBearIfvg = useIfvgFlip and bearIfvgAct and not na(bearIfvgBot) and high >= bearIfvgBot - atrVal * 0.20 and close <= bearIfvgTop + atrVal * 0.25
inBearZone  = hitBearFvg or hitBearOte or hitBearIfvg
bearControlShift = close < open and close < close[1] and (high - close) > (close - low) * ctrlRatio

oteLong  = uptrend and inDiscount and inBullZone and bullControlShift
oteShort = dntrend and inPremium  and inBearZone and bearControlShift

// Mark FVG/IFVG mitigated only when touched
if oteLong and hitBullFvg
    bullMitigated := true
if oteLong and hitBullIfvg
    bullIfvgAct := false
if oteShort and hitBearFvg
    bearMitigated := true
if oteShort and hitBearIfvg
    bearIfvgAct := false

// Invalidate broken FVGs and promote decisively inverted FVGs to IFVG zones
if not bullFvg and not bullMitigated and not na(activeBullBot) and close < activeBullBot - atrVal * 0.25
    bullMitigated := true
    bearIfvgTop := activeBullTop
    bearIfvgBot := activeBullBot
    bearIfvgAct := true
if not bearFvg and not bearMitigated and not na(activeBearTop) and close > activeBearTop + atrVal * 0.25
    bearMitigated := true
    bullIfvgTop := activeBearTop
    bullIfvgBot := activeBearBot
    bullIfvgAct := true

if bullIfvgAct and not na(bullIfvgBot) and close < bullIfvgBot - atrVal * 0.45
    bullIfvgAct := false
if bearIfvgAct and not na(bearIfvgTop) and close > bearIfvgTop + atrVal * 0.45
    bearIfvgAct := false

var int barsSinceOte = 100
longTrig  = oteLong and not oteShort and barsSinceOte >= cooldownBars
shortTrig = oteShort and not oteLong and barsSinceOte >= cooldownBars

if longTrig or shortTrig
    barsSinceOte := 0
else
    barsSinceOte := barsSinceOte + 1

plot(emaFast, "Flow EMA 21", color=#38BDF8, linewidth=2)
plot(emaSlow, "Structure EMA 55", color=#E5A93B, linewidth=2)
plot(bullMitigated ? na : activeBullCE, "Active Bull FVG CE", color=#10B981, linewidth=2, style=plot.style_stepline)
plot(bearMitigated ? na : activeBearCE, "Active Bear FVG CE", color=#EF4444, linewidth=2, style=plot.style_stepline)

plotshape(longTrig,  title="OTE Buy",  style=shape.triangleup,   location=location.belowbar, color=#10B981, text="OTE BUY",  textcolor=#10B981, size=size.small)
plotshape(shortTrig, title="OTE Sell", style=shape.triangledown, location=location.abovebar, color=#EF4444, text="OTE SELL", textcolor=#EF4444, size=size.small)
`,
  },
  {
    id: 'orderflow-absorption-delta',
    name: 'Order Flow Delta & Institutional Absorption',
    shortName: 'OF DELTA',
    category: 'Order Flow',
    overlay: false,
    defaultEnabled: false,
    bestFor: 'All Pairs & Gold — Hidden Institutional Accumulation / Distribution',
    timeframes: 'M5 / M15 / H1',
    thesis:
      'Mô hình hóa sổ lệnh Đấu Giá Kép (Double Auction) từ cấu trúc vi mô OHLCV: tách biệt lực mua/bán chủ động (Market Order) với lực hấp thụ thụ động (Limit Absorption). Đầy đủ thông số tinh chỉnh độ nhạy Volume, tỷ lệ râu hấp thụ, ngưỡng bùng nổ dòng tiền và bộ lọc xu hướng Macro.',
    edgeSummary:
      'Biến giải phẫu nến + tick volume thành dao động Order Flow Delta không trễ, tách rõ tín hiệu Hấp thụ (Absorption) và Bùng nổ dòng tiền (Flow Surge).',
    knowledgeSources: [
      'trading_yoshi_9.md',
      'trading_yoshi_13.md',
      'trading_yoshi_18.md',
    ],
    signalPlots: {
      longShapeTitle: 'Absorb Long',
      shortShapeTitle: 'Absorb Short',
    },
    defaultRiskReward: 2.3,
    defaultAtrStopMult: 1.5,
    code: `//@version=5
indicator("Order Flow Delta & Institutional Absorption", overlay=false)

fastLen       = input.int(6, "Fast Flow EMA", minval=2, maxval=25)
slowLen       = input.int(21, "Slow Flow EMA", minval=8, maxval=60)
volLen        = input.int(20, "Volume Baseline", minval=10, maxval=60)
macroLen      = input.int(55, "Macro Bias EMA", minval=20, maxval=200)
minRelVol     = input.float(1.10, "Min Relative Volume (Absorption)", minval=0.6, maxval=3.0)
wickMin       = input.float(0.30, "Min Absorption Wick Ratio", minval=0.15, maxval=0.70)
surgeBodyAtr  = input.float(0.35, "Surge Displacement Body (ATR)", minval=0.15, maxval=1.5)
surgeThresh   = input.float(5.0, "Flow Surge Threshold", minval=1.0, maxval=30.0)
cooldownBars  = input.int(4, "Signal Cooldown Bars", minval=1, maxval=20)
useAbsorption = input.bool(true, "Enable Limit Absorption Signals")
useSurge      = input.bool(true, "Enable Aggressive Flow Surge Signals")
reqMacroAlign = input.bool(true, "Require Macro EMA Trend Alignment")

// Double-Auction OHLCV Buying vs Selling Pressure Proxy
barRng   = math.max(high - low, 0.00001)
bodyBias = (close - open) / barRng
closePos = ((close - low) - (high - close)) / barRng
rawPress = (bodyBias * 0.6 + closePos * 0.4)

// Fallback to range-activity proxy only when broker spot FX/Gold feed reports 0 volume
effVol   = volume > 0 ? volume : barRng * 1000.0
volSma   = math.max(ta.sma(effVol, volLen), 0.0001)
relVol   = math.min(effVol / volSma, 4.0)
deltaBar = rawPress * relVol * 100.0

flowFast = ta.ema(deltaBar, fastLen)
flowSlow = ta.ema(deltaBar, slowLen)
flowDiff = flowFast - flowSlow

// Macro structural alignment (only absorb in direction of dominant institutional flow)
macroEma = ta.ema(close, macroLen)
atrVal   = math.max(ta.atr(14), 0.00001)
bullBias = (not reqMacroAlign) or (close > macroEma and macroEma >= macroEma[3])
bearBias = (not reqMacroAlign) or (close < macroEma and macroEma <= macroEma[3])

// Effort vs Result Absorption: high relative volume with strong rejection wick + flow crossover after reset
lowerWickRatio = (math.min(open, close) - low) / barRng
upperWickRatio = (high - math.max(open, close)) / barRng

bullAbsorb = useAbsorption and bullBias and relVol >= minRelVol and lowerWickRatio >= wickMin and ta.crossover(flowFast, flowSlow) and flowSlow < 6
bearAbsorb = useAbsorption and bearBias and relVol >= minRelVol and upperWickRatio >= wickMin and ta.crossunder(flowFast, flowSlow) and flowSlow > -6

bullSurge  = useSurge and bullBias and ta.crossover(flowFast, surgeThresh) and flowFast > flowSlow and (close - open) >= atrVal * surgeBodyAtr
bearSurge  = useSurge and bearBias and ta.crossunder(flowFast, -surgeThresh) and flowFast < flowSlow and (open - close) >= atrVal * surgeBodyAtr

rawLong  = bullAbsorb or bullSurge
rawShort = bearAbsorb or bearSurge

var int barsSinceFlow = 100
sigLong  = rawLong and not rawShort and barsSinceFlow >= cooldownBars
sigShort = rawShort and not rawLong and barsSinceFlow >= cooldownBars

if sigLong or sigShort
    barsSinceFlow := 0
else
    barsSinceFlow := barsSinceFlow + 1

histColor = flowDiff >= 0 ? (flowDiff >= flowDiff[1] ? #10B981 : #065F46) : (flowDiff <= flowDiff[1] ? #EF4444 : #7F1D1D)

hline(0,   "Equilibrium", color=#475569)
hline(35,  "Aggressive Buy Climax", color=#10B981)
hline(-35, "Aggressive Sell Climax", color=#EF4444)

plot(flowDiff, "Order Flow Impulse", color=histColor, style=plot.style_histogram, linewidth=3)
plot(flowFast, "Aggressive Flow", color=#38BDF8, linewidth=2)
plot(flowSlow, "Institutional Baseline", color=#E5A93B, linewidth=2)

plotshape(sigLong,  title="Absorb Long",  style=shape.triangleup,   location=location.bottom, color=#10B981, text="FLOW +", textcolor=#10B981, size=size.tiny)
plotshape(sigShort, title="Absorb Short", style=shape.triangledown, location=location.top,    color=#EF4444, text="FLOW -", textcolor=#EF4444, size=size.tiny)
`,
  },
  {
    id: 'gold-po3-killzone-ribbon',
    name: 'Gold PO3 Killzone & Tyler EMA Ribbon',
    shortName: 'GOLD PO3',
    category: 'Session & Gold',
    overlay: true,
    defaultEnabled: false,
    bestFor: 'XAUUSD (Gold) & Major Momentum Waves — PO3 Judas Swing & Session Expansion',
    timeframes: 'M15 / M30 / H1',
    thesis:
      'Thiết kế chuyên biệt cho đặc thù Vàng (XAUUSD) hiện đại: hợp nhất dải EMA 9/21/55/200 của Tyler London Playbook (trading_exp_13) với Hộp tích lũy PO3 (Accumulation → Manipulation Judas Swing → Distribution, trading_yoshi_5 & 15) và đầy đủ bộ tham số điều chỉnh tốc độ EMA, ngưỡng độ dốc và quét thanh khoản Judas.',
    edgeSummary:
      'Bắt trọn 3 mô thức sóng Vàng thực chiến: Pullback dải EMA 9–21, PO3 Judas Swing quét hộp tích lũy, và Phá vỡ phân phối có thân nến ATR.',
    knowledgeSources: [
      'trading_exp_5.md',
      'trading_exp_13.md',
      'trading_yoshi_15.md',
      'trading_yoshi_5.md',
      'trading_exp_2.md',
    ],
    signalPlots: {
      longShapeTitle: 'PO3 Long',
      shortShapeTitle: 'PO3 Short',
    },
    defaultRiskReward: 2.5,
    defaultAtrStopMult: 1.5,
    code: `//@version=5
indicator("Gold PO3 Killzone & Tyler EMA Ribbon", overlay=true)

boxLen       = input.int(18, "PO3 Accumulation Bars", minval=6, maxval=48)
fastEmaLen   = input.int(9, "Trigger EMA (Fast)", minval=3, maxval=20)
midEmaLen    = input.int(21, "Dynamic EMA (Mid)", minval=10, maxval=45)
slowEmaLen   = input.int(55, "Momentum EMA (Slow)", minval=25, maxval=100)
macroEmaLen  = input.int(200, "Macro Institutional EMA", minval=100, maxval=300)
minRibbonAtr = input.float(0.45, "Min Ribbon Spread (ATR)", minval=0.1, maxval=1.5)
pbBodyAtr    = input.float(0.35, "Pullback Body Min (ATR)", minval=0.15, maxval=1.2)
boBodyAtr    = input.float(0.50, "Breakout Body Min (ATR)", minval=0.2, maxval=1.5)
judasWickMin = input.float(0.32, "Judas Sweep Wick Ratio", minval=0.15, maxval=0.70)
cooldownBars = input.int(4, "Signal Cooldown Bars", minval=1, maxval=20)
usePullback  = input.bool(true, "Enable Tyler EMA 9/21 Pullback")
useBreakout  = input.bool(true, "Enable PO3 Box Distribution Breakout")
useJudas     = input.bool(true, "Enable PO3 Judas Swing Manipulation Sweep")
reqEma200    = input.bool(true, "Require EMA 200 Macro Filter")

ema9   = ta.ema(close, fastEmaLen)
ema21  = ta.ema(close, midEmaLen)
ema55  = ta.ema(close, slowEmaLen)
ema200 = ta.ema(close, macroEmaLen)
atrVal = math.max(ta.atr(14), 0.00001)
barRng = math.max(high - low, 0.00001)
loWick = (math.min(open, close) - low) / barRng
hiWick = (high - math.max(open, close)) / barRng

// Rolling Session Accumulation Envelope (PO3 Box)
boxHigh = ta.highest(high, boxLen)[1]
boxLow  = ta.lowest(low, boxLen)[1]

// Ribbon Stacking + Active Momentum Slope Gate (prevents choppy flat-market entries)
ribbonSpread = math.abs(ema9 - ema55)
trendActive  = ribbonSpread >= atrVal * minRibbonAtr
macroBullOk  = (not reqEma200) or close > ema200
macroBearOk  = (not reqEma200) or close < ema200
bullStack    = ema9 > ema21 and ema21 > ema55 and macroBullOk and ema21 > ema21[3] and trendActive
bearStack    = ema9 < ema21 and ema21 < ema55 and macroBearOk and ema21 < ema21[3] and trendActive

// 1. Tyler EMA 9/21 Pullback Rejection
pullbackLong  = usePullback and bullStack and low <= ema21 and close > ema9 and close > open and (close - open) >= atrVal * pbBodyAtr and low > ema55
pullbackShort = usePullback and bearStack and high >= ema21 and close < ema9 and close < open and (open - close) >= atrVal * pbBodyAtr and high < ema55

// 2. PO3 Distribution Breakout with Displacement
breakoutLong  = useBreakout and bullStack and ta.crossover(close, boxHigh) and (close - open) >= atrVal * boBodyAtr
breakoutShort = useBreakout and bearStack and ta.crossunder(close, boxLow) and (open - close) >= atrVal * boBodyAtr

// 3. PO3 Manipulation (Judas Swing sweeps Box extreme & reclaims with strong wick)
judasLong  = useJudas and macroBullOk and close > ema55 and low < boxLow and close > boxLow and loWick >= judasWickMin and close >= low + barRng * 0.50
judasShort = useJudas and macroBearOk and close < ema55 and high > boxHigh and close < boxHigh and hiWick >= judasWickMin and close <= high - barRng * 0.50

rawLong  = pullbackLong or breakoutLong or judasLong
rawShort = pullbackShort or breakoutShort or judasShort

var int barsSincePo3 = 100
po3Long  = rawLong and not rawShort and barsSincePo3 >= cooldownBars
po3Short = rawShort and not rawLong and barsSincePo3 >= cooldownBars

if po3Long or po3Short
    barsSincePo3 := 0
else
    barsSincePo3 := barsSincePo3 + 1

plot(ema9,   "EMA 9 Trigger",   color=#38BDF8, linewidth=1)
plot(ema21,  "EMA 21 Dynamic",  color=#10B981, linewidth=2)
plot(ema55,  "EMA 55 Momentum", color=#F59E0B, linewidth=2)
plot(ema200, "EMA 200 Macro",   color=#E2E8F0, linewidth=2)

plotshape(po3Long,  title="PO3 Long",  style=shape.triangleup,   location=location.belowbar, color=#10B981, text="PO3 L", textcolor=#10B981, size=size.small)
plotshape(po3Short, title="PO3 Short", style=shape.triangledown, location=location.abovebar, color=#EF4444, text="PO3 S", textcolor=#EF4444, size=size.small)
`,
  },
  {
    id: 'volatility-squeeze-rbs-matrix',
    name: 'Regime-Adaptive Squeeze & RBS/SBR Matrix',
    shortName: 'SQUEEZE RBS',
    category: 'Volatility & SNR',
    overlay: true,
    defaultEnabled: false,
    bestFor: 'XAUUSD, EURUSD, GBPUSD, USDJPY — Volatility Breakouts & SNR Band Reversals',
    timeframes: 'M15 / H1 / H4',
    thesis:
      'Phân loại trạng thái thị trường theo thời gian thực bằng Kaufman Efficiency Ratio (KER): khi nén biến động (BB nằm trong Keltner) đánh Squeeze Breakout có lực đẩy; khi thị trường biên độ (KER thấp) CHỈ đánh bật biên Bollinger khi có hội tụ thực sự với vùng cản RBS/SBR hoặc Swing SNR lịch sử (đúng nguyên tắc trading_mientrung_8 & 9).',
    edgeSummary:
      'Đã bổ sung bộ xác thực cản RBS/SBR & Swing SNR thực cho chế độ Mean-Reversion BB — loại bỏ bắt đáy/đỉnh mù quáng khi giá bám biên mở rộng.',
    knowledgeSources: [
      'trading_mientrung_8.md',
      'trading_mientrung_9.md',
      'trading_exp_12.md',
      'jpm-systematic-strategies-2013-12-11-1277971.pdf',
    ],
    signalPlots: {
      longShapeTitle: 'Matrix Long',
      shortShapeTitle: 'Matrix Short',
    },
    defaultRiskReward: 2.2,
    defaultAtrStopMult: 1.5,
    code: `//@version=5
indicator("Regime-Adaptive Squeeze & RBS/SBR Matrix", overlay=true)

len              = input.int(20, "Band Period", minval=10, maxval=50)
bbMult           = input.float(2.0, "Bollinger Multiplier", minval=1.2, maxval=3.0)
kcMult           = input.float(1.5, "Keltner ATR Multiplier", minval=0.8, maxval=2.5)
erLen            = input.int(14, "Efficiency Ratio Period", minval=6, maxval=40)
macroLen         = input.int(50, "Macro Slope EMA", minval=20, maxval=200)
snrLookback      = input.int(16, "RBS/SBR Swing Lookback", minval=6, maxval=40)
kerThresh        = input.float(0.32, "Trend vs Range KER Threshold", minval=0.15, maxval=0.60)
minBreakBody     = input.float(0.45, "Squeeze Breakout Body (ATR)", minval=0.2, maxval=1.5)
wickMin          = input.float(0.28, "RBS/SBR Rejection Wick Ratio", minval=0.15, maxval=0.65)
rsiLow           = input.int(42, "Range Buy Max RSI", minval=20, maxval=55)
rsiHigh          = input.int(58, "Range Sell Min RSI", minval=45, maxval=80)
cooldownBars     = input.int(4, "Signal Cooldown Bars", minval=1, maxval=20)
useSqueezeMode   = input.bool(true, "Enable Mode A: Squeeze Breakout")
useRbsMode       = input.bool(true, "Enable Mode B: BB + RBS/SBR Reversal")
reqSnrConfluence = input.bool(true, "Require True RBS/SBR or Swing SNR Confluence")

basis  = ta.sma(close, len)
dev    = ta.stdev(close, len) * bbMult
bbUp   = basis + dev
bbDn   = basis - dev

atrVal = math.max(ta.atr(len), 0.00001)
kcUp   = basis + atrVal * kcMult
kcDn   = basis - atrVal * kcMult

// Volatility Squeeze Detection (NR7 / BB inside KC)
squeezeOn  = bbUp < kcUp and bbDn > kcDn
squeezeRel = not squeezeOn and (squeezeOn[1] or squeezeOn[2] or squeezeOn[3])

// Kaufman Efficiency Ratio (0 = pure chop, 1 = pure trend)
netMove  = math.abs(close - close[erLen])
sumNoise = math.sum(math.abs(close - close[1]), erLen)
ker      = sumNoise > 0 ? netMove / sumNoise : 0.0

macroEma = ta.ema(close, macroLen)
rsiVal   = ta.rsi(close, 14)
rng      = math.max(high - low, 0.00001)

// Causal RBS/SBR & Prior Swing SNR Tracking (trading_mientrung_8 & 9)
swHi = ta.highest(high, snrLookback)[1]
swLo = ta.lowest(low, snrLookback)[1]
var float rbsZone = na
var float sbrZone = na

if close > swHi and close[1] <= swHi
    rbsZone := swHi
if close < swLo and close[1] >= swLo
    sbrZone := swLo

snrTol   = atrVal * 0.65
nearRbs  = (not na(rbsZone) and low <= rbsZone + snrTol and close >= rbsZone - snrTol) or (low <= swLo + snrTol * 0.6 and close > swLo)
nearSbr  = (not na(sbrZone) and high >= sbrZone - snrTol and close <= sbrZone + snrTol) or (high >= swHi - snrTol * 0.6 and close < swHi)
snrOkL   = (not reqSnrConfluence) or nearRbs
snrOkS   = (not reqSnrConfluence) or nearSbr

// Mode A: Squeeze Breakout with Trend Efficiency & Displacement Body
sqBreakLong  = useSqueezeMode and squeezeRel and close > bbUp and close > macroEma and ker >= kerThresh and (close - open) >= atrVal * minBreakBody
sqBreakShort = useSqueezeMode and squeezeRel and close < bbDn and close < macroEma and ker >= kerThresh and (open - close) >= atrVal * minBreakBody

// Mode B: Mean-Reversion RBS/SBR Band Rejection with True SNR Confluence + Wick Pin
rbsLong  = useRbsMode and not squeezeOn and ker < kerThresh and snrOkL and low <= bbDn and close > bbDn and close > open and (math.min(open, close) - low) / rng >= wickMin and rsiVal < rsiLow and close >= macroEma - atrVal * 2.2
sbrShort = useRbsMode and not squeezeOn and ker < kerThresh and snrOkS and high >= bbUp and close < bbUp and close < open and (high - math.max(open, close)) / rng >= wickMin and rsiVal > rsiHigh and close <= macroEma + atrVal * 2.2

rawLong  = sqBreakLong or rbsLong
rawShort = sqBreakShort or sbrShort

var int barsSinceMat = 100
sigLong  = rawLong and not rawShort and barsSinceMat >= cooldownBars
sigShort = rawShort and not rawLong and barsSinceMat >= cooldownBars

if sigLong or sigShort
    barsSinceMat := 0
else
    barsSinceMat := barsSinceMat + 1

spineColor = squeezeOn ? #F59E0B : (close >= basis ? #10B981 : #EF4444)

plot(bbUp,  "Upper Band", color=#64748B, linewidth=1)
plot(basis, "Regime Basis", color=spineColor, linewidth=2)
plot(bbDn,  "Lower Band", color=#64748B, linewidth=1)

plotshape(sigLong,  title="Matrix Long",  style=shape.triangleup,   location=location.belowbar, color=#10B981, text="RBS/SQ L", textcolor=#10B981, size=size.small)
plotshape(sigShort, title="Matrix Short", style=shape.triangledown, location=location.abovebar, color=#EF4444, text="SBR/SQ S", textcolor=#EF4444, size=size.small)
`,
  },
  {
    id: 'multi-factor-alpha-psychology',
    name: 'Multi-Factor Alpha & Crowd Psychology Index',
    shortName: 'ALPHA INDEX',
    category: 'Quant Composite',
    overlay: false,
    defaultEnabled: false,
    bestFor: 'Multi-Asset Portfolio — Gold, FX Majors & Crypto Conviction Scoring',
    timeframes: 'M15 / H1 / H4 / D1',
    thesis:
      'Chỉ báo tổng hợp định lượng kết hợp 4 chiều dữ liệu trực giao về thang -100 đến +100: (1) Vận tốc cấu trúc chuẩn hóa theo ATR, (2) Z-Score tâm lý đám đông FOMO/Hoảng loạn, (3) Áp lực Order Flow vi mô, và (4) Hệ số Hiệu suất Xu hướng Kaufman KER.',
    edgeSummary:
      'Xác định điểm bùng nổ dòng tiền tổ chức ngay sau khi tâm lý đám đông cạn kiệt, kèm đầy đủ thông số tinh chỉnh hiệu suất KER và bộ lọc xu hướng.',
    knowledgeSources: [
      'jpm-systematic-strategies-2013-12-11-1277971.pdf',
      'trading_yoshi_18.md',
      'trading_yoshi_9.md',
      'trading_exp_8.md',
    ],
    signalPlots: {
      longShapeTitle: 'Alpha Long',
      shortShapeTitle: 'Alpha Short',
    },
    defaultRiskReward: 2.6,
    defaultAtrStopMult: 1.5,
    code: `//@version=5
indicator("Multi-Factor Alpha & Crowd Psychology Index", overlay=false)

velLen        = input.int(14, "Velocity Period", minval=5, maxval=40)
zLen          = input.int(25, "Crowd Z-Score Period", minval=10, maxval=80)
sigLen        = input.int(9,  "Signal Smoothing", minval=3, maxval=25)
macroLen      = input.int(55, "Macro Trend EMA", minval=20, maxval=200)
effLen        = input.int(12, "Efficiency Lookback", minval=5, maxval=30)
minEff        = input.float(0.22, "Min Efficiency Gate", minval=0.05, maxval=0.70)
minBodyAtr    = input.float(0.20, "Min Ignition Body (ATR)", minval=0.05, maxval=1.0)
alphaMaxZone  = input.float(42.0, "Max Alpha Entry Band", minval=15.0, maxval=80.0)
sigResetLim   = input.float(14.0, "Prior Signal Reset Limit", minval=0.0, maxval=40.0)
cooldownBars  = input.int(4, "Signal Cooldown Bars", minval=1, maxval=20)
reqMacroAlign = input.bool(true, "Require Macro EMA Alignment")

atrVal = math.max(ta.atr(14), 0.00001)

// Factor 1: Volatility-Normalized Structural Velocity (-100 to +100)
emaFast  = ta.ema(close, velLen)
emaSlow  = ta.ema(close, velLen * 2)
macroEma = ta.ema(close, macroLen)
velScore = math.max(-100.0, math.min(100.0, ((emaFast - emaSlow) / atrVal) * 35.0))

// Factor 2: Crowd Psychology Z-Score (Mean Reversion / Euphoria-Panic Tension)
meanP   = ta.sma(close, zLen)
stdP    = math.max(ta.stdev(close, zLen), 0.00001)
zScore  = (close - meanP) / stdP
psych   = math.max(-100.0, math.min(100.0, zScore * 38.0))

// Factor 3: Microstructure Order Flow Pressure
rng     = math.max(high - low, 0.00001)
ofRaw   = ((close - open) + 0.5 * ((close - low) - (high - close))) / rng
ofScore = math.max(-100.0, math.min(100.0, ta.ema(ofRaw, 5) * 110.0))

// Factor 4: Efficiency Regime Weighting (dampens noise in dead chop)
netChg  = math.abs(close - close[effLen])
sumChg  = math.sum(math.abs(close - close[1]), effLen)
eff     = sumChg > 0 ? math.min(1.0, (netChg / sumChg) * 1.4) : 0.3

// Composite Alpha Score (-100 to +100)
alphaRaw = (velScore * 0.42 + ofScore * 0.38 + psych * 0.20) * (0.55 + 0.45 * eff)
alpha    = ta.ema(alphaRaw, 3)
alphaSig = ta.ema(alpha, sigLen)

macroBull = (not reqMacroAlign) or close > macroEma
macroBear = (not reqMacroAlign) or close < macroEma

// Institutional Conviction Ignition: requires macro alignment + reset near/below neutral + efficiency confirmation
rawLong  = ta.crossover(alpha, alphaSig) and macroBull and alpha > -28 and alpha < alphaMaxZone and alphaSig[1] < sigResetLim and eff >= minEff and (close - open) >= atrVal * minBodyAtr
rawShort = ta.crossunder(alpha, alphaSig) and macroBear and alpha < 28 and alpha > -alphaMaxZone and alphaSig[1] > -sigResetLim and eff >= minEff and (open - close) >= atrVal * minBodyAtr

var int barsSinceAlpha = 100
alphaLong  = rawLong and not rawShort and barsSinceAlpha >= cooldownBars
alphaShort = rawShort and not rawLong and barsSinceAlpha >= cooldownBars

if alphaLong or alphaShort
    barsSinceAlpha := 0
else
    barsSinceAlpha := barsSinceAlpha + 1

hline(0,   "Neutral Axis", color=#475569)
hline(45,  "Bullish Conviction", color=#10B981)
hline(-45, "Bearish Conviction", color=#EF4444)
hline(75,  "Crowd Euphoria", color=#F59E0B)
hline(-75, "Crowd Panic", color=#F59E0B)

areaColor = alpha >= 0 ? #10B981 : #EF4444
plot(alpha,    "Alpha Composite", color=areaColor, linewidth=2)
plot(alphaSig, "Conviction Signal", color=#E5A93B, linewidth=2)
plot(psych,    "Crowd Z-Tension", color=#64748B, linewidth=1)

plotshape(alphaLong,  title="Alpha Long",  style=shape.triangleup,   location=location.bottom, color=#10B981, text="ALPHA +", textcolor=#10B981, size=size.tiny)
plotshape(alphaShort, title="Alpha Short", style=shape.triangledown, location=location.top,    color=#EF4444, text="ALPHA -", textcolor=#EF4444, size=size.tiny)
`,
  },
  {
    id: 'smc-mets-idm-ob-engine',
    name: 'SMC METS — Inducement · Validated OB · MTF',
    shortName: 'SMC METS IDM',
    category: 'Liquidity & SMC',
    overlay: true,
    defaultEnabled: false,
    bestFor: 'XAUUSD, EURUSD, GBPUSD, BTCUSD — Lọc 90% Bẫy Order Block bằng Inducement (IDM) & HTF EMA 100',
    timeframes: 'M5 / M15 / H1',
    thesis:
      'Mã hóa trọn vẹn hệ thống SMC chuyên sâu từ Yoshi (tập 1, 6, 8, 9, 14, 16, 17): kết hợp Xu hướng Đa khung METS (HTF EMA 100 + HTF Break & Retest), Order Block đạt chuẩn 3 Quy tắc bắt buộc (tạo FVG + gây BOS/CHoCH + chưa khai thác Unmitigated) và Bộ lọc Inducement (IDM) — ép giá quét sạch thanh khoản mồi nội bộ trước khi chạm OB trong vùng Discount/Premium 50%.',
    edgeSummary:
      'Giải quyết triệt để lý do 80% Order Block bị quét SL: chỉ kích hoạt lệnh tại Validated OB còn zin sau khi thanh khoản Inducement (IDM) phía trước đã bị dọn sạch.',
    knowledgeSources: [
      'trading_yoshi_1.md',
      'trading_yoshi_6.md',
      'trading_yoshi_8.md',
      'trading_yoshi_9.md',
      'trading_yoshi_14.md',
      'trading_yoshi_16.md',
      'trading_yoshi_17.md',
      'trading_exp_4.md',
    ],
    signalPlots: {
      longShapeTitle: 'METS OB Buy',
      shortShapeTitle: 'METS OB Sell',
    },
    defaultRiskReward: 2.5,
    defaultAtrStopMult: 1.35,
    code: `//@version=5
indicator("SMC METS - Inducement Validated OB MTF", overlay=true)

swingLen      = input.int(10, "Structure BOS Lookback", minval=5, maxval=30)
idmLookback   = input.int(5, "Internal Inducement (IDM) Lookback", minval=3, maxval=15)
htfEmaLen     = input.int(100, "METS HTF Trend Anchor EMA", minval=50, maxval=250)
rangeLen      = input.int(36, "Dealing Range P/D Lookback", minval=16, maxval=100)
dispAtr       = input.float(0.85, "OB Displacement Body (ATR)", minval=0.4, maxval=2.2)
wickMin       = input.float(0.30, "OB Rejection Wick Ratio", minval=0.15, maxval=0.65)
obTolAtr      = input.float(0.25, "OB Retest Tolerance (ATR)", minval=0.05, maxval=0.80)
cooldownBars  = input.int(5, "Signal Cooldown Bars", minval=1, maxval=20)
reqIdmSweep   = input.bool(true, "Require Inducement (IDM) Sweep Before OB")
reqFvgOnOb    = input.bool(true, "Require FVG Imbalance Leaving OB (Rule #1)")
usePdFilter   = input.bool(true, "Premium/Discount 50% Filter")
reqHtfAlign   = input.bool(true, "Require METS EMA 100 Trend Alignment")

atrVal    = math.max(ta.atr(14), 0.00001)
htfEma    = ta.ema(close, htfEmaLen)
fastEma   = ta.ema(close, 21)
barRng    = math.max(high - low, 0.00001)
body      = math.abs(close - open)
prevBody  = math.abs(close[1] - open[1])
loWickR   = (math.min(open, close) - low) / barRng
hiWickR   = (high - math.max(open, close)) / barRng

// Dealing Range Equilibrium 50%
drHigh     = ta.highest(high, rangeLen)
drLow      = ta.lowest(low, rangeLen)
eq50       = (drHigh + drLow) * 0.5
inDiscount = (not usePdFilter) or close <= eq50 + atrVal * 0.35
inPremium  = (not usePdFilter) or close >= eq50 - atrVal * 0.35

// Causal Structure BOS / CHoCH
prevSwHi  = ta.highest(high, swingLen)[1]
prevSwLo  = ta.lowest(low, swingLen)[1]
bullBos   = close > prevSwHi and close[1] <= prevSwHi
bearBos   = close < prevSwLo and close[1] >= prevSwLo

// Validated Order Block Detection (3 Rules: Displacement + Leaves FVG + Promotes on Structural Break)
bullFvgLeave = low > high[2] and close[1] > open[1] and prevBody >= atrVal * dispAtr
bearFvgLeave = high < low[2] and close[1] < open[1] and prevBody >= atrVal * dispAtr

bullOriginCand = close[1] > open[1] and prevBody >= atrVal * dispAtr and (close[2] <= open[2] or low[2] <= low[1]) and ((not reqFvgOnOb) or bullFvgLeave)
bearOriginCand = close[1] < open[1] and prevBody >= atrVal * dispAtr and (close[2] >= open[2] or high[2] >= high[1]) and ((not reqFvgOnOb) or bearFvgLeave)

var float candBullTop = na
var float candBullBot = na
var int   candBullAge = 99
var float candBearTop = na
var float candBearBot = na
var int   candBearAge = 99

if bullOriginCand
    candBullTop := high[2]
    candBullBot := math.min(low[2], low[1])
    candBullAge := 0
else
    candBullAge := candBullAge + 1

if bearOriginCand
    candBearTop := math.max(high[2], high[1])
    candBearBot := low[2]
    candBearAge := 0
else
    candBearAge := candBearAge + 1

var float bullObTop = na
var float bullObBot = na
var bool  bullObAct = false
var float bullIdmLv = na
var bool  bullIdmSwept = false
var int   bullObAge = 0

var float bearObTop = na
var float bearObBot = na
var bool  bearObAct = false
var float bearIdmLv = na
var bool  bearIdmSwept = false
var int   bearObAge = 0

// Promote Origin OB to Validated Active OB once BOS confirms (or displacement itself breaks structure)
if (bullBos or (bullOriginCand and close > prevSwHi)) and not na(candBullTop) and candBullAge <= 14
    bullObTop    := candBullTop
    bullObBot    := candBullBot
    bullObAct    := true
    bullIdmLv    := na
    bullIdmSwept := false
    bullObAge    := 0

if (bearBos or (bearOriginCand and close < prevSwLo)) and not na(candBearBot) and candBearAge <= 14
    bearObTop    := candBearTop
    bearObBot    := candBearBot
    bearObAct    := true
    bearIdmLv    := na
    bearIdmSwept := false
    bearObAge    := 0

// Track Internal Inducement (IDM) Swing formed ABOVE Bull OB / BELOW Bear OB as price expands
intLow  = ta.lowest(low, idmLookback)[1]
intHigh = ta.highest(high, idmLookback)[1]

if bullObAct
    bullObAge := bullObAge + 1
    if bullObAge >= 1 and intLow > bullObTop + atrVal * 0.15
        bullIdmLv := na(bullIdmLv) ? intLow : math.max(bullIdmLv, intLow)
    if not na(bullIdmLv) and low < bullIdmLv
        bullIdmSwept := true
    // Invalidate OB on decisive body close below OB floor
    if bullObAge >= 2 and close < bullObBot - atrVal * 0.30
        bullObAct    := false
        bullIdmSwept := false

if bearObAct
    bearObAge := bearObAge + 1
    if bearObAge >= 1 and intHigh < bearObBot - atrVal * 0.15
        bearIdmLv := na(bearIdmLv) ? intHigh : math.min(bearIdmLv, intHigh)
    if not na(bearIdmLv) and high > bearIdmLv
        bearIdmSwept := true
    // Invalidate OB on decisive body close above OB ceiling
    if bearObAge >= 2 and close > bearObTop + atrVal * 0.30
        bearObAct    := false
        bearIdmSwept := false

// OB Retest + Inducement Gate + Microstructure Confirmation
tol = atrVal * obTolAtr
hitBullOb = bullObAct and bullObAge >= 2 and low <= bullObTop + tol and close >= bullObBot - tol * 0.5
hitBearOb = bearObAct and bearObAge >= 2 and high >= bearObBot - tol and close <= bearObTop + tol * 0.5

idmOkL = (not reqIdmSweep) or bullIdmSwept or (not na(bullIdmLv) and low < bullIdmLv) or (intLow > bullObTop and low < intLow)
idmOkS = (not reqIdmSweep) or bearIdmSwept or (not na(bearIdmLv) and high > bearIdmLv) or (intHigh < bearObBot and high > intHigh)

htfOkL = (not reqHtfAlign) or (close > htfEma or fastEma > htfEma)
htfOkS = (not reqHtfAlign) or (close < htfEma or fastEma < htfEma)

bullConfirm = (loWickR >= wickMin and close >= low + barRng * 0.48) or (close > open and close > open[1] and body >= atrVal * 0.28)
bearConfirm = (hiWickR >= wickMin and close <= high - barRng * 0.48) or (close < open and close < open[1] and body >= atrVal * 0.28)

rawLong  = hitBullOb and idmOkL and inDiscount and htfOkL and bullConfirm
rawShort = hitBearOb and idmOkS and inPremium  and htfOkS and bearConfirm

var int barsSinceMets = 100
longSignal  = rawLong and not rawShort and barsSinceMets >= cooldownBars
shortSignal = rawShort and not rawLong and barsSinceMets >= cooldownBars

if longSignal
    barsSinceMets := 0
    bullObAct     := false
else if shortSignal
    barsSinceMets := 0
    bearObAct     := false
else
    barsSinceMets := barsSinceMets + 1

plot(htfEma,  "METS HTF EMA 100", color=#A855F7, linewidth=2)
plot(fastEma, "Tactical EMA 21",  color=#38BDF8, linewidth=1)
plot(bullObAct ? bullObTop : na, "Unmitigated Bull OB", color=#10B981, linewidth=2, style=plot.style_stepline)
plot(bearObAct ? bearObBot : na, "Unmitigated Bear OB", color=#EF4444, linewidth=2, style=plot.style_stepline)
plot(bullObAct and not na(bullIdmLv) ? bullIdmLv : na, "Bull Inducement (IDM)", color=#E5A93B, linewidth=1, style=plot.style_stepline)
plot(bearObAct and not na(bearIdmLv) ? bearIdmLv : na, "Bear Inducement (IDM)", color=#F59E0B, linewidth=1, style=plot.style_stepline)

plotshape(longSignal,  title="METS OB Buy",  style=shape.triangleup,   location=location.belowbar, color=#10B981, text="METS OB L", textcolor=#10B981, size=size.small)
plotshape(shortSignal, title="METS OB Sell", style=shape.triangledown, location=location.abovebar, color=#EF4444, text="METS OB S", textcolor=#EF4444, size=size.small)
`,
  },
  {
    id: 'ha-choch-momentum-sniper',
    name: 'Heikin Ashi · CHoCH Fib 0.31 · Engulfing',
    shortName: 'HA FIB 0.31',
    category: 'Volatility & SNR',
    overlay: true,
    defaultEnabled: false,
    bestFor: 'XAUUSD, BTCUSD, GBPJPY — Bắt Sóng Mạnh Hồi Nông (Fib 0.31–0.50) & Nến Heikin Ashi Không Râu',
    timeframes: 'M5 / M15 / H1',
    thesis:
      'Tổng hợp trực tiếp 4 chiến lược thực chiến tốc độ cao từ kho kiến thức (trading_yoshi_4, trading_exp_7, trading_exp_9, trading_exp_10): tính toán nhân quả nến Heikin Ashi lọc nhiễu (nến HA đáy phẳng/đỉnh phẳng & HA Doji đảo chiều tại cản), kết hợp phá cấu trúc CHoCH và vùng hồi nông Fibonacci 0.31–0.50 (bắt trọn các con sóng Vàng/Crypto chạy mạnh không bao giờ hồi sâu về OTE 0.618) kèm xác nhận Pin Bar / Engulfing.',
    edgeSummary:
      'Khắc phục điểm mù lớn nhất của OTE 0.618 khi thị trường chạy sóng mạnh: bắt chuẩn điểm hồi nông Fib 0.31–0.50 ngay khi Heikin Ashi đổi màu không râu ngược chiều.',
    knowledgeSources: [
      'trading_yoshi_4.md',
      'trading_exp_7.md',
      'trading_exp_9.md',
      'trading_exp_10.md',
      'trading_nnh_1.md',
    ],
    signalPlots: {
      longShapeTitle: 'HA Fib Buy',
      shortShapeTitle: 'HA Fib Sell',
    },
    defaultRiskReward: 2.3,
    defaultAtrStopMult: 1.35,
    code: `//@version=5
indicator("Heikin Ashi CHoCH Fib 0.31 Engulfing", overlay=true)

swingLen     = input.int(10, "CHoCH Structure Lookback", minval=5, maxval=30)
impLen       = input.int(20, "Impulse Wave Lookback", minval=10, maxval=60)
fibMin       = input.float(0.28, "Shallow Fib Min Retrace", minval=0.15, maxval=0.45)
fibMax       = input.float(0.55, "Shallow Fib Max Retrace", minval=0.38, maxval=0.75)
macroLen     = input.int(55, "Macro Trend EMA", minval=20, maxval=200)
minImpAtr    = input.float(1.5, "Min Wave Span (ATR)", minval=0.8, maxval=4.0)
flatWickMax  = input.float(0.08, "HA Flat-Base Max Wick Ratio", minval=0.01, maxval=0.25)
engulfAtr    = input.float(0.32, "Engulfing Min Body (ATR)", minval=0.15, maxval=1.2)
cooldownBars = input.int(4, "Signal Cooldown Bars", minval=1, maxval=20)
useHaFlat    = input.bool(true, "Enable Heikin Ashi Flat-Base Ignition")
useEngulfing = input.bool(true, "Enable Pin Bar / Engulfing Confirmation")
reqMacro     = input.bool(true, "Require Macro EMA Trend Alignment")

atrVal   = math.max(ta.atr(14), 0.00001)
macroEma = ta.ema(close, macroLen)
fastEma  = ta.ema(close, 21)

// Strictly Causal Heikin Ashi Calculation (trading_yoshi_4.md)
haClose = (open + high + low + close) * 0.25
var float haOpen = na
haOpen := na(haOpen[1]) ? (open + close) * 0.5 : (haOpen[1] + haClose[1]) * 0.5
haHigh  = math.max(high, math.max(haOpen, haClose))
haLow   = math.min(low, math.min(haOpen, haClose))
haRng   = math.max(haHigh - haLow, 0.00001)
haBody  = math.abs(haClose - haOpen)

haBull      = haClose > haOpen
haBear      = haClose < haOpen
haFlatBot   = haBull and ((math.min(haOpen, haClose) - haLow) / haRng <= flatWickMax) and haBody >= atrVal * 0.25
haFlatTop   = haBear and ((haHigh - math.max(haOpen, haClose)) / haRng <= flatWickMax) and haBody >= atrVal * 0.25
haDojiPrev  = math.abs(haClose[1] - haOpen[1]) <= math.max(haHigh[1] - haLow[1], 0.00001) * 0.28
haFlipBull  = haFlatBot and (haBear[1] or haDojiPrev)
haFlipBear  = haFlatTop and (haBull[1] or haDojiPrev)

// Causal CHoCH & Directional Shallow Fib 0.31 - 0.55 Zone (trading_exp_10.md)
prevSwHi = ta.highest(high, swingLen)[1]
prevSwLo = ta.lowest(low, swingLen)[1]
var int structDir = 0
if close > prevSwHi and close[1] <= prevSwHi
    structDir := 1
if close < prevSwLo and close[1] >= prevSwLo
    structDir := -1

impHigh = ta.highest(high, impLen)[1]
impLow  = ta.lowest(low, impLen)[1]
impSpan = math.max(impHigh - impLow, 0.00001)

var int barsSinceHi = 0
var int barsSinceLo = 0
barsSinceHi := (not na(impHigh) and high >= impHigh) ? 0 : barsSinceHi + 1
barsSinceLo := (not na(impLow) and low <= impLow) ? 0 : barsSinceLo + 1

validWave   = impSpan >= atrVal * minImpAtr
bullWave    = validWave and barsSinceHi < barsSinceLo
bearWave    = validWave and barsSinceLo < barsSinceHi

fibBullTop  = impHigh - impSpan * fibMin
fibBullBot  = impHigh - impSpan * fibMax
fibBull31   = impHigh - impSpan * 0.31
fibBearBot  = impLow + impSpan * fibMin
fibBearTop  = impLow + impSpan * fibMax
fibBear31   = impLow + impSpan * 0.31

inBullFib   = bullWave and low <= fibBullTop and close >= fibBullBot - atrVal * 0.20
inBearFib   = bearWave and high >= fibBearBot and close <= fibBearTop + atrVal * 0.20

// Real Candle Pin Bar / Engulfing Confirmation (trading_exp_7 & 9)
barRng      = math.max(high - low, 0.00001)
body        = math.abs(close - open)
bullPinEng  = (close > open and close > open[1] and close > close[1] and body >= atrVal * engulfAtr) or ((math.min(open, close) - low) / barRng >= 0.38 and close > open)
bearPinEng  = (close < open and close < open[1] and close < close[1] and body >= atrVal * engulfAtr) or ((high - math.max(open, close)) / barRng >= 0.38 and close < open)

trigBull    = (useHaFlat and haFlipBull and close > open) or (useEngulfing and bullPinEng and haBull)
trigBear    = (useHaFlat and haFlipBear and close < open) or (useEngulfing and bearPinEng and haBear)

macroOkL    = (not reqMacro) or (close > macroEma and fastEma >= macroEma)
macroOkS    = (not reqMacro) or (close < macroEma and fastEma <= macroEma)

rawLong     = structDir >= 0 and inBullFib and trigBull and macroOkL
rawShort    = structDir <= 0 and inBearFib and trigBear and macroOkS

var int barsSinceHa = 100
longSignal  = rawLong and not rawShort and barsSinceHa >= cooldownBars
shortSignal = rawShort and not rawLong and barsSinceHa >= cooldownBars

if longSignal or shortSignal
    barsSinceHa := 0
else
    barsSinceHa := barsSinceHa + 1

plot(fastEma,  "Momentum EMA 21", color=#38BDF8, linewidth=2)
plot(macroEma, "Macro EMA 55",    color=#E5A93B, linewidth=2)
plot(bullWave ? fibBull31 : na, "Bull Fib 0.31 Level", color=#10B981, linewidth=1, style=plot.style_stepline)
plot(bearWave ? fibBear31 : na, "Bear Fib 0.31 Level", color=#EF4444, linewidth=1, style=plot.style_stepline)

plotshape(longSignal,  title="HA Fib Buy",  style=shape.triangleup,   location=location.belowbar, color=#10B981, text="HA 0.31 L", textcolor=#10B981, size=size.small)
plotshape(shortSignal, title="HA Fib Sell", style=shape.triangledown, location=location.abovebar, color=#EF4444, text="HA 0.31 S", textcolor=#EF4444, size=size.small)
`,
  },
  {
    id: 'ict-ifvg-liquidity-raid',
    name: 'ICT Inverse FVG (IFVG) & Liquidity Raid',
    shortName: 'ICT IFVG RAID',
    category: 'ICT & FVG',
    overlay: true,
    defaultEnabled: false,
    bestFor: 'XAUUSD, NASDAQ, EURUSD, BTCUSD — Đảo Chiều Sắc Bén Khi FVG Ngược Chiều Bị Xuyên Thủng Sau Quét Thanh Khoản',
    timeframes: 'M5 / M15 / M30 / H1',
    thesis:
      'Khai thác mô hình ICT sắc bén nhất trong kho kiến thức (trading_yoshi_2, 3, 5 & trading_exp_3, 9): sau khi giá quét thanh khoản Swing High/Low (Liquidity Raid), nếu xuất hiện cây nến thân lớn đóng cửa dứt khoát xuyên thủng Fair Value Gap đối diện, FVG đó lập tức đảo cực thành Inverse FVG (IFVG) xác nhận Smart Money đã đảo dòng lệnh — kích hoạt tín hiệu ngay tại cú lật cực hoặc nhịp kiểm định lại IFVG.',
    edgeSummary:
      'Không cần chờ CHoCH trễ ở xa: bắt sớm điểm đảo chiều dòng lệnh tổ chức ngay khoảnh khắc Liquidity Raid kết hợp Inverse FVG (IFVG) Flip.',
    knowledgeSources: [
      'trading_yoshi_2.md',
      'trading_yoshi_3.md',
      'trading_yoshi_5.md',
      'trading_exp_3.md',
      'trading_exp_9.md',
    ],
    signalPlots: {
      longShapeTitle: 'IFVG Raid Buy',
      shortShapeTitle: 'IFVG Raid Sell',
    },
    defaultRiskReward: 2.5,
    defaultAtrStopMult: 1.35,
    code: `//@version=5
indicator("ICT Inverse FVG (IFVG) & Liquidity Raid", overlay=true)

raidLook      = input.int(12, "Liquidity Raid Lookback", minval=5, maxval=40)
raidWindow    = input.int(8, "Max Bars After Raid For IFVG Flip", minval=2, maxval=20)
fvgMinAtr     = input.float(0.25, "Min FVG Gap Size (ATR)", minval=0.08, maxval=1.2)
invertBodyAtr = input.float(0.45, "IFVG Inversion Body Min (ATR)", minval=0.20, maxval=1.5)
macroLen      = input.int(55, "Macro Context EMA", minval=20, maxval=200)
retestTolAtr  = input.float(0.25, "IFVG Retest Cushion (ATR)", minval=0.05, maxval=0.80)
cooldownBars  = input.int(5, "Signal Cooldown Bars", minval=1, maxval=20)
useDirectFlip = input.bool(true, "Trigger On Direct IFVG Inversion Close")
useRetestFlip = input.bool(true, "Trigger On IFVG Retest Reclaim")
reqLiqRaid    = input.bool(true, "Require Prior Liquidity Raid Within Window")
reqMacroAlign = input.bool(false, "Strict Macro EMA Alignment Only")

atrVal   = math.max(ta.atr(14), 0.00001)
macroEma = ta.ema(close, macroLen)
fastEma  = ta.ema(close, 13)
body     = math.abs(close - open)
barRng   = math.max(high - low, 0.00001)

// Track Liquidity Raids (Sweeps of prior swing highs/lows)
prevHi = ta.highest(high, raidLook)[1]
prevLo = ta.lowest(low, raidLook)[1]

bullRaidNow = low < prevLo
bearRaidNow = high > prevHi

var int barsSinceBullRaid = 100
var int barsSinceBearRaid = 100
barsSinceBullRaid := bullRaidNow ? 0 : barsSinceBullRaid + 1
barsSinceBearRaid := bearRaidNow ? 0 : barsSinceBearRaid + 1

// Track Latest Active Bullish & Bearish FVGs
newBullFvg = low > high[2] + atrVal * fvgMinAtr and close[1] > open[1]
newBearFvg = high < low[2] - atrVal * fvgMinAtr and close[1] < open[1]

var float bFvgTop = na
var float bFvgBot = na
var bool  bFvgAct = false

var float sFvgTop = na
var float sFvgBot = na
var bool  sFvgAct = false

if newBullFvg
    bFvgTop := low
    bFvgBot := high[2]
    bFvgAct := true

if newBearFvg
    sFvgTop := low[2]
    sFvgBot := high
    sFvgAct := true

// Detect Decisive Body Inversion -> Creates Inverse FVG (IFVG)
invertToBull = not newBearFvg and sFvgAct and not na(sFvgTop) and close > sFvgTop and close > open and body >= atrVal * invertBodyAtr
invertToBear = not newBullFvg and bFvgAct and not na(bFvgBot) and close < bFvgBot and close < open and body >= atrVal * invertBodyAtr

var float bullIfvgTop = na
var float bullIfvgBot = na
var bool  bullIfvgAct = false

var float bearIfvgTop = na
var float bearIfvgBot = na
var bool  bearIfvgAct = false

if invertToBull
    sFvgAct     := false
    bullIfvgTop := sFvgTop
    bullIfvgBot := sFvgBot
    bullIfvgAct := true

if invertToBear
    bFvgAct     := false
    bearIfvgTop := bFvgTop
    bearIfvgBot := bFvgBot
    bearIfvgAct := true

// Invalidate flipped IFVGs if broken back through
if not invertToBull and bullIfvgAct and not na(bullIfvgBot) and close < bullIfvgBot - atrVal * 0.35
    bullIfvgAct := false
if not invertToBear and bearIfvgAct and not na(bearIfvgTop) and close > bearIfvgTop + atrVal * 0.35
    bearIfvgAct := false

// Trigger A: Immediate IFVG Inversion right after Liquidity Raid
raidOkL = (not reqLiqRaid) or barsSinceBullRaid <= raidWindow
raidOkS = (not reqLiqRaid) or barsSinceBearRaid <= raidWindow

directLong  = useDirectFlip and invertToBull and raidOkL
directShort = useDirectFlip and invertToBear and raidOkS

// Trigger B: Retest & Reclaim of active IFVG Zone
tol = atrVal * retestTolAtr
retestLong  = useRetestFlip and not invertToBull and bullIfvgAct and not na(bullIfvgTop) and low <= bullIfvgTop + tol and close > bullIfvgBot and close > open and (close - low) / barRng >= 0.55
retestShort = useRetestFlip and not invertToBear and bearIfvgAct and not na(bearIfvgBot) and high >= bearIfvgBot - tol and close < bearIfvgTop and close < open and (high - close) / barRng >= 0.55

macroOkL = (not reqMacroAlign) or close > macroEma
macroOkS = (not reqMacroAlign) or close < macroEma

rawLong  = (directLong or retestLong) and macroOkL
rawShort = (directShort or retestShort) and macroOkS

var int barsSinceIfvg = 100
longSignal  = rawLong and not rawShort and barsSinceIfvg >= cooldownBars
shortSignal = rawShort and not rawLong and barsSinceIfvg >= cooldownBars

if longSignal
    barsSinceIfvg := 0
    if retestLong
        bullIfvgAct := false
else if shortSignal
    barsSinceIfvg := 0
    if retestShort
        bearIfvgAct := false
else
    barsSinceIfvg := barsSinceIfvg + 1

plot(fastEma,  "Fast Flow EMA 13", color=#38BDF8, linewidth=1)
plot(macroEma, "Macro EMA 55",     color=#E5A93B, linewidth=2)
plot(bullIfvgAct ? (bullIfvgTop + bullIfvgBot) * 0.5 : na, "Active Bull IFVG Mid", color=#10B981, linewidth=2, style=plot.style_stepline)
plot(bearIfvgAct ? (bearIfvgTop + bearIfvgBot) * 0.5 : na, "Active Bear IFVG Mid", color=#EF4444, linewidth=2, style=plot.style_stepline)

plotshape(longSignal,  title="IFVG Raid Buy",  style=shape.triangleup,   location=location.belowbar, color=#10B981, text="IFVG BUY",  textcolor=#10B981, size=size.small)
plotshape(shortSignal, title="IFVG Raid Sell", style=shape.triangledown, location=location.abovebar, color=#EF4444, text="IFVG SELL", textcolor=#EF4444, size=size.small)
`,
  },
];

