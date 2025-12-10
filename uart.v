module UART_TX #(
    parameter DATA_W = 8,  // Send raw bytes, not hex-encoded
    parameter CLK_FREQ = 25000000,
    parameter BAUD = 115200
)(
    input clk,
    input reset,
    input [DATA_W-1:0] data_in,
    input send,
    output reg tx,
    output reg busy
);

    localparam BIT_TIME = CLK_FREQ / BAUD;
    
    // States: 0=idle, 1=start_bit, 2-9=data_bits, 10=stop_bit
    reg [3:0] state;
    reg [15:0] clk_cnt;
    reg [7:0] shift_reg;

    always @(posedge clk) begin
        if (reset) begin
            tx <= 1;
            busy <= 0;
            state <= 0;
            clk_cnt <= 0;
        end else begin
            if (state == 0) begin  // IDLE
                tx <= 1;
                if (send && !busy) begin
                    shift_reg <= data_in[7:0];  // Load byte to send
                    busy <= 1;
                    state <= 1;  // Go to start bit
                    clk_cnt <= 0;
                end
            end else begin  // Transmitting
                if (clk_cnt < BIT_TIME - 1) begin
                    clk_cnt <= clk_cnt + 1;
                end else begin
                    clk_cnt <= 0;
                    
                    case (state)
                        1: begin  // START bit
                            tx <= 0;
                            state <= 2;
                        end
                        2, 3, 4, 5, 6, 7, 8, 9: begin  // DATA bits (8 bits)
                            tx <= shift_reg[0];
                            shift_reg <= shift_reg >> 1;
                            state <= state + 1;
                        end
                        10: begin  // STOP bit
                            tx <= 1;
                            state <= 0;  // Done
                            busy <= 0;
                        end
                        default: state <= 0;
                    endcase
                end
            end
        end
    end
endmodule
