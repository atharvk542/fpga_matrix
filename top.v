`timescale 1ns/1ps

module top_go_board(
    input CLK,        // 25MHz clock from go-board
    input RX,         // UART RX pin (for streaming mode)
    output TX,        // UART TX pin
    output LED1,      // Blink LED to show FPGA is alive
    output LED2,      // Show reset state
    output LED3,      // Show UART busy
    output LED4       // Show done state
);

    // Test configuration
    // 0=Matrix multiply (Q7), 1=Edge detection (Q7 grayscale), 2=Streaming convolution
    parameter TEST_MODE = 1;
    
    // Fixed-point configuration
    parameter WORD_WIDTH = 8;
    parameter ACC_W = 16;
    parameter FRAC_BITS = 7;  // Q7 format: 1 sign bit + 7 fractional bits
                              // Range: -1.0 to 0.9921875 (step = 1/128)
                              // Example: 64 = 0.5, 127 = 0.992, -128 = -1.0
    
    // Matrix multiply test (TEST_MODE=0)
    parameter M = 2, N = 2, P = 2;  // 2x2 × 2x2 = 2x2
    parameter TILE_WIDTH = 2;
    
    // Convolution test (TEST_MODE=1)
    parameter IMG_W = 32;      // 32x32 image (max for 4-bit tile counters)
    parameter IMG_H = 32;
    parameter USE_CUSTOM_IMAGE = 1;  // 0=test pattern, 1=custom image (flower)
    
    // Streaming convolution (TEST_MODE=2)
    parameter STREAM_IMG_W = 32;   // 32x32 streamed image
    parameter STREAM_IMG_H = 32;
    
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
    
    // Controller selection based on TEST_MODE
    wire uart_tx;
    wire controller_done;
    wire controller_uart_busy;
    
    generate
        if (TEST_MODE == 0) begin : MATRIX_MULT_TEST
            // Matrix multiplication test with Q7 fixed-point
            // Test matrices:
            // A (2x2) = [[0.5, 0.25],    (Q7: [[64, 32],
            //            [0.75, 1.0]]           [96, 127]])
            // B (2x2) = [[1.0, 0.5],     (Q7: [[127, 64],
            //            [0.25, 0.75]]          [32, 96]])
            Controller #(
                .M(M),
                .N(N),
                .P(P),
                .TILE_WIDTH(TILE_WIDTH),
                .WORD_WIDTH(WORD_WIDTH),
                .ACC_W(ACC_W),
                .CLK_FREQ(CLK_FREQ),
                .BAUD(BAUD),
                .FRAC_BITS(FRAC_BITS)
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
        end else if (TEST_MODE == 1) begin : EDGE_DETECTION_TEST
            // Edge detection test with Q7 grayscale image (0.0 to 1.0)
            // Sobel horizontal kernel for edge detection
            ConvController #(
                .WORD_WIDTH(WORD_WIDTH),
                .ACC_W(ACC_W),
                .IMG_W(IMG_W),
                .IMG_H(IMG_H),
                .CLK_FREQ(CLK_FREQ),
                .BAUD(BAUD),
                .FRAC_BITS(FRAC_BITS),
                .USE_CUSTOM_IMAGE(USE_CUSTOM_IMAGE)
            ) controller_inst (
                .clk(clk),
                .reset(reset),
                .done(controller_done),
                .uart_tx(uart_tx),
                .uart_busy_out(controller_uart_busy)
            );
        end else begin : STREAMING_CONV
            // Streaming convolution - receives image via UART
            StreamConvController #(
                .WORD_WIDTH(WORD_WIDTH),
                .ACC_W(ACC_W),
                .IMG_W(STREAM_IMG_W),
                .IMG_H(STREAM_IMG_H),
                .CLK_FREQ(CLK_FREQ),
                .BAUD(BAUD),
                .FRAC_BITS(FRAC_BITS)
            ) controller_inst (
                .clk(clk),
                .reset(reset),
                .done(controller_done),
                .uart_tx(uart_tx),
                .uart_rx(RX),
                .uart_busy_out(controller_uart_busy)
            );
        end
    endgenerate
    
    assign TX = uart_tx;
    assign LED1 = led1_state;           // Heartbeat
    assign LED2 = reset;                // ON during reset
    assign LED3 = controller_uart_busy; // ON while UART sending
    assign LED4 = controller_done;      // ON when complete

endmodule
