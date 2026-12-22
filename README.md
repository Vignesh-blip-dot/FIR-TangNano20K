# 16-Tap FIR Hardware Accelerator on Tang Nano 20K

An FPGA-based, fixed-point, digital low-pass Finite Impulse Response (FIR) filter — designed from the DSP mathematics, implemented in Verilog RTL, verified against an independent Python model, and integrated with a UART interface for hardware testing.

**Target:** Sipeed Tang Nano 20K • Gowin GW2AR-LV18QN88C8/I7  
**Languages:** Verilog, SystemVerilog, Python • Gowin EDA • Icarus Verilog

This repository is both an implementation and a step-by-step learning guide. You can start without prior FIR or FPGA experience, understand the signal-processing theory, follow the architecture clock by clock, reproduce the simulation, and then program the board.

> **Verification status:** The repository contains passing core and UART simulation results and a host-side capture-script test. Physical UART capture, device resource utilization and post-route timing are separate hardware milestones; the checked-in evidence does not establish those results.

## Contents

1. [Project objective and specifications](#1-project-objective-and-specifications)
2. [DSP foundations](#2-dsp-foundations)
3. [Designing the filter coefficients](#3-designing-the-filter-coefficients)
4. [Fixed-point arithmetic](#4-fixed-point-arithmetic)
5. [FPGA architecture](#5-fpga-architecture)
6. [Inside every RTL module](#6-inside-every-rtl-module)
7. [Clock-by-clock operation](#7-clock-by-clock-operation)
8. [Board-level operation and UART](#8-board-level-operation-and-uart)
9. [Complete repository structure](#9-complete-repository-structure)
10. [Python reference and verification](#10-python-reference-and-verification)
11. [Running the simulation](#11-running-the-simulation)
12. [Building and programming the FPGA](#12-building-and-programming-the-fpga)
13. [Physical testing and visualization](#13-physical-testing-and-visualization)
14. [Performance, limitations and future improvements](#14-performance-limitations-and-future-improvements)
15. [Troubleshooting](#15-troubleshooting)
16. [Learning recap and interview questions](#16-learning-recap-and-interview-questions)

## 1. Project objective and specifications

The objective is to implement digital convolution as a dedicated hardware datapath rather than calculate an entire FIR output sequentially on a general-purpose processor. The FPGA retains the previous input samples, multiplies them by constant coefficients in parallel, and combines their products through an adder tree.

The board demonstration is entirely digital: an internal signed sawtooth generator produces samples, the FIR smooths the waveform, and a serial transmitter sends the raw filtered results to a computer over the onboard USB-C bridge. Python independently calculates the expected output and compares each received word.

| Parameter | Implemented value |
| --- | --- |
| Filter architecture | Direct-form, parallel, pipelined FIR |
| Filter type | 16-tap low-pass; order 15 |
| Input | Signed 8-bit two's complement, −128 to +127 |
| Coefficients | 16 signed 8-bit constants, seven fractional bits |
| Product width | Signed 16 bits |
| Output | Signed 24-bit raw sum, seven fractional bits |
| Core latency | Two clock periods from accepted sample to valid result |
| Core initiation interval | One clock when samples arrive continuously |
| Board clock | 27 MHz (37.037 ns nominal period) |
| Demo sample rate | 1,000 samples/s nominal |
| UART communication | 115200 baud, 8 data bits, no parity, 1 stop bit |
| Hardware stimulus | Internally generated signed sawtooth |
| Verification | Python convolution, cycle-accurate RTL tests, UART waveform decoding |

No external ADC, DAC, signal generator, RF hardware or USB-to-UART adapter is required for the intended demonstration. This is a digital filter, not an analog filter, and the serial data is binary rather than human-readable text.

## 2. DSP foundations

### 2.1 What is a digital signal?

An analog signal changes continuously with time. A discrete-time signal is represented by a sequence of samples: x[0], x[1], x[2], and so on. The number in brackets is the sample index, starting at zero.

The **sampling frequency** (f_s) tells us how many samples are accepted per second. The **sampling period** (T_s) tells us how much time passes between two consecutive samples when sampling is uniform.

```text
Sampling period = 1 / Sampling frequency

T_s = 1 / f_s
    = 1 sample / (1,000 samples/s)
    = 0.001 s/sample
    = 1 ms/sample
```

The FPGA clock is much faster: 27 MHz, or 27,000,000 clock cycles per second.

```text
Clock period = 1 / Clock frequency
             = 1 cycle / (27,000,000 cycles/s)
             ≈ 37.037 ns
```

**Sample rate and FPGA clock frequency are not the same thing.** At the normal board rate, 27,000 FPGA clock cycles occur between consecutive samples.

#### Units and notation used in this project

| Unit / notation | Meaning |
| --- | --- |
| Hz | Hertz: cycles per second |
| kHz | 1,000 Hz |
| MHz | 1,000,000 Hz |
| samples/s | Accepted digital signal samples per second |
| s | Seconds |
| ms | Milliseconds: 1 ms = 0.001 s |
| µs | Microseconds: 1 µs = 0.000001 s |
| ns | Nanoseconds: 1 ns = 0.000000001 s |
| bit | One binary digit (0 or 1) |
| byte | 8 bits |
| baud | Serial symbols per second; one bit per symbol for this UART |
| cycles/sample | Signal cycles per accepted sample |
| rad/sample | Digital angular frequency in radians per accepted sample |
| dB | Decibels, a logarithmic ratio; 0 dB means unity magnitude gain |
| count | One numerical input-amplitude unit |
| Dimensionless | A ratio or coefficient without a physical unit |

The board demo generates digital amplitude counts, not voltages. There is no ADC or physical signal calibration, so the input and scaled output are in **sample-amplitude counts**, not volts. The stored integer coefficients are scaled representations of dimensionless weights.

### 2.2 Why filter a signal?

A low-pass filter preserves slowly varying signal components while attenuating faster variations. Examples include suppressing high-frequency noise in sensor measurements, smoothing biomedical data and selecting frequency bands in digital communication systems.

A useful learning example is a signal containing low- and high-frequency tones. A low-pass filter should retain more of the low-frequency component and suppress the high-frequency component.

### 2.3 What is an FIR filter?

An FIR is a linear time-invariant system whose impulse response is finite. This 16-tap design computes:

```text
y[n] = h[0] × x[n]
     + h[1] × x[n-1]
     + h[2] × x[n-2]
     + ...
     + h[15] × x[n-15]
```

In words: multiply each of the 16 most recent samples by its own coefficient, then add all 16 products. This weighted sum is called discrete-time convolution.

| Symbol | Meaning | Unit |
| --- | --- | --- |
| n | Index of the newest accepted sample | Sample index |
| k | Tap index, from 0 to 15 | Index |
| x[n] | Newest input value | Amplitude counts |
| x[n-k] | Input from k samples earlier | Amplitude counts |
| h[k] | Weight for tap k | Dimensionless |
| y[n] | Scaled filtered output | Amplitude counts |
| z⁻¹ | One-sample delay | 1 accepted sample |

For example, x[n-3] is the input from three accepted samples earlier. It is not necessarily the input from three FPGA clock cycles earlier.

A tap is one weighted contribution to the sum; an order-15 FIR has 16 taps. No previous outputs are fed back into this filter. Only the current and delayed input samples contribute, which is why its impulse response ends after a finite number of samples. With finite coefficients it is BIBO stable.

```mermaid
flowchart LR
    X["x[n]"] --> D1["z⁻¹"]
    D1 --> D2["z⁻¹"]
    D2 --> D3["…"]
    D3 --> D15["z⁻¹"]
    X --> M0["× h[0]"]
    D1 --> M1["× h[1]"]
    D2 --> M2["× h[2]"]
    D15 --> M15["× h[15]"]
    M0 --> SUM["Sum of all 16 products"]
    M1 --> SUM
    M2 --> SUM
    M15 --> SUM
    SUM --> Y["y[n]"]
```

If the input is an impulse, convolution produces the filter's coefficients (scaled by the impulse amplitude). A constant input produces a constant output once the sample history becomes full. The filter has no feedback, unlike an IIR filter.

### 2.4 Frequency and phase response

The transfer function and frequency response of the implemented filter are:

The transfer function in the z-domain is:

```text
H(z) = h[0] + h[1] × z⁻¹
     + h[2] × z⁻² + ...
     + h[15] × z⁻¹⁵
```

To evaluate how the filter responds to a sinusoid of frequency f, calculate the digital angular frequency first, then evaluate the real and imaginary parts of its frequency response.

```text
ω = 2 × π × f / f_s

H_real = sum of h[k] × cos(ω × k)
H_imag = sum of -h[k] × sin(ω × k)

Magnitude = sqrt(H_real² + H_imag²)
Gain (dB) = 20 × log10(Magnitude)
```

Each sum runs over all 16 taps (k = 0 to 15). H_real and H_imag are the real and imaginary components of the complex frequency response. Their magnitude is the ratio of output sinusoid amplitude to input sinusoid amplitude after the filter settles.

| Symbol | Meaning | Unit |
| --- | --- | --- |
| f | Input sinusoid frequency | Hz |
| f_s | Sample rate | samples/s |
| ω (omega) | Digital angular frequency | rad/sample |
| π (pi) | Mathematical constant, approximately 3.14159 | Dimensionless |
| c[k] | Stored integer weight for tap k | Scaled integer |
| h[k] | Actual weight = c[k] / 128 | Dimensionless |
| H(z) | z-domain transfer function | Dimensionless |
| Magnitude | Output/input amplitude ratio | Dimensionless |
| Gain | Magnitude expressed logarithmically | dB |

**Example:** for a 50 Hz tone at 1,000 samples/s, the normalized frequency is 50 / 1,000 = 0.05 cycles/sample. Its angular frequency is 2 × π × 0.05 ≈ 0.3142 rad/sample.

The following values are calculated from those actual quantized coefficients (not measured on the hardware). The frequencies in hertz assume the nominal 1 kHz board sample rate.

| Normalized frequency (cycles/sample) | Frequency at 1,000 samples/s (Hz) | Magnitude (ratio) | Gain (dB) |
| --- | ---: | ---: | ---: |
| 0 | 0 Hz | 1.000 | 0 dB |
| 0.025 | 25 Hz | 0.919 | −0.73 dB |
| 0.05 | 50 Hz | 0.708 | −3.00 dB |
| 0.10 | 100 Hz | 0.219 | −13.21 dB |
| 0.20 | 200 Hz | 0.013 | −37.96 dB |
| 0.40 | 400 Hz | 0.0048 | −46.32 dB |

The design has symmetric coefficients: h[k] = h[15-k]. This yields linear phase and a group delay of 7.5 samples in its passband.

```text
Group delay = (Number of taps - 1) / 2
            = (16 - 1) / 2
            = 7.5 samples

Time delay = 7.5 samples × 1 ms/sample
           = 7.5 ms
```

This signal delay is distinct from the **two-clock RTL pipeline latency**, which describes how long a calculation takes after a sample has entered the FPGA.

The Nyquist frequency is half the sampling frequency: 1,000 / 2 = 500 Hz. The chosen cutoff design parameter is 0.1 (10%) of Nyquist.

```text
Design cutoff = 0.1 × 500 Hz
              = 50 Hz

Normalized cutoff = 50 Hz / 1,000 samples/s
                  = 0.05 cycles/sample
```

The actual quantized coefficient response has an approximately −3 dB frequency near 50.1 Hz. A short 16-tap windowed filter has a finite transition region; it is not an ideal brick-wall filter, and its stopband attenuation varies with frequency.

## 3. Designing the filter coefficients

The script [tools/fir_design.py](tools/fir_design.py) reproduces the coefficients without requiring SciPy or MATLAB.

### Step 1 — Choose the filter specifications

| Parameter | Value | Unit / meaning |
| --- | ---: | --- |
| L | 16 | Number of taps |
| k | 0 to 15 | Tap index |
| f_s | 1,000 | samples/s (board demo) |
| Nyquist frequency | 500 | Hz |
| q | 0.1 | Dimensionless fraction of Nyquist |
| Cutoff design frequency | 50 | Hz |
| π (pi) | 3.14159… | Dimensionless mathematical constant |
| Scale factor | 128 | 2 raised to the power 7 |

### Step 2 — Calculate the ideal low-pass coefficients

The ideal low-pass impulse response is a sinc-shaped function. A practical filter must use a finite number of values, so we take 16 samples centered around tap position 7.5.

```text
t = k - (L - 1) / 2
  = k - 7.5

h_ideal[k] = sin(π × q × t) / (π × t)
```

Here t is the offset of a tap from the center, expressed in sample intervals; h_ideal[k] is its dimensionless ideal weight. The sine argument is in radians. Because the tap count is even, no tap has t = 0 in this design.

### Step 3 — Apply the Hamming window

Abruptly truncating an infinite impulse response introduces unwanted oscillations in the frequency response. The Hamming window tapers the ends of the impulse response.

```text
w[k] = 0.54 - 0.46 × cos(2 × π × k / (L-1))

g[k] = h_ideal[k] × w[k]
```

- w[k]: dimensionless Hamming-window value at tap k.
- g[k]: dimensionless windowed coefficient.
- The cosine argument is in radians.

### Step 4 — Normalize and quantize to signed integers

First, add all 16 windowed coefficients.

```text
S = g[0] + g[1] + ... + g[15]

Floating-point coefficient = g[k] / S
Stored coefficient c[k] = round(128 × g[k] / S)
Actual coefficient h[k] = c[k] / 128
```

S is the dimensionless sum of the unnormalized weights. Dividing by S gives unity DC gain before quantization. Multiplying by 128 and rounding converts each fraction into a signed integer suitable for the FPGA. The resulting c[k] is stored as an 8-bit signed integer with seven implied fractional bits.

### Worked example — Deriving tap 7

Using k = 7, L = 16 and q = 0.1:

```text
t = 7 - 7.5 = -0.5 sample intervals

h_ideal[7] = sin(π × 0.1 × -0.5) / (π × -0.5)
           ≈ 0.0995893

w[7] = 0.54 - 0.46 × cos(2 × π × 7 / 15)
     ≈ 0.9899479

g[7] = 0.0995893 × 0.9899479
     ≈ 0.0985882

S ≈ 0.7042770 (sum of all 16 windowed weights)

Normalized weight ≈ 0.0985882 / 0.7042770
                  ≈ 0.1399850

c[7] = round(128 × 0.1399850)
     = round(17.9181)
     = 18

h[7] = 18 / 128 = 0.140625
```

The final weight differs slightly from the floating-point design because fixed-point quantization rounds it to the nearest multiple of 1/128. All coefficient values in this worked example are dimensionless, except the stored integer representation and the tap offset.

The final coefficients are:

| Tap index k | Stored integer c[k] (8-bit signed) | Actual weight h[k] = c[k] / 128 (dimensionless) |
| ---: | ---: | ---: |
| 0 | 0 | 0 |
| 1 | 1 | 0.0078125 |
| 2 | 2 | 0.015625 |
| 3 | 5 | 0.0390625 |
| 4 | 9 | 0.0703125 |
| 5 | 13 | 0.1015625 |
| 6 | 16 | 0.125 |
| 7 | 18 | 0.140625 |
| 8 | 18 | 0.140625 |
| 9 | 16 | 0.125 |
| 10 | 13 | 0.1015625 |
| 11 | 9 | 0.0703125 |
| 12 | 5 | 0.0390625 |
| 13 | 2 | 0.015625 |
| 14 | 1 | 0.0078125 |
| 15 | 0 | 0 |

Their integer sum is exactly 128, so the normalized DC gain is 1. The coefficients are hard-coded in [rtl/fir_stream.v](rtl/fir_stream.v) and mirrored independently in [tools/model.py](tools/model.py). Changing the filter design requires updating both representations and re-running verification. The design script checks that its calculated coefficients match the Python model; it does not automatically rewrite the RTL.

Run:

```sh
python tools/fir_design.py
```

Expected output:

```text
Q1.7 taps: 0 1 2 5 9 13 16 18 18 16 13 9 5 2 1 0
DC gain: 1.0
```

## 4. Fixed-point arithmetic

### 4.1 Why use fixed point?

The theoretical coefficients contain fractional values. Floating-point arithmetic is possible on an FPGA but requires more complex hardware. Fixed point represents fractional values using integers and an implied binary point, making it easier to build a compact, deterministic datapath.

This design uses signed eight-bit coefficients with seven fractional bits (often called Q1.7). An integer value of 18 represents 18 / 128 = 0.140625 (a dimensionless weight). The scale factor is 2 raised to the power 7, or 128.

The input is a signed integer, not a fraction. The FPGA multiplies raw integers and retains their sum:

```text
Raw output =
    c[0] × x[n]
  + c[1] × x[n-1]
  + ...
  + c[15] × x[n-15]

Scaled output = Raw output / 128
```

The raw output is an integer encoded at 128 times the sample-amplitude scale. One increment in the raw result represents 1/128 of one sample-amplitude count. The scaled output is expressed in the same amplitude-count units as the input.

The division by 128 is performed for display in Python. The RTL does not truncate, round, saturate or divide the sum.

### 4.2 Bit-width growth

| Stage | Width | Reason |
| --- | ---: | --- |
| Input and delayed taps | 8 bits | Signed two's complement input |
| Coefficients | 8 bits | Signed fixed-point constants |
| One product | 16 bits | Full precision from 8 × 8 signed multiply |
| Sum of 2 products | 17 bits | Extra bit for addition |
| Sum of 4 products | 18 bits | Further bit growth |
| Sum of 8 products | 19 bits | Further bit growth |
| Final output | 24 bits | Holds the complete sum with guard bits |

Sixteen arbitrary full-width signed 16-bit products can be safely accumulated in 20 signed bits. The implementation exposes 24 bits, a convenient three-byte UART word. For these specific nonnegative coefficients summing to 128, the theoretical raw output range is even smaller: −16,384 to +16,256 for input samples restricted to −128 through +127. There is no overflow in the 24-bit output across that range.

### 4.3 Numerical example

For a constant input of 10 amplitude counts and a fully settled history:

```text
Sum of stored coefficients = 128

Raw output = 10 × 128 = 1,280 (raw integer)

Scaled output = 1,280 / 128
              = 10 amplitude counts
```

For a constant input of −10 amplitude counts, the raw sum is −1,280 and the scaled result is −10 amplitude counts. Signed multiply, signed addition and signed decoding on the PC are essential.

## 5. FPGA architecture

### 5.1 System-level block diagram

```mermaid
flowchart LR
    CLK["27 MHz clock"] --> CTRL["Sample scheduler"]
    BTN["S1 reset"] --> RST["Reset synchronizer"]
    RST --> CTRL
    RST --> FIR
    RST --> UART
    CTRL -->|sample + accept| FIR["16-tap FIR core"]
    FIR -->|24-bit result + valid| UART["UART serializer"]
    UART -->|busy| CTRL
    FIR -->|valid| LED["LED0 heartbeat"]
    UART -->|TX pin 69| USB["Onboard USB serial bridge"]
    USB --> PC["PC: Python capture and comparison"]
```

The FPGA does the filtering; the computer only receives and independently verifies the results. The filter itself has no dependency on UART and can be reused in other applications.

### 5.2 FIR core datapath

```mermaid
flowchart LR
    IN["Signed 8-bit input"] --> T["16 × 8-bit history"]
    C["16 fixed coefficients"] --> M["16 parallel signed multipliers"]
    T --> M
    M --> P["16 × 16-bit product registers"]
    P --> A["Adder tree: 8 → 4 → 2 → 1"]
    A --> O["24-bit output register"]
    V["sample_valid"] --> V1["tap_valid"]
    V1 --> V2["product_valid"]
    V2 --> V3["valid_out"]
```

Instead of using one multiplier and running a loop 16 times for each output, Verilog describes 16 concurrent logical multipliers. The synthesis tool may optimize constant multiplication and eliminate the zero-coefficient paths; the code does not guarantee that 16 physical DSP blocks are used.

A balanced adder tree sums the products in four combinational levels rather than creating one long chain of additions. The product and output registers partition the datapath into pipeline stages. This trades additional registers and parallel arithmetic resources for throughput: a new sample may enter every clock and a valid result may emerge every clock once the pipeline fills.

## 6. Inside every RTL module

### 6.1 [shift_reg.v](rtl/shift_reg.v) — sample history

**Purpose:** store the current input and previous 15 accepted samples.

- Inputs: `clk`, `rst`, `enable`, signed 8-bit `x_in`.
- Output: 128-bit packed bus `taps`.
- `taps[7:0]` is the newest sample, `taps[15:8]` is the previous sample, and so on.

```verilog
always @(posedge clk)
    if (rst) taps <= 0;
    else if (enable) taps <= {taps[119:0], x_in};
```

When `enable=1`, the newest byte is inserted into the lowest eight bits, the existing samples move toward the older positions, and the oldest sample is discarded. On an idle cycle, history does not shift. Reset fills all 16 positions with zero.

This is the digital implementation of the sequence of one-sample delay (z⁻¹) elements. Crucially, the delay here represents an **accepted sample**, not every rising clock edge.

### 6.2 [mac_unit.v](rtl/mac_unit.v) — signed multiplication

Each instance calculates one tap's product.

```verilog
assign product = sample * coeff;
```

Both operands are declared signed; without signed arithmetic, a negative input encoded in two's complement could incorrectly be treated as a large positive integer.

The name says MAC (multiply-accumulate), but this individual module performs only the multiply. Accumulation takes place in the separate adder tree. The complete datapath implements a parallel multiply-accumulate operation.

### 6.3 [adder_tree.v](rtl/adder_tree.v) — combine all products

The packed product bus has 16 products × 16 bits/product = 256 bits. Product 0 occupies bits 15:0, product 1 occupies bits 31:16, and so on.

```text
16 signed products (16 bits each)
             |
       8 pair sums (17 bits)
             |
       4 group sums (18 bits)
             |
       2 half sums (19 bits)
             |
       1 final sum (24 bits)
```

A Verilog generate loop creates the parallel additions at each level. The products are explicitly cast to signed values when they are unpacked. This preserves negative numbers and allows intermediate sums to grow without losing significant bits.

The tree is combinational; its output is registered by the FIR core, not by the adder-tree module.

### 6.4 [fir_stream.v](rtl/fir_stream.v) — main streaming accelerator

This is the reusable filter core connecting the history, multipliers, product registers, adder tree and output register.

| Port | Direction | Meaning |
| --- | --- | --- |
| `clk` | Input | System clock |
| `rst` | Input | Active-high synchronous core reset |
| `sample_valid` | Input | Accept input on the rising edge when high |
| `x_in[7:0]` | Input | Signed input sample |
| `y_out[23:0]` | Output | Signed raw result |
| `valid_out` | Output | Result is valid for this cycle |

The coefficient constant is stored as a packed 128-bit hexadecimal vector. Coefficient 0 is extracted from its lowest byte using `COEFF[8*k +: 8]`, paired with the corresponding signed history byte.

A generate loop instantiates 16 multiplication lanes. When `tap_valid` is high, their products are captured in registers. When `product_valid` is high, the adder tree's total is captured into `y_out`.

The valid signals follow the data through the stages. On a bubble (no valid sample), no new history entry is created. When no product result is valid, the existing output value is held and `valid_out` is low. Reset clears the output and validity pipeline, so stale intermediate product bits do not become valid outputs.

There is no ready signal in this core. It can accept inputs continuously; any external sink that cannot consume the resulting data must provide buffering or control the source's `sample_valid`. The board wrapper implements that control for UART.

### 6.5 [fir_top.v](rtl/fir_top.v) — continuous-input compatibility

This wrapper ties `sample_valid` permanently high:

```verilog
fir_stream core(clk, rst, 1'b1, x_in, y_out, valid_out);
```

Use it when every clock cycle carries a new sample. It preserves the original interface used by earlier simulations. The production Gowin project uses `board_top`, not `fir_top`.

### 6.6 [board_top.v](rtl/board_top.v) — physical integration

This top-level module owns:

- A two-register reset circuit with asynchronous assertion from S1 and clocked release; it begins in reset.
- A sample countdown counter, normally configured for 27,000 cycles per sample.
- A signed eight-bit sample register that increments and naturally wraps.
- A `pending` flag to track an accepted sample until its result is available.
- A `busy` signal from UART, preventing acceptance while transmission is active.
- A ten-bit result counter driving active-low LED0 using bit 9.

It instantiates `fir_stream` and `uart_word_tx`. More detailed scheduling is explained in Section 8.

### 6.7 [uart_word_tx.v](rtl/uart_word_tx.v) — serial output

This module converts a 24-bit result into three consecutive 8N1 UART frames. A 30-bit shift register stores the encoded frames. A bit counter tracks the number of unsent bits, and a divider keeps each bit on the TX pin for 234 clock cycles at the default rate.

The output is idle-high when nothing is being transmitted. The module accepts a new word only when idle; `busy` reports whether a frame is in progress.

## 7. Clock-by-clock operation

Suppose a sample is accepted at a rising clock edge labeled N.

| Rising edge | Operation | Signals/data after edge |
| --- | --- | --- |
| N | Shift new sample into history | `tap_valid=1`; multiplier inputs update |
| N+1 | Capture all 16 signed products | `product_valid=1`; adder tree calculates sum |
| N+2 | Register sum | `y_out` contains the result, `valid_out=1` |
| N+3 | In the board wrapper, idle UART captures this valid result | Serial transmission begins |

The core latency is two clock periods (approximately 74.1 ns at 27 MHz). The UART handoff happens on the next rising edge because the result and valid are registered signals.

In a continuous stream, calculations overlap:

| Input | History capture | Product register | Output register |
| --- | --- | --- | --- |
| Sample A | N | N+1 | N+2 |
| Sample B | N+1 | N+2 | N+3 |
| Sample C | N+2 | N+3 | N+4 |

This is the difference between **latency** (time taken by one result) and **throughput** (how frequently results can be produced).

### Worked example: first five samples after reset

The history starts at zero. The generator accepts input values 0, 1, 2, 3, 4, etc. Because the first coefficient is zero, the newest sample initially contributes nothing.

| Sample index | History (newest first) | Raw weighted sum (integer) | Raw result |
| ---: | --- | --- | ---: |
| 0 | 0, 0, 0, 0, 0 | 0 × 0 | 0 |
| 1 | 1, 0, 0, 0, 0 | 1 × 0 + 0 × 1 | 0 |
| 2 | 2, 1, 0, 0, 0 | 2 × 0 + 1 × 1 | 1 |
| 3 | 3, 2, 1, 0, 0 | 3 × 0 + 2 × 1 + 1 × 2 | 4 |
| 4 | 4, 3, 2, 1, 0 | 4 × 0 + 3 × 1 + 2 × 2 + 1 × 5 | 12 |

The remaining history entries are zero in each row. The history values are amplitude counts. The raw result must be divided by 128 to find the actual filtered amplitude.

| Sample index | Raw result | Scaled result (amplitude counts) |
| ---: | ---: | ---: |
| 0 | 0 | 0 |
| 1 | 0 | 0 |
| 2 | 1 | 0.0078125 |
| 3 | 4 | 0.03125 |
| 4 | 12 | 0.09375 |

The early results are legitimate zero-padded convolution outputs, not incorrect values to discard. There is a filter startup transient while the history fills, but every accepted sample has a corresponding result. The two-clock valid pipeline identifies exactly when to read it.

## 8. Board-level operation and UART

### 8.1 Sample generator and flow control

The FPGA runs at 27 MHz. `SAMPLE_PERIOD=27000` produces nominally:

```text
Sample rate = FPGA clock frequency / Sample period (cycles)
            = 27,000,000 cycles/s / 27,000 cycles/sample
            = 1,000 samples/s

Time between samples = 1 sample / (1,000 samples/s)
                     = 0.001 s = 1 ms
```

After reset, the first sample is zero; the generator waits for its countdown to expire. Each accepted sample increments the signed register, creating:

```text
0, 1, 2, ..., 126, 127, -128, -127, ..., -1, 0, 1, ...
```

The `accept` condition in `board_top.v` is true only when the countdown has expired, UART is idle, no result is pending, and reset is inactive. Upon acceptance, the countdown reloads, the sample increments and `pending` becomes true. When the core result arrives, the pending flag is cleared and UART starts sending it.

This prevents overwriting a result or dropping samples when the UART is busy. If transmission cannot keep up, acceptance is deferred; the sample sequence remains ordered. Under that stressed operating condition, sample timing is no longer uniformly spaced at the requested rate.

### 8.2 How UART sends the output

UART (Universal Asynchronous Receiver/Transmitter) sends digital bits without a separate clock wire. Both ends agree on a baud rate and frame format.

```text
Idle | Start | b0 b1 b2 b3 b4 b5 b6 b7 | Stop | Idle/next frame
  1  |   0   |      8 data bits        |  1   |
```

Each 24-bit output is split into three bytes, **least significant byte first**, and each byte is sent least significant bit first through an 8N1 frame (10 bits per byte). For example:

| Raw signed result | 24-bit hex | Bytes sent (hex) |
| ---: | --- | --- |
| 0 | 000000 | 00 00 00 |
| 1 | 000001 | 01 00 00 |
| 1280 | 000500 | 00 05 00 |
| −1280 | FFFB00 | 00 FB FF |

The configured divider, CLKS_PER_BIT = 234 clock cycles per serial bit, gives the following values:

```text
Actual UART bit rate = 27,000,000 cycles/s
                       / 234 cycles/bit
                     ≈ 115,385 bits/s (baud)

Duration of one bit = 234 / 27,000,000 s
                    ≈ 8.667 µs

Bits per word = 3 bytes × 10 serial bits/byte
              = 30 serial bits

Word transmission time = 30 × 8.667 µs
                       ≈ 260 µs
```

The actual baud rate is approximately 0.16% above the nominal setting of 115,200 baud. The 260 µs word transmission time is shorter than the nominal 1,000 µs (1 ms) sample interval.

The host must reconstruct exactly three bytes as a signed little-endian 24-bit word. A regular text terminal may show unreadable characters because these are binary values, not ASCII digits. There is no packet header or checksum; the reset handshake is used to align word boundaries.

### 8.3 Reset and heartbeat

Pressing S1 asserts reset, clears the FIR history and valid signals, stops UART, returns TX to idle-high, resets the sample to zero and resets the LED result counter. On release, the reset pipeline deasserts reset in a clocked manner.

LED0 toggles approximately every 512 valid results (about 0.512 s at the nominal demo sample rate). It is a useful sign that the clock, scheduler and result-valid path are active; it is not proof of numeric correctness or UART reception.

### 8.4 Physical pin assignments

The [board/nano20k.cst](board/nano20k.cst) file maps RTL port names onto the FPGA's physical pins and configures their electrical properties. These are FPGA package pin numbers, not necessarily header positions.

| RTL port | FPGA pin | Function | I/O standard |
| --- | ---: | --- | --- |
| `clk` | 4 | Onboard 27 MHz clock | LVCMOS33 |
| `reset_button` | 88 | Active-high S1 (MODE pin) | LVCMOS33; pull-down |
| `uart_txd` | 69 | FPGA TX to onboard USB serial bridge | LVCMOS33 |
| `led_n` | 15 | Active-low LED0 | LVCMOS33 |

The earlier pin list used 17 for TX and 10 for valid; in this board design, pin 17 is LED2 and pin 10 connects to the clock generator. The corrected wrapper keeps FIR valid internal and uses pin 69 for TX. FPGA RX is not needed in this transmit-only demo.

References retained from the original board notes: [Tang Nano 20K schematic](https://download.kamami.pl/p1188735-Tang_Nano_20K_3921_Schematics.pdf) and [USB serial pin mapping](https://p8x.cottageworker.com/fpga/tang-nano-20k/).

The [board/nano20k.sdc](board/nano20k.sdc) timing constraint specifies the 37.037 ns system clock period. Pin constraints tell tools **where** signals connect; timing constraints tell tools **how fast** the logic must operate.

## 9. Complete repository structure

```text
FIR-TangNano20K/
├── README.md
├── FIR_TangNano20K.gprj            Gowin project and target device
├── build.tcl                      Scripted Gowin implementation
├── board/
│   ├── nano20k.cst                Physical pins and I/O settings
│   └── nano20k.sdc                27 MHz clock constraint
├── impl/
│   └── project_process_config.json Implementation configuration
├── rtl/
│   ├── shift_reg.v                Accepted-sample history
│   ├── mac_unit.v                 Signed tap multiplier
│   ├── adder_tree.v               Parallel sum reduction
│   ├── fir_stream.v               Pipelined streaming FIR
│   ├── fir_top.v                  Legacy continuous-input wrapper
│   ├── board_top.v                Board scheduler and integration
│   └── uart_word_tx.v             24-bit UART transmitter
├── sim/
│   ├── testbench.sv               Core and serial waveform tests
│   └── verified_run.txt           Saved passing simulation log
└── tools/
    ├── fir_design.py              Hamming-window coefficient design
    ├── model.py                   Independent Python reference
    ├── verify.py                  Vector generation and simulator runner
    ├── icarus_wasm.mjs             Node.js WebAssembly simulation path
    └── capture.py                 Physical UART capture and comparison
```

When simulation runs, generated reference vectors and simulator artifacts are written under `build/sim/`. The hardware bitstream is generated by Gowin EDA under `impl/pnr/`; it is not supplied as proof of a completed target build.

## 10. Python reference and verification

### 10.1 Golden mathematical model

[tools/model.py](tools/model.py) implements convolution independently of the HDL architecture:

```python
self.history.appendleft(sample)
return sum(x * h for x, h in zip(self.history, COEFFICIENTS))
```

This is mathematically equivalent to the FPGA's sequence of delays, signed multipliers and adder tree, but uses a simple software deque and sum. Comparing independent implementations is stronger than checking results visually or calculating the expected result from the same RTL.

### 10.2 Test-vector generation

[tools/verify.py](tools/verify.py) generates:

- `build/sim/core.txt`: per-clock reset, input enable, sample, expected validity and expected held 24-bit result.
- `build/sim/serial.hex`: 260 predicted raw words for the board's sawtooth sequence.

The Python model maintains a two-cycle result queue to represent the pipeline latency. If reset occurs, it clears both the software history and result queue. If a cycle contains a bubble, it inserts no new FIR result.

Test cases cover:

| Test | What it validates |
| --- | --- |
| Impulse (127 followed by zeros) | Coefficient order, delay taps and arithmetic |
| Mixed-tone input (64 samples) | Digital filtering and convolution for two frequencies |
| Constant −128 and +127 | Signed extremes and settled DC response |
| Alternating signed extrema | Sign extension and varying input values |
| Seeded random samples | Broad arithmetic coverage with repeatability |
| Random valid bubbles | History only advances on accepted samples |
| Resets with work in flight | Stale results do not become valid after reset |
| UART nominal period and saturated requests | Serial framing, word order, sign, wraparound and backpressure |
| Reset during UART transmission | Return to idle and clean restart |

The mixed tone is generated in the Python model at 0.05 and 0.40 cycles per sample (equivalent to 50 Hz and 400 Hz if the sample rate is 1,000 samples/s). The quantized filter passes the lower component more strongly than the higher one.

### 10.3 HDL testbench process

[sim/testbench.sv](sim/testbench.sv) drives the FIR inputs on falling edges, then checks output validity and the full 24-bit value after rising edges. The testbench includes two additional board instances: one with normal sample period 27,000 cycles and one with period 1, intentionally requesting samples faster than UART can transmit.

Rather than just inspecting internal UART registers, each serial checker detects TX start bits, samples data bits at an independent 115200-baud period, checks stop bits and reconstructs each 24-bit word. It compares those words against the golden file. Each instance also interrupts a transmission with reset and validates the restarted stream.

A mismatch triggers a fatal error with cycle or sample information. The combined simulation succeeds only after all three test sequences finish, and the Python runner additionally requires the exact `ALL TESTS PASSED` marker.

### 10.4 Saved results

The checked-in [simulation log](sim/verified_run.txt) records an Icarus Verilog WebAssembly run on December 8, 2026:

```text
CORE PASS: 771 cycles, 457 valid outputs
UART PASS: period=1, 260 signed 24-bit words
UART PASS: period=27000, 260 signed 24-bit words
ALL TESTS PASSED
```

The original host-side test also verified that the capture script reconstructed 512 signed words from partial serial reads and produced the expected CSV using generated bytes. That exercise verifies host decoding, not physical UART reception.

Simulation checks functional behavior and the expected serial timing under the modeled clock. It does not substitute for synthesis, routed timing analysis or a board capture.

## 11. Running the simulation

Clone or download this repository and open a terminal in the folder containing this README:

```sh
git clone https://github.com/Vignesh-blip-dot/FIR-TangNano20K.git
cd FIR-TangNano20K
```

### Option A — Python 3 and native Icarus Verilog

Install Python 3 and Icarus Verilog. Ensure the `iverilog` and `vvp` executables are available on PATH.

```sh
python tools/fir_design.py
python tools/verify.py --sim icarus
```

The runner creates vectors, compiles the Verilog and SystemVerilog files, executes the simulation and checks the pass marker.

### Option B — Windows without native Icarus

Install Python 3 and Node.js 22 or later:

```sh
python tools/fir_design.py
python tools/verify.py --sim wasm
```

The first run retrieves four simulator files from a pinned VeriSim commit and verifies their SHA-256 hashes. Later runs reuse the local cache. The WebAssembly simulator may display a dynamic-link warning about `system.vpi` because its system tasks are statically linked. Use the final pass marker to confirm completion.

### Option C — Vivado XSim

If a working Vivado simulator installation is available, the same functional RTL can be simulated through XSim:

```powershell
python tools/verify.py --sim xsim --vivado-bin "D:\Vivado\2025.2\Vivado\bin"
```

Adjust the installation path. The original Windows test machine's bundled XSim compiler/runtime did not complete this route; the saved passing run uses Icarus WebAssembly. Vivado is not the implementation tool for this Gowin FPGA.

For waveform debugging, a VCD dump can be added to the SystemVerilog testbench and opened in a viewer such as GTKWave; the current testbench is self-checking and does not generate a VCD by default. Start by inspecting `sample_valid`, `tap_valid`, `product_valid`, `valid_out`, history, products, output and UART TX.

## 12. Building and programming the FPGA

### 12.1 Required hardware and software

- Sipeed Tang Nano 20K FPGA development board.
- USB-C data cable and computer.
- Gowin EDA and Gowin Programmer.
- Python 3 and pyserial for physical verification.

### 12.2 Open the Gowin project

1. Open [FIR_TangNano20K.gprj](FIR_TangNano20K.gprj) in Gowin EDA.
2. Confirm the exact device: **GW2AR-LV18QN88C8/I7**, family **GW2AR-18C**.
3. Ensure `board_top` is the synthesis top.
4. Ensure the source and constraint files are enabled.
5. In project configuration, enable **Use MODE as regular IO** so S1 on pin 88 can act as reset after configuration.

### 12.3 What happens during FPGA implementation?

| Step | What the tool does |
| --- | --- |
| RTL elaboration | Expands the modules and generate loops, resolves wires and parameters |
| Synthesis | Translates described logic into a technology-mapped netlist |
| Place | Assigns registers, logic and other resources to physical FPGA locations |
| Route | Connects placed resources with physical interconnect |
| Timing analysis | Checks setup/hold requirements against the clock constraints |
| Bitstream generation | Encodes the FPGA's configuration resources into a programming file |

Run **Synthesize**, **Place & Route**, then **Generate Bitstream**. Check reports for warnings, resource utilization, unconstrained paths and setup/hold results before treating the design as hardware ready.

Alternatively, from a Gowin shell in the repository root:

```sh
gw_sh build.tcl
```

[build.tcl](build.tcl) opens the project, sets the top to `board_top`, enables the MODE pin as GPIO and runs the implementation flow.

### 12.4 Program the physical board

1. Connect the Tang Nano 20K using a USB-C data cable.
2. Open Gowin Programmer and select the Tang Nano 20K programming cable/device.
3. Choose the generated `.fs` file from `impl/pnr/`.
4. Select **SRAM Program** for a temporary test.
5. Program the FPGA. Expect LED0 to change state about every half second.
6. Close any open serial terminal before running the Python capture program.

SRAM programming is volatile: removing power loses the loaded design. The bitstream is a hardware configuration, not software instructions being executed sequentially on a CPU.

## 13. Physical testing and visualization

### 13.1 Capture and compare live output

Install pyserial and identify the UART port:

```sh
python -m pip install pyserial
python -m serial.tools.list_ports -v
```

On Windows, replace COM6 with the actual port. On Linux, use the serial device path reported by the port listing.

```sh
python tools/capture.py COM6 --count 512 --csv capture.csv
```

Follow the program's synchronization prompt:

1. Hold the board's S1 reset button down.
2. While continuing to hold S1, press Enter on the PC.
3. The script clears stale serial bytes.
4. Release S1. The board restarts its sawtooth at zero.
5. Python reads exactly three bytes per sample, converts them into a signed integer, records the result and compares it with the independent FIR model.

The first five raw results should be 0, 0, 1, 4, 12.

An expected successful physical run prints:

```text
PASS: 512 FPGA results matched. Saved capture.csv
```

The script stops at the first incorrect result or a serial timeout. This is a stronger check than observing LED activity or receiving arbitrary serial bytes.

### 13.2 CSV meaning

| Column | Meaning |
| --- | --- |
| `index` | Accepted sample number since reset |
| `input` | The independently reconstructed sawtooth value |
| `raw_received` | Signed 24-bit result decoded from UART |
| `raw_expected` | Golden Python convolution result |
| `scaled` | Received result divided by 128, in input-sample units |

The `input` column is reconstructed from the known stimulus, not received separately from the board. `raw_received` and `raw_expected` should match exactly.

### 13.3 Plot the results

Once a successful capture.csv exists, the following optional Python snippet displays the input and both the expected and received filtered waveforms. Install Matplotlib with `python -m pip install matplotlib`. Run from the directory with your capture file.

```python
import csv
import matplotlib.pyplot as plt

with open("capture.csv", newline="") as f:
    rows = list(csv.DictReader(f))

n = [int(r["index"]) for r in rows]
x = [int(r["input"]) for r in rows]
expected = [int(r["raw_expected"]) / 128 for r in rows]
received = [int(r["raw_received"]) / 128 for r in rows]

plt.plot(n, x, label="Input", alpha=0.6)
plt.plot(n, expected, label="Python FIR")
plt.plot(n, received, "--", label="FPGA FIR")
plt.xlabel("Sample index")
plt.ylabel("Amplitude")
plt.grid()
plt.legend()
plt.show()
```

The low-pass filter smooths the sharp sawtooth rollover; the expected and FPGA plots should overlap. The sawtooth fundamental is approximately 3.91 Hz at the nominal sample rate (1000/256), with harmonics which the low-pass filter attenuates. Startup and phase delay are normal filter properties.

An oscilloscope can also inspect the TX signal at an accessible, schematic-verified point if appropriate: UART idle should be high, and a bit period is about 8.67 µs. Connect its reference ground to the board ground and use a suitable high-impedance probe. This confirms electrical signaling, but the digital filter's numerical correctness is established by comparing captured results.

## 14. Performance, limitations and future improvements

### 14.1 What the architecture can theoretically achieve

| Metric | Nominal or calculated value |
| --- | --- |
| Core clock period | 37.037 ns |
| Core input-to-output latency | 2 clock periods, approximately 74.1 ns |
| Core steady-state throughput | One accepted sample/result per clock |
| Core theoretical throughput at 27 MHz | 27 million samples/s |
| Board stimulus | 1,000 samples/s nominal |
| UART payload | 3 bytes/result, 30 serial bits/result including framing |
| Serial ideal upper bound at 115200 baud | 3,840 words/s, excluding handoff overhead |
| UART transmission time at divider setting | 260 µs/result |
| Filter passband group delay | 7.5 accepted samples |
| Post-route maximum clock, slack and utilization | Not yet established by the saved evidence |
| Measured speedup and power consumption | Not benchmarked in the checked-in results |

The core's potential throughput is not the demonstrated end-to-end serial throughput. UART and the deliberately slower sample scheduler limit the current demonstration. The 27 MHz core rate is an architectural calculation at the target clock, conditional on successful timing closure, not a measured maximum operating frequency.

### 14.2 Why dedicated hardware?

All tap products can operate concurrently, and the adder tree reduces the critical depth compared with a serial accumulation of 16 products. A simple sequential software implementation normally performs multiple multiply/add operations per result, whereas this pipeline can accept another sample each clock. However, an actual speedup claim over a CPU needs a controlled benchmark using the same data and arithmetic.

### 14.3 Current limitations

- The demo uses internal test samples rather than a live analog or external digital sensor.
- Coefficients are fixed at synthesis time; there is no runtime coefficient programming.
- No AXI, DMA, external UART RX, ADC, DAC, packet framing, checksum or general input FIFO is implemented.
- The demo prioritizes correct sample flow over a guaranteed fixed sample interval when UART is saturated.
- The 16-tap low-pass design has limited selectivity and frequency-dependent stopband rejection.
- Physical capture, resource utilization, timing slack and performance comparison require recorded experiments.

### 14.4 Logical next steps

| Extension | Why it matters |
| --- | --- |
| Record a real 512-word capture and plot | End-to-end physical correctness |
| Save Gowin post-route reports | Document LUT, register, DSP and timing results |
| Add real input samples through an interface | Turn the demonstration into a reusable processing subsystem |
| Add UART framing / FIFO | Improve resynchronization and decouple filtering from serial throughput |
| Exploit symmetric coefficients | Pair input samples before multiplication to reduce logical multiplier count |
| Parameterize taps, sample width and coefficients | Support different FIR configurations |
| Compare parallel, folded and symmetric architectures | Investigate area, latency and throughput trade-offs |
| Add an additional FPGA target | Demonstrate portability while maintaining board-specific constraints |

These are proposed extensions, not features already implemented.

## 15. Troubleshooting

| Symptom | What to check |
| --- | --- |
| `iverilog` or `vvp` not found | Install Icarus, configure PATH, or use the WebAssembly option |
| Missing vectors | Run through `tools/verify.py`, which generates reference files and sets the working directory |
| Simulation mismatch | Read the first failing cycle; check reset, valid pipeline, coefficient order and signed widths |
| Gowin compile error | Confirm the device and `board_top` selection |
| Implementation fails timing | Inspect reported critical paths and verify the system clock constraint |
| S1 does not reset | Confirm the MODE-as-GPIO configuration and pin 88 mapping |
| LED0 does not toggle | Check programming success, clock, reset and sample scheduler |
| UART port not found | Use a USB data cable and check board enumeration and serial drivers |
| Port access denied | Close other terminals and confirm the correct port and permissions |
| UART produces unreadable text | Expected for binary output; use the capture script rather than a text terminal |
| Timeouts | Confirm UART port, pin 69 TX mapping, bitstream and release S1 after synchronization |
| Incorrect words from the first sample | Hold S1 while pressing Enter to flush stale bytes, then release it; verify baud and byte order |
| Negative values decode incorrectly | Use signed little-endian 24-bit conversion, not unsigned integers |

Debug one layer at a time: verify simulation, FPGA programming, clock/reset, heartbeat, UART signaling, byte decoding, and numerical comparison. Do not change multiple unrelated layers before identifying which one fails.

## 16. Learning recap and interview questions

By studying this project, you should be able to explain the connection between a DSP equation, fixed-point numerical representation, RTL, digital hardware and communication with a PC.

| Question | Answer |
| --- | --- |
| What is an FIR tap? | One delayed input multiplied by its coefficient. |
| Why 16 taps but order 15? | The oldest input is delayed by 15 sample periods. |
| Why use a shift register? | Convolution needs the current and previous input samples. |
| Why fixed-point coefficients? | Efficient deterministic integer arithmetic with an implied binary point. |
| Why divide the raw result by 128? | The coefficients have seven fractional bits. |
| Why use 16-bit products? | Full 8-bit signed by 8-bit signed multiplication requires up to 16 bits. |
| Why a balanced adder tree? | Reduces combinational addition depth relative to a long serial chain. |
| Why pipeline the FIR? | Allows multiple sample calculations to overlap and increases throughput. |
| What is the role of valid signals? | They identify which clock cycles carry meaningful samples and results. |
| Does a bubble shift the history? | No. History advances only when the sample is accepted. |
| Why is the UART rate lower than core throughput? | UART serializes bits sequentially; the core processes tap products in parallel. |
| Why is a golden reference necessary? | It validates results against independent mathematical behavior instead of relying on visual inspection. |
| Has RTL simulation alone proved the physical implementation? | No. Timing closure, programming and hardware capture must still be established. |

The recommended learning order is: reproduce the coefficients → calculate a few results by hand → study the Python model → read the shift register and multiplier → follow the adder tree and valid pipeline → run the self-checking simulation → understand the UART wrapper → implement on the FPGA → compare the physical output.

**End-to-end takeaway:** the FPGA accepts digital samples, remembers their history, applies 16 fixed-point weights, adds the products, registers the result, serializes it, and the computer independently verifies every output. The same FIR core can be reused in a larger signal-processing system with a suitable input and output interface.
