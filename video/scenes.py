"""Scenes of the AK130 video (HyperFrames). Numbers come from ../results/<chip>/metrics_all.json and the gate-level
logs; pictures are the layout renders that CI wrote to ../results (copied to film/assets by build.py)."""
import random

from kit import (AMBER, BLUE, CYAN, DIMC, GREEN, INK, LINE, MONO, MUTED, ORANGE, PANEL, PANEL2, PINK, RED, VIOLET, YELLOW,
                 G, P, R, Scene, Tx, tri)
from script import M, MN, MX, N, XH, XK, XW

IMG = "border-radius:8px;box-shadow:0 0 0 2px #25324D, 0 24px 50px #000A;background:#fff;"


VB = {"pico": (1250, 1000, 459), "m1500": (1250, 1000, 833), "m1000": (1218, 889, 1000), "pico_chip": (1330, 1000, 621)}   # svg width, die w, die h


def block(sc, name, key, x, y, w):
    """Block-coloured layout (results/<chip>/layout.svg), cropped to the die; returns its height."""
    if key not in VB:                       # read the drawing size from the svg that CI wrote
        import os, re
        from kit import ROOT
        h = open(os.path.join(ROOT, "results", XK, "layout_full.svg") if key == "x" else os.path.join(ROOT, "results", key, "layout.svg")).read(600)
        VB[key] = (float(re.search(r'viewBox="0 0 (\S+) ', h).group(1)), float(re.search(r'<rect x="0" y="0" width="(\S+?)"', h).group(1)),
                   float(re.search(r'<rect x="0" y="0" width="\S+" height="(\S+?)"', h).group(1)))
    vw, dw, dh = VB[key]
    k = w / dw
    sc.html(f'<div id="{sc.n(name)}" class="abs" style="left:{x}px;top:{y}px;width:{w:.0f}px;height:{dh * k:.0f}px;overflow:hidden;'
            f'border-radius:8px;box-shadow:0 0 0 2px #25324D, 0 24px 50px #000A;background:#fbfbfb;">'
            f'<img src="assets/{key}.svg" style="position:absolute;left:0;top:0;width:{vw * k:.0f}px;"/></div>')
    return dh * k


def at(tm, key, phrase, frac, shift=0.0):
    return tm.at(key, phrase, shift=shift, frac=frac)


def chip(sc, name, x, y, text, color=INK, size=24, border=LINE, bg=PANEL2):
    sc.div(name, x, y, text, size=size, color=color, weight=700, cls="pill", style=f"border-color:{border};background:{bg};")


def stat(sc, name, x, y, val, unit, label, t, col=AMBER, w=300, size=64, dec=0, count=True):
    sc.div(name + "v", x, y, f"{val:.{dec}f}" if not count else "0", size=size, color=col, weight=800, font=MONO, style="letter-spacing:-0.03em;")
    sc.div(name + "u", x, y + size * 1.08, unit, size=24, color=col, weight=700)
    sc.div(name + "l", x, y + size * 1.08 + 32, label, size=21, color=MUTED, weight=500, w=w)
    sc.fin([name + "v", name + "u", name + "l"], t, y=18, d=0.5)
    if count:
        sc.count(name + "v", 0, val, t, 1.1, dec=dec)


def rows(sc, key, tm, items, x=160, y0=280, dy=150, size=40):
    for k, (a, b, cue, c) in enumerate(items):
        y = y0 + dy * k
        sc.div(f"i{k}", x, y, a, size=size, color=c, weight=800)
        sc.div(f"j{k}", x, y + size * 1.35, b, size=25, color=MUTED, weight=500)
        sc.fin([f"i{k}", f"j{k}"], at(tm, key, cue, 0.12 + 0.8 * k / max(1, len(items))), x=-24, d=0.5)


# ============================================================================ cover
def s_cover(tm, t0, t1):
    sc = Scene("c0", t0, t1, enter="none")
    sc.div("k", 0, 60, "AK130", size=150, color=INK, weight=900, w=1920, align="center", style="letter-spacing:.04em;line-height:1;")
    sc.div("k2", 0, 232, "Three event-based neural chips on open 130 nm", size=40, color=AMBER, weight=800, w=1920, align="center")
    sc.img("ph", "pico_chip.png", 510, 320, 900, None, style=IMG)
    sc.div("f", 0, 912, "In the spirit of BrainChip's Akida family · own design from public information · no affiliation · not fabricated",
           size=23, color=MUTED, weight=500, w=1920, align="center")
    sc.to("stage", t0 + 0.02, d=t1 - t0, e="none", scale=1.02, transformOrigin="50% 50%")
    return sc


def s_title(tm, t0, t1):
    sc = Scene("s1", t0, t1)
    t = tm.s("title", 0)
    sc.title("Event-based neural chips on open 130 nm", t)
    sc.img("ph", "pico_chip.png", 90, 290, 820, None, style=IMG)
    sc.fin("ph", t + 0.3, y=30, d=0.8)
    cards = [("events, not frames", "the idea behind BrainChip's Akida", AMBER, "events instead"),
             ("SkyWater SKY130", "an open 130 nm process", CYAN, "open 130"),
             ("3 chips", "from Verilog all the way to layout", GREEN, "three chips"),
             ("not copies", "public information only; the rest designed from scratch", ORANGE, "not copies")]
    for k, (a, b, c, cue) in enumerate(cards):
        y = 280 + 150 * k
        sc.div(f"c{k}a", 1000, y, a, size=50, color=c, weight=800, style="letter-spacing:-0.02em;")
        sc.div(f"c{k}b", 1000, y + 64, b, size=25, color=MUTED, weight=500)
        sc.fin([f"c{k}a", f"c{k}b"], at(tm, "title", cue, 0.1 + 0.22 * k), x=30, d=0.5)
    return sc


# ============================================================================ the idea
def s_akida(tm, t0, t1):
    sc = Scene("s2", t0, t1)
    t = tm.s("akida", 0)
    sc.title("Events, not frames", t)
    rnd = random.Random(7)
    gx, gy, cs = 120, 300, 46
    lit = set(rnd.sample(range(64), 11))
    cells, on = [], []
    for k in range(64):
        x, y = gx + (k % 8) * cs, gy + (k // 8) * cs
        cells.append(R(x, y, cs - 6, cs - 6, stroke=LINE, fill=PANEL, rx=6, sw=1.5))
        if k in lit:
            on.append(R(x, y, cs - 6, cs - 6, stroke=AMBER, fill=AMBER, rx=6, sw=1.5, id=sc.n(f"l{len(on)}")))
    sc.svg(G(sc.n("grid"), cells), *on)
    sc.svg(Tx(gx, gy - 18, "8 × 8 input frame", size=22, fill=MUTED, w=600, id=sc.n("gl")))
    sc.fin(["grid", "gl"], t + 0.4, y=20)
    tz = at(tm, "akida", "sends nothing", 0.1)
    sc.pop([f"l{k}" for k in range(len(on))], tz, st=0.05, d=0.35)
    sc.svg(Tx(gx, gy + 8 * cs + 34, "53 zeros: nothing sent · 11 events", size=24, fill=AMBER, w=700, id=sc.n("gn")))
    sc.fin("gn", tz + 0.8, y=10)
    te = at(tm, "akida", "Only non-zero", 0.18)
    sc.wire("w1", [(gx + 8 * cs + 10, 480), (720, 480)], AMBER, 6, head=(720, 480, 0))
    sc.link("w1", te, 0.7)
    tp = at(tm, "akida", "Each neural processor", 0.3)
    sc.card("np", 730, 380, 380, 200, "neural\nprocessor", "weights → potentials", col=CYAN, ts=36, ss=22)
    sc.pop("np", tp)
    sc.wire("w2", [(1110, 480), (1260, 480)], CYAN, 6, head=(1260, 480, 0))
    sc.link("w2", tp + 0.8, 0.6)
    sc.svg(Tx(1280, 470, "events to the", size=26, fill=INK, w=700, id=sc.n("o1")), Tx(1280, 506, "next layer", size=26, fill=INK, w=700, id=sc.n("o2")))
    sc.fin(["o1", "o2"], tp + 1.2, x=20)
    fam = [("AKD1000", "system on chip · CPU core + 80 neural processors · 28 nm", ORANGE, "AKD1000"),
           ("AKD1500", "co-processor, no CPU · 22 nm", VIOLET, "AKD1500"),
           ("Akida Pico", "a single engine · under 1 mW", GREEN, "Akida Pico")]
    for k, (a, b, c, cue) in enumerate(fam):
        x = 120 + 580 * k
        sc.div(f"f{k}a", x, 760, a, size=42, color=c, weight=800, font=MONO)
        sc.div(f"f{k}b", x, 818, b, size=22, color=MUTED, weight=500, w=540)
        sc.fin([f"f{k}a", f"f{k}b"], at(tm, "akida", cue, 0.6 + 0.12 * k), y=20, d=0.5)
    return sc


def s_family(tm, t0, t1):
    sc = Scene("s3", t0, t1)
    t = tm.s("family", 0)
    sc.title("Three chips, one core", t)
    fam = [("AK130-Pico", "counterpart of Akida Pico", ["1 neural processor", "runs every layer in turn", "2 SRAM macros", "SPI"], GREEN, "AK130-Pico", "pico.png", 150),
           ("AK130-1500", "counterpart of AKD1500", ["4 processors", "event mesh", "8 SRAM macros", "SPI + parallel event ports"], VIOLET, "AK130-1500", "m1500.png", 260),
           ("AK130-1000", "counterpart of AKD1000", ["4 processors + mesh", "RISC-V CPU (PicoRV32)", "on-chip learning", "10 SRAM macros"], ORANGE, "AK130-1000", "m1000.png", 260)]
    for k, (a, b, feats, c, cue, im, iw) in enumerate(fam):
        x = 90 + 600 * k
        tk = at(tm, "family", cue, 0.2 + 0.25 * k)
        sc.svg(R(x, 260, 540, 660, stroke=c, fill=PANEL2, rx=20, sw=3, id=sc.n(f"r{k}")))
        sc.div(f"a{k}", x + 30, 284, a, size=46, color=c, weight=800, font=MONO, style="letter-spacing:-0.03em;")
        sc.div(f"b{k}", x + 32, 344, b, size=22, color=MUTED, weight=500)
        key = im[:-4]
        ww = 480 if k == 0 else (340 if k == 1 else 250)
        block(sc, f"m{k}", key, x + 270 - ww / 2, 400, ww)
        ys = 650 if k == 0 else 720
        for q, f in enumerate(feats):
            sc.div(f"e{k}{q}", x + 32, ys + 46 * q, "· " + f, size=26, color=INK, weight=600)
        sc.fin([f"r{k}", f"a{k}", f"b{k}", f"m{k}"] + [f"e{k}{q}" for q in range(len(feats))], tk, y=30, d=0.6, st=0.04)
    return sc


# ============================================================================ the processor
def s_core(tm, t0, t1):
    sc = Scene("s4", t0, t1)
    t = tm.s("core", 0)
    sc.title("One neural processor", t)
    tw = at(tm, "core", "An event is", 0.08)
    fields = [("eof", 1, RED), ("channel", 8, VIOLET), ("y", 5, CYAN), ("x", 5, CYAN), ("value", 4, AMBER)]
    x = 200
    ids = []
    for k, (nm, bits, c) in enumerate(fields):
        w = 36 + bits * 34
        sc.svg(G(sc.n(f"w{k}"), R(x, 270, w, 78, stroke=c, fill=PANEL2, rx=10, sw=3) + Tx(x + w / 2, 304, nm, size=24, fill=c, w=800, anchor="middle")
                 + Tx(x + w / 2, 334, f"{bits} bit", size=18, fill=MUTED, w=500, anchor="middle", font=MONO)))
        ids.append(f"w{k}")
        x += w + 8
    sc.svg(Tx(x + 24, 318, "23-bit event word", size=26, fill=MUTED, w=600, id=sc.n("wl")))
    sc.fin(ids + ["wl"], tw, y=18, st=0.08)
    # datapath
    tb = at(tm, "core", "For every event", 0.3)
    sc.card("ev", 110, 520, 250, 130, "event in", col=AMBER, ts=30)
    sc.card("sc", 470, 520, 300, 130, "walk the\nneurons", col=CYAN, ts=28)
    sc.card("ac", 880, 520, 300, 130, "accumulate", "4 × 8 bit multiply-add", col=CYAN, ts=30, ss=20)
    sc.card("th", 1290, 520, 250, 130, "threshold", col=GREEN, ts=30)
    sc.card("wm", 470, 760, 300, 110, "weight SRAM", "1 · 2 · 4 · 8 bit", col=ORANGE, ts=28, ss=20)
    sc.card("pm", 880, 760, 300, 110, "potential SRAM", "16 bit, saturating", col=PINK, ts=28, ss=20)
    sc.wire("a1", [(360, 585), (466, 585)], AMBER, 6, head=(466, 585, 0))
    sc.wire("a2", [(770, 585), (876, 585)], CYAN, 6, head=(876, 585, 0))
    sc.wire("a3", [(1180, 585), (1286, 585)], CYAN, 6, head=(1286, 585, 0))
    sc.wire("a4", [(620, 760), (620, 654)], ORANGE, 6, head=(620, 654, -90))
    sc.wire("a5", [(990, 654), (990, 756)], PINK, 6, head=(990, 756, 90))
    sc.wire("a6", [(1070, 760), (1070, 658)], PINK, 6, head=(1070, 658, -90))
    sc.wire("a7", [(1540, 585), (1700, 585)], GREEN, 6, head=(1700, 585, 0))
    sc.svg(Tx(1620, 550, "events out", size=24, fill=GREEN, w=700, anchor="middle", id=sc.n("eo")))
    sc.pop("ev", tb)
    sc.link("a1", tb + 0.3, 0.4)
    sc.pop("sc", tb + 0.5)
    tr = at(tm, "core", "reads the weights", 0.42)
    sc.pop("wm", tr)
    sc.link("a4", tr + 0.3, 0.4)
    sc.link("a2", tr + 0.5, 0.4)
    tu = at(tm, "core", "updates the potentials", 0.5)
    sc.pop("ac", tu - 0.3)
    sc.pop("pm", tu)
    sc.link("a5", tu + 0.3, 0.4)
    sc.link("a6", tu + 0.5, 0.4)
    tf = at(tm, "core", "At the end of the frame", 0.8)
    sc.link("a3", tf, 0.4)
    sc.pop("th", tf + 0.3)
    sc.link("a7", tf + 0.9, 0.5)
    sc.fin("eo", tf + 1.1, y=10)
    return sc


def s_mesh(tm, t0, t1):
    sc = Scene("s5", t0, t1)
    t = tm.s("mesh", 0)
    sc.title("A configurable event mesh", t)
    px = [430, 430, 1010, 1300]
    py = [330, 560, 445, 445]
    sc.card("host", 90, 445, 220, 120, "host\nevents", col=AMBER, ts=28)
    for k in range(4):
        sc.card(f"p{k}", px[k], py[k], 230, 120, f"processor {k}", col=CYAN, ts=27)
    sc.card("mg", 760, 445, 150, 120, "merge", col=VIOLET, ts=26)
    sc.card("out", 1630, 445, 200, 120, "result", col=GREEN, ts=28)
    sc.wire("h0", [(310, 485), (370, 485), (370, 390), (426, 390)], AMBER, 5, head=(426, 390, 0))
    sc.wire("h1", [(310, 525), (370, 525), (370, 620), (426, 620)], AMBER, 5, head=(426, 620, 0))
    sc.wire("m0", [(660, 390), (710, 390), (710, 485), (756, 485)], CYAN, 5, head=(756, 485, 0))
    sc.wire("m1", [(660, 620), (710, 620), (710, 525), (756, 525)], CYAN, 5, head=(756, 525, 0))
    sc.wire("m2", [(910, 505), (1006, 505)], VIOLET, 5, head=(1006, 505, 0))
    sc.wire("m3", [(1240, 505), (1296, 505)], CYAN, 5, head=(1296, 505, 0))
    sc.wire("m4", [(1530, 505), (1626, 505)], GREEN, 5, head=(1626, 505, 0))
    sc.pop(["host", "p0", "p1", "p2", "p3", "out"], t + 0.5, st=0.1)
    ts_ = at(tm, "mesh", "Every sink", 0.25)
    sc.link("h0", ts_, 0.5)
    sc.link("h1", ts_ + 0.15, 0.5)
    tg = at(tm, "mesh", "Two merge units", 0.4)
    sc.pop("mg", tg)
    sc.link("m0", tg + 0.3, 0.5)
    sc.link("m1", tg + 0.45, 0.5)
    sc.link("m2", tg + 0.8, 0.4)
    sc.link("m3", tg + 1.1, 0.4)
    sc.link("m4", tg + 1.4, 0.4)
    sc.div("sp", 430, 700, "one large layer, split across two processors", size=24, color=VIOLET, weight=700)
    sc.fin("sp", tg + 1.0, y=10)
    tc = at(tm, "mesh", "leave the chip", 0.7)
    sc.card("c1", 560, 790, 330, 110, "chip 1", "event out port", col=ORANGE, ts=30, ss=20)
    sc.card("c2", 1040, 790, 330, 110, "chip 2", "event in port", col=ORANGE, ts=30, ss=20)
    sc.wire("cc", [(890, 845), (1036, 845)], ORANGE, 6, head=(1036, 845, 0))
    sc.pop("c1", tc)
    sc.link("cc", tc + 0.5, 0.5)
    sc.pop("c2", tc + 0.8)
    chip(sc, "ck", 1420, 820, "50 frames · 10,328 events between chips", color=ORANGE, size=22)
    sc.fin("ck", at(tm, "mesh", "Two chips in a chain", 0.88), x=20)
    return sc


def s_learn(tm, t0, t1):
    sc = Scene("s6", t0, t1)
    t = tm.s("learn", 0)
    sc.title("Learning on the chip", t)
    n = 16
    act = {1, 4, 5, 9, 12, 14}
    old = {0, 4, 7, 9, 11, 14}                    # weights before: three on silent inputs (0, 7, 11)
    move = [(0, 1), (7, 5), (11, 12)]
    xs = [200 + 70 * k for k in range(n)]
    nx, ny = 725, 760
    sc.svg(Tx(200, 300, "inputs of the last layer (1 bit each)", size=24, fill=MUTED, w=600, id=sc.n("il")))
    for k in range(n):
        sc.svg(f'<circle id="{sc.n(f"in{k}")}" cx="{xs[k]}" cy="370" r="22" fill="{PANEL}" stroke="{LINE}" stroke-width="3"/>')
    sc.svg(f'<circle id="{sc.n("nr")}" cx="{nx}" cy="{ny}" r="46" fill="{PANEL2}" stroke="{CYAN}" stroke-width="4"/>',
           Tx(nx, ny + 9, "neuron", size=22, fill=CYAN, w=800, anchor="middle", id=sc.n("nl")))
    for k in sorted(old | {b for _, b in move}):
        sc.svg(P(f"M{xs[k]} 394 L{nx} {ny - 48}", GREEN if k in old else AMBER, 4, id=sc.n(f"wt{k}"), draw=True))
    sc.fin(["il"] + [f"in{k}" for k in range(n)] + ["nr", "nl"], t + 0.4, y=16, st=0.02)
    sc.draw([f"wt{k}" for k in sorted(old)], at(tm, "learn", "single bits", 0.15), 0.6, st=0.06)
    tl = at(tm, "learn", "a labelled frame", 0.3)
    for k in sorted(act):
        sc.to(f"in{k}", tl + 0.04 * k, d=0.3, fill=AMBER, stroke=AMBER)
    sc.div("lg", 1400, 352, "active in this frame", size=24, color=AMBER, weight=700)
    sc.fin("lg", tl + 0.4, x=16)
    tmv = at(tm, "learn", "moves a few weights", 0.45)
    for q, (a, b) in enumerate(move):
        sc.to(f"wt{a}", tmv + 0.5 * q, d=0.4, opacity=0.08, stroke=RED)
        sc.draw(f"wt{b}", tmv + 0.5 * q + 0.25, 0.5)
    sc.div("mv", 1000, 560, "silent input → active input", size=28, color=INK, weight=700,
           style=f"padding:14px 22px;border-left:6px solid {AMBER};background:{PANEL2}ee;border-radius:10px;")
    sc.fin("mv", tmv + 0.3, x=-20)
    sc.div("nc", 1000, 650, "weights per neuron: unchanged", size=26, color=MUTED, weight=600)
    sc.fin("nc", at(tm, "learn", "never changes", 0.62), x=-20)
    tr = at(tm, "learn", "With 20 labelled", 0.72)
    stat(sc, "s1", 1000, 740, 20, "labelled examples", "4 neurons per class", tr, col=CYAN, size=72)
    stat(sc, "s2", 1380, 740, 76, "of 100 test images", "model and RTL agree", tr + 0.9, col=AMBER, size=72)
    return sc


def s_verify(tm, t0, t1):
    sc = Scene("s7", t0, t1)
    t = tm.s("verify", 0)
    sc.title("Bit-exact against a Python model", t)
    items = [("300 random networks", "AK130-Pico · 2,245 frames", "300 random", GREEN),
             ("Handwritten digits, 8 × 8", "360 frames · 350 correct", "Handwritten digits", CYAN),
             ("MNIST on four processors", "200 frames · 196 correct", "MNIST", AMBER),
             ("Keyword spotting", "100 clips, 5,000 frames · 93 correct", "Keyword spotting", ORANGE),
             ("Temporal network", "100 sequences, 2,800 frames · 99 correct", "memory across frames", VIOLET),
             ("Two chips in a chain", "50 frames · 49 correct", "Two chips", PINK)]
    for k, (a, b, cue, c) in enumerate(items):
        x, y = 140 + 880 * (k % 2), 290 + 190 * (k // 2)
        tk = at(tm, "verify", cue, 0.15 + 0.12 * k)
        sc.svg(R(x, y, 800, 150, stroke=LINE, fill=PANEL2, rx=16, sw=2, id=sc.n(f"r{k}")),
               P(f"M{x + 34} {y + 78} l18 18 l34 -40", GREEN, 8, id=sc.n(f"ck{k}"), draw=True))
        sc.div(f"a{k}", x + 120, y + 26, a, size=36, color=c, weight=800)
        sc.div(f"b{k}", x + 122, y + 82, b, size=24, color=MUTED, weight=500, font=MONO)
        sc.fin([f"r{k}", f"a{k}", f"b{k}"], tk, y=20, d=0.5)
        sc.draw(f"ck{k}", tk + 0.5, 0.4)
    chip(sc, "eq", 560, 880, "hardware = model, neuron for neuron · mismatches: 0", color=GREEN, size=30, border=GREEN)
    sc.fin("eq", at(tm, "verify", "In all of them", 0.86), y=16)
    return sc


# ============================================================================ physical design
def s_flow(tm, t0, t1):
    sc = Scene("s8", t0, t1)
    t = tm.s("flow", 0)
    sc.title("From Verilog to layout, in the cloud", t)
    steps = [("Verilog", INK), ("Yosys", CYAN), ("OpenROAD", CYAN), ("Magic · KLayout · Netgen", AMBER), ("GDS", GREEN)]
    x = 120
    for k, (nm, c) in enumerate(steps):
        w = 150 + 15 * len(nm)
        sc.card(f"st{k}", x, 280, w, 90, nm, col=c, ts=27)
        sc.pop(f"st{k}", t + 0.6 + 0.25 * k)
        if k < len(steps) - 1:
            sc.wire(f"sw{k}", [(x + w, 325), (x + w + 46, 325)], c, 5, head=(x + w + 46, 325, 0))
            sc.link(f"sw{k}", t + 0.8 + 0.25 * k, 0.3)
        x += w + 50
    chip(sc, "gh", 120, 400, "LibreLane on GitHub Actions · open tools only", color=MUTED, size=22)
    sc.fin("gh", at(tm, "flow", "in the cloud", 0.12), y=10)
    t1_ = at(tm, "flow", "The first attempt", 0.3)
    sc.div("p1", 140, 500, "Problem 1 · memories built from flip-flops", size=30, color=RED, weight=800)
    sc.fin("p1", t1_, x=-20)
    stat(sc, "f1", 140, 560, 52000, "cells", "the optimizer crashed", at(tm, "flow", "52,000", 0.4), col=RED, size=76)
    tf = at(tm, "flow", "Real SRAM macros", 0.52)
    sc.div("x1", 520, 590, "→", size=70, color=MUTED, weight=900)
    sc.div("o1", 640, 566, "OpenRAM SRAM macros", size=40, color=GREEN, weight=800)
    sc.div("o2", 642, 624, "1 kB and 2 kB, dual port, from the PDK", size=24, color=MUTED, weight=500)
    sc.fin(["x1", "o1", "o2"], tf, x=20, st=0.1)
    t2_ = at(tm, "flow", "a second problem", 0.68)
    sc.div("p2", 140, 760, "Problem 2 · hold violations at the fast corner (AK130-1000)", size=30, color=RED, weight=800)
    sc.fin("p2", t2_, x=-20)
    sc.div("h1", 140, 820, "−0.18 ns", size=64, color=RED, weight=800, font=MONO)
    sc.fin("h1", t2_ + 0.5, y=16)
    tb = at(tm, "flow", "Closing them", 0.85)
    sc.div("x2", 520, 818, "→", size=70, color=MUTED, weight=900)
    sc.div("hb", 640, 820, "0", size=64, color=AMBER, weight=800, font=MONO)
    sc.div("hl", 960, 846, "delay buffers", size=28, color=AMBER, weight=700)
    sc.fin(["x2", "hb", "hl"], tb, x=20, st=0.08)
    sc.count("hb", 0, N["hold_buf"], tb, 1.2)
    sc.div("x3", 1220, 818, "→", size=70, color=MUTED, weight=900)
    sc.div("h2", 1340, 820, "+0.24 ns", size=64, color=GREEN, weight=800, font=MONO)
    sc.fin(["x3", "h2"], tb + 1.3, x=20, st=0.08)
    return sc


def s_layouts(tm, t0, t1):
    sc = Scene("s9", t0, t1)
    t = tm.s("layouts", 0)
    sc.title("Three layouts", t, sub="cells coloured by block · beige rectangles are the SRAM macros")
    spec = [("AK130-Pico", 90, 620, "pico", GREEN, "AK130-Pico", 2),
            ("AK130-1500", 790, 470, "m1500", VIOLET, "AK130-1500", 8),
            ("AK130-1000", 1370, 350, "m1000", ORANGE, "AK130-1000", 10)]
    for k, (nm, x, w, key, c, cue, mac) in enumerate(spec):
        tk = at(tm, "layouts", cue, 0.08 + 0.2 * k)
        m = M[key]
        sc.div(f"n{k}", x, 262, nm, size=36, color=c, weight=800, font=MONO, style="letter-spacing:-0.03em;")
        h = block(sc, f"m{k}", key, x, 318, w)
        sc.fin([f"n{k}", f"m{k}"], tk, y=30, d=0.7)
        yb = 318 + h + 18 if key == "pico" else 730
        sc.div(f"c{k}", x, yb, "0", size=44, color=INK, weight=800, font=MONO)
        sc.div(f"d{k}", x + 230, yb + 16, f"cells · {mac} SRAM", size=22, color=MUTED, weight=600)
        sc.div(f"e{k}", x, yb + 56, f"{m['design__die__area'] * 1e-6:.2f} mm²", size=34, color=c, weight=800, font=MONO)
        sc.fin([f"c{k}", f"d{k}", f"e{k}"], tk + 0.6, y=14, st=0.08)
        sc.count(f"c{k}", 0, int(m["design__instance__count__stdcell"]), tk + 0.6, 1.2)
    checks = [("routing DRC 0", "no routing"), ("KLayout DRC 0", "design rule"), ("LVS match", "layout matches"),
              ("antenna 0", "no antenna"), ("timing met · 20 MHz · 9 corners", "timing is met")]
    xs = [90, 340, 600, 810, 1000]
    for k, (s_, cue) in enumerate(checks):
        chip(sc, f"k{k}", xs[k], 880, "✓ " + s_, color=GREEN, size=23, border=GREEN)
        sc.fin(f"k{k}", at(tm, "layouts", cue, 0.74 + 0.05 * k), y=14, d=0.4)
    return sc


def s_chip(tm, t0, t1):
    sc = Scene("s10", t0, t1)
    t = tm.s("chip", 0)
    sc.title("A full chip, with a pad ring", t)
    sc.div("fr", 80, 270, "", style="width:1100px;height:683px;overflow:hidden;border-radius:10px;box-shadow:0 0 0 2px #25324D, 0 24px 50px #000A;background:#fff;")
    sc.img("ph", "pico_chip.png", 80, 270, 1100, None, style="border-radius:10px;")
    sc.fin(["fr", "ph"], t + 0.3, y=30, d=0.8)
    sc.ft("ph", t + 1.2, max(4.0, t1 - t - 2.0), {"scale": 1.0, "transformOrigin": "50% 50%"}, {"scale": 1.06}, e="sine.inOut")
    tp = at(tm, "chip", "8 signal pads", 0.22)
    stat(sc, "s1", 1260, 280, 8, "signal pads", "clk, rst_n, SPI, irq, busy", tp, col=CYAN, size=72)
    stat(sc, "s2", 1560, 280, 8, "power pads", "core 1.8 V · I/O 3.3 V", at(tm, "chip", "8 power pads", 0.3), col=ORANGE, size=72)
    ts_ = at(tm, "chip", "a script puts", 0.55)
    sc.div("sc", 1260, 520, "pads, corners and fillers placed by script", size=25, color=INK, weight=600, w=560,
           style=f"padding:16px 22px;border-left:6px solid {AMBER};background:{PANEL2}ee;border-radius:10px;line-height:1.3;")
    sc.fin("sc", ts_, x=20)
    tr = at(tm, "chip", "The result is", 0.72)
    sc.div("dm", 1260, 660, "1.90 × 1.18 mm", size=56, color=AMBER, weight=800, font=MONO, style="letter-spacing:-0.03em;")
    sc.div("dl", 1262, 730, f"{M['pico_chip']['design__die__area'] * 1e-6:.2f} mm² · {int(M['pico_chip']['design__instance__count__stdcell']):,} cells", size=24, color=MUTED, weight=500)
    sc.fin(["dm", "dl"], tr, y=16, st=0.1)
    chip(sc, "ps", 1260, 810, "✓ gate-level test through the pads: 25 / 25 frames", color=GREEN, size=23, border=GREEN)
    sc.fin("ps", at(tm, "chip", "test bench passes", 0.85), y=14)
    return sc


def s_scale(tm, t0, t1):
    sc = Scene("s10b", t0, t1)
    t = tm.s("scale", 0)
    sc.title("AK130-1000X: 80 processors", t, sub="20 nodes × 4 processors · the node is laid out once and placed 20 times")
    tn = at(tm, "scale", "laid out once", 0.2)
    sc.div("nl", 80, 262, "one node", size=30, color=VIOLET, weight=800, font=MONO)
    hn = block(sc, "nb", "tile", 80, 310, 232)
    sc.div("nc", 80, 310 + hn + 14, f"{int(MN['design__instance__count__stdcell']):,} cells", size=24, color=INK, weight=700, font=MONO)
    sc.div("nd", 80, 310 + hn + 46, "4 processors · 8 SRAMs", size=20, color=MUTED, weight=500)
    sc.div("ne", 80, 310 + hn + 74, "2.4 × 2.15 mm", size=20, color=MUTED, weight=500)
    sc.fin(["nl", "nb", "nc", "nd", "ne"], tn, y=24, st=0.08)
    tx = at(tm, "scale", "placed 20 times", 0.32)
    sc.div("xl", 380, 262, "AK130-1000X", size=30, color=ORANGE, weight=800, font=MONO)
    if XK:
        block(sc, "xb", "x", 380, 310, 760)
    else:
        sc.div("xb", 380, 310, "", style="width:860px;height:600px;")
    sc.fin(["xl", "xb"], tx, y=30, d=0.8)
    stat(sc, "s1", 1310, 280, 80, "neural processors", "20 nodes of four, as in the AKD1000", at(tm, "scale", "20 nodes", 0.08), col=AMBER, size=84)
    stat(sc, "s2", 1310, 500, 162, "SRAM macros", "8 per node + 2 for the CPU", at(tm, "scale", "162 mem", 0.45), col=CYAN, size=64)
    sc.div("dm", 1600, 508, f"{XW:.1f} × {XH:.1f}", size=46, color=ORANGE, weight=800, font=MONO, style="letter-spacing:-0.03em;")
    sc.div("du", 1600, 569, "mm die", size=24, color=ORANGE, weight=700)
    sc.div("dl", 1600, 601, f"{XW * XH:.0f} mm² at 130 nm", size=21, color=MUTED, weight=500)
    sc.fin(["dm", "du", "dl"], at(tm, "scale", "on a die", 0.5, shift=0.2), y=18, st=0.06)
    chip(sc, "g1", 1310, 720, "node grid: listen to the host or a neighbour", color=INK, size=22, border=VIOLET)
    sc.fin("g1", at(tm, "scale", "on a grid", 0.6), y=14)
    chip(sc, "g2", 1310, 780, "✗ full crossbar: wires did not fit the channels", color=RED, size=22, border=RED)
    sc.fin("g2", at(tm, "scale", "My first version", 0.7), y=14)
    chip(sc, "g3", 1310, 840, "✓ 80 processors in simulation = model", color=GREEN, size=22, border=GREEN)
    sc.fin("g3", at(tm, "scale", "In simulation", 0.86), y=14)
    if XK:
        ok = [("routing DRC 0", MX.get("route__drc_errors") == 0), ("LVS match", MX.get("design__lvs_error__count") == 0),
              (f"antenna {int(MX.get('antenna__violating__nets', 0))}", MX.get("antenna__violating__nets") == 0),
              ("timing met · 16 MHz · 3 corners", MX.get("timing__setup__ws", -1) >= 0 and MX.get("timing__hold__ws", -1) >= 0)]
        x = 380
        for i, (lab, good) in enumerate(ok):
            warn = not good and lab.startswith("antenna")      # a few marginal antenna nets: a warning, not a failure
            col = GREEN if good else (AMBER if warn else RED)
            chip(sc, f"k{i}", x, 892, ("✓ " if good else "⚠ " if warn else "✗ ") + lab, color=col, size=19, border=col)
            sc.fin(f"k{i}", tx + 1.4 + 0.25 * i, y=12, d=0.4)
            x += 50 + 11 * len(lab) + 26
    return sc


def s_power(tm, t0, t1):
    sc = Scene("s11", t0, t1)
    t = tm.s("power", 0)
    sc.title("Time, energy, and where the power goes", t)
    stat(sc, "a", 120, 290, 62, "µs per digit", "AK130-Pico, after the last event", at(tm, "power", "62 microseconds", 0.12), col=CYAN, size=84)
    stat(sc, "b", 520, 290, 0.18, "µJ per digit", "at 3.0 mW, 20 MHz", at(tm, "power", "0.18", 0.2), col=AMBER, size=84, dec=2)
    stat(sc, "c", 920, 290, 4.4, "ms per MNIST frame", "AK130-1500, four processors", at(tm, "power", "MNIST on four", 0.32), col=VIOLET, size=84, dec=1)
    tb = at(tm, "power", "But the power", 0.5)
    sc.div("bt", 120, 560, "Power by group · AK130-Pico, 2.96 mW", size=28, color=INK, weight=700)
    sc.fin("bt", tb, y=10)
    bars = [("SRAM macros", 52.5, ORANGE), ("clock tree", 22.4, CYAN), ("flip-flops", 21.0, BLUE), ("logic", 4.1, GREEN)]
    for k, (nm, v, c) in enumerate(bars):
        y = 620 + 74 * k
        sc.div(f"l{k}", 120, y + 8, nm, size=26, color=MUTED, weight=600)
        sc.div(f"b{k}", 360, y, "", style=f"width:{v * 15:.0f}px;height:50px;background:{c};border-radius:8px;")
        sc.div(f"v{k}", 380 + v * 15, y + 6, f"{v:.0f} %", size=30, color=c, weight=800, font=MONO)
        tk = (at(tm, "power", "More than half", 0.62) if k == 0 else tb + 0.6 + 0.25 * k)
        sc.fin([f"l{k}", f"v{k}"], tk, x=-10, d=0.4)
        sc.ft(f"b{k}", tk, 0.7, {"scaleX": 0, "transformOrigin": "0% 50%", "opacity": 1}, {"scaleX": 1})
        sc.set(f"b{k}", t0, opacity=0)
    sc.div("cg", 1340, 700, "no clock gating:<br>power barely follows activity", size=30, color=RED, weight=700, w=460,
           style=f"padding:18px 24px;border-left:6px solid {RED};background:{PANEL2}ee;border-radius:10px;line-height:1.3;white-space:normal;")
    sc.fin("cg", at(tm, "power", "Without clock gating", 0.85), x=20)
    return sc


def s_caveats(tm, t0, t1):
    sc = Scene("s12", t0, t1)
    t = tm.s("caveats", 0)
    sc.title("What this is, and what it is not", t)
    rows(sc, "caveats", tm, [("Nothing fabricated", "every number comes from simulation and layout tools", "Nothing was fabricated", RED),
                             ("Pad ring on the smallest chip only", "the two larger ones are laid out as cores", "Only the smallest", ORANGE),
                             ("Typical-corner models for SRAM and pads", "slow-corner slew violations remain; Magic DRC flags the abstract macros", "typical corner", AMBER),
                             (f"80 processors need {XW * XH:.0f} mm² at 130 nm", "a functional counterpart, not a competitor · no affiliation with BrainChip", "80 processors", VIOLET)])
    return sc


def s_outro(tm, t0, t1):
    sc = Scene("s13", t0, t1)
    t = tm.s("outro", 0)
    sc.title("Event-based neural chips fit on open 130 nm", t)
    sc.img("a", "pico_chip.png", 80, 300, 620, None, style=IMG)
    block(sc, "b", "m1500", 740, 300, 470)
    block(sc, "c", "m1000", 1250, 300, 350)
    sc.fin(["a", "b", "c"], t + 0.3, y=24, d=0.7, st=0.3)
    for k, (s_, c) in enumerate((("event mesh", CYAN), ("on-chip learning", AMBER), ("RISC-V", ORANGE), ("open tools", GREEN))):
        chip(sc, f"c{k}", 1640, 330 + 90 * k, s_, color=c, size=24)
        sc.fin(f"c{k}", t + 1.6 + 0.5 * k, x=20, d=0.4)
    sc.to("stage", t1 - 0.8, d=0.7, opacity=0)
    return sc
