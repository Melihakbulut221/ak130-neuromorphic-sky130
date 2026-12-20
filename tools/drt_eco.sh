#!/bin/sh
# tools/drt_eco.sh <run id> <net> [net ...]: rip up the given nets in the detailed-routed m1000xt database of a run
# and let OpenROAD's detailed router reroute them on top of the rest (ECO). Shell workflow only (tools/runshell.sh).
set -e
RUN=$1; shift; NETS="$*"; CHIP=m1000xt; T=ak130_1000x
gh run download "$RUN" -n "state2-$CHIP" -D /tmp/st
tar xf /tmp/st/state2-$CHIP.tar --wildcards "*46-openroad-detailedrouting/*"
rm -f /tmp/st/*.tar
( sh flow/prepare_sram.sh; cd flow/$CHIP && ./prepare.sh ) > /tmp/prep.log 2>&1 || { tail -20 /tmp/prep.log; exit 1; }
S=flow/$CHIP/runs/ci/46-openroad-detailedrouting
mkdir -p flow/$CHIP/eco
cat > flow/$CHIP/eco/eco.tcl <<TCL
set ::env(_TCL_ENV_IN) /work/$S/_env.tcl
source /work/$S/_env.tcl
set ::env(SCRIPTS_DIR) \$::env(LL_SCRIPTS)
set ::env(STEP_DIR) /work/flow/$CHIP/eco
set ::env(CURRENT_ODB) /work/$S/$T.odb
source \$::env(SCRIPTS_DIR)/openroad/common/io.tcl
read_current_odb
set block [ord::get_db_block]
foreach n {$NETS} {
  set net [\$block findNet \$n]
  set w [\$net getWire]
  puts "net \$n: guides [llength [\$net getGuides]], wire \$w"
  if {\$w ne "NULL"} { odb::dbWire_destroy \$w }
}
set_thread_count 4
detailed_route -droute_end_iter 30 -or_seed 42 -verbose 1 -output_drc /work/flow/$CHIP/eco/$T.drc
write_db /work/flow/$CHIP/eco/$T.odb
TCL
start=$(date +%s)
docker run --rm -v "$PWD:/work" -v "$HOME/pdk:/pdk" -w /work/flow/$CHIP ghcr.io/librelane/librelane:3.0.17 \
  sh -c "export LL_SCRIPTS=\$(python3 -c 'import librelane,os;print(os.path.join(os.path.dirname(librelane.__file__),\"scripts\"))'); openroad -no_splash -exit eco/eco.tcl" > /tmp/eco.log 2>&1 || echo "OPENROAD FAILED"
echo "time $(( $(date +%s) - start )) s"
grep -E "^net |violation|Number of|DRT-0195|DRT-0198|DRT-0199|elapsed|ERROR|Error" /tmp/eco.log | head -60
tail -15 /tmp/eco.log
cat flow/$CHIP/eco/$T.drc 2>/dev/null | head -20
