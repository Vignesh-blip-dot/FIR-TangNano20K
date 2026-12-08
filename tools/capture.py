"""Verify the live FPGA byte stream against the sawtooth reference."""
import argparse
import csv
from pathlib import Path
import sys
import time

from model import FIR, sawtooth


def main():
    p = argparse.ArgumentParser()
    p.add_argument("port", help="UART port, e.g. COM6")
    p.add_argument("--count", type=int, default=512)
    p.add_argument("--csv", type=Path, default=Path("capture.csv"))
    args = p.parse_args()
    if args.count < 1:
        p.error("--count must be positive")
    import serial
    fir = FIR()
    with serial.Serial(args.port, 115200, timeout=1) as port:
        input("Hold board button S1 down. While holding it, press Enter here. ")
        port.reset_input_buffer()
        print("Release S1 now.", flush=True)
        # Allow time to release the button. Each subsequent word is due in 1 ms.
        deadline = time.monotonic() + 15
        with args.csv.open("w", newline="") as f:
            writer = csv.writer(f)
            writer.writerow(["index", "input", "raw_received", "raw_expected", "scaled"])
            for i in range(args.count):
                data = bytearray()
                while len(data) < 3:
                    data.extend(port.read(3-len(data)))
                    if len(data) < 3 and time.monotonic() >= deadline:
                        sys.exit(f"Timed out at sample {i}. Check the serial port and release S1.")
                deadline = time.monotonic() + 2
                received = int.from_bytes(data, "little", signed=True)
                x = sawtooth(i)
                expected = fir.step(x)
                writer.writerow([i, x, received, expected, received / 128])
                if received != expected:
                    sys.exit(f"Sample {i}: received {received}, expected {expected}.")
    print(f"PASS: {args.count} FPGA results matched. Saved {args.csv}")


if __name__ == "__main__":
    main()
