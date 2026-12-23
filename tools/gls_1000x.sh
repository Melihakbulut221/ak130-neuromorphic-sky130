#!/bin/bash
# Gate-level simulation of AK130-1000X (top netlist of the tile build m1000xt + the ak_tile netlist), meant for the cloud shell workflow:
#   tools/runshell.sh main 'tools/gls_1000x.sh <run-id-with-a-build-artifact>'
set -e
sudo apt-get install -y -qq iverilog > /dev/null
gh run download "$1" -n build -D build -R "$GITHUB_REPOSITORY"
PDK=$(ls -d ~/pdk/ciel/sky130/versions/*/sky130A | head -1)
mkdir -p build/gls
# the netlists carry ~660k tap, decap, fill and antenna-diode cells with no logic: drop them (the first run with them ran
# the runner out of memory), and add swap for the rest
STRIP='/^ *sky130_fd_sc_hd__(tapvpwrvgnd|decap|fill|diode)_[0-9]+ /{ while ($0 !~ /;/) getline; next } { print }'
gunzip -c results/m1000xt/macro/ak130_1000x.nl.v.gz | awk "$STRIP" > build/gls/top.nl.v
awk "$STRIP" results/tile/macro/ak_tile.nl.v > build/gls/tile.nl.v
wc -l build/gls/top.nl.v build/gls/tile.nl.v
sudo fallocate -l 24G /mnt/swap_gls && sudo chmod 600 /mnt/swap_gls && sudo mkswap -q /mnt/swap_gls && sudo swapon /mnt/swap_gls || true
free -g | sed -n 2,3p
python3 tools/gls_backdoor.py > build/gls/backdoor.vh
grep -m1 -E "reg .*mem *\[" $PDK/libs.ref/sky130_sram_macros/verilog/sky130_sram_2kbyte_1rw1r_32x512_8.v || echo "no mem array in the SRAM model"
sed 's/parameter VERBOSE = 1/parameter VERBOSE = 0/' $PDK/libs.ref/sky130_sram_macros/verilog/sky130_sram_2kbyte_1rw1r_32x512_8.v > build/gls/sram.v
time iverilog -g2012 -DGLS -DFUNCTIONAL -DUNIT_DELAY=#1 -I build -s tb_1000x -o build/gls/tb_1000x.vvp tb/tb_1000x.v build/gls/top.nl.v \
    build/gls/tile.nl.v build/gls/sram.v $PDK/libs.ref/sky130_fd_sc_hd/verilog/primitives.v $PDK/libs.ref/sky130_fd_sc_hd/verilog/sky130_fd_sc_hd.v 2>&1 | grep -v warning | head -20
time timeout ${GLS_TIMEOUT:-18000} vvp build/gls/tb_1000x.vvp +nimg=1 ${GLS_ARGS} > build/gls/tb_1000x.log 2>&1 || echo "vvp ended with $?"
echo "same-word read/write warnings of the SRAM models: $(grep -c simultaneously build/gls/tb_1000x.log)"
grep -v "WARNING\|readmemh\|^VCD" build/gls/tb_1000x.log | tail -8
