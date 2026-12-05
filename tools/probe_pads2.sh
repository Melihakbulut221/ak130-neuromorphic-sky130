#!/bin/bash
P=$(ls -d ~/pdk/ciel/sky130/versions/*/sky130A)
L=$P/libs.ref/sky130_fd_io/lef/sky130_ef_io.lef
pin() { awk -v m="$1" -v p="$2" '$1=="MACRO"{on=($2==m)} on&&$1=="PIN"{pp=($2==p)} on&&pp&&($1=="LAYER"||$1=="RECT"){printf "%s ",$0} on&&pp&&$1=="END"&&$2==p{pp=0;print ""}' $L | tr -s ' ' | cut -c1-600; }
for p in PAD IN OUT TIE_HI_ESD VCCD VDDIO; do echo "== gpiov2 $p"; pin sky130_ef_io__gpiov2_pad_wrapped $p; done
echo "== vccd pad VCCD"; pin sky130_ef_io__vccd_lvc_clamped_pad VCCD
echo "== vccd pad VCCD_PAD"; pin sky130_ef_io__vccd_lvc_clamped_pad VCCD_PAD
echo "== vssd pad VSSD"; pin sky130_ef_io__vssd_lvc_clamped_pad VSSD
echo "== corner VCCD"; pin sky130_ef_io__corner_pad VCCD
echo "== macros"; grep "^MACRO" $L $P/libs.ref/sky130_fd_io/lef/sky130_fd_io.lef | awk '{print $2}' | tr '\n' ' '
echo; echo "== pdk config pad"; grep -rn -i "pad\|gpio\|fd_io" $P/libs.tech/openlane/config.tcl | head -30
ls $P/libs.ref/sky130_fd_io/verilog $P/libs.ref/sky130_fd_io/spice $P/libs.ref/sky130_fd_io/cdl $P/libs.ref/sky130_fd_io/gds
echo "== caravel"; curl -sL https://raw.githubusercontent.com/efabless/caravel/main/def/chip_io.def | grep -E "gpiov2_pad_wrapped|corner_pad|vccd_lvc|DIEAREA|com_bus_slice_20um" | head -40
docker run --rm -v $HOME/pdk:/pdk ghcr.io/librelane/librelane:3.0.17 sh -c '
D=$(python3 -c "import librelane,os;print(os.path.dirname(librelane.__file__))")
echo ==== FLOWVARS; awk "NR>=425&&NR<=540" $D/config/flow.py
echo ==== PADRING; awk "NR>=1215&&NR<=1295" $D/steps/openroad.py
echo ==== PADTCL; cat $D/scripts/openroad/pad.tcl
echo ==== PDN; grep -n -i "PADS\|core_ring\|CORE_RING" $D/scripts/openroad/common/pdn_cfg.tcl $D/steps/openroad.py $D/steps/common_variables.py | cut -c1-220
echo ==== HELP; cat > /tmp/h.tcl <<X
foreach c {make_io_sites place_pad place_corners place_io_fill connect_by_abutment place_io_terminals make_fake_io_site place_bondpad} { catch {help \$c} m; puts \$m }
exit
X
openroad -no_splash -exit /tmp/h.tcl 2>&1 | head -60
echo ==== EXAMPLES; find / -name "*.tcl" -path "*pad*" 2>/dev/null | grep -v "/proc/" | head -20; ls $D/examples 2>/dev/null
' 2>&1 | grep -v "Pulling\|Download\|Verifying\|Pull complete\|Waiting"
