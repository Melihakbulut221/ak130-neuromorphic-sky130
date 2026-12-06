#!/bin/bash
LINES_OUT=1 TAIL_OUT=1 tools/try_chip.sh pico_chip --to OpenROAD.GeneratePDN > /dev/null
D=$(ls -d flow/pico_chip/runs/try/*generatepdn)
L=$D/*.log
echo "== unconnected instance pins (kind, count, x range, y range)"
grep 'PSM-0039' $L | sed 's/.*instance \([^ ]*\) at location (\([0-9.]*\)um, \([0-9.]*\)um.*/\1 \2 \3/' | awk '{n=$1; sub(/\/.*/,"",n); k=(n ~ /^TAP/)?"TAP":(n ~ /^ring/)?"ring":(n ~ /^u_pwr|^u_pad|^u_corner/)?n:"other"; key=k" "$1; sub(/^[^\/]*\//,"",key2=$1); kk=k"/"key2; c[kk]++; if(!(kk in x0)||$2<x0[kk])x0[kk]=$2; if($2>x1[kk])x1[kk]=$2; if(!(kk in y0)||$3<y0[kk])y0[kk]=$3; if($3>y1[kk])y1[kk]=$3} END{for(k in c)print k,c[k],x0[k]"-"x1[k],y0[k]"-"y1[k]}' | sort | head -40
echo "== unconnected shapes by layer"
grep 'PSM-0038' $L | sed 's/.*layer: \([a-z0-9]*\).*/\1/' | sort | uniq -c
grep 'PSM-0038' $L | grep -v met1 | head -8
grep 'PSM-0038' $L | grep met1 | head -4
echo "== grid error reports"; wc -l $D/*-grid-errors.rpt; head -5 $D/VPWR-grid-errors.rpt
echo "== special net shapes per layer in the PDN DEF"
F=$(ls $D/*.def); awk '/^SPECIALNETS/{on=1} /^END SPECIALNETS/{on=0} on' $F | grep -o "\(ROUTED\|NEW\) [a-z0-9]* [0-9]* + SHAPE [A-Z]*" | awk '{print $2,$6}' | sort | uniq -c
awk '/^SPECIALNETS/{on=1} /^END SPECIALNETS/{on=0} on' $F | grep "met3" | head -12
