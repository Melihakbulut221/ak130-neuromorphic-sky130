// Event switch between the neural processors.
// Every sink picks one source; a source with several subscribers is
// broadcast (all must be ready). Two merge units join the frames of two
// sources into one frame, which is how one layer is spread over two
// processors: both get the same input events, each computes part of the
// filters, and the merged stream feeds the next layer.
//
// sources: 0 host, 1..4 processor outputs, 5 merge0, 6 merge1, 7 none
// sinks  : 0..3 processor inputs, 4 host out, 5/6 merge0 a/b, 7/8 merge1 a/b
// (merge inputs may only select sources 0..4)
module ak_mesh (
    input          clk,
    input          rst,
    input  [26:0]  route,                  // 3 bits per sink
    input  [4:0]   src_valid,              // host + 4 processors
    output [4:0]   src_ready,
    input  [114:0] src_data,               // 5 x 23
    output [4:0]   snk_valid,              // 4 processors + host out
    input  [4:0]   snk_ready,
    output [114:0] snk_data
);
    wire [6:0]   sv;                        // all 7 sources
    wire [183:0] sd;                        // 8 x 23 (index 7 = none)
    wire [6:0]   sr;
    wire [8:0]   kr;                        // all 9 sink readies
    wire [8:0]   kv;
    wire [206:0] kd;                        // 9 x 23
    wire [62:0]  sub;                       // 7 sources x 9 sinks

    assign sv[4:0]     = src_valid;
    assign sd[114:0]   = src_data;
    assign sd[183:161] = 23'd0;
    assign src_ready   = sr[4:0];
    assign snk_valid   = kv[4:0];
    assign snk_data    = kd[114:0];
    assign kr[4:0]     = snk_ready;

    genvar i, j;
    generate
        for (i = 0; i < 7; i = i + 1) begin : g_sub
            for (j = 0; j < 9; j = j + 1) begin : g_k
                // merge inputs never subscribe to merge outputs
                assign sub[9*i + j] = (route[3*j +: 3] == i) && !(i >= 5 && j >= 5);
            end
            // ready when every subscriber is ready; the events of a source
            // nobody listens to are dropped (it must not stall its processor)
            assign sr[i] = &(kr | ~sub[9*i +: 9]);
        end
        for (j = 0; j < 9; j = j + 1) begin : g_snk
            wire [2:0] s     = route[3*j +: 3];
            wire       legal = (s != 3'd7) && !(s >= 3'd5 && j >= 5);
            wire [2:0] sl    = legal ? s : 3'd0;
            // valid when the source is valid and all the other subscribers are ready
            wire [8:0] others = sub[9*sl +: 9] & ~(9'd1 << j);
            if (j < 5) begin : g_full
                assign kv[j] = legal & sv[sl] & (&(kr | ~others));
                assign kd[23*j +: 23] = sd[23*s +: 23];
            end else begin : g_base   // merge inputs: sources 0..4 only (no combinational loop)
                wire [4:0] hit = {s == 3'd4, s == 3'd3, s == 3'd2, s == 3'd1, s == 3'd0};
                assign kv[j] = (|(hit & sv[4:0])) & (&(kr | ~others));
                assign kd[23*j +: 23] = ({23{hit[0]}} & sd[22:0])  | ({23{hit[1]}} & sd[45:23]) |
                                        ({23{hit[2]}} & sd[68:46]) | ({23{hit[3]}} & sd[91:69]) |
                                        ({23{hit[4]}} & sd[114:92]);
            end
        end
    endgenerate

    ak_merge u_m0 (.clk(clk), .rst(rst),
        .a_valid(kv[5]), .a_ready(kr[5]), .a_data(kd[5*23 +: 23]),
        .b_valid(kv[6]), .b_ready(kr[6]), .b_data(kd[6*23 +: 23]),
        .o_valid(sv[5]), .o_ready(sr[5]), .o_data(sd[5*23 +: 23]));
    ak_merge u_m1 (.clk(clk), .rst(rst),
        .a_valid(kv[7]), .a_ready(kr[7]), .a_data(kd[7*23 +: 23]),
        .b_valid(kv[8]), .b_ready(kr[8]), .b_data(kd[8*23 +: 23]),
        .o_valid(sv[6]), .o_ready(sr[6]), .o_data(sd[6*23 +: 23]));
endmodule

// Frame merge: forwards frame A without its end marker, then frame B with it.
module ak_merge (
    input         clk,
    input         rst,
    input         a_valid,
    output        a_ready,
    input  [22:0] a_data,
    input         b_valid,
    output        b_ready,
    input  [22:0] b_data,
    output        o_valid,
    input         o_ready,
    output [22:0] o_data
);
    reg second;
    wire a_eof = a_data[22];
    assign o_valid = second ? b_valid : (a_valid & ~a_eof);
    assign o_data  = second ? b_data : a_data;
    assign a_ready = ~second & (a_eof | o_ready);
    assign b_ready = second & o_ready;
    always @(posedge clk) begin
        if (rst) second <= 1'b0;
        else if (!second) begin
            if (a_valid && a_eof) second <= 1'b1;
        end else if (b_valid && o_ready && b_data[22]) second <= 1'b0;
    end
endmodule
