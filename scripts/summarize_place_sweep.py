"""
summarize_place_sweep.py  -  tables from the placement-directive sweep

Reads final/reports/ps_<build>_<directive>/summary.txt and
power/power_saif_mW.txt, writes final/results/place_sweep.md.

Each build (adaptive / adaptive_noce / baseline / baseline_noce) is ONE
synthesised netlist placed with several directives, so the spread within a
build is placement variation only. The clock-enable saving is computed per
directive (same directive, CE on vs off) and summarised as a range.

Batch B058
"""
import os, re, glob, sys, statistics as st
sys.stdout.reconfigure(encoding="utf-8")

R = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "reports")
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "results", "place_sweep.md")
BUILDS = ["adaptive", "adaptive_noce", "baseline", "baseline_noce"]
DIRS = ["Default", "Explore", "ExtraNetDelay_high", "AltSpreadLogic_high"]


def kv(path):
    d = {}
    if os.path.exists(path):
        for tok in open(path).read().split():
            if "=" in tok:
                k, v = tok.split("=", 1)
                d[k] = v
    return d


def power(path):
    if not os.path.exists(path):
        return None
    t = open(path).read()
    g = lambda pat: float(re.search(pat, t).group(1))
    return {"dyn": g(r"\| Dynamic \(mW\)\s*\|\s*([\d.]+)"),
            "clk": g(r"\| Clocks\s*\|\s*([\d.]+)"),
            "logic": g(r"\| Slice Logic\s*\|\s*([\d.]+)"),
            "sig": g(r"\| Signals\s*\|\s*([\d.]+)"),
            "total": g(r"\| Total On-Chip Power \(mW\)\s*\|\s*([\d.]+)")}


data = {}
for b in BUILDS:
    for d in DIRS:
        base = os.path.join(R, f"ps_{b}_{d}")
        s = kv(os.path.join(base, "summary.txt"))
        p = power(os.path.join(base, "power", "power_saif_mW.txt"))
        if s:
            data[(b, d)] = (s, p)

md = ["# Placement-directive sweep (one netlist per build)\n",
      "Each build is synthesised once (`scripts/vivado_place_sweep.tcl`) and placed with four "
      "`place_design` directives. Everything else is identical, so the spread within a build is "
      "placement variation alone. Post-route, out-of-context, xc7a35tcpg236-1, 10 ns constraint. "
      "Power: SAIF from the post-route netlist under `tb_power.v`, 50 MHz (`power_flow.sh`).\n"]

md.append("| build | directive | LUTs | FFs | WNS (ns) | Fmax (MHz) | dynamic (mW) | clocks | logic | signals |")
md.append("|---|---|---|---|---|---|---|---|---|---|")
for b in BUILDS:
    for d in DIRS:
        if (b, d) not in data:
            md.append(f"| {b} | {d} | not run | | | | | | | |")
            continue
        s, p = data[(b, d)]
        pw = (f"{p['dyn']:.3f} | {p['clk']:.3f} | {p['logic']:.3f} | {p['sig']:.3f}" if p else "– | – | – | –")
        md.append(f"| {b} | {d} | {s.get('slice_luts')} | {s.get('ffs')} | {s.get('wns_ns')} | "
                  f"{s.get('fmax_mhz')} | {pw} |")

md.append("\n## Spread per build (placement only)\n")
md.append("| build | n | Fmax min–max (MHz) | Fmax mean | dynamic min–max (mW) | dynamic mean |")
md.append("|---|---|---|---|---|---|")
for b in BUILDS:
    f = [float(data[(b, d)][0]["fmax_mhz"]) for d in DIRS if (b, d) in data]
    p = [data[(b, d)][1]["dyn"] for d in DIRS if (b, d) in data and data[(b, d)][1]]
    if f:
        ps = f"{min(p):.3f}–{max(p):.3f} | {st.mean(p):.3f}" if p else "– | –"
        md.append(f"| {b} | {len(f)} | {min(f):.1f}–{max(f):.1f} | {st.mean(f):.1f} | {ps} |")

md.append("\n## Clock-enable saving, same directive (CE off − CE on, dynamic mW)\n")
md.append("| design | " + " | ".join(DIRS) + " | min–max | mean |")
md.append("|---|" + "---|" * (len(DIRS) + 2))
for design in ("adaptive", "baseline"):
    row, sav = [], []
    for d in DIRS:
        a, n = data.get((design, d)), data.get((design + "_noce", d))
        if a and n and a[1] and n[1]:
            s = n[1]["dyn"] - a[1]["dyn"]
            sav.append((s, 100 * s / n[1]["dyn"]))
            row.append(f"{s:.3f} ({100*s/n[1]['dyn']:.1f}%)")
        else:
            row.append("–")
    rng = (f"{min(x[0] for x in sav):.3f}–{max(x[0] for x in sav):.3f} mW "
           f"({min(x[1] for x in sav):.1f}–{max(x[1] for x in sav):.1f}%) | "
           f"{st.mean(x[0] for x in sav):.3f} mW" if sav else "– | –")
    md.append(f"| {design} | " + " | ".join(row) + f" | {rng} |")

open(OUT, "w", encoding="utf-8").write("\n".join(md) + "\n")
print("wrote", OUT)
print("\n".join(md))
