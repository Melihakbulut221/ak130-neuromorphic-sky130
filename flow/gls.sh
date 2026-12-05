#!/bin/sh
# Gate-level simulation of the final netlist with the PDK cell models and the
# OpenRAM behavioural SRAM models.  usage: flow/gls.sh <chip>
chip=$1
case $chip in
  pico)  top=tb_pico;  tb=tb/tb_pico.v;  args="+nimg=25";;
  m1500) top=tb_1500;  tb=tb/tb_1500.v;  args="+nimg=2";;
  m1000) top=tb_1000;  tb=tb/tb_1000.v;  args="+nfr=3";;
esac
design=$(python3 -c "import json;print(json.load(open('flow/$chip/config.json'))['DESIGN_NAME'])")
PDK=$(ls -d ~/pdk/ciel/sky130/versions/*/sky130A | head -1)
NL=flow/$chip/runs/ci/final/nl/$design.nl.v
[ -f "$NL" ] || { echo "no final netlist"; exit 1; }
mkdir -p build/gls
for m in sky130_sram_1kbyte_1rw1r_32x256_8 sky130_sram_2kbyte_1rw1r_32x512_8; do
  sed 's/parameter VERBOSE = 1/parameter VERBOSE = 0/' $PDK/libs.ref/sky130_sram_macros/verilog/$m.v > build/gls/$m.v
done
iverilog -g2012 -DFUNCTIONAL -DUNIT_DELAY=#1 -I build -s $top -o build/gls/$chip.vvp \
    $tb "$NL" build/gls/sky130_sram_*.v \
    $PDK/libs.ref/sky130_fd_sc_hd/verilog/primitives.v $PDK/libs.ref/sky130_fd_sc_hd/verilog/sky130_fd_sc_hd.v 2>&1 | grep -v "warning" | head -20
timeout 3000 vvp build/gls/$chip.vvp $args 2>&1 | grep -v "^WARNING\|readmemh" | tail -15
