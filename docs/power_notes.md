# Measuring the clock-enable saving honestly

Read this before you run the power comparison, because the obvious
experiment gives a number near zero and it is better to know why now
than the night before Evaluation-2.

## The trap

A FIFO written the normal way already contains clock enables:

```verilog
if (do_wr) mem[wptr] <= din;
if (do_rd) rptr <= rptr + 1;
```

Vivado infers a CE on those flip-flops automatically. So if your
"baseline" is a normally-written FIFO and your "optimised" version is the
same FIFO with CE added by hand, the two synthesise to nearly identical
netlists and the power difference is noise. You would be measuring
nothing and reporting it as a result.

## What `USE_CE` actually changes

The difference in `fifo_ce.v` is confined to the 32-bit output register:

- `USE_CE = 0` reloads `dout` every cycle, so it follows the buffer head
  continuously. Every change ripples into route computation and the
  crossbar behind it.
- `USE_CE = 1` loads `dout` only on a real read, so during idle cycles the
  32-bit bus and everything combinational downstream of it stay quiet.

That is a real and explainable difference in switching activity, and it is
on the widest bus in the router, which is where the dynamic power is.

## What clock enable does not do

On an FPGA the clock net still toggles at every flip-flop — CE gates the
D-to-Q update, not the clock itself. So the saving is in reduced *data*
toggling, not in clock-tree power. Say this before an evaluator says it to
you. Claiming you switched off the clock on an Artix-7 is wrong and easy
to catch.

## Procedure

1. Synthesise and implement twice, `USE_CE = 1` and `USE_CE = 0`,
   everything else identical.
2. Run post-implementation timing simulation with SAIF output enabled
   (simulation settings → `xsim.simulate.saif`, and set
   `saif_all_signals` so internal nets are captured, not just ports).
3. `read_saif` the result, then `report_power`.
4. Report both numbers plus the difference. State that it is a
   vector-based tool estimate, not a board measurement.

Drive both runs with identical stimulus, including the same idle gaps —
the saving lives entirely in the idle cycles, so a testbench that reads
every cycle will show no difference at all, correctly.

## Also worth measuring

Buffer depth is a parameter. Sweep `FIFO_DEPTH` = 4, 8, 16 and report
latency, throughput, LUT/FF and power for each. That turns "why 8?" from
an opinion into a graph, which is the answer your guide actually asked
for.
