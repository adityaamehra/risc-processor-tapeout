`include "pc_add.v"
`include "adder.v"
`include "alu_control_unit.v"
`include "alu.v"
`include "data_mem.v"
`include "forwarding_unit.v"
`include "hazard_detection_unit.v"
`include "id_ex_reg.v"
`include "if_id_reg.v"
`include "ex_mem_reg.v"
`include "mem_wb_reg.v"
`include "imm_gen.v"
`include "main_control_unit.v"
`include "pc.v"
`include "instr_mem.v"
`include "reg_file.v"
`include "mux2to1.v"
`include "mux4to1.v"

module processor(
    input Clk,
    input Reset,
 

    input [31:0] uart_rx_data,
    input uart_rx_valid,
    input processor_execution_bit,
    output reg [31:0] uart_tx_data,   
    output reg uart_tx_start
    
    // // IF Stage Debug
    // output [31:0]PC_IF_debug,
    // output [31:0]instruction_IF_debug,
    
    // // ID Stage Debug
    // output [31:0]PC_ID_debug,
    // output [31:0]instruction_ID_debug,
    // output [31:0]immediate_ID_debug,
    // output [4:0]rs1_ID_debug,
    // output [4:0]rs2_ID_debug,
    // output [31:0]rs1_data_ID_debug,
    // output [31:0]rs2_data_ID_debug,
    
    // // EX Stage Debug
    // output [31:0]PC_EX_debug,
    // output [1:0]forward_A_debug,
    // output [1:0]forward_B_debug,
    // output [31:0]ALU_in_A_debug,
    // output [31:0]ALU_in_B_debug,
    // output [31:0]ALU_result_EX_debug,
    // output [4:0] rd_EX_debug,
    // output Branch_EX_debug,
    
    // // MEM Stage Debug
    // output [31:0]PC_MEM_debug,
    // output [31:0]ALU_result_MEM_debug,
    // output [31:0]memory_data_MEM_debug,
    // output [4:0] rd_MEM_debug,
    // output MemRead_MEM_debug,
    // output MemWrite_MEM_debug,
    
    // // WB Stage Debug
    // output [31:0]PC_WB_debug,
    // output [31:0]ALU_result_WB_debug,
    // output [31:0]memory_data_WB_debug,
    // output [31:0]write_data_debug,
    // output [4:0] rd_WB_debug,
    // output RegWrite_WB_debug
    );

// ============================================================
// ADDITION 1 of 2 — MMIO base address for UART TX
// Writing to this address from software triggers a transmission.
// Chosen to be far outside normal data-memory range so no
// collision occurs with the data_memory instance below.
// ============================================================
localparam UART_TX_MMIO_ADDR = 32'hFFFF_0000;
wire _unused_proc = &{funct7_EX[6], funct7_EX[4:0], 1'b0};

// UART RX write address handler
reg[31:0] uart_write_addr;

// IF Stage
wire [31:0] PC_in;
wire [31:0] PC_add4;
wire [31:0] PC_IF;
wire [31:0] instruction_IF;
wire PCWrite;
wire IF_ID_Write;
wire [31:0] branch_address_EX;
wire [31:0] jal_target;
wire [31:0] jalr_target;
wire Branch_taken;
wire [1:0] PCSel;

wire [31:0] write_data;
wire [4:0]rd_WB;
wire RegWrite_WB;

wire control_hazard;
wire core_reset;

assign core_reset=Reset||processor_execution_bit;

mux4to1 pcsrc(
    .a(PC_add4),
    .b(branch_address_EX),
    .c(jal_target),
    .d(jalr_target),
    .sel(PCSel),
    .y(PC_in)                
    );

PC pc(
    .PC_in(PC_in),
    .Clk(Clk),
    .Reset(core_reset),
    .PCWrite(PCWrite),
    .PC_out(PC_IF)
    );    
    
PC_adder PC_plus4(
    .PC_in(PC_IF),
    .PC_out(PC_add4)
    );

instruction_mem inst_mem(
    .clk(Clk),
    .read_addr(PC_IF),
    .write_addr(uart_write_addr),
    .write_data(uart_rx_data),
    .write_enable(uart_rx_valid && !processor_execution_bit),
    .instruction(instruction_IF)
    );

always @(posedge Clk) begin
    if(core_reset) begin
        uart_write_addr <= 32'b0;
    end else if (uart_rx_valid && !processor_execution_bit) begin
        uart_write_addr <= uart_write_addr + 4;
    end
end

wire [31:0] PC_ID;
wire [31:0] instruction_ID;

IF_ID_pipe_reg if_id_pipe_reg(
    .Clk(Clk),
    .Reset(core_reset),
    .flush(control_hazard),
    .PC_IF(PC_IF),
    .IR_IF(instruction_IF), 
    .IF_ID_Write(IF_ID_Write),
    .PC_ID(PC_ID),
    .IR_ID(instruction_ID)
    );

// ID Stage
wire [6:0] opcode_ID;
wire [4:0] rs2_ID;
wire [4:0] rs1_ID;
wire [4:0] rd_ID;
wire [31:0] immediate_ID;
wire [31:0] rs1_data_ID;
wire [31:0] rs2_data_ID;
wire [2:0] funct3_ID;
wire [6:0] funct7_ID;

wire Branch_ID;
wire MemRead_ID;
wire [1:0] WriteBackSel_ID;
wire [1:0] ALUOp_ID;
wire MemWrite_ID;
wire [1:0] ALUSrcA_ID;
wire ALUSrcB_ID;
wire RegWrite_ID;

assign opcode_ID = instruction_ID[6:0];
assign rs2_ID = instruction_ID[24:20];
assign rs1_ID = instruction_ID[19:15];
assign rd_ID = instruction_ID[11:7];
assign funct3_ID = instruction_ID[14:12];
assign funct7_ID = instruction_ID[31:25];

main_control_unit MCU(
    .opcode(opcode_ID),
    .Branch(Branch_ID),
    .MemRead(MemRead_ID),
    .WriteBackSel(WriteBackSel_ID),
    .ALUOp(ALUOp_ID),
    .MemWrite(MemWrite_ID),
    .ALUSrcA(ALUSrcA_ID),
    .ALUSrcB(ALUSrcB_ID),
    .RegWrite(RegWrite_ID)
    );
    
imm_gen immediate_generator(
    .instruction(instruction_ID),
    .immediate(immediate_ID)
    );

register_file registers(
    .Clk(Clk),
    .Reset(core_reset),
    .read_reg1(rs1_ID),
    .read_reg2(rs2_ID),
    .write_reg(rd_WB),
    .data(write_data),
    .RegWrite(RegWrite_WB),
    .read_data1(rs1_data_ID),
    .read_data2(rs2_data_ID)
    // .debug_reg_select(5'b0),   // debug_reg_select --- IGNORE ---
    // .debug_reg_out()
    );    

// EX Stage
wire [31:0] PC_EX;
wire [6:0] opcode_EX;
wire [31:0] rs1_data_EX;
wire [31:0] rs2_data_EX;
wire [31:0] immediate_EX;
wire [4:0] rs1_EX;
wire [4:0] rs2_EX;
wire [4:0] rd_EX;
wire [2:0] funct3_EX;
wire [6:0] funct7_EX;

wire Branch_EX;
wire MemRead_EX;
wire [1:0] WriteBackSel_EX;
wire [1:0] ALUOp_EX;
wire MemWrite_EX;
wire [1:0] ALUSrcA_EX;
wire ALUSrcB_EX;
wire RegWrite_EX;

assign control_hazard = 
       Branch_taken |
       (opcode_EX == 7'b1101111) |
       (opcode_EX == 7'b1100111);

wire ID_EX_flush;       
ID_EX_pipe_reg id_ex_pipe_reg(
    .Clk(Clk),
    .Reset(core_reset),
    .flush(control_hazard | ID_EX_flush),
    .PC_ID(PC_ID),
    .opcode_ID(opcode_ID),
    .rs1_data_ID(rs1_data_ID),
    .rs2_data_ID(rs2_data_ID),
    .immediate_ID(immediate_ID),
    .rs1_ID(rs1_ID),
    .rs2_ID(rs2_ID),
    .rd_ID(rd_ID),
    .funct3_ID(funct3_ID),
    .funct7_ID(funct7_ID),
    .ALUOp_ID(ALUOp_ID),
    .ALUSrcA_ID(ALUSrcA_ID),
    .ALUSrcB_ID(ALUSrcB_ID),
    .Branch_ID(Branch_ID),
    .MemRead_ID(MemRead_ID),
    .MemWrite_ID(MemWrite_ID),
    .WriteBackSel_ID(WriteBackSel_ID),
    .RegWrite_ID(RegWrite_ID),
    .PC_EX(PC_EX),
    .opcode_EX(opcode_EX),
    .rs1_data_EX(rs1_data_EX),
    .rs2_data_EX(rs2_data_EX),
    .immediate_EX(immediate_EX),
    .rs1_EX(rs1_EX),
    .rs2_EX(rs2_EX),
    .rd_EX(rd_EX),
    .funct3_EX(funct3_EX),
    .funct7_EX(funct7_EX),
    .ALUOp_EX(ALUOp_EX),
    .ALUSrcA_EX(ALUSrcA_EX),
    .ALUSrcB_EX(ALUSrcB_EX),
    .Branch_EX(Branch_EX),
    .MemRead_EX(MemRead_EX),
    .MemWrite_EX(MemWrite_EX),
    .WriteBackSel_EX(WriteBackSel_EX),
    .RegWrite_EX(RegWrite_EX)
);   

wire [31:0] ALU_A_in;
wire [31:0] ALU_B_in;
wire [1:0] forward_A;
wire [1:0] forward_B;
wire [31:0] ALU_result_MEM;
wire [4:0] rd_MEM;
wire RegWrite_MEM;

forwarding_unit forward(
    .rs1_EX(rs1_EX),
    .rs2_EX(rs2_EX),
    .rd_MEM(rd_MEM),
    .rd_WB(rd_WB),
    .RegWrite_MEM(RegWrite_MEM),
    .RegWrite_WB(RegWrite_WB),
    .forward_A(forward_A),
    .forward_B(forward_B)
);

mux4to1#(32) forward_value_A(
    .a(rs1_data_EX),
    .b(write_data),
    .c(ALU_result_MEM),
    .d(32'b0),
    .sel(forward_A),
    .y(ALU_A_in)                
    );

mux4to1#(32) forward_value_B(
    .a(rs2_data_EX),
    .b(write_data),
    .c(ALU_result_MEM),
    .d(32'b0),
    .sel(forward_B),
    .y(ALU_B_in)                
    );

wire [31:0]ALU_A;
wire [31:0]ALU_B;

mux4to1#(32) ALU_A_select(
    .a(ALU_A_in),
    .b(PC_EX),
    .c(32'd0),
    .d(32'b0),
    .sel(ALUSrcA_EX),
    .y(ALU_A)                
    );
    
mux#(32) ALU_B_select(
    .a(ALU_B_in),
    .b(immediate_EX),
    .sel(ALUSrcB_EX),
    .y(ALU_B)
    );

wire [3:0]ALUControl;

ALU_control_unit ALU_control(
    .ALUOp(ALUOp_EX),
    .funct3(funct3_EX),
    .funct7_5(funct7_EX[5]),
    .ALUControl(ALUControl)
);

wire [31:0]ALU_result_EX;
wire Zero;
wire Less;
wire LessU;

ALU alu(
    .A(ALU_A),
    .B(ALU_B),
    .ALUControl(ALUControl),
    .Result(ALU_result_EX),
    .Zero(Zero),
    .Less(Less),
    .LessU(LessU)
    );
                
adder branch_calc(
    .A(PC_EX),
    .B(immediate_EX),
    .out(branch_address_EX)
    );

assign jal_target  = immediate_EX + PC_EX;
assign jalr_target = {ALU_result_EX[31:1], 1'b0};

assign Branch_taken = (Branch_EX & Zero  & (funct3_EX == 3'b000)) |
                      (Branch_EX & ~Zero & (funct3_EX == 3'b001)) |
                      (Branch_EX & Less  & (funct3_EX == 3'b100)) |
                      (Branch_EX & ~Less & (funct3_EX == 3'b101)) |
                      (Branch_EX & LessU & (funct3_EX == 3'b110)) |
                      (Branch_EX & ~LessU& (funct3_EX == 3'b111));
                      
assign PCSel = (opcode_EX == 7'b1100111) ? 2'b11 :
               (opcode_EX == 7'b1101111) ? 2'b10 :
               (Branch_taken)            ? 2'b01 :
                                           2'b00;
                                            
hazard_detection_unit HDU(
    .rs1_ID(rs1_ID),
    .rs2_ID(rs2_ID),
    .rd_EX(rd_EX),
    .MemRead_EX(MemRead_EX),
    .PCWrite(PCWrite),
    .IF_ID_Write(IF_ID_Write),
    .ID_EX_flush(ID_EX_flush)
    );

wire [31:0] rs2_data_MEM;
wire [31:0] PC_MEM;
wire MemRead_MEM;
wire MemWrite_MEM;
wire [1:0] WriteBackSel_MEM;
wire [2:0] funct3_MEM;

EX_MEM_pipe_reg ex_mem_pipe_reg(
    .Clk(Clk),
    .Reset(core_reset),
    .flush(1'b0),
    .funct3_EX(funct3_EX),
    .ALU_result_EX(ALU_result_EX),
    .rs2_data_EX(ALU_B_in),
    .rd_EX(rd_EX),
    .PC_EX(PC_EX),
    .MemRead_EX(MemRead_EX),
    .MemWrite_EX(MemWrite_EX),
    .WriteBackSel_EX(WriteBackSel_EX),
    .RegWrite_EX(RegWrite_EX),
    .funct3_MEM(funct3_MEM),
    .ALU_result_MEM(ALU_result_MEM),
    .rs2_data_MEM(rs2_data_MEM),
    .rd_MEM(rd_MEM),
    .PC_MEM(PC_MEM),
    .MemRead_MEM(MemRead_MEM),
    .MemWrite_MEM(MemWrite_MEM),
    .WriteBackSel_MEM(WriteBackSel_MEM),
    .RegWrite_MEM(RegWrite_MEM)
    );

// MEM Stage
wire [31:0] memory_data_MEM;
data_memory memory(
    .Clk(Clk),
    .address(ALU_result_MEM),
    .write_data(rs2_data_MEM),
    .funct3(funct3_MEM),
    .MemWrite(MemWrite_MEM),
    .MemRead(MemRead_MEM),
    .ReadData(memory_data_MEM)
    );

// ============================================================
// ADDITION 2 of 2 — UART TX MMIO write handler
//
// How to use from software (RISC-V assembly):
//   lui  t0, 0xFFFF0       # t0 = 0xFFFF0000
//   sw   a0, 0(t0)         # store word in a0 → triggers TX
//
// Behaviour:
//   • When the MEM stage commits a SW whose computed address
//     equals UART_TX_MMIO_ADDR, uart_tx_data is latched and
//     uart_tx_start is pulsed HIGH for exactly one clock cycle.
//   • uart_tx_start is de-asserted by default every cycle so
//     the TX module sees a clean single-cycle strobe — no
//     level-sensitive ambiguity.
//   • The data_memory instance also receives this write, but
//     0xFFFF0000 is far outside the normal data memory address
//     space so no collision occurs.
//   • On Reset both outputs are cleared.
// ============================================================
always @(posedge Clk) begin
    if (Reset) begin
        uart_tx_data  <= 32'b0;
        uart_tx_start <= 1'b0;
    end else begin
        uart_tx_start <= 1'b0;                          // default: de-assert every cycle
        if (MemWrite_MEM && (ALU_result_MEM == UART_TX_MMIO_ADDR)) begin
            uart_tx_data  <= rs2_data_MEM;              // latch the store value
            uart_tx_start <= 1'b1;                      // one-cycle strobe
        end
    end
end

// WB Stage 
wire [31:0]PC_WB;
wire [31:0]memory_data_WB;
wire [31:0]ALU_result_WB;
wire [1:0]WriteBackSel_WB;

MEM_WB_pipe_reg mem_wb_pipe_reg(
    .Clk(Clk),
    .Reset(core_reset),
    .flush(1'b0),
    .PC_MEM(PC_MEM),
    .memory_data_MEM(memory_data_MEM),
    .ALU_result_MEM(ALU_result_MEM),
    .rd_MEM(rd_MEM),
    .WriteBackSel_MEM(WriteBackSel_MEM),
    .RegWrite_MEM(RegWrite_MEM),
    .PC_WB(PC_WB),
    .memory_data_WB(memory_data_WB),
    .ALU_result_WB(ALU_result_WB),
    .rd_WB(rd_WB),
    .WriteBackSel_WB(WriteBackSel_WB),
    .RegWrite_WB(RegWrite_WB)
    );

mux4to1#(32) WriteBack_Selection(
    .a(ALU_result_WB),
    .b(memory_data_WB),
    .c(PC_WB + 32'd4),
    .d(32'b0),
    .sel(WriteBackSel_WB),
    .y(write_data)                
    );
                     
// Debug Signals
// assign PC_IF_debug          = PC_IF;
// assign instruction_IF_debug = instruction_IF;
// assign PC_ID_debug          = PC_ID;
// assign instruction_ID_debug = instruction_ID;
// assign immediate_ID_debug   = immediate_ID; 
// assign rs1_ID_debug         = rs1_ID;  
// assign rs2_ID_debug         = rs2_ID; 
// assign rs1_data_ID_debug    = rs1_data_ID;
// assign rs2_data_ID_debug    = rs2_data_ID;
// assign PC_EX_debug          = PC_EX;
// assign ALU_result_EX_debug  = ALU_result_EX;
// assign rd_EX_debug          = rd_EX;
// assign Branch_EX_debug      = Branch_EX;
// assign ALU_in_A_debug       = ALU_A;
// assign ALU_in_B_debug       = ALU_B;
// assign forward_A_debug      = forward_A;
// assign forward_B_debug      = forward_B;
// assign PC_MEM_debug         = PC_MEM;
// assign ALU_result_MEM_debug = ALU_result_MEM;
// assign memory_data_MEM_debug= memory_data_MEM;
// assign rd_MEM_debug         = rd_MEM;
// assign MemRead_MEM_debug    = MemRead_MEM;
// assign MemWrite_MEM_debug   = MemWrite_MEM;
// assign PC_WB_debug          = PC_WB;
// assign ALU_result_WB_debug  = ALU_result_WB;
// assign memory_data_WB_debug = memory_data_WB;
// assign write_data_debug     = write_data;
// assign rd_WB_debug          = rd_WB;
// assign RegWrite_WB_debug    = RegWrite_WB;
                   
endmodule