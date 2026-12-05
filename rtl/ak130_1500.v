// AK130-1500: four neural processors with SRAM memories on a configurable
// event mesh, driven over SPI. No CPU - the counterpart of the AKD1500
// co-processor. Events can also enter and leave on parallel ports, so
// several chips can be chained.
//
// Memory writes (SPI 0x01): address [15:12] = processor, [8:0] = word.
// Registers:
//  0x00 CTRL    w  [3:0] init pulse per processor
//  0x01 STATUS  r  [0] busy [1] done (sticky) [2] event overflow (sticky) [7:4] busy per processor
//  0x02 RESULT  r  result of the processor chosen by RESSEL
//  0x03 ID      r  0xA1301500
//  0x04 FRAMES  r  frames finished by the result processor
//  0x05 CYCLES  r  clock cycles from end-of-frame event in to result
//  0x08 ROUTE   rw 3 bits per mesh sink (see ak_mesh.v)
//  0x09 RESSEL  rw [1:0] processor whose frame-done raises irq
//  0x10+i NLAY  rw [3:0] layers run by processor i
//  0x20+i RES   r  result of processor i
module ak130_1500 (
    input         clk,
    input         rst_n,
    input         sck,
    input         csn,
    input         mosi,
    output        miso,
    output        irq,
    output        busy,
    output        in_rdy,        // the host may send the next event
    // parallel event input (alternative to SPI events)
    input         ei_valid,
    output        ei_ready,
    input  [22:0] ei_data,
    // parallel event output
    output        eo_valid,
    input         eo_ready,
    output [22:0] eo_data
);
    localparam N = 4;
    reg [1:0] rst_s;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) rst_s <= 2'b11; else rst_s <= {rst_s[0], 1'b0};
    wire rst = rst_s[1];

    wire        mem_we, reg_we, ev_push;
    wire [15:0] mem_addr;
    wire [31:0] mem_wdata, reg_wdata;
    wire [7:0]  reg_addr;
    wire [23:0] ev_data;
    reg  [31:0] reg_rdata;

    ak_spi u_spi (
        .clk(clk), .rst(rst), .sck(sck), .csn(csn), .mosi(mosi), .miso(miso),
        .mem_we(mem_we), .ram_we(), .mem_addr(mem_addr), .mem_wdata(mem_wdata),
        .reg_we(reg_we), .reg_addr(reg_addr), .reg_wdata(reg_wdata), .reg_rdata(reg_rdata),
        .ev_push(ev_push), .ev_data(ev_data)
    );

    reg [N-1:0]  init;
    reg [4*N-1:0] nlay;
    reg [26:0]   route;
    reg [1:0]    ressel;
    reg          done, ovf, timing;
    reg [31:0]   frames, cycles, cyc_cnt;
    reg          ev_valid;
    reg [22:0]   ev_q;

    wire [4:0]   src_valid, src_ready, snk_valid, snk_ready;
    wire [114:0] src_data, snk_data;
    wire [N-1:0] nbusy, fdone;
    wire [9*N-1:0]  res_idx;
    wire [17*N-1:0] res_val;

    // host source: SPI holding register first, else the parallel port
    assign src_valid[0]   = ev_valid | ei_valid;
    assign src_data[22:0] = ev_valid ? ev_q : ei_data;
    assign ei_ready       = src_ready[0] & ~ev_valid;
    wire   spi_take       = ev_valid & src_ready[0];
    assign in_rdy         = ~ev_valid;

    assign eo_valid     = snk_valid[4];
    assign eo_data      = snk_data[4*23 +: 23];
    assign snk_ready[4] = eo_ready;

    ak_mesh u_mesh (.clk(clk), .rst(rst), .route(route),
        .src_valid(src_valid), .src_ready(src_ready), .src_data(src_data),
        .snk_valid(snk_valid), .snk_ready(snk_ready), .snk_data(snk_data));

    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : g_npu
            wire        w_re, p_re, p_we;
            wire [8:0]  w_addr;
            wire [9:0]  p_raddr, p_waddr;
            wire [31:0] w_rdata;
            wire [15:0] p_rdata, p_wdata;
            wire [22:0] din = snk_data[23*i +: 23];
            wire [4:0]  ox, oy;
            wire [7:0]  oc;
            wire [3:0]  ov;
            wire        oeof;
            wire        wsel = mem_we & (mem_addr[15:12] == i);
            ak_core #(.PA(10), .WA(9)) u_core (
                .clk(clk), .rst(rst), .n_layers(nlay[4*i +: 4]), .init(init[i]),
                .in_valid(snk_valid[i]), .in_ready(snk_ready[i]), .in_eof(din[22]),
                .in_x(din[8:4]), .in_y(din[13:9]), .in_c(din[21:14]), .in_v(din[3:0]),
                .out_valid(src_valid[i+1]), .out_ready(src_ready[i+1]), .out_eof(oeof),
                .out_x(ox), .out_y(oy), .out_c(oc), .out_v(ov),
                .w_re(w_re), .w_addr(w_addr), .w_rdata(w_rdata),
                .p_re(p_re), .p_raddr(p_raddr), .p_rdata(p_rdata),
                .p_we(p_we), .p_waddr(p_waddr), .p_wdata(p_wdata),
                .frame_done(fdone[i]), .res_idx(res_idx[9*i +: 9]), .res_val(res_val[17*i +: 17]),
                .busy(nbusy[i]),
                .learn_en(1'b0), .learn_label(8'd0), .lw_we(), .lw_addr(), .lw_wdata(), .learn_swapped()
            );
            assign src_data[23*(i+1) +: 23] = oeof ? {1'b1, 22'd0} : {1'b0, oc, oy, ox, ov};
            ak_wmem #(.AW(9)) u_wmem (.clk(clk), .we(wsel), .waddr(mem_addr[8:0]), .wdata(mem_wdata),
                            .re(w_re), .raddr(w_addr), .rdata(w_rdata));
            ak_pmem #(.AW(9)) u_pmem (.clk(clk), .we(p_we), .waddr(p_waddr), .wdata(p_wdata),
                            .re(p_re), .raddr(p_raddr), .rdata(p_rdata));
        end
    endgenerate

    assign busy = (|nbusy) | ev_valid;
    assign irq  = done;

    wire [8:0]  r_idx = res_idx[9*ressel +: 9];
    wire [16:0] r_val = res_val[17*ressel +: 17];
    wire [1:0]  ra    = reg_addr[1:0];

    always @(*) begin
        casez (reg_addr)
            8'h01:   reg_rdata = {24'b0, nbusy, 1'b0, ovf, done, busy};
            8'h02:   reg_rdata = {r_val, 6'b0, r_idx};
            8'h03:   reg_rdata = 32'hA1301500;
            8'h04:   reg_rdata = frames;
            8'h05:   reg_rdata = cycles;
            8'h08:   reg_rdata = {5'b0, route};
            8'h09:   reg_rdata = {30'b0, ressel};
            8'b0001_00??: reg_rdata = {28'b0, nlay[4*ra +: 4]};
            8'b0010_00??: reg_rdata = {res_val[17*ra +: 17], 6'b0, res_idx[9*ra +: 9]};
            default: reg_rdata = 32'd0;
        endcase
    end

    wire eof_in = src_valid[0] & src_ready[0] & src_data[22];

    always @(posedge clk) begin
        if (rst) begin
            init <= 0; nlay <= {N{4'd1}}; route <= {27{1'b1}}; ressel <= 2'd0;
            done <= 1'b0; ovf <= 1'b0; timing <= 1'b0;
            frames <= 0; cycles <= 0; cyc_cnt <= 0; ev_valid <= 1'b0; ev_q <= 0;
        end else begin
            init <= 0;
            if (reg_we) begin
                if (reg_addr == 8'h00) init <= reg_wdata[N-1:0];
                if (reg_addr == 8'h01) begin done <= 1'b0; ovf <= 1'b0; end
                if (reg_addr == 8'h08) route <= reg_wdata[26:0];
                if (reg_addr == 8'h09) ressel <= reg_wdata[1:0];
                if (reg_addr[7:2] == 6'b000100) nlay[4*ra +: 4] <= reg_wdata[3:0];
            end
            if (spi_take) ev_valid <= 1'b0;
            if (ev_push) begin
                if (ev_valid && !spi_take) ovf <= 1'b1;
                else begin ev_valid <= 1'b1; ev_q <= ev_data[22:0]; end
            end
            if (eof_in) begin timing <= 1'b1; cyc_cnt <= 0; done <= 1'b0; end
            else if (timing) cyc_cnt <= cyc_cnt + 32'd1;
            if (fdone[ressel]) begin
                done <= 1'b1; frames <= frames + 32'd1; cycles <= cyc_cnt; timing <= 1'b0;
            end
        end
    end
endmodule
