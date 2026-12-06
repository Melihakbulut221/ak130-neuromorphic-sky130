#!/bin/bash
# tools/try_chip.sh <chip> [librelane args]: run a flow (or part of it) and print a compact log
chip=$1; shift
flow/prepare_sram.sh > /dev/null
if [ -x flow/$chip/prepare.sh ]; then flow/$chip/prepare.sh; fi
docker run --rm -v "$PWD:/work" -v "$HOME/pdk:/pdk" -w /work/flow/$chip ghcr.io/librelane/librelane:3.0.17 \
  librelane --pdk-root /pdk --pdk sky130A --run-tag try "$@" config.json > flow.log 2>&1 || echo "FLOW FAILED"
grep -v "^\s*$" flow.log | grep -v "Error while reading cell" | grep -n "ERROR\|Error\|error\|INFO\] \(N\|S\|W\|E\) row\|ring pins\|pad ring done\|Stage\|WARNING" | cut -c1-260 | tail -${LINES_OUT:-90}
echo ----; grep -v "^\s*$" flow.log | tail -${TAIL_OUT:-40} | cut -c1-260
