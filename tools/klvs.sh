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
V2S_ABSTRACT=1 python3 tools/v2spice.py $PNL $T $P/libs.ref/sky130_fd_sc_hd/cdl/sky130_fd_sc_hd.cdl flow/sram_bb.v flow/$CHIP/tile_bb.v > /tmp/$T.spice
if [ -n "$KLVS_MUTATE" ]; then
  # self-check: swap the first and last net of one gate in the schematic; LVS has to fail
  python3 - /tmp/$T.spice <<'PY'
import sys
p = sys.argv[1]; L = open(p).read().split("\n")
for k, l in enumerate(L):
    w = l.split()
    if w and w[0].startswith("X") and w[-1].startswith("sky130_fd_sc_hd__a21o") and len(w) >= 6:
        w[1], w[-2] = w[-2], w[1]; L[k] = " ".join(w); print("mutated:", l, "->", L[k]); break
else:
    print("mutated: nothing")
open(p, "w").write("\n".join(L))
PY
fi
head -c 600 /tmp/$T.spice; echo; wc -l /tmp/$T.spice
mkdir -p /tmp/lvs && cp $P/libs.tech/klayout/lvs/sky130.lvs /tmp/lvs/deck.lvs
# the macros are blank circuits: only their pins take part in the comparison
sed -i 's/^#=== COMPARE ===/blank_circuit("ak_tile")\nblank_circuit("sky130_sram_*")\nblank_circuit("sky130_fd_sc_hd__*")\nblank_circuit("AK_TILE")\nblank_circuit("SKY130_SRAM_*")\nblank_circuit("SKY130_FD_SC_HD__*")\n#=== COMPARE ===/' /tmp/lvs/deck.lvs
grep -n "blank_circuit" /tmp/lvs/deck.lvs
cp /tmp/$T.spice /tmp/lvs/; cp $GDS /tmp/lvs/full.gds
# Cell-level LVS (what LibreLane's Netgen run does from DEF + LEF): the standard cells, the tiles and the SRAM
# macros are black boxes, each LVS-clean in its own flow.  On the layout side every cell loses the device layers
# (wells, diffusion, tap, MIM): only li1..met5 connectivity and the pin labels stay.  Decap, fill and tap
# cells go entirely (no signal pins; the sky130 Netgen setup ignores them too).  A device-level run of the full die
# did not finish in 6 h, even with decap and fill removed (runs 50538888699, 50570339735).
cat > /tmp/lvs/strip.rb <<'RB'
ly = RBA::Layout.new
ly.read("/lvs/full.gds")
gone = []
ly.each_cell { |c| gone << c.cell_index if c.name =~ /^sky130_fd_sc_hd__(decap|fill|tapvpwrvgnd|tap)_/ }
gone.each { |ci| ly.delete_cell(ci) }
dev = []
ly.layer_indexes.each do |li|
  i = ly.get_info(li)
  # poly (66/20) and npc (95) stay: without diffusion they form no transistor, and some cells join the two halves
  # of a pin through poly (a31oi_2 showed an extra unnamed pin without it)
  dev << li if [64, 65, 89, 97, 75, 78, 125, 93, 94, 86, 79].include?(i.layer) || (i.layer == 66 && ![44, 20].include?(i.datatype))
end
dev.each { |li| ly.clear_layer(li) }
# conb_1 ties HI and LO to the rails through poly resistors: without the resistor marker that poly would short LO to VGND
poly = ly.find_layer(66, 20)
ly.each_cell { |c| c.shapes(poly).clear if c.name =~ /^sky130_fd_sc_hd__conb_/ } if poly
# the cells carry their pin names as texts on the pin purpose (N/16); the deck reads labels from N/5 only, so the
# black-box pins would stay unnamed (nc_1, nc_2 ...) and could not be matched by name
nt = 0
(67..72).each do |ln|
  tgt = ly.layer(ln, 5)
  ly.layer_indexes.each do |li|
    i = ly.get_info(li)
    next unless i.layer == ln && i.datatype != 5
    ly.each_cell { |c| c.shapes(li).each { |sh| if sh.is_text? then c.shapes(tgt).insert(sh.text); nt += 1 end } }
  end
end
puts "copied #{nt} pin texts to the label layers"
puts "removed #{gone.size} physical-only cells, cleared #{dev.size} device layers"
ly.write("/lvs/top.gds")
RB
docker run --rm -v /tmp/lvs:/lvs ghcr.io/librelane/librelane:3.0.17 klayout -b -r /lvs/strip.rb 2>&1 | grep -v "Pull\|Verif\|Download\|Digest\|Status\|Unable" | tail -3
mv /tmp/lvs/top.gds /tmp/lvs/$T.gds; rm -f /tmp/lvs/full.gds; ls -la /tmp/lvs/$T.gds
sudo fallocate -l 24G /mnt/swap_lvs && sudo chmod 600 /mnt/swap_lvs && sudo mkswap -q /mnt/swap_lvs && sudo swapon /mnt/swap_lvs || true
SW="-rd run_mode=deep -rd spice_net_names=true -rd spice_comments=false -rd scale=false -rd verbose=true -rd schematic_simplify=false -rd net_only=false -rd top_lvl_pins=true -rd combine=false -rd purge=false -rd purge_nets=false"
start=$(date +%s)
timeout ${LVS_TIMEOUT:-16000} docker run --rm -v /tmp/lvs:/lvs -v "$HOME/pdk:/pdk" -w /lvs ghcr.io/librelane/librelane:3.0.17 \
  klayout -b -r /lvs/deck.lvs -rd input=/lvs/$T.gds -rd report=/lvs/$T.lvsdb -rd schematic=/lvs/$T.spice -rd target_netlist=/lvs/$T.ext.cir -rd thr=4 $SW \
  > /tmp/lvs/lvs.log 2>&1 && echo "LVS EXIT 0" || echo "LVS EXIT $?"
echo "time $(( $(date +%s) - start )) s"
grep -vE "^\s*$" /tmp/lvs/lvs.log | grep -v "Extracting\|Starting" | tail -15
cp tools/lvsdb_summary.rb /tmp/lvs/
docker run --rm -v /tmp/lvs:/lvs ghcr.io/librelane/librelane:3.0.17 klayout -b -r /lvs/lvsdb_summary.rb -rd db=/lvs/$T.lvsdb 2>&1 | cut -c1-220 | head -80
grep -c "" /tmp/lvs/$T.ext.cir 2>/dev/null; grep -m3 "^.SUBCKT ak130\|^\.subckt ak130" /tmp/lvs/$T.ext.cir | cut -c1-600
echo "--- ext.cir"; grep -c "^.SUBCKT" /tmp/lvs/$T.ext.cir; grep "^.SUBCKT" /tmp/lvs/$T.ext.cir | cut -c1-160 | head -8; grep -m3 -i "a21o_2" /tmp/lvs/$T.ext.cir | cut -c1-200
echo "--- a31oi_2 in the layout netlist"; awk '/^.SUBCKT sky130_fd_sc_hd__a31oi_2 /,/^.ENDS/' /tmp/lvs/$T.ext.cir | head -5
grep -m3 "sky130_fd_sc_hd__a31oi_2$" /tmp/lvs/$T.ext.cir; grep -m3 -i "sky130_fd_sc_hd__a31oi_2$" /tmp/lvs/$T.spice
echo "--- lvsdb"; head -c 3000 /tmp/lvs/$T.lvsdb; echo; grep -n -m6 -i "a21o_2" /tmp/lvs/$T.lvsdb | cut -c1-300
mkdir -p results/$CHIP && tail -60 /tmp/lvs/lvs.log > results/$CHIP/klvs_tail.log
