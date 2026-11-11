# Placement-directive sweep (one netlist per build)

Each build is synthesised once (`scripts/vivado_place_sweep.tcl`) and placed with four `place_design` directives. Everything else is identical, so the spread within a build is placement variation alone. Post-route, out-of-context, xc7a35tcpg236-1, 10 ns constraint. Power: SAIF from the post-route netlist under `tb_power.v`, 50 MHz (`power_flow.sh`).

| build | directive | LUTs | FFs | WNS (ns) | Fmax (MHz) | dynamic (mW) | clocks | logic | signals |
|---|---|---|---|---|---|---|---|---|---|
| adaptive | Default | 2164 | 394 | -0.807 | 92.5 | 8.424 | 3.446 | 2.193 | 2.786 |
| adaptive | Explore | 2173 | 395 | -0.728 | 93.2 | 8.360 | 3.460 | 2.200 | 2.700 |
| adaptive | ExtraNetDelay_high | 2187 | 390 | -0.512 | 95.1 | 8.443 | 3.405 | 2.204 | 2.835 |
| adaptive | AltSpreadLogic_high | 2167 | 387 | -0.320 | 96.9 | 8.126 | 3.370 | 2.189 | 2.567 |
| adaptive_noce | Default | 2164 | 395 | -0.563 | 94.7 | 9.091 | 4.056 | 2.283 | 2.751 |
| adaptive_noce | Explore | 2160 | 401 | -0.486 | 95.4 | 9.143 | 4.119 | 2.279 | 2.745 |
| adaptive_noce | ExtraNetDelay_high | 2196 | 388 | -0.393 | 96.2 | 9.032 | 3.980 | 2.256 | 2.796 |
| adaptive_noce | AltSpreadLogic_high | 2158 | 387 | -0.410 | 96.1 | 8.784 | 3.966 | 2.242 | 2.575 |
| baseline | Default | 1188 | 385 | 0.325 | 103.4 | 5.793 | 3.349 | 1.279 | 1.165 |
| baseline | Explore | 1188 | 385 | 0.238 | 102.4 | 5.786 | 3.349 | 1.276 | 1.160 |
| baseline | ExtraNetDelay_high | 1187 | 385 | 0.396 | 104.1 | 5.805 | 3.349 | 1.277 | 1.179 |
| baseline | AltSpreadLogic_high | 1190 | 385 | 0.258 | 102.6 | 5.786 | 3.349 | 1.278 | 1.159 |
| baseline_noce | Default | 1190 | 385 | 0.334 | 103.5 | 6.582 | 3.946 | 1.363 | 1.273 |
| baseline_noce | Explore | 1189 | 385 | 0.199 | 102.0 | 6.584 | 3.946 | 1.374 | 1.264 |
| baseline_noce | ExtraNetDelay_high | 1189 | 385 | 0.211 | 102.2 | 6.557 | 3.946 | 1.354 | 1.257 |
| baseline_noce | AltSpreadLogic_high | 1191 | 385 | 0.383 | 104.0 | 6.519 | 3.946 | 1.353 | 1.221 |

## Spread per build (placement only)

| build | n | Fmax min–max (MHz) | Fmax mean | dynamic min–max (mW) | dynamic mean |
|---|---|---|---|---|---|
| adaptive | 4 | 92.5–96.9 | 94.4 | 8.126–8.443 | 8.338 |
| adaptive_noce | 4 | 94.7–96.2 | 95.6 | 8.784–9.143 | 9.012 |
| baseline | 4 | 102.4–104.1 | 103.1 | 5.786–5.805 | 5.792 |
| baseline_noce | 4 | 102.0–104.0 | 102.9 | 6.519–6.584 | 6.561 |

## Clock-enable saving, same directive (CE off − CE on, dynamic mW)

| design | Default | Explore | ExtraNetDelay_high | AltSpreadLogic_high | min–max | mean |
|---|---|---|---|---|---|---|
| adaptive | 0.667 (7.3%) | 0.783 (8.6%) | 0.589 (6.5%) | 0.658 (7.5%) | 0.589–0.783 mW (6.5–8.6%) | 0.674 mW |
| baseline | 0.789 (12.0%) | 0.798 (12.1%) | 0.752 (11.5%) | 0.733 (11.2%) | 0.733–0.798 mW (11.2–12.1%) | 0.768 mW |
