// AK130 tile: one node (four neural processors, ak_node.v) with its eight
// memories, a weight and a potential memory per processor. The 80-processor
// chip is built from 20 of these, hardened once as a macro: the SRAM buses
// stay inside the tile and only the shared bus and the event ports reach the
// top level. Ports are those of ak_node without the memory ports.
module ak_tile (
    input          clk,
    input          rst,
    input          sel,
    input          mem_we,
    input  [1:0]   mem_np,
    input  [8:0]   mem_wa,
    input  [31:0]  mem_wd,
    input          reg_we,
    input  [5:0]   reg_addr,
    input  [31:0]  reg_wd,
    output [31:0]  reg_rd,
    input          ei_valid,
    output         ei_ready,
    input  [22:0]  ei_data,
    output         eo_valid,
    input          eo_ready,
    output [22:0]  eo_data,
    output         busy,
    output         fdone
);
    wire [3:0]   w_we, w_re, p_we, p_re;
    wire [35:0]  w_waddr, w_raddr;
    wire [127:0] w_wdata, w_rdata;
    wire [39:0]  p_waddr, p_raddr;
    wire [63:0]  p_wdata, p_rdata;

    ak_node u_node (
        .clk(clk), .rst(rst), .sel(sel),
        .mem_we(mem_we), .mem_np(mem_np), .mem_wa(mem_wa), .mem_wd(mem_wd),
        .reg_we(reg_we), .reg_addr(reg_addr), .reg_wd(reg_wd), .reg_rd(reg_rd),
        .ei_valid(ei_valid), .ei_ready(ei_ready), .ei_data(ei_data),
        .eo_valid(eo_valid), .eo_ready(eo_ready), .eo_data(eo_data),
        .busy(busy), .fdone(fdone),
        .w0_we(w_we[0]), .w0_waddr(w_waddr[0 +: 9]), .w0_wdata(w_wdata[0 +: 32]), .w0_re(w_re[0]), .w0_raddr(w_raddr[0 +: 9]), .w0_rdata(w_rdata[0 +: 32]),
        .p0_we(p_we[0]), .p0_waddr(p_waddr[0 +: 10]), .p0_wdata(p_wdata[0 +: 16]), .p0_re(p_re[0]), .p0_raddr(p_raddr[0 +: 10]), .p0_rdata(p_rdata[0 +: 16]),
        .w1_we(w_we[1]), .w1_waddr(w_waddr[9 +: 9]), .w1_wdata(w_wdata[32 +: 32]), .w1_re(w_re[1]), .w1_raddr(w_raddr[9 +: 9]), .w1_rdata(w_rdata[32 +: 32]),
        .p1_we(p_we[1]), .p1_waddr(p_waddr[10 +: 10]), .p1_wdata(p_wdata[16 +: 16]), .p1_re(p_re[1]), .p1_raddr(p_raddr[10 +: 10]), .p1_rdata(p_rdata[16 +: 16]),
        .w2_we(w_we[2]), .w2_waddr(w_waddr[18 +: 9]), .w2_wdata(w_wdata[64 +: 32]), .w2_re(w_re[2]), .w2_raddr(w_raddr[18 +: 9]), .w2_rdata(w_rdata[64 +: 32]),
        .p2_we(p_we[2]), .p2_waddr(p_waddr[20 +: 10]), .p2_wdata(p_wdata[32 +: 16]), .p2_re(p_re[2]), .p2_raddr(p_raddr[20 +: 10]), .p2_rdata(p_rdata[32 +: 16]),
        .w3_we(w_we[3]), .w3_waddr(w_waddr[27 +: 9]), .w3_wdata(w_wdata[96 +: 32]), .w3_re(w_re[3]), .w3_raddr(w_raddr[27 +: 9]), .w3_rdata(w_rdata[96 +: 32]),
        .p3_we(p_we[3]), .p3_waddr(p_waddr[30 +: 10]), .p3_wdata(p_wdata[48 +: 16]), .p3_re(p_re[3]), .p3_raddr(p_raddr[30 +: 10]), .p3_rdata(p_rdata[48 +: 16])
    );

    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : g_m
            ak_wmem #(.AW(9)) u_wmem (.clk(clk), .we(w_we[i]), .waddr(w_waddr[9*i +: 9]), .wdata(w_wdata[32*i +: 32]),
                                      .re(w_re[i]), .raddr(w_raddr[9*i +: 9]), .rdata(w_rdata[32*i +: 32]));
            ak_pmem #(.AW(9)) u_pmem (.clk(clk), .we(p_we[i]), .waddr(p_waddr[10*i +: 10]), .wdata(p_wdata[16*i +: 16]),
                                      .re(p_re[i]), .raddr(p_raddr[10*i +: 10]), .rdata(p_rdata[16*i +: 16]));
        end
    endgenerate
endmodule
