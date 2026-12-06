#!/bin/bash
# Bit-serial spike experiment (cloud): same tests with and without AK_BITSER,
# plus a yosys area comparison of the accumulator and the whole Pico core.
set -e
sudo apt-get update -qq; sudo apt-get install -y -qq iverilog verilator > /dev/null
pip install -q numpy scikit-learn; pip install -q torch torchvision --index-url https://download.pytorch.org/whl/cpu
mkdir -p build
SRC="rtl/*.v flow/pico_chip/pads_bb.v"
echo "== model statistics (MNIST net, 200 images)"
(cd model && python3 bitspike_stats.py ../nets/mnist.json 200) | grep -v '^ *[0-9]*,\?$\|value_hist\|^ *\],\?$'
(cd model && python3 random_nets.py ../build/rand 300 1) > /dev/null
(cd model && python3 train_digits.py ../build/pico) > /dev/null
(cd model && python3 build_1500.py ../nets/mnist.json ../build/m1500 200 50) > /dev/null
(cd model && python3 train_seq.py ../build/seq 10 100) > /dev/null
for mode in base bitser; do
  D=""; [ $mode = bitser ] && D="-DAK_BITSER"
  echo "== $mode: random networks"
  verilator --binary --timing -Wno-fatal -Wno-lint $D -Ibuild --top-module tb_rand -Mdir build/vr_$mode tb/tb_rand.v $SRC > /dev/null 2>&1
  /usr/bin/time -f "sim wall %es" build/vr_$mode/Vtb_rand 2>&1 | grep "random networks\|PASS\|FAIL\|wall\|^- \|finish" | tail -4
  echo "== $mode: pico digits"
  iverilog -g2012 $D -I build -o build/tp_$mode -s tb_pico tb/tb_pico.v $SRC
  vvp build/tp_$mode | grep "frames\|PASS\|FAIL\|MISMATCH" | head -5
  echo "== $mode: 1500 MNIST"
  verilator --binary --timing -Wno-fatal -Wno-lint $D -Ibuild --top-module tb_1500 -Mdir build/v15_$mode tb/tb_1500.v $SRC > /dev/null 2>&1
  build/v15_$mode/Vtb_1500 | grep "frames\|PASS\|FAIL\|MISMATCH\|finish" | head -5
  echo "== $mode: 1500 temporal (row-by-row MNIST)"
  verilator --binary --timing -Wno-fatal -Wno-lint $D -Ibuild --top-module tb_seq -Mdir build/vs_$mode tb/tb_seq.v $SRC > /dev/null 2>&1
  build/vs_$mode/Vtb_seq | grep "sequences\|PASS\|FAIL\|MISMATCH\|finish" | head -5
done
echo "== area (yosys, sky130_fd_sc_hd tt, SRAM as black boxes)"
LIB=/pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
cat > build/syn.sh <<SYN
for top in ak_acc ak130_pico; do for d in "" "-DAK_BITSER"; do
  yosys -q -p "read_verilog -DAK_SRAM_MACRO \$d rtl/ak_*.v rtl/ak130_pico.v flow/sram_bb.v; synth -top \$top -flatten; dfflibmap -liberty $LIB; abc -liberty $LIB; opt_clean; tee -o build/stat_\${top}\${d}.txt stat -liberty $LIB" > /dev/null 2>&1 || echo "synth failed \$top \$d"
  echo "\$top \${d:-base}: \$(grep -i 'cells$\|Number of cells' build/stat_\${top}\${d}.txt | tail -1 | tr -s ' ') | \$(grep -i 'chip area' build/stat_\${top}\${d}.txt | tr -s ' ')"
done; done
SYN
docker run --rm -v "$PWD:/work" -v "$HOME/pdk:/pdk" -w /work ghcr.io/librelane/librelane:3.0.17 bash build/syn.sh
