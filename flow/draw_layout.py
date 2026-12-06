"""Block-coloured layout picture (SVG) from the final DEF + netlist of a LibreLane run.
usage: draw_layout.py <run_dir> <design> <pdk sky130A dir> <out.svg>
Cells are assigned to a block by the hierarchical names of the nets they
touch (the netlist is flat); cells with only anonymous nets inherit the
block of their neighbours."""
import re, sys, glob, os, collections

run, design, pdk, out = sys.argv[1:5]

RULES = [(r'u_cpu\.', 'RISC-V CPU'), (r'g_learn', 'Learning'), (r'u_spi\.', 'SPI port'),
         (r'u_mesh\.', 'Event mesh'),
         (r'g_npu\[0\]', 'Processor 0'), (r'g_npu\[1\]', 'Processor 1'),
         (r'g_npu\[2\]', 'Processor 2'), (r'g_npu\[3\]', 'Processor 3'),
         (r'u_core\.u_acc', 'Accumulator'), (r'u_core\.u_scan', 'Scan'), (r'u_core\.', 'Sequencer')]
COL = {'RISC-V CPU': '#d62728', 'Learning': '#e377c2', 'SPI port': '#8c564b', 'Event mesh': '#17becf',
       'Processor 0': '#1f77b4', 'Processor 1': '#2ca02c', 'Processor 2': '#ff7f0e', 'Processor 3': '#9467bd',
       'Accumulator': '#1f77b4', 'Scan': '#2ca02c', 'Sequencer': '#ff7f0e',
       'Signal pad': '#4a6fa5', 'Power pad': '#b5651d', 'Ring corner / filler': '#c9ced6',
       'Registers / glue': '#7f7f7f', 'Clock tree / buffers': '#bcbd22', 'SRAM macro': '#f2e6c8'}


CHIP = design.endswith('_chip')


def block_of(name):
    if CHIP and name.startswith('u_core.'):
        name = name[7:]
    for rx, b in RULES:
        if re.search(rx, name):
            return b
    return None


# ---- cell sizes
size = {}
for lef in glob.glob(pdk + '/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef') + glob.glob(pdk + '/libs.ref/sky130_sram_macros/lef/*.lef') + glob.glob(pdk + '/libs.ref/sky130_fd_io/lef/sky130_ef_io.lef'):
    cur = None
    for line in open(lef, errors='replace'):
        t = line.split()
        if len(t) >= 2 and t[0] == 'MACRO':
            cur = t[1]
        elif cur and len(t) >= 4 and t[0] == 'SIZE':
            size[cur] = (float(t[1]), float(t[3])); cur = None

# ---- netlist: instance -> nets
nl = open(os.path.join(run, 'final', 'nl', design + '.nl.v'), errors='replace').read()
inst_nets, net_insts = {}, collections.defaultdict(list)
for m in re.finditer(r'\n\s*(sky130_\w+)\s+(\S+)\s*\((.*?)\);', nl, re.S):
    name = m.group(2).lstrip('\\')
    nets = [n.strip().lstrip('\\').strip() for n in re.findall(r'\.\w+\(([^()]*)\)', m.group(3))]
    inst_nets[name] = nets
    for n in nets:
        net_insts[n].append(name)

blk = {}
for i, nets in inst_nets.items():
    b = block_of(i)
    if b is None:
        votes = collections.Counter(x for x in (block_of(n) for n in nets) if x)
        b = votes.most_common(1)[0][0] if votes else None
    if b is None and re.search(r'clkbuf|clknet|delaybuf|hold|rebuffer|split|fanout|input|output|wire|max_cap|max_slew', i):
        b = 'Clock tree / buffers'
    blk[i] = b
for _ in range(6):                                   # spread to anonymous cells
    changed = 0
    for i, nets in inst_nets.items():
        if blk[i] is None:
            votes = collections.Counter()
            for n in nets:
                if len(net_insts[n]) < 40:
                    votes.update(blk[j] for j in net_insts[n] if blk.get(j))
            if votes:
                blk[i] = votes.most_common(1)[0][0]; changed += 1
    if not changed:
        break

# ---- placement
deff = open(os.path.join(run, 'final', 'def', design + '.def'), errors='replace').read()
dbu = float(re.search(r'UNITS DISTANCE MICRONS (\d+)', deff).group(1))
die = [float(v) / dbu for v in re.search(r'DIEAREA \( (\S+) (\S+) \) \( (\S+) (\S+) \)', deff).groups()]
W, H = die[2], die[3]
comp = deff[deff.index('COMPONENTS'):deff.index('END COMPONENTS')]
S = 1000.0 / max(W, H)
svg = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" font-family="Helvetica,Arial,sans-serif">' % (W * S + 330, max(H * S + 20, 330)),
       '<rect x="0" y="0" width="%.1f" height="%.1f" fill="#fbfbfb" stroke="#333"/>' % (W * S, H * S)]
area = collections.Counter(); count = collections.Counter()
rects = collections.defaultdict(list)                 # block -> (y, x, w, h) in picture units
macros = []
for m in re.finditer(r'-\s+(\S+)\s+(\S+)[^;]*?\+\s+(?:PLACED|FIXED)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s+(\S+)', comp):
    name, cell, x, y, ori = m.group(1).replace('\\', ''), m.group(2), float(m.group(3)) / dbu, float(m.group(4)) / dbu, m.group(5)
    if cell not in size or re.search(r'fill|decap|tapvpwr|tap_|diode', cell):
        continue
    w, h = size[cell]
    if ori in ('E', 'W', 'FE', 'FW'):
        w, h = h, w
    if cell.startswith('sky130_ef_io'):
        b = 'Signal pad' if 'gpiov2' in cell else ('Power pad' if cell.endswith('_pad') and 'corner' not in cell else 'Ring corner / filler')
        macros.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s" stroke="%s"/>' % (x * S, (H - y - h) * S, w * S, h * S, COL[b], '#333' if b != 'Ring corner / filler' else 'none'))
        if b != 'Ring corner / filler':
            lab = name.replace('u_pad_', '').replace('u_pwr_', '').rstrip('01')
            macros.append('<text x="%.1f" y="%.1f" font-size="13" text-anchor="middle" fill="#fff">%s</text>' % ((x + w / 2) * S, (H - y - h / 2) * S + 4, lab))
    elif cell.startswith('sky130_sram'):
        b = 'SRAM macro'
        label = 'CPU RAM' if 'u_ram' in name else ('weights' if 'wmem' in name else 'potentials')
        pm = re.search(r'g_npu\[(\d)\]', name)
        label += (' P%s' % pm.group(1)) if pm else ''
        macros.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s" stroke="#8a7a50"/>' % (x * S, (H - y - h) * S, w * S, h * S, COL[b]))
        macros.append('<text x="%.1f" y="%.1f" font-size="15" text-anchor="middle" fill="#5a4a20">SRAM %s</text>' % ((x + w / 2) * S, (H - y - h / 2) * S, label))
    else:
        b = blk.get(name) or 'Registers / glue'
        rects[b].append((round((H - y - h) * S, 1), round(x * S, 1), round(max(w * S, 0.6), 1), round(h * S, 1)))
    area[b] += w * h; count[b] += 1
svg += macros
# one path per block; neighbouring cells of a row are merged into one rectangle
for b, rs in rects.items():
    rs.sort()
    d, cur = [], None
    for (y, x, w, h) in rs:
        if cur and cur[0] == y and cur[3] == h and x - (cur[1] + cur[2]) < 0.35:
            cur[2] = round(x + w - cur[1], 1)
        else:
            if cur:
                d.append('M%g %gh%gv%gh-%gz' % (cur[1], cur[0], cur[2], cur[3], cur[2]))
            cur = [y, x, w, h]
    if cur:
        d.append('M%g %gh%gv%gh-%gz' % (cur[1], cur[0], cur[2], cur[3], cur[2]))
    svg.append('<path fill="%s" data-block="%s" d="%s"/>' % (COL[b], b, ''.join(d)))
svg.append('<g class="legend">')
ly = 20
svg.append('<text x="%.0f" y="%d" font-size="16" font-weight="bold">%s  %.2f x %.2f mm</text>' % (W * S + 12, ly, design, W / 1000, H / 1000))
for b, a in sorted(area.items(), key=lambda kv: -kv[1]):
    ly += 26
    svg.append('<rect x="%.0f" y="%d" width="16" height="16" fill="%s" stroke="#555"/>' % (W * S + 12, ly - 13, COL[b]))
    svg.append('<text x="%.0f" y="%d" font-size="13">%s: %d cells, %.3f mm2</text>' % (W * S + 34, ly, b, count[b], a / 1e6))
svg.append('</g>')
svg.append('</svg>')
open(out, 'w').write('\n'.join(svg))
import json
json.dump({'die_um': [W, H], 'blocks': {b: {'cells': count[b], 'area_um2': round(area[b], 1), 'color': COL[b]} for b in area}}, open(out.replace('.svg', '_blocks.json'), 'w'), indent=1)
print('layout picture:', out, dict(count))
