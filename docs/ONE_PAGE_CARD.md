# One page. Print it. This is enough.

---

## You already know the data path. Everything attaches to it.

```
   flit arrives  →  sits in a BUFFER  →  gets ROUTED  →  waits its TURN  →  leaves
                         |                    |               |
                    how full is it?      which exit?     who goes first?
                         |                    |               |
                    ─────┴────────────────────┴───────────────┴─────
                              that is the whole control path
```

Every word you were worried about is just a label on one of those arrows.

| Word | It means |
|---|---|
| flit | one 32-bit piece of a packet |
| buffer / FIFO | the queue it waits in, 8 slots |
| occupancy | how full that queue is |
| routing | deciding which exit |
| request | "this input wants that exit" |
| contention | how many inputs want the same exit |
| waiting time | how long a port has been refused |
| score | those three numbers combined into one |
| class | LOW / MEDIUM / HIGH — which rule picks the winner |

---

## The six sentences

If you know these, you can present. Nothing else is required.

**1.** *"A flit arrives at a port, waits in a buffer, gets routed to an exit,
and leaves through the crossbar."*
— the data path. You already have this.

**2.** *"The control path measures three things about every port: how full
its buffer is, how long it has been waiting, and how many other ports want
the same exit."*

**3.** *"Those three become one number, the traffic score, between 0 and
255."*

**4.** *"The score picks one of three rules for deciding who goes first —
low, medium or high traffic."*

**5.** *"Separately, if any port has waited 200 cycles, a hard override
forces the high-traffic rule so it cannot be ignored."*

**6.** *"Today we're showing everything up to that decision. The part that
acts on it — the arbiter and the crossbar — is built but held for the next
review."*

---

## If you only remember one thing

> **Three measurements become one score, and the score decides who goes
> first.**

Lost your place? Say that. Everything reconnects from it.

---

## The three answers that cover almost everything

**Asked for a number you don't have:**
> "I don't have that yet — it comes after synthesis."

**Asked something you don't understand:**
> "I'd rather not guess — can I come back to you on that?"

**Asked if the router works:**
> "The blocks are verified individually and the control path runs end to
> end. Full integration is the next step."

All three are complete, respectable answers. None of them is a failure.

---

## What is actually true about your position

- The code compiles, runs, and passes every check.
- The demo is rehearsed and produces a readable table.
- The deck matches the code, number for number.
- You already corrected four things the evaluators raised last time.
- You checked the literature honestly and dropped a claim you couldn't
  defend. Most teams don't do that.

You are not walking in empty-handed. You are walking in with working
hardware and an honest account of it.

---

## Saturday and Sunday

**Saturday:** read the six sentences out loud, five times. That's it.
Not silently — out loud. You only find the words you can't say by saying
them.

**Sunday:** run the simulation once, screenshot it, read the six sentences
again. Then stop.

**Monday:** open Vivado before the panel arrives. Check the runtime is set
to `all`. Say the honest scope in the first two minutes.

---

## Last thing

Nobody expects a final-year student to know everything about their project.
They expect you to know what you built, be honest about what you didn't,
and not bluff. You can do all three today.

Being nervous two days out means you care about it. That's not a problem to
fix.
