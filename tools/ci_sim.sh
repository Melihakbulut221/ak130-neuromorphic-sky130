#!/bin/sh
# Runs in CI: lint, train/compile the demo networks, simulate every chip.
set -e
mkdir -p build nets
VL="verilator -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY"
echo "== lint"
$VL --lint-only --top-module ak130_pico rtl/*.v flow/pico_chip/pads_bb.v 2>&1 | head -80
$VL --lint-only --top-module ak130_pico_chip rtl/*.v flow/pico_chip/pads_bb.v 2>&1 | head -40
$VL --lint-only --top-module ak130_1500 rtl/*.v flow/pico_chip/pads_bb.v 2>&1 | head -80
[ -f build/picorv32.v ] || curl -sL -o build/picorv32.v https://raw.githubusercontent.com/YosysHQ/picorv32/ef203c2b0a3fb793280f5114941416c425c5b461/picorv32.v
$VL -Wno-lint --lint-only --top-module ak130_1000 rtl/*.v flow/pico_chip/pads_bb.v build/picorv32.v 2>&1 | head -60

$VL -Wno-lint --lint-only --top-module ak130_1000x rtl/*.v flow/pico_chip/pads_bb.v build/picorv32.v 2>&1 | head -60

echo "== random-network regression"
(cd model && python3 random_nets.py ../build/rand 300 1)
verilator --binary --timing -Wno-fatal -Wno-lint -Ibuild --top-module tb_rand -Mdir build/vl_rand \
    tb/tb_rand.v rtl/*.v flow/pico_chip/pads_bb.v > build/vl_rand.log 2>&1 || (tail -40 build/vl_rand.log; exit 1)
iverilog -g2012 -I build -o build/tb_rand -s tb_rand tb/tb_rand.v rtl/*.v flow/pico_chip/pads_bb.v build/picorv32.v
vvp build/tb_rand +nnet=12 | tee build/sim_rand_iv.log
grep -q '^PASS' build/sim_rand_iv.log || RAND_FAIL=1
grep -i "warn\|error" build/vl_rand.log | head -20
build/vl_rand/Vtb_rand | tee build/sim_rand.log
grep -q '^PASS' build/sim_rand.log || RAND_FAIL=1

echo "== pico: digits network"
(cd model && python3 train_digits.py ../build/pico) | tail -25
iverilog -g2012 -I build -o build/tb_pico -s tb_pico tb/tb_pico.v rtl/*.v flow/pico_chip/pads_bb.v build/picorv32.v
vvp build/tb_pico | tee build/sim_pico.log
grep -q '^PASS' build/sim_pico.log

echo "== 1500: MNIST network"
[ -f nets/mnist.json ] || (cd model && python3 train_mnist.py ../nets/mnist.json)
(cd model && python3 build_1500.py ../nets/mnist.json ../build/m1500 200 1000)
iverilog -g2012 -I build -o build/tb_1500 -s tb_1500 tb/tb_1500.v rtl/*.v flow/pico_chip/pads_bb.v build/picorv32.v
vvp build/tb_1500 +nimg=3 | tee build/sim_1500_iv.log
grep -q '^PASS' build/sim_1500_iv.log
verilator --binary --timing -Wno-fatal -Wno-lint -Ibuild --top-module tb_1500 -Mdir build/vl_1500 \
    tb/tb_1500.v rtl/*.v flow/pico_chip/pads_bb.v build/picorv32.v > build/vl_1500.log 2>&1 || (tail -40 build/vl_1500.log; exit 1)
build/vl_1500/Vtb_1500 | tee build/sim_1500.log
grep -q '^PASS' build/sim_1500.log

echo "== two 1500 chips chained through the parallel event ports"
verilator --binary --timing -Wno-fatal -Wno-lint -Ibuild --top-module tb_chain -Mdir build/vl_chain \
    tb/tb_chain.v rtl/*.v flow/pico_chip/pads_bb.v build/picorv32.v > build/vl_chain.log 2>&1 || (tail -40 build/vl_chain.log; exit 1)
build/vl_chain/Vtb_chain +nimg=50 | tee build/sim_chain.log
grep -q '^PASS' build/sim_chain.log

echo "== 1000X: 80 processors in 20 nodes (broadcast, then ten chained pairs)"
verilator --binary --timing -Wno-fatal -Wno-lint -Ibuild --top-module tb_1000x -Mdir build/vl_1000x \
    tb/tb_1000x.v rtl/*.v flow/pico_chip/pads_bb.v build/picorv32.v > build/vl_1000x.log 2>&1 || (tail -40 build/vl_1000x.log; exit 1)
build/vl_1000x/Vtb_1000x | tee build/sim_1000x.log
grep -q '^PASS' build/sim_1000x.log
# the gate-level run is split in two jobs (+phase=1 / +phase=2): each half must pass on its own too
for ph in 1 2; do build/vl_1000x/Vtb_1000x +nimg=1 +phase=$ph | tee build/sim_1000x_p$ph.log; grep -q '^PASS' build/sim_1000x_p$ph.log; done

echo "== 1500: temporal network (row-by-row MNIST)"
(cd model && python3 train_seq.py ../build/seq 10 100) | grep -v "^ *\"\|^ *[\]\[{}]" | tail -30
iverilog -g2012 -I build -o build/tb_seq -s tb_seq tb/tb_seq.v rtl/*.v flow/pico_chip/pads_bb.v build/picorv32.v
vvp build/tb_seq +nimg=1 | tee build/sim_seq_iv.log
grep -q '^PASS' build/sim_seq_iv.log
verilator --binary --timing -Wno-fatal -Wno-lint -Ibuild --top-module tb_seq -Mdir build/vl_seq \
    tb/tb_seq.v rtl/*.v flow/pico_chip/pads_bb.v build/picorv32.v > build/vl_seq.log 2>&1 || (tail -40 build/vl_seq.log; exit 1)
build/vl_seq/Vtb_seq | tee build/sim_seq.log
grep -q '^PASS' build/sim_seq.log

echo "== 1000: firmware + on-chip learning"
[ -f nets/mnist_learn.json ] || (cd model && python3 train_mnist.py ../nets/mnist_learn.json 12 learn)
fw/build.sh ../build/m1000_fw.hex
(cd model && python3 build_1000.py ../nets/mnist_learn.json ../build/m1000 20 100)
verilator --binary --timing -Wno-fatal -Wno-lint -Ibuild --top-module tb_1000 -Mdir build/vl_1000 \
    tb/tb_1000.v rtl/*.v flow/pico_chip/pads_bb.v build/picorv32.v > build/vl_1000.log 2>&1 || (tail -40 build/vl_1000.log; exit 1)
build/vl_1000/Vtb_1000 | tee build/sim_1000.log
grep -q '^PASS' build/sim_1000.log

echo "== pico: keyword spotting (temporal network)"
(cd model && python3 train_kws.py ../build/kws 30 100) | grep -v "^ *[0-9-]*,\?$\|^ *[\]\[]" | tail -40
iverilog -g2012 -I build -o build/tb_kws -s tb_kws tb/tb_kws.v rtl/*.v flow/pico_chip/pads_bb.v build/picorv32.v
vvp build/tb_kws +nimg=2 | tee build/sim_kws_iv.log
grep -q '^PASS' build/sim_kws_iv.log
verilator --binary --timing -Wno-fatal -Wno-lint -Ibuild --top-module tb_kws -Mdir build/vl_kws \
    tb/tb_kws.v rtl/*.v flow/pico_chip/pads_bb.v build/picorv32.v > build/vl_kws.log 2>&1 || (tail -40 build/vl_kws.log; exit 1)
build/vl_kws/Vtb_kws | tee build/sim_kws.log
grep -q '^PASS' build/sim_kws.log

echo "== memory port collisions"
if grep -l "PMEM-COLLISION" build/sim_*.log; then grep -h "PMEM-COLLISION" build/sim_*.log | head; exit 1; else echo none; fi
[ -z "$RAND_FAIL" ] || { echo "random regression failed"; exit 1; }
