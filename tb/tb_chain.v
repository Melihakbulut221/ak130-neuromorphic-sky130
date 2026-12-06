`timescale 1ns/1ps
// Two AK130-1500 chips chained through their parallel event ports. The MNIST
// network is spread over both: chip A runs layer 1 (split over two
// processors) and layer 2 and sends its events out; chip B receives them on
// its parallel input and runs layers 3 and 4. Results must equal the
// software model, exactly as on one chip.
module tb_chain;
`include "m1500_tb.vh"
`include "m1500_mem0.vh"
`include "m1500_mem1.vh"
`include "m1500_mem2.vh"
`include "m1500_mem3.vh"
    reg clk = 0, rst_n = 0;
    reg sck = 0, csn_a = 1, csn_b = 1, mosi = 0;
    wire miso_a, miso_b, irq_a, irq_b, busy_a, busy_b, in_rdy, in_rdy_b;
    wire link_valid, link_ready, eo_valid_b, ei_ready_a;
    wire [22:0] link_data, eo_data_b;
    wire miso = csn_b ? miso_a : miso_b;
    wire busy = busy_a | busy_b;
    always #20 clk = ~clk;

    ak130_1500 chip_a (.clk(clk), .rst_n(rst_n), .sck(sck), .csn(csn_a), .mosi(mosi), .miso(miso_a),
                       .irq(irq_a), .busy(busy_a), .in_rdy(in_rdy),
                       .ei_valid(1'b0), .ei_ready(ei_ready_a), .ei_data(23'd0),
                       .eo_valid(link_valid), .eo_ready(link_ready), .eo_data(link_data));
    ak130_1500 chip_b (.clk(clk), .rst_n(rst_n), .sck(sck), .csn(csn_b), .mosi(mosi), .miso(miso_b),
                       .irq(irq_b), .busy(busy_b), .in_rdy(in_rdy_b),
                       .ei_valid(link_valid), .ei_ready(link_ready), .ei_data(link_data),
                       .eo_valid(eo_valid_b), .eo_ready(1'b1), .eo_data(eo_data_b));

    reg [31:0] mem0 [0:511];
    reg [31:0] mem1 [0:511];
    reg [31:0] mem2 [0:511];
    reg [31:0] mem3 [0:511];
    reg [23:0] vec [0:NVEC-1];
    reg [31:0] exp [0:2*NIMG-1];
    reg [31:0] rd;
    reg sel_b;
    integer i, img, vi, bad, hit, ovf, t, lim, link_events;
    always @(posedge clk) if (link_valid && link_ready && !link_data[22]) link_events = link_events + 1;

    task spi_bits(input [31:0] d, input integer n);
        integer k;
        begin
            for (k = n - 1; k >= 0; k = k - 1) begin
                mosi = d[k];
                #160 sck = 1;
                rd = {rd[30:0], miso};
                #160 sck = 0;
            end
        end
    endtask
    task cs(input v);
        begin if (sel_b) csn_b = v; else csn_a = v; end
    endtask
    task ev24(input [23:0] e);
        begin
            while (!in_rdy) #40;
            spi_bits({8'd0, e}, 24);
        end
    endtask
    task wreg(input [7:0] a, input [31:0] d);
        begin cs(0); #160; spi_bits(8'h02, 8); spi_bits(a, 8); spi_bits(d, 32); #160 cs(1); #320; end
    endtask
    task rreg(input [7:0] a);
        begin cs(0); #160; spi_bits(8'h03, 8); spi_bits(a, 8); spi_bits(0, 32); #160 cs(1); #320; end
    endtask
    task wmem_begin(input [15:0] a);
        begin cs(0); #160; spi_bits(8'h01, 8); spi_bits(a, 16); end
    endtask

    initial begin
        $readmemh("build/m1500_mem0.hex", mem0);
        $readmemh("build/m1500_mem1.hex", mem1);
        $readmemh("build/m1500_mem2.hex", mem2);
        $readmemh("build/m1500_mem3.hex", mem3);
        $readmemh("build/m1500_vec.hex", vec);
        $readmemh("build/m1500_exp.hex", exp);
        link_events = 0;
        #400 rst_n = 1; #400;
        // chip A: host -> p0, p1 ; merge0(p0, p1) -> p2 -> parallel event output
        sel_b = 0;
        wmem_begin(16'h0000); for (i = 0; i < NW0; i = i + 1) spi_bits(mem0[i], 32); #160 cs(1); #320;
        wmem_begin(16'h1000); for (i = 0; i < NW1; i = i + 1) spi_bits(mem1[i], 32); #160 cs(1); #320;
        wmem_begin(16'h2000); for (i = 0; i < NW2; i = i + 1) spi_bits(mem2[i], 32); #160 cs(1); #320;
        wreg(8'h08, {3'd7, 3'd7, 3'd2, 3'd1, 3'd3, 3'd7, 3'd5, 3'd0, 3'd0});
        wreg(8'h09, 32'd2);
        wreg(8'h00, 32'hF);
        // chip B: parallel event input -> p0 (layers 3 and 4)
        sel_b = 1;
        wmem_begin(16'h0000); for (i = 0; i < NW3; i = i + 1) spi_bits(mem3[i], 32); #160 cs(1); #320;
        wreg(8'h08, {3'd7, 3'd7, 3'd7, 3'd7, 3'd7, 3'd7, 3'd7, 3'd7, 3'd0});
        wreg(8'h09, 32'd0);
        wreg(8'h10, 32'd2);
        wreg(8'h00, 32'hF);
        #2000; t = 0;
        while (busy && t < 100000) begin #400; t = t + 1; end
        bad = 0; hit = 0; vi = 0;
        if (!$value$plusargs("nimg=%d", lim)) lim = NIMG;
        for (img = 0; img < lim; img = img + 1) begin
            sel_b = 1; wreg(8'h01, 32'd0);           // clear chip B's result flag
            sel_b = 0;
            cs(0); #160; spi_bits(8'h04, 8);
            while (vec[vi][22] !== 1'b1) begin ev24(vec[vi]); vi = vi + 1; end
            ev24(vec[vi]); vi = vi + 1;
            // wait until the eof word is taken: STATUS.done still holds the previous frame's result
            while (!in_rdy) #40;
            #160 cs(1);
            #2000;
            t = 0;
            while (!irq_b && t < 100000) begin #400; t = t + 1; end
            if (!irq_b) begin
                $display("FAIL: no result for image %0d (link events %0d, link valid %b ready %b, busy a %b b %b, irq a %b)",
                         img, link_events, link_valid, link_ready, busy_a, busy_b, irq_a);
                sel_b = 0; rreg(8'h01); $display("  chip A status %h", rd); rreg(8'h08); $display("  chip A route %h", rd);
                sel_b = 1; rreg(8'h01); $display("  chip B status %h", rd); rreg(8'h08); $display("  chip B route %h", rd);
                rreg(8'h10); $display("  chip B layers of p0 %h", rd);
                $finish;
            end
            #320;
            sel_b = 1;
            rreg(8'h02);
            if (rd !== exp[2*img]) begin
                bad = bad + 1;
                if (bad < 10) $display("MISMATCH img %0d: got %h expected %h", img, rd, exp[2*img]);
            end
            if (rd[8:0] == exp[2*img+1][8:0]) hit = hit + 1;
        end
        sel_b = 0; rreg(8'h01); ovf = {31'd0, rd[2]};
        sel_b = 1; rreg(8'h04);
        $display("two chips: frames %0d  mismatches %0d  overflow %0d  correct %0d / %0d  events over the link %0d",
                 rd, bad, ovf, hit, lim, link_events);
        if (bad == 0 && ovf == 0 && rd == lim && link_events != 0) $display("PASS"); else $display("FAIL");
        $finish;
    end
endmodule
