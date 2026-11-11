# FIFO depth sweep (4 / 8 / 16)

Simulated with `tb_perf` (closed-loop sources, 10 seeds, 10,000-cycle window) at the default W = 2 and thresholds 64/128. 360 valid runs, 0 invalid rows. Latency in cycles from flit generation; diff = adaptive − baseline with a 95% CI over seeds.

## Hardware per depth (post-route, out-of-context, 10 ns; power SAIF at 50 MHz)

| build | depth | Slice LUTs | FFs | LUTRAM | Fmax (MHz) | dynamic (mW) |
|---|---|---|---|---|---|---|
| adaptive | 4 | 2136 | 372 | 120 | 95.1 | 8.188 |
| adaptive | 8 | 2164 | 394 | 120 | 92.5 | 8.424 |
| adaptive | 16 | 2253 | 418 | 120 | 92.3 | 8.670 |
| baseline | 4 | 1151 | 370 | 120 | 101.5 | 5.586 |
| baseline | 8 | 1188 | 385 | 120 | 103.4 | 5.793 |
| baseline | 16 | 1186 | 400 | 120 | 106.0 | 5.727 |

Depth 8 rows are the final builds (`reports/adaptive`, `reports/baseline`).


## average latency: mean over seeds

| traffic | load | packet | adaptive d4 | d8 | d16 | baseline d4 | d8 | d16 |
|---|---|---|---|---|---|---|---|---|
| uniform | 20% | 1-flit | 3.286 | 3.287 | 3.289 | 3.291 | 3.291 | 3.291 |
| uniform | 30% | 1-flit | 3.881 | 3.894 | 3.902 | 3.958 | 3.958 | 3.958 |
| uniform | 40% | 1-flit | 93.424 | 89.876 | 91.470 | 94.466 | 94.466 | 94.466 |
| uniform | 20% | 4-flit | 3.780 | 3.775 | 3.776 | 3.781 | 3.781 | 3.781 |
| uniform | 30% | 4-flit | 4.665 | 4.642 | 4.647 | 4.689 | 4.689 | 4.689 |
| uniform | 40% | 4-flit | 6.334 | 6.236 | 6.214 | 6.416 | 6.416 | 6.416 |
| hotspot | 10% | 1-flit | 3.250 | 3.251 | 3.251 | 3.251 | 3.251 | 3.251 |
| hotspot | 15% | 1-flit | 3.616 | 3.617 | 3.618 | 3.623 | 3.623 | 3.623 |
| hotspot | 20% | 1-flit | 5.219 | 5.216 | 5.216 | 5.255 | 5.255 | 5.255 |
| hotspot | 10% | 4-flit | 3.852 | 3.850 | 3.850 | 3.852 | 3.852 | 3.852 |
| hotspot | 15% | 4-flit | 4.761 | 4.758 | 4.758 | 4.761 | 4.761 | 4.761 |
| hotspot | 20% | 4-flit | 6.672 | 6.653 | 6.647 | 6.683 | 6.683 | 6.683 |

## 99th-percentile latency: mean over seeds

| traffic | load | packet | adaptive d4 | d8 | d16 | baseline d4 | d8 | d16 |
|---|---|---|---|---|---|---|---|---|
| uniform | 20% | 1-flit | 6.000 | 6.000 | 6.000 | 6.000 | 6.000 | 6.000 |
| uniform | 30% | 1-flit | 9.300 | 9.400 | 9.600 | 11.000 | 11.000 | 11.000 |
| uniform | 40% | 1-flit | 270.400 | 263.100 | 248.400 | 289.300 | 289.300 | 289.300 |
| uniform | 20% | 4-flit | 10.800 | 10.600 | 10.900 | 11.200 | 11.200 | 11.200 |
| uniform | 30% | 4-flit | 16.200 | 16.000 | 16.400 | 18.000 | 18.000 | 18.000 |
| uniform | 40% | 4-flit | 26.100 | 24.100 | 24.400 | 29.100 | 29.100 | 29.100 |
| hotspot | 10% | 1-flit | 5.700 | 5.800 | 5.800 | 5.800 | 5.800 | 5.800 |
| hotspot | 15% | 1-flit | 7.800 | 7.900 | 7.800 | 8.200 | 8.200 | 8.200 |
| hotspot | 20% | 1-flit | 16.600 | 16.800 | 17.700 | 19.700 | 19.700 | 19.700 |
| hotspot | 10% | 4-flit | 10.600 | 10.600 | 11.500 | 11.600 | 11.600 | 11.600 |
| hotspot | 15% | 4-flit | 15.500 | 16.300 | 16.300 | 17.200 | 17.200 | 17.200 |
| hotspot | 20% | 4-flit | 28.200 | 27.200 | 28.600 | 31.600 | 31.600 | 31.600 |

## maximum latency: mean over seeds

| traffic | load | packet | adaptive d4 | d8 | d16 | baseline d4 | d8 | d16 |
|---|---|---|---|---|---|---|---|---|
| uniform | 20% | 1-flit | 11.000 | 11.300 | 11.200 | 11.000 | 11.000 | 11.000 |
| uniform | 30% | 1-flit | 16.800 | 19.100 | 20.500 | 20.700 | 20.700 | 20.700 |
| uniform | 40% | 1-flit | 304.700 | 297.800 | 281.100 | 324.800 | 324.800 | 324.800 |
| uniform | 20% | 4-flit | 18.300 | 17.200 | 19.800 | 20.000 | 20.000 | 20.000 |
| uniform | 30% | 4-flit | 31.800 | 28.600 | 29.900 | 34.100 | 34.100 | 34.100 |
| uniform | 40% | 4-flit | 44.500 | 40.000 | 41.400 | 47.000 | 47.000 | 47.000 |
| hotspot | 10% | 1-flit | 8.600 | 8.700 | 8.700 | 9.100 | 9.100 | 9.100 |
| hotspot | 15% | 1-flit | 14.200 | 15.300 | 16.300 | 14.300 | 14.300 | 14.300 |
| hotspot | 20% | 1-flit | 30.000 | 30.000 | 35.800 | 34.200 | 34.200 | 34.200 |
| hotspot | 10% | 4-flit | 15.400 | 16.200 | 16.700 | 17.800 | 17.800 | 17.800 |
| hotspot | 15% | 4-flit | 28.300 | 28.500 | 31.900 | 31.100 | 31.100 | 31.100 |
| hotspot | 20% | 4-flit | 52.400 | 48.200 | 48.000 | 56.800 | 56.800 | 56.800 |

## throughput (flits/cycle): mean over seeds

| traffic | load | packet | adaptive d4 | d8 | d16 | baseline d4 | d8 | d16 |
|---|---|---|---|---|---|---|---|---|
| uniform | 20% | 1-flit | 1.002 | 1.002 | 1.002 | 1.002 | 1.002 | 1.002 |
| uniform | 30% | 1-flit | 1.501 | 1.501 | 1.501 | 1.501 | 1.501 | 1.501 |
| uniform | 40% | 1-flit | 1.978 | 1.979 | 1.979 | 1.978 | 1.978 | 1.978 |
| uniform | 20% | 4-flit | 0.876 | 0.876 | 0.876 | 0.876 | 0.876 | 0.876 |
| uniform | 30% | 4-flit | 1.227 | 1.227 | 1.227 | 1.227 | 1.227 | 1.227 |
| uniform | 40% | 4-flit | 1.534 | 1.534 | 1.534 | 1.534 | 1.534 | 1.534 |
| hotspot | 10% | 1-flit | 0.500 | 0.500 | 0.500 | 0.500 | 0.500 | 0.500 |
| hotspot | 15% | 1-flit | 0.754 | 0.754 | 0.754 | 0.754 | 0.754 | 0.754 |
| hotspot | 20% | 1-flit | 1.004 | 1.004 | 1.004 | 1.004 | 1.004 | 1.004 |
| hotspot | 10% | 4-flit | 0.462 | 0.462 | 0.462 | 0.462 | 0.462 | 0.462 |
| hotspot | 15% | 4-flit | 0.670 | 0.670 | 0.670 | 0.670 | 0.670 | 0.670 |
| hotspot | 20% | 4-flit | 0.871 | 0.871 | 0.871 | 0.871 | 0.871 | 0.871 |

## Adaptive − baseline, average latency (paired, 95% CI)

| traffic | load | packet | depth | diff | verdict |
|---|---|---|---|---|---|
| uniform | 20% | 1-flit | 4 | -0.005 ± 0.002 (-0.2%) | adaptive better |
| uniform | 20% | 1-flit | 8 | -0.004 ± 0.001 (-0.1%) | adaptive better |
| uniform | 20% | 1-flit | 16 | -0.003 ± 0.001 (-0.1%) | adaptive better |
| uniform | 30% | 1-flit | 4 | -0.077 ± 0.008 (-2.0%) | adaptive better |
| uniform | 30% | 1-flit | 8 | -0.064 ± 0.007 (-1.6%) | adaptive better |
| uniform | 30% | 1-flit | 16 | -0.056 ± 0.007 (-1.4%) | adaptive better |
| uniform | 40% | 1-flit | 4 | -1.042 ± 5.085 (-1.1%) | n.s. |
| uniform | 40% | 1-flit | 8 | -4.590 ± 2.871 (-4.9%) | adaptive better |
| uniform | 40% | 1-flit | 16 | -2.996 ± 2.938 (-3.2%) | adaptive better |
| uniform | 20% | 4-flit | 4 | -0.001 ± 0.003 (-0.0%) | n.s. |
| uniform | 20% | 4-flit | 8 | -0.006 ± 0.005 (-0.2%) | adaptive better |
| uniform | 20% | 4-flit | 16 | -0.005 ± 0.004 (-0.1%) | adaptive better |
| uniform | 30% | 4-flit | 4 | -0.025 ± 0.014 (-0.5%) | adaptive better |
| uniform | 30% | 4-flit | 8 | -0.047 ± 0.016 (-1.0%) | adaptive better |
| uniform | 30% | 4-flit | 16 | -0.043 ± 0.013 (-0.9%) | adaptive better |
| uniform | 40% | 4-flit | 4 | -0.082 ± 0.016 (-1.3%) | adaptive better |
| uniform | 40% | 4-flit | 8 | -0.179 ± 0.046 (-2.8%) | adaptive better |
| uniform | 40% | 4-flit | 16 | -0.201 ± 0.057 (-3.1%) | adaptive better |
| hotspot | 10% | 1-flit | 4 | -0.001 ± 0.001 (-0.0%) | n.s. |
| hotspot | 10% | 1-flit | 8 | -0.000 ± 0.001 (-0.0%) | n.s. |
| hotspot | 10% | 1-flit | 16 | -0.000 ± 0.000 (-0.0%) | n.s. |
| hotspot | 15% | 1-flit | 4 | -0.007 ± 0.002 (-0.2%) | adaptive better |
| hotspot | 15% | 1-flit | 8 | -0.006 ± 0.002 (-0.2%) | adaptive better |
| hotspot | 15% | 1-flit | 16 | -0.005 ± 0.001 (-0.1%) | adaptive better |
| hotspot | 20% | 1-flit | 4 | -0.036 ± 0.005 (-0.7%) | adaptive better |
| hotspot | 20% | 1-flit | 8 | -0.039 ± 0.007 (-0.7%) | adaptive better |
| hotspot | 20% | 1-flit | 16 | -0.039 ± 0.008 (-0.7%) | adaptive better |
| hotspot | 10% | 4-flit | 4 | -0.000 ± 0.005 (-0.0%) | n.s. |
| hotspot | 10% | 4-flit | 8 | -0.001 ± 0.006 (-0.0%) | n.s. |
| hotspot | 10% | 4-flit | 16 | -0.002 ± 0.005 (-0.1%) | n.s. |
| hotspot | 15% | 4-flit | 4 | +0.001 ± 0.003 (+0.0%) | n.s. |
| hotspot | 15% | 4-flit | 8 | -0.003 ± 0.004 (-0.1%) | n.s. |
| hotspot | 15% | 4-flit | 16 | -0.003 ± 0.004 (-0.1%) | n.s. |
| hotspot | 20% | 4-flit | 4 | -0.012 ± 0.012 (-0.2%) | adaptive better |
| hotspot | 20% | 4-flit | 8 | -0.031 ± 0.014 (-0.5%) | adaptive better |
| hotspot | 20% | 4-flit | 16 | -0.036 ± 0.015 (-0.5%) | adaptive better |

## Adaptive − baseline, 99th-percentile latency (paired, 95% CI)

| traffic | load | packet | depth | diff | verdict |
|---|---|---|---|---|---|
| uniform | 20% | 1-flit | 4 | +0.000 ± 0.000 (+0.0%) | n.s. |
| uniform | 20% | 1-flit | 8 | +0.000 ± 0.000 (+0.0%) | n.s. |
| uniform | 20% | 1-flit | 16 | +0.000 ± 0.000 (+0.0%) | n.s. |
| uniform | 30% | 1-flit | 4 | -1.700 ± 0.346 (-15.5%) | adaptive better |
| uniform | 30% | 1-flit | 8 | -1.600 ± 0.369 (-14.5%) | adaptive better |
| uniform | 30% | 1-flit | 16 | -1.400 ± 0.369 (-12.7%) | adaptive better |
| uniform | 40% | 1-flit | 4 | -18.900 ± 29.205 (-6.5%) | n.s. |
| uniform | 40% | 1-flit | 8 | -26.200 ± 26.759 (-9.1%) | n.s. |
| uniform | 40% | 1-flit | 16 | -40.900 ± 21.902 (-14.1%) | adaptive better |
| uniform | 20% | 4-flit | 4 | -0.400 ± 0.369 (-3.6%) | adaptive better |
| uniform | 20% | 4-flit | 8 | -0.600 ± 0.369 (-5.4%) | adaptive better |
| uniform | 20% | 4-flit | 16 | -0.300 ± 0.346 (-2.7%) | n.s. |
| uniform | 30% | 4-flit | 4 | -1.800 ± 0.879 (-10.0%) | adaptive better |
| uniform | 30% | 4-flit | 8 | -2.000 ± 0.754 (-11.1%) | adaptive better |
| uniform | 30% | 4-flit | 16 | -1.600 ± 0.691 (-8.9%) | adaptive better |
| uniform | 40% | 4-flit | 4 | -3.000 ± 0.826 (-10.3%) | adaptive better |
| uniform | 40% | 4-flit | 8 | -5.000 ± 1.306 (-17.2%) | adaptive better |
| uniform | 40% | 4-flit | 16 | -4.700 ± 1.619 (-16.2%) | adaptive better |
| hotspot | 10% | 1-flit | 4 | -0.100 ± 0.226 (-1.7%) | n.s. |
| hotspot | 10% | 1-flit | 8 | +0.000 ± 0.337 (+0.0%) | n.s. |
| hotspot | 10% | 1-flit | 16 | +0.000 ± 0.337 (+0.0%) | n.s. |
| hotspot | 15% | 1-flit | 4 | -0.400 ± 0.369 (-4.9%) | adaptive better |
| hotspot | 15% | 1-flit | 8 | -0.300 ± 0.346 (-3.7%) | n.s. |
| hotspot | 15% | 1-flit | 16 | -0.400 ± 0.369 (-4.9%) | adaptive better |
| hotspot | 20% | 1-flit | 4 | -3.100 ± 0.528 (-15.7%) | adaptive better |
| hotspot | 20% | 1-flit | 8 | -2.900 ± 0.856 (-14.7%) | adaptive better |
| hotspot | 20% | 1-flit | 16 | -2.000 ± 0.674 (-10.2%) | adaptive better |
| hotspot | 10% | 4-flit | 4 | -1.000 ± 0.477 (-8.6%) | adaptive better |
| hotspot | 10% | 4-flit | 8 | -1.000 ± 0.337 (-8.6%) | adaptive better |
| hotspot | 10% | 4-flit | 16 | -0.100 ± 0.226 (-0.9%) | n.s. |
| hotspot | 15% | 4-flit | 4 | -1.700 ± 0.758 (-9.9%) | adaptive better |
| hotspot | 15% | 4-flit | 8 | -0.900 ± 0.528 (-5.2%) | adaptive better |
| hotspot | 15% | 4-flit | 16 | -0.900 ± 0.787 (-5.2%) | adaptive better |
| hotspot | 20% | 4-flit | 4 | -3.400 ± 1.315 (-10.8%) | adaptive better |
| hotspot | 20% | 4-flit | 8 | -4.400 ± 1.589 (-13.9%) | adaptive better |
| hotspot | 20% | 4-flit | 16 | -3.000 ± 1.390 (-9.5%) | adaptive better |

## Adaptive − baseline, maximum latency (paired, 95% CI)

| traffic | load | packet | depth | diff | verdict |
|---|---|---|---|---|---|
| uniform | 20% | 1-flit | 4 | +0.000 ± 0.674 (+0.0%) | n.s. |
| uniform | 20% | 1-flit | 8 | +0.300 ± 1.121 (+2.7%) | n.s. |
| uniform | 20% | 1-flit | 16 | +0.200 ± 1.158 (+1.8%) | n.s. |
| uniform | 30% | 1-flit | 4 | -3.900 ± 1.448 (-18.8%) | adaptive better |
| uniform | 30% | 1-flit | 8 | -1.600 ± 1.914 (-7.7%) | n.s. |
| uniform | 30% | 1-flit | 16 | -0.200 ± 2.356 (-1.0%) | n.s. |
| uniform | 40% | 1-flit | 4 | -20.100 ± 29.401 (-6.2%) | n.s. |
| uniform | 40% | 1-flit | 8 | -27.000 ± 26.651 (-8.3%) | adaptive better |
| uniform | 40% | 1-flit | 16 | -43.700 ± 23.434 (-13.5%) | adaptive better |
| uniform | 20% | 4-flit | 4 | -1.700 ± 2.313 (-8.5%) | n.s. |
| uniform | 20% | 4-flit | 8 | -2.800 ± 2.206 (-14.0%) | adaptive better |
| uniform | 20% | 4-flit | 16 | -0.200 ± 2.917 (-1.0%) | n.s. |
| uniform | 30% | 4-flit | 4 | -2.300 ± 2.213 (-6.7%) | adaptive better |
| uniform | 30% | 4-flit | 8 | -5.500 ± 2.574 (-16.1%) | adaptive better |
| uniform | 30% | 4-flit | 16 | -4.200 ± 3.613 (-12.3%) | adaptive better |
| uniform | 40% | 4-flit | 4 | -2.500 ± 2.030 (-5.3%) | adaptive better |
| uniform | 40% | 4-flit | 8 | -7.000 ± 3.016 (-14.9%) | adaptive better |
| uniform | 40% | 4-flit | 16 | -5.600 ± 5.237 (-11.9%) | adaptive better |
| hotspot | 10% | 1-flit | 4 | -0.500 ± 0.608 (-5.5%) | n.s. |
| hotspot | 10% | 1-flit | 8 | -0.400 ± 0.603 (-4.4%) | n.s. |
| hotspot | 10% | 1-flit | 16 | -0.400 ± 0.500 (-4.4%) | n.s. |
| hotspot | 15% | 1-flit | 4 | -0.100 ± 1.190 (-0.7%) | n.s. |
| hotspot | 15% | 1-flit | 8 | +1.000 ± 1.431 (+7.0%) | n.s. |
| hotspot | 15% | 1-flit | 16 | +2.000 ± 1.390 (+14.0%) | baseline better |
| hotspot | 20% | 1-flit | 4 | -4.200 ± 2.046 (-12.3%) | adaptive better |
| hotspot | 20% | 1-flit | 8 | -4.200 ± 2.404 (-12.3%) | adaptive better |
| hotspot | 20% | 1-flit | 16 | +1.600 ± 3.635 (+4.7%) | n.s. |
| hotspot | 10% | 4-flit | 4 | -2.400 ± 1.943 (-13.5%) | adaptive better |
| hotspot | 10% | 4-flit | 8 | -1.600 ± 2.292 (-9.0%) | n.s. |
| hotspot | 10% | 4-flit | 16 | -1.100 ± 2.036 (-6.2%) | n.s. |
| hotspot | 15% | 4-flit | 4 | -2.800 ± 2.307 (-9.0%) | adaptive better |
| hotspot | 15% | 4-flit | 8 | -2.600 ± 3.604 (-8.4%) | n.s. |
| hotspot | 15% | 4-flit | 16 | +0.800 ± 5.681 (+2.6%) | n.s. |
| hotspot | 20% | 4-flit | 4 | -4.400 ± 1.516 (-7.7%) | adaptive better |
| hotspot | 20% | 4-flit | 8 | -8.600 ± 3.651 (-15.1%) | adaptive better |
| hotspot | 20% | 4-flit | 16 | -8.800 ± 7.828 (-15.5%) | adaptive better |

![depth_uniform_1flit.png](perf/plots/depth_uniform_1flit.png)


![depth_uniform_4flit.png](perf/plots/depth_uniform_4flit.png)


![depth_hotspot_1flit.png](perf/plots/depth_hotspot_1flit.png)


![depth_hotspot_4flit.png](perf/plots/depth_hotspot_4flit.png)

