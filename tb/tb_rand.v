`timescale 1ns/1ps
// Random-network regression on one neural processor (the Pico top level with
// larger behavioural memories): every network of model/random_nets.py is
// loaded and run frame by frame; results must equal the software model.
module tb_rand;
`include "rand_tb.vh"
    reg clk = 0, rst_n = 0;
    reg sck = 0, csn = 1, mosi = 0;
    wire miso, irq, busy;
    always #20 clk = ~clk;

    ak130_pico #(.WA(12), .PA(12)) dut (.clk(clk), .rst_n(rst_n), .sck(sck), .csn(csn), .mosi(mosi),
                                        .miso(miso), .irq(irq), .busy(busy));

    reg [31:0] mem [0:NWORDS-1];
    reg [23:0] vec [0:NVEC-1];
    reg [31:0] exp [0:NFR-1];
    reg [31:0] tab [0:4*NNET-1];
    reg [31:0] rd;
    integer i, net, fr, vi, ei, bad, badnets, nb, ovf, t, m_off, m_n, n_lay, n_fr, lim, want;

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
        $readmemh("build/rand_mem.hex", mem);
        $readmemh("build/rand_vec.hex", vec);
        $readmemh("build/rand_exp.hex", exp);
        $readmemh("build/rand_tab.hex", tab);
        bad = 0; badnets = 0; ovf = 0; vi = 0; ei = 0; want = 0;
        if (!$value$plusargs("nnet=%d", lim)) lim = NNET;
        for (net = 0; net < lim; net = net + 1) begin
            m_off = tab[4*net]; m_n = tab[4*net+1]; n_lay = tab[4*net+2]; n_fr = tab[4*net+3];
            if (net < 3) $display("network %0d: %0d words, %0d layers, %0d frames", net, m_n, n_lay, n_fr);
            rst_n = 0; #400 rst_n = 1; #400;
            csn = 0; #160; spi_bits(8'h01, 8); spi_bits(16'h0000, 16);
            for (i = 0; i < m_n; i = i + 1) spi_bits(mem[m_off + i], 32);
            #160 csn = 1; #320;
            wreg(8'h00, 32'h100 | n_lay);
            #2000; t = 0;
            while (busy && t < 100000) begin #400; t = t + 1; end
            nb = 0; want = want + n_fr;
            if (net < 3) $display("  ready at %0t, busy %b irq %b", $time, busy, irq);
            for (fr = 0; fr < n_fr; fr = fr + 1) begin
                csn = 0; #160; spi_bits(8'h04, 8);
                while (vec[vi][22] !== 1'b1) begin
                    t = 0; while (busy && t < 100000) begin #400; t = t + 1; end
                    spi_bits({8'd0, vec[vi]}, 24); vi = vi + 1;
                end
                t = 0; while (busy && t < 100000) begin #400; t = t + 1; end
                spi_bits({8'd0, vec[vi]}, 24); vi = vi + 1;
                #160 csn = 1;
                #2000; t = 0;
                while (!irq && t < 1000000) begin #400; t = t + 1; end
                if (!irq) begin $display("FAIL: no result, network %0d frame %0d", net, fr); $finish; end
                #320;
                rreg(8'h02);
                if (rd !== exp[ei]) begin
                    nb = nb + 1;
                    if (bad < 12) $display("MISMATCH net %0d (%0d layers) frame %0d: got %h expected %h", net, n_lay, fr, rd, exp[ei]);
                    bad = bad + 1;
                end
                ei = ei + 1;
                if (net < 2) $display("  frame %0d result %h", fr, rd);
            end
            rreg(8'h01); if (rd[2]) ovf = ovf + 1;
            if (nb != 0) badnets = badnets + 1;
            if (net < 8 || net % 50 == 0) $display("  after network %0d: frames %0d vectors %0d want %0d", net, ei, vi, want);
        end
        $display("random networks %0d  frames %0d  mismatching frames %0d in %0d networks  overflow %0d", lim, ei, bad, badnets, ovf);
        if (bad == 0 && ovf == 0 && ei == want && want != 0) $display("PASS"); else $display("FAIL");
        $finish;
    end
endmodule
