// Image bank - returns pixel value for given output position and kernel index
module ImageBank #(
    parameter DATA_W = 8,
    parameter IMG_W = 8,
    parameter IMG_H = 8
)(
    input clk,
    input [3:0] out_row,    // Output pixel row
    input [3:0] out_col,    // Output pixel col  
    input [3:0] k_idx,      // Kernel index 0-8
    output reg signed [DATA_W-1:0] pixel
);
    // k_idx maps to kernel position:
    // 0 1 2
    // 3 4 5
    // 6 7 8
    wire [3:0] k_row = k_idx / 3;  // 0, 1, or 2
    wire [3:0] k_col = k_idx % 3;  // 0, 1, or 2
    
    wire [3:0] img_row = out_row + k_row;
    wire [3:0] img_col = out_col + k_col;
    
    // Test pattern: vertical edge in the middle
    // Left half = 0 (black), Right half = 255 (white)
    //  0  0  0  0 | 255 255 255 255
    //  0  0  0  0 | 255 255 255 255
    //  ...
    // This creates a sharp vertical edge at column 4
    always @(posedge clk) begin
        if (img_row < IMG_H && img_col < IMG_W) begin
            if (img_col < 4)
                pixel <= 8'd0;    // Left half: black
            else
                pixel <= 8'd63;   // Right half: white (using 63 to avoid overflow)
        end else
            pixel <= 0;
    end
endmodule


// Kernel bank - stores 3x3 convolution kernel
module KernelBank #(
    parameter DATA_W = 8
)(
    input clk,
    input [3:0] k_idx,
    output reg signed [DATA_W-1:0] weight
);
    // Sobel horizontal edge detection kernel:
    // [-1  0  1]
    // [-2  0  2]
    // [-1  0  1]
    // Detects vertical edges (horizontal gradient)
    always @(posedge clk) begin
        case (k_idx)
            4'd0:    weight <= -8'sd1;  // top-left
            4'd1:    weight <= 8'sd0;   // top-center
            4'd2:    weight <= 8'sd1;   // top-right
            4'd3:    weight <= -8'sd2;  // mid-left
            4'd4:    weight <= 8'sd0;   // center
            4'd5:    weight <= 8'sd2;   // mid-right
            4'd6:    weight <= -8'sd1;  // bot-left
            4'd7:    weight <= 8'sd0;   // bot-center
            4'd8:    weight <= 8'sd1;   // bot-right
            default: weight <= 8'sd0;
        endcase
    end
endmodule
