#!/bin/sh
# prints what the LibreLane Chip flow and the sky130 IO library offer (run in CI)
P=$(ls -d ~/pdk/ciel/sky130/versions/*/sky130A)
L=$P/libs.ref/sky130_fd_io/lef/sky130_ef_io.lef
for m in sky130_ef_io__gpiov2_pad_wrapped sky130_ef_io__vccd_lvc_clamped_pad sky130_ef_io__vssd_lvc_clamped_pad sky130_ef_io__vddio_hvc_clamped_pad sky130_ef_io__vssio_hvc_clamped_pad sky130_ef_io__vdda_hvc_clamped_pad sky130_ef_io__vssa_hvc_clamped_pad sky130_ef_io__corner_pad sky130_ef_io__com_bus_slice_20um sky130_ef_io__vccd_lvc_clamped3_pad; do
  echo "=====PINS $m"
  awk -v m=$m '$1=="MACRO"&&$2==m{f=1} f&&$1=="PIN"{p=$2} f&&$1=="DIRECTION"{d=$2} f&&$1=="USE"{u=$2} f&&$1=="LAYER"&&p!=""{l[p]=l[p] " " $2} f&&$1=="END"&&$2==p{print p, d, u, l[p]; p=""; u=""} f&&$1=="END"&&$2==m{exit}' $L | awk '{n=split($0,a," "); s=a[1]" "a[2]" "a[3]; delete seen; for(i=4;i<=n;i++) if(!seen[a[i]]++) s=s" "a[i]; print s}' | tr '\n' ';'
  echo
  awk -v m=$m '$1=="MACRO"&&$2==m{f=1} f&&($1=="ORIGIN"||$1=="SIZE"||$1=="SYMMETRY"||$1=="SITE"||$1=="CLASS"){print} f&&$1=="END"&&$2==m{exit}' $L | tr '\n' ' '; echo
done
echo =====GPIOV2 pin rects on the core side
awk '$1=="MACRO"&&$2=="sky130_ef_io__gpiov2_pad_wrapped"{f=1} f&&$1=="PIN"{p=$2} f&&$1=="RECT"&&(p=="IN"||p=="OUT"||p=="OE_N"||p=="INP_DIS"||p=="TIE_LO_ESD"||p=="TIE_HI_ESD"||p=="ENABLE_H"||p=="DM[0]"||p=="VCCD"||p=="VSSD"||p=="PAD"){print p, $0} f&&$1=="END"&&$2=="sky130_ef_io__gpiov2_pad_wrapped"{exit}' $L | head -60
echo =====VCCD pad pin rects
awk '$1=="MACRO"&&$2=="sky130_ef_io__vccd_lvc_clamped_pad"{f=1} f&&$1=="PIN"{p=$2} f&&$1=="LAYER"{ly=$2} f&&$1=="RECT"&&(p=="VCCD"||p=="VCCD_PAD"||p=="VSSD"){print p, ly, $0} f&&$1=="END"&&$2=="sky130_ef_io__vccd_lvc_clamped_pad"{exit}' $L | head -40
echo =====OLCFG; sed -n 20,70p $P/libs.tech/openlane/config.tcl
echo =====VERILOG; grep -n "^module sky130_ef_io__gpiov2_pad_wrapped" -A30 $P/libs.ref/sky130_fd_io/verilog/sky130_ef_io.v | head -60
grep -n "^module " $P/libs.ref/sky130_fd_io/verilog/sky130_ef_io.v | head -60
docker run --rm ghcr.io/librelane/librelane:3.0.17 sh -c '
D=$(python3 -c "import librelane,os;print(os.path.dirname(librelane.__file__))")
echo =====FLOWPY; python3 -c "
import sys
l=open(sys.argv[1]).read().split(chr(10))
print(chr(10).join(l[425:540]))" $D/config/flow.py
echo =====PADRINGSTEP; python3 -c "
import sys
l=open(sys.argv[1]).read().split(chr(10))
print(chr(10).join(l[1214:1290]))" $D/steps/openroad.py
echo =====PDNCFG; cat $D/scripts/openroad/common/pdn_cfg.tcl
echo =====IOTCL; grep -n "PAD_\|proc read_pad_cfg" -A6 $D/scripts/openroad/common/io.tcl | head -80
'
