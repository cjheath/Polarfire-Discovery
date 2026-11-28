# HDL: a clean SystemVerilog rewrite of the AN5165 control logic

This directory replaces the three Verilog files that ship with Microchip's [AN5165](../Acronyms.md#an5165) app note
(`UART_IF.v`, `FILTER_CONTROL_FSM.v` and `Debounce.v`, in `TCL_Scripts/src/src_hdl` of the AN5165
design files) with readable SystemVerilog that behaves the same on the board. `../DemoHardware.md`
describes the hardware, and the comments in each file point to the section that file implements.

You can simulate the rewrite, but you need [Libero](../Acronyms.md#libero) to build it for the board (see "Building for the
board" at the end).

## Files

| File | What it is | Replaces |
|---|---|---|
| `UART_IF.sv` | Host protocol engine: connect, run, coefficients, samples, results | `UART_IF.v` |
| `UART_BYTE_RECEIVER.sv` | One byte in from COREUART, with a valid/accept handshake | part of `UART_IF.v` |
| `UART_BYTE_SENDER.sv` | One byte out to COREUART, with a request/done handshake | part of `UART_IF.v` |
| `FILTER_CONTROL_FSM.sv` | Sequencer for one filter-and-FFT run | `FILTER_CONTROL_FSM.v` |
| `Debounce.sv` | Push-button debouncer that drives the fabric reset | `Debounce.v` |
| `PFSOC_DSP_FLOW_TOP.sv` | Connects the above to the buffers, [FIR](../Acronyms.md#fir) and [FFT](../Acronyms.md#fft) | the [SmartDesign](../Acronyms.md#smartdesign) of the same name |
| `top.sv` | Self-checking testbench (module `testbench`) | `src_stimulus/top.v` |
| `model/` | Behavioural models of the five [RAM](../Acronyms.md#ram) buffers | nothing (simulation only) |
| `clones/` | The five RAM buffers and a whole-design top (`dsp_demo_top.sv`) built on the cores of `../CoreIP/` | the vendor cores and buffers |
| `test/` | Simulation drivers, lockstep comparison, original-RTL wrapper, pytest file | nothing (simulation only) |
| `DemoHardware.md` | What the demo's hardware does, and how to write a replacement for it | nothing (the specification) |
| `microchip/` | Microchip's design files, which you fetch (git ignores them) | nothing (reference only) |

Each file keeps the name of its original with the `.sv` extension, as all SystemVerilog in this
repository does. Microchip's originals are plain Verilog (`.v`).

## Style

The code follows the [lowRISC SystemVerilog style
guide](https://github.com/lowRISC/style-guides/blob/master/VerilogCodingStyle.md). The details below
come from memory of that guide and are unchecked against its text:

- A port name ends in `_i`, `_o` or `_io`, and an active-low signal ends in `_n` (`rst_ni`,
  `uart_read_strobe_no`).
- Each register is `name_q` and its next value is `name_d`, with one `always_comb` for the
  next-state logic and one `always_ff` for the registers.
- A state is a `typedef enum` value in UpperCamelCase with an `St` prefix, and every `case` has a
  `default`.
- A parameter or constant is an UpperCamelCase `localparam` (`NumSamples`, `RunRequestByte`), and the
  logic never uses a bare number.
- The code uses a two-space indent, no tabs, and lines of at most 100 columns.
- Names are spelled out (`fir_apply_coefficients_o`, not `COEF_ON`).

The code departs from the guide in one place: the name of a module is the name of its file, so the
modules are `UART_IF` and `FILTER_CONTROL_FSM` rather than lower-case names. The vendor-core
instances keep the names that Libero generates (`COREFIR_PF_C0` and so on), because the real cores
replace the models.

## How it behaves

The rewrite matches the original on the wire (DemoHardware.md section 3) and, for the sequencer and
the debouncer, clock for clock at the ports. It is not a line for line port, and it differs from the
original in four deliberate ways:

- **Byte handshakes do not depend on the speed of the [UART](../Acronyms.md#uart).** The original sends and receives bytes
  by re-assigning registers every clock for as long as `TXRDY` or `RXRDY` stays high, which works only
  if COREUART takes at least two clocks to respond. `UART_BYTE_SENDER` and `UART_BYTE_RECEIVER` wait
  for the answer of the UART instead, so they work from one clock up. In simulation the original
  fails with a one-clock UART and passes from two.
- **`UART_IF` remembers `filter_complete`.** The completion signal of the sequencer lasts one clock,
  and `UART_IF` latches it, so a slow UART cannot miss the signal and hang.
- **Each buffer write enable lasts one clock.** The original holds it high until the next word
  arrives and rewrites the same value each clock.
- **`UART_IF` reads each result explicitly.** It presents the address, waits one clock for the RAM,
  captures the word, and then sends two bytes. The read-data mux of the original listed only the
  address in its sensitivity list (see the next section).

## Problems in the original RTL

Microchip's files have these problems as shipped, and the tests copy the files and change the copy.

1. `UART_IF.v` builds its read-data multiplexer in `always@(R_ADDR)`. The block selects between three
   RAM outputs but is sensitive only to the address, so a simulator sends the RAM data from before
   the address changed, which is one word stale. Synthesis ignores the list and builds the correct
   multiplexer, which is why the board works. `test/run_simulation.py --original` replaces the list
   with `always @*` in a temporary copy.
2. `UART_IF.v` declares `WDATA` as `output signed [15:0]` and again as `reg [15:0]`. Libero accepts
   this and Verilator rejects it, so the copy for `--original` drops the `signed`.
3. The result handshake works only because COREUART keeps `TXRDY` high for at least two clocks after
   `WEN` goes low (the first item under "How it behaves"). The latency of the real UART is unknown,
   so the models take it as a parameter.

## Running the tests

You need [Verilator](https://verilator.org) 5 and the Python environment from the top-level README.
From this folder (`make` here lists every target), these commands run the tests:

```bash
python test/run_simulation.py                  # the rewrite, seven runs
python test/run_simulation.py --original       # the original RTL, same runs
python test/run_simulation.py --lockstep       # sequencer and debouncer, clock by clock
python test/run_simulation.py --serial-speed full --runs 1   # real baud rate, ~90 s
python test/run_simulation.py --clone-cores    # on the synthesizable cores of ../CoreIP/
python test/run_clone_tests.py all             # the whole design on those cores
pytest test/test_hdl.py                        # all of the above as tests
```

The `--original` and `--lockstep` runs read Microchip's [RTL](../Acronyms.md#rtl) from the AN5165 design files, which
`make fetch-microchip` downloads into `microchip/` (see "Microchip's design" below). A test that needs
the files skips with a message when they are missing.

The script `run_simulation.py` writes a stimulus file, works out the expected results with the Python
emulation (`driver/an5165/dsp.py`, `reference_fir_fft`), builds `top.sv` with Verilator and runs it.
The testbench plays the host: it sends the bytes bit-serially through the UART model, runs the
protocol, and compares every result word with the expected one. It checks the FIR output from sample
47 on and the whole FFT output, which is what the board guarantees (DemoHardware.md sections 6 and 7).

Each check shows the following:

- **The rewrite passes.** The design gives the results of the emulation for low-pass, high-pass,
  band-pass and band-stop filters, full-scale random data, a filter that overflows 16 bits, and runs
  that depend on the samples of the previous run. It passes with a UART that responds in one to four
  clocks, with and without a transmit holding register, and the pytest file covers one and three.
- **The original RTL passes on the same models.** The models were written from the spec in
  `DemoHardware.md`, and the emulation was fitted to the board, so this check shows that the models
  reproduce the behaviour of the board: the FFT window, the one-bin rotation and the 47-sample FIR
  latency all come out of the timing of the original RTL itself.
- **The lockstep test matches the originals.** The rewritten sequencer and debouncer match the
  originals on every output on every clock over millions of random clocks.
- **The checks can fail.** Two tests corrupt an expected word and move the FFT window by one sample,
  and each of them must fail.

Verilator 5.048 with Apple clang 15 cannot build the timing runtime with its default `-std=gnu++17`,
so `run_simulation.py` retries with C++20 automatically.

## The models

The folder `../CoreIP/model/` holds behavioural stand-ins for the cores that Libero generates
(`COREFIR_PF_C0`, `COREFFT_C0` and `COREUART_C0`), and the folder `model/` holds the five RAM
buffers, all with Libero's module and port names. They follow DemoHardware.md sections 4, 6 and 7. The
FFT model is a second implementation, in a different language, of the algorithm in
`../CoreIP/model/corefft.py`.

The timing of the models at their ports is chosen to reproduce the measured board results with the
original RTL, and it is not measured at clock level:

- The FIR output is `sum h[t] * x[count - 46 - t]`, which gives the 47-sample latency at the timing
  of the sequencer. The model does not reproduce the first 47 outputs of a run as the real core does
  (DemoHardware.md section 6).
- The FFT raises `OUTP_READY` 1200 clocks after its 256th input and streams the bins from bin 0,
  wrapping, for 600 clocks.
- The UART takes `RxClearClocks` and `TxAcceptClocks` clocks (default 3) to respond, and it has a
  transmit holding register.

## Microchip's design

Microchip's AN5165 design files ([Tcl](../Acronyms.md#tcl) scripts that generate a Libero project, the original Verilog, a
testbench and a prebuilt programming job) are not part of this repository, so that the rewrite stays
clean-room. Two things use them: the `--original` and `--lockstep` simulations above, and a rebuild of
Microchip's design with Libero, to compare with your own.

| Target | What it does |
|---|---|
| `make fetch-microchip` | Downloads the zip, checks its [SHA-256](../Acronyms.md#sha-256), and unpacks it into `microchip/` without the Windows `GUI_Installer` |
| `make stock-build` | Copies `microchip/.../TCL_Scripts` to `build/stock`, changes one line, runs Libero without its [GUI](../Acronyms.md#gui), and checks the result (about 12 minutes) |
| `make stock-check-build` | Checks the last build's log: the flow finished, timing is met, the testbench passed |
| `make stock-job` | Shows the built `top.job`'s size and checksum |
| `make verify`, `make program CONFIRM=yes` | Compare the board with a job, or program it (see `../Libero/README.md`: programming costs one of the Flash's 1000 cycles) |

The build copy exists because Libero fails on long paths, and because the one change it makes
(`PFSOC_INIT_MONITOR` 1.0.307 to 1.0.309 in `common.tcl`, which Libero 2025.2 rejects) must not touch the
files you fetched. Everything that Libero needs (its install, the [IP](../Acronyms.md#ip) cores, the licence server, a display and
[USB](../Acronyms.md#usb) access) is in `../Libero/README.md`; run `make libero-check` to see what is missing.

Microchip's I/O constraints (`microchip/.../src_constraints/io_constraints.pdc`) are an input to
`../Board/tools/build_pin_map.py`, which merges them with the schematic and the user guide into
`../Board/pins.csv`. The constraints for the rewrite come from `../Board/constraints/`, so the board's pins
have one source.

## Building for the board

`make rewrite-build` builds the design with Libero 2026.1 in `build/rewrite/` (about 12 minutes). It uses Microchip's flow,
vendor cores and pin constraints, with this folder's SystemVerilog, a board-level top in `libero/top.tcl` that connects the
renamed ports, and no Libero simulation (`make test-hdl` simulates the rewrite). The build passes with timing met and
uses 5,055 4LUTs and 6,351 DFFs, against 5,116 and 6,331 for Microchip's design.
The board has run it: after `make program JOB=build/rewrite/TCL_Scripts/Libero_Project/designer/top/export/top.job CONFIRM=yes`
and a passing `make verify` with the same `JOB=`, `make hw-run` in `../AN5165.py` ended with `OK (hardware): FIR (from sample 173)
and FFT match the software reference model` for the low-pass filter. The GUI works with it, and `make hw-replay` in `../AN5165.py` matched all 303 golden [CoreFFT](../Acronyms.md#corefft) vectors exactly. The other filters have not run on it.

- The design replaces `PFSOC_DSP_FLOW_TOP`. The file `PFSOC_DSP_FLOW_TOP.sv` instantiates the vendor
  cores by name, so in Libero you leave out `model/` and use the generated cores.
- The files are SystemVerilog (`.sv`), and the shipped `script.tcl` creates a Verilog project
  (`-hdl "VERILOG"`). Whether Libero needs another setting to read `.sv` files, and which of the
  language features used here its Synplify synthesis accepts, are unknown.
- The SmartDesign `libero/top.tcl` provides the board-level `top`, with the same connections as Microchip's. It
  connects `REF_CLK_0` through `CLKINT` to `PF_CCC_C0`; `OUT0_FABCLK_0` (200 MHz) to the clock of
  `CORERESET_PF_C0`, `COREUART_C0`, `Debounce` and `PFSOC_DSP_FLOW_TOP`; `OUT1_FABCLK_0` (25 MHz) to
  `slow_clk_i`; `Debounce.press_pulse_o` through an inverter to `EXT_RST_N` of `CORERESET_PF_C0`,
  whose `FABRIC_RESET_N` is the reset of the UART and the design; and `COREUART_C0` (with `BAUD_VAL`
  107, `BAUD_VAL_FRACTION` 4, `BIT8` high, `CSN` low and parity off) with its `RXRDY`, `TXRDY`, `OEN`,
  `WEN`, `DATA_IN` and `DATA_OUT` to the `uart_*` ports. The pins are `RX` W21, `TX` Y21, `switch_i`
  T19 and `REF_CLK_0` R18.
- The modules `Debounce` and `UART_IF` keep the original module names, but their ports are renamed,
  so the original SmartDesign scripts do not connect to them.

## Software ownership of the FIR and FFT

`PFSOC_DSP_SHARED_TOP.sv` is `PFSOC_DSP_FLOW_TOP.sv` with a second owner for the two cores. After reset the logic of this folder
drives the cores, and the design behaves as the rest of this page describes. An [APB](../Acronyms.md#apb) window of 256 bytes, on a clock that need not be
related to the cores' clock, lets software take the cores, stream samples in and results out through FIFOs, and give the cores back.
A multiplexer in front of each core input picks the owner, and every change of owner resets the cores and, while software owns them,
holds `UART_IF` and the sequencer in reset. `linux_owns_o` is high while software owns the cores. `../Lib/rtl/dsp_access.sv` and
`../Apps/dsp/README.md` document the registers and the C++ interface, and `make sim` in `../Apps/dsp` runs the same tests on the [HDL](../Acronyms.md#hdl) that run
on the board. The original `PFSOC_DSP_FLOW_TOP.sv` is unchanged, and `make rewrite-build` here does not use the new module: the shared top needs an APB
master, which the fabric-only demo design does not have.

`dsp_block.sv` wraps the shared top for the base design (`make ref-build DSP=yes` in `../Board`). It adds the clock generator `DSP_CCC` (a copy of
this design's `PF_CCC_C0`: 200 MHz and 25 MHz from the 50 MHz reference pin), the reset for those clocks, this design's `COREUART_C0`, and a
multiplexer that gives the [FTDI](../Acronyms.md#ftdi) channel D pins to the demo's UART while the demo owns the cores, and to the [MSS](../Acronyms.md#mss)'s MMUART_0 while software does.
`PFSOC_DSP_SHARED_TOP` has a parameter `StreamFft`: 1 adds `COREFFT_S0` (`libero/COREFFT_S0.tcl`), a streaming 256-point FFT that software
uses in block 3 of the register window (`../Lib/rtl/dsp_sfft_port.sv`). `../Apps/dsp/vendor_sim` simulates the shared top with Microchip's cores in
Libero's ModelSim. Libero 2026.1 keeps the package files of one version of a core only, so a project that holds the in-place and the streaming
CoreFFT of the same version fails (an undefined module in the in-place core): the streaming core is generated from CoreFFT 8.1.100, and the
in-place core stays at 8.0.107, the version of the AN5165 design.
