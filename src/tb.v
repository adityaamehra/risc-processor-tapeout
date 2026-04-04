`timescale 1ns / 1ps

module tb_tt_um_risc_uart;

    parameter CLK_FREQ   = 50_000_000;
    parameter BAUD_RATE  = 115_200;
    parameter CLK_PERIOD = 20;
    parameter BIT_PERIOD = 1_000_000_000 / BAUD_RATE;

    reg  [7:0] ui_in  = 8'hFF;
    wire [7:0] uo_out;
    reg  [7:0] uio_in = 8'h00;
    wire [7:0] uio_out;
    wire [7:0] uio_oe;
    reg        ena    = 1'b1;
    reg        clk    = 1'b0;
    reg        rst_n  = 1'b0;

    tt_um_risc_uart dut (
        .ui_in (ui_in),
        .uo_out(uo_out),
        .uio_in(uio_in),
        .uio_out(uio_out),
        .uio_oe(uio_oe),
        .ena   (ena),
        .clk   (clk),
        .rst_n (rst_n)
    );

    always #(CLK_PERIOD / 2) clk = ~clk;

    initial begin
        $dumpfile("tb_tt_um_risc_uart.vcd");
        $dumpvars(0, tb_tt_um_risc_uart);
    end

    task uart_send_word;
        input [31:0] word;
        integer i;
        reg parity_bit;
        begin
            parity_bit = ~(^word); // Odd Parity
            ui_in[0] = 1'b0;       // START
            #(BIT_PERIOD);
            for (i = 0; i < 32; i = i + 1) begin
                ui_in[0] = word[i];
                #(BIT_PERIOD);
            end
            ui_in[0] = parity_bit; // PARITY
            #(BIT_PERIOD);
            ui_in[0] = 1'b1;       // STOP
            #(BIT_PERIOD);
        end
    endtask

    localparam INST0 = 32'h00500093; // addi x1, x0, 5
    localparam INST1 = 32'h00300113; // addi x2, x0, 3
    localparam INST2 = 32'h00114663; // blt  x2, x1, +12
    localparam INST3 = 32'h00000193; // addi x3, x0, 0
    localparam INST4 = 32'h0080006F; // jal  x0,  +8
    localparam INST5 = 32'h00100193; // addi x3, x0, 1
    localparam INST6 = 32'hFFFF0237; // lui  x4, 0xFFFF0
    localparam INST7 = 32'h00322023; // sw   x3,  0(x4)
    localparam INST8 = 32'h0000006F; // jal  x0,  0

    integer timeout;

    initial begin
        rst_n    = 1'b0;
        ui_in[1] = 1'b0; // Load mode
        repeat(20) @(posedge clk);
        rst_n = 1'b1;
        repeat(5)  @(posedge clk);
        $display("[%0t ns] Reset released. Load mode active.", $time);

        $display("[%0t ns] Sending 9 instructions...", $time);
        uart_send_word(INST0);
        uart_send_word(INST1);
        uart_send_word(INST2);
        uart_send_word(INST3);
        uart_send_word(INST4);
        uart_send_word(INST5);
        uart_send_word(INST6);
        uart_send_word(INST7);
        uart_send_word(INST8);
        $display("[%0t ns] All instructions transmitted.", $time);

        repeat(100) @(posedge clk); // Allow pipeline to settle
        ui_in[1] = 1'b1; // Execute mode
        $display("[%0t ns] Execution started (ui_in[1]=1).", $time);

        timeout = 0;
        while (uio_out[1] === 1'b0 && timeout < 100_000) begin
            @(posedge clk);
            timeout = timeout + 1;
        end

        if (timeout >= 100_000) begin
            $display("[%0t ns] *** FAIL: Timeout — TX never fired ***", $time);
            $finish;
        end

        $display("[%0t ns] PASS: TX fired after %0d cycles.", $time, timeout);
        repeat(200_000) @(posedge clk);
        $display("[%0t ns] Simulation complete.", $time);
        $finish;
    end

    // ══════════════════════════════════════════════════════════════════════════
    //  CYCLE-BY-CYCLE EXECUTION TRACE
    // ══════════════════════════════════════════════════════════════════════════
    always @(posedge clk) begin
        if (ui_in[1] == 1'b1 && rst_n == 1'b1) begin
            $display("[%0t ns] PC: %h | INSTR: %h", $time, dut.proc.PC_IF, dut.proc.instruction_IF);
        end
    end

    always @(posedge uio_out[1]) $display("[%0t ns] >> TX_BUSY asserted", $time);
    always @(negedge uio_out[1]) $display("[%0t ns] >> TX_BUSY cleared", $time);
    always @(posedge uio_out[0]) $display("[%0t ns] >> RX_VALID pulsed", $time);

endmodule