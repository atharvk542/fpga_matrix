// A_bank - provides values from matrix A
// A is stored in row-major order: A[row][col]
// For testing: A[row][col] = row * N + col + 1
// Returns 0 for out-of-bounds accesses (handles edge tiles)

module A_bank #(
    parameter ADDR_W = 4,     // Reduced: max 15x15
    parameter DATA_W = 8,
    parameter M = 4,          // Number of rows in A
    parameter N = 4           // Number of columns in A
)(
    input clk,
    input [ADDR_W-1:0] row,   // Which row of A (0 to M-1)
    input [ADDR_W-1:0] col,   // Which column of A (0 to N-1), this is the k index
    output reg signed [DATA_W-1:0] dout
);
    // Test pattern: A[row][col] = row * N + col + 1
    // Returns 0 if out of bounds
    
    always @(posedge clk) begin
        if (row < M && col < N)
            dout <= row * N + col + 1;
        else
            dout <= 0;
    end
endmodule


// B_bank - provides values from matrix B
// For testing: B[i][j] = i + j + 1
// Returns 0 for out-of-bounds accesses

module B_bank #(
    parameter ADDR_W = 4,     // Reduced: max 15x15
    parameter DATA_W = 8,
    parameter N = 4,          // Number of rows in B
    parameter P = 4           // Number of columns in B
)(
    input clk,
    input [ADDR_W-1:0] row,   // Which row of B (0 to N-1), this is the k index
    input [ADDR_W-1:0] col,   // Which column of B (0 to P-1)
    output reg signed [DATA_W-1:0] dout
);
    // Test pattern: B[row][col] = row + col + 1
    // For 4x2: B = [[1,2], [2,3], [3,4], [4,5]]
    
    always @(posedge clk) begin
        if (row < N && col < P)
            dout <= row + col + 1;
        else
            dout <= 0;
    end
endmodule
