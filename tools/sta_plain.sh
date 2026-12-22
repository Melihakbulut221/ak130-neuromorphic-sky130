#!/bin/sh
# tools/sta_plain.sh <run id> [corner] [state n]: sign-off STA of a split m1000xt run with plain OpenSTA (no LibreLane
# step env): the last gate-level netlist and the RCX SPEF from the state artifact, the corner's std-cell liberty, the
# tile macro liberty and the chip SDC.  Prints a timestamp per stage (a run's flow4 sat 6 h in STA without a log),
# then the worst setup/hold paths and the max slew/cap violators.  Runs in the shell workflow.
set -e
RUN=$1; CORNER=${2:-nom_ss_100C_1v60}; N=${3:-3}; CHIP=m1000xt; TOP=ak130_1000x
gh run download "$RUN" -n "state$N-$CHIP" -D /tmp/st
T=/tmp/st/state$N-$CHIP.tar
NL=$(tar tf $T | grep -E "/[0-9]+-[^/]*/$TOP\.nl\.v$" | awk '{d=$0; sub(/\/[^\/]*$/,"",d); sub(/.*\//,"",d); sub(/-.*/,"",d); print d+0, $0}' | sort -n | tail -1 | cut -d" " -f2)
SPEF=$(tar tf $T | grep -E "/[0-9]+-openroad-rcx/nom/$TOP\.nom\.spef$" | head -1)
echo "netlist: $NL"; echo "spef: $SPEF"; [ -n "$SPEF" ] || { echo "no RCX SPEF in state$N"; exit 1; }
RES=$(tar tf $T | grep -E "/[0-9]+-openroad-rcx/config\.json$" | head -1)
mkdir -p /tmp/sta && tar xf $T -C /tmp/sta "$NL" "$SPEF" $RES; rm -f $T
# base.sdc reads its constraints from env: take them from the RCX step's resolved config (sky130 defaults otherwise)
python3 - /tmp/sta/$RES > /tmp/sta/env.tcl <<'PY'
import json, sys
d = {"CLOCK_PORT": "clk", "CLOCK_PERIOD": 50, "IO_DELAY_CONSTRAINT": 20, "MAX_FANOUT_CONSTRAINT": 10,
     "MAX_TRANSITION_CONSTRAINT": 1.5, "SYNTH_DRIVING_CELL": "sky130_fd_sc_hd__inv_2/Y", "OUTPUT_CAP_LOAD": 33.442,
     "CLOCK_UNCERTAINTY_CONSTRAINT": 0.25, "CLOCK_TRANSITION_CONSTRAINT": 0.15, "TIME_DERATING_CONSTRAINT": 5}
try:
    c = json.load(open(sys.argv[1])); d.update({k: c[k] for k in list(d) + ["MAX_CAPACITANCE_CONSTRAINT", "SYNTH_CLK_DRIVING_CELL"] if c.get(k) is not None})
    print("puts {env from resolved config}")
except Exception as e:
    print("puts {env: sky130 defaults (%s)}" % type(e).__name__)
import os
if os.environ.get("PERIOD"): d["CLOCK_PERIOD"] = float(os.environ["PERIOD"]); print("puts {CLOCK_PERIOD override %s}" % d["CLOCK_PERIOD"])
for k, v in d.items():
    print("set ::env(%s) {%s}" % (k, v[0] if isinstance(v, list) else v))
PY
sh flow/prepare_sram.sh > /dev/null 2>&1 || true
LIB=$(ls ~/pdk/ciel/sky130/versions/*/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__${CORNER#nom_}.lib | head -1)
MLIB=results/tile/macro/ak_tile__$CORNER.lib
ls -la $LIB $MLIB /tmp/sta/$NL /tmp/sta/$SPEF | sed 's/  */ /g'
cat > /tmp/sta/p.tcl <<TCL
proc ts {m} { puts "[clock format [clock seconds] -format %H:%M:%S] \$m"; flush stdout }
ts "reading liberty"
read_liberty /pdk/${LIB#$HOME/pdk/}
read_liberty /work/$MLIB
foreach l [glob -nocomplain /work/flow/sramlib/*.lib] { read_liberty \$l }
ts "reading netlist"
read_verilog /sta/$NL
link_design $TOP
ts "reading sdc"
source /sta/env.tcl
set ::env(SCRIPTS_DIR) [exec python3 -c "import librelane,os;print(os.path.join(os.path.dirname(librelane.__file__),'scripts'))"]
read_sdc /work/flow/$CHIP/$TOP.sdc
set_propagated_clock [all_clocks]
ts "reading spef"
read_spef /sta/$SPEF
ts "spef read"
report_worst_slack -max -digits 2
ts "setup done"
report_worst_slack -min -digits 2
ts "hold done"
report_tns -digits 1
puts "### worst setup paths"
report_checks -path_delay max -group_path_count ${SETUP_COUNT:-5} -endpoint_path_count 1 -unique_paths_to_endpoint -fields {slew cap fanout} -digits 2
puts "### worst hold paths"
report_checks -path_delay min -group_path_count 5 -fields {slew cap fanout} -digits 2
ts "paths done"
puts "### setup ends"
report_checks -path_delay max -group_path_count ${SETUP_COUNT:-5} -format end -digits 2
puts "### hold ends"
report_checks -path_delay min -group_path_count ${HOLD_COUNT:-40} -format end -digits 2
puts "### max slew"
report_check_types -max_slew -violators -digits 3
puts "### max cap"
report_check_types -max_capacitance -violators -digits 3
ts "all done"
TCL
docker run --rm -v "$PWD:/work" -v "$HOME/pdk:/pdk" -v /tmp/sta:/sta -w /sta ghcr.io/librelane/librelane:3.0.17 \
  sh -c "sta -no_splash -exit p.tcl" > /tmp/sta/p.log 2>&1 || { echo "STA FAILED"; }
awk '/### worst setup/{exit} {print}' /tmp/sta/p.log | grep -v "^Warning: .*line [0-9]*, " | cut -c1-170 | tail -40
echo "### setup endpoints (worst 5)"; awk '/### worst setup/,/### worst hold/' /tmp/sta/p.log | grep -E "^Startpoint|^Endpoint|slack \(" | head -15
echo "### hold endpoints (worst 5)"; awk '/### worst hold/,/paths done/' /tmp/sta/p.log | grep -E "^Startpoint|^Endpoint|slack \(" | head -15
awk '/### worst setup/,/### worst hold/' /tmp/sta/p.log | cut -c1-150 | head -${SETUP_LINES:-140}
awk '/### worst hold/,/paths done/' /tmp/sta/p.log | cut -c1-150 | head -${HOLD_LINES:-260}
echo "### slew violators: $(awk '/### max slew/,/### max cap/' /tmp/sta/p.log | grep -c VIOLATED)"
echo "### cap violators: $(awk '/### max cap/,0' /tmp/sta/p.log | grep -c VIOLATED)"
awk '/### max slew/,/### max cap/' /tmp/sta/p.log | head -25
echo "### hold ends"; awk '/### hold ends/,/### max slew/' /tmp/sta/p.log | head -50
echo "### setup ends (not tile pins)"; awk '/### setup ends/,/### hold ends/' /tmp/sta/p.log | grep -v "u_tile" | head -40
grep "all done\|STA FAILED" /tmp/sta/p.log || tail -20 /tmp/sta/p.log
