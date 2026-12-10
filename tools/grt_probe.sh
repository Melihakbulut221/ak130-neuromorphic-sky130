#!/bin/sh
# tools/grt_probe.sh <run id> <chip> [iters]: rerun global routing of a split run's first job with few overflow
# iterations and congestion allowed, then map where the overflow is (tools/grt_map.py). Runs in the shell workflow.
set -e
RUN=$1; CHIP=$2; IT=${3:-3}
gh run download "$RUN" -n "state-$CHIP" -D /tmp/st
tar -I zstd -xf /tmp/st/state-$CHIP.tar
python3 flow/pack_state.py --touch flow/$CHIP/runs/ci
( sh flow/prepare_sram.sh; cd flow/$CHIP && [ -x prepare.sh ] && ./prepare.sh ) > /tmp/prep.log 2>&1 || { tail -20 /tmp/prep.log; exit 1; }
python3 - "$CHIP" "$IT" <<'EOF'
import json, sys
p = "flow/%s/config.json" % sys.argv[1]
c = json.load(open(p)); c["GRT_OVERFLOW_ITERS"] = int(sys.argv[2]); c["GRT_ALLOW_CONGESTION"] = True
json.dump(c, open(p, "w"), indent=1)
EOF
docker run --rm -v "$PWD:/work" -v "$HOME/pdk:/pdk" -w /work/flow/$CHIP ghcr.io/librelane/librelane:3.0.17 \
  librelane --pdk-root /pdk --pdk sky130A --run-tag ci --from OpenROAD.GlobalRouting --to OpenROAD.GlobalRouting \
  $(cat flow/$CHIP/args 2>/dev/null) config.json > /tmp/flow.log 2>&1 || { echo "FLOW FAILED"; grep -vE "Skipping|Gating|will be skipped" /tmp/flow.log | tail -40; }
sudo chown -R $USER flow
D=$(ls -td flow/$CHIP/runs/ci/*-openroad-globalrouting* | head -1)
ls $D
grep -E "GRT-0096" -A 12 $D/*.log || tail -30 /tmp/flow.log
R=$(ls $D/*congestion* 2>/dev/null | head -1)
[ -n "$R" ] && python3 tools/grt_map.py "$R" flow/$CHIP/config.json || echo "no congestion report"
[ -f $D/after_grt.guide ] && python3 tools/guide_map.py $D/after_grt.guide flow/$CHIP/config.json
