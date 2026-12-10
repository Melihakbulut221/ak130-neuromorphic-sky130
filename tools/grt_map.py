"""Map an OpenROAD global-routing congestion report: tools/grt_map.py <congestion.rpt> <config.json>.
Prints the overflow per layer, per region (over a macro, the channels between tiles, the rest) and an ASCII map,
and the nets that appear most often in the congested gcells."""
import collections, json, re, sys
rpt, cfg = sys.argv[1], json.load(open(sys.argv[2]))
txt = open(rpt).read()
blocks = re.split(r"violation type:", txt)[1:]
boxes = []
nets = collections.Counter()
for b in blocks:
    m = re.search(r"bbox = \(([-\d.]+), ([-\d.]+)\) - \(([-\d.]+), ([-\d.]+)\) on Layer (\S+)", b)
    o = re.search(r"overflow:\s*(-?\d+)", b)
    if not m:
        continue
    x0, y0, x1, y1 = map(float, m.groups()[:4])
    ov = int(o.group(1)) if o else 1
    boxes.append((x0, y0, x1, y1, m.group(5), ov, b.split("\n")[0].strip()))
    s = re.search(r"srcs:(.*)", b)
    if s:
        for n in s.group(1).split():
            nets[n.replace("net:", "")] += 1
print("congested gcells", len(boxes), "total overflow", sum(b[5] for b in boxes))
lay = collections.Counter()
for b in boxes:
    lay[(b[4], b[6])] += b[5]
for k, v in sorted(lay.items()):
    print("  %-6s %-24s %d" % (k[0], k[1], v))
die = cfg.get("DIE_AREA", [0, 0, 13200, 10300])
mac = []
for name, m in cfg.get("MACROS", {}).items():
    for inst, p in m.get("instances", {}).items():
        loc = p["location"]
        w, h = (2400, 2150) if "tile" in name else (480, 400) if "sram" in name else (100, 100)
        mac.append((loc[0], loc[1], loc[0] + w, loc[1] + h, name))
reg = collections.Counter()
for b in boxes:
    cx, cy = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
    r = "bottom strip" if cy < 1000 else "tile array channels"
    for m in mac:
        if m[0] <= cx <= m[2] and m[1] <= cy <= m[3]:
            r = "over " + ("tile" if "tile" in m[4] else m[4]); break
    reg[r] += b[5]
print("by region:", dict(reg))
G = 400
nx, ny = int(die[2] // G) + 1, int(die[3] // G) + 1
grid = [[0] * nx for _ in range(ny)]
for b in boxes:
    cx, cy = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
    grid[int(cy // G)][int(cx // G)] += b[5]
mx = max(max(r) for r in grid) or 1
ch = " .:-=+*#%@"
print("map (%d um cells, top = north, max %d):" % (G, mx))
for y in range(ny - 1, -1, -1):
    print("  |" + "".join(ch[min(9, (grid[y][x] * 9 + mx - 1) // mx)] for x in range(nx)) + "|")
print("nets in most congested gcells:")
for n, c in nets.most_common(40):
    print("  %6d %s" % (c, n))
