`timescale 1ns/1ps
// AK130-1000X through SPI (CPU held in reset), with the MNIST network of the
// 1500 test and the same expected results from the bit-exact model.
//  phase 1: the frame is broadcast to all 20 nodes; each runs the whole
//           network on its four processors (80 processors busy). All 20
//           results must equal the model.
//  phase 2: ten chained pairs. Node 2m runs layers 1-2 and sends its events
//           through the router to node 2m+1, which runs layers 3-4.
module tb_1000x;
`include "m1500_tb.vh"
`include "m1500_mem0.vh"
`include "m1500_mem1.vh"
`include "m1500_mem2.vh"
`include "m1500_mem3.vh"
    localparam NODES = 20;
    reg clk = 0, rst_n = 0;
    reg sck = 0, csn = 1, mosi = 0;
    wire miso, irq, busy, host_rdy, in_rdy, uart_tx, ei_ready, eo_valid;
    wire [7:0] gpio_out;
    wire [22:0] eo_data;
    always #20 clk = ~clk;
    reg ei_v = 0;
    reg [22:0] ei_d = 0;
    reg [2:0] eo_d = 0;
    wire eo_ack = eo_d[2];

`ifdef GLS
    ak130_1000x dut (                      // the synthesized netlist has no parameters
`else
    ak130_1000x #(.NODES(NODES)) dut (
`endif
        .clk(clk), .rst_n(rst_n), .sck(sck), .csn(csn), .mosi(mosi), .miso(miso),
        .irq(irq), .busy(busy), .host_rdy(host_rdy), .in_rdy(in_rdy), .uart_tx(uart_tx),
        .gpio_out(gpio_out), .gpio_in(8'd0),
        .ei_valid(ei_v), .ei_ready(ei_ready), .ei_data(ei_d),
        .eo_valid(eo_valid), .eo_ready(eo_ack), .eo_data(eo_data));

    // the event ports are four-phase handshakes: the testbench is the neighbouring chip on both sides.  Its receiver
    // acknowledges three clocks after eo_valid changes and keeps the data of every event it gets.
    reg        eo_v1 = 0;
    integer    eo_cnt = 0;
    reg [22:0] eo_got [0:3];
    always @(posedge clk) begin
        eo_d <= {eo_d[1:0], eo_valid === 1'b1};
        eo_v1 <= eo_valid === 1'b1;
        if (eo_valid === 1'b1 && !eo_v1) begin if (eo_cnt < 4) eo_got[eo_cnt] <= eo_data; eo_cnt <= eo_cnt + 1; end
    end

    reg [31:0] mem0 [0:511];
    reg [31:0] mem1 [0:511];
    reg [31:0] mem2 [0:511];
    reg [31:0] mem3 [0:511];
    reg [23:0] vec [0:NVEC-1];
    reg [31:0] exp [0:2*NIMG-1];
    reg [31:0] rd;
    integer i, n, img, vi, bad, hit, t, lim, link_events, frames1, frames2;
    integer ph;     // +phase=1: broadcast only, +phase=2: chained pairs and event ports only (two parallel gate-level jobs); default both
    reg [63:0] cyc_sum;
`ifndef GLS
    always @(posedge clk) if (dut.sv[1] && dut.sr[1] && !dut.sd[45]) link_events = link_events + 1;
`endif

    task spi_bits(input [31:0] d, input integer nb);
        integer k;
        begin
            for (k = nb - 1; k >= 0; k = k - 1) begin
                mosi = d[k];
                #160 sck = 1;
                rd = {rd[30:0], miso};
                #160 sck = 0;
            end
        end
    endtask
    task ev24(input [23:0] e);
        begin
            while (!in_rdy) #40;
            spi_bits({8'd0, e}, 24);
        end
    endtask
    task wreg(input [7:0] a, input [31:0] d);
        begin csn = 0; #160; spi_bits(8'h02, 8); spi_bits(a, 8); spi_bits(d, 32); #160 csn = 1; #320; end
    endtask
    task rreg(input [7:0] a);
        begin csn = 0; #160; spi_bits(8'h03, 8); spi_bits(a, 8); spi_bits(0, 32); #160 csn = 1; #320; end
    endtask
    task wmem_begin(input [15:0] a);
        begin csn = 0; #160; spi_bits(8'h01, 8); spi_bits(a, 16); end
    endtask
    task load(input integer which, input [1:0] np);
        integer k, nw;
        begin
            nw = which == 0 ? NW0 : which == 1 ? NW1 : which == 2 ? NW2 : NW3;
            wmem_begin({2'b0, np, 12'd0});
            for (k = 0; k < nw; k = k + 1)
                spi_bits(which == 0 ? mem0[k] : which == 1 ? mem1[k] : which == 2 ? mem2[k] : mem3[k], 32);
            #160 csn = 1; #320;
        end
    endtask
`ifdef GLS
    // gate-level runs fill the weight SRAM models directly (build/gls/backdoor.vh, written by tools/gls_backdoor.py):
    // loading 20 nodes over SPI is millions of clock cycles, more than a 5 h gate-level run gets through. Register
    // writes, events and result reads still go over SPI.
`include "gls/backdoor.vh"
`endif
    task wait_idle;
        begin
            #2000; t = 0;
            while (busy && t < 400000) begin #400; t = t + 1; end
            if (busy) begin $display("FAIL: chip stays busy"); rreg(8'h06); $display("  node busy bits %h", rd); $finish; end
        end
    endtask
    task frame;
        begin
            wreg(8'h01, 32'd0);
            csn = 0; #160; spi_bits(8'h04, 8);
            while (vec[vi][22] !== 1'b1) begin ev24(vec[vi]); vi = vi + 1; end
            ev24(vec[vi]); vi = vi + 1;
            // wait until the eof word is taken: STATUS.done still holds the previous frame's result
            while (!in_rdy) #40;
            #160 csn = 1;
            wait_idle;
            rreg(8'h01);
            if (!rd[1]) begin $display("FAIL: no done flag for image %0d", img); $finish; end
            if (rd[2]) begin $display("FAIL: event overflow"); $finish; end
        end
    endtask

    initial begin
        $readmemh("build/m1500_mem0.hex", mem0);
        $readmemh("build/m1500_mem1.hex", mem1);
        $readmemh("build/m1500_mem2.hex", mem2);
        $readmemh("build/m1500_mem3.hex", mem3);
        $readmemh("build/m1500_vec.hex", vec);
        $readmemh("build/m1500_exp.hex", exp);
        link_events = 0;
        if (!$value$plusargs("nimg=%d", lim)) lim = 3;
        if (!$value$plusargs("phase=%d", ph)) ph = 0;
        #400 rst_n = 1; #400;
        rreg(8'h03);
        if (rd !== 32'hA1301080) begin $display("FAIL: ID %h", rd); $finish; end

        // ---------------------------------------------------------------- phase 1: broadcast
        for (n = 0; n < NODES; n = n + 1) begin
            wreg(8'h0D, n);
`ifdef GLS
            bd_load(0, n, 0); bd_load(1, n, 1); bd_load(2, n, 2); bd_load(3, n, 3);
`else
            load(0, 2'd0); load(1, 2'd1); load(2, 2'd2); load(3, 2'd3);
`endif
            // local mesh: in -> p0, p1 ; merge0(p0, p1) -> p2 -> p3
            wreg(8'h88, {3'd7, 3'd7, 3'd2, 3'd1, 3'd7, 3'd3, 3'd5, 3'd0, 3'd0});
            wreg(8'h89, 32'd3);
            wreg(8'h93, 32'd2);
            wreg(8'h60 + n, 32'd0);                  // node input <- host
`ifdef GLS
            $display("%0t ps: node %0d set up", $time, n);   // progress of the slow gate-level run
`endif
        end
        wreg(8'h09, NODES - 1);
        wreg(8'h00, 32'hF);
        wait_idle;
        bad = 0; hit = 0; vi = 0; cyc_sum = 0;
        // phase 2 sends the images after the first lim: skip their events when phase 1 does not run
        if (ph == 2) for (img = 0; img < lim; img = img + 1) begin
            while (vec[vi][22] !== 1'b1) vi = vi + 1;
            vi = vi + 1;
        end
        for (img = 0; img < (ph == 2 ? 0 : lim); img = img + 1) begin
            frame;
            rreg(8'h05); cyc_sum = cyc_sum + {32'd0, rd};
            for (n = 0; n < NODES; n = n + 1) begin
                wreg(8'h0D, n);
                rreg(8'h82);
                if (rd !== exp[2*img]) begin
                    bad = bad + 1;
                    if (bad < 10) $display("MISMATCH phase 1 img %0d node %0d: got %h expected %h", img, n, rd, exp[2*img]);
                end
                if (rd[8:0] == exp[2*img+1][8:0]) hit = hit + 1;
            end
        end
        rreg(8'h04); frames1 = rd;
        $display("broadcast: frames %0d  node results %0d  mismatches %0d  correct %0d  avg cycles after last event %0d",
                 frames1, lim * NODES, bad, hit, cyc_sum / lim);
        if (ph == 1) begin
            if (bad == 0 && frames1 == lim) $display("PASS"); else $display("FAIL");
            $finish;
        end

        // ---------------------------------------------------------------- phase 2: ten chained pairs
        for (n = 0; n < NODES; n = n + 2) begin
            wreg(8'h0D, n);
            // first node of the pair: in -> p0, p1 ; merge0 -> p2 -> node output
            wreg(8'h88, {3'd7, 3'd7, 3'd2, 3'd1, 3'd3, 3'd7, 3'd5, 3'd0, 3'd0});
            wreg(8'h0D, n + 1);
`ifdef GLS
            bd_load(3, n + 1, 0);
`else
            load(3, 2'd0);
`endif
            wreg(8'h88, {3'd7, 3'd7, 3'd7, 3'd7, 3'd7, 3'd7, 3'd7, 3'd7, 3'd0});
            wreg(8'h89, 32'd0);
            wreg(8'h90, 32'd2);
            wreg(8'h60 + n + 1, n + 1);              // second node's input <- first node
        end
        wreg(8'h00, 32'hF);
        wait_idle;
        hit = 0;
        for (img = 0; img < lim; img = img + 1) begin
            frame;
            for (n = 1; n < NODES; n = n + 2) begin
                wreg(8'h0D, n);
                rreg(8'h82);
                if (rd !== exp[2*(lim+img)]) begin
                    bad = bad + 1;
                    if (bad < 10) $display("MISMATCH phase 2 img %0d node %0d: got %h expected %h", img, n, rd, exp[2*(lim+img)]);
                end
                if (rd[8:0] == exp[2*(lim+img)+1][8:0]) hit = hit + 1;
            end
        end
        rreg(8'h04); frames2 = rd;

        // ---------------------------------------------------------------- event ports (four-phase handshakes)
        // the event output listens to the host: one event pushed over SPI and one sent into ei_* must both come out
        wreg(8'h60 + NODES, 32'd0);
        csn = 0; #160; spi_bits(8'h04, 8); ev24(24'h01_2345); while (!in_rdy) #40; #160 csn = 1; #320;
        ei_d = 23'h05_5AA5; #40 ei_v = 1;
        t = 0; while (ei_ready !== 1'b1 && t < 200) begin #40; t = t + 1; end
        #40 ei_v = 0;
        while (ei_ready !== 1'b0 && t < 400) begin #40; t = t + 1; end
        #4000;
        if (t >= 400 || eo_cnt != 2 || eo_got[0] !== 23'h01_2345 || eo_got[1] !== 23'h05_5AA5) begin
            $display("FAIL: event ports: %0d events out (%h %h), handshake steps %0d", eo_cnt, eo_got[0], eo_got[1], t);
            bad = bad + 1;
        end else $display("event ports: host event and ei event both left through eo (four-phase handshakes)");
        $display("chained pairs: frames %0d  pair results %0d  mismatches (both phases) %0d  correct %0d  events node 0 -> node 1: %0d",
                 frames2 - frames1, lim * NODES / 2, bad, hit, link_events);
`ifdef GLS
        // link_events counts internal RTL signals and stays 0 at gate level; the chained results above already need
        // every event of the first node of a pair to reach the second
        if (bad == 0 && frames1 == (ph == 2 ? 0 : lim) && frames2 == frames1 + lim) $display("PASS"); else $display("FAIL");
`else
        if (bad == 0 && frames1 == (ph == 2 ? 0 : lim) && frames2 == frames1 + lim && link_events != 0) $display("PASS"); else $display("FAIL");
`endif
        $finish;
    end
endmodule
