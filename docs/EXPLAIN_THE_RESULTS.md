# Explaining your results

Every number on your screen, what it means, and what to say.

---

# PART 1 — How to read any console output

Every test prints the same three things at the end:

```
  checks run : 67      <- how many separate things were tested
  errors     : 0       <- how many were wrong
==========  TEST PASSED  ==========
```

**A "check" is one question asked and answered.** For example: "after eight
writes, does the count read 8?" The test asks, compares, and counts it.
If it does not match, it prints the failure and increases the error count.

**PASS only appears when errors is zero.** If one check out of 67 failed,
you would see the failure printed with the time it happened, and the banner
would say FAILED.

**If asked "so what does 67 mean?"**
> Sixty-seven separate properties were checked and all held. It is not a
> percentage of anything - it is a count of things tested.

---

# PART 2 — The four block results

## A) Input buffer — 67 checks

What was tested, grouped:

| Group | What it proves |
|---|---|
| reset | the queue starts empty and the pointers are clear |
| fill to 8 | the count rises correctly and "full" appears at exactly 8 |
| write when full | the extra flit is thrown away, not stored - the queue cannot be corrupted |
| read all 8 back | flits come out in the same order they went in |
| read when empty | nothing breaks, the count cannot go below zero |
| wraparound | after slot 7 the pointer goes back to slot 0 without losing order |
| offset wraparound | push 5, take 3, push 5 more - the two pointers are in different places and order still holds |
| read and write together | the count stays the same, one in and one out |
| clock-enable hold | with the low-power version, the output does not change while idle |

**The one to point at:** offset wraparound.
> *"This is the case that catches real mistakes. A careless design passes
> the simple fill-and-empty test and fails this one, because here the two
> pointers are in different parts of the memory at the same time."*

## B) Routing and the lock — 8 checks

| Check | What it proves |
|---|---|
| head flit routed east | the address was read and the exit chosen |
| two body flits follow east | they ignored their own bits and used the head's exit |
| tail follows, then releases | the packet ends cleanly |
| next packet routes fresh | no leftover direction from the previous packet |
| single-flit packet | one-flit messages work and do not lock |
| body with no head | the design reports a protocol error instead of silently misrouting |

**The one to point at:** the body flits.
> *"We deliberately gave the body flits data that looks like a different
> address. If the lock failed they would go somewhere else and the test
> would fail loudly. So it cannot pass by accident."*

## C) Request matrix — 21 checks, and five printed tables

The tables on screen show a 5 by 5 grid. Rows are inputs, columns are exits.

```
              N    S    E    W    L
   in 0  |    .    .    1    .    .
   in 1  |    .    .    1    .    .
   in 2  |    1    .    .    .    .
   in 3  |    .    .    .    .    1
   in 4  |    .    .    .    1    .
   cont  |    1    0    2    1    1
```

**Read a row:** input 0 wants exit E. One mark per row - a flit has one
destination.
**Read a column:** two marks under E, so two inputs want it. That is why
the contention line says 2.

**The five cases:**

| Case | What it shows |
|---|---|
| five inputs, mixed exits | the marks land in the right places; E gets 2 |
| only input 0 valid | one mark only - empty buffers request nothing |
| nothing valid | the whole table is empty |
| all five want NORTH | contention is 5 - the worst case |
| all five want different exits | every column has 1 - all five move at once |

**The two to point at:**
> *"All five wanting the same exit is why we need different arbitration
> rules. All five wanting different exits is why the crossbar is five by
> five - in that cycle nothing has to wait."*

## D) Traffic sensing — 23 checks, and seven scenario tables

Each table has one row per port:

```
   port |  occ  wait  cont | score | starved
     0  |   1    250    1  |   93  |    1
```

- **occ** — how many flits are in that buffer (0 to 8)
- **wait** — how many cycles it has asked and been refused
- **cont** — how many ports want the same exit as this one
- **score** — those three combined into one number
- **starved** — 1 once the port has waited past 200 cycles

### Where the score comes from — you can do this on the board

```
   occupancy  1   ->  1 x 32                 =   32
   waiting  250   ->  used as it is          =  250
   contention 1   ->  from the small table   =   51

   score = ( 3 x 32  +  2 x 250  +  3 x 51 ) >> 3
         = (   96    +    500    +   153   ) >> 3
         =            749 >> 3   =   93
```

Every score printed in every table can be derived this way. Being able to
do one live is worth more than any explanation.

---

# PART 3 — The seven scenarios, in order

| # | Situation | Score | Class | Why |
|---|---|---|---|---|
| 1 | idle, nothing buffered | 0 | LOW | nothing to react to |
| 2 | two ports lightly used | 43 | LOW | below 64 |
| 3 | one full port, four empty | 134 | HIGH | above 128 |
| 4 | all five full, all want NORTH | 192 | HIGH | worst case |
| 5a | one port denied 50 cycles | 43 | LOW | score alone is not enough |
| 5b | same port past 200 cycles | 93 | **HIGH** | the safety rule fired |
| 7 | that port finally served | 31 | LOW | counters cleared |

## Scenario 3 is your argument for taking the maximum

The console prints the mean underneath. Look at it:

```
   aggregate score = 134   ->  class = HIGH
   (mean would be 26 -> LOW)
```

> *"One port is full and in trouble, the other four are empty. Taking the
> highest, we see it and react. Taking the average, it disappears. Blocking
> starts at one port, not at the average port."*

## Scenario 5a to 5b is your fairness argument — the best result you have

```
   5a :  50 cycles denied   score 43    class LOW
   5b : 250 cycles denied   score 93    class HIGH   (OVERRIDE)
```

Notice: **93 is still below 128.** The score never reached the level that
would select the fair mode. It changed anyway.

> *"The buffer is nearly empty and nothing else wants its exit, so the score
> stays low however long it waits. That is why the fairness rule is separate
> from the score. The score is a guess about performance and can be
> outvoted; this rule cannot be."*

---

# PART 4 — The live chain result

This is the one you run on the day. Five blocks joined, real flits going in.

## Cycle 1

```
    L  |    1     | e4000000 |   EAST   |    1    |   0   |    1    |   31
```

> *"One flit at the local port, going to node (2,1). We are at (0,1). Two is
> bigger than zero, so it must go east - and the router worked that out
> itself from four bits inside the flit."*

Score 31 is low, so the class is LOW.

## Cycle 2

```
    N  |    1     | f4000000 |   EAST   |    1    |   0   |    2    |   50
    L  |    1     | e4000000 |   EAST   |    1    |   2   |    2    |   50
```

> *"Now a second port also wants east. The contention column changed from 1
> to 2 on both rows. Nobody told the router - it is just the column of the
> table added up."*

**This is the best moment in your demo. Pause here.**

## Cycle 4

```
    N  |  EAST        E  |  LOCAL        W  |  NORTH
```

> *"West is going to (0,3) - its X already matches, so it moves in Y, north.
> East is going to (0,1), which is where we are, so that flit has arrived
> and goes to the local core. Four ports, three different exits."*

## Buffers full

```
    N  |    8  |  ...  |   20  |   2   |  138
    L  |    8  |  ...  |   22  |   2   |  139
   router traffic class = HIGH
```

> *"The buffers are full and the waits are climbing. The score crossed 128
> and the router moved itself to the high-traffic rule. Note the safety rule
> has not fired - it got here on the score alone."*

## Past 200 cycles

```
   router traffic class = HIGH   <-- STARVATION OVERRIDE
```

> *"Nothing is ever served in this chain because there is no arbiter yet. At
> 200 cycles the safety rule fires. Two separate mechanisms, working at two
> different moments."*

## One detail worth knowing

The South row stays at zero the whole time.

**If asked why:**
> *"South never received a flit, so it has nothing to send. An idle port
> reads zero, not a rising number - the counter measures being refused, not
> being empty. A port with nothing to send is not being treated unfairly."*

---

# PART 5 — What the results do NOT show

Say this before anyone asks.

> *"These are simulation results only. We have no speed, power, clock
> frequency or area numbers, because we have not measured any yet. Those
> need the full router put together and synthesis run, which is next
> month."*

**If pushed on any number you do not have:**
> "I don't have that yet - it comes after synthesis."

That is a complete answer.

---

# PART 6 — The four sentences that carry all the results

1. **"The flit was routed correctly and the router worked it out itself."**
2. **"The congestion count appeared on its own - it is a column of the table
   added up."**
3. **"The router changed its own mode as the buffers filled."**
4. **"And when a port was starved, the safety rule fired even though the
   score was still low."**

Those four cover every result you have.
