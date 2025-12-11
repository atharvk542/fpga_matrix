#!/usr/bin/env python3
"""
Streaming Convolution - sends image to FPGA via UART, receives edge-detected result.

Usage:
    python stream_conv.py <image_file> [--port COM3] [--baud 115200]
    python stream_conv.py test          # Use built-in test pattern
    python stream_conv.py camera        # Use webcam (if available)
"""

import numpy as np
import sys
import time
import argparse


def load_image(source, size=64):
    """Load and convert image to 64x64 grayscale."""
    try:
        from PIL import Image

        if source == "test":
            # Generate test pattern: square with gradient
            img = np.zeros((size, size), dtype=np.uint8)
            # Dark background
            img[:, :] = 32
            # Bright square in center
            s = size // 4
            img[s : 3 * s, s : 3 * s] = 200
            # Add some gradient
            for i in range(s, 3 * s):
                for j in range(s, 3 * s):
                    img[i, j] = min(255, 150 + (i - s) * 3 + (j - s) * 2)
            return img

        elif source == "camera":
            try:
                import cv2

                cap = cv2.VideoCapture(0)
                ret, frame = cap.read()
                cap.release()
                if ret:
                    gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
                    # Resize and crop to square
                    h, w = gray.shape
                    min_dim = min(h, w)
                    start_h = (h - min_dim) // 2
                    start_w = (w - min_dim) // 2
                    cropped = gray[
                        start_h : start_h + min_dim, start_w : start_w + min_dim
                    ]
                    resized = cv2.resize(cropped, (size, size))
                    return resized
                else:
                    print("Failed to capture from camera, using test pattern")
                    return load_image("test", size)
            except ImportError:
                print("OpenCV not installed, using test pattern")
                return load_image("test", size)

        else:
            # Load from file
            img = Image.open(source).convert("L")  # Convert to grayscale
            img = img.resize((size, size), Image.Resampling.LANCZOS)
            return np.array(img)

    except ImportError:
        print("PIL not installed. Using test pattern.")
        return load_image("test", size)


def image_to_q7(img):
    """Convert 0-255 grayscale to Q7 fixed-point (-128 to 127)."""
    # Map 0-255 to 0-127 (positive Q7 range for grayscale)
    return (img // 2).astype(np.int8)


def q7_to_float(val):
    """Convert Q7 to float for display."""
    return val / 128.0


def send_image_uart(port, baudrate, img_q7):
    """Send image to FPGA via UART."""
    try:
        import serial

        ser = serial.Serial(port, baudrate, timeout=1)
        time.sleep(0.1)  # Wait for connection

        h, w = img_q7.shape
        print(f"Sending {w}x{h} image...")

        # Send dimensions first (2 bytes each)
        ser.write(bytes([w, h]))

        # Send image row by row
        for row_idx, row in enumerate(img_q7):
            # Convert signed Q7 to unsigned bytes
            row_bytes = bytes(row.astype(np.uint8))
            ser.write(row_bytes)

            if (row_idx + 1) % 10 == 0:
                print(f"  Sent row {row_idx + 1}/{h}")

            # Small delay to avoid overwhelming UART buffer
            time.sleep(0.01)

        print("Image sent. Waiting for results...")
        return ser

    except ImportError:
        print("pyserial not installed. Run: pip install pyserial")
        return None
    except serial.SerialException as e:
        print(f"Serial error: {e}")
        return None


def receive_results_uart(ser, out_h, out_w, timeout=30):
    """Receive convolution results from FPGA."""
    results = []
    start_time = time.time()

    expected_bytes = out_h * out_w * 2  # 16-bit results
    received = b""

    while len(received) < expected_bytes:
        if time.time() - start_time > timeout:
            print(f"Timeout! Received {len(received)}/{expected_bytes} bytes")
            break

        chunk = ser.read(min(256, expected_bytes - len(received)))
        if chunk:
            received += chunk
            print(f"  Received {len(received)}/{expected_bytes} bytes", end="\r")

    print()

    # Parse 16-bit signed values (little-endian)
    output = np.zeros((out_h, out_w), dtype=np.int16)
    for i in range(min(len(received) // 2, out_h * out_w)):
        row = i // out_w
        col = i % out_w
        val = received[i * 2] | (received[i * 2 + 1] << 8)
        # Convert to signed
        if val >= 0x8000:
            val -= 0x10000
        output[row, col] = val

    return output


def receive_hex_uart(ser, out_h, out_w, timeout=30):
    """Receive hex ASCII results from FPGA (current UART format)."""
    lines = []
    start_time = time.time()
    buffer = ""

    print("Receiving hex output...")

    while len(lines) < out_h:
        if time.time() - start_time > timeout:
            print(f"Timeout! Received {len(lines)}/{out_h} rows")
            break

        chunk = ser.read(256).decode("utf-8", errors="ignore")
        if chunk:
            buffer += chunk

            # Process complete lines
            while "\n" in buffer:
                line, buffer = buffer.split("\n", 1)
                line = line.strip()
                if line:
                    lines.append(line)
                    print(f"  Row {len(lines)}: {line[:60]}...")

    # Parse hex values
    output = []
    for line in lines:
        row = []
        for val in line.split():
            try:
                unsigned = int(val, 16)
                if unsigned >= 0x8000:
                    signed_val = unsigned - 0x10000
                else:
                    signed_val = unsigned
                row.append(signed_val)
            except ValueError:
                pass
        if row:
            output.append(row)

    return np.array(output, dtype=np.int16) if output else None


def simulate_convolution(img_q7, kernel="sobel_x"):
    """Simulate convolution in Python for comparison."""
    kernels = {
        "sobel_x": np.array(
            [[-64, 0, 64], [-127, 0, 127], [-64, 0, 64]], dtype=np.int16
        ),
        "sobel_y": np.array(
            [[-64, -127, -64], [0, 0, 0], [64, 127, 64]], dtype=np.int16
        ),
        "identity": np.array([[0, 0, 0], [0, 128, 0], [0, 0, 0]], dtype=np.int16),
    }

    kernel = kernels.get(kernel, kernels["sobel_x"])

    h, w = img_q7.shape
    out_h, out_w = h - 2, w - 2
    output = np.zeros((out_h, out_w), dtype=np.int16)

    for i in range(out_h):
        for j in range(out_w):
            acc = 0
            for ki in range(3):
                for kj in range(3):
                    acc += int(img_q7[i + ki, j + kj]) * int(kernel[ki, kj])
            # Scale back from Q14 to Q7
            output[i, j] = acc >> 7

    return output


def visualize_results(input_img, output_img, simulated=None):
    """Visualize input and output images."""
    try:
        import matplotlib.pyplot as plt

        n_plots = 3 if simulated is not None else 2
        fig, axes = plt.subplots(1, n_plots, figsize=(5 * n_plots, 5))

        # Input image
        ax = axes[0]
        im = ax.imshow(input_img, cmap="gray", vmin=0, vmax=127)
        ax.set_title(f"Input Image (Q7)\n{input_img.shape[0]}x{input_img.shape[1]}")
        plt.colorbar(im, ax=ax)

        # FPGA output
        ax = axes[1]
        abs_out = np.abs(output_img)
        im = ax.imshow(output_img, cmap="RdBu", vmin=-128, vmax=127)
        ax.set_title(
            f"FPGA Edge Detection\n{output_img.shape[0]}x{output_img.shape[1]}"
        )
        plt.colorbar(im, ax=ax)

        # Simulated output (if available)
        if simulated is not None:
            ax = axes[2]
            im = ax.imshow(simulated, cmap="RdBu", vmin=-128, vmax=127)
            ax.set_title("Python Simulation")
            plt.colorbar(im, ax=ax)

        plt.tight_layout()
        plt.savefig("conv_result.png", dpi=150)
        print("Saved to conv_result.png")
        plt.show()

    except ImportError:
        print("matplotlib not installed for visualization")


def main():
    parser = argparse.ArgumentParser(description="Stream image to FPGA for convolution")
    parser.add_argument(
        "source", nargs="?", default="test", help='Image file, "test", or "camera"'
    )
    parser.add_argument("--port", "-p", default="COM6", help="Serial port")
    parser.add_argument("--baud", "-b", type=int, default=115200, help="Baud rate")
    parser.add_argument("--size", "-s", type=int, default=32, help="Image size (NxN)")
    parser.add_argument(
        "--simulate", action="store_true", help="Also run Python simulation"
    )
    parser.add_argument(
        "--no-send", action="store_true", help="Skip UART, just simulate"
    )
    args = parser.parse_args()

    # Load and convert image
    print(f"Loading image from: {args.source}")
    img = load_image(args.source, args.size)
    img_q7 = image_to_q7(img)
    print(f"Image size: {img_q7.shape}, Q7 range: [{img_q7.min()}, {img_q7.max()}]")

    out_h, out_w = img_q7.shape[0] - 2, img_q7.shape[1] - 2

    # Simulate in Python
    if args.simulate or args.no_send:
        print("Running Python simulation...")
        simulated = simulate_convolution(img_q7)
        print(f"Simulated output range: [{simulated.min()}, {simulated.max()}]")
    else:
        simulated = None

    # Send to FPGA
    if not args.no_send:
        ser = send_image_uart(args.port, args.baud, img_q7)
        if ser:
            output = receive_hex_uart(ser, out_h, out_w)
            ser.close()

            if output is not None:
                print(f"Received output: {output.shape}")
                print(f"Output range: [{output.min()}, {output.max()}]")
                visualize_results(img_q7, output, simulated)
            else:
                print("No output received")
                if simulated is not None:
                    visualize_results(img_q7, simulated)
    else:
        print("Skipping UART (--no-send mode)")
        if simulated is not None:
            visualize_results(img_q7, simulated)


if __name__ == "__main__":
    main()
