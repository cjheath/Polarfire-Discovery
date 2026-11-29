// dsp.hpp: the registers of the DSP port (Lib/rtl/dsp_access.sv), and functions that use them: ownership of the FIR and FFT cores, a
// stream of samples into each core, and a stream of results out of it. Nothing here depends on another peripheral.
//
// A bus is any type with these two members, where an offset counts bytes from the start of the DSP's register slot:
//
//     std::uint32_t read(std::uint32_t offset);
//     void          write(std::uint32_t offset, std::uint32_t value);
//
// The cores belong to the AN5165 demo's logic after reset. setOwner(bus, Owner::Linux) takes them, which resets them and stops the demo's
// logic. While you own them, you stream samples in and results out through FIFOs, so you do not have to keep pace with the cores' clock:
// the cores take a sample when one is waiting, and stop when no sample is waiting or the results are not read.

#pragma once

#include <cstddef>
#include <cstdint>

namespace dsp {

constexpr std::uint32_t IdValue   = 0x44535031;   // "DSP1"
constexpr std::uint32_t SlotBytes = 0x100;        // one CoreAPB3 slot
constexpr unsigned NumCoefficients = 64;          // the FIR has 127 taps, symmetric, so 64 coefficients
constexpr unsigned FftPoints       = 256;

enum class Owner : std::uint32_t { An5165 = 0, Linux = 1 };

// Byte offsets of the registers (the headers of Lib/rtl/dsp_*.sv document them).
namespace reg {
constexpr std::uint32_t Id          = 0x00;
constexpr std::uint32_t Version     = 0x04;
constexpr std::uint32_t ClockHz     = 0x08;   // the clock of the cores
constexpr std::uint32_t Owner       = 0x0c;
constexpr std::uint32_t IrqSummary  = 0x10;   // bit 0 FIR, bit 1 FFT
constexpr std::uint32_t FifoDepth   = 0x14;   // words in each sample and result FIFO
constexpr std::uint32_t Caps        = 0x18;   // bits 15 to 0 FIR taps, bits 31 to 16 FFT points
constexpr std::uint32_t Uptime      = 0x1c;   // cycles of the cores' clock since reset (wraps)
constexpr std::uint32_t FftCompute  = 0x20;   // cycles the last FFT frame took, from its last sample to its first bin
constexpr std::uint32_t Features    = 0x24;   // bit 0: the streaming FFT is present, bit 1: the DMA window is, bit 2: the ports have counters (stats)
constexpr std::uint32_t Link        = 0x28;   // bit 0: the FIR's results go to the streaming FFT's sample FIFO
constexpr std::uint32_t StreamStatus = 0x2c;  // bit 0: a port flagged an access from the DMA window (write 1 to clear)

namespace fir {
constexpr std::uint32_t Base         = 0x40;
constexpr std::uint32_t Control      = Base + 0x00;
constexpr std::uint32_t Status       = Base + 0x04;
constexpr std::uint32_t InLevel      = Base + 0x08;
constexpr std::uint32_t OutLevel     = Base + 0x0c;
constexpr std::uint32_t CoefLevel    = Base + 0x10;
constexpr std::uint32_t Coef         = Base + 0x14;
constexpr std::uint32_t Sample       = Base + 0x18;
constexpr std::uint32_t Result       = Base + 0x1c;
constexpr std::uint32_t IrqStatus    = Base + 0x20;
constexpr std::uint32_t IrqEnable    = Base + 0x24;
constexpr std::uint32_t OutWatermark = Base + 0x28;
constexpr std::uint32_t InWatermark  = Base + 0x2c;
}  // namespace fir

namespace fft {
constexpr std::uint32_t Base         = 0x80;
constexpr std::uint32_t Control      = Base + 0x00;
constexpr std::uint32_t Status       = Base + 0x04;
constexpr std::uint32_t InLevel      = Base + 0x08;
constexpr std::uint32_t OutLevel     = Base + 0x0c;
constexpr std::uint32_t Frames       = Base + 0x10;
constexpr std::uint32_t Sample       = Base + 0x14;
constexpr std::uint32_t Result       = Base + 0x18;
constexpr std::uint32_t IrqStatus    = Base + 0x1c;
constexpr std::uint32_t IrqEnable    = Base + 0x20;
constexpr std::uint32_t OutWatermark = Base + 0x24;
constexpr std::uint32_t InWatermark  = Base + 0x28;
}  // namespace fft

namespace sfft {
constexpr std::uint32_t Base         = 0xc0;
constexpr std::uint32_t Control      = Base + 0x00;
constexpr std::uint32_t Status       = Base + 0x04;
constexpr std::uint32_t InLevel      = Base + 0x08;
constexpr std::uint32_t OutLevel     = Base + 0x0c;
constexpr std::uint32_t Frames       = Base + 0x10;
constexpr std::uint32_t Sample       = Base + 0x14;
constexpr std::uint32_t Result       = Base + 0x18;
constexpr std::uint32_t IrqStatus    = Base + 0x1c;
constexpr std::uint32_t IrqEnable    = Base + 0x20;
constexpr std::uint32_t OutWatermark = Base + 0x24;
constexpr std::uint32_t InWatermark  = Base + 0x28;
constexpr std::uint32_t InFlight     = Base + 0x2c;
}  // namespace sfft
}  // namespace reg

// Bits of Control and Status, shared by the FIR and the FFT.
namespace control {
constexpr std::uint32_t Run   = 1u << 0;
constexpr std::uint32_t Flush = 1u << 1;
constexpr std::uint32_t Apply = 1u << 2;   // FIR only
constexpr std::uint32_t Inverse = 1u << 2;   // streaming FFT only
}  // namespace control

namespace status {
constexpr std::uint32_t InEmpty  = 1u << 0;
constexpr std::uint32_t InFull   = 1u << 1;
constexpr std::uint32_t OutEmpty = 1u << 2;
constexpr std::uint32_t OutFull  = 1u << 3;
constexpr std::uint32_t Busy     = 1u << 4;   // FIR: loading coefficients. FFT: a frame of bins is arriving
constexpr std::uint32_t Running  = 1u << 5;
}  // namespace status

// Bits of IrqStatus and IrqEnable. OutWatermark and InLow follow their cause; the rest stay set until you write a 1 to them.
namespace irq {
constexpr std::uint32_t OutWatermark    = 1u << 0;
constexpr std::uint32_t InLow           = 1u << 1;
constexpr std::uint32_t SampleOverrun   = 1u << 2;   // a sample was lost because the FIFO was full
constexpr std::uint32_t ResultUnderflow = 1u << 3;   // you read a result when there was none
constexpr std::uint32_t CoefError       = 1u << 4;   // FIR: Apply without exactly 64 coefficients, or a coefficient lost
constexpr std::uint32_t ResultOverflow  = 1u << 4;   // FFT: a bin was lost because the FIFO was full
constexpr std::uint32_t CoefDone        = 1u << 5;   // FIR: the coefficients are active
constexpr std::uint32_t FrameDone       = 1u << 5;   // FFT: a frame of 256 bins has arrived
constexpr std::uint32_t Sticky          = SampleOverrun | ResultUnderflow | (1u << 4) | (1u << 5);
constexpr std::uint32_t CoreOverflow    = 1u << 4;   // streaming FFT: the core raised its overflow flag
constexpr std::uint32_t InputClipping   = 1u << 6;   // FIR: a window of samples had more clipped samples than LIMIT1 (see stats)
constexpr std::uint32_t ResultWrap      = 1u << 7;   // FIR: a window of samples had more wrapped results than LIMIT3
constexpr std::uint32_t SfftInputClipping = 1u << 7; // streaming FFT: a window had more clipped samples than LIMIT1
constexpr std::uint32_t SfftOverflowHigh  = 1u << 8; // streaming FFT: a window had more core overflows than LIMIT3
constexpr std::uint32_t SfftResultLost    = 1u << 6; // streaming FFT: a bin found the FIFO full (the port prevents it)
}  // namespace irq

// The counters of a port that tell you how hard its input is driven (Lib/rtl/dsp_stats.sv): four counts, the largest amplitude, and a sequence number, in a snapshot that you take
// and read; and, in windows of samples, limits that raise a flag for the gain control. For the FIR the counts are samples, clipped samples (amplitude of THRESHOLD or more), results, and
// results that wrapped (the filter's sum does not fit the 16 bits that the core outputs). For the streaming FFT they are samples, clipped samples (either part), frames of bins, and frames in which
// the core held its overflow flag (it never does for 16-bit samples). A count stops at 0xFFFF_FFFF and does not wrap.
namespace stats {
constexpr std::uint32_t Ctrl = 0x30, Index = 0x34, Data = 0x38;     // from the base of the port's block
constexpr unsigned Count0 = 0, Count1 = 1, Count2 = 2, Count3 = 3, Peak = 4, Sequence = 5, Threshold = 8, WindowLog2 = 9, Limit1 = 10, Limit3 = 11;

struct Snapshot {
    std::uint32_t samples = 0;     // COUNT0
    std::uint32_t clipped = 0;     // COUNT1
    std::uint32_t outputs = 0;     // COUNT2: results (FIR) or frames (streaming FFT)
    std::uint32_t faults = 0;      // COUNT3: wrapped results (FIR) or frames with the core's overflow flag (streaming FFT)
    std::uint32_t peak = 0;        // the largest amplitude, 0 to 32768
    std::uint32_t sequence = 0;    // snapshots so far
};

template <class Bus> std::uint32_t read(Bus& bus, std::uint32_t base, unsigned index)
{
    bus.write(base + Index, index);
    return bus.read(base + Data);
}
template <class Bus> void write(Bus& bus, std::uint32_t base, unsigned index, std::uint32_t value)
{
    bus.write(base + Index, index);
    bus.write(base + Data, value);
}
// Copies the counts and the peak into the snapshot and clears them, in one clock of the cores.
template <class Bus> void snapshot(Bus& bus, std::uint32_t base) { bus.write(base + Ctrl, 1); }
// True if a count reached 0xFFFF_FFFF since the last snapshot.
template <class Bus> bool saturated(Bus& bus, std::uint32_t base) { return (bus.read(base + Ctrl) & 1u) != 0; }

// Reads the snapshot. In windows mode it can change while you read, so this reads again until the sequence number is the same before and after.
template <class Bus> Snapshot readSnapshot(Bus& bus, std::uint32_t base)
{
    Snapshot s;
    for (int attempt = 0; attempt < 8; ++attempt) {
        const std::uint32_t before = read(bus, base, Sequence);
        s.samples = read(bus, base, Count0);
        s.clipped = read(bus, base, Count1);
        s.outputs = read(bus, base, Count2);
        s.faults = read(bus, base, Count3);
        s.peak = read(bus, base, Peak);
        s.sequence = read(bus, base, Sequence);
        if (s.sequence == before) break;
    }
    return s;
}
template <class Bus> Snapshot take(Bus& bus, std::uint32_t base) { snapshot(bus, base); return readSnapshot(bus, base); }

// threshold: the amplitude from which a sample counts as clipped (the default is 29491, 90% of full scale). windowLog2: the window is 2**windowLog2 samples, and 0 turns windows
// off. At the end of each window the port takes a snapshot, and sets its flag if the clipped samples are more than clipLimit (irq::InputClipping, or irq::SfftInputClipping), or the
// faults more than faultLimit (irq::ResultWrap, or irq::SfftOverflowHigh).
template <class Bus> void configure(Bus& bus, std::uint32_t base, std::uint32_t threshold, unsigned windowLog2, std::uint32_t clipLimit = 0xFFFFFFFFu, std::uint32_t faultLimit = 0xFFFFFFFFu)
{
    write(bus, base, Threshold, threshold);
    write(bus, base, Limit1, clipLimit);
    write(bus, base, Limit3, faultLimit);
    write(bus, base, WindowLog2, windowLog2);
}
}  // namespace stats

template <class Bus> std::uint32_t id(Bus& bus)        { return bus.read(reg::Id); }
template <class Bus> bool present(Bus& bus)            { return id(bus) == IdValue; }
template <class Bus> std::uint32_t version(Bus& bus)   { return bus.read(reg::Version); }
template <class Bus> std::uint32_t clockHz(Bus& bus)   { return bus.read(reg::ClockHz); }
template <class Bus> std::uint32_t fifoDepth(Bus& bus) { return bus.read(reg::FifoDepth); }
template <class Bus> std::uint32_t irqSummary(Bus& bus) { return bus.read(reg::IrqSummary); }
template <class Bus> std::uint32_t uptime(Bus& bus)     { return bus.read(reg::Uptime); }
template <class Bus> bool hasStreamFft(Bus& bus)        { return (bus.read(reg::Features) & 1u) != 0; }
template <class Bus> bool hasDmaPort(Bus& bus)          { return (bus.read(reg::Features) & 2u) != 0; }
template <class Bus> bool hasStats(Bus& bus)            { return (bus.read(reg::Features) & 4u) != 0; }

// While the link is on, the FIR's results queue in the streaming FFT's sample FIFO (imaginary part 0) and not in the FIR's result FIFO, and the FIR
// takes samples only while that FIFO has room. Write no samples to the streaming FFT while it is on. A change of owner turns it off.
template <class Bus> void setLink(Bus& bus, bool on)   { bus.write(reg::Link, on ? 1u : 0u); }
template <class Bus> bool link(Bus& bus)               { return (bus.read(reg::Link) & 1u) != 0; }
template <class Bus> bool dmaPortError(Bus& bus)       { return (bus.read(reg::StreamStatus) & 1u) != 0; }
template <class Bus> void clearDmaPortError(Bus& bus)  { bus.write(reg::StreamStatus, 1u); }
template <class Bus> std::uint32_t fftComputeClocks(Bus& bus) { return bus.read(reg::FftCompute); }

template <class Bus> Owner owner(Bus& bus) { return static_cast<Owner>(bus.read(reg::Owner) & 1u); }

// A change of owner resets the cores, empties the FIFOs and clears RUN. When the demo's logic gets the cores back, the host has to send
// its connect byte again, as after a reset of the board.
template <class Bus> void setOwner(Bus& bus, Owner who) { bus.write(reg::Owner, static_cast<std::uint32_t>(who)); }

namespace fir {

constexpr unsigned Latency   = 39;   // samples that enter before the first result: n samples give n - Latency results
constexpr unsigned DemoDelay = 47;   // the AN5165 demo's output n is result n - DemoDelay

template <class Bus> void flush(Bus& bus)                    { bus.write(reg::fir::Control, control::Flush); }
template <class Bus> void run(Bus& bus, bool on)             { bus.write(reg::fir::Control, on ? control::Run : 0); }
template <class Bus> std::uint32_t status(Bus& bus)          { return bus.read(reg::fir::Status); }
template <class Bus> std::uint32_t inLevel(Bus& bus)         { return bus.read(reg::fir::InLevel); }
template <class Bus> std::uint32_t outLevel(Bus& bus)        { return bus.read(reg::fir::OutLevel); }
template <class Bus> std::uint32_t irqStatus(Bus& bus)       { return bus.read(reg::fir::IrqStatus); }
template <class Bus> void clearIrqStatus(Bus& bus, std::uint32_t bits) { bus.write(reg::fir::IrqStatus, bits); }
template <class Bus> void enableInterrupts(Bus& bus, std::uint32_t bits) { bus.write(reg::fir::IrqEnable, bits); }
template <class Bus> void setOutWatermark(Bus& bus, std::uint32_t results) { bus.write(reg::fir::OutWatermark, results); }
template <class Bus> void setInWatermark(Bus& bus, std::uint32_t samples)  { bus.write(reg::fir::InWatermark, samples); }

// Loads the filter's coefficients, which you give in the order of the AN5165 wire protocol: c[0] to c[63], where the filter's 127 taps are
// h[t] = c[t] for t up to 63, and mirrored after that. Returns false if the load fails. Samples that are already queued wait for it.
template <class Bus> bool loadCoefficients(Bus& bus, const std::int16_t *c)
{
    clearIrqStatus(bus, irq::CoefError | irq::CoefDone);
    for (int i = static_cast<int>(NumCoefficients) - 1; i >= 0; --i)   // the core takes the centre tap first
        bus.write(reg::fir::Coef, static_cast<std::uint16_t>(c[i]));
    bus.write(reg::fir::Control, control::Apply | (bus.read(reg::fir::Control) & control::Run));
    for (unsigned spin = 0; spin < 100000; ++spin) {
        const std::uint32_t bits = irqStatus(bus);
        if (bits & irq::CoefError) return false;
        if (bits & irq::CoefDone) return true;
    }
    return false;
}

// Queues up to n samples, as many as fit in the FIFO, and returns how many it queued.
template <class Bus> std::size_t pushSamples(Bus& bus, const std::int16_t *samples, std::size_t n)
{
    const std::size_t room = fifoDepth(bus) - inLevel(bus);
    const std::size_t count = n < room ? n : room;
    for (std::size_t i = 0; i < count; ++i)
        bus.write(reg::fir::Sample, static_cast<std::uint16_t>(samples[i]));
    return count;
}

// Takes up to max results, as many as are waiting, and returns how many it took.
template <class Bus> std::size_t pullResults(Bus& bus, std::int16_t *results, std::size_t max)
{
    const std::size_t waiting = outLevel(bus);
    const std::size_t count = max < waiting ? max : waiting;
    for (std::size_t i = 0; i < count; ++i)
        results[i] = static_cast<std::int16_t>(bus.read(reg::fir::Result));
    return count;
}

// Streams n samples through the filter and collects the n - Latency results that they give: result j is the filter's output j (the samples
// convolved with the 127 taps), however the samples arrive. It sets RUN and leaves it set. Returns false if the cores stop answering.
template <class Bus> bool process(Bus& bus, const std::int16_t *samples, std::int16_t *results, std::size_t n)
{
    run(bus, true);
    const std::size_t want = n > Latency ? n - Latency : 0;
    std::size_t sent = 0, got = 0;
    for (unsigned idle = 0; got < want && idle < 100000;) {
        const std::size_t pushed = sent < n ? pushSamples(bus, samples + sent, n - sent) : 0;
        const std::size_t pulled = pullResults(bus, results + got, want - got);
        sent += pushed;
        got += pulled;
        idle = (pushed || pulled) ? 0 : idle + 1;
    }
    return got == want;
}

}  // namespace fir

namespace fft {

template <class Bus> void flush(Bus& bus)                    { bus.write(reg::fft::Control, control::Flush); }
template <class Bus> void run(Bus& bus, bool on)             { bus.write(reg::fft::Control, on ? control::Run : 0); }
template <class Bus> std::uint32_t status(Bus& bus)          { return bus.read(reg::fft::Status); }
template <class Bus> std::uint32_t inLevel(Bus& bus)         { return bus.read(reg::fft::InLevel); }
template <class Bus> std::uint32_t outLevel(Bus& bus)        { return bus.read(reg::fft::OutLevel); }
template <class Bus> std::uint32_t frames(Bus& bus)          { return bus.read(reg::fft::Frames); }
template <class Bus> std::uint32_t irqStatus(Bus& bus)       { return bus.read(reg::fft::IrqStatus); }
template <class Bus> void clearIrqStatus(Bus& bus, std::uint32_t bits) { bus.write(reg::fft::IrqStatus, bits); }
template <class Bus> void enableInterrupts(Bus& bus, std::uint32_t bits) { bus.write(reg::fft::IrqEnable, bits); }
template <class Bus> void setOutWatermark(Bus& bus, std::uint32_t bins)  { bus.write(reg::fft::OutWatermark, bins); }
template <class Bus> void setInWatermark(Bus& bus, std::uint32_t samples) { bus.write(reg::fft::InWatermark, samples); }

// Queues up to n complex samples (im may be null for real data), as many as fit, and returns how many it queued. Queue whole frames of
// 256: the core takes the samples 256 at a time.
template <class Bus> std::size_t pushSamples(Bus& bus, const std::int16_t *re, const std::int16_t *im, std::size_t n)
{
    const std::size_t room = fifoDepth(bus) - inLevel(bus);
    const std::size_t count = n < room ? n : room;
    for (std::size_t i = 0; i < count; ++i) {
        const std::uint32_t imag = im ? static_cast<std::uint16_t>(im[i]) : 0u;
        bus.write(reg::fft::Sample, (imag << 16) | static_cast<std::uint16_t>(re[i]));
    }
    return count;
}

// Takes up to max bins, as many as are waiting, and returns how many it took.
template <class Bus> std::size_t pullBins(Bus& bus, std::int16_t *re, std::int16_t *im, std::size_t max)
{
    const std::size_t waiting = outLevel(bus);
    const std::size_t count = max < waiting ? max : waiting;
    for (std::size_t i = 0; i < count; ++i) {
        const std::uint32_t word = bus.read(reg::fft::Result);
        re[i] = static_cast<std::int16_t>(word & 0xffffu);
        if (im) im[i] = static_cast<std::int16_t>(word >> 16);
    }
    return count;
}

// Transforms one frame of 256 real samples and returns its 256 bins, bin 0 first. It sets RUN and leaves it set. Returns false if the
// core does not answer.
template <class Bus> bool transform(Bus& bus, const std::int16_t *real, std::int16_t *binRe, std::int16_t *binIm)
{
    run(bus, true);
    if (pushSamples(bus, real, nullptr, FftPoints) != FftPoints) return false;
    std::size_t got = 0;
    for (unsigned idle = 0; got < FftPoints && idle < 1000000; ++idle)
        got += pullBins(bus, binRe + got, binIm + got, FftPoints - got);
    return got == FftPoints;
}

}  // namespace fft

// The streaming FFT takes samples as a continuous stream of 256-sample frames and puts out its bins in natural order. Each output bin is
// the transform divided by StreamScale (512), so that no input overflows. Frames start when a whole frame waits in the input FIFO, and
// they follow one another with no gap. Check hasStreamFft(bus) first: a register of an absent block is a bus error.
namespace sfft {

constexpr unsigned StreamScale = 512;

template <class Bus> void flush(Bus& bus)                    { bus.write(reg::sfft::Control, control::Flush); }
template <class Bus> void run(Bus& bus, bool on, bool inverse = false)
{
    bus.write(reg::sfft::Control, (on ? control::Run : 0u) | (inverse ? control::Inverse : 0u));
}
template <class Bus> std::uint32_t status(Bus& bus)          { return bus.read(reg::sfft::Status); }
template <class Bus> std::uint32_t inLevel(Bus& bus)         { return bus.read(reg::sfft::InLevel); }
template <class Bus> std::uint32_t outLevel(Bus& bus)        { return bus.read(reg::sfft::OutLevel); }
template <class Bus> std::uint32_t frames(Bus& bus)          { return bus.read(reg::sfft::Frames); }
template <class Bus> std::uint32_t inFlight(Bus& bus)        { return bus.read(reg::sfft::InFlight); }
template <class Bus> std::uint32_t irqStatus(Bus& bus)       { return bus.read(reg::sfft::IrqStatus); }
template <class Bus> void clearIrqStatus(Bus& bus, std::uint32_t bits) { bus.write(reg::sfft::IrqStatus, bits); }
template <class Bus> void enableInterrupts(Bus& bus, std::uint32_t bits) { bus.write(reg::sfft::IrqEnable, bits); }
template <class Bus> void setOutWatermark(Bus& bus, std::uint32_t bins)  { bus.write(reg::sfft::OutWatermark, bins); }
template <class Bus> void setInWatermark(Bus& bus, std::uint32_t samples) { bus.write(reg::sfft::InWatermark, samples); }

// Queues up to n complex samples (im may be null), as many as fit, and returns how many it queued. Queue whole frames of 256.
template <class Bus> std::size_t pushSamples(Bus& bus, const std::int16_t *re, const std::int16_t *im, std::size_t n)
{
    const std::size_t room = fifoDepth(bus) - inLevel(bus);
    const std::size_t count = n < room ? n : room;
    for (std::size_t i = 0; i < count; ++i) {
        const std::uint32_t imag = im ? static_cast<std::uint16_t>(im[i]) : 0u;
        bus.write(reg::sfft::Sample, (imag << 16) | static_cast<std::uint16_t>(re[i]));
    }
    return count;
}

// Takes up to max bins, as many as are waiting, and returns how many it took.
template <class Bus> std::size_t pullBins(Bus& bus, std::int16_t *re, std::int16_t *im, std::size_t max)
{
    const std::size_t waiting = outLevel(bus);
    const std::size_t count = max < waiting ? max : waiting;
    for (std::size_t i = 0; i < count; ++i) {
        const std::uint32_t word = bus.read(reg::sfft::Result);
        re[i] = static_cast<std::int16_t>(word & 0xffffu);
        if (im) im[i] = static_cast<std::int16_t>(word >> 16);
    }
    return count;
}

// Transforms n whole frames (n times 256 complex samples, im may be null) and returns false if the core does not answer. It sets RUN
// and leaves it set. The FIFOs hold a few frames, so n is limited to what fits.
template <class Bus> bool transform(Bus& bus, const std::int16_t *re, const std::int16_t *im, std::int16_t *binRe, std::int16_t *binIm,
                                    std::size_t frames, bool inverse = false)
{
    const std::size_t total = frames * FftPoints;
    run(bus, true, inverse);
    if (pushSamples(bus, re, im, total) != total) return false;
    std::size_t got = 0;
    for (unsigned idle = 0; got < total && idle < 1000000; ++idle)
        got += pullBins(bus, binRe + got, binIm + got, total - got);
    return got == total;
}

}  // namespace sfft

}  // namespace dsp
