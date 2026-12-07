"""Pack what a second job needs to continue a LibreLane run: flow/pack_state.py <run dir> <tar file>.
Keeps every small file (logs, reports, state and config json) and the design views that the newest state_out.json
names; the views of older steps are dropped."""
import glob, json, os, subprocess, sys
run, out = sys.argv[1], sys.argv[2]
root = os.path.abspath(os.path.join(run, "..", "..", "..", ".."))        # the repository (mounted as /work in the container)
states = sorted(glob.glob(os.path.join(run, "[0-9]*", "state_out.json")), key=lambda p: int(os.path.basename(os.path.dirname(p)).split("-")[0]))
keep = set()
def walk(v):
    if isinstance(v, dict):
        for x in v.values(): walk(x)
    elif isinstance(v, list):
        for x in v: walk(x)
    elif isinstance(v, str) and "/runs/" in v:
        p = v.replace("/work/", root + "/", 1) if v.startswith("/work/") else v
        if os.path.isfile(p): keep.add(os.path.abspath(p))
if states:
    walk(json.load(open(states[-1])))
    print("newest state:", states[-1], "views:", len(keep))
files = []
for d, _, fs in os.walk(run):
    for f in fs:
        p = os.path.abspath(os.path.join(d, f))
        if p in keep or os.path.getsize(p) < 3e6:
            files.append(os.path.relpath(p, root))
print("files:", len(files), "size GB: %.2f" % (sum(os.path.getsize(os.path.join(root, f)) for f in files) / 1e9))
lst = out + ".list"
open(lst, "w").write("\n".join(files) + "\n")
subprocess.run(["tar", "-C", root, "-I", "zstd -3 -T0", "-cf", out, "-T", lst], check=True)
print("tar GB: %.2f" % (os.path.getsize(out) / 1e9))
