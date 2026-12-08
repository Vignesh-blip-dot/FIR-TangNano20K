"""Run from any directory. Generated vectors and simulator files stay in build/sim."""
import argparse
import os
from pathlib import Path
import random
import shutil
import subprocess
import sys

from model import FIR, mixed_tone, sawtooth

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build" / "sim"


def vectors():
    rng = random.Random(2026)
    cycles = [(1, 0, 0), (0, 1, 127)] + [(0, 1, 0)] * 20
    cycles += [(1, 1, -128)] + [(0, 1, mixed_tone(i)) for i in range(64)]
    cycles += [(0, 1, x) for x in [-128]*20 + [127]*20 + [-128, 127]*20]
    cycles += [(i in (4, 5, 226), rng.getrandbits(1), rng.randint(-128, 127))
               for i in range(600)]
    cycles += [(0, 0, 0)] * 4
    fir = FIR()
    pipeline = [None, None]
    held = 0
    with (BUILD / "core.txt").open("w") as f:
        for reset, enabled, x in cycles:
            if reset:
                fir = FIR()
                pipeline = [None, None]
                result = None
                held = 0
            else:
                result = pipeline.pop(0)
                pipeline.append(fir.step(x) if enabled else None)
                if result is not None:
                    held = result
            print(int(reset), enabled, f"{x&255:02x}", int(result is not None),
                  f"{held&0xffffff:06x}", file=f)
    fir = FIR()
    with (BUILD / "serial.hex").open("w") as f:
        for i in range(260):
            print(f"{fir.step(sawtooth(i)) & 0xffffff:06x}", file=f)


def run(command):
    process = subprocess.run(command, cwd=BUILD, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, text=True, errors="replace")
    print(process.stdout)
    process.check_returncode()
    return process.stdout


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--sim", choices=["auto", "icarus", "wasm", "xsim"], default="auto")
    parser.add_argument("--vivado-bin", type=Path)
    opts = parser.parse_args()
    BUILD.mkdir(parents=True, exist_ok=True)
    vectors()
    rtl = sorted(str(p) for p in (ROOT / "rtl").glob("*.v"))
    tb = str(ROOT / "sim" / "testbench.sv")
    if opts.sim == "wasm":
        log = run(["node", str(ROOT / "tools" / "icarus_wasm.mjs")])
    elif opts.sim == "icarus" or (opts.sim == "auto" and shutil.which("iverilog")):
        run(["iverilog", "-g2012", "-s", "testbench", "-o", "sim.vvp", *rtl, tb])
        log = run(["vvp", "sim.vvp"])
    else:
        def tool(name):
            filename = name + (".bat" if os.name == "nt" else "")
            return str(opts.vivado_bin / filename) if opts.vivado_bin else filename
        run([tool("xvlog"), "--sv", *rtl, tb])
        run([tool("xelab"), "--timescale", "1ns/1ps", "work.testbench", "-s", "fir_test"])
        log = run([tool("xsim"), "fir_test", "-runall"])
    if "ALL TESTS PASSED" not in log:
        sys.exit("Simulator did not report a complete pass")


if __name__ == "__main__":
    main()


