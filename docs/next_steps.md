# What to do next

## This week

1. Run `sh sim/run_xsim.sh`. Confirm `TEST PASSED`.
2. Seed the bug described in the README, confirm the testbench fails,
   restore the code. Write down the date you did this.
3. Write `xy_route.v` plus `tb_xy_route.v`. Test every destination
   quadrant and both equal-coordinate cases. It is combinational, so the
   testbench is short.
4. Add the wormhole direction lock. Test it by sending a two-packet
   sequence through one input port and confirming neither packet is split.

## Division of work

The dependency chain is FIFO → route → request → monitor → arbiters →
crossbar → top. Three people cannot work strictly in series, so split by
module and agree on `params.vh` as the only shared file:

- buffers and clock-enable control, plus the power experiment
- routing, request generation, traffic monitor, classifier
- the three arbiters, selector, crossbar, integration

Whoever finishes first writes the traffic generators, which everybody
needs for the full-router tests.

## Two decisions still open

- How five port scores become one router class (max or mean). Section 4 of
  `module_spec.md`.
- Whether `arb_select` needs operand isolation. Decide after you see the
  first area and power numbers, not before.

## Framing, after the last review

The project is an implementation and comparative evaluation study, not a
novelty claim. Buffer-aware adaptive arbitration has been published since
at least 2009, and clock-gated round-robin arbitration for NoC routers has
recent FPGA work behind it. What you are contributing is the specific
combination and a measured comparison on real hardware:

- a graded multi-signal score (occupancy, waiting time, contention) rather
  than the binary `buffer_full` signal used in the earlier work
- selection between three distinct policies rather than priority boosting
  inside one policy
- FPGA implementation with SAIF-based power figures, under both uniform
  and hotspot traffic

Add two or three adaptive-arbitration papers to the literature survey. The
survey currently has no paper on arbitration adaptation itself, which is
why the gap looked larger than it is.
