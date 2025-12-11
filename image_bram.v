// Auto-generated image BRAM module
// Image: 32x32, Q7 format
// Uses $readmemh for efficient BRAM inference
// IMPORTANT: Synchronous read for proper BRAM inference on iCE40
module ImageBank_Custom #(
    parameter DATA_W = 8,
    parameter IMG_W = 32,
    parameter IMG_H = 32
)(
    input clk,
    input [6:0] row,
    input [6:0] col,
    output reg signed [DATA_W-1:0] pixel
);

    // Calculate address from row/col
    wire [9:0] addr = row * IMG_W + col;
    
    // BRAM storage - will be inferred as block RAM
    reg [DATA_W-1:0] mem [0:1023];
    
    // Initialize from hex file
    initial begin
        $readmemh("image_data.hex", mem);
    end
    
    // Synchronous read - required for iCE40 BRAM inference
    always @(posedge clk) begin
        if (row < IMG_H && col < IMG_W)
            pixel <= $signed(mem[addr]);
        else
            pixel <= 8'sd0;
    end

endmodule
