// dsp_stream.hpp: dsp::Stream and dsp::FftStream stream blocks of samples from DDR through the FIR or the streaming FFT and the results back to DDR, with the fabric DMA controller
// and the DSP's DMA window. Apps/dsp/README.md ("Streaming with dsp::Stream and dsp::FftStream") explains the sizes and the timing.
//
//     dsp::Stream<UioBus> stream(bus, dma, buffer, physical, 256);   // buffer: 8 KB of non-cached DDR at physical address `physical`
//     stream.begin();
//     for each block: stream.submit(samples); stream.collect(results);
//
//     dsp::FftStream<UioBus> fft(bus, dma, buffer, physical, 2);     // two frames of 256 complex samples a block; buffer: 16 KB
//     fft.begin();
//     for each block: fft.submit(re, im); fft.collect(binRe, binIm);
//
// Each submit() sends one block of samples to the core on DMA descriptor 0, together with the results of an earlier block on descriptor 1: the block from Lag submits earlier. So the first
// Lag calls of collect() return NoResults, and you send Lag blocks of zeros after your data to get the last results (one block for the FFT, two for the FIR).

#pragma once

#include <cstdint>
#include <ctime>

#include "../common/dma_controller.hpp"
#include "dsp.hpp"

namespace dsp {

constexpr std::uint32_t WindowBase = 0x60020000u;   // the FIR's window; the streaming FFT's is at +0x1000

namespace stream_detail {

enum class Error { None, Usage, Dma, Window, Timeout };
enum class Result { Ok, NoResults, Failed };

// Core is a traits type: Lag, MaxWords, Granule (words in a block are a multiple of it), SlotBytes (the size of each of the four buffers), Window (the DMA address), and the functions
// open, produced, outLevel and flagged.
template <class Bus, class Core> class Pairs {
public:
    static constexpr unsigned Lag = Core::Lag;

    Error error() const { return error_; }

protected:
    Pairs(Bus &bus, DmaController &dma, volatile std::uint32_t *buffer, std::uint32_t physical, unsigned words)
        : bus_(bus), dma_(dma), buffer_(buffer), physical_(physical), words_(words),
          valid_(words >= Core::Granule && words <= Core::MaxWords && words % Core::Granule == 0 && dma.ok())
    {
        if (!valid_) { failed_ = true; error_ = Error::Usage; }
    }

    bool open(bool inverse)
    {
        if (!valid_) return false;
        failed_ = false;
        error_ = Error::None;
        launched_ = collected_ = 0;
        accepted_ = drained_ = 0;
        running_ = false;
        if (!hasDmaPort(bus_) || !Core::present(bus_)) return fail(Error::Usage);
        Core::open(bus_, inverse);
        clearDmaPortError(bus_);
        dma_.errors();
        return true;
    }

    // The words of the input buffer that the next pair sends, which no running transfer uses. Fill them, then call launch().
    volatile std::uint32_t *input()
    {
        if (failed_) return nullptr;
        if (launched_ - collected_ >= 2) { fail(Error::Usage); return nullptr; }
        return buffer_ + inOffset(launched_) / 4;
    }

    // Waits for the running pair, and starts the next.
    bool launch()
    {
        if (failed_ || !finish()) return false;
        const bool output = launched_ >= Lag;
        dma_.arm(0, physical_ + inOffset(launched_), Core::Window, words_ * 4);
        if (output) {
            outWords(launched_)[words_ - 1] = Sentinel;
            dma_.arm(1, Core::Window, physical_ + outOffset(launched_), words_ * 4);
        }
        accepted_ += words_;
        if (output) drained_ += words_;
        outputLaunched_ = output;
        dma_.start(output ? 3 : 1);
        ++launched_;
        running_ = true;
        return true;
    }

    // Waits for the oldest uncollected pair. Returns Ok and the words of its results, or NoResults for the first Lag pairs.
    Result results(volatile std::uint32_t *&words)
    {
        if (failed_ || collected_ >= launched_) { fail(Error::Usage); return Result::Failed; }
        if (collected_ + 1 == launched_ && !finish()) return Result::Failed;
        const unsigned pair = collected_++;
        if (pair < Lag) return Result::NoResults;
        words = outWords(pair);
        return Result::Ok;
    }

    unsigned words() const { return words_; }

private:
    static constexpr std::uint32_t Sentinel = 0xDEADBEEF;   // the last result word holds it until its result arrives (a result that equals it is waited for, see finish())
    static constexpr double Grace = 100e-6;                 // seconds that the DMA controller needs to land a word in DDR after the window gave it

    // Layout of the buffer: input 0, input 1, output 0, output 1, each SlotBytes.
    static constexpr std::uint32_t inOffset(unsigned pair) { return (pair & 1u) * Core::SlotBytes; }
    static constexpr std::uint32_t outOffset(unsigned pair) { return (2u + (pair & 1u)) * Core::SlotBytes; }
    volatile std::uint32_t *outWords(unsigned pair) const { return buffer_ + outOffset(pair) / 4; }

    bool fail(Error why)
    {
        failed_ = true;
        error_ = why;
        return false;
    }

    static double now()
    {
        timespec t;
        clock_gettime(CLOCK_MONOTONIC, &t);
        return t.tv_sec + t.tv_nsec * 1e-9;
    }

    // Waits until the last pair of transfers is done: the DMA controller reports no error, and the core's result FIFO holds exactly the results that the samples sent so far have produced and
    // the DMA has not taken (the check that the core took the last sample and put out its results). The last result word has then left the window: the pair is done when it has also
    // arrived in DDR, which shows as the change of the word from Sentinel, or after Grace if a result is equal to Sentinel.
    bool finish()
    {
        if (!running_) return true;
        const std::uint64_t expected = Core::produced(accepted_) - drained_;
        volatile std::uint32_t *last = outWords(launched_ - 1) + words_ - 1;
        dma_.waitEvent(20);
        const double t0 = now();
        double matched = 0;
        for (;;) {
            if (dma_.errors()) return fail(Error::Dma);
            if (Core::outLevel(bus_) == expected) {
                if (matched == 0) matched = now();
                if (!outputLaunched_ || *last != Sentinel || now() - matched > Grace) break;
            } else {
                matched = 0;
            }
            if (now() - t0 > 2.0) return fail(Error::Timeout);
        }
        if (dmaPortError(bus_) || Core::flagged(bus_)) return fail(Error::Window);
        running_ = false;
        return true;
    }

    Bus &bus_;
    DmaController &dma_;
    volatile std::uint32_t *buffer_;
    std::uint32_t physical_;
    unsigned words_;
    bool valid_;
    unsigned launched_ = 0, collected_ = 0;
    std::uint64_t accepted_ = 0, drained_ = 0;
    bool running_ = false, outputLaunched_ = false, failed_ = false;
    Error error_ = Error::None;
};

struct FirCore {
    static constexpr unsigned Lag = 2;          // blocks between the samples of a block and its results
    static constexpr unsigned MaxWords = 336;   // 3 * block - Latency must fit the result FIFO with its margin, and block * 4 bytes must fit a slot
    static constexpr unsigned Granule = 4;
    static constexpr std::uint32_t SlotBytes = 0x800;
    static constexpr std::uint32_t Window = WindowBase;
    template <class Bus> static bool present(Bus &) { return true; }
    template <class Bus> static void open(Bus &bus, bool)
    {
        fir::flush(bus);
        fir::run(bus, true);
        fir::clearIrqStatus(bus, irq::SampleOverrun | irq::ResultUnderflow);
    }
    static std::uint64_t produced(std::uint64_t samples) { return samples > fir::Latency ? samples - fir::Latency : 0; }
    template <class Bus> static std::uint32_t outLevel(Bus &bus) { return fir::outLevel(bus); }
    template <class Bus> static bool flagged(Bus &bus) { return (fir::irqStatus(bus) & (irq::SampleOverrun | irq::ResultUnderflow)) != 0; }
};

struct SfftCore {
    static constexpr unsigned Lag = 1;            // the bins of a block are all out a few microseconds after its last sample, before the next pair starts
    static constexpr unsigned MaxWords = 3 * FftPoints;   // the frames that wait for room in the input FIFO (1024 words) while the last block's bins wait to be taken
    static constexpr unsigned Granule = FftPoints;
    static constexpr std::uint32_t SlotBytes = 0x1000;
    static constexpr std::uint32_t Window = WindowBase + 0x1000;
    template <class Bus> static bool present(Bus &bus) { return hasStreamFft(bus); }
    template <class Bus> static void open(Bus &bus, bool inverse)
    {
        setLink(bus, false);
        sfft::flush(bus);
        sfft::run(bus, true, inverse);
        sfft::clearIrqStatus(bus, irq::SampleOverrun | irq::ResultUnderflow | irq::SfftResultLost);
    }
    static std::uint64_t produced(std::uint64_t samples) { return samples; }
    template <class Bus> static std::uint32_t outLevel(Bus &bus) { return sfft::outLevel(bus); }
    template <class Bus> static bool flagged(Bus &bus)
    {
        return (sfft::irqStatus(bus) & (irq::SampleOverrun | irq::ResultUnderflow | irq::SfftResultLost)) != 0;
    }
};

}  // namespace stream_detail

// The FIR. A block is a multiple of 4 samples, at most MaxBlock; the buffer is 8 KB.
template <class Bus> class Stream : public stream_detail::Pairs<Bus, stream_detail::FirCore> {
    using Base = stream_detail::Pairs<Bus, stream_detail::FirCore>;

public:
    using Error = stream_detail::Error;
    using Result = stream_detail::Result;
    static constexpr unsigned MaxBlock = stream_detail::FirCore::MaxWords;

    Stream(Bus &bus, DmaController &dma, volatile std::uint32_t *buffer, std::uint32_t physical, unsigned block)
        : Base(bus, dma, buffer, physical, block) {}

    // Takes a clean FIR (load its coefficients first) and clears the flags. Returns false and sets error() if the design has no DMA window.
    bool begin() { return this->open(false); }

    // Copies the samples into the idle input buffer, waits for the running pair of transfers, and starts the next pair. You may call it before you collect() the running pair, but not
    // when two pairs are uncollected.
    bool submit(const std::int16_t *samples)
    {
        volatile std::uint32_t *in = this->input();
        if (!in) return false;
        for (unsigned i = 0; i < this->words(); ++i) in[i] = static_cast<std::uint16_t>(samples[i]);
        return this->launch();
    }

    // Waits for the oldest uncollected pair and returns its results (block samples) in results: Ok, or NoResults for the first Lag pairs, which have none.
    Result collect(std::int16_t *results)
    {
        volatile std::uint32_t *words = nullptr;
        const Result got = this->results(words);
        if (got == Result::Ok)
            for (unsigned i = 0; i < this->words(); ++i) results[i] = static_cast<std::int16_t>(words[i]);
        return got;
    }
};

// The streaming FFT. A block is whole frames of FftPoints complex samples, at most MaxFrames; the buffer is 16 KB. Turn the link off first (begin() does).
template <class Bus> class FftStream : public stream_detail::Pairs<Bus, stream_detail::SfftCore> {
    using Base = stream_detail::Pairs<Bus, stream_detail::SfftCore>;

public:
    using Error = stream_detail::Error;
    using Result = stream_detail::Result;
    static constexpr unsigned MaxFrames = stream_detail::SfftCore::MaxWords / FftPoints;

    FftStream(Bus &bus, DmaController &dma, volatile std::uint32_t *buffer, std::uint32_t physical, unsigned frames)
        : Base(bus, dma, buffer, physical, frames * FftPoints) {}

    // Empties the FFT's FIFOs, turns the link off and sets the direction, and clears the flags. Returns false and sets error() if the design has no streaming FFT or DMA window.
    bool begin(bool inverse = false) { return this->open(inverse); }

    // Like Stream::submit(): re and im (null for zeros) hold the block's complex samples.
    bool submit(const std::int16_t *re, const std::int16_t *im)
    {
        volatile std::uint32_t *in = this->input();
        if (!in) return false;
        for (unsigned i = 0; i < this->words(); ++i)
            in[i] = ((im ? static_cast<std::uint32_t>(static_cast<std::uint16_t>(im[i])) : 0u) << 16) | static_cast<std::uint16_t>(re[i]);
        return this->launch();
    }

    // Like Stream::collect(): the bins of the block (the frames in order, each in natural order) go to binRe and binIm (null to skip). NoResults for the first Lag pairs.
    Result collect(std::int16_t *binRe, std::int16_t *binIm)
    {
        volatile std::uint32_t *words = nullptr;
        const Result got = this->results(words);
        if (got == Result::Ok)
            for (unsigned i = 0; i < this->words(); ++i) {
                const std::uint32_t w = words[i];
                if (binRe) binRe[i] = static_cast<std::int16_t>(w & 0xffffu);
                if (binIm) binIm[i] = static_cast<std::int16_t>(w >> 16);
            }
        return got;
    }
};

}  // namespace dsp
