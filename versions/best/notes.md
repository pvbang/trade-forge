# v008_forge_v008_scalp_engines

- created: 2026-12-23 22:07
- source: ea/_dev/Forge/Forge.mq5
- set: presets/Default_NoSet.set

v008 FINAL: F1 default unchanged (M4 full 2026 regression: 105 trades +3231.66 +32.32% PF2.61 WR49.52% eqDD2.80% = identical v006/v007) + NEW high-frequency Scalp engines ported from Gold Beaver 5.58 HandMapped:
- InpStrategy=5 SCALP_HOGGY: 10 H1-pivot breakout slots; M4 real ticks full 2026 (Balanced 0.5%/trade, max open risk 2%): 782 trades, +$934,821.50 (+9348.22% compounding), PF 6.83, WR 84.68%, eqDD 8.86%, 12/12 positive months, avgR +1.219, sumR +953.6R, MDD 14.1R, worst -5.22R (gap 2026.09.03); 3m fidelity vs reference: 193 trades PF 9.94 vs 194 PF 10.13. M1 2019-2026.08: 7956 trades avgR +0.485 WR 70.0% 85/92 months positive.
- InpStrategy=6 SCALP_UBS: 3 pivot-breakout groups (H1/H1/M30), SL $3 / TP $10 / trail $0.8; M4 full 2026: 1184 trades, +$156,614.97 (+1566.15%), PF 3.09, WR 79.89%, eqDD 5.36%, 12/12 months, avgR +0.486, sumR +576R, MDD 10.6R; 3m fidelity: 303 PF 5.81 vs 304 PF 5.68. M1 2019-2026.08: 2960 trades avgR +0.610 WR 77.0% 69/92 months.
- FTMO_Challenge 3m (0.75%, target +10%): Hoggy 5 trades +10.05% target hit; UBS 30 trades +10.05% PF 4.42 target hit.
- New presets: Scalp_Hoggy_Balanced, Scalp_UBS_Balanced, Scalp_Hoggy_FTMO_Challenge, Scalp_UBS_FTMO_Challenge.
- Risk honesty: compounding numbers are theoretical (ends at ~24 lots/trade for Hoggy); real-tick tail gap -5.22R observed; 2026.09.16 daily DD 4.76% overshot hard stop 4.0% via gap; live slippage not yet verified -> demo first, risk <=0.5%.
- GuardTest 23/23 PASS; compile 0 errors / 0 warnings; ex5 md5 75a00e7d7118be02c743662a24bfd48c.
- Infra fixes: run_backtest copies only new tester-log bytes; analyze_report telemetry max equity DD is peak-to-trough %.
- Docs: RESEARCH.md §11, BACKTEST_REPORT.md §0a, README_EA.md v008 note + §3.8, PROGRESS.md, experiments.csv E022-E023.

