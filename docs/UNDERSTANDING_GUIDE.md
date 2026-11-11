# NoC Router — Understanding Guide

Batch B058 · written against the RTL as it actually exists, not as planned.

**Status honesty.** Six modules exist and are simulated. Three do not exist
yet. Wherever this guide describes something unbuilt it says
**NOT IMPLEMENTED YET** in bold. Nothing here contains invented simulation
numbers — where a result is needed, the guide tells you how to obtain it.

| Module | File | State |
|---|---|---|
| FIFO with clock enable | `fifo_ce.v` | built, 67 checks pass |
| XY route computation | `xy_route.v` | built, 258 checks pass |
| Per-port routing + wormhole lock | `port_route.v` | built, 8 checks pass |
| Request matrix generator | `req_gen.v` | built, checks pass |
| Traffic monitor | `traffic_monitor.v` | built, checks pass |
| Classifier | `classifier.v` | built, tested with the monitor |
| Round-robin arbiter | — | **NOT IMPLEMENTED YET** |
| Occupancy-aware arbiter | — | **NOT IMPLEMENTED YET** |
| Age + congestion arbiter | — | **NOT IMPLEMENTED YET** |
| Arbiter selector | — | **NOT IMPLEMENTED YET** |
| 5 x 5 crossbar | — | **NOT IMPLEMENTED YET** |
| `router_top` integration | — | **NOT IMPLEMENTED YET** |

One more thing to be clear about up front: **the six modules that exist are
not yet connected to each other.** Each has been verified standing alone in
its own testbench. There is no top level. That is a normal way to build,
but it means "the router works" is not yet a true sentence. "Six of the
router's blocks work individually" is.

---

# PART A — THE BIG PICTURE

## A.1 What a router is for

A Network-on-Chip replaces the shared bus between cores on a chip with a
small packet-switched network. Cores sit at the nodes of a grid; routers
sit between them and pass packets along.

Your router is one node of a 2D mesh. It has five ports:

```
                        NORTH
                          |
                          v
                   +-------------+
          WEST --> |             | --> EAST
                   |   ROUTER    |
          EAST --> |    (x,y)    | --> WEST
                   +-------------+
                     ^        |
                     |        v
                  SOUTH    LOCAL  <--> the core attached to this node
```

Four ports face the four neighbouring routers. The fifth, **Local**, faces
the processing element (PE) at this node — that is where packets are born
and where they die.

Every port is bidirectional: it has an input side (flits arriving) and an
output side (flits leaving). When this guide says "input port 2" it means
the East *input* — flits that arrived *from* the east.

## A.2 The single most important distinction: data path vs control path

Everything in this project falls into one of two categories, and confusing
them is the main reason the design looks complicated.

### DATA PATH — carries the packet itself

```
   flit in --> FIFO --> (head flit) --> crossbar --> flit out
     32 bits         32 bits                32 bits
```

The data path is wide (32 bits), simple, and does almost nothing clever.
It stores flits and moves them. It has no opinions.

### CONTROL PATH — decides what the data path does

```
   FIFO count ----+
   request matrix-+--> TRAFFIC MONITOR --> score --> CLASSIFIER --> class
   grant ---------+                                                   |
                                                                      v
   head flit --> XY ROUTE --> direction --> REQ GEN --> requests --> ARBITER
                                                                      |
                                                                      v
                                                                    grant
                                                                      |
                                              controls the crossbar <-+
```

The control path is narrow (a few bits per signal), and it is where all
the intelligence of your project lives. It never touches packet payload.

**Why this matters for your viva.** When someone asks "what is your
contribution", the answer is entirely in the control path — specifically
the traffic monitor, the classifier, and the arbiter selection. The data
path is standard and you should say so. Claiming novelty in the data path
would be wrong and easy to disprove.

A second reason it matters: the two paths have completely different design
pressures. The data path is wide, so it dominates **power** — that is why
the clock-enable experiment lives in the FIFO's 32-bit output register.
The control path is narrow but deep in logic, so it dominates **timing** —
that is why the adaptive arbiter is the thing most likely to become your
critical path.

## A.3 How the blocks fit together

```
   ==================== DATA PATH (32 bits wide) ====================

   in[0] -> [ fifo_ce ] -+--------------------------> [ crossbar ] -> out
   in[1] -> [ fifo_ce ] -+                          ^  NOT BUILT
   in[2] -> [ fifo_ce ] -+  (five instances)        |
   in[3] -> [ fifo_ce ] -+                          |
   in[4] -> [ fifo_ce ] -+                          |
                |    |                              |
      count[3:0]|    | head flit                    | grant_matrix[24:0]
                |    v                              |
   ============ | ===== CONTROL PATH (a few bits) ==|====================
                |    [ port_route ] x5              |
                |          | dir[2:0], dir_valid    |
                |          v                        |
                |    [ req_gen ]  x1                |
                |          | request_matrix[24:0]   |
                |          +----------+             |
                v                     v             |
        [ traffic_monitor ] x1 <------+             |
           |    |    |    |                         |
        occ wait cont score[7:0] x5                 |
           |    |    |    |                         |
           |    |    |    v                         |
           |    |    | [ classifier ] x1            |
           |    |    |      | traffic_class[1:0]    |
           v    v    v      v                       |
          [ three arbiters + selector ]  ------------
                  NOT IMPLEMENTED YET
```

Notice the loop: `grant` comes out of the arbiter and goes *back into* the
traffic monitor (to clear the waiting counter). That is a feedback loop,
and it is legal only because `wait_cnt` is a **register** — the loop is
broken by a clock edge. If the wait counter were combinational you would
have an unsynthesisable combinational loop. Worth knowing; it is a good
answer if an evaluator asks whether the feedback is a problem.

## A.4 30-second version

> This is a five-port NoC router for a 2D mesh. Flits arrive at five input
> buffers. XY routing decides which output each packet needs, and those
> five decisions become a 25-bit request matrix. In parallel, a traffic
> monitor measures how full each buffer is, how long each has waited, and
> how many inputs are competing for the same output. Those three
> measurements become an 8-bit score per port, which a classifier reduces
> to one of three traffic modes. The mode selects which of three
> arbitration policies resolves the contention this cycle, and the winning
> grants drive a 5x5 crossbar. Separately, the buffers use clock enable so
> idle ports do not burn dynamic power.

---

# PART B — PARAMETERS AND CONSTANTS

## B.1 First: `define` vs parameter vs localparam vs wire vs reg

These five words get confused constantly. Here is the distinction, with
examples from your own files.

| Thing | When is it fixed | Scope | Is it hardware? |
|---|---|---|---|
| `` `define `` | before compilation | whole compilation, global | no — text substitution |
| `parameter` | at instantiation | one module, overridable | no — sets sizes |
| `localparam` | at compile | one module, NOT overridable | no |
| `wire` | continuously, at runtime | one module | yes — a physical connection |
| `reg` | at a clock edge (usually) | one module | yes — usually a flip-flop |

**`` `define `` is text substitution.** When you write `` `DATA_W `` the
preprocessor literally replaces it with `32` before the compiler sees it.
That is why it is global and why redefining one gives a "macro redefined"
warning. All of `params.vh` is `` `define ``.

**`parameter` sets a module's shape and can be overridden per instance.**
In `fifo_ce.v` you have `parameter USE_CE = 1`. That is why
`tb_fifo_ce` can create `fifo_ce #(.USE_CE(0)) dut_base` — the same module
built two different ways. This is the mechanism your entire power
experiment rests on.

**`wire` is a connection.** It has no memory. It is driven continuously by
whatever is on the other end. `assign full = (cnt == DEPTH);` means full is
*always* equal to that comparison, updating instantly.

**`reg` usually becomes a flip-flop** — something that holds a value
between clock edges. `wptr`, `rptr`, `cnt` and `wait_cnt` are regs.

Careful: `reg` does **not** always mean a flip-flop. If a `reg` is only
assigned inside `always @*` it becomes combinational logic, not storage.
`dir` in `xy_route.v` is declared `output reg` but contains no memory at
all — it is pure combinational logic. The rule is not the keyword, it is
**which kind of always block assigns it**:

- `always @(posedge clk)` -> flip-flops (sequential)
- `always @*` -> combinational logic (no storage)

That distinction is worth having ready; evaluators like asking it.

## B.2 Why `params.vh` exists

Verilog has no built-in way to share constants between files. Without a
header you would write `32` in nine modules and change eight of them when
the tenth needed updating.

The include guard:

```
`ifndef NOC_PARAMS_VH
`define NOC_PARAMS_VH
    ...
`endif
```

`fifo_ce.v` includes params.vh and so does `tb_fifo_ce.v`. During one
compilation the text therefore arrives twice. The guard means "if this
symbol already exists, skip the whole file", so the second arrival does
nothing. Without it you get a redefinition warning on every constant.

`NOC_PARAMS_VH` is the guard itself. It is the one macro in the file that
is not a project parameter.

## B.3 Every parameter in your `params.vh`

### Datapath group

| Parameter | Value | Meaning | Used in | If you change it |
|---|---|---|---|---|
| `DATA_W` | 32 | flit width in bits | `fifo_ce`, `port_route`, `xy_route` | every datapath bus and the crossbar widen; power rises roughly proportionally |
| `FIFO_DEPTH` | 8 | flits stored per input buffer | `fifo_ce` | see Part Q — this is the depth sweep |
| `PTR_W` | 3 | pointer width, log2(DEPTH) | `fifo_ce` | must always equal log2(FIFO_DEPTH) or the wraparound breaks |
| `CNT_W` | 4 | occupancy width | `fifo_ce`, `traffic_monitor` | must hold 0..DEPTH *inclusive*, so log2(DEPTH)+1 |

**Why `CNT_W` is 4 and not 3.** The count must represent nine distinct
values — 0 through 8 inclusive. Three bits only reach 7. This is a classic
off-by-one; if you had used 3 bits, a full FIFO would report 0 and the
`full` flag would never assert.

**Viva answer for DATA_W = 32:** "32 bits matches the natural word width of
the attached core, and keeps the 5x5 crossbar at a size that routes
comfortably on the Artix-7. It is a parameter, so it can be swept."

### Topology group

| Parameter | Value | Meaning | Used in |
|---|---|---|---|
| `N_PORTS` | 5 | N, S, E, W, Local | `req_gen`, `traffic_monitor`, `classifier` |
| `COORD_W` | 2 | bits per coordinate | `xy_route`, `port_route` |
| `NOC_DIR_W` | 3 | bits to encode a direction | `xy_route`, `port_route`, `req_gen` |

**Why 5 ports:** four mesh neighbours plus the local core. This is the
standard 2D-mesh router degree and it comes from the topology, not from a
free choice.

**Why COORD_W = 2:** two bits address 0..3 in each dimension, so the mesh
can be up to 4x4 = 16 nodes. Your Phase-1 claim is about one router, so
this only bounds what Phase-2 could scale to.

**Why NOC_DIR_W = 3:** five directions need at least 3 bits (2 bits only
reach 4 values). Codes 5, 6, 7 are unused — `req_gen` explicitly guards
against them with `(d < N_PORTS)`.

Note the odd name. It is `NOC_DIR_W` and not `DIR_W` because `DIR_W` is
already taken by the West direction encoding. Two macros cannot share a
name; this actually caused a compile failure earlier in the project.

### Direction encoding — and the contract attached to it

```
`define DIR_N  3'd0      `define DIR_W  3'd3
`define DIR_S  3'd1      `define DIR_L  3'd4
`define DIR_E  3'd2
```

**The contract: the direction code IS the output port index.** `req_gen`
sets `request_matrix[i*5 + dir]`, so column `dir` of the matrix is output
port `dir`. The crossbar, the arbiters and the contention monitor all
inherit that numbering.

Consequence: these five values are not free to change. Renumbering them
silently renumbers every output port in the router. If your teammate's
files use a different encoding (LOCAL=0, NORTH=1, ...), the two cannot be
mixed — every module must use this one file.

### Flit format group — see Part C

`FT_HEAD`, `FT_BODY`, `FT_TAIL`, `FT_SINGLE` are the four flit types.
`FLIT_TYPE`, `FLIT_DX`, `FLIT_DY`, `FLIT_PAY` are accessor macros so no
module hard-codes bit positions.

**`FLIT_PAY` is DEFINED BUT NOT USED YET.** Nothing currently reads the
payload, which is correct — a router forwards payload without inspecting
it. It will be used by the traffic generators and the checking logic in
the full-router testbench.

### Traffic monitor group

| Parameter | Value | Meaning | Used in |
|---|---|---|---|
| `SCORE_W` | 8 | traffic score width | `traffic_monitor`, `classifier` |
| `CLASS_W` | 2 | traffic class width | `classifier` |
| `CLS_LOW` / `CLS_MED` / `CLS_HIGH` | 00 / 01 / 10 | the three modes | `classifier` |
| `WAIT_W` | 8 | waiting counter width | `traffic_monitor` |
| `WAIT_MAX` | 8'hFF = 255 | saturation value | `traffic_monitor` |
| `CONT_W` | 3 | contention count width | `traffic_monitor` |

**Why WAIT_MAX exists at all.** The counter must stop at 255 rather than
wrap to 0. A wrapping counter would turn the oldest packet in the router
into the apparently youngest, which is precisely the starvation the whole
mechanism exists to prevent. This is a one-line detail with a large
consequence, and it is a very good thing to be able to explain.

**Why CONT_W = 3:** contention ranges 0..5, needing 3 bits.

### Score arithmetic group

| Parameter | Value | Meaning |
|---|---|---|
| `W_OCC` | 3 | weight on occupancy |
| `W_WAIT` | 2 | weight on waiting time |
| `W_CONT` | 3 | weight on contention |
| `SCORE_SHIFT` | 3 | log2(3+2+3) = log2(8) |

**Why the weights sum to 8.** After weighting you must divide by the sum
of the weights to get back onto the 0..255 scale. Division is expensive in
hardware. If the weights sum to a power of two the division becomes a
right shift — one wire rename, essentially free. So the constraint is:
if you change one weight you must change another to keep the sum at 8.

This is a genuinely good hardware-design detail to volunteer in a viva.

### Classifier thresholds

| Parameter | Value | Meaning |
|---|---|---|
| `TH_LOW` | 64 | score <= 64 -> LOW |
| `TH_HIGH` | 128 | score <= 128 -> MEDIUM, above -> HIGH |
| `AGG_MAX` | 1 | 1 = aggregate five scores by maximum; 0 = by mean |

**These thresholds are starting points, not established values.** Say so.
The correct answer to "why 64 and 128" is "they are design parameters to be
fixed by a simulation sweep; we present them as parameters precisely so
they cannot be accused of being tuned to one favourable case."

### Starvation override

| Parameter | Value | Meaning |
|---|---|---|
| `WAIT_PANIC` | 200 | wait cycles after which HIGH mode is forced regardless of score |

Why this is separate from the score is explained fully in Part I. Short
version: the weighted score is a performance heuristic and can be
outvoted; fairness needs a mechanism that cannot be.

## B.4 Parameters at a glance for the viva

- **Fixed by the topology, not chosen:** `N_PORTS` = 5.
- **Fixed by arithmetic, not chosen:** `PTR_W`, `CNT_W`, `CONT_W`,
  `NOC_DIR_W`, `SCORE_SHIFT`. Each follows from another parameter. If
  asked "why 4 bits for count", the answer is "0..8 inclusive is nine
  values, which needs 4 bits" — not a preference.
- **Genuine design choices, defend with measurement:** `FIFO_DEPTH`,
  `DATA_W`, the three weights, both thresholds, `WAIT_PANIC`, `AGG_MAX`.

Knowing which of your numbers are forced and which are chosen is itself a
good answer. It shows you know where the real decisions are.

---

# PART C — FLIT AND PACKET FORMAT

## C.1 Packet vs flit

A **packet** is what one core sends to another — a logical message.
A **flit** (flow control digit) is the unit that moves across a link in one
cycle. A packet is cut into flits.

```
   PACKET  =   [ HEAD ] [ BODY ] [ BODY ] [ TAIL ]
                  |        |        |        |
                  +--------+--------+--------+---- each is one 32-bit flit
```

Only the **head** carries the destination address. The body and tail flits
use those same bit positions for payload. This is what makes the wormhole
lock necessary — see Part G.

## C.2 Your exact flit format

```
  bit:  31 30 | 29 28 | 27 26 | 25 ................................ 0
       +------+-------+-------+-----------------------------------+
       | type | destX | destY |            payload                |
       +------+-------+-------+-----------------------------------+
         2 b     2 b     2 b                26 b
```

Types:

```
   00  FT_HEAD     first flit of a multi-flit packet, carries the address
   01  FT_BODY     middle flit, payload only
   10  FT_TAIL     last flit, releases the route
   11  FT_SINGLE   a complete one-flit packet, carries the address
```

One flit is 32 bits = 4 bytes. One FIFO is 8 x 32 = 256 bits = 32 bytes.
Five FIFOs = 160 bytes of buffering per router.

## C.3 Decoding a flit by hand

Take the head flit of a packet destined for node (2,1) carrying payload
0x123456. Build it field by field, top down:

```
  field     bits    value          binary
  -------------------------------------------------------------
  type      31:30   FT_HEAD = 0    00
  destX     29:28   2              10
  destY     27:26   1              01
  payload   25:0    0x123456       00 0001 0010 0011 0100 0101 0110
```

Note the payload is written as a **26-bit** value. 0x123456 only needs 21
significant bits, so the top five are zero. Getting field widths right is
half of reading hardware correctly.

Concatenate all 32 bits:

```
  00 10 01 00 0001 0010 0011 0100 0101 0110
  \/ \/ \/ \____________________________/
  ty dX dY            payload
```

Regroup into nibbles to read it as hex:

```
  0010 0100 0001 0010 0011 0100 0101 0110
    2    4    1    2    3    4    5    6
```

So the flit is **`32'h2412_3456`**.

Decode it back as a check:

```
  0x24123456 = 0010 0100 0001 0010 0011 0100 0101 0110
  bits 31:30 = 00       -> HEAD          correct
  bits 29:28 = 10       -> destX = 2     correct
  bits 27:26 = 01       -> destY = 1     correct
  bits 25:0             -> 0x123456      correct
```

You will never assemble one by hand in practice — in Verilog you write

```
    {`FT_HEAD, 2'd2, 2'd1, 26'h123456}
```

and the tool concatenates it. That is exactly what your testbenches do.
But being able to decode one by hand is what lets you read a waveform: when
you see `2412_3456` on the `dout` bus in Vivado, you can say immediately
that it is a head flit heading for (2,1).

## C.4 Is your implementation packet-level or flit-level?

**Honest answer: flit-level, with packet awareness in one place.**

- `fifo_ce` stores individual flits. It has no idea what a packet is.
- `xy_route` looks at one flit's address fields. No packet concept.
- `port_route` **is** packet-aware — it is the only module that reads the
  type field, and its lock is what makes a sequence of flits behave as one
  packet.
- `req_gen`, `traffic_monitor`, `classifier` all work per flit / per cycle.

So: the data path is flit-level, and packet integrity is enforced by
exactly one small block. That is a normal wormhole-router structure and it
is a good thing to be able to state precisely.

**NOT IMPLEMENTED YET:** nothing currently generates multi-flit packets in
a full-router setting. `tb_port_route` sends a head/body/body/tail
sequence to one port, which is how the lock was verified, but there is no
traffic generator producing streams of packets across five ports. That
comes with the full-router testbench.

## C.5 30-second and 2-minute versions

**30 seconds:** "A packet is split into 32-bit flits. The top two bits say
whether a flit is head, body, tail or a single-flit packet. Only head and
single flits carry the destination coordinates — four bits, two per axis.
The remaining 26 bits are payload, which the router never inspects."

**2 minutes:** add — "Because body and tail flits reuse the address bits
for payload, routing them would send them somewhere meaningless and split
the packet. So `port_route` latches the head's routing decision and
replays it for every following flit until the tail passes, then releases.
That is the wormhole lock, and `tb_port_route` proves it by giving the body
flits payloads that would route to a *different* port if the lock failed."

---

# PART D — THE FIFO (`fifo_ce.v`)

## D.1 What a FIFO is

First In, First Out. Flits come out in the order they went in. Physically
it is a **circular buffer**: eight numbered slots arranged in a ring, with
two pointers walking around it.

```
            wptr (write here next)
             |
             v
     +----+----+----+----+----+----+----+----+
     | 0  | 1  | 2  | 3  | 4  | 5  | 6  | 7  |
     +----+----+----+----+----+----+----+----+
       ^
       |
      rptr (read from here next)
```

Write a flit: store it at `wptr`, move `wptr` one step right.
Read a flit: take it from `rptr`, move `rptr` one step right.
When either pointer passes slot 7 it **wraps** back to slot 0. That is why
it is circular — the slots are reused forever.

## D.2 Signals

| Signal | Dir | Width | Meaning |
|---|---|---|---|
| `clk` | in | 1 | clock |
| `rst` | in | 1 | synchronous reset, active high |
| `wr_en` | in | 1 | "I want to write" |
| `din` | in | 32 | the flit to write |
| `rd_en` | in | 1 | "I want to read" |
| `dout` | out | 32 | flit read out |
| `count` | out | 4 | how many flits are stored, 0..8 |
| `empty` | out | 1 | count == 0 |
| `full` | out | 1 | count == 8 |
| `ce_active` | out | 1 | a real read or write happened this cycle |

Two internal signals matter more than any of these:

```
    do_wr = wr_en AND (NOT full)
    do_rd = rd_en AND (NOT empty)
```

`wr_en` is what the outside world *asks for*. `do_wr` is what *happens*.
A write to a full FIFO is silently dropped; a read from an empty one
returns nothing and moves no pointer. These two lines are what make the
FIFO impossible to corrupt from outside, and the testbench checks both.

## D.3 Why a separate `count` register

You might think you can detect full and empty by comparing pointers. You
cannot, with 3-bit pointers: `wptr == rptr` happens both when the buffer is
completely empty and when it is completely full. The condition is
ambiguous.

Standard solutions are an extra pointer bit, or a counter. This design uses
a counter, and there is a project-specific reason: **`count` IS the
occupancy signal the traffic monitor needs.** You would have to compute it
anyway, so storing it costs nothing extra and saves logic downstream.

That is a good answer if asked "why not compare pointers" — it is not
laziness, the value is needed elsewhere.

## D.4 The read contract — one-cycle latency

```
  cycle T    : you assert rd_en (and empty is 0)
  cycle T+1  : the flit is valid on dout
```

This is a **registered read**. `dout` comes from a flip-flop, not straight
from the memory array, so it appears one cycle after the request.

Every module that consumes the FIFO must respect this. Sampling `dout` at
any other time is not meaningful — and with `USE_CE = 0` versus
`USE_CE = 1` it legitimately shows different values outside the read cycle,
which is the whole point of the experiment.

## D.5 Simultaneous read and write

This is the case people get wrong. In one cycle you can both write a new
flit and read an old one:

```
    do_wr  do_rd    what happens to count
    -----  -----    ---------------------
      0      0      unchanged
      1      0      count + 1
      0      1      count - 1
      1      1      unchanged     <-- one in, one out
```

If the 1/1 case were implemented as "+1 then -1" in two separate statements
the result would be right by luck; implemented as a single `case` it is
right by construction. Get this wrong and `count` slowly drifts away from
reality until the FIFO lies about being full, which then corrupts the
traffic monitor that reads `count`. A subtle bug with a long blast radius.

## D.6 The clock-enable experiment — what actually changes

`USE_CE` is a parameter, so Vivado builds a different circuit for each
value. You saw both in your elaboration log:

```
    Compiling module xil_defaultlib.fifo_ce_default     <- USE_CE = 1
    Compiling module xil_defaultlib.fifo_ce(USE_CE=0)   <- the baseline
```

**What changes:** only the 32-bit output register.

- `USE_CE = 1` loads `dout` **only on a real read**. While the port is
  idle, `dout` holds its previous value and does not toggle.
- `USE_CE = 0` reloads `dout` **every cycle** from the current buffer head,
  so it follows the head continuously.

**What does NOT change:** the memory array, both pointers, the counter, the
full/empty logic, the read contract, or the order flits come out. The two
variants are functionally interchangeable at the interface.

**Why this reduces switching.** `dout` is 32 bits wide and it feeds route
computation and the crossbar. When `dout` changes, all that downstream
combinational logic re-evaluates and toggles too. NoC links are typically
underutilised, so most cycles are idle cycles — and in the CE version those
cycles are silent.

**Why it is a fair comparison.** Same module, same source file, one
parameter. Nothing else differs, so any measured difference is attributable
to the clock enable and nothing else. That is the strongest form this
experiment can take.

## D.7 The honest caveats — read this before you measure

These will be asked, and getting them wrong in public is worse than not
having a number yet.

**Clock enable does not switch off the clock.** On an FPGA the clock net
still toggles at every flip-flop. CE gates the D-to-Q update, not the clock
itself. The saving is in reduced *data* toggling, not clock-tree power.
Claiming you gated the clock on an Artix-7 is wrong and easy to catch.

**A normally-written FIFO already has clock enables.** When you write
`if (do_wr) mem[wptr] <= din;` Vivado infers a CE on those flip-flops
automatically. So if you had made "baseline" mean "a normal FIFO" and
"optimised" mean "the same FIFO with CE added by hand", the two would
synthesise to nearly identical netlists and the power difference would be
noise. That is the trap this design avoids by putting the difference in
the output register, where it is real.

**The saving may still be small.** That is a legitimate result, not a
failure. If it is small, report it and explain why — a small honest number
beats a large unexplained one.

**It only appears in idle cycles.** If your testbench reads every single
cycle, the two variants do identical work and the difference is correctly
zero. Your stimulus must contain realistic idle gaps or you are measuring
nothing.

## D.8 Synchronous or asynchronous?

Both terms come up and they mean different things.

**Clock domains — this FIFO is synchronous.** One `clk` drives both the
write and the read side. An *asynchronous* FIFO has two independent clocks
and needs Gray-coded pointers plus two-flop synchronizers to cross between
them safely. You do not need that because the whole router is one clock
domain. Asynchronous FIFOs appear in NoCs when the design is GALS —
globally asynchronous, locally synchronous — where each tile runs at its
own frequency. That is a legitimate Phase-2 answer, not a Phase-1 one.

**Reset style — this FIFO is synchronous too.** `rst` is tested inside
`always @(posedge clk)`, so it only takes effect on a clock edge. The
asynchronous form would be `always @(posedge clk or posedge rst)`.
Xilinx recommend synchronous reset on 7-series: asynchronous deassertion
is not aligned to the clock, creating recovery/removal timing problems, and
it can block the tools from inferring SRLs and from retiming.

**Why the memory array has no reset.** This looks like an omission and is
not. Resetting a memory array forces Vivado to build it from fabric
flip-flops instead of distributed RAM, wasting LUTs for nothing. Stale data
left in `mem` after reset is unreachable because `count` is 0 and nothing
can be read before something is written. Resetting the pointers and the
counter fully defines the state.

"You forgot to reset your memory" is a classic reviewer question. "We
deliberately did not, so it infers as RAM rather than registers" is a much
better answer than silence.

## D.9 Verification — what each test catches

Your `tb_fifo_ce` runs 67 checks. Here is what each group is for.

| # | Test | Stimulus | Expected | Bug it catches |
|---|---|---|---|---|
| 1 | reset state | assert rst 2 cycles | empty=1, full=0, count=0 | uninitialised pointers |
| 2 | fill to full | 8 writes | count rises 1..8, then full=1 | off-by-one in `full` |
| 3 | overflow ignored | 9th write | count stays 8 | missing `!full` guard — would corrupt stored data |
| 4 | drain in order | 8 reads | values come back in write order | pointer or memory indexing error |
| 5 | underflow ignored | read when empty | count stays 0 | missing `!empty` guard — would decrement below zero |
| 6 | wraparound | refill after drain | order still correct | wrap condition wrong |
| 6b | **offset** wraparound | push 5, pop 3, push 5 | order still correct | the real test — wptr crosses the end while rptr sits mid-array |
| 7 | simultaneous r/w | wr_en and rd_en together | count unchanged, head returned | the 1/1 case in the count logic |
| 8 | CE holds | write, no read, wait | `dout` unchanged | CE wired to the wrong condition |
| 8b | baseline free-runs | same on `USE_CE=0` instance | `dout` follows new head | proves the two variants really differ |
| 9 | reset mid-flight | rst with data inside | count=0, empty=1 | reset not clearing all state |

**Test 6b is the one that matters most.** A naive wraparound passes the
simple fill-and-drain test and fails this one, because only here does the
write pointer cross the array end while the read pointer is in the middle.

## D.10 What to look for in the Vivado waveform

Add these to the wave window, in this order:

```
    clk, rst
    wr_en, din, do_wr        <- write side
    rd_en, dout, do_rd       <- read side
    wptr, rptr, cnt          <- the interesting internal state
    full, empty, ce_active
```

Three moments worth screenshotting for your demo:

1. **The wrap.** Find where `wptr` goes 7 -> 0. Confirm `cnt` keeps rising
   normally across it — the wrap must be invisible to the outside.
2. **Simultaneous read and write.** Find a cycle where `do_wr` and `do_rd`
   are both high. `cnt` must stay flat. This is the screenshot to show,
   because it is the non-obvious one.
3. **`dout` holding.** A stretch of cycles with `rd_en` low where `dout`
   does not change. That is the clock enable doing its job, visible.

## D.11 Summary

**30 seconds:** "An eight-deep, 32-bit circular buffer. Two pointers and a
counter. The counter exists because pointer comparison cannot distinguish
full from empty, and because the traffic monitor needs occupancy anyway.
Reads have one cycle of latency. A parameter selects between a
clock-enabled output register and an always-clocked baseline, which is how
we measure the buffer power saving."

**Key parameters:** `DATA_W`, `FIFO_DEPTH`, `PTR_W`, `CNT_W`, `USE_CE`.
**Key signals:** `do_wr`, `do_rd`, `wptr`, `rptr`, `cnt`, `dout`.
**Verification:** 67 checks, and the offset-wraparound test is the strong
one.

---

# PART E — HOW TO READ YOUR TESTBENCHES

This part exists because "how do you know your design is correct" is a
question you will definitely be asked, and "we simulated it" is a weak
answer.

## E.1 A testbench is software, not hardware

Nothing in `tb/` ever becomes gates. Testbenches use delays (`#5`), file
output (`$display`), and loops that would be meaningless as circuits. They
exist only inside the simulator. That is why they live in a separate
fileset in Vivado and must never be added to design sources.

## E.2 The pieces

**`initial` block** — runs once, from time zero. This is the main program.
A testbench typically has two: one for stimulus, one for the watchdog.

**`always #5 clk = ~clk;`** — flips the clock every 5 ns, giving a 10 ns
period = 100 MHz. This is the only `always` block in a testbench that
behaves like hardware.

**`task`** — a reusable subroutine. Your testbenches use tasks for `push`,
`pop`, `check`, `show`. Without them the stimulus would be an unreadable
wall of signal assignments.

**`check_eq(got, exp, name)`** — the heart of self-checking:

```
    checks = checks + 1;
    if (got !== exp) begin
        errors = errors + 1;
        $display("FAIL ...", ...);
    end
```

Every call increments `checks`. Every failure increments `errors` and
prints which check failed and when. At the end the banner reads PASS only
if `errors` is zero.

**Why `!==` and not `!=`.** In Verilog `!=` returns unknown if either side
contains X or Z; `!==` compares exactly, X included. A comparison that can
itself be unknown is useless in a check. This matters in practice: an
uninitialised signal reads X, and `!=` would silently let it pass.

**`$display`** prints. **`$finish`** ends the simulation. If your testbench
never calls `$finish`, Vivado runs until its runtime limit — which is why
you had to set `xsim.simulate.runtime` to `all`.

**The watchdog:**

```
    initial begin
        #200000;
        $display("FAIL watchdog expired");
        $finish;
    end
```

If the design deadlocks, the main `initial` block never reaches its
`$finish` and the simulation would hang forever. The watchdog turns a hang
into a named failure. Without it you cannot tell "broken" from "slow".

## E.3 Why stimulus changes on negedge

```
    task push;
        @(negedge clk);       <- change inputs on the FALLING edge
        din = d; wr_en = 1;
        @(posedge clk);       <- the DUT samples on the RISING edge
        ...
```

The design samples its inputs at the rising edge. If the testbench also
changed them at the rising edge, you would have a **race condition**: at
the same simulation instant, does the DUT see the old value or the new
one? The language does not guarantee an answer, and different simulators
can disagree.

Driving on the falling edge puts the change half a clock period away from
the sampling edge. The data is stable and settled when the DUT looks at it.
This mirrors real hardware setup/hold requirements.

**Viva answer:** "Stimulus is applied on the falling edge and the DUT
samples on the rising edge, so inputs are stable across the sampling
instant and there is no race between testbench and design."

## E.4 Reading the result

```
    checks run : 67
    errors     : 0
    ==========  TEST PASSED  ==========
```

`checks run` is the number that matters. "PASSED" with 3 checks means
almost nothing; "PASSED" with 67 means 67 separate properties held.

**But a passing test is only as good as what it checks.** That is the whole
point of the next section, and it is the single best thing you can say
about your verification.

## E.5 Bug seeding — proving the testbench detects faults

A test that has never failed has not been shown to work. Deliberately
break the design, confirm the test catches it, and put it back.

**Do this once per module and record the date.** It takes two minutes and
it converts "our testbench passes" into "our testbench detects faults",
which is a completely different claim.

| Module | Break this | Expected failure |
|---|---|---|
| `fifo_ce` | change `2'b01 : cnt <= cnt - 1'b1;` to `cnt <= cnt;` | all the count-after-read checks fail |
| `fifo_ce` | remove the `~full` from `do_wr` | the overflow-ignored check fails |
| `fifo_ce` | change the wrap to `(wptr == DEPTH)` instead of `DEPTH-1` | offset-wraparound order check fails |
| `xy_route` | swap `` `DIR_E `` and `` `DIR_W `` | ~half the 256 exhaustive cases fail |
| `port_route` | make body flits use `comp_dir` instead of `lock_dir` | "body follows the head" fails — this is the packet-splitting bug |
| `req_gen` | drop the `dir_valid[i]` condition | "invalid ports produce no request" fails |
| `traffic_monitor` | remove the `!= WAIT_MAX` guard | the saturation/no-wrap check fails |
| `traffic_monitor` | never clear on grant | the "grant clears the counter" check fails |
| `classifier` | remove the `any_starved` override | scenario 5b fails — class stays MEDIUM |

**What the result proves.** Each of these is a real bug that a human could
plausibly write. Showing the testbench catches it demonstrates the test
exercises that path — which is a much stronger statement than coverage
percentage, and far stronger than "it passed".

**What it does NOT prove.** It does not prove the absence of other bugs.
Be careful with wording: say "the testbench detects this class of fault",
not "the design is proven correct".

## E.6 A worked example of interpreting a real failure

This happened in your own project and is worth understanding, because it is
the normal shape of a debugging session.

`tb_traffic_monitor` reported:

```
    FAIL  wait counter saturated at WAIT_MAX
    checks run : 19
    errors     : 1
```

The design had been denied for 50 + 200 = **250** cycles. The counter read
250. The check asserted it had already saturated at 255 — five cycles
before that was possible.

So the **testbench** was wrong, not the RTL. The next scenario ran 40 more
cycles, printed 255, and held there, which is the counter saturating
correctly.

**The lesson to take to your viva:** when a self-checking testbench fails,
the question is never "is the design broken" but "which side is wrong".
Being able to describe a case where the *test* was at fault shows you
actually debugged something rather than watching a green banner.

---

# PART F — XY ROUTING (`xy_route.v`)

Taking routing before request generation, because requests are made *from*
routing decisions.

## F.1 The rule

Every router knows its own position `(cur_x, cur_y)`. Every head flit
carries its destination `(destX, destY)`. Routing compares them:

```
    if      destX > cur_x   ->  EAST
    else if destX < cur_x   ->  WEST
    else if destY > cur_y   ->  NORTH
    else if destY < cur_y   ->  SOUTH
    else                    ->  LOCAL      (we have arrived)
```

**Coordinate convention in your RTL:** x increases towards EAST, y
increases towards NORTH. This is stated in the header of `xy_route.v` and
is what the 258-check exhaustive test verifies.

The order of those five branches is the entire algorithm. X is resolved
completely before Y is even considered. That is what "dimension-order"
means and it is why the scheme is called XY rather than YX.

## F.2 Why X before Y gives deadlock freedom

This is the most important thing to understand about routing, and it is a
very likely viva question.

Deadlock happens when a set of packets each hold a resource and each wait
for one held by another, forming a cycle. In a mesh, the resources are
channels between routers.

XY routing makes a cycle impossible. A packet may turn from X into Y, but
**never from Y back into X**. Draw the four possible turns:

```
    allowed:  E->N   E->S   W->N   W->S
    forbidden: N->E  N->W   S->E   S->W
```

Half the turns are eliminated, and specifically the half that would close
a loop. With no cycle in the channel dependency graph, there is no
deadlock — this is a structural guarantee, not a probabilistic one.

**Viva answer:** "XY routing completes all X movement before any Y
movement, which removes the Y-to-X turns. That makes the channel
dependency graph acyclic, and deadlock requires a cycle."

**Follow-up you should expect:** "does arbitration affect deadlock
freedom?" No. Arbitration decides *who goes first*, not *which way they
go*. The deadlock argument depends only on the routing function, which is
why we deliberately kept routing fixed and put all adaptivity in the
arbiter. Any latency improvement is then attributable to arbitration alone.

## F.3 Five concrete examples

| Router at | Destination | Comparison | Direction |
|---|---|---|---|
| (1,1) | (3,1) | destX 3 > 1 | **EAST** |
| (3,1) | (1,1) | destX 1 < 3 | **WEST** |
| (1,1) | (1,3) | destX equal, destY 3 > 1 | **NORTH** |
| (1,3) | (1,1) | destX equal, destY 1 < 3 | **SOUTH** |
| (2,1) | (2,1) | both equal | **LOCAL** |

And the one that shows the ordering:

| (0,0) | (3,3) | destX 3 > 0 -> X first | **EAST**, not North |

From (0,0) a packet bound for (3,3) goes east first, even though it also
needs to go north. It will travel east to (3,0), and only then turn north.
That is the rule doing its job.

## F.4 How the flit becomes a direction

```
    flit[29:28] --> destX --+
                            +--> compare with cur_x, cur_y --> dir[2:0]
    flit[27:26] --> destY --+
```

Purely combinational — no clock, no state. The direction appears on the
output the same instant the flit appears on the input, after gate delay.
In the waveform you will see `dir` change at the same moment `flit`
changes, with no clock edge in between. That is how you recognise
combinational logic on a waveform.

`dir` is 3 bits because five directions need more than 2 bits. Codes 5, 6
and 7 are unreachable from this module.

## F.5 Verification

`tb_xy_route` is **exhaustive**: 4 router positions in x, 4 in y, 4
destinations in x, 4 in y = 256 combinations, plus 2 ordering checks = 258.

Exhaustive testing is possible here because the input space is tiny. When
you can test everything, do — there is then no corner case left untested,
and "we tested every case" is a much stronger statement than "we tested
many cases".

The expected value in the testbench is written as a second, independent
copy of the rule. That is deliberate: comparing the DUT against a restated
specification catches transcription errors. It would not catch a
misunderstanding of the specification itself — worth being honest about if
asked.

## F.6 Summary

**30 seconds:** "Compare the destination coordinates in the flit against
the router's own position. Resolve X completely first, then Y, then Local.
Purely combinational. Deterministic and deadlock-free because eliminating
the Y-to-X turns makes the channel dependency graph acyclic."

**Viva:** "Why XY and not adaptive routing?" — Adaptive routing changes
the path, which is what the related work does. We adapt the arbitration
instead and hold the path fixed, so any improvement we measure is
attributable to arbitration and not to a different route. It also keeps
deadlock freedom free.

---

# PART G — PER-PORT ROUTING AND THE WORMHOLE LOCK (`port_route.v`)

## G.1 Why this module exists

`xy_route` routes *a flit*. But only head and single flits carry an
address — body and tail flits use bits 31:26 for payload. Routing a body
flit would read payload as an address and send it somewhere arbitrary.

The packet would then be **split across two output ports**. Half arrives
at one destination, half at another. Nothing would report an error; the
network would just silently corrupt data.

`port_route` prevents that by remembering the head's decision.

## G.2 How the lock works

```
    HEAD arrives    -> route it fresh, SAVE the direction, take the lock
    BODY arrives    -> ignore its address bits, REPLAY the saved direction
    TAIL arrives    -> replay the saved direction, then RELEASE the lock
    SINGLE arrives  -> route it fresh, do NOT lock (one-flit packet)
```

Internally: a `locked` flag and a `lock_dir` register, both updated on the
clock edge when a flit is present.

## G.3 Signals

| Signal | Dir | Meaning |
|---|---|---|
| `flit_valid` | in | a flit is being presented this cycle |
| `flit` | in | the 32-bit flit |
| `cur_x`, `cur_y` | in | this router's position |
| `dir` | out | the direction to use for THIS flit |
| `dir_valid` | out | `dir` is meaningful |
| `proto_err` | out | a body or tail arrived with no head first |

`proto_err` is a verification aid. If it ever asserts in a full-router
simulation, a packet has been corrupted upstream or the lock has been
released early. It is free to include and it turns a silent failure into a
visible one.

## G.4 Cycle by cycle, one packet

Router at (0,0). Packet: head to (3,3), two body flits, tail.

```
  cycle  flit         locked(before)  comp_dir  dir out   locked(after)
  -----  -----------  --------------  --------  --------  -------------
    1    HEAD (3,3)         0           EAST     EAST          1
    2    BODY (payload)     1           (junk)   EAST          1
    3    BODY (payload)     1           (junk)   EAST          1
    4    TAIL (payload)     1           (junk)   EAST          0
    5    HEAD (0,2)         0           NORTH    NORTH         1
```

In cycles 2-4, `comp_dir` is computing nonsense from payload bits — and
that is fine, because `dir` is taken from `lock_dir` instead. The nonsense
is computed and discarded.

Cycle 5 shows the important property: the next packet is routed **fresh**.
If the lock were not released at the tail, packet 2 would inherit packet
1's direction and go east instead of north.

## G.5 How the testbench proves it

`tb_port_route` gives the body and tail flits payloads that *look like a
different destination*. If the lock fails and they get re-routed, they go
to LOCAL instead of EAST and the check fails loudly.

That is the difference between a test that could pass by accident and one
that cannot. If the body flits carried payload that happened to decode to
EAST anyway, the test would pass on a broken design.

**This is the single best demo in your project so far.** Show the waveform:
head goes EAST, body flits follow EAST despite their payloads. Then say:
"only the head carries an address, so without this lock a packet splits
across two output ports."

## G.6 Known integration issue — flag this before someone finds it

**There is an unresolved interface question between `fifo_ce` and
`port_route`, and it is not yet solved in the RTL.**

Routing must look at the head flit *before* deciding to read it — you need
to know where a flit wants to go in order to request that output and win
arbitration, and only then should it leave the buffer.

But `fifo_ce` is a **registered-read** FIFO: `dout` only updates after you
assert `rd_en`. There is no way to see the head without popping it.

Options, all of which are small:
- make the FIFO first-word-fall-through (the head is continuously visible)
- add a separate `head_flit` output showing `mem[rptr]` combinationally
- read into a holding register and route from there, adding a pipeline stage

**This is a real gap and it must be decided before `router_top`.** It does
not affect any module's standalone correctness, which is why every test
passes today. Raising it yourself is much better than having an evaluator
find it.

---

# PART H — REQUEST GENERATION (`req_gen.v`)

## H.1 What it does

Five input ports each produce a direction. This module packs those five
decisions into **one 25-bit number** that states the entire arbitration
problem.

```
    request_matrix[i*5 + j] = 1    means   input port i wants output port j
```

25 bits = 5 inputs x 5 outputs. Purely combinational.

Note this is where the direction-encoding contract bites: `dir` is used
directly as the column index `j`. So the direction code **is** the output
port number. That is why the five `DIR_*` macros cannot be renumbered
independently.

## H.2 Signals

| Signal | Width | Meaning |
|---|---|---|
| `dir_flat` | 15 | five 3-bit directions packed together |
| `dir_valid` | 5 | which ports actually have a flit to send |
| `request_matrix` | 25 | the output |

`dir_valid` matters: an empty input buffer must not request anything. If
it did, the arbiter would grant an output port to a port with nothing to
send, wasting a cycle and corrupting the contention count.

## H.3 Reading the matrix

Your example: Local wants East, North wants East, South wants North.

Port numbering: N=0, S=1, E=2, W=3, L=4.

```
                        OUTPUT PORT
                   N    S    E    W    L
                -------------------------
     in 0 (N)  |   .    .    1    .    .     North wants East
     in 1 (S)  |   1    .    .    .    .     South wants North
     in 2 (E)  |   .    .    .    .    .     idle
     in 3 (W)  |   .    .    .    .    .     idle
     in 4 (L)  |   .    .    1    .    .     Local wants East
                -------------------------
    contention |   1    0    2    0    0
```

Read it two ways, and both matter:

**Along a ROW** — what does this input want? Each row is one-hot (or all
zero if idle), because a flit has exactly one destination direction.

**Down a COLUMN** — how many inputs want this output? That column sum is
the **contention** for that output port, and it is exactly what the traffic
monitor consumes. East has contention 2; two inputs are competing and only
one can win this cycle.

## H.4 Why arbitration is needed after this

Look at the East column: two ones. The crossbar can connect **at most one
input to each output** in a cycle — physically, a single output link can
carry one flit at a time.

So something must choose between North and Local. That is arbitration, and
the traffic monitor exists to inform that choice.

Conversely, look at a matrix where all five columns have exactly one 1 —
then all five transfers happen in the same cycle, no choosing needed. That
is the best case, and it is why the crossbar is 5x5 rather than something
narrower.

## H.5 What the testbench shows

`tb_req_gen` prints the matrix for five cases. The two to show a panel:

- **all five inputs want NORTH** -> contention 5. The worst case, and the
  reason HIGH mode exists.
- **all five want different outputs** -> every column 1, all five granted
  simultaneously. The reason the crossbar is 5x5.

Those two extremes justify two separate design decisions, visibly.

---

# PART I — TRAFFIC MONITOR (`traffic_monitor.v`)

This is where your project stops being a standard router.

## I.1 The three measurements

| Signal | Width | Source | Meaning |
|---|---|---|---|
| occupancy | 4 per port | `count` from the FIFOs | how full this input buffer is, 0..8 |
| waiting | 8 per port | internal counter | how long this port has been denied |
| contention | 3 per port | the request matrix | how crowded the output it wants is |

**All three are local to this router.** Nothing arrives from a neighbour,
nothing has crossed a link. That is a deliberate architectural choice and
it is worth stating explicitly: it means the measurements cannot be stale,
so there is no prediction to do.

Congestion-aware *routing* schemes need prediction precisely because their
congestion data is about *other* routers and has taken time to arrive. By
scoping the problem to one router you get accurate information for free.

## I.2 Occupancy — pass-through

`assign occ_flat = count_flat;` Nothing is computed. The FIFO already
counts, which is exactly why `fifo_ce` keeps an explicit counter rather
than comparing pointers.

## I.3 Contention — from the matrix

Two steps:

1. For each **output** j, count the ones in column j. That is how many
   inputs want it.
2. For each **input** i, find which output it is requesting, and take that
   output's column count.

So an input's contention is "how crowded is the door I am queuing at". A
port requesting an output that nobody else wants has contention 1 — itself.
A port requesting a hotly contested output has contention up to 5.

Combinational, recomputed every cycle from the current matrix.

## I.4 Waiting — the precise semantics

This is the part worth reading carefully, because the exact rule matters
and guessing it wrong is easy.

From the RTL:

```
    pending[i]  =  the request matrix row for input i is non-zero
                   (that is: this port has SOMETHING it wants to send)

    on each clock edge, for each port i:
        if      (!pending[i] OR grant[i])   wait_cnt[i] <= 0
        else if (wait_cnt[i] != WAIT_MAX)   wait_cnt[i] <= wait_cnt[i] + 1
```

Answering your specific questions precisely:

**Does it count clock cycles?** Yes. It increments once per clock cycle,
not once per arbitration round. In this design those are the same thing
because arbitration happens every cycle, but the counter is genuinely
cycle-based.

**Does it count lost arbitration opportunities?** Effectively yes, but the
mechanism is the cycle count. A port that is pending and not granted for
30 cycles has lost 30 arbitration opportunities and reads 30.

**Does it reset after a grant?** Yes, immediately — `grant[i]` forces it to
0 on that clock edge.

**What exactly is "waiting"?** A port is waiting when it **has a pending
request and did not get granted**. Three cases:

| Situation | pending | grant | wait_cnt next |
|---|---|---|---|
| port has a flit, was granted | 1 | 1 | **0** (cleared) |
| port has a flit, was denied | 1 | 0 | **+1** (or holds at 255) |
| port has nothing to send | 0 | x | **0** (cleared) |

The third case matters: an **idle** port reads 0, not a growing number.
The counter measures *frustrated* waiting, not idleness. A port with an
empty buffer is not being treated unfairly.

**Saturation.** At 255 it stops. It does not wrap. A wrapping counter
would make the oldest packet in the router appear to be the youngest,
which is exactly the failure the mechanism exists to prevent.

**Reset.** Synchronous, clears all five counters to 0.

## I.5 Cycle-by-cycle example

Port 0 has one flit, wants NORTH. Nobody else is requesting. It is never
granted. Start from reset.

```
  cycle  pending[0]  grant[0]  occ[0]  wait[0]  cont[0]  score[0]
  -----  ----------  --------  ------  -------  -------  --------
    0        0          0        0        0        0         0     (reset)
    1        1          0        1        0        1        ~31
    2        1          0        1        1        1        ~31
    3        1          0        1        2        1        ~31
   ...
   80        1          0        1       79        1       ~134    -> HIGH
   ...
  200        1          0        1      199        1        ...    starved asserts
   ...
  255        1          0        1      254        1        ...
  256        1          0        1      255        1        ...    saturated
  300        1          0        1      255        1        ...    still 255 (holds)
```

Then it finally wins:

```
  301        1          1        1      255        1        ...    granted
  302        1          0        0        0        0         0     cleared
```

Note the score rises slowly and *only* through the waiting term, because
occupancy and contention are not changing. That slow rise is exactly the
behaviour Part J examines.

## I.6 Outputs and where they go

| Output | Consumer |
|---|---|
| `occ_flat` | observability + the occupancy-aware arbiter (**NOT IMPLEMENTED YET**) |
| `wait_flat` | observability + the age arbiter (**NOT IMPLEMENTED YET**) |
| `cont_flat` | observability + the age arbiter (**NOT IMPLEMENTED YET**) |
| `score_flat` | the classifier |
| `starved` | the classifier, for the hard override |

Three of those five outputs currently have no consumer, because the
arbiters do not exist yet. They are exposed now so they are visible in the
waveform and so the arbiters can be dropped in without changing this
module. That is a normal way to build, and worth saying rather than
letting someone notice unconnected outputs.

## I.7 The feedback loop — and why it is legal

`grant` is an **input** to this module, produced by the arbiter, which
consumes this module's outputs. That is a loop:

```
    request_matrix --> monitor --> score --> classifier --> arbiter --> grant
          ^                                                              |
          +--------------------------------------------------------------+
```

It is legal because `wait_cnt` is a **register**. The grant affects the
counter only at the next clock edge, so the loop is broken by a flip-flop.
A combinational loop would be unsynthesisable and Vivado would reject it.

If asked "isn't that circular?" — the answer is that the feedback path
passes through a register, which is what makes any sequential control loop
work.

---

# PART J — TRAFFIC SCORE

## J.1 The problem the score solves

Three measurements with three completely different natural ranges:

```
    occupancy   0 .. 8      (9 values)
    waiting     0 .. 255    (256 values)
    contention  0 .. 5      (6 values)
```

Combining them naively as `3*occ + 2*wait + 3*cont` does not work. The
waiting term alone reaches 510 and overflows an 8-bit score, while
occupancy contributes at most 24. The weights would be meaningless — the
result would be "waiting time, plus rounding error".

**This was a real bug in this project**, caught by the reference model
before any RTL was written. Being able to describe it is genuinely
valuable in a viva: it shows you understood the arithmetic rather than
copying a formula.

## J.2 The fix: normalise first

Each signal is scaled onto a common 0..255 axis before weighting:

```
    occupancy   count * 32, clamped     ->  0, 32, 64, 96, 128, 160, 192, 224, 255
    waiting     already 0..255          ->  used directly
    contention  table lookup            ->  0, 51, 102, 153, 204, 255
```

Then:

```
    score = (W_OCC*occ_n + W_WAIT*wait_n + W_CONT*cont_n) >> SCORE_SHIFT
          = (3*occ_n + 2*wait_n + 3*cont_n) >> 3
```

**Why the weights sum to 8.** After weighting you must divide by the total
weight to return to the 0..255 scale. Division is expensive in hardware.
A sum of 8 makes the division a three-bit right shift — effectively free,
just a rewiring.

So the design rule is: **if you change one weight you must change another
to keep the sum at 8.** 3+2+3 = 8. You could use 4+2+2 or 2+3+3, but not
3+3+3.

## J.3 A worked calculation with your actual values

Port with a full buffer (occupancy 8), waited 80 cycles, contention 1:

```
    occ_n  = 255        (8 clamps to 255)
    wait_n = 80
    cont_n = 51         (contention 1 -> 51)

    weighted sum = 3*255 + 2*80 + 3*51
                 = 765   + 160  + 153
                 = 1078

    score = 1078 >> 3 = 134
```

134 > TH_HIGH (128), so this port alone classifies the router as HIGH.

Second example — idle-ish port, occupancy 2, no waiting, contention 1:

```
    weighted sum = 3*64 + 2*0 + 3*51 = 192 + 0 + 153 = 345
    score = 345 >> 3 = 43        -> LOW
```

You can see both of these in your `tb_traffic_monitor` console output, in
the score column. Checking one row by hand against this formula is a very
good way to convince yourself you understand it — and a good thing to
offer to do live if challenged.

## J.4 Range and overflow

Maximum possible:

```
    (3*255 + 2*255 + 3*255) >> 3  =  (8*255) >> 3  =  2040 >> 3  =  255
```

Exactly 255 — it fits the 8-bit score with no overflow and no clamping
needed, by construction. That is a consequence of the weights summing to
the shift amount, not a coincidence.

The internal accumulator is 12 bits wide because the pre-shift sum reaches
2040, which needs 11 bits; 12 gives margin.

## J.5 What happens if a weight changes

| Change | Effect |
|---|---|
| raise `W_OCC` | the router reacts sooner to filling buffers, later to age |
| raise `W_WAIT` | age matters more; but see the limitation below |
| raise `W_CONT` | the router reacts to contention even when buffers are shallow |
| weights not summing to 8 | the score no longer spans 0..255 correctly and the thresholds become wrong |

**The limitation you must know.** Even with the current weights, the
waiting term contributes at most `2*255 >> 3 = 63` on its own — which is
*below* `TH_LOW` of 64. So **waiting time alone can never lift the router
out of LOW mode.**

Raising `W_WAIT` does not really fix this; it just moves the blind spot
onto occupancy or contention instead. A weighted average can always be
outvoted. That is why fairness gets its own mechanism, in the next part.

---

# PART K — CLASSIFIER (`classifier.v`)

## K.1 Score to mode

```
    score <= 64    ->  CLS_LOW    (00)   round-robin
    score <= 128   ->  CLS_MED    (01)   occupancy-aware round-robin
    score >  128   ->  CLS_HIGH   (10)   age + congestion weighted
```

Examples with your actual thresholds:

| Score | Class | Why |
|---|---|---|
| 20 | LOW | below 64 |
| 45 | LOW | below 64 |
| 64 | LOW | boundary is inclusive: `<=` |
| 65 | MEDIUM | one above the boundary |
| 80 | MEDIUM | between 64 and 128 |
| 128 | MEDIUM | boundary is inclusive |
| 129 | HIGH | above 128 |

The boundaries being `<=` rather than `<` is arbitrary but must be
consistent. `tb_traffic_monitor` does not currently test exactly on the
boundary values — the Python reference model does. Worth adding to the
Verilog testbench if you want that covered there too.

## K.2 Five scores, one class — what your RTL actually does

You asked me not to choose; here is what is implemented.

**`AGG_MAX` is set to 1, so the RTL takes the MAXIMUM** of the five port
scores and compares that single value against the thresholds.

The mean is also implemented, under `AGG_MAX = 0`, but it is **not the
active path**. It is implemented without a divider: instead of computing
`sum/5` and comparing to the threshold, it compares `sum` against
`5 * threshold`, which is arithmetically identical and needs only a
multiply by a constant.

**Why maximum is the default.** Backpressure starts at the single
worst-loaded port, not at the average one. A router with one port about to
overflow and four idle ports is in trouble — and the mean would hide that
completely.

Your `tb_traffic_monitor` scenario 3 demonstrates exactly this:

```
    scores  [134, 0, 0, 0, 0]
    max  = 134  ->  HIGH
    mean =  26  ->  LOW
```

One port in real trouble, four genuinely idle, and the two aggregation
choices give opposite answers. The testbench now prints both on every
scenario so the comparison is visible rather than asserted.

## K.3 The starvation override — the most important part

The weighted score is a **performance heuristic**. As shown in Part J, it
can be outvoted: a port with a nearly-empty buffer and no contention scores
low no matter how long it has waited.

So fairness gets a separate, hard mechanism:

```
    any port with wait_cnt >= WAIT_PANIC (200)
        ->  starved flag set
        ->  classifier forces CLS_HIGH regardless of score
```

HIGH is the age-weighted policy, so the starved port then wins.

`override_hit` is an output purely so this is visible in simulation and in
the waveform. It costs one wire and it turns an invisible internal decision
into something you can point at.

**Why this is the right structure.** Two concerns, two mechanisms:

| Concern | Mechanism | Can it be outvoted? |
|---|---|---|
| performance | weighted score + thresholds | yes, and that is fine |
| fairness | hard override at WAIT_PANIC | no |

**This is what makes "no input can starve" a guarantee rather than a hope**,
and it is a much stronger answer than "the waiting term has weight 2".

Scenario 5a -> 5b in your testbench is the proof: at 50 cycles the score
says MEDIUM and the override is low; past 200 cycles the score still says
MEDIUM but the class is HIGH and `override_hit` is high.

## K.4 Summary

**30 seconds:** "Five per-port scores are reduced to one by taking the
maximum, because backpressure starts at the worst port and a mean would
average it away. Two thresholds split that into three modes. Separately, a
hard override forces HIGH mode if any port has waited past 200 cycles —
the score is a performance heuristic and can be outvoted, so fairness
needs its own mechanism."

**Likely question:** "Why not just tune the weights so waiting dominates?"
Because then occupancy and contention become the blind spot instead. A
weighted average always has one. Separating the guarantee from the
heuristic removes the problem rather than relocating it.

---

# PART L — ARBITRATION — **NOT IMPLEMENTED YET**

Nothing in this part exists in your RTL. It is the design intent, written
down so you can describe the plan accurately and so you can tell the
difference between what is built and what is not.

**If an evaluator asks about arbitration, say it is the next module and
describe the design. Do not imply it is working.**

## L.1 The shape of it

An arbiter resolves the contention that `req_gen` exposed. Given the
25-bit request matrix, produce a 25-bit **grant** matrix with the rule:

- at most one grant per output column (one link, one flit per cycle)
- at most one grant per input row (an input has one flit to send)

There will be **five arbiter instances per policy**, one per output port.
Each looks at its own column — the up-to-five inputs wanting that output —
and picks a winner.

```
    request_matrix[24:0]
          |
          +--> [ arb_rr    ] x5  --> grant_rr[24:0]
          +--> [ arb_occ   ] x5  --> grant_occ[24:0]
          +--> [ arb_age   ] x5  --> grant_age[24:0]
                                          |
    traffic_class[1:0] ----> [ arb_select ] ----> grant_matrix[24:0]
```

## L.2 The three policies

**LOW -> round-robin.** Inputs: requests plus a rotating pointer. The
pointer marks who has priority; after a grant it advances past the winner.
Fair by construction, starvation-free, cheapest. Uses no traffic
information at all.

**MEDIUM -> occupancy-aware round-robin.** Inputs: requests, plus
`occ_flat`. The fuller buffer wins; the round-robin pointer breaks ties.
Relieves the port closest to asserting backpressure.

**HIGH -> age + congestion weighted.** Inputs: requests, `wait_flat`,
`occ_flat`. The longest-waiting flit wins, weighted by how congested its
input is. Bounds the worst-case wait.

Note that the three contain the classics as special cases: LOW is plain
round-robin, and HIGH with the congestion weight set to zero is
oldest-first. You are not picking three arbitrary schemes, you are spanning
a space — that is a good answer to "why these three".

## L.3 Cost question to expect

If all three arbiters compute every cycle and a multiplexer picks one, you
pay all three in area and switching power — on a project whose title says
low-power. Be ready for that.

Two honest responses: the arbiters are small relative to the 32-bit
datapath, and operand isolation (holding the unselected arbiters' inputs
steady so they do not toggle) is the standard remedy if measurement shows
it matters. Decide after seeing real numbers, not before.

---

# PART M — CROSSBAR — **NOT IMPLEMENTED YET**

## M.1 What it will be

Five 32-bit inputs, five 32-bit outputs, and a switch that can connect any
input to any output.

```
              out N    out S    out E    out W    out L
    in N  -----X--------X--------X--------X--------X----
    in S  -----X--------X--------X--------X--------X----
    in E  -----X--------X--------X--------X--------X----
    in W  -----X--------X--------X--------X--------X----
    in L  -----X--------X--------X--------X--------X----
```

"5x5" means five inputs by five outputs — 25 possible connections, of
which up to five can be active at once (one per output).

Electrically it is just five 5-to-1 multiplexers, one per output port. The
grant matrix column for output j selects which input drives output j.

## M.2 Example: Local to East

Grant matrix has `grant[4*5 + 2] = 1` (input 4 = Local, output 2 = East).
The East output multiplexer selects input 4. Local's 32-bit flit appears
on the East output port that cycle. Nothing else changes.

## M.3 Why the crossbar must not decide anything

The crossbar is pure data path. It contains no routing logic and no
arbitration logic — it only implements the connection it is told to make.

That separation matters. Routing decides *where*, arbitration decides
*who* and *when*, the crossbar decides *nothing*. If the crossbar made
decisions you would have control logic in two places and no single point
of truth about why a flit went where it did.

---

# PART N — COMPLETE PACKET WALKTHROUGH

One packet, end to end. Stages 1-7 exist in RTL; stages 8-11 are design
intent — the modules are **NOT IMPLEMENTED YET**.

**Packet P1:** injected by the local core, destination (2,1),
payload 0x123456. This router sits at **(0,1)**.

Head flit = `32'h2412_3456` (decoded in Part C).

```
  ===================== DATA PATH (32 bits) =====================
                                                CONTROL PATH (bits)
  (1) PE injects P1
      Local input port                          --
          |
          v
  (2) fifo_ce[4] stores it                      count[4]: 0 -> 1
      wr_en=1, din=0x2412_3456                  empty[4]: 1 -> 0
          |
          v
  (3) head flit visible                         --
          |
          +----------------------------> (4) xy_route
          |                                  destX=2 > cur_x=0 -> EAST
          |                                  dir = DIR_E = 3'd2
          |                                       |
          |                              (5) port_route
          |                                  type=HEAD -> route fresh,
          |                                  lock_dir <= EAST, locked <= 1
          |                                  dir_valid = 1
          |                                       |
          |                              (6) req_gen
          |                                  request_matrix[4*5+2] = 1
          |                                  "input 4 wants output 2"
          |                                       |
          |                              (7) traffic_monitor
          |                                  occ[4]     = 1
          |                                  wait[4]    = 0 (first cycle)
          |                                  cont[4]    = column 2 sum
          |                                  score[4]   = weighted sum >> 3
          |                                       |
          |                              (8) classifier   [exists]
          |                                  max of five scores -> class
          |                                       |
          |                              (9) arbiter    NOT IMPLEMENTED
          |                                  policy chosen by class
          |                                  picks a winner for output 2
          |                                       |
          |                             (10) grant_matrix[4*5+2] = 1
          |                                       |
          v                                       v
  (11) crossbar          <------------------------+     NOT IMPLEMENTED
       East output mux selects input 4
          |
          v
  (12) East output port: 0x2412_3456 leaves
          |
          v
  (13) neighbouring router at (1,1) receives it on its WEST input
       and repeats the whole process
```

**What happens to the rest of the packet.** The body and tail flits follow
in later cycles. At stage 5 they do **not** get routed — `port_route`
replays `lock_dir` = EAST for each, so the whole packet follows the head
through the same output. The tail releases the lock.

**What happens at the next router.** At (1,1), `cur_x` is 1 and destX is
still 2, so it routes EAST again. At (2,1), destX = cur_x = 2 and
destY = cur_y = 1, so it routes LOCAL and the packet is delivered to that
node's core. Three routers, two hops.

## N.1 The 30-second board version

Draw this and talk over it:

```
        DATA           |          CONTROL
   -------------------- | ---------------------------------
   flit in              |
      |                 |
    [FIFO] --count----> | [MONITOR] -> score -> [CLASSIFIER]
      |                 |     ^                       |
      | head flit       |     | grant                 | class
      v                 |     |                       v
   [XY ROUTE] --dir---> | [REQ GEN] --requests--> [ARBITER]
      |                 |                             |
      |                 |                             | grant
      v                 |                             |
   [CROSSBAR] <---------+-----------------------------+
      |
      v
   flit out
```

Left column moves the packet. Right column decides what the left column
does. Your contribution is entirely in the right column.

---

# PART O — READING VIVADO RESULTS

## O.1 Two completely different kinds of result

| Functional results | Implementation results |
|---|---|
| come from **simulation** | come from **synthesis and implementation** |
| answer "does it behave correctly?" | answer "does it fit, and how fast/hot?" |
| latency, throughput, delivery ratio, fairness | LUT, FF, Fmax, WNS, power |
| available now | **you have none of these yet** |

Keep them separate when presenting. Mixing them makes it sound like you
have measured things you have not.

## O.2 Reading a waveform

The waveform window shows signal values against time. Practical advice:

- **Expand the right scope.** In the Scope pane, drill into
  `tb_xxx -> dut`. Signals inside the DUT are not shown by default.
- **Right-click a bus -> Radix -> Hexadecimal** for `dout` and `flit`;
  **Unsigned Decimal** for `count`, `wait_cnt`, `score`.
- **Combinational vs sequential is visible.** A signal that changes at the
  same instant as its input, with no clock edge between, is combinational
  (`dir`, `request_matrix`, `score`). A signal that only changes just after
  a rising clock edge is a register (`cnt`, `wptr`, `wait_cnt`).
- The console is the result; the waveform is for **diagnosis**. Only open
  it when a check fails, or when you want a screenshot for the demo.

## O.3 Utilization report

After synthesis: **Reports -> Report Utilization**.

| Term | Meaning |
|---|---|
| **LUT** | Look-Up Table — implements combinational logic. Your arbiters and score arithmetic live here. |
| **FF** | Flip-Flop — one bit of storage. Pointers, counters, the output register. |
| **BRAM** | Block RAM — dedicated memory blocks. |
| **DSP** | hardware multipliers. |

For your design: expect the FIFOs to dominate FF count, and the
monitor/score arithmetic to dominate LUT count. **Whether the 8x32 FIFOs
infer as distributed RAM (LUTs) or BRAM is worth checking** — at 256 bits
each they are small, so distributed RAM is likely, but confirm rather than
assume. DSPs should be zero; if a DSP appears, something inferred a
multiplier you did not intend.

The XC7A35T has 20,800 LUTs and 41,600 FFs. One router should be a small
fraction. If it is not, something is wrong.

## O.4 Timing report

**Reports -> Timing -> Report Timing Summary.**

| Term | Meaning |
|---|---|
| **Clock period** | how long one cycle is, in ns. You set this in a constraint. |
| **Slack** | time to spare on a path. Positive = met, negative = failed. |
| **WNS** | Worst Negative Slack — the slack on the single worst path. |
| **TNS** | Total Negative Slack — the sum over all failing paths. |
| **Fmax** | the highest clock frequency the design can run at. |

**How to compute Fmax:** if you constrained the clock to period T and got
worst negative slack WNS, then

```
    Fmax = 1 / (T - WNS)
```

WNS positive shrinks the achievable period; WNS negative means you did not
meet the constraint at all.

**Why this matters for your project specifically.** The adaptive arbiter
adds an adder and comparators to the arbitration path. You must report
Fmax for **both** the baseline round-robin router and the adaptive one. If
the adaptive version is slower, that is a real cost and you should report
it rather than hide it. The mitigation, if needed, is to register the
traffic score one cycle ahead of the grant, since the score changes slowly.

## O.5 Power report

| Term | Meaning |
|---|---|
| **Dynamic power** | burned by signals toggling. Proportional to activity and to frequency. |
| **Static power** | leakage. Burned whenever the chip is on, whatever it is doing. |
| **Total power** | dynamic + static. |

Your clock-enable work targets **dynamic** power only. Say so explicitly.
Power gating would target static power, which is what reference [4] does
and what you cannot do on an FPGA fabric.

**Getting a meaningful number requires switching activity.** The default
power estimate uses assumed toggle rates and is nearly useless for a
comparison. The vector-based flow:

1. Run post-implementation timing simulation with SAIF output enabled
   (simulation settings -> `xsim.simulate.saif`, and set
   `saif_all_signals` so internal nets are captured, not just ports).
2. `read_saif` the result.
3. `report_power`.

Drive both the `USE_CE = 1` and `USE_CE = 0` builds with **identical
stimulus, including identical idle gaps**. The saving lives entirely in
idle cycles; a testbench that reads every cycle will correctly show no
difference at all.

Always describe it as a **tool estimate from simulated activity**, not a
board measurement. That distinction is easy to defend and impossible to
argue with.

## O.6 Network metrics — what they mean

These come from simulation, not from Vivado reports. **NOT IMPLEMENTED
YET** — they need the full router and traffic generators.

| Metric | Definition | How you will measure it |
|---|---|---|
| **Latency** | cycles from injection to delivery, averaged | timestamp each flit on injection, subtract on arrival |
| **Throughput** | flits delivered per cycle | count deliveries over a fixed window |
| **Packet delivery ratio** | delivered / injected | count both; should be 1.0 in a lossless router |
| **Jain's fairness index** | how evenly service is spread across ports | from per-port service counts |
| **Energy per packet** | total energy / packets delivered | power x time / count — combines timing and power into one figure |

**Energy per packet is the most honest single number** for a low-power
project, because it prevents the trick of saving power by going slower.
A design that halves power but doubles latency has not improved energy per
packet at all.

---

# PART P — EXPECTED RESULTS AND HOW TO INTERPRET THEM

No invented numbers here. What follows is what to expect, and what would
indicate a problem.

## P.1 If clock-enable power is nearly identical to baseline

**Possible and legitimate.** Reasons, in order of likelihood:

1. **Your stimulus has no idle cycles.** The saving exists only when the
   port is idle. Check the activity first.
2. **The saving is genuinely small.** The output register is 32 FFs out of
   a router with hundreds. If downstream logic does not dominate, the
   effect is modest.
3. **Vivado optimised both into the same netlist.** Check the utilization
   reports for the two builds — if FF and LUT counts are identical, you
   are measuring one circuit twice.
4. **You used the default power estimate**, not SAIF-based. Without real
   switching activity the tool cannot see the difference.

Report the number you get. A small, explained saving is a result. An
unexplained large one invites the question "how?" which you may not be able
to answer.

## P.2 If adaptive arbitration is worse than round-robin under uniform traffic

**This is expected and you should predict it before being asked.**

Under uniform traffic every port is roughly equally loaded, so occupancy
and waiting time are roughly equal across ports. The adaptive arbiter then
has nothing to discriminate on, and reduces to round-robin behaviour — but
with extra logic in the path. So it should **match**, not beat, the
baseline; and if the extra logic lengthens the critical path, a small
latency cost is possible.

Claiming a uniform-traffic improvement would be the suspicious result, not
the null one.

## P.3 If hotspot traffic shows a benefit

This is where the gain should be, and the reason is mechanical: under a
hotspot, one input fills while others stay empty. Round-robin serves them
equally, so the full one keeps filling until it asserts backpressure and
stalls the router upstream. The adaptive arbiter serves the fuller one
sooner, so the backpressure does not propagate.

If hotspot shows **no** benefit, the likely causes are: thresholds set so
the router never leaves LOW mode; hotspot intensity too low to create a
real imbalance; or the buffer depth so large it absorbs the burst before
occupancy differences appear.

## P.4 Results that would indicate a bug

| Observation | Likely cause |
|---|---|
| packet delivery ratio below 1.0 | flits being dropped — a missing `full`/`empty` guard |
| flits arriving out of order within a packet | wormhole lock broken, or FIFO ordering bug |
| a port never served | starvation override not working, or arbiter priority stuck |
| latency growing without bound | deadlock or livelock — check the routing and backpressure |
| throughput above 5 flits/cycle | impossible; counting error in the testbench |
| `proto_err` asserting | body/tail arriving with no head — packet corruption upstream |
| adaptive better than RR under uniform by a large margin | suspicious; check your baseline is a genuine round-robin |

That last one deserves emphasis. **A result that is too good is a bug
report, not a success.** Check the baseline before celebrating.

---

# PART Q — FIFO DEPTH: 4 vs 8 vs 16

## Q.1 Why depth is a parameter

`FIFO_DEPTH` is one line in `params.vh`. Changing it changes the whole
design consistently, which is the point — it turns "why 8?" from an opinion
into an experiment.

## Q.2 What changes with depth

| | DEPTH=4 | DEPTH=8 | DEPTH=16 |
|---|---|---|---|
| storage per port | 128 bits | 256 bits | 512 bits |
| `PTR_W` | 2 | 3 | 4 |
| `CNT_W` | 3 | 4 | 5 |
| occupancy resolution | 5 levels | 9 levels | 17 levels |
| burst absorption | poor | moderate | good |
| area, power | lowest | middle | highest |

**Why depth 4 damages your contribution specifically.** With 4-deep
buffers and multi-flit packets, one packet nearly fills a buffer, so
occupancy is effectively binary — empty or full. Your traffic monitor needs
occupancy to be a **graded** signal, because that graded signal is what
distinguishes your design from the published work that uses a binary
`buffer_full` flag. At depth 4 you degenerate towards exactly that prior
work.

**Why depth 16 is not obviously better.** Buffers dominate router area and
power, so doubling depth roughly doubles buffer power — directly against a
low-power objective. And the latency benefit flattens once depth exceeds
the flow-control round-trip requirement.

**The floor set by flow control.** Buffer depth must cover the round-trip
credit latency — the time from sending a flit to the credit returning. If
the buffer is shallower than that, the link stalls even with zero
congestion. With a registered link and a pipeline stage each way that is
roughly 4-6 cycles, so depth 4 sits right at the edge and 8 gives margin.

## Q.3 What to record for the sweep

For each of DEPTH = 4, 8, 16, under both uniform and hotspot traffic:

```
    average packet latency        (cycles)
    throughput                    (flits/cycle)
    packet delivery ratio
    LUT count
    FF count
    Fmax                          (MHz)
    dynamic power                 (mW, SAIF-based)
    energy per packet
```

Then plot latency against depth and power against depth. The argument for
8 is that it is where the latency curve has flattened but the power curve
has not yet climbed — **if that is what your data shows.** If the data
says otherwise, say so and change the default. That is a better outcome
than defending a number you picked in advance.

**Note:** if you change `FIFO_DEPTH` you must also change `PTR_W` and
`CNT_W` to match. They are not computed automatically in your current
`params.vh`. Getting this wrong silently breaks the wraparound — and your
offset-wraparound test is what will catch it.

---

# PART R — VERIFICATION CHECKLIST BY MODULE

What to look for in Vivado, module by module.

## fifo_ce

| Item | Detail |
|---|---|
| **Stimulus** | fill, overflow, drain, underflow, wrap, offset wrap, simultaneous r/w, CE hold, reset mid-flight |
| **Waveform signals** | `wr_en din do_wr rd_en dout do_rd wptr rptr cnt full empty ce_active` |
| **Look for** | `wptr` 7->0 with `cnt` unaffected; `do_wr`+`do_rd` both high with `cnt` flat; `dout` unchanged across idle cycles |
| **Corner cases** | write when full; read when empty; both in the same cycle; reset with data inside |
| **Pass condition** | `checks run : 67`, `errors : 0` |
| **Seeded bug** | `cnt <= cnt` instead of `cnt - 1` on read |

## xy_route

| Item | Detail |
|---|---|
| **Stimulus** | all 16 router positions x all 16 destinations |
| **Waveform signals** | `flit cur_x cur_y dir` |
| **Look for** | `dir` changing at the same instant as `flit`, no clock edge — proves it is combinational |
| **Corner cases** | destination equals current position (LOCAL); X differs and Y differs (X must win) |
| **Pass condition** | `checks run : 258`, `errors : 0` |
| **Seeded bug** | swap `DIR_E` and `DIR_W` — roughly half the cases fail |

## port_route

| Item | Detail |
|---|---|
| **Stimulus** | head/body/body/tail, then a second packet, then a single-flit packet, then an orphan body |
| **Waveform signals** | `flit flit_valid dir dir_valid proto_err locked lock_dir` |
| **Look for** | `lock_dir` set at the head and held; `dir` following it while the body flits pass; `locked` dropping at the tail |
| **Corner cases** | back-to-back packets with different destinations; single-flit packet must not lock; orphan body must raise `proto_err` |
| **Pass condition** | `errors : 0` |
| **Seeded bug** | make body flits use `comp_dir` — this is the packet-splitting bug |

## req_gen

| Item | Detail |
|---|---|
| **Stimulus** | five directions with all valid; only one valid; none valid; all wanting the same output; all wanting different outputs |
| **Waveform signals** | `dir_flat dir_valid request_matrix` |
| **Look for** | each input's group of five bits one-hot; column sums matching the printed contention row |
| **Corner cases** | zero valid ports -> empty matrix; all five contending for one output |
| **Pass condition** | `errors : 0`, and the printed matrices match what you expect by hand |
| **Seeded bug** | drop the `dir_valid[i]` condition — idle ports start requesting |

## traffic_monitor + classifier

| Item | Detail |
|---|---|
| **Stimulus** | idle; light; one hot port among idle ones; all congested; a port starved past WAIT_PANIC; a grant clearing it |
| **Waveform signals** | `count_flat request_matrix grant wait_flat cont_flat score_flat starved agg_score traffic_class override_hit` |
| **Look for** | `wait_cnt` rising by one per cycle then **pinning at 255**; `starved` asserting at 200; `traffic_class` jumping to HIGH while `agg_score` still reads MEDIUM |
| **Corner cases** | scores exactly on 64 and 128; idle port must read wait=0 not a growing number; grant clearing mid-count |
| **Pass condition** | `errors : 0` |
| **Seeded bug** | remove the `!= WAIT_MAX` guard (counter wraps) or the `any_starved` override (5b fails) |

**Currently untested and worth adding:** the exact threshold boundaries
(64, 65, 128, 129) are checked in the Python reference model but not in the
Verilog testbench.

## Not yet testable

Arbiters, crossbar, `router_top`, traffic generators, and every network
metric. **NOT IMPLEMENTED YET.**

---

# PART S — READING VERILOG YOURSELF

The goal of this part is that you stop needing to ask. Every example is
from your own files.

## S.1 Module structure

```verilog
    module fifo_ce #(
        parameter DATA_W = `DATA_W,      // shape: set at instantiation
        parameter USE_CE = 1
    )(
        input  wire        clk,          // ports: the module's interface
        output wire [31:0] dout
    );
        ...                              // body
    endmodule
```

Read in this order: **name, parameters, ports, then body.** The ports tell
you what the block talks to; you can often understand a module's role from
its port list alone before reading a single line of logic.

## S.2 `wire` vs `reg`

```verilog
    wire do_wr = wr_en & ~full;        // a connection, always live
    reg [PTR_W-1:0] wptr;              // storage (here, a flip-flop)
```

But the keyword is not the whole story. Look at **where it is assigned**:

```verilog
    always @(posedge clk)  ...   -> flip-flops, sequential
    always @*              ...   -> combinational logic, no storage
```

`dir` in `xy_route.v` is `output reg` but is assigned in `always @*`, so it
is pure combinational logic with no memory. This trips people up
constantly and is a fair viva question.

## S.3 `assign` — continuous assignment

```verilog
    assign full  = (cnt == DEPTH);
    assign empty = (cnt == 0);
```

Means "`full` is **always** equal to this expression". Not "compute once" —
it is a permanent wiring. Whenever `cnt` changes, `full` changes.

## S.4 Blocking `=` vs non-blocking `<=`

This is the single most important syntax rule in RTL.

```verilog
    always @(posedge clk) begin
        wptr <= wptr + 1;        // NON-BLOCKING: for flip-flops
        cnt  <= cnt + 1;
    end

    always @* begin
        acc = 3*occ + 2*wait;    // BLOCKING: for combinational logic
        score = acc >> 3;
    end
```

**Non-blocking `<=`**: all right-hand sides are evaluated using the *old*
values, then all updates happen together at the clock edge. This models
what real flip-flops do — they all change simultaneously. Use inside
`always @(posedge clk)`.

**Blocking `=`**: executes immediately, in order, like normal programming.
The second line sees the first line's result. Use inside `always @*`.

Mixing them up is the classic source of simulation-vs-synthesis mismatch.
The rule is simply: `<=` for clocked, `=` for combinational.

## S.5 `if` and `case`

```verilog
    if      (dest_x > cur_x) dir = `DIR_E;      // priority: first match wins
    else if (dest_x < cur_x) dir = `DIR_W;
    else                     dir = `DIR_L;

    case ({do_wr, do_rd})                       // selection on a value
        2'b10   : cnt <= cnt + 1;
        2'b01   : cnt <= cnt - 1;
        default : cnt <= cnt;
    endcase
```

`if/else if` builds a **priority** structure — order matters, and it is
exactly what makes XY routing resolve X before Y. `case` is a flat
selection. Always include a `default` in combinational `case` blocks or
you can infer an unintended latch.

## S.6 `generate` — compile-time repetition

```verilog
    genvar p;
    generate
        for (p = 0; p < N_PORTS; p = p + 1) begin : g_pending
            assign pending[p] = |request_matrix[p*N_PORTS +: N_PORTS];
        end
    endgenerate
```

This is **not** a runtime loop. It tells the compiler "build five copies of
this hardware". You will see them in the Vivado scope tree as
`g_pending[0]`, `g_pending[1]` and so on.

The other use is conditional construction:

```verilog
    generate
        if (USE_CE != 0) begin : g_clock_enabled   ... end
        else             begin : g_free_running    ... end
    endgenerate
```

One branch is built, the other does not exist in the netlist. That is why
your elaboration log showed two different modules.

## S.7 Bit slicing and part-select

```verilog
    flit[29:28]                        // fixed slice: bits 29 down to 28
    score_flat[i*SCORE_W +: SCORE_W]   // indexed part-select
```

`+:` means "starting at this bit, take this many, going up". So
`[i*8 +: 8]` is "the 8 bits starting at bit i*8". The width must be
constant; the starting point may vary.

This exists because Verilog-2001 cannot pass arrays through module ports.
Five 8-bit scores become one flat 40-bit bus, sliced at both ends. You will
see this pattern everywhere in your project — it is the standard workaround,
not something clever.

## S.8 Concatenation and reduction

```verilog
    {`FT_HEAD, 2'd2, 2'd1, 26'h123456}    // concatenation: join into 32 bits
    {CNT_W{1'b0}}                          // replication: CNT_W copies of 0
    |request_matrix[p*5 +: 5]              // reduction OR: any bit set?
```

The reduction operator `|` applied to a vector gives a single bit: "is any
bit high?" That is how `pending` is computed — does this input have any
request at all.

## S.9 `function` and `task`

```verilog
    function [7:0] norm_occ;       // returns a value, no timing, synthesisable
        input [CNT_W-1:0] c;
        begin ... end
    endfunction

    task push;                     // a procedure; may consume time (@, #)
        input [DATA_W-1:0] d;
        begin ... end
    endtask
```

**Functions** return a value and execute in zero time — they synthesise
into combinational logic. `norm_occ` and `norm_cont` in the traffic monitor
are functions.

**Tasks** can contain delays and event controls, so they generally appear
in testbenches. `push` and `pop` are tasks.

## S.10 Macros and includes

```verilog
    `include "params.vh"      // paste that file in here
    `define DATA_W 32         // text substitution
    `DATA_W                   // becomes 32 before compilation
```

The backtick is what distinguishes a macro from an identifier. Macros are
global across the compilation; parameters are scoped to a module.

## S.11 How to read a module you have never seen

1. Read the header comment — it should tell you the purpose.
2. Read the port list. What goes in, what comes out?
3. Find the `always @(posedge clk)` blocks. **That is all the state.** A
   module's behaviour is defined by what it remembers.
4. Find the `always @*` and `assign` lines. That is the logic between
   states.
5. Only then read the details.

Applied to `traffic_monitor.v`: one sequential block (the wait counters —
so the wait counters are the *only* state in the whole module), and
everything else is combinational recomputation of occupancy, contention
and score every cycle. That single observation tells you most of what the
module does.

---

# PART T — VIVA QUESTION BANK

Each question: a **short answer** to say out loud, then the depth behind it.

## LEVEL 1 — Basics

**What is a Network-on-Chip?**
> A packet-switched network that replaces the shared bus between cores on a
> chip, so many pairs can communicate at once and wire lengths stay short.

Depth: a bus serialises — one master transmits at a time, and bus wires
grow longer and slower with every core added. A NoC uses routers and short
point-to-point links, so it scales with core count. Dally and Towles made
this argument in DAC 2001, your reference [1].

**Why five ports?**
> Four mesh neighbours plus the local core. It follows from the 2D mesh
> topology, it is not a free choice.

**What is a flit?**
> The unit of flow control — the data moved across a link in one cycle. A
> packet is split into flits: head, body, tail.

Depth: the head carries the address; body and tail reuse those bits for
payload. That is why the wormhole lock is needed.

**What does the router do?**
> Buffers arriving flits, computes which output each needs, resolves
> contention when several want the same output, and switches them through a
> crossbar.

## LEVEL 2 — RTL and parameters

**Why does `params.vh` exist?**
> So all nine modules agree on every constant. Depth, width and thresholds
> are defined once and swept with a one-line change.

**Why the include guard?**
> The file gets included by several modules in one compilation. Without the
> guard every constant would be redefined and warn.

**Why is `CNT_W` 4 and not 3?**
> Count must hold 0 to 8 inclusive — nine values. Three bits only reach 7,
> so `full` would never assert.

**Why count instead of comparing pointers?**
> With 3-bit pointers `wptr == rptr` means both empty and full — ambiguous.
> And the count is the occupancy signal the traffic monitor needs anyway.

**What does clock enable actually do on an FPGA?**
> It stops the flip-flop updating; it does not stop the clock. Artix-7 has
> no clock-gating cells, so the flip-flop's CE pin is the correct
> implementation. The saving is in reduced data toggling, not clock power.

This one matters. Claiming you gated the clock is wrong and catchable.

**Is your FIFO synchronous or asynchronous?**
> Synchronous in both senses: one clock for read and write, and a
> synchronous reset. An async FIFO would need Gray-coded pointers and
> synchronizers, which is only needed to cross clock domains.

**Why is the memory array not reset?**
> Deliberately — resetting it would force it into fabric flip-flops instead
> of distributed RAM. Stale data is unreachable because count is zero.

## LEVEL 3 — The adaptive mechanism

**What exactly is your contribution?**
> A traffic monitor built from three local signals, a classifier that picks
> one of three arbitration policies at run time, and clock-enable buffering
> — implemented on FPGA and compared against a fixed round-robin baseline
> under uniform and hotspot traffic.

Then immediately: adaptive arbitration is **not new**. Buffer-aware
arbiters have been published since at least 2009, and clock-gated
round-robin arbiters for NoC routers have recent FPGA work. What is yours
is the specific combination — a *graded multi-signal* score rather than a
binary `buffer_full` flag, selection between *distinct policies* rather
than priority boosting within one, and a measured FPGA comparison.

Saying this first protects everything else you claim. Claiming novelty you
cannot defend is what loses a review.

**Why occupancy, waiting and contention — why those three?**
> They answer three different questions: how close is this port to
> backpressure, how unfairly has it been treated, and how crowded is the
> output it wants. Any one alone has a blind spot.

**Why is the score normalised?**
> The three signals have ranges 0-8, 0-255 and 0-5. Weighting them raw lets
> waiting overflow the 8-bit score and swamp the others. Each is scaled to
> 0-255 first.

**Why do the weights sum to 8?**
> So the divide-by-total is a three-bit shift instead of a divider.

**Where do thresholds 64 and 128 come from?**
> They are design parameters to be fixed by simulation sweep, not
> standards. We present them as parameters so they cannot be accused of
> being tuned to one case.

Do **not** invent a justification. "We will tune them" is the strong answer.

**Five ports give five scores. How do you get one class?**
> Maximum, because backpressure starts at the single worst-loaded port. The
> mean would average one port in trouble against four idle ones. Both are
> implemented; maximum is the active setting.

**How do you guarantee no port starves?**
> A hard override. Any port waiting past 200 cycles forces HIGH mode
> regardless of score. The weighted score is a performance heuristic and
> can be outvoted; fairness needs a mechanism that cannot be.

Depth: the waiting term alone contributes at most 63, below the LOW
threshold of 64 — so waiting time by itself could never change the mode.
Retuning weights just moves the blind spot. Separating the guarantee from
the heuristic removes it.

**Why keep routing fixed?**
> So any measured improvement is attributable to arbitration and not to a
> different path. It also keeps deadlock freedom for free.

**Why is XY routing deadlock-free?**
> It removes the Y-to-X turns, so the channel dependency graph has no
> cycle, and deadlock requires a cycle.

**Why three modes, not two or five?**
> Three is the smallest number giving distinct low, medium and high
> behaviour. Each step adds exactly one signal. Two collapses to
> simple-versus-complex and loses the middle; more modes means another full
> arbiter in silicon and another region to tune and verify.

**Why not iSLIP / matrix arbiter / lottery?**
> Matrix gives LRU-like fairness at higher area but uses no traffic
> information. iSLIP is for iterative VC allocation and adds latency we do
> not need. Lottery is non-deterministic and hard to prove fair. And our
> three modes already contain round-robin and oldest-first as special
> cases.

## LEVEL 4 — Verification and implementation

**How do you know your simulation is correct?**
> Self-checking testbenches — 67 checks on the FIFO, 258 exhaustive checks
> on routing — plus seeded-bug testing, where we deliberately break the
> design and confirm the test catches it.

Then describe one: break the count decrement, the count checks fail,
restore it, they pass. That sentence is worth more than any coverage
number.

**What does "exhaustive" mean for your routing test?**
> Every router position against every destination in the 4x4 mesh — 256
> combinations. The input space is small enough to test completely, so no
> corner case is untested.

**How will you measure power?**
> Post-implementation simulation with SAIF output, `read_saif`, then
> `report_power`. Both builds driven with identical stimulus including
> identical idle gaps. It is a tool estimate from simulated activity, not a
> board measurement.

**What is Fmax and how do you get it?**
> The highest clock the design can run at. From the timing report:
> 1/(period - worst negative slack). We report it for both the baseline and
> the adaptive router.

**What is energy per packet and why does it matter?**
> Total energy divided by packets delivered. It stops you claiming a win
> by saving power while going slower.

## LEVEL 5 — The hard ones

**Why depth 8, not 4 or 16?**
> Flow control sets a floor — the buffer must cover the round-trip credit
> latency or the link stalls with no congestion at all. Depth 4 also makes
> occupancy nearly binary, which destroys the graded signal our monitor
> depends on. Depth 16 roughly doubles buffer power for latency gains that
> have already flattened. And it is a parameter: we will sweep 4, 8 and 16
> and justify the choice with data.

That last sentence is the one that actually answers the question.

**Why round-robin as the baseline?**
> Because it is what the base paper uses, so the comparison is against a
> published design rather than a strawman. It is also the fair,
> starvation-free default, which makes it a hard baseline rather than an
> easy one.

**Is your adaptive arbiter always better than round-robin?**
> No, and we do not claim that. With equal occupancy and equal waiting it
> reduces to round-robin, so under uniform traffic it should match rather
> than beat the baseline. The gain is expected under hotspot traffic.

Never claim "always better". Conceding the bound is what makes the rest
credible.

**How do you know your power reduction is real?**
> Same source file, one parameter difference, identical stimulus, and
> SAIF-based activity. If the number is small we will report it as small.

**Why not adaptive routing?**
> Because then improvements could come from the path rather than the
> arbitration, and we would lose XY's free deadlock guarantee. Adapting the
> path is what the closest related work does — adapting the arbitration
> decision is the gap it leaves.

**Why not an asynchronous FIFO?**
> The whole router is one clock domain, so there is nothing to cross. Async
> FIFOs belong in GALS designs where each tile has its own clock — a
> reasonable Phase-2 direction.

**Isn't the grant feedback into the monitor a combinational loop?**
> No — the waiting counter is a register, so the loop is broken by a clock
> edge.

**Doesn't running all three arbiters cost power?**
> Yes, and we will measure it. The arbiters are small relative to the
> 32-bit datapath, and operand isolation is the standard remedy if the
> measurement says it matters.

**What is the biggest risk to the project?**
> Timing closure if the adaptive arbiter lands on the critical path. The
> mitigation is to register the traffic score one cycle ahead of the grant,
> since the score changes slowly relative to the arbitration decision.

Having a named risk with a named mitigation is much better than claiming
there is none.

**What is not done yet?**
> Three arbiters, the selector, the crossbar and the top-level integration.
> The six blocks that exist are verified individually but not yet connected,
> and there is one open interface question between the FIFO and routing —
> routing must see the head flit before it is dequeued, and the current
> FIFO is registered-read.

Raising this yourself is much stronger than being caught by it.

---

# PART U — STUDY ORDER

If you have limited time, learn it in this order:

1. **Data path vs control path** (Part A.2). Everything else hangs off it.
2. **The flit format** (Part C). You cannot read a waveform without it.
3. **The FIFO** (Part D), especially why `count` exists and what `USE_CE`
   changes.
4. **XY routing and the wormhole lock** (Parts F, G). The lock is your
   strongest demo.
5. **The score arithmetic** (Part J), including the normalisation bug and
   why the weights sum to 8.
6. **The starvation override** (Part K.3). This is the sharpest piece of
   design thinking in the project.
7. **Verification and bug seeding** (Part E). This is what separates you
   from teams that only ran a simulation once.

Then read the viva bank out loud. Answers you can only write are not
answers you have.

