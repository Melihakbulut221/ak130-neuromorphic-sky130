#!/bin/sh
# Runs in CI: lint, train/compile the demo networks, simulate every chip.
set -e
mkdir -p build nets
VL="verilator -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY"
echo "== lint"
$VL --lint-only --top-module ak130_pico rtl/*.v 2>&1 | head -80
$VL --lint-only --top-module ak130_1500 rtl/*.v 2>&1 | head -80

echo "== pico: digits network"
(cd model && python3 train_digits.py ../build/pico) | tail -25
iverilog -g2012 -I build -o build/tb_pico -s tb_pico tb/tb_pico.v rtl/*.v
vvp build/tb_pico | tee build/sim_pico.log
grep -q '^PASS' build/sim_pico.log

echo "== 1500: MNIST network"
[ -f nets/mnist.json ] || (cd model && python3 train_mnist.py ../nets/mnist.json)
(cd model && python3 build_1500.py ../nets/mnist.json ../build/m1500 200 1000)
iverilog -g2012 -I build -o build/tb_1500 -s tb_1500 tb/tb_1500.v rtl/*.v
vvp build/tb_1500 +nimg=3 | tee build/sim_1500_iv.log
grep -q '^PASS' build/sim_1500_iv.log
verilator --binary --timing -Wno-fatal -Wno-lint -Ibuild --top-module tb_1500 -Mdir build/vl_1500 \
    tb/tb_1500.v rtl/*.v > build/vl_1500.log 2>&1 || (tail -40 build/vl_1500.log; exit 1)
build/vl_1500/Vtb_1500 | tee build/sim_1500.log
grep -q '^PASS' build/sim_1500.log
