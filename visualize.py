#!/usr/bin/env python3
"""
FPGA Convolution Output Visualizer
Parses hex output from FPGA UART and renders as an image.

Usage:
    python visualize.py                    # Interactive: paste hex data
    python visualize.py output.txt         # Read from file
    python visualize.py --serial COM3      # Read directly from serial port
"""

import numpy as np
import sys


def parse_hex_output(text):
    """Parse space/newline separated hex values into 2D array."""
    lines = text.strip().split("\n")
    matrix = []
    for line in lines:
        if line.strip():
            # Parse hex values, handle signed 16-bit
            row = []
            for val in line.split():
                val = val.strip()
                if val:
                    # Parse as unsigned, then interpret as signed if needed
                    unsigned = int(val, 16)
                    # Convert to signed 16-bit
                    if unsigned >= 0x8000:
                        signed_val = unsigned - 0x10000
                    else:
                        signed_val = unsigned
                    row.append(signed_val)
            if row:
                matrix.append(row)
    return np.array(matrix, dtype=np.int16)


def get_input_image(hex_file="image_data.hex", img_size=None):
    """Load the input image from image_data.hex (same data sent to FPGA).

    If img_size is None, auto-detect from file size.
    """
    try:
        with open(hex_file, "r") as f:
            lines = f.readlines()

        pixels = []
        for line in lines:
            line = line.strip()
            if line:
                # Parse hex, convert to signed Q7
                val = int(line, 16)
                if val >= 0x80:
                    val = val - 0x100  # Convert to signed
                pixels.append(val)

        # Auto-detect size if not specified
        if img_size is None:
            img_size = int(np.sqrt(len(pixels)))

        # Reshape to image
        img = np.array(pixels, dtype=np.int8).reshape(img_size, img_size)
        print(f"Loaded input image from {hex_file}: {img_size}x{img_size}")
        return img
    except FileNotFoundError:
        print(f"Warning: {hex_file} not found, using test pattern")
        if img_size is None:
            img_size = 8
        # Fallback: test pattern matching FPGA
        img = np.zeros((img_size, img_size), dtype=np.int8)
        for r in range(img_size):
            for c in range(img_size):
                if r >= 2 and r <= 5 and c >= 2 and c <= 5:
                    img[r, c] = 32 + (r - 2) * 16 + (c - 2) * 8
                else:
                    img[r, c] = 16
        return img


def render_image(data, title="FPGA Convolution Output", output_file=None):
    """Render the data as an image using matplotlib."""
    try:
        import matplotlib.pyplot as plt

        fig, axes = plt.subplots(2, 3, figsize=(15, 10))

        # Top row: Input image
        input_img = get_input_image()
        img_size = input_img.shape[0]

        ax_input = axes[0, 0]
        im_input = ax_input.imshow(input_img, cmap="gray", interpolation="nearest")
        ax_input.set_title(
            f"Input Image ({img_size}x{img_size})\nFrom image_data.hex (Q7)"
        )
        ax_input.set_xlabel("Column")
        ax_input.set_ylabel("Row")
        plt.colorbar(im_input, ax=ax_input)

        # Add value annotations to input (only if small enough)
        if img_size <= 8:
            for i in range(img_size):
                for j in range(img_size):
                    ax_input.text(
                        j,
                        i,
                        f"{input_img[i, j]}",
                        ha="center",
                        va="center",
                        fontsize=7,
                        color="white" if input_img[i, j] < 32 else "black",
                    )

        # Top middle: Kernel visualization
        ax_kernel = axes[0, 1]
        kernel = np.array([[-1, 0, 1], [-2, 0, 2], [-1, 0, 1]])
        im_kernel = ax_kernel.imshow(kernel, cmap="RdBu", interpolation="nearest")
        ax_kernel.set_title("Sobel-X Kernel (3x3)\nDetects vertical edges")
        plt.colorbar(im_kernel, ax=ax_kernel)
        for i in range(3):
            for j in range(3):
                ax_kernel.text(
                    j,
                    i,
                    f"{kernel[i, j]}",
                    ha="center",
                    va="center",
                    fontsize=10,
                    fontweight="bold",
                )

        # Top right: Empty or info
        axes[0, 2].axis("off")
        axes[0, 2].text(
            0.5,
            0.5,
            "FPGA GPU\nConvolution\n\n4 MACs in parallel\n(2×2 tile)\n\nOutput: 6×6",
            ha="center",
            va="center",
            fontsize=12,
            transform=axes[0, 2].transAxes,
        )

        # Bottom row: Output images

        # Bottom row: Output images

        # Raw signed values (can be negative for edge detection)
        ax1 = axes[1, 0]
        im1 = ax1.imshow(data, cmap="RdBu", interpolation="nearest")
        ax1.set_title(f"{title}\n(Raw signed values)")
        ax1.set_xlabel("Column")
        ax1.set_ylabel("Row")
        plt.colorbar(im1, ax=ax1)

        # Add value annotations
        for i in range(data.shape[0]):
            for j in range(data.shape[1]):
                ax1.text(
                    j,
                    i,
                    f"{data[i, j]}",
                    ha="center",
                    va="center",
                    fontsize=8,
                    color="black" if abs(data[i, j]) < data.max() / 2 else "white",
                )

        # Absolute value (edge magnitude)
        abs_data = np.abs(data)
        ax2 = axes[1, 1]
        im2 = ax2.imshow(abs_data, cmap="gray", interpolation="nearest")
        ax2.set_title("Edge Magnitude\n(Absolute value)")
        ax2.set_xlabel("Column")
        ax2.set_ylabel("Row")
        plt.colorbar(im2, ax=ax2)

        # Normalized to 0-255 for display
        if abs_data.max() > 0:
            normalized = (abs_data * 255 / abs_data.max()).astype(np.uint8)
        else:
            normalized = abs_data.astype(np.uint8)
        ax3 = axes[1, 2]
        im3 = ax3.imshow(
            normalized, cmap="gray", interpolation="nearest", vmin=0, vmax=255
        )
        ax3.set_title("Normalized (0-255)")
        ax3.set_xlabel("Column")
        ax3.set_ylabel("Row")
        plt.colorbar(im3, ax=ax3)

        plt.tight_layout()

        if output_file:
            plt.savefig(output_file, dpi=150, bbox_inches="tight")
            print(f"Saved to {output_file}")

        plt.show()

    except ImportError:
        print("matplotlib not installed. Printing ASCII representation:")
        print_ascii(data)


def print_ascii(data):
    """Simple ASCII visualization."""
    abs_data = np.abs(data)
    max_val = abs_data.max() if abs_data.max() > 0 else 1

    chars = " .:-=+*#%@"

    print("\nASCII visualization (edge magnitude):")
    print("+" + "-" * (data.shape[1] * 2) + "+")
    for row in abs_data:
        line = "|"
        for val in row:
            idx = int(val * (len(chars) - 1) / max_val)
            line += chars[idx] + " "
        line = line[:-1] + "|"
        print(line)
    print("+" + "-" * (data.shape[1] * 2) + "+")


def generate_test_image_preview():
    """Show what the 8x8 test gradient image looks like."""
    try:
        import matplotlib.pyplot as plt

        # Generate the same test image as the FPGA
        img = np.zeros((8, 8), dtype=np.uint8)
        for r in range(8):
            for c in range(8):
                img[r, c] = r * 8 + c

        fig, ax = plt.subplots(figsize=(6, 6))
        im = ax.imshow(img, cmap="gray", interpolation="nearest")
        ax.set_title("Input Image (8x8 gradient)\npixel = row*8 + col")
        plt.colorbar(im, ax=ax)

        # Add value annotations
        for i in range(8):
            for j in range(8):
                ax.text(
                    j,
                    i,
                    f"{img[i, j]}",
                    ha="center",
                    va="center",
                    fontsize=8,
                    color="white" if img[i, j] < 32 else "black",
                )

        plt.show()
    except ImportError:
        print("matplotlib not installed")


def read_from_serial(port, baudrate=115200, timeout=5):
    """Read data from serial port."""
    try:
        import serial

        print(f"Opening {port} at {baudrate} baud...")
        ser = serial.Serial(port, baudrate, timeout=timeout)

        print("Waiting for data (press Ctrl+C to stop)...")
        data = ""
        try:
            while True:
                line = ser.readline().decode("utf-8", errors="ignore")
                if line:
                    print(line, end="")
                    data += line
                if "done" in line.lower() or len(data.split("\n")) > 10:
                    break
        except KeyboardInterrupt:
            pass

        ser.close()
        return data

    except ImportError:
        print("pyserial not installed. Run: pip install pyserial")
        return None


def main():
    output_file = "edge_detection_result.png"  # Default output file

    if len(sys.argv) > 1:
        if sys.argv[1] == "--serial":
            port = sys.argv[2] if len(sys.argv) > 2 else "COM3"
            text = read_from_serial(port)
            if not text:
                return
        elif sys.argv[1] == "--input-preview":
            generate_test_image_preview()
            return
        else:
            # Read from file
            with open(sys.argv[1], "r") as f:
                text = f.read()
    else:
        print("Paste FPGA hex output (empty line to finish):")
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
        print("No data provided!")
        return

    print("\nParsing data...")
    data = parse_hex_output(text)
    print(f"Parsed {data.shape[0]}x{data.shape[1]} matrix")
    print(f"Value range: {data.min()} to {data.max()}")

    print("\nRaw values:")
    print(data)

    render_image(data, "Sobel Edge Detection Output", output_file=output_file)


if __name__ == "__main__":
    main()
