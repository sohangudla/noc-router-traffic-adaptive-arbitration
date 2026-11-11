# Why this, and not that

Every choice in the project, and the alternative you did not take.
Format is the same each time: what you used, what you rejected, and one
sentence to say out loud.

---

# 1. NETWORK AND ROUTER SHAPE

## Five ports
**Used:** North, South, East, West, Local.
**Why not four, or eight?** Four would leave the local core unable to inject
or receive. Eight would mean diagonal links, which double the wiring for a
small latency gain.
**Say:** *"Four neighbours plus the local core. It follows from the mesh, it
isn't a free choice."*

## 2D mesh topology
**Used:** a grid.
**Why not a ring?** A ring is cheaper but latency grows with the number of
nodes — a packet may travel halfway round.
**Why not a tree?** A tree has a root that becomes a bottleneck for all
cross-traffic.
**Why not a torus?** A torus adds wrap-around links that improve latency but
are long wires, which hurt timing on an FPGA.
**Say:** *"A mesh has short, equal-length links and scales in two
dimensions. It is the standard choice for on-chip networks."*

## Wormhole switching
**Used:** the packet is split into flits and streams through.
**Why not store-and-forward?** The router would have to buffer a whole
packet before sending any of it — much bigger buffers, much higher latency.
**Why not virtual cut-through?** Better latency than store-and-forward, but
it still needs buffer space for an entire packet in case of a block.
**Say:** *"Wormhole needs only a few flits of buffer per port instead of a
whole packet, which is why it is standard for on-chip networks."*

## 32-bit flits
**Used:** 32 bits.
**Why not 16?** More flits per packet, so more header overhead and more
cycles per message.
**Why not 64?** The crossbar doubles in width, and the buffers double in
area and power, for bandwidth we do not need.
**Say:** *"32 bits matches the core word width, and the reference
architecture we compare against also uses 32."*

---

# 2. THE BUFFER

## Input buffering
**Used:** a queue at each input.
**Why not output buffering?** An output buffer must accept up to five flits
in one cycle, so it needs five times the write bandwidth.
**Say:** *"Input buffering needs one write port per queue instead of five."*

## Depth of 8
**Used:** 8 flits.
**Why not 4?** Two reasons. Flow control needs the buffer to cover the
round-trip time for the acknowledgement, which is roughly four to six
cycles — depth 4 sits right at the edge and the link stalls even with no
congestion. And with multi-flit packets, depth 4 makes the "how full"
signal almost on/off, which destroys the graded measurement the traffic
monitor depends on.
**Why not 16?** Buffers dominate router power. Doubling depth roughly
doubles buffer power for latency gains that have already flattened out.
**Say:** *"Four is too shallow for the flow control and kills our occupancy
signal. Sixteen doubles the power for nothing. And it is a parameter — we
will sweep 4, 8 and 16 and justify it with data."*

## A counter, not a pointer comparison
**Used:** an explicit count of how many flits are inside.
**Why not compare the read and write pointers?** When they are equal it can
mean empty or full — you cannot tell which.
**Why not an extra pointer bit?** That works, but you still would not have
the occupancy number, and the traffic monitor needs it.
**Say:** *"Equal pointers are ambiguous. And the count is the occupancy
signal the monitor needs anyway, so it costs nothing."*

## A peek output
**Used:** the first flit is visible without removing it.
**Why?** Routing must read the destination *before* the flit is sent, and
the flit must win arbitration before it leaves. A normal read would remove
it too early.
**Why not add a pipeline stage instead?** That works, but costs a cycle of
latency on every hop.
**Say:** *"We have to know where a flit is going before we decide to send
it, so we look without taking."*

## No virtual channels
**Used:** one queue per port.
**Why not?** The reference architecture has four per port. Virtual channels
add a whole allocation stage, separate buffers for each channel and a much
larger allocator. More importantly, they would make it harder to say that
an improvement came from our arbitration rather than from the extra
channels.
**Say:** *"It is a deliberate simplification so any gain is clearly from the
arbitration. Virtual channels are a natural next step."*

## Distributed RAM, not block RAM
**Used:** LUT-based memory.
**Why not block RAM?** Block RAM reads are synchronous — you cannot look at
the first flit without a clock edge, so the peek output would be
impossible. Also 256 bits is far too small to justify a block.
**Say:** *"Block RAM cannot give us the instant look at the head flit that
routing needs."*

## One clock, not two
**Used:** a synchronous FIFO.
**Why not asynchronous?** An async FIFO crosses two clock domains and needs
Gray-coded pointers and synchronisers. The whole router runs on one clock,
so there is nothing to cross.
**Say:** *"There is only one clock in this router. Async FIFOs belong in
designs where each tile runs at its own frequency."*

## Synchronous reset
**Used:** reset acts on a clock edge.
**Why not asynchronous reset?** On this FPGA family, asynchronous reset
release is not aligned to the clock, which creates timing problems and can
stop the tools optimising registers.
**Say:** *"Xilinx recommend synchronous reset on this family."*

## The memory array is not reset
**Used:** only the pointers and counter are cleared.
**Why?** Resetting the memory would force it into flip-flops instead of RAM,
wasting logic. Old data is unreachable anyway because the count is zero.
**Say:** *"Resetting the memory would stop it being inferred as RAM, and the
old contents can never be read."*

---

# 3. ROUTING

## XY, fixed
**Used:** finish X, then Y, then deliver.
**Why not adaptive routing?** Two reasons. If the path can change, we could
not tell whether an improvement came from the route or from the
arbitration — and attribution is the whole point of the study. And fixed XY
gives freedom from deadlock with no extra hardware.
**Careful:** do NOT say adaptive routing always deadlocks. Safe adaptive
schemes exist — turn model, odd-even, Duato's protocol. The honest reason
is attribution and simplicity.
**Why not source routing?** The sender would compute the whole path and put
it in the header, which makes the header bigger and the network rigid.
**Say:** *"We keep the path fixed so every gain is attributable to
arbitration, and XY is deadlock-free for free."*

## Why X before Y specifically
**Used:** X always resolved first.
**Why not Y first?** YX works equally well — it is the same idea mirrored.
What matters is that everyone uses the *same* order.
**Why not let it vary?** Then packets could turn both ways and form a
circular wait, which is deadlock.
**Say:** *"Either order works as long as it is consistent. Fixing one order
removes the turns that could close a loop."*

## The wormhole lock
**Used:** remember the head flit's exit for the rest of the packet.
**Why not route every flit?** Only the head carries an address; the others
use those bits for data. Routing them would read data as an address and
split the packet between two exits — silently, with no error.
**Say:** *"Without it a packet gets torn in half and nothing reports an
error."*

---

# 4. LOW POWER

## Clock enable
**Used:** the flip-flop's hold input.
**Why not clock gating?** This FPGA has no clock-gating cells. Gating a
clock in logic creates skew and fails timing.
**Why not power gating?** The FPGA fabric does not let you switch off power
to a region. It also loses stored data — fatal for a buffer — and has a
wake-up delay.
**Why not lower the voltage or frequency?** Not controllable on this board,
and it would slow everything down.
**Say:** *"Clock enable is the correct FPGA version of the idea. It keeps
the data, costs no wake-up time, and targets switching power, which is the
larger part on an FPGA."*

**Do NOT say:** "we switch off the clock." The clock still reaches every
flip-flop. You stop the register updating, not the clock.

**Do NOT say:** "normal FIFOs waste power every cycle." Synthesis already
adds clock enables automatically. What is true is that *our baseline* is
built to reload every cycle so there is something real to compare against.

---

# 5. TRAFFIC SENSING

## Three signals
**Used:** how full, how long waiting, how crowded the exit.
**Why not just how full?** That is what the earlier published work does, and
it misses a port that has waited a long time with a nearly empty buffer.
**Why not add more signals?** Each one costs logic and another weight to
tune, and these three already answer the three different questions:
how close to blocking, how unfairly treated, how contested.
**Say:** *"Each of the three answers a different question. Any one of them
alone has a blind spot."*

## Only local information
**Used:** everything measured inside this router.
**Why not ask the neighbours?** Their information takes time to arrive, so
it is out of date when it gets here. Published work has to *predict* around
that staleness.
**Say:** *"Nothing crosses a link, so nothing can be out of date. We get
accurate information for free by only looking at ourselves."*

## Take the maximum of the five scores
**Used:** the highest.
**Why not the average?** One port about to overflow is a problem even if the
other four are empty — an average hides exactly the case you care about.
Our own simulation shows it: one hot port gives maximum 134 and average 26.
**Why not add them up?** The same as an average, just scaled.
**Say:** *"Blocking starts at one port, not at the average port."*

## Normalise before weighting
**Used:** all three scaled to 0-255 first.
**Why?** They have very different natural ranges — 0 to 8, 0 to 255, 0 to 5.
Weighting them raw lets the waiting term reach 510 and swamp the others.
We found this with the model before writing the hardware.
**Say:** *"Without it, one term drowns the other two and the weights mean
nothing."*

## Weights that add to 8
**Used:** 3, 2, 3.
**Why do they have to add to a power of two?** Because after weighting you
divide by the total. Division is expensive in hardware; dividing by 8 is
just a shift, which is free.
**Say:** *"They add to eight so the divide becomes a shift instead of a
divider."*

## 8-bit score
**Used:** 0 to 255.
**Why not 4 bits?** Too coarse — only 16 levels to place two thresholds in.
**Why not 16 bits?** Wider comparators and adders for precision we cannot
use.
**Say:** *"Eight bits gives enough resolution for the thresholds without
widening the arithmetic."*

## A saturating waiting counter
**Used:** stops at 255 and holds.
**Why not let it wrap to zero?** Then the oldest packet in the router
suddenly looks like the youngest — the exact failure the counter exists to
prevent.
**Say:** *"If it wrapped, the longest-waiting port would look like the
newest one."*

---

# 6. CLASSIFICATION

## Three modes
**Used:** low, medium, high.
**Why not two?** You lose the middle. It becomes "simple or complex" with
nothing in between.
**Why not four or five?** Each extra mode is another complete arbiter built
in hardware, plus another region of settings to tune and test.
**Say:** *"Three is the fewest that gives genuinely different behaviour at
light, medium and heavy load."*

## Thresholds of 64 and 128
**Used:** those two numbers.
**Why those?** They are starting points, not established values.
**Say:** *"They are parameters to be fixed by sweeping in simulation. We
present them as parameters exactly so we cannot be accused of tuning them
to one favourable case."*
**Do not** invent a justification for the specific numbers.

## A separate safety rule instead of heavier weights
**Used:** any port waiting 200 cycles forces the fair mode.
**Why not just give waiting time a bigger weight?** Because a weighted
average can always be outvoted. In fact the waiting term alone can only
reach 63, which is below the low threshold of 64 — so waiting time by
itself could *never* change the mode. Raising its weight just moves the
blind spot onto one of the other two.
**Say:** *"A weighted average always has a blind spot. Separating the
fairness rule from the score removes the problem instead of moving it."*

## Why 200 cycles
**Used:** 200.
**Why not 50, or 1000?** Too low and it fires constantly, so the router
never uses the cheaper modes. Too high and a port waits a long time first.
**Say:** *"Another parameter to be tuned. It has to be long enough not to
fire in normal traffic and short enough to bound the worst case."*

---

# 7. ARBITRATION

## Round-robin as the baseline
**Used:** plain take-turns.
**Why compare against that?** It is what the published reference
architecture uses, it is fair by construction, and it cannot starve anyone.
**Why not compare against something weaker?** Because then the comparison
would prove nothing.
**Say:** *"It is a hard baseline, not one we built to lose."*

## These three policies
**Used:** round-robin, occupancy-aware, age plus congestion.
**Why not fixed priority?** It starves the low-priority ports permanently.
**Why not a matrix arbiter?** Similar fairness at more area, and it uses no
traffic information — so it adds nothing new.
**Why not iSLIP?** It is built for repeated allocation rounds with virtual
channels, and adds latency we do not need.
**Why not random or lottery?** Non-deterministic, and you cannot prove
fairness.
**Why not oldest-first?** That is our high mode with the congestion weight
set to zero — it is contained in what we built, not excluded.
**Say:** *"Each mode adds exactly one more signal than the last, and the
classic alternatives are either contained in ours or ruled out for a
specific reason."*

## Five arbiters, one per output
**Used:** each output decides independently.
**Why is that safe?** Each input asks for exactly one output, so no input
can be given away twice. The exclusion is structural.
**Say:** *"Each input requests one exit, so the five decisions cannot
conflict."*

## One shared take-turns pointer
**Used:** all three policies read the same pointer.
**Why not one each?** They would drift apart, because only the selected one
would move. Switching modes would then land on an order reflecting traffic
from long ago.
**Say:** *"One pointer keeps all three in step, so changing mode has no
history attached."*

---

# 8. IMPLEMENTATION AND TOOLS

## FPGA, not ASIC
**Used:** Artix-7.
**Why not ASIC?** No fabrication access, no time, and no way to verify
physically. An FPGA gives real timing, area and power figures in a
semester.
**Say:** *"We can actually build and measure it."*

## Verilog
**Used:** Verilog-2001.
**Why not VHDL?** Either works; Verilog is what we know and what the
reference work uses.
**Why not SystemVerilog?** Better verification features, but tool support
for the version we have is limited, and we do not need the extra features.
**Say:** *"Verilog is well supported by the tools we have."*

---

# 9. VERIFICATION

## Self-checking testbenches
**Used:** the test decides pass or fail itself.
**Why not read the waveform?** A human reading waveforms misses things, and
the answer depends who is looking. A self-checking test gives the same
answer every time.
**Say:** *"The test decides, not the person watching."*

## A model written first, in Python
**Used:** the expected values come from a separate model.
**Why not compute the expected value from the design?** Then the test only
confirms the design does what it does. It cannot find a mistake in the
design, because it shares the mistake.
**Say:** *"If the expected answer comes from the thing being tested, the
test proves nothing."*

## Exhaustive testing for routing
**Used:** every position against every destination — 256 cases.
**Why not sample some?** Because we do not have to. The input space is small
enough to test completely, and then no case is left untested.
**Say:** *"When you can test everything, you should."*

## Deliberately breaking the design
**Used:** seed a bug, confirm the test catches it, put it back.
**Why?** A test that has never failed has not been shown to work.
**Say:** *"It shows the tests detect faults, not just that they run."*

## Testing each block separately
**Used:** one testbench per block.
**Why not just test the whole router?** Because faults hide. We found a
pointer running one cycle late, which halved the arbitration rate — the
router would still have *worked*, just at half speed, with nothing
reporting an error. A whole-router test would probably have accepted it.
**Say:** *"Some faults do not break anything visibly. This one only showed
up because the block was tested on its own."*
