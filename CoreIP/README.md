# CoreIP: synthesizable clones of Microchip's cores

This folder contains SystemVerilog versions of the three closed Microchip cores that the [AN5165](../Acronyms.md#an5165) demo
uses: **[CoreUART](../Acronyms.md#coreuart)**, **CoreFIR_PF** and **[CoreFFT](../Acronyms.md#corefft)**. Each clone is written to synthesize for any [FPGA](../Acronyms.md#fpga)
and to simulate under Verilator. Together with the control logic in `../AN5165.hdl/` and
`../AN5165.hdl/clones/`, the three clones make a complete copy of the demo that needs no vendor [IP](../Acronyms.md#ip).

The specification of each core is `../AN5165.hdl/DemoHardware.md`, and the source file of each core says
which section it implements. Each core reproduces, bit for bit, the behaviour measured on a real
board, as that document describes.

## Files

| File | What it is |
|---|---|
| `core_fft.sv` | 256-point [FFT](../Acronyms.md#fft), 16-bit, conditional block scaling, one butterfly per clock |
| `core_fft_twiddle_rom.sv` | The 128-entry twiddle table (generated, do not edit) |
| `core_fir.sv` | 127-tap symmetric [FIR](../Acronyms.md#fir), 16-bit data and coefficients, 48-bit output |
| `core_uart.sv` | [UART](../Acronyms.md#uart) with COREUART's parallel interface |
| `core_ram_sdp.sv` | Simple dual-port [RAM](../Acronyms.md#ram) that infers block RAM |
| `compat/COREUART_C0.sv`, `COREFIR_PF_C0.sv`, `COREFFT_C0.sv` | Wrappers with [Libero](../Acronyms.md#libero)'s module and port names |
| `model/` | Bit-exact Python model of the FFT (`corefft.py`) and behavioural SystemVerilog models of the three cores, with Libero's names |
| `tools/generate_twiddle_rom.py` | Regenerates the twiddle [ROM](../Acronyms.md#rom) from `model/corefft.py` |
| `test/` | Testbenches, the test vectors captured from the board (`test/data/`) and the driver `run_core_tests.py` |

The `compat/` wrappers let `../AN5165.hdl/PFSOC_DSP_FLOW_TOP.sv` use these cores unchanged, in place
of the behavioural models in `model/`. The RAM buffers of the demo and its whole-design top
(`dsp_demo_top.sv`) are in `../AN5165.hdl/clones/`.

## The cores

### `core_fft`

| Port | What it does |
|---|---|
| `sample_re_i`, `sample_im_i`, `sample_valid_i` | Take the samples in. Only the first 256 valid samples count. |
| `accepting_samples_o` | Stays high while the core accepts samples. |
| `bin_re_o`, `bin_im_o`, `output_ready_o` | Give the bins out. Bin 0 is on the outputs in the first clock where `output_ready_o` is high, then bins 1 to 255, then bin 0 again, one per clock. |
| parameter `OutputClocks` | Sets how long `output_ready_o` stays high (default 512; at least 257). |

The core stores the samples in bit-reversed order in two RAM banks split by address parity, and then
runs 8 radix-2 stages in place at one butterfly per clock. Before each stage, it scales by 1/2 when
any component of the input of that stage leaves the two's-complement range
(`../AN5165.hdl/DemoHardware.md` section 7.3). Output starts 1066 clocks after the last input. The AN5165
sequencer starts waiting for output 641 clocks after the last input of the FFT, because it first
streams the other 640 FIR output words (`../AN5165.hdl/FILTER_CONTROL_FSM.sv`). The output must
therefore start no sooner than that, and the test checks it.

### `core_fir`

| Port | What it does |
|---|---|
| `coefficient_valid_i`, `coefficient_i`, `apply_coefficients_i` | Load 64 coefficients, centre tap first, then pulse apply. |
| `sample_valid_i`, `sample_i` | Take the samples in. |
| `result_o` | Gives the 48-bit sum `h[t] * x[count - 46 - t]` (`../AN5165.hdl/DemoHardware.md` section 6). |

The core uses 64 multipliers (each pair of symmetric taps shares one) and an 8-stage pipeline that
advances only on `sample_valid_i`. The delay line therefore keeps the samples of the previous run
between runs, as the real core does. For 8 valid samples after the coefficients change, the result
mixes old and new coefficients, and the AN5165 design never reads those samples.

### `core_uart`

| Port | What it does |
|---|---|
| `bit_clocks_i` | Sets the clocks per serial bit: `16 * (BAUD_VAL + 1) + 2 * BAUD_VAL_FRACTION`. 1736 gives 115,207 baud at 200 MHz. |
| `serial_rx_i`, `serial_tx_o` | Carry the serial lines (8N1). |
| `rx_data_o`, `rx_ready_o`, `read_strobe_ni` | Give the received byte, the ready flag and the active-low read strobe. |
| `tx_data_i`, `tx_ready_o`, `write_strobe_ni` | Take the byte to send, give the ready flag and take the active-low write strobe. |
| parameters `HoldingRegister`, `RxClearClocks`, `TxAcceptClocks` | Set the response timing; the defaults take 3 clocks. |

The original AN5165 control logic needs the UART to respond in at least 2 clocks, and the rewrite in
`../AN5165.hdl/` works with any response time.

## Using the cores on another FPGA

For a complete design with two UART pins, give your tools the following files and set `dsp_demo_top`
as the top module:

- from this folder: `core_ram_sdp.sv`, `core_fft_twiddle_rom.sv`, `core_fft.sv`, `core_fir.sv`,
  `core_uart.sv`, and `compat/*.sv` except `COREUART_C0.sv` (which the demo top does not use);
- from `../AN5165.hdl/`: `clones/dsp_demo_top.sv`, `clones/PF_BUFFERS.sv`,
  `PFSOC_DSP_FLOW_TOP.sv`, `UART_IF.sv`, `UART_BYTE_RECEIVER.sv`, `UART_BYTE_SENDER.sv` and
  `FILTER_CONTROL_FSM.sv`.

Set the `ClockHz` and `BaudRate` parameters of `dsp_demo_top` for your clock (the defaults are
200 MHz and 115,200 baud). You talk to the design with `cli.py` or `gui.py` as you do with the board,
and it answers the connect byte only once after each reset.

None of this has been synthesized. Simulation and Verilator's lint check the cores, and the cores are
written to be inferable (registered RAM reads, no real numbers, no latches), but no synthesis report
exists. The source shows these sizes:

- The FIR has 64 multipliers of 17 by 16 bits and a 164-sample delay line. A small device may run out
  of [DSP](../Acronyms.md#dsp) blocks here, and closing timing at 200 MHz is most likely to be hard here.
- The FFT has four 16 by 16 multipliers, two 128 by 32 RAM banks and a 128 by 32 ROM.
- The buffers are one 128 by 16, two 1024 by 16 and two 256 by 16 RAMs.

## Testing

You need Verilator 5 and the Python environment from the top-level README. From this folder, the
tests run as follows (`make` lists the targets, shown in brackets):

```bash
python test/run_core_tests.py fft      # [make fft]
python test/run_core_tests.py fir      # [make fir]
python test/run_core_tests.py uart     # [make uart]
python test/run_core_tests.py lint     # [make lint]
pytest test                            # [make test-all]
```

The tests that run the whole demo on these cores are in `../AN5165.hdl/test/run_clone_tests.py`
(`make clone-system`, `clone-demo` and `clone-lint` in `../AN5165`).

Each test shows the following:

- The `fft` test runs 461 vectors bit for bit against `model/corefft.py`: the 303 vectors captured
  from the board, and 158 more in the same families plus complex input. The testbench also feeds gaps
  and junk samples, and checks that the stream wraps back to bin 0 and that the output starts late
  enough.
- The `fir` test compares the core with the behavioural model clock by clock, over roughly a million
  clocks of random coefficients, samples and stalls.
- The `uart` test compares the core with the behavioural model, output by output on every clock, with
  random frames, glitches, bad stop bits and strobes, for four combinations of holding register and
  response time.
- The `lint` test runs Verilator `-Wall` on the cores and the wrappers.
- The pytest file also applies a deliberate fault to each core, to check that its test fails.

## Known limits

- Nothing here has run on an FPGA or been through a synthesis tool.
- The input handling of the FFT follows the use of CoreFFT by the AN5165 sequencer: one frame, then
  output. It does not model the CoreFFT features that the design does not use (`READ_OUTP` gating,
  back-to-back frames, other sizes). Complex input is checked only against the Python model, not
  against hardware, because the design ties the imaginary input to zero.
- The UART has one stop bit, no parity and no FIFO.
- Reset is asynchronous and active low for every core.
