"""Sign-off metrics of the split m1000xt flow in one json (CI's metrics_all.json stays empty because the flow runs in
five jobs). Reads the metric table that the flow4 job prints and the flow5 LVS result.
    python3 tools/signoff_json.py <run-id> <flow4-job-log> <lvs: match|mismatch>  >  results/m1000xt/signoff.json"""
import json
import re
import sys

run, log, lvs = sys.argv[1], sys.argv[2], sys.argv[3]
m = {}
for line in open(log, errors="replace"):
    r = re.match(r"^((?:timing|antenna|route|design)__\S+)\s+(-?[0-9.eE+-]+)\s*$", line)
    if r:
        v = float(r.group(2))
        m[r.group(1)] = int(v) if v.is_integer() and "ws" not in r.group(1) else v
m["design__lvs_error__count"] = 0 if lvs == "match" else 1
m["lvs"] = "cell-level KLayout LVS (tile and SRAM macros as black boxes): " + ("netlists match" if lvs == "match" else "mismatch")
m["run"] = int(run)
m["clock_mhz"] = 16.0
m["die_mm"] = [14.7, 10.9]
print(json.dumps(m, indent=1, sort_keys=True))
