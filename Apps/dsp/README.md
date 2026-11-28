# Apps/dsp: take the AN5165 demo's FIR and FFT cores into your own program

The [AN5165](../../Acronyms.md#an5165) demo has a [FIR](../../Acronyms.md#fir) filter and a 256-point [FFT](../../Acronyms.md#fft), and its own logic drives them over a [UART](../../Acronyms.md#uart). `PFSOC_DSP_SHARED_TOP`
(`../../AN5165.hdl/PFSOC_DSP_SHARED_TOP.sv`) adds a second owner: the board's Linux. After reset the demo's logic owns the cores, and the
demo works as it always did (the host tools of `../../AN5165.py` connect to it). You take the cores by writing the ownership register,
and then you stream samples into each core and results out of it through FIFOs, from your own program. You give the cores back the same way.
Nothing here uses the demo's UART, so you can have your own use for it later. This folder holds the C++ side and the tests.

| File | What it is |
|---|---|
| `dsp.hpp` | `namespace dsp`: the register map (`dsp::reg`, `dsp::irq`, `dsp::status`) and functions: `setOwner`, `fir::loadCoefficients`, `fir::process`, `fft::transform`, and the lower-level `pushSamples` and `pullResults` that you use for a continuous stream. It depends on nothing but `<cstdint>` |
| `dsp_tests.hpp` | `dsp::runTests(bus, options)`: the tests, written for any bus. They compare results with the vectors |
| `dsp_test.cpp` | the board program: `UioBus` (from `../hub/uio_bus.hpp`) plus `runTests` |
| `dsp_owner.cpp` | the board program that shows or sets the owner of the cores: `dsp_owner status`, `demo` or `linux` |
| `tools/export_vectors.py` | writes the vector file: the 303 FFT windows that the board captured, with the bins of the FFT model, and five FIR cases |
| `dsp.dtso` | the device-tree overlay for the [DSP](../../Acronyms.md#dsp)'s [UIO](../../Acronyms.md#uio) device (slot 6 of FIC3, interrupt `MSS_INT_F2M[16]`) |
| `sim/` | the same tests on the [HDL](../../Acronyms.md#hdl): a Verilator model of the shared top with the clone cores, and a C++ harness with a `SimBus` |
| `vendor_sim/` | the shared top with Microchip's own cores in [Libero](../../Acronyms.md#libero)'s ModelSim, driven by a script of bus accesses (see below) |

The HDL is in `../../Lib/rtl`: `dsp_access.sv` (the register window and ownership), `dsp_fir_port.sv`, `dsp_fft_port.sv`, `dsp_sfft_port.sv` (the streaming FFT), `sync_fifo.sv`, and
`apb_cdc_bridge.sv`, which carries the bus clock's accesses to the cores' clock. The header of each module documents its registers.

## How you use it

```cpp
#include "dsp.hpp"

dsp::setOwner(bus, dsp::Owner::Linux);            // the cores reset, and the demo's logic stops
dsp::fir::loadCoefficients(bus, c);               // c[0] to c[63], in the order of the AN5165 wire protocol
dsp::fir::process(bus, samples, results, n);      // or pushSamples and pullResults, for a stream that never ends
dsp::fft::transform(bus, window, binRe, binIm);   // 256 real samples in, 256 bins out, bin 0 first
dsp::setOwner(bus, dsp::Owner::An5165);           // the demo's logic gets the cores back, and the host must connect again
```

A stream goes through FIFOs of 1024 words, so your program does not have to keep pace with the cores. The cores take a sample when one is
waiting, and stop, without losing anything, when the result FIFO is nearly full. `OUT_WATERMARK` and `IN_LOW` raise the interrupt when you
want to wait for results or for room, and `SAMPLE_OVERRUN`, `RESULT_UNDERFLOW` and `RESULT_OVERFLOW` tell you when you pushed too much or read too much.

**Timing of the results.** FIR result k is the filter's output before sample k enters it: the sum over t of h[t] times x[k - 46 - t], then bits 29 to 14
(the demo's own output n is result n - 1). The first 172 results depend on what went through the filter before. The FFT takes 256 samples a frame. Queue
whole frames; several frames can wait in the FIFO.

## The streaming FFT, and the measurement registers

The FFT above takes one frame at a time and needs a pause between frames. A radio needs frames that follow one another with no gap, and that is
the second FFT, in block 3 of the window (`dsp::sfft`, `dsp_sfft_port.sv`; `dsp::hasStreamFft(bus)` tells you whether the design has it). Queue
whole frames of 256 complex samples. A frame starts when a whole frame waits, the core takes one sample a clock, and the bins come out 548 clocks
after the frame starts, in natural order, with frames that wait in the FIFO following one another every 256 clocks. Each bin is the transform
divided by 512 (`dsp::sfft::StreamScale`), so that no input overflows. `sfft::run(bus, true, inverse)` selects the forward or the inverse
transform for the frames that start next. `sfft::flush` empties the FIFOs, finishes a frame that is half in the core with zeros, and drops
the bins of every frame that was in the core.

Three registers in the top block tell you what the hardware does: `uptime` counts clocks of the cores (read it twice, and divide by the time
between the reads, to measure the clock: `dsp_test` does), `fftComputeClocks` gives the clocks the in-place FFT took for its last frame (about
1117), and `Features` (bit 0) says the streaming FFT is present.

## Run the tests in simulation

You need Verilator 5, a C++ compiler and the repository's Python environment (`make venv` in the top folder).

```
make sim             # builds the model, checks the demo's UART protocol, runs the tests of dsp_tests.hpp, and checks the demo again
make sim-selftest    # the tests must fail on three models with a deliberate fault (a damaged FIR result, no FFT guard, a missing multiplexer)
python ../../Lib/test/run_lib_tests.py cdc    # the FIFO and the bus bridge, on unrelated clocks
```

`make sim` uses the clone cores. The cores that the board has are in Libero's ModelSim, in `vendor_sim/` (it needs Libero 2026.1, its
licences and `make fetch-microchip` in `../../AN5165.hdl`):

```
make -C vendor_sim run          # the shared top, Microchip's FIR and in-place FFT: result delay, bin order, timing, the measurement registers
make -C vendor_sim run-stream   # the same with Microchip's streaming FFT: bins against a floating-point FFT, inverse, flush, gapless frames
make -C vendor_sim run-both     # both FFT cores in one project, the demo's UART protocol after the software tests, and everything above
```

They write the script of bus accesses with `vendor_sim.py commands`, play it in `vendor_sim_tb.sv`, and check the log with `vendor_sim.py
compare`, which searches for the FIR's delay and the FFT's rotation instead of assuming them, so a core that differs shows what it does.
The runs confirm what `dsp.hpp` says: FIR result k is the filter's output before sample k, with a delay of 46 samples, and bin 0 comes first.

## Load the overlay, and switch between the demo and your program

The overlay and the owner are two separate switches. The overlay decides whether Linux has a `/dev/uioN` for the block, and the owner decides
who drives the cores. Neither one changes the other.

**Load the overlay.** The overlay adds a UIO device named `dsp` to the running kernel. UIO maps whole pages, so the block (slot 6 of FIC3, at
`0x40000600`) appears at offset `0x600` in the map of the page at `0x40000000`, and its interrupt is [PLIC](../../Acronyms.md#plic) 134.

```
make load BOARD=root@<address>                                     # on your computer: copies dsp.dtbo and the script to the board and loads it
sh /tmp/load_overlay.sh /tmp/dsp.dtbo dsp                          # on the board, when the two files are already in /tmp
grep . /sys/class/uio/uio*/name                                    # on the board: which uioN is "dsp" (N depends on the order of loading)
```

**Unload the overlay.** The `/dev/uioN` of the block goes away. The fabric keeps running, and the cores keep the owner that they had. Close
every program that has the device open first.

```
make unload BOARD=root@<address>                                   # on your computer
rmdir /sys/kernel/config/device-tree/overlays/dsp                  # on the board
```

**Show or switch the owner.** After a reset, a power-up or a new bitstream the demo's logic owns the cores. `dsp_owner` needs the overlay
loaded, and it finds the device by its name `dsp`. Each change resets the cores and empties their FIFOs.

```
make owner BOARD=root@<address>                                    # on your computer: shows the owner (STATE=status is the default)
make owner STATE=linux BOARD=root@<address>                        # software takes the cores
make owner STATE=demo BOARD=root@<address>                         # the demo's logic gets them back
/tmp/dsp_owner status                                              # on the board, after make owner has copied dsp_owner there
/tmp/dsp_owner linux
/tmp/dsp_owner demo
```

- **`linux`:** the demo's logic stops, and the pins of [FTDI](../../Acronyms.md#ftdi) channel D (W21 and Y21) pass from the demo's UART to the [MSS](../../Acronyms.md#mss)'s MMUART_0. Your program
  streams samples through the FIFOs of the FIR and the FFTs.
- **`demo`:** the demo's logic runs again and has the UART pins. Send the demo its connect byte again: it answers that byte once after each reset.
  `dsp_test` takes the cores at its start and gives them back when it ends.
- **`/dev/mem` does not work for this** on the board's kernel (it is built with `CONFIG_IO_STRICT_DEVMEM`), and the image has no `devmem`
  command, which is why `dsp_owner` exists.

## Run it on the board

```
make -C ../../Board ref-build REF_DEMO= REF_HSS=yes HUB=yes DSP=yes REF_BUILD=build/dsp    # about an hour; DSP_STREAM=yes adds the streaming FFT
make -C ../../Board program JOB=build/dsp/job/MPFS_DISCOVERY.job CONFIRM=yes               # uses one programming cycle
make load                      # copy the overlay to the board and load it: /dev/uioN appears (see above for the board's own commands)
make vectors && make run-test  # on your computer: the tests, against the captured vectors (it copies dsp_test and the vectors to the board)
```

The command that `make run-test` runs on the board, for when you are logged in to it (`--fft N` and `--fir N` limit how many vectors run):

```
/tmp/dsp_test /tmp/dsp_vectors.bin /dev/uioN
```

`dsp_test` measures the cores' clock first, then runs the tests of `dsp_tests.hpp`. With the demo's logic in charge after reset, the AN5165 tools
of `../../AN5165.py` work as before (`DSP_MUX=no` is the build for the case where the pin multiplexer misbehaves, and it leaves them out).

## What is not done

- **The FIR's results line up differently when its input has gaps (known defect, not fixed).** The values are right, but the delay between a
  sample and its result is 46 samples when the FIR gets every sample on consecutive clocks (the demo does, and so does a run whose samples all
  wait in the FIFO before RUN), and 39 samples when any gap separates the samples (a CPU that writes `SAMPLE` one at a time always makes gaps, whether
  they are 100 ns or 200 us long). A run that starts gapless and goes gapped changes its delay in the middle. `vendor_sim/` with Microchip's
  [RTL](../../Acronyms.md#rtl) shows the same delays, so the cause is the core and not the board. `dsp_tests.hpp` expects 46, so "every FIR case matches from result 173 on"
  fails on the board, and passes in `make sim` because the clone FIR has a fixed delay of 46. Every other check passes on the board.
  Until the port makes the alignment independent of the timing, take the delay from a run of your own: send an impulse and see where the
  response starts.
- **One board run so far (2026-11-28, image `dsp-stream`).** The core clock measured 199.997 MHz, the FFT took 1116 clocks, all 303 FFT vectors and
  the streaming FFT passed, the demo worked before and after software used the cores, and the hub and the tour passed as before.
- **The simulations use cores in simulation.** `make sim` uses the clone cores of `../../CoreIP`, and `vendor_sim/` uses Microchip's own RTL. Neither
  tells you that the cores meet timing at 200 MHz on the chip: the build's timing report does.
- **The streaming FFT has a scale of 1/512 and no automatic scaling.** A quiet signal loses resolution. Another schedule needs other `STAGE_n` in
  `../../AN5165.hdl/libero/COREFFT_S0.tcl` (the generator ignores `SCALE_SCH`).
- **Samples go in through the bus.** A write is about 100 ns, so a continuous stream at the rate of the cores needs a [DMA](../../Acronyms.md#dma) or a fabric source and sink
  in place of the register `SAMPLE` and `RESULT`: the FIFOs and the cores' control stay as they are.
- `dsp_test.cpp` takes `UioBus` from `../hub/uio_bus.hpp`. It belongs in a folder that both apps share.
