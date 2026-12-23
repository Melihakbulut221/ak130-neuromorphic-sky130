"""Full-chip drawing of AK130-1000X: the top-level layout (results/m1000xt/layout.svg, drawn by CI without the tile
macros) with the tile layout (results/tile/layout.svg) placed at the 20 tile positions of flow/m1000xt/gen_config.py.
Writes results/m1000xt/layout_full.svg."""
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
COLS, ROWS, TW, TH, NW, NH, X0, Y0 = 5, 4, 2900, 2450, 2400, 2150, 100, 1000
GX, GY = (TW - NW) // 2, (TH - NH) // 2

top = open(os.path.join(ROOT, "results", "m1000xt", "layout.svg")).read()
tile = open(os.path.join(ROOT, "results", "tile", "layout.svg")).read()
DW, DH = 14700.0, 10900.0
dw_px = float(re.search(r'<rect x="0" y="0" width="(\S+?)" height="(\S+?)"', top).group(1))
dh_px = float(re.search(r'<rect x="0" y="0" width="(\S+?)" height="(\S+?)"', top).group(2))
S = dw_px / DW
tw_px, th_px = (float(v) for v in re.search(r'<rect x="0" y="0" width="(\S+?)" height="(\S+?)"', tile).groups())

body = tile[tile.index(">", tile.index("<svg")) + 1: tile.rindex("</svg>")]
body = re.sub(r'<rect x="0" y="0" width="\S+" height="\S+" fill="#fbfbfb" stroke="#333"/>', "", body, count=1)
sym = (f'<defs><symbol id="tile" viewBox="0 0 {tw_px} {th_px}" preserveAspectRatio="none">'
       f'<rect x="0" y="0" width="{tw_px}" height="{th_px}" fill="#f4f4f4"/>{body}</symbol></defs>')
uses = []
for k in range(COLS * ROWS):
    x, y = X0 + TW * (k % COLS) + GX, Y0 + TH * (k // COLS) + GY
    uses.append(f'<use href="#tile" x="{x * S:.1f}" y="{(DH - y - NH) * S:.1f}" width="{NW * S:.1f}" height="{NH * S:.1f}"/>'
                f'<rect x="{x * S:.1f}" y="{(DH - y - NH) * S:.1f}" width="{NW * S:.1f}" height="{NH * S:.1f}" fill="none" stroke="#555" stroke-width="0.6"/>')
# tiles go right after the die outline, under the top-level cells in the channels
die = re.search(r'<rect x="0" y="0" width="\S+" height="\S+" fill="#fbfbfb" stroke="#333"/>', top)
top = top.replace('font-size="15" text-anchor="middle" fill="#5a4a20">SRAM CPU RAM', 'font-size="8" text-anchor="middle" fill="#5a4a20">CPU RAM')
out = top[:die.end()] + sym + "".join(uses) + top[die.end():]
open(os.path.join(ROOT, "results", "m1000xt", "layout_full.svg"), "w").write(out)
print("tiles", len(uses), "scale", round(S, 5), "bytes", len(out))
