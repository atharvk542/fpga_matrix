module Mac #(
    parameter ROW = 0,
    parameter COL = 0,
    parameter MAC_ID = 0,
    parameter DATA_W = 8,
    parameter ACC_W = 16,
    parameter FRAC_BITS = 7
)(
    input clk,
    input start_tile,
    input reset_acc,
    input enabled,
    input signed [DATA_W-1:0] a_in,
    input signed [DATA_W-1:0] b_in,
    input latch_result,
    output reg signed [ACC_W-1:0] result_out,
    output reg result_valid
);

    reg signed [ACC_W-1:0] acc;

    always @(posedge clk) begin
        if (reset_acc) begin
            acc          <= 0;
            result_valid <= 0;
        end 
        else begin
            if (enabled)
                acc <= acc + (a_in * b_in);

            if (latch_result) begin
                // for fixed point shift right by FRAC_BITS
                result_out   <= (FRAC_BITS > 0) ? (acc >>> FRAC_BITS) : acc;
                result_valid <= 1;
            end
        end
    end
endmodule
