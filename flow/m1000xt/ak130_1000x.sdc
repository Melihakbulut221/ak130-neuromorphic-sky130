# AK130-1000X top-level constraints: LibreLane's base.sdc (clock, I/O delays, limits, derates) plus two exceptions.
if { [info exists ::env(FALLBACK_SDC)] } { source $::env(FALLBACK_SDC) } else { source $::env(SCRIPTS_DIR)/base.sdc }

# 1. Inputs that only reach two-flop synchronizers (SPI pins, GPIO inputs, the event-port handshakes) or the reset
#    synchronizer are asynchronous to clk: no setup/hold timing from them.  The event data pins are held stable by
#    the four-phase handshake while they are sampled, and the event outputs change only between handshakes.
set_false_path -from [get_ports {rst_n sck csn mosi gpio_in[*] ei_valid ei_data[*] eo_ready}]
set_false_path -to [get_ports {ei_ready eo_valid eo_data[*]}]

# 2. A node register read crosses the die twice (CPU/SPI address -> tile -> row OR -> CPU/SPI), ~66 ns at the slow
#    corner.  The RTL gives it two cycles after the node bus register (CPU wait states rd_wait in ak130_1000x.v,
#    LD_DELAY 2 in ak_spi.v), so paths that enter a tile at sel/reg_addr and leave at reg_rd are two-cycle paths.  Paths from the tile's own registers
#    to reg_rd stay single-cycle.
set rd_in  [get_pins {g_node*/sel g_node*/reg_addr*}]
set rd_out [get_pins {g_node*/reg_rd*}]
set_multicycle_path -setup 2 -through $rd_in -through $rd_out
set_multicycle_path -hold 1 -through $rd_in -through $rd_out
