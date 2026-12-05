// Event accumulator: the "integrate" half of a neural processor.
// One input event (x, y, c, v) is scattered through the kernel: every
// neuron whose receptive field contains the event gets v * w added to its
// potential. Silent inputs cost nothing - this is the event-based
// convolution that the Akida NPUs are built around.
//
// conv mode : weight index n = f*fstride + c*K*K + ky*K + kx
//             target neuron  = (f, (y+pad-ky)/s, (x+pad-kx)/s)
// fc mode   : weight index n = f*fstride + (y*Win + x)*Cin + c
//             target neuron  = f
// Weights are packed 8/16/32 per 32-bit word (4/2/1-bit).
module ak_acc #(parameter PA = 10, parameter WA = 10) (
    input               clk,
    input               rst,
    input               cfg_fc,
    input  [2:0]        cfg_k,
    input  [1:0]        cfg_pad,
    input               cfg_s2,
    input  [1:0]        cfg_wmode,     // 0: 1-bit {0,1}  1: 2-bit signed  2: 4-bit signed
    input  [5:0]        cfg_win,
    input  [8:0]        cfg_cin,
    input  [8:0]        cfg_f,
    input  [5:0]        cfg_wout,
    input  [5:0]        cfg_hout,
    input  [15:0]       cfg_fstride,
    input  [11:0]       cfg_pstride,
    input  [15:0]       cfg_wbase,
    input  [15:0]       cfg_pbase,
    // event in
    input               ev_valid,
    output              ev_ready,
    input  [4:0]        ev_x,
    input  [4:0]        ev_y,
    input  [7:0]        ev_c,
    input  [3:0]        ev_v,
    // weight memory (read)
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
    output              busy,
    // fc input index of the event being processed (for the learning bitmap)
    output              ib_valid,
    output [15:0]       ib
);
    localparam S_IDLE = 3'd0, S_PRE1 = 3'd1, S_PRE2 = 3'd2, S_RD = 3'd3, S_WR = 3'd4;
    reg [2:0]  st;
    reg [4:0]  x, y;
    reg [7:0]  c;
    reg [3:0]  v;
    reg [8:0]  f;
    reg [2:0]  kx, ky;
    reg [5:0]  kcnt;
    reg [15:0] wacc, pacc, t1;
    reg [4:0]  sel;
    reg [PA-1:0] paddr_q;

    assign busy     = (st != S_IDLE);
    wire [15:0] inbase_fc = t1[10:0] * cfg_cin + {8'b0, c};
    assign ib_valid = (st == S_PRE2) & cfg_fc;
    assign ib       = inbase_fc;
    assign ev_ready = (st == S_IDLE);

    wire [5:0] kk = cfg_k * cfg_k;

    // target position for the current kernel tap
    wire signed [7:0] tx = $signed({3'b0, x}) + $signed({6'b0, cfg_pad}) - $signed({5'b0, kx});
    wire signed [7:0] ty = $signed({3'b0, y}) + $signed({6'b0, cfg_pad}) - $signed({5'b0, ky});
    wire [5:0] ox = cfg_s2 ? tx[6:1] : tx[5:0];
    wire [5:0] oy = cfg_s2 ? ty[6:1] : ty[5:0];
    wire okx = !tx[7] && !(cfg_s2 && tx[0]) && (ox < cfg_wout);
    wire oky = !ty[7] && !(cfg_s2 && ty[0]) && (oy < cfg_hout);
    wire hit = cfg_fc | (okx & oky);

    wire [15:0] n    = wacc + {10'b0, kcnt};
    wire [15:0] word = (cfg_wmode == 2'd2) ? {3'b0, n[15:3]} :
                       (cfg_wmode == 2'd1) ? {4'b0, n[15:4]} : {5'b0, n[15:5]};
    wire [15:0] waddr_full = cfg_wbase + word;
    wire [11:0] poff = cfg_fc ? 12'd0 : (oy * cfg_wout + {6'b0, ox});
    wire [15:0] paddr_full = pacc + {4'b0, poff};

    assign w_re    = (st == S_RD) & hit;
    assign w_addr  = waddr_full[WA-1:0];
    assign p_re    = (st == S_RD) & hit;
    assign p_raddr = paddr_full[PA-1:0];

    // weight extraction
    wire [3:0] nib  = w_rdata[{sel[2:0], 2'b00} +: 4];
    wire [1:0] duo  = w_rdata[{sel[3:0], 1'b0} +: 2];
    wire       bitw = w_rdata[sel];
    wire signed [3:0] w = (cfg_wmode == 2'd2) ? $signed(nib) :
                          (cfg_wmode == 2'd1) ? $signed({{2{duo[1]}}, duo}) :
                                                $signed({3'b0, bitw});
    wire signed [8:0]  prod = $signed({1'b0, v}) * w;
    wire signed [16:0] sum  = $signed({p_rdata[15], p_rdata}) + $signed({{8{prod[8]}}, prod});
    wire [15:0] sat = (sum > 17'sd32767)  ? 16'h7fff :
                      (sum < -17'sd32768) ? 16'h8000 : sum[15:0];

    assign p_we    = (st == S_WR);
    assign p_waddr = paddr_q;
    assign p_wdata = sat;

    wire last_kx = (kx == cfg_k - 3'd1);
    wire last_ky = (ky == cfg_k - 3'd1);
    wire last_f  = (f == cfg_f - 9'd1);

    always @(posedge clk) begin
        if (rst) begin
            st <= S_IDLE;
            x <= 0; y <= 0; c <= 0; v <= 0; f <= 0; kx <= 0; ky <= 0; kcnt <= 0;
            wacc <= 0; pacc <= 0; t1 <= 0; sel <= 0; paddr_q <= 0;
        end else begin
            case (st)
                S_IDLE: if (ev_valid) begin
                    x <= ev_x; y <= ev_y; c <= ev_c; v <= ev_v;
                    st <= S_PRE1;
                end
                S_PRE1: begin
                    t1 <= cfg_fc ? (y * cfg_win + {11'b0, x}) : 16'd0;
                    st <= S_PRE2;
                end
                S_PRE2: begin
                    wacc <= cfg_fc ? inbase_fc : (c * kk);
                    pacc <= cfg_pbase;
                    f <= 0; kx <= 0; ky <= 0; kcnt <= 0;
                    st <= S_RD;
                end
                S_RD, S_WR: begin
                    if (st == S_RD && hit) begin
                        sel     <= (cfg_wmode == 2'd2) ? {2'b0, n[2:0]} :
                                   (cfg_wmode == 2'd1) ? {1'b0, n[3:0]} : n[4:0];
                        paddr_q <= paddr_full[PA-1:0];
                        st <= S_WR;
                    end else begin
                        // advance to the next tap / filter
                        st <= S_RD;
                        if (last_kx | cfg_fc) begin
                            kx <= 0;
                            if (last_ky | cfg_fc) begin
                                ky <= 0; kcnt <= 0;
                                f    <= f + 9'd1;
                                wacc <= wacc + cfg_fstride;
                                pacc <= pacc + (cfg_fc ? 16'd1 : {4'b0, cfg_pstride});
                                if (last_f) st <= S_IDLE;
                            end else begin
                                ky <= ky + 3'd1; kcnt <= kcnt + 6'd1;
                            end
                        end else begin
                            kx <= kx + 3'd1; kcnt <= kcnt + 6'd1;
                        end
                    end
                end
                default: st <= S_IDLE;
            endcase
        end
    end
endmodule
