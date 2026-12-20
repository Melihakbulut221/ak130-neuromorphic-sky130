#!/usr/bin/env python3
"""tools/v2spice.py <netlist.v> <top> <cells.cdl> [blackbox.v ...] > out.spice

Turns a flat gate-level Verilog netlist (Yosys/OpenROAD style, named port connections) into a SPICE netlist for
KLayout LVS. Standard cells keep the port order of the PDK CDL (which is included). Modules in the black-box files
(macro headers such as flow/sram_bb.v, flow/m1000xt/tile_bb.v) become empty .subckt definitions, so the LVS deck
can treat them as blank circuits. Buses are split into bits named name[i]."""
import re
import sys

src_v, top, cdl = sys.argv[1], sys.argv[2], sys.argv[3]
bb_files = sys.argv[4:]
import os
ABSTRACT = os.environ.get("V2S_ABSTRACT", "") == "1"


def strip_comments(t):
    t = re.sub(r"/\*.*?\*/", " ", t, flags=re.S)
    return re.sub(r"//[^\n]*", " ", t)


TOK = re.compile(r"\\\S+|[A-Za-z_][\w$]*|\d+'[bBhHdD][0-9a-fA-FxXzZ_]+|\d+|\S")


def tokens(t):
    return TOK.findall(t)


def norm(name):
    return name[1:] if name.startswith("\\") else name


def parse_ports(text, module):
    """Return [(name, msb, lsb)] of a module's ports, in declaration order (ANSI or non-ANSI headers)."""
    m = re.search(r"\bmodule\s+" + re.escape(module) + r"\b(.*?)\bendmodule", text, re.S)
    if not m:
        return None
    body = m.group(1)
    hdr = body[:body.index(";")]
    order = [norm(x) for x in re.findall(r"\\\S+|[A-Za-z_]\w*", hdr) if x not in ("input", "output", "inout", "wire", "reg", "parameter")]
    widths = {}
    tk = tokens(body)
    i = 0
    while i < len(tk):
        if tk[i] in ("input", "output", "inout"):
            i += 1
            if i < len(tk) and tk[i] in ("wire", "reg"):
                i += 1
            msb = lsb = None
            if i < len(tk) and tk[i] == "[":
                j = tk.index("]", i)
                rng = tk[i + 1:j]
                k = rng.index(":")
                msb, lsb = int("".join(rng[:k])), int("".join(rng[k + 1:]))
                i = j + 1
            while i < len(tk) and tk[i] not in (";", ")", "input", "output", "inout"):
                if tk[i] != ",":
                    widths[norm(tk[i])] = (msb, lsb)
                i += 1
        else:
            i += 1
    out = []
    for n in order:
        if n in widths:
            out.append((n, *widths[n]))
    # non-ANSI header with names only, or ifdef'd power pins: keep declared ports missing from the header too
    for n, w in widths.items():
        if n not in [o[0] for o in out]:
            out.append((n, *w))
    return out


def bits(name, msb, lsb):
    if msb is None:
        return [name]
    step = -1 if msb >= lsb else 1
    return [f"{name}[{i}]" for i in range(msb, lsb + step, step)]


# standard cell port orders from the CDL
cdl_ports = {}
cdl_text = re.sub(r"\n\+", " ", open(cdl).read())       # join continuation lines
cdl_body, cur = {}, None
for line in cdl_text.splitlines():
    if line.lower().startswith(".subckt"):
        p = [x for x in line.split() if "=" not in x]
        cdl_ports[p[1]] = p[2:]
        cur = p[1]
        cdl_body[cur] = [line]
    elif cur:
        # CDL writes "XI1 a b / cell": KLayout's SPICE reader would take the "/" for a net
        cdl_body[cur].append(re.sub(r"\s/\s", " ", line))
        if line.lower().startswith(".ends"):
            cur = None

# black-box macros
bb = {}
for f in bb_files:
    t = strip_comments(open(f).read()).replace("`ifdef USE_POWER_PINS", "").replace("`endif", "")
    for mod in re.findall(r"\bmodule\s+(\w+)", t):
        bb[mod] = parse_ports(t, mod)

text = strip_comments(open(src_v).read())
top_ports = parse_ports(text, top)
m = re.search(r"\bmodule\s+" + re.escape(top) + r"\b.*?\);(.*)\bendmodule", text, re.S)
body = m.group(1)

# bus widths of declared wires (to expand whole-bus connections)
wire_w = {}
for d in re.finditer(r"\b(?:wire|input|output|inout)\b\s*\[\s*(\d+)\s*:\s*(\d+)\s*\]\s*([^;]+);", body):
    for n in re.findall(r"\\\S+|[A-Za-z_]\w*", d.group(3)):
        wire_w[norm(n)] = (int(d.group(1)), int(d.group(2)))
for n, a, b in top_ports:
    if a is not None:
        wire_w[n] = (a, b)

const_nets = set()


def expr_bits(toks):
    """Expand a connection expression (net, net[i], net[a:b], {..}, constants) to a list of bit names, MSB first."""
    out, i = [], 0
    while i < len(toks):
        t = toks[i]
        if t in ("{", "}", ","):
            i += 1
            continue
        if re.match(r"\d+'[bBhHdD]", t):
            w, v = t.split("'")
            base = {"b": 2, "h": 16, "d": 10}[v[0].lower()]
            v = format(int(v[1:].replace("_", "").replace("x", "0").replace("z", "0"), base), "b").zfill(int(w))[-int(w):]
            for c in v:
                n = "__const1" if c == "1" else "__const0"
                const_nets.add(n)
                out.append(n)
            i += 1
            continue
        name = norm(t)
        if i + 1 < len(toks) and toks[i + 1] == "[" and not t.startswith("\\"):
            j = toks.index("]", i)
            idx = toks[i + 2:j]
            if ":" in idx:
                k = idx.index(":")
                out += bits(name, int("".join(idx[:k])), int("".join(idx[k + 1:])))
            else:
                out.append(f"{name}[{''.join(idx)}]")
            i = j + 1
            continue
        if name in wire_w:
            out += bits(name, *wire_w[name])
        else:
            out.append(name)
        i += 1
    return out


def spice_name(n):
    return n.replace(" ", "")


lines = [f"* generated by tools/v2spice.py from {src_v}; standard cells from {cdl}", ""]
used_cells = set()
for mod, ports in bb.items():
    if ports is None:
        continue
    pins = [b for n, a, c in ports for b in bits(n, a, c)]
    lines.append(f".subckt {mod} " + " ".join(pins))
    if ABSTRACT:
        # placeholder resistors so that KLayout keeps the pins of the (blanked) black box
        lines += [f"R__bb{i} {spice_name(p)} __bbn 1e6" for i, p in enumerate(pins)]
    lines.append(".ends")
    lines.append("")

top_pins = [b for n, a, c in top_ports for b in bits(n, a, c)]
lines.append(f".subckt {top} " + " ".join(spice_name(p) for p in top_pins))
n_inst = 0
n_skip = 0
missing = set()
# physical-only cells (no signal pins) that the sky130 Netgen setup also ignores; the layout side drops them too
import os
SKIP = os.environ.get("V2S_SKIP", r"sky130_fd_sc_hd__(decap|fill|tapvpwrvgnd|tap)_")
for st in body.split(";"):
    tk = tokens(st)
    if len(tk) < 4 or tk[0] in ("wire", "input", "output", "inout", "assign", "reg", "supply0", "supply1"):
        continue
    cell, inst = tk[0], norm(tk[1])
    if tk[2] != "(":
        continue
    if SKIP and re.match(SKIP, cell):
        n_skip += 1
        continue
    conns = {}
    i = 3
    while i < len(tk):
        if tk[i] == ".":
            pin = tk[i + 1]
            depth, j = 0, i + 2
            # tk[j] == "("
            j += 1
            start = j
            depth = 1
            while depth:
                if tk[j] == "(":
                    depth += 1
                elif tk[j] == ")":
                    depth -= 1
                j += 1
            conns[pin] = expr_bits(tk[start:j - 1])
            i = j
        else:
            i += 1
    if cell in cdl_ports:
        used_cells.add(cell)
        order = [x for x in cdl_ports[cell] if not (ABSTRACT and x in ("VNB", "VPB"))]
        nets = [conns.get(p, [f"__nc_{inst}_{p}"])[0] for p in order]
    elif cell in bb and bb[cell]:
        nets = []
        for n, a, c in bb[cell]:
            bl = bits(n, a, c)
            got = conns.get(n, [])
            if len(got) != len(bl):
                got = (got + [f"__nc_{inst}_{n}_{k}" for k in range(len(bl))])[:len(bl)]
            nets += got
    else:
        missing.add(cell)
        continue
    lines.append(f"X{spice_name(inst)} " + " ".join(spice_name(x) for x in nets) + f" {cell}")
    n_inst += 1
if const_nets:
    sys.stderr.write(f"constant nets used: {sorted(const_nets)}\n")
lines.append(f".ends {top}")
# the standard cells used (and the cells they call), copied from the CDL
# cell-level LVS: a pin no instance connects is not a pin of the extracted layout cell either (conb_1's LO when only
# HI is used), so such pins leave the abstract cell definitions and the instance lines
unused = {}
if ABSTRACT:
    used_pos = {}
    for l in lines:
        w = l.split()
        if w and w[0][0] == "X" and w[-1] in cdl_ports:
            u = used_pos.setdefault(w[-1], set())
            u.update(i for i, n in enumerate(w[1:-1]) if not n.startswith("__nc_"))
    for c, u in used_pos.items():
        order = [x for x in cdl_ports[c] if x not in ("VNB", "VPB")]
        unused[c] = {order[i] for i in range(len(order)) if i not in u}
    for k, l in enumerate(lines):
        w = l.split()
        if w and w[0][0] == "X" and unused.get(w[-1]):
            order = [x for x in cdl_ports[w[-1]] if x not in ("VNB", "VPB")]
            lines[k] = " ".join([w[0]] + [n for x, n in zip(order, w[1:-1]) if x not in unused[w[-1]]] + [w[-1]])
    if any(unused.values()):
        sys.stderr.write("pins no instance uses: " + str({c: sorted(u) for c, u in unused.items() if u}) + "\n")
todo, done = sorted(used_cells), set()
cells_out = []
while todo:
    c = todo.pop()
    if c in done or c not in cdl_body:
        continue
    done.add(c)
    if ABSTRACT:
        # cell-level LVS: the standard cells are black boxes with their signal and rail pins (the layout side loses
        # its wells, diffusion and poly, so there is no body pin either)
        # (the devices stay: KLayout's blank_circuit empties both sides, and an empty SPICE subcircuit lost its pins)
        cells_out += [f".SUBCKT {c} " + " ".join(x for x in cdl_ports[c] if x not in ("VNB", "VPB") and x not in unused.get(c, ()))] + cdl_body[c][1:] + [""]
        continue
    cells_out += cdl_body[c] + [""]
    for l in cdl_body[c][1:]:
        w = l.split()
        if w and w[0][0] in "xX" and w[-1] in cdl_body and "=" not in w[-1]:
            todo.append(w[-1])
lines[1:1] = cells_out
print("\n".join(lines))
sys.stderr.write(f"instances {n_inst} (physical-only skipped {n_skip}), top pins {len(top_pins)}, black boxes {list(bb)}, unknown cells {sorted(missing)}\n")
