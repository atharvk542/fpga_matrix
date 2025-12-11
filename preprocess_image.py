#!/usr/bin/env python3
"""
Preprocess image to FPGA BRAM using $readmemh (efficient BRAM inference).
Generates:
  - image_data.hex: Hex file with pixel values
  - image_bram.v: Verilog module that loads from hex file
"""

import numpy as np
import sys
from PIL import Image


def image_to_q7(img):
    """Convert 0-255 grayscale to Q7 fixed-point (0-127 for grayscale)."""
    return (img // 2).astype(np.int8)


def load_and_resize(source, size=32):
    """Load image and resize to size×size."""
    if source == "test":
        img = np.zeros((size, size), dtype=np.uint8)
        img[:, :] = 32
        s = size // 4
        img[s : 3 * s, s : 3 * s] = 200
        for i in range(s, 3 * s):
            for j in range(s, 3 * s):
                img[i, j] = min(255, 150 + (i - s) * 3 + (j - s) * 2)
        return img
    else:
        img = Image.open(source).convert("L")
        img = img.resize((size, size), Image.Resampling.LANCZOS)
        return np.array(img)


def generate_hex_file(img_q7, hex_file="image_data.hex"):
    """Generate hex file for $readmemh."""
    h, w = img_q7.shape

    with open(hex_file, "w") as f:
        for row in range(h):
            for col in range(w):
                # Convert signed to unsigned for hex representation
                val = int(img_q7[row, col]) & 0xFF
                f.write(f"{val:02X}\n")

    print(f"Generated {hex_file}")


def generate_verilog_bram(
    img_q7, output_file="image_bram.v", hex_file="image_data.hex"
):
    """Generate Verilog module using BRAM with $readmemh."""
    h, w = img_q7.shape
    total_pixels = h * w
    addr_bits = (total_pixels - 1).bit_length()

    verilog = f"""// Auto-generated image BRAM module
// Image: {h}x{w}, Q7 format
// Uses $readmemh for efficient BRAM inference
// IMPORTANT: Synchronous read for proper BRAM inference on iCE40
module ImageBank_Custom #(
    parameter DATA_W = 8,
    parameter IMG_W = {w},
    parameter IMG_H = {h}
)(
    input clk,
    input [6:0] row,
    input [6:0] col,
    output reg signed [DATA_W-1:0] pixel
);

    // Calculate address from row/col
    wire [{addr_bits - 1}:0] addr = row * IMG_W + col;
    
    // BRAM storage - will be inferred as block RAM
    reg [DATA_W-1:0] mem [0:{total_pixels - 1}];
    
    // Initialize from hex file
    initial begin
        $readmemh("{hex_file}", mem);
    end
    
    // Synchronous read - required for iCE40 BRAM inference
    always @(posedge clk) begin
        if (row < IMG_H && col < IMG_W)
            pixel <= $signed(mem[addr]);
        else
            pixel <= 8'sd0;
    end

endmodule
"""

    with open(output_file, "w") as f:
        f.write(verilog)

    print(f"Generated {output_file}")
    print(
        f"Image: {h}×{w}, {total_pixels} pixels, range: [{img_q7.min()}, {img_q7.max()}]"
    )


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("Usage: python preprocess_image.py <image_file|test> [output_size]")
        print("Example: python preprocess_image.py flower.jpg 8")
        sys.exit(1)

    source = sys.argv[1]
    size = int(sys.argv[2]) if len(sys.argv) > 2 else 8

    print(f"Loading {source} at {size}×{size}...")
    img = load_and_resize(source, size)
    img_q7 = image_to_q7(img)
    print(f"Q7 range: [{img_q7.min()}, {img_q7.max()}]")

    generate_hex_file(img_q7, "image_data.hex")
    generate_verilog_bram(img_q7, "image_bram.v", "image_data.hex")
