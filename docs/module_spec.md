# Module specifications

Fix these before coding. A contract changed halfway through costs a week.

## 1. fifo_ce — input buffer (written)

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `clk` | in | 1 | |
| `rst` | in | 1 | synchronous, active high |
| `wr_en` | in | 1 | write request; ignored when `full` |
| `din` | in | 32 | flit in |
| `rd_en` | in | 1 | read request; ignored when `empty` |
| `dout` | out | 32 | flit out, valid the cycle AFTER `rd_en` |
| `count` | out | 4 | occupancy 0..8 → traffic monitor |
| `empty` | out | 1 | |
| `full` | out | 1 | → drives `ready` back to the upstream router |
| `ce_active` | out | 1 | high when a real read or write happened |

Parameter `USE_CE`: 1 = clock-enabled, 0 = always-clocked baseline.
Both honour the read contract; they differ only in idle switching activity.

**Read contract.** Assert `rd_en` for one cycle while `empty` is low. The
flit is valid on `dout` during the following cycle. Do not sample `dout`
at any other time — the two variants legitimately differ there.

## 2. xy_route — route computation

Input `flit[31:0]`, `cur_x[1:0]`, `cur_y[1:0]`. Output `dir[2:0]`.

```
dest_x > cur_x            → EAST
dest_x < cur_x            → WEST
dest_x = cur_x, dy > cy   → NORTH
dest_x = cur_x, dy < cy   → SOUTH
both equal                → LOCAL
```

Purely combinational. X is completed before Y, which is what makes the
channel dependency graph acyclic and the network deadlock-free.

**Wormhole lock — do not skip this.** Only a head flit is routed. Body and
tail flits must reuse the head's decision, or a packet gets split across two
output ports. Each input port needs a small register holding the locked
direction, set on head, cleared on tail. This is the single easiest
functional bug to introduce in the whole project.

## 3. req_gen — request matrix

Five 3-bit directions in, `request_matrix[24:0]` out.
Bit `(i*5 + j)` = input `i` requests output `j`. Combinational.

## 4. traffic_monitor

- occupancy: the five `count[3:0]` values, straight from the FIFOs
- waiting: five 8-bit saturating counters — increment when a port has a
  pending request that was not granted, clear on grant. Must saturate at
  `WAIT_MAX`, never wrap; a wrapping counter turns the oldest packet into
  the youngest.
- contention: per output, how many inputs request it (0..5, 3 bits)

Score per port: `W_OCC*occ + W_WAIT*wait + W_CONT*cont`, clamped to 8 bits.

**Open decision.** Five ports produce five scores, but the classifier emits
one router-level class. Decide now whether the router class comes from the
maximum or the mean of the five, write it down, and be able to defend it.
Maximum reacts to the worst-loaded port; mean reacts to overall load.

## 5. classifier

`score ≤ TH_LOW` → LOW; `≤ TH_HIGH` → MEDIUM; else HIGH.
Thresholds are parameters, to be fixed by sweeping in simulation.

## 6. the three arbiters

Each takes the 25-bit request matrix and produces a 25-bit grant matrix.
One arbiter instance per output port, five per policy.

- `arb_rr` — rotating pointer only
- `arb_occ` — higher occupancy wins, RR pointer breaks ties
- `arb_age` — `wait + W_CONG*occupancy`, highest wins, RR breaks ties

Invariant for all three: at most one grant per output, and no input granted
to two outputs in the same cycle. Check this in every arbiter testbench.

## 7. arb_select

Multiplexes the three grant matrices using `class[1:0]`.

Power note: as drawn, all three arbiters compute every cycle and you pay
all three. If area or power turns out to matter, add operand isolation —
hold the inputs of the two unselected arbiters steady so they do not
toggle. Be ready for this question; it is the obvious one to ask about a
low-power design.

## 8. crossbar

Five 32-bit inputs, 25-bit grant, five 32-bit outputs. Pure multiplexing.
