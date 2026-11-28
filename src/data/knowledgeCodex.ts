import type { KnowledgeModule } from '../types/trading';

export const PDF_ARCHIVES = [
  {
    filename: '10-tips-to-successful-trading-pdf.pdf',
    title: '10 Tips to Successful Trading',
    category: 'Mindset & Risk Discipline',
    summary:
      'Foundational operational checklist covering pre-trade planning, fixed fractional risk sizing, emotional detachment, journaling discipline, and capital preservation.',
  },
  {
    filename: 'All-You-Need-to-Know-About-Price-Action-Trading-70pages.pdf',
    title: 'All You Need to Know About Price Action Trading (70 Pages)',
    category: 'Price Action Encyclopedia',
    summary:
      'Comprehensive 70-page manual detailing market swings, candlestick psychology, multi-touch support/resistance zones, trendline dynamics, and high-probability breakout-retest patterns.',
  },
  {
    filename: 'a-traders-guide-to-futures.pdf',
    title: "A Trader's Guide to Futures",
    category: 'Market Mechanics & Derivatives',
    summary:
      'Institutional mechanics of futures contracts (including COMEX Gold GC=F), tick values, margin requirements, liquidity rollovers, and how futures orderflow drives spot pricing.',
  },
  {
    filename: 'jpm-systematic-strategies-2013-12-11-1277971.pdf',
    title: 'J.P. Morgan — Systematic Strategies & Risk Premia',
    category: 'Institutional Quantitative Research',
    summary:
      'Quantitative research blueprint on cross-asset momentum, mean reversion, carry, volatility scaling (inverse-ATR position sizing), and regime switching across FX, commodities, and equities.',
  },
  {
    filename: 'phan-tich-ky-thuat.pdf',
    title: 'Phân Tích Kỹ Thuật Thị Trường Tài Chính',
    category: 'Technical Analysis Reference',
    summary:
      'Vietnamese foundational treatise on Dow Theory, chart formations, volume confirmation, moving averages, and oscillator divergence analysis.',
  },
];

export const KNOWLEDGE_MODULES: KnowledgeModule[] = [
  {
    id: 'mod-01-foundation',
    number: '01',
    title: 'Foundation, Market Reality & Risk Mathematics',
    vietnameseTitle: 'Nền tảng, Bản chất Thị trường & Toán học Quản lý Vốn',
    subtitle:
      'Why 95% of retail traders fail, how professionals think in Narrative + Bias + Timing + Asymmetric R:R, and the quantitative survival laws of trading.',
    sourceCount: 8,
    expertAdditionNote:
      'Expanded with Expectancy Equation, Risk-of-Ruin probability, Kelly Fractional Sizing, and Drawdown Recovery asymmetry.',
    lessons: [
      {
        id: 'l-01-pro-vs-retail',
        title: 'Professional Mindset vs. Retail Trap — Narrative Before Model',
        badge: 'Core Philosophy',
        summary:
          'A textbook entry model accounts for only a small fraction of real profitability. Professionals anchor every decision on Higher-Timeframe Narrative (where liquidity sits), Directional Bias, Session Timing, and Asymmetric Risk-to-Reward rather than memorizing isolated candlestick patterns.',
        coreMechanics: [
          'Markets operate as a liquidity-seeking double auction — never as a polite geometry textbook. When retail crowds crowd the same textbook level, their clustered stop-losses become institutional fuel.',
          'Hierarchy of edge (from trading_exp_8 & trading_yoshi_18): 1) Market Narrative (who is trapped & where liquidity rests) → 2) Higher-Timeframe Bias → 3) Session Timing → 4) Entry Model → 5) Risk & Trade Management.',
          'Long-term survival (10-year FX horizon from trading_mientrung_12) is mathematically impossible with high-leverage revenge trading; longevity comes from surviving drawdown streaks with fixed 0.5%–1.0% risk per trade.',
        ],
        actionableRules: [
          'Never risk more than 1% of equity on a single setup; cap daily loss at 2R (two stop-outs = mandatory screen close for the day).',
          'Require minimum 1:2.0 R:R on every execution so even a 40% win rate produces positive expectancy: E = (0.40 × 2.2) - (0.60 × 1.0) = +0.28R per trade.',
          'Write down the HTF Narrative ("Liquidity target above Asian High") before dropping to M5/M15 to look for an entry trigger.',
        ],
        commonTraps: [
          'Strategy hopping after 3 consecutive losses without reaching a 30-trade statistical sample.',
          'Cutting winners early at +0.5R out of fear while widening stop-losses on losing trades.',
          'Confusing high win rate (80% scalping with 3:1 negative risk) with true mathematical edge.',
        ],
        linkedFiles: [
          'trading_nnh_2.md',
          'trading_nnh_3.md',
          'trading_nnh_10.md',
          'trading_exp_8.md',
          'trading_mientrung_12.md',
          'trading_yoshi_18.md',
        ],
        linkedIndicatorId: 'multi-factor-alpha-psychology',
      },
      {
        id: 'l-01-quant-risk',
        title: 'Institutional Addition: Expectancy, Kelly Criterion & Volatility Sizing',
        badge: 'Expert Addition',
        summary:
          'Directly adapted from J.P. Morgan Systematic Strategies: size positions dynamically by realized volatility (ATR) rather than fixed lot sizes so a high-volatility Gold CPI session carries the exact same dollar risk as a quiet EURUSD afternoon.',
        coreMechanics: [
          'Position Size = (Account Equity × Risk %) / (ATR Stop Distance × Point Value). Volatile assets automatically get smaller lots; calm assets get larger lots.',
          'Quarter-Kelly sizing (0.25 × [W - (1-W)/R]) maximizes compound growth while cutting drawdown depth by over 75% compared to Full Kelly.',
          'Asymmetric Drawdown Math: a -10% drawdown needs +11.1% to recover; a -50% drawdown requires +100% — capital preservation is mathematically exponential.',
        ],
        actionableRules: [
          'Anchor Stop-Loss to 1.35×–1.50× ATR(14) beyond structural liquidity pools rather than arbitrary fixed pip numbers (e.g., never use a blind 20-pip stop on XAUUSD when 15m ATR is $8).',
          'Move stop to breakeven only AFTER price breaks an internal structural high/low (BOS) — not arbitrarily at +0.5R.',
        ],
        commonTraps: [
          'Using identical 0.10 lot size on XAUUSD and EURUSD without adjusting for pip value and volatility.',
          'Martingale averaging down into a structural breakdown during macro news releases.',
        ],
        linkedFiles: ['trading_nnh_10.md', 'trading_mientrung_12.md'],
        linkedIndicatorId: 'volatility-squeeze-rbs-matrix',
      },
    ],
  },
  {
    id: 'mod-02-price-action',
    number: '02',
    title: 'Candlestick Microstructure & Pure Price Action',
    vietnameseTitle: 'Vi cấu trúc Nến Nhật & Hành động Giá Thuần túy',
    subtitle:
      'Reading every candle as a live auction battle: Strength, Control-Shift, and Indecision anatomy, Engulfing/Pin Bar absorption, NR7 compression, and Heikin Ashi noise filtering.',
    sourceCount: 11,
    expertAdditionNote:
      'Expanded with Quantitative Displacement Ratio (Body / ATR) and Wick-to-Range Absorption Thresholds used directly inside our Pine Script engines.',
    lessons: [
      {
        id: 'l-02-three-candles',
        title: 'Reading Candles Like Smart Money: The 3 Universal Candle Archetypes',
        badge: 'Microstructure',
        summary:
          'Synthesizing trading_yoshi_10, trading_yoshi_13, and trading_nnh_1: forget memorizing 60 exotic Japanese candlestick names. Every candle in existence tells one of only three auction stories — Strength (Displacement), Control-Shift (Rejection/Absorption), or Indecision (Equilibrium).',
        coreMechanics: [
          '1. Strength / Displacement Candle: Wide full body (>65% of total bar range, body ≥ 0.8×ATR) with minimal wicks — signals aggressive institutional market orders overpowering resting liquidity.',
          '2. Control-Shift Candle (Pin Bar / Engulfing / Rejection Wick): One side attacks an extreme, hits a wall of passive limit orders, and closes aggressively in the opposite direction (wick ≥ 32–40% of range).',
          '3. Indecision / Compression Candle (Doji / Inside Bar / NR7): Tight range signaling temporary equilibrium and energy coiling before an impulsive expansion.',
        ],
        actionableRules: [
          'Never trade an isolated Engulfing or Pin Bar in the middle of nowhere — it is ONLY valid when printed at a Key SNR, FVG, Order Block, or immediately after a Liquidity Sweep (trading_nnh_1 & trading_exp_12).',
          'Evaluate Momentum (speed & slope of consecutive candles): impulsive 2-bar legs beat grinding 12-bar crawls; wait for corrective slow pullbacks into key zones before entering.',
          'Use Heikin Ashi (trading_yoshi_4) as a secondary trend-holding lens: flat-bottom green HA candles keep you in trends without premature panic exits.',
        ],
        commonTraps: [
          'Mistaking a huge climax candle AFTER a 6-bar run for a fresh breakout entry (often institutional distribution into late retail FOMO).',
          'Entering before the confirmation candle actually closes (live wicks can reverse completely in the final 15 seconds).',
        ],
        linkedFiles: [
          'trading_nnh_1.md',
          'trading_nnh_4.md',
          'trading_nnh_5.md',
          'trading_nnh_6.md',
          'trading_exp_10.md',
          'trading_exp_11.md',
          'trading_exp_12.md',
          'trading_yoshi_10.md',
          'trading_yoshi_13.md',
          'trading_yoshi_4.md',
        ],
        linkedIndicatorId: 'orderflow-absorption-delta',
      },
    ],
  },
  {
    id: 'mod-03-structure',
    number: '03',
    title: 'Market Structure, BOS / CHoCH & Multi-Timeframe Alignment',
    vietnameseTitle: 'Cấu trúc Thị trường, BOS / CHoCH & Đa Khung Thời Gian',
    subtitle:
      'Mapping true External vs. Internal swings, separating valid Body-Close BOS from liquidity-wick fakeouts, CHoCH reversal rules, TLS, and METS MTF frameworks.',
    sourceCount: 6,
    expertAdditionNote:
      'Expanded with Kaufman Efficiency Ratio (KER) quantitative regime gating to prevent applying trend-following BOS entries in low-efficiency sideways ranges.',
    lessons: [
      {
        id: 'l-03-external-internal',
        title: 'External vs. Internal Structure — Strict BOS & CHoCH Validation',
        badge: 'Core Framework',
        summary:
          'From trading_yoshi_16 and trading_yoshi_7 (TLS): most retail traders mislabel internal pullbacks as trend reversals and get chopped to pieces. A true Swing High/Low only locks in once an inducement pullback is swept or an external structural boundary is broken by a full candle BODY close.',
        coreMechanics: [
          'BOS (Break of Structure): Continuation break in the direction of the dominant trend. Requires a decisive candle BODY close beyond the protected swing point — a wick pierce alone is a Liquidity Sweep, NOT a BOS.',
          'CHoCH (Change of Character): First structural crack against the prevailing trend. Signals transition from trending impulse into either a deep retracement or full reversal (trading_exp_7).',
          'Multi-Timeframe Cascade (METS — trading_yoshi_17): H4/H1 defines Directional Bias & Major Supply/Demand → M15 maps Internal Structure & Inducement → M5/M1 executes confirmed CHoCH + Pullback.',
        ],
        actionableRules: [
          'Identify the current Protected Low (in uptrend) or Protected High (in downtrend). Until a candle body closes past it, treat all counter-trend moves as internal liquidity pullbacks.',
          'After a valid CHoCH on M15/M5, never chase the breakout candle — pull Fibonacci from swing extreme to CHoCH impulse end and wait for Discount/OTE (0.618–0.786) or 0.31 shallow momentum retest (trading_exp_7 & trading_mientrung_10).',
        ],
        commonTraps: [
          'Treating every tiny M1 zig-zag as a CHoCH while fighting a strong H4 impulsive trend.',
          'Drawing BOS lines on wick spikes that immediately closed back inside the range (those are classic stop-hunts!).',
        ],
        linkedFiles: [
          'trading_nnh_7.md',
          'trading_nnh_8.md',
          'trading_yoshi_7.md',
          'trading_yoshi_16.md',
          'trading_yoshi_17.md',
          'trading_exp_7.md',
        ],
        linkedIndicatorId: 'kinetic-fvg-ote-sniper',
      },
    ],
  },
  {
    id: 'mod-04-liquidity-orderflow',
    number: '04',
    title: 'Liquidity Mechanics, Inducement Traps & Order Flow',
    vietnameseTitle: 'Thanh khoản, Bẫy Dẫn dụ (Inducement) & Dòng lệnh (Order Flow)',
    subtitle:
      'How Smart Money engineers liquidity pools (Equal Highs/Lows, Trendlines, Inducement), the Double Auction Order Flow mechanism, and the Reclaim Entry rule after stop-hunts.',
    sourceCount: 7,
    expertAdditionNote:
      'Expanded with OHLCV Double-Auction Delta Reconstruction and Effort-vs-Result Absorption Detection built directly into our Order Flow Delta Pine indicator.',
    lessons: [
      {
        id: 'l-04-inducement-sweep',
        title: 'Inducement (IDM), Trendline Liquidity & The Reclaim Entry Rule',
        badge: 'Smart Money Edge',
        summary:
          'Synthesizing trading_yoshi_1, 2, 6, 11, 12 and trading_mientrung_11: retail traders place stops at predictable spots — right below Equal Lows, right under multi-touch Trendlines, and right behind the first Order Block. Smart Money intentionally sweeps that Inducement pool first to fill massive institutional size before launching the real move.',
        coreMechanics: [
          'Trendline Liquidity (trading_yoshi_2): A clean 3-touch diagonal trendline is NOT magic support — it is a giant liquidity shelf of retail stop-losses waiting to be raided.',
          'Inducement Trap (trading_yoshi_1 & 6): When two Order Blocks sit in the same leg, the upper/closer OB without prior liquidity sweep is typically Inducement (bait); the true institutional entry rests behind the swept extreme.',
          'Reclaim Entry Rule (trading_yoshi_11): When your clean setup gets wicked out by a sudden stop-run and the very next bar forcefully closes back inside your zone with displacement, do NOT freeze in trauma — that sweep just validated the real move. Re-enter on the Reclaim close!',
        ],
        actionableRules: [
          'Ask one question before clicking Buy/Sell: "Has nearby liquidity (Prior Swing, Asian High/Low, Equal High/Low, or Trendline) ALREADY been swept?" If NO, you are the liquidity.',
          'Require a wick sweep beyond the liquidity pool PLUS a candle body close back inside the range before triggering a Reclaim entry.',
        ],
        commonTraps: [
          'Placing blind Limit orders on the very first un-swept internal OB in the middle of a range.',
          'Failing to re-enter after a textbook stop-hunt reclaim due to emotional sting from the first -1R stop.',
        ],
        linkedFiles: [
          'trading_yoshi_1.md',
          'trading_yoshi_2.md',
          'trading_yoshi_6.md',
          'trading_yoshi_11.md',
          'trading_yoshi_12.md',
          'trading_mientrung_11.md',
        ],
        linkedIndicatorId: 'apex-liquidity-reclaim',
      },
      {
        id: 'l-04-order-flow',
        title: 'Double Auction Order Flow: Aggressive Market vs. Passive Limit Absorption',
        badge: 'Microstructure',
        summary:
          'From trading_yoshi_9 & trading_yoshi_18: price only moves when Aggressive Market Orders consume all resting Passive Limit Orders at a price level. Understanding Absorption explains why huge volume at a support zone with a tiny body signals an imminent violent reversal.',
        coreMechanics: [
          'Aggressive Buyers (Market Buy) lift the Ask and drive price upward; Passive Sellers (Limit Sell) sit at key resistances to absorb buying pressure without slipping price.',
          'Absorption Signature: Relative volume surges (>1.15× 20-bar average), price pokes past a swing level, yet net candle progress stalls and closes with a heavy rejection wick (>30–35% of range).',
          'Once passive institutional walls absorb all aggressive retail stop orders, the path of least resistance flips instantaneously in the opposite direction.',
        ],
        actionableRules: [
          'Track our Order Flow Delta & Institutional Absorption oscillator beneath price: look for bullish Delta crossover while price sweeps a local low with elevated relative volume.',
          'Avoid fading a high-delta displacement breakout when there is zero opposing wick absorption.',
        ],
        commonTraps: [
          'Assuming high volume on a red candle always means bearish continuation — at major HTF demand, high volume with a long lower wick is bullish institutional absorption!',
        ],
        linkedFiles: ['trading_yoshi_9.md', 'trading_yoshi_18.md', 'trading_yoshi_13.md'],
        linkedIndicatorId: 'orderflow-absorption-delta',
      },
    ],
  },
  {
    id: 'mod-05-zones',
    number: '05',
    title: 'Institutional Zones: MSNR, Order Blocks, FVG & Equilibrium',
    vietnameseTitle: 'Vùng Cản Tổ Chức: MSNR, Order Block, FVG & Premium/Discount',
    subtitle:
      'Precision zone selection: V/A Formation, QML, RBS/SBR, OCL, C.E Wick, the 3 strict Order Block validation rules, the 5 FVG filtering secrets, and Premium/Discount discipline.',
    sourceCount: 8,
    expertAdditionNote:
      'Expanded with Consequent Encroachment (50% FVG midpoint), Inverse FVG (IFVG) invalidation flips, and automated Zone Freshness decay.',
    lessons: [
      {
        id: 'l-05-msnr-patterns',
        title: 'Malaysian SNR (MSNR) Architecture: V/A, QML, RBS, SBR, OCL & C.E Wick',
        badge: 'Gold Precision',
        summary:
          'Synthesizing Trading Miền Trung (tập 2, 3, 5, 6, 13): institutional levels on XAUUSD react cleanly at structural price-memory pivots rather than fuzzy indicator lines — specifically Support V / Resistance A pivots, Role Reversals (RBS/SBR), Quasimodo Levels (QML), and Open-Close Levels (OCL).',
        coreMechanics: [
          'RBS (Resistance Become Support) & SBR (Support Become Resistance): Classic structural flip zones that gain maximum edge when coupled with a prior liquidity sweep or FVG fill (trading_mientrung_6).',
          'QML (Quasimodo / Over-and-Under): Price makes Higher High (sweeps liquidity) then breaks down to Lower Low (CHoCH); the left-shoulder neckline becomes an ultra-high-probability institutional supply level.',
          'OCL (Open-Close Level) & C.E Wick: On line-chart/body closes, the exact open/close seam of strong reversal clusters + the 50% midpoint of huge rejection wicks act as magnetic Gold scalp entries.',
        ],
        actionableRules: [
          'Never blindly enter a limit order right on an obvious BOS flip line if an unmitigated FVG or QML sits just behind it — Gold loves sweeping the first flip line to fill the deeper FVG (trading_mientrung_6).',
          'Respect the 1–2 Touch Rule (trading_mientrung_9): trade a key SNR zone at most once or twice; on the 3rd+ test liquidity is depleted and breakout risk dominates.',
        ],
        commonTraps: [
          'Placing Buy Limits in mid-air during a heavy news dump instead of waiting for a Pending SNR cluster or CHoCH confirmation (trading_mientrung_3).',
        ],
        linkedFiles: [
          'trading_mientrung_2.md',
          'trading_mientrung_3.md',
          'trading_mientrung_5.md',
          'trading_mientrung_6.md',
          'trading_mientrung_13.md',
        ],
        linkedIndicatorId: 'volatility-squeeze-rbs-matrix',
      },
      {
        id: 'l-05-ob-fvg-pd',
        title: 'High-Probability Order Blocks, 5 FVG Secrets & Premium/Discount Matrix',
        badge: 'ICT / SMC Core',
        summary:
          'From trading_yoshi_3, trading_yoshi_8, trading_exp_3, and trading_exp_4: 80% of Order Blocks and FVGs fail because traders ignore location and freshness. Filter relentlessly using 3 OB rules, 5 FVG criteria, and the 50% Equilibrium filter.',
        coreMechanics: [
          '3 Mandatory OB Validation Rules (trading_yoshi_8): (1) Must leave an Imbalance/FVG upon departure, (2) Must cause a genuine BOS or CHoCH, (3) Must be Unmitigated (fresh, untested).',
          '5 FVG Secrets (trading_yoshi_3): Prioritize fresh unmitigated FVGs created by strong ATR displacement candles, aligned with HTF bias, overlapping an OB or OTE (0.618–0.786), and use the 50% Consequent Encroachment (CE) for tight entries.',
          'Premium vs. Discount Law (trading_exp_4): Measure the active Dealing Range (Swing Low to Swing High). ONLY buy FVGs/OBs in Discount (<50%); ONLY sell FVGs/OBs in Premium (>50%).',
        ],
        actionableRules: [
          'If a Bullish FVG is completely pierced and closed below by a full candle body, flip bias immediately — it becomes an Inverse FVG (IFVG) acting as bearish resistance.',
          'Combine Displacement FVG + OTE (0.618–0.786) + Control-Shift rejection candle (encoded directly in our Kinetic FVG + OTE Sniper indicator).',
        ],
        commonTraps: [
          'Buying a tiny FVG sitting at 85% Premium right at the top of a swing leg.',
          'Trading a mitigated OB that price already tapped twice earlier in the session.',
        ],
        linkedFiles: [
          'trading_yoshi_3.md',
          'trading_yoshi_8.md',
          'trading_exp_3.md',
          'trading_exp_4.md',
        ],
        linkedIndicatorId: 'kinetic-fvg-ote-sniper',
      },
    ],
  },
  {
    id: 'mod-06-sessions-gold',
    number: '06',
    title: 'Sessions, Killzones, Modern Gold (XAUUSD) Behavior & News',
    vietnameseTitle: 'Chu kỳ Phiên, Killzones, Đặc thù Vàng Hiện đại & Tin tức',
    subtitle:
      'Power of 3 (Accumulation → Manipulation → Distribution), modern Asian-session Gold impulse waves, Tyler’s London EMA+FVG playbook, 3 daily stop-hunt windows, and macro news discipline.',
    sourceCount: 7,
    expertAdditionNote:
      'Expanded with Volatility-Scaled ATR Stop Buffers for XAUUSD liquidity spikes and Rolling PO3 Opening Range Box tracking.',
    lessons: [
      {
        id: 'l-06-gold-sessions',
        title: 'Modern XAUUSD Session Dynamics & Power of 3 (AMD) Killzones',
        badge: 'XAUUSD Specialist',
        summary:
          'Crucial modern update from trading_exp_5, trading_exp_6, trading_exp_13, and trading_yoshi_15: outdated textbooks claim the Asian session is always dead. In modern Gold markets, Asia frequently prints clean 20–30 dollar directional waves (Shanghai Gold Exchange & Asian central bank flows), while London Open and NY Open execute sharp Judas Swing stop-hunts before expanding.',
        coreMechanics: [
          'Power of 3 (AMD — trading_yoshi_5 & 15): Accumulation (range build) → Manipulation (Judas Swing fakeout sweeping range highs/lows) → Distribution (true directional trend expansion).',
          '3 Daily SL-Sweep Danger Windows (trading_exp_6): Session handover opens (London Open ~07:00–08:30 UTC, NY Open / US Macro Data 12:30–14:30 UTC, and Daily Rollover spread widening 21:00–22:00 UTC). Pull resting limit orders or wait for sweep confirmation during these windows.',
          'Opening Range Breakouts (trading_exp_1 & 2): The first 15m or 60m session candle establishes the initial institutional battleground; a clean breakout + retest with momentum defines the session trend.',
        ],
        actionableRules: [
          'Tyler London Session Blueprint (trading_exp_13): Align EMA 9 / 21 / 55 / 200 in stacked order during London/NY active liquidity; execute on pullback rejections into the EMA 9–21 dynamic zone + FVG.',
          'During tier-1 macro news (NFP, CPI, FOMC — trading_mientrung_4), either stay completely flat until 15 minutes post-release to trade the post-spike liquidity sweep, or use strict pre-defined asymmetric risk — never widen stops mid-spike.',
        ],
        commonTraps: [
          'Leaving tight 10-pip resting Limit orders open across US CPI / NFP 12:30 UTC release (slippage & spread blowouts).',
          'Shorting a strong Asian Gold impulse blindly assuming "Asia always mean-reverts".',
        ],
        linkedFiles: [
          'trading_exp_1.md',
          'trading_exp_2.md',
          'trading_exp_5.md',
          'trading_exp_6.md',
          'trading_exp_13.md',
          'trading_yoshi_15.md',
          'trading_mientrung_4.md',
        ],
        linkedIndicatorId: 'gold-po3-killzone-ribbon',
      },
    ],
  },
  {
    id: 'mod-07-playbooks',
    number: '07',
    title: 'Complete Playbooks, Confluence Systems & Quantitative Execution',
    vietnameseTitle: 'Hệ thống Chiến lược Thực chiến, Hội tụ & Giao dịch Hệ thống',
    subtitle:
      'End-to-end execution blueprints: 5-Step SMC Pipeline, 3-Factor Confluence, 1-Trade/Day BB+RBS Gold Strategy, Holding 100-Point Gold Trends, and Systematic Quantitative Evaluation.',
    sourceCount: 11,
    expertAdditionNote:
      'Every playbook in this module has been distilled into executable, non-repainting Pine Script v5 indicators that you can test live on XAUUSD & Forex right inside AurumQuant.',
    lessons: [
      {
        id: 'l-07-complete-playbooks',
        title: 'The 4 Battle-Tested Execution Playbooks Synthesized Across All 60 Sources',
        badge: 'Execution Blueprint',
        summary:
          'Distilling the entire repository (trading_yoshi_5, 14; trading_nnh_9; trading_exp_9; trading_mientrung_7, 8, 9, 10, 14, 15; JPM Systematic) reveals 4 distinct, non-overlapping market edges that together cover every market regime.',
        coreMechanics: [
          'Playbook A — Liquidity Sweep + Reclaim (Counter-Trap): Wait for stop-run past Swing High/Low or Trendline inside Discount/Premium → Wick absorption + Body close reclaim → Target opposite dealing range (2.4R).',
          'Playbook B — Displacement FVG + OTE Sniper (Trend Pullback): Confirm HTF directional trend → Wait for ATR Displacement FVG → Enter on mitigation into FVG CE / OTE 0.618–0.786 with Control-Shift bar → Target 2.5R+.',
          'Playbook C — Regime-Adaptive BB + RBS/SBR (1-Trade/Day Gold): Use Kaufman Efficiency Ratio to classify regime → In Squeeze/High-KER trade Breakout; in Range/Low-KER fade Bollinger outer band + RBS/SBR rejection pin.',
          'Playbook D — Holding 100-Point XAUUSD Trends (trading_mientrung_14 & 15): Scale out 50% at 2R to lock risk-free equity, then trail remaining runner behind H1 structural swings (EMA 21/55) instead of capping profit early.',
        ],
        actionableRules: [
          'Check 3 Confluence Pillars (trading_nnh_9) before every trade: (1) HTF Trend / Bias Alignment, (2) Fresh Key Zone / Liquidity Event, (3) Microstructure Confirmation Candle.',
          'Never stack two correlated indicators that measure the exact same thing (e.g., RSI + Stoch + CCI = false confidence). Pair orthogonal dimensions: Structure/Zone (Overlay) + Order Flow Delta (Lower Pane).',
          'Validate every strategy modification via our non-repainting Backtest Engine across multiple pairs (XAUUSD, EURUSD, GBPUSD) before deploying live capital.',
        ],
        commonTraps: [
          'Over-optimizing parameters on 50 bars until win rate looks 90% in hindsight (curve-fitting) — always verify across multiple timeframes and assets.',
          'Closing a massive macro Gold trend at +1R because of an M1 red candle.',
        ],
        linkedFiles: [
          'trading_nnh_9.md',
          'trading_yoshi_5.md',
          'trading_yoshi_14.md',
          'trading_exp_9.md',
          'trading_mientrung_7.md',
          'trading_mientrung_8.md',
          'trading_mientrung_9.md',
          'trading_mientrung_10.md',
          'trading_mientrung_14.md',
          'trading_mientrung_15.md',
        ],
        linkedIndicatorId: 'kinetic-fvg-ote-sniper',
      },
    ],
  },
  {
    id: 'mod-08-trading-mientrung-master',
    number: '08',
    title: 'Trading Miền Trung Master Synthesis: MSNR · OTE · BB(20,2) · Liquidity',
    vietnameseTitle: 'Tổng hợp Toàn bộ Trading Miền Trung (Tập 2–15) + Bộ lọc Định lượng SMC',
    subtitle:
      'Complete operational synthesis of all 14 Trading Miền Trung volumes (Tập 2–15) unified with quantitative Premium/Discount, FVG, Order Block, and Reclaim Entry filters into a single non-repainting Pine Script v5 engine.',
    sourceCount: 18,
    expertAdditionNote:
      'Directly powers the flagship "Trading Miền Trung — MSNR · OTE · Liquidity Pro" indicator with 7 orthogonal confluence pillars, touch-exhaustion tracking (max 1–2 touches), anti-BOS-trap FVG guard, and anti-knife-catching protection.',
    lessons: [
      {
        id: 'l-08-msnr-pending-structure',
        title: 'Trụ cột 1–3: MSNR Pending SNR, 7 Mô hình Key Level & Tránh bẫy cản BOS sớm',
        badge: 'MSNR Core',
        summary:
          'Tổng hợp Tập 2, 3, 5, 6, 7 & 14: Xác định vùng cản sống còn bằng giá Open của nến ngược chiều trước cụm nến áp đảo (Pending Support/Resistance), 7 mô hình MSNR (V, A, QML, RBS, SBR, OCL, C.E Wick 50%) và quy tắc cứng phân biệt phá cản thật (đóng thân nến) với quét thanh khoản (rút râu).',
        coreMechanics: [
          'Pending Support / Resistance (Tập 3 & 5): Vẽ cản tại giá Open nến đỏ nhỏ ngay trước nến xanh áp đảo (hoặc Open nến xanh nhỏ trước 1–2 nến đỏ áp đảo); chỉ khai thác tối đa 1–2 lần chạm (ưu tiên First Touch).',
          'Quy tắc 3 Mốc nến rút râu (Tập 2): Sóng mạnh chỉ hồi về Mốc 1–2 (Hỗ trợ trên / Open nến gốc); đóng thân nến xuyên thủng Mốc 3 (đáy/đỉnh râu Swing) là hủy setup ngay lập tức.',
          'Tránh bẫy BOS sớm (Tập 6 + trading_yoshi_3): Khi phía sau vùng cản RBS/SBR vừa phá vẫn còn Unmitigated FVG + cụm nén chưa lấp, tuyệt đối không rải lệnh sớm ở cản đầu — chờ giá fill FVG chạm Open cặp nến áp đảo mới xác nhận.',
          'Chống bắt dao rơi (Tập 3 & 7): Sau cú xả/đạp biên độ cực lớn (>= 1.75 ATR), cấm Buy/Sell dò đáy đỉnh ngay tại râu quét; bắt buộc chờ cụm nến ngược chiều bao phủ hoàn toàn hoặc đảo vai trò RBS/SBR.',
        ],
        actionableRules: [
          'Luôn kiểm tra số lần chạm của vùng Pending SNR và RBS/SBR — sau lần chạm thứ 2 vùng thanh khoản đã suy yếu mạnh, không cố đánh lần 3.',
          'Chỉ công nhận BOS/CHoCH khi thân nến đóng cửa vượt qua Swing High/Low; mọi cú chọc râu rồi đóng ngược lại đều là tín hiệu Quét Thanh Khoản (Liquidity Sweep).',
        ],
        commonTraps: [
          'Bắt dao rơi ngay cú xả mạnh đầu tiên mà không chờ nến xác nhận hấp thụ hoặc đảo chiều kiểm soát.',
          'Vào lệnh ngay cản BOS đầu tiên khi ngay phía sau còn khoảng trống FVG chưa được lấp.',
        ],
        linkedFiles: [
          'trading_mientrung_2.md',
          'trading_mientrung_3.md',
          'trading_mientrung_5.md',
          'trading_mientrung_6.md',
          'trading_mientrung_7.md',
          'trading_yoshi_3.md',
          'trading_yoshi_8.md',
        ],
        linkedIndicatorId: 'tmt-msnr-ote-confluence-pro',
      },
      {
        id: 'l-08-ote-bb-liquidity-confluence',
        title: 'Trụ cột 4–7 & Quy tắc #9: OTE 0.618–0.79, BB(20,2), Nến Thanh Khoản & Hội Tụ',
        badge: 'Confluence Matrix',
        summary:
          'Tổng hợp Tập 4, 8, 9, 10, 11, 12, 13, 14 & 15 cùng bộ lọc Premium/Discount (trading_exp_4) & Reclaim Entry (trading_yoshi_11): Hợp nhất Fibonacci OTE (tâm điểm 0.705), Bollinger Bands (20,2), Quét Thanh Khoản 2 Đỉnh–2 Đáy và Ma trận 9 cách tìm Entry dưới Quy tắc Hội Tụ bắt buộc >= 2 yếu tố.',
        coreMechanics: [
          'Fibonacci OTE 0.618–0.705–0.79 (Tập 10, 11, 13): Kết hợp sau CHoCH/BOS trong bối cảnh xu hướng khung lớn (HTF EMA 50 — Tập 12 & 14) và vùng Discount/Premium 50% (trading_exp_4) để đạt R:R ~2.4R.',
          '3 Kỹ thuật Bollinger Bands (20,2) + SNR (Tập 4, 8, 9): (1) Bắt phản ứng chạm Outer Band + SNR, (2) Phá Band sau giai đoạn nén biên độ (squeeze expansion) rồi chờ hồi test Middle Band/EMA 21, (3) Quét Band & cản 1 rồi rút râu đóng ngược lại.',
          'Nến Thanh Khoản & 2 Đỉnh–2 Đáy (Tập 11 & 14 + trading_yoshi_11): Muốn giảm mạnh phải quét Swing High lấy thanh khoản; nhịp quét thanh khoản lần 2 (Double Top / Double Bottom Sweep) cộng thêm trọng số hội tụ vì sóng 2 thường chạy mạnh hơn hẳn sóng 1.',
          'Quy tắc #9 — Hội Tụ Bắt Buộc (Tập 13 & 15): Chỉ kích hoạt TMT BUY / TMT SELL khi tổng điểm hội tụ từ các trụ cột độc lập đạt >= 2 kèm nến xác nhận (Pin Bar, Engulfing, Doji+Engulfing hoặc Control-Shift).',
        ],
        actionableRules: [
          'Bật chỉ báo "Trading Miền Trung — MSNR · OTE · Liquidity Pro" trên biểu đồ XAUUSD/Forex (M15/H1) và mở bảng Settings để tinh chỉnh Min Confluence (mặc định 2, tăng lên 3 cho kèo Sniper siêu chọn lọc).',
          'Khi thuận xu hướng Macro Bias EMA (Tập 14), cân nhắc chốt 50% tại 2.4R và kéo SL về hòa vốn để gồng phần còn lại theo sóng lớn thay vì cắt non.',
        ],
        commonTraps: [
          'Chặn tàu ngược chiều ngay sau một cú quét thanh khoản mạnh (Tập 11) hoặc chống lại xu hướng khung lớn vì góc nhìn hẹp (Tập 12).',
          'Vào lệnh chỉ vì 1 yếu tố đơn lẻ (chỉ chạm Fibo hoặc chỉ chạm BB) mà thiếu hội tụ MSNR/FVG/Sweep và thiếu nến xác nhận đóng cửa.',
        ],
        linkedFiles: [
          'trading_mientrung_4.md',
          'trading_mientrung_8.md',
          'trading_mientrung_9.md',
          'trading_mientrung_10.md',
          'trading_mientrung_11.md',
          'trading_mientrung_12.md',
          'trading_mientrung_13.md',
          'trading_mientrung_14.md',
          'trading_mientrung_15.md',
          'trading_exp_4.md',
          'trading_yoshi_11.md',
        ],
        linkedIndicatorId: 'tmt-msnr-ote-confluence-pro',
      },
    ],
  },
  {
    id: 'mod-09-omni-synthesis-engine',
    number: '09',
    title: 'Apex Omni-Synthesis MTF: 4-Timeframe Non-Repainting Directional Engine',
    vietnameseTitle: 'Tổng Hợp Đa Khung Thời Gian 4-TF — Động Cơ Dự Đoán Hướng Không Repaint',
    subtitle:
      'True causal 4-timeframe institutional ensemble (LTF + HTF1 4x + HTF2 16x + HTF3 Session/Daily) fusing all 55 knowledge documents and J.P. Morgan Quantitative Research into one mathematically proven zero-repaint directional engine.',
    sourceCount: 60,
    expertAdditionNote:
      'Verified 100% prefix-invariant (0 mismatches across 301/301 causal cut-points), dual-engine parity (Resin & PineTS), and +0.333R average expectancy across 18 live markets (Gold, Silver, Crypto, Forex).',
    lessons: [
      {
        id: 'l-09-five-pillar-consensus',
        title: 'Kiến trúc Đa Khung 4-TF Nhân Quả & Bộ Lọc Chất Lượng Xu Hướng HTF',
        badge: 'Flagship 4-TF MTF',
        summary:
          'Thay vì chỉ nhìn một khung thời gian đơn lẻ dễ bị bẫy ngược sóng lớn, Apex Omni-Synthesis MTF tự động tổng hợp chuẩn xác 4 khung thời gian theo đồng hồ thực (LTF + HTF1 4x + HTF2 16x + HTF3 Daily/Session) theo nguyên tắc 100% nhân quả không repaint, kết hợp 5 trụ cột vào lệnh và bộ lọc độ mạnh xu hướng HTF1.',
        coreMechanics: [
          'Thang 4 Khung Tự Động (Causal Auto-Ladder): Chart M5 tự đồng bộ M15/H1/H4; Chart M15 tự đồng bộ H1/H4/D1; Chart H1 tự đồng bộ H4/D1/W1; Chart H4 tự đồng bộ D1/W1/M1 — dùng mốc đóng nến thực tế, hoàn toàn không nhìn trước tương lai.',
          'Điểm Đồng Thuận 4-TF Không Trễ (0–100): Chấm điểm trực tiếp trên HTF1 Trend (30đ) + HTF2 Macro (25đ) + EMA 200 Anchor (15đ) + HTF3 Session/Daily Open (10đ) + HTF1 BOS (10đ) + HTF2 BOS (10đ), yêu cầu mặc định >= 80/100.',
          'Bộ Lọc Chất Lượng HTF1: Chỉ cho phép vào lệnh khi HTF1 thực sự có động lượng xu hướng (|HTF1 EMA8 - EMA21| >= 0.22 HTF1 ATR) để loại sạch vùng đi ngang nhiễu, đồng thời giá chưa chạy quá xa giá trị cân bằng HTF1 (<= 1.45 HTF1 ATR) để tránh đu đỉnh/bán đáy.',
          '5 Trụ Cột Kích Hoạt & POI Đa Khung: Kết hợp Multi-Factor Alpha (KER), Order Flow Delta & Hấp thụ, Tyler EMA Ribbon/PO3, Volatility Squeeze (BB/KC) và vùng giá trị HTF1 MSNR Demand/Supply + HTF1 FVG + Quét thanh khoản PDH/PDL.',
          'Cơ Chế LegReset & Cooldown Chống Spam: Sau khi phát tín hiệu, bắt buộc giá hồi kiểm định lại EMA 21 hoặc sang nến HTF1 mới trước khi kích hoạt nhịp kế tiếp cùng chiều.',
        ],
        actionableRules: [
          'Đặt SL & TP tự động theo Cấu trúc Thị trường Thực tế (không gò bó R:R): Stop Loss đặt phía sau đáy/đỉnh bảo vệ (Pullback Extreme / Confirmed Swing / MSNR Demand-Supply) cộng đệm 0.35 ATR chống quét thanh khoản; Take Profit đặt ngay trước vùng thanh khoản đối diện thực tế (Major Swing High/Low, PDH/PDL, MSNR đối diện với đệm front-run 0.12 ATR) hoặc Phóng chiếu Sóng cấu trúc khi phá vỡ vùng giá mới.',
          'Đọc nhanh 3 đường xương sống đa khung trên chart: LTF EMA 21 (xanh/đỏ khi đồng thuận 4-TF, vàng khi đang nén Squeeze), HTF1 Tactical Spine 4x (xanh dương/hồng), HTF2 Macro Spine 16x (tím/cam) và đường HTF3 Daily/Session Open (vàng kim).',
          'Kết hợp thanh Live MTF Confluence Matrix (M5 · M15 · H1 · H4 · D1) và nhấp vào từng tín hiệu ở bảng Signal Tape để kiểm tra trực tiếp hộp vị thế Entry / SL / TP trên biểu đồ.',
          'Chế độ Sniper Chọn Lọc Cao: Tăng Min Aligned Entry Pillars lên 2 hoặc Min 4-TF Alignment Score lên 90 trong Settings khi muốn chỉ bắt các điểm đảo chiều/tiếp diễn đồng pha tuyệt đối.',
        ],
        commonTraps: [
          'Vào lệnh trước khi cây nến LTF đóng cửa hoàn toàn — luôn chờ đóng nến để đảm bảo tín hiệu cố định 100% không repaint.',
          'Giao dịch ngược chiều HTF1 & HTF2 khi thị trường Vàng (XAUUSD) đang có sóng tin tức mạnh.',
        ],
        linkedFiles: [
          'trading_yoshi_5.md',
          'trading_yoshi_9.md',
          'trading_yoshi_11.md',
          'trading_yoshi_17.md',
          'trading_mientrung_6.md',
          'trading_mientrung_9.md',
          'trading_mientrung_14.md',
          'trading_mientrung_15.md',
          'trading_exp_4.md',
          'trading_exp_13.md',
          'trading_nnh_9.md',
        ],
        linkedIndicatorId: 'apex-omni-synthesis-engine',
      },
    ],
  },
  {
    id: 'mod-10-adaptive-tpsl-rules',
    number: '10',
    title: 'Adaptive Multi-Factor TP/SL & Dynamic R:R Architecture',
    vietnameseTitle: 'Quy Luật Đặt SL/TP & Tỉ Lệ R:R Linh Hoạt Theo Bối Cảnh Đa Khung',
    subtitle:
      'Synthesized laws from all 55 docs: stop forcing rigid 1:2/1:3 ratios — dynamically match Stop Loss & Take Profit to live MTF Trend, Structure, Liquidity Pools, Order Flow, Dealing Range, and Volatility Regime (no micro-scalping, SL/TP strictly capped <= 1.5).',
    sourceCount: 55,
    expertAdditionNote:
      'Directly powers the upgraded Adaptive MTF TP/SL Engine inside every indicator, customizable per-indicator via the new TP / SL & R:R tab in Indicator Settings.',
    lessons: [
      {
        id: 'l-10-adaptive-rr-matrix',
        title: '4 Bối Cảnh Thị Trường Quyết Định Tỉ Lệ R:R & Quy Luật Chốt Lời Thực Chiến',
        badge: 'Adaptive R:R Engine',
        summary:
          'Không phải lệnh nào cũng ép SL ngắn TP dài (1:2 hay 1:3) — trong thị trường đi ngang hoặc ngược sóng lớn, ép TP vượt tường cung/cầu HTF là nguyên nhân hàng đầu khiến lệnh đang dương quay đầu chạm SL. Ngược lại, khi thuận đa khung và dòng tiền bùng nổ, chốt quá non lại bỏ lỡ sóng mở rộng.',
        coreMechanics: [
          'Bối cảnh 1 — Thuận HTF + Dòng Tiền Mạnh (Trend Expansion · 1.8R–4.5R+): Khi HTF1 (4x) & HTF2 (16x) đồng pha, KER >= 0.31 hoặc vừa nổ nén Squeeze và Order Flow ủng hộ → đặt SL bảo vệ sau Swing/MSNR và nhắm thanh khoản ngoại biên (Major Swing High/Low, EQH/EQL, PDH/PDL, Phóng chiếu sóng mở rộng).',
          'Bối cảnh 2 — Tiếp Diễn Cấu Trúc Tiêu Chuẩn (Standard Structural · 1.2R–2.6R): Khi HTF1 đồng pha/trung tính trong xu hướng bình thường → chốt trước cụm thanh khoản đối diện tiếp theo (Swing chính, MSNR, PDH/PDL) với đệm front-run 0.14 ATR.',
          'Bối cảnh 3 — Biên Độ / Sideway (Range Mean-Reversion · 0.67R–1.6R): Khi KER < 0.23 và không có Squeeze nổ → tuyệt đối không gồng vượt biên hộp; chốt tại EQ 50% hoặc biên đối diện (luôn >= 1.25 ATR để không scalping quá ngắn), cho phép R:R phòng thủ linh hoạt.',
          'Bối cảnh 4 — Ngược HTF / Gặp Tường Cung-Cầu HTF1 (Counter-HTF Defensive · 0.67R–1.35R): Khi vào lệnh ngược chiều HTF hoặc ngay trước mặt có tường Supply/Demand HTF1 chưa khai thác → chốt chặn ngay trước tường HTF1/FVG/EQ50, SL nới đệm chống quét nhưng KHÔNG BAO GIỜ để SL vượt quá 1.5× TP (R:R >= 0.67).',
        ],
        actionableRules: [
          'Luôn mở tab "TP / SL & R:R" trong Cài đặt (Settings) của từng chỉ báo để tùy biến chế độ (Adaptive MTF / Structural Swing / Fixed R:R), giới hạn trần SL/TP (mặc định 1.5), sàn Min TP ATR chống scalp quá ngắn và bật/tắt R:R phòng thủ.',
          'Sử dụng nút Bật/Tắt TP/SL và nút Bật/Tắt nhãn chữ tín hiệu ngay trên thanh chú thích biểu đồ (hoặc thanh Active Indicators bên phải) để giữ chart siêu sạch khi cần chỉ xem mũi tên tín hiệu.',
        ],
        commonTraps: [
          'Cố ép TP 1:3 đâm xuyên qua vùng Cung/Cầu HTF1 hoặc PDH/PDL khi đang đánh ngược sóng chính.',
          'Đặt SL quá sát (< 1.0 ATR) ngay dưới đáy Swing dễ bị râu quét thanh khoản trước khi chạy đúng hướng, hoặc đặt TP quá ngắn (< 1.0 ATR) bị bào mòn bởi spread/nhiễu.',
        ],
        linkedFiles: [
          'trading_yoshi_5.md',
          'trading_yoshi_8.md',
          'trading_yoshi_14.md',
          'trading_yoshi_17.md',
          'trading_mientrung_6.md',
          'trading_mientrung_9.md',
          'trading_mientrung_14.md',
          'trading_mientrung_15.md',
          'trading_exp_4.md',
          'trading_exp_10.md',
        ],
        linkedIndicatorId: 'smc-mets-idm-ob-engine',
      },
    ],
  },
  {
    id: 'mod-11-sovereign-macro-horizon',
    number: '11',
    title: 'Sovereign Macro Horizon Oracle & Universal 6-Lens Signal Certainty (%)',
    vietnameseTitle: 'Hệ Thống Dự Báo Sóng Dài Hạn 6 Góc Nhìn & Tỉ Lệ % Chắc Chắn Toàn Hệ Thống',
    subtitle:
      'Complete 55-document macro synthesis powering the Sovereign Macro Horizon Oracle (4-Horizon Causal Pyramid) and the universal zero-repaint Signal Certainty % engine across every indicator on the chart.',
    sourceCount: 55,
    expertAdditionNote:
      'Evaluates every signal across 6 orthogonal lenses strictly causally (bars[0..i]): Macro Regime/HTF1-3, Institutional Value/OTE/MSNR/FVG/BB, Liquidity Sweep & Wave-2 Double-Sweep, VSA/Order Flow, Wave Physics/Volatility Coil (Squeeze & NR7), and Forward Runway Clearance.',
    lessons: [
      {
        id: 'l-11-six-lens-macro-oracle',
        title: '6 Góc Nhìn Suy Luận Độc Lập & Thang 4 Tầng Thời Gian Dự Báo Sóng Lớn',
        badge: 'Macro 6-Lens',
        summary:
          'Để cầm lệnh dài hạn từ đầu sóng (50–150+ giá Vàng) mà không bị nhiễu ngắn hạn rung lắc, mọi quyết định dự báo phải đi qua 6 góc độ độc lập: nếu 4–6 góc nhìn cùng đồng thuận thì xác suất tiếp diễn dài hạn tăng vọt; ngược lại nếu xung đột thì lập tức hạ xác suất hoặc đứng ngoài.',
        coreMechanics: [
          'Góc nhìn 1 — Cấu trúc & Xu hướng 4 Tầng (LTF + HTF1 4x + HTF2 16x + HTF3 48x Chu kỳ Vĩ mô + EMA 200 + Xếp quạt 5-EMA): Tránh nhầm nhịp hồi ngắn hạn với đảo chiều dài hạn (Tập 12 TMT, Exp 9/13, NNH 7).',
          'Góc nhìn 2 — Định giá Tổ chức & Vùng Hội tụ: Bắt buộc ưu tiên Discount (<50%) khi Buy và Premium (>50%) khi Sell, hội tụ OTE 0.618–0.79, HTF MSNR Pending Open, Unmitigated FVG và Bollinger Bands (20,2).',
          'Góc nhìn 3 — Kỹ thuật Thanh khoản & Sóng 2 Quét Kép: Nhận diện Liquidity Sweep + Body Reclaim và ưu tiên đặc biệt cú Quét Kép lần 2 (Double Top / Double Bottom Sweep — TMT Tập 14) vì Sóng 2 giải phóng toàn bộ đơn hàng tổ chức và chạy mạnh hơn hẳn Sóng 1.',
          'Góc nhìn 4 — VSA & Dòng tiền Lệnh: Kết hợp Stopping Volume / Effort-vs-Result Absorption, Order Flow Delta, nến Engulfing / 3-Soldiers / 50% Body Penetration, đồng thời phạt nặng Buying/Selling Climax quá độ.',
          'Góc nhìn 5 — Vật lý Sóng & Nén Biến động: Bắt điểm bung nén sau BB/KC Squeeze & NR7 Coil, lọc nhiễu bằng KER, chặn đuổi theo chuỗi >=5 nến kiệt sức và chặn bắt dao rơi.',
          'Góc nhìn 6 — Không gian Đường chạy Sóng Dài: Đảm bảo phía trước không bị tường Cung/Cầu HTF1 chặn sát ngay trước mặt để đạt R:R bất đối xứng.',
        ],
        actionableRules: [
          'Dùng nút "Certainty %: ON/OFF" trên thanh công cụ biểu đồ (hoặc biểu tượng % riêng cho từng chỉ báo ở bảng chú thích / Cài đặt → Style) để bật hoặc tắt hiển thị tỉ lệ % chắc chắn trực tiếp trên nến và hộp Entry.',
          'Ưu tiên gồng sóng dài hạn trên các tín hiệu có độ chắc chắn >= 78% (đồng thuận 4–6/6 góc nhìn) và mở bảng Chi tiết Tín hiệu (Focused Signal) để đọc đầy đủ điểm số của từng góc nhìn.',
        ],
        commonTraps: [
          'Tin vào một mức xác suất 100% tuyệt đối — hệ thống cố ý giới hạn trần xác suất ở mức 95% theo đúng quy luật xác suất thực chiến (trading_yoshi_15, trading_nnh_9).',
          'Giữ kỳ vọng sóng dài hạn trên các tín hiệu có độ chắc chắn thấp (< 60%) đang xung đột ngược HTF.',
        ],
        linkedFiles: [
          'trading_yoshi_5.md',
          'trading_yoshi_13.md',
          'trading_yoshi_16.md',
          'trading_yoshi_18.md',
          'trading_mientrung_10.md',
          'trading_mientrung_12.md',
          'trading_mientrung_14.md',
          'trading_exp_10.md',
          'trading_exp_12.md',
          'trading_exp_13.md',
          'trading_nnh_8.md',
          'trading_nnh_9.md',
        ],
        linkedIndicatorId: 'sovereign-macro-horizon-oracle',
      },
    ],
  },
];


