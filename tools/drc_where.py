#!/usr/bin/env python3
"""tools/drc_where.py <file.drc> [...]: summarise an OpenROAD detailed-routing DRC report for the m1000xt top level.

Each violation is placed relative to the tile grid (tile k, edge S/N/W/E within 10 um of the tile outline,
'in' inside the tile, 'chan' in a channel, 'cpu' below the tile array)."""
import re
import sys
from collections import Counter

COLS, TW, TH, NW, NH, X0, Y0 = 5, 2900, 2450, 2400, 2150, 100, 1000
GX, GY = (TW - NW) // 2, (TH - NH) // 2


def where(x, y):
    if y < Y0:
        return "cpu"
    c, r = int((x - X0) // TW), int((y - Y0) // TH)
    tx, ty = X0 + TW * c + GX, Y0 + TH * r + GY
    k = r * COLS + c
    dx0, dx1, dy0, dy1 = x - tx, tx + NW - x, y - ty, ty + NH - y
    if min(dx0, dx1, dy0, dy1) < -10:
        return "chan"
    m = min((abs(dy0), "S"), (abs(dy1), "N"), (abs(dx0), "W"), (abs(dx1), "E"))
    return f"t{k}:{m[1]}" if m[0] <= 10 else f"t{k}:in"


for f in sys.argv[1:]:
    txt = open(f).read()
    viols = re.findall(r"violation type: (.+?)\n.*?srcs: (.*?)\n.*?bbox = \( ([\d.]+), ([\d.]+) \) - \( ([\d.]+), ([\d.]+) \) on Layer (\S+)", txt, re.S)
    print(f"== {f}: {len(viols)} violations")
    print("  by type/layer:", dict(Counter((v[0], v[6]) for v in viols)))
    print("  by place:", dict(Counter(where(float(v[2]), float(v[3])).split(":")[-1] for v in viols)))
    for v in viols[:60]:
        x, y = float(v[2]), float(v[3])
        print(f"  {v[0][:14]:14} {v[6]:5} ({x:9.2f},{y:9.2f})-({float(v[4]):9.2f},{float(v[5]):9.2f}) {where(x, y):8} {v[1][:90]}")
