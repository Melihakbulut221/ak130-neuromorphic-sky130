# Pad ring of the AK130-Pico chip, placed directly through the database.
# The sky130 pads face the core with their y = 0 edge and the corner cell is
# a top-right corner, so: north row R0, west column R90, south row R180,
# east column R270; outer cell edges sit on the die boundary.
# (the flow sources this file inside a proc: run it at global scope)
uplevel #0 {
set block [ord::get_db_block]
set db    [ord::get_db]
set dbu   [$block getDbUnitsPerMicron]
set W [expr {[lindex $::env(DIE_AREA) 2] - [lindex $::env(DIE_AREA) 0]}]
set H [expr {[lindex $::env(DIE_AREA) 3] - [lindex $::env(DIE_AREA) 1]}]

proc um {v} { global dbu; return [expr {int(round($v * $dbu))}] }
proc master {name} {
    global db
    set m [$db findMaster $name]
    if { $m == "NULL" } { puts stderr "\[ERROR\] no master $name"; exit 1 }
    return $m
}
set fill_no 0
# place (creating it if it is not in the netlist) at lower-left (x, y) um
proc put {name mname orient x y} {
    global block
    set inst [$block findInst $name]
    if { $inst == "NULL" } { set inst [odb::dbInst_create $block [master $mname] $name] }
    $inst setOrient $orient
    $inst setLocation [um $x] [um $y]
    $inst setPlacementStatus FIRM
    return $inst
}
proc mw {mname} { global dbu; return [expr {double([[master $mname] getWidth]) / $dbu}] }
proc mh {mname} { global dbu; return [expr {double([[master $mname] getHeight]) / $dbu}] }

set P sky130_ef_io__
set kinds [dict create \
    gpio  ${P}gpiov2_pad_wrapped \
    vccd  ${P}vccd_lvc_clamped_pad  vssd  ${P}vssd_lvc_clamped_pad \
    vddio ${P}vddio_hvc_clamped_pad vssio ${P}vssio_hvc_clamped_pad \
    vdda  ${P}vdda_hvc_clamped_pad  vssa  ${P}vssa_hvc_clamped_pad]
set CORNER ${P}corner_pad
set cw [mw $CORNER]
set ch [mh $CORNER]

# rows: {instance kind} in the direction of increasing x (north, south) or y (west, east)
set rows [dict create \
    N {{u_pwr_vddio vddio} {u_pad_sck gpio} {u_pad_csn gpio} {u_pad_mosi gpio} {u_pwr_vssio vssio}} \
    S {{u_pwr_vccd0 vccd} {u_pad_clk gpio} {u_pad_rst_n gpio} {u_pad_miso gpio} {u_pwr_vssd0 vssd}} \
    W {{u_pwr_vssa vssa} {u_pad_irq gpio} {u_pwr_vccd1 vccd}} \
    E {{u_pwr_vdda vdda} {u_pad_busy gpio} {u_pwr_vssd1 vssd}}]

# corners (NE is the native orientation)
put u_corner_ne $CORNER R0   [expr {$W - $cw}] [expr {$H - $ch}]
put u_corner_nw $CORNER R90  0                 [expr {$H - $cw}]
put u_corner_sw $CORNER R180 0                 0
put u_corner_se $CORNER R270 [expr {$W - $ch}] 0
# free span of every row
set span [dict create \
    N [list $ch [expr {$W - $cw}]]  S [list $cw [expr {$W - $ch}]] \
    W [list $ch [expr {$H - $cw}]]  E [list $cw [expr {$H - $ch}]]]
set orient [dict create N R0 S R180 W R90 E R270]

proc put_row {side name mname pos} {
    global W H orient
    set w [mw $mname]; set h [mh $mname]
    switch $side {
        N { put $name $mname R0   $pos [expr {$H - $h}] }
        S { put $name $mname R180 $pos 0 }
        W { put $name $mname R90  0 $pos }
        E { put $name $mname R270 [expr {$W - $h}] $pos }
    }
}
proc fill {side from to first} {
    global fill_no P
    set pos $from
    set gap [expr {int(round($to - $from))}]
    if { $first && $gap >= 20 } {
        put_row $side ring_tie_$side ${P}connect_vcchib_vccd_and_vswitch_vddio_slice_20um $pos
        set pos [expr {$pos + 20}]; set gap [expr {$gap - 20}]
    }
    foreach s {20 10 5 1} {
        while { $gap >= $s } {
            put_row $side ring_fill_$fill_no ${P}com_bus_slice_${s}um $pos
            incr fill_no
            set pos [expr {$pos + $s}]; set gap [expr {$gap - $s}]
        }
    }
}
dict for {side pads} $rows {
    lassign [dict get $span $side] a b
    set total 0
    foreach p $pads { set total [expr {$total + [mw [dict get $kinds [lindex $p 1]]]}] }
    set gap [expr {int(floor(($b - $a - $total) / ([llength $pads] + 1)))}]
    set pos $a
    set first 1
    foreach p $pads {
        lassign $p name kind
        set m [dict get $kinds $kind]
        set start [expr {$pos + $gap}]
        fill $side $pos $start $first
        set first 0
        put_row $side $name $m $start
        set pos [expr {$start + [mw $m]}]
    }
    fill $side $pos $b 0
    puts "\[INFO\] $side row: [llength $pads] pads, gap $gap um"
}

# supply rings: connect every ring pin by name (the bond-pad pins *_PAD of the power pads
# are the same node inside the pad cell and are left out of the netlist)
proc net {name type} {
    global block
    set n [$block findNet $name]
    if { $n == "NULL" } { set n [odb::dbNet_create $block $name] }
    $n setSpecial
    $n setSigType $type
    return $n
}
set vpwr [lindex $::env(VDD_NETS) 0]
set vgnd [lindex $::env(GND_NETS) 0]
set ringmap [dict create \
    VCCD $vpwr VCCHIB $vpwr VSSD $vgnd \
    VDDIO VDDIO VSWITCH VDDIO VSSIO VSSIO \
    VDDA VDDA VSSA VSSA \
    VDDIO_Q VDDIO_Q VSSIO_Q VSSIO_Q AMUXBUS_A AMUXBUS_A AMUXBUS_B AMUXBUS_B]
set types [dict create VDDIO POWER VDDA POWER VDDIO_Q POWER VSSIO GROUND VSSA GROUND VSSIO_Q GROUND \
    AMUXBUS_A SIGNAL AMUXBUS_B SIGNAL]
dict set types $vpwr POWER
dict set types $vgnd GROUND
set npins 0
foreach inst [$block getInsts] {
    if { ![string match "sky130_ef_io__*" [[$inst getMaster] getName]] } { continue }
    foreach it [$inst getITerms] {
        set pn [[$it getMTerm] getName]
        if { [dict exists $ringmap $pn] } {
            set nn [dict get $ringmap $pn]
            $it connect [net $nn [dict get $types $nn]]
            incr npins
        }
    }
}
puts "\[INFO\] ring pins connected: $npins"

# top-level terminals on the bond pads
foreach p {clk rst_n sck csn mosi miso irq busy} {
    place_io_terminals u_pad_$p/PAD
}
puts "\[INFO\] pad ring done: [llength [$block getInsts]] instances"
}
