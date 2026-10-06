# CoreIP: synthesizable clones of Microchip's cores

This directory holds SystemVerilog versions of the three closed Microchip cores
that the AN5165 demo uses: **CoreUART**, **CoreFIR_PF** and **CoreFFT**. They
are written to synthesize for any FPGA and to simulate under Verilator. With
the control logic in `../AN5165/HDL/` and `../AN5165/HDL/clones/` they make a complete copy of the
demo that needs no vendor IP.

`../AN5165/DemoHardware.md` is the specification: each core's source file says which
section it implements. The cores reproduce the behaviour measured on a real
board, bit for bit, as that document describes.

## Files

| File | What it is |
|---|---|
| `core_fft.sv` | 256-point FFT, 16-bit, conditional block scaling, one butterfly per clock |
| `core_fft_twiddle_rom.sv` | The 128-entry twiddle table (generated, do not edit) |
| `core_fir.sv` | 127-tap symmetric FIR, 16-bit data and coefficients, 48-bit output |
| `core_uart.sv` | UART with COREUART's parallel interface |
| `core_ram_sdp.sv` | Simple dual-port RAM that infers block RAM |
| `compat/COREUART_C0.sv`, `COREFIR_PF_C0.sv`, `COREFFT_C0.sv` | Wrappers with Libero's module and port names |
| `model/` | Bit-exact Python model of the FFT (`corefft.py`) and behavioural SystemVerilog models of the three cores, with Libero's names |
| `tools/generate_twiddle_rom.py` | Regenerates the twiddle ROM from `model/corefft.py` |
| `test/` | Testbenches, the test vectors captured from the board (`test/data/`) and the driver `run_core_tests.py` |

The `compat/` wrappers let `../AN5165/HDL/PFSOC_DSP_FLOW_TOP.sv` use these cores
unchanged, in place of the behavioural models in `model/`. The demo's RAM buffers and the whole-design
top (`dsp_demo_top.sv`) are in `../AN5165/HDL/clones/`.

## The cores

### `core_fft`

| Port | |
|---|---|
| `sample_re_i`, `sample_im_i`, `sample_valid_i` | Samples in. Only the first 256 valid samples count. |
| `accepting_samples_o` | High while it takes samples. |
| `bin_re_o`, `bin_im_o`, `output_ready_o` | Bins out. Bin 0 is on the outputs in the first clock `output_ready_o` is high; then bins 1 to 255, then bin 0 again, one per clock. |
| parameter `OutputClocks` | How long `output_ready_o` stays high (default 512; at least 257). |

It stores the samples in bit-reversed order in two RAM banks split by address
parity, then runs 8 radix-2 stages in place at one butterfly per clock. Before
each stage it scales by 1/2 when any component of the stage's input leaves
the two's-complement range (../AN5165/DemoHardware.md section 7.3). Output starts 1066 clocks
after the last input. The AN5165 sequencer only starts waiting for output 641
clocks after the FFT's last input (it streams the other 640 FIR output words
first, `../AN5165/HDL/FILTER_CONTROL_FSM.sv`), so output must start no sooner than that;
the test checks it.

### `core_fir`

| Port | |
|---|---|
| `coefficient_valid_i`, `coefficient_i`, `apply_coefficients_i` | Load 64 coefficients, centre tap first, then pulse apply. |
| `sample_valid_i`, `sample_i` | Samples in. |
| `result_o` | 48-bit sum `h[t] * x[count - 46 - t]` (../AN5165/DemoHardware.md section 6). |

It uses 64 multipliers (the symmetric taps share one) and an 8-stage pipeline
that advances only on `sample_valid_i`, so the delay line keeps the previous
run's samples between runs, as the real core does. For 8 valid samples after
the coefficients change, the result mixes old and new coefficients; the
AN5165 design never reads those samples.

### `core_uart`

| Port | |
|---|---|
| `bit_clocks_i` | Clocks per serial bit: `16 * (BAUD_VAL + 1) + 2 * BAUD_VAL_FRACTION`. 1736 gives 115,207 baud at 200 MHz. |
| `serial_rx_i`, `serial_tx_o` | The serial lines (8N1). |
| `rx_data_o`, `rx_ready_o`, `read_strobe_ni` | Received byte, ready flag and the active-low read strobe. |
| `tx_data_i`, `tx_ready_o`, `write_strobe_ni` | Byte to send, ready flag and the active-low write strobe. |
| parameters `HoldingRegister`, `RxClearClocks`, `TxAcceptClocks` | The response timing; the defaults take 3 clocks. |

The original AN5165 control logic needs the UART to respond in at least 2
clocks. The rewrite in `../AN5165/HDL/` works with any response time.

## Using them on another FPGA

For a complete design with two UART pins, give your tools these files and set
`dsp_demo_top` as the top module:

- from this directory: `core_ram_sdp.sv`, `core_fft_twiddle_rom.sv`,
  `core_fft.sv`, `core_fir.sv`, `core_uart.sv`, and `compat/*.sv` except
  `COREUART_C0.sv` (which the demo top does not use);
- from `../AN5165/HDL/`: `clones/dsp_demo_top.sv`, `clones/PF_BUFFERS.sv`,
  `PFSOC_DSP_FLOW_TOP.sv`, `UART_IF.sv`, `UART_BYTE_RECEIVER.sv`,
  `UART_BYTE_SENDER.sv` and `FILTER_CONTROL_FSM.sv`.

Set the `ClockHz` and `BaudRate`
parameters of `dsp_demo_top` for your clock; the default is 200 MHz and 115,200
baud. Talk to it with `cli.py` or `gui.py` as with the board, remembering
that it answers the connect byte only once after reset.

I have not synthesized any of this: the cores are checked by simulation and by
Verilator's lint, and I wrote them to be inferable (registered RAM reads, no
real numbers, no latches), but I have no synthesis report. What you can count
from the source:

- The FIR has 64 multipliers of 17 by 16 bits and a 164-sample delay line.
  This is where a small device may run out of DSP blocks, and where
  closing timing at 200 MHz is most likely to be hard.
- The FFT has four 16 by 16 multipliers, two 128 by 32 RAM banks and a
  128 by 32 ROM.
- The buffers are one 128 by 16, two 1024 by 16 and two 256 by 16 RAMs.

## Testing

You need Verilator 5 and the Python environment from the top-level README.
From this folder (`make` lists the targets; they are in brackets):

```bash
python test/run_core_tests.py fft      # [make fft]
python test/run_core_tests.py fir      # [make fir]
python test/run_core_tests.py uart     # [make uart]
python test/run_core_tests.py lint     # [make lint]
pytest test                            # [make test-all]
```

The tests that run the whole demo on these cores are in `../AN5165/HDL/test/run_clone_tests.py`
(`make clone-system`, `clone-demo` and `clone-lint` in `../AN5165`).

What each one shows:

- **fft**: 461 vectors, bit for bit against `model/corefft.py`: the 303
  vectors captured from the board, and 158 more in the same families plus
  complex input. The testbench also feeds gaps and junk samples, and checks
  the stream wraps back to bin 0 and the output starts late enough.
- **fir**: the core against the behavioural model, clock by clock, over
  roughly a million clocks of random coefficients, samples and stalls.
- **uart**: the core against the behavioural model, output by output on every
  clock, with random frames, glitches, bad stop bits and strobes, for four
  combinations of holding register and response time.
- **lint**: Verilator `-Wall` on the cores and the wrappers.
- The pytest file also applies a deliberate fault to each core to check that
  its test fails.

## Known limits

- Nothing here has run on an FPGA, or been through a synthesis tool.
- The FFT's input handling follows the AN5165 sequencer's use of CoreFFT: one
  frame, then output. It does not model CoreFFT features the design does not
  use (`READ_OUTP` gating, back-to-back frames, other sizes). Complex input is
  checked only against my own Python model, not against hardware, because the
  design ties the imaginary input to zero.
- The UART has one stop bit, no parity and no FIFO.
- Reset is asynchronous and active low for all cores.
