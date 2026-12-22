"""Writes flow/m1000xt/config.json and tile_bb.v: AK130-1000X built from 20 hardened tiles (ak_tile: a node with its
eight SRAMs, flow/tile) in a 5 x 4 grid above a strip for the CPU, its memory and the event router.

The earlier top level (flow/m1000x, m1000xb) placed the 20 node macros and 160 SRAMs side by side and routed every
SRAM bus at the top: global routing overflowed by 50-65 thousand on every run, detours left ~7700 antenna violations
and detailed routing alone took 4.5 h.  Here the SRAM buses stay inside the tiles; the top level only carries the
shared register/memory bus, the event mesh, the clock and the CPU.

Standard-cell rows sit in the channels between the tiles (rows under the tiles are cut by the floorplan) and in a
block for the CPU; the rest of the bottom strip is kept free of rows (filler insertion ran out of memory with rows
over a whole 130 mm2 die)."""
import json, math, os, re
HERE = os.path.dirname(os.path.abspath(__file__))
COLS, ROWS = 5, 4
TW, TH = 2900, 2450                   # tile pitch
NW, NH = 2400, 2150                   # tile size (flow/tile DIE_AREA)
GX, GY = (TW - NW) // 2, (TH - NH) // 2   # tile offset in its cell: channels of 500 um (x) and 300 um (y)
X0, Y0 = 100, 1000
DIE = [0, 0, X0 * 2 + COLS * TW, Y0 + ROWS * TH + 100]
SR = "sky130_sram_2kbyte_1rw1r_32x512_8"

tile = {}
for k in range(COLS * ROWS):
    x, y = X0 + TW * (k % COLS) + GX, Y0 + TH * (k // COLS) + GY
    tile[f"g_node[{k}].u_tile"] = {"location": [x, y], "orientation": "N"}

CX0, CX1, BAND = 3900, 10800, 120     # CPU block in the bottom strip; a row band under the tile array
obs = [[0, 0, CX0, Y0 - BAND], [CX1, 0, DIE[2], Y0 - BAND]]
CORE = [5.52, 10.88, DIE[2] - 5.82, 10.88 + 2.72 * int((Y0 + ROWS * TH - 10.88) / 2.72)]
R0, RH = 10.88, 2.72                  # snap the obstruction edges to the row grid
for o in obs:
    o[1] = max(0, round(R0 + RH * math.floor((o[1] - R0) / RH + 1e-6), 2))
    o[3] = min(DIE[3], round(R0 + RH * math.ceil((o[3] - R0) / RH - 1e-6), 2))
sram = {"u_ram.u_sram0": {"location": [6200, 300], "orientation": "N"},
        "u_ram.u_sram1": {"location": [7700, 300], "orientation": "N"}}

cfg = {
    "DESIGN_NAME": "ak130_1000x",
    "VERILOG_FILES": ["dir::../../rtl/ak130_1000x.v", "dir::picorv32.v", "dir::../../rtl/ak_spi.v", "dir::../../rtl/ak_mem.v", "dir::../../rtl/ak_ram.v"],
    "VERILOG_DEFINES": ["AK_SRAM_MACRO"],
    # 62.5 ns (16 MHz): at 50 ns the RCX sign-off of run 50610238546 failed setup by 7.9 ns at the slow corner on the
    # node register write bus (hub -> farthest tile, ~15 mm of repeaters plus the tile's 8 ns internal setup), and the
    # event-port input hold by 2.1 ns (input delay 20 % of the period vs a 19 ns clock tree); at 60 ns plain OpenSTA on
    # the same layout gave setup +2.1 ns, input hold -0.1 ns (tools/sta_plain.sh)
    "CLOCK_PORT": "clk", "CLOCK_PERIOD": 62.5,
    # base.sdc plus a false path on the synchronized inputs and the two-cycle node register read (see the file)
    "PNR_SDC_FILE": "dir::ak130_1000x.sdc", "SIGNOFF_SDC_FILE": "dir::ak130_1000x.sdc",
    "FP_SIZING": "absolute", "DIE_AREA": DIE, "CORE_AREA": CORE,
    "FP_OBSTRUCTIONS": obs,
    "FP_PDN_VPITCH": 90,
    "PL_TARGET_DENSITY_PCT": 20,
    "PL_MAX_DISPLACEMENT_X": 2000, "PL_MAX_DISPLACEMENT_Y": 1000,
    "MACROS": {
        SR: {"gds": [f"pdk_dir::libs.ref/sky130_sram_macros/gds/{SR}.gds"], "lef": [f"pdk_dir::libs.ref/sky130_sram_macros/lef/{SR}.lef"],
             "lib": {"*": [f"dir::../sramlib/{SR}_TT_1p8V_25C.lib"]}, "instances": sram, "vh": ["dir::../sram_bb.v"]},
        "ak_tile": {"gds": ["dir::macro/ak_tile.gds"], "lef": ["dir::macro/ak_tile.lef"],
                    "lib": {"*_tt_025C_1v80": ["dir::macro/ak_tile__nom_tt_025C_1v80.lib"], "*_ss_100C_1v60": ["dir::macro/ak_tile__nom_ss_100C_1v60.lib"],
                            "*_ff_n40C_1v95": ["dir::macro/ak_tile__nom_ff_n40C_1v95.lib"]},
                    "instances": tile, "vh": ["dir::tile_bb.v"]},
    },
    "PDN_MACRO_CONNECTIONS": [".*u_sram.* VPWR VGND vccd1 vssd1", ".*u_tile VPWR VGND VPWR VGND"],
    "MAGIC_EXT_ABSTRACT_CELLS": ["sky130_sram_.*", "ak_tile"],
    "ERROR_ON_MAGIC_DRC": False, "ERROR_ON_KLAYOUT_DRC": False, "ERROR_ON_LVS_ERROR": False, "MAGIC_DRC_USE_GDS": False,
    "PRIMARY_GDSII_STREAMOUT_TOOL": "klayout", "ERROR_ON_XOR_ERROR": False,
    # sign-off STA on the three nominal corners only (the ones the results report): all nine corners of the 750k-cell
    # chip did not fit the 6 h job with RCX and STA (run 48547355092 timed out in STAPostPNR).  Even three corners did
    # not (run 48669379311: RCX 3 h 20, STA unfinished after 2 h), so RCX and STA now run in separate jobs (split3/4)
    "STA_CORNERS": ["nom_tt_025C_1v80", "nom_ss_100C_1v60", "nom_ff_n40C_1v95"],
    # one corner at a time: three OpenROAD processes with the 920k-instance database did not fit the 16 GB runner and
    # sign-off STA of run 50610238546 sat 6 h without finishing (plain OpenSTA on the same files takes minutes)
    "STA_THREADS": 1,
    "GRT_ALLOW_CONGESTION": True,          # 2 gcells over after 50 passes (run 48534780204); detailed routing clears that
    "PL_RESIZER_HOLD_SLACK_MARGIN": 1.0,
    # post-GRT timing repair (hold), with global-route parasitics: run 50711226284 with a 2.5 ns post-CTS margin still
    # left -0.72 ns FF / -0.64 ns TT inside the CPU after extraction (3 ns of skew between leaves of one clock tree
    # the placement estimate did not see), and the extra buffers went onto the shared bus logic.  The step runs in
    # its own job (split/split_from): it took > 6 h on the flat die (run 48067536172, setup then far off)
    # hold margin 0.4 -> 0.6 ns: run 50790573575 ended at +0.011 ns at the fast corner after extraction
    "RUN_POST_GRT_RESIZER_TIMING": True, "GRT_RESIZER_HOLD_SLACK_MARGIN": 0.6, "GRT_RESIZER_SETUP_SLACK_MARGIN": 0.0,
    # (the post-GRT margin does nothing here: OpenROAD.ResizerTimingPostGRT is off, it took > 6 h on this die.  Run
    # 50610238546 with a 1.0 ns post-CTS margin: -0.68 ns FF / -0.54 ns TT after extraction, 3 ns of clock skew between
    # neighbouring hub flops that the placement-parasitic estimate did not see)
    # (run 50431163618: hold +0.07 ns estimated after global routing, -1.03 ns FF / -1.10 ns TT after extraction;
    # run 50536429692 with a 0.8 ns margin: +0.42 ns estimated, -2.55 ns SS (event inputs) / -0.96 ns TT after it)
    "EXTRA_EXCLUDED_CELLS": ["sky130_fd_sc_hd__clkdlybuf4s*", "sky130_fd_sc_hd__dlygate4sd*", "sky130_fd_sc_hd__dlymetal6s*"],
    "RUN_POST_GRT_DESIGN_REPAIR": True, "GRT_DESIGN_REPAIR_MAX_SLEW_PCT": 40, "GRT_DESIGN_REPAIR_MAX_CAP_PCT": 30,
    # repeaters on the long wires between the tiles (without them the first sign-off had 52743 slew violations)
    "CTS_CLK_MAX_WIRE_LENGTH": 600, "DESIGN_REPAIR_MAX_WIRE_LENGTH": 500, "GRT_DESIGN_REPAIR_MAX_WIRE_LENGTH": 500,
    # (800 um, run 50536429692: 14570 slow-corner slew and 234 max-cap violations after extraction)
    # the IR-drop report of the 13 M-instance die pushed the sign-off STA job past 6 h (run 50536429692)
    "RUN_IRDROP_REPORT": False,
    # (1500 um left the wire repeaters driving 0.3-0.47 pF after extraction: run 50431163618 sign-off had 7672 max-cap
    # and 32507 slow-corner slew violations against estimates of 15 and 8673)
    # signals stay in the channels: over a tile met1-met4 are taken and met5 holds the tile's and the top's power straps.
    # The tile LEF's OBS stop 6-11 um short of its edges on met1, met2 and met4; run 48547355092 squeezed wires into
    # those slivers and left 4 met4 shorts next to the east pins, so met1/met2/met4 are blocked over the whole tile
    # too (met2 from 1 um above the south edge: the bus pins there are met2).  The tile's met3 OBS leave 10.7 um at the
    # south edge and 12 um at the north edge; run 48598040164 left 4 met3 shorts there, so met3 is blocked as well,
    # 1 um in from the east/west edges (the event pins there are met3, 0.6 um deep) and 2 um above the south edge.
    # Blocking met3 from 1 um (run 48721279230/48789962170) left the south met2 pins hard to reach: detailed routing
    # needed 30 passes instead of 3, then 702 antenna violations sent it round again.  Run 48846783802 (2 um) was no
    # better: the south strip is where the router reaches the met2 pins from met3, so it is left open (12 um, as in run
    # 48598040164); only the north strip, a plain routing lane with no pins, stays blocked.
    "ROUTING_OBSTRUCTIONS": [[l, v["location"][0] + dx, v["location"][1] + dy, v["location"][0] + NW - dx, v["location"][1] + NH]
                             for v in tile.values()
                             for l, dx, dy in (("met1", 0, 0), ("met2", 0, 1), ("met3", 1, 12), ("met4", 0, 0), ("met5", 0, 0))],
    # Antennas: every detailed-routing antenna round so far undid the routing (run 48846783802: 28 violations after the
    # first route, then 704 antenna nets -> diodes -> reroute -> 112, 113 -> 123, 16 -> 123).  Diodes now go in before
    # routing instead (heuristic insertion on nets longer than 150 um, as in the flat m1000x) and the routed design is
    # not sent round again.
    # Run 50790573575 still had 170 antenna nets after routing (side-area ratio ~416 against 400, 128 on met1, all on
    # inputs of repeaters and hold buffers): post-GRT timing repair ran after the diodes and put new buffers between
    # the diodes and the long wires.
    # Run 50877088837 moved the heuristic diodes behind that repair: 146 nets left (ratio 400-500), and hold at the
    # fast corner fell from +0.01 to -0.62 ns.  Two causes: (1) the split jobs ran flow1 --to Odb.DiodesOnPorts and
    # flow2 --from OpenROAD.RepairAntennas, so in the Classic order the heuristic insertion (between the two) never
    # ran in any earlier run; moved behind the repair it skipped every net that already had a GRT repair diode
    # (diodes.py leaves such nets alone), and (2) its diodes on clock nets came after the hold repair.
    # Run 51087449829 put them back in their Classic place (before the timing repair, GRT antenna repair after it):
    # 87 antenna nets, but 99 routing DRC errors (LVS failed on the shorts) and fast-corner hold -0.55 ns.  A diode on
    # every pin of every net over 120 um crowds the routing and moves the clock arrival times.  Both runs with the
    # heuristic diodes were worse than run 50790573575 without them, so they stay off: the GRT antenna repair alone,
    # after the post-GRT timing repair (so it sees the new buffers), with a 40 % margin (the routed ratios were up
    # to 25 % above the global-route estimate); it puts diodes only on nets it predicts to fail.
    "RUN_HEURISTIC_DIODE_INSERTION": False,
    "GRT_ANTENNA_REPAIR_ITERS": 10, "GRT_ANTENNA_REPAIR_MARGIN": 40, "DRT_ANTENNA_REPAIR_ITERS": 0, "DRT_ANTENNA_REPAIR_MARGIN": 20,
    # run 48721279230 sat on 3 met2 violations from pass ~5 to pass 45 and hit the 6 h job limit; with no antenna rounds
    # one route of up to 50 passes fits
    "DRT_OPT_ITERS": 50,
    # Classic flow with the GRT antenna repair moved behind the post-GRT timing repair (see above)
    "meta": {"flow": "Classic", "substituting_steps": {
        "OpenROAD.RepairAntennas": None, "+OpenROAD.ResizerTimingPostGRT": "OpenROAD.RepairAntennas"}},
}
json.dump(cfg, open(os.path.join(HERE, "config.json"), "w"), indent=1)
# black-box header of the tile macro (lint and synthesis)
src = open(os.path.join(HERE, "..", "..", "rtl", "ak_tile.v")).read()
ports = re.search(r"module ak_tile \((.*?)\);", src, re.S).group(1)
open(os.path.join(HERE, "tile_bb.v"), "w").write("// generated by gen_config.py from rtl/ak_tile.v\n(* blackbox *)\nmodule ak_tile (\n`ifdef USE_POWER_PINS\n    inout VPWR,\n    inout VGND,\n`endif"
                                                  + ports.rstrip() + "\n);\nendmodule\n")
area = lambda r: (r[2] - r[0]) * (r[3] - r[1])
rows = (CORE[2] - CORE[0]) * (CORE[3] - CORE[1]) - sum(area(o) for o in obs) - len(tile) * NW * NH - len(sram) * 684 * 417
print("die", DIE, "mm2 %.1f" % (DIE[2] * DIE[3] * 1e-6), "tiles", len(tile), "row area mm2 %.1f" % (rows * 1e-6))
