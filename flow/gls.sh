#!/bin/sh
# Gate-level simulation of the final netlist with the PDK cell models and the
# OpenRAM behavioural SRAM models, then activity-based power from the VCD of
# each test.  usage: flow/gls.sh <chip>
chip=$1
extra=""; sfx=""
case $chip in
  pico_chip) tests="tb_pico:+nimg=25 tb_kws:+nimg=3"; extra=flow/pico_chip/pads_sim.v; sfx=/chip;;
  pico*) tests="tb_pico:+nimg=25 tb_kws:+nimg=3";;
  m1500) tests="tb_1500:+nimg=2 tb_seq:+nimg=1";;
  m1000) tests="tb_1000:+nfr=3";;
  m1000x*) tests="";;      # too big for the flow job: run afterwards with tools/gls_1000x.sh
  node) tests="";;
esac
design=$(python3 -c "import json;print(json.load(open('flow/$chip/config.json'))['DESIGN_NAME'])")
PDK=$(ls -d ~/pdk/ciel/sky130/versions/*/sky130A | head -1)
NL=flow/$chip/runs/ci/final/nl/$design.nl.v
[ -f "$NL" ] || { echo "no final netlist"; exit 1; }
mkdir -p build/gls
# keep only the final views: the VCDs need the disk
sudo rm -rf flow/$chip/runs/ci/[0-9]* 2>/dev/null; df -h / | tail -1
for m in sky130_sram_1kbyte_1rw1r_32x256_8 sky130_sram_2kbyte_1rw1r_32x512_8; do
  sed 's/parameter VERBOSE = 1/parameter VERBOSE = 0/' $PDK/libs.ref/sky130_sram_macros/verilog/$m.v > build/gls/$m.v
done
for t in $tests; do
  top=${t%%:*}; args=${t#*:}
  echo "== gate-level simulation: $top $args"
  iverilog -g2012 -DGLS -DFUNCTIONAL -DUNIT_DELAY=#1 -I build -s $top -o build/gls/$top.vvp \
      tb/$top.v $extra "$NL" build/gls/sky130_sram_*.v \
      $PDK/libs.ref/sky130_fd_sc_hd/verilog/primitives.v $PDK/libs.ref/sky130_fd_sc_hd/verilog/sky130_fd_sc_hd.v 2>&1 | grep -v "warning" | head -20
  timeout ${GLS_TIMEOUT:-3000} vvp build/gls/$top.vvp $args > build/gls/$top.log 2>&1
  [ -z "$novcd" ] && timeout 3000 vvp build/gls/$top.vvp $args +vcd=build/gls/$top.vcd 2>&1 | grep "activity window"
  echo "same-word read/write warnings of the SRAM models: $(grep -c simultaneously build/gls/$top.log)"
  grep -v "WARNING\|readmemh\|^VCD" build/gls/$top.log | tail -8
  ls -la build/gls/$top.vcd 2>/dev/null
  if [ -f build/gls/$top.vcd ]; then
    echo "== power: $top"
    docker run --rm -v "$PWD:/work" -v "$HOME/pdk:/pdk" -w /work -e PDK=/pdk/${PDK#$HOME/pdk/} -e DESIGN=$design -e CHIP=$chip \
        -e SCOPE=$top/dut$sfx -e VCD=/work/build/gls/$top.vcd \
        ghcr.io/librelane/librelane:3.0.17 sta -exit flow/power.tcl 2>&1 | grep -v "STA-1140\|^\[WARNING\|^Warning" | tail -30
    rm -f build/gls/$top.vcd
  fi
done
