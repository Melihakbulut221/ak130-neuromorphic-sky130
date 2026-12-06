`timescale 1ns/1ps
// End-to-end test of AK130-1500 through SPI: MNIST network on four processors
// (layer 1 split over two of them), compared with the bit-exact software model.
module tb_1500;
`include "m1500_tb.vh"
`include "m1500_mem0.vh"
`include "m1500_mem1.vh"
`include "m1500_mem2.vh"
`include "m1500_mem3.vh"
    reg clk = 0, rst_n = 0;
    reg sck = 0, csn = 1, mosi = 0;
    wire miso, irq, busy, in_rdy, eo_valid, ei_ready;
    wire [22:0] eo_data;
    always #20 clk = ~clk;

    ak130_1500 dut (.clk(clk), .rst_n(rst_n), .sck(sck), .csn(csn), .mosi(mosi), .miso(miso),
                    .irq(irq), .busy(busy), .in_rdy(in_rdy),
                    .ei_valid(1'b0), .ei_ready(ei_ready), .ei_data(23'd0),
                    .eo_valid(eo_valid), .eo_ready(1'b1), .eo_data(eo_data));

    reg [31:0] mem0 [0:511];
    reg [31:0] mem1 [0:511];
    reg [31:0] mem2 [0:511];
    reg [31:0] mem3 [0:511];
    reg [23:0] vec [0:NVEC-1];
    reg [31:0] exp [0:2*NIMG-1];
    reg [31:0] rd;
    integer i, img, vi, bad, hit, ovf, t, lim;
    reg [63:0] cyc_sum;
    reg [1023:0] vcd_file;
    integer vcd_on;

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
    // one event word; the host honours in_rdy (the chip has a one-event input register)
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

    initial begin
        $readmemh("build/m1500_mem0.hex", mem0);
        $readmemh("build/m1500_mem1.hex", mem1);
        $readmemh("build/m1500_mem2.hex", mem2);
        $readmemh("build/m1500_mem3.hex", mem3);
        $readmemh("build/m1500_vec.hex", vec);
        $readmemh("build/m1500_exp.hex", exp);
`ifndef VERILATOR
        vcd_on = $value$plusargs("vcd=%s", vcd_file);
`else
        vcd_on = 0;
`endif
        #400 rst_n = 1; #400;
        rreg(8'h03);
        if (rd !== 32'hA1301500) begin $display("FAIL: ID %h", rd); $finish; end
        wmem_begin(16'h0000); for (i = 0; i < NW0; i = i + 1) spi_bits(mem0[i], 32); #160 csn = 1; #320;
        wmem_begin(16'h1000); for (i = 0; i < NW1; i = i + 1) spi_bits(mem1[i], 32); #160 csn = 1; #320;
        wmem_begin(16'h2000); for (i = 0; i < NW2; i = i + 1) spi_bits(mem2[i], 32); #160 csn = 1; #320;
        wmem_begin(16'h3000); for (i = 0; i < NW3; i = i + 1) spi_bits(mem3[i], 32); #160 csn = 1; #320;
        // mesh: host -> p0, p1 ; merge0(p0, p1) -> p2 -> p3 -> host out
        wreg(8'h08, {3'd7, 3'd7, 3'd2, 3'd1, 3'd4, 3'd3, 3'd5, 3'd0, 3'd0});
        wreg(8'h09, 32'd3);
        wreg(8'h13, 32'd2);
        wreg(8'h00, 32'hF);
        #2000; t = 0;
        while (busy && t < 100000) begin #400; t = t + 1; end
        bad = 0; hit = 0; vi = 0; cyc_sum = 0;
        if (!$value$plusargs("nimg=%d", lim)) lim = NIMG;
        for (img = 0; img < lim; img = img + 1) begin
            csn = 0; #160; spi_bits(8'h04, 8);
            while (vec[vi][22] !== 1'b1) begin ev24(vec[vi]); vi = vi + 1; end
            ev24(vec[vi]); vi = vi + 1;
            // wait until the eof word is taken: STATUS.done still holds the previous frame's result
            while (!in_rdy) #40;
            #160 csn = 1;
`ifndef VERILATOR
            // activity window for the power estimate: 20000 clock cycles of frame 1, from its last event
            if (vcd_on && img == 1) begin
                $dumpfile(vcd_file); $dumpvars(0, dut); #800000;
                $display("activity window written"); $finish;
            end
`endif
            #2000;
            t = 0;
            while (!irq && t < 100000) begin #400; t = t + 1; end
            if (!irq) begin $display("FAIL: no result for image %0d", img); $finish; end
            #320;
            rreg(8'h02);
            if (rd !== exp[2*img]) begin
                bad = bad + 1;
                if (bad < 10) $display("MISMATCH img %0d: got %h expected %h", img, rd, exp[2*img]);
            end
            if (rd[8:0] == exp[2*img+1][8:0]) hit = hit + 1;
            rreg(8'h05); cyc_sum = cyc_sum + {32'd0, rd};
        end
        rreg(8'h01); ovf = {31'd0, rd[2]};
        rreg(8'h04);
        $display("frames %0d  mismatches %0d  overflow %0d  correct %0d / %0d  avg cycles after last event %0d",
                 rd, bad, ovf, hit, lim, cyc_sum / lim);
        if (bad == 0 && ovf == 0 && rd == lim) $display("PASS"); else $display("FAIL");
        $finish;
    end
endmodule
