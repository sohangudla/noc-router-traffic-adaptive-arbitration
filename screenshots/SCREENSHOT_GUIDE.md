# Screenshot checklist (Vivado + board)

The result **graphs** are already made: see `final/figures/` (`FIGURES.md` has a caption for each).
This folder is for the **tool screenshots** evaluators ask for. Each `.bat` file opens one view already set up: double-click it, wait for Vivado, then capture.

- **Capture:** `Win + Shift + S`.
- **Save:** into `final/screenshots/captures/`, using the file names given below.
- **Before each capture:** maximise the window, and hide the Tcl console if it covers the view (View → Tcl Console).

Tested on 7 Nov:
- All three waveform launchers compile and run in Vivado's simulator, and their tests pass there.
- The view script opens the adaptive and board builds without errors.

---

## A. Implementation views: `1a_open_adaptive.bat` (repeat with `1b_open_baseline.bat`)

Vivado opens the routed adaptive router. The report tabs are at the bottom of the window.

| # | Save as | What to show | How |
|---|---|---|---|
| A1 | `A1_device_adaptive.png` | The placed design on the xc7a35t die | The **Device** tab opens by default. Use Zoom Fit, then zoom on the placed region so the cells are visible. |
| A2 | `A2_utilization_adaptive.png` | Slice LUTs 2164 / FFs 394 / LUTRAM 120 | Click **Utilization – adaptive**. Select *Summary* on the left so the table shows. |
| A3 | `A3_timing_adaptive.png` | WNS −0.807 ns at 10 ns, i.e. Fmax 92.5 MHz | Click **Timing – adaptive**. Select *Design Timing Summary*. |
| A4 | `A4_timing_path_adaptive.png` | Worst path: about 10 logic levels | In the Timing tab, open *Intra-Clock Paths → clk → Setup* and double-click the first path. |
| A5 | `A5_power_adaptive.png` | Dynamic 8.42 mW, static 68.4 mW, confidence High | Click **Power – adaptive**. Select *Summary*. It shows the activity file as loaded. |
| A6 | `A6_schematic_adaptive.png` | Top-level blocks: FIFOs, routing, monitor, arbiters, crossbar | Open the **Schematic** tab if it opened; otherwise Netlist → right-click `router_top` → Schematic. |

Repeat A2, A3 and A5 with **`1b_open_baseline.bat`**, saving as `*_baseline.png`. Expected values: LUTs 1188, WNS +0.325 ns (103.4 MHz), dynamic 5.79 mW. Shown side by side, the adaptive and baseline screenshots make the cost comparison obvious.

**What to say about A3:** the adaptive build misses 100 MHz by 0.8 ns (about 92.5–96.9 MHz across placements). The baseline meets it. The board build runs both at 50 MHz.

## B. Board build: `1c_open_board.bat`

| # | Save as | What to show |
|---|---|---|
| B1 | `B1_device_board.png` | Both routers and the traffic logic placed on the Basys-3 FPGA (Device tab) |
| B2 | `B2_utilization_board.png` | 5044 LUTs (24%), 38 IOBs: it fits on the board |
| B3 | `B3_timing_board.png` | 50 MHz router clock met: WNS +5.70 ns |

## C. Simulation waveforms (Vivado simulator)

Each launcher compiles the final RTL into `xsim_work`, runs the test, and opens the wave window with the signals already added.

- **Zooming:** use *Zoom Fit*, then drag a box around the interesting part.
- **Reading buses:** right-click a bus → *Radix*, if you want a different format.

| # | Run | Save as | Zoom to | What it proves |
|---|---|---|---|---|
| C1 | `2_wave_wormhole.bat` | `C1_wormhole.png` | about 40–260 ns | Three multi-flit packets want EAST. `resv` holds EAST for one packet from head to tail (`owner` changes N → W → S). `out_flit` shows each packet's flits contiguously. `proto_err` stays 0. |
| C2 | `3_wave_starvation.bat` | `C2_starvation.png` | the whole run, then about 400–2500 ns | Local's wait counter (`wait_flat`, top byte) climbs while it loses. At 200, `override_hit` pulses, `traffic_class` goes to 2 (HIGH), and Local is granted (`grant_any` bit 4). |
| C3 | `4_wave_fifo.bat` | `C3_fifo.png` | the wraparound section | `wptr`/`rptr` wrap 7 → 0, `full`/`empty` behave correctly, `count` holds on simultaneous read and write, and `dout` changes only on a read (clock enable). |

For the report, the clean rendered versions of these waveforms are in `final/figures/fig13_wave_*.png`. The Vivado screenshots show that the same thing happens in the industry tool.

## D. Board photos (phone camera)

Program `final/reports/board/basys3_top.bit` (Hardware Manager → Open Target → Auto Connect → Program Device).

| # | Switches | Save as | What must be visible |
|---|---|---|---|
| D1 | `sw[3:0]` = 0100, rest off | `D1_board_adaptive.jpg` | 7-segment count, `led[15]` heartbeat on, `led[3:5]` **off** (no loss, reordering or protocol error) |
| D2 | same + `sw[7]` on | `D2_board_baseline.jpg` | the baseline router's count |
| D3 | `sw[4]` on (hotspot), `sw[3:0]` = 0011 | `D3_board_hotspot.jpg` | `led[1:0]` showing the class changing |
| D4 | `sw[3:0]` = 1111 (overload) | `D4_board_overload.jpg` | `led[6]`/`led[7]` lit (offered load beyond what the router can carry) while `led[3:5]` stay off |

A short video of D1 → D4, flipping the switches, is often more convincing than photos.

## What evaluators usually ask about each picture

- **Utilization:** "Why is the adaptive router 82% bigger?" The three arbiters and the traffic monitor, against one round-robin arbiter.
- **Timing:** "Did you meet your clock target?" Baseline yes. Adaptive 92.5–96.9 MHz, not 100. The board runs at 50 MHz with margin.
- **Power:** "Is this measured?" No: it is Vivado's estimate from simulated switching activity (SAIF, 97–98% of nets annotated), not a board measurement.
- **Waveforms:** "Show me the packet staying together / the starved port being served." C1 and C2 show exactly this.
