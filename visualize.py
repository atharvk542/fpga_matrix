import numpy as np
import sys


def parse_hex_output(text):
    lines = text.strip().split("\n")
    matrix = []
    for line in lines:
        if line.strip():
            # parse hex values, handle signed 16-bit
            row = []
            for val in line.split():
                val = val.strip()
                if val:
                    # parse as unsigned, then interpret as signed if needed
                    unsigned = int(val, 16)
                    # convert to signed 16-bit
                    if unsigned >= 0x8000:
                        signed_val = unsigned - 0x10000
                    else:
                        signed_val = unsigned
                    row.append(signed_val)
            if row:
                matrix.append(row)
    return np.array(matrix, dtype=np.int16)


def get_input_image(hex_file="image_data.hex", img_size=None):
    with open(hex_file, "r") as f:
        lines = f.readlines()

    pixels = []
    for line in lines:
        line = line.strip()
        if line:
            val = int(line, 16)
            if val >= 0x80:
                val = val - 0x100
            pixels.append(val)

    if img_size is None:
        img_size = int(np.sqrt(len(pixels)))

    return np.array(pixels, dtype=np.int8).reshape(img_size, img_size)


def render_image(data, output_file=None):
    import matplotlib.pyplot as plt

    fig, axes = plt.subplots(1, 3, figsize=(12, 4))

    input_img = get_input_image()
    kernel = np.array([[-1, 0, 1], [-2, 0, 2], [-1, 0, 1]], dtype=np.int8)

    axes[0].imshow(input_img, cmap="gray", interpolation="nearest")
    axes[0].set_title("Input")

    axes[1].imshow(kernel, cmap="RdBu", interpolation="nearest")
    axes[1].set_title("Sobel Kernel")

    axes[2].imshow(data, cmap="gray", interpolation="nearest")
    axes[2].set_title("Edge Detection")

    plt.tight_layout()
    if output_file:
        plt.savefig(output_file, dpi=150, bbox_inches="tight")
    plt.show()


def main():
    if len(sys.argv) > 1:
        with open(sys.argv[1], "r") as f:
            text = f.read()
    else:
        lines = []
        while True:
            try:
                line = input()
                if line.strip() == "":
                    break
                lines.append(line)
            except EOFError:
                break
        text = "\n".join(lines)

    if not text.strip():
        return

    data = parse_hex_output(text)
    render_image(data, output_file="edge_detection_result.png")


if __name__ == "__main__":
    main()
