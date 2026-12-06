// AK130-Pico as a complete chip: the core plus the sky130 I/O ring.
// Eight signal pads (sky130_ef_io__gpiov2_pad_wrapped) are instantiated here;
// the power pads, corners and ring fillers are physical only and are added by
// flow/pico_chip/pad_ring.tcl.
//
// Pad control follows the Caravel pad frame: the 3.3 V enables are tied to the
// pad's own TIE_HI_ESD / TIE_LO_ESD outputs (no power-on-reset cell here, so
// the pads are enabled as soon as the supplies are up).
//   input : DM = 001, OE_N = 1, INP_DIS = 0
//   output: DM = 110 (strong push-pull), OE_N = 0, INP_DIS = 1
module ak130_pico_chip (
    inout clk,
    inout rst_n,
    inout sck,
    inout csn,
    inout mosi,
    inout miso,
    inout irq,
    inout busy
);
    wire clk_c, rst_n_c, sck_c, csn_c, mosi_c, miso_c, irq_c, busy_c;

    ak130_pico u_core (
        .clk(clk_c), .rst_n(rst_n_c), .sck(sck_c), .csn(csn_c), .mosi(mosi_c),
        .miso(miso_c), .irq(irq_c), .busy(busy_c)
    );

`define AK_PAD_IN(NAME, PADW, CORE) \
    wire NAME``_hi, NAME``_lo; \
    (* keep *) sky130_ef_io__gpiov2_pad_wrapped NAME ( \
        .PAD(PADW), .IN(CORE), .IN_H(), .OUT(1'b0), .OE_N(1'b1), .INP_DIS(1'b0), \
        .DM(3'b001), .SLOW(1'b0), .VTRIP_SEL(1'b0), .IB_MODE_SEL(1'b0), \
        .HLD_OVR(1'b0), .ANALOG_EN(1'b0), .ANALOG_SEL(1'b0), .ANALOG_POL(1'b0), \
        .ENABLE_VDDIO(1'b1), .ENABLE_H(NAME``_hi), .HLD_H_N(NAME``_hi), .ENABLE_VDDA_H(NAME``_hi), \
        .ENABLE_INP_H(NAME``_lo), .ENABLE_VSWITCH_H(NAME``_lo), \
        .TIE_HI_ESD(NAME``_hi), .TIE_LO_ESD(NAME``_lo), \
        .PAD_A_NOESD_H(), .PAD_A_ESD_0_H(), .PAD_A_ESD_1_H() );

`define AK_PAD_OUT(NAME, PADW, CORE) \
    wire NAME``_hi, NAME``_lo; \
    (* keep *) sky130_ef_io__gpiov2_pad_wrapped NAME ( \
        .PAD(PADW), .IN(), .IN_H(), .OUT(CORE), .OE_N(1'b0), .INP_DIS(1'b1), \
        .DM(3'b110), .SLOW(1'b0), .VTRIP_SEL(1'b0), .IB_MODE_SEL(1'b0), \
        .HLD_OVR(1'b0), .ANALOG_EN(1'b0), .ANALOG_SEL(1'b0), .ANALOG_POL(1'b0), \
        .ENABLE_VDDIO(1'b1), .ENABLE_H(NAME``_hi), .HLD_H_N(NAME``_hi), .ENABLE_VDDA_H(NAME``_hi), \
        .ENABLE_INP_H(NAME``_lo), .ENABLE_VSWITCH_H(NAME``_lo), \
        .TIE_HI_ESD(NAME``_hi), .TIE_LO_ESD(NAME``_lo), \
        .PAD_A_NOESD_H(), .PAD_A_ESD_0_H(), .PAD_A_ESD_1_H() );

    `AK_PAD_IN (u_pad_clk,   clk,   clk_c)
    `AK_PAD_IN (u_pad_rst_n, rst_n, rst_n_c)
    `AK_PAD_IN (u_pad_sck,   sck,   sck_c)
    `AK_PAD_IN (u_pad_csn,   csn,   csn_c)
    `AK_PAD_IN (u_pad_mosi,  mosi,  mosi_c)
    `AK_PAD_OUT(u_pad_miso,  miso,  miso_c)
    `AK_PAD_OUT(u_pad_irq,   irq,   irq_c)
    `AK_PAD_OUT(u_pad_busy,  busy,  busy_c)
endmodule
