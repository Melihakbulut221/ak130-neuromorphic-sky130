#!/bin/sh
# tools/sta_probe.sh <run id> [corner] [state n]: load the sign-off STA inputs of a split run (odb + RCX spef) in OpenROAD
# and print the worst setup and hold paths with slew/cap/fanout, the max-cap/slew/fanout violators and the clock tree
# summary. Runs in the shell workflow (tools/runshell.sh).
set -e
RUN=$1; CORNER=${2:-nom_ss_100C_1v60}; N=${3:-4}; SDC=${4:-}; CHIP=m1000xt
gh run download "$RUN" -n "state$N-$CHIP" -D /tmp/st
tar xf /tmp/st/state$N-$CHIP.tar --wildcards "*57-openroad-stapostpnr/$CORNER/_env*" "*56-openroad-rcx/*" \
  $(tar tf /tmp/st/state$N-$CHIP.tar | grep -E "\.odb$|\.nl\.v$|\.sdc$" | grep -E "/5[0-9]-|final" | tr "\n" " ") || true
rm -f /tmp/st/*.tar
if ! ls flow/$CHIP/runs/ci/57-openroad-stapostpnr/$CORNER/_env* >/dev/null 2>&1; then
  # the state artifact predates sign-off STA (flow4 cancelled): take the STA step's env from the flow4 artifact
  # ENVRUN=<older run>: borrow its STA env when this run's flow4 was cancelled before writing one (same file layout)
  gh run download "${ENVRUN:-$RUN}" -n "flow4-$CHIP" -D /tmp/f4
  mkdir -p flow/$CHIP/runs/ci && for f in $(find /tmp/f4 -name "*.tar*"); do tar xf $f -C /tmp/f4; done
  cp -r /tmp/f4/57-openroad-stapostpnr flow/$CHIP/runs/ci/
fi
( sh flow/prepare_sram.sh; cd flow/$CHIP && ./prepare.sh ) > /tmp/prep.log 2>&1 || { tail -20 /tmp/prep.log; exit 1; }
ENV=$(ls flow/$CHIP/runs/ci/57-openroad-stapostpnr/$CORNER/_env*)
grep -E "CURRENT_(ODB|SPEF|NL)|_CURRENT_CORNER_NAME|_CURRENT_SPEF_BY" $ENV | sed 's/  */ /g' | cut -c1-200
cat > /tmp/probe.tcl <<TCL
set ::env(_TCL_ENV_IN) /work/$ENV
source /work/$ENV
set ::env(DEFAULT_CORNER) $CORNER
set ::env(SCRIPTS_DIR) \$::env(LL_SCRIPTS)
source \$::env(SCRIPTS_DIR)/openroad/common/io.tcl
set ::env(_CURRENT_CORNER_NAME) $CORNER
set ::env(_CURRENT_CORNER_LIBS) [list [glob /pdk/ciel/sky130/versions/*/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__[string range $CORNER 4 end].lib] \
  [glob /work/flow/sramlib/sky130_sram_2kbyte_1rw1r_32x512_8_TT_1p8V_25C.lib] /work/flow/$CHIP/macro/ak_tile__$CORNER.lib]
set ::env(_CURRENT_CORNER_NETLISTS) {}
set ::env(_CURRENT_SPEF_BY_CORNER) /work/flow/$CHIP/runs/ci/56-openroad-rcx/nom/ak130_1000x.nom.spef
puts "libs: \$::env(_CURRENT_CORNER_LIBS)"
puts "[clock format [clock seconds]] reading timing info"
read_timing_info
puts "[clock format [clock seconds]] timing info read"
set sdc [expr {"$SDC" ne "" ? "/work/$SDC" : \$::env(FALLBACK_SDC)}]
puts "sdc: \$sdc"
read_sdc \$sdc
puts "clocks: [all_clocks]"
puts "[clock format [clock seconds]] reading spef"
read_spefs
puts "[clock format [clock seconds]] spef read"
set_propagated_clock [all_clocks]
puts "### summary"
report_worst_slack -max -digits 2
puts "[clock format [clock seconds]] setup done"
report_worst_slack -min -digits 2
puts "[clock format [clock seconds]] hold done"
report_tns -digits 1
puts "### worst setup paths"
report_checks -path_delay max -group_path_count 3 -endpoint_path_count 1 -unique_paths_to_endpoint -fields {slew cap fanout} -digits 2
puts "### worst hold paths"
report_checks -path_delay min -group_path_count 3 -fields {slew cap fanout} -digits 2
puts "### clock"
report_clock_latency
puts "### max cap violators"
report_check_types -max_capacitance -violators -digits 3
puts "### max fanout violators"
report_check_types -max_fanout -violators
TCL
cp /tmp/probe.tcl flow/$CHIP/probe.tcl
docker run --rm -v "$PWD:/work" -v "$HOME/pdk:/pdk" -w /work/flow/$CHIP ghcr.io/librelane/librelane:3.0.17 \
  sh -c "export LL_SCRIPTS=\$(python3 -c 'import librelane,os;print(os.path.join(os.path.dirname(librelane.__file__),\"scripts\"))'); sta -no_splash -exit probe.tcl" > /tmp/probe.log 2>&1 || { echo "OPENROAD FAILED"; tail -30 /tmp/probe.log; }
grep -v "VIOLATED\|^Reading\|^\[INFO" /tmp/probe.log | head -40
awk '/### summary/,/### max cap/' /tmp/probe.log | cut -c1-160 | head -260
awk '/### max cap/,0' /tmp/probe.log | head -60
awk '/### max cap/,/### max fanout/' /tmp/probe.log | awk 'NF>=4 && $NF ~ /VIOLATED/ {print $1}' | sed 's/\/[^/]*$//; s/[0-9]\+/N/g' | sort | uniq -c | sort -rn | head -30
