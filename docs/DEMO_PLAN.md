# Showing partial results, 21–30 September

You have four of nine modules. That is enough to show, provided you show
it as *evidence* rather than as *code*. Nobody is impressed by a scrolling
text editor. They are impressed by a console that says PASS and a waveform
that matches what you said would happen.

## What you can already demonstrate

| # | Module | Evidence to show | Status |
|---|--------|------------------|--------|
| 1 | `fifo_ce` | 67 checks pass; waveform of fill / wrap / drain | verified in Vivado |
| 2 | `xy_route` | 258 checks pass — every position × every destination | written |
| 2b | `port_route` | wormhole lock: body flits follow the head | written |
| 3 | `req_gen` | 25-bit request matrix; column sums = contention | written |

Run modules 2, 2b and 3 before the 21st so all four are green.

## The order to present in

Fifteen minutes, and it should feel like a build, not a tour.

**1. The datapath exists (3 min).** `fifo_ce` waveform. Point at `wptr`
and `rptr` crossing the wrap, and at `cnt` staying flat during a
simultaneous read and write. Say: this is the buffer, and `count` is the
signal the traffic monitor consumes.

**2. Routing is deterministic and deadlock-free (3 min).** `xy_route`
console: 258 checks, exhaustive over the whole 4×4 mesh. Say: exhaustive
is possible because the input space is small, and X is always resolved
before Y, which is what makes the channel dependency graph acyclic.

**3. Packets cannot be split (3 min).** `port_route` waveform. Show the
head routing EAST, then the body flits — whose payloads deliberately look
like a different destination — still going EAST. Say: only the head
carries an address; without the lock a packet splits across two output
ports, and this test would fail.

This is the one that will earn you credit. It is a real hardware bug that
most Phase-1 teams have and cannot see.

**4. The arbitration problem, stated (2 min).** `req_gen` console. Show
that the column sum for EAST is 2 when two inputs want it. Say: that
column sum *is* the contention input to the traffic monitor. The next
module consumes it.

**5. What is left, honestly (2 min).** Traffic monitor, classifier, three
arbiters, selector, crossbar, top. Named, ordered, with the dependency
reason for the order.

**6. Verification credibility (2 min).** The seeded-bug result. Break the
count decrement in `fifo_ce`, show the testbench catching it, restore it.
Do this live if you are allowed to — it takes thirty seconds and it is the
single most convincing thing you can do.

## Capture the evidence now, not on the day

For each module save: the console output as a text file, and a waveform
screenshot with the relevant signals expanded and the interesting moment
in view. Put them in `results/`. Simulations fail to launch on demo days.

Name them `01_fifo_console.txt`, `01_fifo_wave.png`, and so on.

## What not to claim

- Do not present power numbers. You have not measured any.
- Do not call the design novel. It is an implementation and comparative
  evaluation study, and saying so first is what protects everything else
  you say.
- Do not show `params.vh` as a result. Show what it *buys* you: change
  `FIFO_DEPTH` to 4, re-run, show the tests still pass. That answers "why
  8?" better than an argument does.

## If they ask why only four modules in three weeks

The honest answer, and it is a good one: the four built are the dependency
roots. Everything remaining consumes their outputs — `dout` feeds routing
and the crossbar, `count` feeds the monitor, the request matrix feeds
every arbiter. Building them in this order means nothing downstream gets
written twice.
