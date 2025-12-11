module Mac #(
    parameter ROW = 0,
    parameter COL = 0,
    parameter MAC_ID = 0,
    parameter DATA_W = 16,
    parameter ACC_W = 48,
    parameter FRAC_BITS = 0    // Fixed-point fractional bits (0 = integer mode)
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
                // Scale fixed-point result: shift right by FRAC_BITS
                // For FRAC_BITS=0 (integer mode), this is just acc
                result_out   <= (FRAC_BITS > 0) ? (acc >>> FRAC_BITS) : acc;
                result_valid <= 1;
            end
        end
    end
endmodule
/*
base mac logic:


each mac has knowledge of the output tile they are responsible for
assuming 256 macs, we will split the result matrix C into blocks for computation, 
so each block will be 16x16. this means every MAC will be responsbile for a dot product
of one row from the first matrix and one column from the second matrix. 
these rows and columns will be assigned with the following logic: 

tile_row = mac_id / 16
tile_col = mac_id % 16

mac_id will be assigned iteratively maybe with each mac instantiation, something like
a static variable in java idk how this would work here, but this would guarantee unique
rows and columns for each separate mac to dot together. 

the function of the mac will be simply to multiply two numbers and add to its accumulator. 
the mac will have no control over the BRAM and retrieval, which would all be handled by the 
controller. 

the FSM will step through the indices of the inner dimension of the matrix. for matrix multiplicatoin
with the A matrix dim m x n and B matrix dim n x p, each row and column will have length n to 
dot together. so, the controller will step through every number from 1 to n, computing all the 
dot products in the 16x16 block in parallel with 256 MAC cores. 

the actual states of the FSM can include
IDLE
INIT_TILE
ITERATE_INNER
WRITE
NEXT_TILE
DONE

specifically, what will be broadcasted in the ITERATE_INNER state is A[i][k] and B[k][j]
where A[i][k] will be broadcasted to all the MACs at once and B[k][j] to all MACs, so that way
every MAC will get their row and their column.

now for the BRAM, there has to be some work done here. BRAM on the FPGA can only output one
word per clock cycle. if there are 256 MACS, you need 256 A values and 256 B values per
cycle. If we split the BRAM into 16 banks, they can produce 16 words per cycle, so 
16 A values and 16 B values per cycle. this means that for the current element of their
respective row and column that the MAC is dotting, the BRAM will output this exact element. 
since we are computing in 16x16 tiles with 256 MACS, we only need 16 banks. 

so this means the controller every cycle will fetch the current value from BRAM and then
distribute it to all the MACs. this is what will be happening in the ITERATE_INNER state. 

TODO:
handle variable matrix sizes
handle BRAM caching if necessary??
look into systolic shift register approach for BRAM broadcasting
address generation for BRAM signals
BRAM read latency accounting (read one cycle, get results next)
handle accumulator reset at tile start / tile end if you think abt it
*/