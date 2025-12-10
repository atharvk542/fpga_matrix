// UART Formatter - converts values to hex ASCII and sends over UART
module UART_Formatter #(
    parameter DATA_W = 16,
    parameter CLK_FREQ = 25000000,
    parameter BAUD = 115200
)(
    input clk,
    input reset,
    input [DATA_W-1:0] data_in,
    input send,
    input newline,  // Send newline after this value
    output tx,
    output reg busy
);

    wire uart_tx;
    reg [7:0] uart_data;
    reg uart_send;
    wire uart_busy;
    
    UART_TX #(
        .DATA_W(8),
        .CLK_FREQ(CLK_FREQ),
        .BAUD(BAUD)
    ) uart (
        .clk(clk),
        .reset(reset),
        .data_in(uart_data),
        .send(uart_send),
        .tx(uart_tx),
        .busy(uart_busy)
    );
    
    assign tx = uart_tx;
    
    // State machine
    reg [4:0] state;
    reg [DATA_W-1:0] value_reg;
    reg need_newline;
    
    // Convert nibble to hex
    function [7:0] nibble_to_hex;
        input [3:0] n;
        begin
            if (n < 10)
                nibble_to_hex = "0" + n;
            else
                nibble_to_hex = "A" + (n - 10);
        end
    endfunction
    
    always @(posedge clk) begin
        if (reset) begin
            state <= 0;
            busy <= 0;
            uart_send <= 0;
            need_newline <= 0;
        end else begin
            uart_send <= 0;
            
            case (state)
                0: begin  // IDLE
                    if (send && !busy) begin
                        value_reg <= data_in;
                        need_newline <= newline;
                        busy <= 1;
                        state <= 1;
                    end else begin
                        busy <= 0;
                    end
                end
                
                // Send 4 hex digits (16 bits / 4 = 4 nibbles)
                1, 2, 3, 4: begin
                    if (!uart_busy && !uart_send) begin
                        uart_data <= nibble_to_hex(value_reg[DATA_W-1:DATA_W-4]);
                        uart_send <= 1;
                        value_reg <= value_reg << 4;
                        state <= state + 1;
                    end
                end
                
                5: begin  // Send space
                    if (!uart_busy && !uart_send) begin
                        uart_data <= " ";
                        uart_send <= 1;
                        if (need_newline)
                            state <= 6;
                        else
                            state <= 0;  // Done
                    end
                end
                
                6: begin  // Send CR
                    if (!uart_busy && !uart_send) begin
                        uart_data <= 8'h0D;
                        uart_send <= 1;
                        state <= 7;
                    end
                end
                
                7: begin  // Send LF
                    if (!uart_busy && !uart_send) begin
                        uart_data <= 8'h0A;
                        uart_send <= 1;
                        state <= 0;  // Done
                    end
                end
            endcase
        end
    end

endmodule
