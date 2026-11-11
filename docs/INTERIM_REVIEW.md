# Interim review — what to show

Batch B058 · partial results, Project Phase-1

## The one sentence to open with

> Ten of the router's twelve blocks are implemented and individually
> verified — 474 self-checking assertions, zero failures. The blocks are
> not yet connected, so we have a verified design rather than a working
> router. Integration and the FPGA results are the remaining work.

Saying this first costs you nothing and buys you everything. The
alternative is an evaluator discovering it in question time, at which
point it looks like you were hiding it.

---

## What you actually have

| Evidence | Where from | Strength |
|---|---|---|
| 258 exhaustive routing checks | `tb_xy_route` | every position × every destination |
| wormhole lock proven | `tb_port_route` | body flits follow the head |
| request matrix + contention | `tb_req_gen` | printed 5×5 grid |
| starvation override fires | `tb_traffic_monitor` | 5a → 5b |
| round-robin fairness | `tb_arb_rr` | 20/20/20/20/20 |
| three policies diverge | `tb_arb_adaptive` | same inputs, different winners |
| **class selects policy** | `tb_arb_select` | **the money shot** |
| two real bugs found and fixed | your own testbenches | the best thing you have |

## What you do NOT have — do not imply otherwise

- No `router_top`. The blocks are not connected.
- No crossbar.
- **No Vivado synthesis, timing, LUT/FF, Fmax or power numbers.**
- No latency, throughput, delivery ratio or fairness-index measurements.
- No uniform-vs-hotspot comparison.
- No depth sweep data.

If asked for any of these: "not yet measured — that is the next phase,
and here is exactly how we will obtain it." Then describe the SAIF flow
or the traffic generators. Describing the method credibly is worth far
more than a number you cannot defend.

---

## Fifteen-minute running order

**1 · Framing (1 min).** The sentence above. Then the block diagram with
the data path and control path drawn separately, and one line: our
contribution is entirely in the control path; the data path is standard.

**2 · The baseline is hard, not a strawman (2 min).** `tb_arb_rr`
fairness table: 20/20/20/20/20 across 100 cycles, using no traffic
information at all. Say: this is what we have to beat, and it is
starvation-free by construction.

**3 · The three policies disagree (3 min).** `tb_arb_adaptive`
scenario 2. Port 1 is nearly full but is not first in rotation.
Round-robin takes port 0 anyway; both adaptive policies take port 1.
Say: round-robin serves the nearly-empty port while port 1 fills toward
backpressure — that is the whole MEDIUM-mode argument.

**4 · The mechanism works (3 min). THE CENTRAL SLIDE.**
`tb_arb_select` scenario 1 — identical requests, identical occupancy,
identical waiting times, only the class changes:

```
    class=LOW     -> round-robin      -> port 0
    class=MEDIUM  -> occupancy-aware  -> port 1
    class=HIGH    -> age+congestion   -> port 2
```

Three different decisions from one input. That is the adaptive router,
demonstrated rather than described.

**5 · Fairness is a guarantee, not a hope (2 min).**
`tb_traffic_monitor` 5a → 5b. At 50 cycles the score says MEDIUM. Past
200 cycles the score *still* says MEDIUM, but the class is HIGH and
`override_hit` is asserted. Say: the weighted score is a performance
heuristic and can be outvoted; the override cannot.

Follow immediately with `tb_arb_adaptive` scenario 3 — only the age
policy serves a starved port with an empty buffer. That is *why* the
override selects HIGH specifically.

**6 · Verification credibility (3 min). Spend the time here.**
474 checks across 8 testbenches. Then the two bug stories below. Then
the seeded-bug demonstration, live if permitted — break the FIFO count
decrement, show the test fail, restore it. Thirty seconds, and it is the
most convincing thing you can do.

**7 · What remains, honestly (1 min).** Crossbar, `router_top`, traffic
generators, then synthesis, timing and the SAIF power flow. Named, in
dependency order.

---

## The two bug stories — use these

These are worth more than any passing test, because they show the
verification did work rather than just ran.

**The score would have overflowed.** The three measured signals span
0–8, 0–255 and 0–5. Weighting them raw let the waiting term reach 510
and overflow the 8-bit score, so the weights were meaningless. Fixed by
normalising all three to 0–255 first, and choosing weights that sum to 8
so the divide is a shift rather than a divider.

Then the deeper one: even after normalising, waiting time alone
contributes at most 63 — *below* the LOW threshold of 64. The signal
that detects starvation could never trigger the mode that fixes it.
Retuning weights only moves the blind spot, so fairness was given its
own hard mechanism instead.

**The arbitration ran at half speed.** The shared round-robin pointer
was being registered inside each arbiter as well as in the selector —
two registers in one loop. The arbiters decided on last cycle's pointer,
so every port was granted twice before the pointer advanced. Caught by
`tb_arb_select`.

Say what this one would have cost: the router would have *worked*,
silently, at half the arbitration rate. Throughput numbers would have
been quietly halved with nothing failing. That is the concrete answer to
"why test modules separately instead of just testing the whole router."

---

## Have these open before you start

A `results/` folder with one text file per testbench console, and
screenshots of three waveforms:

1. FIFO — pointer wrap with `cnt` unaffected, and a simultaneous
   read/write with `cnt` flat
2. `port_route` — head routes EAST, body flits follow EAST despite
   payloads that decode elsewhere
3. `arb_select` — `traffic_class` changing and `grant` following it

Simulations fail to launch on demo days. Do not be the team debugging
Vivado in front of the panel.

---

## Questions to expect, with short answers

**"Is it working?"**
> Ten blocks are implemented and individually verified. They are not yet
> connected — integration is the next step. We deliberately verified
> bottom-up, and it caught a bug that would have been invisible at the
> top level.

**"Why no results yet?"**
> Functional verification is complete for these blocks. Performance and
> power results need the full router and the traffic generators, which
> come next. We would rather show verified blocks than unverified
> numbers.

**"What is your contribution?"**
> A traffic monitor built from three local signals, a classifier that
> selects one of three arbitration policies at run time, and clock-enable
> buffering — to be compared against a fixed round-robin baseline under
> uniform and hotspot traffic.

Then immediately: adaptive arbitration is **not new**. Buffer-aware
arbiters have been published since at least 2009 and clock-gated
round-robin arbiters for NoC routers have recent FPGA work. Ours is the
specific combination — a graded multi-signal score rather than a binary
buffer-full flag, selection between distinct policies rather than
priority boosting inside one, and a measured FPGA comparison.

Saying this before being asked is what protects everything else.

**"Will the adaptive version be faster?"**
> Under hotspot traffic we expect a gain. Under uniform traffic it should
> *match* round-robin, not beat it — with equal occupancy and equal
> waiting there is nothing to discriminate on, and we have verified that
> all three policies then make the identical decision. A uniform-traffic
> improvement would be the suspicious result, not the null one.

**"How do you know the simulations are right?"**
> Self-checking testbenches with 474 assertions, expected values derived
> from independent reference models, and seeded-bug testing. Two real
> bugs were caught this way — here is one of them.

**"Why 8 entries?"**
> Flow control sets a floor: the buffer must cover the round-trip credit
> latency or the link stalls with no congestion at all. Depth 4 also makes
> occupancy nearly binary, which destroys the graded signal our monitor
> depends on. It is a parameter — we will sweep 4, 8 and 16 and justify
> the choice with data.
