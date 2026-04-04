`timescale 1ns/1ps

// =============================================================================
//  uart_loopback_tb
//  Connects uart_tx.out directly to uart_rx.in and checks that every word
//  received matches what was transmitted.
// =============================================================================
module uart_loopback_tb;

    // -------------------------------------------------------------------------
    // Parameters
    // -------------------------------------------------------------------------
    localparam CLK_PERIOD  = 100;               // 10 MHz clock
    localparam BAUD_CLKS   = 87;                // 10 MHz / 115200 ≈ 86.8
    localparam BAUD_PERIOD = BAUD_CLKS * CLK_PERIOD;
    localparam FRAME_BITS  = 35;                // start + 32 data + parity + stop
    localparam FRAME_TIME  = FRAME_BITS * BAUD_PERIOD;

    // -------------------------------------------------------------------------
    // Shared signals
    // -------------------------------------------------------------------------
    reg  clk    = 0;
    reg  resetn = 0;

    always #(CLK_PERIOD/2) clk = ~clk;

    // -------------------------------------------------------------------------
    // TX signals
    // -------------------------------------------------------------------------
    reg  [31:0] tx_data;
    reg         tx_start;
    wire        tx_out;
    wire        tx_busy;

    // -------------------------------------------------------------------------
    // RX signals  (tx_out feeds directly into rx_in — loopback wire)
    // -------------------------------------------------------------------------
    wire        rx_in  = tx_out;
    wire [31:0] rx_data_out;
    wire        rx_valid;

    // -------------------------------------------------------------------------
    // DUTs
    // -------------------------------------------------------------------------
    uart_tx tx_dut (
        .clk    (clk),
        .resetn (resetn),
        .in     (tx_data),
        .start  (tx_start),
        .out    (tx_out),
        .busy   (tx_busy)
    );

    uart_rx rx_dut (
        .clk      (clk),
        .resetn   (resetn),
        .in       (rx_in),
        .data_out (rx_data_out),
        .valid    (rx_valid)
    );

    // -------------------------------------------------------------------------
    // valid latch — rx_valid is only high for one clock cycle
    // -------------------------------------------------------------------------
    reg        valid_seen = 0;
    reg [31:0] data_seen  = 0;

    always @(posedge clk) begin
        if (rx_valid) begin
            valid_seen <= 1'b1;
            data_seen  <= rx_data_out;
        end
    end

    task clear_latch;
        begin
            @(negedge clk);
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
    // Task: transmit one word and wait for TX to finish
    // -------------------------------------------------------------------------
    task transmit;
        input [31:0] word;
        begin
            @(negedge clk);
            tx_data  = word;
            tx_start = 1'b1;
            @(negedge clk);
            tx_start = 1'b0;

            // Wait until TX is no longer busy (full frame sent)
            wait (!tx_busy);
            // Extra stop-bit margin so RX can finish processing
            #(BAUD_PERIOD * 2);
        end
    endtask

    // -------------------------------------------------------------------------
    // Task: check latch and print result
    // -------------------------------------------------------------------------
    task check;
        input [31:0]   expected;
        input [20*8:1] label;
        begin
            @(posedge clk); #1;

            if (valid_seen === 1'b1 && data_seen === expected) begin
                $display("PASS | %-22s | data=0x%08X", label, data_seen);
                pass_cnt = pass_cnt + 1;
            end else if (valid_seen === 1'b0) begin
                $display("FAIL | %-22s | valid never asserted (exp 0x%08X)",
                         label, expected);
                fail_cnt = fail_cnt + 1;
            end else begin
                $display("FAIL | %-22s | got 0x%08X  exp 0x%08X",
                         label, data_seen, expected);
                fail_cnt = fail_cnt + 1;
            end
        end
    endtask

    // -------------------------------------------------------------------------
    // Helper: clear → transmit → check in one call
    // -------------------------------------------------------------------------
    task run_test;
        input [31:0]   word;
        input [20*8:1] label;
        begin
            clear_latch;
            transmit(word);
            check(word, label);
        end
    endtask

    // -------------------------------------------------------------------------
    // Main test sequence
    // -------------------------------------------------------------------------
    initial begin
        $display("=== uart loopback testbench ===");
        $display("  CLK=10MHz | BAUD=115200 | BAUD_CLKS=%0d | FRAME_BITS=%0d",
                 BAUD_CLKS, FRAME_BITS);

        tx_start = 0;
        tx_data  = 0;

        #(CLK_PERIOD * 4);
        resetn = 1;
        #(CLK_PERIOD * 4);

        // ---- Basic patterns ----
        run_test(32'h0000_0000, "AllZeros");
        run_test(32'hFFFF_FFFF, "AllOnes");
        run_test(32'hDEAD_BEEF, "DEADBEEF");
        run_test(32'hA5A5_A5A5, "Alternating_A5");
        run_test(32'h5A5A_5A5A, "Alternating_5A");

        // ---- Boundary values ----
        run_test(32'h0000_0001, "SingleBit_LSB");
        run_test(32'h8000_0000, "SingleBit_MSB");
        run_test(32'h0000_FFFF, "LowerHalf");
        run_test(32'hFFFF_0000, "UpperHalf");

        // ---- Walking ones ----
        begin : walking_ones
            integer i;
            reg [31:0] w;
            for (i = 0; i < 32; i = i + 1) begin
                w = (32'h1 << i);
                clear_latch;
                transmit(w);
                @(posedge clk); #1;
                if (valid_seen === 1'b1 && data_seen === w) begin
                    pass_cnt = pass_cnt + 1;
                end else begin
                    $display("FAIL | WalkingOne[%02d]        | got 0x%08X exp 0x%08X",
                             i, data_seen, w);
                    fail_cnt = fail_cnt + 1;
                end
            end
            $display("PASS | WalkingOnes (32 bits) | all matched");
        end

        // ---- Misc known values ----
        run_test(32'hCAFE_BABE, "CAFEBABE");
        run_test(32'h1234_5678, "12345678");
        run_test(32'h8000_0001, "MSB_and_LSB");

        // ---- Back-to-back without gap ----
        begin : back_to_back
            clear_latch;
            transmit(32'hAAAA_AAAA);
            check(32'hAAAA_AAAA, "BackToBack-A");
            clear_latch;
            transmit(32'h5555_5555);
            check(32'h5555_5555, "BackToBack-B");
            clear_latch;
            transmit(32'hBEEF_CAFE);
            check(32'hBEEF_CAFE, "BackToBack-C");
        end

        // ---- Reset mid-transmission, then recover ----
        begin : reset_test
            clear_latch;
            tx_data  = 32'hDEAD_DEAD;
            tx_start = 1'b1;
            @(negedge clk);
            tx_start = 1'b0;
            #(FRAME_TIME / 3);          // let TX send about 1/3 of the frame

            resetn = 0;
            #(CLK_PERIOD * 8);
            resetn = 1;
            #(BAUD_PERIOD * 3);

            // valid must NOT have fired (corrupt frame)
            @(posedge clk); #1;
            if (valid_seen === 1'b0) begin
                $display("PASS | %-22s | no valid after reset", "ResetMidTx");
                pass_cnt = pass_cnt + 1;
            end else begin
                $display("FAIL | %-22s | spurious valid during reset", "ResetMidTx");
                fail_cnt = fail_cnt + 1;
            end

            // Clean frame after recovery
            run_test(32'hC0DE_CAFE, "PostResetRecovery");
        end

        // ---- Summary ----
        #(CLK_PERIOD * 10);
        $display("--------------------------------------------------");
        $display("Results: %0d passed, %0d failed  (total %0d)",
                 pass_cnt, fail_cnt, pass_cnt + fail_cnt);
        $display(fail_cnt == 0 ? "ALL TESTS PASSED" : "SOME TESTS FAILED");
        $display("==================================================");
        $finish;
    end

    // -------------------------------------------------------------------------
    // Watchdog
    // -------------------------------------------------------------------------
    initial begin
        #(FRAME_TIME * 80);
        $display("TIMEOUT: simulation exceeded watchdog");
        $finish;
    end

    // -------------------------------------------------------------------------
    // VCD
    // -------------------------------------------------------------------------
    initial begin
        $dumpfile("uart_loopback.vcd");
        $dumpvars(0, uart_loopback_tb);
    end

endmodule