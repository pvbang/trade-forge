# v005_forge_v005_hud_defaults

- created: 2026-12-23 18:42
- source: ea/_dev/Forge/Forge.mq5
- set: presets/Live_Balanced.set

v005 FINAL (logic = v004 F1plus, unchanged signals) + source defaults set to the validated best config (identical to Live_Balanced preset) + modern CCanvas HUD dashboard (live only, timer 1 Hz, disabled in Tester).

Verification on final build:
- MT5 Model=4 real ticks Dev 2026.01.06-08.31 with Live_Balanced/defaults: 78 trades, net +2901.63 (+29.02%), PF 3.17, WR 51.28%, eqDD 2.78%, maxDD$ 338.52, 7/8 positive months -> IDENTICAL to v004 BEST (signals/logic untouched by HUD).
- GuardTest 23/23 PASS after ExitManager getter additions.
- Compile: 0 errors, 0 warnings.
- HUD visually verified in MT5 tester visual mode (preview EA with ForceInTester): screenshots backtests/dash_preview2.png / dash_preview2_crop.png.
- Research round 2026-12-23 (see RESEARCH.md §9): deep M15/M5 event study, rollover opening-jump (execution-blocked: quote 01:00 vs trade session 01:01, pre-break touch 30% at 0.30 offset), GapFade rejected, F1plus TP/hybrid exit scan (fixed TP all worse than pure ATR trail), H1 Donchian long-only (7/8 years positive but correlated with F1plus and 2022 negative -> not added).

Set defaults (source): InpUseTrend=true, session 12-20 UTC, ATR/ATR50>=1.0, H1 strength>=0.8, SL structural 0.25 ATR, no fixed TP (RR=0), ATR trail 2.5x from 0.5R on bar close, time exit 96 bars, BE off, sweep/ORB/TrendLimit off, risk 0.5%/trade, max total 2%, guard 3.5/4.0/7.5, CloseAllUtcHour=0, WeekendClose=false, news blackout on (Forge_news.csv), dashboard on.
Presets: Live_Conservative, Live_Balanced (default), FTMO_Challenge, FTMO_Verification_Funded, Live_Aggressive (5%), Live_Extreme_50DD (8%).

