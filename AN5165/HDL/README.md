# HDL: a clean SystemVerilog rewrite of the AN5165 control logic

This directory replaces the three Verilog files that ship with Microchip's
AN5165 app note (`UART_IF.v`, `FILTER_CONTROL_FSM.v` and `Debounce.v`, in
`TCL_Scripts/src/src_hdl` of the AN5165 design files) with readable SystemVerilog that behaves the
same on the board. `../DemoHardware.md` describes the hardware; the comments in each file point to the
section they implement.

You can simulate it today. You cannot build it for the board without Libero
(see "Building for the board" at the end).

## Files

| File | What it is | Replaces |
|---|---|---|
| `UART_IF.sv` | Host protocol engine: connect, run, coefficients, samples, results | `UART_IF.v` |
| `UART_BYTE_RECEIVER.sv` | One byte in from COREUART, with a valid/accept handshake | part of `UART_IF.v` |
| `UART_BYTE_SENDER.sv` | One byte out to COREUART, with a request/done handshake | part of `UART_IF.v` |
| `FILTER_CONTROL_FSM.sv` | Sequencer for one filter-and-FFT run | `FILTER_CONTROL_FSM.v` |
| `Debounce.sv` | Push-button debouncer that drives the fabric reset | `Debounce.v` |
| `PFSOC_DSP_FLOW_TOP.sv` | Connects the above to the buffers, FIR and FFT | the SmartDesign of the same name |
| `top.sv` | Self-checking testbench (module `testbench`) | `src_stimulus/top.v` |
| `model/` | Behavioural models of the five RAM buffers | nothing (simulation only) |
| `clones/` | The five RAM buffers and a whole-design top (`dsp_demo_top.sv`) built on the cores of `../../CoreIP/` | the vendor cores and buffers |
| `test/` | Simulation drivers, lockstep comparison, original-RTL wrapper, pytest file | nothing (simulation only) |

The files keep the originals' names with the `.sv` extension, as all SystemVerilog
in this repository does. Microchip's originals are plain Verilog (`.v`).

## Style

I followed the [lowRISC SystemVerilog style
guide](https://github.com/lowRISC/style-guides/blob/master/VerilogCodingStyle.md)
as I remember it. I could not fetch the guide while writing, so the link and
the details below are unchecked against its text:

- Port names end in `_i`, `_o` or `_io`; active-low signals end in `_n`
  (`rst_ni`, `uart_read_strobe_no`).
- Registers are `name_q` and their next value is `name_d`, with one
  `always_comb` for the next-state logic and one `always_ff` for the registers.
- States are `typedef enum` values in UpperCamelCase with an `St` prefix, and
  every `case` has a `default`.
- Parameters and constants are UpperCamelCase `localparam`s (`NumSamples`,
  `RunRequestByte`), never bare numbers in the logic.
- Two-space indent, no tabs, lines of at most 100 columns.
- Names are spelled out (`fir_apply_coefficients_o`, not `COEF_ON`).

Where I departed from the guide: a module's name is its file's name, so the
modules are `UART_IF` and `FILTER_CONTROL_FSM` rather than lower-case names.
The vendor-core instances keep the names Libero generates (`COREFIR_PF_C0` and
so on) because the real cores replace the models.

## How it behaves

The rewrite matches the original on the wire (DemoHardware.md section 3) and, for
the sequencer and debouncer, clock for clock at the ports. It is not a line
for line port, and it differs in these ways, all on purpose:

- **Byte handshakes do not depend on the UART's speed.** The original sends and
  receives bytes by re-assigning registers every clock for as long as
  `TXRDY` or `RXRDY` stays high, which only works if COREUART takes at least
  two clocks to respond. `UART_BYTE_SENDER` and `UART_BYTE_RECEIVER` wait for
  the UART's answer instead, so they work from one clock up. In simulation the
  original fails with a one-clock UART and passes from two.
- **`filter_complete` is remembered.** The sequencer's completion signal lasts
  one clock; `UART_IF` latches it, so a slow UART cannot make it miss the
  signal and hang.
- **Buffer write enables last one clock.** The original holds them high until
  the next word arrives and rewrites the same value each clock.
- **The result read is explicit.** `UART_IF` presents the address, waits one
  clock for the RAM, captures the word, then sends two bytes. The original's
  read-data mux listed only the address in its sensitivity list (below).

## Problems in the original RTL

These are in Microchip's files as shipped. The tests copy them and change the copy.

1. `UART_IF.v` builds its read-data multiplexer in `always@(R_ADDR)`. The block
   selects between three RAM outputs but is only sensitive to the address. A
   simulator therefore sends the RAM data from before the address changed,
   which is one word stale; synthesis ignores the list and builds the correct
   multiplexer, which is why the board works. `test/run_simulation.py
   --original` replaces it with `always @*` in a temporary copy.
2. `UART_IF.v` declares `WDATA` as `output signed [15:0]` and again as `reg
   [15:0]`. Libero accepts this; Verilator rejects it. The copy for
   `--original` drops the `signed`.
3. The result handshake works only because COREUART keeps `TXRDY` high for
   at least two clocks after `WEN` goes low (the first item under "How it
   behaves"). I do not know the real UART's latency; the models take it as a
   parameter.

## Running the tests

You need [Verilator](https://verilator.org) 5 and the Python environment from
the top-level README. From the `AN5165` folder (`make` there lists every target):

```bash
python HDL/test/run_simulation.py                  # the rewrite, seven runs
python HDL/test/run_simulation.py --original       # the original RTL, same runs
python HDL/test/run_simulation.py --lockstep       # sequencer and debouncer, clock by clock
python HDL/test/run_simulation.py --serial-speed full --runs 1   # real baud rate, ~90 s
python HDL/test/run_simulation.py --clone-cores    # on the synthesizable cores of ../CoreIP/
python HDL/test/run_clone_tests.py all             # the whole design on those cores
pytest HDL/test/test_hdl.py                        # all of the above as tests
```

The `--original` and `--lockstep` runs read Microchip's RTL from the AN5165 design files, expected
in `../../mpfs_an5165_v2024p1_df` beside this repository. Set `AN5165_PACKAGE` to the folder that
holds `TCL_Scripts` if it is somewhere else; the tests that need it skip with a message when it is missing.

`run_simulation.py` writes a stimulus file, works out the expected results with
the Python emulation (`driver/an5165/dsp.py`, `reference_fir_fft`), builds `top.sv` with
Verilator and runs it. The testbench plays the host: it sends the bytes
bit-serially through the UART model, runs the protocol, and compares every
result word with the expected one. It checks the FIR output from sample 47 on
and the whole FFT output, which is what the board guarantees
(DemoHardware.md sections 6 and 7).

What each check shows:

- **The rewrite passes.** The design gives the emulation's results for
  low-pass, high-pass, band-pass and band-stop filters, full-scale random data,
  a filter that overflows 16 bits, and runs that depend on the previous run's
  samples. I ran it with the UART responding in one to four clocks, with and
  without a transmit holding register; `pytest -m hdl` covers one and three.
- **The original RTL passes on the same models.** The models were written from
  the spec in `DemoHardware.md` and the emulation was fitted to the board, so this
  checks that the models reproduce the board's behaviour: the FFT window, the
  one-bin rotation and the 47-sample FIR latency come out of the original
  RTL's own timing.
- **Lockstep.** The rewritten sequencer and debouncer match the originals on
  every output on every clock over millions of random clocks.
- **The checks can fail.** Two tests corrupt an expected word and move the
  FFT window by one sample, and must fail.

Verilator 5.048 with Apple clang 15 cannot build the timing runtime with its
default `-std=gnu++17`; `run_simulation.py` retries with C++20 automatically.

## The models

`../../CoreIP/model/` holds behavioural stand-ins for the cores Libero generates (`COREFIR_PF_C0`,
`COREFFT_C0` and `COREUART_C0`), and `model/` holds the five RAM buffers, all with Libero's module
and port names. They follow DemoHardware.md sections 4, 6 and 7. The FFT model is a
second implementation, in a different language, of the algorithm in
`../../CoreIP/model/corefft.py`.

The models' timing at their ports is chosen to reproduce the measured board
results with the original RTL, not measured at clock level:

- The FIR output is `sum h[t] * x[count - 46 - t]`, which gives the 47-sample
  latency at the sequencer's timing. The first 47 outputs of a run are not
  modelled as the real core does (DemoHardware.md section 6).
- The FFT raises `OUTP_READY` 1200 clocks after its 256th input and streams
  the bins from bin 0, wrapping, for 600 clocks.
- The UART takes `RxClearClocks` and `TxAcceptClocks` clocks (default 3) to
  respond and has a transmit holding register.

## Building for the board

I could not do this, and none of it is tested.

- The design is a replacement for `PFSOC_DSP_FLOW_TOP`: `PFSOC_DSP_FLOW_TOP.sv`
  instantiates the vendor cores by name, so in Libero you leave out `model/`
  and use the generated cores.
- The files are SystemVerilog (`.sv`). The shipped `script.tcl` creates a
  Verilog project (`-hdl "VERILOG"`); I do not know whether Libero needs
  another setting to read `.sv` files, or which of the language features used
  here its Synplify synthesis accepts.
- The board-level `top` (SmartDesign `top.tcl`) is not rewritten. It connects:
  `REF_CLK_0` through `CLKINT` to `PF_CCC_C0`; `OUT0_FABCLK_0` (200 MHz) to
  the clock of `CORERESET_PF_C0`, `COREUART_C0`, `Debounce` and
  `PFSOC_DSP_FLOW_TOP`; `OUT1_FABCLK_0` (25 MHz) to `slow_clk_i`;
  `Debounce.press_pulse_o` through an inverter to `EXT_RST_N` of
  `CORERESET_PF_C0`, whose `FABRIC_RESET_N` is the reset of the UART and the
  design; `COREUART_C0` with `BAUD_VAL` 107, `BAUD_VAL_FRACTION` 4, `BIT8`
  high, `CSN` low and parity off, and its `RXRDY`, `TXRDY`, `OEN`, `WEN`,
  `DATA_IN` and `DATA_OUT` to the `uart_*` ports. Pins: `RX` W21, `TX` Y21,
  `switch_i` T19, `REF_CLK_0` R18.
- The names `Debounce` and `UART_IF` keep the original module names, but ports
  are renamed, so the original SmartDesign scripts do not connect to them.
