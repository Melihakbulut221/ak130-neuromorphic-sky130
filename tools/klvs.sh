#!/bin/sh
# tools/klvs.sh <run id> [state n]: KLayout LVS of the m1000xt top level (PDK sky130.lvs deck, deep mode, 4 threads)
# with the tiles and SRAM macros as blank circuits (each was LVS-checked in its own flow). Shell workflow only.
set -e
RUN=$1; N=${2:-4}; CHIP=m1000xt; T=ak130_1000x
gh run download "$RUN" -n "state$N-$CHIP" -D /tmp/st
tar tf /tmp/st/state$N-$CHIP.tar | grep -E "\.gds$|pnl\.v$" | head
tar xf /tmp/st/state$N-$CHIP.tar --wildcards "*final/gds/*" "*final/pnl/*" || tar xf /tmp/st/state$N-$CHIP.tar --wildcards "*.gds" "*pnl.v"
rm -f /tmp/st/*.tar
GDS=$(ls flow/$CHIP/runs/ci/final/gds/$T.gds 2>/dev/null || ls -S flow/$CHIP/runs/ci/*/$T.gds | head -1)
PNL=$(ls flow/$CHIP/runs/ci/final/pnl/$T.pnl.v 2>/dev/null || ls -S flow/$CHIP/runs/ci/*/$T.pnl.v | head -1)
ls -la $GDS $PNL
P=$(ls -d ~/pdk/ciel/sky130/versions/*/sky130A | head -1)
python3 tools/v2spice.py $PNL $T $P/libs.ref/sky130_fd_sc_hd/cdl/sky130_fd_sc_hd.cdl flow/sram_bb.v flow/$CHIP/tile_bb.v > /tmp/$T.spice
head -c 600 /tmp/$T.spice; echo; wc -l /tmp/$T.spice
mkdir -p /tmp/lvs && cp $P/libs.tech/klayout/lvs/sky130.lvs /tmp/lvs/deck.lvs
# the macros are blank circuits: only their pins take part in the comparison
sed -i 's/^#=== COMPARE ===/blank_circuit("ak_tile")\nblank_circuit("sky130_sram_2kbyte_1rw1r_32x512_8")\n#=== COMPARE ===/' /tmp/lvs/deck.lvs
grep -n "blank_circuit" /tmp/lvs/deck.lvs
cp /tmp/$T.spice /tmp/lvs/; cp $GDS /tmp/lvs/full.gds
# drop the physical-only cells (decap, fill, tap) from the layout as v2spice.py drops them from the schematic:
# the sky130 Netgen setup ignores the same classes, and they are ~95 % of the 13 M instances
cat > /tmp/lvs/strip.rb <<'RB'
ly = RBA::Layout.new
ly.read("/lvs/full.gds")
gone = []
ly.each_cell { |c| gone << c.cell_index if c.name =~ /^sky130_fd_sc_hd__(decap|fill|tapvpwrvgnd|tap)_/ }
n = 0
ly.each_cell { |c| c.each_inst { |i| n += 1 if gone.include?(i.cell_index) } } if false
gone.each { |ci| ly.delete_cell(ci) }
puts "removed #{gone.size} physical-only cells"
ly.write("/lvs/top.gds")
RB
docker run --rm -v /tmp/lvs:/lvs ghcr.io/librelane/librelane:3.0.17 klayout -b -r /lvs/strip.rb 2>&1 | grep -v "Pull\|Verif\|Download\|Digest\|Status\|Unable" | tail -3
mv /tmp/lvs/top.gds /tmp/lvs/$T.gds; rm -f /tmp/lvs/full.gds; ls -la /tmp/lvs/$T.gds
sudo fallocate -l 24G /mnt/swap_lvs && sudo chmod 600 /mnt/swap_lvs && sudo mkswap -q /mnt/swap_lvs && sudo swapon /mnt/swap_lvs || true
SW="-rd run_mode=deep -rd spice_net_names=true -rd spice_comments=false -rd scale=false -rd verbose=false -rd schematic_simplify=false -rd net_only=false -rd top_lvl_pins=true -rd combine=false -rd purge=false -rd purge_nets=false"
start=$(date +%s)
timeout ${LVS_TIMEOUT:-19000} docker run --rm -v /tmp/lvs:/lvs -v "$HOME/pdk:/pdk" -w /lvs ghcr.io/librelane/librelane:3.0.17 \
  klayout -b -r /lvs/deck.lvs -rd input=/lvs/$T.gds -rd report=/lvs/$T.lvsdb -rd schematic=/lvs/$T.spice -rd target_netlist=/lvs/$T.ext.cir -rd thr=4 $SW \
  > /tmp/lvs/lvs.log 2>&1 && echo "LVS EXIT 0" || echo "LVS EXIT $?"
echo "time $(( $(date +%s) - start )) s"
grep -vE "^\s*$" /tmp/lvs/lvs.log | tail -40
mkdir -p results/$CHIP && tail -60 /tmp/lvs/lvs.log > results/$CHIP/klvs_tail.log
