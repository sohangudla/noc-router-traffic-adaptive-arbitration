# Demo Script — what to show, and the words to say

For the 28 September evaluation. Read this out loud twice before the day.

---

## PART 1 — Show the console, not the waveform

A waveform is rows of wiggling lines and takes five minutes to explain.
Your `tb_ctrl_chain` testbench prints a **table**, and a table explains
itself.

So: **run the simulation, then click the Tcl Console tab and present that.**
Have a waveform open in another tab only in case someone asks for it.

If the room cannot see the console clearly, take a screenshot of it
beforehand and put it on a slide. A screenshot that everyone can read beats
a live window nobody can.

---

## PART 2 — The nine words you need

You already know four of them. Every one of these is a **column in the
table you will be showing**, which means learning the table *is* learning
the vocabulary.

| Word | What it means, plainly | Where you see it |
|---|---|---|
| **flit** | One 32-bit chunk. A packet is cut into flits. Small packets are a single flit. | the `head flit` column |
| **type / destX / destY / payload** | The four fields inside a flit. You already know these. | the 8 hex digits |
| **FIFO / buffer** | A queue with 8 slots, one per input port. Flits wait here. | the `buffered` column |
| **occupancy** | How many flits are in that queue right now, 0 to 8. | the `buffered` column |
| **direction** | Which of the five exits this flit needs. | the `direction` column |
| **request** | "This input wants that exit." | the `requests` column |
| **contention** | How many inputs want the *same* exit. | the `contention` column |
| **waiting time** | How many cycles this port has asked and been refused. | the `waited` column |
| **score / class** | One number combining the three measurements, and the LOW / MEDIUM / HIGH label it produces. | the `score` column and the line underneath |

**If you learn nothing else, learn this sentence:**

> The three measurements — how full, how long waiting, how crowded the exit
> — are combined into one score, and the score decides which arbitration
> policy the router uses.

That one sentence is the project.

---

## PART 3 — The script

Run the simulation. Scroll to the top of the console. Then work down.

### Opening (10 seconds)

> "This simulation connects six of our modules together and pushes real
> flits through them. Each stage is driven by the stage before it — nothing
> here is hand-written except the flits we inject."

### Cycle 1 — one flit

Point at the table.

> "We have injected one flit at the Local port, destined for node (2,1).
> This router sits at (0,1)."

Point at the **direction** column.

> "Destination X is 2. Our X is 0. Two is greater than zero, so the flit
> must travel EAST. The router worked that out from four bits inside the
> flit."

Point at the **requests** column.

> "That decision has already become an entry in the request matrix — input
> Local wants output East."

Point at the class line at the bottom.

> "One flit, an almost empty buffer, nothing waiting. The router classifies
> this as LOW traffic."

### Cycle 2 — contention appears

> "Now North injects a flit for node (3,1). Three is also greater than
> zero, so it also needs EAST."

Point at the **contention** column — it now reads 2.

> "Contention on East is now two. Notice that nobody told the router this.
> It fell out of the request matrix — two entries in the same column."

This is the best moment in your demo. Pause on it.

### Cycle 4 — the other directions

> "West injects for node (0,3). The X coordinate already matches, so it
> moves in Y — NORTH. East injects for (0,1), which is where we are, so
> that flit has arrived — LOCAL."

> "Four ports active, three different exits, and the class has started to
> rise as the buffers fill."

### Buffers full — the class reaches HIGH

> "We keep injecting. The buffers fill to eight, the waiting counters climb,
> and the router escalates to HIGH on its own."

Point at the override marker — it is **not** showing.

> "Importantly, the starvation override has not fired. The router reached
> HIGH from the score alone. These are two separate mechanisms."

### Past 200 cycles — the override

> "Now we let it run. Nothing is ever served, because there is no arbiter in
> this chain yet."

Point at the `<-- STARVATION OVERRIDE` marker.

> "At 200 cycles of being refused, a hard override fires and forces HIGH
> mode regardless of what the score says. The score is a performance
> heuristic and can be outvoted; this override cannot. That is what makes
> freedom from starvation a guarantee rather than a hope."

Point at the **waited** column, showing 255.

> "And the waiting counters have stopped at 255 rather than wrapping round
> to zero. A counter that wrapped would make the oldest packet in the router
> look like the youngest."

### Closing (10 seconds)

> "So a flit enters a buffer, is routed, becomes a request, is measured,
> scored and classified — and the class changes for two different reasons at
> two different times. That is the complete control path."

---

## PART 4 — The five questions you will be asked

Short answers. Say them and stop talking.

**"Why is there no arbiter in this simulation?"**
> The three arbitration policies and the selector are implemented and
> verified separately. This chain deliberately leaves them out so the
> escalation is visible — nothing is ever served, so the router has to
> notice on its own. We can show the arbiter results if you would like.

**"Does the router work?"**
> Eleven blocks are verified individually and the control path runs end to
> end. Integration into a top-level router is the next task. We are not
> claiming a working router today.

**"What is your contribution?"**
> The combination and the measurement, not the concept. Adaptive
> arbitration is not new. What we could not find is a score combining
> occupancy, waiting time and contention selecting between three distinct
> policies, with clock-enable buffering, measured on FPGA.

**"Is the traffic classifier new?"**
> No. Classifying congestion into levels by threshold is established. What
> we have not found is a classifier over that composite of three signals
> driving policy selection, with a separate override for starvation.

**"Why a FIFO depth of 8?"**
> Flow control sets a floor - a shallower buffer stalls the link even with
> no congestion. Depth 4 also makes occupancy nearly binary, which destroys
> the graded signal our monitor needs. It is a parameter, and we will sweep
> 4, 8 and 16 and justify it with data.

If you are asked something you cannot answer: **"I don't have that number
yet — we will have it after synthesis."** That is a complete answer. Do not
guess, and do not invent a figure.

---

## PART 5 — If something goes wrong

- **The simulation will not launch.** Show the saved console text file from
  `results/`. Say "here is the run from yesterday" and continue. Do not
  debug in front of the panel.
- **A number on screen differs from a number on your slide.** Say "the
  slide is from an earlier run, the live result is correct" and move on.
- **You lose your place.** Go back to the one sentence: *three measurements
  become one score, and the score picks the arbitration policy.* Everything
  reconnects from there.

---

## PART 6 — Before the day

- Run it once and save the console to `results/`.
- Screenshot the console, in case the live run fails.
- Read Part 3 out loud, twice. Silent reading is not rehearsal - you will
  only find the sentences you cannot say by saying them.
- Whoever presents this section should be able to answer Part 4 without
  looking.
