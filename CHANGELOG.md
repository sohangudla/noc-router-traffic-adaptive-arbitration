# B058 NoC Router: Phase 2 change log

This file records every change made to the single final source tree `final/`. Each entry gives the file, the original issue (with its audit ID from `audit_report/PROJECT_AUDIT_REPORT.md`), the change, the reason, the tests run and the result.

**Ground rules followed:**
- Nothing in `ANTIG/`, `B058_NoC_Router_FIXED/`, `fyp/` or the root `*.v` files was modified.
- A read-only snapshot of all four copies, with an MD5 manifest, is in `archive/phase1_snapshot_2026-10-30/`.

---

## P2-0: Consolidation

| | |
|---|---|
| **Files** | `final/rtl/*`, `final/tb/*`, `final/sim/*.py`, `final/scripts/*`, `final/docs/*` |
| **Original issue** | Four drifting RTL copies (audit §6). The Vivado project used a pre-pipeline copy. |
| **Change** | `final/` is seeded from `B058_NoC_Router_FIXED/noc_router/`, which has the most complete TBs. `tb_traffic.v` is taken from `ANTIG/tb/` (it has CSV logging). |
| **Reason** | One source of truth. The FIXED and ANTIG RTL were functionally identical. |
| **Tests** | `scripts/run_regression.sh` on the unchanged copy |
| **Result** | 11/11 PASS, 595 checks (`results/regression_baseline_before_fixes/`) |

**Note discovered while doing this.** The project root contains a stale `params.vh` (W_CONT=4, TH_LOW=30, duplicate `DIR_W`). Icarus resolved `` `include "params.vh" `` to it whenever it was run from the project root, so every testbench failed to compile. The regression script now compiles from inside `final/rtl/`, so the include can only resolve to `final/rtl/params.vh`. **Anyone running simulations from the project root with the old scripts may have been compiling against the wrong parameters.**

---

## P2-1: Tunable parameters overridable from the command line

| | |
|---|---|
| **File** | `final/rtl/params.vh` |
| **Original issue** | Thresholds and the occupancy weight could only be changed by editing the shared header, which risks drift (the ANTIG copy had guards; FIXED did not). |
| **Change** | Added `` `ifndef `` guards around `TH_LOW`, `TH_HIGH`, `WAIT_PANIC` and `ARB_AGE_W_OCC`. `ARB_PRI_W` raised from 9 to 10. |
| **Reason** | Sweeps and tests set these with `-D` and do not touch the file. The width change gives headroom for weights up to 96 (255 + 8·W). Default values are unchanged. |
| **Tests** | full regression |
| **Result** | PASS (see P2-6) |

---

## P2-2: Wormhole lock released too early (audit B1)

| | |
|---|---|
| **Files** | `final/rtl/port_route.v` (new input `flit_taken`; lock update gated by it); `final/rtl/router_top.v` (`flit_taken = grant_any[g]`) |
| **Original issue** | The lock was taken and released when a flit was *visible* at the buffer head. A tail that lost arbitration released the lock while still waiting, then had `dir_valid=0` and `proto_err=1`, never requested again, and blocked its input port permanently. |
| **Change** | The lock changes only when the flit is dequeued (`flit_valid & flit_taken`). |
| **Reason** | The route belongs to the packet until its tail has actually left. |
| **Testbench updates** | `tb_port_route.v`: new stalled-tail and waiting-head checks (8 → 15 checks). `tb_ctrl_chain.v`: `flit_taken` tied to 0, since that chain has no arbiter and nothing leaves. |
| **New test** | `tb_wormhole.v`: directed three-way contention plus 3000 cycles of random multi-flit traffic with output stalls, both builds. |
| **Result** | Before the fix: 10/12 flits delivered in the directed case, with `proto_err` held. After the fix: 12/12 and 3853/3853 delivered in both builds. |

---

## P2-3: Packets interleaved on an output (audit B2)

| | |
|---|---|
| **File** | `final/rtl/router_top.v` |
| **Original issue** | Arbitration is per flit, with no packet-level ownership of an output. Two multi-flit packets bound for the same output alternated flits, which corrupts the packet at the next router. |
| **Change** | Added per-output reservation registers `resv[k]` and `owner[k]` (5 + 15 FFs). A granted HEAD reserves its output for its input. A granted TAIL releases it. While an output is reserved, only the owner's request for it passes the mask. SINGLE flits never reserve. |
| **Reason** | Standard wormhole switch allocation: an output is held from head to tail. Routing and arbitration policies are unchanged. |
| **Tests** | `tb_wormhole.v` contiguity check (no foreign flit on an output between a packet's head and tail) |
| **Result** | Before: interleaving errors from the first contended packet. After: 0 errors, 27,776 checks. |

---

## P2-4: Flits lost between routers (audit B3): ready-latency-1 contract

| | |
|---|---|
| **Files** | `final/rtl/router_top.v` (`in_ready`); `final/tb/tb_router_top.v` |
| **Original issue** | A flit is granted in one cycle and leaves in the next, so `out_ready` is sampled one cycle early. `in_ready` was "not full", so two flits could chase the last free slot. The FIFO silently refused the second (`wr_en & ~full`). Two chained routers lost 98 of 221 flits. |
| **Change** | `in_ready[i] = (count <= FIFO_DEPTH-2)`, i.e. room for two more. The port contract is now documented in the `router_top.v` header: *a sender may present a flit in cycle t+1 if ready was high in cycle t*. |
| **Reason** | This is the minimal correct fix for a registered output stage. The alternative, a 2-entry skid buffer per output, costs about 320 FFs and one extra cycle of latency on every flit. |
| **Side effect** | A source that samples ready in the same cycle fills a buffer to 7 entries, not 8. Router-to-router links still use all 8. |
| **Testbench update** | `tb_router_top.v` §5 previously kept `in_valid` high while `in_ready` was low, which violates any handshake. The source now offers only while ready, and the checks expect DEPTH-1 held flits (19 → 20 checks). |
| **New test** | `tb_backpressure.v`: R1 → R2 chain wired exactly as in a mesh, sink ready 25% of cycles, packets of 1–3 flits, both builds. |
| **Result** | Before: flits arrived at a full buffer (dropped). After: 3571/3571 delivered in both builds, order preserved, 0 errors. |

---

## P2-5: Critical path through the age arbiter (audit B4)

| | |
|---|---|
| **Files** | `final/rtl/arb_rr.v`, `final/rtl/arb_occ.v`, `final/rtl/arb_age.v` |
| **Original issue** | Each arbiter scanned the five ports serially from the pointer, keeping a running best. In `arb_age` that put four chained 10-bit compare-and-select stages **after** the request decode, giving the 34-level path FIFO peek → route → request → `arb_age` → grant → `wait_cnt`. The `class_q` pipeline register added on 28 Oct removed the classifier from the path but left this chain, so WNS did not change. |
| **Change** | Each arbiter is rewritten in pairwise-priority form. `beats[i][k]` ("i wins over k") is computed only from registered state (pointer, wait counters, occupancy), in parallel with routing. The grant is `req[i] & AND_k(~req[k] \| beats[i][k])`, two logic levels after the requests. Port lists and pointer behaviour are unchanged. `class_q` is kept: it is what lets the policy mux sit off the request path too. |
| **Reason** | Same decision, shorter path. The policy, its tie-break (rotation order from the shared pointer) and the arbiter interfaces are all unchanged. |
| **Proof of equivalence** | The original modules are kept verbatim as `tb/ref/*_ref.v`. The new `tb_arb_equiv.v` drives old and new with identical tie-heavy random inputs for 200,000 cycles and compares grants and pointers for `arb_select` and each arbiter standalone. |
| **Result** | 800,000 checks, 0 mismatches. Timing: see P2-7. |

---

## P2-6: Regression after P2-1 … P2-5

| | |
|---|---|
| **Command** | `bash final/scripts/run_regression.sh` |
| **Result** | **15/15 PASS, 849,815 checks.** Logs and an RTL MD5 list are in `final/results/regression/`. |

| Testbench | Checks | Testbench | Checks |
|---|---|---|---|
| tb_fifo_ce | 80 | tb_xy_route | 258 |
| tb_port_route | 15 | tb_req_gen | 21 |
| tb_traffic_monitor | 23 | tb_arb_rr | 65 |
| tb_arb_adaptive | 19 | tb_arb_select | 26 |
| **tb_arb_equiv (new)** | 800,000 | tb_crossbar | 63 |
| tb_ctrl_chain | 13 | tb_router_top | 20 |
| **tb_wormhole (new)** | 27,776 | **tb_backpressure (new)** | 21,430 |
| **tb_starvation (new)** | 6 | | |

`tb_starvation` compiles with `TH_HIGH=255` so the score can never select HIGH. Three flooding inputs then starve Local under the occupancy policy until the override fires: Local waited 203 cycles against `WAIT_PANIC` = 200, and the baseline served it in 4. This is the first time the starvation guarantee has been exercised in the integrated router.

---

## P2-7: Measurement bench and sweeps

| | |
|---|---|
| **Files (new)** | `final/tb/tb_perf.v`, `final/scripts/run_perf_sweep.sh` |
| **Original issue** | Audit B8. Open-loop sources dropped refused flits. Fairness was max/min of per-**output** counts. Single flits only, one load, `out_ready` tied to 1. |
| **Change** | Closed-loop unbounded source queues, with latency measured from generation. Jain's fairness index over the five inputs. Loads, packet length and output stalls are set by plusarg. A scoreboard runs on every run, and a run is reported only if it is `RUN VALID`. |

**Sweep results** (final RTL, 580 runs, all `RUN VALID`, 10 seeds per configuration; full tables in `results/perf/summary.md`, summary in `FINAL_RESULTS.md` §5):

- **Throughput:** no difference between adaptive and baseline.
- **Latency:** near saturation the adaptive router has significantly lower latency.
  - Average latency: up to −7.9%.
  - 99th percentile: −10 to −16%.
  - Maximum: −13 to −17% in several configurations.
- **One exception:** hotspot at 15% load, single flits, where maximum latency is +12.6% (worse).
- **Fairness:** Jain's index is about 0.999 for both routers, with no difference.
- **Starvation override:** never fired in any sweep run.
- **Occupancy weight:** `AGE_W_OCC` = 1–2 gives the best worst-case latency and 8 (the default) the worst. The default has **not** been changed; that is pending a decision by the team.

---

## P2-11: Power estimate (SAIF)

| | |
|---|---|
| **Files (new)** | `final/tb/tb_power.v`, `final/scripts/power_flow.sh`, `final/scripts/power_vivado.tcl` |
| **Original issue** | Audit §12: no power analysis of any kind existed. |
| **Method** | For four builds (adaptive/baseline × `USE_CE` 1/0): write the post-route functional netlist, then simulate it in xsim under identical stimulus (idle, uniform, hotspot, idle; 6988 of 6988 flits delivered in each build). Record a SAIF and run `report_power` at 50 MHz. 97–98% of nets were annotated; confidence High. Reported in mW (`set_units -power mW`), because the default W report rounds to 1 mW. |
| **Result** | Dynamic power: baseline 5.793 mW with clock enable vs 6.582 mW without (−12.0%); adaptive 8.402 mW vs 8.757 mW (−4.1%). Static power is 68.4 mW in all builds, so the saving is about 1% of total on-chip power. The adaptive logic costs +2.6 mW dynamic. Energy per flit (dynamic): 199 / 226 / 289 / 301 pJ. |
| **Limits** | These are model estimates, not board measurements. Zero-delay activity means no glitch power. *(Corrected by P2-13: the placement-only spread of the saving is 0.59–0.78 mW adaptive and 0.73–0.80 mW baseline; the saving is real in every placement.)* |
| **Script fixes during the run** | The folder path contains spaces, so scripts are now passed to Vivado by relative path. Single-file Tcl commands take a plain path, not `[list ...]`. Failures are now printed instead of silently stopping the script (`|| true` on tool calls). |

---

## P2-8: Monitor score pipelined (second timing step)

| | |
|---|---|
| **Files** | `final/rtl/traffic_monitor.v` (new parameter `SCORE_PIPE`, default 0); `final/rtl/router_top.v` (instantiates it with `SCORE_PIPE=1`; corrected comments on `class_q`) |
| **Original issue** | After P2-5 the adaptive build reached 49.5 MHz post-route. The worst path became FIFO peek → route → request → contention → score → classifier → `class_q` (24 levels). |
| **Change** | With `SCORE_PIPE=1`, contention is registered and the score is computed only from registered values (occupancy, wait counters, registered contention), then registered again. The class reaching the arbiters is therefore based on traffic about 3 cycles old. Wait counters and the starvation flag are **not** delayed. |
| **Reason** | Separates the slow congestion estimate from the per-cycle grant decision. `SCORE_PIPE=0` keeps the original behaviour, so `tb_traffic_monitor` still checks it unchanged. |
| **New test** | `tb_monitor_pipe.v`. Combinational and pipelined monitors are driven side by side. Wait counters and starvation flags must match every cycle. The pipelined score must equal the combinational score of the previous cycle whenever the requests were stable over the two prior cycles. |
| **Result** | 31,996 checks (11,996 exact score comparisons), 0 errors. Full regression unchanged: all pass. |
| **Behaviour** | The class lag changes cycle-level decisions slightly. Its effect is measured by `tb_perf` on the final RTL, not assumed to be zero. |

**Timing, post-route, out-of-context, `xc7a35tcpg236-1`, 10 ns constraint** (`final/reports/<label>/summary.txt`):

| Build | Slice LUTs | FFs | LUTRAM | WNS (ns) | Fmax (MHz) | Logic levels |
|---|---|---|---|---|---|---|
| adaptive, audit RTL (28 Oct report) | 2634 | 330 | 120 | −14.791 | 40.3 | 28 |
| adaptive after P2-5 only | 2195 | 345 | 120 | −10.217 | 49.5 | 24 |
| adaptive after P2-8 (W = 8; superseded by P2-12) | 2172 | 395 | 120 | −0.559 | 94.7 | 9 |
| baseline after P2-8 (unchanged by P2-12) | 1188 | 385 | 120 | +0.325 | 103.4 | 7 |

The adaptive router does **not** reach 100 MHz: it misses by 0.56 ns. Route delay is 8.0 ns of the 10.6 ns worst path, partly because out-of-context placement spreads a small design. The intermediate reports are kept in `results/superseded/reports_intermediate/`.

---

## P2-9: Basys-3 board build

| | |
|---|---|
| **Files (new)** | `final/rtl/board/basys3_top.v`, `final/rtl/board/basys3.xdc`, `final/scripts/vivado_board.tcl`, `final/tb/tb_basys3.v`, `final/tb/sim_stubs/xilinx_clk_stubs.v` |
| **Original issue** | Audit B9. There was no XDC and no wrapper, and the router alone needs 382 pins (the package has 106). |
| **Change** | A wrapper puts the adaptive and baseline routers side by side with on-chip traffic: five LFSR generators feed separate 16-entry source queues per router, so both get identical traffic and each drains at its own pace. Packets are admitted whole and numbered as they enter a queue. Sinks check per-source order on chip. The router clock is 50 MHz from an MMCM. Switches set the load, pattern, packet size and stalls; LEDs and the 7-segment display show class, override, errors, overflow and throughput. |
| **Verification** | `tb_basys3.v` (Xilinx clock primitives stubbed for Icarus): 6 switch settings, 28 checks, PASS. Below saturation, both routers deliver everything with no loss and no overflow. When overloaded, the source-overflow LEDs latch and the routers still lose nothing. |
| **Build result** | `reports/board/basys3_top.bit` (`vivado_board.tcl`). 50 MHz router clock: WNS +5.959 ns, WHS +0.035 ns, all constraints met. 5045 LUTs (24%), 1628 FFs, 480 LUTRAM, 38 of 106 IOBs, 1 MMCM. DRC: 0 violations. |
| **Not verified** | The bitstream has **not** been run on a physical board in this session. |

---

## P2-10: Waveform figures

| | |
|---|---|
| **Files** | `` `ifdef WAVES `` dump blocks added to `tb_fifo_ce`, `tb_wormhole`, `tb_starvation` and `tb_backpressure` (no effect in normal runs). New `scripts/plot_vcd.py` and `scripts/make_waves.py`. |
| **Output** | `results/waves/fig_fifo_wraparound.png`, `fig_fifo_simultaneous.png`, `fig_wormhole.png`, `fig_starvation.png`, `fig_backpressure.png`. Each window is located from the simulation data, not hard-coded. All four testbenches still PASS with dumping enabled. |

---

## Testbench mistakes found and corrected during Phase 2 (none affected the RTL)

- In `tb_wormhole`/`tb_backpressure`, always-blocks shared loop variables, which under Icarus corrupted the counting. Each block now has its own variables.
- `tb_power`: a 32-bit `$random` inside a concatenation pushed out the flit-type bits, so every flit looked like a HEAD. The router correctly held each output waiting for a tail. Fixed with explicit widths: 6988 of 6988 delivered.
- `tb_perf` printed the RNG state instead of the seed. It now keeps the original seed.
- The first board-wrapper version dropped single flits mid-packet on source overflow, which the on-chip checkers then flagged. The fix was whole-packet admission plus sequence numbers assigned at queue entry.
- A partial sweep (56 rows) run on the intermediate RTL (before P2-8) is kept, clearly labelled, in `results/superseded/`. It is not used for any result.

---

## P2-12: Occupancy weight changed from 8 to 2 (team decision, 31 Oct)

| | |
|---|---|
| **File** | `final/rtl/params.vh` (`ARB_AGE_W_OCC` 8 → 2, with the evidence in the comment); `scripts/run_perf_sweep.sh` (main/stall/threshold sweeps now use the `params.vh` default instead of a hard-coded 8; threshold builds are tagged with W) |
| **Original issue** | The 10-seed weight sweep (`results/perf/weights.csv`) found W = 8 gave the worst maximum latency. It was the only setting significantly worse than round-robin (hotspot 15%: +12.6%). W = 1–2 was best. |
| **Change** | Default W = 2. No other RTL change. |
| **Archived, not deleted** | All W = 8 results: `results/perf/archive_w8/` (main/stall/threshold CSVs, summary, plots, and the previous `FINAL_RESULTS.md` as `FINAL_RESULTS_w8.md`) and `reports/archive_w8/` (adaptive implementation, power and the board build). The weight sweep stays in place, since each of its runs sets W explicitly. |
| **Not affected (inferred, not re-run)** | The baseline builds (`FORCE_RR=1`). The class is fixed at LOW there, so the age arbiter's output is unused and synthesis removes it; W cannot reach the baseline netlist. Its W = 8 reports are reused. The baseline numbers in every W = 2 sweep confirm this in simulation: they match the archived W = 8 runs seed for seed. |
| **Tests** | Full regression: 17 of 17 PASS, 881,839 checks. Main, threshold and stall sweeps re-run at W = 2 (380 runs, all valid). Adaptive implementation, power and bitstream rebuilt. |
| **Result** | No configuration in the main, stall or default-threshold grid is now significantly worse than round-robin. The W = 8 penalty case (hotspot 15%, max latency +12.6%) is +7.0% and not significant at W = 2. Latency benefits near saturation are similar to W = 8 (99th percentile −8 to −17%; maximum −8 to −16% where significant). |
| **Area / timing** | Adaptive: 2164 LUTs, 394 FFs, 92.5 MHz post-route; clock enable off: 94.7 MHz. *(Corrected by P2-13: that 92.5–98.3 MHz spread mixed RTL and placement changes. The same-netlist placement spread is 92.5–96.9 MHz.)* |
| **Power** | Adaptive dynamic power 8.424 mW (clock enable on) vs 9.091 mW (off), i.e. −7.3%. Energy per flit 289 / 312 pJ. Board build: WNS +5.702 ns, DRC 0. Full tables in `FINAL_RESULTS.md`. |

---

## P2-13: Placement-only variation measured (review by Claude Chat, 1 Nov)

| | |
|---|---|
| **Original issue** | P2-11 and P2-12 attributed spreads to "place-and-route variation" using builds that also differed in RTL (W, `USE_CE`). That attribution was not supported by the data. |
| **Files (new)** | `scripts/vivado_place_sweep.tcl` (one synthesis per build, four `place_design` directives, resumable); `scripts/summarize_place_sweep.py`; output in `reports/ps_<build>_<directive>/` and `results/place_sweep.md`. `power_flow.sh` made resumable. |
| **Method** | Builds: adaptive (W = 2) and baseline, each with clock enable on and off. Directives: Default, Explore, ExtraNetDelay_high, AltSpreadLogic_high. That gives 16 implementations, each with a SAIF power estimate (97–98% of nets annotated; 6988 of 6988 flits delivered in every power simulation). |
| **Timing result** | Adaptive Fmax 92.5–96.9 MHz (mean 94.4); baseline 102.4–104.1 MHz (mean 103.1). The adaptive router misses 100 MHz in every placement. Mean cost: 8.7 MHz (the earlier "about 11 MHz" compared the worst adaptive placement with the best baseline one). |
| **Power result** | Clock-enable saving with the same directive on both sides: baseline 0.73–0.80 mW (11.2–12.1%), adaptive 0.59–0.78 mW (6.5–8.6%). Adaptive vs baseline dynamic power: +2.5 mW (+44%) on means. |

## P2-14: Documentation corrections (same review)

- **CHANGELOG P2-8:** rows labelled "final" relabelled as dated, superseded entries.
- **FINAL_RESULTS:**
  - added a **Verdict** section;
  - §3 and §4 rewritten from the placement data;
  - §2 now leads with the proof table and states that 91% of the check total is the arbiter equivalence test;
  - `tb_starvation`'s forced threshold is explained, with the default-threshold behaviour **measured**: under the same adversary the router stays in HIGH, serves the port in 16 cycles, and the override never fires.
- **Starvation claim verified:** the override never fired in all 965 recorded sweep runs (W = 8 and W = 2).

---

## P2-15: FIFO depth sweep (4 / 8 / 16)

| | |
|---|---|
| **RTL fix** | `rtl/traffic_monitor.v`: the occupancy normalisation was hard-coded for depth 8 (`{c[2:0], 5'b0}`, full at `c > 7`). At depth 16 a half-full buffer scored as full; at depth 4 a full buffer never did. It is now `count << (8 − PTR_W)`, clamped to 255 at `count == DEPTH`. The result is bit-identical at depth 8, confirmed by the full regression: 18 of 18, with the same check counts as before plus the new test. |
| **params.vh** | `FIFO_DEPTH`, `PTR_W` and `CNT_W` are now overridable with `ifndef` (set all three together). |
| **Testbenches** | `tb_fifo_ce` offset-wrap test scaled to depth (still 5/3/5 at depth 8). `tb_ctrl_chain` fills to `FIFO_DEPTH`. `tb_router_top` offers `FIFO_DEPTH + 2` flits. `tb_power` leaves the depth-dependent debug output unconnected. `tb_traffic_monitor`, `tb_arb_adaptive` and `tb_arb_select` are marked depth-8 unit tests (their hand-written inputs assume 4-bit counts). **New:** `tb_monitor_norm`, an exhaustive normalisation check at any depth. |
| **Scripts** | `run_regression.sh` accepts `REG_DEFINES` / `REG_TAG`. `run_perf_sweep.sh depth` added; the CSV gains a `depth` column (older files are read as depth 8). `vivado_impl.tcl` accepts `NAME:value` macro overrides, because `cmd` splits batch arguments at `=`. New `analyze_depth.py`. |
| **Verification** | Depth 8: 18 of 18 PASS. Depth 4: 15 of 15. Depth 16: 15 of 15. This covers all depth-generic tests, including wormhole, backpressure, starvation and the board wrapper. |
| **Results** | `results/depth_sweep.md` (360 runs, all valid) and `FINAL_RESULTS.md` §5.6. LUTRAM is identical at every depth (120). Adaptive dynamic power is +6% from depth 4 to 16; baseline power shows no steady trend. Baseline performance does not depend on depth in the single-router bench. The adaptive advantage holds at every depth, with one maximum-latency penalty at depth 16. Depth 8 kept. |

---

## P2-16: Final builds rebuilt from the final RTL (9 Nov)

| | |
|---|---|
| **Original issue** | The adaptive, baseline and board Vivado builds (30–31 Oct) predated the 1 Nov depth-parameter edit in `params.vh` and `traffic_monitor.v`. |
| **Change** | Rebuilt all three, with SAIF power for the two router builds. `reports/adaptive`, `reports/baseline` and `reports/board` now hold the new builds; the earlier ones are in `reports/archive_pre_1nov/`. `scripts/vivado_board.tcl` gained an optional output-folder argument. No RTL change. |
| **Result** | Identical to the earlier builds. Adaptive: 2164 LUTs, 394 FFs, WNS −0.807 ns (92.5 MHz), dynamic 8.424 mW. Baseline: 1188 LUTs, 385 FFs, WNS +0.325 ns (103.4 MHz), dynamic 5.793 mW. Board: 5044 LUTs, 1628 FFs, 38 IOBs, WNS +5.702 ns, WHS +0.024 ns, DRC 0 violations. |
| **Not rebuilt** | The clock-enable-off builds and the placement sweep (`reports/ps_*`). |
| **Not verified** | The new bitstream has not been run on a physical board. |

---

## P2-17: Adaptive checkpoint clock restored after an accidental save (10 Nov)

| | |
|---|---|
| **What happened** | While taking the manual power screenshots, the GUI saved `reports/adaptive/post_route.dcp` at 11:11 on 10 Nov (`write_checkpoint -force`, seen in the Vivado console). The saved file carried the 20 ns power-analysis clock instead of the build's 10 ns clock. Netlist, placement and routing were not changed, because no implementation command ran. |
| **Change** | Reopened the checkpoint, cleared the user switching activity, re-created `create_clock -name clk -period 10.000 [get_ports clk]` (the same command as `vivado_impl.tcl`) and wrote it back. The 20 ns copy is kept outside the project as a scratch backup. No RTL change and no report text file changed. |
| **Verification** | The repaired checkpoint reproduces the untouched official reports exactly: WNS −0.807 ns, TNS −75.936 ns, 241 failing endpoints, WHS +0.103 ns, 2164 LUTs, 394 FFs, 120 LUTRAM. SAIF power on it is unchanged: 4199 of 4279 nets matched, dynamic 8.424 mW, static 68.419 mW, confidence High. |
| **Note** | The file is not byte-identical to the 9 Nov file, because a checkpoint written again is never byte-identical, but its design and constraints are the same. `reports/baseline/post_route.dcp` was not saved over (still dated 9 Nov). |
