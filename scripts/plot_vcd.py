"""
plot_vcd.py  -  render chosen signals from a VCD file as a timing diagram

Usage (from Python):
    from plot_vcd import plot
    plot("wave.vcd", [("scope.signal", "label", fmt), ...], t0, t1, "out.png", title)
fmt: "bit" (0/1 trace), "hex", "dec", or a function value -> text.

Used by make_waves.sh for the report figures. Minimal VCD reader: scalar
and vector signals, any timescale (times are plotted in clock cycles if a
clock period is given).

Batch B058
"""
import sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt


WIDTH = {}


def read_vcd(path, wanted):
    """returns {fullname: [(time, value_str), ...]} for the wanted names;
    vector values are zero-padded to the declared width (WIDTH[name])"""
    ids, scope, data = {}, [], {}
    with open(path) as f:
        in_defs = True
        t = 0
        for line in f:
            tok = line.split()
            if not tok:
                continue
            if in_defs:
                if tok[0] == "$scope":
                    scope.append(tok[2])
                elif tok[0] == "$upscope":
                    scope.pop()
                elif tok[0] == "$var":
                    code, name = tok[3], tok[4]
                    full = ".".join(scope + [name])
                    WIDTH[full] = int(tok[2])
                    if full in wanted:
                        ids.setdefault(code, []).append(full)
                        data[full] = []
                elif tok[0] == "$enddefinitions":
                    in_defs = False
                continue
            c = tok[0][0]
            if c == "#":
                t = int(tok[0][1:])
            elif c in "01xzXZ" and len(tok) == 1:
                code = tok[0][1:]
                for n in ids.get(code, []):
                    data[n].append((t, tok[0][0]))
            elif c in "bB":
                code = tok[1]
                for n in ids.get(code, []):
                    data[n].append((t, tok[0][1:].rjust(WIDTH[n], "0")))
    return data


def value_at(trace, t):
    v = None
    for (tt, vv) in trace:
        if tt <= t:
            v = vv
        else:
            break
    return v


def to_int(v):
    try:
        return int(v, 2)
    except (TypeError, ValueError):
        return None


def bits(v, sl):
    """slice (msb, lsb) out of a binary value string"""
    if v is None or sl is None:
        return v
    msb, lsb = sl
    n = len(v)
    return v[n - 1 - msb: n - lsb]


def plot(vcd, signals, t0, t1, out, title, period=None):
    """signals: (name, label, fmt) or (name, label, fmt, (msb, lsb))"""
    signals = [s if len(s) == 4 else (s[0], s[1], s[2], None) for s in signals]
    names = [s[0] for s in signals]
    data = read_vcd(vcd, set(names))
    missing = [n for n in names if n not in data]
    if missing:
        raise SystemExit("signals not found in %s: %s" % (vcd, missing))
    fig_h = 0.45 * len(signals) + 1.0
    fig, ax = plt.subplots(figsize=(13, fig_h))
    unit = period or 1
    for row, (name, label, fmt, sl) in enumerate(signals):
        y = len(signals) - 1 - row
        tr = []
        for (t, v) in data[name]:                 # keep only changes of the slice
            v = bits(v, sl)
            if not tr or tr[-1][1] != v:
                tr.append((t, v))
        # build change points inside the window
        pts = [(t0, value_at(tr, t0))] + [(t, v) for (t, v) in tr if t0 < t < t1] + [(t1, None)]
        for (ta, va), (tb, _) in zip(pts[:-1], pts[1:]):
            xa, xb = (ta - t0) / unit, (tb - t0) / unit
            if fmt == "analog":
                continue                          # drawn in one pass below
            if fmt == "bit":
                lvl = 1 if va == "1" else 0
                ax.plot([xa, xb], [y + 0.1 + 0.6 * lvl] * 2, color="#1f6feb", lw=1.4)
                ax.plot([xb, xb], [y + 0.1, y + 0.7], color="#1f6feb", lw=0.6, alpha=0.35)
            else:
                ax.fill_between([xa, xb], y + 0.1, y + 0.7, color="#eaf1fb", edgecolor="#1f6feb", lw=0.8)
                iv = to_int(va)
                if fmt == "hex":
                    txt = "x" if iv is None else format(iv, "X")
                elif fmt == "dec":
                    txt = "x" if iv is None else str(iv)
                else:
                    txt = "x" if iv is None else fmt(iv)
                if xb - xa > 0.6:
                    ax.text((xa + xb) / 2, y + 0.4, txt, ha="center", va="center", fontsize=7)
        if fmt == "analog":                       # stepped line, scaled to the row
            xs, ys = [], []
            vals = [to_int(v) or 0 for (_, v) in pts[:-1]]
            top = max(vals) or 1
            for (ta, va), (tb, _) in zip(pts[:-1], pts[1:]):
                iv = to_int(va) or 0
                xs += [(ta - t0) / unit, (tb - t0) / unit]
                ys += [y + 0.1 + 0.75 * iv / top] * 2
            ax.plot(xs, ys, color="#1f6feb", lw=1.3)
            ax.text((t1 - t0) / unit, y + 0.85, "max %d" % top, ha="right", va="top", fontsize=7)
        ax.text(-0.5, y + 0.4, label, ha="right", va="center", fontsize=8)
    ax.set_xlim(0, (t1 - t0) / unit)
    ax.set_ylim(-0.2, len(signals))
    ax.set_yticks([])
    ax.set_xlabel("clock cycles" if period else "time")
    ax.grid(axis="x", alpha=0.25)
    ax.set_title(title, fontsize=10)
    fig.tight_layout()
    fig.savefig(out, dpi=140)
    plt.close(fig)
    print("wrote", out)


if __name__ == "__main__":
    print(__doc__)
