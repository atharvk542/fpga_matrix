// Image bank - returns pixel value for given output position and kernel index
// MODE 0: Uses hardcoded test pattern (square with gradient)
// MODE 1: Uses ImageBank_Custom from image_bram.v (preprocessed image)

// this image bank returns pixel value for given output position and kernel index 
module ImageBank #(
    parameter DATA_W = 8,
    parameter IMG_W = 8,
    parameter IMG_H = 8,
    parameter USE_CUSTOM_IMAGE = 1  // 0=test pattern, 1=custom image from image_bram.v
)(
    input clk,
    input [6:0] out_row,    
    input [6:0] out_col,    
    input [3:0] k_idx,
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
            // this loads an image from the generated image_bram.v 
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
            // this creates a hardcoded square with a gradient for a test edge detection
            reg signed [DATA_W-1:0] pixel_reg;
            assign pixel = pixel_reg;
            
            always @(posedge clk) begin
                if (img_row < IMG_H && img_col < IMG_W) begin
                    if (img_row >= 2 && img_row <= 5 && img_col >= 2 && img_col <= 5) begin
                        // gradient based on position
                        pixel_reg <= 8'sd32 + (img_row - 2) * 8'sd16 + (img_col - 2) * 8'sd8;
                    end else begin
                        // dark
                        pixel_reg <= 8'sd16;
                    end
                end else
                    pixel_reg <= 0;
            end
        end
    endgenerate
endmodule


// 3x3 edge detection kernel storage
module KernelBank #(
    parameter DATA_W = 8
)(
    input clk,
    input [3:0] k_idx,
    output reg signed [DATA_W-1:0] weight
);
    always @(posedge clk) begin
        case (k_idx)
            4'd0:    weight <= -8'sd64; // top-left: -0.5
            4'd1:    weight <= 8'sd0; // top-center: 0
            4'd2:    weight <= 8'sd64; // top-right: 0.5
            4'd3:    weight <= -8'sd127; // mid-left: -1.0
            4'd4:    weight <= 8'sd0; // center: 0
            4'd5:    weight <= 8'sd127; // mid-right: 1.0
            4'd6:    weight <= -8'sd64; // bot-left: -0.5
            4'd7:    weight <= 8'sd0; // bot-center: 0
            4'd8:    weight <= 8'sd64; // bot-right: 0.5
            default: weight <= 8'sd0;
        endcase
    end
endmodule


// the original A bank for matrix multiplication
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
    // test matrix
    always @(posedge clk) begin
        if (row < M && col < N) begin
            case ({row[1:0], col[1:0]})
                4'b00_00: dout <= 8'sd64;
                4'b00_01: dout <= 8'sd32;
                4'b01_00: dout <= 8'sd96l;
                4'b01_01: dout <= 8'sd127;
                default:  dout <= 8'sd0;
            endcase
        end else
            dout <= 0;
    end
endmodule


// the b bank (which is very similar to the A bank)
// in fact its the exact same. i just didn't feel like changing it in controller
// so i copy pasted it here!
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

    always @(posedge clk) begin
        if (row < N && col < P) begin
            case ({row[1:0], col[1:0]})
                4'b00_00: dout <= 8'sd127;
                4'b00_01: dout <= 8'sd64;
                4'b01_00: dout <= 8'sd32;
                4'b01_01: dout <= 8'sd96;
                default:  dout <= 8'sd0;
            endcase
        end else
            dout <= 0;
    end
endmodule
