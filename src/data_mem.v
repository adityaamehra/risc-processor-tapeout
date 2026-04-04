`timescale 1ns / 1ps


module data_memory(
    input Clk,
    input [31:0] address,
    input [31:0] write_data,
    input [2:0] funct3,
    input MemWrite,
    input MemRead,
    
    output reg [31:0]ReadData
    );

reg [31:0] memory [31:0];
// initial begin
//     $readmemh("data.mem",memory);
// end

// Read
wire [31:0] word;

assign word = memory[address[4:0]];

always@(*) begin
    if(MemRead) begin
        case(funct3) 
            3'b000: begin   // LB
                    ReadData = {{24{word[7]}},word[7:0]};
            end
            3'b001: begin   // LH
                ReadData = {{16{word[15]}},word[15:0]};
            end
            3'b010: begin   // LW
                ReadData = word;
            end
            3'b100: begin   // LB
                    ReadData = {24'b0,word[7:0]};
            end
            3'b101: begin  // LHU
                    ReadData = {16'b0,word[15:0]};
            end
            default: ReadData = 32'd0;
        endcase
    end else begin
        ReadData = 32'd0;
    end        
end

// Write 
always@(posedge Clk) begin
    if(MemWrite) begin
        case(funct3)
            3'b000: begin  // SB
                memory[address[4:0]] <= {word[31:8],write_data[7:0]};
            end
            3'b001: begin  // SH
                memory[address[4:0]] <= {word[31:16],write_data[15:0]};
            end
            3'b010: begin  // SW
                memory[address[4:0]] <= write_data; 
            end
            default:;
        endcase 
    end
end 
endmodule