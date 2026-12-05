// Simple behavioural pad for gate-level simulation, and a shim that gives the
// chip top the port list of the core so the core test benches can drive it.
module sky130_ef_io__gpiov2_pad_wrapped (
    inout  PAD,
    output IN, output IN_H,
    input  OUT, input OE_N, input INP_DIS,
    input  [2:0] DM,
    input  SLOW, input VTRIP_SEL, input IB_MODE_SEL, input HLD_OVR,
    input  ANALOG_EN, input ANALOG_SEL, input ANALOG_POL,
    input  ENABLE_VDDIO, input ENABLE_H, input HLD_H_N, input ENABLE_VDDA_H,
    input  ENABLE_INP_H, input ENABLE_VSWITCH_H,
    output TIE_HI_ESD, output TIE_LO_ESD,
    inout  PAD_A_NOESD_H, inout PAD_A_ESD_0_H, inout PAD_A_ESD_1_H
`ifdef USE_POWER_PINS
    , inout VCCD, inout VCCHIB, inout VDDA, inout VDDIO, inout VDDIO_Q, inout VSSA, inout VSSD,
      inout VSSIO, inout VSSIO_Q, inout VSWITCH, inout AMUXBUS_A, inout AMUXBUS_B
`endif
);
    assign TIE_HI_ESD = 1'b1;
    assign TIE_LO_ESD = 1'b0;
    wire en = ENABLE_H & ENABLE_VDDIO;
    assign PAD  = (en & ~OE_N & (DM == 3'b110)) ? OUT : 1'bz;
    assign IN   = (en & ~INP_DIS) ? PAD : 1'b0;
    assign IN_H = IN;
endmodule

module ak130_pico (input clk, input rst_n, input sck, input csn, input mosi,
                   output miso, output irq, output busy);
    ak130_pico_chip chip (.clk(clk), .rst_n(rst_n), .sck(sck), .csn(csn), .mosi(mosi),
                          .miso(miso), .irq(irq), .busy(busy));
endmodule
