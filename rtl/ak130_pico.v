// AK130-Pico: one neural processor, time-multiplexed over all layers,
// two 1 kbyte SRAM macros (256 weight words, 512 potentials) and an SPI port. The smallest chip of the family
// (the counterpart of Akida Pico: a single engine, co-processor use).
//
// Registers (SPI 0x02 / 0x03):
//  0x00 CTRL    w  [3:0] n_layers, [8] init (self-clearing)
//  0x01 STATUS  r  [0] busy [1] done (sticky) [2] event overflow (sticky); any write clears
//  0x02 RESULT  r  [8:0] winner index, [31:15] winner value (potential + bias)
//  0x03 ID      r  0xA1300001
//  0x04 FRAMES  r  frames processed
//  0x05 CYCLES  r  clock cycles from end-of-frame event to result (last frame)
module ak130_pico #(parameter WA = 8, parameter PA = 9) (
    input  clk,
    input  rst_n,
    input  sck,
    input  csn,
    input  mosi,
    output miso,
    output irq,        // high when a result is ready (STATUS.done)
    output busy
);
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

    reg [3:0]  n_layers;
    reg        init, done, ovf;
    reg [31:0] frames, cycles, cyc_cnt;
    reg        timing;

    // one-entry event holding register
    reg        ev_valid;
    reg [22:0] ev_q;
    wire       in_ready;

    wire        w_re, p_re, p_we, frame_done, core_busy;
    wire [WA-1:0] w_addr;
    wire [PA-1:0] p_raddr, p_waddr;
    wire [31:0] w_rdata;
    wire [15:0] p_rdata, p_wdata;
    wire [8:0]  res_idx;
    wire [16:0] res_val;

    ak_core #(.PA(PA), .WA(WA)) u_core (
        .clk(clk), .rst(rst), .n_layers(n_layers), .init(init),
        .in_valid(ev_valid), .in_ready(in_ready), .in_eof(ev_q[22]),
        .in_x(ev_q[8:4]), .in_y(ev_q[13:9]), .in_c(ev_q[21:14]), .in_v(ev_q[3:0]),
        .out_valid(), .out_ready(1'b1), .out_eof(), .out_x(), .out_y(), .out_c(), .out_v(),
        .w_re(w_re), .w_addr(w_addr), .w_rdata(w_rdata),
        .p_re(p_re), .p_raddr(p_raddr), .p_rdata(p_rdata),
        .p_we(p_we), .p_waddr(p_waddr), .p_wdata(p_wdata),
        .frame_done(frame_done), .res_idx(res_idx), .res_val(res_val), .busy(core_busy),
        .learn_en(1'b0), .learn_label(8'd0), .lw_we(), .lw_addr(), .lw_wdata(), .learn_swapped()
    );

    ak_wmem #(.AW(WA)) u_wmem (
        .clk(clk), .we(mem_we), .waddr(mem_addr[WA-1:0]), .wdata(mem_wdata),
        .re(w_re), .raddr(w_addr), .rdata(w_rdata)
    );
    ak_pmem #(.AW(PA-1)) u_pmem (
        .clk(clk), .we(p_we), .waddr(p_waddr), .wdata(p_wdata),
        .re(p_re), .raddr(p_raddr), .rdata(p_rdata)
    );

    assign busy = core_busy | ev_valid;
    assign irq  = done;

    always @(*) begin
        case (reg_addr)
            8'h00:   reg_rdata = {28'b0, n_layers};
            8'h01:   reg_rdata = {29'b0, ovf, done, busy};
            8'h02:   reg_rdata = {res_val, 6'b0, res_idx};
            8'h03:   reg_rdata = 32'hA1300001;
            8'h04:   reg_rdata = frames;
            8'h05:   reg_rdata = cycles;
            default: reg_rdata = 32'd0;
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            n_layers <= 4'd1; init <= 1'b0; done <= 1'b0; ovf <= 1'b0;
            frames <= 0; cycles <= 0; cyc_cnt <= 0; timing <= 1'b0;
            ev_valid <= 1'b0; ev_q <= 0;
        end else begin
            init <= 1'b0;
            if (reg_we && reg_addr == 8'h00) begin
                n_layers <= reg_wdata[3:0];
                init     <= reg_wdata[8];
            end
            if (reg_we && reg_addr == 8'h01) begin done <= 1'b0; ovf <= 1'b0; end

            if (ev_valid && in_ready) ev_valid <= 1'b0;
            if (ev_push) begin
                if (ev_valid && !in_ready) ovf <= 1'b1;
                else begin ev_valid <= 1'b1; ev_q <= ev_data[22:0]; end
            end

            if (ev_valid && in_ready && ev_q[22]) begin timing <= 1'b1; cyc_cnt <= 0; done <= 1'b0; end
            else if (timing) cyc_cnt <= cyc_cnt + 32'd1;
            if (frame_done) begin
                done <= 1'b1; frames <= frames + 32'd1; cycles <= cyc_cnt; timing <= 1'b0;
            end
        end
    end
endmodule
