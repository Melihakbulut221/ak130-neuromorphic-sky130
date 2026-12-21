// SPI peripheral (mode 0, MSB first), oversampled by the system clock
// (clk must be at least 4x sck; 6x with LD_DELAY 1, 8x with LD_DELAY 2).
//   0x01 addr16 data32...   write weight/descriptor memory, address auto-increments
//   0x02 addr8  data32      write register
//   0x03 addr8  -> data32   read register
//   0x04 event24...         push input events
//   0x05 addr16 data32...   write CPU program memory (AK130-1000), address auto-increments
// event24 = {1'b0, eof, c[7:0], y[4:0], x[4:0], v[3:0]}
module ak_spi #(
    parameter LD_DELAY = 0      // n: register-read data is loaded n+1 cycles after the address (multi-cycle read path)
) (
    input             clk,
    input             rst,
    input             sck,
    input             csn,
    input             mosi,
    output            miso,
    output reg        mem_we,
    output reg        ram_we,
    output reg [15:0] mem_addr,
    output reg [31:0] mem_wdata,
    output reg        reg_we,
    output reg [7:0]  reg_addr,
    output reg [31:0] reg_wdata,
    input      [31:0] reg_rdata,
    output reg        ev_push,
    output reg [23:0] ev_data
);
    reg [2:0] sck_s;
    reg [1:0] csn_s, mosi_s;
    always @(posedge clk) begin
        if (rst) begin sck_s <= 3'b000; csn_s <= 2'b11; mosi_s <= 2'b00; end
        else begin
            sck_s  <= {sck_s[1:0], sck};
            csn_s  <= {csn_s[0], csn};
            mosi_s <= {mosi_s[0], mosi};
        end
    end
    wire rise = (sck_s[2:1] == 2'b01);
    wire fall = (sck_s[2:1] == 2'b10);
    wire sel  = ~csn_s[1];
    wire din  = mosi_s[1];

    localparam P_CMD = 2'd0, P_ADDR = 2'd1, P_DATA = 2'd2;
    reg [1:0]  phase;
    reg [7:0]  cmd;
    reg [5:0]  cnt;
    reg [31:0] sh;
    reg [31:0] tx;
    reg        ld_tx, ld_tx0, ld_tx1, first, addr_inc;

    wire [31:0] shn = {sh[30:0], din};
    wire wide = (cmd == 8'h01) | (cmd == 8'h05);
    assign miso = tx[31];

    always @(posedge clk) begin
        if (rst) begin
            phase <= P_CMD; cmd <= 0; cnt <= 0; sh <= 0; tx <= 0; ld_tx <= 0; ld_tx0 <= 0; ld_tx1 <= 0; first <= 0; addr_inc <= 0;
            mem_we <= 0; ram_we <= 0; mem_addr <= 0; mem_wdata <= 0;
            reg_we <= 0; reg_addr <= 0; reg_wdata <= 0; ev_push <= 0; ev_data <= 0;
        end else begin
            mem_we <= 1'b0; ram_we <= 1'b0; reg_we <= 1'b0; ev_push <= 1'b0; ld_tx <= 1'b0; ld_tx0 <= 1'b0; ld_tx1 <= 1'b0;
            if (ld_tx0) begin if (LD_DELAY > 1) ld_tx1 <= 1'b1; else ld_tx <= 1'b1; end
            if (ld_tx1) ld_tx <= 1'b1;
            if (addr_inc) begin mem_addr <= mem_addr + 16'd1; addr_inc <= 1'b0; end
            if (ld_tx) begin tx <= reg_rdata; first <= 1'b1; end
            if (!sel) begin
                phase <= P_CMD; cnt <= 0;
            end else begin
                if (rise) begin
                    sh  <= shn;
                    cnt <= cnt + 6'd1;
                    case (phase)
                        P_CMD: if (cnt == 6'd7) begin
                            cmd <= shn[7:0]; cnt <= 0;
                            phase <= (shn[7:0] == 8'h04) ? P_DATA : P_ADDR;
                        end
                        P_ADDR: begin
                            if (wide && cnt == 6'd15) begin
                                mem_addr <= shn[15:0]; cnt <= 0; phase <= P_DATA;
                            end
                            if (!wide && cnt == 6'd7) begin
                                reg_addr <= shn[7:0]; cnt <= 0; phase <= P_DATA;
                                if (cmd == 8'h03) begin if (LD_DELAY != 0) ld_tx0 <= 1'b1; else ld_tx <= 1'b1; end
                            end
                        end
                        default: begin
                            if (wide && cnt == 6'd31) begin
                                mem_wdata <= shn; mem_we <= (cmd == 8'h01); ram_we <= (cmd == 8'h05);
                                addr_inc <= 1'b1; cnt <= 0;
                            end
                            if (cmd == 8'h02 && cnt == 6'd31) begin
                                reg_wdata <= shn; reg_we <= 1'b1; cnt <= 0;
                            end
                            if (cmd == 8'h04 && cnt == 6'd23) begin
                                ev_data <= shn[23:0]; ev_push <= 1'b1; cnt <= 0;
                            end
                        end
                    endcase
                end
                if (fall && phase == P_DATA && cmd == 8'h03) begin
                    if (first) first <= 1'b0; else tx <= {tx[30:0], 1'b0};
                end
            end
        end
    end
endmodule
