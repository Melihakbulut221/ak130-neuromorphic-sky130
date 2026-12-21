#!/bin/sh
# tools/ant_check.sh <run id> [state n]: OpenROAD antenna check on the last routed database of a split m1000xt run,
# with the violating nets, their layers and ratios, and the net length.  Runs in the shell workflow.
set -e
RUN=$1; N=${2:-3}; CHIP=m1000xt; TOP=ak130_1000x
gh run download "$RUN" -n "state$N-$CHIP" -D /tmp/st > /dev/null
T=/tmp/st/state$N-$CHIP.tar
ODB=$(tar tf $T | grep -E "/[0-9]+-[^/]*/$TOP\.odb$" | awk '{d=$0; sub(/\/[^\/]*$/,"",d); sub(/.*\//,"",d); sub(/-.*/,"",d); print d+0, $0}' | sort -n | tail -1 | cut -d" " -f2)
echo "odb: $ODB"
mkdir -p /tmp/ac && tar xf $T -C /tmp/ac "$ODB"; rm -f $T
cat > /tmp/ac/a.tcl <<TCL
read_db /ac/$ODB
check_antennas -report_file /ac/ant.rpt -verbose
puts "violating nets: [ant::antenna_violation_count]"
TCL
docker run --rm -v /tmp/ac:/ac -w /ac ghcr.io/librelane/librelane:3.0.17 sh -c "openroad -no_splash -exit a.tcl" > /tmp/ac/log 2>&1 || { tail -20 /tmp/ac/log; exit 1; }
grep -v "^\[INFO ODB" /tmp/ac/log | tail -8
grep -E "^Net|VIOLATED" /tmp/ac/ant.rpt | awk '/^Net/{n=$2} /VIOLATED/{print n, $0}' | head -60
echo "nets: $(grep -c '^Net' /tmp/ac/ant.rpt)"
# violating pins: layer, side-area ratio, over by how much (the lines just before each VIOLATED)
awk '/^Net/{n=$2} /Pin:/{p=$2" "$3} /Layer:/{l=$2} /Partial side area ratio/{r=$5} /Required ratio:.*Side area.*VIOLATED/{print n, p, l, r}' /tmp/ac/ant.rpt > /tmp/ac/v.txt
echo "### by layer"; awk '{print $4}' /tmp/ac/v.txt | sort | uniq -c
echo "### by ratio band"; awk '{r=$5; b=(r<500)?"400-500":(r<800)?"500-800":(r<1600)?"800-1600":">1600"; print b}' /tmp/ac/v.txt | sort | uniq -c
echo "### pin cell types"; awk '{print $3}' /tmp/ac/v.txt | sort | uniq -c | sort -rn | head
head -20 /tmp/ac/v.txt
