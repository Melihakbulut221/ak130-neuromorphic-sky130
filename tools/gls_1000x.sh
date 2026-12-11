#!/bin/bash
# Gate-level simulation of AK130-1000X (top netlist of the tile build m1000xt + the ak_tile netlist), meant for the cloud shell workflow:
#   tools/runshell.sh main 'tools/gls_1000x.sh <run-id-with-a-build-artifact>'
set -e
sudo apt-get install -y -qq iverilog > /dev/null
gh run download "$1" -n build -D build -R "$GITHUB_REPOSITORY"
PDK=$(ls -d ~/pdk/ciel/sky130/versions/*/sky130A | head -1)
mkdir -p build/gls
gunzip -c results/m1000xt/macro/ak130_1000x.nl.v.gz > build/gls/top.nl.v
sed 's/parameter VERBOSE = 1/parameter VERBOSE = 0/' $PDK/libs.ref/sky130_sram_macros/verilog/sky130_sram_2kbyte_1rw1r_32x512_8.v > build/gls/sram.v
time iverilog -g2012 -DGLS -DFUNCTIONAL -DUNIT_DELAY=#1 -I build -s tb_1000x -o build/gls/tb_1000x.vvp tb/tb_1000x.v build/gls/top.nl.v \
    results/tile/macro/ak_tile.nl.v build/gls/sram.v $PDK/libs.ref/sky130_fd_sc_hd/verilog/primitives.v $PDK/libs.ref/sky130_fd_sc_hd/verilog/sky130_fd_sc_hd.v 2>&1 | grep -v warning | head -20
time timeout ${GLS_TIMEOUT:-18000} vvp build/gls/tb_1000x.vvp +nimg=1 > build/gls/tb_1000x.log 2>&1 || echo "vvp ended with $?"
echo "same-word read/write warnings of the SRAM models: $(grep -c simultaneously build/gls/tb_1000x.log)"
grep -v "WARNING\|readmemh\|^VCD" build/gls/tb_1000x.log | tail -8
