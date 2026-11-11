# Running the FIFO simulation — step by step

Two routes. Do **Option A** the first time; it is harder to get wrong and
you get a waveform. Use **Option B** afterwards, when you just want a
pass/fail in ten seconds.

---

## Before you start

Copy the whole `noc_router` folder somewhere short with **no spaces** in
the path. Vivado handles spaces badly.

Good: `C:\fyp\noc_router`
Bad:  `C:\Users\admin\OneDrive\My Documents\Final Year Project\noc_router`

Check you have: `rtl\params.vh`, `rtl\fifo_ce.v`, `tb\tb_fifo_ce.v`.

---

## Option A — Vivado GUI

### 1. Create the project
Vivado → **Create Project** → Next
- Name `noc_router`, location `C:\fyp` → Next
- **RTL Project**, tick *Do not specify sources at this time* → Next
- Parts → search `xc7a35tcpg236-1` → select it → Next → Finish

(Or Boards → Basys3, which selects the same part.)

### 2. Add the design files
Flow Navigator → **Add Sources** → *Add or create design sources* → Next
→ **Add Files** → select everything in `rtl\`
→ **UNTICK "Copy sources into project"** → Finish

> ### Do not tick "Copy sources into project"
>
> This one setting cost us three full runs of measurements.
>
> With it ticked, Vivado takes its own copy into
> `fyp.srcs\sources_1\imports\`. Your edits to `rtl\` then change
> nothing that Vivado simulates, and there is **no warning** — the
> simulation runs happily on the old code.
>
> How it bit us: `router_top.v` gained a `FORCE_RR` parameter so the
> adaptive router could be compared against a round-robin baseline. The
> project kept simulating the older copy, so both "different" routers
> were the same router. Three sets of results came back suspiciously
> identical before we worked out why.
>
> Unticked, Vivado references `rtl\` in place and everyone sees the same
> files.
>
> Already ticked? Remove the sources and re-add them unticked, or edit
> the copies under `fyp.srcs\...\imports\` directly — but not both, or
> you are back to two versions.

### 3. Tell Vivado params.vh is a header — do not skip this
In **Sources**, right-click `params.vh` → **Set File Type** → **Verilog Header**.

If you skip it, Vivado tries to compile `params.vh` as a standalone module
and you get a pile of syntax errors that have nothing to do with your code.

### 4. Add the testbench
**Add Sources** → *Add or create simulation sources* → Next → **Add Files**
→ select `tb\tb_fifo_ce.v` → Copy sources into project → Finish

### 5. Set the simulation top
In Sources, switch to the **Simulation Sources** tab.
Right-click `tb_fifo_ce` → **Set as Top**. It should go bold.

### 6. Let the simulation run to completion — do not skip this either
By default Vivado stops after 1000 ns. This testbench needs longer, so it
would stop in the middle and look like it hung.

Flow Navigator → **Settings** → **Simulation** → *Simulation* tab
→ set `xsim.simulate.runtime` to `all` → OK

(If you forget: after the simulation opens, just press the **Run All**
button — the one with the ▶▶ double-arrow icon — which does the same thing.)

### 7. Run
Flow Navigator → **Run Simulation** → **Run Behavioral Simulation**.

### 8. Read the result
Look at the **Tcl Console** at the bottom, not the waveform. You want:

```
========== tb_fifo_ce : DATA_W=32 DEPTH=8 ==========

  checks run : 42
  errors     : 0
==========  TEST PASSED  ==========
```

If anything failed, each failure prints its own line naming the check:

```
  FAIL  t=735000  FIFO order preserved : got 2684354561 (0xA0000001), expected 2684354560 (0xA0000000)
```

That tells you which contract broke and when. Go to that time in the
waveform and look at `wptr`, `rptr`, `cnt`.

---

## Option B — command line

Open **Vivado 2023.x Tcl Shell** from the Start menu (not plain cmd — the
Vivado tools are not on the normal PATH).

```
cd C:/fyp/noc_router
xvlog -i rtl rtl/fifo_ce.v tb/tb_fifo_ce.v
xelab -debug typical tb_fifo_ce -s tb_run
xsim tb_run -runall
```

Three commands: compile, elaborate, simulate. `-i rtl` is what makes
`` `include "params.vh" `` resolve. The same commands are in
`sim/run_xsim.sh` if you are on Linux or WSL.

---

## Prove the testbench actually works

A test that passes tells you nothing until you have seen it fail.

1. Open `rtl/fifo_ce.v`, find:

   ```verilog
   2'b01   : cnt <= cnt - 1'b1;   // read only
   ```

2. Break it:

   ```verilog
   2'b01   : cnt <= cnt;          // deliberately wrong
   ```

3. Re-run. You must now get `TEST FAILED` with the count checks failing.

4. Put the line back and re-run. `TEST PASSED` again.

Write down the date you did this. When an evaluator asks how you know your
verification is any good, this is the answer — and almost no Phase-1 team
has one.

---

## If something goes wrong

| Symptom | Cause | Fix |
|---|---|---|
| `params.vh` not found | include path missing | GUI: step 3. CLI: the `-i rtl` flag |
| Hundreds of syntax errors in `params.vh` | file type is Verilog, not header | Step 3 |
| Simulation stops with no PASS/FAIL banner | 1000 ns default runtime | Step 6, or press Run All |
| `tb_fifo_ce` not offered as top | added as a design source instead of a simulation source | Re-add it under *simulation sources* |
| Waveform is empty | looking at the wrong scope | Expand `tb_fifo_ce` → `dut` in the Scope pane |
| `FAIL  watchdog expired` | design hangs — a pointer or flag is stuck | Check `full`/`empty` in the waveform |

Ignore the waveform until a check fails. The console is the result; the
waveform is for diagnosis.
