`default_nettype none
`include "uart module/uart_rx.v"
`include "uart module/uart_tx.v"
`include "processor.v"

module tt_um_risc_uart (
    input[7:0] ui_in,
    output[7:0] uo_out,
    input[7:0] uio_in,
    output[7:0] uio_out,
    output[7:0] uio_oe,
    input ena,
    input clk,
    input rst_n
);

    wire _unused = &{ena, uio_in, ui_in[7:2], 1'b0};
    assign uio_oe = 8'hFF;
    wire[31:0] rx_data;
    wire rx_valid;
    wire[31:0] tx_data;   
    wire tx_start;
    wire tx_out;
    wire tx_busy;

    uart_rx uart_receiver (
        .clk(clk),
        .resetn(rst_n),
        .in(ui_in[0]),
        .data_out(rx_data),
        .valid(rx_valid)
    );

    uart_tx uart_transmitter (
        .clk(clk),
        .resetn(rst_n),
        .in(tx_data),
        .start(tx_start),
        .out(tx_out),
        .busy(tx_busy)
    );

    processor proc (
        .Clk(clk),
        .Reset(~rst_n),
        .uart_rx_data(rx_data),
        .uart_rx_valid(rx_valid),
        .processor_execution_bit(ui_in[1]),
        .uart_tx_data(tx_data),
        .uart_tx_start(tx_start)
    );

    assign uo_out  = {6'b0, tx_out, 1'b0};
    assign uio_out = {6'b0, tx_busy, rx_valid};
endmodule