# Evaluation Master Guide — 28 September

Everything needed to run, explain and defend the control path.
Read Sections 8 and 9 even if you skip the rest: they are what protect you.

---

# 1. Plain-English glossary

| Term | What it means |
|---|---|
| **NoC** | A small network inside the chip. Cores sit at the nodes of a grid and send packets to each other instead of sharing one bus. |
| **Router** | The traffic director at each node. Five doors: North (0), South (1), East (2), West (3), Local (4). Local is the CPU core attached here. |
| **Packet / flit** | A message is a *packet*. It is chopped into 32-bit *flits* — the amount that crosses a link in one cycle. |
| **Wormhole switching** | A packet travels like a train. The HEAD flit carries the address and reserves the route; BODY flits follow; the TAIL releases it. |
| **Wormhole lock** | The register that remembers the head's direction so body flits reuse it. Without it a packet splits across two output ports. |
| **Clock enable** | The flip-flop's "hold" pin. When low, the register keeps its value instead of reloading. On FPGA this is how you stop registers toggling — you cannot gate the clock itself. |
| **Peek port** | A combinational view of the flit at the front of the FIFO, so routing can read the address *before* the flit is dequeued. |
| **Traffic monitor** | The eyes. Measures three local things per port: how full, how long waiting, how crowded the requested exit is. |
| **Traffic score** | Those three measurements combined into one 8-bit number, 0 to 255. |
| **Classifier** | The brain. Turns the score into LOW / MEDIUM / HIGH, which selects the arbitration policy. |
| **Starvation override** | A separate hard rule. Any port waiting 200 cycles forces HIGH mode regardless of score. |
| **Arbitration** | Choosing which input wins an output port when several want it. |
| **Contention** | How many inputs want the same output this cycle. |

**The one sentence that carries the project:**

> Three local measurements become one score, and the score decides which
> arbitration policy the router uses this cycle.

---

# 2. The flit, and every parameter

```
 31    30   29    28   27    26   25                                         0
┌─────────┬──────────┬──────────┬──────────────────────────────────────────┐
│  TYPE   │  DEST_X  │  DEST_Y  │                 PAYLOAD                  │
│ (2 bits)│ (2 bits) │ (2 bits) │                (26 bits)                 │
└─────────┴──────────┴──────────┴──────────────────────────────────────────┘
```

| Type | Code | Meaning |
|---|---|---|
| `FT_HEAD` | 00 | first flit; carries the address; takes the lock |
| `FT_BODY` | 01 | payload only; follows the lock |
| `FT_TAIL` | 10 | payload only; releases the lock |
| `FT_SINGLE` | 11 | a complete one-flit packet; carries the address, never locks |

Coordinates are 2 bits each because the mesh is 4 x 4 — values 0 to 3.

### Parameters, and which are choices

Knowing which numbers are **forced** and which are **chosen** is itself a
good answer. Most of yours are forced.

| Parameter | Value | Forced or chosen |
|---|---|---|
| `N_PORTS` | 5 | forced by the topology — four neighbours plus local |
| `DATA_W` | 32 | chosen; matches the core word width |
| `FIFO_DEPTH` | 8 | **chosen** — defend it, see Section 7 |
| `PTR_W` | 3 | forced: log2(8) |
| `CNT_W` | 4 | forced: must hold 0..8 inclusive, which is 9 values |
| `COORD_W` | 2 | forced by a 4 x 4 mesh |
| `NOC_DIR_W` | 3 | forced: five directions need more than 2 bits |
| `SCORE_W` | 8 | chosen |
| `CONT_W` | 3 | forced: contention ranges 0..5 |
| `WAIT_W` / `WAIT_MAX` | 8 / 255 | chosen |
| `W_OCC`,`W_WAIT`,`W_CONT` | 3, 2, 3 | **chosen**, and constrained: they must sum to 8 |
| `SCORE_SHIFT` | 3 | forced: log2(3+2+3) |
| `TH_LOW`, `TH_HIGH` | 64, 128 | **chosen**, provisional — to be swept |
| `WAIT_PANIC` | 200 | **chosen**, provisional |
| `AGG_MAX` | 1 | **chosen**: maximum, not mean |

**Why the weights must sum to 8.** After weighting you divide by the total
to get back to 0..255. Division is expensive in hardware. A total of 8
makes it a three-bit right shift, effectively free. So changing one weight
means changing another.

**The direction codes are not free to change.** `DIR_N=0, DIR_S=1, DIR_E=2,
DIR_W=3, DIR_L=4`. The direction code *is* the output port index — `req_gen`
sets `request_matrix[i*5 + dir]`. Renumbering them renumbers every output
port in the router.

---

# 3. Every file in the presentation scope

### `rtl/params.vh`
Single source of truth. Every constant lives here and nothing is
hard-coded elsewhere, so a depth or threshold sweep is a one-line change.
Must be set to file type **Verilog Header** in Vivado.

### `rtl/fifo_ce.v` — input buffer
32 bits wide, 8 deep, one per input port. A circular buffer: two pointers
and an occupancy counter.

- **Why an explicit counter, not a pointer comparison.** With 3-bit
  pointers, write == read means both empty *and* full — ambiguous. And the
  counter is the occupancy signal the monitor needs anyway.
- **Peek port** (`head_flit`, `head_valid`): a combinational view of
  `mem[rptr]`, so routing can read the address before the flit leaves.
  Required because routing must happen *before* arbitration, which happens
  before dequeue.
- **`USE_CE` parameter**: one source file builds two variants. With CE the
  32-bit output register loads only on a real read; the baseline reloads it
  every cycle. That is the power experiment, and it differs in exactly one
  thing.

### `rtl/xy_route.v` — route computation
Purely combinational.

```
dest_x > cur_x            -> EAST
dest_x < cur_x            -> WEST
dest_x = cur_x, dy > cy   -> NORTH
dest_x = cur_x, dy < cy   -> SOUTH
both equal                -> LOCAL
```

X is fully resolved before Y. That removes the Y-to-X turns, so the channel
dependency graph has no cycle, and deadlock requires a cycle.

### `rtl/port_route.v` — wormhole lock
Wraps `xy_route`. Latches the head's direction, replays it for body and
tail flits, releases on tail. Also raises `proto_err` if a body arrives
with no head — a verification aid that turns a silent corruption into a
visible signal.

### `rtl/req_gen.v` — request matrix
Five directions in, one 25-bit matrix out. `bit[i*5 + j] = 1` means input
i wants output j. Reading a **row** tells you what an input wants; reading
a **column** tells you how many inputs want that output — which is the
contention signal, for free.

### `rtl/traffic_monitor.v` — the sensing layer
Three measurements per port, all **local** to this router:

1. **Occupancy** — the FIFO count, 0..8.
2. **Waiting time** — an 8-bit saturating counter. It increments on a cycle
   where the port had a pending request and was *not* granted; it clears on
   a grant, and also clears when the port has nothing to send. So an idle
   port reads 0, not a rising number: it measures *frustrated* waiting, not
   idleness.
3. **Contention** — the column sum of the request matrix for the output
   this port is asking for.

Each is normalised to 0..255, then combined:
`score = (3·O + 2·W + 3·C) >> 3`.

The waiting counter **saturates at 255 and holds**. A counter that wrapped
to zero would make the oldest packet in the router look like the youngest.

### `rtl/classifier.v` — the decision
Takes the **maximum** of the five port scores, because backpressure starts
at the single worst-loaded port and a mean would average it away.

```
score <= 64    -> LOW      round-robin
score <= 128   -> MEDIUM   occupancy-aware round-robin
score >  128   -> HIGH     age + congestion weighted
```

Plus the **starvation override**: any port past `WAIT_PANIC` forces HIGH
regardless of score. Two mechanisms, deliberately separate — see Section 7.

---

# 4. Running it

**One simulation for the presentation: `tb_ctrl_chain`.**

It wires the five stages together and pushes real flits through, so the
whole control path appears in one table.

**Use the method you have already rehearsed.** In Vivado:

1. Sources → Simulation Sources → right-click `tb_ctrl_chain` → Set as Top
2. Run Simulation → Run Behavioral Simulation
3. Click the **Tcl Console** tab

Do not improvise a command-line invocation on the day. A batch script or a
raw `xvlog`/`xelab` sequence may work on your machine and fail on the
presentation machine, and you will be debugging in front of the panel.

**Present the console, not the waveform.** A table with column headings
explains itself; a waveform needs five minutes you do not have. Keep a
waveform open in a second tab only in case someone asks.

**Before the day:** run every testbench once, save each console into
`results/`, and screenshot the chain output. If the live run fails you show
the saved file and continue.

---

# 5. Reading the output, stage by stage

### Cycle 1 — one flit, routed

> "Our router sits at (0,1). The Local core injects a flit for node (2,1).
> The FIFO buffers it, and the peek port shows the head flit to the routing
> logic without dequeuing it. Destination X is 2, our X is 0, so the flit
> must go EAST. That decision has already become an entry in the request
> matrix. One flit, nothing waiting — the router classifies this as LOW."

### Cycle 2 — contention appears by itself

> "North now injects for node (3,1), which also needs EAST. Contention on
> both ports rises to 2. Nobody told the router this — it fell out of the
> request matrix, two entries in the same column."

**This is the best moment in the demo. Pause on it.**

### Cycle 4 — three directions at once

> "West injects for (0,3): the X coordinate already matches, so it moves in
> Y — NORTH. East injects for (0,1), which is where we are, so that flit
> has arrived — LOCAL. Four ports active, three different exits."

Note that South stays at zero throughout. If asked: an idle port reads
zero because the counter measures frustrated waiting, not idleness.

### Buffers full — HIGH on score alone

> "We keep injecting. Buffers reach eight, waiting counters climb, and the
> score crosses 128 — the router escalates to HIGH by itself. Note the
> starvation override has *not* fired. It reached HIGH on the score alone.
> These are two independent mechanisms."

### Past 200 cycles — the override

> "Now nothing is ever served, because there is no arbiter in this chain.
> At 200 cycles of denial the hard override fires and forces HIGH whatever
> the score says. The score is a performance heuristic and can be outvoted;
> the override cannot. That is what makes freedom from starvation a
> guarantee rather than a hope."

> "And the waiting counters have stopped at 255 rather than wrapping."

---

# 6. Slide-by-slide speaking notes

| Slide | Say |
|---|---|
| Title | "We are presenting the control path of a low-power traffic-adaptive NoC router, targeting Basys-3." |
| Feedback response | "Four points were raised last time. Title corrected, the flowchart redrawn as a block diagram, the paper labels removed, and we carried out the literature check you asked for — which is on slide 6." |
| Introduction | "A NoC replaces the shared bus. The router is the building block, and where latency and power are actually paid." |
| Flit format | "32 bits: two type bits, two coordinates, 26 bits of payload. Only head flits carry an address — which is why the wormhole lock exists." |
| Motivation | "Round-robin is fair but blind to need. A nearly-full buffer is served at the same rate as an empty one, so congestion spreads even though every decision was fair." |
| Literature | "Adaptive arbitration is not new. What we could not find is this specific combination." |
| Objectives | "Sub-objectives 1 to 3 are implemented and verified. Integration and measurement remain." |
| Architecture | "Left column moves the packet, right column decides what the left column does. Our contribution is entirely in the right column." |
| Adaptive scheme | "Three measurements, one score, three policies — plus a separate hard override for starvation." |
| Design choices | "Each of these is a decision with a planned measurement behind it, not an assertion." |
| Implementation | walk the module table; do not read it aloud |
| Verification | "Reference model first, then RTL, then a self-checking testbench, then seeded bugs to prove the test detects faults." |
| Results | "Functional simulation only. No performance or power number is claimed." |
| Defects found | "Three defects, and the third is the interesting one." |
| Work to be done | "Integration, traffic generators, synthesis, then measurement." |

---

# 7. Questions you will be asked

**"Why test blocks individually rather than the whole router?"**
> Each block is verified against an independent reference model before
> integration, and today we also showed the control path running end to end.
> One defect we found — a pointer lagging by one cycle — produced no error
> and no failing top-level test, only a quietly halved throughput. A
> whole-router test would probably have accepted it.

**"Why a FIFO depth of 8?"**
> Flow control sets a floor: the buffer must cover the round-trip credit
> latency or the link stalls with no congestion at all. Depth 4 also makes
> occupancy almost binary once packets span several flits, which destroys
> the graded signal our monitor depends on. Depth 16 roughly doubles buffer
> power for latency gains that have already flattened. It is a parameter,
> and we will sweep 4, 8 and 16 and justify it with data.

**"Why not adaptive routing?"**
> Two reasons. Adapting the path would make any latency improvement
> ambiguous — we could not tell whether the gain came from the route or the
> arbitration. And deterministic XY gives deadlock freedom structurally,
> with no extra hardware.
>
> *Careful:* do **not** say adaptive routing is inherently deadlock-prone.
> Deadlock-free adaptive routing exists — the turn model, odd-even, Duato's
> protocol. The honest reason is attribution and simplicity, not that
> adaptive routing cannot be made safe.

**"Does the score overflow?"**
> No. The weights sum to 8 and each input is normalised to 0..255, so the
> maximum pre-shift sum is 8 x 255 = 2040, and the three-bit shift brings
> that to exactly 255. It fits the 8-bit score by construction.

**"What if an empty buffer waits a long time?"**
> Its score stays low — occupancy and contention are both near zero. In
> fact the waiting term alone contributes at most 63, which is below the
> LOW threshold of 64, so waiting time by itself could never change the
> mode. That is precisely why fairness has its own mechanism: the 200-cycle
> override, outside the score entirely.

**"Is the traffic classifier new?"**
> No. Classifying congestion into discrete levels by threshold is
> established — it appears in the literature and in patents, usually
> thresholding buffer occupancy. What we have not found is a classifier
> over a *composite* of occupancy, waiting time and contention, used to
> select between three distinct arbitration policies, with a separate hard
> override for starvation.

**"What is your contribution?"**
> The combination and the measurement, not the concept. Buffer-aware
> arbiters have been published since at least 2009, and clock-gated
> round-robin arbiters for NoC routers have recent FPGA work behind them.

**"Does the router work?"**
> Eleven blocks are verified individually and the control path runs end to
> end in simulation. Integration into a top-level router is the next task.
> We are not claiming a working router today.

**Anything you cannot answer:**
> "I don't have that number yet — we will have it after synthesis."
> That is a complete answer. Do not guess and do not invent a figure.

---

# 8. Claims to avoid — read this twice

Everything above is defensible. These are not.

### Do not say "conventional FIFOs waste power every cycle"

They do not. A FIFO written the normal way — `if (do_wr) mem[wptr] <= din;`
— already has clock enables **inferred automatically** by synthesis. If you
claim otherwise, the answer is "no, the tool does that for you," and your
whole power argument looks naive.

What is actually true: **our baseline variant** deliberately reloads the
32-bit output register every cycle so there is something real to compare
against. The saving is in that register and the logic downstream of it.

Say: *"Our baseline reloads the output register every cycle; the
clock-enabled version loads it only on a real read. The difference is
switching activity on the widest bus in the router."*

### Do not say clock enable "switches off the clock"

On an FPGA the clock net still reaches every flip-flop. Clock enable gates
the D-to-Q update, not the clock. Artix-7 has no clock-gating cells, which
is exactly why we use the flip-flop's CE pin. Claiming you gated the clock
is wrong and easy to catch.

### Do not quote any performance or power number

You have measured none. Not latency, not throughput, not power, not Fmax,
not LUT count. One invented figure costs you the credibility that
everything else earned.

### Do not say "the router works"

Eleven blocks are verified individually. `router_top` does not exist.
Say *"eleven blocks are verified and the control path runs end to end;
integration is next."*

### Do not say the classifier, or adaptive arbitration, is new

Covered in Section 7. Claim the combination, never the concept.

### Do not use the word "proposed"

Evaluation-I specifically raised this. The work is an implementation and
comparative evaluation study.

---

# 9. Numbers to verify before you present

**Do not put a number on a slide that you have not personally seen printed.**

| Thing to check | How |
|---|---|
| Total check count | run every testbench, add up the "checks run" lines |
| Each individual count | write it down as you go |
| `tb_ctrl_chain` output | screenshot it |

If any tool or teammate hands you a total — 368, 474, anything — **verify it
yourself before it goes on a slide.** Check counts changed several times as
testbenches were revised, and a number you cannot reproduce live is worse
than no number at all.

The safe form is: *"we ran nine testbenches; all pass with zero errors"* and
let the slide carry the per-module detail.

---

# 10. If something goes wrong

| Problem | What to do |
|---|---|
| Simulation will not launch | Open the saved console from `results/`. "Here is yesterday's run." Move on. Do not debug live. |
| A slide number differs from the live output | "The slide is from an earlier run; the live result is correct." Move on. |
| Asked for a number you do not have | "I don't have that yet — it comes after synthesis." |
| Asked something you do not understand | "I'd rather not guess — can I come back to you on that?" This is always better than inventing. |
| You lose your place | Return to: *three measurements become one score, and the score picks the arbitration policy.* Everything reconnects from there. |

---

# 11. Final checklist

**Two days before**
- [ ] Run all nine testbenches, save each console into `results/`
- [ ] Write down every check count; update the results slide
- [ ] Run `tb_ctrl_chain` and screenshot the console
- [ ] Do the seeded-bug run once, note the date

**The day before**
- [ ] Read Section 5 out loud, twice — silent reading is not rehearsal
- [ ] Each presenter can answer Section 7 for their own slides
- [ ] Deck on laptop, on USB, emailed, and exported as **PDF**
- [ ] Agree who says what, and who takes questions

**On the day**
- [ ] Open Vivado and set `tb_ctrl_chain` as top *before* the panel arrives
- [ ] Have `results/` open in a second window
- [ ] Say the honest scope in the first two minutes, before anyone asks

---

# 12. What to say in the first two minutes

Getting this right sets the tone for everything after.

> "At Evaluation-I you raised four points. The title is corrected, the
> flowchart is redrawn as a block diagram, the paper labels are removed,
> and we carried out the literature check you asked for — the result is on
> slide 6, and it went against us, so we have dropped the novelty claim.
>
> Today we are presenting the complete control path: buffering, routing,
> request generation, traffic sensing and classification. Eleven modules
> are implemented and verified individually, and we will show the control
> path running end to end in one simulation.
>
> We are not claiming a working router today — integration is the next
> task. And we have no performance or power numbers yet, because we have
> not measured any."

Saying all of that before anyone asks is the strongest opening available to
you. It costs ninety seconds and removes every trap in the room.

---

# 13. Verification breakdown — what each testbench proves

Use this when asked "how do you know it works". Give the *property*, not the
count — the count only matters once someone knows what is being counted.

### What a self-checking testbench is

Instead of reading a waveform and deciding it looks right, the testbench
holds an expected value and compares:

```
    if (got !== expected) begin
        errors = errors + 1;
        $display("FAIL ... got %0d, expected %0d", got, expected);
    end
    checks = checks + 1;
```

At the end it prints PASS only if `errors` is zero.

**Where the expected values come from** — this is the part worth saying:
each module was modelled in Python first, and the expected values in the
Verilog come from that model. If the expected values were derived from the
design under test, the testbench could only confirm that the design does
what it does.

Note `!==` rather than `!=`: in Verilog `!=` returns unknown if either side
contains X, so a comparison could itself be unknown. `!==` compares exactly.

### fifo_ce — ordering, flags, pointers, clock enable

| Test | What it proves |
|---|---|
| reset state | pointers and counter initialise |
| fill to 8 | count increments correctly; `full` asserts at exactly 8 |
| write when full | the illegal write is dropped, not queued — the FIFO cannot be corrupted from outside |
| drain in order | data emerges strictly first-in-first-out |
| read when empty | count cannot go below zero |
| wraparound | pointers return from 7 to 0 without disturbing order |
| **offset wraparound** | push 5, pop 3, push 5 — the write pointer crosses the array end while the read pointer sits mid-array. **This is the one that catches real bugs**; a naive wrap passes the simple test and fails this |
| simultaneous read and write | count stays flat — one in, one out. Get this wrong and count drifts until the FIFO lies about being full |
| clock-enable hold | with `USE_CE=1`, `dout` holds across idle cycles instead of reloading |
| peek port | looking at the head does not change the count; the flit you saw is the flit you get |
| reset mid-flight | reset clears all state with data queued |

### xy_route — exhaustive

Every router position (16) against every destination (16) = **256
combinations**, plus two ordering checks. Exhaustive is possible because the
input space is tiny, and it is strictly stronger than sampling: no corner
case is left untested.

The two ordering checks are the important ones — from (0,0) to (3,3) the
first hop must be EAST, not NORTH, because X is resolved before Y. That
property is what makes the routing deadlock-free.

### port_route — the wormhole lock

The body and tail flits in this test carry payloads that **decode to a
different destination**. If the lock failed and they were re-routed, they
would go to LOCAL instead of EAST and the test would fail loudly.

That is the difference between a test that could pass by accident and one
that cannot. Also checks: a second packet routes fresh rather than
inheriting the first packet's lock; a single-flit packet never locks; an
orphan body flit raises `proto_err`.

### req_gen — the request matrix

Bit alignment, one-hot rows, column sums (which are the contention signal),
validity masking, and the worst case where all five inputs want the same
output.

### traffic_monitor + classifier

The two scenarios that matter:

**One hot port among idle ones** — demonstrates why aggregation is the
maximum and not the mean. A router with one port about to overflow and four
idle ports is in trouble; a mean would average that away.

**Starvation** — at 50 cycles of denial the score alone has not reached
HIGH. Past `WAIT_PANIC` the class is HIGH while the *score has barely
moved*. That is the fairness mechanism working independently of the
heuristic, and it is the strongest single result you have.

Also: the wait counter saturates at 255 and holds rather than wrapping.

### tb_ctrl_chain — the integration

Five modules wired together with real flits injected. Every stage is driven
by the stage before it. Shows routing, contention detection, autonomous
escalation LOW → MEDIUM → HIGH, and the override firing — in one table.

---

# 14. Two things NOT to claim about verification

### Do not say "100% verification" or "100% coverage"

Four hundred checks is not 100% of anything. Coverage is a measured
quantity — statement, branch, toggle, functional — and you have not
measured it. If you say 100%, the next question is "100% of what?" and
there is no answer.

Say instead: *"every module has a self-checking testbench, routing is
verified exhaustively, and we have demonstrated that the testbenches detect
seeded faults."* All three are true and all three are stronger than a
percentage you cannot defend.

### Do not overstate what the testbenches contain

It is accurate to say expected values come from an independent Python
reference model. It is **not** accurate to say every testbench contains a
golden model that compares on every clock cycle — checks happen at defined
points, not continuously, and most expected values are literals derived
from the model rather than computed live.

The honest version is better anyway: *"expected values come from a model
written independently of the RTL."*

---

# 15. Before you put any count on a slide

Check counts have changed repeatedly as testbenches were revised. A number
you cannot reproduce live is worse than no number.

| Testbench | If your copy reports... | ...then |
|---|---|---|
| `tb_fifo_ce` | 67 | it predates the peek-port tests. The RTL has `head_flit` but the testbench is not exercising it |
| `tb_req_gen` | 16 | it predates the printed-matrix rewrite |
| `tb_traffic_monitor` | 19 | it predates the staged saturation fix — and the pre-fix file had a genuine failing check at 19, so 19-with-zero-errors needs explaining |
| `tb_ctrl_chain` | 12 | it predates the saturation check added on the 26th |

None of this makes the design wrong. It means some testbenches are older
than the RTL they are testing, which is a different and smaller problem —
but it does mean **run them all yourself and use your own numbers.**

---

# 16. The base architecture — full detail

The slides carry one line about this. Everything you might be asked is
here. Read it; do not put it on a slide.

**Source:** M. B. Bhargavi, S. S. Rokkam, V. Srinath, S. Parameswaran and
J. Soumya, "Scalable Network-on-Chip Design for FPGA Implementation,"
*IEEE Access*, vol. 14, pp. 5746-5763, 2026.

## Their router, as described in the paper

Five-port wormhole-switching architecture. Four global links for
inter-router communication; the fifth, local, link connects to the
processing element. Every port is full-duplex.

The input-channel pipeline runs:

```
   FIFO  ->  RCU  ->  IRS  ->  VCA  ->  SA  ->  crossbar  ->  output
```

- **RCU** — Routing Computation Unit, computes the output path
- **IRS** — Input Read Switch, monitors buffer status and decides when a
  flit advances
- **VCA** — Virtual Channel Allocator
- **SA** — Switch Allocator, selects the output port
- On the output channel the Virtual Channel Identifier is updated

Configuration: input-buffered FIFOs, **32-bit flit width**, **credit-based
flow control**, **four virtual channels per port**, **round-robin
arbitration**, XY deterministic routing for mesh. Validated on a Virtex
VC707 with Vivado 2023.2.

Packet structure: one Header Flit, one or more Payload Flits, one Tail
Flit. The header carries **source and destination addresses plus the
VCID**.

## Point-by-point against ours

| | Theirs | Ours |
|---|---|---|
| Ports | five: four links plus PE | same |
| Switching | wormhole | same |
| Flit width | 32 bits | same |
| Buffering | input-buffered FIFOs | same |
| Routing (mesh) | XY deterministic | same |
| Crossbar | driven by the switch allocator | driven by the grant matrix |
| Arbitration | round-robin, fixed | round-robin **as our baseline**, plus two adaptive policies |
| Packet structure | header / payload / tail | same |
| Header contents | source + destination + VCID | **destination only** |
| Virtual channels | four per port, with a VC allocator | **none** |
| Flow control | credit-based | **not yet implemented** |
| Buffer depth | per their configuration table | 8, and to be swept |
| Validation | Virtex VC707 | Basys-3, Artix-7 |

## The three differences, and how to defend each

**No virtual channels.** This is the one a reader of the paper will notice
first, because they have four per port. It is a simplification, not an
oversight. VCs would add a whole VC allocation stage, per-VC buffers and a
considerably larger allocator — and crucially they would make it harder to
attribute a measured improvement to the arbitration policy, which is the
entire point of the study. It is a natural Phase-2 extension.

**Header carries destination only.** They carry source and VCID as well.
We have no VCs so there is no VCID, and a router never needs the source
address to forward a flit — only the destination. Dropping both frees
payload bits and simplifies the header.

**Credit-based flow control is not implemented.** This one is a **genuine
gap, not a design choice**, and you should say so plainly. The `full` flag
from each FIFO is the raw material for backpressure, but the inter-router
handshake does not exist because `router_top` does not exist. It closes
with integration.

Saying "that one is a gap, not a choice" when it is true makes the other
two answers credible. Dressing all three up as deliberate does the
opposite.

## Why we took the organisation from a published design at all

Because the comparison would otherwise be worthless. "Our adaptive arbiter
beats round-robin" only means something if the round-robin baseline is a
real published design rather than a weak one we built ourselves to lose.

That is also the honest answer to "what is actually yours": the sensing
layer, the score, the classifier, the policy selection, the starvation
override, and clock-enable buffering. Not the router skeleton.

## If asked directly: "is this their architecture?"

> The five-port input-buffered wormhole organisation and the XY routing
> come from the reference architecture, deliberately — its round-robin
> arbiter is our baseline, so the comparison is against published work.
> We omit their virtual channels to keep improvements attributable to
> arbitration, and we add the traffic sensing and policy selection, which
> is our contribution.

Do not evade this question. It is entirely normal for a final-year project
to build on a published architecture, and answering it straightforwardly
costs nothing. Evading it, and being found out, costs everything.
