"""Reference model for arb_rr.v - round-robin arbitration for one output port."""
N = 5


class ArbRR:
    def __init__(self):
        self.ptr = 0

    def combinational(self, req):
        """Return (grant_list, winner_index or None) for the current pointer."""
        grant = [0] * N
        for i in range(N):
            idx = (self.ptr + i) % N
            if req[idx]:
                grant[idx] = 1
                return grant, idx
        return grant, None

    def tick(self, req, update_en=1):
        grant, win = self.combinational(req)
        if update_en and win is not None:
            self.ptr = (win + 1) % N
        return grant, win


def run():
    err, nchk = [], 0

    def ck(c, n):
        nonlocal nchk
        nchk += 1
        if not c:
            err.append(n)

    # ---- invariants over every possible request pattern, every pointer ----
    for ptr0 in range(N):
        for pattern in range(1 << N):
            req = [(pattern >> i) & 1 for i in range(N)]
            a = ArbRR(); a.ptr = ptr0
            grant, win = a.combinational(req)

            ck(sum(grant) <= 1, f"grant at most one-hot (ptr{ptr0} pat{pattern:05b})")
            ck(all(g <= r for g, r in zip(grant, req)),
               f"grant subset of req (ptr{ptr0} pat{pattern:05b})")
            if any(req):
                ck(sum(grant) == 1, f"someone requested, someone granted (pat{pattern:05b})")
            else:
                ck(sum(grant) == 0, "no request means no grant")

    # ---- a single requester always wins, whatever the pointer -------------
    for who in range(N):
        for ptr0 in range(N):
            req = [1 if i == who else 0 for i in range(N)]
            a = ArbRR(); a.ptr = ptr0
            grant, win = a.combinational(req)
            ck(win == who, f"lone requester {who} wins from ptr {ptr0}")

    # ---- rotation: all five requesting forever -> strict round robin ------
    a = ArbRR()
    order = []
    for _ in range(12):
        _, win = a.tick([1] * N)
        order.append(win)
    ck(order == [0, 1, 2, 3, 4, 0, 1, 2, 3, 4, 0, 1],
       f"strict rotation with all requesting (got {order})")

    # ---- fairness over 100 cycles ---------------------------------------
    a = ArbRR()
    served = [0] * N
    for _ in range(100):
        _, win = a.tick([1] * N)
        served[win] += 1
    ck(served == [20, 20, 20, 20, 20],
       f"equal service over 100 cycles (got {served})")

    # ---- starvation freedom: a persistent requester is always served -----
    # port 3 always asks; ports 0,1,2 ask constantly too. 3 must still get in.
    a = ArbRR()
    gaps, last = [], None
    for c in range(200):
        _, win = a.tick([1, 1, 1, 1, 0])
        if win == 3:
            if last is not None:
                gaps.append(c - last)
            last = c
    ck(len(gaps) > 0, "port 3 is served at least twice")
    ck(max(gaps) <= N, f"port 3 waits at most N cycles between grants (max {max(gaps)})")

    # ---- pointer does not move when update is disabled -------------------
    a = ArbRR()
    a.tick([1] * N, update_en=0)
    ck(a.ptr == 0, f"pointer holds when update disabled (got {a.ptr})")
    a.tick([1] * N, update_en=1)
    ck(a.ptr == 1, f"pointer advances when enabled (got {a.ptr})")

    # ---- skipping: pointer at 2, only ports 0 and 4 asking ---------------
    a = ArbRR(); a.ptr = 2
    _, win = a.combinational([1, 0, 0, 0, 1])
    ck(win == 4, f"from ptr 2 the next requester is 4, not 0 (got {win})")
    a = ArbRR(); a.ptr = 0
    _, win = a.combinational([0, 0, 1, 0, 1])
    ck(win == 2, f"from ptr 0 the next requester is 2 (got {win})")

    # ---- wrap: pointer at 4, only port 1 asking --------------------------
    a = ArbRR(); a.ptr = 4
    _, win = a.combinational([0, 1, 0, 0, 0])
    ck(win == 1, f"search wraps past the end (got {win})")

    print(f"checks : {nchk}")
    print(f"errors : {len(err)}")
    for e in err[:10]:
        print("  FAIL  " + e)
    print("ARBITER REFERENCE PASSED" if not err else "ARBITER REFERENCE FAILED")
    return len(err)


if __name__ == "__main__":
    raise SystemExit(run())
