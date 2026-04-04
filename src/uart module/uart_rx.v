// receives 32 bits of data LSB first with odd parity

module uart_rx #(
    parameter CLK_FREQ = 50_000_000,
    parameter BAUD_RATE = 115_200
)(
    input clk,
    input resetn,
    input in,
    output reg [31:0] data_out,
    output reg valid
);

    localparam CLKS_PER_BIT_32 = (CLK_FREQ / BAUD_RATE) - 1;
    localparam [15:0] BAUD_LIMIT = CLKS_PER_BIT_32[15:0];
    localparam IDLE = 0, START = 1, DATA = 2, PARITY = 3, STOP = 4;
    
    reg [2:0] state;
    reg [15:0] baud_cnt;
    reg [5:0] bit_cnt;
    reg [31:0] shift_reg;

    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            state <= IDLE;
            valid <= 0;
            baud_cnt <= 0;
            bit_cnt <= 0;
        end else begin
            case (state)
                IDLE: begin
                    valid <= 0;
                    if (in == 0) begin
                        state <= START;
                        baud_cnt <= 0;
                        bit_cnt <= 0;
                    end
                end

                START: begin
                    if (baud_cnt == (BAUD_LIMIT / 2)) begin 
                        if (in == 0) begin
                            state <= DATA;
                            baud_cnt <= 0;
                            bit_cnt <= 0;
                        end else 
                            state <= IDLE;
                    end else 
                        baud_cnt <= baud_cnt + 1;
                end

                DATA: begin
                    if (baud_cnt == BAUD_LIMIT) begin
                        shift_reg <= {in, shift_reg[31:1]};
                        baud_cnt <= 0;
                        if (bit_cnt == 31)
                            state <= PARITY;
                        else
                            bit_cnt <= bit_cnt + 1;
                    end else
                        baud_cnt <= baud_cnt + 1;
                end

                PARITY: begin
                    if (baud_cnt == BAUD_LIMIT) begin
                        data_out <= shift_reg;
                        valid <= (in == ~(^shift_reg)); // Odd parity check
                        state <= STOP;
                        baud_cnt <= 0;
                    end else 
                        baud_cnt <= baud_cnt + 1;
                end

                STOP: begin
                    valid <= 0; // Terminate valid pulse
                    if (baud_cnt == BAUD_LIMIT) begin
                        state <= IDLE;
                        baud_cnt <= 0;
                    end else 
                        baud_cnt <= baud_cnt + 1;
                end
            endcase
        end
    end
endmodule