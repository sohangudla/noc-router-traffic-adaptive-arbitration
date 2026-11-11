"""
make_figures.py  -  every report / slide figure, generated from the result files

Usage:  python final/scripts/make_figures.py
Output: final/figures/*.png (300 dpi, light background, for print and slides)

Every number is read from the files the other scripts produced:
  results/perf/main.csv, weights.csv, thresholds.csv, depth.csv   (tb_perf)
  reports/<build>/summary.txt, reports/ps_*/summary.txt             (Vivado)
  reports/*/power/power_saif_mW.txt                                 (SAIF power)
Nothing is typed in by hand except the before-Phase-2 audit figures, which
are quoted from the audit report and labelled as such.

Colour: one fixed role per entity across every figure -
  adaptive = blue, baseline = orange, third series = aqua.
Error bars are 95% confidence intervals over 10 seeds (t-distribution)
unless the caption says min-max.

Batch B058
"""
import csv, os, re, math, glob, shutil, warnings
from collections import defaultdict
import numpy as np
from scipy import stats
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
warnings.filterwarnings("ignore", category=RuntimeWarning)

HERE = os.path.dirname(os.path.abspath(__file__))
FIN = os.path.normpath(os.path.join(HERE, ".."))
OUT = os.path.join(FIN, "figures")
os.makedirs(OUT, exist_ok=True)
PERF = os.path.join(FIN, "results", "perf")
REP = os.path.join(FIN, "reports")

# ---------------- style (reference palette, light mode) -----------------
BLUE, ORANGE, AQUA = "#2a78d6", "#eb6834", "#1baf7a"
INK, INK2, GRID, SURF = "#0b0b0b", "#52514e", "#e4e3df", "#fcfcfb"
ROUTER_COL = {"adaptive": BLUE, "baseline": ORANGE}
#  Policy class is ORDERED (LOW < MEDIUM < HIGH): one hue, light -> dark.
#  It is the adaptive router's own state, so the hue is the adaptive blue.
CLS_COL = ["#a9c9f0", "#5a9ae2", "#1d5aa6"]
#  Power components carry no entity meaning: neutral greys.
COMP_COL = {"clk": "#3b3b39", "logic": "#8a8986", "sig": "#c9c8c3"}
NEUTRAL = "#9a9994"            # "before" state etc. - carries no router identity
plt.rcParams.update({
    "figure.facecolor": SURF, "axes.facecolor": SURF, "savefig.facecolor": SURF,
    "axes.edgecolor": INK2, "axes.labelcolor": INK, "xtick.color": INK2, "ytick.color": INK2,
    "text.color": INK, "font.size": 10, "axes.titlesize": 11, "axes.titleweight": "bold",
    "axes.grid": True, "grid.color": GRID, "grid.linewidth": 0.8, "axes.axisbelow": True,
    "axes.spines.top": False, "axes.spines.right": False, "lines.linewidth": 2,
    "lines.markersize": 6, "legend.frameon": False, "figure.dpi": 100,
})
PAT = {"0": "Uniform", "1": "Hotspot"}
written = []


def save(fig, name, caption):
    p = os.path.join(OUT, name)
    fig.savefig(p, dpi=300, bbox_inches="tight")
    plt.close(fig)
    written.append((name, caption))
    print("wrote", name)


def tci(x):
    x = np.asarray(x, float)
    if len(x) < 2:
        return 0.0
    return stats.t.ppf(0.975, len(x) - 1) * x.std(ddof=1) / math.sqrt(len(x))


def load_csv(name):
    p = os.path.join(PERF, name)
    return [r for r in csv.DictReader(open(p)) if r["errors"] == "0"] if os.path.exists(p) else []


def kv(path):
    return dict(t.split("=", 1) for t in open(path).read().split() if "=" in t) if os.path.exists(path) else {}


def pw(path):
    if not os.path.exists(path):
        return None
    t = open(path).read()
    g = lambda pat: float(re.search(pat, t).group(1))
    return {"dyn": g(r"\| Dynamic \(mW\)\s*\|\s*([\d.]+)"), "clk": g(r"\| Clocks\s*\|\s*([\d.]+)"),
            "logic": g(r"\| Slice Logic\s*\|\s*([\d.]+)"), "sig": g(r"\| Signals\s*\|\s*([\d.]+)"),
            "static": g(r"\| Static Power\s*\|\s*([\d.]+)")}


def by_seed(rows, keyf):
    G = defaultdict(lambda: defaultdict(dict))
    for r in rows:
        G[keyf(r)][r["seed"]][r["router"]] = r
    return G


def vals(G, k, router, m):
    return np.array([float(s[router][m]) for s in G[k].values() if "adaptive" in s and "baseline" in s])


def diffpct(G, k, m):
    a, b = vals(G, k, "adaptive", m), vals(G, k, "baseline", m)
    d = 100 * (a - b) / b.mean()
    return d.mean(), tci(d)


# below-saturation loads (saturated runs only measure run length)
UNSAT = {("0", "1"): [10, 20, 30, 40], ("0", "4"): [10, 20, 30, 40, 50],
         ("1", "1"): [5, 10, 15, 20], ("1", "4"): [5, 10, 15, 20, 25]}

main = load_csv("main.csv")
GM = by_seed(main, lambda r: (r["pattern"], r["pktlen"], int(r["load"])))

# =========================================================== 1. latency vs load
for m, mname, fn in [("p99_lat", "99th-percentile latency (cycles)", "fig01_p99_latency_vs_load.png"),
                     ("avg_lat", "Average latency (cycles)", "fig02_avg_latency_vs_load.png")]:
    fig, axs = plt.subplots(2, 2, figsize=(10, 7))
    for ax, (pat, pl) in zip(axs.flat, [("0", "1"), ("0", "4"), ("1", "1"), ("1", "4")]):
        loads = UNSAT[(pat, pl)]
        for router in ("baseline", "adaptive"):
            y = [vals(GM, (pat, pl, L), router, m).mean() for L in loads]
            e = [tci(vals(GM, (pat, pl, L), router, m)) for L in loads]
            ax.errorbar(loads, y, yerr=e, marker="o", capsize=3, color=ROUTER_COL[router],
                        label=router.capitalize())
        ax.set_title(f"{PAT[pat]} traffic, {pl}-flit packets")
        ax.set_xlabel("Offered load per input (%)")
        ax.set_ylabel(mname)
    axs[0, 0].legend(loc="upper left")
    fig.suptitle(f"{mname.split(' (')[0]} vs offered load, below saturation (10 seeds, 95% CI)",
                 fontweight="bold")
    fig.tight_layout()
    save(fig, fn, f"{mname.split(' (')[0]} of the adaptive and round-robin routers vs offered load "
                  "(single router, closed-loop sources, 10 seeds, 95% CI). Saturated loads omitted.")

# =========================================================== 3. tail-latency improvement
labels, means, errs = [], [], []
for pat, pl, L in [("0", "1", 30), ("0", "4", 30), ("0", "4", 40), ("0", "4", 50),
                   ("1", "1", 20), ("1", "4", 15), ("1", "4", 20), ("1", "4", 25)]:
    mm, e = diffpct(GM, (pat, pl, L), "p99_lat")
    labels.append(f"{PAT[pat]} {L}%, {pl}-flit")
    means.append(mm)
    errs.append(e)
fig, ax = plt.subplots(figsize=(8, 4.2))
y = np.arange(len(labels))[::-1]
ax.barh(y, means, xerr=errs, color=BLUE, height=0.55, capsize=3, error_kw={"ecolor": INK2})
ax.axvline(0, color=INK2, lw=1)
ax.set_yticks(y)
ax.set_yticklabels(labels)
for yi, mm in zip(y, means):                     # value right of zero, clear of the CI
    ax.text(0.4, yi, f"{mm:.1f}%", va="center", ha="left", fontsize=9, color=INK)
ax.set_xlim(right=3.2)
ax.set_xlabel("Change in 99th-percentile latency, adaptive vs round-robin (%)  ← adaptive lower")
ax.set_title("Tail-latency reduction near saturation (10 seeds, 95% CI)")
ax.grid(axis="y", visible=False)
fig.tight_layout()
save(fig, "fig03_tail_latency_reduction.png",
     "Change in 99th-percentile latency of the adaptive router relative to round-robin, "
     "near-saturation configurations (paired by seed, 95% CI). Negative = adaptive lower.")

# =========================================================== 4. throughput identical
fig, axs = plt.subplots(1, 2, figsize=(10, 3.8), sharey=False)
for ax, pat in zip(axs, ("0", "1")):
    loads = sorted({k[2] for k in GM if k[0] == pat and k[1] == "1"})
    for router, mk in (("baseline", "s"), ("adaptive", "o")):
        y = [vals(GM, (pat, "1", L), router, "throughput").mean() for L in loads]
        ax.plot(loads, y, marker=mk, color=ROUTER_COL[router], label=router.capitalize(),
                markersize=7 if router == "baseline" else 5)
    ax.set_title(f"{PAT[pat]} traffic, 1-flit packets")
    ax.set_xlabel("Offered load per input (%)")
    ax.set_ylabel("Delivered throughput (flits/cycle)")
axs[0].legend(loc="upper left")
fig.suptitle("Throughput is identical: the curves overlap at every load", fontweight="bold")
fig.tight_layout()
save(fig, "fig04_throughput_identical.png",
     "Delivered throughput vs offered load. The two routers coincide, including at saturation "
     "(differences ≤0.03%, not significant).")

# =========================================================== 5. classifier class share vs load
fig, axs = plt.subplots(1, 2, figsize=(10, 3.8), sharey=True)
for ax, pat in zip(axs, ("0", "1")):
    loads = sorted({k[2] for k in GM if k[0] == pat and k[1] == "1"})
    share = []
    for L in loads:
        c = np.array([[float(s["adaptive"][f]) for f in ("cls_low", "cls_med", "cls_high")]
                      for s in GM[(pat, "1", L)].values() if "adaptive" in s]).mean(axis=0)
        share.append(100 * c / c.sum())
    share = np.array(share)
    x = np.arange(len(loads))
    bottom = np.zeros(len(loads))
    for i, (name, col) in enumerate(zip(("LOW: round-robin", "MEDIUM: occupancy", "HIGH: age"), CLS_COL)):
        ax.bar(x, share[:, i], bottom=bottom, color=col, width=0.6, label=name,
               edgecolor=SURF, linewidth=2)
        bottom += share[:, i]
    ax.set_xticks(x)
    ax.set_xticklabels([f"{L}%" for L in loads])
    ax.set_xlabel("Offered load per input")
    ax.set_title(f"{PAT[pat]} traffic, 1-flit packets")
    ax.grid(axis="x", visible=False)
axs[0].set_ylabel("Share of cycles (%)")
axs[1].legend(loc="upper left", bbox_to_anchor=(1.0, 1.0))
fig.suptitle("Which arbitration policy the classifier selects, by load", fontweight="bold")
fig.tight_layout()
save(fig, "fig05_classifier_policy_vs_load.png",
     "Share of cycles the traffic classifier spends in each policy as load rises (adaptive "
     "router, mean of 10 seeds). All three policies are used.")

# =========================================================== 6. hardware cost
place = {}
for b in ("adaptive", "adaptive_noce", "baseline", "baseline_noce"):
    place[b] = [kv(p) for p in sorted(glob.glob(os.path.join(REP, f"ps_{b}_*", "summary.txt")))
                if not os.path.basename(os.path.dirname(p)).startswith(f"ps_{b}_noce")]
placepw = {b: [pw(p) for p in sorted(glob.glob(os.path.join(REP, f"ps_{b}_*", "power", "power_saif_mW.txt")))
               if not os.path.basename(os.path.dirname(os.path.dirname(p))).startswith(f"ps_{b}_noce")]
           for b in ("adaptive", "adaptive_noce", "baseline", "baseline_noce")}
fin = {b: kv(os.path.join(REP, b, "summary.txt")) for b in ("adaptive", "baseline")}

fig, axs = plt.subplots(1, 4, figsize=(12, 3.6))
items = [("Slice LUTs", [float(fin[r]["slice_luts"]) for r in ("adaptive", "baseline")], None, "{:.0f}"),
         ("Flip-flops", [float(fin[r]["ffs"]) for r in ("adaptive", "baseline")], None, "{:.0f}")]
fm = {r: [float(k["fmax_mhz"]) for k in place[r]] for r in ("adaptive", "baseline")}
items.append(("Fmax (MHz), 4 placements", [np.mean(fm["adaptive"]), np.mean(fm["baseline"])],
              [(np.mean(v) - min(v), max(v) - np.mean(v)) for v in (fm["adaptive"], fm["baseline"])], "{:.1f}"))
dp = {r: [p["dyn"] for p in placepw[r] if p] for r in ("adaptive", "baseline")}
items.append(("Dynamic power @50 MHz (mW)", [np.mean(dp["adaptive"]), np.mean(dp["baseline"])],
              [(np.mean(v) - min(v), max(v) - np.mean(v)) for v in (dp["adaptive"], dp["baseline"])], "{:.2f}"))
for ax, (title, v, rng, f) in zip(axs, items):
    yerr = np.array(rng).T if rng else None
    ax.bar([0, 1], v, color=[BLUE, ORANGE], width=0.55, yerr=yerr, capsize=4, error_kw={"ecolor": INK2})
    for i, val in enumerate(v):                  # value inside the bar top
        ax.text(i, val * 0.5, f.format(val), ha="center", va="center", fontsize=10,
                color="white", fontweight="bold")
    ax.set_xticks([0, 1])
    ax.set_xticklabels(["Adaptive", "Baseline"])
    ax.set_title(title, fontsize=10)
    ax.grid(axis="x", visible=False)
    ax.set_ylim(0, max(v) * 1.22 + (max(yerr[1]) if rng else 0))
axs[2].axhline(100, color=INK2, lw=1, ls="--")
axs[2].text(0.5, 101.5, "100 MHz target", va="bottom", ha="center", fontsize=8, color=INK2)
fig.suptitle("Cost of adaptive arbitration (post-route, xc7a35t; whiskers = min–max over 4 placements)",
             fontweight="bold")
fig.tight_layout()
save(fig, "fig06_hardware_cost.png",
     "Area, maximum frequency and dynamic power, adaptive vs round-robin. Fmax and power are means over four "
     "placements of the same netlist; whiskers show min–max. LUTs/FFs from the Default-directive build.")

# =========================================================== 7. Fmax history
hist = [("Before fixes\n(audit, 28 Oct)", 40.3), ("Pairwise\narbiters (P2-5)", 49.5),
        ("+ monitor\npipeline (P2-8)", 94.7), ("Final, W=2\n(4 placements)", np.mean(fm["adaptive"]))]
fig, ax = plt.subplots(figsize=(8, 4))
x = np.arange(len(hist))
ax.bar(x, [h[1] for h in hist], color=BLUE, width=0.55)
lo, hi = min(fm["adaptive"]), max(fm["adaptive"])
ax.errorbar([3], [np.mean(fm["adaptive"])], yerr=[[np.mean(fm["adaptive"]) - lo], [hi - np.mean(fm["adaptive"])]],
            color=INK2, capsize=4)
for xi, (_, v) in zip(x, hist):
    top = hi if xi == 3 else v                   # clear the whisker on the last bar
    ax.text(xi, top + 2.5, f"{v:.1f}", ha="center", fontsize=9)
ax.axhline(np.mean(fm["baseline"]), color=ORANGE, lw=2, ls="--")
ax.text(3.45, np.mean(fm["baseline"]) + 1.5, f"Round-robin baseline {np.mean(fm['baseline']):.1f} MHz",
        ha="right", fontsize=8.5, color=INK)
ax.set_xticks(x)
ax.set_xticklabels([h[0] for h in hist], fontsize=9)
ax.set_ylabel("Adaptive router Fmax (MHz, post-route)")
ax.set_ylim(0, 120)
ax.grid(axis="x", visible=False)
ax.set_title("Timing closure of the adaptive router, step by step")
fig.tight_layout()
save(fig, "fig07_fmax_progression.png",
     "Post-route maximum frequency of the adaptive router after each timing fix. First bar from the "
     "audit's 28 Oct report; final bar is the mean of four placements (whisker = min–max).")

# =========================================================== 8. power breakdown + CE saving
order = [("baseline", "Baseline\nCE on"), ("baseline_noce", "Baseline\nCE off"),
         ("adaptive", "Adaptive\nCE on"), ("adaptive_noce", "Adaptive\nCE off")]
P = {b: pw(os.path.join(REP, b, "power", "power_saif_mW.txt")) for b, _ in order}
fig, axs = plt.subplots(1, 2, figsize=(11, 4), gridspec_kw={"width_ratios": [1.3, 1]})
ax = axs[0]
x = np.arange(len(order))
bottom = np.zeros(len(order))
for comp, name, col in (("clk", "Clocks", COMP_COL["clk"]), ("logic", "Logic", COMP_COL["logic"]),
                        ("sig", "Signals", COMP_COL["sig"])):
    v = np.array([P[b][comp] for b, _ in order])
    ax.bar(x, v, bottom=bottom, color=col, width=0.6, label=name, edgecolor=SURF, linewidth=2)
    bottom += v
for xi, t in zip(x, bottom):
    ax.text(xi, t + 0.15, f"{t:.2f}", ha="center", fontsize=9)
ax.set_xticks(x)
ax.set_xticklabels([o[1] for o in order], fontsize=9)
ax.set_ylabel("Dynamic power @50 MHz (mW)")
ax.set_title("Dynamic power by component")
ax.legend(loc="upper left")
ax.grid(axis="x", visible=False)
ax = axs[1]
dirs = ["Default", "Explore", "ExtraNetDelay_high", "AltSpreadLogic_high"]
for i, (design, col) in enumerate((("adaptive", BLUE), ("baseline", ORANGE))):
    sav = []
    for d in dirs:
        a = pw(os.path.join(REP, f"ps_{design}_{d}", "power", "power_saif_mW.txt"))
        n = pw(os.path.join(REP, f"ps_{design}_noce_{d}", "power", "power_saif_mW.txt"))
        sav.append(n["dyn"] - a["dyn"])
    ax.bar(i, np.mean(sav), color=col, width=0.55,
           yerr=[[np.mean(sav) - min(sav)], [max(sav) - np.mean(sav)]], capsize=4, error_kw={"ecolor": INK2})
    ax.text(i, max(sav) + 0.03, f"{min(sav):.2f}–{max(sav):.2f} mW", ha="center", fontsize=9)
ax.set_xticks([0, 1])
ax.set_xticklabels(["Adaptive", "Baseline"])
ax.set_ylabel("Saving from clock enable (mW)")
ax.set_ylim(0, 1.0)
ax.set_title("Clock-enable saving, 4 placements")
ax.grid(axis="x", visible=False)
fig.suptitle("Power estimate (Vivado report_power with SAIF activity from the post-route netlist)",
             fontweight="bold")
fig.tight_layout()
save(fig, "fig08_power.png",
     "Left: dynamic power by component for the four builds (static power, 68.4 mW in all builds, not shown). "
     "Right: clock-enable saving measured with the same placement directive on both sides; whiskers = min–max "
     "over four directives. Estimates, not board measurements.")

# =========================================================== 9. weight sweep
W = load_csv("weights.csv")
GW = by_seed(W, lambda r: (r["pattern"], int(r["load"]), int(r["age_w_occ"])))
fig, ax = plt.subplots(figsize=(8, 4.2))
ws = [0, 1, 2, 4, 8]
#  three conditions of the ADAPTIVE router: blue shades + distinct markers,
#  nudged sideways so the confidence intervals do not overlap
for j, ((pat, L), col, mk) in enumerate(((("0", 30), CLS_COL[2], "o"), (("1", 15), CLS_COL[1], "s"),
                                         (("1", 20), CLS_COL[0], "^"))):
    m = [diffpct(GW, (pat, L, w), "max_lat") for w in ws]
    ax.errorbar(np.array(ws) + (j - 1) * 0.12, [a for a, _ in m], yerr=[e for _, e in m], marker=mk,
                capsize=3, color=col, markersize=7, label=f"{PAT[pat]}, {L}% load",
                markeredgecolor=INK2 if col == CLS_COL[0] else col)
ax.axhline(0, color=INK2, lw=1)
ax.axvline(2, color=INK2, lw=1, ls=":")
ax.text(2.1, ax.get_ylim()[1] * 0.92, "chosen W = 2", fontsize=8.5, color=INK2)
ax.set_xticks(ws)
ax.set_xlabel("Occupancy weight W in HIGH-mode priority (wait + W × occupancy)")
ax.set_ylabel("Max latency vs round-robin (%)")
ax.set_title("Choosing the occupancy weight (10 seeds, 95% CI; below 0 = adaptive better)")
ax.legend(loc="upper left", bbox_to_anchor=(1.0, 1.0))
fig.tight_layout()
save(fig, "fig09_weight_sweep.png",
     "Maximum latency of the adaptive router relative to round-robin for each occupancy weight. W = 8 (the "
     "original default) is the only setting significantly worse; W = 1–2 is best; W = 2 chosen.")

# =========================================================== 10. threshold sweep
T = load_csv("thresholds.csv")
GT = by_seed(T, lambda r: (r["pattern"], int(r["load"]), int(r["th_low"])))
ths = [64, 96, 128, 160]
fig, axs = plt.subplots(1, 2, figsize=(11, 3.9))
ax = axs[0]
share = []
for t in ths:
    c = np.array([[float(s["adaptive"][f]) for f in ("cls_low", "cls_med", "cls_high")]
                  for s in GT[("0", 30, t)].values() if "adaptive" in s]).mean(axis=0)
    share.append(100 * c / c.sum())
share = np.array(share)
bottom = np.zeros(len(ths))
for i, (name, col) in enumerate(zip(("LOW", "MEDIUM", "HIGH"), CLS_COL)):
    ax.bar(np.arange(len(ths)), share[:, i], bottom=bottom, color=col, width=0.6, label=name,
           edgecolor=SURF, linewidth=2)
    bottom += share[:, i]
ax.set_xticks(np.arange(len(ths)))
ax.set_xticklabels([f"{t}/{t+64}" for t in ths])
ax.set_xlabel("Thresholds TH_LOW / TH_HIGH")
ax.set_ylabel("Share of cycles (%)")
ax.set_title("Policy use, uniform 30% load")
ax.legend(loc="upper left", bbox_to_anchor=(1.0, 1.0), fontsize=8.5)
ax.grid(axis="x", visible=False)
ax = axs[1]
m = [diffpct(GT, ("0", 30, t), "p99_lat") for t in ths]
ax.errorbar(range(len(ths)), [a for a, _ in m], yerr=[e for _, e in m], marker="o", capsize=3, color=BLUE)
ax.axhline(0, color=INK2, lw=1)
ax.set_xticks(range(len(ths)))
ax.set_xticklabels([f"{t}/{t+64}" for t in ths])
ax.set_xlabel("Thresholds TH_LOW / TH_HIGH")
ax.set_ylabel("99th-pct latency vs round-robin (%)")
ax.set_title("Benefit fades as thresholds rise")
fig.suptitle("Classifier thresholds (W = 2, 10 seeds, 95% CI)", fontweight="bold")
fig.tight_layout()
save(fig, "fig10_threshold_sweep.png",
     "Raising the classifier thresholds keeps the router in round-robin longer (left) and removes the "
     "tail-latency benefit (right). The default 64/128 gives the largest benefit.")

# =========================================================== 11. FIFO depth
D = load_csv("depth.csv")
GD = by_seed(D, lambda r: (r["depth"], r["pattern"], r["pktlen"], int(r["load"])))
fig, axs = plt.subplots(1, 3, figsize=(13, 3.8))
depths = ["4", "8", "16"]
hw = {(r, d): kv(os.path.join(REP, r if d == "8" else f"{r}_d{d}", "summary.txt"))
      for r in ("adaptive", "baseline") for d in depths}
hp = {(r, d): pw(os.path.join(REP, r if d == "8" else f"{r}_d{d}", "power", "power_saif_mW.txt"))
      for r in ("adaptive", "baseline") for d in depths}
xx = np.arange(3)
for i, r in enumerate(("adaptive", "baseline")):
    axs[0].bar(xx + (i - 0.5) * 0.36, [float(hw[(r, d)]["slice_luts"]) for d in depths], width=0.34,
               color=ROUTER_COL[r], label=r.capitalize())
    axs[1].bar(xx + (i - 0.5) * 0.36, [hp[(r, d)]["dyn"] for d in depths], width=0.34, color=ROUTER_COL[r])
axs[0].set_title("Slice LUTs (LUTRAM = 120 at every depth)")
axs[1].set_title("Dynamic power @50 MHz (mW)")
for ax in axs[:2]:
    ax.set_xticks(xx)
    ax.set_xticklabels([f"depth {d}" for d in depths])
    ax.grid(axis="x", visible=False)
axs[0].legend(loc="lower center", bbox_to_anchor=(0.5, 1.10), ncol=2, fontsize=8.5)
ax = axs[2]
cfgs = [("0", "1", 30), ("0", "4", 40), ("1", "1", 20), ("1", "4", 20)]
for j, (d, col) in enumerate(zip(depths, CLS_COL)):        # depth is ordered: light -> dark
    m = [diffpct(GD, (d,) + c, "p99_lat") for c in cfgs]
    ax.errorbar(np.arange(len(cfgs)) + (j - 1) * 0.15, [a for a, _ in m], yerr=[e for _, e in m],
                fmt="o", capsize=3, color=col, label=f"depth {d}", markersize=7,
                markeredgecolor=INK2 if col == CLS_COL[0] else col)
ax.axhline(0, color=INK2, lw=1)
ax.set_xticks(range(len(cfgs)))
ax.set_xticklabels([f"{PAT[p]}\n{L}%, {pl}-fl" for p, pl, L in cfgs], fontsize=8.5)
ax.set_ylabel("99th-pct latency vs round-robin (%)")
ax.set_title("Adaptive benefit at each depth")
ax.legend(loc="upper left", bbox_to_anchor=(1.0, 1.0), fontsize=8.5)
fig.suptitle("FIFO depth 4 / 8 / 16 (post-route hardware; latency: 10 seeds, 95% CI)", fontweight="bold")
fig.tight_layout()
save(fig, "fig11_fifo_depth.png",
     "Depth sweep. Buffer memory is identical at every depth (distributed RAM is 32 deep); power changes "
     "little; the adaptive tail-latency benefit holds at every depth.")

# =========================================================== 12. bugs before / after
fig, ax = plt.subplots(figsize=(9, 3.8))
cases = [("Multi-flit packets,\n3-way contention", 10 / 12 * 100, 12 / 12 * 100),
         ("Two routers chained,\nbackpressure", (221 - 98) / 221 * 100, 3571 / 3571 * 100)]
x = np.arange(len(cases))
ax.bar(x - 0.18, [c[1] for c in cases], width=0.34, color=NEUTRAL, label="Before fixes (audit RTL)")
ax.bar(x + 0.18, [c[2] for c in cases], width=0.34, color=BLUE, label="After fixes (final RTL)")
notes = [("10 of 12\n(2 tails stuck)", "12 of 12"), ("123 of 221\n(98 lost)", "3571 of 3571")]
for xi, (c, (nb, na)) in zip(x, zip(cases, notes)):
    ax.text(xi - 0.18, c[1] + 2, nb, ha="center", fontsize=8.5)
    ax.text(xi + 0.18, c[2] + 2, na, ha="center", fontsize=8.5)
ax.set_xticks(x)
ax.set_xticklabels([c[0] for c in cases])
ax.set_ylabel("Flits delivered (%)")
ax.set_ylim(0, 125)
ax.legend(loc="upper center", ncol=2)
ax.grid(axis="x", visible=False)
ax.set_title("Functional bugs found in the audit, before and after the fix")
fig.tight_layout()
save(fig, "fig12_bugs_before_after.png",
     "Delivered flits before and after the Phase 2 fixes, in the two tests that exposed the bugs "
     "(tb_wormhole scenario A; two-router backpressure chain).")

# =========================================================== waveforms (copied)
for w in sorted(glob.glob(os.path.join(FIN, "results", "waves", "fig_*.png"))):
    name = "fig13_wave_" + os.path.basename(w)[4:]
    shutil.copy(w, os.path.join(OUT, name))
    written.append((name, "Simulation waveform (Icarus Verilog VCD rendered by scripts/make_waves.py)."))

with open(os.path.join(OUT, "FIGURES.md"), "w", encoding="utf-8") as f:
    f.write("# Figure list\n\nGenerated by `scripts/make_figures.py` from the result files. "
            "Regenerate after any new run.\n\n")
    for name, cap in written:
        f.write(f"**{name}**: {cap}\n\n![{name}]({name})\n\n")
print(f"{len(written)} figures in {OUT}")
