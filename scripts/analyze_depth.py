"""
analyze_depth.py  -  FIFO depth sweep (4 / 8 / 16): tables and plots

Reads final/results/perf/depth.csv (from run_perf_sweep.sh depth) and the
Vivado summaries/power reports for each depth, and writes
final/results/depth_sweep.md plus plots in final/results/perf/plots/.

Two questions:
  1. What does depth do to each router? (latency, throughput vs depth)
  2. Does the adaptive-vs-baseline difference depend on depth?
     (paired by seed, 95% CI, as in analyze_perf.py)

Batch B058
"""
import csv, os, sys, math, re, warnings
from collections import defaultdict
import numpy as np
from scipy import stats
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
warnings.filterwarnings("ignore", category=RuntimeWarning)
sys.stdout.reconfigure(encoding="utf-8")

HERE = os.path.dirname(os.path.abspath(__file__))
FIN = os.path.join(HERE, "..")
CSV = os.path.join(FIN, "results", "perf", "depth.csv")
OUT = os.path.join(FIN, "results", "depth_sweep.md")
PLOTS = os.path.join(FIN, "results", "perf", "plots")
os.makedirs(PLOTS, exist_ok=True)
PAT = {"0": "uniform", "1": "hotspot"}
DEPTHS = ["4", "8", "16"]

rows = [r for r in csv.DictReader(open(CSV)) if r["errors"] == "0"]
bad = sum(1 for r in csv.DictReader(open(CSV)) if r["errors"] != "0")

# (depth, pattern, load, pktlen) -> seed -> router -> row
G = defaultdict(lambda: defaultdict(dict))
for r in rows:
    G[(r["depth"], r["pattern"], r["load"], r["pktlen"])][r["seed"]][r["router"]] = r


def ci(d):
    n = len(d)
    if n < 2 or d.std(ddof=1) == 0:
        return d.mean(), 0.0
    return d.mean(), stats.t.ppf(0.975, n - 1) * d.std(ddof=1) / math.sqrt(n)


def arr(key, router, m):
    return np.array([float(s[router][m]) for s in G[key].values()
                     if "adaptive" in s and "baseline" in s])


def verdict(m, h, n, sign):
    if n < 3:
        return "too few seeds"
    if abs(m) <= h:
        return "n.s."
    return "adaptive better" if (m > 0) == (sign > 0) else "baseline better"


keys = sorted(G, key=lambda k: (k[1], int(k[3]), int(k[2]), int(k[0])))
md = ["# FIFO depth sweep (4 / 8 / 16)\n",
      f"Simulated with `tb_perf` (closed-loop sources, 10 seeds, 10,000-cycle window) "
      f"at the default W = 2 and thresholds 64/128. {len(rows)//2} valid runs, {bad} invalid rows. "
      "Latency in cycles from flit generation; diff = adaptive − baseline with a 95% CI over seeds.\n"]

# ---------------- hardware per depth
md.append("## Hardware per depth (post-route, out-of-context, 10 ns; power SAIF at 50 MHz)\n")
md.append("| build | depth | Slice LUTs | FFs | LUTRAM | Fmax (MHz) | dynamic (mW) |")
md.append("|---|---|---|---|---|---|---|")
R = os.path.join(FIN, "reports")
for router in ("adaptive", "baseline"):
    for d in DEPTHS:
        lab = router if d == "8" else f"{router}_d{d}"
        sp = os.path.join(R, lab, "summary.txt")
        pp = os.path.join(R, lab, "power", "power_saif_mW.txt")
        if not os.path.exists(sp):
            md.append(f"| {router} | {d} | not built | | | | |")
            continue
        kv = dict(t.split("=", 1) for t in open(sp).read().split() if "=" in t)
        dyn = "–"
        if os.path.exists(pp):
            m = re.search(r"\| Dynamic \(mW\)\s*\|\s*([\d.]+)", open(pp).read())
            dyn = m.group(1) if m else "–"
        md.append(f"| {router} | {d} | {kv.get('slice_luts')} | {kv.get('ffs')} | {kv.get('lutram')} | "
                  f"{kv.get('fmax_mhz')} | {dyn} |")
md.append("\nDepth 8 rows are the final builds (`reports/adaptive`, `reports/baseline`).\n")

# ---------------- per-router latency vs depth
for m, mname in [("avg_lat", "average latency"), ("p99_lat", "99th-percentile latency"),
                 ("max_lat", "maximum latency"), ("throughput", "throughput (flits/cycle)")]:
    md.append(f"\n## {mname}: mean over seeds\n")
    md.append("| traffic | load | packet | adaptive d4 | d8 | d16 | baseline d4 | d8 | d16 |")
    md.append("|---|---|---|---|---|---|---|---|---|")
    seen = set()
    for k in keys:
        cfg = k[1:]
        if cfg in seen:
            continue
        seen.add(cfg)
        cells = []
        for router in ("adaptive", "baseline"):
            for d in DEPTHS:
                kk = (d,) + cfg
                a = arr(kk, router, m) if kk in G else np.array([])
                cells.append(f"{a.mean():.3f}" if len(a) else "–")
        md.append(f"| {PAT[cfg[0]]} | {cfg[1]}% | {cfg[2]}-flit | " + " | ".join(cells) + " |")

# ---------------- adaptive vs baseline, per depth
for m, mname, sign in [("avg_lat", "average latency", -1), ("p99_lat", "99th-percentile latency", -1),
                       ("max_lat", "maximum latency", -1)]:
    md.append(f"\n## Adaptive − baseline, {mname} (paired, 95% CI)\n")
    md.append("| traffic | load | packet | depth | diff | verdict |")
    md.append("|---|---|---|---|---|---|")
    for k in keys:
        a, b = arr(k, "adaptive", m), arr(k, "baseline", m)
        if not len(a):
            continue
        mm, h = ci(a - b)
        rel = 100 * mm / b.mean() if b.mean() else 0
        md.append(f"| {PAT[k[1]]} | {k[2]}% | {k[3]}-flit | {k[0]} | {mm:+.3f} ± {h:.3f} ({rel:+.1f}%) | "
                  f"{verdict(mm, h, len(a), sign)} |")

# ---------------- plots: latency vs load for each depth, per router
for pat in ("0", "1"):
    for pl in ("1", "4"):
        fig, ax = plt.subplots(1, 2, figsize=(11, 3.6), sharey=True)
        for i, router in enumerate(("adaptive", "baseline")):
            for d, col in zip(DEPTHS, ("#d4762c", "#1f6feb", "#2da44e")):
                ks = sorted([k for k in G if k[0] == d and k[1] == pat and k[3] == pl], key=lambda k: int(k[2]))
                if not ks:
                    continue
                x = [int(k[2]) for k in ks]
                y = [arr(k, router, "avg_lat").mean() for k in ks]
                ax[i].plot(x, y, marker="o", color=col, label=f"depth {d}")
            ax[i].set_title(f"{router}", fontsize=10)
            ax[i].set_xlabel("offered load per input (%)")
            ax[i].grid(alpha=0.3)
        ax[0].set_ylabel("average latency (cycles)")
        ax[0].legend()
        fig.suptitle(f"FIFO depth: {PAT[pat]} traffic, {pl}-flit packets (10 seeds)")
        fig.tight_layout()
        fn = f"depth_{PAT[pat]}_{pl}flit.png"
        fig.savefig(os.path.join(PLOTS, fn), dpi=130)
        plt.close(fig)
        md.append(f"\n![{fn}](perf/plots/{fn})\n")

open(OUT, "w", encoding="utf-8").write("\n".join(md) + "\n")
print("wrote", OUT)
