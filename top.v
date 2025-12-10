`timescale 1ns/1ps

module top_go_board(
    input CLK,        // 25MHz clock from go-board
    output TX,        // UART TX pin
    output LED1,      // Blink LED to show FPGA is alive
    output LED2,      // Show reset state
    output LED3,      // Show UART busy
    output LED4       // Show done state
);

    parameter TILE_WIDTH = 2;  // 2x2 MAC array for HX1K
    parameter WORD_WIDTH = 8;
    parameter ACC_W = 16;
    // Test 4x4 with non-identity B
    parameter M = 4, N = 4, P = 4;
    parameter CLK_FREQ = 25000000;
    parameter BAUD = 115200;

    wire clk;
    reg reset = 1;

    assign clk = CLK;
    
    // Power-on reset: hold reset for ~1ms then release
    reg [15:0] reset_counter = 0;
    
    always @(posedge clk) begin
        if (reset_counter < 25000) begin
            reset_counter <= reset_counter + 1;
            reset <= 1;
        end else begin
            reset <= 0;
        end
    end

    // Heartbeat LED: ~1Hz blink
    reg [24:0] blink_counter = 0;
    reg led1_state = 0;
    
    always @(posedge clk) begin
        if (blink_counter < 12_500_000) begin
            blink_counter <= blink_counter + 1;
        end else begin
            blink_counter <= 0;
            led1_state <= ~led1_state;
        end
    end
    
    // Controller
    wire uart_tx;
    wire controller_done;
    wire controller_uart_busy;
    
    Controller #(
        .M(M),
        .N(N),
        .P(P),
        .TILE_WIDTH(TILE_WIDTH),
        .WORD_WIDTH(WORD_WIDTH),
        .ACC_W(ACC_W),
        .CLK_FREQ(CLK_FREQ),
        .BAUD(BAUD)
    ) controller_inst (
        .clk(clk),
        .reset(reset),
        .reset_acc(),
        .start_tile(),
        .enabled(),
        .latch_result(),
        .done(controller_done),
        .uart_tx(uart_tx),
        .uart_busy_out(controller_uart_busy)
    );
    
    assign TX = uart_tx;
    assign LED1 = led1_state;           // Heartbeat
    assign LED2 = reset;                // ON during reset
    assign LED3 = controller_uart_busy; // ON while UART sending
    assign LED4 = controller_done;      // ON when complete

endmodule
