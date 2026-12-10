"""strip_obs.py <lef> <layer>: print the LEF without the OBS rectangles of one layer."""
import sys
lef, layer = sys.argv[1], sys.argv[2]
out, in_obs, skip, dropped = [], False, False, 0
for line in open(lef):
    w = line.split()
    if w[:1] == ["OBS"]:
        in_obs = True
    elif in_obs and w[:1] == ["END"]:
        in_obs = skip = False
    elif in_obs and w[:1] == ["LAYER"]:
        skip = w[1] == layer
        if skip:
            continue
    elif in_obs and skip:
        dropped += 1
        continue
    out.append(line)
sys.stdout.write("".join(out))
print(f"strip_obs: {dropped} {layer} obstruction lines dropped", file=sys.stderr)
