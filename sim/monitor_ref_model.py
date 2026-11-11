"""Reference model for traffic_monitor.v and classifier.v."""
N, CNT_MAX, WAIT_MAX = 5, 8, 255
W_OCC, W_WAIT, W_CONT, SHIFT = 3, 2, 3, 3
TH_LOW, TH_HIGH = 64, 128
WAIT_PANIC = 200
LOW, MED, HIGH = 0, 1, 2
CNAME = {LOW: "LOW", MED: "MEDIUM", HIGH: "HIGH"}


def norm_occ(c):   return 255 if c > 7 else c * 32
def norm_cont(k):  return [0, 51, 102, 153, 204, 255][min(k, 5)]


def contention(matrix):
    """matrix[i][j] = input i wants output j -> per-input contention."""
    col = [sum(matrix[i][j] for i in range(N)) for j in range(N)]
    out = []
    for i in range(N):
        c = 0
        for j in range(N):
            if matrix[i][j]:
                c = col[j]
        out.append(c)
    return col, out


class Monitor:
    def __init__(self):
        self.wait = [0] * N

    def step(self, counts, matrix, grant):
        col, cont = contention(matrix)
        pending = [any(matrix[i]) for i in range(N)]

        score = []
        for i in range(N):
            acc = W_OCC * norm_occ(counts[i]) + W_WAIT * self.wait[i] \
                + W_CONT * norm_cont(cont[i])
            score.append(acc >> SHIFT)

        nxt = list(self.wait)
        for i in range(N):
            if not pending[i] or grant[i]:
                nxt[i] = 0
            elif self.wait[i] != WAIT_MAX:
                nxt[i] = self.wait[i] + 1
        starved = [1 if w >= WAIT_PANIC else 0 for w in self.wait]
        result = (list(counts), list(self.wait), cont, score, starved)
        self.wait = nxt
        return result


def classify(scores, agg_max=True, starved=None):
    if agg_max:
        a = max(scores)
        cls = LOW if a <= TH_LOW else MED if a <= TH_HIGH else HIGH
    else:
        a = sum(scores)
        cls = LOW if a <= N*TH_LOW else MED if a <= N*TH_HIGH else HIGH
        a = a // N
    if starved and any(starved):          # hard fairness override
        cls = HIGH
    return a, cls


def run():
    err, nchk = [], 0

    def ck(c, n):
        nonlocal nchk
        nchk += 1
        if not c:
            err.append(n)

    # ---- score arithmetic ---------------------------------------------
    m = Monitor()
    zero = [[0]*N for _ in range(N)]
    _, _, _, sc, _ = m.step([0]*N, zero, [0]*N)
    ck(all(s == 0 for s in sc), "idle router scores zero")
    ck(classify(sc)[1] == LOW, "idle router classifies LOW")

    # every input wants output 0 -> contention 5 for all
    allN = [[1 if j == 0 else 0 for j in range(N)] for _ in range(N)]
    m2 = Monitor()
    _, _, cont, sc, _ = m2.step([8]*N, allN, [0]*N)
    ck(cont == [5]*N, f"contention is 5 for every input (got {cont})")
    exp = (W_OCC*255 + W_WAIT*0 + W_CONT*255) >> SHIFT
    ck(sc[0] == exp, f"full buffer + max contention score (got {sc[0]}, exp {exp})")
    ck(classify(sc)[1] == HIGH, "congested router classifies HIGH")

    # ---- saturating wait counter, and starvation --------------------
    m3 = Monitor()
    one = [[1 if (i == 0 and j == 0) else 0 for j in range(N)] for i in range(N)]
    # port 0 keeps requesting and is never granted
    waits = []
    for t in range(300):
        _, w, _, _, _ = m3.step([1] + [0]*4, one, [0]*N)
        waits.append(w[0])
    ck(waits[0] == 0, "wait starts at 0")
    ck(waits[10] == 10, f"wait counts up (got {waits[10]})")
    ck(max(waits) == WAIT_MAX, f"wait reaches {WAIT_MAX}")
    ck(all(w <= WAIT_MAX for w in waits), "wait never exceeds max")
    ck(waits[-1] == WAIT_MAX, "wait SATURATES, does not wrap to 0")

    # starvation drives the score up on its own
    _, _, _, sc, st = m3.step([1] + [0]*4, one, [0]*N)
    ck(classify(sc)[1] == MED,
       f"score alone only reaches MEDIUM for a starved port (score {sc[0]})")
    ck(st[0] == 1, "starvation flag is raised")
    ck(classify(sc, starved=st)[1] == HIGH,
       "the override forces HIGH even though the score says MEDIUM")

    # a grant clears it
    m3.step([1] + [0]*4, one, [1, 0, 0, 0, 0])
    _, w, _, _, _ = m3.step([1] + [0]*4, one, [0]*N)
    ck(w[0] == 0, f"grant clears the wait counter (got {w[0]})")

    # ---- max vs mean aggregation -------------------------------------
    # one hot port, four idle: max says HIGH, mean says LOW
    scores = [255, 0, 0, 0, 0]
    ck(classify(scores, True)[1] == HIGH, "max aggregation sees the hot port")
    ck(classify(scores, False)[1] == LOW, "mean aggregation hides the hot port")

    # ---- threshold boundaries ----------------------------------------
    ck(classify([TH_LOW]*N, True)[1] == LOW, "score exactly TH_LOW is LOW")
    ck(classify([TH_LOW+1]*N, True)[1] == MED, "one above TH_LOW is MEDIUM")
    ck(classify([TH_HIGH]*N, True)[1] == MED, "score exactly TH_HIGH is MEDIUM")
    ck(classify([TH_HIGH+1]*N, True)[1] == HIGH, "one above TH_HIGH is HIGH")

    # ---- no overflow anywhere ----------------------------------------
    worst = (W_OCC*255 + W_WAIT*255 + W_CONT*255) >> SHIFT
    ck(worst <= 255, f"worst-case score fits 8 bits (got {worst})")

    # ---- the override must not fire when nobody is starved ------------
    ck(classify([0]*N, starved=[0]*N)[1] == LOW, "no override when nobody starves")
    ck(classify([0]*N, starved=[0,0,1,0,0])[1] == HIGH, "one starved port is enough")

    # ---- bound: how long can a port wait before the override fires? ---
    m4 = Monitor()
    one4 = [[1 if (i == 0 and j == 0) else 0 for j in range(N)] for i in range(N)]
    for t in range(400):
        _, _, _, s4, st4 = m4.step([1]+[0]*4, one4, [0]*N)
        if any(st4):
            break
    ck(t <= WAIT_PANIC + 1, f"override fires within WAIT_PANIC cycles (t={t})")
    print(f"  [info] starvation override fires after {t} cycles of denial")

    print(f"checks : {nchk}")
    print(f"errors : {len(err)}")
    for e in err:
        print("  FAIL  " + e)
    print("MONITOR REFERENCE PASSED" if not err else "MONITOR REFERENCE FAILED")
    return len(err)


if __name__ == "__main__":
    raise SystemExit(run())
