`timescale 1ns/1ps
// End-to-end test of AK130-Pico through its SPI port: load the memory image,
// send every test image as events, compare the chip's answer with the
// bit-exact software model.
module tb_pico;
`include "pico_tb.vh"
    reg clk = 0, rst_n = 0;
    reg sck = 0, csn = 1, mosi = 0;
    wire miso, irq, busy;
    always #20 clk = ~clk;                       // 25 MHz

    ak130_pico dut (.clk(clk), .rst_n(rst_n), .sck(sck), .csn(csn), .mosi(mosi),
                    .miso(miso), .irq(irq), .busy(busy));

    reg [31:0] mem [0:NWORDS-1];
    reg [23:0] vec [0:NVEC-1];
    reg [31:0] exp [0:2*NIMG-1];
    reg [31:0] rd;
    integer i, img, vi, bad, hit, ovf, t, lim;
    reg [63:0] cyc_sum;
    reg [1023:0] vcd_file;
    integer vcd_on;
    reg vcd_go = 0;
`ifndef VERILATOR
    // the activity window is at most 30000 clock cycles (keeps the gate-level VCD small)
    initial begin wait (vcd_go); #1200000; $display("activity window written"); $finish; end
`endif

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
        begin csn = 0; #160; spi_bits(8'h02, 8); spi_bits(a, 8); spi_bits(d, 32); #160 csn = 1; #320; end
    endtask
    task rreg(input [7:0] a);
        begin csn = 0; #160; spi_bits(8'h03, 8); spi_bits(a, 8); spi_bits(0, 32); #160 csn = 1; #320; end
    endtask

    initial begin
        $readmemh("build/pico_mem.hex", mem);
        $readmemh("build/pico_vec.hex", vec);
        $readmemh("build/pico_exp.hex", exp);
`ifndef VERILATOR
        vcd_on = $value$plusargs("vcd=%s", vcd_file);
`else
        vcd_on = 0;
`endif
        #400 rst_n = 1; #400;
        rreg(8'h03);
        if (rd !== 32'hA1300001) begin $display("FAIL: ID %h", rd); $finish; end
        // memory image
        csn = 0; #160; spi_bits(8'h01, 8); spi_bits(16'h0000, 16);
        for (i = 0; i < NWORDS; i = i + 1) spi_bits(mem[i], 32);
        #160 csn = 1; #320;
        wreg(8'h00, 32'h100 | NLAYERS);
        #2000; t = 0;
        while (busy && t < 100000) begin #400; t = t + 1; end
        bad = 0; hit = 0; vi = 0; cyc_sum = 0;
        if (!$value$plusargs("nimg=%d", lim)) lim = NIMG;
        for (img = 0; img < lim; img = img + 1) begin
`ifndef VERILATOR
            // activity window for the power estimate: one whole frame, then stop
            if (vcd_on && img == 1) begin $dumpfile(vcd_file); $dumpvars(0, dut); vcd_go = 1; end
            if (vcd_on && img == 2) begin $display("activity window written"); $finish; end
`endif
            csn = 0; #160; spi_bits(8'h04, 8);
            // the host waits for the chip: it has a one-event input register and no FIFO
            while (vec[vi][22] !== 1'b1) begin
                while (busy) #40;
                spi_bits({8'd0, vec[vi]}, 24); vi = vi + 1;
            end
            while (busy) #40;
            spi_bits({8'd0, vec[vi]}, 24); vi = vi + 1;
            #160 csn = 1;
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
