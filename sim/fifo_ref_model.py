"""Cycle-accurate reference model of rtl/fifo_ce.v.

Mirrors the RTL exactly (same blocking/non-blocking semantics) so the
testbench's expected values can be checked before running Vivado.
"""
DEPTH, DATA_W, MASK = 8, 32, (1 << 32) - 1


class Fifo:
    def __init__(self, use_ce=1, depth=DEPTH):
        self.depth, self.use_ce = depth, use_ce
        self.mem = [0] * depth
        self.wptr = self.rptr = self.cnt = 0
        self.dout = 0

    # combinational
    @property
    def full(self):  return self.cnt == self.depth
    @property
    def empty(self): return self.cnt == 0

    def tick(self, rst=0, wr_en=0, din=0, rd_en=0):
        """One posedge.  Reads current state, computes next state."""
        do_wr = wr_en and not self.full
        do_rd = rd_en and not self.empty

        nmem = list(self.mem)
        if do_wr:
            nmem[self.wptr] = din & MASK

        if rst:
            nw = nr = nc = 0
            ndout = 0
        else:
            nw = (0 if self.wptr == self.depth - 1 else self.wptr + 1) if do_wr else self.wptr
            nr = (0 if self.rptr == self.depth - 1 else self.rptr + 1) if do_rd else self.rptr
            nc = self.cnt + (1 if do_wr and not do_rd else 0) \
                          - (1 if do_rd and not do_wr else 0)
            if self.use_ce:
                ndout = self.mem[self.rptr] if do_rd else self.dout
            else:
                ndout = self.mem[self.rptr]

        self.mem, self.wptr, self.rptr, self.cnt, self.dout = nmem, nw, nr, nc, ndout


def run():
    f, err, nchk = Fifo(use_ce=1), [], 0

    def ck(cond, name):
        nonlocal nchk
        nchk += 1
        if not cond:
            err.append(name)

    def reset():
        f.tick(rst=1); f.tick(rst=1); f.tick()

    def push(d):
        f.tick(wr_en=1, din=d)

    def pop():
        f.tick(rd_en=1)
        return f.dout

    # 1 reset
    reset()
    ck(f.empty and not f.full and f.cnt == 0, "reset state")

    # 2 fill
    for i in range(DEPTH):
        push(0xA0000000 + i)
        ck(f.cnt == i + 1, f"count after write {i}")
    ck(f.full and not f.empty, "full after DEPTH writes")

    # 3 overflow ignored
    push(0xDEADBEEF)
    ck(f.cnt == DEPTH, "write while full ignored")

    # 4 drain in order
    for i in range(DEPTH):
        v = pop()
        ck(v == 0xA0000000 + i, f"order on read {i} (got {v:#x})")
        ck(f.cnt == DEPTH - 1 - i, f"count after read {i}")
    ck(f.empty and not f.full, "empty after drain")

    # 5 underflow ignored
    f.tick(rd_en=1)
    ck(f.cnt == 0, "read while empty ignored")

    # 6 wraparound, pointers back at 0
    for i in range(DEPTH):
        push(0xB0000000 + i)
    ck(f.full, "full after refill")
    for i in range(DEPTH):
        ck(pop() == 0xB0000000 + i, f"order across wrap {i}")
    ck(f.empty, "empty after second drain")

    # 6b offset wraparound: push 5, pop 3, push 5, drain 7
    for i in range(5):
        push(0xE0000000 + i)
    got = [pop() for _ in range(3)]
    ck(got == [0xE0000000 + i for i in range(3)], "offset wrap: first three")
    for i in range(5, 10):
        push(0xE0000000 + i)
    ck(f.cnt == 7, f"offset wrap: count is 7 (got {f.cnt})")
    exp = [0xE0000003, 0xE0000004] + [0xE0000000 + i for i in range(5, 10)]
    got = [pop() for _ in range(7)]
    ck(got == exp, f"offset wrap order\n     got {[hex(x) for x in got]}\n     exp {[hex(x) for x in exp]}")
    ck(f.empty, "empty after offset-wrap drain")

    # 7 concurrent read+write
    push(0xC0000001); push(0xC0000002)
    ck(f.cnt == 2, "two queued")
    f.tick(wr_en=1, din=0xC0000003, rd_en=1)
    ck(f.cnt == 2, f"concurrent leaves count (got {f.cnt})")
    ck(f.dout == 0xC0000001, f"concurrent returns head (got {f.dout:#x})")
    ck(pop() == 0xC0000002, "order held through concurrent")
    ck(pop() == 0xC0000003, "word written during concurrent")
    ck(f.empty, "empty after concurrent seq")

    # 8 CE hold
    push(0x12345678)
    ck(pop() == 0x12345678, "CE delivers flit")
    push(0x87654321)
    for _ in range(4):
        f.tick()
    ck(f.dout == 0x12345678, f"CE holds dout while idle (got {f.dout:#x})")

    # 8b baseline free-runs
    g = Fifo(use_ce=0)
    g.tick(rst=1); g.tick(rst=1); g.tick()
    g.tick(wr_en=1, din=0x11111111)
    g.tick(rd_en=1)
    ck(g.dout == 0x11111111, "baseline delivers flit")
    g.tick(wr_en=1, din=0x22222222)
    for _ in range(4):
        g.tick()
    ck(g.dout == 0x22222222,
       f"baseline dout free-runs to new head (got {g.dout:#x})")

    # 9 reset mid-flight
    push(0xFFFF0000); push(0xFFFF0001)
    reset()
    ck(f.cnt == 0 and f.empty, "reset clears occupancy")

    print(f"checks : {nchk}")
    print(f"errors : {len(err)}")
    for e in err:
        print("  FAIL  " + e)
    print("REFERENCE MODEL PASSED" if not err else "REFERENCE MODEL FAILED")
    return len(err)


if __name__ == "__main__":
    raise SystemExit(run())
