# The AN5165 demo hardware, from the wires up

This page describes the hardware in Microchip's AN5165 demo (a UART-driven
FIR filter followed by a 256-point FFT on a PolarFire SoC Discovery Kit) in
enough detail that you can write a new application, a Verilog replacement or a
standalone simulator without reading the Python in this repository.

The following tags indicate how each fact is known:

- readable in the Verilog or Libero TCL that ships with the app note, tag **[RTL]**.
- measured on a real board, usually bit for bit, tag **[HW]**.
- taken from a CoreFIR_PF or CoreFFT user guide (and inferred where the text says so), tag **[IP]**.

Both IP cores are encrypted, so every fact about their arithmetic carries the tag [HW]. The Python
models `../CoreIP/model/corefft.py` and `../AN5165.py/driver/an5165/dsp.py` implement what this page states, and
the vectors in `../CoreIP/test/data/` and `../AN5165.py/driver/tests/data/` prove it. This folder holds a
SystemVerilog rewrite of the control logic, which is tested against those same Python models and
against simulation models of the closed cores (`../CoreIP/model/`). The folder `../CoreIP/` holds
synthesizable SystemVerilog versions of the UART, FIR and FFT cores.

## 1. What the design does

```
host ──UART──> COREUART ──> UART_IF ──┬─> PF_COEF_BUF  (64 coefficients)
                              ^       └─> PF_FIR_IN_BUF (1024 samples)
                              │                │
             FILTERCONTROL_FSM (sequencer) ────┤
                                               v
                               COREFIR_PF  (127 taps, symmetric)
                                  │ FIRO[29:14]
                    ┌─────────────┴──────────────┐
                    v                            v
            PF_FIR_OUT_BUF (1024)          COREFFT (256 points)
                    │                            │ DATAO_RE / DATAO_IM
                    │                            v
                    │                  PF_FFT_RE_BUF, PF_FFT_IM_BUF (256 each)
                    └──────────────┬─────────────┘
                                   v
                   UART_IF ──> COREUART ──UART──> host
```

You send 64 filter coefficients and 1024 samples. The board filters the
samples, runs one 256-point FFT on part of the filtered stream, and sends back
the 1024 filtered samples, then 256 real FFT values, then 256 imaginary FFT
values. Everything is 16-bit two's-complement integers with no binary point.

The Libero scripts target the MPFS095T-1FCSG325I (the Discovery Kit carries the -1FCSG325E) and build
with Libero SoC 2024.1. The top module is `top`, which wraps `PFSOC_DSP_FLOW_TOP`. [RTL]

## 2. Clocks, reset and pins

| Signal | Value | Source |
|---|---|---|
| Reference clock `REF_CLK_0` | pin R18, 50 MHz | [RTL] PF_CCC `PLL_IN_FREQ_0:50` |
| Fabric clock `CLK` | 200 MHz (`GL0_0`, `OUT0_FABCLK_0`) | [RTL] PF_CCC `GL0_0_OUT_FREQ:200` |
| `SLOWCLK` | 25 MHz (`GL1_0`, `OUT1_FABCLK_0`) | [RTL] PF_CCC `GL1_0_OUT_FREQ:25`; wired only to CoreFFT |
| UART | 115200 baud, 8N1, no parity, no flow control | [RTL] below, [HW] |
| UART RX / TX pins | W21 / Y21 | [RTL] `io_constraints.pdc` |
| Reset switch | pin T19, `switch_i` | [RTL] `io_constraints.pdc` |

The UART divisor is consistent with a 200 MHz fabric clock, provided that the divider formula below is
right. The formula comes from memory, not from the COREUART datasheet. `top.tcl` ties `BAUD_VAL` to
107 and `BAUD_VAL_FRACTION` to 4. With the fractional divider of COREUART that gives
107 + 1 + 4/8 = 108.5, and 200 MHz / (16 x 108.5) is 115207 baud. A 250 MHz clock would need a divisor
near 135.7. [RTL]

The files of the app note disagree about the rate. The simulation testbench (`src_stimulus/top.v`,
dated May 2023) uses a 4 ns clock and a 32 ns slow clock, which is 250 MHz and 31.25 MHz, the same
8:1 ratio as 200 and 25. The PLL configuration (`PF_CCC_C0.tcl`, October 2023) and the programming job
(March 2024) are later and give 200 MHz. The constraint script derives its timing from the PLL
configuration and adds no clock constraint of its own. The `DIV` fields of the PLL (4 and 41) give
both declared outputs under none of the divider formulas tried, so the arithmetic of the PLL is
unchecked.

The FIR takes one sample per `CLK`, so the hardware's own sample interval is
one fabric clock (5 ns at 200 MHz). The sampling frequency you type into a
host GUI is only a label for designing filters and drawing axes; the board
never sees it.

Two things reset the design. `CORERESET_PF_C0` releases the fabric once the PLL locks and device
initialisation finishes, and the switch on `switch_i` resets it again. The switch signal goes through
`Debounce` (a 2-flop synchroniser and a counter that needs the input to hold still for 4096 clocks),
which produces a two-clock pulse that is inverted into `EXT_RST_N`. That pulse resets the whole DSP
design, including the UART state machine. [RTL]

## 3. The wire protocol

The protocol is one connection followed by any number of runs. Each word is 16-bit two's complement
and **big-endian** (high byte first). The protocol has no lengths, checksums or timeouts, and the byte
counts below are the only framing. [RTL] [HW]

| Step | Direction | Bytes |
|---|---|---|
| Connect, once after reset | host sends `9` (0x39) | 1 |
| | board sends `F` (0x46) | 1 |
| Start a run | host sends `h` (0x68) | 1 |
| | board sends `a` (0x61) | 1 |
| Coefficients | host sends 64 words | 128 |
| | board sends `r` (0x72) | 1 |
| Samples | host sends 1024 words | 2048 |
| | board sends `i` (0x69) | 1 |
| Results (no handshake byte) | board sends 1024 + 256 + 256 words: FIR output, FFT real, FFT imaginary | 3072 |

After the 3072 result bytes the board waits for the next `h`.

A client needs to know six behaviours:

- **Connect works once per reset.** After it succeeds, the state machine only listens for `h`. It
  ignores a second `9` and sends no reply, so a client that always connects first times out until you
  reset the board. An `h` still works, and the board answers `a`. [RTL: `UART_IF.v` states
  `UART_HS_0` and `UART_IC`] [HW]
- **The board consumes and ignores wrong bytes at a handshake.** It reads and discards any byte that
  is not the expected one, and the state machine stays put. [RTL]
- **A half-finished run stays half-finished.** If you stop after `h`, the board keeps waiting for
  coefficients, and your next `h` becomes coefficient data. You finish the run (send the remaining
  bytes and read the results) to resync. [HW]
- **The counts end one word late.** The coefficient counter starts at 0xFF and pre-increments, and its
  end test (`== 0x3E`) reads the old value, so the state machine moves on after the 64th word, not the
  63rd. The sample counter starts at 0x7FF and ends the same way after the 1024th word. [RTL] [HW]
- **The read address sets the result order.** The address runs 0x000 to 0x5FF. Addresses 0x000 to
  0x3FF read `PF_FIR_OUT_BUF`, address bit 10 with bit 8 clear reads `PF_FFT_RE_BUF` (low 8 bits as the
  index), and bit 10 with bit 8 set reads `PF_FFT_IM_BUF`. [RTL]
- **Transfers dominate the timing.** The fabric work takes about 1100 clocks (5.5 µs), and roughly
  5.3 kB at 11.5 kB/s takes about 0.46 s per run. [RTL]

`UART_IF` drives the parallel interface of COREUART: it reads a received byte when `RXRDY` is high and
pulses `OEN` low, and it sends a byte by putting it on `DATA_OUT` when `TXRDY` is high and pulsing
`WEN` low. A replacement only has to honour the byte stream above.

## 4. Memories

Each of the five buffers is a `PF_TPSRAM` simple dual-port RAM, 16 bits wide, with one clock and
registered read data (one clock of read latency). [RTL]

| Instance | Depth | Written by | Read by |
|---|---|---|---|
| `PF_COEF_BUF` | 128 (64 used) | UART_IF, addresses 0 to 63 in arrival order | sequencer, addresses 63 down to 0 |
| `PF_FIR_IN_BUF` | 1024 | UART_IF, addresses 0 to 1023 in arrival order | sequencer, address = `FIR_WR_ADDR` |
| `PF_FIR_OUT_BUF` | 1024 | sequencer, address = `FIR_WR_ADDR`, data = `FIRO[29:14]` | UART_IF |
| `PF_FFT_RE_BUF` | 256 | sequencer, address `FFT_WADDR`, data `DATAO_RE` | UART_IF |
| `PF_FFT_IM_BUF` | 256 | sequencer, address `FFT_WADDR`, data `DATAO_IM` | UART_IF |

## 5. The sequencer (`FILTER_CONTROL_FSM.v`)

The sequencer starts when `UART_IF` raises `SEL`, which happens when the 1024th sample is written, and
it runs four phases. [RTL]

1. **Coefficients.** `COEF_RADDR` counts 63 down to 0 with `COEF_RD_ENABLE`
   high. `COEF_I_VALID` follows `COEF_RD_ENABLE` one clock later. Then
   `COEF_ON` pulses for one clock to tell the FIR the load is complete. So the
   FIR receives coefficients in the order `c[63], c[62], ..., c[0]`.
2. **Streaming.** `FIR_WR_ENABLE` goes high and `FIR_WR_ADDR` counts 0 to 1023,
   one per clock. At each address the sequencer reads input sample `n` from
   `PF_FIR_IN_BUF` and writes the FIR's current output to `PF_FIR_OUT_BUF`
   address `n`. `DATA_I_VALID` is `FIR_WR_ENABLE` delayed one clock. The FIR
   output at address `n` belongs to input `n - 47`: that is the measured
   47-sample latency.
3. **FFT window.** `FFT_I_VALID` goes high one clock after `FIR_WR_ADDR` equals
   127, so its first valid cycle is the one with `FIR_WR_ADDR` = 128. It stays
   high until streaming ends. CoreFFT's real input is the live `FIRO[29:14]`
   (the same bits that go into `PF_FIR_OUT_BUF`) and its imaginary input is
   tied to 0, so the FFT's first frame is `fir_out[128:384]`.
4. **FFT capture.** After streaming the sequencer waits for CoreFFT's
   `OUTP_READY` (called `FFT_START`). It sets `FFT_WR_ENABLE`, then writes
   `DATAO_RE` and `DATAO_IM` to `FFT_WADDR` = 0 to 255, one per clock, and sets
   `FILTER_COMPLETE`. `READ_OUTP` is tied high, so CoreFFT streams its output
   without being asked. `DATAO_VALID`, `BUF_READY` and `PONG` are unused.

CoreFFT keeps accepting valid samples after its first 256, but the sequencer
only stores the first frame's output. You can ignore later frames. [HW]

## 6. COREFIR_PF: the filter

The configuration is 127 taps, symmetric coefficients, 16-bit signed data and coefficients, a 48-bit
`FIRO` and `CFG_ARCH` 1. [RTL] (`COREFIR_PF_C0.tcl`, generated with CoreFIR_PF 3.0.121.)

The arithmetic is as follows. Let `h[t]`, `t` = 0 to 126, be the 127 taps, and `x[j]` the sample
stream. The full-precision output for output index `m` is

```
S[m] = sum over t of  h[t] * x[m - 47 - t]        (up to 39 bits)
fir_out[m] = bits 29..14 of S[m], as a 16-bit two's-complement number
```

[HW] For `j < 0`, `x[j]` is a last sample of the previous run (see below).

- **Coefficient mapping.** The wire carries `c[0..63]`. Then `h[t] = c[t]` for
  `t` <= 63 and `h[t] = c[126 - t]` for `t` >= 63, so `c[63]` is the centre tap
  and the filter is symmetric. A coefficient sent at wire index `k` therefore
  affects output indices `47 + k` and `47 + 126 - k` for an impulse input. [HW]
- **Slice, not saturate.** `fir_out` is bits 29 to 14 of the sum. A sum outside
  the int16 range after the shift wraps around: a centre tap of 32767 with a
  sample of 30000 returns -5538, not 32767. Right-shifting by 14 is a floor
  shift, with no rounding. [RTL] [HW]
- **Identity filter.** A centre tap of 16384 (1.0 with a scale of 2^14) and
  every other coefficient zero gives `fir_out[m] = x[m - 110]`. [HW]
- **State persists between runs.** The delay line is not cleared. Output
  indices below 173 (= 47 + 126) depend on the last samples of the previous
  run, which behave as `x[-1], x[-2], ...`. Your first run after reset has
  zero or unknown history; zero matched every case tested. [HW]
- **The first 47 outputs are not a clean FIR output.** They hold the previous
  run's pipeline tail. The first 9 outputs repeat a single held value, the
  value that appears at index 8. If the coefficients did not change they match
  the previous run's own tail exactly; if they changed, old and new
  coefficients mix. Nothing below index 128 reaches the FFT, so you do not
  need to reproduce this. [HW]

## 7. COREFFT: the 256-point FFT

The configuration is 256 points, 16-bit data, `DATA_BITS` 18, `TWID_BITS` 18, forward transform,
natural-order output, `SCALE_ON` true with `SCALE_SCH` 255, `SCALE_EXP_ON` false, `CFG_ARCH` 1 and
`MEMBUF` 1. [RTL] (`COREFFT_C0.tcl`, generated with CoreFFT 8.0.107.) The configuration lists 18-bit
data and twiddles and a fixed scaling schedule, but the block behaves as described below, with 16-bit
data and twiddles and a data-dependent scaling rule. Trust the behaviour. [HW]

### 7.1 Algorithm

The FFT is radix-2 and decimation-in-time, with 8 stages. The arrays `re` and `im` hold 256 integer
values each, and the values always fit in int16.

```
x = bit_reverse(window)               # index bits reversed: 8-bit
for s in 1..8:
    L     = 2**14 if s == 1 else 2**13
    scale = 1 if any re[i] or im[i] is outside [-L, L-1] else 0
    h     = 2**(s-1)                  # 1, 2, 4, ... 128
    for each block of 2h entries, for i in 0..h-1:
        a = x[b+i]
        c = x[b+i+h]
        k = i * (256 // (2*h))        # twiddle index
        P = c * W[k]                  # exact complex product, no rounding
        sh = 15 + scale
        t  = (P + 2**(sh-1)) >> sh    # per component, floor shift of the sum
        a  = a >> scale               # per component, floor shift
        x[b+i]   = a + t
        x[b+i+h] = a - t
result[k] = x[k]                      # natural order after 8 stages
```

The complex product is `P.re = c.re*W.re - c.im*W.im` and
`P.im = c.re*W.im + c.im*W.re`. The shift of `P` rounds half up, because the
`+ 2**(sh-1)` is added before the floor shift. Adds and subtracts are exact.

### 7.2 Twiddles

Each twiddle `W[k] = (round(32767 * cos(2*pi*k/256)), -round(32767 * sin(2*pi*k/256)))`, for `k` = 0
to 127, is a Q15 value with a scale of 2^15 - 1, not 2^15, rounded to nearest as usual. These spot
values (real, imaginary) show the table:

| k | W[k] |
|---|---|
| 0 | 32767, 0 |
| 1 | 32757, -804 |
| 2 | 32728, -1608 |
| 16 | 30273, -12539 |
| 32 | 23170, -23170 |
| 48 | 12539, -30273 |
| 64 | 0, -32767 |
| 96 | -23170, -23170 |
| 127 | -32757, -804 |

Both components fit a signed 16-bit multiplier input.

### 7.3 Scaling

The scaling decision is block-wide, and the hardware makes it before each stage from the whole input
of that stage. It looks at each real and imaginary component separately (not the sum or the
magnitude). The range test is two's complement, so it is asymmetric: -8192
does not scale at stages 2 to 8 but +8192 does, and -16384 does not scale at
stage 1 but +16384 does. [HW]

The scale does not change `c` before the multiply. A scaling stage floors `a`
by one bit and shifts the exact product by one more bit, so the product is
rounded once. In hardware you can make the decision for stage `s + 1` while
writing stage `s`'s outputs, and for stage 1 while loading the input.

### 7.4 Input and output

- **The input is 256 real int16 values.** The imaginary input is tied to 0, so the model is checked
  only with real input. Every value from -32768 to 32767 is fine.
- **The sequencer stores the output rotated by one bin.** It writes the output stream of the hardware
  to addresses 0 to 255 so that `stored[i]` is FFT bin `(i + 1) mod 256`, and DC (`X[0]`) is the last
  value stored, at index 255. [HW]
- **Each stored value is scaled.** It equals the true FFT divided by `2**n`, where `n` (0 to 8) is the
  number of stages that scaled. The board never reports `n`, so you work it out from the input with the
  rule above. [HW]
- **The result fits in int16.** The final values always do.

### 7.5 What a Verilog version has to do

You need a 256 x 16-bit memory pair for `re` and `im` (ping-pong or in place),
one 16 x 16 complex multiplier (four multiplies, or three with the usual
trick, giving the exact 33-bit sums before the shift), a 128-entry ROM of the
twiddles above, a bit-reversed load, an 8-pass loop, and a peak detector that
raises `scale` for the next pass if any stored component leaves the range for
that stage. The `OUTP_READY` and valid handshake and the output order are up to you. The requirement is that the
256 stored words equal the results that sections 7.1 to 7.4 define.

## 8. Checking a design against the board

`../CoreIP/test/data/corefft_golden.npz` holds 303 hardware vectors (a 256-sample
window with the board's `re` and `im` results in UART order). They cover single
impulses at many offsets and amplitudes, DC and amplitude sweeps, stage
threshold boundaries at every stage, positive and negative extremes, random and
structured signals, and signals chosen so that a sum or magnitude test would
disagree with the real rule. `../AN5165.py/driver/tests/data/fir_fft_sequence.npz` holds 14
realistic filter-and-signal runs with previous-run history, for the whole chain.

`python probes/replay_corefft_golden.py ftdi://0x1514:0x2008/4` (run in `../AN5165.py/driver/`) replays them
on a real board. `pytest AN5165.py/driver/tests/test_reference_model.py` checks the model against them
without hardware.

## 9. The host side

The host side lives in `../AN5165.py/driver/an5165/` (`corefft.py` is in `../CoreIP/model/`):

| Module | What it gives you |
|---|---|
| `protocol.py` | `AN5165Link(conn)`: `connect()` and `run(coeffs, samples)` returning `(fir, fft_re, fft_im)`. `open_serial(port)` opens a device path or a `ftdi://` URL. |
| `dsp.py` | `design_filter`, `generate_signal`, `quantize`/`dequantize`, `frequency_response`, `fft_magnitude`, `reference_fft`, `reference_fir_fft` (the model of the whole chain). |
| `corefft.py` | `transform(re, im=None)`, the bit-exact FFT. |
| `mock_fpga.py` | A pty-based fake board for tests. It is stateless, so it does not model the FIR's delay line between runs. |

The driver quantises coefficients and samples with a scale of 2^14 (`SCALE`), so 1.0 is 16384 and the
largest safe amplitude is just under 2.0. The function `design_filter` uses `scipy.signal.firwin` with
a boxcar window for 127 taps and returns the first 64, and `generate_signal` makes a two-tone sine
sum.

On macOS, the FlashPro5 enumerates as `0x1514:0x2008` and no serial driver binds to it, so you reach it
through libusb with `pyftdi` (`ftdi://0x1514:0x2008/4`). Interface 4 carries the UART, and interface 3
is a separate factory test console. The tools are `cli.py` (one run, with a bit-exact check), `gui.py`
(the PySide6 GUI) and the scripts in `probes/`, all in `../AN5165.py/driver/`.

## 10. Rebuilding the firmware

The app note ships a Libero TCL flow (in the folder `TCL_Scripts` of the design files) and a prebuilt
programming job (`Programming_Job/top.job`). `make fetch-microchip` in this folder downloads the design
files into `microchip/` (see README.md), and `make stock-build` rebuilds them. The vectors above come from whatever
firmware the board already carried, because the firmware has not been rebuilt or reprogrammed from
this repository.

To rebuild, run `script.tcl` in Libero SoC 2024.1. It creates the project
(MPFS095T, FCSG325, -1 speed grade, Verilog) and sources, in order:

1. `1_create_design.tcl`: imports `FILTER_CONTROL_FSM.v`, `UART_IF.v` and
   `Debounce.v`, builds each core from `src_components/*.tcl`
   (`PF_CCC_C0`, `COREFFT_C0`, `COREFIR_PF_C0`, `COREUART_C0`,
   `PFSOC_INIT_MONITOR_C0`, the five `PF_TPSRAM` buffers, `CORERESET_PF_C0`),
   then `PFSOC_DSP_FLOW_TOP.tcl` and `top.tcl` for the wiring.
2. `2_constrain_design.tcl`: pin constraints from `io_constraints.pdc` and
   derived timing constraints.
3. `3_sim_flow.tcl`: ModelSim run of `top.v` (a testbench) with `coe_file_*.dat`
   (64 decimal coefficients, one per line) and `data_file.dat` (1024 decimal
   samples, one per line).
4. `4_implement_design.tcl`: synthesis, place and route, timing verification.
5. `5_program_design.tcl`: programming data, an STP bitstream and a `top.job`.

The file `common.tcl` lists the core versions: CoreFFT 8.0.107, CoreFIR_PF 3.0.121, COREUART 5.7.100,
PF_CCC 2.2.220, PF_TPSRAM 1.1.108 and CORERESET_PF 2.3.100.

Each core has its generated parameters in `src_components/*.tcl`. Sections 6 and 7 note the parts of
those files that disagree with measured behaviour.

## 11. Writing your own: what to copy and what to skip

To keep the contract that the host sees, you must match the following:

- The byte protocol in section 3, including that the connect handshake works
  only once per reset if you want existing clients to behave the same. A more
  forgiving design that answers every `9` is compatible with the clients here.
- Coefficient order (`c[63]` centre), the FIR formula in section 6, and the
  16-bit wrap of `FIRO[29:14]`.
- The FFT window `fir_out[128:384]`, the algorithm in section 7, and the stored
  bin order `(i + 1) mod 256`.

You can skip these quirks, which nobody should depend on:

- The first 47 FIR outputs, the held first 9, and the mixing of old and new
  coefficients there.
- FIR history carried from the previous run (if you want a clean design, clear
  the delay line on each run; `reference_fir_fft(..., previous_samples=None)`
  is that behaviour).
- The extra FFT frames after the first.

## 12. Not verified

This page does not verify the following:

- Complex FFT input, because `DATAI_IM` is tied to 0.
- Cycle-exact timing of the sequencer relative to CoreFFT's valid signals.
- The first run after a power-up reset (zero history assumed).
- The 200 MHz fabric clock comes from the PLL configuration in the shipped TCL (the bitstream on your
  board may differ) and from the UART divisor under a divider formula that the datasheet has not
  confirmed. Microchip's own testbench simulates 250 MHz, and nobody has measured the clock with a
  frequency counter.
- The firmware rebuild flow (section 10), which has not been run.

## Appendix: the Libero components in the design

The following components are not on the board. They live in the FPGA and come from the Libero scripts
[RTL]:

| Resource | Where seen | What it is |
|---|---|---|
| PF_CCC_C0 | `PF_CCC_C0.tcl` | PLL and clock conditioning: reference 50 MHz, outputs declared as 200 MHz (`CLK`) and 25 MHz (`SLOWCLK`) |
| COREUART_C0 | `COREUART_C0.tcl` | UART, 115,200 baud from `BAUD_VAL` 107 and fraction 4 |
| COREFIR_PF_C0 | `COREFIR_PF_C0.tcl` | 127-tap symmetric FIR, 16-bit, 48-bit output |
| COREFFT_C0 | `COREFFT_C0.tcl` | 256-point FFT, 16-bit |
| PF_TPSRAM x5 | `PF_*_BUF.tcl` | block RAMs for the coefficient, input, output and FFT buffers |
| CORERESET_PF_C0 | `CORERESET_PF_C0.tcl` | reset sequencing (waits for PLL lock and device initialisation) |
| PFSOC_INIT_MONITOR_C0 | `PFSOC_INIT_MONITOR_C0.tcl` | reports device initialisation; has settings for banks 0, 1, 7 and 8 |
| CLKINT, INV | `top.tcl` | a clock buffer and an inverter |

This page and `../CoreIP/` describe the UART, FIR and FFT in detail.
