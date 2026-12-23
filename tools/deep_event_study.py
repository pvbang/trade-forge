#!/usr/bin/env python3
"""Deep event-study on M5/M15 XAUUSD 2019-2026 (research only, numpy/pandas).
Tests many conditional edges (time, levels, VWAP, sweeps, round numbers, streaks, volume, volatility)
with round-trip cost; reports per-period consistency.
"""
import pandas as pd, numpy as np, sys
sys.stdout.reconfigure(encoding="utf-8", errors="replace")

COST = 0.13  # $/oz round-trip (spread ~0.10-0.12 + commission ~0.012)

def load(paths):
    dfs = []
    for p in paths:
        d = pd.read_csv(p)
        d["t"] = pd.to_datetime(d["time"], format="%Y.%m.%d %H:%M:%S")
        d = d.dropna(subset=["t"]).set_index("t")
        dfs.append(d)
    df = pd.concat(dfs)
    df = df[~df.index.duplicated(keep="last")].sort_index()
    for c in ("open","high","low","close","tick_volume","spread"):
        df[c] = pd.to_numeric(df[c], errors="coerce")
    df = df.dropna(subset=["open","high","low","close"])
    # UTC via Europe/Berlin (Vantage server clock follows EU DST)
    # Broker server clock = UTC+2 (winter) / UTC+3 (EU DST) = Europe/Berlin local time + 1h.
    # True UTC = (server - 1h) localized as Europe/Berlin, converted to UTC.
    idx_utc = (df.index - pd.Timedelta(hours=1)).tz_localize("Europe/Berlin", ambiguous=True, nonexistent="shift_forward").tz_convert("UTC").tz_localize(None)
    df["utc"] = idx_utc
    df["hour"] = idx_utc.hour
    df["minute"] = idx_utc.minute
    df["weekday"] = idx_utc.weekday
    df["udate"] = idx_utc.date
    df["ym"] = idx_utc.year*100 + idx_utc.month
    df["year"] = idx_utc.year
    return df

def wilder_atr(df, n=14):
    h,l,c = df["high"].values, df["low"].values, df["close"].values
    pc = np.concatenate([[c[0]], c[:-1]])
    tr = np.maximum(h-l, np.maximum(np.abs(h-pc), np.abs(l-pc)))
    out = pd.Series(tr, index=df.index).ewm(alpha=1.0/n, adjust=False, min_periods=n).mean().values
    return out

def add_features(df):
    c,h,l,o = df["close"].values, df["high"].values, df["low"].values, df["open"].values
    df["atr"] = wilder_atr(df, 14)
    df["atr50"] = wilder_atr(df, 50)
    df["atr_ratio"] = df["atr"]/df["atr50"]
    for p in (20,50,100,200):
        df[f"ema{p}"] = df["close"].ewm(span=p, adjust=False).mean()
    # RSI
    d = df["close"].diff()
    up = d.clip(lower=0).ewm(alpha=1/14, adjust=False).mean()
    dn = (-d.clip(upper=0)).ewm(alpha=1/14, adjust=False).mean()
    df["rsi"] = 100*up/(up+dn)
    # BB
    m = df["close"].rolling(20).mean(); sd = df["close"].rolling(20).std()
    df["bb_mid"]=m; df["bb_up"]=m+2*sd; df["bb_lo"]=m-2*sd; df["bb_bw"]=(df["bb_up"]-df["bb_lo"])/m
    df["bb_bw_ratio"] = df["bb_bw"]/df["bb_bw"].rolling(50).mean()
    df["rng"] = h-l; df["body"] = np.abs(c-o)
    df["upwick"] = h-np.maximum(o,c); df["dnwick"] = np.minimum(o,c)-l
    df["vol_ratio"] = df["tick_volume"]/df["tick_volume"].rolling(50).mean()
    return df

def forward_stats(df, mask, direction, k, label, out):
    c = df["close"].values; op = df["open"].values
    idx = np.where(mask)[0]
    idx = idx[(idx>=1) & (idx + k < len(df))]
    if len(idx) == 0:
        out.append((label, 0, 0, 0, 0, "")); return
    # enter at next bar open (idx+1), exit at close idx+k
    e = op[idx+1] + (COST/2 if direction>0 else 0.0)
    x = c[idx+k] - (COST/2 if direction<0 else 0.0)
    pnl = (x - e)*direction - COST/2
    years = df["year"].values[idx]
    ym = df["ym"].values[idx]
    def seg(m):
        v = pnl[m]
        if len(v)==0: return "k0"
        return f"{v.mean():+.3f}/{100*(v>0).mean():.0f}%({len(v)})"
    p1 = (years<=2021); p2 = (years>=2022)&(years<=2025)
    if direction>0:
        p3 = (ym<=202608); p4=(ym>=202609)
    else:
        p3 = (ym>=202601)&(ym<=202608); p4=ym>=202609
    # general p3/p4 split 2026 only
    p3 = (years==2026)&(df["utc"].dt.month.values[idx]<=8)
    p4 = (years==2026)&(df["utc"].dt.month.values[idx]>8)
    yrs_txt = " ".join(f"{y}:{pnl[years==y].mean():+.3f}" for y in range(2019,2027) if (years==y).sum()>0)
    out.append((label, len(idx), pnl.mean(), 100*(pnl>0).mean(), COST, f"19-21:{seg(p1)} 22-25:{seg(p2)} 26d:{seg(p3)} 26p:{seg(p4)} | {yrs_txt}"))

def run_block(df, tf):
    rows = []
    c,h,l,o = df["close"].values, df["high"].values, df["low"].values, df["open"].values
    atr = df["atr"].values; hour=df["hour"].values; minute=df["minute"].values
    n = len(df)
    # ---------- 1. hourly drift M15/M5
    for hr in range(24):
        for k in ((4,8) if tf=="M15" else (6,12,24)):
            m = (hour==hr)&(minute==0 if tf=="M15" else minute%60==0)
            forward_stats(df, m, 1, k, f"LONG at {hr:02d}:00 UTC k={k}", rows)
            forward_stats(df, m, -1, k, f"SHORT at {hr:02d}:00 UTC k={k}", rows)
    # ---------- daily levels
    day = df.groupby("udate")
    # Asian range 00-07 UTC, PDH/PDL, daily open
    ag = df.assign(is_as=(hour<7))
    asia = ag[ag["is_as"]].groupby("udate").agg(ah=("high","max"), al=("low","min"), ac=("close","last"))
    daily = df.groupby("udate").agg(dh=("high","max"), dl=("low","min"), do=("open","first"), dc=("close","last"))
    prev = daily.shift(1).rename(columns={"dh":"pdh","dl":"pdl","do":"pdo","dc":"pdc"})
    daily = daily.join(prev)
    df2 = df.join(daily[["pdh","pdl","pdc","do"]], on="udate")
    df2 = df2.join(asia[["ah","al"]], on="udate")
    ah=df2["ah"].values; al=df2["al"].values; pdh=df2["pdh"].values; pdl=df2["pdl"].values; do_=df2["do"].values; pdc=df2["pdc"].values
    # ---------- 2. Asian range events after 07:00 UTC
    first_break_ah = np.zeros(n, bool); first_break_al = np.zeros(n, bool)
    seen = {}
    for i in range(n):
        if hour[i] < 7 or np.isnan(ah[i]): continue
        d = df["udate"].values[i]; st = seen.setdefault(d, [False,False])
        if not st[0] and h[i] > ah[i]:
            first_break_ah[i] = True; st[0] = True
        if not st[1] and l[i] < al[i]:
            first_break_al[i] = True; st[1] = True
    for k in ((4,8,16) if tf=="M15" else (12,24,48)):
        # breakout continuation (enter next open after bar that first closes beyond? here first wick break)
        m = first_break_ah & (c > ah); forward_stats(df2, m, 1, k, f"AsiaH first break close>AH k={k}", rows)
        m = first_break_ah & (c < ah); forward_stats(df2, m, -1, k, f"AsiaH sweep close<AH (short) k={k}", rows)
        m = first_break_al & (c < al); forward_stats(df2, m, -1, k, f"AsiaL first break close<AL k={k}", rows)
        m = first_break_al & (c > al); forward_stats(df2, m, 1, k, f"AsiaL sweep close>AL (long) k={k}", rows)
        # PDH/PDL events (any time)
    # PDH/PDL: first touch after 00 UTC per day
    for name, lvl, dirn in (("PDH", pdh, 1), ("PDL", pdl, -1)):
        touched = np.zeros(n, bool); s2 = set()
        for i in range(n):
            d = df["udate"].values[i]
            if np.isnan(lvl[i]) or d in s2: continue
            if (dirn>0 and h[i] > lvl[i]) or (dirn<0 and l[i] < lvl[i]):
                touched[i] = True; s2.add(d)
        beyond = (c > lvl) if dirn>0 else (c < lvl)
        inside = ~beyond
        for k in ((4,8,16) if tf=="M15" else (12,24,48)):
            forward_stats(df2, touched & beyond, dirn, k, f"{name} break close beyond k={k}", rows)
            forward_stats(df2, touched & inside, -dirn, k, f"{name} sweep close back (reversal) k={k}", rows)
    # ---------- 3. VWAP session (UTC day)
    tp = (h+l+c)/3.0
    df2["tpv"] = tp*df["tick_volume"].values
    df2["csv"] = df["tick_volume"].values
    g = df2.groupby("udate")
    df2["cum_tpv"] = g["tpv"].cumsum(); df2["cum_v"] = g["csv"].cumsum()
    df2["vwap"] = df2["cum_tpv"]/df2["cum_v"].replace(0,np.nan)
    df2["dev"] = c - df2["vwap"].values
    # rolling std of dev within day
    df2["dev_std"] = df2.groupby("udate")["dev"].transform(lambda s: s.expanding(10).std())
    df2["dev_sig"] = df2["dev"]/df2["dev_std"].replace(0,np.nan)
    dv=df2["dev"].values; ds=df2["dev_sig"].values; vw=df2["vwap"].values
    valid = np.arange(n) >= 20
    for k in ((4,8,16) if tf=="M15" else (12,24,48)):
        forward_stats(df2, valid & (ds < -2.0) & (df["atr_ratio"].values<1.0), 1, k, f"VWAP <-2sig lowvol fade long k={k}", rows)
        forward_stats(df2, valid & (ds > 2.0) & (df["atr_ratio"].values<1.0), -1, k, f"VWAP >2sig lowvol fade short k={k}", rows)
        forward_stats(df2, valid & (ds < -2.0), 1, k, f"VWAP <-2sig long k={k}", rows)
        forward_stats(df2, valid & (ds > 2.0), -1, k, f"VWAP >2sig short k={k}", rows)
        # VWAP reclaim in uptrend
        cross_up = (c > vw) & (np.roll(c,1) <= np.roll(vw,1)) & (df["ema50"].values > df["ema200"].values)
        cross_dn = (c < vw) & (np.roll(c,1) >= np.roll(vw,1)) & (df["ema50"].values < df["ema200"].values)
        forward_stats(df2, valid & cross_up, 1, k, f"VWAP reclaim up in uptrend k={k}", rows)
        forward_stats(df2, valid & cross_dn, -1, k, f"VWAP lose down in downtrend k={k}", rows)
    # ---------- 4. Round numbers
    lvl100 = np.round(c/100.0)*100.0
    # bar crosses round number upward/downward
    cross100_up = (np.floor(c/100.0) > np.floor(np.roll(c,1)/100.0))
    cross100_dn = (np.floor(c/100.0) < np.floor(np.roll(c,1)/100.0))
    for k in ((4,8) if tf=="M15" else (12,24)):
        forward_stats(df2, cross100_up, 1, k, f"cross $100 up k={k}", rows)
        forward_stats(df2, cross100_up, -1, k, f"cross $100 up fade k={k}", rows)
        forward_stats(df2, cross100_dn, -1, k, f"cross $100 down k={k}", rows)
        forward_stats(df2, cross100_dn, 1, k, f"cross $100 down fade k={k}", rows)
    # ---------- 5. big candle / streaks / volume
    bdy = df["body"].values; rng_ = df["rng"].values
    for mult in (1.5, 2.0):
        big_up = (bdy > mult*atr) & (c > o)
        big_dn = (bdy > mult*atr) & (c < o)
        for k in ((4,8) if tf=="M15" else (12,24)):
            forward_stats(df2, big_up, 1, k, f"big up>{mult}ATR cont k={k}", rows)
            forward_stats(df2, big_up, -1, k, f"big up>{mult}ATR fade k={k}", rows)
            forward_stats(df2, big_dn, -1, k, f"big dn>{mult}ATR cont k={k}", rows)
            forward_stats(df2, big_dn, 1, k, f"big dn>{mult}ATR fade k={k}", rows)
    for streak_n in (3,4):
        up_streak = np.ones(n, bool); dn_streak = np.ones(n, bool)
        for j in range(streak_n):
            up_streak &= (np.roll(c,j) > np.roll(o,j))
            dn_streak &= (np.roll(c,j) < np.roll(o,j))
        for k in ((4,8) if tf=="M15" else (12,24)):
            forward_stats(df2, up_streak, 1, k, f"{streak_n} bull cont k={k}", rows)
            forward_stats(df2, up_streak, -1, k, f"{streak_n} bull fade k={k}", rows)
            forward_stats(df2, dn_streak, -1, k, f"{streak_n} bear cont k={k}", rows)
            forward_stats(df2, dn_streak, 1, k, f"{streak_n} bear fade k={k}", rows)
    vr = df["vol_ratio"].values
    for k in ((4,8) if tf=="M15" else (12,24)):
        m = (vr > 2.0) & (c > o); forward_stats(df2, m, 1, k, f"volspike>2 bull k={k}", rows)
        m = (vr > 2.0) & (c < o); forward_stats(df2, m, -1, k, f"volspike>2 bear k={k}", rows)
        m = (vr > 2.0) & (c > o); forward_stats(df2, m, -1, k, f"volspike>2 bull fade k={k}", rows)
        m = (vr > 2.0) & (c < o); forward_stats(df2, m, 1, k, f"volspike>2 bear fade k={k}", rows)
    # ---------- 6. RSI extremes + regime
    rsi = df["rsi"].values; rar = df["atr_ratio"].values
    for k in ((4,8) if tf=="M15" else (12,24)):
        forward_stats(df2, rsi<25, 1, k, f"RSI<25 long k={k}", rows)
        forward_stats(df2, rsi>75, -1, k, f"RSI>75 short k={k}", rows)
        forward_stats(df2, (rsi<30)&(rar<0.8), 1, k, f"RSI<30 lowvol long k={k}", rows)
        forward_stats(df2, (rsi>70)&(rar<0.8), -1, k, f"RSI>70 lowvol short k={k}", rows)
    # ---------- 7. opening range windows: first 30m of 07:00 UTC & 13:30 UTC / 12:30 UTC
    # build masks for time-window breakout at 07:30 and 13:30 UTC (DST-aware UTC)
    for start_h, start_m, dur_min, end_h in ((7,0,30,12),(13,30,30,17),(12,30,30,16),(15,0,30,18)):
        orh = {}; orl = {}
        d_arr = df["udate"].values
        mod = hour*60+minute
        for i in range(n):
            d = d_arr[i]; mm = mod[i]
            if start_h*60 < mm <= start_h*60+dur_min:
                cur = orh.get(d, [-1e9,1e9]); cur[0]=max(cur[0],h[i]); cur[1]=min(cur[1],l[i]); orh[d]=cur
        events = []
        done = set()
        for i in range(n):
            d = d_arr[i]; mm = mod[i]
            if d not in orh or not (start_h*60+dur_min < mm < end_h*60): continue
            key=(d,'L')
            if h[i] > orh[d][0] and c[i] > orh[d][0] and key not in done and c[i] > o[i]:
                done.add(key); events.append((i,1,orh[d][0],orh[d][1]))
            key=(d,'S')
            if l[i] < orh[d][1] and c[i] < orh[d][1] and key not in done and c[i] < o[i]:
                done.add(key); events.append((i,-1,orh[d][0],orh[d][1]))
        for (i,dirn,oh,ol) in events:
            pass
        # evaluate forward
        for dirn,name in ((1,"LONG"),(-1,"SHORT")):
            idxs = [i for (i,dd,_,_) in events if dd==dirn]
            for k in ((4,8) if tf=="M15" else (12,24)):
                m = np.zeros(n, bool); m[idxs]=True
                forward_stats(df2, m, dirn, k, f"OR {start_h:02d}:{start_m:02d} {name} break k={k}", rows)
    return rows

if __name__ == "__main__":
    tf = sys.argv[1] if len(sys.argv)>1 else "M15"
    if tf == "M15":
        df = load(["research/data/xau_M15_2019_2021.csv","research/data/xau_M15_2022_2025.csv","research/data/xau_M15.csv"])
    else:
        df = load(["research/data/xau_M5_2019_2026.csv"])
    df = add_features(df)
    print(f"{tf} rows={len(df)} {df.index[0]} -> {df.index[-1]} UTC {df['utc'].iloc[0]} -> {df['utc'].iloc[-1]}")
    rows = run_block(df, tf)
    # filter interesting: mean positive across segments and reasonably frequent
    out_lines = []
    for (label,n,mean,wr,cost,segs) in rows:
        if n < 100: continue
        out_lines.append((label,n,mean,wr,segs))
    # print all sorted by mean desc for long and short
    out_lines.sort(key=lambda x: -x[2])
    with open(f"research/notes/deep_event_{tf}.txt","w",encoding="utf-8") as f:
        for r in out_lines:
            f.write(f"{r[0]:42s} n={r[1]:5d} mean={r[2]:+.4f} wr={r[3]:.1f}%  {r[4]}\n")
    print("wrote", len(out_lines), "lines")
    for r in out_lines[:15]:
        print(f"{r[0]:42s} n={r[1]:5d} mean={r[2]:+.4f} wr={r[3]:.1f}%  {r[4]}")
