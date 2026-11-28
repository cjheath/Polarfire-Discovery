# Apps/dsp: take the AN5165 demo's FIR and FFT cores into your own program

The AN5165 demo has a FIR filter and a 256-point FFT, and its own logic drives them over a UART. `PFSOC_DSP_SHARED_TOP`
(`../../AN5165.hdl/PFSOC_DSP_SHARED_TOP.sv`) adds a second owner: the board's Linux. After reset the demo's logic owns the cores, and the
demo works as it always did (the host tools of `../../AN5165.py` connect to it). You take the cores by writing the ownership register,
and then you stream samples into each core and results out of it through FIFOs, from your own program. You give the cores back the same way.
Nothing here uses the demo's UART, so you can have your own use for it later. This folder holds the C++ side and the tests.

| File | What it is |
|---|---|
| `dsp.hpp` | `namespace dsp`: the register map (`dsp::reg`, `dsp::irq`, `dsp::status`) and functions: `setOwner`, `fir::loadCoefficients`, `fir::process`, `fft::transform`, and the lower-level `pushSamples` and `pullResults` that you use for a continuous stream. It depends on nothing but `<cstdint>` |
| `dsp_tests.hpp` | `dsp::runTests(bus, options)`: the tests, written for any bus. They compare results with the vectors |
| `dsp_test.cpp` | the board program: `UioBus` (from `../hub/uio_bus.hpp`) plus `runTests` |
| `tools/export_vectors.py` | writes the vector file: the 303 FFT windows that the board captured, with the bins of the FFT model, and five FIR cases |
| `dsp.dtso` | the device-tree overlay for the DSP's UIO device (slot 6 of FIC3, interrupt `MSS_INT_F2M[16]`) |
| `sim/` | the same tests on the HDL: a Verilator model of the shared top with the clone cores, and a C++ harness with a `SimBus` |

The HDL is in `../../Lib/rtl`: `dsp_access.sv` (the register window and ownership), `dsp_fir_port.sv`, `dsp_fft_port.sv`, `sync_fifo.sv`, and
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

## Run the tests in simulation

You need Verilator 5, a C++ compiler and the repository's Python environment (`make venv` in the top folder).

```
make sim             # builds the model, checks the demo's UART protocol, runs the tests of dsp_tests.hpp, and checks the demo again
make sim-selftest    # the tests must fail on three models with a deliberate fault (a damaged FIR result, no FFT guard, a missing multiplexer)
python ../../Lib/test/run_lib_tests.py cdc    # the FIFO and the bus bridge, on unrelated clocks
```

## What is not done

- **No bitstream has the DSP port yet.** The next step is a Libero build like `HUB=yes` in `../../Board`: slot 6 of FIC3, a second PF_CCC for the cores'
  200 MHz and 25 MHz clocks, the interrupt on `MSS_INT_F2M[16]`, and a multiplexer on the UART pins (`linux_owns_o`) between the demo's CoreUART
  and the MSS's MMUART_0, which reaches the same pins. `dsp_test` is built for the board, and no board has run it.
- **The simulation uses the clone cores** (`../../CoreIP`), which `../../CoreIP/test` checks against the data that the board returned. The vendor cores
  are encrypted. Two things to check on the board: that the FIR result keeps the timing above, and that the FFT's first bin out is bin 0.
- **The FFT is the demo's block FFT**: 256 points, one frame at a time. A gapless stream needs the streaming CoreFFT, as a second FFT
  beside this one (see `../../HANDOFF.md`).
- `dsp_test.cpp` takes `UioBus` from `../hub/uio_bus.hpp`. It belongs in a folder that both apps share.
