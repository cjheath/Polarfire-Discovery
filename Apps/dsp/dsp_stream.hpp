// dsp_stream.hpp: dsp::Stream streams blocks of samples from DDR through the FIR and the filter's results back to DDR, with the fabric DMA controller and the DSP's DMA window.
// Apps/dsp/README.md ("Streaming with dsp::Stream") explains the sizes and the timing.
//
//     dsp::Stream<UioBus> stream(bus, dma, buffer, physical, 256);   // buffer: 8 KB of non-cached DDR at physical address `physical`
//     stream.begin();
//     for each block: stream.submit(samples); stream.collect(results);
//
// Each submit() sends one block of samples to the FIR on DMA descriptor 0, together with the results of the block from Lag blocks earlier on descriptor 1. So the first Lag
// calls of collect() return NoResults, the filter's 39 samples of latency fall inside the lag, and you send Lag blocks of zeros after your data to get the last results.

#pragma once

#include <cstdint>
#include <ctime>

#include "../common/dma_controller.hpp"
#include "dsp.hpp"

namespace dsp {

constexpr std::uint32_t WindowBase = 0x60020000u;   // the FIR's window; the streaming FFT's is at +0x1000

template <class Bus> class Stream {
public:
    enum class Error { None, Usage, Dma, Window, Timeout };
    enum class Result { Ok, NoResults, Failed };

    static constexpr unsigned Lag = 2;          // blocks between the samples of a block and its results
    static constexpr unsigned MaxBlock = 336;   // samples per block: 3 * block - Latency must fit the result FIFO with its margin, and 4 * block * 2 bytes must fit the buffer

    // block is the samples per block: a multiple of 4, at most MaxBlock. The buffer is 8 KB.
    Stream(Bus &bus, DmaController &dma, volatile std::uint32_t *buffer, std::uint32_t physical, unsigned block)
        : bus_(bus), dma_(dma), buffer_(buffer), physical_(physical), block_(block), valid_(block >= 4 && block <= MaxBlock && (block & 3) == 0 && dma.ok())
    {
        if (!valid_) { failed_ = true; error_ = Error::Usage; }
    }

    // Takes a clean FIR (load its coefficients first) and clears the flags. Returns false and sets error() if the design has no DMA window.
    bool begin()
    {
        if (!valid_) return false;
        failed_ = false;
        error_ = Error::None;
        launched_ = collected_ = accepted_ = drained_ = 0;
        running_ = false;
        if (!hasDmaPort(bus_)) return fail(Error::Usage);
        fir::flush(bus_);
        fir::run(bus_, true);
        fir::clearIrqStatus(bus_, irq::SampleOverrun | irq::ResultUnderflow);
        clearDmaPortError(bus_);
        dma_.errors();
        return true;
    }

    // Copies the samples into the idle input buffer, waits for the running pair of transfers, and starts the next pair. You may call it before you collect() the running pair, but not
    // when two pairs are uncollected.
    bool submit(const std::int16_t *samples)
    {
        if (failed_) return false;
        if (launched_ - collected_ >= 2) return fail(Error::Usage);
        volatile std::uint32_t *in = inWords(launched_);
        for (unsigned i = 0; i < block_; ++i) in[i] = static_cast<std::uint16_t>(samples[i]);
        if (!finish()) return false;
        const bool output = launched_ >= Lag;
        dma_.arm(0, physical_ + inOffset(launched_), WindowBase, block_ * 4);
        if (output) {
            outWords(launched_)[block_ - 1] = Sentinel;
            dma_.arm(1, WindowBase, physical_ + outOffset(launched_), block_ * 4);
        }
        accepted_ += block_;
        if (output) drained_ += block_;
        outputLaunched_ = output;
        dma_.start(output ? 3 : 1);
        ++launched_;
        running_ = true;
        return true;
    }

    // Waits for the oldest uncollected pair and returns its results (block samples) in results: Ok, or NoResults for the first Lag pairs, which have none.
    Result collect(std::int16_t *results)
    {
        if (failed_ || collected_ >= launched_) { fail(Error::Usage); return Result::Failed; }
        if (collected_ + 1 == launched_ && !finish()) return Result::Failed;
        const unsigned pair = collected_++;
        if (pair < Lag) return Result::NoResults;
        volatile std::uint32_t *out = outWords(pair);
        for (unsigned i = 0; i < block_; ++i) results[i] = static_cast<std::int16_t>(out[i]);
        return Result::Ok;
    }

    Error error() const { return error_; }

private:
    static constexpr std::uint32_t Sentinel = 0xDEADBEEF;   // a result is a 16-bit value, so its word never has these upper bits

    // Layout of the buffer: input 0, input 1, output 0, output 1, each 2 KB.
    static constexpr std::uint32_t inOffset(unsigned pair) { return (pair & 1u) * 0x800u; }
    static constexpr std::uint32_t outOffset(unsigned pair) { return 0x1000u + (pair & 1u) * 0x800u; }
    volatile std::uint32_t *inWords(unsigned pair) const { return buffer_ + inOffset(pair) / 4; }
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

    // Waits until the last pair of transfers is done: the DMA controller reports no error, the last result word has arrived in DDR, and the FIR's result FIFO holds
    // exactly the results that the samples sent so far have produced and the DMA has not taken (the check that the FIR took the last sample).
    bool finish()
    {
        if (!running_) return true;
        const std::uint64_t produced = accepted_ > fir::Latency ? accepted_ - fir::Latency : 0;
        const std::uint64_t expected = produced - drained_;
        volatile std::uint32_t *last = outWords(launched_ - 1) + block_ - 1;
        dma_.waitEvent(20);
        const double t0 = now();
        for (;;) {
            if (dma_.errors()) return fail(Error::Dma);
            if ((!outputLaunched_ || *last != Sentinel) && fir::outLevel(bus_) == expected) break;
            if (now() - t0 > 2.0) return fail(Error::Timeout);
        }
        if (dmaPortError(bus_) || (fir::irqStatus(bus_) & (irq::SampleOverrun | irq::ResultUnderflow))) return fail(Error::Window);
        running_ = false;
        return true;
    }

    Bus &bus_;
    DmaController &dma_;
    volatile std::uint32_t *buffer_;
    std::uint32_t physical_;
    unsigned block_;
    bool valid_;
    unsigned launched_ = 0, collected_ = 0;
    std::uint64_t accepted_ = 0, drained_ = 0;
    bool running_ = false, outputLaunched_ = false, failed_ = false;
    Error error_ = Error::None;
};

}  // namespace dsp
