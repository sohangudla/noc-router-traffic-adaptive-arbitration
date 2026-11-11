"""Reference models for xy_route, port_route and req_gen.

Used to confirm the RTL logic and to generate the expected values the
Verilog testbenches check against.
"""
N, S, E, W, L = 0, 1, 2, 3, 4
HEAD, BODY, TAIL, SINGLE = 0, 1, 2, 3
NAMES = {N: "N", S: "S", E: "E", W: "W", L: "L"}


def mk_flit(ftype, dx, dy, payload=0):
    return (ftype << 30) | (dx << 28) | (dy << 26) | (payload & 0x3FFFFFF)


def xy_route(flit, cur_x, cur_y):
    dx, dy = (flit >> 28) & 3, (flit >> 26) & 3
    if dx > cur_x:  return E
    if dx < cur_x:  return W
    if dy > cur_y:  return N
    if dy < cur_y:  return S
    return L


class PortRoute:
    """Mirrors port_route.v, including the one-cycle lock register."""
    def __init__(self):
        self.locked, self.lock_dir = 0, 0

    def step(self, flit_valid, flit, cur_x, cur_y):
        ftype = (flit >> 30) & 3
        is_head, is_body = ftype == HEAD, ftype == BODY
        is_tail, is_single = ftype == TAIL, ftype == SINGLE
        comp = xy_route(flit, cur_x, cur_y)

        out_dir = comp if (is_head or is_single) else self.lock_dir
        out_val = flit_valid and (is_head or is_single or self.locked)
        err = flit_valid and (is_body or is_tail) and not self.locked

        if flit_valid:                       # clock edge
            if is_head:
                self.locked, self.lock_dir = 1, comp
            elif is_tail:
                self.locked = 0
        return out_dir, out_val, err


def req_gen(dirs, valids, n=5):
    m = 0
    for i, (d, v) in enumerate(zip(dirs, valids)):
        if v and d < n:
            m |= 1 << (i * n + d)
    return m


def run():
    err, nchk = [], 0

    def ck(c, name):
        nonlocal nchk
        nchk += 1
        if not c:
            err.append(name)

    # ---- 1. xy_route exhaustively: 16 positions x 16 destinations ------
    for cx in range(4):
        for cy in range(4):
            for dx in range(4):
                for dy in range(4):
                    got = xy_route(mk_flit(HEAD, dx, dy), cx, cy)
                    if dx > cx:   exp = E
                    elif dx < cx: exp = W
                    elif dy > cy: exp = N
                    elif dy < cy: exp = S
                    else:         exp = L
                    ck(got == exp, f"xy ({cx},{cy})->({dx},{dy})")

    # X is resolved before Y: from (0,0) to (3,3) the first hop is EAST
    ck(xy_route(mk_flit(HEAD, 3, 3), 0, 0) == E, "X before Y at origin")
    # once x matches, movement is in Y
    ck(xy_route(mk_flit(HEAD, 3, 3), 3, 0) == N, "Y only after X matches")
    ck(xy_route(mk_flit(HEAD, 0, 0), 0, 0) == L, "arrival goes Local")

    # ---- 2. wormhole lock ---------------------------------------------
    # packet A: head -> (3,3), two body flits, tail.  Router at (0,0).
    # Body/tail payloads are chosen to look like a DIFFERENT destination:
    # if the lock is broken they route WEST instead of EAST.
    p = PortRoute()
    hd = mk_flit(HEAD, 3, 3)
    bd = mk_flit(BODY, 0, 0, 0x111)     # would route LOCAL if re-routed
    tl = mk_flit(TAIL, 0, 0, 0x222)     # would route LOCAL if re-routed

    d, v, e = p.step(1, hd, 0, 0); ck((d, v, e) == (E, 1, 0), "head routes E")
    d, v, e = p.step(1, bd, 0, 0); ck((d, v, e) == (E, 1, 0), "body follows head")
    d, v, e = p.step(1, bd, 0, 0); ck((d, v, e) == (E, 1, 0), "body 2 follows head")
    d, v, e = p.step(1, tl, 0, 0); ck((d, v, e) == (E, 1, 0), "tail follows head")
    ck(p.locked == 0, "lock released after tail")

    # next packet must be routed fresh, not with the old lock
    hd2 = mk_flit(HEAD, 0, 2)
    d, v, e = p.step(1, hd2, 0, 0); ck((d, v) == (N, 1), "next packet routes fresh")

    # single flit packet never locks
    p2 = PortRoute()
    d, v, e = p2.step(1, mk_flit(SINGLE, 3, 0), 0, 0)
    ck((d, v, e) == (E, 1, 0), "single routes E")
    ck(p2.locked == 0, "single does not lock")

    # body with no head first is a protocol error
    p3 = PortRoute()
    d, v, e = p3.step(1, mk_flit(BODY, 0, 0), 0, 0)
    ck(e == 1 and v == 0, "orphan body flagged as protocol error")

    # ---- 3. request matrix --------------------------------------------
    m = req_gen([E, E, N, L, W], [1, 1, 1, 1, 1])
    ck((m >> (0 * 5 + E)) & 1, "input 0 -> E")
    ck((m >> (1 * 5 + E)) & 1, "input 1 -> E")
    ck((m >> (2 * 5 + N)) & 1, "input 2 -> N")
    ck((m >> (3 * 5 + L)) & 1, "input 3 -> L")
    ck((m >> (4 * 5 + W)) & 1, "input 4 -> W")
    ck(bin(m).count("1") == 5, "exactly five requests set")

    # each input group of five bits is one-hot
    for i in range(5):
        grp = (m >> (i * 5)) & 0x1F
        ck(bin(grp).count("1") == 1, f"input {i} group one-hot")

    # contention: two inputs both want E
    col_e = sum((m >> (i * 5 + E)) & 1 for i in range(5))
    ck(col_e == 2, "two inputs contend for E")

    # invalid ports contribute nothing
    m2 = req_gen([E, E, N, L, W], [1, 0, 0, 0, 0])
    ck(bin(m2).count("1") == 1, "invalid ports produce no request")

    print(f"checks : {nchk}")
    print(f"errors : {len(err)}")
    for e_ in err[:20]:
        print("  FAIL  " + e_)
    print("REFERENCE MODELS PASSED" if not err else "REFERENCE MODELS FAILED")
    return len(err)


if __name__ == "__main__":
    raise SystemExit(run())
