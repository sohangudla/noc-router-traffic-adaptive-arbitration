# B058 NoC Router: final results

All figures below come from the RTL in `final/rtl/` with the **default occupancy weight `ARB_AGE_W_OCC` = 2**, set by measurement on 31 Oct (CHANGELOG P2-12). That RTL version is listed in `final/results/regression/SUMMARY.txt`, which records the MD5 of every RTL file. The previous W = 8 results are archived in `results/perf/archive_w8/` (including the earlier version of this document) and `reports/archive_w8/`.

Every figure states how it was obtained, and anything **not** done or **not** shown is said so. Each figure falls into one of three classes:
- **Simulated:** Icarus Verilog 14 testbenches.
- **Post-route (Vivado 2018.2):** out-of-context implementation of `router_top` on `xc7a35tcpg236-1`.
- **Estimated power:** Vivado `report_power` driven by switching activity simulated on the post-route netlist. This is not a measurement on a board.

---

## Verdict

> **Adaptive arbitration reduces tail latency (99th percentile) by 8–17% at near-saturation load, with no difference in throughput or fairness. It costs +82% LUTs, +44% dynamic power and about 8.7 MHz of maximum frequency (−8.4%).**

- **When the trade is worth it.** Tail latency is the metric that matters for real-time and QoS-constrained traffic, where a late packet is a failed packet. That is the application class that motivates traffic-adaptive arbitration.
- **When it isn't.** If the goal is average throughput, or the network runs at light load, round-robin is as good or better on every measured axis: the same throughput, the same fairness, and less area, power and delay.
- **Clock enable** saves 0.6–0.8 mW of dynamic power (6.5–12%) in both routers, about 1% of total on-chip power.

The evidence for each part is in §3–§5 below.

---

## 1. What the router is

A 5-port (N, S, E, W, Local) input-buffered wormhole router for a 4×4 mesh:
- 32-bit flits; head/body/tail/single types.
- Five 8-deep FIFOs with a clock-enabled output register.
- XY routing with a wormhole lock.
- A 25-bit request matrix.
- A traffic monitor (occupancy, wait time, contention → 8-bit score), classified as LOW / MEDIUM / HIGH.
- Three arbitration policies:
  - LOW: round-robin;
  - MEDIUM: occupancy-aware;
  - HIGH: wait + 2·occupancy.
- A starvation override: any input waiting 200 cycles forces HIGH.
- Output reservation from head to tail.
- A 5×5 crossbar.

The **baseline** is the same RTL with `FORCE_RR = 1` (round-robin always). The only difference between the two builds is the arbitration policy.

**Port protocol:** valid/ready with ready-latency 1. `in_ready` means "room for two more flits". See the `router_top.v` header.

---

## 2. Functional verification (simulated)

The table below is the evidence: what each testbench proves and how. `bash final/scripts/run_regression.sh` runs all 18; the final run on the final RTL (1 Nov 2026) passed 18 of 18 with 0 errors (`results/regression/SUMMARY.txt`).

| What is proven | Testbench | How |
|---|---|---|
| FIFO: wraparound, full/empty, simultaneous r/w, clock enable | `tb_fifo_ce` | directed, 80 checks |
| XY routing for every position/destination | `tb_xy_route` | exhaustive, 258 checks |
| Wormhole lock survives a stalled tail; waiting head takes no lock | `tb_port_route` | 15 checks |
| Request matrix, monitor arithmetic, classifier | `tb_req_gen`, `tb_traffic_monitor`, `tb_ctrl_chain` | directed |
| Pipelined monitor = combinational monitor, delayed | `tb_monitor_pipe` | 31,996 checks |
| Occupancy scoring is correct at any FIFO depth | `tb_monitor_norm` | exhaustive, 45 checks at depth 8 (also run at depths 4 and 16) |
| Three arbiters, shared pointer, policy mux | `tb_arb_rr`, `tb_arb_adaptive`, `tb_arb_select` | directed |
| Rewritten arbiters decide **exactly** like the originals | `tb_arb_equiv` | 800,000 cycle-by-cycle comparisons |
| 5×5 crossbar, all 25 paths | `tb_crossbar` | 63 checks |
| Integrated router: parallel switching, contention, backpressure | `tb_router_top` | 20 checks |
| Multi-flit packets: no loss, order kept, no interleaving, waiting tails delivered | `tb_wormhole` | 27,776 checks, 2 builds, random 1–4-flit packets with output stalls |
| Two routers chained: no flit lost under backpressure | `tb_backpressure` | 3,571 of 3,571 delivered, both builds |
| Starvation override fires and serves a starved port | `tb_starvation` | starved port served at the 200-cycle limit (+3 cycles); baseline served it in 4 (see note below) |
| Board wrapper: on-chip traffic and checkers | `tb_basys3` | 6 switch settings, 28 checks |

**On the check total.** The 18 testbenches run 881,884 checks, but 800,000 of them (91%) come from the arbiter equivalence test alone. The count is not a measure of coverage. The table above is.

**On `tb_starvation`.** The test forces `TH_HIGH = 255` so that the score can never select HIGH. That is deliberate: it is the only way to create the situation the override exists for (the occupancy policy starving a nearly empty port). The same adversarial pattern was also run with the **default** thresholds (measured 31 Oct):
- The flooded router was in HIGH for all 17 cycles the starved port waited.
- The age policy served the port after 16 cycles.
- Its wait counter peaked at 14, and the override never fired.

So in the default configuration the score itself moves the router into the age policy long before 200 cycles. The override is a **backstop** the default configuration did not need here, and the guarantee does not depend on non-default parameters: it holds whenever the score fails to select HIGH.

Each of the four bugs found in the audit (B1–B4) has a test that **failed** on the old RTL and passes now. See `CHANGELOG.md` P2-2 … P2-5.

---

## 3. Area and timing (post-route, out-of-context, 10 ns constraint)

| Build | Slice LUTs | FFs | LUTRAM | Slices | WNS (ns) | **Fmax (MHz)** | Logic levels |
|---|---|---|---|---|---|---|---|
| adaptive, before Phase 2 (28 Oct report, W = 8) | 2634 | 330 | 120 | 748 | −14.791 | 40.3 | 28 |
| **adaptive (final, W = 2)** | **2164** | 394 | 120 | 706 | −0.807 | **92.5** | 10 |
| adaptive, W = 2, clock enable off | 2164 | 395 | 120 | 719 | −0.563 | 94.7 | 9 |
| **baseline (final)** | **1188** | 385 | 120 | 337 | +0.325 | **103.4** | 7 |
| baseline, clock enable off | 1190 | 385 | 120 | 330 | +0.334 | 103.5 | 8 |

**Fmax** is 1000 / (10 − WNS). **Sources:** `reports/<build>/summary.txt` and `post_route_timing.txt`.

- **All three final builds were rebuilt on 9 Nov from the final RTL** (adaptive, baseline, Basys-3 board). Their area, timing and power are identical to the earlier builds, so the numbers in this document stand. The clock-enable-off builds and the placement sweep in §3 and §4 were not rebuilt; they predate the 1 Nov depth-parameter edit, which did not change the depth-8 results of the builds that were re-run. W cannot affect the baseline: the age arbiter is unused when `FORCE_RR=1`, and all 380 baseline sweep results are identical seed for seed at W = 8 and W = 2.
- **Placement variation, measured** (`results/place_sweep.md`, `scripts/vivado_place_sweep.tcl`):
  - Each final netlist was synthesised **once** and placed with four `place_design` directives (Vivado 2018.2 has no placer seed).
  - Everything else was identical, so the spread below is placement alone:

  | Build (one netlist) | Fmax, 4 placements (MHz) | Mean |
  |---|---|---|
  | adaptive, W = 2 | 92.5 · 93.2 · 95.1 · 96.9 | **94.4** |
  | adaptive, W = 2, clock enable off | 94.7 · 95.4 · 96.2 · 96.1 | 95.6 |
  | baseline | 103.4 · 102.4 · 104.1 · 102.6 | **103.1** |
  | baseline, clock enable off | 103.5 · 102.0 · 102.2 · 104.0 | 102.9 |

- **The adaptive router does not reach 100 MHz in any placement.** The best is 96.9 MHz. Placement alone moves its Fmax by about 4 MHz, so quote **92.5–96.9 MHz (mean 94.4)**.
- **The earlier W = 8 builds** reached 94.7 and 98.3 MHz. Most of that spread is explained by placement. With 4 placements per build, a small effect of the weight change cannot be excluded.
- **Cost of adaptivity:**
  - +976 LUTs (+82%) and +9 FFs (Default-directive builds);
  - **−8.7 MHz mean Fmax (−8.4%)**, with a range of 5.5–11.6 MHz depending on which placements are compared.
- **Before Phase 2 the adaptive router reached 40.3 MHz** (bugs B4/P2-8, CHANGELOG).

---

## 4. Power (estimated, SAIF-annotated, 50 MHz)

**Method.**
- Each post-route netlist is simulated in xsim under `tb/tb_power.v`, with identical stimulus for all builds:
  - 2000 idle cycles;
  - 4000 cycles of uniform traffic at 20% load;
  - 4000 cycles of hotspot traffic at 15% load;
  - 2000 idle cycles.
- 6988 flits are generated and 6988 delivered in every build.
- The recorded activity is read back by `report_power` at 50 MHz, the board's router clock.
- 97–98% of nets were annotated, and Vivado reports confidence **High**.
- Zero-delay simulation does not model glitches, so dynamic logic power is a lower bound.

| Build | Clocks (mW) | Logic (mW) | Signals (mW) | **Dynamic (mW)** | Static (mW) | Total (mW) | Dynamic energy / flit (pJ) |
|---|---|---|---|---|---|---|---|
| baseline, clock enable on | 3.349 | 1.279 | 1.165 | **5.793** | 68.413 | 74.206 | 199 |
| baseline, clock enable off | 3.946 | 1.363 | 1.273 | **6.582** | 68.415 | 74.997 | 226 |
| adaptive (W = 2), clock enable on | 3.446 | 2.193 | 2.786 | **8.424** | 68.419 | 76.843 | 289 |
| adaptive (W = 2), clock enable off | 4.056 | 2.283 | 2.751 | **9.091** | 68.420 | 77.511 | 312 |

**Energy per flit** is dynamic power divided by the delivered flit rate: 6988 flits in 12,005 cycles at 20 ns, which is 29.1 Mflit/s. **Sources:** `reports/<build>/power/power_saif_mW.txt`.

**What this shows:**
- **Clock enable reduces dynamic power by an estimated 0.79 mW (−12.0%) in the baseline and 0.67 mW (−7.3%) in the adaptive router.** The table above shows the Default-directive builds. In both, most of the saving is clock power (about −0.6 mW).
- **Measured uncertainty** (`results/place_sweep.md`). The saving was recomputed for each of the four placement directives, CE on vs CE off, with the same directive on both sides of each comparison:
  - **baseline: 0.73–0.80 mW (11.2–12.1%)**, mean 0.77 mW;
  - **adaptive: 0.59–0.78 mW (6.5–8.6%)**, mean 0.67 mW.

  The saving is present in every placement and its sign never changes, so it is not placement noise.
- **Superseded figure:** the W = 8 adaptive pair (0.36 mW) differed in RTL as well as placement, and is not used.
- **Against total on-chip power the saving is about 1%**, because static power (68.4 mW) dominates a design this small.
- **The adaptive logic costs about +2.5 mW dynamic (+44%; means over 4 placements: 8.34 vs 5.79 mW)** and about 87 pJ more per flit (286 vs 199 pJ).
- **Placement barely moves power:** the dynamic-power spread across placements is ≤0.32 mW (adaptive) and ≤0.07 mW (baseline).
- **Not done:** power measured on the board.

---

## 5. Performance: adaptive vs round-robin (simulated)

**Method** (`tb/tb_perf.v`, `scripts/run_perf_sweep.sh`, `scripts/analyze_perf.py`):
- **Setup:** one router at (1,1) with closed-loop sources (nothing is dropped). Latency is measured from flit generation, so it includes source queueing.
- **Run length:** 10,000-cycle window after a 1,000-cycle warm-up.
- **Seeds and pairing:** **10 seeds per configuration**. Both routers see identical traffic for a given seed, so differences are paired by seed.
- **Statistics:** the 95% confidence interval comes from the t-distribution. "n.s." means the interval includes zero.
- **Scale:** **580 runs at the final settings, all valid** (scoreboard: no loss, no reordering, no protocol error).
- **Full tables:** `results/perf/summary.md`; plots are in `results/perf/plots/`.

**Saturation points** (offered load per input):
- uniform traffic: about 40% (single flits);
- hotspot traffic (70% of flits to one node): about 23%.

Beyond saturation, queues grow without bound and the latency figures only reflect run length.

### 5.1 Throughput
**No difference.** Below saturation both routers deliver everything offered. At and beyond saturation the differences are at most 0.03% and not significant at the final settings. A single router's output links cap throughput; arbitration only decides *who* uses them.

### 5.2 Latency: the adaptive router is better near saturation, and never significantly worse
These are the statistically significant results from 10 seeds (negative means adaptive is lower):

| Traffic | Load | Packet | Average latency | 99th percentile | Maximum |
|---|---|---|---|---|---|
| uniform | 30% | 1 flit | **−1.6%** | **−14.6%** | n.s. |
| uniform | 40% | 1 flit | **−4.9%** | n.s. | **−8.3%** |
| uniform | 30% | 4 flit | **−1.0%** | **−11.1%** | **−16.1%** |
| uniform | 40% | 4 flit | **−2.8%** | **−17.2%** | **−14.9%** |
| uniform | 50% | 4 flit | **−6.6%** | **−11.9%** | n.s. |
| hotspot | 20% | 1 flit | **−0.8%** | **−14.7%** | **−12.3%** |
| hotspot | 20% | 4 flit | **−0.5%** | **−13.9%** | **−15.1%** |
| hotspot | 25% | 4 flit | **−0.9%** | **−8.5%** | **−9.9%** |
| uniform + 25% output stalls | 20% | 1 flit | **−1.8%** | **−9.7%** | **−13.6%** |
| uniform + 25% output stalls | 20% | 4 flit | **−1.0%** | **−7.7%** | **−15.8%** |

- **No configuration in the main, stall or default-threshold grid has a significant result in the baseline's favour.**
  - At W = 8 there was one: hotspot, 15% load, single flits, maximum latency +12.6%.
  - At W = 2 the same case is +7.0%, not significant.
- **At light load there is no difference.** Below about 15–20% load the classifier is in LOW (round-robin) 89.7–99.9% of the time.
- **Fairness (Jain's index over the five inputs) has per-configuration means of 0.995–1.000 for both routers (individual runs 0.984–1.000), with no meaningful difference.** With equal offered load per input, round-robin is already fair in throughput share. The adaptive benefit appears in *latency*, especially tail latency.
- **The starvation override never fired** in any of the 965 recorded sweep runs (W = 8 and W = 2): no input's wait counter ever reached 200, including at saturation. It is demonstrated by `tb_starvation`. With default thresholds the score alone selects the age policy first (§2 note), so the override acts as a backstop.

**Classifier use.** All three classes are used, depending on load:
- uniform 30% load: 80% LOW, 20% MEDIUM;
- uniform 40% load, 4-flit packets: 51% LOW, 40% MEDIUM, 10% HIGH;
- hotspot at 25–40% load (saturated): 100% HIGH.

### 5.3 Comparison with the earlier claims
- **Antigravity's "hotspot fairness +12%"** was not reproduced. It came from a single seed of a per-output metric. With Jain's index over inputs and 10 seeds there is no fairness difference.
- **Claude's "slightly worse under uniform traffic"** was not reproduced on the final RTL and method. Uniform latency is significantly *better* near saturation. The earlier comparison used open-loop sources that dropped flits, excluded source queueing, and ran on RTL with bugs B1–B3.

### 5.4 Why W = 2 (occupancy weight sweep, 10 seeds, 1-flit packets)

Maximum latency difference vs baseline:

| W | uniform 30% | hotspot 15% | hotspot 20% |
|---|---|---|---|
| 0 | **−11.6%** | +7.0% n.s. | **−9.9%** |
| 1 | **−12.1%** | +7.0% n.s. | **−17.0%** |
| **2 (chosen)** | −7.7% n.s. | +7.0% n.s. | **−12.3%** |
| 4 | −6.3% n.s. | +7.0% n.s. | −7.0% n.s. |
| 8 (old default) | −3.9% n.s. | **+12.6% (worse)** | +2.3% n.s. |

- W = 1 and W = 2 are statistically indistinguishable.
- **W = 2 was chosen over W = 1 because it keeps occupancy meaningful** (up to 16 vs 8 against age) while removing the W = 8 penalty.
- Average latency barely depends on W.
- At W = 0 the policy becomes pure oldest-first, and throughput at saturation is marginally lower (−0.02%, significant).

### 5.5 Classifier thresholds (TH_LOW / TH_HIGH, W = 2)
- **Raising the thresholds keeps the router in LOW (round-robin) more often, and the benefit fades.** At uniform 30% load, 99th-percentile latency goes from −14.6% (64/128) to −9.1% (96/160), −5.5% (128/192) and 0% (160/224).
- **The default 64/128 gives the largest benefit** and has no significant penalty.
- **96/160 shows one** (hotspot 15% maximum latency +8.4%).
- **The default thresholds are supported by the data.**

### 5.6 FIFO depth 4 / 8 / 16

**Full tables:** `results/depth_sweep.md`. **Setup:** 360 runs, all valid, 10 seeds. W = 2 and thresholds 64/128 at every depth. Post-route builds and SAIF power at each depth.

| Depth | Router | Slice LUTs | FFs | LUTRAM | Fmax (MHz) | Dynamic power (mW) |
|---|---|---|---|---|---|---|
| 4 | adaptive | 2136 | 372 | 120 | 95.1 | 8.188 |
| **8** | **adaptive** | **2164** | **394** | **120** | **92.5** | **8.424** |
| 16 | adaptive | 2253 | 418 | 120 | 92.3 | 8.670 |
| 4 | baseline | 1151 | 370 | 120 | 101.5 | 5.586 |
| **8** | **baseline** | **1188** | **385** | **120** | **103.4** | **5.793** |
| 16 | baseline | 1186 | 400 | 120 | 106.0 | 5.727 |

**Hardware.**
- **Buffer memory costs the same at every depth: 120 LUTs of distributed RAM.** Artix-7's smallest LUTRAM primitive is 32 entries deep, so depths 4–16 all occupy the same memory. Only the pointers and counters grow: +46 FFs and about +120 LUTs from depth 4 to 16 (adaptive).
- **Dynamic power barely changes with depth.** Adaptive rises 6% from depth 4 to 16 (8.19 → 8.67 mW). Baseline stays within 0.21 mW with no steady trend (5.59 / 5.79 / 5.73).
- **Both Evaluation II claims are not supported by these numbers:**
  - "depth 16 roughly doubles buffer power";
  - "depth 4 makes occupancy almost binary" (occupancy is normalised to the depth, so depth 4 still has five levels).
- **Fmax across depths (one build per depth):**
  - Adaptive: 92.3–95.1 MHz, inside its measured placement spread (92.5–96.9 MHz, §3). Not attributed to depth.
  - Baseline: 101.5–106.0 MHz, slightly beyond its placement spread (102.4–104.1 MHz). A small depth effect cannot be excluded from one build per depth.

**Performance.**
- **Baseline latency and throughput are identical at all three depths.** In this single-router bench the sources have unbounded queues and the outputs never stall, so depth only changes *where* a flit waits, not *how long*.
- **This bench therefore cannot show the main purpose of buffer depth**, which is absorbing backpressure across a multi-router network. That needs a mesh simulation, which was not done.
- **The adaptive advantage holds at every depth.** Average and 99th-percentile latency are significantly lower in 7–9 of 12 configurations at each depth.
- **Exception at depth 16:** hotspot 15% load, single flits, maximum latency +14% (baseline better). The likely cause is that the age arbiter's occupancy term (W · occupancy) is not normalised to depth. At depth 16 it can reach 32, which reproduces the "occupancy outvotes age" effect that W = 8 caused at depth 8.
- **Depth 4 behaves like depth 8 here.**

**Choice.** Depth 8 is kept:
- Lower depths save almost nothing (the same LUTRAM).
- Depth 16 shows a worst-case penalty with the current weight.
- Depth's real benefit, in a mesh, was not measured.

---

## 6. Basys-3 board build (W = 2)

**Build.**
- `final/reports/board/basys3_top.bit`, built by `scripts/vivado_board.tcl`.
- Contents: both routers, on-chip LFSR traffic with per-router source queues, and on-chip order checkers.
- I/O: switches set the experiment; LEDs and the 7-segment display show the results.

**Implementation results.**

| Item | Value |
|---|---|
| Router clock | 50 MHz, from an MMCM |
| Timing | WNS +5.702 ns, WHS +0.024 ns; all constraints met |
| LUTs | 5044 (24%) |
| FFs | 1628 |
| IOBs | 38 of 106 |
| DRC | 0 violations |
| Vectorless power | 218 mW total (whole board design including the MMCM; default activity, indicative only) |

- **Verified in simulation** (`tb_basys3`).
- **Not yet run on a physical board.** Programming the board and checking the LEDs and display is the remaining step.

---

## 7. What is not done or not claimed

- **No board measurements.** Neither power nor function has been checked on hardware.
- **100 MHz not met** for the adaptive router: 92.5–96.9 MHz over four placements (post-route, out-of-context).
- **Single router only.** All performance results come from one router. No multi-router mesh was simulated, beyond the two-router backpressure test.
- **FIFO depth was swept only in a single router** (§5.6). Its effect on a multi-router mesh under backpressure was not measured.
- **Energy figures** are dynamic estimates per flit at 50 MHz from the power testbench's traffic mix, not a general characterisation.

---

## 8. How to reproduce

See `README.md`. Every number above comes from a script in `final/scripts/` and a file in `final/reports/` or `final/results/`.
