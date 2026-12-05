#!/bin/sh
# Gate-level simulation of the final netlist with the PDK cell models and the
# OpenRAM behavioural SRAM models.  usage: flow/gls.sh <chip>
chip=$1
case $chip in
  pico|pico_b)  top=tb_pico;  tb=tb/tb_pico.v;  args="+nimg=25 +vcd=build/gls/pico.vcd";;
  m1500) top=tb_1500;  tb=tb/tb_1500.v;  args="+nimg=2 +vcd=build/gls/m1500.vcd";;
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
timeout 3000 vvp build/gls/$chip.vvp $args > build/gls/$chip.log 2>&1
echo "same-word read/write warnings of the SRAM models: $(grep -c simultaneously build/gls/$chip.log)"
grep -v "WARNING\|readmemh" build/gls/$chip.log | tail -15
ls -la build/gls/*.vcd 2>/dev/null
echo "== power"
docker run --rm -v "$PWD:/work" -v "$HOME/pdk:/pdk" -w /work -e PDK=/pdk/${PDK#$HOME/pdk/} -e DESIGN=$design -e CHIP=$chip -e SCOPE=$top/dut \
    ghcr.io/librelane/librelane:3.0.17 openroad -exit flow/power.tcl 2>&1 | grep -v "STA-1140\|^\[WARNING" | tail -40
rm -f build/gls/*.vcd
