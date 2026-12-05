#!/bin/sh
# prints what the LibreLane Chip flow and the sky130 IO library offer (run in CI)
docker run --rm -v $HOME/pdk:/pdk ghcr.io/librelane/librelane:3.0.17 sh -c '
D=$(python3 -c "import librelane,os;print(os.path.dirname(librelane.__file__))")
P=$(ls -d /pdk/ciel/sky130/versions/*/sky130A)
echo =====PADTCL; cat $D/scripts/openroad/pad.tcl
echo =====FLOWPY; awk "NR>=420 && NR<=545" $D/config/flow.py
echo =====PADRINGSTEP; awk "NR>=1210 && NR<=1300" $D/steps/openroad.py
echo =====KLAYOUT; grep -n "class \|id = \|PDK\|pdk\|sky130\|Variable(\|\"[A-Z_]*\"," $D/steps/klayout.py | head -150
echo =====KSCRIPTS; ls $D/scripts/klayout
echo =====SITES; grep -n "^SITE\|^MACRO\|  CLASS\|  SIZE\|  SITE\|  SYMMETRY" $P/libs.ref/sky130_fd_io/lef/sky130_ef_io.lef | head -150
echo =====SITES2; grep -n "^SITE" -A4 $P/libs.ref/sky130_fd_io/lef/sky130_fd_io.lef | head -40
echo =====PINS; awk "/^MACRO sky130_ef_io__gpiov2_pad_wrapped/{f=1} f&&/^  PIN/{print \$2} f&&/^END sky130_ef_io__gpiov2_pad_wrapped/{exit}" $P/libs.ref/sky130_fd_io/lef/sky130_ef_io.lef | tr "\n" " "
echo; echo =====PINSVCCD; awk "/^MACRO sky130_ef_io__vccd_lvc_clamped_pad/{f=1} f&&/^  PIN/{print \$2} f&&/^END sky130_ef_io__vccd_lvc_clamped_pad/{exit}" $P/libs.ref/sky130_fd_io/lef/sky130_ef_io.lef | tr "\n" " "
echo; echo =====VERILOG; ls $P/libs.ref/sky130_fd_io/verilog $P/libs.ref/sky130_fd_io/gds $P/libs.ref/sky130_fd_io/cdl $P/libs.ref/sky130_fd_io/spice
echo =====PDKCFG; ls $P/libs.tech/ ; ls $P/libs.tech/openlane 2>/dev/null; grep -rn -i "pad" $P/libs.tech/openlane/config.tcl 2>/dev/null | head -20
echo =====SEAL; grep -rn -i "sealring\|seal_ring\|KLAYOUT_\(SEAL\|FILL\|DENS\)" $D/steps/klayout.py $D/config/*.py | head -30
'
