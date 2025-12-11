// Image bank - returns pixel value for given output position and kernel index
// Supports Q7 fixed-point grayscale (0 = 0.0, 127 = 0.992)
// MODE 0: Uses hardcoded test pattern (square with gradient)
// MODE 1: Uses ImageBank_Custom from image_bram.v (preprocessed image)
module ImageBank #(
    parameter DATA_W = 8,
    parameter IMG_W = 8,
    parameter IMG_H = 8,
    parameter USE_CUSTOM_IMAGE = 1  // 0=test pattern, 1=custom image from image_bram.v
)(
    input clk,
    input [6:0] out_row,    // Output pixel row (widened)
    input [6:0] out_col,    // Output pixel col (widened)  
    input [3:0] k_idx,      // Kernel index 0-8
    output signed [DATA_W-1:0] pixel
);
    // k_idx maps to kernel position:
    // 0 1 2
    // 3 4 5
    // 6 7 8
    wire [3:0] k_row = k_idx / 3;  // 0, 1, or 2
    wire [3:0] k_col = k_idx % 3;  // 0, 1, or 2
    
    wire [6:0] img_row = out_row + k_row;
    wire [6:0] img_col = out_col + k_col;
    
    generate
        if (USE_CUSTOM_IMAGE == 1) begin : CUSTOM_IMAGE
            // Use custom image BRAM (flower image from image_bram.v)
            ImageBank_Custom #(
                .DATA_W(DATA_W),
                .IMG_W(IMG_W),
                .IMG_H(IMG_H)
            ) custom_bram (
                .clk(clk),
                .row(img_row),
                .col(img_col),
                .pixel(pixel)
            );
        end else begin : TEST_PATTERN
            // Hardcoded test pattern: grayscale square with gradient
            reg signed [DATA_W-1:0] pixel_reg;
            assign pixel = pixel_reg;
            
            always @(posedge clk) begin
                if (img_row < IMG_H && img_col < IMG_W) begin
                    if (img_row >= 2 && img_row <= 5 && img_col >= 2 && img_col <= 5) begin
                        // Inside square: gradient based on position
                        pixel_reg <= 8'sd32 + (img_row - 2) * 8'sd16 + (img_col - 2) * 8'sd8;
                    end else begin
                        // Outside: dark (0.125 in Q7)
                        pixel_reg <= 8'sd16;
                    end
                end else
                    pixel_reg <= 0;
            end
        end
    endgenerate
endmodule


// Kernel bank - stores 3x3 convolution kernel (Q7 fixed-point)
module KernelBank #(
    parameter DATA_W = 8
)(
    input clk,
    input [3:0] k_idx,
    output reg signed [DATA_W-1:0] weight
);
    // Sobel horizontal edge detection kernel (Q7 format):
    // -1.0 ≈ -128 (actually -127 for symmetry)
    // -2.0 would be -256 but we approximate as -127 (clamped)
    // Scaled Sobel: [-0.5  0  0.5]  = [-64  0  64]
    //               [-1.0  0  1.0]    [-127 0  127]
    //               [-0.5  0  0.5]    [-64  0  64]
    always @(posedge clk) begin
        case (k_idx)
            4'd0:    weight <= -8'sd64;   // top-left: -0.5
            4'd1:    weight <= 8'sd0;     // top-center: 0
            4'd2:    weight <= 8'sd64;    // top-right: 0.5
            4'd3:    weight <= -8'sd127;  // mid-left: -1.0
            4'd4:    weight <= 8'sd0;     // center: 0
            4'd5:    weight <= 8'sd127;   // mid-right: 1.0
            4'd6:    weight <= -8'sd64;   // bot-left: -0.5
            4'd7:    weight <= 8'sd0;     // bot-center: 0
            4'd8:    weight <= 8'sd64;    // bot-right: 0.5
            default: weight <= 8'sd0;
        endcase
    end
endmodule


// Matrix A bank for fixed-point matrix multiplication
// Q7 format test values
module A_bank #(
    parameter ADDR_W = 4,
    parameter DATA_W = 8,
    parameter M = 4,
    parameter N = 4
)(
    input clk,
    input [ADDR_W-1:0] row,
    input [ADDR_W-1:0] col,
    output reg signed [DATA_W-1:0] dout
);
    // Q7 test matrix A (2x2):
    // [[0.5,  0.25],   = [[64,  32],
    //  [0.75, 1.0]]       [96,  127]]
    always @(posedge clk) begin
        if (row < M && col < N) begin
            case ({row[1:0], col[1:0]})
                4'b00_00: dout <= 8'sd64;   // A[0][0] = 0.5
                4'b00_01: dout <= 8'sd32;   // A[0][1] = 0.25
                4'b01_00: dout <= 8'sd96;   // A[1][0] = 0.75
                4'b01_01: dout <= 8'sd127;  // A[1][1] = 1.0
                default:  dout <= 8'sd0;
            endcase
        end else
            dout <= 0;
    end
endmodule


// Matrix B bank for fixed-point matrix multiplication
module B_bank #(
    parameter ADDR_W = 4,
    parameter DATA_W = 8,
    parameter N = 4,
    parameter P = 4
)(
    input clk,
    input [ADDR_W-1:0] row,
    input [ADDR_W-1:0] col,
    output reg signed [DATA_W-1:0] dout
);
    // Q7 test matrix B (2x2):
    // [[1.0,  0.5],   = [[127, 64],
    //  [0.25, 0.75]]     [32,  96]]
    always @(posedge clk) begin
        if (row < N && col < P) begin
            case ({row[1:0], col[1:0]})
                4'b00_00: dout <= 8'sd127;  // B[0][0] = 1.0
                4'b00_01: dout <= 8'sd64;   // B[0][1] = 0.5
                4'b01_00: dout <= 8'sd32;   // B[1][0] = 0.25
                4'b01_01: dout <= 8'sd96;   // B[1][1] = 0.75
                default:  dout <= 8'sd0;
            endcase
        end else
            dout <= 0;
    end
endmodule
