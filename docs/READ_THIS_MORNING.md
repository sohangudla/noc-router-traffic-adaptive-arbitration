# Read this morning — 10 minutes

Say the sentences in **bold**. Everything else is if they ask.

---

## THE ONE SENTENCE

> **We measure three things about every port, add them into one score, and
> the score decides who gets to go first.**

If you lose your place at any point, say that. Everything reconnects.

---

## OPENING (60 seconds — say this before anything else)

> **At the last evaluation you raised four points. The title is corrected.
> The flowchart is redrawn as a block diagram. The paper labels are removed.
> And we did the literature check you asked for — it went against us, so we
> dropped the novelty claim.**
>
> **Today we're showing the control path: buffering, routing, request
> generation, sensing and classification. Each block is built and tested on
> its own.**
>
> **We are not claiming a finished router today, and we have no speed or
> power numbers, because we haven't measured any yet.**

That removes every trap in the room before anyone sets one.

---

## HARDWARE BLOCK DIAGRAM

> **This is the router as hardware. Boxes are the blocks we wrote, and each
> one says what it is made of — comparators, counters, adders, multiplexers.**
>
> **The wide left side carries the packet. The narrow middle column decides
> what it does. Our work is the middle column.**

**If asked "why isn't this a flowchart?"**
> Hardware runs all at once, not in steps. A flowchart shows a sequence in
> time, which is why blocks that work at the same time are drawn side by
> side here.

---

## A) INPUT BUFFER

> **Every input port has a queue that holds flits until they can be sent on.
> It is 32 bits wide and holds 8 flits.**
>
> **A peek output lets the routing logic look at the first flit without
> taking it out, because we need to know where it is going before we decide
> to send it.**
>
> **We built two versions from one file. The normal one reloads its output
> every clock cycle. The low-power one only reloads when a flit is actually
> read. That is the saving we will measure later.**

**Result:** 67 checks, 0 errors.

**If asked "why a counter and not just compare the pointers?"**
> Because when the two pointers are equal it could mean empty or full — you
> cannot tell. The counter removes the ambiguity, and the traffic monitor
> needs that number anyway.

---

## B) ROUTING

> **The router knows its own position. Every flit carries where it is going.
> We compare the two and pick one of five exits.**
>
> **We move east or west first until the X matches, then north or south.
> When both match, the flit has arrived.**
>
> **Only the first flit of a packet carries an address — the rest use those
> bits for data. So we remember the first flit's exit and send the rest the
> same way. Otherwise one packet would be torn between two exits.**

**Result:** 8 checks, 0 errors.

**If asked "why always X before Y?"**
> Because it stops packets going in a circle and blocking each other
> forever. Finishing X first removes the turns that could close a loop.

---

## C) REQUEST MATRIX

> **Now all five ports have chosen an exit. We write those five choices into
> one table of 25 bits.**
>
> **Reading across a row tells you what one input wants. Reading down a
> column tells you how many inputs want that same exit.**
>
> **That column total is the congestion count — and nobody calculates it. It
> is just the column added up.**

**Result:** 21 checks, 0 errors.

**If asked "why does an empty buffer not request?"**
> Because then an exit would be given to a port with nothing to send, and
> that turn is wasted.

---

## D) TRAFFIC SENSING AND CLASSIFICATION

> **We watch three things on every port: how full its buffer is, how long it
> has waited without being served, and how many others want the same exit.**
>
> **Those three are put on the same scale and added into one number from 0
> to 255.**
>
> **We take the highest of the five. Low means take turns, medium means
> serve the fullest buffer, high means serve whoever has waited longest.**
>
> **And there is a separate safety rule: if any port has waited 200 cycles,
> we use the longest-waiting rule no matter what the score says.**

**Result:** 23 checks, 0 errors.

**If asked "why the highest and not the average?"**
> Because one blocked port is a problem even if the other four are empty.
> An average would hide it.

---

## PARTIAL RESULTS — the live table

Point at the screen as you talk.

> **This is all five blocks joined together with real flits going in.**

**Cycle 1** — point at the Local row.
> **One flit arrives, going to node (2,1). We are at (0,1). Two is bigger
> than zero, so it must go east. The router worked that out by itself.**

**Cycle 2** — point at the contention column.
> **Now a second port also wants east. The congestion count became 2 on its
> own — nobody told the router.**

**Buffers full** — point at the class line.
> **The buffers fill up and the router moves itself to the high-traffic
> rule. Notice the safety rule has not fired — it got there on the score
> alone.**

**Past 200 cycles** — point at the OVERRIDE marker.
> **Nothing is ever served here, so at 200 cycles the safety rule fires and
> forces the fair mode. Two separate mechanisms, working at two different
> times.**

---

## ANALYSIS

> **The whole control path works, and it reacts on its own — we never told
> it there was congestion.**
>
> **What we cannot say yet is anything about speed, power or clock
> frequency. Those need the full router and synthesis, which is next.**

---

## WORK TO BE DONE

> **October: join everything into one router, build traffic generators,
> and run synthesis.**
>
> **November: measure speed and power, compare against the plain
> take-turns version, and write the report.**

---

## THE THREE ESCAPES — use them freely

**Asked for a number you don't have:**
> "I don't have that yet — it comes after synthesis."

**Asked something you don't understand:**
> "I'd rather not guess. Can I come back to you on that?"

**Asked if the router works:**
> "Each block is tested on its own and the control path runs end to end.
> Putting it all together is the next step."

All three are complete answers. None is a failure. Guessing is the only
thing that actually costs you.

---

## LAST THING

You have working code, passing tests, and a demo that runs. You corrected
everything they asked you to correct, and when the literature check went
against you, you said so.

That is a good position. Walk in and describe it plainly.
