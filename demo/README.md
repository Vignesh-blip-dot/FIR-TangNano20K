# FIR low-pass two-tone FPGA demonstration (GAO)
This separate Gowin project reuses the original FIR RTL unchanged. It supplies one input per 27 MHz clock and aligns the input and 10-bit sample index with the FIR output, enabling JTAG GAO capture without an external UART adapter. The 64-entry periodic input is
`round(56*sin(2*pi*n/64) + 56*sin(2*pi*25*n/64))`.
At the specified clock and one sample per edge, the tones are 421.875 kHz (passband) and 10.546875 MHz (stopband). These are real discrete-time processing frequencies at 27 MS/s, not analog signals on an external pin. The captured output is a raw signed 24-bit sum; divide by 128 to scale the Q1.7 coefficient gain.

## Configure the on-chip logic analyzer before synthesis
1. Extract the entire repo ZIP, preserving sibling folders `rtl/`, `tools/`, `bist/`, and `demo/`. Open **demo/FIR_DSP_Demo_TangNano20K.gprj** in Gowin FPGA Designer. Verify exact chip GW2AR-LV18QN88C8/I7; top `fir_dsp_demo_top`. Leave JTAG-as-regular-IO unchecked.
2. In Design view right-click and create New File > GAO Config File. Choose **For RTL Design / Standard**, name it `tone_debug`. If your software exposes Use MODE as regular IO for S1 pin 88, enable it; if absent, proceed without changing MODE.
3. Trigger Port 0: add **capture_start**. Check match unit M0: Trigger 0, Basic w/edges, ==, counter disabled, value R (rising edge). Mode Static; right-click Expressions > Add > M0.
4. Capture Options:
   - Clock `clk`, rising.
   - Storage Size 1024, Segments Number 1, Capture Amount 1024.
   - GAO Implementation BSRAM, Trigger Position 16.
   - Capture Initial Data and Force Trigger by Falling Edge unchecked.
   - Add grouped buses `aligned_index[9:0]`, `aligned_input[7:0]`, `result[23:0]`, plus `valid_out`, `capture_start`, `rst`. Keep the complete buses, not individual bits.
5. Save. Run synthesis, place & route and check timing closure at 27 MHz. Program the **new GAO-enabled** .fs (typically `ao_0.fs` in `demo/impl/pnr/`) using SRAM Program. Do not program flash. LED0 should blink once non-zero results arrive. Close the Programmer.
6. Tools > Gowin Analyzer Oscilloscope. Select the matching detected USB cable/location and Core 0. Enable Programmer unchecked if already programmed. Start a normal trigger capture (F1), not a force trigger. The trigger is a recurring pulse at aligned index 64 after the original FIR's startup transient.
7. F6 fits the captured waveform. Export the complete capture to CSV (the Export Waveform Data tool may be under the toolbar overflow). Keep grouped bus values in hexadecimal, which was the default in the previous GAO capture. Save as e.g. `tone_debug_core0.csv`. If capture exports only visible samples, select all 1024 rows. The analysis requires 512 consecutive valid samples after the actual trigger.

## Analyze the capture (from repo root)
```powershell
python -m pip install numpy matplotlib
python demo/analyze_capture.py "C:/path/to/tone_debug_core0.csv"
```
The script verifies the exact input sequence and all 512 results against an independent Python convolution. It rejects missing triggers, non-consecutive indices, reset, and any numerical mismatch. The default assumes hex bus values; use `--radix dec` or `--radix bin` for a different export display format.
It emits `demo_results/comparison.csv`, `summary.json`, `waveforms.png`, and `spectrum.png`. The FFT is coherent (8 and 200 bins out of 512), uses no window and scales the raw output down by 128. No analog measurements, external UART verification, or hardware sample-rate measurement are implied.

## Simulation validation
With Icarus Verilog from the repository root:
```
iverilog -g2012 -s tb_demo -o demo_sim.vvp rtl/shift_reg.v rtl/mac_unit.v rtl/adder_tree.v rtl/fir_stream.v demo/demo_tone_rom.v demo/fir_dsp_demo_top.v demo/sim/tb_demo.sv
vvp demo_sim.vvp
python demo/analyze_capture.py demo_capture_sim.csv --out-dir demo_sim_results
```
Icarus WebAssembly simulation passed 1024 consecutive aligned output rows, and the independent analyzer matched the selected 512/512 numerical results. At 27 MHz, the expected simulated tone gains are -0.28585 dB (421.875 kHz) and -44.58134 dB (10.546875 MHz), or roughly 44.30 dB improved high/low tone ratio. Hardware GAO capture and timing reports must still be collected before claiming measured FPGA results. Testbench cycle time is deliberately accelerated; analysis frequencies come from the real project's 27 MHz clock constraint.
