# B058 Vivado screenshots: index

These are manual Vivado 2018.2 screenshots taken on 9–10 Nov 2026. Each one was checked against the project's official reports.

**Status (10 Nov):** files 01–35 are saved in the subfolders below. Folder `7_hardware` (files 36–40) is empty, because the board has not been programmed yet. The two `.txt` files in `4_power` are the Tcl Console text from the same session; the per-RAM rows under each FIFO were left out.

**Two sets of numbers appear, so label them:**
- Sections 2 and 3 come from a **manual Vivado project re-run**: adaptive 2138 LUT / 91.5 MHz, baseline 1162 LUT / 101.2 MHz.
- `FINAL_RESULTS.md` holds the **official scripted build**: adaptive 2164 LUT / 92.5 MHz, baseline 1188 LUT / 103.4 MHz.
- The two agree within about 1–2%. Use the official numbers in result tables, and label these screenshots "manual project re-run".
- Section 4 (power) uses the official build checkpoints, so its numbers match `FINAL_RESULTS.md` exactly.

## 1_simulation: behavioural simulation (Vivado xsim)

| File name | Shows | Checked result |
|---|---|---|
| `01_fifo_console.png` | Tcl Console, `tb_fifo_ce` | 80 checks, 0 errors, TEST PASSED |
| `02_fifo_wave.png` | FIFO waveform, 0–510 ns | `wptr`/`rptr` wrap 7→0; `full` at cnt 8; `empty` at cnt 0; blocked write and read (`ce_active` = 0); `dout` holds without a read |
| `03_wormhole_console.png` | Tcl Console, `tb_wormhole` | 32148 checks, 0 errors, TEST PASSED |
| `04_wormhole_wave.png` | Wormhole waveform, 0–300 ns | EAST given to North (3 flits), then West (4), then South (3); `owner` 0004 → 00c4 → 0044; `proto_err` = 00 |
| `05_backpressure_wave.png` | `tb_backpressure`, around 17.5 µs | errors 0, `r1_perr` / `r2_perr` = 000 (21430 checks) |
| `06_starvation_console.png` | Tcl Console, `tb_starvation` (TH_HIGH = 255) | Adaptive wait 203, override fired 1, baseline wait 4, 6 checks, TEST PASSED |
| `07_starvation_wave.png` | Starvation waveform, 2375–2565 ns | Local wait reaches c8 (200), `override_hit` = 1, `grant_any` = 10 (Local), class 2 for two cycles, then back to 1 |

## 2_adaptive: router, adaptive (FORCE_RR = 0), out of context, 10 ns clock

| File name | Shows | Checked result |
|---|---|---|
| `08_adaptive_design_runs.png` | Design Runs | `route_design Complete, Failed Timing!`, WNS −0.934 |
| `09_adaptive_timing_summary.png` | Design Timing Summary | WNS −0.934 ns (91.5 MHz), TNS −89.324, WHS +0.080 |
| `10_adaptive_util_summary.png` | Utilization summary | LUT 2138, LUTRAM 120, FF 391 |
| `11_adaptive_util_hierarchy.png` | Utilization by block | `u_mon` 829 LUT; arbiters 90–95 each; FIFOs 42 FF and 24 LUTRAM each |
| `12_adaptive_paths_table.png` | 10 worst setup paths | Path 1 −0.934, 11 levels |
| `13_adaptive_path1.png` | Path 1 summary | `gp[1].u_fifo/cnt_reg[0]` → `u_mon/wait_cnt_reg[1][0]`, 10.421 ns (logic 31%, route 69%) |
| `14_adaptive_path1_schematic.png` | Path 1 schematic | FIFO count → monitor → age arbiter → wait counter reset |
| `15_adaptive_device.png` | Device view | Router placed in the lower-left clock regions |

## 3_baseline: router, round-robin (FORCE_RR = 1), same flow

| File name | Shows | Checked result |
|---|---|---|
| `16_baseline_design_runs.png` | Design Runs | `route_design Complete!`, WNS +0.114 |
| `17_baseline_timing_summary.png` | Design Timing Summary | WNS +0.114 ns (101.2 MHz), 0 failing, WHS +0.062 |
| `18_baseline_util_summary.png` | Utilization summary | LUT 1162, LUTRAM 120, FF 385 |
| `19_baseline_util_hierarchy.png` | Utilization by block | Arbiters 34–39 each; `u_mon` 172 |
| `20_baseline_paths_table.png` | 10 worst setup paths | Path 1 +0.114, 8 levels |
| `21_baseline_path1.png` | Path 1 summary | `gp[3].u_fifo/rptr_reg[0]` → `cnt_reg[0]/CE`, 9.597 ns (logic 20%, route 80%) |

## 4_power: official checkpoints, 50 MHz, SAIF activity from `tb_power`

| File name | Shows | Checked result |
|---|---|---|
| `22_power_adaptive.png` | Power summary, adaptive | Dynamic 8.424 mW, static 68.419, total 76.843, confidence High, 4199/4279 nets |
| `23_power_adaptive_report.txt` | Console text (paste it) | By hierarchy: `u_mon` 1.653 mW, `u_age` 0.17–0.33 mW per output |
| `24_power_baseline.png` | Power summary, baseline | Dynamic 5.793 mW, static 68.413, total 74.206, confidence High, 2238/2318 nets |
| `25_power_baseline_report.txt` | Console text (paste it) | `u_mon` 1.040 mW, `u_rr` 0.01–0.12 mW |

**Do not use the vectorless power screenshot** from the adaptive run (0.11 W, confidence Medium). It is a default guess at 100 MHz, not our result.

## 5_rtl_schematic: elaborated design (RTL Analysis)

| File name | Shows |
|---|---|
| `26_rtl_top.png` | Top level: 382 I/O ports, 417 cells |
| `27_rtl_req_mask.png` | Wormhole lock: request AND gates feeding `garb[0].u_arb` |
| `28_rtl_fifo_block.png` | `gp[0].u_fifo` (`fifo_ce`) pins |
| `29_rtl_arb_select_pins.png` | `garb[0].u_arb` (`arb_select`) pins |
| `30_rtl_arb_select_inside.png` | Inside `arb_select`: `u_rr`, `u_occ`, `u_age` and the grant selector |

## 6_board: Basys-3 build (`basys3_top`, 50 MHz router clock)

| File name | Shows | Checked result |
|---|---|---|
| `31_board_design_runs.png` | Design Runs | `write_bitstream Complete!`, WNS 5.702, WHS 0.024 |
| `32_board_util_summary.png` | Utilization summary | LUT 5044 (24%), LUTRAM 481, FF 1628, IO 38/106, MMCM 1 |
| `33_board_util_hierarchy.png` | Utilization by block | `dut_a` (adaptive) 2970 LUT, `dut_b` (baseline) 1606 LUT |
| `34_board_timing_summary.png` | Design Timing Summary | WNS +5.702, WHS +0.024, all constraints met |
| `35_board_device.png` | Device view | Two routers and traffic logic placed |

## 7_hardware: real board, not done yet

| File name | Shows |
|---|---|
| `36_hw_manager_programmed.png` | Hardware Manager, `xc7a35t_0` programmed |
| `37_board_D1_adaptive.jpg` | sw2 up: count shown, led15 blinking, led3–5 OFF |
| `38_board_D2_baseline.jpg` | sw2 + sw7 up: baseline count, led3–5 OFF |
| `39_board_D3_hotspot.jpg` | sw0 + sw1 + sw4 up: led0/led1 class changing |
| `40_board_D4_overload.jpg` | sw0–sw3 up: led6/led7 ON, led3–5 OFF |
