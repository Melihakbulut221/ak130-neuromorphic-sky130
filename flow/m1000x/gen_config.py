"""Writes flow/m1000x/config.json and node_bb.v: 20 node tiles (a hardened ak_node macro between two columns of
SRAM macros) in a 5 x 4 grid, above a strip for the CPU, its memory and the node mesh.

Standard-cell rows exist only where they are needed: a 120 um strip on each side of every node, a block for the CPU
and a band along the bottom of the tile array.  With rows over the whole die the flow needs 0.9 million well taps and
16.4 million filler cells, and filler insertion runs out of memory."""
import json, os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__))
VAR = sys.argv[1] if len(sys.argv) > 1 else ""      # "b": no antenna repair at all (fallback: OpenROAD's repair has crashed with GRT-0183 on this chip)
OUT = HERE + VAR
COLS, ROWS, TW, TH = 5, 4, 2600, 2200
XW, XN, XP, SP = 120, 1000, 1840, 520          # x of the weight SRAMs, the node, the potential SRAMs; SRAM pitch in y
SW, SH, NW, NH = 684, 417, 600, 1500           # SRAM and node size (rounded up)
STRIP = 120                                    # width of the row strips beside the node
HB = 15                                        # half height of the row bands between the SRAMs
X0, Y0 = 100, 1000
DIE = [0, 0, X0 * 2 + COLS * TW, Y0 + ROWS * TH + 100]
SR = "sky130_sram_2kbyte_1rw1r_32x512_8"
YN = (TH - NH) // 2
sram, node, obs = {}, {}, []
for k in range(COLS * ROWS):
    x, y = X0 + TW * (k % COLS), Y0 + TH * (k // COLS)
    node[f"g_node[{k}].u_node"] = {"location": [x + XN, y + YN], "orientation": "N"}
    for i in range(4):
        sram[f"g_node[{k}].g_m[{i}].u_wmem.g512.u_sram"] = {"location": [x + XW, y + 70 + SP * i], "orientation": "N"}
        sram[f"g_node[{k}].g_m[{i}].u_pmem.g512.u_sram"] = {"location": [x + XP, y + 70 + SP * i], "orientation": "N"}
    # no rows: everything in the tile except the two strips beside the node and five thin bands per side that run
    # from the strip through the gaps between the SRAMs (antenna diodes and buffers for the SRAM pins sit there;
    # without the bands global routing saw 8745 antenna violations and its repair crashed).  The bands join the
    # strips, so their rails reach the vertical power straps.
    obs.append([x, y, x + XW, y + TH])                                   # west margin
    obs.append([x + XP + SW, y, x + TW, y + TH])                         # east margin
    obs.append([x + XN, y, x + XN + NW, y + YN])                         # below and above the node
    obs.append([x + XN, y + YN + NH, x + XN + NW, y + TH])
    ys = [y] + [y + 70 + SP * i + d for i in range(4) for d in (0, SH)] + [y + TH]
    mids = [(a + b) / 2 for a, b in zip(ys[0::2], ys[1::2])]
    for xs, xa, xb in ((x + XW, x + XW, x + XN - STRIP), (x + XP, x + XN + NW + STRIP, x + XP + SW)):
        obs.append([xa, y, xb, mids[0] - HB])
        obs.append([xa, mids[4] + HB, xb, y + TH])
        for i in range(4):
            lo, hi, s0 = mids[i] + HB, mids[i + 1] - HB, y + 70 + SP * i
            obs.append([xs, lo, xs + SW, s0])                            # below and above the SRAM
            obs.append([xs, s0 + SH, xs + SW, hi])
            obs.append([xs + SW, lo, xb, hi] if xs == xa else [xa, lo, xs, hi])   # between the SRAM and the strip
# channels of rows across the tile array, for repeaters on the long clock and data wires between the tiles (the first
# complete sign-off had 52743 slew violations, 12 ns of clock latency and -5 ns hold): a 100 um column in the west margin
# of every tile (wider than the 90 um strap pitch, so it always holds a power strap) and the top row band of every tile
# carried across the node and the margins
def cut(rects, h):
    out = []
    for r in rects:
        if r[0] >= h[2] or r[2] <= h[0] or r[1] >= h[3] or r[3] <= h[1]:
            out.append(r); continue
        if r[1] < h[1]: out.append([r[0], r[1], r[2], h[1]])
        if r[3] > h[3]: out.append([r[0], h[3], r[2], r[3]])
        y0, y1 = max(r[1], h[1]), min(r[3], h[3])
        if r[0] < h[0]: out.append([r[0], y0, h[0], y1])
        if r[2] > h[2]: out.append([h[2], y0, r[2], y1])
    return out
for k in range(COLS * ROWS):
    x, y = X0 + TW * (k % COLS), Y0 + TH * (k // COLS)
    ytop = (y + 70 + SP * 3 + SH + y + TH) / 2
    obs = cut(obs, [x + 10, y, x + 110, y + TH])
    obs = cut(obs, [x, ytop - HB, x + TW, ytop + HB])
CX0, CX1, BAND = 4200, 8400, 120               # CPU block in the bottom strip; a row band under the tile array
obs += [[0, 0, CX0, Y0 - BAND], [CX1, 0, DIE[2], Y0 - BAND],
        [0, Y0, X0, Y0 + ROWS * TH], [DIE[2] - X0, Y0, DIE[2], Y0 + ROWS * TH]]
# the core ends at the top of the tile array (on the row grid).  An obstruction across the top margin instead left one
# piece of the top row uncut (ROW_3598_6), and its taps then failed the placed-in-rows check.
CORE = [5.52, 10.88, DIE[2] - 5.82, 10.88 + 2.72 * int((Y0 + ROWS * TH - 10.88) / 2.72)]
# snap the y edges to the row grid (rows start at 10.88 um, 2.72 um high): a row that sticks 0.16 um into an
# obstruction is kept by the floorplan but then fails the placed-in-rows check
import math
R0, RH = 10.88, 2.72
for o in obs:
    o[1] = max(0, round(R0 + RH * math.floor((o[1] - R0) / RH + 1e-6), 2))
    o[3] = min(DIE[3], round(R0 + RH * math.ceil((o[3] - R0) / RH - 1e-6), 2))
sram["u_ram.u_sram0"] = {"location": [5200, 300], "orientation": "N"}
sram["u_ram.u_sram1"] = {"location": [6300, 300], "orientation": "N"}
cfg = {
    "DESIGN_NAME": "ak130_1000x",
    "VERILOG_FILES": ["dir::../../rtl/ak130_1000x.v", "dir::picorv32.v", "dir::../../rtl/ak_spi.v", "dir::../../rtl/ak_mem.v", "dir::../../rtl/ak_ram.v"],
    "VERILOG_DEFINES": ["AK_SRAM_MACRO"],
    "CLOCK_PORT": "clk", "CLOCK_PERIOD": 50,
    "FP_SIZING": "absolute", "DIE_AREA": DIE, "CORE_AREA": CORE,
    "FP_OBSTRUCTIONS": obs,
    "FP_PDN_VPITCH": 90,
    "PL_TARGET_DENSITY_PCT": 20,
    "PL_MAX_DISPLACEMENT_X": 2000, "PL_MAX_DISPLACEMENT_Y": 1000,      # clock and repair buffers must reach the row strips
    "MACROS": {
        SR: {"gds": [f"pdk_dir::libs.ref/sky130_sram_macros/gds/{SR}.gds"], "lef": [f"pdk_dir::libs.ref/sky130_sram_macros/lef/{SR}.lef"],
             "lib": {"*": [f"dir::../sramlib/{SR}_TT_1p8V_25C.lib"]}, "instances": sram, "vh": ["dir::../sram_bb.v"]},
        "ak_node": {"gds": ["dir::macro/ak_node.gds"], "lef": ["dir::macro/ak_node.lef"],
                    "lib": {"*_tt_025C_1v80": ["dir::macro/ak_node__nom_tt_025C_1v80.lib"], "*_ss_100C_1v60": ["dir::macro/ak_node__nom_ss_100C_1v60.lib"],
                            "*_ff_n40C_1v95": ["dir::macro/ak_node__nom_ff_n40C_1v95.lib"]},
                    "instances": node, "vh": ["dir::node_bb.v"]},
    },
    "PDN_MACRO_CONNECTIONS": [".*u_sram.* VPWR VGND vccd1 vssd1", ".*u_node VPWR VGND VPWR VGND"],
    "MAGIC_EXT_ABSTRACT_CELLS": ["sky130_sram_.*", "ak_node"],
    "ERROR_ON_MAGIC_DRC": False, "ERROR_ON_KLAYOUT_DRC": False, "ERROR_ON_LVS_ERROR": False, "MAGIC_DRC_USE_GDS": False,
    "PRIMARY_GDSII_STREAMOUT_TOOL": "klayout", "ERROR_ON_XOR_ERROR": False,
    "PL_RESIZER_HOLD_SLACK_MARGIN": 0.4, "GRT_RESIZER_HOLD_SLACK_MARGIN": 0.4,
    "EXTRA_EXCLUDED_CELLS": ["sky130_fd_sc_hd__clkdlybuf4s*", "sky130_fd_sc_hd__dlygate4sd*", "sky130_fd_sc_hd__dlymetal6s*"],
    "RUN_POST_GRT_DESIGN_REPAIR": True, "GRT_DESIGN_REPAIR_MAX_SLEW_PCT": 40, "GRT_DESIGN_REPAIR_MAX_CAP_PCT": 30,
    # repeaters on long wires: the first complete sign-off had 52743 slew violations at the slow corner, clock wires with
    # 1 ns edges, 12 ns of clock latency and hold slack of -5 ns after extraction (it was positive before routing)
    "CTS_CLK_MAX_WIRE_LENGTH": 1000, "DESIGN_REPAIR_MAX_WIRE_LENGTH": 1500, "GRT_DESIGN_REPAIR_MAX_WIRE_LENGTH": 1500,
    "RUN_POST_GRT_RESIZER_TIMING": True,
    # no top-level wires over the nodes: met1-met4 are already taken by the node macro and met5 carries the power
    # straps, so a wire that crossed a node north-south could only jog on met5 across VPWR/VGND (run 48255491473: 37
    # route DRC, most of them shorts to the straps over node 7 next to the clock root)
    "ROUTING_OBSTRUCTIONS": [["met5", v["location"][0], v["location"][1], v["location"][0] + NW, v["location"][1] + NH] for v in node.values()],
    "GRT_ALLOW_CONGESTION": True, "GRT_OVERFLOW_ITERS": 15,
    # a diode at every sink of a long net before routing: the violations (about 9000) sit on standard-cell pins at the
    # end of long top-level wires, and the repair that adds diodes after routing crashes in its incremental reroute
    "RUN_HEURISTIC_DIODE_INSERTION": True, "HEURISTIC_ANTENNA_THRESHOLD": 150,
    # detailed routing reached 27 violations after ~5 h and 44 passes, then hit the 6 h job limit (run 48141202014):
    # stop after 40 passes, the rest shows up as route DRC
    **({"DRT_OPT_ITERS": 40} if VAR else {}),
    "GRT_ANTENNA_REPAIR_ITERS": 10, "GRT_ANTENNA_REPAIR_MARGIN": 20, "DRT_ANTENNA_REPAIR_ITERS": 0 if VAR else 5, "DRT_ANTENNA_REPAIR_MARGIN": 20,
}
json.dump(cfg, open(os.path.join(OUT, "config.json"), "w"), indent=1)
# black-box header of the node macro (lint and synthesis)
src = open(os.path.join(HERE, "..", "..", "rtl", "ak_node.v")).read()
ports = re.search(r"module ak_node \((.*?)\);", src, re.S).group(1)
open(os.path.join(OUT, "node_bb.v"), "w").write("// generated by gen_config.py from rtl/ak_node.v\n(* blackbox *)\nmodule ak_node (\n`ifdef USE_POWER_PINS\n    inout VPWR,\n    inout VGND,\n`endif"
                                                  + ports.rstrip() + "\n);\nendmodule\n")
area = lambda r: (r[2] - r[0]) * (r[3] - r[1])
free = DIE[2] * DIE[3] - sum(area(o) for o in obs) - len(sram) * SW * SH - len(node) * NW * NH
bad = [o for o in obs if o[2] <= o[0] or o[3] <= o[1]]
print("die", DIE, "mm2 %.1f" % (DIE[2] * DIE[3] * 1e-6), "srams", len(sram), "nodes", len(node), "obstructions", len(obs), "bad", bad, "row area mm2 %.1f" % (free * 1e-6))
