// One neural processor: accumulator + scan + layer sequencer.
//
// The layer descriptors live in the weight memory (8 words per layer,
// 5 used). With n_layers = 1 the core is a plain single-layer node:
// events in, events out. With n_layers > 1 the same hardware is reused for
// every layer in turn: while layer L is scanned, each event it produces is
// scattered straight into the potentials of layer L+1, so no event buffer
// is needed between layers. The last layer's events leave on the out port.
//
// Descriptor (word address = layer*8 + i):
//  w0 [0] fc  [3:1] k  [5:4] pad  [6] stride2  [8:7] wmode  [12:9] shift
//     [16:13] amax  [17] K x 1 kernel  [23:18] win  [29:24] hin  [31:30] log2(temporal taps)
//  w1 [8:0] cin  [17:9] f  [23:18] wout  [29:24] hout
//  w2 [15:0] fstride  [27:16] pstride
//  w3 [15:0] wbase  [31:16] bbase
//  w4 [15:0] pbase  [23:16] channel offset of the output events
//  w6 [15:0] potentials per temporal plane (F * Hout * Wout)
//     [16] keep: potentials are not cleared by the scan (integrating read-out)
//  w5 learning (LEARN = 1, last layer, fc, 1-bit): [7:0] neurons per class
//     [15:8] plasticity floor  [23:16] plasticity decay  [27:24] row length in words  [31:28] competition
module ak_core #(parameter PA = 10, parameter WA = 10, parameter LEARN = 0, parameter NIN = 256) (
    input               clk,
    input               rst,
    input  [3:0]        n_layers,
    input               init,          // pulse: (re)load layer 0, start accepting events
    // event in
    input               in_valid,
    output              in_ready,
    input               in_eof,
    input  [4:0]        in_x,
    input  [4:0]        in_y,
    input  [7:0]        in_c,
    input  [3:0]        in_v,
    // event out (last layer)
    output              out_valid,
    input               out_ready,
    output              out_eof,
    output [4:0]        out_x,
    output [4:0]        out_y,
    output [7:0]        out_c,
    output [3:0]        out_v,
    // weight memory read port
    output              w_re,
    output [WA-1:0]     w_addr,
    input  [31:0]       w_rdata,
    // potential memory
    output              p_re,
    output [PA-1:0]     p_raddr,
    input  [15:0]       p_rdata,
    output              p_we,
    output [PA-1:0]     p_waddr,
    output [15:0]       p_wdata,
    // status
    output reg          frame_done,
    output reg [8:0]    res_idx,
    output reg [16:0]   res_val,
    output              busy,
    // on-chip learning
    input               learn_en,
    input  [7:0]        learn_label,
    output              lw_we,
    output [WA-1:0]     lw_addr,
    output [31:0]       lw_wdata,
    output [7:0]        learn_swapped
);
    localparam C_RESET = 3'd0, C_LOAD = 3'd1, C_ACC = 3'd2, C_SHIFT = 3'd3,
               C_START = 3'd4, C_SCAN = 3'd5, C_EOF = 3'd6, C_WAIT = 3'd7;
    reg        learning;    // learner running (between C_WAIT and C_EOF)
    reg        acc_last;    // the accumulator holds the last layer
    reg [2:0]  st;
    reg [3:0]  layer;       // layer currently held by the accumulator config
    reg [3:0]  ld_layer;
    reg [2:0]  ld_cnt;
    reg        chain;       // load happens inside a frame (then start the scan)
    reg        is_last;
    reg        clr;         // power-up: write zero to every potential
    reg [PA-1:0] clr_addr;

    // accumulator config bank
    reg [31:0] a0, a1, a2, a3;
    reg [23:0] a4;
    reg [31:0] a5, s5;
    reg [16:0] a6;
    reg [15:0] s_tstride;
    reg        s_keep;
    reg [1:0]  s_tlog;
    reg [2:0]  tcount;      // frames since init (temporal plane pointer)
    // scan config bank
    reg [5:0]  s_wout, s_hout;
    reg [8:0]  s_f;
    reg [15:0] s_pbase, s_bbase, s_wbase;
    reg        learn_start;
    wire [15:0] grp = learn_label * s5[7:0];
    wire [8:0]  grp_lo = grp[8:0];
    wire [8:0]  grp_hi = grp[8:0] + {1'b0, s5[7:0]};
    reg [3:0]  s_shift, s_amax;
    reg [7:0]  s_coff;

    wire        acc_ready, acc_busy, ib_valid;
    wire [15:0] ib;
    wire [8:0]  gwin_idx;
    wire        ln_re, ln_done, ln_busy;
    wire [WA-1:0] ln_addr;
    wire        acc_w_re, acc_p_re, acc_p_we;
    wire [WA-1:0] acc_w_addr;
    wire [PA-1:0] acc_p_raddr, acc_p_waddr;
    wire [15:0] acc_p_wdata;

    wire        sc_w_re, sc_p_re, sc_p_we, sc_busy, sc_done;
    wire [WA-1:0] sc_w_addr;
    wire [PA-1:0] sc_p_raddr, sc_p_waddr;
    wire [15:0] sc_p_wdata;
    wire        sc_valid;
    wire [4:0]  sc_x, sc_y;
    wire [7:0]  sc_c;
    wire [3:0]  sc_v;
    wire [8:0]  win_idx;
    wire signed [16:0] win_val;

    wire loop_phase = (st == C_SCAN) & ~is_last;
    wire host_phase = (st == C_ACC);

    wire acc_valid = host_phase ? (in_valid & ~in_eof) : (loop_phase & sc_valid);
    assign in_ready = host_phase & acc_ready;
    wire eof_take   = host_phase & acc_ready & in_valid & in_eof;

    wire sc_ready = is_last ? out_ready : acc_ready;
    assign out_valid = ((st == C_SCAN) & is_last & sc_valid) | (st == C_EOF);
    assign out_eof   = (st == C_EOF);
    assign out_x = sc_x; assign out_y = sc_y; assign out_c = sc_c; assign out_v = sc_v;

    ak_acc #(.PA(PA), .WA(WA)) u_acc (
        .clk(clk), .rst(rst),
        .cfg_fc(a0[0]), .cfg_k(a0[3:1]), .cfg_pad(a0[5:4]), .cfg_s2(a0[6]),
        .cfg_wmode(a0[8:7]), .cfg_win(a0[23:18]),
        .cfg_k1d(a0[17]), .cfg_tlog(a0[31:30]), .cfg_tstride(a6[15:0]), .tcount(tcount),
        .cfg_cin(a1[8:0]), .cfg_f(a1[17:9]), .cfg_wout(a1[23:18]), .cfg_hout(a1[29:24]),
        .cfg_fstride(a2[15:0]), .cfg_pstride(a2[27:16]),
        .cfg_wbase(a3[15:0]), .cfg_pbase(a4[15:0]),
        .ev_valid(acc_valid), .ev_ready(acc_ready),
        .ev_x(host_phase ? in_x : sc_x), .ev_y(host_phase ? in_y : sc_y),
        .ev_c(host_phase ? in_c : sc_c), .ev_v(host_phase ? in_v : sc_v),
        .w_re(acc_w_re), .w_addr(acc_w_addr), .w_rdata(w_rdata),
        .p_re(acc_p_re), .p_raddr(acc_p_raddr), .p_rdata(p_rdata),
        .p_we(acc_p_we), .p_waddr(acc_p_waddr), .p_wdata(acc_p_wdata),
        .busy(acc_busy), .ib_valid(ib_valid), .ib(ib)
    );

    ak_scan #(.PA(PA), .WA(WA)) u_scan (
        .clk(clk), .rst(rst),
        .cfg_wout(s_wout), .cfg_hout(s_hout), .cfg_f(s_f),
        .cfg_pbase(s_pbase), .cfg_bbase(s_bbase), .cfg_shift(s_shift), .cfg_amax(s_amax), .cfg_coff(s_coff),
        .cfg_tlog(s_tlog), .cfg_tstride(s_tstride), .tcount(tcount), .cfg_keep(s_keep),
        .grp_lo(grp_lo), .grp_hi(grp_hi), .cfg_lmask(s5[7:0] != 8'd0), .cfg_comp(s5[31:28]),
        .start(st == C_START), .done(sc_done), .hold(acc_busy),
        .w_re(sc_w_re), .w_addr(sc_w_addr), .w_rdata(w_rdata),
        .p_re(sc_p_re), .p_raddr(sc_p_raddr), .p_rdata(p_rdata),
        .p_we(sc_p_we), .p_waddr(sc_p_waddr), .p_wdata(sc_p_wdata),
        .o_valid(sc_valid), .o_ready(sc_ready & (st == C_SCAN)),
        .o_x(sc_x), .o_y(sc_y), .o_c(sc_c), .o_v(sc_v),
        .win_idx(win_idx), .win_val(win_val), .gwin_idx(gwin_idx), .busy(sc_busy)
    );

    // descriptor loader
    generate
        if (LEARN) begin : g_learn
            reg [NIN-1:0] act;
            always @(posedge clk) begin
                if (rst | init | frame_done) act <= {NIN{1'b0}};
                else if (ib_valid & acc_last) act[ib[$clog2(NIN)-1:0]] <= 1'b1;
            end
            ak_learn #(.WA(WA), .NIN(NIN)) u_learn (
                .clk(clk), .rst(rst), .start(learn_start), .done(ln_done), .neuron(gwin_idx),
                .cfg_wbase(s_wbase), .cfg_bbase(s_bbase), .cfg_nwords(s5[27:24]),
                .cfg_nmin(s5[15:8]), .cfg_decay(s5[23:16]), .act(act),
                .r_re(ln_re), .r_addr(ln_addr), .r_rdata(w_rdata),
                .w_we(lw_we), .w_addr(lw_addr), .w_wdata(lw_wdata),
                .busy(ln_busy), .swapped(learn_swapped)
            );
        end else begin : g_nolearn
            assign ln_re = 1'b0; assign ln_addr = {WA{1'b0}}; assign ln_done = 1'b1; assign ln_busy = 1'b0;
            assign lw_we = 1'b0; assign lw_addr = {WA{1'b0}}; assign lw_wdata = 32'd0;
            assign learn_swapped = 8'd0;
        end
    endgenerate

    wire        ld_re   = (st == C_LOAD) & (ld_cnt < 3'd7);
    wire [15:0] ld_addr = {9'b0, ld_layer, 3'b0} + {13'b0, ld_cnt};

    assign w_re    = ld_re | acc_w_re | sc_w_re | ln_re;
    assign w_addr  = ld_re ? ld_addr[WA-1:0] : acc_w_re ? acc_w_addr : ln_re ? ln_addr : sc_w_addr;
    assign p_re    = acc_p_re | sc_p_re;
    assign p_raddr = acc_p_re ? acc_p_raddr : sc_p_raddr;
    assign p_we    = clr | acc_p_we | sc_p_we;
    assign p_waddr = clr ? clr_addr : acc_p_we ? acc_p_waddr : sc_p_waddr;
    assign p_wdata = clr ? 16'd0 : acc_p_we ? acc_p_wdata : sc_p_wdata;

    assign busy = (st != C_ACC) | acc_busy;

    always @(posedge clk) begin
        if (rst) begin
            st <= C_RESET; layer <= 0; ld_layer <= 0; ld_cnt <= 0; chain <= 1'b0; is_last <= 1'b0;
            a0 <= 0; a1 <= 0; a2 <= 0; a3 <= 0; a4 <= 0;
            s_wout <= 0; s_hout <= 0; s_f <= 0; s_pbase <= 0; s_bbase <= 0; s_shift <= 0; s_amax <= 0; s_coff <= 0; s_wbase <= 0; a5 <= 0; s5 <= 0; a6 <= 0; s_tstride <= 0; s_tlog <= 0; s_keep <= 1'b0; tcount <= 0;
            learning <= 1'b0; acc_last <= 1'b0; learn_start <= 1'b0;
            frame_done <= 1'b0; res_idx <= 0; res_val <= 0; clr <= 1'b0; clr_addr <= 0;
        end else begin
            frame_done <= 1'b0; learn_start <= 1'b0;
            if (init) begin
                st <= C_RESET; clr <= 1'b1; clr_addr <= 0; tcount <= 0;
                layer <= 0; ld_layer <= 0; ld_cnt <= 0; chain <= 1'b0;
            end else case (st)
                C_RESET: if (clr) begin
                    clr_addr <= clr_addr + 1'b1;
                    if (&clr_addr) begin clr <= 1'b0; st <= C_LOAD; end
                end
                C_LOAD: begin
                    ld_cnt <= ld_cnt + 3'd1;
                    case (ld_cnt)
                        3'd1: a0 <= w_rdata;
                        3'd2: a1 <= w_rdata;
                        3'd3: a2 <= w_rdata;
                        3'd4: a3 <= w_rdata;
                        3'd5: a4 <= w_rdata[23:0];
                        3'd6: a5 <= w_rdata;
                        3'd7: begin
                            a6 <= w_rdata[16:0]; acc_last <= (ld_layer == n_layers - 4'd1);
                            st <= chain ? C_START : C_ACC;
                        end
                        default: ;
                    endcase
                end
                C_ACC: if (eof_take) st <= C_SHIFT;
                C_SHIFT: begin
                    s_wout <= a1[23:18]; s_hout <= a1[29:24]; s_f <= a1[17:9];
                    s_pbase <= a4[15:0]; s_bbase <= a3[31:16]; s_coff <= a4[23:16];
                    s_wbase <= a3[15:0]; s5 <= a5; s_tlog <= a0[31:30]; s_tstride <= a6[15:0]; s_keep <= a6[16];
                    s_shift <= a0[12:9]; s_amax <= a0[16:13];
                    if (layer == n_layers - 4'd1) begin
                        is_last <= 1'b1; st <= C_START;
                    end else begin
                        is_last <= 1'b0; chain <= 1'b1;
                        ld_layer <= layer + 4'd1; ld_cnt <= 0; st <= C_LOAD;
                    end
                end
                C_START: st <= C_SCAN;
                C_SCAN: if (sc_done) st <= C_WAIT;
                // the accumulator may still be working on the scan's last event
                C_WAIT: if (!acc_busy) begin
                    if (is_last) begin
                        res_idx <= win_idx; res_val <= win_val;
                        if (LEARN != 0 && learn_en && !learning) begin
                            learning <= 1'b1; learn_start <= 1'b1;
                        end else if (!learning || (ln_done && !learn_start)) begin
                            learning <= 1'b0; st <= C_EOF;
                        end
                    end else begin
                        layer <= layer + 4'd1;
                        st <= C_SHIFT;
                    end
                end
                C_EOF: if (out_ready) begin
                    frame_done <= 1'b1; tcount <= tcount + 3'd1;
                    layer <= 0; ld_layer <= 0; ld_cnt <= 0; chain <= 1'b0;
                    st <= C_LOAD;
                end
                default: st <= C_RESET;
            endcase
        end
    end
endmodule
