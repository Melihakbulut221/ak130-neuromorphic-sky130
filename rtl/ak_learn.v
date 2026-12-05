// On-chip learning for a fully-connected layer with 1-bit weights and
// 1-bit inputs (the Akida edge-learning scheme):
// the winning neuron of the labelled class moves up to n_swap of its
// weights from inputs that were silent to inputs that were active in this
// frame. The number of weights per neuron never changes. n_swap (the
// plasticity) lives in bits [23:16] of the neuron's bias word and decays
// towards a floor every time the neuron learns; bits [31:24] count how
// often the neuron has learned (used for competition and for masking
// neurons that never learned).
//
// Bit-serial: two passes over the neuron's weight row (count, then swap).
module ak_learn #(parameter WA = 9, parameter NIN = 256) (
    input               clk,
    input               rst,
    input               start,
    output reg          done,
    input  [8:0]        neuron,
    input  [15:0]       cfg_wbase,
    input  [15:0]       cfg_bbase,
    input  [3:0]        cfg_nwords,    // row length in 32-bit words (power of two, <= NIN/32)
    input  [7:0]        cfg_nmin,
    input  [7:0]        cfg_decay,
    input  [NIN-1:0]    act,           // inputs that fired in this frame
    output              r_re,
    output [WA-1:0]     r_addr,
    input  [31:0]       r_rdata,
    output              w_we,
    output [WA-1:0]     w_addr,
    output [31:0]       w_wdata,
    output              busy,
    output reg [7:0]    swapped        // weights moved by the last learning step
);
    localparam L_IDLE = 4'd0, L_ROW = 4'd1, L_BRD = 4'd2, L_BLT = 4'd3, L_WRD = 4'd4,
               L_WLT = 4'd5, L_BIT = 4'd6, L_WWR = 4'd7, L_BWR = 4'd8;
    reg [3:0]  st;
    reg [15:0] row, lfsr;
    reg [31:0] bw, W, A, Wn;
    reg [7:0]  nswap;
    reg [8:0]  cadd, crem;
    reg [7:0]  radd, rrem;
    reg [3:0]  wi, off;
    reg [4:0]  bi;
    reg        pass;

    assign busy = (st != L_IDLE);
    wire [3:0]  widx  = (wi + off) & (cfg_nwords - 4'd1);
    wire [15:0] waddr = row + {12'b0, widx};
    wire [15:0] baddr = cfg_bbase + {7'b0, neuron};
    assign r_re    = (st == L_BRD) | (st == L_WRD);
    assign r_addr  = (st == L_BRD) ? baddr[WA-1:0] : waddr[WA-1:0];
    assign w_we    = ((st == L_WWR) & pass) | (st == L_BWR);
    assign w_addr  = (st == L_BWR) ? baddr[WA-1:0] : waddr[WA-1:0];
    wire [7:0] nnext = (nswap > cfg_nmin + cfg_decay) ? (nswap - cfg_decay) :
                       (nswap > cfg_nmin) ? cfg_nmin : nswap;
    wire [7:0] cnext = (bw[31:24] == 8'hFF) ? 8'hFF : bw[31:24] + 8'd1;
    assign w_wdata = (st == L_BWR) ? {cnext, nnext, bw[15:0]} : Wn;

    // the 32 x NIN/32 activity words
    wire [31:0] act_w = act[{widx, 5'b0} +: 32];

    wire can_add = ~W[0] & A[0];
    wire can_rem = W[0] & ~A[0];
    wire do_add  = pass & can_add & (radd != 0);
    wire do_rem  = pass & can_rem & (rrem != 0);
    wire [8:0] kmin1 = (cadd < crem) ? cadd : crem;
    wire [7:0] k     = (kmin1 < {1'b0, nswap}) ? kmin1[7:0] : nswap;
    wire last_word = (wi == cfg_nwords - 4'd1);

    always @(posedge clk) begin
        if (rst) begin
            st <= L_IDLE; done <= 1'b0; row <= 0; lfsr <= 16'hACE1; bw <= 0; W <= 0; A <= 0; Wn <= 0;
            nswap <= 0; cadd <= 0; crem <= 0; radd <= 0; rrem <= 0; wi <= 0; off <= 0; bi <= 0;
            pass <= 1'b0; swapped <= 0;
        end else begin
            done <= 1'b0;
            case (st)
                L_IDLE: if (start) st <= L_ROW;
                L_ROW: begin
                    row  <= cfg_wbase + neuron * cfg_nwords;
                    off  <= lfsr[3:0];
                    lfsr <= {1'b0, lfsr[15:1]} ^ (lfsr[0] ? 16'hB400 : 16'h0);
                    cadd <= 0; crem <= 0; pass <= 1'b0; wi <= 0;
                    st <= L_BRD;
                end
                L_BRD: st <= L_BLT;
                L_BLT: begin bw <= r_rdata; nswap <= r_rdata[23:16]; st <= L_WRD; end
                L_WRD: st <= L_WLT;
                L_WLT: begin W <= r_rdata; A <= act_w; bi <= 0; st <= L_BIT; end
                L_BIT: begin
                    if (!pass) begin
                        if (can_add) cadd <= cadd + 9'd1;
                        if (can_rem) crem <= crem + 9'd1;
                    end else begin
                        if (do_add) radd <= radd - 8'd1;
                        if (do_rem) rrem <= rrem - 8'd1;
                    end
                    Wn <= {do_add ? 1'b1 : do_rem ? 1'b0 : W[0], Wn[31:1]};
                    W  <= {1'b0, W[31:1]};
                    A  <= {1'b0, A[31:1]};
                    bi <= bi + 5'd1;
                    if (bi == 5'd31) st <= L_WWR;
                end
                L_WWR: begin        // only pass 1 writes the row back
                    if (last_word) begin
                        wi <= 0;
                        if (!pass) begin
                            pass <= 1'b1; radd <= k; rrem <= k; swapped <= k;
                            st <= L_WRD;
                        end else st <= L_BWR;
                    end else begin
                        wi <= wi + 4'd1; st <= L_WRD;
                    end
                end
                L_BWR: begin done <= 1'b1; st <= L_IDLE; end
                default: st <= L_IDLE;
            endcase
        end
    end
endmodule
