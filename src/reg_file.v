`timescale 1ns / 1ps
module register_file(
    input Clk,
    input Reset,
    input [4:0]read_reg1,
    input [4:0]read_reg2,
    input [4:0]write_reg,
    input [31:0]data,
    input RegWrite,
    
    output [31:0]read_data1,
    output [31:0]read_data2
    
    // input  [4:0] debug_reg_select,
    // output [31:0] debug_reg_out
    );

reg [31:0] reg_files [31:0];
integer i;
    
always@(posedge Clk or negedge Reset) begin
    if(!Reset) begin
        for (i=0; i < 32;i = i + 1) begin
            reg_files[i] <= 32'd0;
        end 
    end else if(RegWrite && (write_reg != 5'b00000)) begin
        reg_files[write_reg] <= data;
    end
end

assign read_data1 = (read_reg1 == 5'd0) ? 32'd0 :
                    (RegWrite && (write_reg == read_reg1) && (write_reg != 0)) ? data :
                    reg_files[read_reg1];

assign read_data2 = (read_reg2 == 5'd0) ? 32'd0 :
                    (RegWrite && (write_reg == read_reg2) && (write_reg != 0)) ? data :
                    reg_files[read_reg2];

// assign debug_reg_out = reg_files[debug_reg_select];  
endmodule