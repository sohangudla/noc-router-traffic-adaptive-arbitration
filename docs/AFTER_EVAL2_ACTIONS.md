# After Evaluation-2 — the four things they raised

---

# 1. "Why 200 for the starvation threshold?"

This is a fair question and there is a real answer. The number is not
arbitrary — it has to sit between two hard limits.

## The lower limit: how long a port can legitimately wait

Under plain round-robin, the worst case is that all four other ports are
ahead of you, and each is sending its longest possible packet.

```
   longest packet that fits in a buffer          =  8 flits
   number of other ports                         =  4
   worst legitimate wait  =  4 x 8               = 32 cycles
```

So if the threshold were anywhere near 32, it would fire during perfectly
normal traffic, and the router would sit permanently in the expensive mode.
The cheaper modes would never be used, and the adaptive scheme would be
pointless.

## The upper limit: the counter must not have saturated

The waiting counter stops at 255 and holds. Once it saturates you can no
longer tell 255 from 1000 — the information is gone. So the threshold must
fire while the number still means something.

## Where 200 sits

```
    32   worst legitimate wait
   200   our threshold          -  6.2 x the worst normal wait
   255   counter saturates      -  55 cycles of headroom remaining
```

**The answer to give:**

> *"It has to be far enough above the worst legitimate wait that it never
> fires in normal traffic, and far enough below the counter's limit of 255
> that the flag is raised while the number still means something. The worst
> legitimate wait is four other ports each sending an eight-flit packet,
> which is 32 cycles. Two hundred is about six times that, and leaves 55
> cycles of headroom before the counter saturates."*

**If pushed further:**

> *"It is still a parameter. We will sweep it alongside the two score
> thresholds and report what the data says."*

## Do the same for the other two thresholds

They said: *if you pick a value you must know why.* That applies to 64 and
128 as well, and you do not yet have an answer for those. Before the next
review, sweep them and produce a plot. That converts the weakest part of
your defence into a result.

---

# 2. "Present a literature survey summary"

They accepted it this time but asked for a summary slide next time. One
slide, one row per paper:

| Paper | What it does | What we take / how we differ |
|---|---|---|
| [1] Dally & Towles | established the NoC idea | the basic router organisation |
| [2] Rane et al. | FPGA verification of a mesh NoC | verification approach |
| [3] SRCPAR | predicts congestion to change the **route** | we change the **arbitration** instead |
| [4] Sivagamasundhari | adapts the routing path, power gating, virtual channels | closest related work; its stated future work is non-uniform traffic |
| [5] Bhargavi et al. | five-port wormhole router, round-robin | our router organisation and our baseline |
| [6] Liu & Lai | arbiter that boosts priority on a **full** buffer | we use a **graded** three-signal score instead |
| [7] Srrayvinya et al. | low-power VC router, sorting instead of round-robin | different low-power approach |
| [8] Somisetty et al. | congestion-aware odd-even routing + fair arbitration | again routing-side; ours is arbitration-side |

The pattern that emerges is worth stating out loud: **almost all prior work
adapts the routing path. We adapt the arbitration decision and hold the
path fixed.** That one sentence positions you against eight papers at once.

---

# 3. "Show waveforms, or at least scenarios"

You said waveforms are complex to present. They agreed, but asked for
scenarios. That is easier than it sounds.

Do not open a waveform and scroll around. Instead prepare **three or four
fixed screenshots**, each with only the signals that matter, each with the
cursor already on the interesting moment.

Suggested four:

| Scenario | Signals to show | The moment |
|---|---|---|
| Buffer wraparound | `wr_en, rd_en, wptr, rptr, cnt` | `wptr` going 7 to 0 while `cnt` carries on normally |
| Simultaneous read and write | `do_wr, do_rd, cnt` | both high, `cnt` flat |
| Wormhole lock | `flit, flit_valid, dir, locked, lock_dir` | body flits holding EAST while their payload says otherwise |
| Starvation override | `wait_cnt, starved, traffic_class` | `starved` rising and the class stepping to HIGH |

**How to prepare each one:** run the simulation, add only those signals,
set the radix (hex for flits, unsigned decimal for counters), zoom to the
moment, screenshot. Put each on a slide with one sentence underneath.

That gives them waveforms without you navigating a waveform live.

---

# 4. "Is the project going according to the base paper?"

You are worried you overstated this. Let me lay out what is actually true,
because it is better than you think — and then give you the precise wording
so you never have to worry about it again.

## What is genuinely true

Your router really does follow [5]'s micro-architecture:

| | [5] | Yours |
|---|---|---|
| ports | five: four links plus local | same |
| switching | wormhole | same |
| flit width | 32 bits | same |
| buffering | input-buffered FIFOs | same |
| routing | XY deterministic for mesh | same |
| packet structure | header / payload / tail | same |
| arbitration | round-robin | same, as your baseline |

That is not a stretch. Seven rows of genuine correspondence.

## Where the claim gets loose

Two places, and both are fixable with wording:

**[5]'s own contribution is not what you are doing.** Their paper is about
an automated framework that generates NoCs for mesh, torus, BFT and custom
topologies. You are building one router with adaptive arbitration. You took
their *router micro-architecture*, not their *contribution*.

**You omit two things they have.** No virtual channels, and credit-based
flow control is not implemented yet.

## The wording that is exactly true

> *"We take the router micro-architecture from [5] — five ports, 32-bit
> flits, input buffering, XY routing, wormhole switching — and its
> round-robin arbiter is our baseline. We do not implement their automated
> multi-topology framework, which is that paper's own contribution, and we
> omit their virtual channels to keep any improvement attributable to the
> arbitration. Our addition is the traffic sensing and policy selection,
> which [5] does not have."*

Say that and every part of it is verifiable by anyone who reads the paper.

## On finding a different paper that matches better

I would not go looking for a paper to make a past statement true. That
tends to unravel: the evaluators can read whatever you cite, and a base
paper chosen to fit a claim rather than the work is obvious on inspection.
It also makes your contribution look smaller, because the closer the paper
is to what you built, the less of it is yours.

What is worth doing — and what they effectively asked for — is a proper
literature search so your survey is accurate and complete. If a paper
genuinely closer to your design exists, you should cite it because that is
correct practice, not because it patches a claim. I am glad to run that
search with you.

The honest position is also the strong one here: **the organisation is
taken from published work, deliberately, so that the comparison means
something. The adaptive arbitration is yours.** That is a completely normal
shape for a final-year project, and nobody will think less of it.

---

# Before the next review

- [ ] Sweep `WAIT_PANIC`, `TH_LOW` and `TH_HIGH`; produce a plot for each
- [ ] Build the one-slide literature summary table
- [ ] Capture the four waveform screenshots
- [ ] Fix the base-paper wording in the deck and the report
- [ ] Repair `tb_xy_route.v` and get the 258-check result back
