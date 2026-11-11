"""Reference models for arb_rr, arb_occ and arb_age.

All three share one rule shape: scan the five ports starting from the
round-robin pointer, and keep the best one found. What differs is what
"best" means.

  arb_rr   first requester found            (no traffic information)
  arb_occ  highest FIFO occupancy           (relieve backpressure first)
  arb_age  highest wait + K*occupancy       (bound the worst-case wait)

Scanning FROM the pointer with a STRICT > comparison is what makes the
round-robin order the tiebreak: among equal scores, the first one reached
from the pointer wins.
"""
N = 5
AGE_W_OCC = 8          # occupancy weight inside arb_age


def scan(req, ptr, key):
    """Generic: return the winning index, or None. key(i) ranks port i."""
    win, best = None, None
    for k in range(N):
        i = (ptr + k) % N
        if not req[i]:
            continue
        v = key(i)
        if best is None or v > best:
            best, win = v, i
    return win


def arb_rr(req, ptr, occ=None, wait=None):
    return scan(req, ptr, lambda i: 0)          # all equal -> first from ptr


def arb_occ(req, ptr, occ, wait=None):
    return scan(req, ptr, lambda i: occ[i])


def arb_age(req, ptr, occ, wait):
    return scan(req, ptr, lambda i: wait[i] + AGE_W_OCC * occ[i])


def run():
    err, nchk = [], 0

    def ck(c, n):
        nonlocal nchk
        nchk += 1
        if not c:
            err.append(n)

    policies = [("rr", arb_rr), ("occ", arb_occ), ("age", arb_age)]

    # ---- invariants: every request pattern, every pointer, all policies --
    import itertools, random
    random.seed(7)
    for name, fn in policies:
        for ptr in range(N):
            for pattern in range(1 << N):
                req = [(pattern >> i) & 1 for i in range(N)]
                occ = [random.randint(0, 8) for _ in range(N)]
                wait = [random.randint(0, 255) for _ in range(N)]
                win = fn(req, ptr, occ, wait)
                if any(req):
                    ck(win is not None, f"{name}: a grant exists when asked")
                    ck(req[win] == 1, f"{name}: winner actually requested")
                else:
                    ck(win is None, f"{name}: no request, no grant")

    # ---- arb_occ picks the fullest buffer --------------------------------
    req = [1, 1, 1, 0, 0]
    occ = [2, 7, 3, 8, 0]          # port 3 is fullest but is NOT requesting
    ck(arb_occ(req, 0, occ) == 1, "occ: fullest REQUESTING port wins, not port 3")

    occ = [8, 1, 1, 0, 0]
    ck(arb_occ(req, 0, occ) == 0, "occ: port 0 fullest and wins")
    ck(arb_occ(req, 2, occ) == 0, "occ: still wins from a different pointer")

    # occupancy ties fall back to round-robin order
    occ = [5, 5, 5, 0, 0]
    ck(arb_occ(req, 0, occ) == 0, "occ: tie at ptr 0 -> port 0")
    ck(arb_occ(req, 1, occ) == 1, "occ: tie at ptr 1 -> port 1")
    ck(arb_occ(req, 2, occ) == 2, "occ: tie at ptr 2 -> port 2")
    ck(arb_occ(req, 3, occ) == 0, "occ: tie at ptr 3 wraps to port 0")

    # ---- arb_age prefers the long waiter ---------------------------------
    req  = [1, 1, 0, 0, 0]
    occ  = [8, 0, 0, 0, 0]
    wait = [0, 200, 0, 0, 0]
    # port 0: 0 + 8*8  = 64      port 1: 200 + 0 = 200
    ck(arb_age(req, 0, occ, wait) == 1,
       "age: a long wait beats a full buffer")
    ck(arb_occ(req, 0, occ) == 0,
       "occ: the same case picks the full buffer instead")

    # congestion breaks a near-tie on age
    wait = [100, 100, 0, 0, 0]
    occ  = [4, 0, 0, 0, 0]
    # port 0: 100 + 32 = 132     port 1: 100
    ck(arb_age(req, 0, occ, wait) == 0,
       "age: equal wait, occupancy breaks the tie")

    # ---- the three policies genuinely disagree ---------------------------
    req  = [1, 1, 1, 0, 0]
    occ  = [8, 1, 1, 0, 0]
    wait = [0, 250, 5, 0, 0]
    r, o, a = (arb_rr(req, 0), arb_occ(req, 0, occ), arb_age(req, 0, occ, wait))
    ck(r == 0 and o == 0 and a == 1,
       f"the policies diverge on the same input (rr={r} occ={o} age={a})")

    # ---- arb_rr is unaffected by occupancy and wait -----------------------
    for _ in range(50):
        req = [random.randint(0, 1) for _ in range(N)]
        if not any(req):
            continue
        ptr = random.randrange(N)
        o1 = [random.randint(0, 8) for _ in range(N)]
        o2 = [random.randint(0, 8) for _ in range(N)]
        ck(arb_rr(req, ptr, o1) == arb_rr(req, ptr, o2),
           "rr: ignores traffic information entirely")

    # ---- under EQUAL occupancy and wait, all three agree ------------------
    # this is the claim that adaptive reduces to round-robin under uniform
    # traffic - it should MATCH the baseline, not beat it
    for ptr in range(N):
        for pattern in range(1, 1 << N):
            req = [(pattern >> i) & 1 for i in range(N)]
            occ = [4] * N
            wait = [10] * N
            ck(arb_rr(req, ptr) == arb_occ(req, ptr, occ) == arb_age(req, ptr, occ, wait),
               f"equal state -> all three agree (ptr{ptr} pat{pattern:05b})")

    print(f"checks : {nchk}")
    print(f"errors : {len(err)}")
    for e in err[:10]:
        print("  FAIL  " + e)
    print("ADAPTIVE ARBITER REFERENCE PASSED" if not err
          else "ADAPTIVE ARBITER REFERENCE FAILED")
    return len(err)


if __name__ == "__main__":
    raise SystemExit(run())
