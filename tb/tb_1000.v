`timescale 1ns/1ps
// End-to-end test of the AK130-1000 system-on-chip: boot the firmware over
// SPI, stream raw pixels through the mailbox, let the chip learn the
// classifier from a few labelled frames, then classify unseen frames.
// Every result is compared with the bit-exact software model.
module tb_1000;
`include "m1000_tb.vh"
`include "m1000_mem0.vh"
`include "m1000_mem1.vh"
`include "m1000_mem2.vh"
`include "m1000_mem3.vh"
`include "m1000_fw.vh"
    reg clk = 0, rst_n = 0;
    reg sck = 0, csn = 1, mosi = 0;
    wire miso, irq, busy, host_rdy, uart_tx, eo_valid, ei_ready;
    wire [22:0] eo_data;
    wire [7:0] gpio_out;
    always #20 clk = ~clk;

    ak130_1000 dut (.clk(clk), .rst_n(rst_n), .sck(sck), .csn(csn), .mosi(mosi), .miso(miso),
                    .irq(irq), .busy(busy), .host_rdy(host_rdy), .uart_tx(uart_tx),
                    .gpio_out(gpio_out), .gpio_in(8'h5A),
                    .ei_valid(1'b0), .ei_ready(ei_ready), .ei_data(23'd0),
                    .eo_valid(eo_valid), .eo_ready(1'b1), .eo_data(eo_data));

    reg [31:0] mem0 [0:511];
    reg [31:0] mem1 [0:511];
    reg [31:0] mem2 [0:511];
    reg [31:0] mem3 [0:511];
    reg [31:0] fw   [0:1023];
    reg [31:0] mb   [0:NMB-1];
    reg [31:0] exp  [0:3*NFR-1];
    reg [31:0] rd;
    integer i, fr, bad, hit, ntest, t, uart_n, gbad, lim;
    reg [7:0] uch;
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
    task wreg(input [7:0] a, input [31:0] d);
        begin csn = 0; #160; spi_bits(8'h02, 8); spi_bits({24'd0, a}, 8); spi_bits(d, 32); #160 csn = 1; #320; end
    endtask
    task rreg(input [7:0] a);
        begin csn = 0; #160; spi_bits(8'h03, 8); spi_bits({24'd0, a}, 8); spi_bits(0, 32); #160 csn = 1; #320; end
    endtask
    task wblk_begin(input [7:0] cmd, input [15:0] a);
        begin csn = 0; #160; spi_bits({24'd0, cmd}, 8); spi_bits({16'd0, a}, 16); end
    endtask

    // UART monitor (divider 3 -> 4 clocks per bit)
    initial begin
        uart_n = 0;
        forever begin
            @(negedge uart_tx);
            #(160 + 80);
            for (t = 0; t < 8; t = t + 1) begin uch[t] = uart_tx; #160; end
            uart_n = uart_n + 1;
            if (uart_n <= 12) $write("%c", uch);
        end
    end

    integer w;
    initial begin
        $readmemh("build/m1000_mem0.hex", mem0);
        $readmemh("build/m1000_mem1.hex", mem1);
        $readmemh("build/m1000_mem2.hex", mem2);
        $readmemh("build/m1000_mem3.hex", mem3);
        $readmemh("build/m1000_fw.hex", fw);
        $readmemh("build/m1000_mbox.hex", mb);
        $readmemh("build/m1000_exp.hex", exp);
`ifndef VERILATOR
        vcd_on = $value$plusargs("vcd=%s", vcd_file);
`else
        vcd_on = 0;
`endif
        #400 rst_n = 1; #400;
        rreg(8'h03);
        if (rd !== 32'hA1301000) begin $display("FAIL: ID %h", rd); $finish; end
        wblk_begin(8'h01, 16'h0000); for (i = 0; i < NW0; i = i + 1) spi_bits(mem0[i], 32); #160 csn = 1; #320;
        wblk_begin(8'h01, 16'h1000); for (i = 0; i < NW1; i = i + 1) spi_bits(mem1[i], 32); #160 csn = 1; #320;
        wblk_begin(8'h01, 16'h2000); for (i = 0; i < NW2; i = i + 1) spi_bits(mem2[i], 32); #160 csn = 1; #320;
        wblk_begin(8'h01, 16'h3000); for (i = 0; i < NW3; i = i + 1) spi_bits(mem3[i], 32); #160 csn = 1; #320;
        wblk_begin(8'h05, 16'h0000); for (i = 0; i < NFW; i = i + 1) spi_bits(fw[i], 32); #160 csn = 1; #320;
        wreg(8'h0C, 32'd1);                       // release the CPU
        bad = 0; hit = 0; ntest = 0; fr = 0; gbad = 0;
        if (!$value$plusargs("nfr=%d", lim)) lim = NFR;
        for (w = 0; w < NMB && fr < lim; w = w + 1) begin
            t = 0;
            while (!host_rdy && t < 200000) begin #400; t = t + 1; end
            if (!host_rdy) begin $display("FAIL: mailbox stuck at word %0d", w); $finish; end
            wreg(8'h30, mb[w]);
            if (mb[w][31:28] == 4'd2) begin
`ifndef VERILATOR
                // activity window for the power estimate: 20000 clock cycles of frame 1, from its last pixel
                if (vcd_on && fr == 1) begin
                    $dumpfile(vcd_file); $dumpvars(0, dut); #800000;
                    $display("activity window written"); $finish;
                end
`endif
                t = 0;
                while (!irq && t < 200000) begin #400; t = t + 1; end
                if (!irq) begin $display("FAIL: no result for frame %0d", fr); $finish; end
                rreg(8'h32);
                if (rd !== exp[3*fr]) begin
                    bad = bad + 1;
                    if (bad < 10) $display("MISMATCH frame %0d result: got %h expected %h", fr, rd, exp[3*fr]);
                end
                if (exp[3*fr+2][8]) begin
                    ntest = ntest + 1;
                    if (rd[8:2] == exp[3*fr+2][6:0]) hit = hit + 1;
                    if (gpio_out !== {1'b0, rd[8:2]}) gbad = gbad + 1;
                end
                rreg(8'h33);
                if (rd !== exp[3*fr+1]) begin
                    bad = bad + 1;
                    if (bad < 10) $display("MISMATCH frame %0d swapped: got %h expected %h", fr, rd, exp[3*fr+1]);
                end
                wreg(8'h35, 32'd0);
                fr = fr + 1;
            end
        end
        rreg(8'h01);
        $display("");
        $display("frames %0d  mismatches %0d  overflow %0d  gpio errors %0d  uart bytes %0d  test correct %0d / %0d",
                 fr, bad, rd[2], gbad, uart_n, hit, ntest);
        if (bad == 0 && rd[2] == 1'b0 && gbad == 0 && fr == lim && uart_n >= 2 * lim) $display("PASS"); else $display("FAIL");
        $finish;
    end
endmodule
