// Memories of the SRAM-based chips. With AK_SRAM_MACRO defined they are
// OpenRAM sky130 macros (512 x 32, one read/write port + one read port);
// otherwise the behavioural model with the same timing is used (simulation).

// 512 x 32 weight / descriptor memory
module ak_wmem (
    input         clk,
    input         we,
    input  [8:0]  waddr,
    input  [31:0] wdata,
    input         re,
    input  [8:0]  raddr,
    output [31:0] rdata
);
`ifdef AK_SRAM_MACRO
    wire [31:0] nc;
    sky130_sram_2kbyte_1rw1r_32x512_8 u_sram (
        .clk0(clk), .csb0(~we), .web0(1'b0), .wmask0(4'hF), .addr0(waddr), .din0(wdata), .dout0(nc),
        .clk1(clk), .csb1(~re), .addr1(raddr), .dout1(rdata)
    );
`else
    ak_ram #(.AW(9), .DW(32)) u_ram (.clk(clk), .we(we), .waddr(waddr), .wdata(wdata),
                                     .re(re), .raddr(raddr), .rdata(rdata));
`endif
endmodule

// 1024 x 16 potential memory: two potentials per 32-bit word, written with the byte mask
module ak_pmem (
    input         clk,
    input         we,
    input  [9:0]  waddr,
    input  [15:0] wdata,
    input         re,
    input  [9:0]  raddr,
    output [15:0] rdata
);
    reg half;
    always @(posedge clk) if (re) half <= raddr[0];
`ifdef AK_SRAM_MACRO
    wire [31:0] nc, q;
    sky130_sram_2kbyte_1rw1r_32x512_8 u_sram (
        .clk0(clk), .csb0(~we), .web0(1'b0), .wmask0(waddr[0] ? 4'b1100 : 4'b0011),
        .addr0(waddr[9:1]), .din0({wdata, wdata}), .dout0(nc),
        .clk1(clk), .csb1(~re), .addr1(raddr[9:1]), .dout1(q)
    );
    assign rdata = half ? q[31:16] : q[15:0];
`else
    ak_ram #(.AW(10), .DW(16)) u_ram (.clk(clk), .we(we), .waddr(waddr), .wdata(wdata),
                                      .re(re), .raddr(raddr), .rdata(rdata));
`endif
endmodule
