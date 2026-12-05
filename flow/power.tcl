# Activity-based power of the routed design from the gate-level simulation VCD.
# Run inside the LibreLane container: openroad -exit flow/power.tcl  (env: PDK DESIGN CHIP SCOPE)
set pdk $::env(PDK)
set design $::env(DESIGN)
set chip $::env(CHIP)
read_liberty $pdk/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
foreach l [glob -nocomplain /work/flow/sramlib/*.lib] {
    if {[catch {read_liberty $l} err]} { puts "lib skipped: $l" }
}
read_verilog /work/flow/$chip/runs/ci/final/nl/$design.nl.v
link_design $design
set spef [glob -nocomplain /work/flow/$chip/runs/ci/final/spef/nom_*/*.spef /work/flow/$chip/runs/ci/final/spef/nom/*.spef]
if {[llength $spef]} { read_spef [lindex $spef 0] }
create_clock -name clk -period 50 [get_ports clk]
set vcd /work/build/gls/$chip.vcd
puts "== default activity"
report_power
if {[file exists $vcd]} {
    if {[catch {read_vcd -scope $::env(SCOPE) $vcd} err]} {
        puts "read_vcd failed: $err"
        if {[catch {read_power_activities -scope $::env(SCOPE) -vcd $vcd} err2]} { puts "read_power_activities failed: $err2" }
    }
    puts "== activity from gate-level simulation (TT 25C 1.8V)"
    report_power
}
