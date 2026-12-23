# Project status — 23 December 2026

**Active target:** Sipeed Tang Nano 20K (Gowin GW2AR-LV18QN88C8/I7)  
**Current phase:** Physical hardware bring-up and UART TX debugging  
**Overall status:** FIR RTL and simulation verification complete; end-to-end hardware validation pending.

This file is a living engineering log. The [README](README.md) explains the design and how to reproduce it. This status file records what has actually been achieved, what remains unproven, and the next experiment. A successful simulation must not be confused with a successful physical capture.

## 1. Milestones

| Milestone | Status | Evidence / remaining work |
| --- | --- | --- |
| 16-tap low-pass filter design | Complete | Coefficients reproduced by the Python design script |
| Fixed-point Python reference | Complete | Independent convolution model |
| Pipelined Verilog FIR | Complete | Shift register, signed products, adder tree, valid pipeline |
| Core functional verification | Passed in simulation | 771 cycles checked; 457 valid outputs |
| UART framing and backpressure | Passed in simulation | 260/260 words at nominal rate and 260/260 under saturated requests |
| Host serial decoder verification | Passed with generated data | 512 signed words reconstructed; not a physical capture |
| Gowin synthesis/place-and-route | Reported completed on target | Build and 27 MHz timing reported successful during bring-up; save actual implementation reports |
| Physical SRAM programming | Observed | Original FIR bitstream programmed on Tang Nano 20K |
| Clock/reset/result-valid path | Observed | LED0 blinks and responds to S1 with original FIR bitstream |
| COM port recognition | Observed | COM10 used during the hardware tests; port may change on another computer |
| PC-to-FPGA UART RX (diagnostic build) | Reported working | LED1 reacted to incoming traffic on pin 70 |
| FPGA-to-PC UART TX | **Blocked / not verified** | Loopback returned no bytes; later FIR capture yielded repeated byte patterns, not validated samples |
| Oscilloscope test of TX | Pending | Equipment available; no waveform measurement recorded |
| Physical FIR output comparison | Pending | Need 512/512 signed words matching Python reference |
| Published timing/resource metrics | Pending | Need actual post-route reports and resource counts |
| End-to-end demonstration | Pending | Requires a successful reproducible physical capture and plot |

The saved simulation evidence is in [sim/verified_run.txt](sim/verified_run.txt). Hardware observations above are from the project's December 20–21 bring-up notes, not additional tests executed by this documentation update.

## 2. Engineering log

### 8 December 2026 — simulation baseline

The saved Icarus Verilog WebAssembly simulation reports:

```text
CORE PASS: 771 cycles, 457 valid outputs
UART PASS: period=1, 260 signed 24-bit words
UART PASS: period=27000, 260 signed 24-bit words
ALL TESTS PASSED
```

The testbench compares results with the Python reference and checks the actual simulated UART waveform. The board target and physical pin constraints are already present in the repository.

### 20 December 2026 — UART loopback debugging

A separate diagnostic loopback build was used to isolate the serial interface from the FIR arithmetic:

- FPGA RX: package pin 70.
- FPGA TX: package pin 69.
- S1 reset: package pin 88.
- LEDs used for diagnostics: package pins 15 and 16.

Programming, reset and LED activity were reported working. PC-to-FPGA traffic was indicated by LED1, but the expected FPGA-to-PC loopback response was not received (empty byte response, `b''`).

This experiment suggests that the receive side works, but it does not identify the exact failure on the return path. The diagnostic loopback was a separate experiment; it is not the production FIR board wrapper in this repository.

### 21 December 2026 — FIR hardware retest

The original FIR bitstream was programmed again. Observations:

- LED0 blinked and responded to S1.
- The serial interface was opened on COM10.
- A capture contained 256 bytes with repeated 0x7F / 0x3E patterns.
- These raw bytes were not validated as the expected signed 24-bit FIR results.

A 256-byte capture does not mean 256 valid FIR samples: each FIR output occupies three bytes, and word alignment and signed decoding are essential. The observations are useful for debugging but do not establish a passing physical FIR test.

An oscilloscope became available for the next diagnostic step. The proposed experiment is to examine the actual TX waveform, optionally mirroring the transmit signal onto a schematic-verified accessible spare I/O in a separate debug build. No oscilloscope waveform or confirmed measurement has been recorded yet.

### 22–23 December 2026 — documentation and project checkpoint

The README was expanded into a tutorial covering DSP theory, bit widths, architecture, timing, UART, verification and FPGA implementation. Mathematical notation was rewritten into mobile-readable plain-text formulas with explicit units.

Tang Nano 20K remains the active project target. EDGE Artix-7 is an alternative future implementation target; no board migration is recorded for this repository.

## 3. Current blocker: FPGA-to-PC UART path

The digital filter core and serial transmitter pass functional simulation. The physical board's clock/reset/valid path has visible activity. The remaining problem is determining why the expected UART bytes do not reach the PC correctly.

Possible causes to isolate include:

- Actual TX waveform or pin routing in the programmed image.
- Board connection between FPGA TX pin 69 and the onboard USB serial bridge.
- Selecting the wrong serial interface or holding it open in another program.
- Baud/framing configuration or reset synchronization.
- Electrical or bridge-related fault.

These are hypotheses, not established diagnoses. The available evidence does not prove that the FPGA or USB bridge is damaged. Do not redesign the FIR datapath simply because a physical serial test failed.

## 4. Next experiment — isolate and verify UART

1. Preserve the original FIR design and use a separate simple UART diagnostic build for debugging.
2. Reconfirm the exact device, target top module, pin constraints and SRAM programming.
3. Send a known repeating diagnostic byte, such as 0x55, with the existing 115200-baud settings.
4. Using a grounded oscilloscope probe, examine TX at an accessible point verified against the board schematic. If using a mirrored debug output, first verify that the spare I/O is safe and correctly mapped.
5. Check the expected signal characteristics:

| Check | Expected value |
| --- | --- |
| UART idle state | Logic high |
| UART start bit | Logic low |
| Data format | 8 data bits, least significant bit first |
| Stop bit | Logic high |
| Nominal serial rate | 115,200 baud |
| FPGA divider | 234 FPGA clock cycles/bit |
| Calculated actual bit period | Approximately 8.667 µs |
| Diagnostic byte 0x55 | Alternating data bits |

A correct TX waveform at an independently mirrored GPIO would establish that the FPGA generates the digital transmit signal; it would not by itself establish that the onboard USB bridge receives it. If the waveform is correct but PC reception fails, focus on routing, the bridge and host configuration. If the waveform is incorrect or absent, investigate the programmed top module, clock, reset, divider and TX logic.

6. Repeat the PC loopback/known-byte test until the exact transmitted bytes are received.
7. Restore the original FIR bitstream and close any other serial terminal.
8. Run the production capture script and follow the S1 reset synchronization prompt:

```sh
python tools/capture.py COM10 --count 512 --csv capture.csv
```

Replace COM10 if the operating system identifies a different UART port.

### Pass criteria

- UART diagnostic: every transmitted test byte is correctly received.
- FIR test: exactly 512 consecutive signed 24-bit output words match the independent Python model.
- The capture starts at sample zero and includes two full periods of the 256-value sawtooth.
- First five raw outputs: 0, 0, 1, 4, 12.
- Expected output after a successful 512-word capture:

```text
PASS: 512 FPGA results matched. Saved capture.csv
```

512 is a chosen test length, not the filter length. The filter still uses 16 taps. A signed 8-bit sawtooth has 256 different values; 512 samples exercise two full periods, including rollover and sign changes. At the nominal 1,000 samples/s, 512 samples occupy roughly 0.512 seconds of acquisition (excluding setup and reset). Their serial payload is 512 × 3 = 1,536 bytes.

## 5. Evidence to save when the hardware test succeeds

- [ ] Gowin synthesis and place-and-route reports, including selected device.
- [ ] Post-route timing report (setup/hold slack and target clock period).
- [ ] FPGA utilization report (logic, registers, DSP/memory resources).
- [ ] Diagnostic UART oscilloscope image or recorded measurements.
- [ ] Successful 512-word capture CSV.
- [ ] Terminal log containing the physical pass marker.
- [ ] Input, expected output and measured FPGA output plot.
- [ ] Board demonstration photograph or video if useful.

Do not mark the end-to-end demonstration complete until physical capture and timing evidence are available.

## 6. Definition of done

The project is functionally established in RTL simulation. The next milestone is a verified, repeatable Tang Nano 20K hardware demonstration. The FIR design is ready for that experiment without an architectural rewrite.

Future enhancements — external samples, FIFO/framing, symmetric multiplier reduction, benchmarking, or porting to another FPGA — should follow successful completion of the current hardware bring-up.
