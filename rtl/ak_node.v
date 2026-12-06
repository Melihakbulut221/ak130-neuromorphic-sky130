// AK130 node: four neural processors on the local event mesh, the last one
// with on-chip learning. The counterpart of one Akida node (4 NPUs).
// The memories are outside (ports w_*/p_*), so the node can be hardened as a
// logic-only macro and the SRAM macros placed next to it.
// Both event ports go through two-entry buffers: every handshake output is
// registered, so nodes can be wired to each other in any pattern.
//
// Bus (sel selects this node):
//  memory write: mem_we, mem_np = processor, mem_wa = word
//  registers:
//   0x00 CTRL   w  [3:0] init pulse per processor
//   0x01 STATUS r  [7:4] busy per processor
//   0x02 RESULT r  result of the processor chosen by RESSEL
//   0x08 ROUTE  rw local mesh routing (see ak_mesh.v)
//   0x09 RESSEL rw [1:0] processor whose frame-done is reported
//   0x0A LEARN  rw [8] learn enable [7:0] class label
//   0x0B SWAPPED r weights moved by the last learning step
//   0x10+i NLAY rw [3:0] layers run by processor i
//   0x20+i RES  r  result of processor i
module ak_node (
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
    output         fdone,
    output [3:0]   w_we,
    output [35:0]  w_waddr,
    output [127:0] w_wdata,
    output [3:0]   w_re,
    output [35:0]  w_raddr,
    input  [127:0] w_rdata,
    output [3:0]   p_we,
    output [39:0]  p_waddr,
    output [63:0]  p_wdata,
    output [3:0]   p_re,
    output [39:0]  p_raddr,
    input  [63:0]  p_rdata
);
    localparam N = 4;
    reg [N-1:0]   init;
    reg [4*N-1:0] nlay;
    reg [26:0]    route;
    reg [1:0]     ressel;
    reg [8:0]     learn;

    wire [4:0]   src_valid, src_ready, snk_valid, snk_ready;
    wire [114:0] src_data, snk_data;
    wire [N-1:0] nbusy, fd;
    wire [9*N-1:0]  res_idx;
    wire [17*N-1:0] res_val;
    wire [7:0]   swapped;

    ak_skid u_in (.clk(clk), .rst(rst), .i_valid(ei_valid), .i_ready(ei_ready), .i_data(ei_data),
                  .o_valid(src_valid[0]), .o_ready(src_ready[0]), .o_data(src_data[22:0]));
    ak_skid u_out (.clk(clk), .rst(rst), .i_valid(snk_valid[4]), .i_ready(snk_ready[4]), .i_data(snk_data[4*23 +: 23]),
                   .o_valid(eo_valid), .o_ready(eo_ready), .o_data(eo_data));

    ak_mesh u_mesh (.clk(clk), .rst(rst), .route(route),
        .src_valid(src_valid), .src_ready(src_ready), .src_data(src_data),
        .snk_valid(snk_valid), .snk_ready(snk_ready), .snk_data(snk_data));

    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : g_npu
            wire        lw_we;
            wire [8:0]  lw_addr;
            wire [31:0] lw_wdata;
            wire [22:0] din = snk_data[23*i +: 23];
            wire [4:0]  ox, oy;
            wire [7:0]  oc, sw;
            wire [3:0]  ov;
            wire        oeof;
            wire        wsel = sel & mem_we & (mem_np == i);
            ak_core #(.PA(10), .WA(9), .LEARN(i == N-1), .NIN(256)) u_core (
                .clk(clk), .rst(rst), .n_layers(nlay[4*i +: 4]), .init(init[i]),
                .in_valid(snk_valid[i]), .in_ready(snk_ready[i]), .in_eof(din[22]),
                .in_x(din[8:4]), .in_y(din[13:9]), .in_c(din[21:14]), .in_v(din[3:0]),
                .out_valid(src_valid[i+1]), .out_ready(src_ready[i+1]), .out_eof(oeof),
                .out_x(ox), .out_y(oy), .out_c(oc), .out_v(ov),
                .w_re(w_re[i]), .w_addr(w_raddr[9*i +: 9]), .w_rdata(w_rdata[32*i +: 32]),
                .p_re(p_re[i]), .p_raddr(p_raddr[10*i +: 10]), .p_rdata(p_rdata[16*i +: 16]),
                .p_we(p_we[i]), .p_waddr(p_waddr[10*i +: 10]), .p_wdata(p_wdata[16*i +: 16]),
                .frame_done(fd[i]), .res_idx(res_idx[9*i +: 9]), .res_val(res_val[17*i +: 17]),
                .busy(nbusy[i]),
                .learn_en(learn[8]), .learn_label(learn[7:0]),
                .lw_we(lw_we), .lw_addr(lw_addr), .lw_wdata(lw_wdata), .learn_swapped(sw)
            );
            assign src_data[23*(i+1) +: 23] = oeof ? {1'b1, 22'd0} : {1'b0, oc, oy, ox, ov};
            assign w_we[i]              = wsel | lw_we;
            assign w_waddr[9*i +: 9]    = lw_we ? lw_addr : mem_wa;
            assign w_wdata[32*i +: 32]  = lw_we ? lw_wdata : mem_wd;
            if (i == N-1) begin : g_sw
                assign swapped = sw;
            end
        end
    endgenerate

    assign busy  = (|nbusy) | src_valid[0] | eo_valid;
    assign fdone = fd[ressel];

    reg [31:0] rd;
    wire [1:0] ra = reg_addr[1:0];
    always @(*) begin
        casez (reg_addr)
            6'h01:   rd = {24'b0, nbusy, 4'b0};
            6'h02:   rd = {res_val[17*ressel +: 17], 6'b0, res_idx[9*ressel +: 9]};
            6'h08:   rd = {5'b0, route};
            6'h09:   rd = {30'b0, ressel};
            6'h0A:   rd = {23'b0, learn};
            6'h0B:   rd = {24'b0, swapped};
            6'b0100??: rd = {28'b0, nlay[4*ra +: 4]};
            6'b1000??: rd = {res_val[17*ra +: 17], 6'b0, res_idx[9*ra +: 9]};
            default: rd = 32'd0;
        endcase
    end
    assign reg_rd = sel ? rd : 32'd0;

    always @(posedge clk) begin
        if (rst) begin
            init <= 0; nlay <= {N{4'd1}}; route <= {27{1'b1}}; ressel <= 2'd0; learn <= 9'd0;
        end else begin
            init <= 0;
            if (sel && reg_we) begin
                casez (reg_addr)
                    6'h00: init <= reg_wd[N-1:0];
                    6'h08: route <= reg_wd[26:0];
                    6'h09: ressel <= reg_wd[1:0];
                    6'h0A: learn <= reg_wd[8:0];
                    6'b0100??: nlay[4*ra +: 4] <= reg_wd[3:0];
                    default: ;
                endcase
            end
        end
    end
endmodule

// Two-entry event buffer; i_ready and o_valid come straight from flip-flops.
module ak_skid (
    input             clk,
    input             rst,
    input             i_valid,
    output            i_ready,
    input      [22:0] i_data,
    output            o_valid,
    input             o_ready,
    output     [22:0] o_data
);
    reg [22:0] d0, d1;
    reg [1:0]  cnt;
    assign i_ready = (cnt != 2'd2);
    assign o_valid = (cnt != 2'd0);
    assign o_data  = d0;
    wire push = i_valid & i_ready;
    wire pop  = o_valid & o_ready;
    always @(posedge clk) begin
        if (rst) begin cnt <= 2'd0; d0 <= 23'd0; d1 <= 23'd0; end
        else begin
            if (pop) d0 <= d1;
            if (push) begin
                if (cnt == 2'd0 || (cnt == 2'd1 && pop)) d0 <= i_data;
                else d1 <= i_data;
            end
            cnt <= cnt + {1'b0, push} - {1'b0, pop};
        end
    end
endmodule
