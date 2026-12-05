// Memories of the chips. With AK_SRAM_MACRO defined they are OpenRAM sky130
// macros (one read/write port + one read port, 32-bit words, byte write
// mask); otherwise the behavioural model with the same timing is used
// (simulation). AW = 9 selects the 512-word macro, AW = 8 the 256-word one.

// weight / descriptor memory: 2^AW x 32
module ak_wmem #(parameter AW = 9) (
    input           clk,
    input           we,
    input  [AW-1:0] waddr,
    input  [31:0]   wdata,
    input           re,
    input  [AW-1:0] raddr,
    output [31:0]   rdata
);
`ifdef AK_SRAM_MACRO
    wire [31:0] nc;
    generate
        if (AW == 9) begin : g512
            sky130_sram_2kbyte_1rw1r_32x512_8 u_sram (
                .clk0(clk), .csb0(~we), .web0(1'b0), .wmask0(4'hF), .addr0(waddr), .din0(wdata), .dout0(nc),
                .clk1(clk), .csb1(~re), .addr1(raddr), .dout1(rdata));
        end else begin : g256
            sky130_sram_1kbyte_1rw1r_32x256_8 u_sram (
                .clk0(clk), .csb0(~we), .web0(1'b0), .wmask0(4'hF), .addr0(waddr), .din0(wdata), .dout0(nc),
                .clk1(clk), .csb1(~re), .addr1(raddr), .dout1(rdata));
        end
    endgenerate
`else
    ak_ram #(.AW(AW), .DW(32)) u_ram (.clk(clk), .we(we), .waddr(waddr), .wdata(wdata),
                                      .re(re), .raddr(raddr), .rdata(rdata));
`endif
endmodule

// potential memory: 2^(AW+1) x 16, two potentials per 32-bit word, written with the byte mask
module ak_pmem #(parameter AW = 9) (
    input           clk,
    input           we,
    input  [AW:0]   waddr,
    input  [15:0]   wdata,
    input           re,
    input  [AW:0]   raddr,
    output [15:0]   rdata
);
`ifdef AK_SRAM_MACRO
    // The upper address bit selects the half of the word, so that neighbouring
    // potentials are in different words: the accumulator writes potential n-1
    // while it reads potential n, and the two ports of the macro must not
    // touch the same word in the same cycle.
    reg half;
    always @(posedge clk) if (re) half <= raddr[AW];
    wire [31:0] nc, q;
    wire [3:0]  wm = waddr[AW] ? 4'b1100 : 4'b0011;
    generate
        if (AW == 9) begin : g512
            sky130_sram_2kbyte_1rw1r_32x512_8 u_sram (
                .clk0(clk), .csb0(~we), .web0(1'b0), .wmask0(wm),
                .addr0(waddr[AW-1:0]), .din0({wdata, wdata}), .dout0(nc),
                .clk1(clk), .csb1(~re), .addr1(raddr[AW-1:0]), .dout1(q));
        end else begin : g256
            sky130_sram_1kbyte_1rw1r_32x256_8 u_sram (
                .clk0(clk), .csb0(~we), .web0(1'b0), .wmask0(wm),
                .addr0(waddr[AW-1:0]), .din0({wdata, wdata}), .dout0(nc),
                .clk1(clk), .csb1(~re), .addr1(raddr[AW-1:0]), .dout1(q));
        end
    endgenerate
    assign rdata = half ? q[31:16] : q[15:0];
`else
    ak_ram #(.AW(AW+1), .DW(16)) u_ram (.clk(clk), .we(we), .waddr(waddr), .wdata(wdata),
                                        .re(re), .raddr(raddr), .rdata(rdata));
    // simulation check: the two ports of the macro never use one word in the same cycle
    integer collisions = 0;
    always @(posedge clk)
        if (we && re && waddr[AW-1:0] == raddr[AW-1:0]) begin
            collisions = collisions + 1;
            if (collisions <= 5) $display("PMEM-COLLISION %m: write %h read %h", waddr, raddr);
        end
`endif
endmodule

// CPU program/data memory: 1024 x 32 on two 512-word macros, byte write strobes
module ak_cpuram (
    input         clk,
    input         we,
    input  [3:0]  wstrb,
    input  [9:0]  waddr,
    input  [31:0] wdata,
    input         re,
    input  [9:0]  raddr,
    output [31:0] rdata
);
    reg hi;
    always @(posedge clk) if (re) hi <= raddr[9];
`ifdef AK_SRAM_MACRO
    wire [31:0] nc0, nc1, q0, q1;
    sky130_sram_2kbyte_1rw1r_32x512_8 u_sram0 (
        .clk0(clk), .csb0(~(we & ~waddr[9])), .web0(1'b0), .wmask0(wstrb), .addr0(waddr[8:0]), .din0(wdata), .dout0(nc0),
        .clk1(clk), .csb1(~(re & ~raddr[9])), .addr1(raddr[8:0]), .dout1(q0));
    sky130_sram_2kbyte_1rw1r_32x512_8 u_sram1 (
        .clk0(clk), .csb0(~(we & waddr[9])), .web0(1'b0), .wmask0(wstrb), .addr0(waddr[8:0]), .din0(wdata), .dout0(nc1),
        .clk1(clk), .csb1(~(re & raddr[9])), .addr1(raddr[8:0]), .dout1(q1));
    assign rdata = hi ? q1 : q0;
`else
    reg [31:0] mem [0:1023];
    reg [31:0] q;
    always @(posedge clk) begin
        if (we) begin
            if (wstrb[0]) mem[waddr][7:0]   <= wdata[7:0];
            if (wstrb[1]) mem[waddr][15:8]  <= wdata[15:8];
            if (wstrb[2]) mem[waddr][23:16] <= wdata[23:16];
            if (wstrb[3]) mem[waddr][31:24] <= wdata[31:24];
        end
        if (re) q <= mem[raddr];
    end
    assign rdata = q;
`endif
endmodule
