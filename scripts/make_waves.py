"""
make_waves.py  -  report figures from the VCDs in final/results/waves/

Generate the VCDs first (see final/docs/RUNNING_FINAL.md):
    compile tb_fifo_ce, tb_wormhole, tb_starvation, tb_backpressure with
    -DWAVES and run them inside final/results/waves/

Each figure's time window is found from the data (first wraparound, first
contended packet, the starvation episode, a backpressure episode), so the
figures follow the simulation rather than hard-coded times.

Batch B058
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from plot_vcd import plot, read_vcd, bits

W = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "results", "waves")
P = 10000                                    # clock period in VCD time units (1 ps)
FT = {0: "HEAD", 1: "BODY", 2: "TAIL", 3: "SGL"}
CLS = {0: "LOW", 1: "MED", 2: "HIGH", 3: "?"}


def first_time(vcd, name, pred, sl=None, after=0):
    for (t, v) in read_vcd(vcd, {name})[name]:
        if t >= after and v is not None and "x" not in v:
            vv = bits(v, sl)
            if pred(int(vv, 2)):
                return t
    return None


# ---------------------------------------------------------------- FIFO
v = os.path.join(W, "wave_fifo.vcd")
t_wrap = first_time(v, "tb_fifo_ce.dut.wptr", lambda x: x == 7)
t0 = t_wrap - 12 * P
plot(v, [("tb_fifo_ce.dut.clk", "clk", "bit"),
         ("tb_fifo_ce.dut.wr_en", "wr_en", "bit"),
         ("tb_fifo_ce.dut.rd_en", "rd_en", "bit"),
         ("tb_fifo_ce.dut.din", "din", "hex"),
         ("tb_fifo_ce.dut.wptr", "wptr", "dec"),
         ("tb_fifo_ce.dut.rptr", "rptr", "dec"),
         ("tb_fifo_ce.dut.cnt", "count", "dec"),
         ("tb_fifo_ce.dut.full", "full", "bit"),
         ("tb_fifo_ce.dut.empty", "empty", "bit"),
         ("tb_fifo_ce.dut.dout", "dout (CE reg)", "hex")],
     t0, t0 + 40 * P, os.path.join(W, "fig_fifo_wraparound.png"),
     "fifo_ce: pointer wraparound (7 -> 0) and full/empty flags", period=P)

t_sim = first_time(v, "tb_fifo_ce.dut.do_rd", lambda x: x == 1,
                   after=first_time(v, "tb_fifo_ce.dut.do_wr", lambda x: x == 1, after=t_wrap + 20 * P))
# find a cycle where both do_wr and do_rd are high
dw = read_vcd(v, {"tb_fifo_ce.dut.do_wr", "tb_fifo_ce.dut.do_rd"})
both = None
for (t, a) in dw["tb_fifo_ce.dut.do_wr"]:
    if a == "1":
        rd = [x for (tt, x) in dw["tb_fifo_ce.dut.do_rd"] if tt <= t]
        if rd and rd[-1] == "1":
            both = t; break
if both is not None:
    t0 = both - 6 * P
    plot(v, [("tb_fifo_ce.dut.clk", "clk", "bit"),
             ("tb_fifo_ce.dut.do_wr", "write accepted", "bit"),
             ("tb_fifo_ce.dut.do_rd", "read accepted", "bit"),
             ("tb_fifo_ce.dut.din", "din", "hex"),
             ("tb_fifo_ce.dut.cnt", "count", "dec"),
             ("tb_fifo_ce.dut.head_flit", "head (peek)", "hex"),
             ("tb_fifo_ce.dut.dout", "dout", "hex")],
         t0, t0 + 24 * P, os.path.join(W, "fig_fifo_simultaneous.png"),
         "fifo_ce: simultaneous read and write - count holds", period=P)

# ---------------------------------------------------------------- wormhole
v = os.path.join(W, "wave_wormhole.vcd")
d = "tb_wormhole.dut_a"
t_first = first_time(v, d + ".in_valid", lambda x: x != 0)
t0 = t_first - 2 * P
sig = [(d + ".clk", "clk", "bit"),
       (d + ".head_flat", "N head type", lambda x: FT[x], (31, 30)),
       (d + ".head_flat", "S head type", lambda x: FT[x], (63, 62)),
       (d + ".head_flat", "W head type", lambda x: FT[x], (127, 126)),
       (d + ".grant_any", "grant N", "bit", (0, 0)),
       (d + ".grant_any", "grant S", "bit", (1, 1)),
       (d + ".grant_any", "grant W", "bit", (3, 3)),
       (d + ".gp[0].u_rt.locked", "N route lock", "bit"),
       (d + ".gp[1].u_rt.locked", "S route lock", "bit"),
       (d + ".resv", "EAST reserved", "bit", (2, 2)),
       (d + ".owner", "EAST owner", lambda x: "NSEWL"[x] if x < 5 else "?", (8, 6)),
       (d + ".out_valid", "EAST out_valid", "bit", (2, 2)),
       (d + ".out_flit", "EAST flit type", lambda x: FT[x], (95, 94)),
       (d + ".out_flit", "EAST flit source", lambda x: "NSEWL"[x] if x < 5 else "?", (89, 86)),
       (d + ".proto_err", "proto_err", "hex")]
plot(v, sig, t0, t0 + 22 * P, os.path.join(W, "fig_wormhole.png"),
     "Three multi-flit packets contend for EAST: each holds the output head-to-tail; "
     "waiting tails keep their route", period=P)

# ---------------------------------------------------------------- starvation
v = os.path.join(W, "wave_starvation.vcd")
d = "tb_starvation.dut_a"
t_arm = first_time(v, d + ".in_valid", lambda x: x == 1, sl=(4, 4))
t0 = t_arm - 5 * P
plot(v, [(d + ".in_valid", "Local offers", "bit", (4, 4)),
         (d + ".head_valid", "Local waiting", "bit", (4, 4)),
         (d + ".wait_flat", "Local wait count", "analog", (39, 32)),
         (d + ".occ_flat", "Local occupancy", "dec", (19, 16)),
         (d + ".traffic_class", "traffic class", lambda x: CLS[x]),
         (d + ".override_hit", "override", "bit"),
         (d + ".grant_any", "grant Local", "bit", (4, 4))],
     t0, t0 + 230 * P, os.path.join(W, "fig_starvation.png"),
     "Starvation override (TH_HIGH=255 forces MEDIUM): Local loses every round to fuller "
     "buffers until wait reaches 200, override selects HIGH, Local is served", period=P)

# ---------------------------------------------------------------- backpressure
v = os.path.join(W, "wave_backpressure.vcd")
r1, r2 = "tb_backpressure.gb[0].r1", "tb_backpressure.gb[0].r2"
t_full = first_time(v, r2 + ".count_flat", lambda x: x >= 6, sl=(15, 12))
t0 = t_full - 10 * P
plot(v, [(r1 + ".clk", "clk", "bit"),
         ("tb_backpressure.sink_ready", "sink ready (R2 E)", "bit", (2, 2)),
         (r2 + ".out_valid", "R2 EAST out", "bit", (2, 2)),
         (r2 + ".count_flat", "R2 WEST buffer", "dec", (15, 12)),
         (r2 + ".in_ready", "R2 WEST ready", "bit", (3, 3)),
         (r1 + ".out_valid", "R1 EAST out", "bit", (2, 2)),
         (r1 + ".count_flat", "R1 LOCAL buffer", "dec", (19, 16)),
         (r1 + ".count_flat", "R1 NORTH buffer", "dec", (3, 0))],
     t0, t0 + 50 * P, os.path.join(W, "fig_backpressure.png"),
     "Two routers chained: R2's ready drops at 7 of 8 so the flit already in flight "
     "still fits - the buffer never overflows", period=P)
