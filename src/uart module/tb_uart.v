`timescale 1ns/1ps

module uart_rx_tb;

    // -------------------------------------------------------------------------
    // DUT signals
    // -------------------------------------------------------------------------
    reg         clk;
    reg         resetn;
    reg         in;
    wire [31:0] data_out;
    wire        valid;

    // -------------------------------------------------------------------------
    // Clock: 10 MHz → 100 ns period
    // -------------------------------------------------------------------------
    localparam CLK_PERIOD  = 100;
    localparam BAUD_CLKS   = 87;                      // 10 MHz / 115200 ≈ 86.8
    localparam BAUD_PERIOD = BAUD_CLKS * CLK_PERIOD;

    always #(CLK_PERIOD/2) clk = ~clk;

    // -------------------------------------------------------------------------
    // DUT
    // -------------------------------------------------------------------------
    uart_rx dut (
        .clk      (clk),
        .resetn   (resetn),
        .in       (in),
        .data_out (data_out),
        .valid    (valid)
    );

    // -------------------------------------------------------------------------
    // valid latch — captures the one-cycle pulse so checks can happen any time
    // after the frame rather than racing the exact cycle
    // -------------------------------------------------------------------------
    reg valid_seen;
    reg [31:0] data_seen;

    always @(posedge clk) begin
        if (valid) begin
            valid_seen <= 1'b1;
            data_seen  <= data_out;
        end
    end

    task clear_latch;
        begin
            @(negedge clk);         // change between edges
            valid_seen = 1'b0;
            data_seen  = 32'bx;
        end
    endtask

    // -------------------------------------------------------------------------
    // Bookkeeping
    // -------------------------------------------------------------------------
    integer pass_cnt = 0;
    integer fail_cnt = 0;

    // -------------------------------------------------------------------------
    // Task: drive one bit for exactly one baud period
    // -------------------------------------------------------------------------
    task drive_bit;
        input bit_val;
        begin
            in = bit_val;
            #(BAUD_PERIOD);
        end
    endtask

    // -------------------------------------------------------------------------
    // Task: send a complete UART frame (start + 32 data + parity + stop)
    //   bad_par=1 flips the parity bit to inject an error
    // -------------------------------------------------------------------------
    task send_frame;
        input [31:0] data;
        input        bad_par;
        integer      i;
        reg          parity;
        begin
            parity = ~(^data);          // odd parity
            if (bad_par) parity = ~parity;

            drive_bit(1'b0);            // start bit
            for (i = 0; i < 32; i = i + 1)
                drive_bit(data[i]);     // LSB first
            drive_bit(parity);          // parity bit
            drive_bit(1'b1);            // stop bit
        end
    endtask

    // -------------------------------------------------------------------------
    // Task: check result against latch (call AFTER send_frame returns)
    // -------------------------------------------------------------------------
    task check;
        input [31:0]    expected_data;
        input           expected_valid;
        input [20*8:1]  label;          // up to 20 chars
        begin
            // Let any final flip-flop updates settle
            @(posedge clk); #1;

            if (valid_seen === expected_valid &&
                (expected_valid === 0 || data_seen === expected_data)) begin
                $display("PASS | %-20s | valid=%b  data=0x%08X",
                         label, valid_seen, data_seen);
                pass_cnt = pass_cnt + 1;
            end else begin
                $display("FAIL | %-20s | valid=%b (exp %b)  data=0x%08X (exp 0x%08X)",
                         label, valid_seen, expected_valid, data_seen, expected_data);
                fail_cnt = fail_cnt + 1;
            end
        end
    endtask

    // -------------------------------------------------------------------------
    // Helper: send + check in one call, with latch reset before each frame
    // -------------------------------------------------------------------------
    task run_test;
        input [31:0]   data;
        input          bad_par;
        input          exp_valid;
        input [20*8:1] label;
        begin
            clear_latch;
            send_frame(data, bad_par);
            check(data, exp_valid, label);
            #(BAUD_PERIOD * 2);
        end
    endtask

    // -------------------------------------------------------------------------
    // Main sequence
    // -------------------------------------------------------------------------
    initial begin
        $display("=== uart_rx testbench start ===");
        $display("  CLK=10MHz | BAUD=115200 | BAUD_CLKS=%0d", BAUD_CLKS);

        clk    = 0;
        resetn = 0;
        in     = 1;
        valid_seen = 0;
        data_seen  = 0;

        #(CLK_PERIOD * 5);
        resetn = 1;
        #(CLK_PERIOD * 5);

        // ---- Standard frames ----
        run_test(32'h0000_0000, 0, 1, "AllZeros");
        run_test(32'hFFFF_FFFF, 0, 1, "AllOnes");
        run_test(32'hDEAD_BEEF, 0, 1, "DEADBEEF");
        run_test(32'hA5A5_A5A5, 0, 1, "A5A5A5A5");
        run_test(32'h1234_5678, 0, 1, "NormalFrame");

        // ---- Parity error ----
        run_test(32'h1234_5678, 1, 0, "ParityError");

        // ---- Boundary patterns ----
        run_test(32'hCAFE_BABE, 0, 1, "CAFEBABE");
        run_test(32'h0000_0001, 0, 1, "SingleLSB");
        run_test(32'h8000_0000, 0, 1, "SingleMSB");
        run_test(32'h5555_5555, 0, 1, "Alternating01");
        run_test(32'hAAAA_AAAA, 0, 1, "Alternating10");

        // ---- False start (glitch < half-bit, DUT should stay IDLE) ----
        clear_latch;
        in = 0;
        #(CLK_PERIOD * 10);     // too short to reach sample point (need 43 clocks)
        in = 1;
        #(BAUD_PERIOD * 3);
        @(posedge clk); #1;
        if (valid_seen === 1'b0) begin
            $display("PASS | %-20s | no spurious valid", "FalseStart");
            pass_cnt = pass_cnt + 1;
        end else begin
            $display("FAIL | %-20s | spurious valid fired", "FalseStart");
            fail_cnt = fail_cnt + 1;
        end
        #(BAUD_PERIOD * 2);

        // ---- Back-to-back frames ----
        clear_latch;
        send_frame(32'h1111_1111, 0);
        check(32'h1111_1111, 1, "BackToBack-A");
        clear_latch;
        send_frame(32'h2222_2222, 0);
        check(32'h2222_2222, 1, "BackToBack-B");
        #(BAUD_PERIOD * 2);

        // ---- Reset mid-frame, then clean frame ----
        clear_latch;
        in = 0;                     // start bit
        #(BAUD_PERIOD / 2);
        resetn = 0;
        #(CLK_PERIOD * 5);
        resetn = 1;
        in = 1;
        #(BAUD_PERIOD * 3);
        send_frame(32'hBEEF_CAFE, 0);
        check(32'hBEEF_CAFE, 1, "ResetRecovery");

        // ---- Summary ----
        #(CLK_PERIOD * 10);
        $display("------------------------------------------");
        $display("Results: %0d passed, %0d failed", pass_cnt, fail_cnt);
        $display(fail_cnt == 0 ? "ALL TESTS PASSED" : "SOME TESTS FAILED");
        $display("==========================================");
        $finish;
    end

    // Watchdog
    initial begin
        #(BAUD_PERIOD * 1200);
        $display("TIMEOUT");
        $finish;
    end

    // VCD dump
    initial begin
        $dumpfile("uart_rx_tb.vcd");
        $dumpvars(0, uart_rx_tb);
    end

endmodule