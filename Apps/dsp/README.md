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
| `dsp_test.cpp` | the board program: `UioBus` (from `../common/uio_bus.hpp`) plus `runTests` |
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

**Timing of the results.** After a coefficient load, the FIR gives no result for the first 39 samples (`fir::Latency`), and then one result for each sample. Result j is the filter's output j: the sum over t of h[t] times x[j - t], then bits 29 to 14 of the 48-bit sum. So n samples give n - 39 results, and you push 39 more samples (zeros do) to get the last results out. The results do not depend on when the samples arrive. The first 126 results depend on what went through the filter before. A coefficient load or a reset of the cores (an owner change) starts the count of 39 again, and stopping RUN does not. The demo's own output n is result n - 47 (`fir::DemoDelay`). The FFT takes 256 samples a frame. Queue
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

## The DMA window, and the link

The DMA controller can stream samples into the FIR and the streaming FFT, and results out of them, through a window of the design that you add with
`make ref-build ... DSP=yes DSP_STREAM=yes DSP_DMA=yes` in `../../Board` (`DSP_DMA` adds slave 2 of the FIC0 interconnect, which the board's `Board/Peripherals.md`
describes). The window is 16 KB at `0x6002_0000`, and `dsp_dma_port.sv` is its AXI4 slave. A write beat queues one sample, and a read beat takes one result, as a write
to the SAMPLE register and a read of the RESULT register do:

| Window | Address | A write beat queues | A read beat takes |
|---|---|---|---|
| FIR | `0x6002_0000` | the low 16 bits as a sample | the oldest result (16 bits, sign-extended) |
| streaming FFT | `0x6002_1000` | one complex sample (imaginary part in bits 31 to 16) | the oldest bin, in the same form |

- **Use incrementing descriptors and transfers of at most 4 KB.** The window ignores address bits 11 to 0, so a burst that starts at a window's base can increment
  its address, and an AXI burst never crosses a 4 KB boundary. Start the output transfer after the input transfer has put in a whole buffer plus the filter's 39 samples of latency.
- **Make each write transfer a multiple of 16 bytes (4 words), and each read transfer an even number of words.** The MSS and the interconnect carry the DMA's 32-bit beats in 64-bit words. A write of any other length
  ends with a beat that has a byte strobe of 0, which the window in the programmed design answers with SLVERR: the DMA controller then reports a write error (status bit 1), its interrupt stays asserted
  (the kernel's handler clears only bit 0), and Linux disables the interrupt ("Disabling IRQ #80") until you reboot the board. A read of an odd number of words reads one more word than you asked for, which
  returns 0 and sets `RESULT_UNDERFLOW` when the FIFO is empty, and takes a result that you wanted when it is not. On the board, 128, 512, 516, 520, 640, 1020 and 1024 words in pass; 254, 510 and 514 fail.
- **The window never stalls the bus.** A write beat waits only while the 16 beats between the bus clock and the cores' clock are full, which empties at the rate of the cores' clock.
  A sample that finds the port's FIFO full is dropped, and a read from an empty FIFO returns 0, and each sets the port's flag (`SAMPLE_OVERRUN`, `RESULT_UNDERFLOW`, in its `IRQ_STATUS`).
  Size each buffer to fit the FIFOs (`dsp::fifoDepth(bus)` words: the FIR takes samples only while its result FIFO has room for the results on their way).
- **A burst that the window cannot do gets an error response.** An address outside the two windows gets DECERR. A burst that is not 32 bits wide, a WRAP burst, and a beat with a byte strobe other than
  `0xF` get SLVERR, and the beat is dropped. `dsp::dmaPortError(bus)` is set when a port flagged an access from the window.
- **`/dev/uioN` for the CPU.** `make load-window` loads `dsp_window.dtso`, which gives the processor the same view of the window as the DMA controller has. `dsp_test --window /dev/uioN`
  runs the window's tests through it. Load it only on a design that has the window: an address that nothing answers stalls the processor.

The link feeds the FIR's results straight into the streaming FFT's sample FIFO, with a zero imaginary part: `dsp::setLink(bus, true)`. The FIR then takes samples only while that FIFO has room, so no
sample is lost whatever the FFT's pace. Write no samples to the streaming FFT while the link is on, and expect the FFT's first frame after 256 results (the FIR's 39 samples of latency come first).
A change of owner turns the link off.

The window and the link are checked in simulation: `make -C sim/dma_port` runs the bridge alone, and `make -C sim/dma_link` runs it in the design with the FIR clone and a streaming FFT core that records its samples
(the window against the registers, the link, the FIR held back by a full FFT FIFO, and bus accesses that meet window accesses in the same clock). On the board, `dma_stream_test` runs the whole chain with the DMA controller: 1024 samples from DDR into the FIR window (about 150 microseconds), 986 results back out (about 90 microseconds, all equal to the
registers' results), and, with the link on, the FIR's results into the real streaming FFT, whose three frames of bins differ from the transform by at most 1.0 counts.

## Streaming with `dsp::Stream` and `dsp::FftStream`

`dsp_stream.hpp` runs the DMA controller for you: it sends blocks of samples from DDR into the FIR and takes the filter's results back to DDR, with descriptors 0 and 1 running together.
You need a design with the DMA window and the counters (`DSP_DMA=yes`), the overlays loaded (`make load load-window`), and 8 KB of non-cached DDR, which `/dev/udmabuf-ddr-nc0` gives you
at the physical address `0xC800_0000`.

```
dsp::Stream<UioBus> stream(bus, dma, buffer, 0xC8000000, 256);   // 256 samples a block
stream.begin();                                                  // after dsp::fir::loadCoefficients
for (each block) { stream.submit(samples); stream.collect(results); }
```

- **Each `submit()` starts one input transfer and one output transfer.** The input transfer sends this block to the FIR. The output transfer takes a block of results that already waits in the
  FIR's result FIFO: the results of the block from `Lag` (2) submits earlier. The first two `collect()` calls return `NoResults`, and you send two blocks of zeros after your data to get the last results.
  The FIR's 39 samples of latency fall inside that lag.
- **`MaxBlock` is 336 samples, and a block is a multiple of 4.** At the start of a pair, the result FIFO holds about 2 blocks of results, and the input then adds a block: 3 blocks less 39 results must fit in the FIFO
  (1024 words) with its margin of 16. A larger FIFO in the design would raise the limit.
- **You can call `submit()` for the next block before `collect()` for the running one.** The copy of the samples into the idle input buffer then overlaps the running transfers. `submit()` fails if two pairs
  are uncollected, because the third would overwrite the first's results.
- **`submit()` and `collect()` wait for the data, not for the interrupts.** Two transfers that finish close together give one interrupt, so a pair is done when the controller reports no error, the last
  result word has reached DDR (the output buffer's last word holds a marker before the transfer starts), and the result FIFO holds exactly the results that the samples sent so far have produced.
  A sample that the window dropped therefore shows as a timeout, and `error()` returns `Timeout`, `Dma` (the controller reported an error: reboot the board, see above), `Window` (a port flagged an access) or `Usage`.
- **How fast it goes.** On the board, 26 blocks of 64 samples run at 1.0 Msamples/s (64 microseconds a block), and 26 blocks of 336 at 2.16 Msamples/s (155 microseconds a block). Every result equals the one that the registers give.
  Most of that time is the processor: copying a block into the non-cached buffer and the results out costs about 0.3 microseconds a word (104 of the 155 microseconds at 336 samples). The DMA controller needs
  about 45 microseconds a pair plus roughly 0.07 microseconds a word, so a stream whose samples come from the fabric and not from the processor could run at about 5 Msamples/s with 336-sample blocks.
  A larger block is faster, and the depth of the FIFOs limits its size.

`dsp::FftStream` does the same for the streaming FFT. A block is 1 to 3 whole frames of 256 complex samples (`MaxFrames` is 3), the buffer is 16 KB, and `Lag` is 1: the bins of a frame are all out a few
microseconds after its last sample, before the next pair starts, so one block of zeros after your data gives you the last bins. `submit(re, im)` takes the real and imaginary parts (`im` may be null), and `collect(binRe, binIm)`
returns the frames' bins in order, each in natural order. `begin(inverse)` turns the link off, empties the FIFOs, and sets the direction. The port starts a frame only when the output FIFO has room for it, so a block
of 3 frames waits for the bins of the last block to leave without losing a sample: the input FIFO (1024 words) holds the frames that wait. On the board, 13 blocks of 1 frame and of 3 frames give every bin equal to the bin that
the registers give, at 1.8 Msamples/s with 1 frame (141 microseconds a block) and 2.3 Msamples/s with 3 (335 microseconds a block, of which the processor's copying is 236).

On the build machine, `make dma_stream_test` in this folder compiles the test, and `make run APP=dma_stream_test ARGS="/dev/uio2 /dev/uio1 1024" BOARD=root@<address>` copies it to the board and runs it
(the board's own command is `/tmp/dma_stream_test /dev/uio2 /dev/uio1 1024`). Its last checks stream 26 blocks of 64 and of 336 samples through `dsp::Stream`, and 13 blocks of 1 and of 3 frames through `dsp::FftStream`.
The streams use one core each. For the link, send the samples to the FIR window with `DmaController::copy` as `dma_stream_test` does.

## Counting overflow and clipping

A radio wants to know how often its input is driven too hard, so that it can tell the analogue front end to turn the gain down: a few clipped samples are normal, and many are not.
The FIR and the streaming FFT each have counters for that, in words 12 to 14 of their blocks (`Lib/rtl/dsp_stats.sv`, `dsp::stats` in `dsp.hpp`; `dsp::hasStats(bus)` says whether the design has them). The
in-place FFT has none: it scales instead of overflowing, and the core does not report how much.

| | FIR (`reg::fir::Base`) | Streaming FFT (`reg::sfft::Base`) |
|---|---|---|
| `samples` | samples that the core took | samples that the port gave the core |
| `clipped` | samples with an amplitude of `THRESHOLD` or more (default 29491, 90% of full scale) | the same, for the larger of the real and imaginary parts |
| `outputs` | results | frames of bins put out |
| `faults` | results that **wrap**: the filter's sum does not fit the 16 bits that the core outputs (the core wraps and does not flag it; the port sees the whole 48-bit sum) | frames in which the core held its `OVFLOW_FLAG` (see below) |
| `peak` | the largest amplitude (0 to 32768) | the same |

`stats::take(bus, base)` takes a snapshot, which copies the counts and clears them in one clock of the cores, and reads it, so that the counts belong together. A count stops at 0xFFFF_FFFF
and does not wrap (`stats::saturated`). Divide `clipped` by `samples` and `faults` by `outputs` for the ratios that matter. In a FIR followed by the streaming FFT through the link, the FIR's `faults` is the
place to look: a wrapped result goes into the FFT as it is. The streaming FFT's own flag is no help for gain control: its scaling is fixed at 1/512 (3, 2, 2 and 2 bits in four stages),
and no input of 16 bits can overflow it (the largest value before any stage's cut is 41% below the limit, forward and inverse), so its `faults` stays 0; the core holds the flag for a whole frame, so
the port counts the frames in which it is set. The streaming FFT pays for that with resolution, which `clipped` and `peak` tell you about.

`stats::configure(bus, base, threshold, windowLog2, clipLimit, faultLimit)` lets the port judge by itself: at the end of each window of 2**windowLog2 samples it takes a snapshot, and sets a flag in `IRQ_STATUS`
if the window had more than `clipLimit` clipped samples (`irq::InputClipping` for the FIR, `irq::SfftInputClipping` for the streaming FFT) or more than `faultLimit` faults (`irq::ResultWrap`, `irq::SfftOverflowHigh`).
Enable the flag in `IRQ_ENABLE` to raise the interrupt: that is the signal to reduce the gain. While windows are on, read the snapshot with `stats::readSnapshot`, which reads again if a window ended
during the read. The simulation `make -C sim/stats` checks all of this, and `dsp_test` runs the same counters' tests on a design that has them. The design that is programmed on the board now does not have them yet.

## Run the tests in simulation

You need Verilator 5, a C++ compiler and the repository's Python environment (`make venv` in the top folder).

```
make sim             # builds the model, checks the demo's UART protocol, runs the tests of dsp_tests.hpp, and checks the demo again; then the same tests on a model with the streaming FFT
make sim-selftest    # the tests must fail on three models with a deliberate fault (a damaged FIR result, no FFT guard, a missing multiplexer)
python ../../Lib/test/run_lib_tests.py cdc    # the FIFO and the bus bridge, on unrelated clocks
```

`make sim` uses the clone cores, and its second model has the streaming FFT, with the clone of that core (`../../CoreIP/core_fft_stream.sv`, which `../../CoreIP/README.md` describes and which
replays the captures of Microchip's core clock by clock). The cores that the board has are in Libero's ModelSim, in `vendor_sim/` (it needs Libero 2026.1, its
licences and `make fetch-microchip` in `../../AN5165.hdl`):

```
make -C vendor_sim run          # the shared top, Microchip's FIR and in-place FFT: result delay, bin order, timing, the measurement registers
make -C vendor_sim run-stream   # the same with Microchip's streaming FFT: bins against a floating-point FFT, inverse, flush, gapless frames
make -C vendor_sim run-both     # both FFT cores in one project, the demo's UART protocol after the software tests, and everything above
```

They write the script of bus accesses with `vendor_sim.py commands`, play it in `vendor_sim_tb.sv`, and check the log with `vendor_sim.py
compare`, which searches for the FIR's delay and the FFT's rotation instead of assuming them, so a core that differs shows what it does.
The runs confirm what `dsp.hpp` says: FIR result j is the filter's output j, whether the samples arrive on every clock or with gaps between them, and bin 0 comes first.

`make -C sim/dma_link` runs the DMA window and the link against the streaming FFT's clone as well as against a core that records its samples. On the board, `stream_frames` pushes frames of
the capture's corpus through the streaming FFT and compares the bins bit for bit (`python tools/export_stream_frames.py build/dsp_stream_frames.bin`, copy the file to `/tmp` on the board,
then `make run APP=stream_frames ARGS="/tmp/dsp_stream_frames.bin /dev/uioN"`); it passes on all 171 frames.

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
- **`dsp_owner` needs only the overlay's UIO device.** It does not use `/dev/mem`, so it works on a kernel that blocks `/dev/mem` as well.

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

## Measured on the board

The image with `DSP=yes DSP_STREAM=yes` passes all 45 checks of `dsp_test`. The cores' clock measures 200.019 MHz, the FFT takes 1116 clocks, the FIR matches the convolution whether the samples arrive together or one at a time, all 303 FFT vectors and the streaming FFT pass (the largest difference from the transform is 0.9 counts), and the demo works before and after software uses the cores (`hw-run` in `../../AN5165.py`, and `hw-replay` with 303 of 303 vectors). The hub test and the board tour pass with the DSP block in the design.

## What is not done

- **The simulations use cores in simulation.** `make sim` uses the clone cores of `../../CoreIP`, and `vendor_sim/` uses Microchip's own RTL. Neither
  tells you that the cores meet timing at 200 MHz on the chip: the build's timing report does.
- **The streaming FFT has a scale of 1/512 and no automatic scaling.** A quiet signal loses resolution. Another schedule needs other `STAGE_n` in
  `../../AN5165.hdl/libero/COREFFT_S0.tcl` (the generator ignores `SCALE_SCH`).
- **Samples go in through the bus.** A write is about 100 ns, so a continuous stream at the rate of the cores needs a [DMA](../../Acronyms.md#dma) or a fabric source and sink
  in place of the register `SAMPLE` and `RESULT`: the FIFOs and the cores' control stay as they are.
