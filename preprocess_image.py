import numpy as np
import sys
from PIL import Image


def image_to_q7(img):
    return (img // 2).astype(np.int8)


def load_and_resize(source, size):
    img = Image.open(source).convert("L")
    img = img.resize((size, size), Image.Resampling.LANCZOS)
    return np.array(img)


def generate_hex_file(img_q7, hex_file="image_data.hex"):
    h, w = img_q7.shape
    with open(hex_file, "w") as f:
        for row in range(h):
            for col in range(w):
                val = int(img_q7[row, col]) & 0xFF
                f.write(f"{val:02X}\n")


def generate_verilog_bram(
    img_q7, output_file="image_bram.v", hex_file="image_data.hex"
):
    h, w = img_q7.shape
    total_pixels = h * w
    addr_bits = (total_pixels - 1).bit_length()

    verilog = f"""

// custom verilog image bank module!!!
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

    // calculate address from row/col
    wire [{addr_bits - 1}:0] addr = row * IMG_W + col;
    
    // BRAM
    reg [DATA_W-1:0] mem [0:{total_pixels - 1}];
    
    // initialize from hex file
    initial begin
        $readmemh("{hex_file}", mem);
    end
    
    // read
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


if __name__ == "__main__":
    img = load_and_resize(sys.argv[1], int(sys.argv[2]))
    img_q7 = image_to_q7(img)
    generate_hex_file(img_q7, "image_data.hex")
    generate_verilog_bram(img_q7, "image_bram.v", "image_data.hex")
