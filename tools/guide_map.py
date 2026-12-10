"""Where global routing wants wires: tools/guide_map.py <after_grt.guide> <config.json>.
Counts, per gcell and layer, the nets whose route guide covers it, compares that with the tracks the gcell has
(ignoring blockages) and prints maps of the hot gcells, the share of each region and the nets in the hot gcells."""
import collections, json, re, sys
PITCH = {"met1": 0.34, "met2": 0.46, "met3": 0.68, "met4": 0.92, "met5": 3.4}
HORIZ = {"met1": True, "met2": False, "met3": True, "met4": False, "met5": True}
cfg = json.load(open(sys.argv[2]))
die = cfg["DIE_AREA"]
use = collections.defaultdict(collections.Counter)      # layer -> (gx, gy) -> nets
netcells = collections.defaultdict(list)
g = None
net = None
rects = []
for line in open(sys.argv[1]):
    t = line.split()
    if not t:
        continue
    if len(t) == 1 and t[0] not in "()":
        net = t[0]
    elif len(t) == 5:
        x0, y0, x1, y1 = (int(v) / 1000 for v in t[:4])
        rects.append((net, x0, y0, x1, y1, t[4]))
# gcell size: the smallest guide edge
g = min(min(r[3] - r[1], r[4] - r[2]) for r in rects if r[3] > r[1] and r[4] > r[2])
print("guides", len(rects), "nets", len({r[0] for r in rects}), "gcell %.2f um" % g)
for net, x0, y0, x1, y1, l in rects:
    if l not in PITCH:
        continue
    for gx in range(int(x0 // g), int((x1 - 1e-6) // g) + 1):
        for gy in range(int(y0 // g), int((y1 - 1e-6) // g) + 1):
            use[l][(gx, gy)] += 1
            netcells[net].append((l, gx, gy))
cap = {l: g / p for l, p in PITCH.items()}
tiles = [(p["location"][0], p["location"][1]) for n, m in cfg["MACROS"].items() if "tile" in n for p in m["instances"].values()]
def region(x, y):
    if y < 1000:
        return "bottom strip"
    for tx, ty in tiles:
        if tx <= x <= tx + 2400 and ty <= y <= ty + 2150:
            return "over a tile"
    for tx, ty in tiles:
        if ty <= y <= ty + 2150 and (tx - 220 <= x < tx or tx + 2400 < x <= tx + 2620):
            return "vertical channel"
    return "horizontal channel / corner"
hot = {}
for l in PITCH:
    h = {c: n / cap[l] for c, n in use[l].items() if n > 0.6 * cap[l]}
    hot[l] = h
    reg = collections.Counter(region((c[0] + .5) * g, (c[1] + .5) * g) for c in h)
    mx = max(use[l].values()) if use[l] else 0
    print("%s cap %.0f/gcell, max nets %d, gcells over 60%%: %d %s" % (l, cap[l], mx, len(h), dict(reg)))
G = 400
nx, ny = int(die[2] // G) + 1, int(die[3] // G) + 1
for l in ("met1", "met2", "met3", "met4"):
    grid = [[0.0] * nx for _ in range(ny)]
    for (gx, gy), n in use[l].items():
        x, y = int(gx * g // G), int(gy * g // G)
        grid[y][x] = max(grid[y][x], n / cap[l])
    ch = " .:-=+*#%@"
    print("%s peak use per %d um cell (top = north; ' '<10%%, '@'>=90%%):" % (l, G))
    for y in range(ny - 1, -1, -1):
        print("  |" + "".join(ch[min(9, int(grid[y][x] * 10))] for x in range(nx)) + "|")
cnt = collections.Counter()
for net, cells in netcells.items():
    if any((c[1], c[2]) in hot[c[0]] for c in cells):
        cnt[re.sub(r"\d+", "#", net)] += 1
print("net name patterns in hot gcells:")
for n, c in cnt.most_common(40):
    print("  %6d %s" % (c, n))
