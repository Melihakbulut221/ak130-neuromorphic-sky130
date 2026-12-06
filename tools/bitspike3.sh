#!/bin/bash
# follow-up 2: count input-event overflows (STATUS reads clear the sticky bit), area with the right liberty path
sudo apt-get update -qq; sudo apt-get install -y -qq iverilog verilator > /dev/null
pip install -q numpy scikit-learn; pip install -q torch torchvision --index-url https://download.pytorch.org/whl/cpu
mkdir -p build; SRC="rtl/*.v flow/pico_chip/pads_bb.v"
(cd model && python3 train_digits.py ../build/pico) > /dev/null
(cd model && python3 train_seq.py ../build/seq 10 100) > /dev/null 2>&1
for t in tb_pico tb_seq; do
  sed 's/^endmodule/    integer novf = 0; always @(posedge dut.ovf) novf = novf + 1;\n    final $display("input-event overflows %0d", novf);\nendmodule/' tb/$t.v > build/${t}_m.v
done
for D in "" "-DAK_BITSER"; do
  echo "== ${D:-base}"
  verilator --binary --timing -Wno-fatal -Wno-lint $D -Ibuild --top-module tb_pico -Mdir build/vp$D build/tb_pico_m.v $SRC > build/vlp.log 2>&1 || tail -5 build/vlp.log
  build/vp$D/Vtb_pico | grep "^frames\|PASS\|FAIL\|overflows"
  verilator --binary --timing -Wno-fatal -Wno-lint $D -Ibuild --top-module tb_seq -Mdir build/vs$D build/tb_seq_m.v $SRC > build/vls.log 2>&1 || tail -5 build/vls.log
  build/vs$D/Vtb_seq | grep "^sequences\|PASS\|FAIL\|overflows"
done
cat > build/syn.sh <<'SYN'
LIB=$(find /pdk -path '*sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib' | head -1); echo "lib $LIB"
for top in ak_acc ak130_pico; do for d in "" "-DAK_BITSER"; do
  yosys -p "read_verilog -DAK_SRAM_MACRO $d rtl/ak_*.v rtl/ak130_pico.v flow/sram_bb.v; synth -top $top -flatten; dfflibmap -liberty $LIB; abc -liberty $LIB; opt_clean; stat -liberty $LIB" > build/syn.log 2>&1 || tail -3 build/syn.log
  echo "$top ${d:-base}: $(grep -i 'chip area' build/syn.log | tail -1 | tr -s ' ') | $(grep -iE '^ +[0-9]+ +cells$|number of cells' build/syn.log | tail -1 | tr -s ' ')"
done; done
SYN
docker run --rm -v "$PWD:/work" -v "$HOME/pdk:/pdk" -w /work ghcr.io/librelane/librelane:3.0.17 bash build/syn.sh 2>&1 | grep -v "Pull\|Verif\|Download\|Digest\|Status\|Unable"
