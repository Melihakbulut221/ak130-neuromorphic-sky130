#!/bin/bash
# follow-up 3: hosts that wait for the chip (the stock testbenches assume the
# accumulator always keeps up with the SPI rate and that an eof is taken within 2 us)
sudo apt-get update -qq; sudo apt-get install -y -qq iverilog verilator > /dev/null
pip install -q numpy scikit-learn; pip install -q torch torchvision --index-url https://download.pytorch.org/whl/cpu
mkdir -p build; SRC="rtl/*.v flow/pico_chip/pads_bb.v"
(cd model && python3 train_digits.py ../build/pico) > /dev/null
(cd model && python3 train_seq.py ../build/seq 10 100) > /dev/null 2>&1
MON='    integer novf = 0; always @(posedge dut.ovf) novf = novf + 1;\n    final $display("input-event overflows %0d  simulated time %0t", novf, $time);\nendmodule'
# pico: wait until the one-event input register is free before each event
sed -e "s/^endmodule/$MON/" \
    -e 's/begin spi_bits({8.d0, vec\[vi\]}, 24);/begin while (dut.ev_valid) #40; spi_bits({8'"'"'d0, vec[vi]}, 24);/' \
    -e 's/^\( *\)spi_bits({8.d0, vec\[vi\]}, 24); vi = vi + 1;$/\1while (dut.ev_valid) #40; spi_bits({8'"'"'d0, vec[vi]}, 24); vi = vi + 1;/' tb/tb_pico.v > build/tb_pico_m.v
# seq: after the eof word, wait until the chip has taken it
sed -e "s/^endmodule/$MON/" \
    -e 's/^\( *\)ev24(vec\[vi\]); vi = vi + 1;$/\1ev24(vec[vi]); vi = vi + 1; while (!in_rdy) #40;/' tb/tb_seq.v > build/tb_seq_m.v
grep -c "while (dut.ev_valid)" build/tb_pico_m.v; grep -c "while (!in_rdy) #40;$" build/tb_seq_m.v
for D in "" "-DAK_BITSER"; do
  echo "== ${D:-base}"
  verilator --binary --timing -Wno-fatal -Wno-lint $D -Ibuild --top-module tb_pico -Mdir build/vp$D build/tb_pico_m.v $SRC > build/vlp.log 2>&1 || tail -5 build/vlp.log
  build/vp$D/Vtb_pico | grep "^frames\|PASS\|FAIL\|overflows"
  verilator --binary --timing -Wno-fatal -Wno-lint $D -Ibuild --top-module tb_seq -Mdir build/vs$D build/tb_seq_m.v $SRC > build/vls.log 2>&1 || tail -5 build/vls.log
  build/vs$D/Vtb_seq | grep "^sequences\|PASS\|FAIL\|overflows\|MISMATCH" | head -4
done
