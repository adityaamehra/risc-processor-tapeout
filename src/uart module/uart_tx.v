// transmits 32-bit data LSB first with odd parity
`timescale 1ns / 1ps
module uart_tx #(
    parameter CLK_FREQ = 50_000_000,
    parameter BAUD_RATE = 115_200
)(
    input  wire clk,
    input  wire resetn,
    input  wire [31:0] in,
    input  wire start,    
    output wire out,
    output reg  busy
);

    localparam CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
    localparam IDLE = 1'b0, SEND = 1'b1;

    wire parity_bit = ~(^in);
    
    reg state;
    reg [34:0] shift_reg;
    reg [5:0] bit_cnt;         
    reg [15:0] baud_cnt;        
    reg out_reg;
    
    assign out = out_reg;

    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            state <= IDLE;
            out_reg <= 1'b1;
            busy <= 1'b0;
            baud_cnt <= 0;
            bit_cnt <= 0;
            shift_reg <= 35'h7_FFFF_FFFF;
        end else begin
            case (state)
                IDLE: begin
                    out_reg <= 1'b1;
                    busy <= 1'b0;
                    if (start) begin
                        shift_reg <= {1'b1, parity_bit, in[31:0], 1'b0};
                        bit_cnt <= 0;
                        baud_cnt <= 0;
                        busy <= 1'b1;
                        state <= SEND;
                    end
                end

                SEND: begin
                    out_reg <= shift_reg[0];
                    if (baud_cnt == CLKS_PER_BIT - 1) begin
                        baud_cnt <= 0;
                        shift_reg <= shift_reg >> 1;
                        if (bit_cnt == 34) begin
                            state <= IDLE;
                            busy <= 1'b0;
                        end else begin
                            bit_cnt <= bit_cnt + 1;
                        end
                    end else begin
                        baud_cnt <= baud_cnt + 1;
                    end
                end
            endcase
        end
    end
endmodule