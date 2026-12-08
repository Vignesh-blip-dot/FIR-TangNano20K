# Tang Nano 20K FIR hardware accelerator

A 16-tap fixed-point low-pass filter for the GW2AR-LV18QN88C8/I7. The demonstration generates a signed 8-bit sawtooth on the FPGA and sends each filtered sample to the PC through the board's USB-C serial bridge. No external signal generator or serial adapter is required.

## Run the simulation

Extract the whole ZIP and open a terminal in the folder containing this README. With Python 3 and Icarus Verilog (both `iverilog` and `vvp` on PATH), run:

```powershell
python tools/fir_design.py
python tools/verify.py --sim icarus
```

**On Windows without Icarus installed**, use Python 3 and Node.js 22+:
```powershell
python tools/verify.py --sim wasm
```
The first run retrieves four hash-checked simulator files from the pinned VeriSim repository. Later runs use the local cache. The WebAssembly port can print a dynamic-link warning about `system.vpi` at startup because its system tasks are statically linked. Use the final pass marker to confirm the run.

On a working Vivado simulator installation you can instead use `python tools/verify.py --sim xsim --vivado-bin "D:\Vivado\2025.2\Vivado\bin"`. The Windows test machine's bundled XSim compiler/runtime did not complete this route. The test runner generates its inputs under `build/sim` and requires an explicit `ALL TESTS PASSED` marker.

The first bench checks every clock edge against an independent Python convolution, including bubbles, reset with samples in flight, an impulse, the original 64-sample two-tone input, signed endpoints and seeded random inputs. Two board instances decode the actual serial waveform with an independent 115200-baud receiver. One runs at the production sample rate and the other requests samples continuously to exercise UART backpressure. Both interrupt a transmission with reset and verify 260 consecutive signed results, including sign changes and sawtooth rollover.

## Build for the FPGA

1. Open `FIR_TangNano20K.gprj` in Gowin EDA. Confirm the exact device **GW2AR-LV18QN88C8/I7**, family **GW2AR-18C**, and synthesis top **board_top**.
2. In project configuration enable **Use MODE as regular IO** so S1 on pin 88 is available after configuration. Run synthesis, place and route, then Generate Bitstream. The supplied clock constraint is 37.037 ns. Check the implementation timing report for setup and hold before programming.
3. From a Gowin shell, the equivalent scripted build is `gw_sh build.tcl` from the project folder. The script opens the project, selects the board top, enables the MODE pin and runs the implementation flow.
4. In Gowin Programmer select the Tang Nano 20K cable, the generated `.fs` from `impl/pnr`, and **SRAM Program** for a temporary test. After programming, LED0 changes state about every half second. Close any serial terminal before running the capture script.

## Check physical hardware

```powershell
python -m pip install pyserial
python -m serial.tools.list_ports -v
python tools/capture.py COM6 --count 512 --csv capture.csv
```

Replace COM6 with the board's UART port. Follow the prompt to hold S1 while pressing Enter, then release S1. This synchronizes the first byte after reset with sample zero. The script stops at the first incorrect result and records the input, expected result and received value for that sample. A successful capture prints `PASS: 512 FPGA results matched`.

## Filter and interface

The signed coefficients are `0, 1, 2, 5, 9, 13, 16, 18, 18, 16, 13, 9, 5, 2, 1, 0`. They come from a Hamming-window low-pass design with cutoff parameter 0.1 times Nyquist. They sum to 128. A settled constant input of 10 therefore produces a raw output of 1280. Divide by 128 to express the result in input-sample units. The hardware preserves the full signed 24-bit raw sum.

| Signal or stage | Behavior |
| --- | --- |
| `fir_stream` input | Accepts one signed byte on each rising edge with `sample_valid=1`. Reset clears the sample history. |
| FIR pipeline | A sample captured at edge N produces registered products at N+1 and an output with `valid_out=1` at N+2. With continuous inputs it delivers one result per clock after filling. |
| Continuous-input interface | `rtl/fir_top.v` retains the original port names. It is provided for use in other projects. The board build uses `board_top`. |
| Demo stimulus | 1,000 samples/s at 27 MHz, starting at 0, incrementing to 127, wrapping to −128 and repeating. A busy transmitter defers the next sample. |
| USB UART | 115200 baud, 8 data bits, no parity, one stop bit. A signed word occupies three bytes, least significant byte first. The first five raw results after reset are 0, 0, 1, 4 and 12. |
| Pin assignments | Pin 4 is the 27 MHz clock. Pin 88 is active-high S1. Pin 69 is FPGA TX to the onboard USB serial bridge. Pin 15 is active-low LED0. |

The saved early pin list used 17 for UART TX and 10 for valid. On this board pin 17 drives LED2 and pin 10 connects to the clock generator. The completed board wrapper keeps FIR valid internal and uses LED0 for a visible heartbeat. See the [Tang Nano 20K schematic](https://download.kamami.pl/p1188735-Tang_Nano_20K_3921_Schematics.pdf) and [USB serial pin mapping](https://p8x.cottageworker.com/fpga/tang-nano-20k/).

## Verification results

Icarus Verilog (WebAssembly) passed **771 core cycles**, including **457 valid outputs**. UART simulation decoded **260/260 words at the board settings** and **260/260 words under backpressure**. A separate host-side test verified that the capture script reconstructed **512 signed words** from partial serial reads and wrote the expected CSV. That host test used generated bytes. No Tang Nano 20K USB device was available for a physical capture.

The archive contains source for a Gowin implementation. Device utilization, timing slack and physical serial capture require a target build and board run.
