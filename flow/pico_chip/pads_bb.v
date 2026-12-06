// Black box of the sky130 general-purpose I/O pad (signal pins only; the
// supply rings are connected in the layout by flow/pico_chip/pad_ring.tcl).
(* blackbox *)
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
);
endmodule
