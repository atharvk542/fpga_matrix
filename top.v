`timescale 1ns/1ps

module top(
    input CLK, // 25MHz clock from fpga
    output TX, // UART TX pin
    output LED1, // blink LED to show FPGA is alive
    output LED2, // show reset state
    output LED3, // show UART busy
    output LED4 // show done state
);

    // 0=matrix multiply, 1=edge detection
    parameter TEST_MODE = 1;
    
    parameter WORD_WIDTH = 8; // bit width (fixed point holding)
    parameter ACC_W = 16;
    parameter FRAC_BITS = 7;  // Q7 fixed-point format
    
    parameter M = 2, N = 2, P = 2; // dimensions
    parameter TILE_WIDTH = 2;
    parameter IMG_W = 32;
    parameter IMG_H = 32;
    parameter USE_CUSTOM_IMAGE = 1;
    
    parameter CLK_FREQ = 25000000;
    parameter BAUD = 115200;

    wire clk;
    reg reset = 1;

    assign clk = CLK;
    
    reg [15:0] reset_counter = 0;
    
    always @(posedge clk) begin
        if (reset_counter < 25000) begin
            reset_counter <= reset_counter + 1;
            reset <= 1;
        end else begin
            reset <= 0;
        end
    end

    // heartbeat LED 1Hz blink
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
    
    // controller selection based on TEST_MODE
    wire uart_tx;
    wire controller_done;
    wire controller_uart_busy;
    
    generate
        if (TEST_MODE == 0) begin : MATRIX_MULT_TEST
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
        end
    endgenerate
    
    assign TX = uart_tx;
    assign LED1 = led1_state;           // Heartbeat
    assign LED2 = reset;                // ON during reset
    assign LED3 = controller_uart_busy; // ON while UART sending
    assign LED4 = controller_done;      // ON when complete

endmodule
