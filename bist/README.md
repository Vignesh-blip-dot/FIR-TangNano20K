# Tang Nano 20K FIR built-in self-test (BIST)
This is a standalone Gowin project inside the FIR repository. It reuses the unmodified FIR RTL in `../rtl/` and does not require a working USB-UART bridge, GAO, or external components.

## Hardware run
1. Extract the entire repository ZIP so the `rtl/` and `bist/` directories are siblings.
2. Close any open Gowin project and standalone Programmer, then open `bist/FIR_BIST_TangNano20K.gprj` in Gowin FPGA Designer.
3. Confirm **GW2AR-LV18QN88C8/I7 (GW2AR-18C)** and synthesis top **fir_bist_top**. Under Project Configuration enable **Use MODE as regular IO** (S1 uses pin 88). The supplied constraint is 27 MHz (37.037 ns). Do not change the original project.
4. Run Synthesize and Place & Route. Check the timing report for setup and hold violations. With Gowin shell, an alternative from the repository root is `gw_sh bist/build_bist.tcl`.
5. In Gowin Programmer use **SRAM Mode / SRAM Program**. Choose the newly generated .fs from **bist/impl/pnr/**, not the previous UART or GAO bitstream. Check for successful programming. Do not program external flash for this test.
6. Release S1. The test starts automatically. After about 0.512 s at 27 MHz, the result is latched. Press and release S1 to repeat.

| LED | FPGA pin | When lit |
| --- | --- | --- |
| LED0 | 15 | PASS: all 512 comparisons matched |
| LED1 | 16 | FAIL: first mismatch or missing valid_out |
| LED2 | 17 | RUN: waiting for the last result; should go out on PASS or FAIL |

All LEDs are active low. Holding S1 (active high) keeps LEDs off. On power removal, the SRAM-programmed self-test is lost. This version does not drive the FPGA UART TX pin.

## What is tested
The same signed 8-bit sawtooth sequence (0, ..., 127, -128, ..., -1, repeated twice) is fed to the 16-tap FIR with the original sample cadence. The independent Python convolution in `../tools/model.py` generates all 512 signed raw 24-bit results including the zero-history transient; `fir_bist_golden.v` embeds those constants in a synthesizable case ROM so no external memory initialization is needed. Every accepted sample is compared, in order, against the corresponding golden word at valid_out. A 32-cycle relative watchdog catches a missing result. PASS is reachable only after the 512th match. Either result remains latched until reset. The design does not validate all possible inputs, maximum throughput or the external UART connection.

If troubleshooting via GAO, useful signals in the BIST wrapper are `index`, `checked_count`, `expected_latched`, `result`, `valid_out`, `state`, and `error_code` (1=mismatch, 2=missing result). These are RTL names; unprobed diagnostic signals may be optimized away. Recreate the GAO config for this top if needed; do not reuse the earlier board_top debug core.

## Simulation
From the repository root, with Icarus Verilog installed:
```
iverilog -g2012 -s tb_fir_bist -o bist_sim.vvp rtl/shift_reg.v rtl/mac_unit.v rtl/adder_tree.v rtl/fir_stream.v bist/fir_bist_golden.v bist/fir_bist_top.v bist/sim/tb_fir_bist.sv
vvp bist_sim.vvp
```
A pass ends with `ALL BIST TESTS PASSED`. To regenerate the ROM from the original Python model, run `python bist/generate_golden.py`.

Verified using Icarus Verilog (WebAssembly), with an accelerated sample period of 8 cycles: 512/512 comparisons, exact request/result counts, latched PASS, injected wrong-result FAIL, missing-valid watchdog FAIL, and reset recovery. Actual Gowin place-and-route and physical board verification still need to be performed on the user's laptop.
