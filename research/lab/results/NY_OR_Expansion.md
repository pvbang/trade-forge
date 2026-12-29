# NY_OR_Expansion validation
params: {'sessions': ('ny_dst',), 'or_bars': 12, 'offset_atr': 0.1, 'sl_atr': 0.3, 'tp_r': 3.0, 'expire_bars': 24, 'exit_hour': 21, 'trend_mode': 'with', 'trend_src': 'h4', 'trail_on': 1.0, 'trail_start_r': 0.4, 'trail_dist_r': 0.4, 'trail_lock': 0.5, 'clear_tp_on_trail': 1.0, 'mgmt_tick': 1}

IS     n= 342 WR= 59.1% PF=1.21 expR=+0.042 netR=  +14.4 maxDD%=  5.6 maxCL= 6 tpd=0.26 avgW=+0.42 avgL=-0.50 dur=441m
VAL    n= 144 WR= 63.9% PF=1.01 expR=+0.002 netR=   +0.3 maxDD%=  8.5 maxCL= 5 tpd=0.33 avgW=+0.33 avgL=-0.58 dur=455m
OOS    n= 159 WR= 66.0% PF=1.13 expR=+0.029 netR=   +4.6 maxDD%=  5.7 maxCL= 3 tpd=0.36 avgW=+0.38 avgL=-0.64 dur=362m
ALL    n= 645 WR= 61.9% PF=1.14 expR=+0.030 netR=  +19.3 maxDD%=  8.8 maxCL= 6 tpd=0.29 avgW=+0.39 avgL=-0.55 dur=424m

## Walk-forward (half-year)
2021H1 n=  41 WR= 53.7% PF=1.64 expR=+0.085 netR=   +3.5 maxDD%=  1.6 maxCL= 3 tpd=0.00 avgW=+0.41 avgL=-0.29 dur=449m
2021H2 n=  36 WR= 58.3% PF=0.89 expR=-0.031 netR=   -1.1 maxDD%=  5.6 maxCL= 5 tpd=0.00 avgW=+0.41 avgL=-0.64 dur=480m
2022H1 n=  52 WR= 63.5% PF=1.57 expR=+0.086 netR=   +4.5 maxDD%=  4.3 maxCL= 6 tpd=0.00 avgW=+0.37 avgL=-0.41 dur=386m
2022H2 n=  44 WR= 54.5% PF=1.08 expR=+0.019 netR=   +0.8 maxDD%=  4.0 maxCL= 4 tpd=0.00 avgW=+0.47 avgL=-0.53 dur=461m
2023H1 n=  56 WR= 62.5% PF=1.42 expR=+0.080 netR=   +4.5 maxDD%=  3.4 maxCL= 5 tpd=0.00 avgW=+0.43 avgL=-0.50 dur=442m
2023H2 n=  47 WR= 55.3% PF=1.33 expR=+0.068 netR=   +3.2 maxDD%=  2.4 maxCL= 5 tpd=0.00 avgW=+0.50 avgL=-0.46 dur=676m
2024H1 n=  55 WR= 63.6% PF=1.02 expR=+0.006 netR=   +0.3 maxDD%=  5.2 maxCL= 3 tpd=0.00 avgW=+0.37 avgL=-0.63 dur=228m
2024H2 n=  57 WR= 63.2% PF=1.04 expR=+0.007 netR=   +0.4 maxDD%=  2.3 maxCL= 4 tpd=0.00 avgW=+0.30 avgL=-0.50 dur=521m
2025H1 n=  62 WR= 64.5% PF=0.76 expR=-0.065 netR=   -4.0 maxDD%=  5.5 maxCL= 5 tpd=0.00 avgW=+0.32 avgL=-0.76 dur=376m
2025H2 n=  66 WR= 68.2% PF=1.67 expR=+0.112 netR=   +7.4 maxDD%=  3.3 maxCL= 5 tpd=0.00 avgW=+0.41 avgL=-0.52 dur=392m
2026H1 n=  66 WR= 66.7% PF=1.20 expR=+0.046 netR=   +3.0 maxDD%=  2.7 maxCL= 3 tpd=0.00 avgW=+0.41 avgL=-0.67 dur=384m
2026H2 n=  63 WR= 60.3% PF=0.80 expR=-0.049 netR=   -3.1 maxDD%=  5.2 maxCL= 3 tpd=0.00 avgW=+0.33 avgL=-0.62 dur=389m

## Outlier drop top 5% wins: CLEAN  n= 612 WR= 59.8% PF=0.85 expR=-0.033 netR=  -20.0 maxDD%= 20.7 maxCL= 6 tpd=0.00 avgW=+0.31 avgL=-0.55 dur=437m
## Recent 12m: 12M    n= 129 WR= 63.6% PF=1.00 expR=-0.000 netR=   -0.1 maxDD%=  5.7 maxCL= 3 tpd=0.00 avgW=+0.37 avgL=-0.65 dur=386m
## Recent 6m:  6M     n=  63 WR= 60.3% PF=0.80 expR=-0.049 netR=   -3.1 maxDD%=  5.2 maxCL= 3 tpd=0.00 avgW=+0.33 avgL=-0.62 dur=389m

## Cost stress
1.5x   n= 645 WR= 61.6% PF=1.09 expR=+0.020 netR=  +13.0 maxDD%= 10.1 maxCL= 6 tpd=0.00 avgW=+0.38 avgL=-0.56 dur=425m
2.0x   n= 645 WR= 61.1% PF=1.04 expR=+0.009 netR=   +5.6 maxDD%= 11.4 maxCL= 8 tpd=0.00 avgW=+0.37 avgL=-0.56 dur=426m

## Monte Carlo random direction per active day (n=1000): observed=+19.3R MC mean=-2.2R p=0.0200

## Ablation & placebo tests
no_trend_filter             n=1306 WR= 59.8% PF=0.99 expR=-0.003 netR=   -4.0 maxDD%= 22.8 maxCL= 8 tpd=0.00 avgW=+0.37 avgL=-0.56 dur=440m
no_trail_fixed_tp           n= 645 WR= 49.5% PF=1.14 expR=+0.040 netR=  +26.1 maxDD%= 12.6 maxCL= 8 tpd=0.00 avgW=+0.65 avgL=-0.56 dur=683m
no_trail_no_be              n= 645 WR= 49.5% PF=1.14 expR=+0.040 netR=  +26.1 maxDD%= 12.6 maxCL= 8 tpd=0.00 avgW=+0.65 avgL=-0.56 dur=683m
session_shift_11h           n=1152 WR= 67.6% PF=0.91 expR=-0.026 netR=  -30.3 maxDD%= 44.2 maxCL= 6 tpd=0.00 avgW=+0.41 avgL=-0.94 dur=79m
session_shift_16h           n= 815 WR= 59.4% PF=0.91 expR=-0.019 netR=  -15.7 maxDD%= 25.9 maxCL= 7 tpd=0.00 avgW=+0.34 avgL=-0.55 dur=325m
trend_h1                    n= 670 WR= 61.9% PF=1.04 expR=+0.009 netR=   +6.1 maxDD%= 13.7 maxCL= 8 tpd=0.00 avgW=+0.36 avgL=-0.57 dur=418m
offset_0                    n= 692 WR= 63.6% PF=1.22 expR=+0.045 netR=  +30.9 maxDD%= 11.7 maxCL= 6 tpd=0.00 avgW=+0.39 avgL=-0.55 dur=389m
offset_0.3                  n= 549 WR= 60.5% PF=1.09 expR=+0.019 netR=  +10.5 maxDD%= 11.3 maxCL= 8 tpd=0.00 avgW=+0.37 avgL=-0.51 dur=442m
short_only                  n= 259 WR= 59.1% PF=1.11 expR=+0.024 netR=   +6.1 maxDD%=  7.8 maxCL= 8 tpd=0.00 avgW=+0.40 avgL=-0.52 dur=505m
long_only                   n= 386 WR= 63.7% PF=1.17 expR=+0.034 netR=  +13.2 maxDD%=  7.6 maxCL= 6 tpd=0.00 avgW=+0.38 avgL=-0.57 dur=370m

## Parameter plateau
plateau or_bars x offset: 25/25 profitable; sl_atr x expire_bars: 25/25 profitable