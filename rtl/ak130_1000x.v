// AK130-1000X: the AKD1000 counterpart at full processor count.
// 80 neural processors in 20 tiles (ak_tile.v: a node of four, ak_node.v, with its memories), a RISC-V CPU (PicoRV32)
// and an event router between the nodes: every node input (and the chip's
// event output) picks one source - the host or any node - and a source with
// several listeners is broadcast. Every node keeps its own local mesh and
// can learn on its fourth processor.
//
// The SPI port is the boot/debug port (CPU program memory with 0x05). SPI
// register addresses 0x80-0xBF and SPI memory writes go to the node chosen
// by NODESEL.
//
// CPU address map
//   0x0000_0000  4 KB program/data RAM
//   0x1000_0000 + 4*r                          chip registers (below)
//   0x1000_0800 + (node << 16) + 4*r           node registers (ak_node.v)
//   0x2000_0000 + (node << 16) + (processor << 14) + 4*word   neural memories (write only)
//
// Event ports (chip to chip): four-phase handshake, asynchronous to clk.  The sender sets ei_data, then raises
// ei_valid; the chip synchronises ei_valid (two flops), takes the data and raises ei_ready; the sender drops ei_valid,
// the chip drops ei_ready.  eo_valid/eo_ready/eo_data work the same way in the other direction.  About eight clocks
// per event; the event pins need no timing against clk (the clock reaches the flops ~20 ns late at the slow corner).
//
// Chip registers (r = SPI register address)
//   0x00 CTRL    w  init pulse, sent to every node ([3:0] = processors)
//   0x01 STATUS  r  [0] busy [1] done [2] event overflow; write clears done/overflow
//   0x03 ID      r  0xA1301080
//   0x04 FRAMES  r     0x05 CYCLES r
//   0x06 NBUSY   r  busy bit per node
//   0x09 RESNODE rw node whose frame-done ends the frame and raises done
//   0x0C CPUCTL  rw [0] run (0 = CPU held in reset)
//   0x0D NODESEL rw node addressed by SPI
//   0x30 MBOX    host writes, CPU reads (read clears MBOXSTAT)
//   0x31 MBOXSTAT r [0] word waiting
//   0x32 OUT0    CPU writes (raises irq), host reads     0x33 OUT1
//   0x35 OUTACK  w  clears irq
//   0x40 EVENT   w push event / r [0] ready      0x41 UART w data / r [0] busy
//   0x42 UARTDIV rw   0x43 GPIO out rw   0x44 GPIO in r   0x45 TIMER r
//   0x60+k XROUTE rw [4:0] source of node k's input (k = NODES: the event output):
//                    0 = host, 1+n = node n, 31 = none.  A node can listen to its grid neighbours only
//                    (n = k-1, k+1, k-COLS, k+COLS); the event output can listen to the host or a node of the bottom row
module ak130_1000x #(parameter NODES = 20, parameter COLS = 5) (
    input         clk,
    input         rst_n,
    input         sck,
    input         csn,
    input         mosi,
    output        miso,
    output        irq,
    output        busy,
    output        host_rdy,      // mailbox empty: the host may write the next word
    output        in_rdy,        // the host may send the next SPI event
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

    // register reads of a node take three cycles: one into the node bus register, then two for the path across the
    // die to the tile and back (SDC multicycle)
    ak_spi #(.LD_DELAY(2)) u_spi (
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
    // a node register read waits two cycles: the address goes into the node bus register, then across the die to
    // the tile and the data comes back (two clock periods, a multicycle path in flow/m1000xt/ak130_1000x.sdc)
    reg  [1:0] rd_wait;
    wire node_rd  = per_sel & c_addr[11] & ~(|c_wstrb);
    wire per_done = per_go & ~(node_rd & (rd_wait != 2'd2));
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
    wire        c_node   = c_addr[11];                       // node register space
    // the CPU has priority on the shared bus; the host-side registers
    // (MBOX, OUTACK, CPUCTL) are written from SPI independently
    wire        c_own    = c_valid & oth_sel;
    wire        g_we     = (s_reg_we & ~s_reg_addr[7]) | (c_reg_we & ~c_node);       // chip registers
    wire [7:0]  reg_addr = c_reg_we ? c_addr[9:2] : s_reg_addr;
    wire [31:0] reg_wdata = c_reg_we ? c_wdata : s_reg_wdata;
    wire        init_all = g_we & (reg_addr == 8'h00);
    wire        n_reg_we = (s_reg_we & s_reg_addr[7]) | (c_reg_we & c_node) | init_all;
    wire [5:0]  n_addr   = init_all ? 6'd0 : (c_own ? c_addr[7:2] : s_reg_addr[5:0]);
    wire        mem_we   = s_mem_we | (per_go & nm_sel & c_wr);
    wire [1:0]  mem_np   = s_mem_we ? s_addr[13:12] : c_addr[15:14];
    wire [8:0]  mem_wa   = s_mem_we ? s_addr[8:0] : c_addr[10:2];
    wire [31:0] mem_wd   = s_mem_we ? s_wdata : c_wdata;

    // node bus register: everything a tile sees of the shared bus is one clock late (see g_node below)
    reg           nb_reg_we, nb_mem_we;
    reg  [5:0]    nb_addr;
    reg  [31:0]   nb_wdata, nb_mem_wd;
    reg  [1:0]    nb_mem_np;
    reg  [8:0]    nb_mem_wa;
    always @(posedge clk) begin
        nb_reg_we <= rst ? 1'b0 : n_reg_we;
        nb_mem_we <= rst ? 1'b0 : mem_we;
        nb_addr <= n_addr; nb_wdata <= reg_wdata;
        nb_mem_np <= mem_np; nb_mem_wa <= mem_wa; nb_mem_wd <= mem_wd;
    end

    reg [4:0]     nodesel, resnode;
    reg [5*(NODES+1)-1:0] xroute;
    wire [(NODES+1)*(NODES+1)-1:0] xs;      // xs[(NODES+1)*sink + source]: sink listens to source
    wire [4:0]    bus_node = (c_own & ~s_mem_we) ? c_addr[20:16] : nodesel;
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
    reg [7:0]     gpi_s, gpi_m;

    // ------------------------------------------------------------ event router between the nodes
    // sources: 0 host, 1+n node n.  sinks: node inputs, then the chip's event output
    wire [NODES:0]        sv, sr, kv, kr;
    wire [23*(NODES+1)-1:0] sd, kd;
    wire [NODES-1:0]      nbusy, nfdone;
    wire [32*NODES-1:0]   nrd_all;
    // node register read data: a node drives zeros unless selected, so the bus is an OR.  It is ORed per row of
    // tiles first (kept through synthesis) so that only one 32-bit bus per row runs down to the CPU, not one per tile.
    localparam ROWS = (NODES + COLS - 1) / COLS;
    wire [32*ROWS-1:0]    nrd_row;
    reg  [31:0]           nrd;
    integer q;
    always @(*) begin
        nrd = 32'd0;
        for (q = 0; q < ROWS; q = q + 1) nrd = nrd | nrd_row[32*q +: 32];
    end

    // Event ports: four-phase handshakes with two-flop synchronisers (see the header).  Clocked from the board,
    // the event pins could not be timed against clk: the clock reaches the flops ~20 ns late at the slow corner
    // and input hold failed by 2-4.5 ns after extraction (runs 50610238546, 50711226284).
    wire        xi_valid, xi_ready;
    wire [22:0] xi_data;
    ak_hs_in  #(.W(23)) u_ei (.clk(clk), .rst(rst), .req(ei_valid), .ack(ei_ready), .din(ei_data),
                              .o_valid(xi_valid), .o_ready(xi_ready), .o_data(xi_data));
    ak_hs_out #(.W(23)) u_eo (.clk(clk), .rst(rst), .i_valid(kv[NODES]), .i_ready(kr[NODES]), .i_data(kd[23*NODES +: 23]),
                              .req(eo_valid), .ack(eo_ready), .dout(eo_data));
    assign sv[0]       = ev_valid | xi_valid;
    assign sd[22:0]    = ev_valid ? ev_q : xi_data;
    assign xi_ready    = sr[0] & ~ev_valid;
    wire   ev_take     = ev_valid & sr[0];

    genvar i, j, k;
    generate
        // Node event mesh.  Sink j (the input of node j) may listen to the host (source 0) or to one of its
        // neighbours on the COLS-wide grid: node j-1, j+1, j-COLS or j+COLS (source 1+n is node n).  Any other
        // value means "none".  The event output (sink NODES) may listen to the host or a node of the bottom row
        // (nodes 0 .. COLS-1, next to the CPU); events of other nodes reach it through the mesh.  A full crossbar
        // would send every node's events to every tile, which the channels between the tiles cannot carry.
        for (j = 0; j <= NODES; j = j + 1) begin : g_sel
            for (i = 0; i <= NODES; i = i + 1) begin : g_i
                if (j == NODES ? i <= COLS : (i == 0 || i == j || i == j + 2 || i + COLS == j + 1 || i == j + 1 + COLS)) begin : g_on
                    assign xs[(NODES+1)*j + i] = (xroute[5*j +: 5] == i);
                end else begin : g_off
                    assign xs[(NODES+1)*j + i] = 1'b0;
                end
            end
        end
        for (i = 0; i <= NODES; i = i + 1) begin : g_src
            wire [NODES:0] sub;
            for (j = 0; j <= NODES; j = j + 1) begin : g_s
                assign sub[j] = xs[(NODES+1)*j + i];
            end
            // ready when every listener is ready; events nobody listens to are dropped
            assign sr[i] = &(kr | ~sub);
        end
        for (j = 0; j <= NODES; j = j + 1) begin : g_snk
            wire [NODES:0] mine = xs[(NODES+1)*j +: NODES+1];
            reg  [NODES:0] oth;
            reg  [22:0]    dsel;
            integer m;
            always @(*) begin
                dsel = 23'd0;
                for (m = 0; m <= NODES; m = m + 1) begin
                    oth[m] = (|(xs[(NODES+1)*m +: NODES+1] & mine)) & (m != j);
                    if (mine[m]) dsel = dsel | sd[23*m +: 23];
                end
            end
            assign kv[j] = (|(mine & sv)) & (&(kr | ~oth));
            assign kd[23*j +: 23] = dsel;
        end
        for (j = 0; j < ROWS; j = j + 1) begin : g_row
            (* keep *) reg [31:0] rd;
            integer c;
            always @(*) begin
                rd = 32'd0;
                for (c = 0; c < COLS; c = c + 1)
                    if (j * COLS + c < NODES) rd = rd | nrd_all[32*(j*COLS+c) +: 32];
            end
            assign nrd_row[32*j +: 32] = rd;
        end
        // a tile is a node with its eight memories (ak_tile.v), hardened once and placed 20 times.
        // Each tile's reset comes from a flop next to it, fed by its neighbour: along the bottom row from the
        // synchroniser, then up each column.  One die-wide reset net with every tile on it missed the slow corner by
        // 6.7 ns after extraction; this way every hop is one tile pitch and one clock.  The last tile leaves reset
        // 8 clocks after the first, long before the first SPI command can reach it.
        wire [NODES-1:0] rst_t;
        for (k = 0; k < NODES; k = k + 1) begin : g_node
            // the node bus (select, register and memory writes, register read address) leaves the hub from flops:
            // combinational from the CPU address decode it missed the slow corner by 7.9-10.5 ns at the far tiles,
            // and hold buffers for the near tiles landed on the same decode logic (runs 50610238546, 50711226284)
            reg nsel;
            always @(posedge clk) nsel <= rst ? 1'b0 : (init_all | (bus_node == k));
            wire rst_src = (k == 0) ? rst : (k < COLS) ? rst_t[k-1] : rst_t[k-COLS];
            reg  rst_q;
            always @(posedge clk) rst_q <= rst_src;
            assign rst_t[k] = rst_q;
            ak_tile u_tile (
                .clk(clk), .rst(rst_q), .sel(nsel),
                .mem_we(nb_mem_we), .mem_np(nb_mem_np), .mem_wa(nb_mem_wa), .mem_wd(nb_mem_wd),
                .reg_we(nb_reg_we), .reg_addr(nb_addr), .reg_wd(nb_wdata), .reg_rd(nrd_all[32*k +: 32]),
                .ei_valid(kv[k]), .ei_ready(kr[k]), .ei_data(kd[23*k +: 23]),
                .eo_valid(sv[k+1]), .eo_ready(sr[k+1]), .eo_data(sd[23*(k+1) +: 23]),
                .busy(nbusy[k]), .fdone(nfdone[k])
            );
        end
    endgenerate

    wire   busy_c = (|nbusy) | ev_valid;
    reg    busy_q;                          // registered: a tile's busy flag reaches the pin one cycle later
    always @(posedge clk) busy_q <= rst ? 1'b0 : busy_c;
    assign busy     = busy_q;
    assign irq      = out_flag;
    assign host_rdy = ~mbox_valid;
    assign in_rdy   = ~ev_valid;
    assign gpio_out = gpo;
    wire   uart_busy = (uart_bits != 4'd0);
    assign uart_tx  = uart_busy ? uart_sh[0] : 1'b1;

    function [31:0] rdmux(input [7:0] a);
        begin
            casez (a)
                8'h01:   rdmux = {29'b0, ovf, done, busy_c};
                8'h03:   rdmux = 32'hA1301080;
                8'h04:   rdmux = frames;
                8'h05:   rdmux = cycles;
                8'h06:   rdmux = {{(32-NODES){1'b0}}, nbusy};
                8'h09:   rdmux = {27'b0, resnode};
                8'h0C:   rdmux = {31'b0, cpu_run};
                8'h0D:   rdmux = {27'b0, nodesel};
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
                8'b011?_????: rdmux = (a[4:0] <= NODES) ? {27'b0, xroute[5*a[4:0] +: 5]} : 32'd0;
                default: rdmux = 32'd0;
            endcase
        end
    endfunction

    always @(*) s_reg_rdata = s_reg_addr[7] ? nrd : rdmux(s_reg_addr);

    wire eof_in = sv[0] & sr[0] & sd[22];
    wire ev_wr  = s_ev_push | (c_reg_we & ~c_node & (c_addr[9:2] == 8'h40));

    always @(posedge clk) begin
        if (rst) begin
            nodesel <= 5'd0; resnode <= 5'd0; xroute <= {(5*(NODES+1)){1'b1}};
            done <= 1'b0; ovf <= 1'b0; timing <= 1'b0; cpu_run <= 1'b0;
            frames <= 0; cycles <= 0; cyc_cnt <= 0; timer <= 0; ev_valid <= 1'b0; ev_q <= 0;
            mbox <= 0; out0 <= 0; out1 <= 0; mbox_valid <= 1'b0; out_flag <= 1'b0;
            uart_div <= 16'd8; uart_cnt <= 0; uart_sh <= 10'h3FF; uart_bits <= 0; gpo <= 0; gpi_s <= 0; gpi_m <= 0;
            ram_ack <= 1'b0; per_ack <= 1'b0; per_rdata <= 0; rd_wait <= 2'd0;
        end else begin
            timer <= timer + 32'd1;
            gpi_m <= gpio_in;              // two-flop synchronizer (gpio_in is not timed)
            gpi_s <= gpi_m;
            ram_ack <= ram_go;
            rd_wait <= (per_go & node_rd & (rd_wait != 2'd2)) ? rd_wait + 2'd1 : 2'd0;
            per_ack <= per_done;
            if (per_done) per_rdata <= c_node ? nrd : rdmux(c_addr[9:2]);
            if (c_reg_rd && !c_node && c_addr[9:2] == 8'h30) mbox_valid <= 1'b0;

            if (g_we) begin
                casez (reg_addr)
                    8'h01: begin done <= 1'b0; ovf <= 1'b0; end
                    8'h09: resnode <= reg_wdata[4:0];
                    8'h0C: cpu_run <= reg_wdata[0];
                    8'h0D: nodesel <= reg_wdata[4:0];
                    8'h32: begin out0 <= reg_wdata; out_flag <= 1'b1; end
                    8'h33: out1 <= reg_wdata;
                    8'h41: if (!uart_busy) begin uart_sh <= {1'b1, reg_wdata[7:0], 1'b0}; uart_bits <= 4'd10; uart_cnt <= 0; end
                    8'h42: uart_div <= reg_wdata[15:0];
                    8'h43: gpo <= reg_wdata[7:0];
                    8'b011?_????: if (reg_addr[4:0] <= NODES) xroute[5*reg_addr[4:0] +: 5] <= reg_wdata[4:0];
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
            if (nfdone[resnode]) begin
                done <= 1'b1; frames <= frames + 32'd1; cycles <= cyc_cnt; timing <= 1'b0;
            end
        end
    end
endmodule

// Four-phase handshake receiver: req is synchronised by two flops; din must be stable while req is high.
module ak_hs_in #(parameter W = 8) (
    input              clk,
    input              rst,
    input              req,
    output reg         ack,
    input  [W-1:0]     din,
    output reg         o_valid,
    input              o_ready,
    output reg [W-1:0] o_data
);
    reg [1:0] rs;
    always @(posedge clk) begin
        if (rst) begin
            rs <= 2'b00; ack <= 1'b0; o_valid <= 1'b0; o_data <= {W{1'b0}};
        end else begin
            rs <= {rs[0], req};
            if (o_valid && o_ready) o_valid <= 1'b0;
            if (!ack && rs[1] && (!o_valid || o_ready)) begin
                o_data <= din; o_valid <= 1'b1; ack <= 1'b1;
            end else if (ack && !rs[1]) ack <= 1'b0;
        end
    end
endmodule

// Four-phase handshake sender: dout is set with req and held until ack (synchronised by two flops) returns.
module ak_hs_out #(parameter W = 8) (
    input              clk,
    input              rst,
    input              i_valid,
    output             i_ready,
    input  [W-1:0]     i_data,
    output reg         req,
    input              ack,
    output reg [W-1:0] dout
);
    reg [1:0] as;
    assign i_ready = ~req & ~as[1];
    always @(posedge clk) begin
        if (rst) begin
            as <= 2'b00; req <= 1'b0; dout <= {W{1'b0}};
        end else begin
            as <= {as[0], ack};
            if (i_valid && i_ready) begin dout <= i_data; req <= 1'b1; end
            else if (req && as[1]) req <= 1'b0;
        end
    end
endmodule
