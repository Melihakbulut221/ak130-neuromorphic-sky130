#!/bin/bash
# follow-up: summary lines of the failing bit-serial runs, and the area run with errors shown
sudo apt-get update -qq; sudo apt-get install -y -qq iverilog verilator > /dev/null
pip install -q numpy scikit-learn; pip install -q torch torchvision --index-url https://download.pytorch.org/whl/cpu
mkdir -p build; SRC="rtl/*.v flow/pico_chip/pads_bb.v"
(cd model && python3 train_digits.py ../build/pico) > /dev/null
(cd model && python3 train_seq.py ../build/seq 10 100) > /dev/null 2>&1
for D in "" "-DAK_BITSER"; do
  iverilog -g2012 $D -I build -o build/tp -s tb_pico tb/tb_pico.v $SRC; vvp build/tp | grep "^frames\|PASS\|FAIL"
  verilator --binary --timing -Wno-fatal -Wno-lint $D -Ibuild --top-module tb_seq -Mdir build/vs$D tb/tb_seq.v $SRC > /dev/null 2>&1
  build/vs$D/Vtb_seq | grep "^sequences\|PASS\|FAIL"
done
grep -n "ovf\|overflow" tb/tb_seq.v rtl/ak130_1500.v | head
LIB=/pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
cat > build/syn.sh <<SYN
which yosys; ls /pdk | head
for top in ak_acc ak130_pico; do for d in "" "-DAK_BITSER"; do
  yosys -p "read_verilog -DAK_SRAM_MACRO \$d rtl/ak_*.v rtl/ak130_pico.v flow/sram_bb.v; synth -top \$top -flatten; dfflibmap -liberty $LIB; abc -liberty $LIB; opt_clean; stat -liberty $LIB" > build/syn_\$top\$d.log 2>&1 || tail -5 build/syn_\$top\$d.log
  echo "\$top \${d:-base}: \$(grep -i 'chip area' build/syn_\$top\$d.log | tail -1 | tr -s ' ')  cells: \$(grep -iE '^ +[0-9]+ +cells|number of cells' build/syn_\$top\$d.log | tail -1 | tr -s ' ')"
done; done
SYN
ls ~/pdk | head -3
docker run --rm -v "$PWD:/work" -v "$HOME/pdk:/pdk" -w /work ghcr.io/librelane/librelane:3.0.17 bash build/syn.sh
