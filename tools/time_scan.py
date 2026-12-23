import sys, warnings, statistics
warnings.filterwarnings("ignore")
sys.path.insert(0,"tools")
import research_multi as M
N, UTC, M15, ATR = M.N, M.UTC, M.M15, M.ATR

# entry at first bar with UTC hour==h (bar open), at its open price (approx close of prev), exit k bars later at close
# report net $ per 0.10 lot (100*0.1=10 units; $1 move = $10 per 0.10 lot), cost = spread(entry) + 2*0.6*0.1
def scan(h, k):
    per_year = {}
    for i in range(1, N-k-1):
        if UTC[i].hour == h and UTC[i-1].hour != h:
            # entry bar i open; but entry occurs at open of bar i -> use M15[i]["o"] + spread
            sp = M15[i]["sp"]*0.01
            entry_long = M15[i]["o"] + sp
            exit_long = M15[i+k]["c"]
            entry_short = M15[i]["o"]
            exit_short = M15[i+k]["c"] - sp
            gross_l = exit_long - entry_long
            gross_s = entry_short - exit_short
            cost = 2*0.6*0.1
            net_l = gross_l*10 - cost
            net_s = gross_s*10 - cost
            y = UTC[i].year
            per_year.setdefault(y, []).append((net_l, net_s))
    return per_year

rows=[]
for h in range(24):
    for k in (2, 4, 8, 12):
        py = scan(h, k)
        yrs = sorted(py)
        ml = [statistics.mean(x[0] for x in py[y]) for y in yrs]
        ms = [statistics.mean(x[1] for x in py[y]) for y in yrs]
        pos_l = sum(1 for v in ml if v>0); pos_s = sum(1 for v in ms if v>0)
        if pos_l >= 5 or pos_s >= 5:
            print(f"UTC {h:02d} hold {k:2d} bars: LONG mean/yr " + " ".join(f"{v:+.2f}" for v in ml) + f" [{pos_l}/5]" +
                  ("  SHORT " + " ".join(f"{v:+.2f}" for v in ms) + f" [{pos_s}/5]" if pos_s>=4 else ""))
