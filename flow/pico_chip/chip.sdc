# Constraints of the full chip. Same as LibreLane's base.sdc, except for the
# ports: they are bond pads, driven from the board, not by a standard cell.
create_clock [get_ports clk] -name clk -period $::env(CLOCK_PERIOD)
set io_delay [expr $::env(CLOCK_PERIOD) * $::env(IO_DELAY_CONSTRAINT) / 100]
set_max_fanout $::env(MAX_FANOUT_CONSTRAINT) [current_design]
set_max_transition $::env(MAX_TRANSITION_CONSTRAINT) [current_design]
set ins  [get_ports {rst_n sck csn mosi}]
set outs [get_ports {miso irq busy}]
set_input_delay  $io_delay -clock [get_clocks clk] $ins
set_output_delay $io_delay -clock [get_clocks clk] $outs
# board side: 2 ns edges into the pads, 5 pF on the output pads
set_input_transition 2.0 [get_ports {clk rst_n sck csn mosi}]
set_load 5.0 $outs
set_max_transition 6.0 [get_ports *]
set_clock_uncertainty $::env(CLOCK_UNCERTAINTY_CONSTRAINT) [get_clocks clk]
set_clock_transition $::env(CLOCK_TRANSITION_CONSTRAINT) [get_clocks clk]
set_timing_derate -early [expr 1 - $::env(TIME_DERATING_CONSTRAINT) / 100.0]
set_timing_derate -late  [expr 1 + $::env(TIME_DERATING_CONSTRAINT) / 100.0]
set_propagated_clock [all_clocks]
