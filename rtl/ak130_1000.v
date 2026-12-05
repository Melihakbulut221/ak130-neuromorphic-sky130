// AK130-1000: system-on-chip. A RISC-V CPU (PicoRV32) runs the application
// firmware; four neural processors sit on the event mesh; the last one can
// learn on-chip. The counterpart of the AKD1000 (Cortex-M4 + NPU mesh +
// edge learning), scaled to what fits a 130 nm die.
//
// The SPI port is the boot/debug port: it loads the CPU program memory
// (0x05) and can reach every register and neural memory like on AK130-1500.
//
// CPU address map
//   0x0000_0000  4 KB program/data RAM
//   0x1000_0000 + 4*r   registers (below)
//   0x2000_0000 + (processor << 14) + 4*word   neural memories (write only)
//
// Registers (r = SPI register address)
//   0x00 CTRL    w  [3:0] init pulse per processor
//   0x01 STATUS  r  [0] busy [1] done [2] event overflow [7:4] busy per processor; write clears done/overflow
//   0x02 RESULT  r  result of the processor chosen by RESSEL
//   0x03 ID      r  0xA1301000
//   0x04 FRAMES  r     0x05 CYCLES r
//   0x08 ROUTE   rw mesh routing      0x09 RESSEL rw
//   0x0A LEARN   rw [8] learn enable [7:0] class label
//   0x0B SWAPPED r  weights moved by the last learning step
//   0x0C CPUCTL  rw [0] run (0 = CPU held in reset)
//   0x10+i NLAY  rw     0x20+i RES r
//   0x30 MBOX    host writes, CPU reads (read clears MBOXSTAT)
//   0x31 MBOXSTAT r [0] word waiting
//   0x32 OUT0    CPU writes (raises irq), host reads     0x33 OUT1
//   0x35 OUTACK  w  clears irq
//   0x40 EVENT   w push event / r [0] ready      0x41 UART w data / r [0] busy
//   0x42 UARTDIV rw   0x43 GPIO out rw   0x44 GPIO in r   0x45 TIMER r
module ak130_1000 (
    input         clk,
    input         rst_n,
    input         sck,
    input         csn,
    input         mosi,
    output        miso,
    output        irq,
    output        busy,
    output        host_rdy,      // mailbox empty: the host may write the next word
    output        uart_tx,
    output [7:0]  gpio_out,
    input  [7:0]  gpio_in,
    input         ei_valid,
    output        ei_ready,
    input  [22:0] ei_data,
    output        eo_valid,
    input         eo_ready,
    output [22:0] eo_data
);
    localparam N = 4;
    reg [1:0] rst_s;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) rst_s <= 2'b11; else rst_s <= {rst_s[0], 1'b0};
    wire rst = rst_s[1];

    // ------------------------------------------------------------ SPI port
    wire        s_mem_we, s_ram_we, s_reg_we, s_ev_push;
    wire [15:0] s_addr;
    wire [31:0] s_wdata, s_reg_wdata;
    wire [7:0]  s_reg_addr;
    wire [23:0] s_ev_data;
    reg  [31:0] s_reg_rdata;

    ak_spi u_spi (
        .clk(clk), .rst(rst), .sck(sck), .csn(csn), .mosi(mosi), .miso(miso),
        .mem_we(s_mem_we), .ram_we(s_ram_we), .mem_addr(s_addr), .mem_wdata(s_wdata),
        .reg_we(s_reg_we), .reg_addr(s_reg_addr), .reg_wdata(s_reg_wdata), .reg_rdata(s_reg_rdata),
        .ev_push(s_ev_push), .ev_data(s_ev_data)
    );

    // ------------------------------------------------------------ CPU
    reg         cpu_run;
    wire        c_valid, c_instr;
    wire [31:0] c_addr, c_wdata;
    wire [3:0]  c_wstrb;
    reg         ram_ack, per_ack;
    reg  [31:0] per_rdata;
    wire [31:0] ram_rdata;
    wire        c_ready = ram_ack | per_ack;
    wire [31:0] c_rdata = ram_ack ? ram_rdata : per_rdata;
    wire        trap;

    picorv32 #(
        .ENABLE_COUNTERS(0), .ENABLE_COUNTERS64(0), .ENABLE_REGS_16_31(1), .ENABLE_REGS_DUALPORT(1),
        .LATCHED_MEM_RDATA(0), .TWO_STAGE_SHIFT(1), .BARREL_SHIFTER(0), .TWO_CYCLE_COMPARE(0),
        .TWO_CYCLE_ALU(0), .COMPRESSED_ISA(0), .CATCH_MISALIGN(0), .CATCH_ILLINSN(0),
        .ENABLE_MUL(0), .ENABLE_DIV(0), .ENABLE_IRQ(0), .ENABLE_TRACE(0),
        .PROGADDR_RESET(32'h0000_0000), .STACKADDR(32'h0000_1000)
    ) u_cpu (
        .clk(clk), .resetn(~rst & cpu_run), .trap(trap),
        .mem_valid(c_valid), .mem_instr(c_instr), .mem_ready(c_ready),
        .mem_addr(c_addr), .mem_wdata(c_wdata), .mem_wstrb(c_wstrb), .mem_rdata(c_rdata),
        .mem_la_read(), .mem_la_write(), .mem_la_addr(), .mem_la_wdata(), .mem_la_wstrb(),
        .pcpi_valid(), .pcpi_insn(), .pcpi_rs1(), .pcpi_rs2(),
        .pcpi_wr(1'b0), .pcpi_rd(32'd0), .pcpi_wait(1'b0), .pcpi_ready(1'b0),
        .irq(32'd0), .eoi(),
        .trace_valid(), .trace_data()
    );

    wire ram_sel = c_valid & (c_addr[31:28] == 4'h0);
    wire per_sel = c_valid & (c_addr[31:28] == 4'h1);
    wire nm_sel  = c_valid & (c_addr[31:28] == 4'h2);
    wire oth_sel = c_valid & (c_addr[31:28] != 4'h0);
    wire ram_go  = ram_sel & ~ram_ack;
    wire per_go  = oth_sel & ~per_ack;
    wire c_wr    = |c_wstrb;

    ak_cpuram u_ram (
        .clk(clk),
        .we(s_ram_we | (ram_go & c_wr)),
        .wstrb(s_ram_we ? 4'hF : c_wstrb),
        .waddr(s_ram_we ? s_addr[9:0] : c_addr[11:2]),
        .wdata(s_ram_we ? s_wdata : c_wdata),
        .re(ram_go & ~c_wr), .raddr(c_addr[11:2]), .rdata(ram_rdata)
    );

    // ------------------------------------------------------------ shared register bus
    wire        c_reg_we = per_go & per_sel & c_wr;
    wire        c_reg_rd = per_go & per_sel & ~c_wr;
    // the CPU has priority on the shared registers; the host-side registers
    // (MBOX, OUTACK, CPUCTL) are written from SPI independently
    wire        reg_we   = s_reg_we | c_reg_we;
    wire [7:0]  reg_addr = c_reg_we ? c_addr[9:2] : s_reg_addr;
    wire [31:0] reg_wdata = c_reg_we ? c_wdata : s_reg_wdata;
    wire        mem_we   = s_mem_we | (per_go & nm_sel & c_wr);
    wire [3:0]  mem_np   = s_mem_we ? s_addr[15:12] : c_addr[17:14];
    wire [8:0]  mem_wa   = s_mem_we ? s_addr[8:0] : c_addr[10:2];
    wire [31:0] mem_wd   = s_mem_we ? s_wdata : c_wdata;

    reg [N-1:0]   init;
    reg [4*N-1:0] nlay;
    reg [26:0]    route;
    reg [1:0]     ressel;
    reg [8:0]     learn;
    reg           done, ovf, timing;
    reg [31:0]    frames, cycles, cyc_cnt, timer;
    reg           ev_valid;
    reg [22:0]    ev_q;
    reg [31:0]    mbox, out0, out1;
    reg           mbox_valid, out_flag;
    reg [15:0]    uart_div, uart_cnt;
    reg [9:0]     uart_sh;
    reg [3:0]     uart_bits;
    reg [7:0]     gpo;
    reg [7:0]     gpi_s;

    wire [4:0]   src_valid, src_ready, snk_valid, snk_ready;
    wire [114:0] src_data, snk_data;
    wire [N-1:0] nbusy, fdone;
    wire [9*N-1:0]  res_idx;
    wire [17*N-1:0] res_val;
    wire [7:0]   swapped;

    assign src_valid[0]   = ev_valid | ei_valid;
    assign src_data[22:0] = ev_valid ? ev_q : ei_data;
    assign ei_ready       = src_ready[0] & ~ev_valid;
    wire   ev_take        = ev_valid & src_ready[0];

    assign eo_valid     = snk_valid[4];
    assign eo_data      = snk_data[4*23 +: 23];
    assign snk_ready[4] = eo_ready;

    ak_mesh u_mesh (.clk(clk), .rst(rst), .route(route),
        .src_valid(src_valid), .src_ready(src_ready), .src_data(src_data),
        .snk_valid(snk_valid), .snk_ready(snk_ready), .snk_data(snk_data));

    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : g_npu
            wire        w_re, p_re, p_we, lw_we;
            wire [8:0]  w_addr, lw_addr;
            wire [9:0]  p_raddr, p_waddr;
            wire [31:0] w_rdata, lw_wdata;
            wire [15:0] p_rdata, p_wdata;
            wire [22:0] din = snk_data[23*i +: 23];
            wire [4:0]  ox, oy;
            wire [7:0]  oc, sw;
            wire [3:0]  ov;
            wire        oeof;
            wire        wsel = mem_we & (mem_np == i);
            ak_core #(.PA(10), .WA(9), .LEARN(i == N-1), .NIN(256)) u_core (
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
                .learn_en(learn[8]), .learn_label(learn[7:0]),
                .lw_we(lw_we), .lw_addr(lw_addr), .lw_wdata(lw_wdata), .learn_swapped(sw)
            );
            assign src_data[23*(i+1) +: 23] = oeof ? {1'b1, 22'd0} : {1'b0, oc, oy, ox, ov};
            ak_wmem #(.AW(9)) u_wmem (.clk(clk), .we(wsel | lw_we),
                            .waddr(lw_we ? lw_addr : mem_wa), .wdata(lw_we ? lw_wdata : mem_wd),
                            .re(w_re), .raddr(w_addr), .rdata(w_rdata));
            ak_pmem #(.AW(9)) u_pmem (.clk(clk), .we(p_we), .waddr(p_waddr), .wdata(p_wdata),
                            .re(p_re), .raddr(p_raddr), .rdata(p_rdata));
            if (i == N-1) begin : g_sw
                assign swapped = sw;
            end
        end
    endgenerate

    assign busy     = (|nbusy) | ev_valid;
    assign irq      = out_flag;
    assign host_rdy = ~mbox_valid;
    assign gpio_out = gpo;
    wire   uart_busy = (uart_bits != 4'd0);
    assign uart_tx  = uart_busy ? uart_sh[0] : 1'b1;

    function [31:0] rdmux(input [7:0] a);
        begin
            casez (a)
                8'h01:   rdmux = {24'b0, nbusy, 1'b0, ovf, done, busy};
                8'h02:   rdmux = {res_val[17*ressel +: 17], 6'b0, res_idx[9*ressel +: 9]};
                8'h03:   rdmux = 32'hA1301000;
                8'h04:   rdmux = frames;
                8'h05:   rdmux = cycles;
                8'h08:   rdmux = {5'b0, route};
                8'h09:   rdmux = {30'b0, ressel};
                8'h0A:   rdmux = {23'b0, learn};
                8'h0B:   rdmux = {24'b0, swapped};
                8'h0C:   rdmux = {31'b0, cpu_run};
                8'b0001_00??: rdmux = {28'b0, nlay[4*a[1:0] +: 4]};
                8'b0010_00??: rdmux = {res_val[17*a[1:0] +: 17], 6'b0, res_idx[9*a[1:0] +: 9]};
                8'h30:   rdmux = mbox;
                8'h31:   rdmux = {31'b0, mbox_valid};
                8'h32:   rdmux = out0;
                8'h33:   rdmux = out1;
                8'h40:   rdmux = {31'b0, ~ev_valid};
                8'h41:   rdmux = {31'b0, uart_busy};
                8'h42:   rdmux = {16'b0, uart_div};
                8'h43:   rdmux = {24'b0, gpo};
                8'h44:   rdmux = {24'b0, gpi_s};
                8'h45:   rdmux = timer;
                default: rdmux = 32'd0;
            endcase
        end
    endfunction

    always @(*) s_reg_rdata = rdmux(s_reg_addr);

    wire eof_in = src_valid[0] & src_ready[0] & src_data[22];
    wire ev_wr  = s_ev_push | (c_reg_we & (c_addr[9:2] == 8'h40));

    always @(posedge clk) begin
        if (rst) begin
            init <= 0; nlay <= {N{4'd1}}; route <= {27{1'b1}}; ressel <= 2'd0; learn <= 9'd0;
            done <= 1'b0; ovf <= 1'b0; timing <= 1'b0; cpu_run <= 1'b0;
            frames <= 0; cycles <= 0; cyc_cnt <= 0; timer <= 0; ev_valid <= 1'b0; ev_q <= 0;
            mbox <= 0; out0 <= 0; out1 <= 0; mbox_valid <= 1'b0; out_flag <= 1'b0;
            uart_div <= 16'd8; uart_cnt <= 0; uart_sh <= 10'h3FF; uart_bits <= 0; gpo <= 0; gpi_s <= 0;
            ram_ack <= 1'b0; per_ack <= 1'b0; per_rdata <= 0;
        end else begin
            init <= 0;
            timer <= timer + 32'd1;
            gpi_s <= gpio_in;
            ram_ack <= ram_go;
            per_ack <= per_go;
            if (per_go) per_rdata <= rdmux(c_addr[9:2]);
            if (c_reg_rd && c_addr[9:2] == 8'h30) mbox_valid <= 1'b0;

            if (reg_we) begin
                case (reg_addr)
                    8'h00: init <= reg_wdata[N-1:0];
                    8'h01: begin done <= 1'b0; ovf <= 1'b0; end
                    8'h08: route <= reg_wdata[26:0];
                    8'h09: ressel <= reg_wdata[1:0];
                    8'h0A: learn <= reg_wdata[8:0];
                    8'h0C: cpu_run <= reg_wdata[0];
                    8'h10, 8'h11, 8'h12, 8'h13: nlay[4*reg_addr[1:0] +: 4] <= reg_wdata[3:0];
                    8'h32: begin out0 <= reg_wdata; out_flag <= 1'b1; end
                    8'h33: out1 <= reg_wdata;
                    8'h41: if (!uart_busy) begin uart_sh <= {1'b1, reg_wdata[7:0], 1'b0}; uart_bits <= 4'd10; uart_cnt <= 0; end
                    8'h42: uart_div <= reg_wdata[15:0];
                    8'h43: gpo <= reg_wdata[7:0];
                    default: ;
                endcase
            end

            if (s_reg_we) begin
                case (s_reg_addr)
                    8'h0C: cpu_run <= s_reg_wdata[0];
                    8'h30: begin mbox <= s_reg_wdata; mbox_valid <= 1'b1; end
                    8'h35: out_flag <= 1'b0;
                    default: ;
                endcase
            end

            if (uart_busy) begin
                if (uart_cnt == uart_div) begin
                    uart_cnt <= 0; uart_sh <= {1'b1, uart_sh[9:1]}; uart_bits <= uart_bits - 4'd1;
                end else uart_cnt <= uart_cnt + 16'd1;
            end

            if (ev_take) ev_valid <= 1'b0;
            if (ev_wr) begin
                if (ev_valid && !ev_take) ovf <= 1'b1;
                else begin ev_valid <= 1'b1; ev_q <= s_ev_push ? s_ev_data[22:0] : c_wdata[22:0]; end
            end
            if (eof_in) begin timing <= 1'b1; cyc_cnt <= 0; done <= 1'b0; end
            else if (timing) cyc_cnt <= cyc_cnt + 32'd1;
            if (fdone[ressel]) begin
                done <= 1'b1; frames <= frames + 32'd1; cycles <= cyc_cnt; timing <= 1'b0;
            end
        end
    end
endmodule
