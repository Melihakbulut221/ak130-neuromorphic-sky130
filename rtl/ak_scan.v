// Scan: the "fire" half of a neural processor.
// After the last event of a frame every neuron is visited once:
//   act = clamp((potential + bias[f]) >> shift, 0, amax)
// Neurons with act != 0 send an event (x, y, f, act); the rest stay silent.
// The potential is cleared on the way (nothing is kept between frames).
// The strongest neuron (potential + bias) is tracked for classification.
module ak_scan #(parameter PA = 10, parameter WA = 10) (
    input               clk,
    input               rst,
    input  [5:0]        cfg_wout,
    input  [5:0]        cfg_hout,
    input  [8:0]        cfg_f,
    input  [15:0]       cfg_pbase,
    input  [15:0]       cfg_bbase,
    input  [3:0]        cfg_shift,
    input  [3:0]        cfg_amax,
    input  [1:0]        cfg_tlog,      // temporal layers: scan the plane of the current frame
    input  [15:0]       cfg_tstride,
    input  [2:0]        tcount,
    input               cfg_keep,      // do not clear after the scan: the layer integrates over frames
    input  [7:0]        cfg_coff,      // added to the output channel (layer split over several processors)
    input  [8:0]        grp_lo,        // learning: neurons of the labelled class
    input  [8:0]        grp_hi,
    input               cfg_lmask,     // learning layer: neurons that never learned cannot win
    input  [3:0]        cfg_comp,      // learning competition: penalty per earlier learning step
    input               start,
    output reg          done,
    input               hold,          // memories are busy (accumulator running)
    // bias words come from the weight memory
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
    // event out
    output              o_valid,
    input               o_ready,
    output [4:0]        o_x,
    output [4:0]        o_y,
    output [7:0]        o_c,
    output [3:0]        o_v,
    // winner
    output reg [8:0]    win_idx,
    output reg signed [16:0] win_val,
    output reg [8:0]    gwin_idx,      // strongest neuron inside [grp_lo, grp_hi)
    output              busy
);
    localparam S_IDLE = 3'd0, S_BRD = 3'd1, S_BLT = 3'd2, S_PRD = 3'd3,
               S_PEV = 3'd4, S_EMIT = 3'd5, S_NEXT = 3'd6;
    reg [2:0]  st;
    reg [8:0]  f;
    reg [5:0]  x, y;
    reg [15:0] paddr, bias;
    reg [3:0]  act_q;
    reg        first, gfirst;
    reg [7:0]  lcnt;          // how often this neuron has learned (bias word [31:24])
    reg signed [16:0] gwin_val;

    assign busy = (st != S_IDLE);
    wire [2:0] plane0 = tcount & ((3'd1 << cfg_tlog) - 3'd1);

    wire [15:0] baddr = cfg_bbase + {7'b0, f};
    assign w_re    = (st == S_BRD) & ~hold;
    assign w_addr  = baddr[WA-1:0];
    assign p_re    = (st == S_PRD) & ~hold;
    assign p_raddr = paddr[PA-1:0];
    assign p_we    = (st == S_PEV) & ~cfg_keep;
    assign p_waddr = paddr[PA-1:0];
    assign p_wdata = 16'd0;

    wire signed [16:0] sum = $signed({p_rdata[15], p_rdata}) + $signed({bias[15], bias});
    wire signed [16:0] gsum = sum - $signed({5'b0, lcnt * cfg_comp});
    wire [15:0] shifted = sum[15:0] >> cfg_shift;
    wire [3:0]  act = sum[16] ? 4'd0 :
                      (shifted > {12'b0, cfg_amax}) ? cfg_amax : shifted[3:0];

    assign o_valid = (st == S_EMIT);
    assign o_x = x[4:0];
    assign o_y = y[4:0];
    assign o_c = f[7:0] + cfg_coff;
    assign o_v = act_q;

    wire last_x = (x == cfg_wout - 6'd1);
    wire last_y = (y == cfg_hout - 6'd1);
    wire last_f = (f == cfg_f - 9'd1);

    always @(posedge clk) begin
        if (rst) begin
            st <= S_IDLE; done <= 1'b0;
            f <= 0; x <= 0; y <= 0; paddr <= 0; bias <= 0; lcnt <= 0; act_q <= 0; first <= 1'b0;
            win_idx <= 0; win_val <= 0; gwin_idx <= 0; gwin_val <= 0; gfirst <= 1'b0;
        end else begin
            done <= 1'b0;
            case (st)
                S_IDLE: if (start) begin
                    f <= 0; x <= 0; y <= 0; paddr <= cfg_pbase + plane0 * cfg_tstride; first <= 1'b1; gfirst <= 1'b1;
                    win_idx <= 0; win_val <= 0; gwin_idx <= 0; gwin_val <= 0;
                    st <= S_BRD;
                end
                S_BRD: if (!hold) st <= S_BLT;
                S_BLT: begin bias <= w_rdata[15:0]; lcnt <= w_rdata[31:24]; st <= S_PRD; end
                S_PRD: if (!hold) st <= S_PEV;
                S_PEV: begin
                    act_q <= act;
                    if ((!cfg_lmask || lcnt != 8'd0) && (first || sum > win_val)) begin
                        win_val <= sum; win_idx <= f; first <= 1'b0;
                    end
                    if (f >= grp_lo && f < grp_hi && (gfirst || gsum > gwin_val)) begin
                        gwin_val <= gsum; gwin_idx <= f; gfirst <= 1'b0;
                    end
                    st <= (act != 4'd0) ? S_EMIT : S_NEXT;
                end
                S_EMIT: if (o_ready) st <= S_NEXT;
                S_NEXT: begin
                    paddr <= paddr + 16'd1;
                    if (last_x) begin
                        x <= 0;
                        if (last_y) begin
                            y <= 0;
                            f <= f + 9'd1;
                            if (last_f) begin st <= S_IDLE; done <= 1'b1; end
                            else st <= S_BRD;
                        end else begin
                            y <= y + 6'd1; st <= S_PRD;
                        end
                    end else begin
                        x <= x + 6'd1; st <= S_PRD;
                    end
                end
                default: st <= S_IDLE;
            endcase
        end
    end
endmodule
