
module instruction_mem(
    input  wire        clk,
    input  wire [31:0] read_addr,
    input  wire [31:0] write_addr,
    input  wire [31:0] write_data,
    input  wire        write_enable,
    output wire [31:0] instruction
);

reg [31:0] instruction_reg [0:31];
wire _unused_iaddr = &{read_addr[31:7], read_addr[1:0], write_addr[31:7], write_addr[1:0], 1'b0};

// Synchronous Write (Flip-Flop Inference)
always @(posedge clk) begin
    if (write_enable) begin
        instruction_reg[write_addr[6:2]] <= write_data;
    end
end

// Asynchronous Read (Valid only for very small, low-frequency arrays)
assign instruction = instruction_reg[read_addr[6:2]];

endmodule