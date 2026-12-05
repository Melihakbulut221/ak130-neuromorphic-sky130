// Synchronous RAM, one write port + one read port, 1-cycle read latency.
// Behavioural version: maps to flip-flops in synthesis (used by AK130-Pico)
// and is the simulation model behind the SRAM-macro wrapper of the big chips.
module ak_ram #(parameter AW = 8, parameter DW = 32) (
    input               clk,
    input               we,
    input  [AW-1:0]     waddr,
    input  [DW-1:0]     wdata,
    input               re,
    input  [AW-1:0]     raddr,
    output reg [DW-1:0] rdata
);
    reg [DW-1:0] mem [0:(1<<AW)-1];
    always @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        if (re) rdata <= mem[raddr];
    end
endmodule
